-- Rode este script no SQL Editor do seu projeto Supabase (free tier).
-- Cria a tabela que recebe as inscrições do Call for Papers e trava a
-- segurança: qualquer pessoa pode ENVIAR uma proposta (insert), ninguém
-- de fora consegue LER as propostas dos outros (sem policy de select).

-- Precisa vir primeiro no arquivo: as policies "admins can ..." mais abaixo
-- chamam public.is_admin(), que só pode ser referenciada em CREATE POLICY se
-- já existir no banco nesse ponto do script (senão: "function public.is_admin
-- does not exist").

-- Perfil de cada usuário do painel (nome de exibição, avatar) — cada um só
-- enxerga e edita o próprio perfil. A senha e o e-mail de login continuam
-- no Supabase Auth, não aqui; isso é só o "complemento" do perfil.
create table if not exists public.profiles (
  id uuid primary key references auth.users (id) on delete cascade,
  display_name text,
  avatar_emoji text not null default '🙂',
  updated_at timestamptz not null default now()
);

alter table public.profiles enable row level security;

drop policy if exists "users can read own profile" on public.profiles;
create policy "users can read own profile"
  on public.profiles
  for select
  to authenticated
  using (auth.uid() = id);

drop policy if exists "users can insert own profile" on public.profiles;
create policy "users can insert own profile"
  on public.profiles
  for insert
  to authenticated
  with check (auth.uid() = id);

drop policy if exists "users can update own profile" on public.profiles;
create policy "users can update own profile"
  on public.profiles
  for update
  to authenticated
  using (auth.uid() = id)
  with check (auth.uid() = id);

-- Quem é admin de verdade. Essencial: a policy "users can update own
-- profile" acima restringe qual LINHA (a própria), não quais COLUNAS — sem o
-- trigger abaixo, qualquer usuário autenticado poderia só fazer
-- `upsert({id: auth.uid(), is_admin: true})` e virar admin na própria mão.
-- Achado no regressivo (AUPS-18): autocadastro de conta aberto no projeto
-- Supabase, combinado com o painel/policies anteriores que só checavam
-- "authenticated" (não "é admin"), permitia isso pra qualquer visitante.
alter table public.profiles add column if not exists is_admin boolean not null default false;

-- `security definer` + search_path fixo: função roda com privilégio do dono
-- (não do chamador), então ler profiles aqui não reaplica a RLS da própria
-- tabela — sem isso, usar esta função DENTRO de uma policy de profiles
-- causaria recursão infinita.
create or replace function public.is_admin(user_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select coalesce((select is_admin from public.profiles where id = user_id), false);
$$;

create or replace function public.lock_profiles_is_admin()
returns trigger
language plpgsql
set search_path = public, pg_temp
as $$
begin
  -- Roda pra qualquer escrita que passe pela API do Supabase (PostgREST usa
  -- o role "anon" ou "authenticated"); uma sessão rodada direto no SQL
  -- Editor do dashboard usa outro role e não cai aqui — é assim que o
  -- próprio responsável promove um admin de verdade (veja instrução no
  -- card AUPS-18).
  if current_setting('role', true) in ('anon', 'authenticated') then
    if tg_op = 'INSERT' then
      new.is_admin := false;
    elsif tg_op = 'UPDATE' then
      new.is_admin := old.is_admin;
    end if;
  end if;
  return new;
end;
$$;

drop trigger if exists profiles_lock_is_admin on public.profiles;
create trigger profiles_lock_is_admin
  before insert or update on public.profiles
  for each row execute function public.lock_profiles_is_admin();

create table if not exists public.speaker_submissions (
  id uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now(),
  name text not null,
  email text not null,
  city text,
  whatsapp text,
  bio text,
  talk_title text not null,
  abstract text not null,
  level text not null,
  format text,
  already_presented boolean not null default false,
  consent boolean not null default false,
  status text not null default 'pending' check (status in ('pending', 'approved', 'rejected')),
  review_notes text,
  reviewed_at timestamptz
);

-- Colunas adicionadas depois que a tabela já existia em produção: rodar este
-- script de novo num banco antigo também cobre esse caso (create table if
-- not exists, acima, não adiciona coluna numa tabela já existente).
alter table public.speaker_submissions
  add column if not exists status text not null default 'pending',
  add column if not exists review_notes text,
  add column if not exists reviewed_at timestamptz;

alter table public.speaker_submissions
  drop constraint if exists speaker_submissions_status_check;
alter table public.speaker_submissions
  add constraint speaker_submissions_status_check check (status in ('pending', 'approved', 'rejected'));

-- `level` só tinha validação no <select> do formulário público — como o
-- insert é liberado pra anon direto na API REST (não só pelo formulário),
-- um valor arbitrário passava sem essa trava. Se já existir alguma linha
-- fora desses três valores, esta migração falha: corrija a linha antes de
-- rodar de novo.
alter table public.speaker_submissions
  drop constraint if exists speaker_submissions_level_check;
alter table public.speaker_submissions
  add constraint speaker_submissions_level_check check (level in ('iniciante', 'intermediario', 'avancado'));

alter table public.speaker_submissions enable row level security;

drop policy if exists "public can insert with consent" on public.speaker_submissions;
create policy "public can insert with consent"
  on public.speaker_submissions
  for insert
  to anon
  with check (consent = true);

-- Painel administrativo (/admin): só quem tiver profiles.is_admin = true pode
-- ler e avaliar as propostas (ver bloco "is_admin" mais abaixo). Isto NÃO
-- depende só de "authenticated" — autocadastro de conta, se estiver ligado
-- no projeto Supabase, não basta mais pra acessar o painel.
drop policy if exists "authenticated can read submissions" on public.speaker_submissions;
drop policy if exists "admins can read submissions" on public.speaker_submissions;
create policy "admins can read submissions"
  on public.speaker_submissions
  for select
  to authenticated
  using (public.is_admin(auth.uid()));

drop policy if exists "authenticated can review submissions" on public.speaker_submissions;
drop policy if exists "admins can review submissions" on public.speaker_submissions;
create policy "admins can review submissions"
  on public.speaker_submissions
  for update
  to authenticated
  using (public.is_admin(auth.uid()))
  with check (public.is_admin(auth.uid()));

-- Cache dos eventos públicos da Sympla, sincronizado periodicamente por
-- scripts/sync-sympla.mjs (rodando via GitHub Actions, usando a service role
-- key — nunca a anon key). about_text nunca é preenchido pela Sympla (ela
-- não tem um conceito de "sobre o grupo"/descrição) — fica null e o site usa
-- o texto fixo de site.config.ts (ver History.astro).
-- O site lê essa tabela direto do navegador (anon, somente leitura).
create table if not exists public.group_content (
  id text primary key,
  about_text text,
  events jsonb not null default '{}'::jsonb,
  synced_at timestamptz not null default now()
);

alter table public.group_content enable row level security;

drop policy if exists "public can read group content" on public.group_content;
create policy "public can read group content"
  on public.group_content
  for select
  to anon
  using (true);

-- Eventos inseridos à mão pelo painel (/admin/eventos) — de outras redes
-- além da Sympla, ou qualquer ajuste manual. Fica numa tabela separada de
-- propósito: group_content.events é sobrescrita inteira a cada sync da
-- Sympla, então um evento manual guardado lá seria apagado no próximo
-- sync. O site mescla as duas fontes na hora de mostrar (veja Events.astro).
create table if not exists public.manual_events (
  id uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now(),
  title text not null,
  date_time timestamptz not null,
  event_url text,
  venue_name text,
  photo_url text,
  source text not null default 'Outro'
);

alter table public.manual_events enable row level security;

drop policy if exists "public can read manual events" on public.manual_events;
create policy "public can read manual events"
  on public.manual_events
  for select
  to anon
  using (true);

drop policy if exists "authenticated can manage manual events" on public.manual_events;
drop policy if exists "admins can manage manual events" on public.manual_events;
create policy "admins can manage manual events"
  on public.manual_events
  for all
  to authenticated
  using (public.is_admin(auth.uid()))
  with check (public.is_admin(auth.uid()));

-- Histórico diário do total de eventos publicados na Sympla, capturado por
-- scripts/sync-sympla.mjs (service role key) a partir da data em que este
-- script foi rodado pela primeira vez — a Sympla não tem conceito de
-- "membros do grupo" (diferente do Meetup), então aqui rastreamos o volume
-- de eventos publicados como aproximação de atividade. Uma linha por dia
-- (upsert por `date`), mesmo rodando o sync várias vezes no mesmo dia. Só o
-- painel administrativo (/admin/dashboard) lê essa tabela.
create table if not exists public.events_count_history (
  date date primary key,
  events_count int not null,
  captured_at timestamptz not null default now()
);

alter table public.events_count_history enable row level security;

drop policy if exists "authenticated can read events count history" on public.events_count_history;
drop policy if exists "admins can read events count history" on public.events_count_history;
create policy "admins can read events count history"
  on public.events_count_history
  for select
  to authenticated
  using (public.is_admin(auth.uid()));

-- Cadastro de newsletter no site público (Contact.astro) — a Sympla não
-- expõe e-mail de comprador nenhum, então essa é a única lista própria de
-- e-mails além dos candidatos do Call for Papers. Usada como destinatários
-- extra na tela de Mailing (/admin/mailing).
create table if not exists public.newsletter_subscribers (
  id uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now(),
  email text not null unique,
  consent boolean not null default false
);

alter table public.newsletter_subscribers enable row level security;

drop policy if exists "public can insert with consent" on public.newsletter_subscribers;
create policy "public can insert with consent"
  on public.newsletter_subscribers
  for insert
  to anon
  with check (consent = true);

drop policy if exists "authenticated can read newsletter subscribers" on public.newsletter_subscribers;
drop policy if exists "admins can read newsletter subscribers" on public.newsletter_subscribers;
create policy "admins can read newsletter subscribers"
  on public.newsletter_subscribers
  for select
  to authenticated
  using (public.is_admin(auth.uid()));

-- Campanhas de crescimento (ex.: "dobrar membros em 30 dias"), cadastradas
-- e geridas só pelo painel (/admin/campanhas) — não tem leitura pública,
-- o Dashboard que mostra as ativas também é parte do painel autenticado.
create table if not exists public.campaigns (
  id uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now(),
  name text not null,
  goal_type text not null check (goal_type in ('pessoas', 'eventos')),
  current_value int not null default 0,
  goal_value int not null,
  start_date date not null,
  end_date date not null
);

alter table public.campaigns enable row level security;

drop policy if exists "authenticated can manage campaigns" on public.campaigns;
drop policy if exists "admins can manage campaigns" on public.campaigns;
create policy "admins can manage campaigns"
  on public.campaigns
  for all
  to authenticated
  using (public.is_admin(auth.uid()))
  with check (public.is_admin(auth.uid()));

-- Tabela profiles, is_admin() e o trigger que trava a coluna contra
-- auto-escalonamento já foram criados no topo deste arquivo (precisam vir
-- antes das policies "admins can ..." acima, que chamam public.is_admin()).

-- Permissões de tabela para a API. Desde 2026 o Supabase não libera mais
-- tabela nova sozinho (erro 42501, "permission denied for table"): sem isto,
-- a chave certa e as policies certas não bastam. Isto só abre a porta; quem
-- vê ou grava cada linha continua sendo decidido pelas policies acima.
grant select on public.group_content, public.manual_events to anon;
grant insert on public.speaker_submissions, public.newsletter_subscribers to anon;

grant select, insert, update on public.profiles to authenticated;
grant select, update on public.speaker_submissions to authenticated;
grant select on public.newsletter_subscribers, public.events_count_history to authenticated;
grant select, insert, update, delete on public.manual_events, public.campaigns to authenticated;

grant select, insert, update on public.group_content, public.events_count_history to service_role;
