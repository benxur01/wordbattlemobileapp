import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/models.dart';
import '../audio/sound_effects.dart';
import '../theme.dart';
import '../utils/favorite_words_store.dart';
import '../utils/hint_filter.dart';
import '../utils/rare_letter_drill.dart';
import '../widgets/favorite_bookmark_button.dart';
import '../widgets/favorite_words_sheet.dart';
import '../widgets/hint_filter_bar.dart';
import '../widgets/practice_parts.dart';
import '../widgets/practice_test_input.dart';
import '../widgets/primary_button.dart';
import '../widgets/rare_letter_drill_panel.dart';
import '../widgets/wb_card.dart';
import '../widgets/wb_controls.dart';
import '../widgets/wb_header.dart';
import '../widgets/wb_tiles.dart';
import '../widgets/word_share_preview_sheet.dart';

enum _PracticeMode { daily, rareDrills }

/// The practice screen: switches seamlessly between the server's word of the
/// day and specialized rare-letter X & Q mastery drills.
class PracticeScreen extends StatefulWidget {
  const PracticeScreen({
    super.key,
    required this.word,
    required this.hints,
    required this.onHint,
    required this.onBack,
    this.onCheckWord,
    this.selectedHintLetter,
    this.selectedLengthFilter = HintLengthFilter.all,
    this.onHintFilterChanged,
    this.rareDrills = const [],
    this.selectedDrillLetter = 'x',
    this.onSelectDrillLetter,
    this.onRotateDrillPrompt,
    this.onCheckDrillWord,
    this.favoriteWords,
    this.onToggleFavorite,
    this.onRemoveFavorite,
  });

  /// Null while the request is in flight.
  final PracticeWordDto? word;
  final List<String> hints;
  final VoidCallback onHint;
  final VoidCallback onBack;

  /// Optional async dictionary check against the server.
  final Future<PracticeCheckDto> Function(String word)? onCheckWord;

  /// Active starting letter filter for hints (`a`..`z`), defaulting to the
  /// ending letter of [word] when null.
  final String? selectedHintLetter;

  /// Active word-length filter bucket for hints.
  final HintLengthFilter selectedLengthFilter;

  /// Called when the player switches either the hint starting letter or length
  /// filter chip so the parent can fetch fresh filtered hints.
  final void Function(String letter, HintLengthFilter length)? onHintFilterChanged;

  /// Rare-letter X & Q drills fetched from the server (falls back locally).
  final List<RareLetterDrillDto> rareDrills;

  /// Parent-driven selected rare letter (`'x'` or `'q'`).
  final String selectedDrillLetter;

  /// Called when the player switches between X and Q drill tiles.
  final ValueChanged<String>? onSelectDrillLetter;

  /// Rotates the active drill's prompt word sample.
  final VoidCallback? onRotateDrillPrompt;

  /// Optional server validation specifically for rare-letter drill inputs.
  final Future<PracticeCheckDto> Function(String letter, String word)? onCheckDrillWord;

  /// Optional parent-managed list of favorite bookmarked words.
  final List<FavoriteWordDto>? favoriteWords;

  /// Toggles bookmarking [entry] in the player's personal dictionary.
  final Future<void> Function(FavoriteWordDto entry)? onToggleFavorite;

  /// Removes [word] from the player's personal dictionary.
  final Future<void> Function(String word)? onRemoveFavorite;

  @override
  State<PracticeScreen> createState() => _PracticeScreenState();
}

class _PracticeScreenState extends State<PracticeScreen> {
  final GlobalKey<PracticeTestInputState> _inputKey = GlobalKey<PracticeTestInputState>();
  final List<String> _testedWords = [];
  String? _localHintLetter;
  HintLengthFilter _localLengthFilter = HintLengthFilter.all;
  _PracticeMode _mode = _PracticeMode.daily;
  String _localDrillLetter = 'x';
  int _localDrillOffset = 0;
  Map<String, RareLetterProgress> _drillProgress = RareLetterDrillHelper.emptyProgressMap();
  final Map<String, int> _drillBurstNonce = {'x': 0, 'q': 0};
  List<FavoriteWordDto> _localFavorites = const [];

  @override
  void initState() {
    super.initState();
    unawaited(_restoreDrillProgress());
    unawaited(_restoreLocalFavorites());
  }

  Future<void> _restoreLocalFavorites() async {
    if (widget.favoriteWords != null) return;
    final loaded = await FavoriteWordsStore.load();
    if (!mounted) return;
    setState(() => _localFavorites = loaded);
  }

  List<FavoriteWordDto> get _favorites => widget.favoriteWords ?? _localFavorites;

  bool _isFavoriteWord(String? word) => FavoriteWordsStore.containsWord(_favorites, word);

  Future<void> _toggleFavoriteEntry(FavoriteWordDto entry) async {
    if (widget.onToggleFavorite != null) {
      await widget.onToggleFavorite!(entry);
      return;
    }
    final currentlyFav = _isFavoriteWord(entry.word);
    final updated = currentlyFav
        ? FavoriteWordsStore.remove(_localFavorites, entry.word)
        : FavoriteWordsStore.upsert(_localFavorites, entry);
    setState(() => _localFavorites = updated);
    await FavoriteWordsStore.save(updated);
  }

  Future<void> _removeFavoriteWord(String word) async {
    if (widget.onRemoveFavorite != null) {
      await widget.onRemoveFavorite!(word);
      return;
    }
    final updated = FavoriteWordsStore.remove(_localFavorites, word);
    setState(() => _localFavorites = updated);
    await FavoriteWordsStore.save(updated);
  }

  void _openFavoritesSheet() {
    FavoriteWordsSheet.show(
      context,
      favorites: _favorites,
      onRemove: _removeFavoriteWord,
      onTryWord: (entry) => _inputKey.currentState?.fillWord(entry.word),
    );
  }

  Future<void> _restoreDrillProgress() async {
    final loaded = await RareLetterDrillHelper.loadProgress();
    if (!mounted) return;
    setState(() => _drillProgress = loaded);
  }

  @override
  void didUpdateWidget(covariant PracticeScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.word?.word != widget.word?.word) {
      _testedWords.clear();
      _localHintLetter = null;
      _localLengthFilter = HintLengthFilter.all;
      _inputKey.currentState?.resetInput();
    }
    if (oldWidget.selectedDrillLetter != widget.selectedDrillLetter) {
      _inputKey.currentState?.resetInput();
    }
  }

  String? get _needLetter {
    final raw = widget.word?.word;
    if (raw == null || raw.isEmpty) return null;
    return raw.substring(raw.length - 1).toLowerCase();
  }

  String get _activeDrillLetter =>
      RareLetterDrillHelper.normalizeLetter(
        widget.onSelectDrillLetter != null ? widget.selectedDrillLetter : _localDrillLetter,
      ) ??
      'x';

  List<RareLetterDrillDto> get _resolvedDrills {
    if (widget.rareDrills.isNotEmpty) return widget.rareDrills;
    final base = RareLetterDrillHelper.fallbackDrills();
    if (_localDrillOffset == 0) return base;
    const altX = [
      ('apex', '/ˈeɪpeks/', "cho'qqi — eng yuqori nuqta"),
      ('matrix', '/ˈmeɪtrɪks/', 'matritsa — qator va ustunlar jadvali'),
      ('vortex', '/ˈvɔːteks/', 'girdob — kuchli aylanma oqim'),
    ];
    const altQ = [
      ('quartz', '/kwɔːts/', 'kvars — shaffof va qattiq mineral tosh'),
      ('quest', '/kwest/', 'izlanish, maqsadli safar'),
      ('quorum', '/ˈkwɔːrəm/', 'kvorum — qaror qabul qilish uchun yetarli son'),
    ];
    return [
      for (final d in base)
        RareLetterDrillDto(
          letter: d.letter,
          badge: d.badge,
          title: d.title,
          subtitle: d.subtitle,
          tip: d.tip,
          promptWord: d.normalizedLetter == 'x'
              ? altX[_localDrillOffset % altX.length].$1
              : altQ[_localDrillOffset % altQ.length].$1,
          promptIpa: d.normalizedLetter == 'x'
              ? altX[_localDrillOffset % altX.length].$2
              : altQ[_localDrillOffset % altQ.length].$2,
          promptMeaning: d.normalizedLetter == 'x'
              ? altX[_localDrillOffset % altX.length].$3
              : altQ[_localDrillOffset % altQ.length].$3,
          targetCount: d.targetCount,
          hints: d.hints,
        ),
    ];
  }

  void _selectDrillLetter(String letter) {
    final clean = RareLetterDrillHelper.normalizeLetter(letter);
    if (clean == null) return;
    setState(() => _localDrillLetter = clean);
    widget.onSelectDrillLetter?.call(clean);
    _inputKey.currentState?.resetInput();
  }

  void _rotateDrillPrompt() {
    if (widget.onRotateDrillPrompt != null) {
      widget.onRotateDrillPrompt!();
      return;
    }
    setState(() => _localDrillOffset++);
  }

  void _onAcceptedWord(String word) {
    if (_mode == _PracticeMode.rareDrills) {
      final key = _activeDrillLetter;
      final current = _drillProgress[key] ?? RareLetterProgress(letter: key, solvedWords: const []);
      final res = current.record(word);
      if (res.added) {
        HapticFeedback.lightImpact();
        setState(() {
          _drillProgress = {..._drillProgress, key: res.next};
          _drillBurstNonce[key] = (_drillBurstNonce[key] ?? 0) + 1;
        });
        if (res.justMastered) {
          HapticFeedback.mediumImpact();
          SoundEffects.instance.playVictory();
        }
        unawaited(RareLetterDrillHelper.saveProgress(_drillProgress));
      }
      return;
    }
    setState(() {
      if (!_testedWords.contains(word)) {
        _testedWords.insert(0, word);
      }
    });
  }

  void _resetActiveDrillProgress() {
    final key = _activeDrillLetter;
    final current = _drillProgress[key];
    if (current == null || current.solvedWords.isEmpty) return;
    HapticFeedback.selectionClick();
    setState(() {
      _drillProgress = {..._drillProgress, key: current.cleared()};
    });
    unawaited(RareLetterDrillHelper.saveProgress(_drillProgress));
  }

  void _clearTestedWords() {
    setState(() => _testedWords.clear());
  }

  int get _totalTestedCharacters => _testedWords.fold(0, (sum, w) => sum + w.length);

  String? get _activeHintLetter =>
      HintFilterHelper.normalizeLetter(widget.selectedHintLetter) ??
      HintFilterHelper.normalizeLetter(_localHintLetter) ??
      _needLetter;

  HintLengthFilter get _activeLengthFilter =>
      widget.onHintFilterChanged != null ? widget.selectedLengthFilter : _localLengthFilter;

  void _updateHintFilter({String? letter, HintLengthFilter? length}) {
    final nextLetter = HintFilterHelper.normalizeLetter(letter ?? _activeHintLetter);
    final nextLength = length ?? _activeLengthFilter;
    if (widget.onHintFilterChanged != null && nextLetter != null) {
      widget.onHintFilterChanged!(nextLetter, nextLength);
      return;
    }
    setState(() {
      _localHintLetter = nextLetter;
      _localLengthFilter = nextLength;
    });
  }

  void _resetHintFilters() {
    final fallback = _needLetter ?? 'a';
    _updateHintFilter(letter: fallback, length: HintLengthFilter.all);
  }

  void _shareWordCard(PracticeWordDto word) {
    WordSharePreviewSheet.show(
      context,
      word: word,
      practicedCount: _testedWords.length,
    );
  }

  @override
  Widget build(BuildContext context) {
    final word = widget.word;
    final isDrillMode = _mode == _PracticeMode.rareDrills;
    final drills = _resolvedDrills;
    final activeDrillKey = _activeDrillLetter;
    final activeDrill = drills.firstWhere(
      (d) => d.normalizedLetter == activeDrillKey,
      orElse: () => drills.first,
    );
    final effectiveNeedLetter = isDrillMode ? activeDrill.normalizedLetter : _needLetter;
    final needUpper = effectiveNeedLetter?.toUpperCase() ?? '·';
    final shareWord = word ??
        (isDrillMode
            ? PracticeWordDto(
                word: activeDrill.promptWord,
                ipa: activeDrill.promptIpa,
                meaning: activeDrill.promptMeaning,
              )
            : null);
    final activeLetter = _activeHintLetter;
    final activeLength = _activeLengthFilter;
    final visibleHints = HintFilterHelper.apply(
      widget.hints,
      startingLetter: activeLetter,
      lengthFilter: activeLength,
    );

    // The drills keep the colour of their letter from the card down to the field.
    final tone = isDrillMode ? RareLetterDrillPanel.toneOf(activeDrill.normalizedLetter) : WBTone.teal;

    return Column(
      children: [
        WBScreenHeader(
          onBack: widget.onBack,
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
          center: _buildModeSwitcher(),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                isDrillMode
                    ? '${_drillProgress[activeDrill.normalizedLetter]?.solvedCount ?? 0}/${activeDrill.targetCount}'
                    : (word == null ? '…' : '${word.word.length}'),
                style: WBText.mono(size: 16, weight: FontWeight.w700, color: tone.text),
              ),
              const SizedBox(width: 10),
              WBSquareButton(
                icon: Icons.ios_share,
                iconSize: 20,
                onTap: shareWord == null ? null : () => _shareWordCard(shareWord),
                semanticLabel: 'Kun so\'zini ulashish',
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
            children: [
              if (isDrillMode)
                RareLetterDrillPanel(
                  drills: drills,
                  activeLetter: activeDrill.normalizedLetter,
                  progressMap: _drillProgress,
                  burstNonceMap: _drillBurstNonce,
                  onSelectLetter: _selectDrillLetter,
                  onRotatePrompt: _rotateDrillPrompt,
                  onResetProgress: _resetActiveDrillProgress,
                  onTapWordChip: (hint) => _inputKey.currentState?.fillWord(hint),
                  isWordFavorite: _isFavoriteWord,
                  onToggleFavorite: (drill) => unawaited(
                    _toggleFavoriteEntry(
                      FavoriteWordDto(
                        word: drill.promptWord,
                        ipa: drill.promptIpa,
                        meaning: drill.promptMeaning,
                      ),
                    ),
                  ),
                )
              else ...[
                PracticeWordCard(
                  tone: tone,
                  label: "YANGI SO'Z",
                  word: word?.word ?? '…',
                  ipa: word?.ipa ?? '',
                  meaning: word?.meaning ?? '',
                  goal: word == null ? null : 'OXIRGI HARF: $needUpper',
                  actions: [
                    if (word != null)
                      FavoriteBookmarkButton(
                        isFavorite: _isFavoriteWord(word.word),
                        wordLabel: word.word,
                        white: true,
                        onTap: () => unawaited(
                          _toggleFavoriteEntry(
                            FavoriteWordDto(
                              word: word.word,
                              ipa: word.ipa,
                              meaning: word.meaning,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                if (_testedWords.isNotEmpty) ..._buildTestedWords(),
                const SizedBox(height: 6),
                if (word != null) ...[
                  HintFilterBar(
                    selectedLetter: activeLetter,
                    defaultLetter: _needLetter,
                    selectedLength: activeLength,
                    onLetterSelected: (letter) => _updateHintFilter(letter: letter),
                    onLengthSelected: (length) => _updateHintFilter(length: length),
                  ),
                  const SizedBox(height: 16),
                ],
                _buildHints(visibleHints, letter: activeLetter, length: activeLength),
              ],
              const SizedBox(height: 14),
              _buildFavoritesDictionaryLink(),
            ],
          ),
        ),
        Container(
          padding: const EdgeInsets.fromLTRB(16, 9, 16, 14),
          decoration: BoxDecoration(
            color: WBColors.bg,
            border: Border(top: BorderSide(color: WBColors.border, width: 2)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  LetterTile(letter: needUpper, tone: tone, size: 34),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      "harfi bilan boshlanadigan so'zlar",
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: WBText.grotesk(
                        size: 14,
                        weight: FontWeight.w500,
                        height: 1.2,
                        color: WBColors.textA(.72),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  _buildHintButton(isDrillMode),
                ],
              ),
              const SizedBox(height: 8),
              PracticeTestInput(
                key: _inputKey,
                needLetter: effectiveNeedLetter,
                triedWords: isDrillMode
                    ? (_drillProgress[activeDrill.normalizedLetter]?.solvedWords.toSet() ?? const {})
                    : _testedWords.toSet(),
                enabled: isDrillMode || word != null,
                onCheckWord: isDrillMode
                    ? (widget.onCheckDrillWord != null
                        ? (candidate) => widget.onCheckDrillWord!(activeDrill.normalizedLetter, candidate)
                        : null)
                    : widget.onCheckWord,
                onAcceptedWord: _onAcceptedWord,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildHintButton(bool isDrillMode) {
    final tone = WBTone.yellow;
    final style = WBText.grotesk(size: 14.5, weight: FontWeight.w700, color: tone.text);
    return WBButton.quiet(
      onTap: isDrillMode ? _rotateDrillPrompt : widget.onHint,
      tone: tone,
      width: null,
      height: 42,
      radius: 14,
      padding: const EdgeInsets.symmetric(horizontal: 13),
      semanticLabel: isDrillMode ? "Keyingi namuna so'zni olish" : "Maslahat so'zlarni olish",
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(isDrillMode ? '↻' : '?', style: style.copyWith(fontSize: 17)),
            const SizedBox(width: 7),
            Text(isDrillMode ? 'Keyingi' : 'Maslahat', style: style),
          ],
        ),
      ),
    );
  }

  /// What the player has got right since the word came up.
  List<Widget> _buildTestedWords() {
    final tone = WBTone.green;
    return [
      const SizedBox(height: 9),
      Row(
        children: [
          Expanded(
            child: Row(
              children: [
                Flexible(
                  child: Text(
                    "SINALGAN SO'ZLAR",
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: WBText.caps(color: tone.text),
                  ),
                ),
                const SizedBox(width: 9),
                WBPill(label: '${_testedWords.length} · +$_totalTestedCharacters harf', tone: tone),
              ],
            ),
          ),
          WBTextLink(
            label: 'Tozalash',
            onTap: _clearTestedWords,
            semanticLabel: "Sinalgan so'zlarni tozalash",
          ),
        ],
      ),
      const SizedBox(height: 3),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final tested in _testedWords)
            TweenAnimationBuilder<double>(
              key: ValueKey('tested_$tested'),
              tween: Tween(begin: 0.0, end: 1.0),
              duration: const Duration(milliseconds: 240),
              curve: Curves.easeOutBack,
              builder: (context, value, child) => Opacity(
                opacity: value.clamp(0.0, 1.0),
                child: Transform.scale(scale: 0.86 + (0.14 * value), child: child),
              ),
              child: SolvedWordChip(word: tested, length: true),
            ),
        ],
      ),
    ];
  }

  /// The words on offer, or what to do to get some.
  Widget _buildHints(List<String> visible, {required String? letter, required HintLengthFilter length}) {
    final tone = WBTone.teal;
    final nothingFound = Text(
      "Ushbu filtr bo'yicha maslahat topilmadi",
      style: WBText.grotesk(size: 14.5, height: 1.3, color: WBColors.textA(.76)),
    );
    final resetFilters = WBTextLink(label: 'Filtrni tiklash', onTap: _resetHintFilters);
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 200),
      child: widget.hints.isEmpty
          ? WBCard(
              key: const ValueKey('hints_empty'),
              tone: WBTone.yellow,
              padding: const EdgeInsets.fromLTRB(13, 12, 15, 12),
              child: Row(
                children: [
                  WBIconTile(icon: Icons.lightbulb_rounded, tone: WBTone.yellow, size: 42),
                  const SizedBox(width: 13),
                  Expanded(
                    child: Text(
                      "Bu so'z bilan boshlanadigan so'zlarni ko'rish uchun «?» tugmasini bosing",
                      style: WBText.grotesk(size: 14.5, weight: FontWeight.w500, height: 1.4),
                    ),
                  ),
                ],
              ),
            )
          : visible.isEmpty
              ? WBCard(
                  key: ValueKey('hints_filtered_empty_${letter}_${length.name}'),
                  padding: const EdgeInsets.fromLTRB(15, 7, 7, 7),
                  // Side by side for as long as the link leaves room for the
                  // words of the message, which large type does not.
                  child: MediaQuery.textScalerOf(context).scale(10) > 13
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [nothingFound, resetFilters],
                        )
                      : Row(
                          children: [
                            Expanded(child: nothingFound),
                            const SizedBox(width: 6),
                            resetFilters,
                          ],
                        ),
                )
              : Column(
                  key: ValueKey('hints_${letter}_${length.name}_${visible.length}'),
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            "MASLAHAT SO'ZLAR",
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: WBText.caps(color: WBColors.textA(.7)),
                          ),
                        ),
                        if (letter != null) ...[
                          const SizedBox(width: 9),
                          WBPill(label: '${letter.toUpperCase()} · ${length.label}', tone: tone),
                        ],
                      ],
                    ),
                    const SizedBox(height: 9),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final hint in visible)
                          SampleWordChip(
                            word: hint,
                            tone: tone,
                            onTap: () => _inputKey.currentState?.fillWord(hint),
                            semanticLabel: "$hint so'zini sinov maydoniga kiritish",
                          ),
                      ],
                    ),
                  ],
                ),
    );
  }

  void _switchMode(_PracticeMode mode) {
    HapticFeedback.selectionClick();
    SoundEffects.instance.playTap();
    setState(() => _mode = mode);
    _inputKey.currentState?.resetInput();
  }

  Widget _buildModeSwitcher() {
    final anyMastered = _drillProgress.values.any((p) => p.isMastered);
    return WBSegmentedBar(
      key: const Key('practice_mode_switcher'),
      children: [
        WBSegment(
          label: "Kun so'zi",
          active: _mode == _PracticeMode.daily,
          onTap: () => _switchMode(_PracticeMode.daily),
          tone: WBTone.teal,
        ),
        WBSegment(
          label: 'X · Q',
          dot: (anyMastered ? WBTone.green : WBTone.yellow).fill,
          active: _mode == _PracticeMode.rareDrills,
          onTap: () => _switchMode(_PracticeMode.rareDrills),
          tone: WBTone.indigo,
        ),
      ],
    );
  }

  Widget _buildFavoritesDictionaryLink() {
    final count = _favorites.length;
    return WBCard(
      onTap: _openFavoritesSheet,
      semanticLabel: "Sevimli so'zlar lug'atini ochish",
      padding: const EdgeInsets.fromLTRB(11, 8, 10, 8),
      child: Row(
        children: [
          WBIconTile(
            icon: count > 0 ? Icons.favorite_rounded : Icons.favorite_border_rounded,
            tone: WBTone.rose,
            size: 40,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              "Sevimli so'zlar",
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: WBText.grotesk(size: 16, weight: FontWeight.w700, color: WBColors.text),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            '$count ta',
            style: WBText.grotesk(size: 14.5, weight: FontWeight.w700, color: WBTone.rose.text),
          ),
          const SizedBox(width: 3),
          Icon(Icons.chevron_right_rounded, size: 24, color: WBColors.textA(.5)),
        ],
      ),
    );
  }
}
