/// Unified diff parsing and application — used by the diff viewer, the host
/// tools (`apply_patch`) and the " desfazer alterações" snapshot flow.
library;

class DiffHunk {
  DiffHunk({
    required this.oldStart,
    required this.oldCount,
    required this.newStart,
    required this.newCount,
    required this.lines,
  });

  final int oldStart;
  final int oldCount;
  final int newStart;
  final int newCount;
  final List<DiffLine> lines;
}

class DiffLine {
  DiffLine({required this.kind, required this.text});
  final DiffLineKind kind;
  final String text;
}

enum DiffLineKind { context, add, remove, meta }

class FileDiff {
  FileDiff({
    required this.oldPath,
    required this.newPath,
    required this.hunks,
    this.created = false,
    this.deleted = false,
  });

  final String oldPath;
  final String newPath;
  final List<DiffHunk> hunks;
  final bool created;
  final bool deleted;

  String get displayPath {
    if (newPath == '/dev/null') return oldPath;
    return newPath;
  }
}

/// Parses a standard unified diff (git style, `---`/`+++` headers).
List<FileDiff> parseUnifiedDiff(String diff) {
  final List<FileDiff> files = <FileDiff>[];
  final List<String> lines = diff.split('\n');
  int i = 0;
  while (i < lines.length) {
    final String line = lines[i];
    if (line.startsWith('--- ')) {
      final String oldPath = _stripPath(line);
      String newPath = oldPath;
      bool created = false;
      bool deleted = false;
      if (i + 1 < lines.length && lines[i + 1].startsWith('+++ ')) {
        newPath = _stripPath(lines[i + 1]);
        i += 2;
      } else {
        i += 1;
      }
      created = oldPath == '/dev/null';
      deleted = newPath == '/dev/null';
      final List<DiffHunk> hunks = <DiffHunk>[];
      while (i < lines.length && lines[i].startsWith('@@')) {
        final RegExpMatch? m = RegExp(
          r'@@ -(\d+)(?:,(\d+))? \+(\d+)(?:,(\d+))? @@',
        ).firstMatch(lines[i]);
        i++;
        if (m == null) continue;
        final int oldStart = int.parse(m.group(1)!);
        final int oldCount = int.tryParse(m.group(2) ?? '1') ?? 1;
        final int newStart = int.parse(m.group(3)!);
        final int newCount = int.tryParse(m.group(4) ?? '1') ?? 1;
        final List<DiffLine> hunkLines = <DiffLine>[];
        while (i < lines.length &&
            hunkLines.length < oldCount + newCount &&
            !lines[i].startsWith('@@') &&
            !lines[i].startsWith('--- ') &&
            !lines[i].startsWith('diff ')) {
          final String l = lines[i];
          if (l.startsWith('+')) {
            hunkLines.add(
              DiffLine(kind: DiffLineKind.add, text: l.substring(1)),
            );
          } else if (l.startsWith('-')) {
            hunkLines.add(
              DiffLine(kind: DiffLineKind.remove, text: l.substring(1)),
            );
          } else if (l.startsWith(' ') || l.isEmpty) {
            hunkLines.add(
              DiffLine(
                kind: DiffLineKind.context,
                text: l.startsWith(' ') ? l.substring(1) : l,
              ),
            );
          } else {
            break;
          }
          i++;
        }
        hunks.add(
          DiffHunk(
            oldStart: oldStart,
            oldCount: oldCount,
            newStart: newStart,
            newCount: newCount,
            lines: hunkLines,
          ),
        );
      }
      files.add(
        FileDiff(
          oldPath: oldPath,
          newPath: newPath,
          hunks: hunks,
          created: created,
          deleted: deleted,
        ),
      );
    } else {
      i++;
    }
  }
  return files;
}

String _stripPath(String header) {
  String p = header.substring(4).trim();
  // strip git timestamps after tab
  final int tab = p.indexOf('\t');
  if (tab > 0) p = p.substring(0, tab);
  // strip a/ b/ prefixes
  if (p.startsWith('a/') || p.startsWith('b/')) p = p.substring(2);
  return p;
}

/// Applies [hunks] to [content], returning the new text.
/// Throws [StateError] when the context does not match.
String applyHunks(String content, List<DiffHunk> hunks) {
  final List<String> src = content.split('\n');
  final List<String> out = <String>[];
  int srcIndex = 0;

  for (final DiffHunk h in hunks) {
    final int hunkOldStart = h.oldStart - 1; // 0-based
    // Copy context before the hunk.
    while (srcIndex < hunkOldStart && srcIndex < src.length) {
      out.add(src[srcIndex]);
      srcIndex++;
    }
    // Verify context lines then apply.
    final List<DiffLine> lines = h.lines;
    int read = srcIndex;
    for (final DiffLine l in lines) {
      if (l.kind == DiffLineKind.remove || l.kind == DiffLineKind.context) {
        if (read >= src.length || src[read] != l.text) {
          // Tolerate a trailing-newline mismatch on the last line.
          final bool lastLine = read == src.length - 1;
          if (!(lastLine && src[read] == l.text)) {
            throw StateError(
              'Contexto não corresponde em ${h.oldStart}: "${l.text}"',
            );
          }
        }
        if (l.kind == DiffLineKind.context) {
          out.add(src[read]);
        }
        read++;
      } else if (l.kind == DiffLineKind.add) {
        out.add(l.text);
      }
    }
    srcIndex = read;
  }

  while (srcIndex < src.length) {
    out.add(src[srcIndex]);
    srcIndex++;
  }
  return out.join('\n');
}

/// Convenience: applies a full parsed diff over a filesystem rooted at [base].
/// Returns the list of changed absolute paths.
Future<List<String>> applyFileDiffs(
  List<FileDiff> diffs,
  String base,
  Future<String> Function(String path) read,
  Future<void> Function(String path, String content) write,
  Future<void> Function(String path) delete,
) async {
  final List<String> changed = <String>[];
  for (final FileDiff d in diffs) {
    final String path = d.displayPath;
    if (d.deleted) {
      await delete(path);
      changed.add(path);
      continue;
    }
    final String original = d.created ? '' : await read(path);
    final String updated = applyHunks(original, d.hunks);
    await write(path, updated);
    changed.add(path);
  }
  return changed;
}
