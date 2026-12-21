# Affiches et suivi des 17 sports

## Sélection des images

Les 18 illustrations originales générées pour PredVibe représentent des sportifs fictifs. L’application sélectionne un visuel par sport et varie le football selon la rencontre. Les neuf photos d’archives sous licence CC BY ont été trouvées via Openverse et proviennent de Flickr et Wikimedia Commons. Elles illustrent le club à domicile, sans attester du lieu exact, de la date, de la composition ou des joueurs du jour. Le cartouche « Archive » permet de les reconnaître. Les photos ont été réencodées en WebP et sont recadrées à l’écran. Les crédits sont accessibles dans l’application.

- Rechercher des candidats avec `node tools/photos.mjs "nom du stade"`. Cette commande ne publie aucune image.
- Sur la page d’origine, contrôler l’auteur, la licence, le contexte et les droits des personnes ou marques visibles. Écarter les images ambiguës ou trompeuses. Privilégier les stades ou l’action sportive en contexte éditorial.
- Ajouter le WebP local sous `apps/mobile/assets/images/poster-<photo>.webp`, compléter `docs/photo-licenses.json` avec l’empreinte du WebP et reporter les alias et crédits dans `apps/mobile/lib/core/photo_catalog.dart`. Tester avec `node tools/photos.mjs --check` et les tests Flutter.
- Pour retirer une photo, supprimer ces entrées et le fichier, puis republier. Le visuel générique prend le relais. Les clients n’interrogent aucune banque d’images.

## Couverture

Appliquer les migrations dans l’ordre puis déployer `vibe-desk` et exécuter `tools/install_desk.sql` avec le stockage privé et les secrets Vault existants. La tâche de cinq minutes réserve au plus deux agendas éligibles par passage. Les calendriers TheSportsDB utilisent la même autorisation et le même quota que le connecteur principal. Rafraîchissement après six heures, douze si vide, délai croissant en cas d’erreur. Le cache expire après 48 heures. Ces agendas sont informatifs et ne valident aucun score.

La collecte dépend des autorisations, des saisons et des quotas. Une réponse vide ne prouve aucune couverture en direct. Les sources TEST ne conviennent qu’au pilote autorisé. Avant diffusion commerciale, confirmer les droits de redistribution, remplacer les accès de test puis retirer l’autorisation des sources TEST. Les flux suspendus restent désactivés. L’agenda fonctionne indépendamment du journal IA.

## Exploitation

Consulter Sources dans le back-office ou utiliser les requêtes suivantes avec un rôle d’administration. Les instantanés sont conservés 90 jours et mis à jour à la minute 17 de chaque heure.

```sql
select * from app.sports_coverage order by state, sport;
select feed, attempted, last_ok, failures, next_run, events, horizon
from app.agenda_health order by next_run;
select sample,report from app.coverage_history order by sample desc limit 24;
```

Traiter en priorité les résultats à vérifier, puis les flux périmés. Une rencontre programmée depuis plus de six heures figure dans le compteur des retards pendant la fenêtre de sept jours. Contrôler la source et les reports avant toute décision. Ne jamais fabriquer de score ou d’événement pour remplir une catégorie.
