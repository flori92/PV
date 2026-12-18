# PredVibe · Revue de sécurité du 18 décembre 2026

Le point de départ est la révision `0ae0f43`. Les contrôles PostgreSQL et la protection contre les mots de passe compromis sont actifs dans PredVibe sur Supabase. La vérification complémentaire distingue les protections actives des contrôles restant à effectuer.

## Skills et agents utilisés

- Skill Cursor `review-security` → agent **Security Review** (diff non commité).
- Agent **Sentinel** (revue défensive back-office / RPC / MFA).
- Références méthodologiques déjà citées : Masriyan threat-model, OWASP, Cloudflare security-audit, Anthropic security-review.

Correctifs issus de la revue du 18/12 : migration `20261218120100_harden_access.sql` toujours rejouable (plus de garde `$replay$` qui sautait les remplacements), octroi immédiat d’invitation sous `FOR SHARE` pour fermer le TOCTOU après révocation du superadmin.

## Contrôles et décisions

| Priorité | Périmètre et responsable | Comportement attendu après mise à jour | Preuve ou contrôle |
| --- | --- | --- | --- |
| Haute | Accès au back-office · administration | Seul un superadmin avec double authentification invite. Une invitation non consommée expire après sept jours et devient caduque à la perte du rôle. Elle ne remplace aucun rôle déjà attribué. Un staff suspendu n’a plus aucun pouvoir d’administration, et un signalement ne peut pas suspendre un superadmin. | Tests des invitations valides, expirées, des rôles modifiés et du refus sans MFA. |
| Haute | Développement · exploitation | Le serveur local et la recette se connectent respectivement à pv_dev et pv_test sur la boucle locale. Les réinitialisations refusent une autre base ou un hôte distant. | Tests de la sélection de base, contrôles Bash dans la CI. |
| Moyenne | Tickets · serveur | La version du coefficient et la clé de requête sont obligatoires. Un bulletin incomplet ne crée aucun ticket et ne débite rien. | Contrôle du solde et du nombre de tickets après refus. |
| Moyenne | Résidence · application | Pays choisi explicitement. La ville est facultative. Le classement municipal conserve la ville saisie uniquement sur sa propre ligne. L’appartenance au groupe local reste déductible. | Test d’inscription, classements, confidentialité, accès aux coupes et égalité des calendriers. |
| Prévention | PostgreSQL · exploitation | Les 11 fonctions internes signalées ont un chemin de recherche fixe. Les comptes clients ne peuvent pas appeler directement les fonctions privées. | Vérification de pg_proc, des droits et de la sécurité par ligne après reconstruction complète. |
| Prévention | Web et intégration continue · exploitation | Les pages restreignent les permissions du navigateur et les formulaires. Le site vitrine désactive les scripts. Les jobs ne conservent pas les identifiants Git. | Contrôler les en-têtes HTTP des trois sites après publication. |

## Résultats

- 47 tests serveur et connecteurs réussis sur PostgreSQL 16.14 isolé avec les migrations du projet et la simulation locale des services Supabase. Les données de test étaient fictives.
- 25 tests Flutter réussis, avec l’environnement de test du SDK 3.50.3. Les deux étapes techniques de préparation et de fermeture sont exclues du décompte.
- Compilation du back-office jusqu’au format intermédiaire Dart. La publication Cloudflare, les envois de courriels, les tests sur téléphone et un test en conditions réelles du MFA restent hors de cette recette.
- À zéro VC, un score gratuit peut faire franchir un niveau et rétablir les 100 VC nécessaires à un ticket. Le test du lundi couvre la recharge unique, le plafond de 20 000 VC et les inscriptions de la semaine.

## État de la production Supabase

Les migrations `20261218094821_harden_access` et `20261218095430_staff_sessions` sont appliquées sur PostgreSQL 17.12. La première fixe les chemins de recherche, restreint les fonctions privées et protège les invitations, les tickets et la ville des joueurs. Une invitation valide restait en attente au contrôle. La seconde lie les droits du back-office au compte, au niveau de double authentification et à la session Supabase.

| Vérification après les deux premières migrations | Résultat initial |
|---|---|
| Chemins de recherche non fixés | 0, contre 11 initialement |
| Tables applicatives sous RLS | 43 sur 43 |
| Fonctions privées directement exécutables par les rôles clients | 0 |
| RPC PredVibe accessibles sans connexion | 0 |
| Fonctions worker accessibles par les joueurs | 0 |
| Accès d’administration | 38 opérations protégées et une fonction de démarrage limitée à la session courante |
| Protection par session des bannières | Vérifiée sur la fonction utilisée par les deux politiques de stockage |
| Tâches planifiées dans les dix minutes du contrôle | 25 succès et aucun échec |
| Écarts de solde avec le registre | 0 |

La [protection des mots de passe compromis](https://supabase.com/docs/guides/auth/password-security#password-strength-and-leaked-password-protection) est activée pour les inscriptions et les changements de mot de passe. Le contrôle Supabase ne remonte plus cette alerte. Les mots de passe existants n’ont pas été réinitialisés.

## Vérification complémentaire du 18 décembre

L’historique de production contient les migrations `20261218101206` et `20261218132000`. Au contrôle, aucune fonction publique exécutée avec les droits de son propriétaire n’est accessible à `anon` ou `authenticated`. L’analyse Supabase a terminé sans avertissement ni alerte critique. Les [87 avertissements initiaux](https://supabase.com/docs/guides/database/database-linter?lint=0029_authenticated_security_definer_function_executable) ont disparu. Le schéma interne `predvibe_rpc` garde les implémentations privilégiées. Le rôle `authenticated` n’a pas le droit d’utiliser ce schéma directement. Maintenir les tests par rôle, session et propriétaire des données à chaque ajout de fonction.

Supabase Auth limite désormais chaque adresse IP à 24 demandes d’inscription ou de connexion et à 20 vérifications de codes ou liens par période de cinq minutes. Le seuil de renouvellement des sessions reste à 150. Suivre les refus HTTP 429, notamment sur les réseaux mobiles où plusieurs utilisateurs peuvent partager une adresse IP. Les quotas applicatifs de `app.rpc_limits` couvrent les actions prévues par les migrations. Une transaction annulée ne consomme pas le quota. Le CAPTCHA reste désactivé tant que les différents clients ne fournissent pas tous un jeton valide.

Les réponses des trois sites Cloudflare Pages (vitrine, application, administration) contiennent les en-têtes CSP, Permissions-Policy et X-Frame-Options DENY. La CSP de l’application et de l’administration restreint notamment les cadres parents et les formulaires. Elle ne limite pas toutes les sources de scripts. L’APK local contrôlé porte une signature Android Debug. Réserver cet APK aux essais et vérifier la signature de production sur le prochain binaire avant diffusion.

Les [43 tables avec RLS sans politique](https://supabase.com/docs/guides/database/database-linter?lint=0008_rls_enabled_no_policy) sont privées et utilisées par les RPC. Ne pas ajouter de politique permissive pour faire disparaître cette information.

## Reconstruction et prochaine livraison

Supabase a attribué aux deux migrations des heures UTC antérieures à celles de deux scripts déjà installés. Pour reconstruire une base vide dans l’ordre des noms de fichiers, le script local `20261218120100_harden_access.sql` rejoue les protections dépendant du module des invitations et des bannières après sa création. Il remplace ces fonctions à chaque passage : il n’y a plus de sortie anticipée. L’historique distant a été conservé.

Avant chaque livraison, valider la CI PostgreSQL 17 et les scripts Bash, puis vérifier les en-têtes Cloudflare et les parcours de connexion sur appareil réel. Aucune déconnexion générale n’a été déclenchée.

## Méthode et limites

La revue a utilisé les consignes défensives de [Masriyan](https://github.com/Masriyan/Claude-Code-CyberSecurity-Skill/tree/main/skills/38-threat-model-review), [OWASP](https://github.com/agamm/claude-code-owasp), [Cloudflare](https://github.com/cloudflare/security-audit-skill) et [Anthropic](https://github.com/anthropics/claude-code-security-review). Elle couvre le code et les contrôles ciblés ci-dessus. Aucun agent externe n’a reçu le code ou les données. La vidéo fournie était inaccessible. La revue n’inclut ni test d’intrusion ni inventaire exhaustif des avis de sécurité des dépendances.
