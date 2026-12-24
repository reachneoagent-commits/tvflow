import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:window_manager/window_manager.dart';

import '../state/app_state.dart';
import '../ui/theme.dart' show PaletteX;
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../ui/widgets.dart' show IconBtn, NavPill, Pressable, RoundIconButton;

/// True on macOS, Windows and Linux, where TVflow has its own window.
final bool isDesktop = Platform.isMacOS || Platform.isWindows || Platform.isLinux;

/// True on Android TV / Fire TV: driven by a remote control, full-screen all the time.
/// Set once at startup by [detectDevice]; phones and tablets running Android are not TVs.
bool isTv = false;

/// Remote Back handlers, innermost first: each returns true when it consumed the press
/// (for example by moving focus from a list to its category rail).
final List<bool Function()> tvBackHandlers = [];

/// What to call this machine in messages: "Mac" on a Mac, "device" on phones, tablets and TVs.
String get deviceName => Platform.isMacOS ? 'Mac' : (isDesktop ? 'computer' : 'device');

/// True on a phone or tablet (touch, no remote).
bool isTouch = false;

const _deviceChannel = MethodChannel('tvflow/device');

Future<void> detectDevice() async {
  if (Platform.isAndroid) {
    try {
      isTv = await _deviceChannel.invokeMethod<bool>('isTv') ?? false;
    } catch (_) {
      isTv = false;
    }
    isTouch = !isTv;
  } else if (Platform.isIOS) {
    isTouch = true;
  } else if (isDesktop && Platform.environment['TVFLOW_FORCE_TV'] == '1') {
    // Development: lay the app out and drive it like a TV on a desktop window.
    isTv = true;
  }
}

/// How much room the window has. Phones are compact, tablets in portrait and small windows
/// are medium, everything else (desktop, TV, tablets in landscape) is expanded.
enum FormFactor { compact, medium, expanded }

FormFactor formOf(BuildContext context) {
  final w = MediaQuery.sizeOf(context).width;
  return w < 600 ? FormFactor.compact : (w < 900 ? FormFactor.medium : FormFactor.expanded);
}

extension FormX on BuildContext {
  FormFactor get form => formOf(this);
  bool get compact => form == FormFactor.compact;
  bool get expanded => form == FormFactor.expanded;

  /// A dialog width that never overflows a narrow screen.
  double dialogW(double w) => w.clamp(0.0, MediaQuery.sizeOf(this).width - 56);

  /// Side margin of pages: tighter on phones.
  double get gutter => compact ? 14 : 28;
}

/// Left padding that clears the macOS traffic lights; nothing is needed elsewhere.
double get windowButtonsInset => Platform.isMacOS ? 84 : 20;

/// Full-screen is a window mode on desktop and a no-op on TV (always full-screen).
/// On phones and tablets it hides the system bars and turns the screen to landscape for video.
Future<void> setWindowFullScreen(bool v) async {
  if (isDesktop) {
    await windowManager.setFullScreen(v);
  } else if (isTouch) {
    await SystemChrome.setEnabledSystemUIMode(v ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge);
    await SystemChrome.setPreferredOrientations(
        v ? [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight] : <DeviceOrientation>[]);
  }
}

/// Dragging the top bar moves the window on desktop only.
class WindowDragArea extends StatelessWidget {
  const WindowDragArea({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => isDesktop ? DragToMoveArea(child: child) : child;
}

/// Where focus last was, so a redraw that drops focus can put it back close by.
Rect? _lastFocusRect;

// ---- Pop-ups: dialogs, drop-down menus, bottom sheets and the player's side panels ----

/// Open pop-ups, oldest first. Each gives its focus scope, or null while something covers it.
final List<FocusScopeNode? Function()> _tvPopups = [];

/// The focus scope of the pop-up on top, if one is showing. The remote stays inside it.
FocusScopeNode? tvPopupScope() {
  for (final p in _tvPopups.reversed) {
    final s = p();
    if (s != null) return s;
  }
  return null;
}

// ---- Pages pushed over the main screen (playlist settings, details, add playlist) ----

final List<FocusScopeNode? Function()> _tvPages = [];

/// The focus scope of the pushed page on screen, if any. The main screen stays alive underneath,
/// so without this the remote could wander onto buttons nobody can see.
FocusScopeNode? tvPageScope() {
  for (final p in _tvPages.reversed) {
    final s = p();
    if (s != null) return s;
  }
  return null;
}

/// Whatever the remote is confined to right now: a pop-up, else a pushed page.
FocusScopeNode? tvTopScope() => tvPopupScope() ?? tvPageScope();

// `mounted`: a remembered button may have left the screen since.
bool _isButton(FocusNode? n) => n != null && n is! FocusScopeNode && (n.context?.mounted ?? false) && !_isContainer(n);

bool _isClose(FocusNode n) {
  final icon = n.context?.findAncestorWidgetOfExactType<IconBtn>()?.icon ??
      n.context?.findAncestorWidgetOfExactType<RoundIconButton>()?.icon;
  return icon == LucideIcons.x || icon == LucideIcons.arrowLeft || icon == LucideIcons.chevronLeft;
}

/// Puts the highlight inside a pop-up: keeps what is already selected there (an autofocused
/// choice), else takes the first option. A close "X" is used only when [orClose] and nothing else exists.
bool _enterPopup(FocusScopeNode scope, {bool orClose = true}) {
  var target = FocusManager.instance.primaryFocus;
  if (!_isButton(target) || !target!.ancestors.contains(scope)) {
    final kept = scope.focusedChild;
    target = _isButton(kept) && kept!.canRequestFocus ? kept : null;
    if (target == null) {
      var bestScore = double.infinity;
      for (final n in scope.traversalDescendants) {
        if (!_isButton(n) || !n.canRequestFocus) continue;
        if (!orClose && _isClose(n)) continue;
        final score = (_isClose(n) ? 1e12 : 0) + n.rect.top * 10000 + n.rect.left;
        if (score < bestScore) {
          bestScore = score;
          target = n;
        }
      }
    }
    if (target == null) return false;
    target.requestFocus();
  }
  Scrollable.ensureVisible(target.context!, alignment: 0.5);
  return true;
}

/// Selects something in a pop-up that has just opened, waiting a little for its content to load.
Future<void> _settlePopup(FocusScopeNode? Function() popup, Duration first) async {
  await Future<void>.delayed(first);
  for (var i = 0; i < 6; i++) {
    final s = popup();
    if (s != null && tvTopScope() == s && _enterPopup(s, orClose: i == 5)) return;
    await Future<void>.delayed(const Duration(milliseconds: 150));
  }
}

/// Goes back to the button a pop-up was opened from, unless something else already has the highlight.
void _returnFocus(FocusNode? to) {
  Future<void>.delayed(const Duration(milliseconds: 60), () {
    if (!_isButton(to) || !to!.canRequestFocus) return;
    // Never back onto something covered: a page or pop-up may have opened in the meantime.
    final top = tvTopScope();
    if (top != null && !to.ancestors.contains(top)) return;
    if (!(ModalRoute.of(to.context!)?.isCurrent ?? true)) return;
    if (!_isButton(FocusManager.instance.primaryFocus)) to.requestFocus();
  });
}

/// Route name of full-screen video pages, which run the remote themselves.
const tvFullScreenRoute = 'full-screen';

/// Handles every pop-up that is a route (showDialog, showMenu, PopupMenuButton, bottom sheets)
/// and every page pushed over the main screen.
class TvPopupObserver extends NavigatorObserver {
  final _open = <Route<dynamic>, ({FocusScopeNode? Function() scope, FocusNode? from})>{};

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (!isTv) return;
    final popup = route is PopupRoute;
    if (route is! ModalRoute || !popup && (route is! PageRoute || previousRoute == null || route.settings.name == tvFullScreenRoute)) return;
    FocusScopeNode? scope() {
      final c = route.subtreeContext;
      return route.isCurrent && c != null && c.mounted ? FocusScope.of(c) : null;
    }

    final p = FocusManager.instance.primaryFocus;
    _open[route] = (scope: scope, from: _isButton(p) ? p : null);
    (popup ? _tvPopups : _tvPages).add(scope);
    _settlePopup(scope, route.transitionDuration + const Duration(milliseconds: 60));
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) => _closed(route);

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) => _closed(route);

  void _closed(Route<dynamic> route) {
    final e = _open.remove(route);
    if (e == null) return;
    _tvPopups.remove(e.scope);
    _tvPages.remove(e.scope);
    _returnFocus(e.from);
  }
}

final tvPopupObserver = TvPopupObserver();

/// The same behaviour for pop-ups drawn on top of a page without a route (the player's side panels).
class TvPopup extends StatefulWidget {
  const TvPopup({super.key, required this.child});
  final Widget child;
  @override
  State<TvPopup> createState() => _TvPopupState();
}

class _TvPopupState extends State<TvPopup> {
  final _scope = FocusScopeNode(debugLabel: 'tv-popup');
  FocusNode? _from;

  FocusScopeNode? _current() => mounted && (ModalRoute.of(context)?.isCurrent ?? true) ? _scope : null;

  @override
  void initState() {
    super.initState();
    if (!isTv) return;
    final p = FocusManager.instance.primaryFocus;
    if (_isButton(p)) _from = p;
    _tvPopups.add(_current);
    _settlePopup(_current, const Duration(milliseconds: 200));
  }

  @override
  void dispose() {
    if (isTv) {
      _tvPopups.remove(_current);
      _returnFocus(_from);
    }
    _scope.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => isTv ? FocusScope(node: _scope, child: widget.child) : widget.child;
}

/// Moves focus onto a button: the one nearest where focus was before, else the first on-screen.
bool tvEnterFocus() {
  final top = tvTopScope();
  if (top != null) return _enterPopup(top);
  final primary = FocusManager.instance.primaryFocus;
  final scope = primary?.nearestScope ?? FocusManager.instance.rootScope;
  FocusNode? best;
  var bestD = double.infinity;
  for (final n in scope.traversalDescendants) {
    if (n == primary || n is FocusScopeNode || _isContainer(n)) continue;
    if (!n.canRequestFocus || n.context == null) continue;
    // A screen that never had focus starts at its first button; otherwise stay near the last one.
    final d = (_lastFocusRect == null || scope.focusedChild == null)
        ? n.rect.top * 10000 + n.rect.left
        : (n.rect.center - _lastFocusRect!.center).distanceSquared;
    if (d < bestD) {
      bestD = d;
      best = n;
    }
  }
  if (best == null) return false;
  best.requestFocus();
  return true;
}

/// A focus node that wraps a whole page rather than being a button or field.
bool _isContainer(FocusNode n) {
  final ctx = n.context;
  if (ctx == null) return true;
  final screen = MediaQuery.sizeOf(ctx);
  return n.rect.width * n.rect.height > screen.width * screen.height * 0.5;
}

/// Moves focus to the best button in [dir] from the focused one. Done by geometry: Flutter's own
/// traversal gets stuck on this layout. Up/down prefers the next row of controls even when it
/// sits off to the side (so the tabs next to a title are reachable); left/right stays on the row.
bool tvMove(TraversalDirection dir, {FocusNode? cur, Rect? from}) {
  cur ??= FocusManager.instance.primaryFocus;
  // Focus was dropped (the page redrew): carry on from where it was, in the direction pressed.
  final lost = cur == null || cur is FocusScopeNode || _isContainer(cur);
  // With a pop-up open, never move around the page behind it.
  final popup = tvPopupScope();
  if (popup != null && (lost || !cur.ancestors.contains(popup))) return _enterPopup(popup);
  final page = tvPageScope();
  if (popup == null && page != null && !lost && !cur.ancestors.contains(page)) return _enterPopup(page);
  if (lost && from == null) return tvEnterFocus();
  final scope = (lost ? popup ?? page ?? FocusManager.instance.rootScope : cur.nearestScope) ?? FocusManager.instance.rootScope;
  if (!lost && dir == TraversalDirection.right && (cur.context?.getInheritedWidgetOfExactType<TvEntryScope>()?.onRight?.call() ?? false)) {
    return true;
  }
  final c = lost ? from! : cur.rect;
  final horizontal = dir == TraversalDirection.left || dir == TraversalDirection.right;
  FocusNode? best;
  var bestScore = double.infinity;
  // From the menu bar, Down goes to the next row of controls, whatever its side of the screen.
  final fromBar = !lost && dir == TraversalDirection.down && cur.context?.getInheritedWidgetOfExactType<TvBarScope>() != null;
  if (fromBar) {
    // A page with a category list starts there, on the category that is showing.
    for (final n in scope.traversalDescendants) {
      final e = n.context?.getInheritedWidgetOfExactType<TvEntryScope>()?.current();
      if (e == null) continue;
      if (e.canRequestFocus && (e.context?.mounted ?? false)) return _land(e);
      break;
    }
    final cands = <FocusNode>[];
    var minMain = double.infinity;
    for (final n in scope.traversalDescendants) {
      if (n == cur || n is FocusScopeNode || !n.canRequestFocus || n.context == null) continue;
      if (_isContainer(n) || n.context!.getInheritedWidgetOfExactType<TvBarScope>() != null) continue;
      final m = n.rect.center.dy - c.center.dy;
      if (m <= 1) continue;
      cands.add(n);
      if (m < minMain) minMain = m;
    }
    for (final n in cands) {
      if (n.rect.center.dy - c.center.dy > minMain + 20) continue;
      final d = (n.rect.center.dx - c.center.dx).abs();
      if (d < bestScore) {
        bestScore = d;
        best = n;
      }
    }
    if (best == null) return false;
    best.requestFocus();
    return true;
  }
  final fromSide = !lost && dir == TraversalDirection.right && cur.context?.getInheritedWidgetOfExactType<TvSideScope>() != null;
  // Up/down stays in the list it is in until that list ends. Rows scrolled out of view sit behind
  // the page header, so by distance alone the header's buttons would win over the next row.
  final list = lost || horizontal ? null : _listOf(cur.context);
  if (list != null && cur != null) {
    for (final n in scope.traversalDescendants) {
      if (n == cur || n is FocusScopeNode || !n.canRequestFocus || n.context == null) continue;
      if (_isContainer(n) || cur.ancestors.contains(n)) continue;
      final r = n.rect;
      final main = dir == TraversalDirection.down ? r.center.dy - c.center.dy : c.center.dy - r.center.dy;
      if (main <= 1 || _listOf(n.context) != list) continue;
      final gap = _gap(c.left, c.right, r.left, r.right);
      // The nearest row first, then the closest button in it: a short last row is still a row.
      final score = main + (r.center.dx - c.center.dx).abs() * 0.06 + gap * 0.5;
      if (score < bestScore) {
        bestScore = score;
        best = n;
      }
    }
    if (best != null) return _land(best);
    final pos = list.position;
    if (dir == TraversalDirection.down ? pos.extentAfter > 1 : pos.extentBefore > 1) {
      // Holding the button outran the list: bring in the next rows, then carry on from there.
      if (_catchingUp) return true;
      _catchingUp = true;
      final step = pos.viewportDimension * (dir == TraversalDirection.down ? 0.5 : -0.5);
      pos.jumpTo((pos.pixels + step).clamp(pos.minScrollExtent, pos.maxScrollExtent));
      final from = cur;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _catchingUp = false;
        // Nothing to focus down there (the list ends in plain text): showing it was enough.
        if (from.context != null && from.hasPrimaryFocus) tvMove(dir, cur: from);
      });
      WidgetsBinding.instance.scheduleFrame();
      return true;
    }
    // The top of the titles: the page's own buttons (sort, favourites) come before the menu bar,
    // whichever side they are on.
    if (dir == TraversalDirection.up && cur.context?.getInheritedWidgetOfExactType<TvEntryScope>() == null) {
      for (final n in scope.traversalDescendants) {
        if (n is FocusScopeNode || !n.canRequestFocus || n.context == null || _isContainer(n)) continue;
        if (n.context!.getInheritedWidgetOfExactType<TvBarScope>() != null || _listOf(n.context) != null) continue;
        final main = c.center.dy - n.rect.center.dy;
        if (main <= 1) continue;
        final score = main + (n.rect.center.dx - c.center.dx).abs() * 0.06;
        if (score < bestScore) {
          bestScore = score;
          best = n;
        }
      }
      if (best != null) return _land(best);
    }
  }
  for (final n in scope.traversalDescendants) {
    if (n == cur || n is FocusScopeNode || !n.canRequestFocus || n.context == null) continue;
    if (_isContainer(n) || (!lost && cur.ancestors.contains(n))) continue;
    // Right from a side menu goes into its page, never up to the menu bar.
    if (fromSide && n.context!.getInheritedWidgetOfExactType<TvBarScope>() != null) continue;
    final r = n.rect;
    final double main;
    switch (dir) {
      case TraversalDirection.down:
        main = r.center.dy - c.center.dy;
      case TraversalDirection.up:
        main = c.center.dy - r.center.dy;
      case TraversalDirection.right:
        main = r.center.dx - c.center.dx;
      case TraversalDirection.left:
        main = c.center.dx - r.center.dx;
    }
    if (main <= 1) continue;
    // Anything scrolled out of sight in another list is not a place to go.
    if (!_inView(n)) continue;
    // Beside the end of a list there is nothing below or above: stay instead of changing column.
    if (list != null && _listOf(n.context) != null && (r.left > c.right - 4 || r.right < c.left + 4)) continue;
    final double gap = horizontal ? _gap(c.top, c.bottom, r.top, r.bottom) : _gap(c.left, c.right, r.left, r.right);
    final double score;
    if (horizontal) {
      // Same row first: anything sharing the row beats anything on a different one.
      score = gap == 0 ? main : 100000 + main + gap * 3;
    } else {
      final dx = (r.center.dx - c.center.dx).abs();
      // Straight above/below first: a neighbour in another column (the category list next to the
      // channel grid) must never win over the next row of the same column.
      score = gap == 0 ? main + dx * 0.06 : 100000 + main + gap * 3;
    }
    // Between the page's rows (a heading sits there), a side menu takes the nearest one.
    final ranked = fromSide && gap > 0 ? 100000 + gap : score;
    if (ranked < bestScore) {
      bestScore = ranked;
      best = n;
    }
  }
  // Right never jumps to another row (the end of a row is the end); Left may, to reach the side list.
  // A side menu is the exception: Right from it enters the page, whatever row that starts on.
  if (best != null && dir == TraversalDirection.right && bestScore >= 100000 &&
      !fromSide) {
    return false;
  }
  if (best == null) return false;
  // Entering a list that has a current choice (the category rail) goes to that choice.
  final entry = best.context?.getInheritedWidgetOfExactType<TvEntryScope>();
  if (entry != null && (lost || cur.context?.getInheritedWidgetOfExactType<TvEntryScope>() == null)) {
    final n = entry.current();
    if (n != null && n.canRequestFocus && (n.context?.mounted ?? false)) best = n;
  }
  // Up into the menu bar lands on the page you are on, not on whatever happens to be above.
  if (dir == TraversalDirection.up && best.context?.getInheritedWidgetOfExactType<TvBarScope>() != null) {
    for (final n in scope.traversalDescendants) {
      if (n.canRequestFocus && n.context?.findAncestorWidgetOfExactType<NavPill>()?.active == true) {
        best = n;
        break;
      }
    }
  }
  return _land(best!);
}

bool _catchingUp = false;

bool _land(FocusNode n) {
  n.requestFocus();
  final ctx = n.context;
  if (ctx != null) Scrollable.ensureVisible(ctx, alignment: 0.5, duration: const Duration(milliseconds: 120));
  return true;
}

/// The up/down list a button is in, if any.
ScrollableState? _listOf(BuildContext? ctx) {
  if (ctx == null || !ctx.mounted) return null;
  ScrollableState? found;
  ctx.visitAncestorElements((e) {
    if (e is StatefulElement && e.state is ScrollableState) {
      final s = e.state as ScrollableState;
      if (axisDirectionToAxis(s.axisDirection) == Axis.vertical) {
        found = s;
        return false;
      }
    }
    return true;
  });
  return found;
}

/// False for a button scrolled out of its list's window.
bool _inView(FocusNode n) {
  final box = _listOf(n.context)?.context.findRenderObject();
  if (box is! RenderBox || !box.hasSize) return true;
  final view = MatrixUtils.transformRect(box.getTransformTo(null), Offset.zero & box.size);
  return n.rect.bottom > view.top + 4 && n.rect.top < view.bottom - 4;
}

double _gap(double a0, double a1, double b0, double b1) {
  if (b0 > a1) return b0 - a1;
  if (a0 > b1) return a0 - b1;
  return 0;
}

/// On TV, arrows move between buttons by geometry, and the first press with nothing focused
/// lands on the nearest button to where focus was.
class TvFocusEntry extends StatefulWidget {
  const TvFocusEntry({super.key, required this.child});
  final Widget child;

  @override
  State<TvFocusEntry> createState() => _TvFocusEntryState();
}

class _TvFocusEntryState extends State<TvFocusEntry> {
  static final _dirs = {
    LogicalKeyboardKey.arrowUp: TraversalDirection.up,
    LogicalKeyboardKey.arrowDown: TraversalDirection.down,
    LogicalKeyboardKey.arrowLeft: TraversalDirection.left,
    LogicalKeyboardKey.arrowRight: TraversalDirection.right,
  };

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addListener(_remember);
    FocusManager.instance.addEarlyKeyEventHandler(_rescue);
  }

  /// When the highlighted button is removed from the page, the highlight falls back to the very top,
  /// above this widget, and its key handler hears nothing. Any arrow brings it back.
  KeyEventResult _rescue(KeyEvent e) {
    final p = FocusManager.instance.primaryFocus;
    final dir = _dirs[e.logicalKey];
    if (!isTv || dir == null || e is KeyUpEvent || (p != null && p != FocusManager.instance.rootScope)) {
      return KeyEventResult.ignored;
    }
    if (!tvMove(dir, from: _lastFocusRect)) tvEnterFocus();
    return KeyEventResult.handled;
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_remember);
    FocusManager.instance.removeEarlyKeyEventHandler(_rescue);
    super.dispose();
  }

  void _remember() {
    if (!isTv) return;
    final p = FocusManager.instance.primaryFocus;
    if (p != null && p is! FocusScopeNode && p.context != null && !_isContainer(p)) _lastFocusRect = p.rect;
  }

  @override
  Widget build(BuildContext context) {
    if (!isTv) return widget.child;
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: (_, e) {
        if (e is KeyUpEvent) return KeyEventResult.ignored;
        final p = FocusManager.instance.primaryFocus;
        final dir = _dirs[e.logicalKey];
        final container = p == null || p is FocusScopeNode || _isContainer(p);
        // Holding OK must not also press the first option of the pop-up it just opened.
        if (e is KeyRepeatEvent && (e.logicalKey == LogicalKeyboardKey.select || e.logicalKey == LogicalKeyboardKey.enter)) {
          return KeyEventResult.handled;
        }
        if (dir != null) {
          // Left/right move the cursor inside a text field that is being edited.
          final editing = p?.context?.widget is EditableText;
          if (editing && (dir == TraversalDirection.left || dir == TraversalDirection.right)) {
            return KeyEventResult.ignored;
          }
          if (container) {
            if (!tvMove(dir, from: _lastFocusRect)) tvEnterFocus();
          } else {
            tvMove(dir);
          }
          return KeyEventResult.handled;
        }
        if (e is KeyDownEvent && e.logicalKey == LogicalKeyboardKey.select && container) {
          return tvEnterFocus() ? KeyEventResult.handled : KeyEventResult.ignored;
        }
        return KeyEventResult.ignored;
      },
      child: widget.child,
    );
  }
}

/// On TV, a text field is a button until OK is pressed: moving over it with the arrows must not
/// pop up the on-screen keyboard. After OK the field takes focus and the keyboard opens.
class TvEditGate extends StatefulWidget {
  const TvEditGate({super.key, required this.child});
  final Widget child;
  @override
  State<TvEditGate> createState() => _TvEditGateState();
}

class _TvEditGateState extends State<TvEditGate> {
  final _gate = FocusNode(debugLabel: 'tv-edit-gate', skipTraversal: true);
  bool _editing = false;

  @override
  void dispose() {
    _gate.dispose();
    super.dispose();
  }

  void _begin() {
    setState(() => _editing = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _gate.requestFocus();
      _gate.nextFocus();
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!isTv) return widget.child;
    if (_editing) {
      return Focus(
        focusNode: _gate,
        onFocusChange: (has) {
          if (!has && mounted) setState(() => _editing = false);
        },
        child: widget.child,
      );
    }
    return Pressable(
      onTap: _begin,
      radius: 14,
      child: AbsorbPointer(child: ExcludeFocus(child: widget.child)),
    );
  }
}

/// Marks a side menu whose Right key leads into the page beside it.
class TvSideScope extends InheritedWidget {
  const TvSideScope({super.key, required super.child});
  @override
  bool updateShouldNotify(TvSideScope oldWidget) => false;
}

/// Marks a list with a current choice. Coming into it from outside lands on that choice.
class TvEntryScope extends InheritedWidget {
  const TvEntryScope({super.key, required this.current, this.onRight, required super.child});
  final FocusNode? Function() current;

  /// Right out of the list. True when the page takes it from here.
  final bool Function()? onRight;
  @override
  bool updateShouldNotify(TvEntryScope oldWidget) => false;
}

/// Marks the menu bar, so navigation can tell when focus is up there.
class TvBarScope extends InheritedWidget {
  const TvBarScope({super.key, required super.child});
  @override
  bool updateShouldNotify(TvBarScope oldWidget) => false;
}

/// Keeps pages inside the part of the screen a TV actually shows. Many TVs (plasma and older LCDs
/// especially) crop the edges of the picture, which cut off the menu bar. The margin is a
/// percentage of the screen, adjustable in Settings > Player.
class TvSafeArea extends StatelessWidget {
  const TvSafeArea({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!isTv) return child;
    final pct = AppScope.of(context).integer(P.tvMargin, 5).clamp(0, 15);
    final size = MediaQuery.sizeOf(context);
    return ColoredBox(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: size.width * pct / 100, vertical: size.height * pct / 100),
        child: child,
      ),
    );
  }
}

/// Draws the TV focus outline around a child whose focus node belongs to an ancestor
/// (for example the child of a PopupMenuButton, which is focusable but draws nothing).
class TvFocusRing extends StatefulWidget {
  const TvFocusRing({super.key, required this.child, this.radius = 17});
  final Widget child;
  final double radius;
  @override
  State<TvFocusRing> createState() => _TvFocusRingState();
}

class _TvFocusRingState extends State<TvFocusRing> {
  FocusNode? _node;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final n = Focus.maybeOf(context, scopeOk: false);
    if (n != _node) {
      _node?.removeListener(_changed);
      _node = n;
      n?.addListener(_changed);
    }
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _node?.removeListener(_changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!isTv) return widget.child;
    return DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(widget.radius),
        border: (_node?.hasFocus ?? false) ? Border.all(color: context.pal.accent, width: 3) : null,
      ),
      child: widget.child,
    );
  }
}
