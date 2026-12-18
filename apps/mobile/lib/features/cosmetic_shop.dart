import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/l10n.dart';
import '../core/state.dart';
import '../core/theme.dart';
import '../core/widgets.dart';

class CosmeticShopPage extends ConsumerWidget {
  const CosmeticShopPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
    appBar: AppBar(title: Text(tr('Boutique cosmétique', 'Cosmetic shop'))),
    body: SafeArea(
      child: PageList(
        children: [
          Text(
            tr(
              'Déverrouille des cadres avec ton XP. Tout est gratuit et purement esthétique.',
              'Unlock frames with XP. Everything is free and purely cosmetic.',
            ),
            style: context.text.bodyMedium,
          ),
          Read(query('cosmetic_shop'), (context, data) {
            final shop = data as Json;
            final items = (shop['items'] as List).cast<Json>();
            final xp = shop['xp'] as int;
            final equipped = shop['equipped'] as String;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SectionTitle(tr('Tes styles', 'Your styles')),
                Card(
                  child: Column(
                    children: [
                      for (final (index, item) in items.indexed) ...[
                        if (index > 0) const Divider(height: 1),
                        ListTile(
                          leading: Avatar(
                            ref.watch(profileProvider)?['pseudo'] as String?,
                            size: 44,
                            cosmetic: item['code'] as String,
                          ),
                          title: Text(
                            appLang == 'en'
                                ? item['name_en'] as String
                                : item['name_fr'] as String,
                          ),
                          subtitle: Text(
                            item['unlock_xp'] == 0
                                ? tr('Toujours disponible', 'Always available')
                                : tr(
                                    '${num0(item['unlock_xp'] as int)} XP requis',
                                    '${num0(item['unlock_xp'] as int)} XP required',
                                  ),
                          ),
                          trailing: item['unlocked'] != true
                              ? Text(
                                  tr(
                                    'Encore ${num0((item['unlock_xp'] as int) - xp)} XP',
                                    '${num0((item['unlock_xp'] as int) - xp)} XP to go',
                                  ),
                                  style: context.text.labelSmall,
                                )
                              : item['code'] == equipped
                              ? Chip(label: Text(tr('Équipé', 'Equipped')))
                              : TextButton(
                                  onPressed: () async {
                                    final ok = await guard(context, () async {
                                      await ref.send('equip_cosmetic', {
                                        'p_code': item['code'],
                                      });
                                    });
                                    if (ok && context.mounted) {
                                      toast(
                                        context,
                                        tr('Style équipé.', 'Style equipped.'),
                                      );
                                    }
                                  },
                                  child: Text(tr('Équiper', 'Equip')),
                                ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            );
          }),
        ],
      ),
    ),
  );
}
