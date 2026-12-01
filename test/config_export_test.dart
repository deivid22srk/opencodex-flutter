import 'package:flutter_test/flutter_test.dart';
import 'package:opencodex/core/config/app_settings.dart';
import 'package:opencodex/core/config/config_export.dart';

void main() {
  group('AppSettingsToml export/parse round-trip', () {
    final AppSettings settings = AppSettings(
      defaultModel: 'gpt-5-codex',
      reasoningEffort: 'high',
      approvalPolicy: 'never',
      sandboxMode: 'workspace-write',
      webSearchEnabled: true,
      externalProviders: <ProviderConfig>[
        ProviderConfig(
          id: 'openrouter',
          name: 'OpenRouter',
          baseUrl: 'https://openrouter.ai/api/v1',
          model: 'x',
          requiresOpenAiAuth: true,
        ),
      ],
    );

    test('exports managed keys and never a secret', () {
      final String toml = AppSettingsToml.export(settings);
      expect(toml, contains('model = "gpt-5-codex"'));
      expect(toml, contains('model_reasoning_effort = "high"'));
      expect(toml, contains('approval_policy = "never"'));
      expect(toml, contains('sandbox_mode = "workspace-write"'));
      expect(toml, contains('web_search = true'));
      expect(toml, contains('[model_providers.openrouter]'));
      expect(toml.toLowerCase(), isNot(contains('api_key')));
      expect(toml.toLowerCase(), isNot(contains('token')));
    });

    test('parses back to the same fields', () {
      final ConfigImport parsed = AppSettingsToml.parse(
        AppSettingsToml.export(settings),
      );
      expect(parsed.model, 'gpt-5-codex');
      expect(parsed.effort, 'high');
      expect(parsed.approvalPolicy, 'never');
      expect(parsed.sandboxMode, 'workspace-write');
      expect(parsed.webSearch, isTrue);
      expect(parsed.providers.single.id, 'openrouter');
      expect(parsed.providers.single.requiresOpenAiAuth, isTrue);
    });

    test('applyTo merges without touching unrelated fields', () {
      final AppSettings base = AppSettings(
        defaultModel: 'old',
        reasoningEffort: 'low',
        accentKey: 'Ember',
      );
      final AppSettings merged = AppSettingsToml.parse(
        AppSettingsToml.export(settings),
      ).applyTo(base);
      expect(merged.defaultModel, 'gpt-5-codex');
      expect(merged.reasoningEffort, 'high');
      expect(merged.accentKey, 'Ember');
    });

    test('comments and unknown keys are ignored', () {
      final ConfigImport parsed = AppSettingsToml.parse(
        '# comment\nmodel = "x" # inline\nunknown_key = 1\n',
      );
      expect(parsed.model, 'x');
      expect(parsed.effort, isNull);
    });

    test('empty input yields an empty import', () {
      expect(AppSettingsToml.parse('').isEmpty, isTrue);
      expect(AppSettingsToml.parse('   \n # only comments\n').isEmpty, isTrue);
    });
  });
}
