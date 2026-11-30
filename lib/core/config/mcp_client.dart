/// MCP (Model Context Protocol) client over the streamable HTTP transport.
///
/// Scope note (documented in docs/architecture.md): stdio MCP servers need a
/// local runtime binary; inside the Android app the realistic transport is
/// HTTP, so this client speaks JSON-RPC over HTTP POST with optional SSE
/// responses (streamable HTTP). Server configs are persisted locally and
/// mirrored into `config.toml` for the Codex runtime path.
library;

import 'dart:async';

import 'package:dio/dio.dart';
import 'package:uuid/uuid.dart';

class McpServerConfig {
  McpServerConfig({
    required this.id,
    required this.name,
    required this.url,
    this.headers = const <String, String>{},
    this.enabled = true,
    this.lastError,
  });

  factory McpServerConfig.fromJson(Map<String, dynamic> json) =>
      McpServerConfig(
        id: json['id'] as String,
        name: json['name'] as String,
        url: json['url'] as String,
        headers: (json['headers'] as Map<String, dynamic>? ?? const {}).map(
          (String k, dynamic v) => MapEntry<String, String>(k, v as String),
        ),
        enabled: json['enabled'] is bool ? json['enabled'] as bool : true,
        lastError: json['last_error'] as String?,
      );

  final String id;
  final String name;
  final String url;
  final Map<String, String> headers;
  bool enabled;
  String? lastError;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'url': url,
    'headers': headers,
    'enabled': enabled,
    'last_error': lastError,
  };
}

class McpTool {
  McpTool({
    required this.serverId,
    required this.serverName,
    required this.name,
    this.description,
  });
  final String serverId;
  final String serverName;
  final String name;
  final String? description;
}

class McpCallResult {
  McpCallResult({required this.ok, this.text, this.error});
  final bool ok;
  final String? text;
  final String? error;
}

/// Minimal JSON-RPC client for MCP `initialize` / `tools/list` / `tools/call`.
class McpClient {
  McpClient({Dio? dio}) : _dio = dio ?? Dio();

  final Dio _dio;
  final Map<String, int> _nextId = <String, int>{};

  Future<Map<String, dynamic>> _rpc(
    McpServerConfig server,
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    final int id = (_nextId[server.id] ?? 1) + 1;
    _nextId[server.id] = id;
    try {
      final Response<Map<String, dynamic>> response = await _dio
          .post<Map<String, dynamic>>(
            server.url,
            options: Options(
              headers: <String, String>{
                'Accept': 'application/json, text/event-stream',
                ...server.headers,
              },
              validateStatus: (int? s) => s != null && s < 500,
            ),
            data: <String, dynamic>{
              'jsonrpc': '2.0',
              'id': id,
              'method': method,
              if (params != null) 'params': params,
            },
          );
      final Map<String, dynamic> body = response.data ?? <String, dynamic>{};
      if (body['error'] != null) {
        final Map<String, dynamic> err = body['error'] as Map<String, dynamic>;
        throw StateError('MCP ${err['code']}: ${err['message']}');
      }
      return body['result'] as Map<String, dynamic>? ?? <String, dynamic>{};
    } on DioException catch (e) {
      throw StateError('Falha de rede MCP (${e.message ?? e.type.name})');
    }
  }

  Future<void> initialize(McpServerConfig server) async {
    await _rpc(server, 'initialize', <String, dynamic>{
      'protocolVersion': '2025-03-26',
      'capabilities': <String, dynamic>{},
      'clientInfo': <String, dynamic>{
        'name': 'opencodex-flutter',
        'version': '0.1.0',
      },
    });
    await _notify(server, 'notifications/initialized');
  }

  Future<void> _notify(McpServerConfig server, String method) async {
    try {
      await _dio.post<Map<String, dynamic>>(
        server.url,
        options: Options(headers: server.headers),
        data: <String, dynamic>{'jsonrpc': '2.0', 'method': method},
      );
    } catch (_) {
      // notifications are best-effort
    }
  }

  Future<List<McpTool>> listTools(McpServerConfig server) async {
    final Map<String, dynamic> result = await _rpc(server, 'tools/list');
    final List<dynamic> tools = result['tools'] as List<dynamic>? ?? const [];
    return tools
        .whereType<Map<String, dynamic>>()
        .map(
          (Map<String, dynamic> t) => McpTool(
            serverId: server.id,
            serverName: server.name,
            name: t['name'] as String? ?? '',
            description: t['description'] as String?,
          ),
        )
        .toList(growable: false);
  }

  Future<McpCallResult> callTool(
    McpServerConfig server,
    String tool,
    Map<String, dynamic> args,
  ) async {
    try {
      final Map<String, dynamic> result = await _rpc(
        server,
        'tools/call',
        <String, dynamic>{'name': tool, 'arguments': args},
      );
      final List<dynamic> content =
          result['content'] as List<dynamic>? ?? const [];
      final String text = content
          .whereType<Map<String, dynamic>>()
          .map((Map<String, dynamic> c) => (c['text'] ?? '') as String)
          .join('\n');
      return McpCallResult(ok: result['isError'] != true, text: text);
    } catch (e) {
      return McpCallResult(ok: false, error: e.toString());
    }
  }

  /// Ping a server and return a short status string.
  Future<String> probe(McpServerConfig server) async {
    try {
      await initialize(server);
      final List<McpTool> tools = await listTools(server);
      return '${tools.length} ferramenta(s)';
    } catch (e) {
      return 'erro: ${e.toString().replaceAll('StateError: ', '')}';
    }
  }
}

/// In-memory + JSON file persistence for MCP server configs.
class McpStore {
  McpStore(this._persist);

  final Future<void> Function(List<McpServerConfig>) _persist;
  List<McpServerConfig> servers = <McpServerConfig>[];
  final Uuid _uuid = const Uuid();

  Future<void> add({
    required String name,
    required String url,
    Map<String, String> headers = const <String, String>{},
  }) async {
    servers.add(
      McpServerConfig(id: _uuid.v4(), name: name, url: url, headers: headers),
    );
    await _persist(servers);
  }

  Future<void> toggle(String id, bool enabled) async {
    servers
        .where((McpServerConfig s) => s.id == id)
        .forEach((McpServerConfig s) => s.enabled = enabled);
    await _persist(servers);
  }

  Future<void> remove(String id) async {
    servers.removeWhere((McpServerConfig s) => s.id == id);
    await _persist(servers);
  }
}
