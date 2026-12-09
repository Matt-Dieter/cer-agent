-- Tarif propre à chaque étudiant : 2 000 FCFA les 5 crédits pour les 8 premiers inscrits (tarif garanti), 2 500 pour tous les suivants.
alter table public.etudiants add column if not exists prix_recharge integer not null default 2500;
update public.etudiants set prix_recharge = 2000 where cree_le <= '2026-12-09T12:00:00Z';
-- (aucun droit d'écriture donné aux étudiants sur cette colonne : seul l'admin la change, en SQL)

create or replace function public.tarif_actuel() returns table (prix integer, credits integer, places_restantes integer)
language sql stable security definer set search_path = '' as $$
  select e.prix_recharge, 5, 0 from public.etudiants e where e.id = auth.uid() and e.actif;
$$;

drop function if exists public.admin_lister_acces();
create or replace function public.admin_lister_acces()
returns table (email text, ajoute_le timestamptz, inscrit boolean, moodle_relie boolean, actif boolean, role text, nom text, promotion text, credits integer, prix integer)
language sql stable security definer set search_path = '' as $$
  select a.email, a.ajoute_le, e.id is not null, coalesce(e.moodle_relie, false), coalesce(e.actif, true), coalesce(e.role, 'etudiant'),
         trim(coalesce(e.prenoms, '') || ' ' || coalesce(e.nom, '')), (regexp_match(a.email, '@(\d{4})\.'))[1], e.credits, coalesce(e.prix_recharge, 2500)
  from public.acces a left join public.etudiants e on e.email = a.email
  where prive.est_admin()
  order by a.ajoute_le desc;
$$;
revoke all on function public.admin_lister_acces() from public, anon;
grant execute on function public.admin_lister_acces() to authenticated;
