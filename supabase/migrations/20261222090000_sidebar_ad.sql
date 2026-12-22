-- Emplacement à droite du ticket, sur ordinateur. Annonce maison en attendant de vrais annonceurs.
alter table app.ads drop constraint ads_placement_check;
alter table app.ads add constraint ads_placement_check check (placement in ('sidebar', 'home', 'match', 'trends'));
insert into app.ads (advertiser, title_fr, title_en, body_fr, body_en, link, placement, starts_at, ends_at)
values ('PredVibe', 'Votre marque ici', 'Your brand here', 'Touchez des fans de sport, sans ciblage. Paris et jeux d’argent exclus.', 'Reach sports fans, with no targeting. Betting and gambling excluded.',
  'https://predvibe.app/annonceurs/', 'sidebar', now(), now() + interval '1 year');
update app.settings set value = 'true' where key = 'ads_enabled';
