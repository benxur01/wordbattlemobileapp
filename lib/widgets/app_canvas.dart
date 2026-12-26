import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'device_frame.dart';

/// Whether the keyboard leaves the canvas less than a screen with a field needs
/// for all of its parts, the way it does on a phone 640dp high. The larger the
/// type, the sooner that is.
///
/// The secondary parts make way then, until the keyboard is gone: the ratings,
/// the word counts and the bot's reactions in a duel, the button under a list
/// of friends too few have been picked from.
bool shortCanvas(BuildContext context) =>
    MediaQuery.viewInsetsOf(context).bottom > 0 &&
    MediaQuery.sizeOf(context).height < 400 + 18 * MediaQuery.textScalerOf(context).scale(1);

/// The canvas every screen is drawn on: 412dp wide on any phone, scaled to the
/// width there is, and as tall as the status bar and the keyboard leave room
/// for. The Scaffold around it must not resize for the keyboard as well, which
/// would take it off twice.
///
/// Scaled by width only: fitting it by height letterboxes the UI on a real
/// phone. A window too wide for a phone shows the outline of one instead, at
/// the size it was drawn — see [DeviceFrameWrapper].
///
/// The layout tests put their screens in this same widget. They had a copy of
/// it once, and a mistake here that hid the word field behind the keyboard went
/// past every one of them.
class AppCanvas extends StatelessWidget {
  const AppCanvas({super.key, required this.child});

  /// Fills the canvas.
  final Widget child;

  static const _designWidth = 412.0;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final keyboard = media.viewInsets.bottom;

    return SafeArea(
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth > 580) {
            return Padding(
              padding: EdgeInsets.only(bottom: keyboard),
              child: DeviceFrameWrapper(
                screenWidth: 400,
                screenHeight: 844,
                isDesktop: true,
                child: MediaQuery(data: media.copyWith(size: const Size(400, 844)), child: child),
              ),
            );
          }

          final width = math.min(constraints.maxWidth, 500.0);
          final height = math.max(0.0, constraints.maxHeight - keyboard);
          final scale = width / _designWidth;
          return Align(
            alignment: Alignment.topCenter,
            child: SizedBox(
              width: width,
              height: height,
              child: FittedBox(
                fit: BoxFit.fitWidth,
                alignment: Alignment.topCenter,
                child: SizedBox(
                  width: _designWidth,
                  height: height / scale,
                  child: MediaQuery(
                    data: media.copyWith(
                      // The canvas is all the screen there is to what is on it.
                      size: Size(_designWidth, height / scale),
                      // Text is scaled with the canvas, so that comes off the
                      // size the player asked for.
                      textScaler: TextScaler.linear(media.textScaler.scale(1) / scale),
                    ),
                    child: child,
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
