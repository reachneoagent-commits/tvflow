import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tvflow/core/platform.dart';
import 'package:tvflow/core/updates.dart';
import 'package:tvflow/ui/theme.dart';
import 'package:tvflow/ui/update_dialog.dart';

/// The pop-up on Android TV and Fire TV, used with a remote.
void main() {
  setUp(() {
    isTv = true;
    installsUpdates = true;
    FocusManager.instance.highlightStrategy = FocusHighlightStrategy.alwaysTraditional;
  });
  tearDown(() => isTv = installsUpdates = false);

  UpdateInfo update({bool files = true}) => UpdateInfo(
      current: '1.3.0',
      latest: '1.4.0',
      newer: true,
      apkUrl: files ? Uri.parse('https://example.com/a.apk') : null,
      sumsUrl: files ? Uri.parse('https://example.com/s') : null);

  Future<void> open(WidgetTester t) async {
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(Brightness.dark),
      home: Builder(builder: (c) => TextButton(autofocus: true, onPressed: () => showUpdateDialog(c, update()), child: const Text('open'))),
    ));
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
  }

  bool focused(WidgetTester t, String label) => Focus.of(t.element(find.text(label))).hasPrimaryFocus;

  testWidgets('offers the update, with Update ready to press', (t) async {
    await open(t);
    expect(find.text('TVflow 1.4.0 is available'), findsOneWidget);
    expect(find.textContaining('Your playlist, favourites and settings are kept'), findsOneWidget);
    expect(focused(t, 'Update'), isTrue);
  });

  testWidgets('Cancel closes it with the remote', (t) async {
    await open(t);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await t.pump();
    expect(focused(t, 'Cancel'), isTrue);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pumpAndSettle();
    expect(find.text('TVflow 1.4.0 is available'), findsNothing);
  });

  testWidgets('waits for the video to close, then shows the full pop-up', (t) async {
    final nav = GlobalKey<NavigatorState>();
    late BuildContext home;
    await t.pumpWidget(MaterialApp(navigatorKey: nav, home: Builder(builder: (c) {
      home = c;
      return const Text('home');
    })));
    nav.currentState!.push(MaterialPageRoute<void>(builder: (_) => const Text('video')));
    await t.pumpAndSettle();
    offerUpdate(home, update());
    await t.pump(const Duration(seconds: 7));
    expect(find.text('TVflow 1.4.0 is available'), findsNothing);
    nav.currentState!.pop();
    await t.pumpAndSettle();
    await t.pump(const Duration(seconds: 3));
    await t.pumpAndSettle();
    expect(find.text('TVflow 1.4.0 is available'), findsOneWidget);
    expect(focused(t, 'Update'), isTrue);
  });

  testWidgets('a release without an Android file says so and offers no Update', (t) async {
    await t.pumpWidget(MaterialApp(home: UpdateDialog(update(files: false))));
    await t.pumpAndSettle();
    expect(find.textContaining('not ready for this device'), findsOneWidget);
    expect(find.text('Update'), findsNothing);
    expect(focused(t, 'OK'), isTrue);
  });
}
