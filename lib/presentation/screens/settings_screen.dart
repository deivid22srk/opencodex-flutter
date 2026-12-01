/// Settings screen: Geral (tema/acento/idioma), Modelos, Provedor externo,
/// GitHub, Notificações, Avançado (logs/exports), Sobre.
library;

import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../application/providers.dart';
import '../../core/config/app_settings.dart';
import '../../core/config/config_export.dart';
import '../../core/runtime/rootfs_installer.dart';
import '../../core/runtime/runtime_manager.dart';
import '../../design_system/oc_dimens.dart';
import '../../design_system/oc_palette.dart';
import '../../design_system/oc_typography.dart';
import '../../design_system/theme.dart';
import '../../l10n/app_strings.dart';
import '../widgets/common.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  @override
  Widget build(BuildContext context) {
    final OcColors c = context.oc;
    final AppStrings s = context.s;
    final AppSettings settings = ref.watch(settingsProvider);
    final ThemeData theme = Theme.of(context);

    return Scaffold(
      backgroundColor: c.background,
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 920),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(
                OcSpace.lg,
                OcSpace.xl,
                OcSpace.lg,
                OcSpace.xxxl,
              ),
              children: <Widget>[
                Container(
                  padding: const EdgeInsets.all(OcSpace.xl),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: <Color>[c.accentContainer, c.surface],
                    ),
                    borderRadius: BorderRadius.circular(OcRadius.xl),
                    border: Border.all(color: c.border),
                  ),
                  child: Row(
                    children: <Widget>[
                      Container(
                        width: 52,
                        height: 52,
                        decoration: BoxDecoration(
                          color: c.surfaceOverlay,
                          borderRadius: BorderRadius.circular(OcRadius.md),
                        ),
                        child: Icon(
                          Icons.tune_rounded,
                          color: c.accent,
                          size: 26,
                        ),
                      ),
                      const SizedBox(width: OcSpace.lg),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              'PREFERÊNCIAS DO APP',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: c.accent,
                                letterSpacing: 1.3,
                              ),
                            ),
                            const SizedBox(height: OcSpace.xs),
                            Text(
                              s.settings,
                              style: theme.textTheme.headlineMedium,
                            ),
                            const SizedBox(height: OcSpace.xs),
                            Text(
                              'Personalize sua conta, aparência e ambiente de trabalho.',
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: c.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: OcSpace.xl),

                // ---------------- Conta ----------------
                _AccountSection(colors: c),

                // ---------------- Aparência ----------------
                _Section(
                  title: s.theme,
                  icon: Icons.palette_outlined,
                  colors: c,
                  children: <Widget>[
                    LayoutBuilder(
                      builder: (BuildContext context, BoxConstraints box) {
                        final bool dense = box.maxWidth < 420;
                        return SegmentedButton<OcThemeMode>(
                          // Dense mode (≤ 420dp): labels only, otherwise the
                          // four segments break their labels across lines.
                          showSelectedIcon: false,
                          segments: <ButtonSegment<OcThemeMode>>[
                            ButtonSegment<OcThemeMode>(
                              value: OcThemeMode.dark,
                              icon: dense
                                  ? null
                                  : const Icon(
                                      Icons.dark_mode_outlined,
                                      size: 16,
                                    ),
                              label: Text(s.dark),
                            ),
                            ButtonSegment<OcThemeMode>(
                              value: OcThemeMode.light,
                              icon: dense
                                  ? null
                                  : const Icon(
                                      Icons.light_mode_outlined,
                                      size: 16,
                                    ),
                              label: Text(s.light),
                            ),
                            ButtonSegment<OcThemeMode>(
                              value: OcThemeMode.amoled,
                              icon: dense
                                  ? null
                                  : const Icon(Icons.contrast, size: 16),
                              label: Text(s.amoled),
                            ),
                            ButtonSegment<OcThemeMode>(
                              value: OcThemeMode.system,
                              icon: dense
                                  ? null
                                  : const Icon(
                                      Icons.settings_suggest_outlined,
                                      size: 16,
                                    ),
                              label: Text(s.system),
                            ),
                          ],
                          selected: <OcThemeMode>{settings.themeMode},
                          onSelectionChanged: (Set<OcThemeMode> sel) => _update(
                            (AppSettings st) => st.themeMode = sel.first,
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: OcSpace.md),
                    Wrap(
                      spacing: OcSpace.xs,
                      children: <Widget>[
                        for (final (String, Color) accent in ocAccentChoices)
                          Semantics(
                            label: accent.$1,
                            selected: settings.accentKey == accent.$1,
                            button: true,
                            child: Tooltip(
                              message: accent.$1,
                              child: InkWell(
                                onTap: () => _update(
                                  (AppSettings st) => st.accentKey = accent.$1,
                                ),
                                customBorder: const CircleBorder(),
                                child: Container(
                                  width: 44,
                                  height: 44,
                                  padding: const EdgeInsets.all(6),
                                  child: Container(
                                    decoration: BoxDecoration(
                                      color: accent.$2,
                                      shape: BoxShape.circle,
                                      border: settings.accentKey == accent.$1
                                          ? Border.all(
                                              color: c.textPrimary,
                                              width: 2.5,
                                            )
                                          : Border.all(
                                              color: c.border,
                                              width: 1,
                                            ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: OcSpace.md),
                    SettingsTile(
                      title: s.language,
                      icon: Icons.language_rounded,
                      subtitle: settings.language == 'en'
                          ? 'English'
                          : settings.language == 'pt'
                          ? 'Português (Brasil)'
                          : 'Sistema',
                      trailing: PopupMenuButton<String>(
                        initialValue: settings.language,
                        onSelected: (String v) =>
                            _update((AppSettings st) => st.language = v),
                        itemBuilder: (BuildContext ctx) =>
                            const <PopupMenuEntry<String>>[
                              PopupMenuItem<String>(
                                value: 'system',
                                child: Text('Sistema'),
                              ),
                              PopupMenuItem<String>(
                                value: 'pt',
                                child: Text('Português (Brasil)'),
                              ),
                              PopupMenuItem<String>(
                                value: 'en',
                                child: Text('English'),
                              ),
                            ],
                        icon: const Icon(Icons.expand_more_rounded, size: 20),
                      ),
                    ),
                  ],
                ),

                // ---------------- Modelos ----------------
                _Section(
                  title: s.model,
                  icon: Icons.psychology_outlined,
                  colors: c,
                  children: <Widget>[
                    SettingsTile(
                      title: s.model,
                      icon: Icons.psychology_outlined,
                      subtitle: settings.defaultModel,
                      trailing: const Icon(Icons.expand_more_rounded, size: 20),
                      onTap: () => _editText(
                        context.s.model,
                        settings.defaultModel,
                        (AppSettings st, String v) => st.defaultModel = v,
                      ),
                    ),
                    SettingsTile(
                      title: s.reasoningEffort,
                      icon: Icons.speed_outlined,
                      subtitle: settings.reasoningEffort,
                      trailing: const Icon(Icons.expand_more_rounded, size: 20),
                      onTap: () => _editText(
                        context.s.reasoningEffort,
                        settings.reasoningEffort,
                        (AppSettings st, String v) => st.reasoningEffort = v,
                      ),
                    ),
                    SettingsTile(
                      title: 'Pesquisa na web',
                      icon: Icons.travel_explore_rounded,
                      subtitle:
                          'Ferramenta opcional quando suportada pelo provedor',
                      trailing: Switch(
                        value: settings.webSearchEnabled,
                        onChanged: (bool v) => _update(
                          (AppSettings st) => st.webSearchEnabled = v,
                        ),
                      ),
                    ),
                  ],
                ),

                // ---------------- Provedor externo ----------------
                _Section(
                  title: 'Provedor externo (OpenAI-compatível)',
                  icon: Icons.hub_outlined,
                  colors: c,
                  children: <Widget>[
                    SettingsTile(
                      title: 'Base URL',
                      icon: Icons.link_rounded,
                      subtitle:
                          settings.compatBaseUrl ?? 'https://api.openai.com/v1',
                      onTap: () => _editText(
                        'Base URL',
                        settings.compatBaseUrl ?? 'https://api.openai.com/v1',
                        (AppSettings st, String v) => st.compatBaseUrl = v,
                      ),
                    ),
                    SettingsTile(
                      title: 'Modelo (compat)',
                      icon: Icons.dns_outlined,
                      subtitle: settings.compatModel ?? 'gpt-5-codex',
                      onTap: () => _editText(
                        'Modelo (compat)',
                        settings.compatModel ?? 'gpt-5-codex',
                        (AppSettings st, String v) => st.compatModel = v,
                      ),
                    ),
                    SettingsTile(
                      title: 'Chave de API',
                      icon: Icons.key_rounded,
                      subtitle:
                          (settings.externalProviderKey != null ||
                              settings.compatApiKey != null)
                          ? 'configurada (armazenamento seguro)'
                          : 'não configurada',
                      onTap: () => _editSecret('Chave de API'),
                    ),
                    SettingsTile(
                      title: 'Provedores no config.toml',
                      icon: Icons.list_alt_rounded,
                      subtitle:
                          '${settings.externalProviders.length} provedor(es)',
                      onTap: _showProviders,
                    ),
                  ],
                ),

                // ---------------- GitHub ----------------
                _Section(
                  title: 'GitHub',
                  icon: Icons.code_rounded,
                  colors: c,
                  children: <Widget>[
                    SettingsTile(
                      title: 'Token (GITHUB_TOKEN do ambiente)',
                      icon: Icons.account_circle_outlined,
                      subtitle: settings.githubToken != null
                          ? 'configurado · reinicie o ambiente para aplicar'
                          : 'não configurado',
                      onTap: () => _editSecret('GitHub token'),
                    ),
                  ],
                ),

                // ---------------- Notificações ----------------
                _Section(
                  title: s.notifications,
                  icon: Icons.notifications_none_rounded,
                  colors: c,
                  children: <Widget>[
                    SettingsTile(
                      title: 'Notificar fim de turno',
                      icon: Icons.notifications_outlined,
                      trailing: Switch(
                        value: settings.notifyOnTurnComplete,
                        onChanged: (bool v) => _update(
                          (AppSettings st) => st.notifyOnTurnComplete = v,
                        ),
                      ),
                    ),
                  ],
                ),

                // ---------------- Ambiente ----------------
                _Section(
                  title: s.runtime,
                  icon: Icons.memory_rounded,
                  colors: c,
                  children: <Widget>[
                    SettingsTile(
                      title: s.importCodex,
                      icon: Icons.upload_file_outlined,
                      subtitle: 'tar.gz oficial (musl aarch64) via seletor',
                      onTap: () => _importCodex(),
                    ),
                    SettingsTile(
                      title: s.repairEnvironment,
                      icon: Icons.build_circle_outlined,
                      subtitle: s.repairEnvironmentDone.replaceAll('.', ''),
                      onTap: () => _repairEnvironment(),
                    ),
                  ],
                ),

                // ---------------- Avançado ----------------
                _Section(
                  title: s.advanced,
                  icon: Icons.tune_rounded,
                  colors: c,
                  children: <Widget>[
                    SettingsTile(
                      title: s.exportConfig,
                      icon: Icons.file_download_outlined,
                      subtitle: 'Exporta model_providers + modelo/políticas',
                      onTap: _exportConfig,
                    ),
                    SettingsTile(
                      title: s.importConfig,
                      icon: Icons.file_upload_outlined,
                      subtitle: 'Aplica um .toml exportado (sem segredos)',
                      onTap: _importConfig,
                    ),
                  ],
                ),

                // ---------------- Sobre ----------------
                _Section(
                  title: 'Sobre',
                  icon: Icons.info_outline_rounded,
                  colors: c,
                  children: <Widget>[
                    SettingsTile(
                      title: 'OpenCodex Flutter',
                      subtitle:
                          '$ocAppVersion · UI em Flutter sobre o core oficial do Codex '
                          '(app-server rust-v0.172.0 em proot). MIT.',
                      icon: Icons.info_outline_rounded,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _importCodex() async {
    try {
      final List<PlatformFile> files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: <String>['gz', 'tgz'],
      );
      if (files.isEmpty || files.single.path == null) return;
      final Directory base = await resolveRuntimeBaseDir();
      final RootfsInstaller installer = RootfsInstaller(base);
      await installer.importCodexTarGz(files.single.path!);
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(context.s.importCodexDone)));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Import falhou: $e')));
    }
  }

  Future<void> _exportConfig() async {
    final AppSettings settings = ref.read(settingsProvider);
    final String toml = AppSettingsToml.export(settings);
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: Text(context.s.exportConfig),
        content: SingleChildScrollView(
          child: SelectableText(
            toml,
            style: OcType.mono(brightness: context.oc.brightness, size: 12),
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: toml));
              if (ctx.mounted) Navigator.of(ctx).pop();
            },
            child: const Text('Copiar'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(context.s.close),
          ),
        ],
      ),
    );
  }

  Future<void> _importConfig() async {
    try {
      final List<PlatformFile> files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: <String>['toml', 'txt'],
      );
      if (files.isEmpty || files.single.path == null) return;
      final String content = await File(files.single.path!).readAsString();
      final ConfigImport imported = AppSettingsToml.parse(content);
      if (imported.isEmpty) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Nada para importar no arquivo')),
        );
        return;
      }
      _update((AppSettings st) => imported.applyTo(st));
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Configuração importada')));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Import falhou: $e')));
    }
  }

  Future<void> _repairEnvironment() async {
    try {
      final Directory base = await resolveRuntimeBaseDir();
      final RootfsInstaller installer = RootfsInstaller(base);
      await installer.repairCodeModeHost();
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(context.s.repairEnvironmentDone)));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Reparo falhou: $e')));
    }
  }

  void _update(void Function(AppSettings) mutate) {
    // Clone before mutating: the settings provider only notifies listeners
    // when the instance identity changes (updateShouldNotify uses identical),
    // so mutating in place and reassigning the same object silently broke
    // theme/accent/language propagation (they only applied after a restart)
    // and skipped the app-level persistence listener.
    final AppSettings next = ref.read(settingsProvider).copy();
    mutate(next);
    ref.read(settingsProvider.notifier).state = next;
  }

  Future<void> _editText(
    String title,
    String initial,
    void Function(AppSettings, String) apply,
  ) async {
    final TextEditingController ctrl = TextEditingController(text: initial);
    await showDialog<void>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: Text(title),
        content: TextField(controller: ctrl, autofocus: true),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(context.s.cancel),
          ),
          FilledButton(
            onPressed: () {
              _update((AppSettings st) => apply(st, ctrl.text.trim()));
              Navigator.of(ctx).pop();
            },
            child: Text(context.s.save),
          ),
        ],
      ),
    );
  }

  Future<void> _editSecret(String title) async {
    final TextEditingController ctrl = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: ctrl,
          obscureText: true,
          autofocus: true,
          decoration: InputDecoration(hintText: 'valor secreto'),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(context.s.cancel),
          ),
          FilledButton(
            onPressed: () {
              final String value = ctrl.text.trim();
              _update((AppSettings st) {
                if (title == 'GitHub token') {
                  st.githubToken = value.isEmpty ? null : value;
                } else {
                  st.externalProviderKey = value.isEmpty ? null : value;
                  st.compatApiKey = value.isEmpty ? null : value;
                }
              });
              Navigator.of(ctx).pop();
            },
            child: Text(context.s.save),
          ),
        ],
      ),
    );
  }

  void _showProviders() {
    final AppSettings settings = ref.read(settingsProvider);
    showDialog<void>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('model_providers'),
        content: settings.externalProviders.isEmpty
            ? const Text(
                'Nenhum provedor customizado. A chave externa é injetada via env OPENCODEX_PROVIDER_KEY no config.toml do runtime.',
              )
            : SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    for (final ProviderConfig p in settings.externalProviders)
                      ListTile(
                        dense: true,
                        title: Text(p.name),
                        subtitle: Text('${p.baseUrl} · ${p.model}'),
                      ),
                  ],
                ),
              ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(context.s.close),
          ),
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({
    required this.title,
    required this.colors,
    required this.children,
    this.icon = Icons.settings_outlined,
  });
  final String title;
  final OcColors colors;
  final List<Widget> children;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: OcSpace.md),
      // Material (not a bare DecoratedBox/Container) so the ListTiles inside
      // paint their background and ink splashes on this surface instead of
      // triggering the "ink splashes may be invisible" assertion.
      child: Material(
        color: colors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(OcRadius.lg),
          side: BorderSide(color: colors.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.all(OcSpace.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  OcSpace.sm,
                  OcSpace.xs,
                  OcSpace.sm,
                  OcSpace.sm,
                ),
                child: Row(
                  children: <Widget>[
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: colors.accentContainer,
                        borderRadius: BorderRadius.circular(OcRadius.sm),
                      ),
                      child: Icon(icon, size: 18, color: colors.accent),
                    ),
                    const SizedBox(width: OcSpace.md),
                    Expanded(
                      child: Text(
                        title,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                  ],
                ),
              ),
              Divider(height: 1, color: colors.border),
              const SizedBox(height: OcSpace.xs),
              ...children,
            ],
          ),
        ),
      ),
    );
  }
}

/// Account section: real `account/read` display + ChatGPT logout — the same
/// flow the original SettingsScreen exposes.
class _AccountSection extends ConsumerWidget {
  const _AccountSection({required this.colors});
  final OcColors colors;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppStrings s = context.s;
    final AccountUiState account = ref.watch(accountProvider);
    final String display =
        account.account?.display ?? (account.loggedIn ? 'conectado' : '—');

    return _Section(
      title: s.accountSection,
      icon: Icons.person_outline_rounded,
      colors: colors,
      children: <Widget>[
        SettingsTile(
          title: 'ChatGPT / API key',
          icon: Icons.account_circle_outlined,
          subtitle: display,
          onTap: () => ref.read(accountProvider.notifier).refreshAccount(),
        ),
        SettingsTile(
          title: s.logout,
          icon: Icons.logout_rounded,
          subtitle: s.logoutConfirm,
          onTap: () async {
            final bool? ok = await showDialog<bool>(
              context: context,
              builder: (BuildContext ctx) => AlertDialog(
                title: Text(s.logout),
                content: Text(s.logoutConfirm),
                actions: <Widget>[
                  TextButton(
                    onPressed: () => Navigator.of(ctx).pop(false),
                    child: Text(context.s.cancel),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.of(ctx).pop(true),
                    child: Text(context.s.confirm),
                  ),
                ],
              ),
            );
            if (ok == true) {
              await ref.read(accountProvider.notifier).logout();
            }
          },
        ),
      ],
    );
  }
}
