import '../../core/platform.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../data/repository.dart';
import '../../data/sources/models.dart';
import '../../state/app_state.dart';
import '../cards.dart';
import '../item_actions.dart';
import '../navigation.dart';
import '../theme.dart';
import '../widgets.dart';

/// Search across channels, movies and series of the active source.
class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});
  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final ctl = TextEditingController();
  final focus = FocusNode();
  Timer? _debounce;
  Map<ContentType, List<ItemView>> results = {};
  bool searching = false;
  int _gen = 0;

  /// Chosen filters; null = the first type with results, and every language.
  ContentType? kind;
  String? lang;
  late final AppState state = AppScope.read(context);

  @override
  void initState() {
    super.initState();
    state.revision.addListener(_onRevision);
    WidgetsBinding.instance.addPostFrameCallback((_) => focus.requestFocus());
  }

  @override
  void dispose() {
    state.revision.removeListener(_onRevision);
    _debounce?.cancel();
    ctl.dispose();
    focus.dispose();
    super.dispose();
  }

  Future<void> _onRevision() async {
    switch (state.lastChange) {
      case 'watch' || 'prefs' || 'category_order':
        return;
      case 'favorites':
        final src = state.activeSource;
        if (src == null) return;
        await state.repo.markFavorites(src.id, results.values.expand((l) => l));
        if (mounted) setState(() {});
      default:
        await _run(ctl.text);
    }
  }

  Future<void> _run(String text) async {
    final src = state.activeSource;
    if (src == null) return;
    final gen = ++_gen;
    if (text.trim().length < 2) {
      setState(() {
        results = {};
        searching = false;
      });
      return;
    }
    setState(() => searching = true);
    final first = results.values.every((l) => l.isEmpty);
    bool stale() => !mounted || gen != _gen;
    // On a first search, channels show as soon as they are found, without waiting for movies and series.
    final r = await state.repo.searchAll(src.id, text, cancelled: stale, onPartial: (soFar) {
      if (first && !stale() && soFar.values.any((l) => l.isNotEmpty)) setState(() => results = soFar);
    });
    if (stale()) return;
    setState(() {
      // A new search starts from all languages; a refresh of the same one keeps the filter.
      if (!r.values.any((l) => l.any((i) => i.lang == lang))) lang = null;
      results = r;
      searching = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final total = results.values.fold<int>(0, (a, b) => a + b.length);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      PageHeader('Search', subtitle: state.activeSource?.name),
      Padding(
        padding: EdgeInsets.fromLTRB(context.gutter, 0, context.gutter, 16),
        child: TvEditGate(child: TextField(
          controller: ctl,
          focusNode: focus,
          style: const TextStyle(fontSize: 17),
          onChanged: (v) {
            _debounce?.cancel();
            // Typing with a remote is slow: wait a little longer so half-typed words are not searched.
            _debounce = Timer(Duration(milliseconds: isTv ? 450 : 250), () => _run(v));
          },
          decoration: InputDecoration(
            hintText: 'Channels, movies and series',
            hintStyle: TextStyle(color: p.ink3, fontSize: 17),
            contentPadding: const EdgeInsets.symmetric(vertical: 14),
            prefixIcon: Padding(
              padding: const EdgeInsets.only(left: 14, right: 8),
              child: Icon(LucideIcons.search, color: p.ink2, size: 22),
            ),
            suffixIcon: ctl.text.isEmpty
                ? null
                : IconBtn(LucideIcons.circleX, size: 18, color: p.ink3, tooltip: 'Clear', onTap: () {
                    ctl.clear();
                    _run('');
                  }),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
            focusedBorder:
                OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: p.accent, width: 2)),
          ),
        )),
      ),
      if (searching) const LinearProgressIndicator(minHeight: 2),
      Expanded(
        child: ctl.text.trim().length < 2
            ? const EmptyState(
                icon: LucideIcons.search, title: 'Search everything', message: 'Type at least two letters of a channel, movie or series.')
            : total == 0 && !searching
                ? EmptyState(icon: LucideIcons.search, title: 'No results for "${ctl.text.trim()}"')
                : _results(context),
      ),
    ]);
  }

  static const _types = [ContentType.live, ContentType.movie, ContentType.series];

  Widget _chip(String label, bool on, VoidCallback onTap) =>
      Padding(padding: const EdgeInsets.only(right: 8), child: OutlineBox(selected: on, onTap: onTap, child: Text(label)));

  Widget _chipRow(List<Widget> chips) => SizedBox(
        height: 48,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: EdgeInsets.fromLTRB(context.gutter, 4, context.gutter, 8),
          children: chips,
        ),
      );

  /// Every match, one type at a time, with a language filter: long result lists stay reachable.
  Widget _results(BuildContext context) {
    final found = [for (final t in _types) if ((results[t] ?? const []).isNotEmpty) t];
    if (found.isEmpty) return const SizedBox.shrink();
    final type = found.contains(kind) ? kind! : found.first;
    final all = results[type]!;
    final langs = <String, int>{};
    for (final i in all) {
      final l = i.lang;
      if (l != null && l.isNotEmpty) langs[l] = (langs[l] ?? 0) + 1;
    }
    final codes = langs.keys.toList()..sort();
    final picked = langs.containsKey(lang) ? lang : null;
    final list = picked == null ? all : all.where((i) => i.lang == picked).toList();
    String count(int n) => n >= Repository.searchLimit ? '$n+' : '$n';
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _chipRow([
        for (final t in found)
          _chip('${t == ContentType.live ? 'Channels' : t.label}  ${count(results[t]!.length)}', t == type,
              () => setState(() => kind = t)),
      ]),
      if (codes.isNotEmpty)
        _chipRow([
          _chip('All languages', picked == null, () => setState(() => lang = null)),
          for (final c in codes) _chip('$c  ${langs[c]}', picked == c, () => setState(() => lang = c)),
        ]),
      Expanded(
        child: LayoutBuilder(builder: (context, c) {
          final width = c.maxWidth - context.gutter * 2;
          final live = type == ContentType.live;
          final cols = live ? (width / 360).floor().clamp(1, 5) : (width / 168).floor().clamp(2, 12);
          final cellW = (width - (live ? 8 : 18) * (cols - 1)) / cols;
          return GridView.builder(
            key: ValueKey('$type $picked ${ctl.text}'),
            padding: EdgeInsets.fromLTRB(context.gutter, 6, context.gutter, 40),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: cols,
              crossAxisSpacing: live ? 8 : 18,
              mainAxisSpacing: live ? 4 : 14,
              mainAxisExtent: live ? 64 : cellW * 1.5 + PosterCard.captionHeight + 6,
            ),
            itemCount: list.length,
            itemBuilder: (_, i) {
              final it = list[i];
              void favorite() => state.repo.toggleFavorite(it.sourceId, it.type, it.id);
              if (live) {
                return ChannelCard(
                  item: it,
                  onTap: () => openItem(context, it, channels: list),
                  onFavorite: favorite,
                  onMenu: (pos) => showItemMenu(context, it, pos,
                      onOpen: () => openItem(context, it), onGuide: () => openGuide(context, it)),
                );
              }
              return PosterCard(
                item: it,
                onTap: () => openItem(context, it),
                onFavorite: favorite,
                onMenu: (pos) => showItemMenu(context, it, pos,
                    onOpen: () => openItem(context, it), openLabel: 'Show details'),
              );
            },
          );
        }),
      ),
    ]);
  }
}
