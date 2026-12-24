import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../data/database/schema.dart';
import '../../data/sources/models.dart';
import '../../data/sources/playlist_file.dart';
import '../../state/app_state.dart';
import '../../vpn/vpn_service.dart';
import '../../vpn/wg_config.dart';
import '../theme.dart';
import 'detail_common.dart';

/// "Add from your phone": the TV shows a web address and a code; the phone opens that page, and
/// the playlist is entered there instead of being typed with the remote: an M3U link, an Xtream
/// Codes login, a Stalker portal or a playlist file.
class PhoneSetupScreen extends StatefulWidget {
  const PhoneSetupScreen({super.key, this.edit, this.initialKind = SourceKind.m3u, this.vpn = false});

  /// The playlist being changed, or null to add a new one.
  final Source? edit;
  final SourceKind initialKind;

  /// Asks for a WireGuard file for Settings > VPN instead of a playlist.
  final bool vpn;
  @override
  State<PhoneSetupScreen> createState() => _PhoneSetupScreenState();
}

class _PhoneSetupScreenState extends State<PhoneSetupScreen> {
  int _port = 8080;
  HttpServer? _server;
  List<String> _addresses = [];
  String? _error;
  int _wrong = 0;
  final String _pin = (1000 + Random.secure().nextInt(9000)).toString();
  String? _added;

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void dispose() {
    _server?.close(force: true);
    super.dispose();
  }

  Future<void> _start() async {
    try {
      HttpServer? server;
      for (var port = 8080; port < 8090 && server == null; port++) {
        try {
          server = await HttpServer.bind(InternetAddress.anyIPv4, port);
          _port = port;
        } on SocketException {
          // Port in use: try the next one.
        }
      }
      if (server == null) throw 'no free port between 8080 and 8089';
      _server = server;
      final ifaces = await NetworkInterface.list(type: InternetAddressType.IPv4);
      final ips = [
        for (final i in ifaces)
          for (final a in i.addresses)
            if (!a.isLoopback) a.address
      ];
      if (!mounted) return;
      setState(() => _addresses = ips);
      server.listen(_handle);
    } catch (e) {
      if (mounted) setState(() => _error = 'Could not start the phone page: $e');
    }
  }

  static const _maxFile = 200 * 1024 * 1024;

  Future<void> _handle(HttpRequest req) async {
    Map<String, String> f = const {};
    try {
      if (req.method == 'POST' && req.uri.path == '/add') {
        if (req.contentLength > 65536) {
          req.response.statusCode = HttpStatus.requestEntityTooLarge;
          await req.response.close();
          return;
        }
        f = Uri.splitQueryString(await utf8.decoder.bind(req).join());
        await _respond(req, await _add(f));
      } else if (req.method == 'POST' && req.uri.path == '/file' && !widget.vpn) {
        f = {...req.uri.queryParameters, 'kind': SourceKind.file.key};
        await _respond(req, await _addFile(req, f));
      } else {
        await _respond(req, _page(_formBody()));
      }
    } catch (e) {
      await _respond(req, _page('<p class="err">Something went wrong: ${_esc('$e')}</p>${_formBody(f)}'));
    }
  }

  Future<void> _respond(HttpRequest req, String html) async {
    req.response.headers.set('content-type', 'text/html; charset=utf-8');
    req.response.write(html);
    await req.response.close();
  }

  /// Checks the code from the TV. Returns the page to show when it is wrong.
  String? _refuse(Map<String, String> f) {
    if (_wrong >= 5) {
      return _page('<p class="err">Too many wrong codes. Close this page and open "Add from phone" on the TV again to get a new code.</p>');
    }
    if ((f['pin'] ?? '').trim() != _pin) {
      _wrong++;
      return _fail('That code is not right. Check the number on your TV.', f);
    }
    if (!mounted) return _page('<p class="err">The TV screen was closed. Open Add from phone again.</p>');
    return null;
  }

  String _fail(String message, Map<String, String> f) => _page('<p class="err">${_esc(message)}</p>${_formBody(f)}');

  /// Receives a playlist file. The code is checked before anything is written.
  Future<String> _addFile(HttpRequest req, Map<String, String> f) async {
    final no = _refuse(f);
    if (no != null) {
      await req.drain<void>();
      return no;
    }
    final tmp = File('${Directory.systemTemp.path}/tvflow-upload-$_port.m3u');
    try {
      final out = tmp.openWrite();
      var size = 0;
      try {
        await for (final chunk in req) {
          size += chunk.length;
          if (size > _maxFile) throw 'the file is larger than 200 MB';
          out.add(chunk);
        }
      } finally {
        await out.close();
      }
      if (size == 0) return _fail('Choose a playlist file first.', f);
      return await _save(SourceKind.file, f, filePath: await keepPlaylistFile(tmp, name: f['file']));
    } finally {
      if (tmp.existsSync()) tmp.deleteSync();
    }
  }

  Future<String> _add(Map<String, String> f) async {
    final no = _refuse(f);
    if (no != null) return no;
    if (widget.vpn) return _addVpn(f);
    final kind = SourceKind.of(f['kind'] ?? SourceKind.m3u.key);
    String v(String k) => (f[k] ?? '').trim();
    switch (kind) {
      case SourceKind.m3u:
        if (!v('url').startsWith('http://') && !v('url').startsWith('https://')) {
          return _fail('The link must start with http:// or https://', f);
        }
      case SourceKind.xtream:
        if (v('server').isEmpty || v('user').isEmpty || v('pass').isEmpty) {
          return _fail('Server, username and password are required.', f);
        }
      case SourceKind.stalker:
        if (v('portal').isEmpty || v('mac').isEmpty) return _fail('Portal address and MAC address are required.', f);
      case SourceKind.file:
        return _fail('Choose a playlist file first.', f);
    }
    return _save(kind, f);
  }

  Future<String> _addVpn(Map<String, String> f) async {
    try {
      final name = (f['file'] ?? '').trim();
      await VpnService.instance.setConfig(f['conf'] ?? '', name: name);
      _finish(name.isEmpty ? 'WireGuard file' : name);
      return _page('<p class="ok">Saved. ${VpnService.instance.enabled ? 'TVflow is connecting with it.' : 'Switch the VPN on in TVflow: Settings, VPN.'} You can close this page.</p>');
    } on WgError catch (e) {
      return _fail(e.message, f);
    }
  }

  void _finish(String name, [Object? result]) {
    if (!mounted) return;
    setState(() => _added = name);
    Future.delayed(const Duration(seconds: 2), () {
      if (mounted) Navigator.of(context).pop(result);
    });
  }

  Future<String> _save(SourceKind kind, Map<String, String> f, {String? filePath}) async {
    if (!mounted) return _page('<p class="err">The TV screen was closed. Open Add from phone again.</p>');
    final state = AppScope.read(context);
    String? v(String k, SourceKind only) => kind == only ? (f[k] ?? '').trim() : null;
    final url = v('url', SourceKind.m3u);
    final server = v('server', SourceKind.xtream) ?? v('portal', SourceKind.stalker);
    final user = v('user', SourceKind.xtream), pass = v('pass', SourceKind.xtream);
    final mac = v('mac', SourceKind.stalker);
    final err = await state.catalog
        .validate(kind, url: url, file: filePath, server: server, user: user, pass: pass, mac: mac);
    if (err != null) {
      if (filePath != null) File(filePath).deleteSync();
      return _fail('The TV could not load that playlist: $err', f);
    }
    var name = (f['name'] ?? '').trim();
    if (name.isEmpty) name = widget.edit?.name ?? '';
    if (name.isEmpty) {
      final address = url ?? server ?? '';
      name = kind == SourceKind.file
          ? (f['file'] ?? '').replaceAll(RegExp(r'\.(m3u8?|txt)$', caseSensitive: false), '')
          : Uri.tryParse(address.contains('://') ? address : 'http://$address')?.host ?? '';
    }
    final s = await state.repo.saveSource(
      id: widget.edit?.id,
      name: name.isEmpty ? 'Playlist' : name,
      kind: kind,
      url: url,
      filePath: filePath,
      server: server,
      username: user,
      password: pass,
      mac: mac,
    );
    await state.sourceSaved(s, edited: widget.edit);
    _finish(s.name, s);
    return _page('<p class="ok">Saved "${_esc(s.name)}". It is loading on your TV. You can close this page.</p>');
  }

  static String _esc(String s) => const HtmlEscape(HtmlEscapeMode.attribute).convert(s);

  String _vpnForm(Map<String, String> f) => '''
<form method="post" action="/add" id="f">
  <label>Code shown on the TV</label>
  <input name="pin" inputmode="numeric" autocomplete="off" placeholder="4-digit code" value="${_esc(f['pin'] ?? '')}" required>
  <label>WireGuard file (.conf)</label><input type="file" id="file">
  <label>or paste its text</label>
  <textarea name="conf" rows="9" placeholder="[Interface]" autocomplete="off" autocapitalize="off" autocorrect="off" spellcheck="false" required>${_esc(f['conf'] ?? '')}</textarea>
  <input type="hidden" name="file" value="${_esc(f['file'] ?? '')}">
  <button type="submit" id="go">Send to TVflow</button>
</form>
<script>
var f=document.getElementById('f');
document.getElementById('file').addEventListener('change',function(e){
  var x=e.target.files[0];if(!x)return;
  if(x.size>65536){alert('This is not a WireGuard file.');return}
  x.text().then(function(t){f.elements['conf'].value=t;f.elements['file'].value=x.name});
});
</script>''';

  String _formBody([Map<String, String> f = const {}]) {
    if (widget.vpn) return _vpnForm(f);
    final kind = f['kind'] ?? widget.initialKind.key;
    String v(String k) => _esc(f[k] ?? '');
    String tab(SourceKind k, String label) =>
        '<label class="tab"><input type="radio" name="kind" value="${k.key}" ${kind == k.key ? 'checked' : ''}><span>$label</span></label>';
    const plain = 'autocomplete="off" autocapitalize="off" autocorrect="off" spellcheck="false"';
    return '''
<form method="post" action="/add" id="f">
  <label>Code shown on the TV</label>
  <input name="pin" inputmode="numeric" autocomplete="off" placeholder="4-digit code" value="${v('pin')}" required>
  <label>Name (optional)</label>
  <input name="name" value="${_esc(f['name'] ?? widget.edit?.name ?? '')}" placeholder="e.g. My provider" autocomplete="off">
  <div class="tabs">${tab(SourceKind.m3u, 'M3U link')}${tab(SourceKind.xtream, 'Xtream')}${tab(SourceKind.stalker, 'Stalker')}${tab(SourceKind.file, 'File')}</div>
  <div data-k="${SourceKind.m3u.key}">
    <label>Playlist link</label>
    <textarea name="url" rows="5" placeholder="Paste the playlist link here" $plain>${v('url')}</textarea>
  </div>
  <div data-k="${SourceKind.xtream.key}">
    <label>Server</label><input name="server" value="${v('server')}" placeholder="http://provider.example:8080" $plain>
    <label>Username</label><input name="user" value="${v('user')}" $plain>
    <label>Password</label><input name="pass" value="${v('pass')}" $plain>
  </div>
  <div data-k="${SourceKind.stalker.key}">
    <label>Portal address</label><input name="portal" value="${v('portal')}" placeholder="http://portal.example/c/" $plain>
    <label>MAC address</label><input name="mac" value="${_esc(f['mac'] ?? '00:1A:79:')}" $plain>
  </div>
  <div data-k="${SourceKind.file.key}">
    <label>Playlist file (.m3u or .m3u8)</label><input type="file" id="file">
  </div>
  <button type="submit" id="go">Send to TVflow</button>
</form>
<script>
var f=document.getElementById('f'),go=document.getElementById('go');
function kind(){return f.querySelector('input[name=kind]:checked').value}
function show(){f.querySelectorAll('[data-k]').forEach(function(d){d.hidden=d.dataset.k!==kind()})}
f.addEventListener('change',show);show();
f.addEventListener('submit',function(e){
  go.textContent='Checking...';
  if(kind()!=='${SourceKind.file.key}')return;
  e.preventDefault();
  var x=document.getElementById('file').files[0];
  if(!x){go.textContent='Send to TVflow';alert('Choose a playlist file first.');return}
  var q=new URLSearchParams({pin:f.elements['pin'].value,name:f.elements['name'].value,file:x.name});
  fetch('/file?'+q,{method:'POST',body:x}).then(function(r){return r.text()}).then(function(t){document.open();document.write(t);document.close()})
    .catch(function(){go.textContent='Send to TVflow';alert('The TV did not answer. Check that both are on the same Wi-Fi.')});
});
</script>''';
  }

  String _page(String body) => '''<!doctype html>
<html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>TVflow</title>
<style>
body{margin:0;padding:24px;background:#080D0F;color:#ffffff;font:17px -apple-system,system-ui,sans-serif}
h1{font-size:26px;margin:0 0 18px}
label{display:block;margin:18px 0 6px;color:#B8C4C5;font-size:14px}
input,textarea{width:100%;box-sizing:border-box;padding:14px;border-radius:12px;border:1px solid #294D53;background:#17272B;color:#fff;font-size:17px}
button{margin-top:24px;width:100%;padding:16px;border:0;border-radius:14px;background:#F5C400;color:#080D0F;font-size:18px;font-weight:700}
.tabs{display:flex;gap:6px;margin-top:22px}.tab{flex:1;margin:0}.tab input{position:absolute;opacity:0;width:1px;height:1px;padding:0}
.tab span{display:block;text-align:center;padding:12px 4px;border-radius:12px;background:#17272B;border:1px solid #294D53;color:#fff;font-size:15px}
.tab input:checked+span{background:#F5C400;color:#080D0F;border-color:#F5C400;font-weight:700}
.tab input:focus-visible+span{outline:3px solid #fff}
.err{background:#3a1519;border:1px solid #7a2a31;padding:12px;border-radius:10px}
.ok{background:#0f3a2b;border:1px solid #1f7a55;padding:14px;border-radius:10px;font-size:18px}
</style></head><body><h1>${widget.vpn ? 'Add a VPN to TVflow' : widget.edit == null ? 'Add a playlist to TVflow' : 'Edit playlist'}</h1>$body</body></html>''';

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final addr = _addresses.isEmpty ? null : 'http://${_addresses.first}:$_port';
    return Scaffold(
      body: SafeArea(
        child: Column(children: [
          const BackBar(title: 'Add from your phone'),
          Expanded(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 640),
                  child: _added != null
                      ? Column(mainAxisSize: MainAxisSize.min, children: [
                          Icon(LucideIcons.circleCheck, size: 56, color: p.accent),
                          const SizedBox(height: 16),
                          Text('"$_added" saved', style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800)),
                        ])
                      : Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                          Text(widget.vpn ? 'Send your WireGuard file from your phone' : 'Send your playlist from your phone',
                              style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800)),
                          const SizedBox(height: 18),
                          _step(p, '1', 'Connect your phone to the same Wi-Fi as this TV.'),
                          _step(p, '2', 'Open your phone\'s browser and go to:'),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(32, 4, 0, 10),
                            child: SelectableText(
                              _error ?? addr ?? 'Looking for this TV\'s address…',
                              style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800, color: _error != null ? p.danger : p.accent),
                            ),
                          ),
                          if (_addresses.length > 1)
                            Padding(
                              padding: const EdgeInsets.only(left: 32, bottom: 10),
                              child: Text('Other addresses to try: ${_addresses.skip(1).map((a) => 'http://$a:$_port').join('   ')}',
                                  style: TextStyle(color: p.ink3)),
                            ),
                          _step(p, '3', widget.vpn ? 'Type this code, choose your WireGuard file, and tap Send:' : 'Type this code, fill in your playlist, and tap Send:'),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(32, 4, 0, 0),
                            child: Text(_pin, style: const TextStyle(fontSize: 40, fontWeight: FontWeight.w800, letterSpacing: 6)),
                          ),
                        ]),
                ),
              ),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _step(Palette p, String n, String text) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            width: 24,
            height: 24,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: p.pill, shape: BoxShape.circle),
            child: Text(n, style: TextStyle(color: p.onPill, fontWeight: FontWeight.w800, fontSize: 13)),
          ),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: TextStyle(fontSize: 17, color: p.ink2))),
        ]),
      );
}
