/// SSE (server-sent events) parser for streaming chat completions.
/// Pure Dart and unit-testable: feed chunks, get complete event payloads.
library;

class SseParser {
  final StringBuffer _buffer = StringBuffer();

  /// Feeds a chunk and returns every complete SSE event (blocks separated by
  /// a blank line), each already reduced to its `data:` payload lines.
  List<String> feed(String chunk) {
    _buffer.write(chunk);
    final List<String> events = <String>[];
    String text = _buffer.toString();
    int idx;
    while ((idx = text.indexOf('\n\n')) >= 0) {
      final String block = text.substring(0, idx);
      text = text.substring(idx + 2);
      final List<String> payload = <String>[];
      for (final String line in block.split('\n')) {
        final String l = line.trimLeft();
        if (l.startsWith('data:')) {
          payload.add(l.substring(5).trim());
        } else if (l.startsWith(':')) {
          continue; // comment/keepalive
        }
      }
      if (payload.isNotEmpty) events.add(payload.join('\n'));
    }
    _buffer
      ..clear()
      ..write(text);
    return events;
  }

  /// Flushes a trailing event at stream close (best effort).
  List<String> flush() {
    final String text = _buffer.toString();
    _buffer.clear();
    if (text.trim().isEmpty) return const <String>[];
    final List<String> payload = <String>[];
    for (final String line in text.split('\n')) {
      final String l = line.trimLeft();
      if (l.startsWith('data:')) payload.add(l.substring(5).trim());
    }
    return payload.isEmpty ? const <String>[] : <String>[payload.join('\n')];
  }
}
