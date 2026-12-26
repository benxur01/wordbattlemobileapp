import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme.dart';
import 'nav_icons.dart';
import 'primary_button.dart';
import 'tab_scaffold.dart';

enum WBTab { home, friends, board, profile }

/// The tab bar of the lobby, friends, board and profile screens: a pill that
/// floats over the page near its lower edge.
///
/// Swapping the highlighted tab instantly reads as a glitch on a phone, so the
/// blue tile slides from the previous tab to the new one and the icon and label
/// colours cross-fade with it. Each screen builds its own `BottomNav`, so the
/// animation cannot rely on state surviving the swap — [previous] tells the
/// freshly-mounted bar where the highlight is coming from.
///
/// Inside a [TabScaffold] the bar also shrinks to its icons while the page
/// under it is scrolled down. On its own it stays large.
class BottomNav extends StatefulWidget {
  const BottomNav({
    super.key,
    required this.active,
    required this.friendRequestCount,
    required this.onHome,
    required this.onFriends,
    required this.onBoard,
    required this.onProfile,
    this.previous,
  });

  final WBTab active;

  /// The tab that was highlighted on the screen we came from, or null when the
  /// bar appears from somewhere outside the tab bar (duel, onboarding, …) and
  /// should simply start in place.
  final WBTab? previous;

  final int friendRequestCount;
  final VoidCallback onHome;
  final VoidCallback onFriends;
  final VoidCallback onBoard;
  final VoidCallback onProfile;

  /// How far the pill stays from the sides and the bottom of the screen.
  static const sideMargin = 14.0;
  static const bottomMargin = 10.0;

  /// The pill with its labels, and with the icons alone.
  static const fullHeight = 64.0;
  static const smallHeight = 52.0;
  static const smallWidth = 258.0;

  /// How far a tab answers above and below the pill. The canvas is drawn
  /// smaller on a narrow phone, and with this even the small bar is 48dp high
  /// to a finger there.
  static const reach = 6.0;

  /// The large bar from its top edge to the bottom of the screen: how much a
  /// list that scrolls under it has to leave free at its end. The same whatever
  /// size the bar is, so that shrinking never moves the list.
  static const height = fullHeight + bottomMargin;

  @override
  State<BottomNav> createState() => _BottomNavState();
}

class _BottomNavState extends State<BottomNav> with SingleTickerProviderStateMixin {
  late final AnimationController _slide = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 280),
    value: 1,
  );

  /// The fractional tab index the highlight currently sits on.
  late Animation<double> _position;

  bool _started = false;

  @override
  void initState() {
    super.initState();
    _aim();
  }

  void _aim() {
    _position = _slide.drive(
      Tween(
        begin: (widget.previous ?? widget.active).index.toDouble(),
        end: widget.active.index.toDouble(),
      ).chain(CurveTween(curve: Curves.easeOutCubic)),
    );
  }

  @override
  void didUpdateWidget(BottomNav oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active != oldWidget.active || widget.previous != oldWidget.previous) _aim();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Here rather than in initState, which is too early to ask whether the
    // phone wants animations at all.
    if (_started) return;
    _started = true;
    if (widget.previous != null && widget.previous != widget.active && !reducedMotion(context)) {
      _slide.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _slide.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scope = NavBarScope.of(context);
    final shrink = scope?.shrink ?? kAlwaysDismissedAnimation;
    final requests = widget.friendRequestCount;
    final tabs = [
      (WBTab.home, WBNavIcon.home, 'Bosh', widget.onHome, null),
      (WBTab.friends, WBNavIcon.friends, "Do'stlar", widget.onFriends, requests > 0 ? requests : null),
      (WBTab.board, WBNavIcon.board, 'Reyting', widget.onBoard, null),
      (WBTab.profile, WBNavIcon.profile, 'Profil', widget.onProfile, null),
    ];

    // Its own layer: the page scrolling under it does not repaint the bar, nor
    // the bar changing size the page.
    return RepaintBoundary(
      child: SizedBox(
        height: BottomNav.height + BottomNav.reach,
        child: CustomMultiChildLayout(
          delegate: _BarLayout(shrink: shrink, position: _position),
          children: [
            LayoutId(id: _BarPart.surface, child: _BarSurface()),
            LayoutId(id: _BarPart.highlight, child: _Highlight()),
            for (final (i, (tab, icon, label, onTap, badge)) in tabs.indexed)
              LayoutId(
                id: tab,
                child: _NavItem(
                  icon: icon,
                  label: label,
                  selected: tab == widget.active,
                  index: i,
                  position: _position,
                  shrink: shrink,
                  onTap: () {
                    HapticFeedback.lightImpact();
                    if (tab == widget.active) scope?.enlarge();
                    onTap();
                  },
                  badge: badge,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

enum _BarPart { surface, highlight }

/// Where everything in the bar is, for how far it has shrunk and where the
/// highlight has got to. A layout rather than a build, so that neither
/// animation rebuilds the tabs.
class _BarLayout extends MultiChildLayoutDelegate {
  _BarLayout({required this.shrink, required this.position})
      : super(relayout: Listenable.merge([shrink, position]));

  final Animation<double> shrink;
  final Animation<double> position;

  /// Between the edge of the pill and the highlight.
  static const _inset = 5.0;

  @override
  void performLayout(Size size) {
    final t = shrink.value;
    final full = size.width - BottomNav.sideMargin * 2;
    final width = lerpDouble(full, math.min(full, BottomNav.smallWidth), t)!;
    final height = lerpDouble(BottomNav.fullHeight, BottomNav.smallHeight, t)!;
    final left = (size.width - width) / 2;
    final top = size.height - BottomNav.bottomMargin - height;
    final slot = (width - _inset * 2) / WBTab.values.length;

    void place(Object id, Rect rect) {
      layoutChild(id, BoxConstraints.tight(rect.size));
      positionChild(id, rect.topLeft);
    }

    place(_BarPart.surface, Rect.fromLTWH(left, top, width, height));
    place(
      _BarPart.highlight,
      Rect.fromLTWH(left + _inset + position.value * slot, top + _inset, slot, height - _inset * 2),
    );
    for (final tab in WBTab.values) {
      place(tab, Rect.fromLTWH(left + _inset + tab.index * slot, top - BottomNav.reach, slot, height + BottomNav.reach * 2));
    }
  }

  @override
  bool shouldRelayout(_BarLayout oldDelegate) =>
      shrink != oldDelegate.shrink || position != oldDelegate.position;
}

/// What the bar is made of: the one place to change for another material.
class _BarSurface extends StatelessWidget {
  /// Just short of opaque: the page is felt under the bar without its colours
  /// or words getting in the way of the labels. Any less, with nothing to blur
  /// it, and large type can be read through the bar.
  static Color get color => WBColors.bgPanel.withValues(alpha: .98);

  @override
  Widget build(BuildContext context) {
    // Told apart from the page by a line and a shadow, like nothing else in the
    // app: everything else lies on the page.
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: WBColors.border, width: 1.5),
        boxShadow: floatingShadow,
      ),
    );
  }
}

/// Under whatever floats over a page.
List<BoxShadow> get floatingShadow => [
      BoxShadow(
        color: Colors.black.withValues(alpha: WBTheme.isLight ? .14 : .4),
        blurRadius: 16,
        offset: const Offset(0, 4),
      ),
    ];

class _Highlight extends StatelessWidget {
  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(99),
          color: WBTone.blue.tint,
          border: Border.all(color: WBTone.blue.edge, width: 2),
        ),
      );
}

class _NavItem extends StatefulWidget {
  const _NavItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.index,
    required this.position,
    required this.shrink,
    required this.onTap,
    this.badge,
  });

  final WBNavIcon icon;
  final String label;
  final bool selected;
  final int index;
  final Animation<double> position;
  final Animation<double> shrink;
  final VoidCallback onTap;
  final int? badge;

  @override
  State<_NavItem> createState() => _NavItemState();
}

class _NavItemState extends State<_NavItem> {
  static const _iconSize = 25.0;
  static const _labelHeight = 16.0;
  static const _gap = 1.0;

  late Animation<double> _labelOpacity = _fade();

  /// Gone before the bar is at its smallest, so that no word is squeezed
  /// between the icon and the edge.
  Animation<double> _fade() =>
      widget.shrink.drive(Tween(begin: 1.0, end: 0.0).chain(CurveTween(curve: const Interval(0, .6))));

  @override
  void didUpdateWidget(_NavItem oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.shrink != oldWidget.shrink) _labelOpacity = _fade();
  }

  @override
  Widget build(BuildContext context) {
    final badge = widget.badge;
    return Semantics(
      selected: widget.selected,
      child: Pressable(
        onTap: widget.onTap,
        pressScale: .95,
        // Said here rather than read off the label, which is not always there.
        semanticLabel: badge == null ? widget.label : '${widget.label}, $badge ta taklif',
        child: Center(
          child: AnimatedBuilder(
            animation: widget.shrink,
            // The icon takes the middle of the bar as the label leaves it.
            builder: (context, child) => Transform.translate(
              offset: Offset(0, (_labelHeight + _gap) / 2 * widget.shrink.value),
              child: child,
            ),
            child: AnimatedBuilder(
              animation: widget.position,
              builder: (context, _) => _content(
                // 1 when the highlight is fully on this tab, 0 when it has moved
                // a whole slot away — the colours travel with the tile instead
                // of snapping at the end.
                (1 - (widget.position.value - widget.index).abs()).clamp(0.0, 1.0),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _content(double selection) {
    final tone = WBTone.blue;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Stack(
          clipBehavior: Clip.none,
          children: [
            NavIcon(
              icon: widget.icon,
              size: _iconSize,
              color: Color.lerp(WBColors.textA(.62), tone.text, selection)!,
              fill: tone.fill.withValues(alpha: .45 * selection),
            ),
            if (widget.badge != null)
              Positioned(
                top: -5,
                left: 15,
                child: Container(
                  constraints: const BoxConstraints(minWidth: 19),
                  height: 19,
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  decoration: BoxDecoration(
                    color: WBTone.red.fill,
                    borderRadius: BorderRadius.circular(99),
                    // The bar's own colour, so the badge is cut out of the icon
                    // it sits on.
                    border: Border.all(
                      color: Color.lerp(_BarSurface.color, tone.tint, selection)!,
                      width: 2,
                    ),
                  ),
                  alignment: Alignment.center,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      '${widget.badge}',
                      style: WBText.grotesk(
                        size: 10.5,
                        weight: FontWeight.w700,
                        color: WBTone.red.ink,
                        height: 1,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: _gap),
        // Shrinks on a phone set to large type: the tab is as high as it is,
        // and a word cut short is harder to read than a small one.
        SizedBox(
          height: _labelHeight,
          child: FadeTransition(
            opacity: _labelOpacity,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                widget.label,
                maxLines: 1,
                style: WBText.grotesk(
                  size: 11.5,
                  weight: FontWeight.w700,
                  color: Color.lerp(WBColors.textA(.5), WBColors.text, selection)!,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
