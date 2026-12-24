import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'cast_backends.dart';
import 'cast_discovery.dart';

/// What the player is showing right now, so the cast button knows what to send.
class CastSource {
  CastSource({required this.url, required this.title, this.subtitle, required this.isLive, required this.position});
  final String url;
  final String title;
  final String? subtitle;
  final bool isLive;
  Duration Function() position;
}

enum CastStatus { idle, connecting, casting, error }

/// Finds TVs on the local network and sends the playing stream to one of them.
class CastService extends ChangeNotifier {
  CastService._();
  static final instance = CastService._();

  final List<CastTarget> devices = [];
  bool scanning = false;
  CastSource? source;

  CastStatus status = CastStatus.idle;
  CastTarget? target;
  CastBackend? _backend;
  String? error;
  bool paused = false;
  Duration position = Duration.zero;
  Timer? _poll;

  /// The search could not run because the system does not let the app use the local network.
  bool blocked = false;

  /// TVs found before, kept on this device so they are offered at once.
  File? _file;
  List<CastTarget> _known = [];

  bool get casting => status == CastStatus.casting || status == CastStatus.connecting;

  /// Called when casting ends on its own or by the user, with where the TV got to.
  void Function(Duration position)? onStopped;

  /// Called before the TV opens the stream, so this device can let go of it first: many providers
  /// allow one connection.
  Future<void> Function()? onStarting;

  void setSource(CastSource? s) {
    source = s;
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Discovery

  /// Remembers found TVs in [file].
  void init(File file) {
    _file = file;
    try {
      _known = [for (final j in jsonDecode(file.readAsStringSync()) as List) ?CastTarget.fromJson(j)];
    } catch (_) {}
  }

  Future<void> scan() async {
    if (scanning) return;
    scanning = true;
    notifyListeners();
    final seen = <String>{};
    void add(CastTarget t) {
      seen.add(t.id);
      final i = devices.indexWhere((d) => d.id == t.id);
      if (i >= 0 && devices[i].name == t.name && devices[i].controlUrl == t.controlUrl) return;
      i >= 0 ? devices[i] = t : devices.add(t);
      _sort();
      notifyListeners();
    }

    final search = CastDiscovery(add);
    await Future.wait([
      search.run(),
      for (final k in _known)
        CastDiscovery.answers(k.host, k.port).then((up) {
          if (up && !seen.contains(k.id)) add(k);
        }),
    ]);
    // Only now drop the ones that did not answer, so the list does not empty while searching.
    devices.removeWhere((d) => !seen.contains(d.id) && d.id != target?.id);
    blocked = search.blocked && devices.isEmpty;
    scanning = false;
    _remember();
    notifyListeners();
  }

  /// The TV used last comes first; AirPlay last, as many Apple devices refuse other apps.
  void _sort() {
    int rank(CastTarget d) => d.id == _known.firstOrNull?.id ? -1 : d.kind.index == CastKind.airplay.index ? 9 : 0;
    devices.sort((a, b) {
      final r = rank(a) - rank(b);
      return r != 0 ? r : a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
  }

  void _remember({CastTarget? used}) {
    final ids = <String>{};
    _known = [?used, ..._known, ...devices].where((d) => ids.add(d.id)).map((d) => devices.where((x) => x.id == d.id).firstOrNull ?? d).take(20).toList();
    try {
      _file?.writeAsStringSync(jsonEncode(_known));
    } catch (_) {}
  }

  // ---------------------------------------------------------------------------
  // Casting

  CastBackend _backendFor(CastTarget t) => switch (t.kind) {
        CastKind.chromecast => ChromecastBackend(t.host, t.port),
        CastKind.dlna => DlnaBackend(t.controlUrl!),
        CastKind.roku => RokuBackend(t.host, t.port),
        CastKind.airplay => AirPlayBackend(t.host, t.port),
      };

  Future<void> start(CastTarget t) async {
    final s = source;
    if (s == null) {
      error = 'Start playing something first, then cast it.';
      status = CastStatus.error;
      notifyListeners();
      return;
    }
    // Moving to another TV or title continues from where the current one is.
    final pos = s.isLive ? Duration.zero : (casting && s == _sent ? position : s.position());
    final run = ++_run;
    await _end();
    _sent = s;
    target = t;
    position = pos;
    status = CastStatus.connecting;
    error = null;
    paused = false;
    notifyListeners();
    try {
      await onStarting?.call();
    } catch (_) {}
    final b = _backendFor(t);
    Object? why;
    for (final url in castUrls(s.url, live: s.isLive, kind: t.kind)) {
      if (run != _run) break;
      try {
        await b.load(CastMedia(url: url, title: s.title, subtitle: s.subtitle, isLive: s.isLive, start: pos));
        why = null;
        break;
      } catch (e) {
        why ??= e;
      }
    }
    if (run != _run) {
      // Stopped, or sent elsewhere, while the TV was still getting ready.
      try {
        await b.stop();
      } catch (_) {}
      b.dispose();
      return;
    }
    if (why == null) {
      _backend = b;
      status = CastStatus.casting;
      _remember(used: t);
      _poll = Timer.periodic(const Duration(seconds: 2), (_) => _tick());
      notifyListeners();
    } else {
      b.dispose();
      status = CastStatus.error;
      error = why is String ? why : 'The TV did not answer. Check that it is on and on the same network.';
      target = null;
      notifyListeners();
      onStopped?.call(pos);
    }
  }

  CastSource? _sent;
  int _run = 0;

  Future<void> _tick() async {
    final b = _backend;
    if (b == null) return;
    try {
      final p = await b.position();
      if (p != null) position = p;
      notifyListeners();
      _misses = 0;
    } on CastEnded {
      if (b == _backend) await stop();
    } catch (e) {
      // One missed answer is not a lost TV.
      if (b != _backend || (e is! String && ++_misses < 4)) return;
      error = e is String ? e : 'The connection to the TV was lost.';
      await stop();
    }
  }

  int _misses = 0;

  Future<void> togglePause() async {
    final b = _backend;
    if (b == null) return;
    try {
      paused ? await b.play() : await b.pause();
      paused = !paused;
    } catch (e) {
      error = '$e';
    }
    notifyListeners();
  }

  Future<void> seekBy(Duration d) async {
    final b = _backend;
    if (b == null || (source?.isLive ?? false)) return;
    final to = position + d;
    try {
      await b.seek(to < Duration.zero ? Duration.zero : to);
      position = to < Duration.zero ? Duration.zero : to;
    } catch (e) {
      error = '$e';
    }
    notifyListeners();
  }

  /// Stops the TV and hands playback back to this device.
  Future<void> stop() async {
    final pos = position;
    final was = casting;
    _run++;
    await _end();
    target = null;
    if (status != CastStatus.error) status = CastStatus.idle;
    paused = false;
    notifyListeners();
    if (was) onStopped?.call(pos);
  }

  Future<void> _end() async {
    _poll?.cancel();
    _poll = null;
    _misses = 0;
    final b = _backend;
    _backend = null;
    try {
      await b?.stop();
    } catch (_) {}
    b?.dispose();
  }
}
