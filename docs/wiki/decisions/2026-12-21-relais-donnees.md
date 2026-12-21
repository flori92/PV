---
maj: 2026-12-21
sources: [docs/SOURCES.md, supabase/functions/sync, supabase/migrations/20261221120000_multi_source_feeds.sql]
---
# Relais de données sans API-Sports

Le 21/12/2026, API-Sports restant suspendue, PredVibe ne recrée pas de compte et ne scrape pas de sites de scores. Le direct et les résultats passent par TheSportsDB, football-data.org, OpenLigaDB, SportsDataverse et nflverse. Un résultat absent reste en attente plutôt que d'être inventé.

Les compositions et le fil d'événements, qui dépendaient d'API-Football, restent indisponibles tant qu'aucune source autorisée ne les fournit.
