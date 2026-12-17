import 'package:intl/intl.dart';

/// Langue courante ; changée par SettingsNotifier, qui reconstruit toute l'app.
String appLang = 'fr';

String tr(String fr, String en) => appLang == 'en' ? en : fr;

final _thousands = RegExp(r'\B(?=(\d{3})+(?!\d))');

/// 10 000 en français (espace fine insécable), 10,000 en anglais.
String num0(num n) => '${n < 0 ? '−' : ''}${n.round().abs().toString().replaceAll(_thousands, tr('\u202f', ','))}';
String vc(num n) => '${num0(n)}\u00a0VC';
String signedVc(num n) => '${n > 0 ? '+' : ''}${vc(n)}';
String factor(num f) => '×${f.toStringAsFixed(2).replaceAll('.', tr(',', '.'))}';
String percent(num part, num total) => total == 0 ? '–' : '${(100 * part / total).round()}${tr('\u202f', '')}%';

DateTime localDate(Object iso) => DateTime.parse(iso as String).toLocal();
String hour(DateTime d) => DateFormat.Hm(appLang).format(d);
String dayMonth(DateTime d) => DateFormat.MMMd(appLang).format(d);
String dateTime(DateTime d) => '${dayMonth(d)} · ${hour(d)}';

String dayLabel(DateTime d, {bool short = false}) {
  final n = DateTime.now();
  final diff = DateTime.utc(d.year, d.month, d.day).difference(DateTime.utc(n.year, n.month, n.day)).inDays;
  return switch (diff) {
    0 => tr(short ? 'Auj.' : 'Aujourd’hui', 'Today'),
    1 => tr('Demain', short ? 'Tmrw' : 'Tomorrow'),
    -1 => tr('Hier', short ? 'Yday' : 'Yesterday'),
    _ => DateFormat(short ? 'E d' : 'EEEE d MMMM', appLang).format(d),
  };
}

String ago(DateTime d) {
  final m = DateTime.now().difference(d).inMinutes;
  if (m < 1) return tr('à l’instant', 'just now');
  if (m < 60) return tr('il y a $m min', '$m min ago');
  if (m < 1440) return tr('il y a ${m ~/ 60} h', '${m ~/ 60} h ago');
  return dayMonth(d);
}

String ordinal(int n) => tr(n == 1 ? '1er' : '${n}e', switch (n % 100) {
  11 || 12 || 13 => '${n}th',
  _ => '$n${const ['th', 'st', 'nd', 'rd', 'th', 'th', 'th', 'th', 'th', 'th'][n % 10]}',
});

String plural(int n, String fr, String frs, String en, String ens) => '${num0(n)} ${tr(n > 1 ? frs : fr, n == 1 ? en : ens)}';

// ---- vocabulaire du jeu
String marketName(String key) => switch (key.split(':').first) {
  '1N2' => tr('Résultat', 'Result'),
  'ML' => tr('Vainqueur', 'Winner'),
  final s when s.startsWith('HC') => tr('Écart', 'Handicap'),
  'DC' => tr('Double chance', 'Double chance'),
  'BTTS' => tr('Les deux marquent', 'Both teams score'),
  'CS' => tr('Score exact', 'Exact score'),
  _ => tr('Total', 'Total'),
};

/// HC-4.5 : −4,5 pour l'équipe à domicile, +4,5 pour l'autre.
String _line(String m, int side) {
  final v = double.parse(m.substring(2)) * side;
  return '${v > 0 ? '+' : '−'}${v.abs().toStringAsFixed(1).replaceAll('.', tr(',', '.'))}';
}

String selectionName(String key, String home, String away) {
  final p = key.split(':');
  final line = p[0].startsWith('OU') ? p[0].substring(2).replaceAll('.', tr(',', '.')) : '';
  return switch ((p[0], p[1])) {
    ('1N2' || 'ML', '1') => home,
    ('1N2', 'N') => tr('Match nul', 'Draw'),
    ('1N2' || 'ML', _) => away,
    (final m, '1') when m.startsWith('HC') => '$home ${_line(m, 1)}',
    (final m, _) when m.startsWith('HC') => '$away ${_line(m, -1)}',
    ('DC', '1N') => tr('$home ou nul', '$home or draw'),
    ('DC', 'N2') => tr('$away ou nul', '$away or draw'),
    ('DC', _) => tr('$home ou $away', '$home or $away'),
    ('BTTS', 'Y') => tr('Oui', 'Yes'),
    ('BTTS', _) => tr('Non', 'No'),
    ('CS', final s) => s.replaceAll('-', ' – '),
    (_, 'O') => tr('Plus de $line', 'Over $line'),
    _ => tr('Moins de $line', 'Under $line'),
  };
}

String trophyName(String c) => switch (c) {
  'analyst' => tr('Analyste', 'Analyst'),
  'sniper' => 'Sniper',
  'captain' => tr('Capitaine', 'Captain'),
  'champion' => 'Champion',
  'explorer' => tr('Explorateur', 'Explorer'),
  _ => 'Fair-play',
};
String trophyRule(String c) => switch (c) {
  'analyst' => tr('20 pronostics classés corrects', '20 correct ranked picks'),
  'sniper' => tr('5 scores exacts', '5 exact scores'),
  'captain' => tr('Une ligue créée avec 3 membres', 'A league you created reaches 3 members'),
  'champion' => tr('Premier d’une saison officielle', 'First in an official season'),
  'explorer' => tr('Des pronostics résolus dans 3 sports', 'Settled picks in 3 sports'),
  _ => tr('Une ligue jouée jusqu’au bout', 'A league played to the end'),
};

String ledgerName(String k) => switch (k) {
  'welcome' => tr('Capital de bienvenue', 'Welcome balance'),
  'weekly' => tr('Recharge du lundi', 'Monday top-up'),
  'stake' => tr('Jetons engagés', 'Tokens played'),
  'payout' => tr('Pronostic réussi', 'Correct pick'),
  'refund' => tr('Jetons rendus', 'Tokens returned'),
  'correction' => tr('Correction de résultat', 'Result correction'),
  'level' => tr('Niveau atteint', 'Level reached'),
  'grade' => tr('Nouveau grade', 'New grade'),
  'squad_win' => tr('Ligue remportée', 'League won'),
  _ => tr('Ajustement de l’équipe', 'Team adjustment'),
};
