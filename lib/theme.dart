import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The appearance the player picked in their profile.
enum WBThemeMode { system, light, dark }

/// Which palette [WBColors] resolves against, and the player's standing choice
/// behind it.
///
/// The colours are read as plain statics from every screen, so the brightness
/// they resolve against has to live somewhere global rather than in an
/// [InheritedWidget]. The trade-off is that nothing rebuilds by itself when it
/// flips: whoever draws the app has to listen to this notifier, and a widget
/// built `const` will keep the palette it was first built with until something
/// else rebuilds it. Hence the missing `const` on anything that reads a colour.
class WBTheme extends ChangeNotifier {
  WBTheme._();

  static final WBTheme instance = WBTheme._();

  static const _prefsKey = 'wb_theme_mode';

  WBThemeMode _mode = WBThemeMode.system;
  Brightness _platform = Brightness.dark;

  /// What the player chose. [WBThemeMode.system] follows [_platform].
  static WBThemeMode get mode => instance._mode;

  /// The palette actually being drawn.
  static Brightness get brightness => switch (instance._mode) {
        WBThemeMode.light => Brightness.light,
        WBThemeMode.dark => Brightness.dark,
        WBThemeMode.system => instance._platform,
      };

  static bool get isLight => brightness == Brightness.light;

  /// Reads back the stored choice. Awaited before the first frame so the app
  /// never opens in the wrong palette and flips a moment later.
  static Future<void> restore() async {
    final prefs = await SharedPreferences.getInstance();
    final stored = prefs.getString(_prefsKey);
    final restored = WBThemeMode.values.where((m) => m.name == stored).firstOrNull;
    if (restored != null) instance._mode = restored;
  }

  /// The profile screen's appearance picker.
  static Future<void> select(WBThemeMode next) async {
    if (instance._mode != next) {
      instance._mode = next;
      instance.notifyListeners();
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefsKey, next.name);
  }

  /// The phone's own light/dark setting, which [WBThemeMode.system] follows.
  static void followPlatform(Brightness platform) {
    if (instance._platform == platform) return;
    instance._platform = platform;
    if (instance._mode == WBThemeMode.system) instance.notifyListeners();
  }
}

/// One hue, in every role the interface draws it in.
///
/// A colour bright enough to look like a toy is far too light to be read as
/// text on white, and a green deep enough to be read makes a muddy button. So a
/// hue here is never one value but a set of them, and the member a widget
/// reaches for says what it is for. `test/theme_contrast_test.dart` holds every
/// pair that ends up on screen together to a readable contrast.
///
/// The getters are deliberately not `const`: [text], [tint] and [edge] resolve
/// against [WBTheme], and a widget built `const` around a tone would keep the
/// palette it was first built with.
class WBTone {
  const WBTone._({
    required this.fill,
    required this.lip,
    required this.ink,
    required Color textDark,
    required Color textLight,
    required Color tintDark,
    required Color tintLight,
    required Color edgeDark,
    required Color edgeLight,
  })  : _textDark = textDark,
        _textLight = textLight,
        _tintDark = tintDark,
        _tintLight = tintLight,
        _edgeDark = edgeDark,
        _edgeLight = edgeLight;

  /// A solid surface — a button, an icon tile, an avatar. The same in both
  /// palettes, like [lip] and [ink]: what is painted on it does not change.
  final Color fill;

  /// The darker edge under [fill], which a pressed button sinks onto.
  final Color lip;

  /// Words and icons drawn on [fill].
  final Color ink;

  final Color _textDark, _textLight, _tintDark, _tintLight, _edgeDark, _edgeLight;

  /// The hue as a word, an icon or a line on the app's own surfaces and on
  /// [tint].
  Color get text => WBTheme.isLight ? _textLight : _textDark;

  /// The hue as a label on white in either palette: a white button standing on
  /// a card painted in [fill], and that button's lip.
  Color get onWhite => _textLight;

  /// An opaque wash of the hue: a selected row, a highlighted card, a badge.
  Color get tint => WBTheme.isLight ? _tintLight : _tintDark;

  /// The border drawn around [tint].
  Color get edge => WBTheme.isLight ? _edgeLight : _edgeDark;

  /// The main call to action, and anything that went well.
  static WBTone get green => _green;

  /// The player themselves: their turn, their row, the tab they are on.
  static WBTone get blue => _blue;

  /// The bot.
  static WBTone get purple => _purple;

  /// The streak.
  static WBTone get orange => _orange;

  /// Trophies, rewards and tournaments.
  static WBTone get yellow => _yellow;

  /// Danger and refusals. The one fill dark enough to carry white.
  static WBTone get red => _red;

  /// The opponent.
  static WBTone get rose => _rose;

  /// Practice.
  static WBTone get teal => _teal;

  /// The second voice of the practice and 2v2 screens.
  static WBTone get indigo => _indigo;

  /// Second and third place, next to [yellow]'s first.
  static WBTone get silver => _silver;
  static WBTone get bronze => _bronze;

  static const _green = WBTone._(
    fill: Color(0xFF58CC02),
    lip: Color(0xFF46A302),
    ink: Color(0xFF0E2F00),
    textDark: Color(0xFF79D92B),
    textLight: Color(0xFF317A00),
    tintDark: Color(0xFF1C3418),
    tintLight: Color(0xFFE1F9CC),
    edgeDark: Color(0xFF46761A),
    edgeLight: Color(0xFFA5E06B),
  );
  static const _blue = WBTone._(
    fill: Color(0xFF1CB0F6),
    lip: Color(0xFF1287C4),
    ink: Color(0xFF00263A),
    textDark: Color(0xFF4CC2FA),
    textLight: Color(0xFF056FB2),
    tintDark: Color(0xFF17323F),
    tintLight: Color(0xFFDDF4FF),
    edgeDark: Color(0xFF2A7299),
    edgeLight: Color(0xFF84D8FF),
  );
  static const _purple = WBTone._(
    fill: Color(0xFFCE82FF),
    lip: Color(0xFFA45BD6),
    ink: Color(0xFF2D0A4A),
    textDark: Color(0xFFDBA8FF),
    textLight: Color(0xFF9438D0),
    tintDark: Color(0xFF2F2943),
    tintLight: Color(0xFFF4E6FF),
    edgeDark: Color(0xFF77509A),
    edgeLight: Color(0xFFDFB4FF),
  );
  static const _orange = WBTone._(
    fill: Color(0xFFFF9600),
    lip: Color(0xFFD47A00),
    ink: Color(0xFF3A1C00),
    textDark: Color(0xFFFFAE3D),
    textLight: Color(0xFFA85400),
    tintDark: Color(0xFF392C1C),
    tintLight: Color(0xFFFFEFD6),
    edgeDark: Color(0xFF93601B),
    edgeLight: Color(0xFFFFC77A),
  );
  static const _yellow = WBTone._(
    fill: Color(0xFFFFC800),
    lip: Color(0xFFDBA500),
    ink: Color(0xFF3A2B00),
    textDark: Color(0xFFFFD640),
    textLight: Color(0xFF8F6700),
    tintDark: Color(0xFF363119),
    tintLight: Color(0xFFFFF6CF),
    edgeDark: Color(0xFF8F7618),
    edgeLight: Color(0xFFFFDF70),
  );
  static const _red = WBTone._(
    fill: Color(0xFFDE2F33),
    lip: Color(0xFFAE1F24),
    ink: Color(0xFFFFFFFF),
    textDark: Color(0xFFFF8080),
    textLight: Color(0xFFCA1B21),
    tintDark: Color(0xFF3A2329),
    tintLight: Color(0xFFFFE3E3),
    edgeDark: Color(0xFF8F4146),
    edgeLight: Color(0xFFFFB0B0),
  );
  static const _rose = WBTone._(
    fill: Color(0xFFFF7BAC),
    lip: Color(0xFFD95788),
    ink: Color(0xFF47001F),
    textDark: Color(0xFFFF9DC1),
    textLight: Color(0xFFC6205D),
    tintDark: Color(0xFF3A2733),
    tintLight: Color(0xFFFFE5EF),
    edgeDark: Color(0xFF93536F),
    edgeLight: Color(0xFFFFB3CF),
  );
  static const _teal = WBTone._(
    fill: Color(0xFF1FD1B2),
    lip: Color(0xFF17A58D),
    ink: Color(0xFF00332A),
    textDark: Color(0xFF4FE0C6),
    textLight: Color(0xFF057A63),
    tintDark: Color(0xFF163733),
    tintLight: Color(0xFFD6F9F2),
    edgeDark: Color(0xFF23806F),
    edgeLight: Color(0xFF7FE6D3),
  );
  static const _indigo = WBTone._(
    fill: Color(0xFF8794FF),
    lip: Color(0xFF6470D9),
    ink: Color(0xFF10144A),
    textDark: Color(0xFFAEB7FF),
    textLight: Color(0xFF4E5BD5),
    tintDark: Color(0xFF272E49),
    tintLight: Color(0xFFE9EBFF),
    edgeDark: Color(0xFF565FA3),
    edgeLight: Color(0xFFBDC4FF),
  );
  static const _silver = WBTone._(
    fill: Color(0xFFC3D0D9),
    lip: Color(0xFF9AAAB5),
    ink: Color(0xFF1F2D35),
    textDark: Color(0xFFC3D0D9),
    textLight: Color(0xFF52636E),
    tintDark: Color(0xFF26343C),
    tintLight: Color(0xFFEEF3F6),
    edgeDark: Color(0xFF5A6B75),
    edgeLight: Color(0xFFC9D4DB),
  );
  static const _bronze = WBTone._(
    fill: Color(0xFFE2A06B),
    lip: Color(0xFFB87A47),
    ink: Color(0xFF3A1D05),
    textDark: Color(0xFFE9B183),
    textLight: Color(0xFF8A4E1D),
    tintDark: Color(0xFF352B25),
    tintLight: Color(0xFFFBEADC),
    edgeDark: Color(0xFF8A6242),
    edgeLight: Color(0xFFEBC2A0),
  );
}

/// The palette's neutrals, and the plain names for the hues in [WBTone].
///
/// A name on its own ([green], [red], [accent]) is the hue as a label: safe for
/// text, icons and lines on the background, never as the fill behind other
/// text. Solid surfaces come from the tone itself — [WBTone.fill] with
/// [WBTone.ink] on top.
class WBColors {
  WBColors._();

  static Color _pick(Color dark, Color light) => WBTheme.isLight ? light : dark;

  static Color get bg => _pick(const Color(0xFF131F24), const Color(0xFFFFFFFF));

  /// Dialogs, and the sheets that slide up over a screen.
  static Color get bgPanel => _pick(const Color(0xFF1A2A31), const Color(0xFFFFFFFF));

  /// Cards.
  static Color get bgSurface => _pick(const Color(0xFF1A2A31), const Color(0xFFFFFFFF));

  /// Whatever sits inside a card, or has to be told from the background
  /// without a border of its own: input fields, tracks, disabled buttons.
  static Color get bgElevated => _pick(const Color(0xFF22343C), const Color(0xFFF5F7F8));
  static Color get bgPressed => _pick(const Color(0xFF2A3E47), const Color(0xFFEAEEF0));

  /// A step below the background, for the tracks and wells things are sunk in.
  static Color get bgDeep => _pick(const Color(0xFF0D171B), const Color(0xFFEEF1F3));

  /// The 2px line around cards, fields and quiet buttons, and the lip under
  /// them.
  static Color get border => _pick(const Color(0xFF37464F), const Color(0xFFE1E6E9));
  static Color get borderStrong => _pick(const Color(0xFF4F626D), const Color(0xFFC6CFD5));

  static Color get text => _pick(const Color(0xFFF1F7FB), const Color(0xFF3A3F44));

  /// The face of the main call to action — the one fill with a name here.
  static Color get cta => WBTone.green.fill;

  /// Self, own turn, active tab.
  static Color get accent => WBTone.blue.text;
  static Color accentA(double a) => accent.withValues(alpha: a);

  static Color get amber => WBTone.yellow.text;
  static Color get amberInk => WBTone.yellow.ink;
  static Color get green => WBTone.green.text;
  static Color get greenInk => WBTone.green.ink;
  static Color get red => WBTone.red.text;

  /// The admin panel's name for [red] in a sentence, where the two once
  /// differed.
  static Color get redSoft => red;
  static Color get flameText => WBTone.orange.text;
  static Color get purpleText => WBTone.purple.text;
  static Color get indigo => WBTone.indigo.text;
  static Color get grey => _pick(const Color(0xFF8A9BA6), const Color(0xFF66757F));

  /// What darkens the screen behind a sheet. It has to darken in both palettes
  /// — a light wash over a light screen would leave the sheet floating on
  /// nothing.
  static Color get scrim => _pick(const Color.fromRGBO(8, 14, 17, .82), const Color.fromRGBO(20, 32, 38, .5));

  /// Muted text. Mid-grey sits far closer to white than to black in luminance,
  /// so the same alpha that gives 4:1 against the dark background gives barely
  /// 3:1 against the light one — the light palette leans on a little more ink
  /// to hold the same contrast.
  static Color textA(double a) => text.withValues(alpha: WBTheme.isLight ? math.min(1.0, a * 1.2) : a);

  /// A wash of the foreground over whatever is behind it. White on the dark
  /// palette, ink on the light one.
  static Color whiteA(double a) => _pick(Colors.white, const Color(0xFF14262E)).withValues(alpha: a);

  static Color amberA(double a) => amber.withValues(alpha: a);

  static Color get cardFill => bgSurface;
  static Color get cardBorder => border;
}

class WBText {
  WBText._();

  /// Neither bundled face covers the IPA marks in the practice screen's
  /// transcription (ˈ, ɑ, ː), so the platform font takes those glyphs instead
  /// of drawing tofu.
  static const _fallback = ['Roboto', 'sans-serif'];

  /// Low-alpha neutral text is used for secondary labels throughout the app.
  /// Lift it to a readable floor in both palettes while leaving the intentional
  /// hues (accent, success, warning) untouched.
  static Color _readableColor(Color color) {
    final foreground = WBColors.text;
    final colorChannels = color.toARGB32() & 0x00FFFFFF;
    final foregroundChannels = foreground.toARGB32() & 0x00FFFFFF;
    final isNeutralForeground = colorChannels == foregroundChannels;
    if (!isNeutralForeground) return color;
    final minimumOpacity = WBTheme.isLight ? .76 : .62;
    return color.a < minimumOpacity ? color.withValues(alpha: minimumOpacity) : color;
  }

  /// `letterSpacing` is given in **em**, exactly as CSS writes it
  /// (`letter-spacing:.2em`), and is converted to logical pixels here. Passing
  /// the CSS number straight into [TextStyle.letterSpacing] — which is in
  /// pixels — would silently drop nearly all of the tracking (.2em on an 11px
  /// label is 2.2px, not 0.2px).
  static TextStyle grotesk({
    required double size,
    FontWeight weight = FontWeight.w400,
    Color? color,
    double? height,
    double? letterSpacing,
  }) =>
      TextStyle(
        fontFamily: 'SpaceGrotesk',
        fontFamilyFallback: _fallback,
        // Space Grotesk is bundled as a variable font: the weight axis has to
        // be driven explicitly, otherwise every weight renders as Regular.
        fontVariations: [FontVariation('wght', weight.value.toDouble())],
        fontSize: size,
        fontWeight: weight,
        color: _readableColor(color ?? WBColors.text),
        height: height,
        letterSpacing: letterSpacing == null ? null : letterSpacing * size,
      );

  /// For numbers that have to line up or hold still while they change: clocks,
  /// ratings, ranks. Words are friendlier in [grotesk].
  static TextStyle mono({
    required double size,
    FontWeight weight = FontWeight.w400,
    Color? color,
    double? height,
    double? letterSpacing,
  }) =>
      TextStyle(
        fontFamily: 'JetBrainsMono',
        fontFamilyFallback: _fallback,
        fontSize: size,
        fontWeight: weight,
        color: _readableColor(color ?? WBColors.text),
        height: height,
        letterSpacing: letterSpacing == null ? null : letterSpacing * size,
        fontFeatures: const [FontFeature.tabularFigures()],
      );

  /// The heading a tab opens with.
  static TextStyle title({double size = 28, Color? color}) => grotesk(
        size: size,
        weight: FontWeight.w700,
        color: color,
        height: 1.15,
        letterSpacing: -.02,
      );

  /// The small capitals that name a section or a field.
  static TextStyle caps({double size = 12, Color? color}) => grotesk(
        size: size,
        weight: FontWeight.w700,
        color: color ?? WBColors.textA(.62),
        letterSpacing: .06,
      );
}
