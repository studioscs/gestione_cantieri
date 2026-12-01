-- ============================================================
-- Calendario delle verifiche (abbonamento iCalendar per Apple/Google)
-- La funzione restituisce i rimandi a verifica fissati negli ODS e nei
-- verbali dei cantieri di cui l'utente fa parte. L'utente e' riconosciuto
-- da un codice segreto personale salvato nei suoi metadati di accesso
-- (auth.users.raw_user_meta_data->>'calendario_token'), mai nelle tabelle
-- dell'app: nessuna nuova tabella, nulla da copiare/ripristinare.
-- La usa la Edge Function «calendario-verifiche», che produce il file .ics.
-- Solo aggiunte: idempotente.
-- ============================================================
create or replace function public.calendario_eventi(p_token text)
returns table(uid text, giorno date, ora text, titolo text, descrizione text, luogo text)
language sql
stable
security definer
set search_path = public
as $$
  with u as (
    select id from auth.users
    where length(coalesce(p_token,'')) >= 32
      and raw_user_meta_data->>'calendario_token' = p_token
    limit 1
  ), c as (
    select ca.id, ca.nome, ca.codice_commessa, ca.indirizzo, ca.comune,
           cu.ruolo::text as ruolo, coalesce(cu.anche_cse,false) as anche_cse
    from public.cantiere_utenti cu
    join u on u.id = cu.utente_id
    join public.cantieri ca on ca.id = cu.cantiere_id
  )
  -- Ordini di servizio: verifica dell'adempimento (DL e DO)
  select 'ods-'||o.id,
         (o.dati_ods->'verifica'->>'data')::date,
         nullif(o.dati_ods->'verifica'->>'ora',''),
         'Verifica ODS'||coalesce(' n. '||o.numero,'')||' — '||c.nome,
         'Verifica dell''adempimento dell''Ordine di Servizio'||coalesce(' n. '||o.numero,'')
           ||coalesce(' del '||to_char(o.data,'DD/MM/YYYY'),'')||coalesce(': '||o.oggetto,'')
           ||'. Eseguire il sopralluogo e redigere il verbale di verifica. Cantiere: '||c.nome,
         concat_ws(', ', nullif(c.indirizzo,''), nullif(c.comune,''))
  from public.ods o
  join c on c.id = o.cantiere_id
  where c.ruolo in ('dl','do')
    and o.dati_ods->'verifica'->>'data' ~ '^\d{4}-\d{2}-\d{2}$'
  union all
  -- Verbali: nuova verifica / sopralluogo fissati nel verbale
  select 'verbale-'||v.id||'-'||k.campo,
         (v.dati_extra->>k.campo)::date,
         nullif(v.dati_extra->>k.campo_ora,''),
         k.titolo||' — '||c.nome,
         'Fissata nel verbale'||coalesce(' n. '||v.numero,'')||coalesce(' del '||to_char(v.data,'DD/MM/YYYY'),'')
           ||coalesce(' — '||v.oggetto,'')
           ||coalesce('. '||nullif(v.dati_extra->>k.campo_scopo,''),'')
           ||'. Cantiere: '||c.nome,
         concat_ws(', ', nullif(c.indirizzo,''), nullif(c.comune,''))
  from public.verbali v
  join c on c.id = v.cantiere_id
  cross join lateral (values
    ('prossima_verifica_data',     'prossima_verifica_ora',     'prossima_verifica_scopo',     'Verifica stato dei luoghi'),
    ('csl_prossima_verifica_data', 'csl_prossima_verifica_ora', 'csl_prossima_verifica_scopo', 'Verifica stato dei luoghi'),
    ('prossimo_sopralluogo_data',  'prossimo_sopralluogo_ora',  'disposizioni_aggiuntive',     'Sopralluogo di verifica'),
    ('data_verifica',              'ora_verifica',              'termine',                     'Verifica interventi correttivi (CSE)')
  ) as k(campo, campo_ora, campo_scopo, titolo)
  where v.dati_extra->>k.campo ~ '^\d{4}-\d{2}-\d{2}$'
    and (
      (v.tipo like 'cse\_%' and (c.ruolo = 'cse' or c.anche_cse))
      or (v.tipo not like 'cse\_%' and c.ruolo in ('dl','do'))
    );
$$;

revoke all on function public.calendario_eventi(text) from public;
grant execute on function public.calendario_eventi(text) to anon, authenticated;
