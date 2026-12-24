import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:bonsoir/bonsoir.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:xml/xml.dart';

import 'cast_backends.dart';

/// One search of the local network for TVs. Three ways at once, because each misses some:
/// Bonjour (Chromecast, AirPlay), SSDP (smart TVs, Roku, and Chromecasts again), and asking every
/// address nearby directly, for routers that do not pass searches between Wi-Fi and cable.
class CastDiscovery {
  CastDiscovery(this.onFound);
  final void Function(CastTarget) onFound;

  /// The system refused to let the app search (macOS: Privacy & Security > Local Network).
  bool blocked = false;
  bool _done = false;
  final _asked = <String>{};
  final _pending = <Future<void>>[];

  Future<void> run({Duration timeout = const Duration(seconds: 8)}) async {
    final nets = await _networks();
    final mine = {for (final n in nets) for (final a in n.addresses) a.address};
    void found(CastTarget t) {
      if (!_done && !mine.contains(t.host) && !t.host.startsWith('127.')) onFound(t); // not this device itself
    }

    await Future.wait([
      _bonjour('_googlecast._tcp', (s, host) {
        found(CastTarget(
            id: 'cc:$host:${s.port}', name: s.attributes['fn'] ?? s.name, kind: CastKind.chromecast, host: host, port: s.port));
      }, timeout),
      _bonjour('_airplay._tcp', (s, host) {
        found(CastTarget(id: 'ap:$host', name: s.name, kind: CastKind.airplay, host: host, port: s.port));
      }, timeout),
      for (final n in nets) _ssdp(n, found, timeout),
      Future.delayed(const Duration(milliseconds: 1500), () => _sweep(nets, found)).timeout(timeout, onTimeout: () {}),
    ]);
    await Future.wait(_pending);
    _done = true;
  }

  /// Home network connections. VPNs, phones' mobile data and virtual machines have no TVs behind them,
  /// and a search sent there never reaches the living room.
  static Future<List<NetworkInterface>> _networks() async {
    try {
      final all = await NetworkInterface.list(type: InternetAddressType.IPv4);
      return [
        for (final n in all)
          if (!_virtual.hasMatch(n.name) && n.addresses.any((a) => isHomeAddress(a.address))) n,
      ];
    } catch (_) {
      return [];
    }
  }

  static final _virtual = RegExp(
      r'^(utun|tun|tap|ppp|ipsec|wg|rmnet|ccmni|pdp_ip|awdl|llw|bridge|docker|veth|vmnet|vbox)|tailscale|wireguard|vpn|vethernet|virtual|loopback',
      caseSensitive: false);

  static bool isHomeAddress(String ip) => RegExp(r'^(10\.|192\.168\.|172\.(1[6-9]|2\d|3[01])\.)').hasMatch(ip);

  Future<void> _bonjour(String type, void Function(BonsoirService, String) found, Duration timeout) async {
    BonsoirDiscovery? d;
    try {
      d = BonsoirDiscovery(type: type);
      await d.initialize();
      d.eventStream!.listen((e) {
        switch (e) {
          case BonsoirDiscoveryServiceFoundEvent():
            e.service.resolve(d!.serviceResolver);
          case BonsoirDiscoveryServiceResolvedEvent():
            final host = e.service.hostAddresses.firstWhere((a) => !a.contains(':'), orElse: () => e.service.hostAddress ?? '');
            if (host.isNotEmpty && e.service.port > 0) found(e.service, host);
          default:
        }
      });
      await d.start();
      await Future.delayed(timeout);
    } catch (e) {
      debugPrint('Bonjour $type: $e');
    } finally {
      try {
        await d?.stop();
      } catch (_) {}
    }
  }

  static List<int> _search(String type, [String host = '239.255.255.250']) => utf8.encode(
      'M-SEARCH * HTTP/1.1\r\nHOST: $host:1900\r\nMAN: "ssdp:discover"\r\nMX: 1\r\nST: $type\r\n\r\n');

  static const _types = [
    'urn:schemas-upnp-org:device:MediaRenderer:1',
    'urn:schemas-upnp-org:service:AVTransport:1',
    'roku:ecp',
    'urn:dial-multiscreen-org:service:dial:1',
    'ssdp:all',
  ];

  Future<void> _ssdp(NetworkInterface net, void Function(CastTarget) found, Duration timeout) async {
    RawDatagramSocket? sock;
    try {
      final me = net.addresses.firstWhere((a) => isHomeAddress(a.address));
      sock = await RawDatagramSocket.bind(me, 0);
      // Send on this connection whatever a VPN did to the default route.
      sock.setRawOption(
          RawSocketOption(RawSocketOption.levelIPv4, RawSocketOption.IPv4MulticastInterface, me.rawAddress));
      sock.multicastHops = 4;
      sock.listen((ev) {
        if (ev != RawSocketEvent.read) return;
        for (var dg = sock!.receive(); dg != null; dg = sock.receive()) {
          final text = utf8.decode(dg.data, allowMalformed: true);
          final loc = RegExp(r'^location:\s*(\S+)', caseSensitive: false, multiLine: true).firstMatch(text)?.group(1);
          // Only believe a device about itself.
          if (loc != null && Uri.tryParse(loc)?.host == dg.address.address) _pending.add(_describe(loc, found));
        }
      }, onError: (Object e) {
        // macOS answers "no route to host" when Local Network is switched off for the app.
        if (Platform.isMacOS && e is SocketException && e.osError?.errorCode == 65) blocked = true;
      });
      final group = InternetAddress('239.255.255.250');
      final end = DateTime.now().add(timeout);
      // Wi-Fi drops some of these, and a TV waking up misses the first ones: ask again.
      for (final wait in const [0, 700, 1500, 2500]) {
        await Future.delayed(Duration(milliseconds: wait));
        for (final t in _types) {
          sock.send(_search(t), group, 1900);
          await Future.delayed(const Duration(milliseconds: 40));
        }
      }
      if (nearby(me.address).isNotEmpty) {
        for (final h in nearby(me.address)) {
          sock.send(_search('ssdp:all', h), InternetAddress(h), 1900);
          await Future.delayed(const Duration(milliseconds: 2));
        }
      }
      final left = end.difference(DateTime.now());
      if (left > Duration.zero) await Future.delayed(left);
    } catch (e) {
      debugPrint('SSDP ${net.name}: $e');
    } finally {
      sock?.close();
    }
  }

  /// The other addresses in this device's part of the network.
  static List<String> nearby(String ip) {
    final p = ip.split('.');
    if (p.length != 4) return [];
    return [
      for (var i = 1; i < 255; i++)
        if ('$i' != p[3]) '${p[0]}.${p[1]}.${p[2]}.$i',
    ];
  }

  Future<void> _sweep(List<NetworkInterface> nets, void Function(CastTarget) found) async {
    final hosts = {for (final n in nets) for (final a in n.addresses) if (isHomeAddress(a.address)) ...nearby(a.address)};
    final jobs = [for (final h in hosts) (h, 8009), for (final h in hosts) (h, 8060)].iterator;
    Future<void> worker() async {
      while (!_done && jobs.moveNext()) {
        final (h, port) = jobs.current;
        if (await answers(h, port, const Duration(milliseconds: 600))) {
          await _describe(port == 8060 ? 'http://$h:8060/' : 'http://$h:8008/ssdp/device-desc.xml', found);
        }
      }
    }

    await Future.wait([for (var i = 0; i < 48; i++) worker()]);
  }

  static Future<bool> answers(String host, int port, [Duration timeout = const Duration(seconds: 1)]) async {
    try {
      (await Socket.connect(host, port, timeout: timeout)).destroy();
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Works out what kind of device answered, from the page it describes itself on.
  Future<void> _describe(String location, void Function(CastTarget) found) async {
    if (!_asked.add(location)) return;
    try {
      final uri = Uri.parse(location);
      final host = uri.host;
      if (uri.port == 8060) {
        final r = await http.get(uri.replace(path: '/query/device-info')).timeout(const Duration(seconds: 4));
        final x = XmlDocument.parse(r.body);
        final name = x.findAllElements('user-device-name').firstOrNull?.innerText ??
            x.findAllElements('friendly-device-name').firstOrNull?.innerText ??
            'Roku';
        found(CastTarget(id: 'roku:$host', name: name, kind: CastKind.roku, host: host, port: 8060));
        return;
      }
      final r = await http.get(uri).timeout(const Duration(seconds: 4));
      final x = XmlDocument.parse(utf8.decode(r.bodyBytes, allowMalformed: true));
      final name = x.findAllElements('friendlyName').firstOrNull?.innerText.trim() ?? host;
      if (uri.port == 8008 && await answers(host, 8009)) {
        found(CastTarget(id: 'cc:$host:8009', name: name, kind: CastKind.chromecast, host: host, port: 8009));
        return;
      }
      for (final s in x.findAllElements('service')) {
        final type = s.findElements('serviceType').firstOrNull?.innerText ?? '';
        final ctl = s.findElements('controlURL').firstOrNull?.innerText.trim();
        if (!type.contains('AVTransport') || ctl == null) continue;
        found(CastTarget(
          id: 'dlna:$host:$name',
          name: name,
          kind: CastKind.dlna,
          host: host,
          port: uri.port,
          controlUrl: uri.resolve(ctl).toString(),
        ));
        return;
      }
    } catch (_) {}
  }
}
