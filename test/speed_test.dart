import 'package:flutter_test/flutter_test.dart';
import 'package:tvflow/core/hlc.dart';
import 'package:tvflow/data/database/schema.dart';
import 'package:tvflow/data/repository.dart';
import 'package:tvflow/data/sources/models.dart';

void main() {
  late AppDatabase db;
  late Repository repo;

  setUp(() async {
    db = AppDatabase.memory();
    repo = Repository(db, Hlc('t'));
    await repo.replaceCatalog(
        's',
        ImportBatch(ContentType.live, [
          ImportedCategory('1', 'USA | Houston'),
          ImportedCategory('2', 'News'),
        ], [
          ImportedItem(type: ContentType.live, id: 'a', name: 'KHOU 11', categoryId: '1'),
          ImportedItem(type: ContentType.live, id: 'b', name: 'Houston Life', categoryId: '2'),
          ImportedItem(type: ContentType.live, id: 'c', name: 'World', categoryId: '2'),
        ]));
  });
  tearDown(() => db.close());

  Future<List<String>> found(BrowseQuery q) async => [for (final i in await repo.browse(q)) i.id];

  test('search matches title or category name, A-Z', () async {
    final r = await repo.searchAll('s', 'houston');
    expect([for (final i in r[ContentType.live]!) i.id], ['b', 'a']);
  });

  test('hidden titles and categories stay out of lists and counts', () async {
    const q = BrowseQuery(sourceId: 's', type: ContentType.live);
    await repo.setHidden('s', ContentType.live, 'item', 'c', true);
    expect(await found(q), ['a', 'b']);
    await repo.setHidden('s', ContentType.live, 'category', '1', true);
    expect(await found(q), ['b']);
    expect(await repo.count(q), 1);
    expect(await repo.categoryCounts('s', ContentType.live), {'2': 1});
  });

  test('favourites filter, favourites first, and updating hearts in place', () async {
    final shown = await repo.browse(const BrowseQuery(sourceId: 's', type: ContentType.live));
    await repo.toggleFavorite('s', ContentType.live, 'c');
    await repo.markFavorites('s', shown);
    expect([for (final i in shown) if (i.isFavorite) i.id], ['c']);
    expect(await found(const BrowseQuery(sourceId: 's', type: ContentType.live, favoritesOnly: true)), ['c']);
    expect(await found(const BrowseQuery(sourceId: 's', type: ContentType.live, favoritesFirst: true)), ['c', 'a', 'b']);
  });

  test('history keeps only the newest entries; saves while playing stay quiet', () async {
    final changes = <String>[];
    final sub = repo.userChanges.stream.listen(changes.add);
    final keep = Repository.historyKeep['live']!;
    for (var i = 0; i < keep + 5; i++) {
      await repo.recordWatch(sourceId: 's', type: 'live', itemId: 'x$i', name: 'x$i', notify: false);
      await Future<void>.delayed(const Duration(milliseconds: 2));
    }
    await Future<void>.delayed(Duration.zero);
    expect(changes, isEmpty);
    await repo.recordWatch(sourceId: 's', type: 'live', itemId: 'last', name: 'last');
    final rows = await repo.recent('s', 'live', limit: 1000);
    expect(rows.length, keep);
    expect(rows.first.itemId, 'last');
    expect(rows.any((r) => r.itemId == 'x0'), isFalse);
    await sub.cancel();
  });
}
