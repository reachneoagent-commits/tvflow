import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../../core/platform.dart';
import '../../data/database/schema.dart';
import '../../state/app_state.dart';
import 'play_request.dart';

/// Settings every stream is opened with.
Future<void> tunePlayer(Player player, {required bool live, required String userAgent}) async {
  final n = player.platform;
  if (n is! NativePlayer) return;
  final props = {
    'user-agent': userAgent,
    'network-timeout': '20',
    if (live) 'cache-secs': '20',
    // After a stall, collect 3 seconds before carrying on. With mpv's 1 second, an uneven provider
    // stops the picture again and again.
    if (live) 'cache-pause-wait': '3',
    // Films: pick a dropped download up where it broke off. Live is reopened by the player instead.
    'stream-lavf-o': live ? '' : 'reconnect=1,reconnect_on_network_error=1,reconnect_delay_max=5',
    // TV sticks have little memory and slow storage: no cache file, and less kept behind.
    if (isTv) ...{'cache-on-disk': 'no', 'demuxer-max-back-bytes': '${16 * 1024 * 1024}'},
  };
  if (kDebugMode) {
    // Development: TVFLOW_MPV="name=value;name=value" tries other settings without a rebuild.
    for (final kv in (Platform.environment['TVFLOW_MPV'] ?? '').split(';')) {
      final i = kv.indexOf('=');
      if (i > 0) props[kv.substring(0, i)] = kv.substring(i + 1);
    }
  }
  for (final e in props.entries) {
    await n.setProperty(e.key, e.value);
  }
}

/// How long to wait before each new try after a stream drops; the list's length is the most tries.
const reconnectDelays = [
  Duration(milliseconds: 500),
  Duration(seconds: 1),
  Duration(seconds: 2),
  Duration(seconds: 4),
  Duration(seconds: 8),
];

/// True when a film or episode "ended" well before its end, which means the download was cut off.
bool endedEarly(Duration position, Duration duration) =>
    duration > const Duration(minutes: 1) &&
    duration - position > Duration(seconds: (duration.inSeconds * 0.05).round().clamp(20, 300));

/// Saves where a movie/episode stopped (live channels are recorded when opened).
Future<void> saveWatchProgress(AppState state, PlayRequest r, Duration position, Duration duration,
    {bool notify = true}) async {
  if (r.kind != PlayKind.movie && r.kind != PlayKind.episode) return;
  if (position < const Duration(seconds: 5)) return;
  final e = r.episode;
  await state.repo.recordWatch(
      sourceId: r.item.sourceId,
      type: r.kind == PlayKind.movie ? 'movie' : 'episode',
      itemId: r.kind == PlayKind.movie ? r.item.id : e!.id,
      seriesId: r.kind == PlayKind.movie ? null : r.item.id,
      name: r.item.name,
      icon: r.item.icon,
      season: e?.season,
      episode: e?.episode,
      positionMs: position.inMilliseconds,
      durationMs: duration.inMilliseconds,
      notify: notify);
}

/// A playing stream that outlives the full-screen player (picture in picture).
class PlayerSession {
  PlayerSession({
    required this.state,
    required this.player,
    required this.video,
    required this.req,
    required this.source,
    required this.volume,
    required this.rate,
  });

  final AppState state;
  final Player player;
  final VideoController video;
  final PlayRequest req;
  final Source? source;
  final double volume, rate;
  Timer? _save;

  /// Keeps recording progress while the player is minimized.
  void startSaving() {
    _save?.cancel();
    _save = Timer.periodic(const Duration(seconds: 10), (_) => _saveNow(notify: false));
  }

  void stopSaving() {
    _save?.cancel();
    _save = null;
  }

  Future<void> _saveNow({bool notify = true}) =>
      saveWatchProgress(state, req, player.state.position, player.state.duration, notify: notify);

  /// Stops playback for good.
  Future<void> close() async {
    stopSaving();
    await _saveNow();
    await player.dispose();
  }
}

/// Holds the minimized player, if any. Only one stream plays at a time.
class PlayerHub {
  static final current = ValueNotifier<PlayerSession?>(null);

  static void minimize(PlayerSession s) {
    s.startSaving();
    current.value = s;
  }

  /// Hands the session back to the full-screen player.
  static PlayerSession? take() {
    final s = current.value;
    s?.stopSaving();
    current.value = null;
    return s;
  }

  /// Closes the minimized player (the user pressed x, or started something new).
  static Future<void> discard() async {
    final s = current.value;
    current.value = null;
    await s?.close();
  }
}
