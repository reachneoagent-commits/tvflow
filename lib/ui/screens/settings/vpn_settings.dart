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
  String? seen;
  bool checking = false;

  Future<void> _save(String text, String name) async {
    try {
      final first = vpn.config == null;
      await vpn.setConfig(text, name: name);
      if (!mounted) return;
      setState(() => seen = null);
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
    setState(() => seen = null);
    // A stream that is already open would stay on the connection it started with.
    await PlayerHub.discard();
    await vpn.setEnabled(on);
  }

  Future<void> _check() async {
    setState(() {
      checking = true;
      seen = null;
    });
    String text;
    try {
      final r = await vpn.whereAmI();
      text = 'Websites see ${r.ip}${r.country.isEmpty ? '' : ' (${r.country})'}, ${vpn.enabled ? 'through the VPN' : 'without the VPN'}.';
    } catch (_) {
      text = 'Could not check. ${vpn.streamProblem ?? 'Check the internet connection.'}';
    }
    if (mounted) {
      setState(() {
        checking = false;
        seen = text;
      });
    }
  }

  Future<void> _remove() async {
    if (!await confirm(context,
        title: 'Remove the VPN?', message: 'TVflow goes back to your normal connection. You need the WireGuard file to set it up again.', action: 'Remove')) {
      return;
    }
    await PlayerHub.discard();
    await vpn.removeConfig();
    if (mounted) setState(() => seen = null);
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
                SettingsRow(
                  icon: LucideIcons.globe,
                  title: checking ? 'Checking…' : 'Check my address',
                  subtitle: seen ?? 'Shows the address and country websites see. Asks Cloudflare.',
                  chevron: false,
                  onTap: checking ? null : _check,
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
