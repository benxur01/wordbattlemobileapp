import 'package:flutter/material.dart';
import 'bottom_nav.dart';
import 'shimmer.dart';
import 'wb_card.dart';

/// How wide a badge's tile is for its height, on the profile and in the
/// placeholder that stands in for it.
const badgeAspectRatio = .82;

/// Shimmering skeleton grid placeholder for the profile badges section.
class BadgesGridSkeleton extends StatelessWidget {
  const BadgesGridSkeleton({
    super.key,
    this.itemCount = 4,
    this.crossAxisCount = 4,
  });

  /// Total number of placeholder badge tiles to draw.
  final int itemCount;

  /// Number of columns in the grid (defaults to 4 matching profile layout).
  final int crossAxisCount;

  @override
  Widget build(BuildContext context) {
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: itemCount,
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: crossAxisCount,
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        childAspectRatio: badgeAspectRatio,
      ),
      itemBuilder: (context, index) {
        return WBCard(
          radius: 16,
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              // Badge mark shape
              ShimmerBox(
                width: 44,
                height: 44,
                borderRadius: BorderRadius.circular(13),
              ),
              const SizedBox(height: 8),
              // Badge label placeholder
              ShimmerBox(
                width: 44,
                height: 10,
                borderRadius: BorderRadius.circular(4),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// A full-page shimmering skeleton placeholder for ProfileScreen while
/// profile data is in flight from the server.
class ProfileSkeletonLoader extends StatelessWidget {
  const ProfileSkeletonLoader({
    super.key,
    this.padding = const EdgeInsets.fromLTRB(18, 12, 18, BottomNav.height + 18),
  });

  /// Insets matching the real profile screen scroll view.
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    Widget box(double width, double height, [double radius = 5]) => ShimmerBox(
          width: width,
          height: height,
          borderRadius: BorderRadius.circular(radius),
        );

    return ShimmerScope(
      child: SingleChildScrollView(
        padding: padding,
        physics: const NeverScrollableScrollPhysics(),
        child: Column(children: [
          // 1. User card (avatar, name, meta, rating)
          WBCard(
            radius: 24,
            child: Column(
              children: [
                Row(
                  children: [
                    box(68, 68, 20),
                    const SizedBox(width: 15),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [box(140, 24), const SizedBox(height: 9), box(110, 14)],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                box(double.infinity, 56, 18),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // 2. Rating chart card
          WBCard(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 13),
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [box(120, 18), box(64, 22, 11)],
                ),
                const SizedBox(height: 16),
                // Bars where the line will be
                SizedBox(
                  height: 104,
                  width: double.infinity,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      for (final h in [40.0, 60.0, 50.0, 74.0, 64.0, 90.0, 80.0, 100.0])
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: ShimmerBox(height: h, borderRadius: BorderRadius.circular(7)),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 11),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [box(46, 13), box(46, 13)],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // 3. 2x2 stat cards
          for (var row = 0; row < 2; row++) ...[
            if (row > 0) const SizedBox(height: 10),
            Row(
              children: [
                for (var column = 0; column < 2; column++) ...[
                  if (column > 0) const SizedBox(width: 10),
                  Expanded(
                    child: WBCard(
                      padding: const EdgeInsets.fromLTRB(12, 13, 10, 13),
                      child: Row(
                        children: [
                          box(40, 40, 12),
                          const SizedBox(width: 11),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [box(52, 22), const SizedBox(height: 6), box(72, 12, 4)],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ],
          const SizedBox(height: 12),

          // 4. History row
          WBCard(
            padding: const EdgeInsets.fromLTRB(13, 12, 14, 12),
            child: Row(
              children: [
                box(44, 44, 13),
                const SizedBox(width: 13),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [box(120, 16), const SizedBox(height: 7), box(180, 12, 4)],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 26),

          // 5. Badges section header & grid
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [box(104, 20), box(56, 24, 12)],
          ),
          const SizedBox(height: 12),
          BadgesGridSkeleton(itemCount: 4),
        ]),
      ),
    );
  }
}
