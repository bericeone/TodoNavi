import 'dart:async';
import 'dart:convert';

/// A single decoded Server-Sent Event frame.
class SseEvent {
  const SseEvent({
    this.event,
    this.id,
    required this.data,
  });

  final String? event;
  final String? id;
  final String data;

  bool get isDone => data.trim() == '[DONE]';
}

/// Standards-compliant incremental SSE parser for OpenAI/DeepSeek streaming.
///
/// Correctly handles:
/// - Arbitrary chunk splits (including mid-UTF-8 multi-byte CJK runes)
/// - Both CRLF (`\r\n`) and LF (`\n`) line endings
/// - Multi-line `data:` fields joined with `\n`
/// - Comment lines starting with `:`
/// - `[DONE]` terminal markers
class SseParser {
  const SseParser();

  Stream<SseEvent> parse(Stream<List<int>> byteStream) async* {
    final textStream = utf8.decoder.bind(byteStream);
    final lineBuffer = StringBuffer();
    final dataLines = <String>[];
    String? eventType;
    String? eventId;
    var pendingCarriageReturn = false;

    SseEvent? flushEvent() {
      if (dataLines.isEmpty) {
        eventType = null;
        eventId = null;
        return null;
      }
      final event = SseEvent(
        event: eventType,
        id: eventId,
        data: dataLines.join('\n'),
      );
      dataLines.clear();
      eventType = null;
      eventId = null;
      return event;
    }

    SseEvent? handleLine(String line) {
      if (line.isEmpty) {
        return flushEvent();
      }
      if (line.startsWith(':')) {
        // SSE comment / keep-alive line.
        return null;
      }
      final colon = line.indexOf(':');
      final String field;
      String value;
      if (colon == -1) {
        field = line;
        value = '';
      } else {
        field = line.substring(0, colon);
        value = line.substring(colon + 1);
        if (value.startsWith(' ')) value = value.substring(1);
      }
      switch (field) {
        case 'data':
          dataLines.add(value);
        case 'event':
          eventType = value;
        case 'id':
          eventId = value;
      }
      return null;
    }

    await for (final chunk in textStream) {
      for (var i = 0; i < chunk.length; i++) {
        final codeUnit = chunk.codeUnitAt(i);
        if (pendingCarriageReturn) {
          pendingCarriageReturn = false;
          if (codeUnit == 0x0A) {
            // Pair of \r\n; line was already emitted on \r.
            continue;
          }
        }
        if (codeUnit == 0x0D) {
          pendingCarriageReturn = true;
          final event = handleLine(lineBuffer.toString());
          lineBuffer.clear();
          if (event != null) yield event;
        } else if (codeUnit == 0x0A) {
          final event = handleLine(lineBuffer.toString());
          lineBuffer.clear();
          if (event != null) yield event;
        } else {
          lineBuffer.writeCharCode(codeUnit);
        }
      }
    }

    if (lineBuffer.isNotEmpty) {
      final event = handleLine(lineBuffer.toString());
      lineBuffer.clear();
      if (event != null) yield event;
    }
    final trailing = flushEvent();
    if (trailing != null) yield trailing;
  }
}
