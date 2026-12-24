import 'dart:io';

import 'package:path/path.dart' as p;

import '../../core/paths.dart';

/// Copies a playlist file into the app's own folder and returns the new path. Used where the file
/// handed over is temporary (Android's file picker, a file sent from a phone).
Future<String> keepPlaylistFile(File from, {String? name}) async {
  final dir = Directory(p.join((await AppPaths.resolve()).root.path, 'playlists'));
  await dir.create(recursive: true);
  final base = p.basename(name ?? from.path).replaceAll(RegExp(r'[^A-Za-z0-9._ -]'), '_');
  final to = p.join(dir.path, '${DateTime.now().millisecondsSinceEpoch}-${base.isEmpty ? 'playlist.m3u' : base}');
  await from.copy(to);
  return to;
}
