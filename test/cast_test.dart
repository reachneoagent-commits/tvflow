import 'package:flutter_test/flutter_test.dart';
import 'package:tvflow/cast/cast_backends.dart';
import 'package:tvflow/cast/cast_discovery.dart';
import 'package:tvflow/cast/chromecast.dart';

void main() {
  CastFrame frame(String title) => CastFrame(from: 'a', to: 'b', namespace: 'n', payload: {'type': 'X', 'title': title});

  test('Chromecast messages survive arriving split up or several at once', () {
    final titles = ['short', 'é' * 40000, 'last'];
    final bytes = [for (final t in titles) ...frame(t).encode()];
    for (final size in [1, 7, 1000, bytes.length]) {
      if (size == 1 && bytes.length > 100000) continue;
      final r = CastFrameReader();
      final got = <String>[];
      for (var i = 0; i < bytes.length; i += size) {
        got.addAll(r.add(bytes.sublist(i, (i + size).clamp(0, bytes.length))).map((m) => m.payload['title'] as String));
      }
      expect(got, titles, reason: 'in pieces of $size');
    }
    final r = CastFrameReader();
    expect([for (final b in frame('byte by byte').encode()) ...r.add([b])].single.payload['title'], 'byte by byte');
  });

  test('a live channel is offered to a Chromecast as HLS first, films and smart TVs get the original', () {
    const cc = CastKind.chromecast;
    expect(castUrls('http://h:8080/live/u/p/12.ts', live: true, kind: cc),
        ['http://h:8080/live/u/p/12.m3u8', 'http://h:8080/live/u/p/12.ts']);
    expect(castUrls('http://h/u/p/12', live: true, kind: cc).first, 'http://h/live/u/p/12.m3u8');
    expect(castUrls('http://h/some/list.m3u8', live: true, kind: cc), ['http://h/some/list.m3u8']);
    expect(castUrls('http://h/movie/u/p/12.mp4', live: false, kind: cc), ['http://h/movie/u/p/12.mp4']);
    expect(castUrls('http://h/live/u/p/12.ts', live: true, kind: CastKind.dlna), ['http://h/live/u/p/12.ts']);
  });

  test('TVs are remembered, and only home addresses are searched', () {
    final t = CastTarget(id: 'x', name: 'TV', kind: CastKind.dlna, host: '192.168.1.2', port: 9197, controlUrl: 'http://c');
    expect(CastTarget.fromJson(t.toJson())!.toJson(), t.toJson());
    expect(CastTarget.fromJson({'id': 1}), isNull);
    expect(CastDiscovery.isHomeAddress('192.168.4.33'), isTrue);
    expect(CastDiscovery.isHomeAddress('100.100.1.2'), isFalse); // Tailscale
    expect(CastDiscovery.isHomeAddress('8.8.8.8'), isFalse);
    expect(CastDiscovery.nearby('192.168.4.33').length, 253);
  });
}
