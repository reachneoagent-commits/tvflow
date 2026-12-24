import 'dart:convert';
import 'dart:io';

/// A WireGuard file that cannot be used; [message] says why, for the user.
class WgError implements Exception {
  WgError(this.message);
  final String message;
  @override
  String toString() => message;
}

class WgPeer {
  WgPeer({required this.publicKey, this.presharedKey = '', required this.host, required this.port, required this.allowedIps, this.keepalive = 0});
  final String publicKey, presharedKey, host;
  final int port, keepalive;
  final List<String> allowedIps;
}

/// A standard WireGuard configuration file, as VPN providers and home routers hand out.
class WgConfig {
  WgConfig({required this.privateKey, required this.addresses, required this.dns, required this.mtu, required this.peers});
  final String privateKey;
  final List<String> addresses, dns;
  final int mtu;
  final List<WgPeer> peers;

  /// The server's name, for showing.
  String get server => peers.first.host;

  /// The text of a file the user chose. Windows programs may save it as UTF-16.
  static Future<String> read(File file) async {
    if (await file.length() > 64 * 1024) throw WgError(_notWireGuard);
    final b = await file.readAsBytes();
    if (b.length >= 2 && (b[0] == 0xFF && b[1] == 0xFE || b[0] == 0xFE && b[1] == 0xFF)) {
      final lo = b[0] == 0xFF ? 0 : 1;
      return String.fromCharCodes([for (var i = 2; i + 1 < b.length; i += 2) b[i + lo] | b[i + 1 - lo] << 8]);
    }
    return utf8.decode(b, allowMalformed: true);
  }

  static const _notWireGuard = 'This is not a WireGuard file. It should have an [Interface] part and a [Peer] part.';

  static WgConfig parse(String text) {
    final interface = <String, List<String>>{};
    final peers = <Map<String, List<String>>>[];
    Map<String, List<String>>? section;
    for (var line in const LineSplitter().convert(text.replaceFirst('\uFEFF', ''))) {
      line = line.split('#').first.split(';').first.trim();
      if (line.isEmpty) continue;
      if (line.startsWith('[')) {
        section = switch (line.toLowerCase()) {
          '[interface]' => interface,
          '[peer]' => (peers..add({})).last,
          _ => null,
        };
        continue;
      }
      final i = line.indexOf('=');
      if (i < 1 || section == null) continue;
      final values = line.substring(i + 1).split(',').map((v) => v.trim()).where((v) => v.isNotEmpty);
      section.putIfAbsent(line.substring(0, i).trim().toLowerCase(), () => []).addAll(values);
    }
    if (interface.isEmpty || peers.isEmpty) {
      throw WgError(_notWireGuard);
    }
    if (interface.keys.any(const {'jc', 'jmin', 'jmax', 's1', 's2', 'h1', 'h2', 'h3', 'h4'}.contains)) {
      throw WgError('This is an AmneziaWG file. TVflow works with standard WireGuard files only.');
    }

    String key(Map<String, List<String>> from, String name, String label, {bool optional = false}) {
      final v = from[name]?.firstOrNull ?? '';
      if (v.isEmpty && optional) return '';
      try {
        if (base64.decode(v).length == 32) return v;
      } on FormatException {
        // Reported below.
      }
      throw WgError('The $label is missing or not complete. Copy the whole file again.');
    }

    String address(String v) {
      final ip = v.split('/').first;
      if (InternetAddress.tryParse(ip) == null) throw WgError('"$v" is not a valid address.');
      return ip;
    }

    final out = <WgPeer>[];
    for (final p in peers) {
      final ep = p['endpoint']?.firstOrNull ?? '';
      final m = RegExp(r'^(?:\[([^\]]+)\]|([^:\s]+)):(\d{1,5})$').firstMatch(ep);
      final port = int.tryParse(m?.group(3) ?? '') ?? 0;
      if (m == null || port < 1 || port > 65535) {
        throw WgError('The server address (Endpoint) is missing or not valid.');
      }
      final allowed = p['allowedips'] ?? const [];
      for (final a in allowed) {
        address(a);
      }
      out.add(WgPeer(
        publicKey: key(p, 'publickey', 'public key'),
        presharedKey: key(p, 'presharedkey', 'preshared key', optional: true),
        host: m.group(1) ?? m.group(2)!,
        port: port,
        allowedIps: [for (final a in allowed) a.contains('/') ? a : '$a/${a.contains(':') ? 128 : 32}'],
        keepalive: int.tryParse(p['persistentkeepalive']?.firstOrNull ?? '') ?? 0,
      ));
    }
    final all = {for (final p in out) ...p.allowedIps};
    if (!all.contains('0.0.0.0/0') && !(all.contains('0.0.0.0/1') && all.contains('128.0.0.0/1'))) {
      throw WgError('This file only covers some addresses, so channels would not load through it. '
          'Ask for a "full tunnel" file (AllowedIPs = 0.0.0.0/0).');
    }
    final addresses = [for (final a in interface['address'] ?? const <String>[]) address(a)];
    if (addresses.isEmpty) throw WgError('The Address line is missing.');
    return WgConfig(
      privateKey: key(interface, 'privatekey', 'private key'),
      addresses: addresses,
      // DNS may also list search domains, which are not needed. Without any, a public one is asked through the VPN.
      dns: [for (final d in interface['dns'] ?? const <String>[]) if (InternetAddress.tryParse(d) != null) d],
      mtu: int.tryParse(interface['mtu']?.firstOrNull ?? '') ?? 0,
      peers: out,
    );
  }

  /// What the VPN engine is given. [resolve] turns a server name into an address.
  Future<Map<String, Object>> toEngine({required int port, required String token, required Future<String> Function(String host) resolve}) async => {
        'privateKey': privateKey,
        'addresses': addresses,
        'dns': dns.isEmpty ? ['1.1.1.1', '9.9.9.9'] : dns,
        'mtu': mtu,
        'port': port,
        'token': token,
        'peers': [
          for (final p in peers)
            {
              'publicKey': p.publicKey,
              'presharedKey': p.presharedKey,
              'endpoint': await () async {
                final ip = await resolve(p.host);
                return ip.contains(':') ? '[$ip]:${p.port}' : '$ip:${p.port}';
              }(),
              'allowedIps': p.allowedIps,
              'keepalive': p.keepalive,
            },
        ],
      };
}
