/// Versioned endpoints — Dart port of `RuntimeConfig.kt`. The rootfs/Codex
/// assets are published by the original project's GitHub releases.
library;

class OcRuntimeConfig {
  OcRuntimeConfig._();

  static const String owner = 'deivid22srk';
  static const String repo = 'OpenCodex';
  static const String rootfsTag = 'rootfs-v1';
  static const String base =
      'https://github.com/$owner/$repo/releases/download';

  static const String rootfsUrl = '$base/$rootfsTag/rootfs-debian-arm64.tar.gz';
  static const String rootfsShaUrl =
      '$base/$rootfsTag/rootfs-debian-arm64.tar.gz.sha256';

  /// Pinned hash of the immutable rootfs-v1 asset.
  static const String rootfsSha256 =
      'ec7140bc8a0e1865e5d7189ee586fd235e6bfc42c80181a59c697522897103a0';

  /// Pinned official Codex release.
  static const String codexVersion = '0.172.0';
  static const String codexUrl =
      'https://github.com/openai/codex/releases/download/rust-v$codexVersion/codex-aarch64-unknown-linux-musl.tar.gz';
  static const String codexSha256 =
      '0b99526c185a4425fe96a2214fb7b6a6a7f7c1471883b7afbebe97e15e83e79e';

  /// Companion binary required by "code mode"; without it every shell
  /// command fails with "/usr/local/bin/codex-code-mode-host not found".
  static const String codeModeHostUrl =
      'https://github.com/openai/codex/releases/download/rust-v$codexVersion/codex-code-mode-host-aarch64-unknown-linux-musl.tar.gz';
  static const String codeModeHostSha256 =
      'b6637ebaa353ea3a934d40e3751289a9a39ed81cf96fe3fa3afea11e3840dc68';

  static const String prootUrl = '$base/$rootfsTag/proot-arm64.tar.gz';
  static const String prootShaUrl =
      '$base/$rootfsTag/proot-arm64.tar.gz.sha256';

  static const String workspace = '/root/workspace';
  static const int idleTimeoutMs = 10 * 60 * 1000;
  static const String providerKeyEnv = 'OPENCODEX_PROVIDER_KEY';
  static const String codeModeHostName = 'codex-code-mode-host';
}
