/// Files screen: workspace explorer with read-only code viewer. Uses the
/// app-server's fuzzyFileSearch when connected; falls back to a local
/// directory listing (desktop/compat mode).
library;

import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../../application/providers.dart';
import '../../core/codex/codex_client.dart';
import '../../core/runtime/runtime_config.dart';
import '../../design_system/oc_dimens.dart';
import '../../design_system/oc_palette.dart';
import '../../design_system/oc_typography.dart';
import '../../l10n/app_strings.dart';
import '../../design_system/theme.dart';
import '../widgets/code_block.dart';

class FilesScreen extends ConsumerStatefulWidget {
  const FilesScreen({super.key});

  @override
  ConsumerState<FilesScreen> createState() => _FilesScreenState();
}

class _FilesScreenState extends ConsumerState<FilesScreen> {
  List<String> _entries = const <String>[];
  String? _openFile;
  String? _openContent;
  bool _loading = true;

  /// Non-null when both the remote search and the local listing failed —
  /// previously the errors were swallowed and the screen showed the same
  /// "empty workspace" message as an actually empty workspace.
  String? _error;

  @override
  void initState() {
    super.initState();
    Future<void>.microtask(_load);
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final CodexClient? client = ref.read(runtimeProvider.notifier).client;
    if (client != null && client.connected) {
      try {
        final List<String> results = await client.fuzzyFileSearch('');
        if (!mounted) return;
        setState(() {
          _entries = results;
          _loading = false;
        });
        return;
      } catch (_) {
        // fall through to local listing
      }
    }
    // Local fallback: app support workspace (compat/desktop mode).
    try {
      final Directory base = await getApplicationSupportDirectory();
      final Directory ws = Directory('${base.path}/workspace');
      if (!ws.existsSync()) await ws.create(recursive: true);
      final List<FileSystemEntity> list = await ws
          .list(recursive: true)
          .toList();
      if (!mounted) return;
      setState(() {
        _entries = list
            .whereType<File>()
            .map((File f) => f.path.replaceFirst('${ws.path}/', ''))
            .take(300)
            .toList();
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString();
      });
    }
  }

  Future<void> _open(String path) async {
    final CodexClient? client = ref.read(runtimeProvider.notifier).client;
    String? content;
    try {
      if (client != null && client.connected) {
        final String b64 = await client.readFileBase64(
          '${OcRuntimeConfig.workspace}/$path',
        );
        content = utf8.decode(base64Decode(b64), allowMalformed: true);
      } else {
        final Directory base = await getApplicationSupportDirectory();
        final File f = File('${base.path}/workspace/$path');
        if (f.existsSync()) content = await f.readAsString();
      }
    } catch (e) {
      content = '// erro ao ler arquivo: $e';
    }
    if (!mounted) return;
    setState(() {
      _openFile = path;
      _openContent = content ?? '// vazio';
    });
  }

  @override
  Widget build(BuildContext context) {
    final OcColors c = context.oc;
    final AppStrings s = context.s;

    final Widget body;
    if (_openFile != null) {
      body = SafeArea(
        bottom: false,
        child: Column(
          children: <Widget>[
            AppBar(
              title: Text(
                _openFile!,
                style: OcType.monoChip(brightness: c.brightness, size: 13),
              ),
              leading: IconButton(
                tooltip: 'Voltar',
                icon: const Icon(Icons.arrow_back_rounded),
                onPressed: () => setState(() => _openFile = null),
              ),
              automaticallyImplyLeading: false,
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(OcSpace.md),
                child: CodeBlock(
                  code: _openContent ?? '',
                  language: _guessLanguage(_openFile!),
                  brightness: c.brightness,
                  colors: c,
                ),
              ),
            ),
          ],
        ),
      );
    } else {
      body = SafeArea(
        bottom: false,
        child: Column(
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(
                OcSpace.lg,
                OcSpace.lg,
                OcSpace.lg,
                OcSpace.sm,
              ),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      s.files,
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                  ),
                  IconButton(
                    tooltip: s.reload,
                    icon: const Icon(Icons.refresh_rounded),
                    onPressed: _load,
                  ),
                ],
              ),
            ),
            if (_loading)
              const Expanded(
                child: Center(
                  child: Padding(
                    padding: EdgeInsets.all(OcSpace.xl),
                    child: CircularProgressIndicator(),
                  ),
                ),
              )
            else if (_error != null)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.all(OcSpace.lg),
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Icon(
                          Icons.folder_off_outlined,
                          size: 28,
                          color: c.danger,
                        ),
                        const SizedBox(height: OcSpace.md),
                        Text(
                          s.filesLoadError,
                          style: Theme.of(context).textTheme.bodyMedium,
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: OcSpace.lg),
                        OutlinedButton.icon(
                          icon: const Icon(Icons.refresh_rounded, size: 18),
                          label: Text(s.retry),
                          onPressed: _load,
                        ),
                      ],
                    ),
                  ),
                ),
              )
            else if (_entries.isEmpty)
              Expanded(
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(OcSpace.xl),
                    child: Text(
                      s.workspaceEmpty,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ),
                ),
              )
            else
              Expanded(
                // Builder (not eager children): up to 300 entries used to be
                // materialised on the first build.
                child: ListView.builder(
                  padding: const EdgeInsets.fromLTRB(
                    OcSpace.lg,
                    0,
                    OcSpace.lg,
                    OcSpace.xxxl,
                  ),
                  itemCount: _entries.length,
                  itemBuilder: (BuildContext context, int index) {
                    final String path = _entries[index];
                    return ListTile(
                      dense: true,
                      leading: Icon(
                        Icons.description_outlined,
                        size: 17,
                        color: c.textTertiary,
                      ),
                      title: Text(
                        path,
                        style: OcType.monoChip(
                          brightness: c.brightness,
                          size: 12.5,
                        ),
                      ),
                      onTap: () => _open(path),
                    );
                  },
                ),
              ),
          ],
        ),
      );
    }

    return Scaffold(backgroundColor: c.background, body: body);
  }

  String _guessLanguage(String path) {
    final String ext = path.contains('.')
        ? path.split('.').last.toLowerCase()
        : '';
    return switch (ext) {
      'dart' => 'dart',
      'kt' || 'kts' => 'kotlin',
      'py' => 'python',
      'js' => 'javascript',
      'ts' => 'typescript',
      'json' => 'json',
      'md' => 'markdown',
      'yaml' || 'yml' => 'yaml',
      'sh' => 'bash',
      'toml' => 'ini',
      'rs' => 'rust',
      'go' => 'go',
      'java' => 'java',
      'xml' => 'xml',
      'html' => 'xml',
      'css' => 'css',
      _ => 'plaintext',
    };
  }
}
