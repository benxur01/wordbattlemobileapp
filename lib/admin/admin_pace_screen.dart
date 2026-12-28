import 'dart:async';

import 'package:flutter/material.dart';

import '../api/api_exception.dart';
import '../theme.dart';
import 'admin_api_client.dart';
import 'admin_models.dart';
import 'admin_widgets.dart';

/// Players whose answers in rated duels look like a program's, for a person to
/// look at: the figures in plain words, and the duels they come from.
///
/// The server has done nothing to anybody here and the player knows nothing of
/// it, which the screen says first: it can be wrong. All it does is mark somebody
/// as looked at. A ban is made on the account's own screen, one tap away.
class AdminPaceScreen extends StatefulWidget {
  const AdminPaceScreen({
    super.key,
    required this.api,
    required this.onAuthFailure,
    required this.onOpenUser,
  });

  final AdminApiClient api;
  final void Function(ApiException error) onAuthFailure;
  final void Function(int userId) onOpenUser;

  @override
  State<AdminPaceScreen> createState() => _AdminPaceScreenState();
}

class _AdminPaceScreenState extends State<AdminPaceScreen> with AdminLoading {
  AdminPaceList? _list;
  String? _notice;

  @override
  void Function(ApiException error) get onAuthFailure => widget.onAuthFailure;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() => guard(() async {
        final loaded = await widget.api.pace();
        if (mounted) setState(() => _list = loaded);
      });

  Future<void> _review(AdminPacePlayer player) async {
    final confirmed = await adminConfirm(
      context,
      title: "Ko'rib chiqildi",
      message: "${player.label} ro'yxatdan chiqadi va faqat bundan keyingi janglarida yana shunday tezlik "
          "sezilsa qaytadi. Audit jurnaliga yoziladi, o'yinchiga xabar bormaydi.",
      confirmLabel: "Ko'rib chiqildi",
      destructive: false,
    );
    if (!confirmed) return;
    await guard(() async {
      await widget.api.reviewPace(player.userId);
      final reloaded = await widget.api.pace();
      if (!mounted) return;
      setState(() {
        _list = reloaded;
        _notice = "${player.label}: ko'rib chiqildi";
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final list = _list;
    return Column(
      children: [
        AdminToolbar(title: 'Shubhali tezlik', busy: loading, onRefresh: _load),
        if (_notice != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: AdminBanner(
              message: _notice!,
              tone: AdminTone.good,
              onDismiss: () => setState(() => _notice = null),
            ),
          ),
        if (error != null && list != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: AdminBanner(message: error!, onDismiss: () => setState(() => error = null)),
          ),
        Expanded(child: _body(list)),
      ],
    );
  }

  Widget _body(AdminPaceList? list) {
    if (list == null) {
      if (loading) return const Center(child: CircularProgressIndicator());
      if (error != null) return AdminErrorBox(message: error!, onRetry: _load);
      return const AdminEmpty(message: "Ma'lumot yo'q");
    }
    if (list.players.isEmpty) return const AdminEmpty(message: "Ko'rib chiqiladigan o'yinchi yo'q");

    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
      children: [
        Text(
          "Bu faqat gumon: server hech kimga chora ko'rmaydi va o'yinchiga hech narsa aytmaydi. Reytingli janglarda "
          "javoblar odam yozib ulgurmaydigan tezlikda yoki deyarli bir xil vaqtda kelgan o'yinchilar ko'rsatiladi. "
          "Sekin internet vaqtni faqat uzaytiradi. Yozuvlar ${list.windowDays} kun saqlanadi.",
          style: WBText.grotesk(size: 13, height: 1.5, color: WBColors.textA(.6)),
        ),
        for (final player in list.players) _card(list, player),
      ],
    );
  }

  Widget _card(AdminPaceList list, AdminPacePlayer player) => Container(
        margin: const EdgeInsets.only(top: 12),
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        decoration: BoxDecoration(
          color: WBColors.cardFill,
          border: Border.all(color: WBColors.cardBorder),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Row(
                    children: [
                      Flexible(
                        child: InkWell(
                          onTap: () => widget.onOpenUser(player.userId),
                          child: Tooltip(
                            message: 'Akkauntni ochish (#${player.userId})',
                            child: Text(
                              player.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: WBText.grotesk(size: 16, weight: FontWeight.w700),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Text('${player.rating}', style: WBText.mono(size: 12, color: WBColors.textA(.6))),
                      const SizedBox(width: 10),
                      if (player.banned) AdminTag(label: 'BLOK', color: WBColors.red),
                    ],
                  ),
                ),
                TextButton.icon(
                  onPressed: loading ? null : () => _review(player),
                  icon: const Icon(Icons.check, size: 16),
                  label: const Text("Ko'rib chiqildi"),
                ),
              ],
            ),
            const SizedBox(height: 6),
            for (final line in list.reasonsFor(player))
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(line, style: WBText.grotesk(size: 13.5, height: 1.45, color: WBColors.textA(.85))),
              ),
            const SizedBox(height: 8),
            AdminTable(
              columns: const [
                AdminColumn('Jang', 110),
                AdminColumn('Vaqt', 150),
                AdminColumn('Kim bilan', 230),
                AdminColumn("Tez so'zlar", 110),
                AdminColumn('Harfiga', 90),
                AdminColumn("So'zga", 90),
                AdminColumn('Farq', 70),
                AdminColumn('Belgi', 150),
              ],
              rowHeight: 38,
              rows: [
                for (final duel in player.duels)
                  [
                    adminCell(duel.label, mono: true, color: WBColors.textA(.5)),
                    adminCell(adminDate(duel.playedAt), mono: true, color: WBColors.textA(.7)),
                    adminCell(duel.others.join(', ')),
                    adminCell('${duel.fastWords} / ${duel.words}', mono: true),
                    adminCell('${duel.msPerLetter} ms', mono: true),
                    adminCell('${(duel.averageMs / 1000).toStringAsFixed(1)} s', mono: true),
                    adminCell('${duel.spreadPercent}%', mono: true),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (duel.fast) AdminTag(label: 'TEZ', color: WBColors.amber),
                        if (duel.steady) AdminTag(label: 'BIR XIL', color: WBColors.amber),
                      ],
                    ),
                  ],
              ],
            ),
          ],
        ),
      );
}
