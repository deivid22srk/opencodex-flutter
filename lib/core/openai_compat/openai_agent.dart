/// Direct OpenAI-compatible streaming client + agent loop (secondary
/// transport). The primary transport is the official Codex app-server; this
/// one lets the app run against any OpenAI-compatible endpoint (OpenRouter,
/// Ollama, LM Studio, DeepSeek…) and powers the non-interactive `exec` mode
/// and unit tests.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:logger/logger.dart';

import 'sse_parser.dart';
import 'unified_diff.dart';

final Logger _log = Logger(
  printer: PrettyPrinter(methodCount: 0, colors: false),
);

class CompatMessage {
  CompatMessage({
    required this.role,
    this.content,
    this.toolCalls,
    this.toolCallId,
    this.name,
  });
  final String role;
  final String? content;
  final List<CompatToolCall>? toolCalls;
  final String? toolCallId;
  final String? name;

  Map<String, dynamic> toJson() => {
    'role': role,
    if (content != null) 'content': content,
    if (toolCalls != null)
      'tool_calls': toolCalls!
          .map(
            (CompatToolCall c) => <String, dynamic>{
              'id': c.id,
              'type': 'function',
              'function': <String, dynamic>{
                'name': c.name,
                'arguments': c.arguments,
              },
            },
          )
          .toList(),
    if (toolCallId != null) 'tool_call_id': toolCallId,
    if (name != null) 'name': name,
  };
}

class CompatToolCall {
  CompatToolCall({
    required this.id,
    required this.name,
    required this.arguments,
  });
  final String id;
  final String name;
  final String arguments;
}

class CompatTool {
  CompatTool({
    required this.name,
    required this.description,
    required this.parameters,
  });
  final String name;
  final String description;
  final Map<String, dynamic> parameters;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'type': 'function',
    'function': <String, dynamic>{
      'name': name,
      'description': description,
      'parameters': parameters,
    },
  };
}

sealed class CompatEvent {
  const CompatEvent();
}

class CompatDeltaEvent extends CompatEvent {
  const CompatDeltaEvent(this.delta);
  final String delta;
}

class CompatReasoningDeltaEvent extends CompatEvent {
  const CompatReasoningDeltaEvent(this.delta);
  final String delta;
}

class CompatAssistantMessageEvent extends CompatEvent {
  const CompatAssistantMessageEvent(this.content);
  final String content;
}

class CompatToolCallsEvent extends CompatEvent {
  const CompatToolCallsEvent(this.toolCalls);
  final List<CompatToolCall> toolCalls;
}

class CompatDoneEvent extends CompatEvent {
  const CompatDoneEvent(this.finishReason);
  final String? finishReason;
}

class OpenAiCompatClient {
  OpenAiCompatClient({required this.baseUrl, required this.apiKey, Dio? dio})
    : _dio = dio ?? Dio() {
    _dio.options
      ..baseUrl = baseUrl
      ..headers['Authorization'] = 'Bearer $apiKey'
      ..connectTimeout = const Duration(seconds: 30)
      ..receiveTimeout = const Duration(minutes: 5);
  }

  final String baseUrl;
  final String apiKey;
  final Dio _dio;

  /// Streams one chat completion. Handles SSE and (for some servers) plain
  /// JSONL bodies.
  Stream<CompatEvent> streamChat({
    required List<CompatMessage> messages,
    required String model,
    List<CompatTool> tools = const <CompatTool>[],
    double temperature = 0.2,
    CancelToken? cancelToken,
  }) async* {
    final Response<ResponseBody> response = await _dio.post<ResponseBody>(
      '/chat/completions',
      options: Options(
        responseType: ResponseType.stream,
        headers: <String, String>{'Accept': 'text/event-stream'},
        validateStatus: (int? s) => s != null && s < 500,
      ),
      cancelToken: cancelToken,
      data: <String, dynamic>{
        'model': model,
        'messages': messages.map((CompatMessage m) => m.toJson()).toList(),
        'stream': true,
        'temperature': temperature,
        if (tools.isNotEmpty)
          'tools': tools.map((CompatTool t) => t.toJson()).toList(),
      },
    );

    if (response.statusCode != null && response.statusCode! >= 400) {
      String body = '';
      await for (final List<int> c in response.data!.stream) {
        body += utf8.decode(c, allowMalformed: true);
      }
      throw StateError('HTTP ${response.statusCode}: $body');
    }

    final SseParser parser = SseParser();
    final Map<int, String> ids = <int, String>{};
    final Map<int, String> names = <int, String>{};
    final Map<int, StringBuffer> args = <int, StringBuffer>{};
    final StringBuffer contentBuf = StringBuffer();
    String? finishReason;

    await for (final List<int> chunk in response.data!.stream) {
      final String text = utf8.decode(chunk, allowMalformed: true);
      for (final String payload in parser.feed(text)) {
        if (payload == '[DONE]') {
          if (contentBuf.isNotEmpty) {
            yield CompatAssistantMessageEvent(contentBuf.toString());
          }
          yield const CompatDoneEvent(null);
          return;
        }
        try {
          final Map<String, dynamic> obj =
              jsonDecode(payload) as Map<String, dynamic>;
          final List<dynamic> choices =
              obj['choices'] as List<dynamic>? ?? const [];
          if (choices.isEmpty) continue;
          final Map<String, dynamic> choice =
              choices.first as Map<String, dynamic>;
          final Map<String, dynamic>? delta =
              choice['delta'] as Map<String, dynamic>?;
          final String? fr = choice['finish_reason'] as String?;
          if (fr != null) finishReason = fr;
          if (delta != null) {
            final String? rc = delta['reasoning_content'] as String?;
            if (rc != null && rc.isNotEmpty) {
              yield CompatReasoningDeltaEvent(rc);
            }
            final String? c = delta['content'] as String?;
            if (c != null && c.isNotEmpty) {
              contentBuf.write(c);
              yield CompatDeltaEvent(c);
            }
            final List<dynamic>? tcs = delta['tool_calls'] as List<dynamic>?;
            if (tcs != null) {
              for (final dynamic tc in tcs) {
                if (tc is! Map<String, dynamic>) continue;
                final num? indexRaw = tc['index'] as num?;
                final int index = indexRaw?.toInt() ?? 0;
                final Map<String, dynamic>? fn =
                    tc['function'] as Map<String, dynamic>?;
                if (tc['id'] != null) ids[index] = tc['id'] as String;
                if (fn?['name'] != null) names[index] = fn!['name'] as String;
                if (fn?['arguments'] != null) {
                  (args[index] ??= StringBuffer()).write(
                    fn!['arguments'] as String,
                  );
                }
              }
            }
          }
        } on FormatException catch (e) {
          _log.w('SSE payload inválido: ${e.message}');
        }
      }
    }
    if (contentBuf.isNotEmpty) {
      yield CompatAssistantMessageEvent(contentBuf.toString());
    }
    if (names.isNotEmpty) {
      yield CompatToolCallsEvent(<CompatToolCall>[
        for (final MapEntry<int, String> e in names.entries)
          CompatToolCall(
            id: ids[e.key] ?? 'call_${e.key}',
            name: e.value,
            arguments: args[e.key]?.toString() ?? '{}',
          ),
      ]);
    }
    yield CompatDoneEvent(finishReason);
  }
}

/// Host tool registry executed by [CompatAgentLoop]: shell (scoped), file
/// read/write, apply_patch. The approval callback mirrors the app-server's
/// request/approve/decline cycle.
class HostToolRegistry {
  HostToolRegistry({
    required this.workspaceDir,
    required this.approve,
    this.sandboxReadOnly = false,
  });

  final Directory workspaceDir;
  final Future<bool> Function(String command, String? preview) approve;
  final bool sandboxReadOnly;

  List<CompatTool> get tools => <CompatTool>[
    CompatTool(
      name: 'shell',
      description: 'Run a shell command inside the workspace and return stdout+stderr and the exit code.',
      parameters: <String, dynamic>{
        'type': 'object',
        'properties': <String, dynamic>{
          'command': <String, dynamic>{'type': 'string'},
        },
        'required': <String>['command'],
      },
    ),
    CompatTool(
      name: 'read_file',
      description: 'Read a UTF-8 text file inside the workspace.',
      parameters: <String, dynamic>{
        'type': 'object',
        'properties': <String, dynamic>{
          'path': <String, dynamic>{'type': 'string'},
        },
        'required': <String>['path'],
      },
    ),
    CompatTool(
      name: 'write_file',
      description: 'Create or overwrite a text file inside the workspace.',
      parameters: <String, dynamic>{
        'type': 'object',
        'properties': <String, dynamic>{
          'path': <String, dynamic>{'type': 'string'},
          'content': <String, dynamic>{'type': 'string'},
        },
        'required': <String>['path', 'content'],
      },
    ),
    CompatTool(
      name: 'apply_patch',
      description: 'Apply a unified diff patch to files in the workspace.',
      parameters: <String, dynamic>{
        'type': 'object',
        'properties': <String, dynamic>{
          'patch': <String, dynamic>{'type': 'string'},
        },
        'required': <String>['patch'],
      },
    ),
    CompatTool(
      name: 'list_dir',
      description: 'List directory entries inside the workspace.',
      parameters: <String, dynamic>{
        'type': 'object',
        'properties': <String, dynamic>{
          'path': <String, dynamic>{'type': 'string'},
        },
        'required': <String>['path'],
      },
    ),
  ];

  String _resolve(String rel) {
    final String path = rel.startsWith('/') ? rel : '${workspaceDir.path}/$rel';
    final String base = workspaceDir.absolute.path;
    final String canonical = File(path).absolute.path;
    if (!canonical.startsWith(base)) {
      throw StateError('Fora do workspace: $rel');
    }
    return canonical;
  }

  Future<String> execute(String name, Map<String, dynamic> args) async {
    switch (name) {
      case 'shell':
        final String command = args['command'] as String;
        final bool ok = await approve(command, null);
        if (!ok) return 'Comando negado pelo usuário.';
        final ProcessResult r = await Process.run(
          '/bin/sh',
          <String>['-c', command],
          workingDirectory: workspaceDir.path,
          stdoutEncoding: utf8,
          stderrEncoding: utf8,
        );
        return 'exit=${r.exitCode}\n${(r.stdout as String).trim()}\n${(r.stderr as String).trim()}'
            .trim();
      case 'read_file':
        return File(_resolve(args['path'] as String)).readAsString();
      case 'write_file':
        if (sandboxReadOnly) return 'Somente leitura: escrita bloqueada.';
        final String p = args['path'] as String;
        final String content = args['content'] as String;
        final String resolved = _resolve(p);
        final bool isNew = !File(resolved).existsSync();
        final String before = isNew ? '' : await File(resolved).readAsString();
        final bool ok = await approve(
          'write_file $p',
          content == before ? null : _quickDiff(before, content, p, isNew),
        );
        if (!ok) return 'Escrita negada pelo usuário.';
        await File(resolved).parent.create(recursive: true);
        await File(resolved).writeAsString(content);
        return 'ok';
      case 'apply_patch':
        if (sandboxReadOnly) return 'Somente leitura: patch bloqueado.';
        final String patch = args['patch'] as String;
        final List<FileDiff> diffs = parseUnifiedDiff(patch);
        for (final FileDiff d in diffs) {
          final bool ok = await approve('apply_patch ${d.displayPath}', patch);
          if (!ok) return 'Patch negado pelo usuário.';
        }
        final List<String> changed = <String>[];
        for (final FileDiff d in diffs) {
          final File f = File(_resolve(d.displayPath));
          final String original = d.created
              ? ''
              : (f.existsSync() ? await f.readAsString() : '');
          final String updated = applyHunks(original, d.hunks);
          await f.parent.create(recursive: true);
          await f.writeAsString(updated);
          changed.add(d.displayPath);
        }
        return 'aplicado: ${changed.join(', ')}';
      case 'list_dir':
        final Directory dir = Directory(_resolve(args['path'] as String));
        final List<FileSystemEntity> ents = await dir.list().toList();
        return ents
            .map(
              (FileSystemEntity e) =>
                  '${e is Directory ? 'd' : '-'} ${e.path.split('/').last}',
            )
            .join('\n');
      default:
        return 'Ferramenta desconhecida: $name';
    }
  }

  String _quickDiff(String before, String after, String path, bool created) {
    if (created) {
      return '+++ $path (novo arquivo)\n${after.split('\n').take(20).map((String l) => '+ $l').join('\n')}';
    }
    final List<String> b = before.split('\n');
    final List<String> a = after.split('\n');
    final StringBuffer out = StringBuffer('--- $path\n+++ $path\n');
    for (int i = 0; i < a.length && i < 20; i++) {
      if (i >= b.length) {
        out.writeln('+ ${a[i]}');
      } else if (b[i] != a[i]) {
        out
          ..writeln('- ${b[i]}')
          ..writeln('+ ${a[i]}');
      }
    }
    return out.toString();
  }
}

/// The agent loop: user prompt → (model ⇄ tools)* → final message, with
/// cancellation and an injectable message queue (steer).
class CompatAgentLoop {
  CompatAgentLoop({
    required this.client,
    required this.tools,
    required this.model,
    this.systemPrompt,
    this.maxTurns = 16,
  });

  final OpenAiCompatClient client;
  final HostToolRegistry tools;
  final String model;
  final String? systemPrompt;
  final int maxTurns;

  /// Streams assistant deltas; completes when the loop finishes.
  Stream<CompatEvent> run({
    required String userMessage,
    required CancelToken cancelToken,
    String? reasoningEffort,
  }) async* {
    final List<CompatMessage> history = <CompatMessage>[
      if (systemPrompt != null)
        CompatMessage(role: 'system', content: systemPrompt),
      CompatMessage(role: 'user', content: userMessage),
    ];

    for (int turn = 0; turn < maxTurns; turn++) {
      if (cancelToken.isCancelled) {
        yield const CompatDoneEvent('cancelled');
        return;
      }
      String assistantText = '';
      List<CompatToolCall>? pendingToolCalls;
      await for (final CompatEvent e in client.streamChat(
        messages: history,
        model: model,
        tools: tools.tools,
        cancelToken: cancelToken,
      )) {
        if (e is CompatDeltaEvent || e is CompatReasoningDeltaEvent) {
          yield e;
          if (e is CompatDeltaEvent) assistantText += e.delta;
        } else if (e is CompatToolCallsEvent) {
          pendingToolCalls = e.toolCalls;
        } else if (e is CompatDoneEvent) {
          break;
        }
      }
      if (cancelToken.isCancelled) {
        yield const CompatDoneEvent('cancelled');
        return;
      }

      if (pendingToolCalls == null || pendingToolCalls.isEmpty) {
        yield CompatDoneEvent('completed');
        return;
      }

      history.add(
        CompatMessage(
          role: 'assistant',
          content: assistantText.isEmpty ? null : assistantText,
          toolCalls: pendingToolCalls,
        ),
      );

      for (final CompatToolCall call in pendingToolCalls) {
        String result;
        try {
          final Map<String, dynamic> args =
              jsonDecode(call.arguments) as Map<String, dynamic>;
          result = await tools.execute(call.name, args);
        } catch (e) {
          result = 'erro: $e';
        }
        yield CompatToolCallsEvent(<CompatToolCall>[call]); // surface as action
        history.add(
          CompatMessage(
            role: 'tool',
            content: result,
            toolCallId: call.id,
            name: call.name,
          ),
        );
      }
    }
    yield const CompatDoneEvent('max_turns');
  }
}
