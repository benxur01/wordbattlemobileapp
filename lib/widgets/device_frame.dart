import 'dart:math' as math;
import 'package:flutter/material.dart';

import '../theme.dart';

/// Stands the mobile screen in a phone when it is viewed on desktop web or a
/// wide screen, while staying 100% native edge-to-edge on actual mobile
/// devices. The phone is drawn like everything else in the app: flat, with a
/// thick lower edge.
class DeviceFrameWrapper extends StatelessWidget {
  const DeviceFrameWrapper({
    super.key,
    required this.child,
    required this.screenWidth,
    required this.screenHeight,
    required this.isDesktop,
  });

  /// The phone itself: the same in either palette, like the notch in it.
  static const _body = Color(0xFF3A4C56);
  static const _bodyEdge = Color(0xFF26343B);

  final Widget child;
  final double screenWidth;
  final double screenHeight;
  final bool isDesktop;

  @override
  Widget build(BuildContext context) {
    if (!isDesktop) {
      return child;
    }

    return Container(
      width: double.infinity,
      height: double.infinity,
      color: WBColors.bgDeep,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 16),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: _buildPhoneShell(context),
          ),
        ),
      ),
    );
  }

  Widget _buildPhoneShell(BuildContext context) {
    // Standard flagship aspect ratio (390 x 844)
    final frameW = screenWidth.clamp(380.0, 420.0);
    final frameH = math.max(screenHeight, 820.0);

    return Container(
      padding: const EdgeInsets.all(9.6), // Outer bezel thickness
      decoration: BoxDecoration(
        color: _body,
        borderRadius: BorderRadius.circular(50),
        boxShadow: const [BoxShadow(color: _bodyEdge, offset: Offset(0, 7))],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(42),
        child: Container(
          width: frameW,
          height: frameH,
          color: WBColors.bg,
          child: Stack(
            children: [
              // 1. Mobile Screen Content (offset for Dynamic Island notch)
              Positioned(
                top: 38,
                left: 0,
                right: 0,
                bottom: 10,
                child: child,
              ),

              // 2. Dynamic Island / Sensor Notch
              Positioned(
                top: 10,
                left: 0,
                right: 0,
                child: Center(
                  child: Container(
                    width: 96,
                    height: 24,
                    decoration: BoxDecoration(
                      color: Colors.black,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        // Camera Sensor Lens Reflection
                        Container(
                          width: 10.5,
                          height: 10.5,
                          margin: const EdgeInsets.only(right: 12),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: const Color(0xFF111728),
                            border: Border.all(
                              color: const Color(0xFF1E2840),
                              width: 1.2,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),

              // 3. Bottom Gesture Bar Indicator
              Positioned(
                bottom: 8,
                left: 0,
                right: 0,
                child: Center(
                  child: Container(
                    width: 112,
                    height: 4,
                    decoration: BoxDecoration(
                      color: WBTheme.isLight
                          ? Colors.black.withValues(alpha: 0.22)
                          : Colors.white.withValues(alpha: 0.24),
                      borderRadius: BorderRadius.circular(3),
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
