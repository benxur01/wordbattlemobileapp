import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/models.dart';
import '../theme.dart';
import '../utils/favorite_words_store.dart';
import 'favorite_bookmark_button.dart';
import 'wb_card.dart';
import 'wb_controls.dart';
import 'wb_empty_state.dart';
import 'wb_header.dart';
import 'wb_sheet.dart';
import 'wb_tiles.dart';

/// Personal dictionary modal sheet listing a player's bookmarked favorite
/// words with instant client-side search, optional "sinab ko'rish" fill, and
/// live removal synced with the caller's state.
class FavoriteWordsSheet extends StatefulWidget {
  const FavoriteWordsSheet({
    super.key,
    required this.favorites,
    required this.onRemove,
    this.onTryWord,
  });

  final List<FavoriteWordDto> favorites;
  final Future<void> Function(String word) onRemove;
  final ValueChanged<FavoriteWordDto>? onTryWord;

  static Future<void> show(
    BuildContext context, {
    required List<FavoriteWordDto> favorites,
    required Future<void> Function(String word) onRemove,
    ValueChanged<FavoriteWordDto>? onTryWord,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      // Searching pushes the sheet up as far as the status bar.
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      barrierColor: WBColors.scrim,
      builder: (_) => FavoriteWordsSheet(
        favorites: favorites,
        onRemove: onRemove,
        onTryWord: onTryWord,
      ),
    );
  }

  @override
  State<FavoriteWordsSheet> createState() => _FavoriteWordsSheetState();
}

class _FavoriteWordsSheetState extends State<FavoriteWordsSheet> {
  final TextEditingController _searchController = TextEditingController();
  late List<FavoriteWordDto> _items = widget.favorites;
  String _query = '';

  @override
  void didUpdateWidget(covariant FavoriteWordsSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.favorites != widget.favorites) {
      _items = widget.favorites;
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _handleRemove(FavoriteWordDto entry) async {
    HapticFeedback.selectionClick();
    setState(() {
      _items = FavoriteWordsStore.remove(_items, entry.word);
    });
    await widget.onRemove(entry.word);
  }

  @override
  Widget build(BuildContext context) {
    final visible = FavoriteWordsStore.filter(_items, _query);
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    // What lies behind the keyboard comes on top of it: a sheet no taller than
    // before had 8dp of its list left on a phone 640dp high.
    final maxH = MediaQuery.sizeOf(context).height * 0.78 + bottomInset;

    return Align(
      alignment: Alignment.bottomCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 420, maxHeight: maxH),
        child: WBSheet(
          padding: EdgeInsets.fromLTRB(18, 10, 18, 18 + bottomInset),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  WBIconTile(icon: Icons.favorite_rounded, tone: WBTone.rose, size: 46),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          "Sevimli so'zlar",
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: WBText.grotesk(size: 19, weight: FontWeight.w700),
                        ),
                        Text(
                          '${_items.length} ta saqlangan so\'z',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: WBText.grotesk(size: 13.5, weight: FontWeight.w500, color: WBColors.textA(.68)),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  WBSquareButton(
                    icon: Icons.close_rounded,
                    iconSize: 21,
                    onTap: () => Navigator.of(context).pop(),
                    semanticLabel: 'Yopish',
                  ),
                ],
              ),
              if (_items.isNotEmpty) ...[
                const SizedBox(height: 14),
                WBSearchField(
                  controller: _searchController,
                  hint: "Lug'atdan qidirish...",
                  onChanged: (v) => setState(() => _query = v),
                ),
              ],
              const SizedBox(height: 12),
              if (_items.isEmpty)
                Flexible(
                  child: SingleChildScrollView(
                    child: WBEmptyState(
                      icon: Icons.bookmarks_rounded,
                      tone: WBTone.rose,
                      title: "Hali sevimli so'zlar saqlanmagan",
                      body: "Mashq ekranida yoqqan so'zlaringizdagi yurakcha tugmasini bosing.",
                    ),
                  ),
                )
              else if (visible.isEmpty)
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(vertical: 24),
                    child: Text(
                      "«$_query» bo'yicha sevimli so'z topilmadi",
                      textAlign: TextAlign.center,
                      style: WBText.grotesk(size: 15, weight: FontWeight.w500, color: WBColors.textA(.68)),
                    ),
                  ),
                )
              else
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: visible.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 9),
                    itemBuilder: (context, index) {
                      final entry = visible[index];
                      return _FavoriteWordTile(
                        entry: entry,
                        onRemove: () => _handleRemove(entry),
                        onTryWord: widget.onTryWord == null
                            ? null
                            : () {
                                Navigator.of(context).pop();
                                widget.onTryWord!(entry);
                              },
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FavoriteWordTile extends StatelessWidget {
  const _FavoriteWordTile({
    required this.entry,
    required this.onRemove,
    this.onTryWord,
  });

  final FavoriteWordDto entry;
  final VoidCallback onRemove;
  final VoidCallback? onTryWord;

  @override
  Widget build(BuildContext context) {
    return WBCard(
      onTap: onTryWord,
      padding: const EdgeInsets.fromLTRB(15, 11, 10, 11),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 2,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      entry.word,
                      style: WBText.grotesk(size: 18, weight: FontWeight.w700, color: WBColors.text),
                    ),
                    if (entry.ipa.isNotEmpty)
                      Text(
                        entry.ipa,
                        style: WBText.mono(size: 13, color: WBColors.textA(.62)),
                      ),
                  ],
                ),
                if (entry.meaning.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    entry.meaning,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: WBText.grotesk(size: 14, color: WBColors.textA(.74)),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 10),
          FavoriteBookmarkButton(
            isFavorite: true,
            wordLabel: entry.word,
            size: 42,
            compact: true,
            onTap: onRemove,
          ),
        ],
      ),
    );
  }
}
