-- Une équipe de jeunes, réserve ou féminine n'est jamais rapprochée de l'équipe première du même club.
create function app.is_side_team(p text) returns boolean language sql immutable set search_path = app, pg_temp as $$
  select p ~* '\m(U-?(1[0-9]|2[0-3])|W|women|femenino|feminin|frauen|femminile|youth|reserves?|II|B|primavera)\M' $$;

create or replace function app.match_fixture(p_kickoff timestamptz, p_home text, p_away text) returns uuid language plpgsql stable set search_path = app, pg_temp as $$
declare ids uuid[];
begin
  select array_agg(f.id) into ids from app.fixtures f join app.teams h on h.id = f.home_id join app.teams a on a.id = f.away_id
    join app.competitions c on c.id = f.competition_id
    where c.sport = 'football' and f.kickoff between p_kickoff - interval '30 minutes' and p_kickoff + interval '30 minutes'
      and app.name_words(h.name) && app.name_words(p_home) and app.name_words(a.name) && app.name_words(p_away)
      and app.is_side_team(h.name) = app.is_side_team(p_home) and app.is_side_team(a.name) = app.is_side_team(p_away);
  return case when array_length(ids, 1) = 1 then ids[1] end;
end $$;
revoke all on function app.is_side_team(text) from public;
