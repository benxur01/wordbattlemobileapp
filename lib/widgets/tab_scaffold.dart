import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme.dart';
import 'bottom_nav.dart';
import 'primary_button.dart';

/// A screen of the tab bar: the page, and the bar floating over its end.
///
/// The bar gives the page more room while it is read — scrolling down shrinks
/// it, scrolling up or coming back to the top brings it back — see
/// [NavBarSize]. Only the bar and what is [pinned] to it hear of that; the page
/// is neither rebuilt nor laid out again.
class TabScaffold extends StatefulWidget {
  const TabScaffold({
    super.key,
    required this.body,
    required this.bar,
    this.pinned,
    this.showBar = true,
  });

  /// The page. Its list has to end with [BottomNav.height] of free space, and
  /// with [TabScaffold.pinnedSpace] under a [pinned] card.
  final Widget body;

  final BottomNav bar;

  /// A card that stands on the bar and goes down with it when it shrinks.
  final Widget? pinned;

  /// False takes the bar off the screen without forgetting its state.
  final bool showBar;

  /// Between the bar and the card [pinned] to it.
  static const _pinnedGap = 8.0;

  /// The room a list has to leave for a [pinned] card, on top of what it leaves
  /// for the bar: exactly as high as the card, however large the type.
  static Widget pinnedSpace(Widget pinned) => Padding(
        padding: const EdgeInsets.only(top: _pinnedGap),
        child: Visibility(
          visible: false,
          maintainSize: true,
          maintainAnimation: true,
          maintainState: true,
          child: pinned,
        ),
      );

  @override
  State<TabScaffold> createState() => _TabScaffoldState();
}

class _TabScaffoldState extends State<TabScaffold> with SingleTickerProviderStateMixin {
  final _size = NavBarSize();

  /// 0 for the large bar, 1 for the small one.
  late final AnimationController _shrink = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 250),
  );

  /// The list that was last heard from.
  BuildContext? _list;

  @override
  void initState() {
    super.initState();
    _size.addListener(_resize);
  }

  void _resize() {
    final target = _size.small ? 1.0 : 0.0;
    if (reducedMotion(context)) {
      _shrink.value = target;
    } else {
      // Eased from wherever it is, so a change of mind halfway does not jump.
      _shrink.animateTo(target, curve: Curves.easeOutCubic);
    }
  }

  @override
  void didUpdateWidget(TabScaffold oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_size.small) return;
    // A page whose list has made way for something that does not scroll cannot
    // bring the bar back.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !(_list?.mounted ?? false)) _size.enlarge();
    });
  }

  @override
  void dispose() {
    _size.dispose();
    _shrink.dispose();
    super.dispose();
  }

  /// Whether a notification is from the page's own list, rather than from
  /// something that scrolls inside it or sideways.
  bool _isMain(int depth, ScrollMetrics metrics) => depth == 0 && metrics.axis == Axis.vertical;

  bool _onScroll(ScrollUpdateNotification notification) {
    if (_isMain(notification.depth, notification.metrics)) {
      _list = notification.context;
      _size.scrolled(notification.metrics);
    }
    return false;
  }

  bool _onMetrics(ScrollMetricsNotification notification) {
    if (_isMain(notification.depth, notification.metrics)) {
      _list = notification.context;
      _size.resized(notification.metrics);
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final pinned = widget.pinned;
    return Stack(
      children: [
        Positioned.fill(
          child: NotificationListener<ScrollMetricsNotification>(
            onNotification: _onMetrics,
            child: NotificationListener<ScrollUpdateNotification>(
              onNotification: _onScroll,
              child: widget.body,
            ),
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: Visibility(
            visible: widget.showBar,
            maintainState: true,
            child: Stack(
              // The shadow of a pinned card.
              clipBehavior: Clip.none,
              children: [
                Positioned(left: 0, right: 0, bottom: 0, child: _EdgeFade(underPinned: pinned != null)),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (pinned != null)
                      AnimatedBuilder(
                        animation: _shrink,
                        builder: (context, child) => Transform.translate(
                          offset: Offset(0, (BottomNav.fullHeight - BottomNav.smallHeight) * _shrink.value),
                          child: child,
                        ),
                        child: RepaintBoundary(
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(
                              BottomNav.sideMargin,
                              0,
                              BottomNav.sideMargin,
                              // The bar's own box reaches a little over the pill.
                              TabScaffold._pinnedGap - BottomNav.reach,
                            ),
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(18),
                                boxShadow: floatingShadow,
                              ),
                              child: pinned,
                            ),
                          ),
                        ),
                      ),
                    NavBarScope(shrink: _shrink, enlarge: _size.enlarge, child: widget.bar),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Decides between the large and the small bar from how the list over it moves.
class NavBarSize extends ChangeNotifier {
  /// How far the list has to travel one way before the bar follows. A trembling
  /// finger does not get this far, and a list with less travel than this never
  /// shrinks the bar.
  static const threshold = 14.0;

  /// Coming back this close to the top brings the large bar, however short the
  /// way was. Well below [threshold], where the bar shrinks on the way down
  /// from the top, so that the two do not take turns under a slow finger.
  static const topZone = 8.0;

  bool get small => _small;
  bool _small = false;

  double _offset = 0;

  /// The furthest the list has been since the last change, against the way that
  /// leads to the next one: what [threshold] is measured from.
  double _anchor = 0;

  /// The list has moved.
  void scrolled(ScrollMetrics metrics) {
    _offset = _within(metrics);
    if (_small) {
      _anchor = math.max(_anchor, _offset);
      if (_offset <= topZone || _anchor - _offset >= threshold) enlarge();
    } else {
      // From the lowest point, near the top as well: were the anchor to move
      // along down there, it would be up to the frames how far.
      _anchor = math.min(_anchor, _offset);
      if (_offset - _anchor >= threshold) _set(true);
    }
  }

  /// The list has more or less in it than before, or more or less room. What
  /// that does to its offset is nobody's scrolling.
  void resized(ScrollMetrics metrics) {
    final offset = _within(metrics);
    _anchor = math.max(0, _anchor + offset - _offset);
    _offset = offset;
    if (offset <= topZone || metrics.maxScrollExtent - metrics.minScrollExtent < threshold) enlarge();
  }

  /// Back to the large bar, until the list is scrolled down some more.
  void enlarge() => _set(false);

  void _set(bool small) {
    if (_small == small) return;
    _anchor = _offset;
    _small = small;
    notifyListeners();
  }

  /// Past either end the list only bounces, which is no scrolling either.
  static double _within(ScrollMetrics metrics) =>
      (metrics.pixels - metrics.minScrollExtent).clamp(0.0, metrics.maxScrollExtent - metrics.minScrollExtent);
}

/// How [TabScaffold] reaches the bar in it.
class NavBarScope extends InheritedWidget {
  const NavBarScope({super.key, required this.shrink, required this.enlarge, required super.child});

  /// 0 for the large bar, 1 for the small one.
  final Animation<double> shrink;
  final VoidCallback enlarge;

  static NavBarScope? of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<NavBarScope>();

  @override
  bool updateShouldNotify(NavBarScope oldWidget) => shrink != oldWidget.shrink;
}

/// Lets the page run out into the background under the bar, where half a line
/// of text would otherwise show.
///
/// With a card pinned to the bar the page ends behind the card: what would be
/// left of it is a strip between the two, too low for a line of anything.
class _EdgeFade extends StatelessWidget {
  const _EdgeFade({required this.underPinned});

  final bool underPinned;

  @override
  Widget build(BuildContext context) {
    final (solid, fade) =
        underPinned ? (BottomNav.height + TabScaffold._pinnedGap, 24.0) : (BottomNav.bottomMargin / 2, 35.0);
    return IgnorePointer(
      child: RepaintBoundary(
        child: SizedBox(
          height: solid + fade,
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [WBColors.bg.withValues(alpha: 0), WBColors.bg],
                stops: [0, fade / (solid + fade)],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
