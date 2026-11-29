import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/models.dart';
import '../theme.dart';
import '../utils/favorite_words_store.dart';
import 'favorite_bookmark_button.dart';
import 'primary_button.dart';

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
      backgroundColor: Colors.transparent,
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
    final maxH = MediaQuery.sizeOf(context).height * 0.78;

    return Align(
      alignment: Alignment.bottomCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 420, maxHeight: maxH),
        child: Container(
          padding: EdgeInsets.fromLTRB(20, 12, 20, 20 + bottomInset),
          decoration: BoxDecoration(
            color: WBColors.bgSurface,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
            border: Border(top: BorderSide(color: WBColors.hairlineStrong)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: WBColors.hairlineStrong,
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: WBColors.red.withValues(alpha: .14),
                      border: Border.all(color: WBColors.red.withValues(alpha: .35)),
                      borderRadius: BorderRadius.circular(11),
                    ),
                    alignment: Alignment.center,
                    child: Icon(Icons.favorite_rounded, size: 18, color: WBColors.red),
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          "Sevimli so'zlar",
                          style: WBText.grotesk(size: 16.5, weight: FontWeight.w700),
                        ),
                        Text(
                          '${_items.length} ta saqlangan so\'z',
                          style: WBText.mono(size: 11, color: WBColors.textA(.5)),
                        ),
                      ],
                    ),
                  ),
                  Pressable(
                    onTap: () => Navigator.of(context).pop(),
                    pressScale: .92,
                    borderRadius: BorderRadius.circular(10),
                    semanticLabel: 'Yopish',
                    child: Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color: WBColors.bgElevated,
                        border: Border.all(color: WBColors.hairline),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      alignment: Alignment.center,
                      child: Icon(Icons.close_rounded, size: 17, color: WBColors.textA(.7)),
                    ),
                  ),
                ],
              ),
              if (_items.isNotEmpty) ...[
                const SizedBox(height: 14),
                Container(
                  height: 42,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                    color: WBColors.bgElevated,
                    border: Border.all(color: WBColors.hairline),
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.search_rounded, size: 17, color: WBColors.textA(.45)),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: _searchController,
                          onChanged: (v) => setState(() => _query = v),
                          style: WBText.grotesk(size: 13.5, weight: FontWeight.w500),
                          decoration: InputDecoration(
                            isDense: true,
                            border: InputBorder.none,
                            hintText: "Lug'atdan qidirish...",
                            hintStyle: WBText.grotesk(
                              size: 13.5,
                              color: WBColors.textA(.4),
                            ),
                          ),
                        ),
                      ),
                      if (_query.isNotEmpty)
                        Pressable(
                          onTap: () {
                            _searchController.clear();
                            setState(() => _query = '');
                          },
                          borderRadius: BorderRadius.circular(8),
                          semanticLabel: 'Qidiruvni tozalash',
                          child: Padding(
                            padding: const EdgeInsets.all(4),
                            child: Icon(Icons.close_rounded, size: 15, color: WBColors.textA(.55)),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 14),
              if (_items.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 28),
                  child: Column(
                    children: [
                      Icon(Icons.bookmarks_outlined, size: 34, color: WBColors.textA(.32)),
                      const SizedBox(height: 10),
                      Text(
                        "Hali sevimli so'zlar saqlanmagan",
                        textAlign: TextAlign.center,
                        style: WBText.grotesk(size: 14.5, weight: FontWeight.w600),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        "Mashq ekranida yoqqan so'zlaringizdagi yurakcha tugmasini bosing.",
                        textAlign: TextAlign.center,
                        style: WBText.grotesk(size: 12.5, color: WBColors.textA(.52)),
                      ),
                    ],
                  ),
                )
              else if (visible.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 22),
                  child: Text(
                    "«$_query» bo'yicha sevimli so'z topilmadi",
                    textAlign: TextAlign.center,
                    style: WBText.grotesk(size: 13, color: WBColors.textA(.52)),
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
    final content = Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
      decoration: BoxDecoration(
        color: WBColors.bgElevated,
        border: Border.all(color: WBColors.hairline),
        borderRadius: BorderRadius.circular(15),
      ),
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
                      style: WBText.grotesk(
                        size: 16,
                        weight: FontWeight.w700,
                        color: WBColors.text,
                      ),
                    ),
                    if (entry.ipa.isNotEmpty)
                      Text(
                        entry.ipa,
                        style: WBText.mono(size: 11.5, color: WBColors.textA(.46)),
                      ),
                  ],
                ),
                if (entry.meaning.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    entry.meaning,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: WBText.grotesk(size: 12.5, color: WBColors.textA(.68)),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),
          FavoriteBookmarkButton(
            isFavorite: true,
            wordLabel: entry.word,
            size: 32,
            compact: true,
            onTap: onRemove,
          ),
        ],
      ),
    );

    if (onTryWord == null) return content;
    return Pressable(
      onTap: onTryWord,
      pressScale: .98,
      borderRadius: BorderRadius.circular(15),
      child: content,
    );
  }
}
