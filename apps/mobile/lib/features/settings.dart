import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../core/api.dart';
import '../core/l10n.dart';
import '../core/state.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import '../core/countries.dart';

class SettingsPage extends ConsumerStatefulWidget {
  const SettingsPage({super.key, this.password = false});
  final bool password;
  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<SettingsPage> {
  @override
  void initState() {
    super.initState();
    if (widget.password) WidgetsBinding.instance.addPostFrameCallback((_) => _password());
  }

  Future<void> save(Json p) => guard(context, () => ref.send('update_settings', {'p': p}));

  Future<void> _country(String current) async {
    final chosen = await showModalBottomSheet<String>(context: context, useSafeArea: true, isScrollControlled: true, builder: (sheet) {
      var q = '';
      return StatefulBuilder(builder: (sheet, set) {
        final items = countries.entries.where((e) => q.isEmpty || tr(e.value.$1, e.value.$2).toLowerCase().contains(q) || e.key.toLowerCase().contains(q)).toList();
        return Padding(padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(sheet).bottom), child: SizedBox(height: 420, child: Column(children: [
          Padding(padding: const EdgeInsets.fromLTRB(16, 8, 16, 8), child: TextField(autofocus: true, decoration: InputDecoration(labelText: tr('Pays de résidence', 'Country of residence')), onChanged: (v) => set(() => q = v.trim().toLowerCase()))),
          Expanded(child: ListView(children: [for (final e in items) ListTile(title: Text(tr(e.value.$1, e.value.$2)), trailing: e.key == current ? const Icon(Icons.check) : null, onTap: () => Navigator.pop(sheet, e.key))])),
        ])));
      });
    });
    if (chosen != null && chosen != current) await save({'country': chosen});
  }

  Future<void> _city(String? current) async {
    final v = await askText(context, tr('Ville de résidence', 'City of residence'), help: tr('Texte libre, 80 caractères au plus. Le premier ajout est immédiat. Ensuite, un changement de pays ou de ville attend 30 jours.', 'Free text, 80 characters at most. The first entry is immediate. After that, changing country or city waits 30 days.'), label: tr('Ville', 'City'), ok: tr('Enregistrer', 'Save'), max: 80);
    if (v == null) return;
    await save({'city': cleanCity(v)});
  }

  Future<void> _password() async {
    final p = await askText(context, tr('Nouveau mot de passe', 'New password'), label: tr('10 caractères au moins', 'At least 10 characters'), ok: tr('Enregistrer', 'Save'), secret: true);
    if (p == null || !mounted) return;
    if (p.length < 10) return toast(context, tr('10 caractères au moins.', 'At least 10 characters.'));
    if (await guard(context, () => ref.read(backendProvider).changePassword(p)) && mounted) toast(context, tr('Mot de passe modifié.', 'Password changed.'));
  }

  Future<void> _pause() async {
    final d = await showDialog<int>(context: context, builder: (c) => SimpleDialog(title: Text(tr('Faire une pause', 'Take a break')), children: [
      Padding(padding: const EdgeInsets.fromLTRB(24, 0, 24, 8), child: Text(tr('Les tickets en jetons sont bloqués. Une pause commencée ne peut pas être raccourcie.', 'Token tickets are blocked. Once started, a break cannot be shortened.'))),
      for (final n in const [1, 7, 30, 90]) SimpleDialogOption(padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14), onPressed: () => Navigator.pop(c, n), child: Text(plural(n, 'jour', 'jours', 'day', 'days'))),
    ]));
    if (d != null) await save({'pause_days': d});
  }

  Future<void> _signOut() async {
    final prefs = ref.read(prefsProvider);
    await ref.read(backendProvider).signOut();
    await clearCache(prefs);
  }

  Future<void> _delete(String pseudo) async {
    final p = await askText(context, tr('Supprimer mon compte', 'Delete my account'), help: tr('Profil, jetons, XP et historique seront effacés tout de suite, sans retour possible. Écris « $pseudo » pour confirmer.', 'Your profile, tokens, XP and history will be erased right away, for good. Type “$pseudo” to confirm.'), label: tr('Pseudo', 'Username'), ok: tr('Supprimer', 'Delete'));
    if (p == null || !mounted) return;
    await guard(context, () async {
      await ref.read(backendProvider).rpc('delete_me', {'p_confirm': p});
      await _signOut();
    });
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(profileProvider), s = ref.watch(settingsProvider), t = context.text;
    if (me == null) return Scaffold(appBar: AppBar(), body: const Padding(padding: EdgeInsets.all(16), child: Skeleton()));
    final notif = me['notif'] as Json, pause = me['paused_until'] == null ? null : localDate(me['paused_until'] as String);
    Widget group(String title, List<Widget> l) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [SectionTitle(title), Card(child: Column(children: l)), const SizedBox(height: 8)]);
    Widget pick<T>(String label, T v, Map<T, String> opts, void Function(T) on) => ListTile(title: Text(label), trailing: DropdownButton<T>(value: v, underline: const SizedBox(), style: t.bodyMedium, items: [for (final e in opts.entries) DropdownMenuItem(value: e.key, child: Text(e.value))], onChanged: (x) => on(x as T)));
    Widget toggle(String l, bool v, Json Function(bool) f, [String? sub]) => SwitchListTile(title: Text(l), subtitle: sub == null ? null : Text(sub), value: v, onChanged: (x) => save(f(x)));
    return Scaffold(appBar: AppBar(title: Text(tr('Réglages', 'Settings'))), body: SafeArea(child: PageList(children: [
      group(tr('Affichage', 'Display'), [
        pick(tr('Langue', 'Language'), s.lang, const {'fr': 'Français', 'en': 'English'}, (v) async { await save({'locale': v}); await ref.read(settingsProvider.notifier).setLang(v); }),
        pick(tr('Thème', 'Theme'), s.theme, {ThemeMode.dark: tr('Sombre', 'Dark'), ThemeMode.light: tr('Clair', 'Light'), ThemeMode.system: tr('Système', 'System')}, ref.read(settingsProvider.notifier).setTheme),
        SwitchListTile(title: Text(tr('Défilement automatique à la une', 'Auto-scroll featured cards')), value: s.autoplay, onChanged: ref.read(settingsProvider.notifier).setAutoplay),
      ]),
      group(tr('Confidentialité', 'Privacy'), [
        pick(tr('Mon profil', 'My profile'), me['visibility'] as String, {'private': tr('Privé', 'Private'), 'friends': tr('Amis', 'Friends'), 'public': tr('Public', 'Public')}, (v) => save({'visibility': v})),
        toggle(tr('Partager mon activité', 'Share my activity'), me['share_activity'] == true, (v) => {'share_activity': v}, tr('Tes amis voient tes trophées, tes scores exacts et ton solde.', 'Friends see your trophies, exact scores and balance.')),
        ListTile(title: Text(tr('Pays de résidence', 'Country of residence')), subtitle: Text(countries[me['country']] == null ? me['country'] as String : tr(countries[me['country']]!.$1, countries[me['country']]!.$2)), trailing: const Icon(Icons.chevron_right), onTap: () => _country(me['country'] as String)),
        ListTile(title: Text(tr('Ville de résidence', 'City of residence')), subtitle: Text(me['city'] == null ? tr('Non renseignée. Touche pour l’ajouter. Elle reste privée.', 'Not set. Tap to add it. It stays private.') : '${me['city']}${me['residence_locked'] == true ? tr(' · prochain changement dans 30 jours', ' · next change in 30 days') : ''}'), trailing: const Icon(Icons.chevron_right), onTap: () => _city(me['city'] as String?)),
        ListTile(title: Text(tr('Amis et blocages', 'Friends and blocks')), trailing: const Icon(Icons.chevron_right), onTap: () => context.push('/friends')),
      ]),
      group(tr('Mes compétitions', 'My competitions'), [Padding(padding: const EdgeInsets.all(12), child: Read(query('list_competitions'), rows: 1, (context, d) {
        final fav = (me['fav_competitions'] as List).cast<int>();
        return Wrap(spacing: 8, runSpacing: 4, children: [for (final c in (d as List).cast<Json>()) FilterChip(label: Text(c['name'] as String), selected: fav.contains(c['id']), onSelected: (v) => save({'fav_competitions': v ? [...fav, c['id']] : fav.where((x) => x != c['id']).toList()}))]);
      }))]),
      group('Notifications', [
        for (final (k, l) in [('invite', tr('Invitations et duels', 'Invitations and duels')), ('friend', tr('Demandes d’ami', 'Friend requests')), ('result', tr('Tickets réussis ou annulés', 'Correct or void tickets')), ('weekly', tr('Bilan du classement', 'Ranking summary'))]) toggle(l, notif[k] != false, (v) => {'notif': {k: v}}),
        Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 14), child: Text(tr('Affichées dans l’app uniquement. Aucun rappel pour rejouer.', 'Shown inside the app only. No prompts to play again.'), style: t.bodySmall)),
      ]),
      group(tr('Temps de jeu', 'Play limits'), [
        pick(tr('Jetons par jour', 'Tokens per day'), me['daily_limit'] as int, {for (final v in {500, 1000, 1500, 2000, me['daily_limit'] as int}.toList()..sort()) v: vc(v)}, (v) => save({'daily_limit': v})),
        ListTile(title: Text(tr('Faire une pause', 'Take a break')), subtitle: Text(pause != null && pause.isAfter(DateTime.now()) ? tr('Active jusqu’au ${dateTime(pause)}', 'On until ${dateTime(pause)}') : tr('Le classement à points reste accessible.', 'The points table stays open.')), trailing: const Icon(Icons.chevron_right), onTap: _pause),
      ]),
      group(tr('Aide', 'Help'), [for (final (d, l) in [('rules', tr('Règles du jeu', 'Game rules')), ('privacy', tr('Confidentialité', 'Privacy policy')), ('terms', tr('Conditions d’utilisation', 'Terms of use')), ('sources', tr('Sources et licences', 'Sources and licences'))]) ListTile(title: Text(l), trailing: const Icon(Icons.chevron_right), onTap: () => context.push('/legal/$d'))]),
      group(tr('Compte', 'Account'), [
        ListTile(title: Text(ref.read(backendProvider).email ?? ''), subtitle: Text(tr('Visible par toi seul', 'Only you can see this'))),
        if (!isDemo) ListTile(title: Text(tr('Changer de mot de passe', 'Change password')), trailing: const Icon(Icons.chevron_right), onTap: _password),
        ListTile(title: Text(tr('Exporter mes données', 'Export my data')), subtitle: const Text('JSON'), trailing: const Icon(Icons.download_outlined), onTap: () => guard(context, () async {
          final d = const JsonEncoder.withIndent('  ').convert(await ref.read(backendProvider).rpc('export_me', {}));
          await SharePlus.instance.share(ShareParams(files: [XFile.fromData(utf8.encode(d), mimeType: 'application/json')], fileNameOverrides: ['predvibe-export.json']));
        })),
        ListTile(title: Text(tr('Me déconnecter', 'Log out')), trailing: const Icon(Icons.logout), onTap: () => guard(context, _signOut)),
        ListTile(title: Text(tr('Supprimer mon compte', 'Delete my account'), style: t.titleSmall!.copyWith(color: context.pv.bad)), trailing: Icon(Icons.delete_outline, color: context.pv.bad), onTap: () => _delete(me['pseudo'] as String)),
      ]),
      const SizedBox(height: 8), Text('PredVibe $appVersion${isDemo ? tr(' (démonstration)', ' (demo)') : ''}', textAlign: TextAlign.center, style: t.bodySmall),
    ])));
  }
}
