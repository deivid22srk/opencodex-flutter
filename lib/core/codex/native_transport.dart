/// OPENCODEX: transporte nativo — Codex app-server embutido in-process
/// (libcodex_mobile.so) falando o MESMO protocolo JSONL de antes.
///
/// Substitui [ProotTransport] no caminho principal: não há processo filho,
/// socket nem stdio — as mensagens atravessam FFI + `ReceivePort`
/// (ADR-004/ADR-005 em docs/ARCHITECTURE.md). O Debian/proot continua
/// existindo como ambiente de execução dos comandos do agente.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:ffi' as ffi;
import 'dart:io';
import 'dart:isolate';

import 'package:ffi/ffi.dart' as ffi_pkg;
import 'package:path_provider/path_provider.dart';

import 'process_transport.dart';

/// Códigos de retorno da libcodex_mobile.so (espelham src/ffi.rs).
const int _ocxOk = 0;
const int _ocxErrBadArgs = -1;
const int _ocxErrPanic = -2;
const int _ocxErrState = -3;
const int _ocxErrSend = -4;

class NativeTransportException implements Exception {
  NativeTransportException(this.code, this.detail);
  final int code;
  final String detail;

  String get humanMessage {
    if (code == _ocxErrState) {
      return 'A biblioteca nativa do Codex não foi inicializada ($detail).';
    }
    return 'Falha na biblioteca nativa do Codex (código $code): $detail';
  }

  @override
  String toString() => 'NativeTransportException($code): $detail';
}

class NativeTransport implements ProcessTransport {
  NativeTransport._({
    required this.codexHome,
    required this.workspaceHost,
    required Map<String, String> environment,
  }) : _environment = environment;

  /// Carrega a `.so` empacotada em `jniLibs/<abi>/` (parte do APK — sem
  /// problema de W^X) e resolve a ABI C mínima.
  static Future<NativeTransport> create({
    required String? providerKey,
    required String? githubToken,
  }) async {
    final ffi.DynamicLibrary lib;
    try {
      lib = ffi.DynamicLibrary.open('libcodex_mobile.so');
    } catch (e) {
      throw NativeTransportException(
        _ocxErrBadArgs,
        'libcodex_mobile.so não carregada: $e',
      );
    }
    final Directory support = await getApplicationSupportDirectory();
    final Directory base = Directory('${support.path}/runtime');
    // Mesmo workspace que o Debian usa (mesmo filesystem — ver ADR-006).
    final Directory workspace = Directory(
      '${base.path}/rootfs/root/workspace',
    );
    if (!workspace.existsSync()) {
      workspace.createSync(recursive: true);
    }
    final Directory codexHome = Directory('${base.path}/codex-home');
    if (!codexHome.existsSync()) {
      codexHome.createSync(recursive: true);
    }
    // Paths do ambiente Debian existente (RootfsInstaller/ProotTransport):
    // o ExecBackend do Codex nativo usa os mesmos binários/paths (ADR-006).
    final Directory rootfs = Directory('${base.path}/rootfs');
    final File proot = File('${base.path}/proot/libproot.so');
    final File prootLoader = File('${base.path}/proot/libproot-loader.so');
    final Directory prootTmp = Directory('${base.path}/proot-tmp');
    if (!prootTmp.existsSync()) prootTmp.createSync(recursive: true);
    final Map<String, String> env = <String, String>{
      if (providerKey != null && providerKey.isNotEmpty)
        'OPENAI_API_KEY': providerKey,
      if (providerKey != null && providerKey.isNotEmpty)
        'OPENCODEX_PROVIDER_KEY': providerKey,
      if (githubToken != null && githubToken.isNotEmpty)
        'GITHUB_TOKEN': githubToken,
      if (rootfs.existsSync()) 'OCX_DEBIAN_ROOTFS': rootfs.path,
      if (proot.existsSync()) 'OCX_PROOT': proot.path,
      if (prootLoader.existsSync()) 'OCX_PROOT_LOADER': prootLoader.path,
      'OCX_PROOT_TMP_DIR': prootTmp.path,
      'OCX_WORKSPACE_GUEST': '/root/workspace',
    };
    return NativeTransport._(
      codexHome: codexHome.path,
      workspaceHost: workspace.path,
      environment: env,
    );
  }

  /// True quando a `.so` está presente neste binário (build nativo).
  static bool isAvailable() {
    try {
      ffi.DynamicLibrary.open('libcodex_mobile.so');
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Versão da biblioteca nativa (`opencodex-native/x.y.z codex/…`).
  static String? versionOf(ffi.DynamicLibrary lib) {
    try {
      final ffi.Pointer<ffi_pkg.Utf8> Function() fn = lib
          .lookup<
            ffi.NativeFunction<ffi.Pointer<ffi_pkg.Utf8> Function()>
          >('ocx_version')
          .asFunction();
      final ffi.Pointer<ffi_pkg.Utf8> ptr = fn();
      if (ptr == ffi.nullptr) return null;
      final String value = ptr.toDartString();
      final void Function(ffi.Pointer<ffi.Char>) free = lib
          .lookup<ffi.NativeFunction<ffi.Void Function(ffi.Pointer<ffi.Char>)>>(
            'ocx_free',
          )
          .asFunction();
      free(ptr.cast<ffi.Char>());
      return value;
    } catch (_) {
      return null;
    }
  }

  final String codexHome;
  final String workspaceHost;
  final Map<String, String> _environment;

  ffi.DynamicLibrary? _lib;
  ReceivePort? _port;
  bool _running = false;

  final StreamController<String> _lines = StreamController<String>.broadcast();
  final StreamController<String> _logs = StreamController<String>.broadcast();
  final StreamController<int> _exited = StreamController<int>.broadcast();

  @override
  Stream<String> get lines => _lines.stream;
  @override
  Stream<String> get logs => _logs.stream;
  @override
  Stream<int> get exited => _exited.stream;
  @override
  String? get exitSummary =>
      _running ? null : 'biblioteca nativa não está em execução';
  @override
  bool get isRunning => _running;

  ffi.DynamicLibrary get _libOrThrow =>
      _lib ?? (throw NativeTransportException(_ocxErrState, 'não inicializada'));

  @override
  Future<void> start() async {
    if (_running) return;
    final lib = _lib ??= ffi.DynamicLibrary.open('libcodex_mobile.so');
    final version = versionOf(lib);
    _logs.add('codex-mobile: $version');

    // Port de eventos: cada linha JSONL emitida pelo Codex chega aqui.
    final ReceivePort port = ReceivePort();
    _port = port;
    port.listen((Object? message) {
      if (message is String && message.isNotEmpty) {
        _lines.add(message);
      }
    });

    final config = jsonEncode(<String, Object?>{
      'codex_home': codexHome,
      'workspace_host': workspaceHost,
      'log_level': 'info',
      'env': _environment,
    });
    final ffi.Pointer<ffi_pkg.Utf8> configPtr =
        config.toNativeUtf8(allocator: ffi_pkg.malloc);
    try {
      final int Function(ffi.Pointer<ffi.Char>, int, ffi.Pointer<ffi.Void>) init = lib
          .lookup<
            ffi.NativeFunction<
              ffi.Int32 Function(
                ffi.Pointer<ffi.Char>,
                ffi.Int64,
                ffi.Pointer<ffi.Void>,
              )
            >
          >('ocx_init')
          .asFunction();
      final int code = init(
        configPtr.cast<ffi.Char>(),
        port.sendPort.nativePort,
        ffi.NativeApi.initializeApiDLData,
      );
      if (code != _ocxOk) {
        _running = false;
        _logs.add('codex-mobile: ocx_init falhou (código $code)');
        throw NativeTransportException(
          code,
          code == _ocxErrBadArgs
              ? 'config inválida ou diretórios inacessíveis'
              : 'erro ao inicializar',
        );
      }
    } finally {
      ffi_pkg.malloc.free(configPtr);
    }
    _running = true;
  }

  @override
  Future<void> send(String line) async {
    if (!_running) {
      throw StateError('Transporte nativo não está em execução');
    }
    final lib = _libOrThrow;
    final ffi.Pointer<ffi_pkg.Utf8> ptr =
        line.toNativeUtf8(allocator: ffi_pkg.malloc);
    try {
      final int Function(ffi.Pointer<ffi.Char>) send = lib
          .lookup<ffi.NativeFunction<ffi.Int32 Function(ffi.Pointer<ffi.Char>)>>(
            'ocx_send',
          )
          .asFunction();
      final int code = send(ptr.cast<ffi.Char>());
      if (code != _ocxOk) {
        throw NativeTransportException(
          code,
          code == _ocxErrSend ? 'fila cheia — tente novamente' : 'erro no send',
        );
      }
    } finally {
      ffi_pkg.malloc.free(ptr);
    }
  }

  @override
  Future<void> stop() async {
    if (!_running) return;
    final lib = _libOrThrow;
    try {
      final int Function() shutdown = lib
          .lookup<ffi.NativeFunction<ffi.Int32 Function()>>('ocx_shutdown')
          .asFunction();
      final int code = shutdown();
      if (code != _ocxOk) {
        _logs.add('codex-mobile: ocx_shutdown retornou $code');
      }
    } finally {
      _running = false;
      _port?.close();
      _port = null;
      _exited.add(0);
    }
  }
}
