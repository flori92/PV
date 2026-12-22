// Back-office PredVibe : flutter build web --no-web-resources-cdn -t lib/admin/main.dart
// Les droits sont vérifiés par le serveur à chaque appel ; cet écran ne fait que les refléter.
import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide LocalStorage;
import 'package:web/web.dart' as web;

import '../core/api.dart';
import '../core/countries.dart';
import '../core/l10n.dart';
import '../core/posters.dart';
import '../core/state.dart';
import '../core/theme.dart';
import '../core/trophy.dart';
import '../core/widgets.dart';
import '../features/hero.dart';
import '../features/history.dart' show ticketStatus;

/// Reflet des droits du serveur : le superadmin a toutes les permissions.
bool can(String role, String need) => role == need || role == 'superadmin';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting();
  final prefs = await SharedPreferences.getInstance();
  if (isDemo) return runApp(const MaterialApp(home: Scaffold(body: Center(child: Text('Compiler avec SUPABASE_URL et SUPABASE_KEY.')))));
  final api = await startBackend(prefs);
  runApp(ProviderScope(retry: (_, _) => null, overrides: [prefsProvider.overrideWithValue(prefs), backendProvider.overrideWithValue(api)],
      child: MaterialApp(title: 'PredVibe Admin', debugShowCheckedModeBanner: false, theme: buildTheme(Brightness.light), darkTheme: buildTheme(Brightness.dark), locale: const Locale('fr'), supportedLocales: const [Locale('fr')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates, home: const _Gate())));
}

class _Gate extends ConsumerWidget {
  const _Gate();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(signedInProvider).value != true) return const _Login();
    final me = ref.watch(readProvider(query('admin_me')));
    if (!me.hasValue) return Scaffold(body: Center(child: me.hasError ? EmptyState(Icons.cloud_off_outlined, 'Connexion impossible', '${me.error}', action: 'Se reconnecter', onAction: ref.read(backendProvider).signOut) : const CircularProgressIndicator()));
    final j = me.requireValue.data as Json?;
    if (j == null) {
      return Scaffold(body: Center(child: EmptyState(Icons.lock_outline, 'Accès refusé', 'Ce compte n’a pas de rôle dans le back-office.', action: 'Se déconnecter', onAction: ref.read(backendProvider).signOut)));
    }
    return j['mfa'] == true ? _Admin(j['role'] as String) : const _Mfa();
  }
}

class _Login extends ConsumerStatefulWidget {
  const _Login();
  @override
  ConsumerState<_Login> createState() => _LoginState();
}

class _LoginState extends ConsumerState<_Login> {
  final mail = TextEditingController(), pass = TextEditingController();
  @override
  Widget build(BuildContext context) => Scaffold(body: Center(child: SizedBox(width: 360, child: AutofillGroup(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
    const Align(alignment: Alignment.centerLeft, child: Logo(size: 32)), const SizedBox(height: 24),
    TextField(controller: mail, autofillHints: const [AutofillHints.username], decoration: const InputDecoration(labelText: 'Adresse e-mail')), const SizedBox(height: 12),
    TextField(controller: pass, obscureText: true, autofillHints: const [AutofillHints.password], decoration: const InputDecoration(labelText: 'Mot de passe')), const SizedBox(height: 16),
    AsyncButton('Me connecter', () => ref.read(backendProvider).signIn(mail.text.trim(), pass.text)),
  ])))));
}

/// Double authentification TOTP obligatoire : enrôlement au premier passage, puis code à chaque session.
class _Mfa extends ConsumerStatefulWidget {
  const _Mfa();
  @override
  ConsumerState<_Mfa> createState() => _MfaState();
}

class _MfaState extends ConsumerState<_Mfa> {
  final code = TextEditingController();
  final mfa = Supabase.instance.client.auth.mfa;
  String? factor, secret, error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final l = await mfa.listFactors();
      if (l.totp.isNotEmpty) {
        factor = l.totp.first.id;
      } else {
        // Un enrôlement abandonné bloquerait le suivant.
        for (final f in l.all) { await mfa.unenroll(f.id); }
        final e = await mfa.enroll(issuer: 'PredVibe Admin');
        factor = e.id;
        secret = e.totp?.secret;
      }
    } on AuthException catch (e) {
      error = e.message;
    }
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) => Scaffold(body: Center(child: SizedBox(width: 400, child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
    Text('Double authentification', style: context.text.headlineSmall), const SizedBox(height: 12),
    if (secret != null) ...[const Text('Ajoute cette clé dans ton application d’authentification, puis saisis le code affiché.'), const SizedBox(height: 8), SelectableText(secret!, style: context.text.titleMedium), const SizedBox(height: 12)],
    if (error != null) NoticeBar(Icons.error_outline, error!),
    TextField(controller: code, keyboardType: TextInputType.number, maxLength: 6, decoration: const InputDecoration(labelText: 'Code à 6 chiffres')),
    AsyncButton('Valider', factor == null ? null : () async {
      try {
        await mfa.challengeAndVerify(factorId: factor!, code: code.text.trim());
        ref.invalidate(readProvider);
      } on AuthException catch (_) {
        if (context.mounted) toast(context, 'Code incorrect ou expiré.');
      }
    }),
    TextButton(onPressed: ref.read(backendProvider).signOut, child: const Text('Se déconnecter')),
  ]))));
}

class _Admin extends StatefulWidget {
  const _Admin(this.role);
  final String role;
  @override
  State<_Admin> createState() => _AdminState();
}

class _AdminState extends State<_Admin> {
  int tab = 0;
  @override
  Widget build(BuildContext context) {
    final r = widget.role;
    bool any(List<String> l) => r == 'superadmin' || l.contains(r);
    final pages = [
      (Icons.dashboard_outlined, 'Tableau de bord', const _Dashboard()),
      if (any(const ['support', 'operator', 'validator'])) (Icons.emoji_events_outlined, 'Championnats', _Competitions(r)),
      if (any(const ['support', 'operator', 'validator'])) (Icons.shield_outlined, 'Équipes', _Teams(r)),
      if (any(const ['support', 'operator', 'validator'])) (Icons.sports_soccer, 'Matchs', _Fixtures(r)),
      if (any(const ['support', 'operator'])) (Icons.view_carousel_outlined, 'À la une', _HeroAdmin(r)),
      if (any(const ['support', 'operator'])) (Icons.campaign_outlined, 'Communication', _Announcements(r)),
      if (any(const ['support', 'operator', 'validator'])) (Icons.perm_media_outlined, 'Médias', _Media(r)),
      if (any(const ['support', 'operator'])) (Icons.live_tv, 'Émissions', _Shows(r)),
      if (any(const ['support', 'operator'])) (Icons.ads_click, 'Publicité', _Ads(r)),
      if (any(const ['support', 'operator'])) (Icons.emoji_events, 'Défis', _ChallengesAdmin(r)),
      if (any(const ['support', 'operator', 'validator'])) (Icons.hub_outlined, 'Sources', _Sources(r)),
      if (any(const ['support', 'moderator', 'operator'])) (Icons.people_outline, 'Joueurs', _Players(r)),
      if (any(const ['support', 'moderator', 'operator'])) (Icons.groups_outlined, 'Ligues', _Squads(r)),
      if (any(const ['support', 'operator', 'validator'])) (Icons.rule, 'Demandes', _Requests(r)),
      if (any(const ['support', 'moderator'])) (Icons.flag_outlined, 'Signalements', _Reports(r)),
      if (r == 'superadmin') (Icons.admin_panel_settings_outlined, 'Équipe', const _Team()),
      if (any(const ['validator'])) (Icons.history, 'Audit', const _Audit()),
    ];
    return Scaffold(body: Row(children: [
      Consumer(builder: (context, ref, _) => NavigationRail(scrollable: true, selectedIndex: tab, onDestinationSelected: (i) => setState(() => tab = i), labelType: NavigationRailLabelType.all, backgroundColor: context.pv.card,
        leading: Padding(padding: const EdgeInsets.all(12), child: Column(children: [const Logo(wordmark: false, size: 30), const SizedBox(height: 6), Text(r, style: context.text.bodySmall)])),
        trailing: IconButton(tooltip: 'Se déconnecter', icon: const Icon(Icons.logout), onPressed: ref.read(backendProvider).signOut),
        destinations: [for (final (i, l, _) in pages) NavigationRailDestination(icon: Icon(i), label: Text(l))])),
      Expanded(child: pages[tab].$3),
    ]));
  }
}

class _Page extends StatelessWidget {
  const _Page(this.title, this.children);
  final String title;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.all(24), children: [Text(title, style: context.text.headlineMedium), const SizedBox(height: 16), ...children]);
}

class _Dashboard extends ConsumerWidget {
  const _Dashboard();
  @override
  Widget build(BuildContext context, WidgetRef ref) => _Page('Tableau de bord', [Read(query('admin_dashboard'), (context, d) {
    final j = d as Json, gap = j['ledger_gap'] as int, errors = (j['job_errors'] as List).cast<String>();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (gap != 0) NoticeBar(Icons.warning_amber, '$gap portefeuille(s) ne correspondent pas à leur registre. À traiter avant toute autre action.'),
      for (final e in errors) NoticeBar(Icons.warning_amber, e),
      Wrap(spacing: 12, runSpacing: 12, children: [for (final (k, l) in const [('players', 'Comptes'), ('active_7d', 'Actifs sur 7 jours'), ('squads_active', 'Ligues ouvertes'), ('squads_3plus', 'Ligues de 3 et plus'), ('tickets_pending', 'Tickets en attente'), ('settle_backlog', 'Matchs à régler'), ('fixtures_review', 'Matchs en revue'), ('requests_open', 'Demandes ouvertes'), ('reports_open', 'Signalements'), ('coins_total', 'VC en circulation')])
        SizedBox(width: 180, child: Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(num0(j[k] as num), style: context.text.headlineSmall), Text(l, style: context.text.bodySmall)]))))]),
      const SectionTitle('Flux sportifs'),
      Card(child: DataTable(columns: const [DataColumn(label: Text('Compétition')), DataColumn(label: Text('Saison')), DataColumn(label: Text('Journées lues')), DataColumn(label: Text('Dernière lecture')), DataColumn(label: Text('État'))], rows: [for (final f in (j['feeds'] as List).cast<Json>()) DataRow(
        cells: [DataCell(Row(mainAxisSize: MainAxisSize.min, children: [Icon(sportIcon(f['sport'] as String), size: 18), const SizedBox(width: 8), Text(f['name'] as String)])), DataCell(Text(f['season'] as String)), DataCell(Text('${f['rounds_done']} / ${f['rounds']}')), DataCell(Text(f['last_sync'] == null ? '–' : ago(localDate(f['last_sync'] as String)))), DataCell(Text(f['enabled'] != true ? 'Désactivé' : f['error'] as String? ?? 'OK'))])])),
    ]);
  })]);
}

// ---------------------------------------------------------------- championnats
class _Competitions extends ConsumerStatefulWidget {
  const _Competitions(this.role);
  final String role;
  @override
  ConsumerState<_Competitions> createState() => _CompetitionsState();
}

class _CompetitionsState extends ConsumerState<_Competitions> {
  String? sport;

  Future<void> _edit(List<Json> sports, [Json? c]) async {
    final saved = await showDialog<bool>(context: context, builder: (_) => _CompetitionDialog(sports, c));
    if (saved == true && mounted) toast(context, c == null ? 'Championnat ajouté. Ses matchs arrivent dans les minutes qui viennent.' : 'Championnat mis à jour.');
  }

  Json _args(Json c, {bool? enabled}) => {'p_id': c['id'], 'p_sport': c['sport'], 'p_source': c['source'], 'p_source_id': c['source_id'], 'p_openliga': c['openliga'], 'p_name': c['name'], 'p_country': c['country'], 'p_season': c['season'], 'p_rounds': c['rounds'], 'p_priority': c['priority'],
    'p_enabled': enabled ?? c['enabled'], 'p_starts_on': c['starts_on'], 'p_ends_on': c['ends_on'], 'p_by_day': c['by_day']};

  @override
  Widget build(BuildContext context) => _Page('Championnats', [Read(query('admin_competitions'), (context, d) {
    final sports = ((d as Json)['sports'] as List).cast<Json>(), all = (d['competitions'] as List).cast<Json>(), edit = can(widget.role, 'operator');
    final list = all.where((c) => sport == null || c['sport'] == sport).toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(child: Wrap(spacing: 8, runSpacing: 8, children: [for (final (k, l) in [(null, 'Tous'), for (final s in sports) (s['code'] as String, s['name'] as String)]) ChoiceChip(avatar: k == null ? null : Icon(sportIcon(k), size: 18), label: Text(l), selected: sport == k, onSelected: (_) => setState(() => sport = k))])),
        if (edit) FilledButton.icon(onPressed: () => _edit(sports), icon: const Icon(Icons.add), label: const Text('Ajouter')),
      ]),
      const SizedBox(height: 16),
      if (list.isEmpty) const EmptyState(Icons.emoji_events_outlined, 'Aucun championnat', 'Ajoute-en un pour ouvrir ce sport aux joueurs.'),
      Card(child: Column(children: [for (final c in list) ListTile(
        leading: Icon(sportIcon(c['sport'] as String)), title: Text('${c['name']} · ${flag(c['country'] as String?)} ${c['country']}'),
        subtitle: Text('Saison ${c['season']} · ${c['by_day'] == true ? 'lu par date' : '${c['rounds']} journées'} · ${c['teams']} équipes · ${c['fixtures']} matchs · ${c['last_sync'] == null ? 'jamais lu' : 'lu ${ago(localDate(c['last_sync'] as String))}'}${c['error'] == null ? '' : '\nErreur : ${c['error']}'}'),
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          Tooltip(message: c['enabled'] == true ? 'Visible par les joueurs' : 'Masqué', child: Switch(value: c['enabled'] == true, onChanged: edit ? (v) => guard(context, () => ref.send('admin_save_competition', _args(c, enabled: v))) : null)),
          if (edit) PopupMenuButton<String>(tooltip: 'Actions', onSelected: (v) async {
            switch (v) {
              case 'edit': await _edit(sports, c);
              case 'sync': if (await guard(context, () => ref.send('admin_resync', {'p_id': c['id']})) && context.mounted) toast(context, 'Relecture demandée.');
              case 'delete':
                if (await confirm(context, 'Supprimer ${c['name']} ?', 'Ses ${c['fixtures']} matchs seront effacés, sans retour possible. Pour le retirer provisoirement, désactive-le.', 'Supprimer') && context.mounted) await guard(context, () => ref.send('admin_delete_competition', {'p_id': c['id']}));
            }
          }, itemBuilder: (_) => [const PopupMenuItem(value: 'edit', child: Text('Modifier')), const PopupMenuItem(value: 'sync', child: Text('Relire maintenant')), if (widget.role == 'superadmin') const PopupMenuItem(value: 'delete', child: Text('Supprimer'))]),
        ]))])),
    ]);
  })]);
}

class _CompetitionDialog extends ConsumerStatefulWidget {
  const _CompetitionDialog(this.sports, this.c);
  final List<Json> sports;
  final Json? c;
  @override
  ConsumerState<_CompetitionDialog> createState() => _CompetitionDialogState();
}

class _CompetitionDialogState extends ConsumerState<_CompetitionDialog> {
  late final Json c = widget.c ?? {'sport': 'football', 'enabled': true, 'by_day': false, 'priority': 100, 'rounds': 38};
  late String sport = c['sport'] as String, source = c['source'] as String? ?? 'thesportsdb';
  late bool on = c['enabled'] as bool, byDay = c['by_day'] as bool;
  late final f = {for (final k in const ['source_id', 'openliga', 'name', 'country', 'season', 'rounds', 'priority', 'starts_on', 'ends_on']) k: TextEditingController(text: '${c[k] ?? ''}')};

  @override
  void dispose() {
    for (final x in f.values) { x.dispose(); }
    super.dispose();
  }

  Widget _field(String k, String label, [String? help]) => Padding(padding: const EdgeInsets.only(top: 12), child: TextField(controller: f[k], decoration: InputDecoration(labelText: label, helperText: help, helperMaxLines: 3)));

  Future<void> _save() async {
    await ref.send('admin_save_competition', {'p_id': widget.c?['id'], 'p_sport': sport, 'p_source': source, 'p_source_id': f['source_id']!.text.trim(), 'p_openliga': f['openliga']!.text.trim().isEmpty ? null : f['openliga']!.text.trim(), 'p_name': f['name']!.text, 'p_country': f['country']!.text, 'p_season': f['season']!.text.trim(),
      'p_rounds': byDay ? 1 : int.tryParse(f['rounds']!.text), 'p_priority': int.tryParse(f['priority']!.text), 'p_enabled': on,
      'p_starts_on': DateTime.tryParse(f['starts_on']!.text.trim()) == null ? null : f['starts_on']!.text.trim(), 'p_ends_on': DateTime.tryParse(f['ends_on']!.text.trim()) == null ? null : f['ends_on']!.text.trim(), 'p_by_day': byDay});
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.c == null ? 'Ajouter un championnat' : 'Modifier ${c['name']}'),
    content: SizedBox(width: 520, child: SingleChildScrollView(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      DropdownButtonFormField<String>(initialValue: sport, decoration: const InputDecoration(labelText: 'Sport'), items: [for (final s in widget.sports) DropdownMenuItem(value: s['code'] as String, child: Text(s['name'] as String))], onChanged: (v) => setState(() => sport = v!)),
      const SizedBox(height: 12),
      DropdownButtonFormField<String>(initialValue: source, decoration: const InputDecoration(labelText: 'Source des calendriers', helperText: 'Changer de source efface les matchs importés.'), items: const [DropdownMenuItem(value: 'thesportsdb', child: Text('TheSportsDB')), DropdownMenuItem(value: 'football-data', child: Text('football-data.org (football)'))], onChanged: (v) => setState(() => source = v!)),
      source == 'thesportsdb' ? _field('source_id', 'Identifiant', 'Le nombre dans l’adresse du championnat sur thesportsdb.com : 4328 pour la Premier League.') : _field('source_id', 'Code', 'PL, PD, SA, BL1, FL1, PPL, DED, CL, BSA ou ELC.'),
      if (sport == 'football') _field('openliga', 'Direct OpenLigaDB (facultatif)', 'Raccourci du championnat, par exemple bl1.'),
      _field('name', 'Nom affiché'), _field('country', 'Pays ou zone'),
      _field('season', 'Saison', '2026-2027, ou 2027 pour une saison sur une seule année.'),
      Row(children: [Expanded(child: _field('starts_on', 'Début (AAAA-MM-JJ)')), const SizedBox(width: 12), Expanded(child: _field('ends_on', 'Fin (AAAA-MM-JJ)'))]),
      SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Sans journées numérotées'), subtitle: const Text('NBA, NHL, MLB : les matchs sont lus date par date.'), value: byDay, onChanged: (v) => setState(() => byDay = v)),
      if (!byDay) _field('rounds', 'Nombre de journées'),
      _field('priority', 'Ordre d’affichage', 'Le plus petit nombre passe en premier.'),
      SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Visible par les joueurs'), value: on, onChanged: (v) => setState(() => on = v)),
    ]))),
    actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Retour')), AsyncButton('Enregistrer', _save)],
  );
}

class _Teams extends ConsumerStatefulWidget {
  const _Teams(this.role);
  final String role;
  @override
  ConsumerState<_Teams> createState() => _TeamsState();
}

class _TeamsState extends ConsumerState<_Teams> {
  int? comp;
  String search = '';
  @override
  Widget build(BuildContext context) => _Page('Équipes', [
    Row(children: [
      SizedBox(width: 280, child: Read(query('admin_competitions'), rows: 0, (context, d) => DropdownButtonFormField<int?>(initialValue: comp, isExpanded: true, decoration: const InputDecoration(labelText: 'Championnat'), items: [const DropdownMenuItem(child: Text('Tous')), for (final c in ((d as Json)['competitions'] as List).cast<Json>()) DropdownMenuItem(value: c['id'] as int, child: Text(c['name'] as String))], onChanged: (v) => setState(() => comp = v)))),
      const SizedBox(width: 16), Expanded(child: TextField(onSubmitted: (v) => setState(() => search = v), decoration: const InputDecoration(hintText: 'Nom, puis Entrée')))]),
    const SizedBox(height: 8), Text('Le nom choisi ici remplace celui de la source partout dans l’app.', style: context.text.bodySmall), const SizedBox(height: 12),
    Read(query('admin_teams', {'p_competition': comp, 'p_search': search}), (context, d) => (d as List).isEmpty ? const EmptyState(Icons.search_off, 'Aucune équipe', '') : Card(child: Column(children: [for (final e in d.cast<Json>()) ListTile(
      leading: Crest((e['label'] ?? e['name']) as String, logo: e['logo'] as String?), title: Text((e['label'] ?? e['name']) as String), subtitle: Text('${e['matches']} matchs${e['label'] == null ? '' : ' · source : ${e['name']}'}'),
      trailing: !can(widget.role, 'operator') ? null : Row(mainAxisSize: MainAxisSize.min, children: [
        if (e['label'] != null) TextButton(onPressed: () => guard(context, () => ref.send('admin_rename_team', {'p_id': e['id'], 'p_label': null})), child: const Text('Nom d’origine')),
        TextButton(onPressed: () => cardPhotos(context, team: e['id'] as int, name: (e['label'] ?? e['name']) as String), child: const Text('Photos')),
        TextButton(onPressed: () async {
          final n = await askText(context, 'Renommer ${e['name']}', label: 'Nom affiché', ok: 'Enregistrer', max: 40);
          if (n != null && context.mounted) await guard(context, () => ref.send('admin_rename_team', {'p_id': e['id'], 'p_label': n}));
        }, child: const Text('Renommer'))]))]))),
  ]);
}

class _Fixtures extends ConsumerStatefulWidget {
  const _Fixtures(this.role);
  final String role;
  @override
  ConsumerState<_Fixtures> createState() => _FixturesState();
}

class _FixturesState extends ConsumerState<_Fixtures> {
  String filter = 'review', search = '';

  Future<void> _request(Fixture f, String kind) async {
    final h = TextEditingController(), a = TextEditingController(), why = TextEditingController();
    final ok = await showDialog<bool>(context: context, builder: (c) => AlertDialog(title: Text(kind == 'result' ? 'Demander une correction' : 'Demander l’annulation'), content: Column(mainAxisSize: MainAxisSize.min, children: [
      Text('${f.home} – ${f.away}. Un validateur devra approuver.'), const SizedBox(height: 12),
      if (kind == 'result') Row(children: [Expanded(child: TextField(controller: h, decoration: InputDecoration(labelText: f.home))), const SizedBox(width: 12), Expanded(child: TextField(controller: a, decoration: InputDecoration(labelText: f.away)))]),
      const SizedBox(height: 12), TextField(controller: why, decoration: const InputDecoration(labelText: 'Motif et source'))]),
      actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Retour')), FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Envoyer la demande'))]));
    if (ok != true || !mounted) return;
    if (await guard(context, () => ref.send('admin_request', {'p_kind': kind, 'p_reason': why.text.trim(), 'p_payload': {'fixture': f.id, if (kind == 'result') ...{'home': int.tryParse(h.text), 'away': int.tryParse(a.text)}}})) && mounted) toast(context, 'Demande transmise.');
  }

  Future<void> _feature(Fixture f, String kind) async {
    final why = await askText(context, 'Motif', help: kind == 'pin' ? 'La carte reste en tête pendant 24 h, tant que le match n’est pas fini.' : 'Le match quitte le carrousel pendant 24 h.', ok: 'Appliquer');
    if (why != null && mounted) await guard(context, () => ref.send('admin_hero_override', {'p_kind': kind, 'p_fixture': f.id, 'p_hours': 24, 'p_reason': why}));
  }

  Future<void> _visibility(Fixture f, bool suspended, bool hidden) async {
    final why = await askText(context, 'Motif', ok: 'Appliquer');
    if (why != null && mounted) await guard(context, () => ref.send('admin_set_fixture', {'p_fixture': f.id, 'p_suspended': suspended, 'p_hidden': hidden, 'p_reason': why}));
  }

  @override
  Widget build(BuildContext context) => _Page('Matchs', [
    Row(children: [SegmentedButton(showSelectedIcon: false, segments: const [ButtonSegment(value: 'review', label: Text('En revue')), ButtonSegment(value: 'upcoming', label: Text('À venir')), ButtonSegment(value: 'past', label: Text('Récents'))], selected: {filter}, onSelectionChanged: (v) => setState(() => filter = v.first)),
      const SizedBox(width: 16), Expanded(child: TextField(onSubmitted: (v) => setState(() => search = v), decoration: const InputDecoration(hintText: 'Club, puis Entrée', isDense: true)))]),
    const SizedBox(height: 16),
    Read(query('admin_fixtures', {'p_filter': filter, 'p_search': search}), (context, d) => (d as List).isEmpty ? const EmptyState(Icons.check, 'Rien à traiter', 'Aucun match dans cette vue.') : Card(child: Column(children: [for (final f in fixtures(d)) ListTile(
      title: Text('${f.home} – ${f.away}${f.homeScore == null ? '' : '  ${f.homeScore} – ${f.awayScore}'}'),
      subtitle: Text('${f.competition} · ${dateTime(f.kickoff)} · ${f.statusLabel} · ${f.j['tickets']} ticket(s)${f.matchday == null ? '' : ' · classé, journée ${f.matchday}'}${f.j['hidden'] == true ? ' · masqué' : ''}${f.j['review'] == null ? '' : '\n${f.j['review']}'}'),
      trailing: !can(widget.role, 'operator') ? null : PopupMenuButton<String>(onSelected: (v) => switch (v) { 'photo' => cardPhotos(context, team: f.j['home_id'] as int, name: f.home, versus: f.j['away_id'] as int, versusName: f.away), 'pin' => _feature(f, 'pin'), 'unfeature' => _feature(f, 'hide'), 'rank' => guard(context, () => ref.send('admin_rank_fixture', {'p_fixture': f.id, 'p_on': f.matchday == null})), 'suspend' => _visibility(f, f.j['suspended'] != true, f.j['hidden'] == true), 'hide' => _visibility(f, f.j['suspended'] == true, f.j['hidden'] != true), _ => _request(f, v) }, itemBuilder: (_) => [
        PopupMenuItem(value: 'suspend', child: Text(f.j['suspended'] == true ? 'Rouvrir le marché' : 'Suspendre le marché')), PopupMenuItem(value: 'hide', child: Text(f.j['hidden'] == true ? 'Afficher' : 'Masquer')),
        if (f.sport == 'football' && f.status == 'scheduled') PopupMenuItem(value: 'rank', child: Text(f.matchday == null ? 'Ajouter aux matchs classés' : 'Retirer des matchs classés')),
        const PopupMenuItem(value: 'photo', child: Text('Photos de ce duel')),
        if (f.status == 'scheduled' || f.status == 'live') ...const [PopupMenuItem(value: 'pin', child: Text('Épingler à la une')), PopupMenuItem(value: 'unfeature', child: Text('Retirer de la une'))],
        const PopupMenuItem(value: 'result', child: Text('Corriger le résultat')), const PopupMenuItem(value: 'cancel', child: Text('Annuler le match'))]))]))),
  ]);
}

class _Requests extends ConsumerWidget {
  const _Requests(this.role);
  final String role;
  @override
  Widget build(BuildContext context, WidgetRef ref) => _Page('Demandes à quatre yeux', [Read(query('admin_requests'), (context, d) => (d as List).isEmpty ? const EmptyState(Icons.check, 'Aucune demande', '') : Card(child: Column(children: [for (final r in d.cast<Json>()) ListTile(
    title: Text('${switch (r['kind']) { 'result' => 'Résultat ${(r['payload'] as Json)['home']} – ${(r['payload'] as Json)['away']}', 'cancel' => 'Annulation', _ => 'Ajustement ${signedVc((r['payload'] as Json)['delta'] as int)}' }} · ${r['target'] ?? 'compte supprimé'}'),
    subtitle: Text('${r['reason']} · ${r['requested_by'] == null ? 'demande automatique' : dateTime(localDate(r['created_at'] as String))} · ${switch (r['status']) { 'open' => 'ouverte', 'approved' => 'approuvée', _ => 'rejetée' }}'),
    trailing: !can(role, 'validator') || r['status'] != 'open' || r['mine'] == true ? null : Row(mainAxisSize: MainAxisSize.min, children: [for (final (ok, l) in const [(false, 'Rejeter'), (true, 'Approuver')]) Padding(padding: const EdgeInsets.only(left: 8), child: TextButton(onPressed: () async {
      if (await confirm(context, '$l cette demande ?', ok ? 'Les tickets et le classement seront recalculés.' : 'La demande sera close.', l) && context.mounted) await guard(context, () => ref.send('admin_decide', {'p_id': r['id'], 'p_approve': ok}));
    }, child: Text(l)))]))])))]);
}

class _Reports extends ConsumerWidget {
  const _Reports(this.role);
  final String role;
  @override
  Widget build(BuildContext context, WidgetRef ref) => _Page('Signalements', [Read(query('admin_reports'), (context, d) => (d as List).isEmpty ? const EmptyState(Icons.check, 'Aucun signalement', '') : Card(child: Column(children: [for (final r in d.cast<Json>()) ListTile(
    title: Text('${switch (r['target_type']) { 'user' => 'Joueur', 'message' => 'Message', _ => 'Ligue' }} : ${r['evidence']}'), subtitle: Text('${r['reason']} · ${dateTime(localDate(r['created_at'] as String))}'),
    trailing: !can(role, 'moderator') ? null : PopupMenuButton<String>(onSelected: (v) async {
      final why = await askText(context, 'Motif de la décision', ok: 'Appliquer');
      if (why != null && context.mounted) await guard(context, () => ref.send('admin_resolve_report', {'p_id': r['id'], 'p_action': v, 'p_reason': why}));
    }, itemBuilder: (_) => [const PopupMenuItem(value: 'dismiss', child: Text('Classer sans suite')), if (r['target_type'] != 'user') const PopupMenuItem(value: 'hide', child: Text('Masquer le contenu')), const PopupMenuItem(value: 'suspend', child: Text('Suspendre le compte'))]))])))]);
}

// ---------------------------------------------------------------- sources et accueil
class _Sources extends ConsumerWidget {
  const _Sources(this.role);
  final String role;

  Future<void> _edit(BuildContext context, WidgetRef ref, Json s) async {
    var status = s['status'] as String;
    final quota = TextEditingController(text: '${s['daily_quota'] ?? ''}'), why = TextEditingController();
    final ok = await showDialog<bool>(context: context, builder: (c) => StatefulBuilder(builder: (c, set) => AlertDialog(title: Text(s['name'] as String), content: SizedBox(width: 460, child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('${s['licence']}. ${s['note']}', style: c.text.bodySmall), const SizedBox(height: 16),
      SegmentedButton(showSelectedIcon: false, segments: const [ButtonSegment(value: 'TEST', label: Text('Test')), ButtonSegment(value: 'APPROVED', label: Text('Approuvée')), ButtonSegment(value: 'BLOCKED', label: Text('Bloquée'))], selected: {status}, onSelectionChanged: (v) => set(() => status = v.first)),
      const SizedBox(height: 12), TextField(controller: quota, decoration: const InputDecoration(labelText: 'Appels par jour au plus', helperText: 'Vide : pas de limite connue.')),
      const SizedBox(height: 12), TextField(controller: why, decoration: const InputDecoration(labelText: 'Motif ou preuve des droits'))])),
      actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Retour')), FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Enregistrer'))])));
    if (ok == true && context.mounted) await guard(context, () => ref.send('admin_set_source', {'p_code': s['code'], 'p_status': status, 'p_daily_quota': int.tryParse(quota.text), 'p_reason': why.text.trim()}));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) => _Page('Sources de données', [Read(query('admin_sources'), (context, d) {
    final j = d as Json, test = j['allow_test'] == true;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (j['coverage'] is List) Card(child: ExpansionTile(
        title: const Text('Couverture des sports'),
        subtitle: const Text('Résultats des 7 derniers jours et calendrier sur 30 jours'),
        children: [for (final row in (j['coverage'] as List).cast<Json>()) ListTile(
          leading: Icon(switch(row['state']){'available'=> Icons.check_circle_outline,'empty'=>Icons.event_busy_outlined,_=>Icons.warning_amber_rounded}),
          title: Text(sportNames()[row['sport']] ?? row['sport'] as String),
          subtitle: Text('${row['finals']} terminés · ${row['overdue']} sans résultat après 6 h · ${row['review']} en revue · ${row['coming']} à venir · ${row['agenda']} au programme complémentaire'),
        )],
      )),
      Card(child: SwitchListTile(title: const Text('Autoriser les sources en test'), subtitle: Text(test ? 'Mode pilote. À couper avant l’ouverture au public.' : 'Mode public : seules les sources approuvées alimentent l’app.'), value: test,
        onChanged: role != 'superadmin' ? null : (v) async { if (v || await confirm(context, 'Passer en mode public ?', 'Les championnats qui dépendent d’une source en test ne seront plus mis à jour et leurs marchés se fermeront.', 'Confirmer') && context.mounted) { if (context.mounted) await guard(context, () => ref.send('admin_allow_test_sources', {'p_on': v})); } })),
      const SizedBox(height: 12),
      Card(child: SwitchListTile(title: const Text('Afficher les logos des clubs'), subtitle: const Text('Marques de tiers fournies par les sources. À couper avant une publication en store si les droits ne sont pas vérifiés.'), value: j['show_logos'] == true, onChanged: role != 'superadmin' ? null : (v) => guard(context, () => ref.send('admin_show_logos', {'p_on': v})))),
      const SizedBox(height: 12),
      Card(child: Column(children: [for (final s in (j['sources'] as List).cast<Json>()) ListTile(
        leading: Icon(switch (s['status']) { 'APPROVED' => Icons.verified_outlined, 'BLOCKED' => Icons.block, _ => Icons.science_outlined }),
        title: Text('${s['name']} · ${switch (s['status']) { 'APPROVED' => 'approuvée', 'BLOCKED' => 'bloquée', _ => 'en test' }}'),
        subtitle: Text('${s['used']}${s['daily_quota'] == null ? '' : ' / ${num0(s['daily_quota'] as int)}'} appels aujourd’hui · ${s['competitions']} championnats · ${s['links']} matchs rapprochés · ${s['last_ok'] == null ? (s['needs_key'] == true ? 'clé à configurer' : 'pas encore utilisée') : 'lue ${ago(localDate(s['last_ok'] as String))}'}\n${s['licence']}${s['last_error'] == null ? '' : '\nErreur : ${s['last_error']}'}'),
        trailing: role == 'superadmin' ? TextButton(onPressed: () => _edit(context, ref, s), child: const Text('Modifier')) : null)])),
    ]);
  })]);
}

/// Choix d'un fichier dans le navigateur : le back-office n'existe qu'en version web.
Future<(Uint8List, String)?> _pickImage() {
  final done = Completer<(Uint8List, String)?>();
  final input = web.HTMLInputElement()..type = 'file'..accept = 'image/webp,image/png,image/jpeg';
  input.addEventListener('cancel', ((web.Event _) { if (!done.isCompleted) done.complete(null); }).toJS);
  input.addEventListener('change', ((web.Event _) {
    final file = input.files?.item(0);
    if (file == null) return done.complete(null);
    final reader = web.FileReader();
    reader.addEventListener('load', ((web.Event _) => done.complete(((reader.result as JSArrayBuffer).toDart.asUint8List(), file.type))).toJS);
    reader.readAsArrayBuffer(file);
  }).toJS);
  input.click();
  return done.future;
}

/// Envoie l'image dans le stockage public « banners » et rend son adresse.
Future<String?> _uploadBanner(BuildContext context) async {
  final picked = await _pickImage();
  if (picked == null || !context.mounted) return null;
  final (bytes, type) = picked;
  if (bytes.length > 2 * 1024 * 1024) {
    toast(context, 'Image trop lourde : 2 Mo au plus.');
    return null;
  }
  final ext = switch (type) { 'image/png' => 'png', 'image/jpeg' => 'jpg', _ => 'webp' };
  final path = 'hero/${DateTime.now().toUtc().millisecondsSinceEpoch}.$ext';
  try {
    final bucket = Supabase.instance.client.storage.from('banners');
    await bucket.uploadBinary(path, bytes, fileOptions: FileOptions(contentType: type, cacheControl: '31536000'));
    return bucket.getPublicUrl(path);
  } on StorageException catch (e) {
    if (context.mounted) toast(context, 'Envoi refusé : ${e.message}');
    return null;
  }
}

const _photoKinds = {'match': 'Confrontation passée', 'player': 'Joueur', 'stadium': 'Stade ou salle'};

/// Photos des cartes d'un club, ou d'un duel précis (valable à l'aller comme au retour).
Future<void> cardPhotos(BuildContext context, {required int team, required String name, int? versus, String? versusName}) =>
    showDialog<void>(context: context, builder: (_) => _CardPhotos(team, versusName == null ? name : '$name – $versusName', versus));

class _CardPhotos extends ConsumerStatefulWidget {
  const _CardPhotos(this.team, this.title, this.versus);
  final int team;
  final String title;
  final int? versus;
  @override
  ConsumerState<_CardPhotos> createState() => _CardPhotosState();
}

class _CardPhotosState extends ConsumerState<_CardPhotos> {
  final caption = TextEditingController(), credit = TextEditingController();
  late String kind = widget.versus == null ? 'player' : 'match';
  String? url;
  bool rights = false;

  @override
  void dispose() {
    caption.dispose();
    credit.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final sent = await guard(context, () => ref.send('admin_save_card_photo', {'p_team': widget.team, 'p_versus': widget.versus, 'p_kind': kind, 'p_url': url, 'p_caption': caption.text.trim(), 'p_credit': credit.text.trim(), 'p_rights': rights}));
    if (!sent || !mounted) return;
    setState(() { url = null; rights = false; caption.clear(); });
    toast(context, 'Photo en ligne sur les cartes.');
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('Photos · ${widget.title}'),
    content: SizedBox(width: 520, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Read(query('admin_card_photos', {'p_team': widget.team, 'p_versus': widget.versus}), rows: 1, (context, d) => Column(children: [
        if ((d as List).isEmpty) Text('Aucune photo : l’affiche du sport est utilisée.', style: context.text.bodySmall),
        for (final p in d.cast<Json>()) ListTile(
          contentPadding: EdgeInsets.zero,
          leading: ClipRRect(borderRadius: BorderRadius.circular(6), child: Image.network(photoUrl(p['url'] as String), width: 84, height: 48, fit: BoxFit.cover, errorBuilder: (_, _, _) => const SizedBox(width: 84, child: Icon(Icons.broken_image_outlined)))),
          title: Text(_photoKinds[p['kind']]!), subtitle: Text([if (p['caption'] != '') p['caption'], p['credit']].join(' · ')),
          trailing: IconButton(tooltip: 'Supprimer', icon: const Icon(Icons.delete_outline), onPressed: () async {
            if (await confirm(context, 'Supprimer cette photo ?', 'Elle disparaît des cartes de match.', 'Supprimer') && context.mounted) await guard(context, () => ref.send('admin_delete_card_photo', {'p_id': p['id']}));
          }),
        ),
      ])),
      const Divider(height: 28),
      DropdownButtonFormField<String>(initialValue: kind, decoration: const InputDecoration(labelText: 'Ce que montre la photo'), items: [for (final e in _photoKinds.entries) DropdownMenuItem(value: e.key, child: Text(e.value))], onChanged: (v) => setState(() => kind = v!)),
      TextField(controller: caption, maxLength: 80, decoration: const InputDecoration(labelText: 'Légende affichée (facultatif)', hintText: 'Finale 2024')),
      TextField(controller: credit, maxLength: 200, onChanged: (_) => setState(() {}), decoration: const InputDecoration(labelText: 'Crédit : photographe, agence')),
      Row(children: [
        Expanded(child: Text(url == null ? 'WebP, PNG ou JPEG, 2 Mo au plus. Format conseillé : 1200 × 600.' : 'Photo envoyée.', style: context.text.bodySmall)),
        OutlinedButton.icon(icon: const Icon(Icons.upload_outlined), label: const Text('Choisir la photo'), onPressed: () async {
          final u = await _uploadBanner(context);
          if (u != null && mounted) setState(() => url = u);
        }),
      ]),
      CheckboxListTile(contentPadding: EdgeInsets.zero, controlAffinity: ListTileControlAffinity.leading, value: rights, onChanged: (v) => setState(() => rights = v!),
        title: const Text('Je détiens les droits de diffusion de cette photo dans PredVibe.')),
    ]))),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Fermer')),
      FilledButton(onPressed: url != null && rights && credit.text.trim().length >= 3 ? _save : null, child: const Text('Mettre en ligne')),
    ],
  );
}

/// Suivi du robot d'images et de vidéos : rien à faire, sauf couper une chaîne.
class _Media extends ConsumerWidget {
  const _Media(this.role);
  final String role;
  @override
  Widget build(BuildContext context, WidgetRef ref) => _Page('Médias automatiques', [
    Text('Toutes les 2 minutes, un robot cherche le stade et les joueurs d’une équipe parmi les photos libres, et relève les vidéos des chaînes officielles. Vos photos envoyées à la main passent toujours devant et ne sont jamais remplacées.', style: context.text.bodyMedium),
    const SizedBox(height: 16),
    Read(query('admin_robot'), (context, d) {
      final j = d as Json;
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Wrap(spacing: 12, runSpacing: 12, children: [
          for (final (label, value) in [
            ('Équipes vérifiées', '${j['checked']} / ${j['teams']}'), ('Équipes avec stade', '${j['stadiums']}'), ('Photos de joueurs', '${j['players']}'), ('Vidéos', '${j['videos']}'),
            ('Dernier passage', j['last'] == null ? 'jamais' : ago(localDate(j['last'] as String))),
          ]) Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(children: [Text(value, style: context.text.titleLarge), Text(label, style: context.text.bodySmall)]))),
        ]),
        const SectionTitle('Chaînes vidéo'),
        Card(child: Column(children: [
          for (final c in (j['channels'] as List).cast<Json>()) SwitchListTile(
            value: c['active'] as bool,
            onChanged: can(role, 'operator') ? (v) => guard(context, () => ref.send('admin_set_channel', {'p_id': c['id'], 'p_active': v})) : null,
            title: Text(c['name'] as String), subtitle: Text('${c['team'] == true ? 'Club' : 'Compétition'} · ${c['videos']} vidéo(s)'),
          ),
        ])),
      ]);
    }),
  ]);
}

/// Lien collé tel quel depuis YouTube ou TikTok : (plateforme, vidéo, adresse nettoyée), ou null.
(String, String?, String)? parseShowLink(String raw) {
  final u = Uri.tryParse(raw.trim());
  if (u == null || u.scheme != 'https') return null;
  final host = u.host.replaceFirst(RegExp(r'^(www|m)\.'), ''), path = u.pathSegments;
  if (host == 'youtu.be' || host == 'youtube.com') {
    final id = host == 'youtu.be' ? path.firstOrNull : u.queryParameters['v'] ?? (path.length > 1 && const {'live', 'shorts', 'embed'}.contains(path.first) ? path[1] : null);
    return id != null && RegExp(r'^[\w-]{11}$').hasMatch(id) ? ('youtube', id, 'https://www.youtube.com/watch?v=$id') : null;
  }
  if (host == 'tiktok.com' && path.length == 2 && path[1] == 'live' && RegExp(r'^@[\w.]{2,24}$').hasMatch(path[0])) return ('tiktok', null, 'https://www.tiktok.com/${path[0]}/live');
  return null;
}

class _Shows extends ConsumerWidget {
  const _Shows(this.role);
  final String role;

  Future<void> _add(BuildContext context, WidgetRef ref) async {
    final fr = TextEditingController(), en = TextEditingController(), link = TextEditingController();
    var start = DateTime.now(), hours = 2, rights = false;
    final ok = await showDialog<bool>(context: context, builder: (c) => StatefulBuilder(builder: (c, set) {
      final parsed = parseShowLink(link.text);
      return AlertDialog(title: const Text('Nouvelle émission'), content: SizedBox(width: 480, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: fr, maxLength: 80, onChanged: (_) => set(() {}), decoration: const InputDecoration(labelText: 'Titre en français')),
        TextField(controller: en, maxLength: 80, onChanged: (_) => set(() {}), decoration: const InputDecoration(labelText: 'Titre en anglais')),
        TextField(controller: link, onChanged: (_) => set(() {}), decoration: InputDecoration(
          labelText: 'Lien du direct', hintText: 'https://www.youtube.com/live/… ou https://www.tiktok.com/@compte/live',
          helperText: parsed == null ? null : parsed.$1 == 'youtube' ? 'YouTube : le direct se lira dans PredVibe.' : 'TikTok : la carte ouvrira TikTok, qui n’offre pas de lecteur pour ses directs.', helperMaxLines: 2,
          errorText: link.text.isNotEmpty && parsed == null ? 'Lien YouTube ou direct TikTok non reconnu.' : null)),
        const SizedBox(height: 8),
        ListTile(contentPadding: EdgeInsets.zero, title: const Text('Début'), subtitle: Text(dateTime(start)), trailing: const Icon(Icons.edit_calendar_outlined), onTap: () async {
          final d = await showDatePicker(context: c, initialDate: start, firstDate: DateTime.now().subtract(const Duration(days: 1)), lastDate: DateTime.now().add(const Duration(days: 180)));
          if (d == null || !c.mounted) return;
          final h = await showTimePicker(context: c, initialTime: TimeOfDay.fromDateTime(start));
          if (h != null) set(() => start = DateTime(d.year, d.month, d.day, h.hour, h.minute));
        }),
        DropdownButtonFormField<int>(initialValue: hours, decoration: const InputDecoration(labelText: 'Durée maximale'), items: [for (final h in const [1, 2, 3, 4, 6, 12]) DropdownMenuItem(value: h, child: Text('$h h'))], onChanged: (v) => set(() => hours = v!)),
        CheckboxListTile(contentPadding: EdgeInsets.zero, controlAffinity: ListTileControlAffinity.leading, value: rights, onChanged: (v) => set(() => rights = v!), title: const Text('L’émission ne montre aucune image de match sans droits de diffusion et ne promeut aucun pari.')),
      ]))),
        actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Retour')), FilledButton(onPressed: rights && parsed != null && fr.text.trim().length > 2 && en.text.trim().length > 2 ? () => Navigator.pop(c, true) : null, child: const Text('Programmer'))]);
    }));
    final parsed = parseShowLink(link.text);
    if (ok != true || parsed == null || !context.mounted) return;
    await guard(context, () => ref.send('admin_save_show', {'p': {'title_fr': fr.text.trim(), 'title_en': en.text.trim(), 'platform': parsed.$1, 'video': parsed.$2, 'link': parsed.$3, 'rights': rights,
      'starts_at': start.toUtc().toIso8601String(), 'ends_at': start.add(Duration(hours: hours)).toUtc().toIso8601String()}}));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) => _Page('Émissions en direct', [
    Row(children: [
      Expanded(child: Text('L’émission apparaît en tête de l’accueil 24 heures avant, passe « En direct » à l’heure dite et disparaît à la fin. Créez d’abord le direct dans YouTube, puis collez son lien ici.', style: context.text.bodyMedium)),
      const SizedBox(width: 16),
      if (can(role, 'operator')) FilledButton.icon(onPressed: () => _add(context, ref), icon: const Icon(Icons.add), label: const Text('Émission')),
    ]),
    const SizedBox(height: 16),
    Read(query('admin_live_shows'), (context, d) {
      final l = (d as List).cast<Json>(), now = DateTime.now();
      if (l.isEmpty) return const EmptyState(Icons.live_tv, 'Aucune émission', 'Les émissions programmées et passées apparaissent ici.');
      return Card(child: Column(children: [for (final s in l) Builder(builder: (context) {
        final start = localDate(s['starts_at'] as String), over = !localDate(s['ends_at'] as String).isAfter(now), live = !over && !start.isAfter(now);
        return ListTile(
          leading: Icon(live ? Icons.sensors : Icons.live_tv, color: live ? const Color(0xFFE5484D) : null),
          title: Text(s['title_fr'] as String), subtitle: Text('${s['platform'] == 'youtube' ? 'YouTube' : 'TikTok'} · ${dateTime(start)} · ${over ? 'terminée' : live ? 'en direct' : 'à venir'}'),
          trailing: over || !can(role, 'operator') ? null : TextButton(onPressed: () => guard(context, () => ref.send('admin_end_show', {'p_id': s['id']})), child: Text(live ? 'Terminer' : 'Annuler')),
        );
      })]));
    }),
  ]);
}

const _placements = {'sidebar': 'Panneau de droite (ordinateur)', 'squad': 'Page d’une ligue', 'home': 'Accueil', 'match': 'Page match, onglet Infos', 'trends': 'Tendances'};

class _Ads extends ConsumerWidget {
  const _Ads(this.role);
  final String role;

  Future<void> _add(BuildContext context, WidgetRef ref) async {
    final f = {for (final k in const ['advertiser', 'title_fr', 'title_en', 'body_fr', 'body_en', 'link', 'max_views', 'countries', 'cities', 'teams', 'squads']) k: TextEditingController()};
    final sports = <String>{};
    var placement = 'home', days = 7, weight = 1, gambling = false, licensed = false;
    String? image;
    final ok = await showDialog<bool>(context: context, builder: (c) => StatefulBuilder(builder: (c, set) => AlertDialog(title: const Text('Nouvelle publicité'), content: SizedBox(width: 480, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
      for (final (k, l, n) in const [('advertiser', 'Annonceur', 60), ('title_fr', 'Titre en français', 60), ('title_en', 'Titre en anglais', 60), ('body_fr', 'Texte en français (facultatif)', 120), ('body_en', 'Texte en anglais (facultatif)', 120), ('link', 'Adresse ouverte au toucher (https://…)', 500)])
        TextField(controller: f[k], maxLength: n, decoration: InputDecoration(labelText: l)),
      TextField(controller: f['max_views'], keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Nombre d’affichages au plus (facultatif)')),
      const SizedBox(height: 12),
      Align(alignment: Alignment.centerLeft, child: Text('Cible (facultatif : vide = tout le monde)', style: Theme.of(c).textTheme.titleSmall)),
      TextField(controller: f['countries'], onChanged: (_) => set(() {}), decoration: const InputDecoration(labelText: 'Pays', hintText: 'CM, CI, SN')),
      TextField(controller: f['cities'], decoration: const InputDecoration(labelText: 'Villes', hintText: 'Douala, Yaoundé')),
      TextField(controller: f['teams'], decoration: const InputDecoration(labelText: 'Équipes (noms exacts)', hintText: 'Real Madrid, Coton Sport')),
      TextField(controller: f['squads'], decoration: const InputDecoration(labelText: 'Ligues (noms exacts)')),
      Read(query('list_sports'), rows: 0, (context, d) => Wrap(spacing: 6, children: [for (final (code, name) in sportChoices(d as List)) FilterChip(label: Text(name), selected: sports.contains(code), onSelected: (v) => set(() => v ? sports.add(code) : sports.remove(code)))])),
      Text('Pays et villes : ceux que les joueurs ont déclarés. Sports, équipes, ligues : le match ou la ligue affichés, ou les habitudes des joueurs qui l’ont accepté.', style: Theme.of(c).textTheme.bodySmall),
      const SizedBox(height: 8),
      DropdownButtonFormField<String>(initialValue: placement, decoration: const InputDecoration(labelText: 'Emplacement'), items: [for (final e in _placements.entries) DropdownMenuItem(value: e.key, child: Text(e.value))], onChanged: (v) => set(() => placement = v!)),
      DropdownButtonFormField<int>(initialValue: days, decoration: const InputDecoration(labelText: 'Durée'), items: const [DropdownMenuItem(value: 1, child: Text('1 jour')), DropdownMenuItem(value: 7, child: Text('1 semaine')), DropdownMenuItem(value: 30, child: Text('30 jours')), DropdownMenuItem(value: 90, child: Text('90 jours'))], onChanged: (v) => set(() => days = v!)),
      DropdownButtonFormField<int>(initialValue: weight, decoration: const InputDecoration(labelText: 'Fréquence par rapport aux autres'), items: const [DropdownMenuItem(value: 1, child: Text('Normale')), DropdownMenuItem(value: 3, child: Text('Élevée')), DropdownMenuItem(value: 10, child: Text('Très élevée'))], onChanged: (v) => set(() => weight = v!)),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(child: Text(image == null ? 'Image facultative, 1200 × 600, 2 Mo au plus.' : 'Image envoyée.', style: Theme.of(c).textTheme.bodySmall)),
        OutlinedButton.icon(icon: const Icon(Icons.upload_outlined), label: const Text('Image'), onPressed: () async {
          final url = await _uploadBanner(c);
          if (url != null) set(() => image = url);
        }),
      ]),
      SwitchListTile(contentPadding: EdgeInsets.zero, value: gambling, onChanged: (v) => set(() => gambling = v), title: const Text('Paris ou jeux d’argent'),
        subtitle: const Text('Affichée avec « 18+ · Jouer comporte des risques », jamais pendant une pause ni aux joueurs qui les masquent. Ciblez au moins un pays.')),
      if (gambling) CheckboxListTile(contentPadding: EdgeInsets.zero, controlAffinity: ListTileControlAffinity.leading, value: licensed, onChanged: (v) => set(() => licensed = v!), title: const Text('L’annonceur est agréé dans chaque pays ciblé.')),
    ]))),
      actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Retour')), FilledButton(onPressed: !gambling || licensed && f['countries']!.text.trim().isNotEmpty ? () => Navigator.pop(c, true) : null, child: const Text('Enregistrer'))])));
    if (ok != true || !context.mounted) return;
    final now = DateTime.now().toUtc();
    await guard(context, () => ref.send('admin_save_ad', {'p': {for (final e in f.entries) if (!const {'max_views', 'countries', 'cities', 'teams', 'squads'}.contains(e.key)) e.key: e.value.text.trim(),
      'target': {for (final k in const ['countries', 'cities', 'teams', 'squads']) k: [for (final x in f[k]!.text.split(',')) if (x.trim().isNotEmpty) x.trim()], 'sports': sports.toList()},
      'max_views': int.tryParse(f['max_views']!.text.trim()), 'placement': placement, 'weight': weight, 'image': image, 'gambling': gambling, 'licensed': licensed,
      'starts_at': now.toIso8601String(), 'ends_at': now.add(Duration(days: days)).toIso8601String()}}));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) => _Page('Publicité', [
    Read(query('admin_ads'), (context, d) {
      final j = d as Json, on = j['enabled'] == true, ads = (j['ads'] as List).cast<Json>();
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Card(child: SwitchListTile(
          value: on,
          title: Text(on ? 'Publicités affichées aux joueurs' : 'Publicités éteintes'),
          subtitle: const Text('Avant d’allumer : mettez à jour la page Confidentialité du site. Aucune annonce près des pronostics, ni pour un joueur en pause. Seul un superadmin peut changer ce réglage.'),
          onChanged: role != 'superadmin' ? null : (v) async {
            if (!v || await confirm(context, 'Afficher les publicités ?', 'Les annonces actives apparaissent tout de suite dans l’app.', 'Afficher') && context.mounted) await guard(context, () => ref.send('admin_switch_ads', {'p_on': v}));
          },
        )),
        const SizedBox(height: 12),
        if (can(role, 'operator')) Align(alignment: Alignment.centerRight, child: FilledButton.icon(onPressed: () => _add(context, ref), icon: const Icon(Icons.add), label: const Text('Publicité'))),
        if (ads.isEmpty) const EmptyState(Icons.ads_click, 'Aucune publicité', 'Préparez une annonce à tout moment : elle reste invisible tant que l’interrupteur est éteint.'),
        for (final a in ads) Card(child: ListTile(
          title: Text('${a['gambling'] == true ? '18+ · ' : ''}${a['advertiser']} · ${a['title_fr']}'),
          subtitle: Text('${[for (final k in const ['countries', 'cities', 'sports', 'team_names', 'squad_names']) ...(a[k] as List? ?? const [])].join(', ').replaceFirst(RegExp(r'^$'), 'Tout le monde')} · ${_placements[a['placement']]} · jusqu’au ${dateTime(localDate(a['ends_at'] as String))} · ${a['views']} affichage(s) · ${a['clicks']} clic(s)${a['active'] == true ? '' : ' · arrêtée'}'),
          trailing: a['active'] == true && can(role, 'operator') ? TextButton(onPressed: () => guard(context, () => ref.send('admin_stop_ad', {'p_id': a['id']})), child: const Text('Arrêter')) : null,
        )),
      ]);
    }),
  ]);
}

class _HeroAdmin extends ConsumerWidget {
  const _HeroAdmin(this.role);
  final String role;

  Future<void> _custom(BuildContext context, WidgetRef ref) async {
    final f = {for (final k in const ['title_fr', 'title_en', 'subtitle_fr', 'subtitle_en', 'reason']) k: TextEditingController()};
    var asset = 'brand', route = '/matches', hours = 24;
    String? image;
    final ok = await showDialog<bool>(context: context, builder: (c) => StatefulBuilder(builder: (c, set) => AlertDialog(title: const Text('Carte éditoriale'), content: SizedBox(width: 480, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
      for (final (k, l, n) in const [('title_fr', 'Titre en français', 60), ('title_en', 'Titre en anglais', 60), ('subtitle_fr', 'Sous-titre en français', 90), ('subtitle_en', 'Sous-titre en anglais', 90)]) TextField(controller: f[k], maxLength: n, decoration: InputDecoration(labelText: l)),
      DropdownButtonFormField<String>(initialValue: asset, decoration: const InputDecoration(labelText: 'Visuel'), items: [for (final (k, l) in const [('brand', 'PredVibe'), ('football', 'Football'), ('basketball', 'Basketball'), ('rugby', 'Rugby'), ('handball', 'Handball'), ('volleyball', 'Volley-ball'), ('hockey', 'Hockey'), ('nfl', 'Football américain'), ('baseball', 'Baseball')]) DropdownMenuItem(value: k, child: Text(l))], onChanged: (v) => set(() => asset = v!)), const SizedBox(height: 12),
      DropdownButtonFormField<String>(initialValue: route, decoration: const InputDecoration(labelText: 'Ouvre'), items: [for (final (k, l) in const [('/matches', 'Les matchs'), ('/rank', 'VibeRank'), ('/squads', 'Les ligues'), ('/create-squad', 'La création de ligue'), ('/profile', 'Le profil')]) DropdownMenuItem(value: k, child: Text(l))], onChanged: (v) => set(() => route = v!)), const SizedBox(height: 12),
      DropdownButtonFormField<int>(initialValue: hours, decoration: const InputDecoration(labelText: 'Durée'), items: const [DropdownMenuItem(value: 24, child: Text('1 jour')), DropdownMenuItem(value: 72, child: Text('3 jours')), DropdownMenuItem(value: 168, child: Text('1 semaine')), DropdownMenuItem(value: 720, child: Text('30 jours'))], onChanged: (v) => set(() => hours = v!)), const SizedBox(height: 12),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(child: Text(image == null ? 'Image de fond : aucune, le visuel ci-dessus est utilisé.' : 'Image de fond envoyée.', style: Theme.of(c).textTheme.bodySmall)),
        if (image != null) TextButton(onPressed: () => set(() => image = null), child: const Text('Retirer')),
        OutlinedButton.icon(icon: const Icon(Icons.upload_outlined), label: const Text('Image'), onPressed: () async {
          final url = await _uploadBanner(c);
          if (url != null) set(() => image = url);
        }),
      ]),
      Text('WebP, PNG ou JPEG, 2 Mo au plus. Format conseillé : 1200 × 600.', style: Theme.of(c).textTheme.bodySmall),
      TextField(controller: f['reason'], decoration: const InputDecoration(labelText: 'Motif'))]))),
      actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Retour')), FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Publier'))])));
    if (ok == true && context.mounted) await guard(context, () => ref.send('admin_hero_override', {'p_kind': 'custom', 'p_fixture': null, 'p_hours': hours, 'p_reason': f['reason']!.text, 'p_custom': {for (final k in const ['title_fr', 'title_en', 'subtitle_fr', 'subtitle_en']) k: f[k]!.text, 'asset': asset, 'route': route, 'image_url': ?image}}));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) => _Page('À la une', [
    Row(children: [Expanded(child: Text('Les cartes sont choisies automatiquement : importance du championnat, proximité, favoris du joueur, visuel, fraîcheur. Pour épingler ou retirer un match, passe par l’onglet Matchs.', style: context.text.bodyMedium)), const SizedBox(width: 16),
      if (can(role, 'operator')) FilledButton.icon(onPressed: () => _custom(context, ref), icon: const Icon(Icons.add), label: const Text('Carte'))]),
    const SizedBox(height: 16),
    Read(query('admin_hero'), (context, d) {
      final j = d as Json, o = (j['overrides'] as List).cast<Json>();
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        // Aperçu non cliquable : les routes de l'app joueur n'existent pas ici.
        IgnorePointer(child: SizedBox(width: 390, child: HeroCarousel((j['cards'] as List).cast<Json>()))),
        const SectionTitle('Interventions en cours'),
        if (o.isEmpty) Text('Aucune : sélection entièrement automatique.', style: context.text.bodySmall)
        else Card(child: Column(children: [for (final x in o) ListTile(leading: Icon(switch (x['kind']) { 'pin' => Icons.push_pin_outlined, 'hide' => Icons.visibility_off_outlined, _ => Icons.campaign_outlined }), title: Text('${switch (x['kind']) { 'pin' => 'Épinglé', 'hide' => 'Retiré', _ => 'Carte' }} : ${x['match'] ?? x['title_fr']}'),
          subtitle: Text('${x['reason']} · jusqu’au ${dateTime(localDate(x['valid_until'] as String))}'), trailing: can(role, 'operator') ? IconButton(tooltip: 'Annuler', icon: const Icon(Icons.close), onPressed: () => guard(context, () => ref.send('admin_hero_remove', {'p_id': x['id']}))) : null)])),
      ]);
    }),
  ]);
}

// ---------------------------------------------------------------- joueurs
class _Players extends ConsumerStatefulWidget {
  const _Players(this.role);
  final String role;
  @override
  ConsumerState<_Players> createState() => _PlayersState();
}

class _PlayersState extends ConsumerState<_Players> {
  String filter = 'all', search = '';
  int page = 0;
  String? open;

  @override
  Widget build(BuildContext context) {
    if (open != null) return _Player(open!, widget.role, () => setState(() => open = null));
    return _Page('Joueurs', [
      Row(children: [
        SegmentedButton(showSelectedIcon: false, segments: const [ButtonSegment(value: 'all', label: Text('Tous')), ButtonSegment(value: 'suspended', label: Text('Suspendus')), ButtonSegment(value: 'paused', label: Text('En pause')), ButtonSegment(value: 'negative', label: Text('Solde négatif')), ButtonSegment(value: 'staff', label: Text('Équipe'))], selected: {filter}, onSelectionChanged: (v) => setState(() { filter = v.first; page = 0; })),
        const SizedBox(width: 16), Expanded(child: TextField(onSubmitted: (v) => setState(() { search = v; page = 0; }), decoration: const InputDecoration(hintText: 'Début du pseudo, puis Entrée')))]),
      const SizedBox(height: 16),
      Read(query('admin_players', {'p_search': search, 'p_filter': filter, 'p_page': page}), (context, d) {
        final rows = ((d as Json)['rows'] as List).cast<Json>(), total = d['total'] as int;
        if (rows.isEmpty) return const EmptyState(Icons.search_off, 'Aucun joueur', 'Aucun compte ne correspond.');
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Card(child: Column(children: [for (final u in rows) ListTile(
            leading: Avatar(u['pseudo'] as String), title: Text('${u['pseudo']}${u['status'] == 'suspended' ? ' · suspendu' : ''}${u['staff'] == null ? '' : ' · ${u['staff']}'}'),
            subtitle: Text('${vc(u['balance'] as int)} · ${num0(u['xp'] as int)} XP · ${u['tickets']} tickets · ${countryName(u['country'] as String?)}${u['city'] == null ? '' : ' · ${u['city']}'} · inscrit le ${dayMonth(localDate(u['created_at'] as String))}${u['reports'] == 0 ? '' : ' · ${u['reports']} signalement(s)'}'),
            trailing: const Icon(Icons.chevron_right), onTap: () => setState(() => open = u['id'] as String))])),
          const SizedBox(height: 12),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            IconButton(tooltip: 'Page précédente', icon: const Icon(Icons.chevron_left), onPressed: page == 0 ? null : () => setState(() => page--)),
            Text('${page * 50 + 1} à ${page * 50 + rows.length} sur ${num0(total)}'),
            IconButton(tooltip: 'Page suivante', icon: const Icon(Icons.chevron_right), onPressed: (page + 1) * 50 >= total ? null : () => setState(() => page++))]),
        ]);
      }),
    ]);
  }
}

class _Player extends ConsumerWidget {
  const _Player(this.id, this.role, this.back);
  final String id, role;
  final VoidCallback back;

  Future<void> _do(BuildContext context, WidgetRef ref, Json u, String v) async {
    if (v.startsWith('role:')) {
      final r = v.substring(5);
      if (await confirm(context, r.isEmpty ? 'Retirer le rôle de ${u['pseudo']} ?' : 'Donner le rôle $r à ${u['pseudo']} ?', 'Le changement est immédiat et journalisé.', 'Confirmer') && context.mounted) await guard(context, () => ref.send('admin_set_role', {'p_user': id, 'p_role': r.isEmpty ? null : r}));
      return;
    }
    int? delta;
    if (v == 'ledger') {
      delta = int.tryParse(await askText(context, 'Ajuster le solde', help: role == 'superadmin' ? 'Montant signé en VC, par exemple 5000 ou -500. Appliqué tout de suite.' : 'Montant signé en VC, par exemple -500. Un validateur différent devra approuver.', ok: 'Suivant') ?? '');
      if (delta == null || !context.mounted) return;
    }
    if (v == 'delete' && !await confirm(context, 'Supprimer ${u['pseudo']} ?', 'Compte, jetons, XP et historique seront effacés, sans retour possible.', 'Continuer')) return;
    if (!context.mounted) return;
    final why = await askText(context, 'Motif', help: 'Conservé dans le journal d’audit.', ok: 'Appliquer');
    if (why == null || !context.mounted) return;
    final ok = await guard(context, () async => switch (v) {
      'ledger' => await ref.send('admin_request', {'p_kind': 'ledger', 'p_reason': why, 'p_payload': {'user': id, 'delta': delta}}),
      'pseudo' => await ref.send('admin_reset_pseudo', {'p_user': id, 'p_reason': why}),
      'delete' => await ref.send('admin_delete_player', {'p_user': id, 'p_pseudo': u['pseudo'], 'p_reason': why}),
      _ => await ref.send('admin_set_user_status', {'p_user': id, 'p_status': v, 'p_reason': why}),
    });
    if (ok && v == 'delete') back();
    if (ok && v == 'ledger' && context.mounted) toast(context, role == 'superadmin' ? 'Solde ajusté.' : 'Demande transmise au validateur.');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) => _Page('Fiche joueur', [
    Align(alignment: Alignment.centerLeft, child: TextButton.icon(onPressed: back, icon: const Icon(Icons.arrow_back), label: const Text('Tous les joueurs'))),
    Read(query('admin_player', {'p_user': id}), (context, d) {
      final u = d as Json, k = u['picks'] as Json, t = context.text, active = u['status'] == 'active', gap = u['balance'] != u['ledger_sum'];
      Widget block(String title, List<Widget> l) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [SectionTitle(title), if (l.isEmpty) Text('Rien à afficher.', style: t.bodySmall) else Card(child: Column(children: l))]);
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [Avatar(u['pseudo'] as String, size: 64), const SizedBox(width: 16), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${u['pseudo']}${active ? '' : ' (suspendu)'}', style: t.headlineSmall), Text('${u['grade']}, niveau ${u['level']} · ${countryName(u['country'] as String?)}${u['city'] == null ? '' : ' · ${u['city']}'} · inscrit le ${dateTime(localDate(u['created_at'] as String))}${u['staff'] == null ? '' : ' · ${u['staff']}'}', style: t.bodySmall)]))]),
        const SizedBox(height: 16),
        if (gap) NoticeBar(Icons.warning_amber, 'Solde affiché ${vc(u['balance'] as int)}, registre ${vc(u['ledger_sum'] as int)}.'),
        Wrap(spacing: 8, runSpacing: 8, children: [
          if (can(role, 'moderator') && u['staff'] != 'superadmin') OutlinedButton(onPressed: () => _do(context, ref, u, active ? 'suspended' : 'active'), child: Text(active ? 'Suspendre' : 'Rétablir')),
          if (can(role, 'moderator')) OutlinedButton(onPressed: () => _do(context, ref, u, 'pseudo'), child: const Text('Réinitialiser le pseudo')),
          if (can(role, 'operator')) OutlinedButton(onPressed: () => _do(context, ref, u, 'ledger'), child: const Text('Ajuster le solde')),
          if (role == 'superadmin') PopupMenuButton<String>(onSelected: (v) => _do(context, ref, u, v), itemBuilder: (_) => [for (final r in const ['support', 'moderator', 'operator', 'validator', 'superadmin', '']) PopupMenuItem(value: 'role:$r', child: Text(r.isEmpty ? 'Aucun rôle' : r))],
            child: IgnorePointer(child: OutlinedButton(onPressed: () {}, child: const Text('Rôle')))),
          if (role == 'superadmin' && u['staff'] == null) OutlinedButton(onPressed: () => _do(context, ref, u, 'delete'), child: Text('Supprimer', style: TextStyle(color: context.pv.bad))),
        ]),
        const SizedBox(height: 16),
        Wrap(spacing: 12, runSpacing: 12, children: [for (final (v, l) in [(vc(u['balance'] as int), 'Solde'), ('${num0(u['xp'] as int)} XP', 'Expérience'), ('${k['points']}', 'Points VibeRank'), (percent(k['hits'] as int, k['played'] as int), 'Précision'), (vc(u['daily_limit'] as int), 'Limite par jour'), (u['paused_until'] == null ? 'Non' : dayMonth(localDate(u['paused_until'] as String)), 'Pause')])
          SizedBox(width: 150, child: Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(v, style: t.titleMedium), Text(l, style: t.bodySmall)]))))]),
        const SectionTitle('Trophées'),
        Wrap(spacing: 12, children: [for (final c in trophyCodes) TrophyIcon(c, earned: (u['trophies'] as List).contains(c), size: 56)]),
        block('Signalements reçus', [for (final r in (u['reports'] as List).cast<Json>()) ListTile(dense: true, title: Text(r['reason'] as String), subtitle: Text('${dateTime(localDate(r['created_at'] as String))} · ${switch (r['status']) { 'open' => 'ouvert', 'dismissed' => 'classé', _ => 'traité' }}'))]),
        block('Ligues', [for (final q in (u['squads'] as List).cast<Json>()) ListTile(dense: true, title: Text(q['name'] as String), subtitle: Text(q['banned'] == true ? 'exclu' : switch (q['role']) { 'owner' => 'créateur', 'admin' => 'co-admin', _ => 'membre' }))]),
        block('Derniers tickets', [for (final k in (u['tickets'] as List).cast<Json>()) ListTile(dense: true, title: Text((k['selections'] as List).cast<Json>().map((s) => '${s['home']} – ${s['away']} : ${selectionName(s['key'] as String, s['home'] as String, s['away'] as String)}').join('\n')), subtitle: Text('${dateTime(localDate(k['created_at'] as String))} · ${ticketStatus(context, k['status'] as String).$2}'), trailing: Text('${vc(k['stake'] as int)} → ${vc(k['payout'] as int)}'))]),
        block('Derniers mouvements', [for (final l in (u['ledger'] as List).cast<Json>()) ListTile(dense: true, title: Text(ledgerName(l['kind'] as String)), subtitle: Text(dateTime(localDate(l['created_at'] as String))), trailing: Text(signedVc(l['delta'] as int)))]),
      ]);
    }),
  ]);
}

class _Squads extends ConsumerStatefulWidget {
  const _Squads(this.role);
  final String role;
  @override
  ConsumerState<_Squads> createState() => _SquadsState();
}

class _SquadsState extends ConsumerState<_Squads> {
  String filter = 'live', search = '';
  Future<void> _cup() async {
    final name = await askText(context, 'Nouvelle coupe', label: 'Nom', ok: 'Suivant');
    if (name == null || !mounted) return;
    final zone = await showDialog<String>(context: context, builder: (c) => SimpleDialog(title: const Text('Zone'), children: [
      for (final (k, l) in const [('', 'Ouverte à tous'), ('city', 'Ville de l’administrateur'), ('country', 'Pays de l’administrateur'), ('continent', 'Continent de l’administrateur')])
        SimpleDialogOption(onPressed: () => Navigator.pop(c, k), child: Text(l)),
    ]));
    if (zone == null || !mounted) return;
    final why = await askText(context, 'Motif', help: 'Conservé dans le journal d’audit. La zone est figée sur ta résidence actuelle.', ok: 'Créer');
    if (why == null || !mounted) return;
    await guard(context, () => ref.send('admin_create_cup', {'p_name': name, 'p_capacity': 8, 'p_zone': zone, 'p_reason': why}));
  }

  @override
  Widget build(BuildContext context) => _Page('Ligues des joueurs', [
    if (can(widget.role, 'operator')) Align(alignment: Alignment.centerLeft, child: FilledButton.icon(onPressed: _cup, icon: const Icon(Icons.emoji_events_outlined), label: const Text('Créer une coupe'))),
    if (can(widget.role, 'operator')) const SizedBox(height: 12),
    Row(children: [SegmentedButton(showSelectedIcon: false, segments: const [ButtonSegment(value: 'live', label: Text('Ouvertes')), ButtonSegment(value: 'closed', label: Text('Terminées'))], selected: {filter}, onSelectionChanged: (v) => setState(() => filter = v.first)),
      const SizedBox(width: 16), Expanded(child: TextField(onSubmitted: (v) => setState(() => search = v), decoration: const InputDecoration(hintText: 'Nom, puis Entrée')))]),
    const SizedBox(height: 16),
    Read(query('admin_squads', {'p_search': search, 'p_filter': filter}), (context, d) => (d as List).isEmpty ? const EmptyState(Icons.groups_outlined, 'Aucune ligue', '') : Card(child: Column(children: [for (final s in d.cast<Json>()) ListTile(
      leading: Crest(s['name'] as String), title: Text(s['name'] as String),
      subtitle: Text('${switch (s['kind']) { 'duel' => 'Duel', 'cup' => 'Coupe', _ => 'Ligue' }} ${s['visibility'] == 'public' ? 'publique' : 'privée'} · ${s['members']}/${s['capacity']} · par ${s['owner'] ?? 'compte supprimé'}${s['zone_kind'] == null ? '' : ' · ${zoneName(s)}'} · jusqu’au ${dayMonth(localDate(s['ends_at'] as String))}${s['reports'] == 0 ? '' : ' · ${s['reports']} signalement(s)'}'),
      trailing: filter != 'live' || !can(widget.role, 'moderator') ? null : PopupMenuButton<String>(tooltip: 'Actions', onSelected: (v) async {
        final why = await askText(context, v == 'close' ? 'Fermer ${s['name']}' : 'Renommer ${s['name']}', label: 'Motif', help: v == 'close' ? 'Les membres seront prévenus. Une ligue fermée ne rouvre pas.' : 'Le nom et la description seront remplacés par un texte neutre.', ok: 'Appliquer');
        if (why != null && context.mounted) await guard(context, () => ref.send('admin_squad_action', {'p_squad': s['id'], 'p_action': v, 'p_reason': why}));
      }, itemBuilder: (_) => const [PopupMenuItem(value: 'rename', child: Text('Neutraliser le nom')), PopupMenuItem(value: 'close', child: Text('Fermer la ligue'))]))]))),
  ]);
}

// ---------------------------------------------------------------- communication
const _tones = {'info': 'Information', 'event': 'Événement', 'alert': 'Alerte'};
const _routes = {'': 'Rien', '/matches': 'Les matchs', '/rank': 'VibeRank', '/squads': 'Les ligues', '/challenges': 'Les défis', '/create-squad': 'La création de ligue', '/profile': 'Le profil', '/notifications': 'Les notifications'};

class _Announcements extends ConsumerWidget {
  const _Announcements(this.role);
  final String role;

  Future<void> _edit(BuildContext context, WidgetRef ref, [Json? a]) async {
    final fr = TextEditingController(text: a?['text_fr'] as String?), en = TextEditingController(text: a?['text_en'] as String?);
    var tone = a?['tone'] as String? ?? 'event', route = a?['route'] as String? ?? '';
    var start = a == null ? DateTime.now() : localDate(a['starts_at'] as String), end = a == null ? DateTime.now().add(const Duration(days: 3)) : localDate(a['ends_at'] as String);
    Future<DateTime?> when(BuildContext c, DateTime v) async {
      final d = await showDatePicker(context: c, initialDate: v, firstDate: DateTime.now().subtract(const Duration(days: 1)), lastDate: DateTime.now().add(const Duration(days: 365)));
      if (d == null || !c.mounted) return null;
      final h = await showTimePicker(context: c, initialTime: TimeOfDay.fromDateTime(v));
      return h == null ? null : DateTime(d.year, d.month, d.day, h.hour, h.minute);
    }
    final ok = await showDialog<bool>(context: context, builder: (c) => StatefulBuilder(builder: (c, set) => AlertDialog(
      title: Text(a == null ? 'Nouveau bandeau' : 'Modifier le bandeau'),
      content: SizedBox(width: 480, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: fr, maxLength: 140, decoration: const InputDecoration(labelText: 'Texte en français')),
        TextField(controller: en, maxLength: 140, decoration: const InputDecoration(labelText: 'Texte en anglais')),
        DropdownButtonFormField<String>(initialValue: tone, decoration: const InputDecoration(labelText: 'Type'), items: [for (final e in _tones.entries) DropdownMenuItem(value: e.key, child: Text(e.value))], onChanged: (v) => set(() => tone = v!)),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(initialValue: route, decoration: const InputDecoration(labelText: 'Ouvre au toucher'), items: [for (final e in _routes.entries) DropdownMenuItem(value: e.key, child: Text(e.value))], onChanged: (v) => set(() => route = v!)),
        const SizedBox(height: 8),
        ListTile(contentPadding: EdgeInsets.zero, title: const Text('Début'), subtitle: Text(dateTime(start)), trailing: const Icon(Icons.edit_calendar_outlined), onTap: () async { final v = await when(c, start); if (v != null) set(() => start = v); }),
        ListTile(contentPadding: EdgeInsets.zero, title: const Text('Fin'), subtitle: Text(dateTime(end)), trailing: const Icon(Icons.edit_calendar_outlined), onTap: () async { final v = await when(c, end); if (v != null) set(() => end = v); }),
      ]))),
      actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Retour')), FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Publier'))])));
    if (ok != true || !context.mounted) return;
    if (!end.isAfter(start)) return toast(context, 'La fin doit suivre le début.');
    await guard(context, () => ref.send('admin_save_announcement', {'p': {'id': ?a?['id'], 'text_fr': fr.text, 'text_en': en.text, 'tone': tone, 'route': route,
      'starts_at': start.toUtc().toIso8601String(), 'ends_at': end.toUtc().toIso8601String()}}));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) => _Page('Communication', [
    Row(children: [
      Expanded(child: Text('Bandeaux en haut de l’accueil, pour un événement, une annonce ou une alerte. Plusieurs bandeaux actifs défilent l’un après l’autre. Les bannières en image se créent dans l’onglet À la une, bouton Carte.', style: context.text.bodyMedium)),
      const SizedBox(width: 16),
      if (can(role, 'operator')) FilledButton.icon(onPressed: () => _edit(context, ref), icon: const Icon(Icons.add), label: const Text('Bandeau')),
    ]),
    const SizedBox(height: 16),
    Read(query('admin_announcements'), (context, d) {
      final l = (d as List).cast<Json>();
      if (l.isEmpty) return const EmptyState(Icons.campaign_outlined, 'Aucun bandeau', 'Les bandeaux des 30 derniers jours apparaissent ici.');
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        IgnorePointer(child: SizedBox(width: 390, child: AnnouncementBar([for (final a in l) if (a['live'] == true) a]))),
        const SizedBox(height: 16),
        Card(child: Column(children: [for (final a in l) ListTile(
          leading: Icon(a['live'] == true ? Icons.circle : Icons.schedule, size: 14, color: a['live'] == true ? context.pv.good : context.pv.muted),
          title: Text(a['text_fr'] as String),
          subtitle: Text('${_tones[a['tone']]} · du ${dateTime(localDate(a['starts_at'] as String))} au ${dateTime(localDate(a['ends_at'] as String))}${a['route'] == null ? '' : ' · ouvre ${_routes[a['route']]}'}'),
          trailing: !can(role, 'operator') ? null : Row(mainAxisSize: MainAxisSize.min, children: [
            IconButton(tooltip: 'Modifier', icon: const Icon(Icons.edit_outlined), onPressed: () => _edit(context, ref, a)),
            IconButton(tooltip: 'Supprimer', icon: const Icon(Icons.delete_outline), onPressed: () async {
              if (await confirm(context, 'Supprimer ce bandeau ?', 'Il disparaît aussitôt de l’app.', 'Supprimer') && context.mounted) {
                await guard(context, () => ref.send('admin_delete_announcement', {'p_id': a['id']}));
              }
            }),
          ]),
        )])),
      ]);
    }),
  ]);
}

// ---------------------------------------------------------------- défis officiels et VibePredict
const _officialKinds = {'event': 'Événement (score de chaque match)', 'predict': 'VibePredict (questions)', 'lms': 'Last Man Standing', 'perfect': 'Perfect Score', 'multisport': 'MultiSport Challenge'};

class _ChallengesAdmin extends ConsumerWidget {
  const _ChallengesAdmin(this.role);
  final String role;

  Future<DateTime?> _pick(BuildContext c, DateTime v) async {
    final d = await showDatePicker(context: c, initialDate: v, firstDate: DateTime.now().subtract(const Duration(days: 1)), lastDate: DateTime.now().add(const Duration(days: 400)));
    if (d == null || !c.mounted) return null;
    final h = await showTimePicker(context: c, initialTime: TimeOfDay.fromDateTime(v));
    return h == null ? null : DateTime(d.year, d.month, d.day, h.hour, h.minute);
  }

  Future<void> _create(BuildContext context, WidgetRef ref) async {
    final name = TextEditingController(), about = TextEditingController(), why = TextEditingController(), comps = TextEditingController();
    var kind = 'event';
    var start = DateTime.now(), end = DateTime.now().add(const Duration(days: 30));
    final ok = await showDialog<bool>(context: context, builder: (c) => StatefulBuilder(builder: (c, set) => AlertDialog(
      title: const Text('Nouveau défi officiel'),
      content: SizedBox(width: 480, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        DropdownButtonFormField<String>(initialValue: kind, decoration: const InputDecoration(labelText: 'Mode'), items: [for (final e in _officialKinds.entries) DropdownMenuItem(value: e.key, child: Text(e.value))], onChanged: (v) => set(() => kind = v!)),
        TextField(controller: name, maxLength: 60, decoration: const InputDecoration(labelText: 'Nom (ex. World Cup Challenge)')),
        TextField(controller: about, maxLength: 280, maxLines: 2, decoration: const InputDecoration(labelText: 'Description')),
        if (kind != 'predict') TextField(controller: comps, decoration: const InputDecoration(labelText: 'Identifiants des championnats, séparés par des virgules (vide = tous)', helperText: 'Visibles dans l’onglet Championnats.')),
        ListTile(contentPadding: EdgeInsets.zero, title: const Text('Début'), subtitle: Text(dateTime(start)), trailing: const Icon(Icons.edit_calendar_outlined), onTap: () async { final v = await _pick(c, start); if (v != null) set(() => start = v); }),
        ListTile(contentPadding: EdgeInsets.zero, title: const Text('Fin'), subtitle: Text(dateTime(end)), trailing: const Icon(Icons.edit_calendar_outlined), onTap: () async { final v = await _pick(c, end); if (v != null) set(() => end = v); }),
        TextField(controller: why, decoration: const InputDecoration(labelText: 'Motif (audit)')),
      ]))),
      actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Retour')), FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Créer'))])));
    if (ok != true || !context.mounted) return;
    if (!end.isAfter(start)) return toast(context, 'La fin doit suivre le début.');
    final ids = [for (final s in comps.text.split(',')) ?int.tryParse(s.trim())];
    await guard(context, () => ref.send('admin_create_challenge', {'p_kind': kind, 'p_name': name.text.trim(), 'p_description': about.text.trim(), 'p_sports': <String>[], 'p_competitions': ids,
      'p_starts': start.toUtc().toIso8601String(), 'p_ends': end.toUtc().toIso8601String(), 'p_reason': why.text.trim()}));
  }

  Future<void> _question(BuildContext context, WidgetRef ref, Json c) async {
    final fr = TextEditingController(), en = TextEditingController(), opts = TextEditingController(), pts = TextEditingController(text: '10');
    var closes = DateTime.now().add(const Duration(days: 7));
    final ok = await showDialog<bool>(context: context, builder: (d) => StatefulBuilder(builder: (d, set) => AlertDialog(
      title: Text('Question · ${c['name']}'),
      content: SizedBox(width: 480, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: fr, maxLength: 140, decoration: const InputDecoration(labelText: 'Question en français')),
        TextField(controller: en, maxLength: 140, decoration: const InputDecoration(labelText: 'Question en anglais')),
        TextField(controller: opts, decoration: const InputDecoration(labelText: 'Réponses possibles, séparées par des virgules (2 à 24)')),
        TextField(controller: pts, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Points pour une bonne réponse (1 à 100)')),
        ListTile(contentPadding: EdgeInsets.zero, title: const Text('Clôture des réponses'), subtitle: Text(dateTime(closes)), trailing: const Icon(Icons.edit_calendar_outlined), onTap: () async { final v = await _pick(d, closes); if (v != null) set(() => closes = v); }),
      ]))),
      actions: [TextButton(onPressed: () => Navigator.pop(d), child: const Text('Retour')), FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Publier'))])));
    if (ok != true || !context.mounted) return;
    final options = [for (final o in opts.text.split(',')) if (o.trim().isNotEmpty) o.trim()];
    await guard(context, () => ref.send('admin_add_question', {'p_challenge': c['id'], 'p_fr': fr.text.trim(), 'p_en': en.text.trim(), 'p_options': options,
      'p_closes': closes.toUtc().toIso8601String(), 'p_points': int.tryParse(pts.text) ?? 10}));
  }

  Future<void> _resolve(BuildContext context, WidgetRef ref, Json q) async {
    final options = (q['options'] as List).cast<String>();
    final pick = await showDialog<int>(context: context, builder: (c) => SimpleDialog(title: Text(q['question'] as String), children: [
      for (final (i, o) in options.indexed) SimpleDialogOption(onPressed: () => Navigator.pop(c, i), child: Text(o)),
    ]));
    if (pick == null || !context.mounted) return;
    final why = await askText(context, 'Source de la réponse officielle', ok: 'Valider');
    if (why != null && context.mounted) await guard(context, () => ref.send('admin_resolve_question', {'p_question': q['id'], 'p_answer': pick, 'p_reason': why}));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) => _Page('Défis', [
    Row(children: [
      const Expanded(child: Text('Défis officiels visibles par tous les joueurs : événements saisonniers (Coupe du monde, CAN, finales), VibePredict et modes spéciaux. Aucun jeton n’est engagé. Les joueurs créent eux-mêmes leurs défis privés.')),
      const SizedBox(width: 16),
      if (can(role, 'operator')) FilledButton.icon(onPressed: () => _create(context, ref), icon: const Icon(Icons.add), label: const Text('Défi officiel')),
    ]),
    const SizedBox(height: 16),
    Read(query('admin_challenges'), (context, d) {
      final l = (d as List).cast<Json>();
      if (l.isEmpty) return const EmptyState(Icons.emoji_events_outlined, 'Aucun défi officiel', 'Crée le premier événement de la saison.');
      return Column(children: [for (final c in l) Card(child: Padding(padding: const EdgeInsets.all(12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(c['name'] as String),
          subtitle: Text('${_officialKinds[c['kind']] ?? c['kind']} · ${c['players']} joueurs · du ${dateTime(localDate(c['starts_at'] as String))} au ${dateTime(localDate(c['ends_at'] as String))}${c['closed'] == true ? ' · terminé' : ''}'),
          trailing: c['kind'] == 'predict' && c['closed'] != true && can(role, 'operator') ? OutlinedButton.icon(onPressed: () => _question(context, ref, c), icon: const Icon(Icons.add), label: const Text('Question')) : null,
        ),
        for (final q in (c['questions'] as List).cast<Json>())
          ListTile(
            dense: true,
            leading: Icon(q['answer'] == null ? Icons.help_outline : Icons.check_circle, color: q['answer'] == null ? null : context.pv.good),
            title: Text(q['question'] as String),
            subtitle: Text('${(q['options'] as List).join(' / ')} · ${q['answers']} réponses · clôture ${dateTime(localDate(q['closes_at'] as String))}${q['answer'] == null ? '' : ' · réponse : ${(q['options'] as List)[q['answer'] as int]}'}'),
            trailing: q['answer'] == null && can(role, 'operator') && localDate(q['closes_at'] as String).isBefore(DateTime.now())
                ? FilledButton.tonal(onPressed: () => _resolve(context, ref, q), child: const Text('Donner la réponse'))
                : null,
          ),
      ])))]);
    }),
  ]);
}

// ---------------------------------------------------------------- équipe
const _roles = {
  'support': 'Support : lecture seule',
  'moderator': 'Modérateur : signalements, suspensions',
  'operator': 'Opérateur : championnats, matchs, à la une',
  'validator': 'Validateur : approuve les demandes',
  'superadmin': 'Superadmin : tout',
};

class _Team extends ConsumerStatefulWidget {
  const _Team();
  @override
  ConsumerState<_Team> createState() => _TeamState();
}

class _TeamState extends ConsumerState<_Team> {
  final mail = TextEditingController();
  String role = 'support';

  @override
  void dispose() {
    mail.dispose();
    super.dispose();
  }

  Future<void> _invite() async {
    final e = mail.text.trim().toLowerCase();
    if (!RegExp(r'^\S+@\S+\.\S+$').hasMatch(e)) return toast(context, 'Saisis une adresse e-mail valide.');
    String? r;
    if (!await guard(context, () async => r = await ref.send('admin_invite_staff', {'p_email': e, 'p_role': role}) as String) || !mounted) return;
    mail.clear();
    toast(context, r == 'granted' ? 'Accès donné à $e.' : 'Invitation valable 7 jours. $e doit confirmer son adresse pour activer l’accès.');
  }

  @override
  Widget build(BuildContext context) => _Page('Équipe', [
    Text('Donne un accès au back-office. Si la personne a déjà un compte confirmé, l’accès est immédiat. Sinon, elle dispose de 7 jours pour confirmer son adresse dans l’app. Le retrait des droits du superadmin annule ses invitations en attente. La double authentification lui sera demandée à la première connexion.', style: context.text.bodyMedium),
    const SizedBox(height: 16),
    Wrap(spacing: 12, runSpacing: 12, crossAxisAlignment: WrapCrossAlignment.center, children: [
      SizedBox(width: 300, child: TextField(controller: mail, keyboardType: TextInputType.emailAddress, onSubmitted: (_) => _invite(), decoration: const InputDecoration(labelText: 'Adresse e-mail'))),
      SizedBox(width: 320, child: DropdownButtonFormField<String>(initialValue: role, isExpanded: true, decoration: const InputDecoration(labelText: 'Rôle'),
        items: [for (final e in _roles.entries) DropdownMenuItem(value: e.key, child: Text(e.value, overflow: TextOverflow.ellipsis))], onChanged: (v) => setState(() => role = v!))),
      FilledButton.icon(onPressed: _invite, icon: const Icon(Icons.person_add_alt), label: const Text('Donner l’accès')),
    ]),
    const SizedBox(height: 24),
    Read(query('admin_staff'), (context, d) {
      final j = d as Json, staff = (j['staff'] as List).cast<Json>(), invites = (j['invites'] as List).cast<Json>();
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const SectionTitle('Membres'),
        Card(child: Column(children: [for (final m in staff) ListTile(
          leading: const Icon(Icons.verified_user_outlined),
          title: Text(m['email'] as String? ?? '?'),
          subtitle: Text([_roles[m['role']] ?? m['role'], if (m['pseudo'] != null) 'pseudo ${m['pseudo']}', if (m['me'] == true) 'vous'].join(' · ')),
          trailing: m['me'] == true ? null : TextButton(onPressed: () async {
            if (await confirm(context, 'Retirer l’accès de ${m['email']} ?', 'Son compte de joueur reste intact. Le changement est immédiat et journalisé.', 'Retirer') && context.mounted) {
              await guard(context, () => ref.send('admin_set_role', {'p_user': m['id'], 'p_role': null}));
            }
          }, child: const Text('Retirer')),
        )])),
        if (invites.isNotEmpty) ...[
          const SectionTitle('Invitations en attente'),
          Card(child: Column(children: [for (final i in invites) ListTile(
            leading: const Icon(Icons.hourglass_top),
            title: Text(i['email'] as String),
            subtitle: Text('${_roles[i['role']] ?? i['role']} · ${i['expires_at'] == null ? 'depuis le' : 'échéance le'} ${dayMonth(localDate((i['expires_at'] ?? i['created_at']) as String))}'),
            trailing: TextButton(onPressed: () => guard(context, () => ref.send('admin_cancel_staff_invite', {'p_email': i['email']})), child: const Text('Annuler')),
          )])),
        ],
      ]);
    }),
  ]);
}

class _Audit extends StatelessWidget {
  const _Audit();
  @override
  Widget build(BuildContext context) => _Page('Journal d’audit', [Read(query('admin_audit'), (context, d) => Card(child: Column(children: [for (final a in (d as List).cast<Json>()) ListTile(dense: true, title: Text('${a['action']} · ${a['actor_name'] ?? 'système'}'), subtitle: Text('${dateTime(localDate(a['created_at'] as String))} · ${a['target'] ?? ''}\n${jsonEncode(a['detail'])}'))])))]);
}
