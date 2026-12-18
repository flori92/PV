import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/countries.dart';
import '../core/l10n.dart';
import '../core/state.dart';
import '../core/theme.dart';
import '../core/widgets.dart';

class SplashPage extends ConsumerWidget {
  const SplashPage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(meProvider);
    return Scaffold(bottomNavigationBar: !me.hasError ? null : SafeArea(child: TextButton(onPressed: () => guard(context, ref.read(backendProvider).signOut), child: Text(tr('Me déconnecter', 'Log out')))), body: Center(child: me.hasError
        ? EmptyState(Icons.cloud_off_outlined, tr('Serveur injoignable', 'Server unreachable'), '${me.error is ApiError ? me.error : const ApiError('OFFLINE')}',
            action: tr('Réessayer', 'Try again'), onAction: () => ref.invalidate(readProvider))
        : const Logo(size: 44)));
  }
}

class LangButton extends ConsumerWidget {
  const LangButton({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => TextButton(
    onPressed: () => ref.read(settingsProvider.notifier).setLang(tr('en', 'fr')),
    child: Text(tr('English', 'Français'), style: const TextStyle(color: ice)),
  );
}

class WelcomePage extends StatelessWidget {
  const WelcomePage({super.key});
  @override
  Widget build(BuildContext context) {
    final t = context.text;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: midnight,
        body: LayoutBuilder(builder: (context, box) => SingleChildScrollView(child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: box.maxHeight),
          child: IntrinsicHeight(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SizedBox(height: (box.maxHeight * .5).clamp(260, 460), child: Stack(fit: StackFit.expand, children: [
              Image.asset('assets/images/hero.webp', fit: BoxFit.cover, alignment: const Alignment(.2, 0), excludeFromSemantics: true),
              const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x990B1018), Color(0x000B1018), midnight], stops: [0, .35, 1]))),
              SafeArea(child: Align(alignment: Alignment.topCenter, child: Padding(padding: const EdgeInsets.fromLTRB(20, 8, 8, 0), child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: const [Logo(size: 30, onDark: true), LangButton()])))),
            ])),
            Expanded(child: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 480), child: Padding(padding: const EdgeInsets.fromLTRB(20, 0, 20, 24), child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(tr('Prédis les scores.\nDéfie tes amis.', 'Call the scores.\nChallenge your friends.'), style: t.displaySmall!.copyWith(color: ice)),
                const SizedBox(height: 12),
                Text(tr('Des matchs réels, des jetons virtuels et un classement entre proches. Gratuit, sans argent réel ni gain.', 'Real matches, virtual tokens and a table you share with friends. Free, with no real money and no prizes.'), style: t.bodyLarge!.copyWith(color: const Color(0xFFC6D0DC))),
                const SizedBox(height: 24),
              ]),
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                FilledButton(style: FilledButton.styleFrom(backgroundColor: lime, foregroundColor: midnight), onPressed: () => context.go('/signup'), child: Text(tr('Créer mon compte', 'Create my account'))),
                const SizedBox(height: 10),
                OutlinedButton(style: OutlinedButton.styleFrom(foregroundColor: ice, side: const BorderSide(color: Color(0xFF64748B))), onPressed: () => context.go('/login'), child: Text(tr('J’ai déjà un compte', 'I already have an account'))),
                const SizedBox(height: 14),
                Text(tr('Réservé aux 18 ans et plus', 'For ages 18 and over'), textAlign: TextAlign.center, style: t.bodySmall!.copyWith(color: const Color(0xFFA3B0C2))),
              ]),
            ]))))),
          ])),
        ))),
      ),
    );
  }
}

/// Page de formulaire centrée, utilisée par la connexion et l'inscription.
class _FormPage extends StatelessWidget {
  const _FormPage({required this.title, required this.children, this.back});
  final String title;
  final String? back;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(automaticallyImplyLeading: false, leading: back == null ? null : IconButton(icon: const Icon(Icons.arrow_back), tooltip: tr('Retour', 'Back'), onPressed: () => context.go(back!))),
    body: SafeArea(child: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 480), child: ListView(padding: const EdgeInsets.fromLTRB(20, 4, 20, 24), children: [
      Semantics(header: true, child: Text(title, style: context.text.headlineMedium)), const SizedBox(height: 20), ...children,
    ])))),
  );
}

class CredentialsPage extends ConsumerStatefulWidget {
  const CredentialsPage({super.key, required this.signUp});
  final bool signUp;
  @override
  ConsumerState<CredentialsPage> createState() => _CredentialsPageState();
}

class _CredentialsPageState extends ConsumerState<CredentialsPage> {
  final form = GlobalKey<FormState>(), mail = TextEditingController(), pass = TextEditingController();
  bool hidden = true;
  String? sentTo;

  @override
  void dispose() {
    mail.dispose();
    pass.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    if (!form.currentState!.validate()) return;
    final api = ref.read(backendProvider);
    if (widget.signUp) {
      if (!await api.signUp(mail.text.trim(), pass.text) && mounted) setState(() => sentTo = mail.text.trim());
    } else {
      await api.signIn(mail.text.trim(), pass.text);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (sentTo != null) {
      return _FormPage(title: tr('Confirme ton adresse', 'Confirm your address'), back: '/welcome', children: [
        Text(tr('Un lien vient de partir vers $sentTo. Ouvre-le dans le même navigateur, ou sur le téléphone où PredVibe est installé, pour terminer l’inscription.', 'We sent a link to $sentTo. Open it in the same browser, or on the phone where PredVibe is installed, to finish signing up.'), style: context.text.bodyLarge),
        const SizedBox(height: 12),
        // Supabase n'envoie rien si l'adresse a déjà un compte, sans le signaler : on le dit sans révéler lequel des deux cas s'applique.
        Text(tr('Rien reçu après quelques minutes ? Regarde dans les indésirables. Si tu as déjà un compte avec cette adresse, aucun lien n’est envoyé : connecte-toi, ou utilise « Mot de passe oublié ».', 'Nothing after a few minutes? Check your spam folder. If you already have an account with this address, no link is sent: log in, or use “Forgot password”.'), style: context.text.bodyMedium!.copyWith(color: context.pv.muted)),
        const SizedBox(height: 20), FilledButton(onPressed: () => context.go('/login'), child: Text(tr('Me connecter', 'Log in')))]);
    }
    return _FormPage(title: widget.signUp ? tr('Créer mon compte', 'Create my account') : tr('Content de te revoir', 'Welcome back'), back: '/welcome', children: [
      if (isDemo) NoticeBar(Icons.science_outlined, tr('Démonstration : n’importe quelle adresse fictive convient, rien n’est envoyé.', 'Demo: any made-up address works, nothing is sent.')),
      Form(key: form, child: AutofillGroup(child: Column(children: [
        TextFormField(controller: mail, keyboardType: TextInputType.emailAddress, autofillHints: const [AutofillHints.email], textInputAction: TextInputAction.next, decoration: InputDecoration(labelText: tr('Adresse e-mail', 'Email address')),
          validator: (v) => RegExp(r'^\S+@\S+\.\S+$').hasMatch(v!.trim()) ? null : tr('Saisis une adresse valide.', 'Enter a valid address.')),
        const SizedBox(height: 14),
        TextFormField(controller: pass, obscureText: hidden, onFieldSubmitted: (_) => guard(context, submit), autofillHints: [widget.signUp ? AutofillHints.newPassword : AutofillHints.password], decoration: InputDecoration(
            labelText: tr('Mot de passe', 'Password'), helperText: widget.signUp ? tr('10 caractères au moins', 'At least 10 characters') : null,
            suffixIcon: IconButton(icon: Icon(hidden ? Icons.visibility_outlined : Icons.visibility_off_outlined), tooltip: hidden ? tr('Afficher', 'Show') : tr('Masquer', 'Hide'), onPressed: () => setState(() => hidden = !hidden))),
          validator: (v) => v!.length >= (widget.signUp ? 10 : 1) ? null : tr('10 caractères au moins.', 'At least 10 characters.')),
      ]))),
      const SizedBox(height: 20),
      SizedBox(width: double.infinity, child: AsyncButton(widget.signUp ? tr('Continuer', 'Continue') : tr('Me connecter', 'Log in'), submit)),
      const SizedBox(height: 8),
      if (widget.signUp) TextButton(onPressed: () => context.go('/login'), child: Text(tr('J’ai déjà un compte', 'I already have an account')))
      else ...[
        TextButton(onPressed: () => guard(context, () async {
          if (mail.text.trim().isEmpty) return toast(context, tr('Saisis d’abord ton adresse e-mail.', 'Enter your email address first.'));
          await ref.read(backendProvider).resetPassword(mail.text.trim());
          if (context.mounted) toast(context, tr('Si ce compte existe, un lien vient d’être envoyé.', 'If this account exists, a link is on its way.'));
        }), child: Text(tr('Mot de passe oublié', 'Forgot password'))),
        TextButton(onPressed: () => context.go('/signup'), child: Text(tr('Créer un compte', 'Create an account'))),
      ],
    ]);
  }
}

class OnboardingPage extends ConsumerStatefulWidget {
  const OnboardingPage({super.key});
  @override
  ConsumerState<OnboardingPage> createState() => _OnboardingPageState();
}

class _OnboardingPageState extends ConsumerState<OnboardingPage> {
  final pseudo = TextEditingController(), city = TextEditingController();
  DateTime? birth;
  String? country;
  bool ok = false;
  final comps = <int>{};

  @override
  void dispose() {
    pseudo.dispose();
    city.dispose();
    super.dispose();
  }

  Future<void> submit() {
    final town = cleanCity(city.text);
    return ref.send('register', {
      'p_pseudo': pseudo.text.trim(), 'p_birthdate': birth!.toIso8601String().substring(0, 10), 'p_locale': appLang, 'p_country': country, 'p_rules_version': rulesVersion, 'p_competitions': comps.toList(),
      if (town.isNotEmpty) 'p_city': town,
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = context.text;
    return _FormPage(title: tr('Ton profil de joueur', 'Your player profile'), children: [
      TextField(controller: pseudo, maxLength: 20, textInputAction: TextInputAction.done, onChanged: (_) => setState(() {}), decoration: InputDecoration(labelText: tr('Pseudo', 'Username'), hintText: 'VibeFan', helperText: tr('Visible par les autres joueurs. Évite ton vrai nom.', 'Other players see it. Avoid your real name.'))),
      const SizedBox(height: 12),
      Semantics(button: true, child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () async {
          final n = DateTime.now();
          final d = await showDatePicker(context: context, initialDate: birth ?? DateTime(n.year - 25), firstDate: DateTime(1920), lastDate: n, initialDatePickerMode: DatePickerMode.year, helpText: tr('Date de naissance', 'Date of birth'));
          if (d != null) setState(() => birth = d);
        },
        child: InputDecorator(isEmpty: birth == null, decoration: InputDecoration(labelText: tr('Date de naissance', 'Date of birth'), suffixIcon: const Icon(Icons.calendar_today_outlined), helperText: tr('Sert à vérifier les 18 ans. Elle n’est pas conservée.', 'Used to check you are 18. We do not keep it.')),
            child: birth == null ? null : Text(MaterialLocalizations.of(context).formatCompactDate(birth!), style: t.bodyLarge)),
      )),
      const SizedBox(height: 16),
      Semantics(button: true, child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () async {
          final c = await pickCountry(context, country);
          if (mounted && c != null) setState(() => country = c);
        },
        child: InputDecorator(decoration: InputDecoration(labelText: tr('Pays de résidence', 'Country of residence'), suffixIcon: const Icon(Icons.expand_more), helperText: tr('Sert au classement, pas au calendrier des matchs.', 'Used for ranking, not for the match calendar.')),
            child: Row(children: [
              if (country != null) Flag(country!, size: 20),
              Expanded(child: Text(country == null ? tr('Choisir mon pays', 'Choose my country') : countryName(country), style: t.bodyLarge)),
            ])),
      )),
      const SizedBox(height: 12),
      TextField(controller: city, maxLength: 80, textCapitalization: TextCapitalization.words, decoration: InputDecoration(labelText: tr('Ville (facultatif)', 'City (optional)'), helperText: tr('Utile pour le classement ville et les coupes locales. Elle n’apparaît pas sur ton profil public.', 'Used for the city table and local cups. It does not appear on your public profile.'))),
      const SizedBox(height: 20),
      Text(tr('Tes compétitions', 'Your competitions'), style: t.titleMedium), const SizedBox(height: 8),
      Read(query('list_competitions'), rows: 1, (context, d) => Wrap(spacing: 8, runSpacing: 4, children: [
        for (final c in (d as List).cast<Json>()) FilterChip(label: Text(c['name'] as String), selected: comps.contains(c['id']), onSelected: (v) => setState(() => v ? comps.add(c['id'] as int) : comps.remove(c['id']))),
      ])),
      const SizedBox(height: 12),
      CheckboxListTile(contentPadding: EdgeInsets.zero, controlAffinity: ListTileControlAffinity.leading, value: ok, onChanged: (v) => setState(() => ok = v!), title: Text(tr('J’ai 18 ans ou plus et j’accepte les règles du jeu et la politique de confidentialité.', 'I am 18 or over and I accept the game rules and privacy policy.'), style: t.bodyMedium)),
      Wrap(children: [
        TextButton(onPressed: () => context.push('/legal/rules'), child: Text(tr('Lire les règles', 'Read the rules'))),
        TextButton(onPressed: () => context.push('/legal/privacy'), child: Text(tr('Confidentialité', 'Privacy'))),
      ]),
      const SizedBox(height: 12),
      AsyncButton(tr('Entrer dans le jeu', 'Start playing'), ok && birth != null && country != null && pseudo.text.trim().length >= 3 ? submit : null),
      TextButton(onPressed: () => guard(context, ref.read(backendProvider).signOut), child: Text(tr('Utiliser un autre compte', 'Use another account'))),
    ]);
  }
}
