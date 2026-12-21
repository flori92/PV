-- Dans une même journée, les vidéos lisibles dans l'app passent avant celles que leur chaîne réserve à YouTube.
create or replace function app.videos_of(p_me uuid, p_kind text, p_sport text) returns jsonb language sql stable set search_path = app, pg_temp as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', id, 'title', title, 'channel', name, 'embed', embed, 'at', published_at, 'fixture', fixture_id) order by rank), '[]') from (
    select x.*, row_number() over (order by published_at::date desc, mine desc, embed desc, fixture_id is null, published_at desc) rank from (
      select v.id, v.title, v.published_at, v.fixture_id, c.name, c.embed,
        exists (select 1 from team_follows t where t.user_id = p_me and (t.team_id = c.team_id or t.team_id in (f.home_id, f.away_id))) mine,
        -- Une seule chaîne ne doit pas remplir la rubrique, ni un même match revenir trois fois.
        row_number() over (partition by v.channel, v.published_at::date order by v.fixture_id is null, v.published_at desc) by_channel,
        row_number() over (partition by coalesce(v.fixture_id::text, v.id) order by c.embed desc, c.team_id is not null, v.published_at desc) by_match
      from videos v join video_channels c on c.id = v.channel and c.active left join fixtures f on f.id = v.fixture_id left join competitions k on k.id = f.competition_id
      where v.kind = p_kind and not v.short and v.published_at > now() - interval '7 days'
        and (p_sport is null or c.sport = p_sport or (c.sport = 'multi' and k.sport = p_sport))) x
    where by_channel <= 4 and by_match = 1 order by rank limit 15) r
$$;
