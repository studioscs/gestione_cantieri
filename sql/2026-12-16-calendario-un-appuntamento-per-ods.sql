-- ============================================================
-- Calendario delle verifiche: UN SOLO appuntamento per ogni ODS.
-- La verifica dell'adempimento di un ODS puo' essere rimandata piu' volte
-- (verifica fissata nell'ODS -> verbale di verifica che fissa un nuovo
-- sopralluogo -> nuovo verbale...): resta solo l'appuntamento fissato
-- dall'ultimo documento della catena (collegamento: verbali.dati_extra
-- ->> 'ods_riferimento_id'). Restano anche le regole di
-- 2026-12-15-calendario-senza-doppioni (un impegno per cantiere e giorno).
-- Solo create or replace: idempotente.
-- ============================================================
create or replace function public.calendario_eventi(p_token text)
returns table(uid text, giorno date, ora text, titolo text, descrizione text, luogo text)
language sql
stable
security definer
set search_path = public
as $$
  -- Un solo impegno per cantiere e giorno: gli eventi che cadono lo stesso
  -- giorno sullo stesso cantiere si uniscono (ora piu' presto, testi uniti).
  select case when count(*)=1 then min(x.uid) else 'giorno-'||x.cantiere_id||'-'||x.giorno end,
         x.giorno,
         min(lpad(x.ora,5,'0')),
         case when count(*)=1 then min(x.titolo)
              else string_agg(distinct split_part(x.titolo,' — ',1), ' + ')||' — '||min(x.cantiere_nome) end,
         string_agg(distinct x.descrizione, E'\n\n')
           ||' — Per cambiare data o ora: gestionale → Il mio studio → I miei appuntamenti (https://studioscs.github.io/gestione_cantieri/).',
         min(x.luogo)
  from (
  select y.* from (
  select z.*, row_number() over (partition by coalesce(z.catena, z.uid)
                                 order by z.ord_data desc nulls last, z.ord_creato desc nulls last) as rn
  from (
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
  select 'ods-'||o.id as uid,
         (o.dati_ods->'verifica'->>'data')::date as giorno,
         nullif(o.dati_ods->'verifica'->>'ora','') as ora,
         'Verifica ODS'||coalesce(' n. '||o.numero,'')||' — '||c.nome as titolo,
         'Verifica dell''adempimento dell''Ordine di Servizio'||coalesce(' n. '||o.numero,'')
           ||coalesce(' del '||to_char(o.data,'DD/MM/YYYY'),'')||coalesce(': '||o.oggetto,'')
           ||'. Eseguire il sopralluogo e redigere il verbale di verifica. Cantiere: '||c.nome as descrizione,
         concat_ws(', ', nullif(c.indirizzo,''), nullif(c.comune,'')) as luogo,
         c.id as cantiere_id, c.nome as cantiere_nome,
         o.id::text as catena, o.data as ord_data, o.created_at as ord_creato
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
         concat_ws(', ', nullif(c.indirizzo,''), nullif(c.comune,'')),
         c.id, c.nome,
         nullif(v.dati_extra->>'ods_riferimento_id',''), v.data, v.created_at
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
    )
  union all
  -- Verbali di prelievo: invio della richiesta prove al laboratorio (DL e DO)
  select 'prelievo-'||p.id||'-invio-lab',
         (p.dati_prelievo->>'invio_lab_data')::date,
         nullif(p.dati_prelievo->>'invio_lab_ora',''),
         'Richiesta prove al laboratorio — '||c.nome,
         'Inviare'||coalesce(' a '||nullif(p.dati_prelievo->>'laboratorio',''),' al laboratorio')
           ||' la richiesta di prove come da verbale di prelievo'||coalesce(' n. '||p.numero,'')
           ||coalesce(' del '||to_char(p.data,'DD/MM/YYYY'),'')||coalesce(' ('||p.tipo_prelievo||')','')
           ||coalesce('. Prove: '||nullif(p.dati_prelievo->>'caratteristiche_prova',''),'')
           ||'. Cantiere: '||c.nome,
         concat_ws(', ', nullif(c.indirizzo,''), nullif(c.comune,'')),
         c.id, c.nome,
         null::text, p.data, p.created_at
  from public.verbali_prelievo p
  join c on c.id = p.cantiere_id
  where c.ruolo in ('dl','do')
    and p.dati_prelievo->>'invio_lab_data' ~ '^\d{4}-\d{2}-\d{2}$'
  ) z
  ) y where y.rn = 1
  ) x
  group by x.cantiere_id, x.giorno;
$$;

revoke all on function public.calendario_eventi(text) from public;
grant execute on function public.calendario_eventi(text) to anon, authenticated;
