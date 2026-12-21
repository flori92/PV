import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/photo_catalog.dart';
import '../core/l10n.dart';
import '../core/theme.dart';
import '../core/widgets.dart';

/// Textes de travail : à faire valider par un juriste avant toute publication.
class LegalPage extends StatelessWidget {
  const LegalPage(this.doc, {super.key});
  final String doc;
  @override
  Widget build(BuildContext context) {
    final (title, sections) = switch (doc) {
      'privacy' => (tr('Confidentialité', 'Privacy policy'), _privacy()),
      'terms' => (tr('Conditions d’utilisation', 'Terms of use'), _terms()),
      'sources' => (tr('Sources et licences', 'Sources and licences'), _sources()),
      _ => (tr('Règles du jeu', 'Game rules'), _rules()),
    };
    return Scaffold(appBar: AppBar(title: Text(title)), body: SafeArea(child: PageList(children: [
      for (final (h, b) in sections) ...[SectionTitle(h), Text(b, style: context.text.bodyLarge), const SizedBox(height: 12)],
      if (doc == 'sources') Read(query('data_sources'), rows: 1, (context, d) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [for (final s in (d as List).cast<Json>()) Padding(padding: const EdgeInsets.only(bottom: 10), child: Text('${s['attribution']}. ${s['url']}', style: context.text.bodyMedium))])),
      if (doc == 'sources') ...[
        SectionTitle(tr('Crédits des affiches','Match artwork credits')),
        Text(tr('Illustrations générées pour PredVibe. Les photos de stades, de joueurs et de matchs passés sont des images de contexte, recadrées et compressées : elles ne montrent pas forcément le match du jour. Maillots stylisés aux couleurs des clubs.', 'Illustrations generated for PredVibe. Stadium, player and past-match photos are contextual, cropped and compressed: they may not show today’s match. Shirts use stylised club colours.')),
        Read(query('photo_credits'), rows: 1, (context, d) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [for (final p in (d as List).cast<Json>()) Padding(padding: const EdgeInsets.only(top: 10), child: SelectableText([p['caption'], p['credit'], p['page']].whereType<String>().where((s) => s.isNotEmpty).join('\n'), style: context.text.bodySmall))])),
        for(final source in photoCredits) Padding(padding:const EdgeInsets.only(top:16),child:SelectableText(source, style:context.text.bodyMedium)),
      ],
      if (doc == 'sources') Align(alignment: Alignment.centerLeft, child: OutlinedButton(onPressed: () => showLicensePage(context: context, applicationName: 'PredVibe', applicationVersion: appVersion), child: Text(tr('Licences logicielles', 'Software licences')))),
      const SizedBox(height: 12), Text('Version $rulesVersion', style: context.text.bodySmall!.copyWith(color: context.pv.muted)),
    ])));
  }
}

List<(String, String)> _rules() => [
  (tr('Les jetons', 'Tokens'), tr('Les VibeCoins (VC) sont des jetons de jeu. Ils ne s’achètent pas, ne s’échangent pas et n’ont aucune valeur réelle. Tu reçois 10 000 VC à l’inscription. Chaque lundi matin, à 0 h UTC, le serveur ajoute 1 000 VC si ton solde est sous 20 000, sans dépasser ce plafond. Aucune recharge les autres jours. Un compte créé pendant la semaine en cours attend le lundi suivant.', 'VibeCoins (VC) are game tokens. They cannot be bought or exchanged and have no real value. You get 10,000 VC when you sign up. Every Monday morning, at 00:00 UTC, the server adds 1,000 VC if your balance is below 20,000, without going over that cap. There is no top-up on the other days. An account created during the current week waits until the following Monday.')),
  (tr('Les tickets', 'Tickets'), tr('De 100 à 1 000 VC par ticket, 2 000 VC et 10 tickets par jour UTC, 3 tickets par match. Avec plusieurs matchs, tu choisis : un ticket simple par match, avec les mêmes jetons, chacun réglé à part ; ou un combiné de 2 à 5 matchs différents sur un seul ticket, avec un multiplicateur total de 20,00 au plus. Un match raté fait perdre le combiné.', '100 to 1,000 VC per ticket, 2,000 VC and 10 tickets per UTC day, 3 tickets per match. With several matches, you choose: one single ticket per match, with the same tokens, each settled on its own; or a combo of 2 to 5 different matches on one ticket, with a total multiplier of 20.00 at most. One missed match loses the combo.')),
  (tr('Le calcul', 'The maths'), tr('Réussi : jetons × multiplicateur, arrondi à l’entier inférieur. 500 VC à ×2,10 rendent 1 050 VC. Non réussi : 0. Annulé : tes jetons reviennent. Dans un combiné, un match annulé compte ×1 et un seul échec suffit à perdre le ticket.', 'Correct: tokens × multiplier, rounded down. 500 VC at ×2.10 returns 1,050 VC. Missed: 0. Void: your tokens come back. In a combo, a void match counts as ×1 and a single miss loses the ticket.')),
  (tr('Les résultats', 'Results'), tr('Au football, au rugby et au handball, le score retenu est celui du temps réglementaire, arrêts de jeu compris. Au basketball, au volley, au hockey, au football américain et au baseball, c’est le score final avec prolongation. Un match reporté ou déplacé de plus de 24 h est annulé. Un match interrompu est annulé après 48 h sans résultat officiel. Si un résultat est rectifié, ton ticket et ton classement sont corrigés.', 'In football, rugby and handball we use the score at the end of normal time, including stoppage time. In basketball, volleyball, ice hockey, American football and baseball we use the final score with overtime. A match postponed or moved by more than 24 hours is void. An abandoned match is void after 48 hours without an official result. If a result is amended, your ticket and ranking are corrected.')),
  ('VibeRank', tr('Jusqu’à 5 matchs classés par semaine, tous sports confondus, 8 journées par saison, les mêmes pour tous, quel que soit le pays. Bon résultat : 3 points. Score exact : 2 de plus. Les jetons ne comptent pas. Classements : général, amis, pays, ville, continent. Il faut 10 matchs sur 3 journées pour figurer au classement final. Les égalités se départagent aux scores exacts, puis à la précision.', 'Up to 5 ranked matches a week, across every sport, 8 matchdays per season, the same for everyone, whatever the country. Right result: 3 points. Exact score: 2 more. Tokens do not count. Tables: global, friends, country, city, continent. You need 10 matches over 3 matchdays to appear in the final table. Ties go to exact scores, then accuracy.')),
  (tr('XP et niveaux', 'XP and levels'), tr('20 XP par bon pronostic classé (100 par jour au plus), 10 de plus pour un score exact. Un niveau tous les 250 XP. Rater un pronostic ou ne pas jouer ne retire rien.', '20 XP per correct ranked pick (100 a day at most), 10 more for an exact score. One level every 250 XP. Missing a pick or not playing costs nothing.')),
  (tr('Jouer tranquille', 'Play at ease'), tr('Tu peux baisser ta limite quotidienne ou faire une pause dans les réglages. Si le jeu prend trop de place, parles-en à un proche ou à un professionnel de santé.', 'You can lower your daily limit or take a break in settings. If the game takes up too much room, talk to someone close or a health professional.')),
];

List<(String, String)> _privacy() => [
  (tr('Ce que nous gardons', 'What we keep'), tr('Adresse e-mail, pseudo, pays et ville déclarés, langue, préférences, pronostics, ligues, messages et mouvements de jetons. Ta date de naissance sert à vérifier ta majorité et n’est pas enregistrée. Le continent est déduit du pays.', 'Email address, username, stated country and city, language, preferences, picks, leagues, messages and token activity. Your date of birth is used to check your age and is not stored. The continent is derived from the country.')),
  (tr('Ce que nous ne demandons pas', 'What we never ask for'), tr('Aucune position GPS, ni carnet d’adresses, ni numéro de téléphone, ni moyen de paiement. Le pays et la ville sont ceux que tu déclares.', 'No GPS location, contacts, phone number or payment details. Country and city are the ones you declare.')),
  (tr('Qui voit quoi', 'Who sees what'), tr('Par défaut, seuls tes amis voient ton profil. Ton pseudo apparaît dans les classements et les ligues que tu rejoins ; en profil privé, il est masqué du classement général. La ville n’apparaît pas sur le profil public ; elle peut figurer dans le classement ville. Ton solde reste privé sauf si tu partages ton activité.', 'By default only friends see your profile. Your username appears in tables and in leagues you join; with a private profile it is hidden from the global table. Your city does not appear on your public profile; it may appear in the city table. Your balance stays private unless you share your activity.')),
  (tr('Portrait et alertes', 'Portrait and alerts'), tr('Si tu ajoutes une photo, seul un carré de 224 × 224 pixels est envoyé à PredVibe. Le portrait reste privé sauf si tu partages une carte qui le montre. Enregistre ton initiale pour le supprimer. Nous conservons les équipes suivies et, si tu actives les alertes sur cet appareil, un abonnement Web Push lié à ta session. Le service de notification de ton navigateur relaie les alertes. Tu peux les couper dans Réglages.', 'If you choose a photo, only a 224 × 224 pixel square is sent to PredVibe. Your portrait is private unless you share a card showing it. Save your initial to remove it. We store the teams you follow and, if you enable device alerts, a Web Push subscription linked to your session. Your browser’s notification service relays alerts. You can disable them in Settings.')),
  (tr('Vidéos et publicité', 'Videos and advertising'), tr('Les miniatures des vidéos officielles viennent de YouTube, qui reçoit alors ton adresse IP. L’application n’affiche pas de publicité aujourd’hui. Si des annonces apparaissent, elles seront marquées « Publicité » et choisies sans utiliser tes données ; seuls leurs affichages et leurs clics sont comptés, sans lien avec ton compte.', 'Official video thumbnails come from YouTube, which then receives your IP address. The app shows no advertising today. If ads appear, they will be labelled “Advertisement” and chosen without using your data; only views and clicks are counted, with no link to your account.')),
  (tr('Tes droits', 'Your rights'), tr('Dans les réglages, tu peux exporter tes données et supprimer ton compte. La suppression est immédiate.', 'In settings you can export your data and delete your account. Deletion is immediate.')),
];

List<(String, String)> _terms() => [
  (tr('Pour qui', 'Who it is for'), tr('PredVibe est réservé aux personnes de 18 ans et plus, pour un usage personnel. Un seul compte par personne.', 'PredVibe is for people aged 18 and over, for personal use. One account per person.')),
  (tr('Un jeu gratuit', 'A free game'), tr('Aucun dépôt, achat, retrait, transfert ou lot. Les multiplicateurs sont des coefficients de jeu, pas des conseils de paris.', 'No deposits, purchases, withdrawals, transfers or prizes. Multipliers are game coefficients, not betting advice.')),
  (tr('Respect', 'Respect'), tr('Pas d’insulte, de harcèlement, de spam ni de nom de ligue choquant. La modération peut masquer un contenu ou suspendre un compte. Tu peux contester une décision auprès de l’assistance.', 'No insults, harassment, spam or offensive league names. Moderators may hide content or suspend an account. You can appeal to support.')),
  (tr('Disponibilité', 'Availability'), tr('Les calendriers et résultats viennent de tiers et peuvent être retardés. Dans le doute, le marché est suspendu.', 'Fixtures and results come from third parties and may be delayed. When in doubt, the market is paused.')),
];

List<(String, String)> _sources() => [
  (tr('Calendriers et résultats', 'Fixtures and results'), tr('Sources gratuites listées ci-dessous. Celle de chaque match et l’heure de mise à jour figurent dans son onglet Infos. « En direct » n’apparaît que si la donnée a moins de 3 minutes ; sinon le score est indiqué comme différé.', 'Free sources listed below. The one used for each match and its update time are in the Info tab. “Live” only shows when data is under 3 minutes old; otherwise the score is marked as delayed.')),
  (tr('Multiplicateurs', 'Multipliers'), tr('Calcul PredVibe à partir des scores de la saison (lois de Poisson et normale). Aucune cote de bookmaker.', 'Computed by PredVibe from this season’s scores (Poisson and normal distributions). No bookmaker odds.')),
  (tr('Visuels et logos', 'Artwork and logos'), tr('Terrains, trophées et écussons dessinés pour PredVibe, photo d’accueil générée sans personne réelle. Les logos de clubs, quand ils s’affichent, viennent des sources citées et restent la propriété de leurs titulaires. Les noms de clubs servent à identifier les matchs ; PredVibe n’est affilié à aucun club ni à aucune compétition.', 'Pitches, trophies and crests drawn for PredVibe, home photo generated without any real person. Club logos, when shown, come from the sources listed and belong to their owners. Club names are used to identify matches; PredVibe is not affiliated with any club or competition.')),
  (tr('Polices', 'Fonts'), tr('Inter et Montserrat, licence SIL Open Font 1.1.', 'Inter and Montserrat, SIL Open Font Licence 1.1.')),
];
