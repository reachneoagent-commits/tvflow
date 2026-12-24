import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tvflow/core/platform.dart';
import 'package:tvflow/ui/theme.dart';
import 'package:tvflow/ui/widgets.dart';

/// The TV page layout: menu bar, page buttons, category rail and a poster grid.
void main() {
  late FocusNode rail;
  setUp(() {
    isTv = true;
    rail = FocusNode();
    FocusManager.instance.highlightStrategy = FocusHighlightStrategy.alwaysTraditional;
  });
  tearDown(() {
    isTv = false;
    rail.dispose();
  });

  Widget button(String label, {FocusNode? node, bool autofocus = false}) =>
      Pressable(focusNode: node, autofocus: autofocus, onTap: () {}, child: SizedBox(height: 40, child: Text(label)));

  Future<void> page(WidgetTester t, {int titles = 400}) async {
    t.view.physicalSize = const Size(1152, 648);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(Brightness.dark),
      home: Scaffold(
        body: TvFocusEntry(
          child: Column(children: [
            TvBarScope(
              child: Row(children: [
                NavPill(label: 'Home', active: false, onTap: () {}),
                NavPill(label: 'Movies', active: true, onTap: () {}),
                const Spacer(),
                NavPill(label: 'Settings', active: false, onTap: () {}),
              ]),
            ),
            Row(children: [const Spacer(), SizedBox(width: 80, child: button('Sort'))]),
            Expanded(
              child: Row(children: [
                SizedBox(
                  width: 280,
                  child: TvEntryScope(
                    current: () => rail,
                    child: ListView(children: [
                      for (var i = 0; i < 30; i++) button('Category $i', node: i == 2 ? rail : null, autofocus: i == 2),
                    ]),
                  ),
                ),
                Expanded(
                  child: GridView.builder(
                    gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 4, mainAxisExtent: 290),
                    itemCount: titles,
                    itemBuilder: (_, i) => button('Movie $i'),
                  ),
                ),
              ]),
            ),
          ]),
        ),
      ),
    ));
    await t.pumpAndSettle();
  }

  String focused() {
    String? text;
    void visit(Element e) {
      if (e.widget is Text) {
        text ??= (e.widget as Text).data;
      } else {
        e.visitChildElements(visit);
      }
    }

    FocusManager.instance.primaryFocus!.context!.visitChildElements(visit);
    return text ?? '?';
  }

  Future<void> press(WidgetTester t, LogicalKeyboardKey k, {int times = 1, Duration gap = const Duration(milliseconds: 300)}) async {
    for (var i = 0; i < times; i++) {
      await t.sendKeyEvent(k);
      await t.pump(gap);
    }
    await t.pumpAndSettle();
  }

  const up = LogicalKeyboardKey.arrowUp, down = LogicalKeyboardKey.arrowDown;
  const left = LogicalKeyboardKey.arrowLeft, right = LogicalKeyboardKey.arrowRight;

  testWidgets('scrolled down, Up goes to the row above and never jumps to the header', (t) async {
    await page(t);
    await press(t, right);
    expect(focused(), 'Movie 0');
    await press(t, down, times: 12);
    expect(focused(), 'Movie 48');
    for (var row = 11; row >= 0; row--) {
      await press(t, up);
      expect(focused(), 'Movie ${row * 4}');
    }
    await press(t, up);
    expect(focused(), 'Sort');
    await press(t, up);
    expect(focused(), 'Movies', reason: 'the menu bar is entered on the open page');
  });

  testWidgets('holding Down or Up stays in the column of titles', (t) async {
    await page(t);
    await press(t, right);
    await press(t, down, times: 40, gap: const Duration(milliseconds: 16));
    final at = int.parse(focused().split(' ').last);
    expect(focused(), startsWith('Movie'));
    expect(at % 4, 0);
    expect(at, greaterThan(40));
    await press(t, up, times: 200, gap: const Duration(milliseconds: 16));
    expect(focused(), 'Movies');
  });

  testWidgets('a short last row is reachable, and the end of the list is the end', (t) async {
    await page(t, titles: 18);
    await press(t, right, times: 4);
    expect(focused(), 'Movie 3');
    await press(t, down, times: 4);
    expect(focused(), 'Movie 17');
    await press(t, down, times: 3);
    expect(focused(), 'Movie 17');
  });

  testWidgets('Left returns to the open category, Down from the menu starts there', (t) async {
    await page(t);
    await press(t, right);
    await press(t, down, times: 5);
    await press(t, left);
    expect(focused(), 'Category 2');
    await press(t, up, times: 4);
    expect(focused(), 'Movies');
    await press(t, down);
    expect(focused(), 'Category 2');
  });

  testWidgets('when the highlighted button disappears, the next arrow brings the highlight back', (t) async {
    final list = ValueNotifier(['A', 'B', 'C']);
    addTearDown(list.dispose);
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(Brightness.dark),
      builder: (_, child) => TvFocusEntry(child: child!), // around every page, as in the app
      home: Scaffold(
        body: ValueListenableBuilder(
          valueListenable: list,
          builder: (_, l, _) => ListView(children: [for (final x in l) KeyedSubtree(key: ValueKey(x), child: button(x, autofocus: x == 'A'))]),
        ),
      ),
    ));
    await t.pumpAndSettle();
    await press(t, down);
    expect(focused(), 'B');
    list.value = ['D', 'E', 'F'];
    FocusManager.instance.rootScope.requestFocus();
    await t.pumpAndSettle();
    await press(t, down);
    expect(focused(), anyOf('E', 'F'));
  });
}
