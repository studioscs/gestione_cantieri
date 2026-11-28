-- ============================================================
-- Relazione riservata sulle riserve: la legge anche il committente
-- (come il RUP). Continuano a scriverla solo DL e DO; l'impresa, il CSE
-- e il collaudatore non la vedono. Applicata con il connettore il 28/11/2026.
-- ============================================================
alter policy riserve_rel_sel on public.riserve_relazioni
  using (public.my_role(cantiere_id) in ('dl','do','rup','committente'));

select policyname, qual from pg_policies
 where tablename = 'riserve_relazioni' and policyname = 'riserve_rel_sel';
