/// Incremental newline parser for the app-server JSONL stream — faithful Dart
/// port of `JsonLineParser.kt`. A single JSON document can be delivered in
/// many chunks and several documents can arrive in one chunk; this parser
/// keeps an explicit per-line buffer with a hard size cap and is pure Dart,
/// so it is unit-testable with fragmented/oversized input.
library;

class JsonLineParser {
  JsonLineParser({this.maxLineLength = defaultMaxLineLength});

  static const int defaultMaxLineLength = 4 * 1024 * 1024;

  final int maxLineLength;
  final StringBuffer _buffer = StringBuffer();
  bool _discarded = false;

  /// Number of oversized/corrupt lines dropped so far.
  int discardedLines = 0;

  /// Feeds an arbitrary chunk and returns every complete line found in it.
  List<String> feed(String chunk) {
    final List<String> lines = <String>[];
    int start = 0;
    while (start < chunk.length) {
      final int newline = chunk.indexOf('\n', start);
      if (newline < 0) {
        _append(chunk.substring(start));
        break;
      }
      _append(chunk.substring(start, newline));
      lines.add(_takeLine());
      start = newline + 1;
    }
    return lines;
  }

  /// Emits a trailing line that arrived without a terminating newline.
  List<String> flush() {
    if (_buffer.isEmpty && !_discarded) return const <String>[];
    return <String>[_takeLine()];
  }

  void _append(String part) {
    if (_discarded) return;
    if (_buffer.length + part.length > maxLineLength) {
      // A malformed/giant line must never grow without bound: drop until the
      // next newline.
      _buffer.clear();
      _discarded = true;
      discardedLines++;
    } else {
      _buffer.write(part);
    }
  }

  String _takeLine() {
    final String line;
    if (_discarded) {
      _discarded = false;
      line = '';
    } else {
      // JSON tolerates surrounding whitespace; strip CR from CRLF.
      line = _buffer.toString().trim();
    }
    _buffer.clear();
    return line;
  }
}
