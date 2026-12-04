import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/platform.dart';
import '../../core/regions.dart';
import '../../data/repository.dart';
import '../../data/sources/models.dart';
import '../../state/app_state.dart';
import '../theme.dart';
import '../widgets.dart';

/// Tick the languages and countries to keep; every other category is hidden.
Future<void> showRegionPicker(BuildContext context, String sourceId, List<ContentType> types) =>
    showDialog(context: context, builder: (_) => _RegionPicker(sourceId: sourceId, types: types));

class _RegionPicker extends StatefulWidget {
  const _RegionPicker({required this.sourceId, required this.types});
  final String sourceId;
  final List<ContentType> types;
  @override
  State<_RegionPicker> createState() => _RegionPickerState();
}

class _RegionPickerState extends State<_RegionPicker> {
  late final AppState state = AppScope.read(context);
  List<RegionInfo>? regions;
  final picked = <String>{};
  bool saving = false;

  @override
  void initState() {
    super.initState();
    () async {
      final r = await state.repo.regions(widget.sourceId, widget.types);
      if (!mounted) return;
      setState(() {
        regions = r;
        picked.addAll([for (final x in r) if (x.shown) x.name]);
      });
    }();
  }

  Future<void> _save() async {
    setState(() => saving = true);
    final needGuide = await state.repo.showRegions(widget.sourceId, widget.types, picked);
    // The guide is only saved for visible channels, so fetch it for those that came back.
    final source = await state.repo.source(widget.sourceId);
    if (needGuide && source != null && source.epgEnabled) unawaited(state.catalog.refreshEpg(source));
    if (mounted) Navigator.pop(context);
  }

  String _detail(RegionInfo r) => [
        for (final t in widget.types)
          if (r.categories[t] != null) '${r.categories[t]} ${t == ContentType.live ? 'live' : t.label.toLowerCase()}',
      ].join(' · ');

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final list = regions;
    final what = widget.types.length > 1
        ? 'Languages & countries'
        : '${widget.types.first == ContentType.live ? 'Live TV' : widget.types.first.label}: languages & countries';
    return Dialog(
      child: SizedBox(
        width: context.dialogW(560),
        height: (MediaQuery.sizeOf(context).height - 80).clamp(0.0, 640.0),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 20, 12, 0),
            child: Row(children: [
              Expanded(child: Text(what, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700))),
              IconBtn(LucideIcons.x, onTap: () => Navigator.pop(context)),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 4, 16, 8),
            child: Row(children: [
              Expanded(
                child: Text('Found in this playlist. Only the ticked ones are shown; nothing is deleted.',
                    style: TextStyle(color: p.ink2, fontSize: 13)),
              ),
              TextButton(
                  onPressed: list == null ? null : () => setState(() => picked.addAll(list.map((r) => r.name))),
                  child: const Text('All')),
              TextButton(onPressed: () => setState(picked.clear), child: const Text('None')),
            ]),
          ),
          Expanded(
            child: list == null
                ? const Center(child: CircularProgressIndicator())
                : list.isEmpty
                    ? const EmptyState(icon: LucideIcons.languages, title: 'No categories yet')
                    : ListView.builder(
                        itemCount: list.length,
                        itemBuilder: (_, i) {
                          final r = list[i];
                          final on = picked.contains(r.name);
                          return Pressable(
                            radius: 0,
                            onTap: () => setState(() => on ? picked.remove(r.name) : picked.add(r.name)),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 9),
                              child: Row(children: [
                                Icon(on ? LucideIcons.squareCheckBig : LucideIcons.square,
                                    size: 21, color: on ? p.accent : p.ink3),
                                const SizedBox(width: 14),
                                Expanded(
                                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                    Text(r.name == otherRegion ? 'Other (no language in the name)' : r.name,
                                        style: TextStyle(fontSize: 15, color: p.ink)),
                                    Text('${_detail(r)} categories · ${r.titles} titles',
                                        style: TextStyle(fontSize: 12, color: p.ink2)),
                                  ]),
                                ),
                              ]),
                            ),
                          );
                        },
                      ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 10, 16, 16),
            child: Row(children: [
              Expanded(
                child: Text(
                    picked.isEmpty ? 'Tick at least one.' : '${picked.length} of ${list?.length ?? 0} selected',
                    style: TextStyle(color: p.ink2, fontSize: 13)),
              ),
              TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
              const SizedBox(width: 8),
              PrimaryButton(
                  label: saving ? 'Saving…' : 'Show selected',
                  icon: LucideIcons.check,
                  onPressed: saving || picked.isEmpty ? null : _save),
            ]),
          ),
        ]),
      ),
    );
  }
}
