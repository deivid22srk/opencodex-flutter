import 'package:flutter_test/flutter_test.dart';
import 'package:opencodex/core/codex/wire_types.dart';

void main() {
  group('extractFeatures (experimentalFeature/list)', () {
    test('parses name/enabled/stage/display fields', () {
      final List<ExperimentalFeature> features = extractFeatures(
        <String, dynamic>{
          'data': <dynamic>[
            <String, dynamic>{
              'name': 'apps',
              'enabled': true,
              'defaultEnabled': true,
              'stage': 'stable',
              'displayName': 'Apps',
              'description': 'Enable apps',
            },
            <String, dynamic>{
              'name': 'async_compaction',
              'enabled': false,
              'defaultEnabled': false,
              'stage': 'experimental',
            },
          ],
        },
      );
      expect(features, hasLength(2));
      expect(features.first.name, 'apps');
      expect(features.first.enabled, isTrue);
      expect(features.first.label, 'Apps');
      expect(features.last.label, 'async_compaction');
      expect(features.last.enabled, isFalse);
    });

    test('skips entries without a name and tolerates missing data', () {
      expect(
        extractFeatures(<String, dynamic>{
          'data': <dynamic>[
            <String, dynamic>{'enabled': true},
          ],
        }),
        isEmpty,
      );
      expect(extractFeatures(const <String, dynamic>{}), isEmpty);
    });
  });
}
