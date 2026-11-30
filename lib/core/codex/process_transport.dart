/// Transport abstraction between [CodexClient] and the child process.
///
/// The production implementation is the proot-hosted `codex app-server`
/// (see runtime_manager.dart); tests use an in-memory fake, mirroring the
/// seam the original Kotlin app had with `RuntimeManager`.
library;

abstract class ProcessTransport {
  /// Complete JSONL lines emitted by the child's stdout.
  Stream<String> get lines;

  /// Diagnostics from stderr, surfaced in the Advanced settings logs.
  Stream<String> get logs;

  /// Emits the exit code when the child dies.
  Stream<int> get exited;

  /// Human-readable summary of the last child exit (exit code + the tail of
  /// stderr), set when the child terminates. Null while it is running or
  /// before the first start. Used to surface WHY the runtime died instead of
  /// the opaque "runtime exited".
  String? get exitSummary;

  bool get isRunning;

  Future<void> start();

  Future<void> send(String line);

  Future<void> stop();
}
