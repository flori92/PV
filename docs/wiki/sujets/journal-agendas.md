---
maj: 2026-12-21
sources: [docs/JOURNAL-17.md, supabase/functions/vibe-desk, commit 4a48836]
---
# Journal PredVibe AI et agendas des 17 disciplines

Fusionné le 21/12 depuis la branche de Codex. La fonction `vibe-desk` (v1), le bucket privé et la tâche de 5 minutes sont déjà en production, **à vide** : le journal est coupé, aucun flux activé. Secrets existants au 21/12 : seulement API_FOOTBALL_KEY et FOOTBALL_DATA_KEY.

- **Journal** : deux éditions par jour (7 h et 18 h, heure de Douala). Le service cherche les nouvelles sur dix médias choisis (via Perplexity), puis Gemini rédige une synthèse en français et un second passage la relit. Des garde-fous refusent l'édition si un chiffre n'est pas dans les sources, si un texte est copié, ou s'il manque des médias ou des sports différents. Arrêt immédiat : `PV_NEWS=off`.
- **Agendas** : F1 et sports mécaniques, boxe, athlétisme, cyclisme et golf en consultation seule ; aucun marché ni règlement n'en découle.
- **Catalogue resserré à 17 disciplines** : l'app masque huit sports (AFL, netball, badminton, hockey sur gazon, tennis de table, crosse, fléchettes, snooker). Côté serveur, ils étaient déjà coupés au 21/12 (aucune compétition active, aucun match ni pronostic en attente), probablement par `tools/scope17.sql` lancé hors back-office. Le serveur et l'app proposent donc les mêmes sports.
- **Activation** (dans l'ordre) :
  1. déployer la fonction `vibe-desk` et son bucket privé ;
  2. lancer `tools/install_desk.sql` ;
  3. renseigner les secrets ;
  4. recompiler avec `--dart-define=PV_DESK=true`.

  Sans ce dernier réglage, l'app ne montre rien du journal (choix fait lors de la relecture, pour ne pas afficher un service mort).
- **Budget** prévu : environ 89 € par mois si tous les flux payants sont pris (`node tools/budget.mjs`). Rien n'est souscrit.
- **À vérifier avant activation** : droits sur les extraits de presse et sur les données, éligibilité à PandaScore, relecture des premières éditions.
