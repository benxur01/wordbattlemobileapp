import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../audio/sound_effects.dart';
import '../theme.dart';
import 'primary_button.dart';
import 'wb_card.dart';
import 'wb_controls.dart';
import 'wb_tiles.dart';
import 'whole_words.dart';

/// Card for managing game audio effects (mute switch, master volume slider,
/// and quick preview button) using device-local [SoundEffects] state.
class SoundSettingsCard extends StatelessWidget {
  const SoundSettingsCard({super.key, this.soundEffects});

  /// Optional override for testing. Defaults to [SoundEffects.instance].
  final SoundEffects? soundEffects;

  @override
  Widget build(BuildContext context) {
    final sfx = soundEffects ?? SoundEffects.instance;

    return ListenableBuilder(
      listenable: sfx,
      builder: (context, _) {
        final isMuted = sfx.isMuted;
        final volume = sfx.volume;
        final volumePercent = (volume * 100).round();

        final tone = isMuted ? WBTone.silver : WBTone.blue;

        return WBCard(
          padding: const EdgeInsets.fromLTRB(13, 13, 14, 13),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  WBIconTile(
                    icon: isMuted || volume <= 0.01 ? Icons.volume_off_rounded : Icons.volume_up_rounded,
                    tone: tone,
                    size: 44,
                  ),
                  const SizedBox(width: 13),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Ovoz effektlari',
                          style: WBText.grotesk(size: 16.5, weight: FontWeight.w700),
                        ),
                        Text(
                          isMuted
                              ? "O'chirilgan · ovozsiz rejim"
                              : 'Yoqilgan · $volumePercent% balandlik',
                          style: WBText.grotesk(size: 13.5, color: WBColors.textA(.68)),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Semantics(
                    label: 'Ovoz effektlari kaliti',
                    toggled: !isMuted,
                    child: CupertinoSwitch(
                      key: const Key('sound_fx_switch'),
                      value: !isMuted,
                      activeTrackColor: WBTone.green.fill,
                      inactiveTrackColor: WBColors.borderStrong,
                      onChanged: (enabled) async {
                        // Not awaited: muting must not depend on the vibration finishing.
                        HapticFeedback.selectionClick();
                        await sfx.setMuted(!enabled);
                        if (enabled) {
                          await sfx.playPreview();
                        }
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 13),
              Container(height: 2, color: WBColors.border),
              const SizedBox(height: 11),
              Row(
                children: [
                  Text(
                    'Balandlik',
                    style: WBText.grotesk(
                      size: 14.5,
                      weight: FontWeight.w600,
                      color: WBColors.textA(isMuted ? .5 : .76),
                    ),
                  ),
                  Expanded(
                    child: SliderTheme(
                      data: wbSliderTheme(WBTone.blue),
                      child: Slider(
                        key: const Key('sound_fx_volume_slider'),
                        value: volume,
                        min: 0.0,
                        max: 1.0,
                        divisions: 10,
                        // The slider's own is wide enough to leave a short track
                        // between its two labels.
                        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
                        onChanged: isMuted ? null : (v) => sfx.setVolume(v),
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 40,
                    child: WholeWords(
                      child: Text(
                        '$volumePercent%',
                        textAlign: TextAlign.right,
                        style: WBText.mono(
                          size: 13.5,
                          weight: FontWeight.w700,
                          color: isMuted ? WBColors.textA(.5) : WBTone.blue.text,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 11),
                  WBButton.quiet(
                    key: const Key('sound_fx_preview_btn'),
                    semanticLabel: 'Ovozni sinab ko‘rish',
                    onTap: isMuted
                        ? null
                        : () {
                            HapticFeedback.lightImpact();
                            sfx.playPreview();
                          },
                    tone: WBTone.blue,
                    label: 'Sinash',
                    width: null,
                    height: 42,
                    radius: 13,
                    fontSize: 14,
                    padding: const EdgeInsets.symmetric(horizontal: 13),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}
