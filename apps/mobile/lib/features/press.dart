import 'package:cached_network_image/cached_network_image.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/l10n.dart';
import '../core/media.dart';
import '../core/posters.dart';
import '../core/state.dart';
import '../core/theme.dart';

const _codes = {
  'Football': 'football', 'Basketball': 'basketball', 'Tennis': 'tennis', 'Cricket': 'cricket', 'Sports mécaniques': 'motorsport', 'MMA': 'fighting', 'Boxe': 'boxing', 'Rugby': 'rugby', 'NFL': 'nfl', 'Baseball': 'baseball',
  'Athlétisme': 'athletics', 'Cyclisme': 'cycling', 'Handball': 'handball', 'Volleyball': 'volleyball', 'Hockey sur glace': 'hockey', 'Golf': 'golf', 'E-sport': 'esports',
};
const _papers = {
  'rfi.fr': 'RFI', 'afrik-foot.com': 'Afrik-Foot', 'africatopsports.com': 'Africa Top Sports', 'camfoot.com': 'Camfoot', 'actucameroun.com': 'Actu Cameroun', 'lequipe.fr': 'L’Équipe', 'lemonde.fr': 'Le Monde',
  'franceinfo.fr': 'Franceinfo', 'bfmtv.com': 'RMC Sport', 'bbc.co.uk': 'BBC Sport', 'theguardian.com': 'The Guardian', 
  'sportnewsafrica.com': 'Sport News Africa', 'africafootunited.com': 'Africa Foot United', 'basketusa.com': 'Basket USA', 'handnews.fr': 'HandNews', 'boxemag.com': 'Boxe Mag', 'motorsport.com': 'Motorsport',
};
String editionName(String slug) => slug.endsWith('matin') ? tr('Édition du matin', 'Morning edition') : tr('Édition du soir', 'Evening edition');
String editionDay(String slug) {
  final s = DateFormat.yMMMMEEEEd(appLang).format(DateTime.parse(slug.substring(0, 10)));
  return s[0].toUpperCase() + s.substring(1);
}
List<Json> _list(Object? v) => (v as List? ?? const []).cast<Json>();
String _sources(Json x) => {for (final s in _list(x['sources'])) _papers[s['publisher']] ?? s['publisher'] as String}.join(', ');

/// Photo libre avec son auteur, ou affiche du sport si le sujet n'en a pas.
class PressImage extends StatelessWidget {
  const PressImage(this.story, {super.key, this.ratio = 16 / 9, this.credit = false, this.icon = false});
  final Json story;
  final double ratio;
  final bool credit;
  /// Sans photo, une icône au lieu de l'affiche : à côté d'un nom, un joueur anonyme passerait pour lui.
  final bool icon;
  @override
  Widget build(BuildContext context) {
    final photo = story['photo'] as Json?;
    Widget poster() => icon ? ColoredBox(color: context.pv.raised, child: Icon(sportIcon(_codes[story['sport']] ?? ''), size: 34, color: context.pv.muted)) : Image.asset('assets/images/poster-${_codes[story['sport']]}.webp', fit: BoxFit.cover, alignment: Alignment.topCenter, errorBuilder: (_, _, _) => ColoredBox(color: context.pv.raised));
    final image = ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: AspectRatio(
        aspectRatio: ratio,
        child: photo == null ? poster() : CachedNetworkImage(imageUrl: photoUrl(photo['url'] as String), fit: BoxFit.cover, alignment: Alignment.topCenter, placeholder: (_, _) => ColoredBox(color: context.pv.raised), errorWidget: (_, _, _) => poster()),
      ),
    );
    if (!credit || photo == null) return ExcludeSemantics(child: image);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Semantics(label: photo['caption'] as String, image: true, child: image),
      Padding(padding: const EdgeInsets.only(top: 6), child: Text('${photo['caption']} · ${tr('Photo', 'Photo')} : ${photo['credit']}', style: context.text.bodySmall)),
    ]);
  }
}

class _Kicker extends StatelessWidget {
  const _Kicker(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Text(text.toUpperCase(), style: context.text.labelSmall!.copyWith(color: context.pv.accent, letterSpacing: .8));
}

class _Rubric extends StatelessWidget {
  const _Rubric(this.title);
  final String title;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 28, bottom: 14),
    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(height: 3, color: Theme.of(context).colorScheme.onSurface),
      const SizedBox(height: 8),
      Semantics(header: true, child: Text(title, style: context.text.titleLarge)),
    ]),
  );
}

/// Une du journal : manchette, grand titre, articles en colonnes, brèves, scores.
class FrontPage extends StatelessWidget {
  const FrontPage(this.edition, {super.key, this.others = const []});
  final Json edition;
  final List<String> others;

  @override
  Widget build(BuildContext context) {
    final slug = edition['slug'] as String, stories = _list(edition['stories']), briefs = _list(edition['briefs']), scores = _list(edition['scores']);
    void open(int i) => context.push('/journal/$slug/$i');
    final lead = stories.first;
    return LayoutBuilder(builder: (context, box) {
      final columns = box.maxWidth >= 560 ? 2 : 1;
      final cell = (box.maxWidth - 20 * (columns - 1)) / columns;
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Container(height: 3, color: Theme.of(context).colorScheme.onSurface),
        const SizedBox(height: 10),
        FittedBox(fit: BoxFit.scaleDown, child: Text('LE JOURNAL PREDVIBE', maxLines: 1, style: context.text.displaySmall!.copyWith(fontWeight: FontWeight.w900, letterSpacing: -1))),
        const SizedBox(height: 4),
        Text('${editionDay(slug)} · ${editionName(slug)} · ${edition['minutes']} min', textAlign: TextAlign.center, style: context.text.bodySmall),
        const SizedBox(height: 10),
        Divider(height: 1, color: Theme.of(context).colorScheme.onSurface),
        const SizedBox(height: 18),
        InkWell(onTap: () => open(0), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          PressImage(lead),
          const SizedBox(height: 12),
          _Kicker(lead['sport'] as String),
          const SizedBox(height: 6),
          Text(lead['title'] as String, style: context.text.headlineMedium),
          const SizedBox(height: 8),
          Text(lead['chapo'] as String? ?? '', style: context.text.bodyLarge),
          const SizedBox(height: 6),
          Text(_sources(lead), style: context.text.bodySmall),
        ])),
        const SizedBox(height: 8),
        Wrap(spacing: 20, children: [
          for (final (i, s) in stories.indexed.skip(1))
            SizedBox(width: cell, child: InkWell(onTap: () => open(i), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Divider(height: 28, color: context.pv.line),
              PressImage(s),
              const SizedBox(height: 10),
              _Kicker(s['sport'] as String),
              const SizedBox(height: 4),
              Text(s['title'] as String, style: context.text.titleLarge),
              const SizedBox(height: 6),
              Text(s['chapo'] as String? ?? '', style: context.text.bodyMedium),
              const SizedBox(height: 6),
              Text(_sources(s), style: context.text.bodySmall),
            ]))),
        ]),
        if (briefs.isNotEmpty) ...[
          _Rubric(tr('Les brèves', 'In brief')),
          Wrap(spacing: 20, children: [for (final b in briefs) SizedBox(width: cell, child: _Brief(b))]),
        ],
        if (scores.isNotEmpty) ...[
          _Rubric(tr('Les scores', 'Scores')),
          for (final s in scores) Padding(padding: const EdgeInsets.only(bottom: 10), child: Row(children: [
            Icon(sportIcon(s['sport'] as String), size: 18, color: context.pv.muted),
            const SizedBox(width: 10),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${s['home']} – ${s['away']}', style: context.text.titleSmall),
              Text(s['league'] as String, style: context.text.bodySmall),
            ])),
            const SizedBox(width: 10),
            Text('${s['hs']} – ${s['as']}', style: context.text.titleMedium),
          ])),
        ],
        const SizedBox(height: 20),
        Text(tr('Textes rédigés par une IA à partir des médias cités, puis contrôlés automatiquement. Une erreur reste possible : ouvre les sources pour vérifier.', 'Written in French by AI from the outlets cited, then checked automatically. Errors remain possible: open the sources to verify.'), style: context.text.bodySmall),
        if (others.isNotEmpty) ...[
          _Rubric(tr('Éditions précédentes', 'Previous editions')),
          for (final id in others) ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(editionDay(id)), subtitle: Text(editionName(id)),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.push('/journal/$id'),
          ),
        ],
      ]);
    });
  }
}

class _Brief extends StatelessWidget {
  const _Brief(this.brief);
  final Json brief;
  @override
  Widget build(BuildContext context) {
    final source = _list(brief['sources']).first;
    return InkWell(
      onTap: () => openLink(context, source['url'] as String, inApp: true),
      child: Padding(
        padding: const EdgeInsets.only(bottom: 18),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 92, child: PressImage(brief, ratio: 1, icon: true)),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _Kicker(brief['sport'] as String),
            const SizedBox(height: 2),
            Text(brief['title'] as String, style: context.text.titleMedium),
            const SizedBox(height: 4),
            Text(brief['body'] as String, style: context.text.bodyMedium),
            const SizedBox(height: 4),
            Text.rich(TextSpan(children: [TextSpan(text: '${_sources(brief)} '), WidgetSpan(alignment: PlaceholderAlignment.middle, child: Icon(Icons.open_in_new, size: 12, color: context.pv.muted))]), style: context.text.bodySmall),
            if (brief['photo'] case final Json p) Text('${tr('Photo', 'Photo')} : ${p['credit']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.bodySmall!.copyWith(fontSize: 10)),
          ])),
        ]),
      ),
    );
  }
}

class StoryPage extends StatelessWidget {
  const StoryPage(this.edition, this.index, {super.key, required this.onShare});
  final Json edition;
  final int index;
  final void Function(String title) onShare;
  @override
  Widget build(BuildContext context) {
    final stories = _list(edition['stories']), s = stories[index], title = s['title'] as String, slug = edition['slug'] as String;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _Kicker(s['sport'] as String),
      const SizedBox(height: 8),
      Semantics(header: true, child: Text(title, style: context.text.headlineMedium)),
      const SizedBox(height: 10),
      Text(s['chapo'] as String? ?? '', style: context.text.titleMedium!.copyWith(height: 1.45)),
      const SizedBox(height: 10),
      Row(children: [
        Expanded(child: Text('PredVibe AI · ${dateTime(localDate(edition['publishedAt'] as String))}', style: context.text.bodySmall)),
        IconButton(tooltip: tr('Partager', 'Share'), onPressed: () => onShare(title), icon: const Icon(Icons.share_outlined)),
      ]),
      const SizedBox(height: 6),
      PressImage(s, credit: true),
      const SizedBox(height: 18),
      SelectableText(s['body'] as String, style: context.text.bodyLarge!.copyWith(height: 1.6)),
      _Rubric(tr('Lire les articles d’origine', 'Read the original stories')),
      for (final l in _list(s['sources'])) ListTile(
        contentPadding: EdgeInsets.zero,
        leading: const Icon(Icons.article_outlined),
        title: Text(_papers[l['publisher']] ?? l['publisher'] as String),
        subtitle: Text(dateTime(localDate(l['date'] as String))),
        trailing: const Icon(Icons.open_in_new, size: 18),
        onTap: () => openLink(context, l['url'] as String, inApp: true),
      ),
      if (index + 1 < stories.length) ...[
        _Rubric(tr('À lire ensuite', 'Next')),
        InkWell(
          onTap: () => context.pushReplacement('/journal/$slug/${index + 1}'),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: 120, child: PressImage(stories[index + 1])),
            const SizedBox(width: 12),
            Expanded(child: Text(stories[index + 1]['title'] as String, style: context.text.titleMedium)),
          ]),
        ),
      ],
      const SizedBox(height: 20),
      OutlinedButton(onPressed: () => context.go('/journal'), child: Text(tr('Retour à la une', 'Back to front page'))),
    ]);
  }
}
