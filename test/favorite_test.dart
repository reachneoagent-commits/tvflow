import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tvflow/core/platform.dart';
import 'package:tvflow/data/repository.dart';
import 'package:tvflow/data/sources/models.dart';
import 'package:tvflow/ui/cards.dart';
import 'package:tvflow/ui/theme.dart';
import 'package:tvflow/ui/widgets.dart';

/// Channel rows used with a Fire TV remote, whose OK button is "select".
void main() {
  setUp(() {
    isTv = true;
    FocusManager.instance.highlightStrategy = FocusHighlightStrategy.alwaysTraditional;
  });
  tearDown(() => isTv = false);

  testWidgets('Right, then OK on the heart; Down keeps to the hearts, Left goes back to the channel', (t) async {
    final log = <String>[];
    final items = [for (var i = 0; i < 4; i++) ItemView(sourceId: 's', type: ContentType.live, id: '$i', categoryId: 'c', name: 'Channel $i')];
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(Brightness.dark),
      home: Scaffold(
        body: TvFocusEntry(
          child: ListView(children: [
            Pressable(autofocus: true, onTap: () {}, child: const SizedBox(height: 30, child: Text('top'))),
            for (final it in items)
              Container(
                height: 72,
                padding: const EdgeInsets.only(top: 4), // the space between rows on the real page
                child: ChannelCard(
                    item: it, onTap: () => log.add('play ${it.id}'), onFavorite: () => log.add('fav ${it.id}'), onMenu: (_) => log.add('menu ${it.id}')),
              ),
          ]),
        ),
      ),
    ));
    await t.pumpAndSettle();
    Future<void> press(LogicalKeyboardKey k) async {
      await t.sendKeyEvent(k);
      await t.pumpAndSettle();
    }

    await press(LogicalKeyboardKey.arrowDown);
    await press(LogicalKeyboardKey.select);
    await press(LogicalKeyboardKey.contextMenu);
    await press(LogicalKeyboardKey.arrowRight);
    await press(LogicalKeyboardKey.select);
    await press(LogicalKeyboardKey.arrowDown);
    await press(LogicalKeyboardKey.select);
    await press(LogicalKeyboardKey.arrowLeft);
    await press(LogicalKeyboardKey.select);
    await press(LogicalKeyboardKey.arrowDown);
    await press(LogicalKeyboardKey.select);
    expect(log, ['play 0', 'menu 0', 'fav 0', 'fav 1', 'play 1', 'play 2']);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));
}
