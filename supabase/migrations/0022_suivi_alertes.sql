-- Suivi complet dans les alertes : CER détecté, rédaction lancée, CER prêt, rédaction impossible, crédits épuisés.
-- L'étudiant reçoit ce qui le concerne ; les administrateurs reçoivent tout, avec le nom de l'étudiant.
alter table public.notifications drop constraint if exists notifications_type_check;
alter table public.notifications add constraint notifications_type_check
  check (type in ('depose','redepose','echec','detecte','redaction','pret','erreur','credits'));

create or replace function prive.notifier(p_etudiant uuid, p_type text, p_titre text, p_message text, p_prosit uuid,
                                          p_pour_etudiant boolean, p_titre_admin text)
returns void language plpgsql security definer set search_path = '' as $$
declare v_nom text;
begin
  select coalesce(nullif(trim(coalesce(prenoms,'') || ' ' || coalesce(nom,'')), ''), email) into v_nom from public.etudiants where id = p_etudiant;
  if p_pour_etudiant then
    insert into public.notifications (etudiant_id, type, titre, message, prosit_id) values (p_etudiant, p_type, p_titre, p_message, p_prosit);
  end if;
  insert into public.notifications (etudiant_id, type, titre, message, prosit_id)
    select e.id, p_type, p_titre_admin, v_nom || ' · ' || p_message, p_prosit
    from public.etudiants e where e.role = 'admin' and e.actif and (e.id <> p_etudiant or not p_pour_etudiant);
end $$;
revoke all on function prive.notifier(uuid, text, text, text, uuid, boolean, text) from public, anon, authenticated;

create or replace function prive.libelle_prosit(p uuid) returns text language sql stable security definer set search_path = '' as $$
  select coalesce((select case when numero > 0 then 'Prosit ' || numero || ' (' || notion || ')' else notion end from public.prosits where id = p), 'CER');
$$;

-- CER détecté : un étudiant rejoint (ou crée) un prosit
create or replace function prive.suivi_membre() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if tg_op = 'INSERT' and new.invitation = 'accepte' then
    perform prive.notifier(new.etudiant_id, 'detecte', 'Nouveau CER à rendre', prive.libelle_prosit(new.prosit_id) || ' : détecté sur Moodle.',
                           new.prosit_id, false, 'CER détecté');
  elsif tg_op = 'UPDATE' and old.fichier is null and new.fichier is not null then
    perform prive.notifier(new.etudiant_id, 'pret', 'Ton CER est rédigé', prive.libelle_prosit(new.prosit_id) || ' : rédigé, dépôt sur Moodle en cours.',
                           new.prosit_id, true, 'CER rédigé');
  end if;
  return new;
end $$;
create trigger suivi_membre after insert or update of fichier on public.prosit_membres for each row execute function prive.suivi_membre();

-- Rédaction lancée ou impossible : un message par étudiant concerné
create or replace function prive.suivi_prosit() returns trigger language plpgsql security definer set search_path = '' as $$
declare m public.prosit_membres;
begin
  if new.statut = 'en_attente' and old.statut is distinct from 'en_attente' and old.statut is distinct from 'en_redaction' then
    for m in select * from public.prosit_membres where prosit_id = new.id loop
      if prive.a_rediger(m) then
        perform prive.notifier(m.etudiant_id, 'redaction', 'Rédaction lancée', prive.libelle_prosit(new.id) || ' : rédaction au prochain passage.',
                               new.id, false, 'Rédaction lancée');
      end if;
    end loop;
  elsif new.statut = 'erreur' and old.statut is distinct from 'erreur' then
    for m in select * from public.prosit_membres where prosit_id = new.id and invitation = 'accepte' and not annule loop
      perform prive.notifier(m.etudiant_id, 'erreur', 'Rédaction impossible',
                             prive.libelle_prosit(new.id) || ' : ' || coalesce(new.a_relire->>0, 'erreur de rédaction'), new.id, true, 'Rédaction impossible');
    end loop;
  end if;
  return new;
end $$;
create trigger suivi_prosit after update of statut on public.prosits for each row execute function prive.suivi_prosit();

-- Crédits épuisés
create or replace function prive.suivi_credits() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.credits <= 0 and old.credits > 0 then
    perform prive.notifier(new.id, 'credits', 'Plus de crédits', 'Plus de crédits : les prochains CER ne seront pas rédigés avant une recharge.',
                           null, true, 'Crédits épuisés');
  end if;
  return new;
end $$;
create trigger suivi_credits after update of credits on public.etudiants for each row execute function prive.suivi_credits();
