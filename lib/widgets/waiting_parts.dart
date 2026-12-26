import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../theme.dart';
import 'primary_button.dart';
import 'progress_ring.dart';
import 'radar_rings.dart';
import 'wb_tiles.dart';
import 'whole_words.dart';

// What the screens that wait for somebody else are made of — the matchmaking
// queues, the invitations sent — and the card an invitation arrives on.

/// A screen with nothing to do but wait: a picture of who is being waited for,
/// a line on what happens next, the clock, and the ways out.
class WaitingLayout extends StatelessWidget {
  const WaitingLayout({
    super.key,
    required this.tone,
    required this.picture,
    required this.title,
    required this.body,
    required this.clock,
    this.clockLabel,
    required this.actions,
  });

  final WBTone tone;
  final Widget picture;
  final String title;
  final String body;
  final ValueListenable<Duration> clock;

  /// Said after [clock] when it counts up rather than down.
  final String? clockLabel;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 22),
      child: Column(
        children: [
          Expanded(
            // In the middle while it fits. On a short phone, or one set to large
            // type, it scrolls, and the ways out stay where they are.
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 22),
                child: SizedBox(
                  width: double.infinity,
                  child: Column(
                    children: [
                      picture,
                      WholeWords(child: Text(title, textAlign: TextAlign.center, style: WBText.title(size: 28))),
                      const SizedBox(height: 9),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 310),
                        child: Text(
                          body,
                          textAlign: TextAlign.center,
                          style: WBText.grotesk(size: 16, height: 1.4, color: WBColors.textA(.76)),
                        ),
                      ),
                      const SizedBox(height: 24),
                      _clock(),
                    ],
                  ),
                ),
              ),
            ),
          ),
          for (final (i, action) in actions.indexed) ...[
            if (i > 0) const SizedBox(height: 6),
            Padding(padding: const EdgeInsets.symmetric(horizontal: 22), child: action),
          ],
        ],
      ),
    );
  }

  Widget _clock() {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 8, 17, 8),
      decoration: BoxDecoration(
        color: tone.tint,
        border: Border.all(color: tone.edge, width: 2),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.timer_rounded, size: 26, color: tone.text),
          const SizedBox(width: 9),
          ValueListenableBuilder<Duration>(
            valueListenable: clock,
            builder: (context, time, _) => Text(
              '${time.inMinutes}:${(time.inSeconds % 60).toString().padLeft(2, '0')}',
              style: WBText.mono(size: 26, weight: FontWeight.w700, color: tone.text),
            ),
          ),
          if (clockLabel != null) ...[
            const SizedBox(width: 9),
            Text(clockLabel!, style: WBText.caps(size: 13, color: tone.text)),
          ],
        ],
      ),
    );
  }
}

/// The matchmaking picture: whoever is looking for a match in the middle, rings
/// going out from them and letters flying round.
class SearchRadar extends StatelessWidget {
  const SearchRadar({super.key, required this.tone, required this.child});

  final WBTone tone;
  final Widget child;

  static const _size = 230.0;

  @override
  Widget build(BuildContext context) {
    return Padding(
      // The rings outgrow their box before they fade.
      padding: const EdgeInsets.only(bottom: 58),
      child: SizedBox(
        width: _size,
        height: _size,
        child: Stack(
          alignment: Alignment.center,
          children: [
            RadarRings(size: _size, color: tone.fill),
            const Positioned.fill(child: _LetterOrbit()),
            child,
          ],
        ),
      ),
    );
  }
}

/// Four letter tiles on a circle, upright all the way round. They stand still
/// when the phone asks for less motion.
class _LetterOrbit extends StatefulWidget {
  const _LetterOrbit();

  @override
  State<_LetterOrbit> createState() => _LetterOrbitState();
}

class _LetterOrbitState extends State<_LetterOrbit> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(seconds: 12));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    reducedMotion(context) ? _c.stop() : _c.repeat();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tiles = [
      LetterTile(letter: 'W', tone: WBTone.green, size: 44),
      LetterTile(letter: 'O', tone: WBTone.yellow, size: 40),
      LetterTile(letter: 'R', tone: WBTone.rose, size: 42),
      LetterTile(letter: 'D', tone: WBTone.purple, size: 40),
    ];
    return ExcludeSemantics(
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) => Stack(
          children: [
            for (final (i, tile) in tiles.indexed)
              Align(
                alignment: Alignment(
                  math.cos((_c.value + i / tiles.length - .15) * 2 * math.pi),
                  math.sin((_c.value + i / tiles.length - .15) * 2 * math.pi),
                ),
                child: Transform.rotate(angle: i.isEven ? .12 : -.14, child: tile),
              ),
          ],
        ),
      ),
    );
  }
}

/// The two sides of an invitation that has been sent, with [between] them. The
/// one who has not answered yet has a line pulsing around them.
class InvitePair extends StatelessWidget {
  const InvitePair({
    super.key,
    required this.me,
    required this.them,
    required this.theirTone,
    required this.between,
  });

  /// Both by their initials.
  final String me;
  final String them;
  final WBTone theirTone;
  final Widget between;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 32),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          WBAvatar(initial: me, tone: WBTone.blue, size: 92),
          const SizedBox(width: 15),
          between,
          const SizedBox(width: 20),
          _Pulsing(color: theirTone.fill, child: WBAvatar(initial: them, tone: theirTone, size: 92)),
        ],
      ),
    );
  }
}

class _Pulsing extends StatefulWidget {
  const _Pulsing({required this.color, required this.child});

  final Color color;
  final Widget child;

  @override
  State<_Pulsing> createState() => _PulsingState();
}

class _PulsingState extends State<_Pulsing> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    reducedMotion(context) ? _c.stop() : _c.repeat(reverse: true);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
          child: AnimatedBuilder(
            animation: _c,
            builder: (context, _) => Transform.scale(
              scale: 1.1 + .09 * Curves.easeInOut.transform(_c.value),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(32),
                  border: Border.all(color: widget.color, width: 3),
                ),
              ),
            ),
          ),
        ),
        widget.child,
      ],
    );
  }
}

/// An invitation that has come in. It takes the whole screen, the way a call
/// does: who it is from on the coloured part, what it is to and the two answers
/// below.
class InviteCard extends StatefulWidget {
  const InviteCard({
    super.key,
    required this.tone,
    required this.badge,
    required this.picture,
    required this.title,
    required this.details,
    required this.acceptLabel,
    required this.onAccept,
    required this.onDecline,
  });

  final WBTone tone;
  final String badge;
  final Widget picture;
  final String title;

  /// The lines under [title], centred.
  final List<Widget> details;
  final String acceptLabel;
  final VoidCallback onAccept;
  final VoidCallback onDecline;

  @override
  State<InviteCard> createState() => _InviteCardState();
}

class _InviteCardState extends State<InviteCard> with SingleTickerProviderStateMixin {
  late final AnimationController _rise = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 300),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (reducedMotion(context)) {
      _rise.value = 1;
    } else if (_rise.isDismissed) {
      _rise.forward();
    }
  }

  @override
  void dispose() {
    _rise.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _rise,
      child: AnimatedBuilder(
        animation: _rise,
        builder: (context, child) => Transform.translate(
          offset: Offset(0, 40 * (1 - Curves.easeOutCubic.transform(_rise.value))),
          child: child,
        ),
        child: Container(
          margin: const EdgeInsets.fromLTRB(12, 6, 12, 12),
          decoration: BoxDecoration(
            color: WBColors.bgPanel,
            border: Border.all(color: WBColors.border, width: 2),
            borderRadius: BorderRadius.circular(30),
          ),
          child: LayoutBuilder(
            builder: (context, constraints) => Column(
              children: [
                Expanded(child: _buildHead()),
                // Whoever is asking keeps the rest, however large the type.
                ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: constraints.maxHeight * .72),
                  child: _buildAnswers(),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHead() {
    final tone = widget.tone;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
      decoration: BoxDecoration(
        color: tone.fill,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(99)),
            child: Text(
              widget.badge,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: WBText.caps(size: 14, color: tone.onWhite),
            ),
          ),
          const SizedBox(height: 12),
          // What is left of the screen after the answers: on a short one the
          // picture is what gives way.
          Expanded(
            child: Center(child: FittedBox(fit: BoxFit.scaleDown, child: widget.picture)),
          ),
        ],
      ),
    );
  }

  Widget _buildAnswers() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 20, 18, 18),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: SingleChildScrollView(
              child: Column(
                children: [
                  WholeWords(
                    child: Text(
                      widget.title,
                      textAlign: TextAlign.center,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: WBText.title(size: 26),
                    ),
                  ),
                  ...widget.details,
                ],
              ),
            ),
          ),
          const SizedBox(height: 22),
          WBButton(
            label: widget.acceptLabel,
            onTap: widget.onAccept,
            tone: WBTone.green,
            height: 60,
            fontSize: 18,
          ),
          const SizedBox(height: 10),
          WBButton.quiet(label: 'Hozir emas', onTap: widget.onDecline, height: 54),
        ],
      ),
    );
  }
}

/// The time left to answer, running down around whoever is asking.
class InviteCountdown extends StatelessWidget {
  const InviteCountdown({
    super.key,
    required this.tone,
    required this.clock,
    required this.seconds,
    required this.initial,
    required this.theirTone,
  });

  /// The colour of the card this stands on.
  final WBTone tone;

  /// What is left of the [seconds] there were to answer in.
  final ValueListenable<Duration> clock;
  final int seconds;
  final String initial;
  final WBTone theirTone;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 184,
      height: 184,
      child: Stack(
        alignment: Alignment.center,
        children: [
          ValueListenableBuilder<Duration>(
            valueListenable: clock,
            builder: (context, left, _) => ProgressRing(
              progress: seconds == 0 ? 0 : left.inSeconds / seconds,
              color: Colors.white,
              trackColor: tone.lip,
              strokeWidth: 14,
            ),
          ),
          WBAvatar(initial: initial, tone: theirTone, size: 134, circle: true),
        ],
      ),
    );
  }
}
