import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:tvflow/data/services/secrets.dart';
import 'package:tvflow/ui/screens/settings/vpn_settings.dart';
import 'package:tvflow/vpn/vpn_service.dart';
import 'package:tvflow/vpn/wg_config.dart';

final _k = base64.encode(List.filled(32, 7));
String conf({String extra = '', String allowed = '0.0.0.0/0, ::/0', String endpoint = '192.0.2.9:51820', String? key}) => '''
[Interface]
PrivateKey = ${key ?? _k}
Address = 10.2.0.2/32, fd00::2/128
DNS = 10.2.0.1, lan
$extra
[Peer] # home
PublicKey = $_k
AllowedIPs = $allowed
Endpoint = $endpoint
''';

/// Stands in for the engine: reports connected, or not, and stops when told to.
Future<String> fakeEngine(Directory d, {bool connected = true, int port = 45678}) async {
  final f = File('${d.path}/engine.sh');
  await f.writeAsString('''#!/bin/bash
read -r line
echo "\$line" > "${d.path}/got.json"
echo '{"event":"ready","port":$port,"connected":false}'
echo '{"event":"status","connected":$connected}'
echo '{"event":"stats","connected":true,"received":1000,"sent":500,"handshake":1700000000}'
sleep 0.5
echo '{"event":"stats","connected":true,"received":1001000,"sent":500,"handshake":1700000000}'
while [ ! -f "${d.path}/drop" ]; do read -r -t 1 x; [ \$? -eq 1 ] && exit 0; done
rm "${d.path}/drop"
echo '{"event":"status","connected":false}'
sleep 30
''');
  await Process.run('chmod', ['+x', f.path]);
  return f.path;
}

Matcher says(String part) => throwsA(isA<WgError>().having((e) => e.message, 'message', contains(part)));

void main() {
  test('reads a standard WireGuard file', () async {
    final c = WgConfig.parse('\uFEFF${conf(extra: 'MTU = 1380\nPostUp = echo hi', endpoint: 'vpn.example.com:51820')}'.replaceAll('\n', '\r\n'));
    expect(c.server, 'vpn.example.com');
    expect(c.addresses, ['10.2.0.2', 'fd00::2']);
    expect(c.dns, ['10.2.0.1'], reason: 'search domains are left out');
    final e = await c.toEngine(port: 0, token: 't', resolve: (h) async => '2001:db8::1');
    expect(e['mtu'], 1380);
    expect((e['peers'] as List).single['endpoint'], '[2001:db8::1]:51820');
  });

  test('the Mac app may show the file window', () {
    for (final f in ['Release', 'DebugProfile']) {
      expect(File('macos/Runner/$f.entitlements').readAsStringSync(),
          contains(RegExp(r'files\.user-selected\.read-write</key>\s*<true/>')), reason: f);
    }
  });

  test('reads files as other programs save them', () async {
    final dir = await Directory.systemTemp.createTemp('tvflow-wg');
    final f = File('${dir.path}/a.conf');
    final units = conf().codeUnits;
    for (final bytes in [
      utf8.encode('\uFEFF${conf()}'),
      [0xFF, 0xFE, for (final u in units) ...[u & 255, u >> 8]],
      [0xFE, 0xFF, for (final u in units) ...[u >> 8, u & 255]],
      [0x23, 0xE9, 0x0A, ...units],
    ]) {
      await f.writeAsBytes(bytes);
      expect(WgConfig.parse(await WgConfig.read(f)).server, '192.0.2.9');
    }
    await f.writeAsBytes(List.filled(70000, 65));
    await expectLater(WgConfig.read(f), says('not a WireGuard file'));
    await dir.delete(recursive: true);
  });

  test('says what is wrong with a file', () {
    expect(() => WgConfig.parse('#EXTM3U'), says('not a WireGuard file'));
    expect(() => WgConfig.parse(conf(key: 'abc')), says('private key'));
    expect(() => WgConfig.parse(conf(endpoint: 'vpn.example.com')), says('Endpoint'));
    expect(() => WgConfig.parse(conf(allowed: '192.168.1.0/24')), says('full tunnel'));
    expect(() => WgConfig.parse(conf(extra: 'Jc = 4')), says('AmneziaWG'));
  });

  test('numbers read well', () {
    expect(dataSize(999), '999 B');
    expect(dataSize(12200000), '12 MB');
    expect(dataSize(1500000000), '1.5 GB');
    expect(mbps(125000), '1.0 Mbps');
    expect(duration(const Duration(seconds: 58)), '0:58');
    expect(duration(const Duration(hours: 2, minutes: 3, seconds: 4)), '2:03:04');
    expect(ago(const Duration(seconds: 11)), '11 seconds ago');
    expect(ago(const Duration(seconds: 125)), '2 min ago');
    expect(countryName('CA'), 'Canada');
    expect(countryName('XX'), 'XX');
  });

  test('home network addresses are reached directly, all others are not', () {
    for (final h in ['192.168.1.5', '10.0.0.1', '172.20.1.1', '127.0.0.1', 'nas.local', 'localhost', 'fe80::1', 'fd12::1']) {
      expect(VpnService.isLocal(h), isTrue, reason: h);
    }
    for (final h in ['example.com', '8.8.8.8', '172.32.0.1', '192.169.1.1', '2606:4700::1']) {
      expect(VpnService.isLocal(h), isFalse, reason: h);
    }
  });

  group('service', () {
    late Directory dir;
    late SecretsStore secrets;
    late VpnService vpn;
    bool? saved;
    setUp(() async {
      dir = await Directory.systemTemp.createTemp('tvflow-vpn');
      secrets = SecretsStore(File('${dir.path}/secrets.json'));
      vpn = VpnService.instance = VpnService.forTest();
      saved = null;
    });
    tearDown(() async {
      vpn.dispose();
      await dir.delete(recursive: true);
    });
    Future<void> init(String? engine, {bool on = false}) =>
        vpn.init(secrets, on: on, remember: (v) async => saved = v, engine: engine);
    Future<void> until(VpnStatus s) async {
      for (var i = 0; i < 100 && vpn.status != s; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      expect(vpn.status, s);
    }

    test('off: nothing changes', () async {
      await init(await fakeEngine(dir));
      await vpn.setConfig(conf(), name: 'home.conf');
      expect(vpn.name, 'home');
      expect(vpn.enabled, isFalse);
      expect(vpn.findProxy(Uri.parse('http://example.com')), 'DIRECT');
      expect(vpn.playerProxy('http://example.com/1.ts'), '');
      expect(vpn.playerProxy('rtsp://example.com/1'), '');
    });

    test('on: web requests and streams go through it, and the setting is kept', () async {
      await init(await fakeEngine(dir));
      await vpn.setConfig(conf());
      await vpn.setEnabled(true);
      await until(VpnStatus.connected);
      expect(saved, isTrue);
      expect(vpn.findProxy(Uri.parse('https://example.com')), matches(r'^PROXY tvflow:\w{32}@127\.0\.0\.1:45678$'));
      expect(vpn.findProxy(Uri.parse('http://192.168.1.9:8009')), 'DIRECT');
      expect(vpn.playerProxy('http://example.com/1.ts'), matches(r'^http://tvflow:\w{32}@127\.0\.0\.1:45678$'));
      expect(vpn.playerProxy('/films/a.mp4'), '');
      expect(() => vpn.playerProxy('rtsp://example.com/1'), says('cannot go through the VPN'));
      await vpn.setEnabled(false);
      expect(saved, isFalse);
      expect(vpn.findProxy(Uri.parse('https://example.com')), 'DIRECT');
    });

    test('shows the traffic while connected, and only then', () async {
      await init(await fakeEngine(dir));
      await vpn.setConfig(conf());
      expect(vpn.traffic.value, isNull);
      await vpn.setEnabled(true);
      for (var i = 0; i < 100 && (vpn.traffic.value?.received ?? 0) < 1001000; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      final t = vpn.traffic.value!;
      expect(t.received, 1001000);
      expect(t.sent, 500);
      expect(t.down, inInclusiveRange(1e6, 2.1e6), reason: '1 MB in about half a second');
      expect(t.up, 0);
      expect(t.confirmed, DateTime.fromMillisecondsSinceEpoch(1700000000000));
      await vpn.setEnabled(false);
      expect(vpn.traffic.value, isNull);
    });

    test('measures the speed, and stops in time', () async {
      final web = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      web.listen((r) async {
        try {
          for (var i = 0; i < 100; i++) {
            r.response.add(List.filled(12500, 0));
            await r.response.flush();
            await Future<void>.delayed(const Duration(milliseconds: 50));
          }
          await r.response.close();
        } catch (_) {}
      });
      final clock = Stopwatch()..start();
      final m = await vpn.measureSpeed(from: Uri.parse('http://127.0.0.1:${web.port}/'), limit: const Duration(seconds: 1));
      expect(clock.elapsed, lessThan(const Duration(seconds: 3)));
      expect(m, inInclusiveRange(1.0, 2.6), reason: '0.1 megabit every 50 ms or a little more');
      await web.close(force: true);
    });

    test('a dropped or missing VPN never lets a request out', () async {
      var reached = 0;
      final web = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      web.listen((r) {
        reached++;
        r.response.close();
      });
      await init(null, on: true); // Switched on, but there is no engine to run.
      expect(vpn.status, VpnStatus.lost);
      expect(vpn.streamProblem, isNotNull);
      await HttpOverrides.runWithHttpOverrides(() async {
        // The proxy is asked for every name that is not local, whatever it points to.
        final c = http.Client();
        await expectLater(c.get(Uri.parse('http://example.com:${web.port}/')), throwsA(anything));
        await c.get(Uri.parse('http://127.0.0.1:${web.port}/'));
        c.close();
      }, VpnHttpOverrides());
      expect(reached, 1);
      await web.close(force: true);

      await init(await fakeEngine(dir));
      await vpn.setConfig(conf());
      await vpn.setEnabled(true);
      await until(VpnStatus.connected);
      File('${dir.path}/drop').createSync();
      await until(VpnStatus.lost);
      expect(vpn.findProxy(Uri.parse('https://example.com')), startsWith('PROXY'));
      expect(vpn.streamProblem, contains('VPN is not connected'));
      await until(VpnStatus.connected); // It tries again by itself.
    });

    test('a bad file does not replace a working one', () async {
      await init(await fakeEngine(dir));
      await vpn.setConfig(conf(), name: 'good.conf');
      await expectLater(vpn.setConfig('nonsense', name: 'bad.conf'), says('not a WireGuard file'));
      expect(vpn.name, 'good');
      expect(secrets.get(SecretsStore.vpnConfig), contains('192.0.2.9'));
      await vpn.removeConfig();
      expect(File('${dir.path}/secrets.json').readAsStringSync(), isNot(contains('192.0.2.9')));
    });
  }, skip: Platform.isWindows);
}
