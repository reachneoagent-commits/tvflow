import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tvflow/core/hlc.dart';
import 'package:tvflow/data/catalog_service.dart';
import 'package:tvflow/data/database/schema.dart';
import 'package:tvflow/data/repository.dart';
import 'package:tvflow/data/sources/models.dart';
import 'package:tvflow/ui/player/player_session.dart';

void main() {
  test('an edited playlist takes the new list even when it is much smaller, and leaves nothing old behind', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((r) async {
      final n = r.uri.path == '/big.m3u' ? 100 : 3;
      r.response.write('#EXTM3U\n${[for (var i = 0; i < n; i++) '#EXTINF:-1,Ch $i\nhttp://x/${r.uri.path}/$i.ts'].join('\n')}');
      await r.response.close();
    });
    final base = 'http://127.0.0.1:${server.port}';
    final db = AppDatabase.memory();
    final repo = Repository(db, Hlc('t'));
    final catalog = CatalogService(repo, userAgent: () => 'test');
    var s = await repo.saveSource(name: 'x', kind: SourceKind.m3u, url: '$base/big.m3u');
    expect((await catalog.refresh(s, withEpg: false)).live, 100);
    await repo.cachePut('vod_info:${s.id}:1', jsonEncode({}));

    s = await repo.saveSource(id: s.id, name: 'x', kind: SourceKind.m3u, url: '$base/small.m3u');
    // Without the edit being announced, a list this much smaller is taken for a provider hiccup.
    expect((await catalog.refresh(s, withEpg: false)).warnings, isNotEmpty);
    await repo.connectionChanged(s.id);
    expect(await repo.cacheGet('vod_info:${s.id}:1'), isNull);
    final r = await catalog.refresh(s, withEpg: false);
    expect(r.warnings, isEmpty);
    expect(await repo.count(BrowseQuery(sourceId: s.id, type: ContentType.live)), 3);
    catalog.dispose();
    await db.close();
    await server.close(force: true);
  });

  test('a new Stalker login is used at once', () async {
    final db = AppDatabase.memory();
    final repo = Repository(db, Hlc('t'));
    final catalog = CatalogService(repo, userAgent: () => 'test');
    final a = await repo.saveSource(name: 'x', kind: SourceKind.stalker, server: 'http://a/c/', mac: '00:1A:79:00:00:01');
    final first = catalog.stalker(a);
    expect(catalog.stalker(a), same(first));
    final b = await repo.saveSource(id: a.id, name: 'x', kind: SourceKind.stalker, server: 'http://a/c/', mac: '00:1A:79:00:00:02');
    expect(catalog.stalker(b).mac, '00:1A:79:00:00:02');
    catalog.dispose();
    await db.close();
  });

  test('a film cut off halfway is not taken as finished', () {
    const film = Duration(minutes: 100);
    expect(endedEarly(const Duration(minutes: 40), film), isTrue);
    expect(endedEarly(const Duration(minutes: 97), film), isFalse);
    expect(endedEarly(film, film), isFalse);
    expect(endedEarly(const Duration(minutes: 3), Duration.zero), isFalse); // length unknown
  });
}
