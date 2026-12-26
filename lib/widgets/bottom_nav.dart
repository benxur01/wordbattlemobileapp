import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme.dart';
import 'nav_icons.dart';
import 'primary_button.dart';

enum WBTab { home, friends, board, profile }

/// The tab bar along the bottom of the lobby, friends, board and profile
/// screens.
///
/// Swapping the highlighted tab instantly reads as a glitch on a phone, so the
/// blue tile slides from the previous tab to the new one and the icon and label
/// colours cross-fade with it. Each screen builds its own `BottomNav`, so the
/// animation cannot rely on state surviving the swap — [previous] tells the
/// freshly-mounted bar where the highlight is coming from.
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
    this.horizontalMargin = 14,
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

  /// How far the tabs stay from the sides of the bar. The bar itself always
  /// runs from edge to edge of whatever it is laid out in, so a screen that
  /// nests it inside padding of its own can ask for less.
  final double horizontalMargin;

  /// The bar from its top line to the bottom of the screen: how much a list
  /// that scrolls under it has to leave free at its end.
  static const height = 78.0;

  @override
  State<BottomNav> createState() => _BottomNavState();
}

class _BottomNavState extends State<BottomNav> with SingleTickerProviderStateMixin {
  static const _itemHeight = 58.0;
  static const _gap = 6.0;

  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 300),
    value: 1,
  );

  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Here rather than in initState, which is too early to ask whether the
    // phone wants animations at all.
    if (_started) return;
    _started = true;
    if (widget.previous != null && widget.previous != widget.active && !reducedMotion(context)) {
      _c.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tabs = [
      (WBTab.home, WBNavIcon.home, 'Bosh', widget.onHome, null),
      (WBTab.friends, WBNavIcon.friends, "Do'stlar", widget.onFriends,
          widget.friendRequestCount > 0 ? widget.friendRequestCount : null),
      (WBTab.board, WBNavIcon.board, 'Reyting', widget.onBoard, null),
      (WBTab.profile, WBNavIcon.profile, 'Profil', widget.onProfile, null),
    ];

    return DecoratedBox(
      decoration: BoxDecoration(
        color: WBColors.bg,
        border: Border(top: BorderSide(color: WBColors.border, width: 2)),
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(widget.horizontalMargin, 10, widget.horizontalMargin, 8),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final itemWidth = (constraints.maxWidth - _gap * 3) / 4;
            return AnimatedBuilder(
              animation: _c,
              builder: (context, _) {
                final t = Curves.easeOutCubic.transform(_c.value);
                final from = (widget.previous ?? widget.active).index.toDouble();
                // Fractional tab index the highlight currently sits on.
                final position = from + (widget.active.index - from) * t;

                return Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned(
                      left: position * (itemWidth + _gap),
                      width: itemWidth,
                      top: 0,
                      height: _itemHeight,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(16),
                          color: WBTone.blue.tint,
                          border: Border.all(color: WBTone.blue.edge, width: 2),
                        ),
                      ),
                    ),
                    Row(
                      children: [
                        for (var i = 0; i < tabs.length; i++) ...[
                          if (i > 0) const SizedBox(width: _gap),
                          _NavItem(
                            icon: tabs[i].$2,
                            label: tabs[i].$3,
                            // 1 when the highlight is fully on this tab, 0 when it
                            // has moved a whole slot away — the colours travel with
                            // the tile instead of snapping at the end.
                            selection: (1 - (position - i).abs()).clamp(0.0, 1.0),
                            width: itemWidth,
                            height: _itemHeight,
                            onTap: () {
                              HapticFeedback.lightImpact();
                              tabs[i].$4();
                            },
                            badge: tabs[i].$5,
                          ),
                        ],
                      ],
                    ),
                  ],
                );
              },
            );
          },
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.icon,
    required this.label,
    required this.selection,
    required this.width,
    required this.height,
    required this.onTap,
    this.badge,
  });

  final WBNavIcon icon;
  final String label;
  final double selection; // 0 → inactive, 1 → active
  final double width;
  final double height;
  final VoidCallback onTap;
  final int? badge;

  @override
  Widget build(BuildContext context) {
    final tone = WBTone.blue;
    return Semantics(
      selected: selection > .5,
      child: Pressable(
        onTap: onTap,
        pressScale: .95,
        borderRadius: BorderRadius.circular(16),
        child: SizedBox(
          width: width,
          height: height,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  NavIcon(
                    icon: icon,
                    size: 25,
                    color: Color.lerp(WBColors.textA(.5), tone.text, selection)!,
                    fill: tone.fill.withValues(alpha: .45 * selection),
                  ),
                  if (badge != null)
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
                          // The bar's own colour, so the badge is cut out of
                          // the icon it sits on.
                          border: Border.all(
                            color: Color.lerp(WBColors.bg, tone.tint, selection)!,
                            width: 2,
                          ),
                        ),
                        alignment: Alignment.center,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            '$badge',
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
              const SizedBox(height: 3),
              // Shrinks on a phone set to large type: the tab is as high as it
              // is, and a word cut short is harder to read than a small one.
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    label,
                    maxLines: 1,
                    style: WBText.grotesk(
                      size: 11.5,
                      weight: FontWeight.w700,
                      color: Color.lerp(WBColors.textA(.5), WBColors.text, selection)!,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
