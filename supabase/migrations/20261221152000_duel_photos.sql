-- Photos libres de vraies confrontations passées, choisies à l'œil.
insert into app.card_photos (team_id, versus_id, kind, url, caption, credit, page)
select h.id, a.id, 'match', v.url, v.caption, v.credit, v.page from (values
  (495, 'Anaheim Ducks', 3340, 'Vegas Golden Knights', '/stades/d205052858.webp', 'Anaheim – Vegas, 13 octobre 2024', 'Dialh · CC BY 4.0 · Wikimedia Commons', 'https://commons.wikimedia.org/wiki/File:Anaheim_Ducks_at_Vegas_Golden_Knights_October_13_2024.jpg'),
  (475, 'Orlando Magic', 480, 'Toronto Raptors', '/stades/d79559129.webp', 'Orlando – Toronto, 12 novembre 2010', 'inazakira · CC BY-SA 2.0 · Wikimedia Commons', 'https://commons.wikimedia.org/wiki/File:Orlando_Magic_v.s._Toronto_Raptors_(5171441450).jpg'),
  (2978, 'Oklahoma City Thunder', 4122, 'Milwaukee Bucks', '/stades/d148113060.webp', 'Oklahoma City – Milwaukee, mars 2024', 'Michael Barera · CC BY-SA 4.0 · Wikimedia Commons', 'https://commons.wikimedia.org/wiki/File:Oklahoma_City_Thunder_vs._Milwaukee_Bucks_March_2024_01_(arena).jpg'),
  (21146, 'Seattle Kraken', 487, 'Philadelphia Flyers', '/stades/d143757266.webp', 'Philadelphie – Seattle, 29 décembre 2023', 'Jenn G from Seattle, WA · CC BY-SA 2.0 · Wikimedia Commons', 'https://commons.wikimedia.org/wiki/File:Philadelphia_Flyers_at_Seattle_Kraken_-_December_29,_2023_-_Carter_Hart_(53431067537).jpg'),
  (44, 'Indianapolis Colts', 61, 'Jacksonville Jaguars', '/stades/d53196555.webp', 'Jacksonville – Indianapolis, 2010', 'VeeDrummer · CC BY-SA 3.0 · Wikimedia Commons', 'https://commons.wikimedia.org/wiki/File:Jacksonville_Jaguars_vs_Indianapolis_Colts_2010_-_panoramio.jpg'),
  (5290, 'Juventus', 5297, 'Genoa CFC', '/stades/d58932393.webp', 'Juventus – Genoa, 2016-2017', 'Save the Dream from Doha, Qatar · CC BY 2.0 · Wikimedia Commons', 'https://commons.wikimedia.org/wiki/File:Serie_A_2016-17_-_Juventus_v_Genoa.jpg'),
  (5288, 'Como 1907', 5300, 'SSC Napoli', '/stades/d201257734.webp', 'Côme – Naples', 'Fredello · CC BY 4.0 · Wikimedia Commons', 'https://commons.wikimedia.org/wiki/File:Napoli_Como_Serie_A_2024-2025.jpg')
) v(h, home, a, away, url, caption, credit, page)
join app.teams h on h.id = v.h and v.home in (h.name, h.label) join app.teams a on a.id = v.a and v.away in (a.name, a.label)
on conflict do nothing;
