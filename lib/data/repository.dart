import '../core/regions.dart';
import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../core/hlc.dart';
import '../core/text.dart';
import 'database/schema.dart';
import 'sources/models.dart';
import 'sync/sync_engine.dart';

/// Sort modes offered in the browse toolbar (mirrors the reference app).
enum SortMode {
  defaultOrder('default', 'Default'),
  az('az', 'A-Z'),
  za('za', 'Z-A'),
  addedNewest('added_newest', 'Recently added (newest first)'),
  addedOldest('added_oldest', 'Recently added (oldest first)'),
  releaseNewest('release_newest', 'Release date (newest first)'),
  releaseOldest('release_oldest', 'Release date (oldest first)'),
  ratingHighest('rating_highest', 'Rating (highest first)'),
  ratingLowest('rating_lowest', 'Rating (lowest first)');

  const SortMode(this.key, this.label);
  final String key;
  final String label;

  static SortMode of(String? k) =>
      values.firstWhere((e) => e.key == k, orElse: () => defaultOrder);

  String get short => switch (this) {
        az => 'AZ',
        za => 'ZA',
        defaultOrder => '',
        _ => '',
      };
}

/// A catalogue entry as shown in the UI.
class ItemView {
  ItemView({
    required this.sourceId,
    required this.type,
    required this.id,
    required this.name,
    required this.categoryId,
    this.icon,
    this.lang,
    this.rating,
    this.year,
    this.added = 0,
    this.epgId,
    this.tmdbId,
    this.archiveDays = 0,
    this.ext,
    this.url,
    this.plot,
    this.extra,
    this.releaseDate,
    this.isFavorite = false,
  });

  final String sourceId;
  final ContentType type;
  final String id;
  final String name;
  final String categoryId;
  final String? icon;
  final String? lang;
  final double? rating;
  final int? year;
  final int added;
  final String? epgId;
  final int? tmdbId;
  final int archiveDays;
  final String? ext;
  final String? url;
  final String? plot;
  final Map<String, dynamic>? extra;
  final String? releaseDate;
  bool isFavorite;

  String get key => '${type.key}:$id';

  /// 0..5 stars
  double? get stars => rating == null ? null : (rating! / 2).clamp(0, 5);

  static ItemView fromRow(QueryRow r) {
    final extra = r.readNullable<String>('extra');
    return ItemView(
      sourceId: r.read<String>('source_id'),
      type: ContentType.of(r.read<String>('type')),
      id: r.read<String>('id'),
      name: r.read<String>('name'),
      categoryId: r.read<String>('category_id'),
      icon: r.readNullable<String>('icon'),
      lang: r.readNullable<String>('lang'),
      rating: r.readNullable<double>('rating'),
      year: r.readNullable<int>('year'),
      added: r.read<int>('added'),
      epgId: r.readNullable<String>('epg_id'),
      tmdbId: r.readNullable<int>('tmdb_id'),
      archiveDays: r.read<int>('archive_days'),
      ext: r.readNullable<String>('ext'),
      url: r.readNullable<String>('url'),
      plot: r.readNullable<String>('plot'),
      releaseDate: r.readNullable<String>('release_date'),
      extra: extra == null || extra.isEmpty
          ? null
          : (jsonDecode(extra) as Map).cast<String, dynamic>(),
      isFavorite: (r.data['is_fav'] as int? ?? 0) == 1,
    );
  }
}

/// A category entry for the sidebar.
/// One language or country found in a playlist's category names.
class RegionInfo {
  RegionInfo(this.name);
  final String name;
  final categories = <ContentType, int>{};
  int titles = 0;
  bool shown = false;
}

class CategoryView {
  CategoryView({
    required this.id,
    required this.name,
    this.isGroup = false,
    this.hidden = false,
    this.count,
  });
  final String id; // provider category id, or "group:<uuid>"
  final String name;
  final bool isGroup;
  final bool hidden;
  final int? count;
}

/// What to show in a browse grid.
class BrowseQuery {
  const BrowseQuery({
    required this.sourceId,
    required this.type,
    this.categoryId,
    this.search = '',
    this.searchCategories = false,
    this.lang,
    this.favoritesOnly = false,
    this.favoritesFirst = false,
    this.archiveOnly = false,
    this.sort = SortMode.defaultOrder,
  });

  final String sourceId;
  final ContentType type;

  /// null = All, `group:<id>` = custom group.
  final String? categoryId;
  final String search;

  /// Also match words against the category name ("USA | NFL" holds channels not named NFL).
  final bool searchCategories;
  final String? lang;
  final bool favoritesOnly;
  final bool favoritesFirst;
  final bool archiveOnly;
  final SortMode sort;

  BrowseQuery copyWith({
    Object? categoryId = _keep,
    String? search,
    Object? lang = _keep,
    bool? favoritesOnly,
    bool? favoritesFirst,
    bool? archiveOnly,
    SortMode? sort,
  }) =>
      BrowseQuery(
        sourceId: sourceId,
        type: type,
        categoryId:
            identical(categoryId, _keep) ? this.categoryId : categoryId as String?,
        search: search ?? this.search,
        searchCategories: searchCategories,
        lang: identical(lang, _keep) ? this.lang : lang as String?,
        favoritesOnly: favoritesOnly ?? this.favoritesOnly,
        favoritesFirst: favoritesFirst ?? this.favoritesFirst,
        archiveOnly: archiveOnly ?? this.archiveOnly,
        sort: sort ?? this.sort,
      );
}

const _keep = Object();

/// Data access for the whole app. All user-data writes are stamped with the
/// HLC so they can be synchronised.
class Repository {
  Repository(this.db, this.hlc);

  final AppDatabase db;
  final Hlc hlc;
  final _uuid = const Uuid();

  /// Fires after any user-data change (favourites, groups, history, prefs…).
  final userChanges = StreamController<String>.broadcast();

  /// Fires after catalogue/EPG changes for a source id.
  final catalogChanges = StreamController<String>.broadcast();

  String stamp() => hlc.tick();
  void _changed(String what) => userChanges.add(what);

  // ---------------------------------------------------------------------------
  // Sources
  // ---------------------------------------------------------------------------

  Future<List<Source>> sources() => (db.select(db.sources)
        ..where((s) => s.deleted.equals(false))
        ..orderBy([(s) => OrderingTerm(expression: s.position), (s) => OrderingTerm(expression: s.createdAt)]))
      .get();

  Future<Source?> source(String id) => (db.select(db.sources)
        ..where((s) => s.id.equals(id) & s.deleted.equals(false)))
      .getSingleOrNull();

  Future<Source> saveSource({
    String? id,
    required String name,
    required SourceKind kind,
    String? url,
    String? filePath,
    String? server,
    String? username,
    String? password,
    String? mac,
  }) async {
    final existing = id == null ? null : await source(id);
    final row = SourcesCompanion(
      id: Value(id ?? _uuid.v4()),
      name: Value(name.trim()),
      kind: Value(kind.key),
      url: Value(url?.trim()),
      filePath: Value(filePath),
      server: Value(server?.trim()),
      username: Value(username?.trim()),
      password: Value(password),
      mac: Value(mac?.trim().toUpperCase()),
      createdAt: Value(existing?.createdAt ?? DateTime.now().millisecondsSinceEpoch),
      position: Value(existing?.position ?? (await sources()).length),
      epgUrl: Value(existing?.epgUrl),
      epgEnabled: Value(existing?.epgEnabled ?? true),
      epgRefreshHours: Value(existing?.epgRefreshHours ?? 24),
      epgOffsetMin: Value(existing?.epgOffsetMin ?? 0),
      refreshHours: Value(existing?.refreshHours ?? 0),
      hlc: Value(stamp()),
      deleted: const Value(false),
    );
    await db.into(db.sources).insertOnConflictUpdate(row);
    _changed('sources');
    return (await source(row.id.value))!;
  }

  Future<void> updateSourceSettings(String id,
      {int? refreshHours,
      String? epgUrl,
      bool clearEpgUrl = false,
      bool? epgEnabled,
      int? epgRefreshHours,
      int? epgOffsetMin}) async {
    await (db.update(db.sources)..where((s) => s.id.equals(id))).write(
      SourcesCompanion(
        refreshHours: Value.absentIfNull(refreshHours),
        epgUrl: clearEpgUrl ? const Value(null) : Value.absentIfNull(epgUrl),
        epgEnabled: Value.absentIfNull(epgEnabled),
        epgRefreshHours: Value.absentIfNull(epgRefreshHours),
        epgOffsetMin: Value.absentIfNull(epgOffsetMin),
        hlc: Value(stamp()),
      ),
    );
    _changed('sources');
  }

  /// Tombstones the source and drops its local catalogue.
  Future<void> deleteSource(String id) async {
    await db.transaction(() async {
      await (db.update(db.sources)..where((s) => s.id.equals(id))).write(
          SourcesCompanion(deleted: const Value(true), hlc: Value(stamp())));
      await purgeCatalog(id);
    });
    _changed('sources');
  }

  Future<void> purgeCatalog(String id) async {
    await (db.delete(db.items)..where((t) => t.sourceId.equals(id))).go();
    await (db.delete(db.categories)..where((t) => t.sourceId.equals(id))).go();
    await (db.delete(db.seriesCache)..where((t) => t.sourceId.equals(id))).go();
    await (db.delete(db.epgProgrammes)..where((t) => t.sourceId.equals(id))).go();
    await (db.delete(db.sourceStatus)..where((t) => t.sourceId.equals(id))).go();
  }

  /// The playlist now points somewhere else: forget how big the old list was, its account, guide
  /// addresses and cached details, so the new list is taken as it is. Titles already on screen stay
  /// until the new ones arrive; favourites, groups and history are kept.
  Future<void> connectionChanged(String id) async {
    await db.transaction(() async {
      await (db.delete(db.sourceStatus)..where((t) => t.sourceId.equals(id))).go();
      await (db.delete(db.seriesCache)..where((t) => t.sourceId.equals(id))).go();
      await (db.delete(db.metaCache)
            ..where((t) =>
                t.key.equals('epg_urls:$id') | t.key.like('vod_info:$id:%') | t.key.like('short_epg:$id:%')))
          .go();
    });
  }

  Future<SourceStatusRow?> status(String sourceId) =>
      (db.select(db.sourceStatus)..where((s) => s.sourceId.equals(sourceId)))
          .getSingleOrNull();

  Future<void> writeStatus(SourceStatusCompanion c) =>
      db.into(db.sourceStatus).insertOnConflictUpdate(c);

  // ---------------------------------------------------------------------------
  // Import
  // ---------------------------------------------------------------------------

  /// Replaces one content type of a source's catalogue. Only what differs from last time is
  /// written, so a routine update of a large playlist is quick. Returns false when nothing differed.
  Future<bool> replaceCatalog(String sourceId, ImportBatch batch) async {
    final catNames = {for (final c in batch.categories) c.id: c.name};
    final type = batch.type.key;
    var changed = false;
    await db.transaction(() async {
      final oldCats = await (db.select(db.categories)
            ..where((c) => c.sourceId.equals(sourceId) & c.type.equals(type))
            ..orderBy([(c) => OrderingTerm(expression: c.position)]))
          .get();
      final newCats = {for (final c in batch.categories) c.id: c.name}.entries.toList();
      var sameCats = oldCats.length == newCats.length;
      for (var i = 0; sameCats && i < oldCats.length; i++) {
        sameCats = oldCats[i].id == newCats[i].key && oldCats[i].name == newCats[i].value;
      }
      final wasNamed = {for (final c in oldCats) c.id: c.name};

      // id → (item, position); a repeated id keeps its last entry.
      final incoming = <String, (ImportedItem, int)>{};
      for (var i = 0; i < batch.items.length; i++) {
        incoming[batch.items[i].id] = (batch.items[i], i);
      }
      final rows = await db.customSelect(
        'SELECT id, name, category_id, icon, rating, added, year, release_date, position, epg_id, '
        'tmdb_id, archive_days, ext, url, plot, extra FROM items WHERE source_id = ? AND type = ?',
        variables: [Variable(sourceId), Variable(type)],
      ).get();
      final gone = <String>[];
      final same = <String>{};
      for (final r in rows) {
        final d = r.data;
        final id = d['id'] as String;
        final n = incoming[id];
        if (n == null) {
          gone.add(id);
          continue;
        }
        final it = n.$1;
        if (d['name'] == it.name &&
            d['category_id'] == it.categoryId &&
            d['position'] == n.$2 &&
            d['icon'] == it.icon &&
            d['rating'] == it.rating &&
            d['added'] == it.added &&
            d['year'] == it.year &&
            d['release_date'] == it.releaseDate &&
            d['epg_id'] == it.epgId &&
            d['tmdb_id'] == it.tmdbId &&
            d['archive_days'] == it.archiveDays &&
            d['ext'] == it.ext &&
            d['url'] == it.url &&
            d['plot'] == it.plot &&
            d['extra'] == _extraJson(it) &&
            wasNamed[it.categoryId] == catNames[it.categoryId]) {
          same.add(id);
        }
      }
      var write = [for (final e in incoming.entries) if (!same.contains(e.key)) e.value];
      // When most of it moved, starting clean is cheaper than patching row by row.
      final rebuild = rows.isEmpty || (write.length + gone.length) * 5 > rows.length * 2;
      if (rebuild) {
        await (db.delete(db.items)..where((t) => t.sourceId.equals(sourceId) & t.type.equals(type))).go();
        write = incoming.values.toList();
      } else {
        for (var i = 0; i < gone.length; i += 500) {
          final ids = gone.skip(i).take(500).toList();
          await (db.delete(db.items)
                ..where((t) => t.sourceId.equals(sourceId) & t.type.equals(type) & t.id.isIn(ids)))
              .go();
        }
      }
      changed = !sameCats || gone.isNotEmpty || write.isNotEmpty;
      if (!sameCats) {
        await (db.delete(db.categories)..where((t) => t.sourceId.equals(sourceId) & t.type.equals(type))).go();
        await db.batch((b) {
          var i = 0;
          b.insertAll(
            db.categories,
            [
              for (final c in newCats)
                CategoriesCompanion.insert(
                    sourceId: sourceId, type: type, id: c.key, name: c.value, position: Value(i++))
            ],
            mode: InsertMode.insertOrReplace,
          );
        });
      }
      // Small slices: each one is prepared on the screen's thread, which must stay responsive.
      const chunk = 1500;
      for (var start = 0; start < write.length; start += chunk) {
        final slice = write.skip(start).take(chunk);
        await db.batch((b) {
          b.insertAll(
            db.items,
            [
              for (final (it, pos) in slice)
                ItemsCompanion.insert(
                  sourceId: sourceId,
                  type: it.type.key,
                  id: it.id,
                  name: it.name,
                  nameNorm: normalize(it.name),
                  categoryId: Value(it.categoryId),
                  icon: Value(it.icon),
                  lang: Value(langCode(it.name, catNames[it.categoryId])),
                  rating: Value(it.rating),
                  added: Value(it.added),
                  year: Value(it.year),
                  releaseDate: Value(it.releaseDate),
                  position: Value(pos),
                  epgId: Value(it.epgId),
                  tmdbId: Value(it.tmdbId),
                  archiveDays: Value(it.archiveDays),
                  ext: Value(it.ext),
                  url: Value(it.url),
                  plot: Value(it.plot),
                  extra: Value(_extraJson(it)),
                )
            ],
            mode: InsertMode.insertOrReplace,
          );
        });
      }
      if (!sameCats) await _keepRegionChoice(sourceId, batch.type);
    });
    if (changed) catalogChanges.add(sourceId);
    return changed;
  }

  String? _extraJson(ImportedItem it) => it.extra == null || it.extra!.isEmpty ? null : jsonEncode(it.extra);

  // ---------------------------------------------------------------------------
  // Languages & countries: show only the categories a viewer understands
  // ---------------------------------------------------------------------------

  static String _regionKey(String sourceId, ContentType type) => 'regions:$sourceId:${type.key}';

  Future<Set<String>?> _keptRegions(String sourceId, ContentType type) async {
    final row = await (db.select(db.prefs)
          ..where((p) => p.key.equals(_regionKey(sourceId, type)) & p.deleted.equals(false)))
        .getSingleOrNull();
    if (row == null || row.value.isEmpty) return null;
    return (jsonDecode(row.value) as List).cast<String>().toSet();
  }

  /// Every category of one type with the language or country it belongs to.
  Future<List<({String id, String region, int titles, bool hidden})>> _categoryRegions(
      String sourceId, ContentType type) async {
    final cats = await categories(sourceId, type, includeHidden: true);
    final rows = await db.customSelect(
      'SELECT category_id AS c, lang, COUNT(*) AS n FROM items WHERE source_id = ? AND type = ? '
      'GROUP BY category_id, lang',
      variables: [Variable(sourceId), Variable(type.key)],
    ).get();
    final total = <String, int>{};
    final codes = <String, Map<String, int>>{};
    for (final r in rows) {
      final c = r.readNullable<String>('c') ?? '';
      final n = r.read<int>('n');
      total[c] = (total[c] ?? 0) + n;
      final lang = r.readNullable<String>('lang');
      if (lang != null) (codes[c] ??= {})[lang] = n;
    }
    return [
      for (final c in cats)
        if (!c.isGroup)
          (id: c.id, region: regionOf(c.name, codes[c.id] ?? const {}, total[c.id] ?? 0),
              titles: total[c.id] ?? 0, hidden: c.hidden),
    ];
  }

  /// The languages and countries found in this playlist, biggest first, "Other" last.
  /// [RegionInfo.shown] is true when any of its categories is currently visible.
  Future<List<RegionInfo>> regions(String sourceId, List<ContentType> types) async {
    final found = <String, RegionInfo>{};
    for (final t in types) {
      for (final c in await _categoryRegions(sourceId, t)) {
        final r = found[c.region] ??= RegionInfo(c.region);
        r.categories[t] = (r.categories[t] ?? 0) + 1;
        r.titles += c.titles;
        if (!c.hidden) r.shown = true;
      }
    }
    int rank(RegionInfo r) => r.name == otherRegion ? 1 : 0;
    return found.values.toList()
      ..sort((a, b) => rank(a) != rank(b) ? rank(a) - rank(b) : b.titles.compareTo(a.titles));
  }

  /// Shows the categories of the languages in [keep] and hides the rest, for each of [types].
  /// The choice is remembered, so categories a later update adds follow it.
  /// Returns true when live channels came back, which then need their TV guide.
  Future<bool> showRegions(String sourceId, List<ContentType> types, Set<String> keep) async {
    var liveReturned = false;
    await db.transaction(() async {
      for (final t in types) {
        final cats = await _categoryRegions(sourceId, t);
        final before = await _keptRegions(sourceId, t);
        final visible = {for (final c in cats) if (!c.hidden) c.region};
        final writes = <(String, bool)>[];
        for (final c in cats) {
          if (!keep.contains(c.region)) {
            if (!c.hidden) writes.add((c.id, true));
          } else if (c.hidden && (!visible.contains(c.region) || (before != null && !before.contains(c.region)))) {
            // A language being switched back on. Categories hidden one by one in a language
            // that stayed on are left as they are.
            writes.add((c.id, false));
          }
        }
        await _writeHidden(sourceId, t, writes);
        if (t == ContentType.live && writes.any((w) => !w.$2)) liveReturned = true;
        final all = cats.every((c) => keep.contains(c.region));
        await db.into(db.prefs).insertOnConflictUpdate(PrefsCompanion.insert(
            key: _regionKey(sourceId, t),
            value: all ? '' : jsonEncode(keep.toList()),
            hlc: stamp(),
            deleted: const Value(false)));
      }
    });
    _changed('hidden');
    return liveReturned;
  }

  /// After an update brought new categories: hide those outside the remembered languages.
  /// Anything the viewer has already hidden or shown by hand is left alone.
  Future<void> _keepRegionChoice(String sourceId, ContentType type) async {
    final keep = await _keptRegions(sourceId, type);
    if (keep == null) return;
    final decided = {
      for (final h in await (db.select(db.hidden)
            ..where((h) => h.sourceId.equals(sourceId) & h.type.equals(type.key) & h.kind.equals('category')))
          .get())
        h.refId
    };
    await _writeHidden(sourceId, type, [
      for (final c in await _categoryRegions(sourceId, type))
        if (!keep.contains(c.region) && !decided.contains(c.id)) (c.id, true)
    ]);
  }

  /// Hides or shows many categories at once.
  Future<void> setCategoriesHidden(String sourceId, ContentType type, List<String> ids, bool hidden) async {
    await _writeHidden(sourceId, type, [for (final id in ids) (id, hidden)]);
    _changed('hidden');
  }

  Future<void> _writeHidden(String sourceId, ContentType type, List<(String, bool)> writes) async {
    if (writes.isEmpty) return;
    await db.batch((b) {
      b.insertAllOnConflictUpdate(db.hidden, [
        for (final (id, hidden) in writes)
          HiddenCompanion.insert(
              sourceId: sourceId, type: type.key, kind: 'category', refId: id, hlc: stamp(), deleted: Value(!hidden))
      ]);
    });
  }

  Future<void> putSeriesDetail(
      String sourceId, String seriesId, SeriesDetail d) async {
    await db.into(db.seriesCache).insertOnConflictUpdate(SeriesCacheCompanion.insert(
          sourceId: sourceId,
          seriesId: seriesId,
          fetchedAt: DateTime.now().millisecondsSinceEpoch,
          json: jsonEncode(d.toJson()),
        ));
  }

  /// Many at once, as a playlist file brings them: one write instead of thousands.
  Future<void> putSeriesDetails(String sourceId, Map<String, SeriesDetail> details) async {
    final at = DateTime.now().millisecondsSinceEpoch;
    final entries = details.entries.toList();
    for (var i = 0; i < entries.length; i += 500) {
      final slice = entries.skip(i).take(500);
      await db.batch((b) {
        b.insertAllOnConflictUpdate(db.seriesCache, [
          for (final e in slice)
            SeriesCacheCompanion.insert(
                sourceId: sourceId, seriesId: e.key, fetchedAt: at, json: jsonEncode(e.value.toJson()))
        ]);
      });
    }
  }

  Future<(SeriesDetail, int)?> seriesDetail(String sourceId, String seriesId) async {
    final r = await (db.select(db.seriesCache)
          ..where((t) => t.sourceId.equals(sourceId) & t.seriesId.equals(seriesId)))
        .getSingleOrNull();
    if (r == null) return null;
    return (
      SeriesDetail.fromJson((jsonDecode(r.json) as Map).cast<String, dynamic>()),
      r.fetchedAt
    );
  }

  Future<void> clearSeriesCache(String sourceId) =>
      (db.delete(db.seriesCache)..where((t) => t.sourceId.equals(sourceId))).go();

  // ---------------------------------------------------------------------------
  // Meta cache
  // ---------------------------------------------------------------------------

  Future<String?> cacheGet(String key, {Duration? maxAge}) async {
    final r = await (db.select(db.metaCache)..where((t) => t.key.equals(key)))
        .getSingleOrNull();
    if (r == null) return null;
    if (maxAge != null &&
        DateTime.now().millisecondsSinceEpoch - r.fetchedAt > maxAge.inMilliseconds) {
      return null;
    }
    return r.value;
  }

  Future<void> cachePut(String key, String value) =>
      db.into(db.metaCache).insertOnConflictUpdate(MetaCacheCompanion.insert(
          key: key, value: value, fetchedAt: DateTime.now().millisecondsSinceEpoch));

  // ---------------------------------------------------------------------------
  // Browse queries
  // ---------------------------------------------------------------------------

  static const _itemCols =
      'i.source_id, i.type, i.id, i.name, i.category_id, i.icon, i.lang, i.rating, '
      'i.year, i.added, i.epg_id, i.tmdb_id, i.archive_days, i.ext, i.url, i.plot, '
      'i.extra, i.release_date';

  /// Favourite ids as a list SQLite builds once, instead of a lookup per catalogue row.
  static const _favIds = 'SELECT f.item_id FROM favorites f WHERE f.source_id = ? AND f.type = ? AND f.deleted = 0';

  String _favExpr() =>
      'EXISTS(SELECT 1 FROM favorites f WHERE f.source_id = i.source_id AND '
      'f.type = i.type AND f.item_id = i.id AND f.deleted = 0)';

  /// Filters out hidden items and categories. Empty when nothing is hidden, so counting and
  /// sorting a large catalogue can be answered from an index alone.
  Future<(List<String>, List<Variable>)> _notHidden(String sourceId, ContentType type) async {
    final any = await db.customSelect(
      'SELECT 1 FROM hidden WHERE source_id = ? AND type = ? AND deleted = 0 LIMIT 1',
      variables: [Variable(sourceId), Variable(type.key)],
    ).get();
    if (any.isEmpty) return (const <String>[], const <Variable>[]);
    const ids = 'SELECT h.ref_id FROM hidden h WHERE h.source_id = ? AND h.type = ? AND h.deleted = 0 AND h.kind =';
    return (
      ["i.id NOT IN ($ids 'item')", "i.category_id NOT IN ($ids 'category')"],
      [for (var n = 0; n < 2; n++) ...[Variable(sourceId), Variable(type.key)]],
    );
  }

  Future<(String, List<Variable>)> _where(BrowseQuery q) async {
    final parts = <String>['i.source_id = ?', 'i.type = ?'];
    final vars = <Variable>[Variable(q.sourceId), Variable(q.type.key)];
    final cat = q.categoryId;
    if (cat != null && cat.startsWith('group:')) {
      parts.add('i.id IN (SELECT gi.item_id FROM group_items gi WHERE gi.group_id = ? AND gi.deleted = 0)');
      vars.add(Variable(cat.substring(6)));
    } else if (cat != null) {
      parts.add('i.category_id = ?');
      vars.add(Variable(cat));
    }
    if (q.search.trim().isNotEmpty) {
      for (final word in normalize(q.search).split(' ').where((w) => w.isNotEmpty)) {
        if (q.searchCategories) {
          // The inner list must not refer to the outer row, or it is rebuilt for every title.
          parts.add('(i.name_norm LIKE ? OR i.category_id IN (SELECT c.id FROM categories c '
              'WHERE c.source_id = ? AND c.type = ? AND c.name LIKE ?))');
          vars.addAll([Variable('%$word%'), Variable(q.sourceId), Variable(q.type.key), Variable('%$word%')]);
        } else {
          parts.add('i.name_norm LIKE ?');
          vars.add(Variable('%$word%'));
        }
      }
    }
    if (q.lang != null) {
      parts.add('i.lang = ?');
      vars.add(Variable(q.lang));
    }
    if (q.favoritesOnly) {
      parts.add('i.id IN ($_favIds)');
      vars.addAll([Variable(q.sourceId), Variable(q.type.key)]);
    }
    if (q.archiveOnly) parts.add('i.archive_days > 0');
    // Hidden items stay out of normal browsing but remain in their group.
    if (cat == null || !cat.startsWith('group:')) {
      final (hidden, hiddenVars) = await _notHidden(q.sourceId, q.type);
      parts.addAll(hidden);
      vars.addAll(hiddenVars);
    }
    return (parts.join(' AND '), vars);
  }

  String _order(BrowseQuery q) {
    final sort = switch (q.sort) {
      SortMode.defaultOrder => 'i.position ASC',
      // "+" keeps SQLite from walking the name index while searching: that jumps all over the
      // file for every title, which is far slower than reading through once and sorting the hits.
      SortMode.az => q.search.trim().isEmpty ? 'i.name_norm ASC' : '+i.name_norm ASC',
      SortMode.za => 'i.name_norm DESC',
      SortMode.addedNewest => 'i.added DESC',
      SortMode.addedOldest => 'i.added ASC',
      SortMode.releaseNewest => 'COALESCE(i.release_date, i.year) DESC',
      SortMode.releaseOldest => 'COALESCE(i.release_date, i.year) IS NULL, COALESCE(i.release_date, i.year) ASC',
      SortMode.ratingHighest => 'COALESCE(i.rating, 0) DESC',
      SortMode.ratingLowest => 'i.rating IS NULL, i.rating ASC',
    };
    final cat = q.categoryId;
    final groupOrder = cat != null && cat.startsWith('group:') && q.sort == SortMode.defaultOrder
        ? '(SELECT gi.position FROM group_items gi WHERE gi.group_id = \'${cat.substring(6).replaceAll("'", "")}\' AND gi.item_id = i.id) ASC, '
        : '';
    final fav = q.favoritesOnly && q.sort == SortMode.defaultOrder
        ? '(SELECT f.position FROM favorites f WHERE f.source_id = i.source_id AND f.type = i.type AND f.item_id = i.id) ASC, '
        : (q.favoritesFirst ? 'is_fav DESC, ' : '');
    return '$fav$groupOrder$sort, i.position ASC';
  }

  Future<List<ItemView>> browse(BrowseQuery q, {int limit = 200, int offset = 0}) async {
    final (where, vars) = await _where(q);
    final rows = await db.customSelect(
      'SELECT $_itemCols, ${_favExpr()} AS is_fav FROM items i WHERE $where '
      'ORDER BY ${_order(q)} LIMIT ? OFFSET ?',
      variables: [...vars, Variable(limit), Variable(offset)],
      readsFrom: {db.items, db.favorites, db.hidden, db.groupItems},
    ).get();
    return rows.map(ItemView.fromRow).toList();
  }

  Future<int> count(BrowseQuery q) async {
    final (where, vars) = await _where(q);
    final r = await db
        .customSelect('SELECT COUNT(*) AS c FROM items i WHERE $where', variables: vars)
        .getSingle();
    return r.read<int>('c');
  }

  Future<ItemView?> item(String sourceId, ContentType type, String id) async {
    final rows = await db.customSelect(
      'SELECT $_itemCols, ${_favExpr()} AS is_fav FROM items i '
      'WHERE i.source_id = ? AND i.type = ? AND i.id = ?',
      variables: [Variable(sourceId), Variable(type.key), Variable(id)],
    ).get();
    return rows.isEmpty ? null : ItemView.fromRow(rows.first);
  }

  Future<List<ItemView>> itemsByIds(
      String sourceId, ContentType type, List<String> ids) async {
    if (ids.isEmpty) return [];
    final out = <ItemView>[];
    for (var s = 0; s < ids.length; s += 500) {
      final slice = ids.sublist(s, (s + 500).clamp(0, ids.length));
      final rows = await db.customSelect(
        'SELECT $_itemCols, ${_favExpr()} AS is_fav FROM items i WHERE i.source_id = ? '
        'AND i.type = ? AND i.id IN (${List.filled(slice.length, '?').join(',')})',
        variables: [Variable(sourceId), Variable(type.key), ...slice.map(Variable.new)],
      ).get();
      out.addAll(rows.map(ItemView.fromRow));
    }
    final order = {for (var i = 0; i < ids.length; i++) ids[i]: i};
    out.sort((a, b) => (order[a.id] ?? 0).compareTo(order[b.id] ?? 0));
    return out;
  }

  /// Language/region chips with item counts, most common first.
  Future<List<(String, int)>> chips(String sourceId, ContentType type) async {
    final (hidden, hiddenVars) = await _notHidden(sourceId, type);
    final rows = await db.customSelect(
      'SELECT i.lang AS lang, COUNT(*) AS c FROM items i '
      'WHERE ${['i.source_id = ?', 'i.type = ?', 'i.lang IS NOT NULL', ...hidden].join(' AND ')} '
      'GROUP BY i.lang HAVING c >= 3 ORDER BY i.lang ASC',
      variables: [Variable(sourceId), Variable(type.key), ...hiddenVars],
    ).get();
    return [for (final r in rows) (r.read<String>('lang'), r.read<int>('c'))];
  }

  /// Sidebar categories: user order first, provider order next; custom groups
  /// on top. Hidden categories are included only when [includeHidden].
  Future<List<CategoryView>> categories(String sourceId, ContentType type,
      {bool includeHidden = false}) async {
    final groups = await userGroups(sourceId, type);
    final rows = await db.customSelect(
      'SELECT c.id, c.name, c.position, o.position AS upos, '
      'EXISTS(SELECT 1 FROM hidden h WHERE h.source_id = c.source_id AND h.type = c.type '
      'AND h.kind = \'category\' AND h.ref_id = c.id AND h.deleted = 0) AS hid '
      'FROM categories c LEFT JOIN category_order o ON o.source_id = c.source_id AND '
      'o.type = c.type AND o.category_id = c.id AND o.deleted = 0 '
      'WHERE c.source_id = ? AND c.type = ? '
      'ORDER BY COALESCE(o.position, 1e9 + c.position) ASC',
      variables: [Variable(sourceId), Variable(type.key)],
      readsFrom: {db.categories, db.categoryOrder, db.hidden},
    ).get();
    return [
      for (final g in groups)
        CategoryView(id: 'group:${g.id}', name: g.name, isGroup: true),
      for (final r in rows)
        if (includeHidden || r.read<int>('hid') == 0)
          CategoryView(
            id: r.read<String>('id'),
            name: r.read<String>('name'),
            hidden: r.read<int>('hid') == 1,
          ),
    ];
  }

  /// Visible item counts per category, plus `group:<id>` counts for groups.
  Future<Map<String, int>> categoryCounts(String sourceId, ContentType type) async {
    final (hidden, hiddenVars) = await _notHidden(sourceId, type);
    final rows = await db.customSelect(
      'SELECT i.category_id AS c, COUNT(*) AS n FROM items i '
      'WHERE ${['i.source_id = ?', 'i.type = ?', ...hidden].join(' AND ')} GROUP BY i.category_id',
      variables: [Variable(sourceId), Variable(type.key), ...hiddenVars],
      readsFrom: {db.items, db.hidden},
    ).get();
    final groups = await db.customSelect(
      'SELECT gi.group_id AS g, COUNT(*) AS n FROM group_items gi '
      'JOIN items i ON i.id = gi.item_id AND i.source_id = ? AND i.type = ? '
      'WHERE gi.deleted = 0 GROUP BY gi.group_id',
      variables: [Variable(sourceId), Variable(type.key)],
      readsFrom: {db.items, db.groupItems},
    ).get();
    return {
      for (final r in rows) r.read<String>('c'): r.read<int>('n'),
      for (final r in groups) 'group:${r.read<String>('g')}': r.read<int>('n'),
    };
  }

  Future<Map<String, String>> categoryNames(String sourceId, ContentType type) async {
    final rows = await (db.select(db.categories)
          ..where((c) => c.sourceId.equals(sourceId) & c.type.equals(type.key)))
        .get();
    return {for (final r in rows) r.id: r.name};
  }

  Future<void> setCategoryOrder(
      String sourceId, ContentType type, List<String> orderedIds) async {
    final s = stamp();
    await db.batch((b) {
      for (var i = 0; i < orderedIds.length; i++) {
        b.insert(
          db.categoryOrder,
          CategoryOrderCompanion.insert(
            sourceId: sourceId,
            type: type.key,
            categoryId: orderedIds[i],
            position: i.toDouble(),
            hlc: s,
          ),
          mode: InsertMode.insertOrReplace,
        );
      }
    });
    _changed('category_order');
  }

  /// Most results the Search tab loads per type. The grid only builds what is on screen.
  static const searchLimit = 5000;

  /// Search across all types (Search tab).
  Future<Map<ContentType, List<ItemView>>> searchAll(String sourceId, String text,
      {int perType = searchLimit,
      void Function(Map<ContentType, List<ItemView>> soFar)? onPartial,
      bool Function()? cancelled}) async {
    final out = <ContentType, List<ItemView>>{};
    for (final t in ContentType.values) {
      if (cancelled?.call() ?? false) break;
      out[t] = await browse(
          BrowseQuery(sourceId: sourceId, type: t, search: text, searchCategories: true, sort: SortMode.az),
          limit: perType);
      onPartial?.call(Map.of(out));
    }
    return out;
  }

  /// Items added most recently (Series/Movies "New" row).
  Future<List<ItemView>> newest(String sourceId, ContentType type, {int limit = 30}) =>
      browse(BrowseQuery(sourceId: sourceId, type: type, sort: SortMode.addedNewest),
          limit: limit);

  // ---------------------------------------------------------------------------
  // Favourites
  // ---------------------------------------------------------------------------

  Future<bool> toggleFavorite(String sourceId, ContentType type, String itemId) async {
    final existing = await (db.select(db.favorites)
          ..where((f) =>
              f.sourceId.equals(sourceId) & f.type.equals(type.key) & f.itemId.equals(itemId)))
        .getSingleOrNull();
    final nowFav = existing == null || existing.deleted;
    double pos = 0;
    if (nowFav) {
      final maxRow = await db.customSelect(
        'SELECT MAX(position) AS m FROM favorites WHERE source_id = ? AND type = ? AND deleted = 0',
        variables: [Variable(sourceId), Variable(type.key)],
      ).getSingle();
      pos = (maxRow.readNullable<double>('m') ?? 0) + 1;
    }
    await db.into(db.favorites).insertOnConflictUpdate(FavoritesCompanion.insert(
          sourceId: sourceId,
          type: type.key,
          itemId: itemId,
          position: Value(nowFav ? pos : (existing.position)),
          hlc: stamp(),
          deleted: Value(!nowFav),
        ));
    _changed('favorites');
    return nowFav;
  }

  /// Updates the ♥ on titles already on screen, without loading them again.
  Future<void> markFavorites(String sourceId, Iterable<ItemView> items) async {
    final ids = {for (final t in ContentType.values) t: (await favoriteIds(sourceId, t)).toSet()};
    for (final i in items) {
      if (i.sourceId == sourceId) i.isFavorite = ids[i.type]!.contains(i.id);
    }
  }

  Future<List<String>> favoriteIds(String sourceId, ContentType type) async {
    final rows = await (db.select(db.favorites)
          ..where((f) =>
              f.sourceId.equals(sourceId) & f.type.equals(type.key) & f.deleted.equals(false))
          ..orderBy([(f) => OrderingTerm(expression: f.position)]))
        .get();
    return rows.map((r) => r.itemId).toList();
  }

  Future<void> reorderFavorites(
      String sourceId, ContentType type, List<String> orderedIds) async {
    final s = stamp();
    await db.batch((b) {
      for (var i = 0; i < orderedIds.length; i++) {
        b.update(
          db.favorites,
          FavoritesCompanion(position: Value(i.toDouble()), hlc: Value(s)),
          where: (f) =>
              f.sourceId.equals(sourceId) & f.type.equals(type.key) & f.itemId.equals(orderedIds[i]),
        );
      }
    });
    _changed('favorites');
  }

  // ---------------------------------------------------------------------------
  // Custom groups
  // ---------------------------------------------------------------------------

  Future<List<UserGroup>> userGroups(String sourceId, ContentType type) =>
      (db.select(db.userGroups)
            ..where((g) =>
                g.sourceId.equals(sourceId) & g.type.equals(type.key) & g.deleted.equals(false))
            ..orderBy([(g) => OrderingTerm(expression: g.position)]))
          .get();

  Future<UserGroup> createGroup(String sourceId, ContentType type, String name) async {
    final groups = await userGroups(sourceId, type);
    final id = _uuid.v4();
    await db.into(db.userGroups).insert(UserGroupsCompanion.insert(
          id: id,
          sourceId: sourceId,
          type: type.key,
          name: name.trim(),
          position: Value(groups.length.toDouble()),
          hlc: stamp(),
        ));
    _changed('groups');
    return (await (db.select(db.userGroups)..where((g) => g.id.equals(id))).getSingle());
  }

  Future<void> renameGroup(String id, String name) async {
    await (db.update(db.userGroups)..where((g) => g.id.equals(id)))
        .write(UserGroupsCompanion(name: Value(name.trim()), hlc: Value(stamp())));
    _changed('groups');
  }

  Future<void> deleteGroup(String id) async {
    final s = stamp();
    await db.transaction(() async {
      await (db.update(db.userGroups)..where((g) => g.id.equals(id)))
          .write(UserGroupsCompanion(deleted: const Value(true), hlc: Value(s)));
      await (db.update(db.groupItems)..where((g) => g.groupId.equals(id)))
          .write(GroupItemsCompanion(deleted: const Value(true), hlc: Value(s)));
    });
    _changed('groups');
  }

  Future<void> reorderGroups(List<String> orderedIds) async {
    final s = stamp();
    await db.batch((b) {
      for (var i = 0; i < orderedIds.length; i++) {
        b.update(db.userGroups,
            UserGroupsCompanion(position: Value(i.toDouble()), hlc: Value(s)),
            where: (g) => g.id.equals(orderedIds[i]));
      }
    });
    _changed('groups');
  }

  Future<Set<String>> groupsContaining(String itemId) async {
    final rows = await (db.select(db.groupItems)
          ..where((g) => g.itemId.equals(itemId) & g.deleted.equals(false)))
        .get();
    return rows.map((r) => r.groupId).toSet();
  }

  Future<void> setInGroup(String groupId, String itemId, bool inGroup) async {
    double pos = 0;
    if (inGroup) {
      final m = await db.customSelect(
          'SELECT MAX(position) AS m FROM group_items WHERE group_id = ? AND deleted = 0',
          variables: [Variable(groupId)]).getSingle();
      pos = (m.readNullable<double>('m') ?? -1) + 1;
    }
    await db.into(db.groupItems).insertOnConflictUpdate(GroupItemsCompanion.insert(
          groupId: groupId,
          itemId: itemId,
          position: Value(pos),
          hlc: stamp(),
          deleted: Value(!inGroup),
        ));
    _changed('groups');
  }

  Future<void> reorderGroupItems(String groupId, List<String> orderedIds) async {
    final s = stamp();
    await db.batch((b) {
      for (var i = 0; i < orderedIds.length; i++) {
        b.update(db.groupItems,
            GroupItemsCompanion(position: Value(i.toDouble()), hlc: Value(s)),
            where: (g) => g.groupId.equals(groupId) & g.itemId.equals(orderedIds[i]));
      }
    });
    _changed('groups');
  }

  Future<List<String>> groupItemIds(String groupId) async {
    final rows = await (db.select(db.groupItems)
          ..where((g) => g.groupId.equals(groupId) & g.deleted.equals(false))
          ..orderBy([(g) => OrderingTerm(expression: g.position)]))
        .get();
    return rows.map((r) => r.itemId).toList();
  }

  // ---------------------------------------------------------------------------
  // Hidden content
  // ---------------------------------------------------------------------------

  Future<void> setHidden(String sourceId, ContentType type, String kind, String refId,
      bool hidden) async {
    await db.into(db.hidden).insertOnConflictUpdate(HiddenCompanion.insert(
          sourceId: sourceId,
          type: type.key,
          kind: kind,
          refId: refId,
          hlc: stamp(),
          deleted: Value(!hidden),
        ));
    _changed('hidden');
  }

  Future<List<String>> hiddenIds(String sourceId, ContentType type, String kind) async {
    final rows = await (db.select(db.hidden)
          ..where((h) =>
              h.sourceId.equals(sourceId) &
              h.type.equals(type.key) &
              h.kind.equals(kind) &
              h.deleted.equals(false)))
        .get();
    return rows.map((r) => r.refId).toList();
  }

  // ---------------------------------------------------------------------------
  // Watch history & resume
  // ---------------------------------------------------------------------------

  Future<void> recordWatch({
    required String sourceId,
    required String type, // live | movie | episode
    required String itemId,
    required String name,
    String? icon,
    String? seriesId,
    int? season,
    int? episode,
    int positionMs = 0,
    int durationMs = 0,
    bool notify = true,
  }) async {
    // The last 5% counts as finished (credits).
    final finished = durationMs > 0 && positionMs >= durationMs * 0.95;
    await db.into(db.watchState).insertOnConflictUpdate(WatchStateCompanion.insert(
          sourceId: sourceId,
          type: type,
          itemId: itemId,
          seriesId: Value(seriesId),
          name: name,
          icon: Value(icon),
          season: Value(season),
          episode: Value(episode),
          positionMs: Value(finished ? 0 : positionMs),
          durationMs: Value(durationMs),
          watchedAt: DateTime.now().millisecondsSinceEpoch,
          finished: Value(finished),
          hlc: stamp(),
          deleted: const Value(false),
        ));
    // Saves made while playing stay quiet: nobody is looking, and reloading would stutter the video.
    if (!notify) return;
    await trimHistory(sourceId, type);
    _changed('watch');
  }

  /// How much history is kept per playlist. Movies and episodes keep more than channels because
  /// their rows hold the resume position and the "watched" ticks.
  static const historyKeep = {'live': 50, 'movie': 200, 'episode': 1000};

  /// Drops the oldest entries beyond [historyKeep]. Marked as deleted so sync passes it on.
  Future<void> trimHistory(String sourceId, String type) async {
    final keep = historyKeep[type];
    if (keep == null) return;
    await db.customUpdate(
      'UPDATE watch_state SET deleted = 1, hlc = ? WHERE source_id = ? AND type = ? AND item_id IN '
      '(SELECT item_id FROM watch_state WHERE source_id = ? AND type = ? AND deleted = 0 '
      'ORDER BY watched_at DESC LIMIT -1 OFFSET ?)',
      variables: [
        Variable(stamp()),
        Variable(sourceId),
        Variable(type),
        Variable(sourceId),
        Variable(type),
        Variable(keep),
      ],
      updates: {db.watchState},
    );
  }

  /// Once per launch: applies the history limit to what older versions piled up.
  Future<void> tidyHistory() async {
    for (final s in await sources()) {
      for (final type in historyKeep.keys) {
        await trimHistory(s.id, type);
      }
    }
    final cutoff = DateTime.now().subtract(SyncEngine.tombstoneTtl).millisecondsSinceEpoch;
    await db.customStatement(
        'DELETE FROM watch_state WHERE deleted = 1 AND hlc < ?', [Hlc.format(cutoff, 0, '')]);
  }

  Future<WatchRow?> watch(String sourceId, String type, String itemId) =>
      (db.select(db.watchState)
            ..where((w) =>
                w.sourceId.equals(sourceId) &
                w.type.equals(type) &
                w.itemId.equals(itemId) &
                w.deleted.equals(false)))
          .getSingleOrNull();

  Future<List<WatchRow>> recent(String sourceId, String type, {int limit = 30}) =>
      (db.select(db.watchState)
            ..where((w) =>
                w.sourceId.equals(sourceId) & w.type.equals(type) & w.deleted.equals(false))
            ..orderBy([(w) => OrderingTerm.desc(w.watchedAt)])
            ..limit(limit))
          .get();

  /// Episodes watched for a series, keyed by episode id.
  Future<Map<String, WatchRow>> seriesProgress(String sourceId, String seriesId) async {
    final rows = await (db.select(db.watchState)
          ..where((w) =>
              w.sourceId.equals(sourceId) &
              w.type.equals('episode') &
              w.seriesId.equals(seriesId) &
              w.deleted.equals(false)))
        .get();
    return {for (final r in rows) r.itemId: r};
  }

  /// Series with an episode watched recently (most recent first): seriesId → last row.
  Future<List<WatchRow>> recentSeries(String sourceId, {int limit = 30}) async {
    final rows = await (db.select(db.watchState)
          ..where((w) =>
              w.sourceId.equals(sourceId) &
              w.type.equals('episode') &
              w.deleted.equals(false))
          ..orderBy([(w) => OrderingTerm.desc(w.watchedAt)]))
        .get();
    final seen = <String>{};
    final out = <WatchRow>[];
    for (final r in rows) {
      if (r.seriesId == null || !seen.add(r.seriesId!)) continue;
      out.add(r);
      if (out.length >= limit) break;
    }
    return out;
  }

  Future<void> removeWatch(String sourceId, String type, String itemId) async {
    await (db.update(db.watchState)
          ..where((w) =>
              w.sourceId.equals(sourceId) & w.type.equals(type) & w.itemId.equals(itemId)))
        .write(WatchStateCompanion(deleted: const Value(true), hlc: Value(stamp())));
    _changed('watch');
  }

  /// Drops a series from "recently watched" by clearing every episode's history.
  Future<void> removeSeriesWatch(String sourceId, String seriesId) async {
    await (db.update(db.watchState)
          ..where((w) => w.sourceId.equals(sourceId) & w.type.equals('episode') & w.seriesId.equals(seriesId)))
        .write(WatchStateCompanion(deleted: const Value(true), hlc: Value(stamp())));
    _changed('watch');
  }

  /// Deletes history for a content type ('live', 'movie', 'series'), or all.
  Future<void> clearHistory(String sourceId, {ContentType? type}) async {
    final types = type == null
        ? ['live', 'movie', 'episode']
        : [type == ContentType.series ? 'episode' : type.key];
    await (db.update(db.watchState)
          ..where((w) => w.sourceId.equals(sourceId) & w.type.isIn(types)))
        .write(WatchStateCompanion(deleted: const Value(true), hlc: Value(stamp())));
    _changed('watch');
  }

  // ---------------------------------------------------------------------------
  // Preferences (synced key/value)
  // ---------------------------------------------------------------------------

  Future<Map<String, String>> allPrefs() async {
    final rows = await (db.select(db.prefs)..where((p) => p.deleted.equals(false))).get();
    return {for (final r in rows) r.key: r.value};
  }

  Future<void> setPref(String key, String value) async {
    await db.into(db.prefs).insertOnConflictUpdate(
        PrefsCompanion.insert(key: key, value: value, hlc: stamp(), deleted: const Value(false)));
    _changed('prefs');
  }

  // ---------------------------------------------------------------------------
  // EPG storage
  // ---------------------------------------------------------------------------

  Future<void> replaceEpg(String sourceId, List<(String, int, int, String, String?)> progs,
      Map<String, String> matches) async {
    await db.transaction(() async {
      await (db.delete(db.epgProgrammes)..where((p) => p.sourceId.equals(sourceId))).go();
      for (var s = 0; s < progs.length; s += 5000) {
        final slice = progs.skip(s).take(5000);
        await db.batch((b) {
          b.insertAll(
            db.epgProgrammes,
            [
              for (final p in slice)
                EpgProgrammesCompanion.insert(
                  sourceId: sourceId,
                  channelKey: p.$1,
                  start: p.$2,
                  stop: p.$3,
                  title: p.$4,
                  description: Value(p.$5),
                )
            ],
            mode: InsertMode.insertOrReplace,
          );
        });
      }
      // Remember matches so channels without a provider EPG id still resolve.
      await db.batch((b) {
        matches.forEach((itemId, xmltvId) {
          b.update(db.items, ItemsCompanion(epgId: Value(xmltvId)),
              where: (i) =>
                  i.sourceId.equals(sourceId) & i.type.equals('live') & i.id.equals(itemId));
        });
      });
    });
    catalogChanges.add(sourceId);
  }

  /// Programmes for [epgIds] overlapping [from, to).
  Future<Map<String, List<Programme>>> programmes(
      String sourceId, List<String> epgIds, DateTime from, DateTime to,
      {int offsetMin = 0}) async {
    if (epgIds.isEmpty) return {};
    final shift = offsetMin * 60;
    final out = <String, List<Programme>>{};
    for (var s = 0; s < epgIds.length; s += 400) {
      final slice = epgIds.sublist(s, (s + 400).clamp(0, epgIds.length));
      final rows = await db.customSelect(
        'SELECT channel_key, start, stop, title, description FROM epg_programmes '
        'WHERE source_id = ? AND channel_key IN (${List.filled(slice.length, '?').join(',')}) '
        'AND stop > ? AND start < ? ORDER BY start ASC',
        variables: [
          Variable(sourceId),
          ...slice.map(Variable.new),
          Variable(from.millisecondsSinceEpoch ~/ 1000 - shift),
          Variable(to.millisecondsSinceEpoch ~/ 1000 - shift),
        ],
      ).get();
      for (final r in rows) {
        (out[r.read<String>('channel_key')] ??= []).add(Programme(
          start: DateTime.fromMillisecondsSinceEpoch((r.read<int>('start') + shift) * 1000),
          stop: DateTime.fromMillisecondsSinceEpoch((r.read<int>('stop') + shift) * 1000),
          title: r.read<String>('title'),
          description: r.readNullable<String>('description'),
        ));
      }
    }
    return out;
  }

  Future<int?> latestProgrammeEnd(String sourceId) async {
    final r = await db.customSelect(
        'SELECT MAX(stop) AS m FROM epg_programmes WHERE source_id = ?',
        variables: [Variable(sourceId)]).getSingle();
    return r.readNullable<int>('m');
  }

  /// Live channels that have programme data from now on. A guide id shared by many
  /// channels (provider placeholders) is not counted as a real guide for each.
  Future<int> guideCoverage(String sourceId) async {
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final r = await db.customSelect(
        'SELECT COUNT(*) AS n FROM items WHERE source_id = ? AND type = \'live\' AND epg_id IN ('
        ' SELECT channel_key FROM epg_programmes WHERE source_id = ? AND stop > ?)'
        ' AND epg_id IN (SELECT epg_id FROM items WHERE source_id = ? AND type = \'live\' AND epg_id IS NOT NULL'
        ' GROUP BY epg_id HAVING COUNT(*) <= 25)',
        variables: [Variable(sourceId), Variable(sourceId), Variable(now), Variable(sourceId)]).getSingle();
    return r.read<int>('n');
  }

  /// Live channels (id → (epgId, name)) for EPG matching.
  Future<Map<String, (String?, String)>> liveChannelsForEpg(String sourceId) async {
    // Hidden channels need no guide: leaving them out makes the guide much quicker to save.
    final (hidden, hiddenVars) = await _notHidden(sourceId, ContentType.live);
    final rows = await db.customSelect(
        'SELECT i.id, i.epg_id, i.name FROM items i WHERE ${['i.source_id = ?', 'i.type = \'live\'', ...hidden].join(' AND ')}',
        variables: [Variable(sourceId), ...hiddenVars]).get();
    final out = <String, (String?, String)>{};
    for (final r in rows) {
      out[r.read<String>('id')] = (r.readNullable<String>('epg_id'), r.read<String>('name'));
    }
    return out;
  }
}
