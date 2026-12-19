-- Ces fonctions passent par predvibe_rpc.budget(), qui enregistre chaque appel dans app.rpc_limits.
-- Déclarées STABLE, PostgREST les exécutait en transaction lecture seule : « cannot execute INSERT in a read-only transaction ».
alter function public.my_division() volatile;
alter function public.hall_of_fame() volatile;
alter function public.vibeai_player() volatile;
alter function public.vibeai_teams() volatile;
alter function public.vibeai_compare(integer, integer, integer) volatile;
