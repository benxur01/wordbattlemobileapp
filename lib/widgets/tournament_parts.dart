import 'package:flutter/material.dart';

import '../api/models.dart';
import '../theme.dart';
import 'primary_button.dart';
import 'spinner_ring.dart';
import 'wb_card.dart';
import 'wb_tiles.dart';

/// Calls a tournament off, for its organizer. That cannot be undone, so the
/// button asks once more in place rather than acting on the first tap. Inline
/// instead of a dialog: the whole UI is a scaled fixed-width canvas, and a
/// system dialog would land outside it at a different size.
class TournamentCancelSection extends StatefulWidget {
  const TournamentCancelSection({
    super.key,
    required this.label,
    required this.onCancel,
    this.busy = false,
  });

  /// The first button's words.
  final String label;
  final VoidCallback? onCancel;
  final bool busy;

  @override
  State<TournamentCancelSection> createState() => _TournamentCancelSectionState();
}

class _TournamentCancelSectionState extends State<TournamentCancelSection> {
  bool _confirming = false;

  @override
  Widget build(BuildContext context) {
    if (!_confirming) {
      return WBButton.quiet(
        label: widget.label,
        tone: WBTone.red,
        height: 52,
        onTap: widget.busy ? null : () => setState(() => _confirming = true),
      );
    }
    return WBCard(
      tone: WBTone.red,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            "Turnir butunlay bekor qilinadi va uni qayta boshlab bo'lmaydi. Barcha qatnashchilarga xabar beriladi.",
            style: WBText.grotesk(size: 14.5, height: 1.4),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: WBButton.quiet(
                  label: 'Bekor qilish',
                  height: 50,
                  fontSize: 15.5,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  onTap: widget.busy ? null : () => setState(() => _confirming = false),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: WBButton(
                  label: widget.busy ? 'Bekor qilinmoqda…' : 'Ha, bekor qilish',
                  tone: WBTone.red,
                  height: 50,
                  fontSize: 15.5,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  loading: widget.busy,
                  onTap: widget.onCancel,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// A line of small print under a tournament's name in the header. It gets
/// smaller rather than cut off: there are two buttons beside it.
class TournamentMeta extends StatelessWidget {
  const TournamentMeta(this.text, {super.key, this.color});

  final String text;

  /// Yellow, the tournaments' own, unless it is an aside.
  final Color? color;

  @override
  Widget build(BuildContext context) => FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          text,
          maxLines: 1,
          style: WBText.grotesk(
            size: 12.5,
            weight: FontWeight.w600,
            height: 1.3,
            color: color ?? WBTone.yellow.text,
          ),
        ),
      );
}

/// One tappable friend, wherever an organizer picks whom to invite. What the
/// tap does is said by [trailing].
class FriendPickRow extends StatelessWidget {
  const FriendPickRow({
    super.key,
    required this.friend,
    required this.onTap,
    required this.trailing,
    this.tone,
    this.disabled = false,
  });

  final FriendDto friend;
  final VoidCallback onTap;
  final Widget trailing;

  /// Set while they are picked.
  final WBTone? tone;
  final bool disabled;

  @override
  Widget build(BuildContext context) {
    final row = WBCard(
      onTap: disabled ? null : onTap,
      tone: tone,
      padding: const EdgeInsets.fromLTRB(12, 10, 13, 10),
      child: Row(
        children: [
          WBAvatar.of(friend.user, size: 44),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  friend.user.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: WBText.grotesk(size: 16.5, weight: FontWeight.w700),
                ),
                Text(
                  friend.status,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: WBText.grotesk(
                    size: 13,
                    weight: FontWeight.w600,
                    color: friend.online ? WBTone.green.text : WBColors.textA(.7),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          trailing,
        ],
      ),
    );
    if (!disabled) return row;
    return Semantics(button: true, enabled: false, child: Opacity(opacity: .5, child: row));
  }
}

/// Stands in for a tournament, or a list of them, that is still on its way.
class TournamentLoading extends StatelessWidget {
  const TournamentLoading({super.key});

  @override
  Widget build(BuildContext context) => Center(
        child: SpinnerRing(
          size: 34,
          trackColor: WBColors.border,
          activeColor: WBTone.yellow.fill,
          strokeWidth: 4,
        ),
      );
}

/// The bar the way forward stands on, under a list that scrolls.
class TournamentActionBar extends StatelessWidget {
  const TournamentActionBar({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
        decoration: BoxDecoration(
          color: WBColors.bg,
          border: Border(top: BorderSide(color: WBColors.border, width: 2)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, child) in children.indexed) ...[
              if (i > 0) const SizedBox(height: 10),
              child,
            ],
          ],
        ),
      );
}
