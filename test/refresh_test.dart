import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tvflow/core/hlc.dart';
import 'package:tvflow/data/catalog_service.dart';
import 'package:tvflow/data/database/schema.dart';
import 'package:tvflow/data/repository.dart';
import 'package:tvflow/data/sources/models.dart';

void main() {
  test('an Xtream update loads every section, and copes with a provider that refuses a second request', () async {
    var busy = 0;
    var refused = 0;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((r) async {
      final a = r.uri.queryParameters['action'];
      if (a == null) {
        r.response.write(jsonEncode({'user_info': {'auth': 1, 'status': 'Active'}}));
      } else if (busy > 0 && a.contains('vod')) {
        refused++;
        r.response.statusCode = 403;
      } else {
        busy++;
        await Future<void>.delayed(const Duration(milliseconds: 100));
        busy--;
        r.response.write(jsonEncode(a.endsWith('categories')
            ? [{'category_id': '1', 'category_name': 'US | A'}]
            : [{'stream_id': 1, 'series_id': 1, 'name': 'one', 'category_id': '1'}]));
      }
      await r.response.close();
    });
    final db = AppDatabase.memory();
    final repo = Repository(db, Hlc('t'));
    final catalog = CatalogService(repo, userAgent: () => 'test');
    final s = await repo.saveSource(
        name: 'x', kind: SourceKind.xtream, server: 'http://127.0.0.1:${server.port}', username: 'u', password: 'p');
    for (var run = 0; run < 2; run++) {
      final r = await catalog.refresh(s, withEpg: false);
      expect(r.error, isNull);
      expect([r.live, r.movies, r.series], [1, 1, 1]);
      expect(r.warnings, isEmpty);
    }
    expect(refused, greaterThan(0));
    catalog.dispose();
    await db.close();
    await server.close(force: true);
  });
}
