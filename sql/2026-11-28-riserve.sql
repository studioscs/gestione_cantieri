-- ============================================================
-- Riserve dell'impresa
-- ------------------------------------------------------------
-- riserve: le riserve iscritte dall'impresa su SAL, ODS, verbali,
--   sospensioni/riprese (il DL copia il testo inviato dall'impresa) con le
--   controdeduzioni del DL. Visibili a tutti i membri del cantiere (anche
--   l'impresa); le scrive solo il DL o il DO.
-- riserve_relazioni: la relazione riservata del DL sulla riserva, da
--   inviare al RUP. La vedono SOLO DL, DO e RUP; la scrivono DL e DO.
-- I PDF non si archiviano: si generano al momento.
-- Solo aggiunte: idempotente.
-- ============================================================
create table if not exists public.riserve (
  id uuid primary key default gen_random_uuid(),
  cantiere_id uuid not null references public.cantieri(id) on delete cascade,
  numero integer,
  data date not null default current_date,
  documento_tipo text not null default 'altro',
  documento_id uuid,
  documento_rif text,
  oggetto text,
  importo numeric,
  testo text,
  controdeduzioni text,
  data_controdeduzioni date,
  stato text not null default 'iscritta',
  created_by uuid default auth.uid(),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists riserve_cantiere_idx on public.riserve(cantiere_id);
create index if not exists riserve_documento_idx on public.riserve(documento_id);

create table if not exists public.riserve_relazioni (
  id uuid primary key default gen_random_uuid(),
  cantiere_id uuid not null references public.cantieri(id) on delete cascade,
  riserva_id uuid not null references public.riserve(id) on delete cascade,
  testo text,
  data date,
  created_by uuid default auth.uid(),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create unique index if not exists riserve_relazioni_riserva_uq on public.riserve_relazioni(riserva_id);
create index if not exists riserve_relazioni_cantiere_idx on public.riserve_relazioni(cantiere_id);

alter table public.riserve enable row level security;
alter table public.riserve_relazioni enable row level security;

do $$
begin
  -- riserve: le vedono tutti i membri, le scrivono DL e DO
  if not exists (select 1 from pg_policies where schemaname='public' and tablename='riserve' and policyname='riserve_sel') then
    create policy riserve_sel on public.riserve for select using (public.e_membro(cantiere_id));
  end if;
  if not exists (select 1 from pg_policies where schemaname='public' and tablename='riserve' and policyname='riserve_ins') then
    create policy riserve_ins on public.riserve for insert with check (public.my_role(cantiere_id) in ('dl','do'));
  end if;
  if not exists (select 1 from pg_policies where schemaname='public' and tablename='riserve' and policyname='riserve_upd') then
    create policy riserve_upd on public.riserve for update using (public.my_role(cantiere_id) in ('dl','do')) with check (public.my_role(cantiere_id) in ('dl','do'));
  end if;
  if not exists (select 1 from pg_policies where schemaname='public' and tablename='riserve' and policyname='riserve_del') then
    create policy riserve_del on public.riserve for delete using (public.my_role(cantiere_id) in ('dl','do'));
  end if;
  -- relazioni riservate: solo DL, DO e RUP le vedono; DL e DO le scrivono
  if not exists (select 1 from pg_policies where schemaname='public' and tablename='riserve_relazioni' and policyname='riserve_rel_sel') then
    create policy riserve_rel_sel on public.riserve_relazioni for select using (public.my_role(cantiere_id) in ('dl','do','rup'));
  end if;
  if not exists (select 1 from pg_policies where schemaname='public' and tablename='riserve_relazioni' and policyname='riserve_rel_ins') then
    create policy riserve_rel_ins on public.riserve_relazioni for insert with check (public.my_role(cantiere_id) in ('dl','do'));
  end if;
  if not exists (select 1 from pg_policies where schemaname='public' and tablename='riserve_relazioni' and policyname='riserve_rel_upd') then
    create policy riserve_rel_upd on public.riserve_relazioni for update using (public.my_role(cantiere_id) in ('dl','do')) with check (public.my_role(cantiere_id) in ('dl','do'));
  end if;
  if not exists (select 1 from pg_policies where schemaname='public' and tablename='riserve_relazioni' and policyname='riserve_rel_del') then
    create policy riserve_rel_del on public.riserve_relazioni for delete using (public.my_role(cantiere_id) in ('dl','do'));
  end if;
end $$;

grant select, insert, update, delete on public.riserve, public.riserve_relazioni to authenticated;
