import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../core/platform.dart';
import '../core/updates.dart';

/// "A new version is available": download it, then let Android install it.
Future<void> showUpdateDialog(BuildContext context, UpdateInfo update) =>
    showDialog<void>(context: context, barrierDismissible: false, builder: (_) => UpdateDialog(update));

/// Shows the pop-up as soon as [context]'s page is in front: never over a video, the player or another pop-up.
/// Returns when it is closed.
Future<void> offerUpdate(BuildContext context, UpdateInfo update) async {
  while (context.mounted) {
    if (ModalRoute.of(context)?.isCurrent ?? false) return showUpdateDialog(context, update);
    await Future<void>.delayed(const Duration(seconds: 3));
  }
}

enum _Step { unavailable, offer, downloading, ready, failed }

class UpdateDialog extends StatefulWidget {
  const UpdateDialog(this.update, {super.key});
  final UpdateInfo update;
  @override
  State<UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends State<UpdateDialog> {
  late _Step step = widget.update.canSelfUpdate ? _Step.offer : _Step.unavailable;
  double? progress;
  File? apk;
  String error = '';
  bool allowed = true;
  Completer<void>? _cancel;
  final _main = FocusNode();
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    // Back from the settings page: the permission may have changed.
    _lifecycle = AppLifecycleListener(onResume: () async {
      if (step != _Step.ready) return;
      final ok = await AppUpdater.canInstall();
      if (mounted) setState(() => allowed = ok);
    });
  }

  @override
  void dispose() {
    _stop();
    _lifecycle.dispose();
    _main.dispose();
    super.dispose();
  }

  void _stop() {
    if (_cancel != null && !_cancel!.isCompleted) _cancel!.complete();
  }

  void _show(_Step s) {
    setState(() => step = s);
    // Keep the remote on the main button as the buttons change.
    if (isTv) WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? _main.requestFocus() : null);
  }

  Future<void> _download() async {
    final cancel = _cancel = Completer<void>();
    progress = null;
    _show(_Step.downloading);
    try {
      final f = await AppUpdater.download(widget.update,
          cancel: cancel.future, onProgress: (p) => mounted ? setState(() => progress = p) : null);
      if (!mounted || cancel.isCompleted) return;
      apk = f;
      allowed = await AppUpdater.canInstall();
      if (!mounted) return;
      _show(_Step.ready);
      if (allowed) await _install();
    } on UpdateError catch (e) {
      if (!mounted || cancel.isCompleted) return;
      error = e.message;
      _show(_Step.failed);
    }
  }

  Future<void> _install() async {
    if (await AppUpdater.install(apk!) || !mounted) return;
    error = 'Android could not open the installer on this device.';
    _show(_Step.failed);
  }

  static const _allowHelp = 'One time only: allow TVflow to install updates, then come back and choose Install.\n\n'
      'Fire TV: Settings > My Fire TV > Developer options > Install unknown apps > TVflow. '
      'If Developer options is missing, open About and press OK on the device name seven times.';

  @override
  Widget build(BuildContext context) {
    final u = widget.update;
    final text = switch (step) {
      _Step.unavailable => 'It is not ready for this device yet. TVflow will offer it again later.',
      _Step.offer => 'You have ${u.current}. Your playlist, favourites and settings are kept.',
      _Step.downloading => progress == null ? 'Downloading…' : 'Downloading… ${(progress! * 100).round()}%',
      _Step.ready => allowed ? 'Downloaded. Choose Install, then confirm on the next screen.' : _allowHelp,
      _Step.failed => error,
    };
    Widget main(String label, VoidCallback onPressed) =>
        FilledButton(focusNode: _main, autofocus: true, onPressed: onPressed, child: Text(label));
    return AlertDialog(
      title: Text('TVflow ${u.latest} is available'),
      content: SizedBox(
        width: 440,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(text),
          if (step == _Step.downloading) ...[const SizedBox(height: 16), LinearProgressIndicator(value: progress)],
        ]),
      ),
      actions: [
        TextButton(
          focusNode: step == _Step.downloading || step == _Step.unavailable ? _main : null,
          autofocus: step == _Step.unavailable,
          onPressed: () => Navigator.pop(context),
          child: Text(step == _Step.unavailable ? 'OK' : 'Cancel'),
        ),
        if (step == _Step.ready && !allowed) ...[
          TextButton(onPressed: _install, child: const Text('Install')),
          main('Open settings', () => AppUpdater.openInstallSettings()),
        ] else if (step == _Step.ready)
          main('Install', _install)
        else if (step == _Step.offer)
          main('Update', _download)
        else if (step == _Step.failed)
          main('Try again', _download),
      ],
    );
  }
}
