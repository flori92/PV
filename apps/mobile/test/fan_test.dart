import 'package:intl/date_symbol_data_local.dart';

import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:predvibe/features/cosmetic_shop.dart';
import 'package:predvibe/main.dart';

import 'app_test.dart' show boot, settle;

void main() {
  setUpAll(() async {
    await initializeDateFormatting();
    for (final (f, p) in [('Inter', 'Inter'), ('Montserrat', 'Montserrat')]) {
      await (FontLoader(
        f,
      )..addFont(rootBundle.load('assets/fonts/$p.ttf'))).load();
    }
  });
  testWidgets('Photo recadrée et convertie en PNG 224 px', (t) async {
    await t.runAsync(() async {
      final data = await rootBundle.load('assets/images/vibe-2.webp');
      final portrait = await makePortrait(
        XFile.fromData(data.buffer.asUint8List()),
      );
      expect(portrait, startsWith('png:'));
      final image = ByteData.sublistView(base64Decode(portrait.substring(4)));
      expect(image.getUint32(16), 224);
      expect(image.getUint32(20), 224);
      expect(portrait.length, lessThan(300000));
    });
  });

  testWidgets(
    'Boutique · enregistrer un avatar avec un cadre verrouillé en aperçu',
    (t) async {
      final api = await boot(t, size: const Size(320, 700));
      final router = ProviderScope.containerOf(
        t.element(find.byType(PredVibeApp)),
      ).read(routerProvider);
      router.go('/cosmetics');
      await settle(t);
      Future<void> choose(String label) async {
        final target = find.text(label).last;
        await t.ensureVisible(target);
        await settle(t);
        await t.tap(target);
        await settle(t);
      }

      await choose('Volt');
      await choose('Cadres');
      await choose('Ailes de glace');
      expect(find.textContaining('Cadre en aperçu'), findsOneWidget);
      await choose('Enregistrer le portrait seul');
      expect(api.calls.where((x) => x.$1 == 'set_look').single.$2, {
        'p_portrait': '8',
        'p_frame': 'classic',
      });
      expect(await api.rpc('my_portrait', {}), '8');
      router.go('/player-card');
      await settle(t);
      expect(find.text('Afficher mon portrait'), findsOneWidget);
    },
  );

  testWidgets('Mes équipes · activer puis retirer la cloche', (t) async {
    final api = await boot(t);
    ProviderScope.containerOf(t.element(find.byType(PredVibeApp)))
        .read(routerProvider)
        .go('/teams');
    await settle(t);
    await t.tap(find.byIcon(Icons.notifications_none_rounded).first);
    await settle(t);
    expect((await api.rpc('me', {}))['fav_teams'], hasLength(1));
    await t.tap(find.byIcon(Icons.notifications_active_rounded).first);
    await settle(t);
    expect((await api.rpc('me', {}))['fav_teams'], isEmpty);
  });
}
