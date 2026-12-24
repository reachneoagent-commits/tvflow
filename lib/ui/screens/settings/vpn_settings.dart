import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/platform.dart';
import '../../../vpn/vpn_service.dart';
import '../../../vpn/wg_config.dart';
import '../../navigation.dart';
import '../../player/player_session.dart';
import '../../theme.dart';
import '../../widgets.dart';
import '../phone_setup_screen.dart';

/// Settings > VPN: the user's own WireGuard file, and a switch.
class VpnSettingsPane extends StatefulWidget {
  const VpnSettingsPane({super.key});
  @override
  State<VpnSettingsPane> createState() => _VpnSettingsPaneState();
}

class _VpnSettingsPaneState extends State<VpnSettingsPane> {
  final vpn = VpnService.instance;
  ({String ip, String country})? address;
  String? addressProblem, speed;
  bool checking = false, measuring = false;
  late VpnStatus _was = vpn.status;

  @override
  void initState() {
    super.initState();
    vpn.addListener(_changed);
    if (_was == VpnStatus.connected) _check();
  }

  @override
  void dispose() {
    vpn.removeListener(_changed);
    super.dispose();
  }

  /// Another connection has another address and speed.
  void _changed() {
    if (vpn.status == _was) return;
    _was = vpn.status;
    _forget();
    if (_was == VpnStatus.connected) _check();
  }

  int _asked = 0;
  void _forget() {
    _asked++;
    if (mounted) {
      setState(() {
        address = null;
        addressProblem = speed = null;
        checking = measuring = false;
      });
    }
  }

  Future<void> _save(String text, String name) async {
    try {
      final first = vpn.config == null;
      await vpn.setConfig(text, name: name);
      if (!mounted) return;
      _forget();
      if (vpn.status == VpnStatus.connected) _check();
      toast(context, first ? 'WireGuard file added. Switch the VPN on when you want it.' : 'WireGuard file replaced.');
    } on WgError catch (e) {
      if (mounted) toast(context, e.message, error: true);
    }
  }

  Future<void> _file() async {
    try {
      final f = await FilePicker.pickFile(dialogTitle: 'Choose a WireGuard file', type: FileType.any);
      final path = f?.path;
      if (path == null) return;
      final file = File(path);
      await _save(await WgConfig.read(file), file.uri.pathSegments.last);
    } on WgError catch (e) {
      if (mounted) toast(context, e.message, error: true);
    } catch (e) {
      debugPrint('WireGuard file: $e');
      if (mounted) {
        toast(context, isTv ? 'This TV has no file browser. Use "Send it from your phone" instead.' : 'The file could not be read.', error: true);
      }
    }
  }

  /// Takes the text of the file or, on a Mac, the file itself when that was copied in Finder.
  Future<void> _paste() async {
    var text = '', name = '';
    try {
      final path = Platform.isMacOS ? await const MethodChannel('tvflow/clipboard').invokeMethod<String>('file') : null;
      if (path != null) {
        text = await WgConfig.read(File(path));
        name = Uri.file(path).pathSegments.last;
      } else {
        text = (await Clipboard.getData(Clipboard.kTextPlain))?.text ?? '';
      }
    } on WgError catch (e) {
      if (mounted) toast(context, e.message, error: true);
      return;
    } catch (e) {
      debugPrint('WireGuard paste: $e');
      if (mounted) toast(context, 'The copied file could not be read. Use "Choose a file" instead.', error: true);
      return;
    }
    if (!mounted) return;
    if (name.isEmpty && !text.toLowerCase().contains('[interface]')) {
      return toast(context, 'What you copied is not a WireGuard file. Open the file, copy all of its text from [Interface] to the end, then paste again.', error: true);
    }
    await _save(text, name);
  }

  Future<void> _switch(bool on) async {
    _forget();
    // A stream that is already open would stay on the connection it started with.
    await PlayerHub.discard();
    await vpn.setEnabled(on);
  }

  Future<void> _check() async {
    final asked = _asked;
    setState(() {
      checking = true;
      addressProblem = null;
    });
    ({String ip, String country})? r;
    try {
      r = await vpn.whereAmI();
    } catch (_) {}
    if (!mounted || asked != _asked) return;
    setState(() {
      checking = false;
      address = r;
      if (r == null) addressProblem = 'Could not check. ${vpn.streamProblem ?? 'Check the internet connection.'}';
    });
  }

  Future<void> _measure() async {
    final asked = _asked;
    setState(() {
      measuring = true;
      speed = null;
    });
    String text;
    try {
      final m = await vpn.measureSpeed();
      text = '${m < 10 ? m.toStringAsFixed(1) : m.round()} Mbps ${vpn.enabled ? 'through the VPN' : 'without the VPN'}. ${speedMeaning(m)}';
    } catch (_) {
      text = 'Could not test the speed. ${vpn.streamProblem ?? 'Try again in a moment.'}';
    }
    if (!mounted || asked != _asked) return;
    setState(() {
      measuring = false;
      speed = text;
    });
  }

  Future<void> _remove() async {
    if (!await confirm(context,
        title: 'Remove the VPN?', message: 'TVflow goes back to your normal connection. You need the WireGuard file to set it up again.', action: 'Remove')) {
      return;
    }
    await PlayerHub.discard();
    await vpn.removeConfig();
    _forget();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return ListenableBuilder(
      listenable: vpn,
      builder: (context, _) {
        final c = vpn.config;
        return ListView(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Text(
              'Optional. Sends what TVflow loads through a VPN of your own. Get a WireGuard file from your VPN provider or your '
              'router, add it here, and switch the VPN on or off whenever you like. Other apps on this $deviceName are not affected.',
              style: TextStyle(color: p.ink2, height: 1.45, fontSize: 13.5),
            ),
          ),
          if (!vpn.available)
            const PaneSection('VPN', children: [
              SettingsRow(icon: LucideIcons.circleAlert, title: 'This copy of TVflow does not include the VPN'),
            ])
          else ...[
            if (c != null)
              PaneSection('VPN', children: [
                SettingsSwitch(
                  icon: vpn.status == VpnStatus.connected ? LucideIcons.shieldCheck : LucideIcons.shield,
                  title: 'Use the VPN',
                  subtitle: switch (vpn.status) {
                    VpnStatus.off => 'Off. TVflow uses your normal connection.',
                    VpnStatus.connecting => 'Connecting…',
                    VpnStatus.connected => 'Connected',
                    VpnStatus.lost => 'Not connected. ${vpn.problem ?? ''} Trying again. Nothing loads until it is back or you switch the VPN off.',
                  },
                  value: vpn.enabled,
                  onChanged: _switch,
                ),
                if (vpn.status == VpnStatus.connected) _Connection(vpn: vpn, address: address, checking: checking),
                SettingsRow(
                  icon: LucideIcons.globe,
                  title: checking ? 'Checking…' : 'Check my address',
                  subtitle: addressProblem ??
                      (address == null
                          ? 'Shows the address and country websites see. Asks Cloudflare.'
                          : 'Websites see ${address!.ip}${address!.country.isEmpty ? '' : ' (${countryName(address!.country)})'}, '
                              '${vpn.enabled ? 'through the VPN' : 'without the VPN'}.'),
                  chevron: false,
                  onTap: checking ? null : _check,
                ),
                SettingsRow(
                  icon: LucideIcons.gauge,
                  title: measuring ? 'Testing the speed…' : 'Test download speed',
                  subtitle: speed ?? 'Takes about 6 seconds and downloads up to 50 MB from Cloudflare. Test with the VPN on and off to compare.',
                  chevron: false,
                  onTap: measuring ? null : _measure,
                ),
              ]),
            PaneSection('WireGuard file', children: [
              if (c != null) SettingsRow(icon: LucideIcons.fileKey, title: vpn.name.isEmpty ? 'WireGuard' : vpn.name, subtitle: 'Server: ${c.server}'),
              if (c == null && vpn.problem != null) SettingsRow(icon: LucideIcons.circleAlert, title: vpn.problem!, danger: true),
              if (isTv || Platform.isAndroid)
                SettingsRow(
                  icon: LucideIcons.smartphone,
                  title: isTv ? 'Send it from your phone' : 'Send it from another device',
                  subtitle: 'Opens a page for your phone or computer on the same Wi-Fi',
                  onTap: () => Navigator.of(context).push(fadeRoute(const PhoneSetupScreen(vpn: true))),
                ),
              SettingsRow(icon: LucideIcons.fileUp, title: c == null ? 'Choose a file' : 'Choose another file', subtitle: 'Usually ends in .conf', onTap: _file),
              if (!isTv) SettingsRow(icon: LucideIcons.clipboardPaste, title: 'Paste', subtitle: Platform.isMacOS ? 'Copy the WireGuard file, or its text, first' : 'Copy the text of the WireGuard file first', onTap: _paste),
              if (c != null) SettingsRow(icon: LucideIcons.trash2, title: 'Remove', danger: true, onTap: _remove),
            ]),
          ],
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Text(
              '• The file stays on this $deviceName. It is not synced.\n'
              '• A VPN can make streams slower, and some providers block VPN addresses. If channels stop working, switch it off to compare.\n'
              '• If the VPN drops, loading stops instead of using your normal connection.\n'
              '• Casting is not covered: the TV loads the stream itself.',
              style: TextStyle(color: p.ink2, height: 1.55, fontSize: 13),
            ),
          ),
          const SizedBox(height: 40),
        ]);
      },
    );
  }
}

/// What a measured speed is good for, by the usual needs of streams.
String speedMeaning(double mbps) => switch (mbps) {
      >= 25 => 'Enough for 4K.',
      >= 10 => 'Enough for HD, not always for 4K.',
      >= 5 => 'Enough for most HD channels.',
      _ => 'Slow: HD channels may stop to load. Try another server.',
    };

String dataSize(num bytes) {
  if (bytes < 1000) return '${bytes.round()} B';
  var v = bytes / 1000;
  var unit = 'KB';
  for (final u in const ['MB', 'GB', 'TB']) {
    if (v < 1000) break;
    v /= 1000;
    unit = u;
  }
  return '${v < 10 ? v.toStringAsFixed(1) : v.round()} $unit';
}

String mbps(double bytesPerSecond) {
  final m = bytesPerSecond * 8 / 1e6;
  return '${m < 10 ? m.toStringAsFixed(1) : m.round()} Mbps';
}

String duration(Duration d) {
  String two(int n) => '$n'.padLeft(2, '0');
  final s = d.isNegative ? 0 : d.inSeconds;
  return s < 3600 ? '${s ~/ 60}:${two(s % 60)}' : '${s ~/ 3600}:${two(s ~/ 60 % 60)}:${two(s % 60)}';
}

String ago(Duration d) => switch (d.inSeconds) {
      < 2 => 'Just now',
      < 60 => '${d.inSeconds} seconds ago',
      _ => '${d.inMinutes} min ago',
    };

/// Names for the countries VPN servers are usually in; others are shown by their code.
String countryName(String code) => const {
      'AE': 'United Arab Emirates', 'AL': 'Albania', 'AR': 'Argentina', 'AT': 'Austria', 'AU': 'Australia', 'BE': 'Belgium',
      'BG': 'Bulgaria', 'BR': 'Brazil', 'CA': 'Canada', 'CH': 'Switzerland', 'CL': 'Chile', 'CO': 'Colombia', 'CY': 'Cyprus',
      'CZ': 'Czechia', 'DE': 'Germany', 'DK': 'Denmark', 'EE': 'Estonia', 'EG': 'Egypt', 'ES': 'Spain', 'FI': 'Finland',
      'FR': 'France', 'GB': 'United Kingdom', 'GR': 'Greece', 'HK': 'Hong Kong', 'HR': 'Croatia', 'HU': 'Hungary',
      'ID': 'Indonesia', 'IE': 'Ireland', 'IL': 'Israel', 'IN': 'India', 'IS': 'Iceland', 'IT': 'Italy', 'JP': 'Japan',
      'KR': 'South Korea', 'LT': 'Lithuania', 'LU': 'Luxembourg', 'LV': 'Latvia', 'MA': 'Morocco', 'MD': 'Moldova',
      'MX': 'Mexico', 'MY': 'Malaysia', 'NG': 'Nigeria', 'NL': 'Netherlands', 'NO': 'Norway', 'NZ': 'New Zealand',
      'PH': 'Philippines', 'PK': 'Pakistan', 'PL': 'Poland', 'PT': 'Portugal', 'RO': 'Romania', 'RS': 'Serbia',
      'SA': 'Saudi Arabia', 'SE': 'Sweden', 'SG': 'Singapore', 'SI': 'Slovenia', 'SK': 'Slovakia', 'TH': 'Thailand',
      'TR': 'Turkey', 'TW': 'Taiwan', 'UA': 'Ukraine', 'US': 'United States', 'VN': 'Vietnam', 'ZA': 'South Africa',
    }[code] ??
    code;

/// What the VPN is doing, while it is connected.
class _Connection extends StatelessWidget {
  const _Connection({required this.vpn, required this.address, required this.checking});
  final VpnService vpn;
  final ({String ip, String country})? address;
  final bool checking;

  @override
  Widget build(BuildContext context) {
    final p = context.pal, a = address;
    Widget item(String label, String value) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(label, style: TextStyle(fontSize: 12, color: p.ink2)),
            const SizedBox(height: 3),
            Text(value,
                style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: p.ink, fontFeatures: const [FontFeature.tabularFigures()])),
          ],
        );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      child: ValueListenableBuilder(
        valueListenable: vpn.traffic,
        builder: (context, t, _) {
          final now = DateTime.now();
          final items = [
            item('Your address', a?.ip ?? (checking ? 'Checking…' : 'Not known')),
            item('Country', a == null || a.country.isEmpty ? (checking ? 'Checking…' : 'Not known') : countryName(a.country)),
            item('Connected for', t == null ? '0:00' : duration(now.difference(t.since))),
            item('Download now', mbps(t?.down ?? 0)),
            item('Upload now', mbps(t?.up ?? 0)),
            item('Server', vpn.config?.server ?? ''),
            item('Received', dataSize(t?.received ?? 0)),
            item('Sent', dataSize(t?.sent ?? 0)),
            item('Server last confirmed', t?.confirmed == null ? 'Just now' : ago(now.difference(t!.confirmed!))),
          ];
          return LayoutBuilder(builder: (context, box) {
            final columns = box.maxWidth >= 480 ? 3 : 2;
            return Column(children: [
              for (var i = 0; i < items.length; i += columns)
                Padding(
                  padding: EdgeInsets.only(top: i == 0 ? 0 : 14),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    for (var j = i; j < i + columns; j++)
                      Expanded(child: Padding(padding: const EdgeInsets.only(right: 12), child: j < items.length ? items[j] : const SizedBox())),
                  ]),
                ),
            ]);
          });
        },
      ),
    );
  }
}
