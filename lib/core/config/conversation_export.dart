/// Conversation export: turns the in-memory chat timeline into shareable
/// Markdown. Pure on purpose (no Flutter) so it is unit tested directly.
library;

import '../../application/session_controller.dart';
import '../codex/wire_types.dart';

/// Renders [entries] as a Markdown transcript. Empty bubbles and streaming
/// placeholders are skipped; commands and file changes are summarised.
String exportConversationMarkdown(
  List<ChatEntry> entries, {
  String? threadTitle,
  DateTime? exportedAt,
}) {
  final StringBuffer out = StringBuffer();
  final String title = (threadTitle?.trim().isNotEmpty ?? false)
      ? threadTitle!.trim()
      : 'OpenCodex conversation';
  out.writeln('# $title');
  out.writeln();
  out.writeln(
    '_Exportado em ${_fmtDate(exportedAt ?? DateTime.now())} · '
    'OpenCodex Flutter_',
  );
  out.writeln();

  for (final ChatEntry e in entries) {
    if (e.streaming) continue;
    switch (e.kind) {
      case ChatEntryKind.user:
        if (e.text.trim().isEmpty && e.images.isEmpty) continue;
        out.writeln('## Usuário');
        if (e.images.isNotEmpty) {
          final String names = e.images
              .map((String p) => p.split('/').last)
              .join(', ');
          out.writeln('_Anexos: ${names}_');
          out.writeln();
        }
        if (e.text.trim().isNotEmpty) {
          out.writeln(e.text.trim());
          out.writeln();
        }
      case ChatEntryKind.agent:
        if (e.text.trim().isEmpty) continue;
        out.writeln('## Agente');
        out.writeln();
        out.writeln(e.text.trim());
        out.writeln();
      case ChatEntryKind.reasoning:
        if (e.text.trim().isEmpty) continue;
        out
          ..writeln('<details><summary>Raciocínio</summary>')
          ..writeln()
          ..writeln(e.text.trim())
          ..writeln()
          ..writeln('</details>')
          ..writeln();
      case ChatEntryKind.command:
        if (e.text.trim().isEmpty) continue;
        out
          ..writeln('```bash')
          ..writeln('# ${e.text.trim()}');
        final String output = e.output?.trim() ?? '';
        if (output.isNotEmpty) out.writeln(output);
        out
          ..writeln('```')
          ..writeln();
      case ChatEntryKind.fileChange:
        final List<String> files = e.changes
            .map(
              (FileChangeEntry c) =>
                  '- ${c.path ?? '(arquivo)'} (${c.status ?? 'alterado'})',
            )
            .toList();
        if (files.isEmpty) continue;
        out
          ..writeln('**Alterações de arquivo**')
          ..writeln()
          ..writeln(files.join('\n'))
          ..writeln();
      case ChatEntryKind.notice:
        if (e.text.trim().isEmpty) continue;
        out
          ..writeln('> ${e.text.trim()}')
          ..writeln();
    }
  }

  return '${out.toString().trimRight()}\n';
}

String _fmtDate(DateTime d) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(d.day)}/${two(d.month)}/${d.year} ${two(d.hour)}:${two(d.minute)}';
}
