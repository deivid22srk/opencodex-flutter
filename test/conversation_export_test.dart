import 'package:flutter_test/flutter_test.dart';
import 'package:opencodex/application/session_controller.dart';
import 'package:opencodex/core/codex/wire_types.dart';
import 'package:opencodex/core/config/conversation_export.dart';

void main() {
  final DateTime when = DateTime(2026, 12, 1, 11, 30);

  test('renders each entry kind as Markdown', () {
    final List<ChatEntry> entries = <ChatEntry>[
      ChatEntry(
        id: 'u1',
        kind: ChatEntryKind.user,
        text: 'crie um hello world',
        images: <String>['/root/workspace/.oc-attachments/a.png'],
      ),
      ChatEntry(id: 'r1', kind: ChatEntryKind.reasoning, text: 'pensando...'),
      ChatEntry(
        id: 'c1',
        kind: ChatEntryKind.command,
        text: 'echo hi',
        output: 'hi\n',
      ),
      ChatEntry(
        id: 'f1',
        kind: ChatEntryKind.fileChange,
        changes: <FileChangeEntry>[
          FileChangeEntry(path: 'main.dart', status: 'created'),
        ],
      ),
      ChatEntry(id: 'a1', kind: ChatEntryKind.agent, text: 'Pronto!'),
      ChatEntry(id: 'n1', kind: ChatEntryKind.notice, text: 'compactado'),
    ];

    final String md = exportConversationMarkdown(
      entries,
      threadTitle: 'Hello',
      exportedAt: when,
    );

    expect(md, startsWith('# Hello'));
    expect(md, contains('## Usuário'));
    expect(md, contains('a.png'));
    expect(md, contains('```bash'));
    expect(md, contains('hi'));
    expect(md, contains('main.dart (created)'));
    expect(md, contains('<details>'));
    expect(md, contains('## Agente'));
    expect(md, contains('> compactado'));
    expect(md, endsWith('\n'));
  });

  test('streaming placeholders and empty bubbles are skipped', () {
    final String md = exportConversationMarkdown(<ChatEntry>[
      ChatEntry(
        id: 's1',
        kind: ChatEntryKind.agent,
        text: 'parcial',
        streaming: true,
      ),
      ChatEntry(id: 'e1', kind: ChatEntryKind.agent, text: '   '),
    ], exportedAt: when);
    expect(md, isNot(contains('parcial')));
    expect(md, contains('OpenCodex conversation'));
  });

  test('empty conversation still yields a valid header', () {
    final String md = exportConversationMarkdown(
      const <ChatEntry>[],
      exportedAt: when,
    );
    expect(md, contains('OpenCodex conversation'));
    expect(md, contains('01/12/2026 11:30'));
  });
}
