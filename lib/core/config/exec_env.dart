/// Execution environments ("ambientes virtuais") for the agent — the Flutter
/// counterpart of the branch's virtual-env work scoped to what is portable:
/// isolated workspace directories per project with metadata, status
/// (ligado/desligado), env vars and an operation log.
///
/// Honest scope (see docs/parity-checklist.md): a real Python venv is created
/// only when a `python3` binary exists (desktop); on Android the environment
/// is an isolated working directory + env vars, and the full agent runtime
/// isolation comes from the proot rootfs (runtime_screen.dart).
library;

import 'dart:convert';
import 'dart:io';

class ExecEnvironment {
  ExecEnvironment({
    required this.id,
    required this.name,
    required this.baseDir,
    this.pythonPath,
    this.envVars = const <String, String>{},
    this.active = false,
    this.createdAt = 0,
    this.log = const <String>[],
  });

  factory ExecEnvironment.fromJson(Map<String, dynamic> json) =>
      ExecEnvironment(
        id: json['id'] as String,
        name: json['name'] as String,
        baseDir: json['base_dir'] as String,
        pythonPath: json['python_path'] as String?,
        envVars: (json['env_vars'] as Map<String, dynamic>? ?? const {}).map(
          (String k, dynamic v) => MapEntry<String, String>(k, v as String),
        ),
        active: json['active'] == true,
        createdAt: (json['created_at'] as num?)?.toInt() ?? 0,
        log: (json['log'] as List<dynamic>? ?? const []).cast<String>(),
      );

  final String id;
  final String name;
  final String baseDir;
  String? pythonPath;
  final Map<String, String> envVars;
  bool active;
  final int createdAt;
  final List<String> log;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'base_dir': baseDir,
    'python_path': pythonPath,
    'env_vars': envVars,
    'active': active,
    'created_at': createdAt,
    'log': log,
  };
}

class ExecEnvManager {
  ExecEnvManager(this._file);

  final File _file;
  final List<ExecEnvironment> environments = <ExecEnvironment>[];

  Future<void> load() async {
    if (!_file.existsSync()) return;
    try {
      final List<dynamic> data =
          jsonDecode(await _file.readAsString()) as List<dynamic>;
      environments
        ..clear()
        ..addAll(
          data.whereType<Map<String, dynamic>>().map(ExecEnvironment.fromJson),
        );
    } catch (_) {
      // corrupted store: start clean, keep the file backup-free (no secrets)
    }
  }

  Future<void> _save() async {
    await _file.parent.create(recursive: true);
    await _file.writeAsString(
      jsonEncode(environments.map((ExecEnvironment e) => e.toJson()).toList()),
    );
  }

  void _log(ExecEnvironment e, String line) {
    e.log.add('${DateTime.now().toIso8601String().substring(11, 19)} $line');
    if (e.log.length > 200) e.log.removeRange(0, e.log.length - 200);
  }

  /// Creates a new environment: isolated dir + optional python venv when
  /// available on the host.
  Future<ExecEnvironment?> create(String name) async {
    final String id = 'env_${DateTime.now().millisecondsSinceEpoch}';
    final Directory dir = Directory('${_file.parent.path}/envs/$id');
    await dir.create(recursive: true);
    final ExecEnvironment env = ExecEnvironment(
      id: id,
      name: name,
      baseDir: dir.path,
      createdAt: DateTime.now().millisecondsSinceEpoch,
    );
    _log(env, 'Ambiente criado em ${dir.path}');
    await _tryCreatePythonVenv(env);
    environments.add(env);
    await _save();
    return env;
  }

  Future<void> _tryCreatePythonVenv(ExecEnvironment env) async {
    final List<String> candidates = <String>['python3', 'python'];
    for (final String bin in candidates) {
      try {
        final ProcessResult which = await Process.run('which', <String>[bin]);
        if (which.exitCode != 0) continue;
        final String path = (which.stdout as String).trim();
        _log(env, 'python encontrado: $path — criando venv…');
        final ProcessResult venv = await Process.run(path, <String>[
          '-m',
          'venv',
          '${env.baseDir}/.venv',
        ]);
        if (venv.exitCode == 0) {
          env.pythonPath = '${env.baseDir}/.venv/bin/python';
          env.envVars['VIRTUAL_ENV'] = '${env.baseDir}/.venv';
          env.envVars['PATH'] = '${env.baseDir}/.venv/bin:\$PATH';
          _log(env, 'venv criado com sucesso');
        } else {
          _log(env, 'venv falhou: ${(venv.stderr as String).trim()}');
        }
        return;
      } catch (_) {
        continue;
      }
    }
    _log(
      env,
      'python3 indisponível neste dispositivo — ambiente de diretório isolado',
    );
  }

  Future<void> setActive(String? id) async {
    for (final ExecEnvironment e in environments) {
      final bool target = e.id == id;
      if (e.active != target) {
        e.active = target;
        _log(e, target ? 'ativado' : 'desativado');
      }
    }
    await _save();
  }

  Future<void> remove(String id) async {
    final ExecEnvironment? env = environments
        .where((ExecEnvironment e) => e.id == id)
        .firstOrNull;
    if (env == null) return;
    try {
      final Directory dir = Directory(env.baseDir);
      if (dir.existsSync()) {
        await dir.delete(recursive: true);
      }
    } catch (_) {}
    environments.removeWhere((ExecEnvironment e) => e.id == id);
    await _save();
  }

  Future<void> setEnvVar(String id, String key, String value) async {
    final ExecEnvironment? env = environments
        .where((ExecEnvironment e) => e.id == id)
        .firstOrNull;
    if (env == null) return;
    env.envVars[key] = value;
    _log(env, 'env: $key definido');
    await _save();
  }
}
