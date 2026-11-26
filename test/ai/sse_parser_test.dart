import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:life_manager/ai/providers/sse_parser.dart';

void main() {
  const parser = SseParser();

  test('handles arbitrary byte splits including multi-byte Chinese UTF-8', () async {
    const payload =
        'data: {"text":"今天先做核心任务"}\r\n\r\n'
        ': keep-alive comment\r\n'
        'data: {"text":"再复盘日历"}\n\n'
        'data: [DONE]\n\n';
    final bytes = utf8.encode(payload);
    // Split every 2 bytes so 3-byte Chinese UTF-8 sequences are split mid-rune.
    final chunks = <List<int>>[];
    for (var i = 0; i < bytes.length; i += 2) {
      chunks.add(bytes.sublist(i, (i + 2).clamp(0, bytes.length)));
    }

    final events = await parser.parse(Stream.fromIterable(chunks)).toList();
    expect(events, hasLength(3));
    expect(events[0].data, '{"text":"今天先做核心任务"}');
    expect(events[1].data, '{"text":"再复盘日历"}');
    expect(events[2].isDone, isTrue);
  });

  test('joins multi-line data fields and preserves event/id metadata', () async {
    const payload =
        'event: message\n'
        'id: 42\n'
        'data: line1\n'
        'data: line2\n\n';
    final events = await parser
        .parse(Stream.value(utf8.encode(payload)))
        .toList();
    expect(events, hasLength(1));
    expect(events.single.event, 'message');
    expect(events.single.id, '42');
    expect(events.single.data, 'line1\nline2');
  });

  test('flushes trailing event without final blank line', () async {
    const payload = 'data: {"partial":true}';
    final events = await parser
        .parse(Stream.value(utf8.encode(payload)))
        .toList();
    expect(events, hasLength(1));
    expect(events.single.data, '{"partial":true}');
  });
}
