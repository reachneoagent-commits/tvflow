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
    FocusManager.instance.highlightStrategy = FocusHighlightStrategy.alwaysTraditional;
  });
  tearDown(() => isTv = false);

  Future<void> open(WidgetTester t) async {
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(Brightness.dark),
      home: Builder(builder: (c) => TextButton(autofocus: true, onPressed: () => showUpdateDialog(c, UpdateInfo(current: '1.3.0', latest: '1.4.0', newer: true)), child: const Text('open'))),
    ));
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
  }

  bool focused(WidgetTester t, String label) => Focus.of(t.element(find.text(label))).hasPrimaryFocus;

  testWidgets('offers the update, with Update now ready to press', (t) async {
    await open(t);
    expect(find.text('TVflow 1.4.0 is available'), findsOneWidget);
    expect(find.textContaining('Your playlist, favourites and settings are kept'), findsOneWidget);
    expect(focused(t, 'Update now'), isTrue);
  });

  testWidgets('Later closes it with the remote', (t) async {
    await open(t);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await t.pump();
    expect(focused(t, 'Later'), isTrue);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pumpAndSettle();
    expect(find.text('TVflow 1.4.0 is available'), findsNothing);
  });
}
