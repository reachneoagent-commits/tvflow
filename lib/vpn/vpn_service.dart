import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:media_kit/media_kit.dart';

import '../data/services/secrets.dart';
import 'wg_config.dart';

enum VpnStatus { off, connecting, connected, lost }

/// Traffic of the current connection: totals in bytes, and bytes per second right now.
typedef VpnTraffic = ({int received, int sent, double down, double up, DateTime since, DateTime? confirmed});

/// The optional VPN: sends TVflow's own traffic, and nothing else on the device, through a
/// WireGuard server. The engine (vpn/) is a small program that offers the tunnel to TVflow as a
/// password-protected proxy on this device.
///
/// While the VPN is switched on, nothing falls back to the normal connection: if the tunnel is
/// down, loading fails.
class VpnService extends ChangeNotifier {
  VpnService._();
  static VpnService instance = VpnService._();
  @visibleForTesting
  VpnService.forTest();

  SecretsStore? _secrets;
  Future<void> Function(bool on)? _remember;
  String? _engine;

  bool enabled = false;
  VpnStatus status = VpnStatus.off;

  /// Why it is not connected, when known.
  String? problem;
  WgConfig? config;
  String name = '';

  /// Renewed every second while connected; null otherwise. Separate, so that only what shows it is redrawn.
  final traffic = ValueNotifier<VpnTraffic?>(null);
  final _sinceLast = Stopwatch();

  void _stats(Map e) {
    int n(String k) => (e[k] as num?)?.toInt() ?? 0;
    final last = traffic.value, seconds = _sinceLast.elapsedMilliseconds / 1000;
    _sinceLast
      ..reset()
      ..start();
    double rate(int now, int before) => seconds < 0.1 ? 0 : max(0, now - before) / seconds;
    traffic.value = (
      received: n('received'),
      sent: n('sent'),
      down: last == null ? 0 : rate(n('received'), last.received),
      up: last == null ? 0 : rate(n('sent'), last.sent),
      since: last?.since ?? DateTime.now(),
      confirmed: n('handshake') == 0 ? null : DateTime.fromMillisecondsSinceEpoch(n('handshake') * 1000),
    );
  }

  /// Whether this copy of TVflow includes the VPN engine.
  bool get available => _engine != null;

  final String _token = List.generate(32, (_) => Random.secure().nextInt(16).toRadixString(16)).join();
  int _port = 0;
  Process? _process;
  Timer? _timer;
  int _run = 0;
  int _tries = 0;

  // ---- set-up ---------------------------------------------------------------

  /// Reads the saved settings and connects when the VPN was left on. Waits for the engine, not
  /// for the server, so that nothing is loaded before the VPN is in the way.
  Future<void> init(SecretsStore secrets, {required bool on, required Future<void> Function(bool on) remember, String? engine}) async {
    _secrets = secrets;
    _remember = remember;
    _engine = engine ?? await _findEngine();
    final text = secrets.get(SecretsStore.vpnConfig);
    if (text != null) {
      try {
        config = WgConfig.parse(text);
        name = secrets.get(SecretsStore.vpnName) ?? '';
      } on WgError catch (e) {
        problem = e.message;
      }
    }
    enabled = on;
    if (enabled) await _start();
  }

  static Future<String?> _findEngine() async {
    String? path;
    if (kDebugMode) path = Platform.environment['TVFLOW_VPN_ENGINE'];
    final app = File(Platform.resolvedExecutable).parent.path;
    if (path != null) {
      // Development.
    } else if (Platform.isMacOS) {
      path = '$app/../Helpers/tvflow-vpn';
    } else if (Platform.isWindows) {
      path = '$app\\tvflow-vpn.exe';
    } else if (Platform.isAndroid) {
      try {
        final dir = await const MethodChannel('tvflow/device').invokeMethod<String>('libraryDir');
        path = '$dir/libtvflowvpn.so';
      } catch (_) {}
    }
    return path != null && File(path).existsSync() ? path : null;
  }

  /// Saves a WireGuard file. Throws [WgError] when it cannot be used, leaving the current one alone.
  Future<void> setConfig(String text, {String name = ''}) async {
    final c = WgConfig.parse(text);
    await _secrets!.set(SecretsStore.vpnConfig, text);
    this.name = name.replaceAll(RegExp(r'\.(conf|txt)$', caseSensitive: false), '').trim();
    await _secrets!.set(SecretsStore.vpnName, this.name);
    config = c;
    problem = null;
    enabled ? await _start() : notifyListeners();
  }

  Future<void> removeConfig() async {
    await setEnabled(false);
    await _secrets!.set(SecretsStore.vpnConfig, null);
    await _secrets!.set(SecretsStore.vpnName, null);
    config = null;
    name = '';
    problem = null;
    notifyListeners();
  }

  Future<void> setEnabled(bool on) async {
    if (on && (config == null || !available)) return;
    enabled = on;
    await _remember?.call(on);
    _tries = 0;
    on ? await _start() : _stop();
  }

  // ---- engine ---------------------------------------------------------------

  void _set(VpnStatus s, [String? why]) {
    if (s != VpnStatus.connected) traffic.value = null;
    if (status == s && problem == why) return;
    status = s;
    problem = why;
    notifyListeners();
  }

  void _kill() {
    _run++;
    _timer?.cancel();
    final p = _process;
    _process = null;
    // Closing its input ends the engine; the kill is for one that hangs.
    p?.stdin.close().ignore();
    p?.kill();
  }

  void _stop() {
    _kill();
    _set(VpnStatus.off);
  }

  Future<void> _start() async {
    _kill();
    final run = _run, c = config, engine = _engine;
    if (c == null || engine == null) {
      _set(VpnStatus.lost, c == null ? 'Add a WireGuard file first.' : 'This copy of TVflow does not include the VPN.');
      return;
    }
    if (status != VpnStatus.lost) _set(VpnStatus.connecting);
    try {
      final settings = await c.toEngine(port: _port, token: _token, resolve: _resolve);
      if (run != _run) return;
      final p = await Process.start(engine, const []);
      if (run != _run) {
        p.kill();
        return;
      }
      _process = p;
      final ready = Completer<void>();
      p.stderr.drain<void>().ignore();
      p.stdout.transform(utf8.decoder).transform(const LineSplitter()).listen((l) {
        if (run != _run) return;
        final e = jsonDecode(l) as Map;
        switch (e['event']) {
          case 'ready':
            _port = e['port'] as int;
            if (!ready.isCompleted) ready.complete();
            _retry(run, const Duration(seconds: 20), 'The VPN server does not answer. Check the internet connection, or try another WireGuard file.');
          case 'status':
            if (e['connected'] == true) {
              _tries = 0;
              _timer?.cancel();
              _set(VpnStatus.connected);
            } else if (status == VpnStatus.connected) {
              _set(VpnStatus.lost, 'The connection to the VPN server was lost.');
              _retry(run, const Duration(seconds: 1), problem!);
            }
          case 'stats':
            if (status == VpnStatus.connected) _stats(e);
          case 'error':
            problem = e['message'] as String?;
        }
      }, onDone: () {
        if (!ready.isCompleted) ready.complete();
        if (run != _run) return;
        _process = null;
        _retry(run, null, problem ?? 'The VPN stopped.');
      });
      p.stdin.writeln(jsonEncode(settings));
      p.stdin.flush().ignore();
      await ready.future.timeout(const Duration(seconds: 5), onTimeout: () {});
    } on SocketException {
      if (run == _run) _retry(run, null, 'The VPN server "${c.server}" could not be found. Check the internet connection.');
    } catch (e) {
      debugPrint('VPN: $e');
      if (run == _run) _retry(run, null, 'The VPN could not start on this device.');
    }
  }

  /// Starts again after [wait]; without it, says [why] at once and waits longer each time.
  void _retry(int run, Duration? wait, String why) {
    _timer?.cancel();
    if (wait == null) _set(VpnStatus.lost, why);
    _timer = Timer(wait ?? Duration(seconds: min(60, 2 << min(_tries++, 5))), () {
      if (run != _run || !enabled) return;
      _set(VpnStatus.lost, why);
      _start();
    });
  }

  static Future<String> _resolve(String host) async {
    if (InternetAddress.tryParse(host) != null) return host;
    final all = await InternetAddress.lookup(host).timeout(const Duration(seconds: 10), onTimeout: () => throw const SocketException('timeout'));
    return (all.where((a) => a.type == InternetAddressType.IPv4).firstOrNull ?? all.first).address;
  }

  // ---- routing ----------------------------------------------------------------

  /// Addresses on the home network (a TV being cast to, a local server) are reached directly.
  /// The engine follows the same rule.
  static bool isLocal(String host) {
    final h = host.toLowerCase();
    if (h == 'localhost' || h.endsWith('.local')) return true;
    final a = InternetAddress.tryParse(h);
    if (a == null) return false;
    if (a.isLoopback || a.isLinkLocal) return true;
    final b = a.rawAddress;
    if (b.length == 16) return (b[0] & 0xfe) == 0xfc;
    return b[0] == 10 || (b[0] == 172 && b[1] >= 16 && b[1] < 32) || (b[0] == 192 && b[1] == 168);
  }

  // Port 1 answers to nobody: until the engine runs, loading fails instead of going around the VPN.
  String get _proxy => 'tvflow:$_token@127.0.0.1:${_port == 0 ? 1 : _port}';

  String findProxy(Uri uri) {
    if (isLocal(uri.host)) return 'DIRECT';
    return enabled ? 'PROXY $_proxy' : HttpClient.findProxyFromEnvironment(uri);
  }

  /// The video player's proxy setting for [url]: empty for none. Throws when the VPN is on and
  /// this kind of stream cannot go through it.
  String playerProxy(String url) {
    if (!enabled) return '';
    final u = Uri.tryParse(url);
    if (u != null && (u.scheme.length < 2 || u.scheme == 'file' || isLocal(u.host))) return '';
    if (u == null || (u.scheme != 'http' && u.scheme != 'https')) {
      throw WgError('This stream uses a kind of address (${u?.scheme ?? 'unknown'}) that cannot go through the VPN, so it was not opened. '
          'Switch the VPN off in Settings > VPN to play it.');
    }
    return 'http://$_proxy';
  }

  /// Must be called before a player opens [url].
  Future<void> routePlayer(Player player, String url) async {
    final proxy = playerProxy(url);
    final n = player.platform;
    if (n is NativePlayer) await n.setProperty('http-proxy', proxy);
  }

  /// Said instead of the player's own message when a stream fails because the VPN is down.
  String? get streamProblem => enabled && status != VpnStatus.connected
      ? ['The VPN is not connected, so this was not loaded.', ?problem, 'See Settings > VPN.'].join(' ')
      : null;

  /// The address and country websites see. Asks Cloudflare, only when the user presses the button.
  Future<({String ip, String country})> whereAmI() async {
    final c = http.Client();
    try {
      final r = await c.get(Uri.https('www.cloudflare.com', '/cdn-cgi/trace')).timeout(const Duration(seconds: 20));
      String v(String k) => RegExp('^$k=(.*)\$', multiLine: true).firstMatch(r.body)?.group(1)?.trim() ?? '';
      if (r.statusCode != 200 || v('ip').isEmpty) throw const SocketException('no answer');
      return (ip: v('ip'), country: v('loc'));
    } finally {
      c.close();
    }
  }

  /// Megabits per second for a download from Cloudflare, over the connection TVflow is using now.
  /// Stops after [limit], so it uses at most about 50 MB. Only when the user presses the button.
  Future<double> measureSpeed({Uri? from, Duration limit = const Duration(seconds: 6)}) async {
    final c = http.Client();
    try {
      final r = await c
          .send(http.Request('GET', from ?? Uri.https('speed.cloudflare.com', '/__down', {'bytes': '50000000'})))
          .timeout(const Duration(seconds: 15));
      if (r.statusCode != 200) throw const SocketException('no answer');
      final clock = Stopwatch()..start();
      var bytes = 0;
      await for (final part in r.stream.timeout(const Duration(seconds: 10))) {
        bytes += part.length;
        if (clock.elapsed >= limit) break;
      }
      if (bytes == 0) throw const SocketException('no data');
      return bytes * 8 / max(1, clock.elapsedMicroseconds);
    } finally {
      c.close();
    }
  }

  @override
  void dispose() {
    _kill();
    traffic.dispose();
    super.dispose();
  }
}

/// Sends every web request TVflow makes through the VPN while it is on.
class VpnHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      super.createHttpClient(context)..findProxy = (u) => VpnService.instance.findProxy(u);
}
