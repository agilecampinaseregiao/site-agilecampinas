-- Rode este script no SQL Editor do seu projeto Supabase (free tier).
-- Cria a tabela que recebe as inscrições do Call for Papers e trava a
-- segurança: qualquer pessoa pode ENVIAR uma proposta (insert), ninguém
-- de fora consegue LER as propostas dos outros (sem policy de select).

-- Precisa vir primeiro no arquivo: as policies mais abaixo chamam
-- public.is_admin() e public.can_access(), que só podem ser referenciadas em
-- CREATE POLICY se já existirem no banco nesse ponto do script (senão:
-- "function public.is_admin does not exist").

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

-- Perfis de acesso de quem NÃO é Administrador (ACS-7). Cada perfil tem a
-- lista de menus que enxerga, editada em /admin/usuarios. Administrador não é
-- uma linha daqui: é profiles.is_admin = true e vê tudo, sempre. Um perfil
-- novo no futuro é só mais uma linha nesta tabela.
-- "usuarios" fica de fora da lista permitida de propósito: cuidar de acesso é
-- exclusivo de Administrador, e o banco recusa dar esse menu a outro perfil.
create table if not exists public.panel_roles (
  id text primary key,
  name text not null,
  menus text[] not null default '{}'
);

alter table public.panel_roles
  drop constraint if exists panel_roles_menus_check;
alter table public.panel_roles
  add constraint panel_roles_menus_check
  check (menus <@ array['palestrantes', 'eventos', 'mailing', 'dashboard']);

-- "do nothing": rodar este script de novo não desfaz os menus já escolhidos.
insert into public.panel_roles (id, name, menus)
values ('operador', 'Operador', array['palestrantes', 'eventos', 'dashboard'])
on conflict (id) do nothing;

-- Conta sem is_admin e sem role_id existe, mas não entra no painel.
alter table public.profiles
  add column if not exists role_id text references public.panel_roles (id);

-- A pergunta que todas as policies do painel fazem: quem está chamando pode
-- usar este menu? Consulta o banco a cada chamada, então tirar um menu ou um
-- acesso vale na hora, mesmo para quem já está logado.
create or replace function public.can_access(menu text)
returns boolean
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select exists (
    select 1
    from public.profiles p
    left join public.panel_roles r on r.id = p.role_id
    where p.id = auth.uid()
      and (p.is_admin or can_access.menu = any (r.menus))
  );
$$;

alter table public.panel_roles enable row level security;

drop policy if exists "users can read own role" on public.panel_roles;
create policy "users can read own role"
  on public.panel_roles
  for select
  to authenticated
  using (
    public.is_admin(auth.uid())
    or id = (select role_id from public.profiles where profiles.id = auth.uid())
  );

drop policy if exists "admins can edit roles" on public.panel_roles;
create policy "admins can edit roles"
  on public.panel_roles
  for update
  to authenticated
  using (public.is_admin(auth.uid()))
  with check (public.is_admin(auth.uid()));

create or replace function public.lock_profiles_is_admin()
returns trigger
language plpgsql
set search_path = public, pg_temp
as $$
begin
  -- Roda pra qualquer escrita que passe pela API do Supabase (PostgREST usa
  -- o role "anon" ou "authenticated"): só um Administrador muda o acesso de
  -- alguém. O SQL Editor do dashboard usa outro role e não cai aqui — é assim
  -- que se cria o primeiro Administrador (passo 8 do SETUP.md).
  if current_setting('role', true) in ('anon', 'authenticated')
    and not public.is_admin(auth.uid())
  then
    if tg_op = 'INSERT' then
      new.is_admin := false;
      new.role_id := null;
    elsif tg_op = 'UPDATE' then
      new.is_admin := old.is_admin;
      new.role_id := old.role_id;
    end if;
  end if;
  return new;
end;
$$;

drop trigger if exists profiles_lock_is_admin on public.profiles;
create trigger profiles_lock_is_admin
  before insert or update on public.profiles
  for each row execute function public.lock_profiles_is_admin();

-- O painel nunca fica sem Administrador (ACS-6). Vale para qualquer caminho:
-- painel, API, SQL Editor e exclusão da conta em Authentication > Users (que
-- apaga o perfil em cascata). Para trocar o único Administrador, promova o
-- novo antes. O lock põe na fila dois rebaixamentos simultâneos: sem ele, cada
-- um veria o outro ainda como Administrador e os dois passariam.
create or replace function public.keep_last_admin()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if old.is_admin and (tg_op = 'DELETE' or not new.is_admin) then
    perform pg_advisory_xact_lock(hashtext('profiles_keep_last_admin'));
    if not exists (select 1 from public.profiles where is_admin and id <> old.id) then
      raise exception 'last_admin' using hint = 'Promova outra pessoa a Administrador antes.';
    end if;
  end if;
  return case when tg_op = 'DELETE' then old else new end;
end;
$$;

drop trigger if exists profiles_keep_last_admin on public.profiles;
create trigger profiles_keep_last_admin
  before update or delete on public.profiles
  for each row execute function public.keep_last_admin();

-- Lista de contas para /admin/usuarios. O e-mail mora em auth.users, que a API
-- não expõe; por isso uma função, que só responde a Administrador. Conta sem
-- perfil também aparece, para poder ser liberada.
create or replace function public.panel_users()
returns table (
  id uuid,
  email text,
  display_name text,
  is_admin boolean,
  role_id text,
  created_at timestamptz,
  last_sign_in_at timestamptz
)
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
begin
  if not public.is_admin(auth.uid()) then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  return query
    select u.id, u.email::text, p.display_name, coalesce(p.is_admin, false), p.role_id, u.created_at, u.last_sign_in_at
    from auth.users u
    left join public.profiles p on p.id = u.id
    order by coalesce(p.is_admin, false) desc, p.role_id nulls last, lower(u.email::text);
end;
$$;

-- Único caminho do painel para dar, trocar ou tirar acesso. make_admin = false
-- e new_role = null tira o acesso, sem apagar a conta.
create or replace function public.set_panel_access(target uuid, make_admin boolean, new_role text default null)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if not public.is_admin(auth.uid()) then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  insert into public.profiles (id, is_admin, role_id)
  values (target, make_admin, case when make_admin then null else new_role end)
  on conflict (id) do update
    set is_admin = excluded.is_admin,
        role_id = excluded.role_id,
        updated_at = now();
end;
$$;

revoke execute on function public.panel_users() from public, anon;
revoke execute on function public.set_panel_access(uuid, boolean, text) from public, anon;
revoke execute on function public.can_access(text) from public, anon;
grant execute on function public.panel_users() to authenticated;
grant execute on function public.set_panel_access(uuid, boolean, text) to authenticated;
grant execute on function public.can_access(text) to authenticated;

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
  add column if not exists reviewed_at timestamptz,
  -- Exclusão lógica (ACS-10): com deleted_at, some das listas e do Mailing, mas
  -- continua no banco e pode ser restaurada. deleted_by não é chave
  -- estrangeira de propósito: o registro sobrevive à conta de quem excluiu.
  add column if not exists deleted_at timestamptz,
  add column if not exists deleted_by uuid,
  add column if not exists deleted_by_name text,
  -- Vai no link de descadastro dos e-mails do Mailing (ACS-4).
  add column if not exists unsubscribe_token uuid not null default gen_random_uuid(),
  -- Quando a cópia por e-mail saiu para a comunidade e os Administradores
  -- (ACS-9). Preenchido por api/proposta.js; vazio = ninguém foi avisado.
  add column if not exists notified_at timestamptz,
  -- Envio em andamento. Vale 5 minutos: se o servidor cair no meio, a proposta
  -- volta a aparecer como "sem cópia" e pode ser reenviada.
  add column if not exists copy_claimed_at timestamptz;

-- Um endereço só, e com cara de e-mail. O formulário do site já confere, mas
-- quem chama a API por fora poderia gravar "a@x.com, b@y.com" e fazer o Mailing
-- escrever para gente que nunca passou por aqui. "not valid": vale para o que
-- entrar ou mudar daqui em diante, sem travar o script por causa de linha antiga.
create or replace function public.is_email(value text)
returns boolean
language sql
immutable
set search_path = public, pg_temp
as $$
  select length(value) <= 254 and value ~ '^[^[:space:]@,;:<>()"]+@[^[:space:]@,;:<>()"]+[.][^[:space:]@,;:<>()"]+$';
$$;

alter table public.speaker_submissions
  drop constraint if exists speaker_submissions_email_check;
alter table public.speaker_submissions
  add constraint speaker_submissions_email_check check (public.is_email(email)) not valid;

-- Quem excluiu e quando saem daqui, não do que a tela mandar. Restaurar
-- (deleted_at = null) limpa os três.
create or replace function public.stamp_deletion()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if new.deleted_at is null then
    new.deleted_by := null;
    new.deleted_by_name := null;
  elsif old.deleted_at is null then
    new.deleted_at := now();
    new.deleted_by := auth.uid();
    new.deleted_by_name := (
      select coalesce(nullif(p.display_name, ''), u.email::text)
      from auth.users u
      left join public.profiles p on p.id = u.id
      where u.id = auth.uid()
    );
  else
    new.deleted_at := old.deleted_at;
    new.deleted_by := old.deleted_by;
    new.deleted_by_name := old.deleted_by_name;
  end if;
  return new;
end;
$$;

drop trigger if exists speaker_submissions_stamp_deletion on public.speaker_submissions;
create trigger speaker_submissions_stamp_deletion
  before update on public.speaker_submissions
  for each row execute function public.stamp_deletion();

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
-- Proposta nova entra sempre como pendente (ACS-3): sem isto, quem chamasse a
-- API por fora do formulário poderia mandar a própria proposta já avaliada.
create policy "public can insert with consent"
  on public.speaker_submissions
  for insert
  to anon
  with check (
    consent = true
    and status = 'pending'
    and review_notes is null
    and reviewed_at is null
    and deleted_at is null
    and deleted_by is null
    and deleted_by_name is null
    and notified_at is null
    and copy_claimed_at is null
  );

-- Painel administrativo (/admin): só quem tem o menu Palestrantes no perfil
-- (ou é Administrador) lê e avalia as propostas; ver can_access() no topo.
-- Isto NÃO depende só de "authenticated" — autocadastro de conta, se estiver
-- ligado no projeto Supabase, não basta pra acessar o painel.
drop policy if exists "authenticated can read submissions" on public.speaker_submissions;
drop policy if exists "admins can read submissions" on public.speaker_submissions;
drop policy if exists "menu can read submissions" on public.speaker_submissions;
create policy "menu can read submissions"
  on public.speaker_submissions
  for select
  to authenticated
  using (public.can_access('palestrantes'));

drop policy if exists "authenticated can review submissions" on public.speaker_submissions;
drop policy if exists "admins can review submissions" on public.speaker_submissions;
drop policy if exists "menu can review submissions" on public.speaker_submissions;
create policy "menu can review submissions"
  on public.speaker_submissions
  for update
  to authenticated
  using (public.can_access('palestrantes'))
  with check (public.can_access('palestrantes'));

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
drop policy if exists "menu can manage manual events" on public.manual_events;
create policy "menu can manage manual events"
  on public.manual_events
  for all
  to authenticated
  using (public.can_access('eventos'))
  with check (public.can_access('eventos'));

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
drop policy if exists "menu can read events count history" on public.events_count_history;
create policy "menu can read events count history"
  on public.events_count_history
  for select
  to authenticated
  using (public.can_access('dashboard'));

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

alter table public.newsletter_subscribers
  add column if not exists deleted_at timestamptz,
  add column if not exists deleted_by uuid,
  add column if not exists deleted_by_name text,
  -- Saiu sozinho, pelo link do e-mail. Diferente de excluído: o painel não
  -- consegue desfazer, só a própria pessoa, inscrevendo-se de novo.
  add column if not exists unsubscribed_at timestamptz,
  add column if not exists unsubscribe_token uuid not null default gen_random_uuid();

-- Uma linha por pessoa, sem diferenciar maiúsculas. Esta tabela também guarda
-- quem NÃO quer receber: um candidato do Call for Papers que se descadastra
-- ganha uma linha aqui, só com unsubscribed_at.
do $$
declare
  repeated text;
begin
  select string_agg(distinct lower(email), ', ') into repeated
  from public.newsletter_subscribers a
  where exists (
    select 1 from public.newsletter_subscribers b where lower(b.email) = lower(a.email) and b.id <> a.id
  );
  if repeated is not null then
    raise exception 'Antes de continuar, deixe uma linha só em newsletter_subscribers para: %', repeated;
  end if;
end;
$$;

create unique index if not exists newsletter_subscribers_email_lower
  on public.newsletter_subscribers (lower(email));

alter table public.newsletter_subscribers
  drop constraint if exists newsletter_subscribers_email_check;
alter table public.newsletter_subscribers
  add constraint newsletter_subscribers_email_check check (public.is_email(email)) not valid;

drop trigger if exists newsletter_subscribers_stamp_deletion on public.newsletter_subscribers;
create trigger newsletter_subscribers_stamp_deletion
  before update on public.newsletter_subscribers
  for each row execute function public.stamp_deletion();

-- Trocar o e-mail de quem saiu ou foi excluído liberaria o endereço antigo para
-- voltar a receber. Primeiro restaura (se der), depois edita.
create or replace function public.guard_subscriber_email()
returns trigger
language plpgsql
set search_path = public, pg_temp
as $$
begin
  new.email := lower(btrim(new.email));
  if tg_op = 'UPDATE'
    and new.email is distinct from lower(old.email)
    and (old.deleted_at is not null or old.unsubscribed_at is not null)
  then
    raise exception 'inactive_subscriber';
  end if;
  return new;
end;
$$;

drop trigger if exists newsletter_subscribers_guard_email on public.newsletter_subscribers;
create trigger newsletter_subscribers_guard_email
  before insert or update on public.newsletter_subscribers
  for each row execute function public.guard_subscriber_email();

alter table public.newsletter_subscribers enable row level security;

drop policy if exists "public can insert with consent" on public.newsletter_subscribers;
create policy "public can insert with consent"
  on public.newsletter_subscribers
  for insert
  to anon
  with check (
    consent = true
    and deleted_at is null
    and deleted_by is null
    and deleted_by_name is null
    and unsubscribed_at is null
  );

-- Inscrição pelo site. É uma função, e não um insert, para a pessoa que saiu
-- ou foi excluída poder voltar por vontade própria. Não conta se o e-mail já
-- estava na lista.
create or replace function public.subscribe_newsletter(new_email text, consent boolean)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
#variable_conflict use_column
declare
  clean text := lower(btrim(new_email));
begin
  if subscribe_newsletter.consent is not true then
    raise exception 'consent_required';
  end if;
  if public.is_email(clean) is not true then
    raise exception 'invalid_email';
  end if;
  insert into public.newsletter_subscribers as n (email, consent)
  values (clean, true)
  on conflict (lower(email)) do update
    set consent = true, unsubscribed_at = null, deleted_at = null;
end;
$$;

-- Descadastro pelo link do e-mail, sem login (ACS-4). O token é aleatório e só
-- vai no e-mail da própria pessoa. false: token que não existe.
create or replace function public.unsubscribe_mailing(token uuid)
returns boolean
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  target text;
begin
  select n.email into target from public.newsletter_subscribers n where n.unsubscribe_token = token;
  if target is null then
    select s.email into target from public.speaker_submissions s where s.unsubscribe_token = token;
  end if;
  if target is null then
    return false;
  end if;
  insert into public.newsletter_subscribers as n (email, consent, unsubscribed_at)
  values (target, false, now())
  on conflict (lower(email)) do update
    set consent = false, unsubscribed_at = coalesce(n.unsubscribed_at, now());
  return true;
end;
$$;

-- Uso interno das funções do Mailing: esta pessoa saiu ou foi excluída?
create or replace function public.mailing_blocked(address text)
returns boolean
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select exists (
    select 1 from public.newsletter_subscribers n
    where lower(n.email) = lower(btrim(address))
      and (n.deleted_at is not null or n.unsubscribed_at is not null)
  );
$$;

revoke execute on function public.subscribe_newsletter(text, boolean) from public;
revoke execute on function public.unsubscribe_mailing(uuid) from public;
revoke execute on function public.mailing_blocked(text) from public, anon, authenticated;
grant execute on function public.subscribe_newsletter(text, boolean) to anon, authenticated;
grant execute on function public.unsubscribe_mailing(uuid) to anon, authenticated;

drop policy if exists "authenticated can read newsletter subscribers" on public.newsletter_subscribers;
drop policy if exists "admins can read newsletter subscribers" on public.newsletter_subscribers;
drop policy if exists "menu can read newsletter subscribers" on public.newsletter_subscribers;
create policy "menu can read newsletter subscribers"
  on public.newsletter_subscribers
  for select
  to authenticated
  using (public.can_access('mailing'));

drop policy if exists "menu can edit newsletter subscribers" on public.newsletter_subscribers;
create policy "menu can edit newsletter subscribers"
  on public.newsletter_subscribers
  for update
  to authenticated
  using (public.can_access('mailing'))
  with check (public.can_access('mailing'));

-- Candidatos do Call for Papers como destinatários do Mailing: só nome, e-mail
-- e status. Quem tem Mailing mas não tem Palestrantes não vê a proposta, o
-- WhatsApp nem as notas internas.
create or replace function public.mailing_candidates()
returns table (id uuid, name text, email text, status text)
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select s.id, s.name, s.email, s.status
  from public.speaker_submissions s
  where public.can_access('mailing')
    and s.deleted_at is null
    and not public.mailing_blocked(s.email)
  order by s.created_at desc;
$$;

revoke execute on function public.mailing_candidates() from public, anon;
grant execute on function public.mailing_candidates() to authenticated;

-- Só para as funções do servidor (api/), que usam a chave de serviço.

-- E-mails dos Administradores, para a cópia das propostas (ACS-9). Vem do
-- cadastro: quem entra ou sai em /admin/usuarios já vale no próximo envio.
create or replace function public.admin_emails()
returns setof text
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select u.email::text
  from public.profiles p
  join auth.users u on u.id = p.id
  where p.is_admin and u.email is not null;
$$;

-- Reserva uma proposta para enviar a cópia (ACS-9). Volta vazio se ela já foi,
-- está indo agora ou foi excluída. O limite por dia segura uma enxurrada de
-- propostas falsas antes que ela gaste a cota do Gmail; o lock faz pedidos
-- simultâneos contarem um de cada vez.
create or replace function public.claim_submission_copy(target uuid, daily_limit int)
returns setof public.speaker_submissions
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  perform pg_advisory_xact_lock(hashtext('claim_submission_copy'));
  if (
    select count(*) from public.speaker_submissions s
    where greatest(s.notified_at, s.copy_claimed_at) > now() - interval '1 day'
  ) >= daily_limit then
    raise exception 'daily_limit';
  end if;
  return query
    update public.speaker_submissions s
    set copy_claimed_at = now()
    where s.id = target
      and s.notified_at is null
      and s.deleted_at is null
      and (s.copy_claimed_at is null or s.copy_claimed_at < now() - interval '5 minutes')
    returning s.*;
end;
$$;

-- Endereço e token de descadastro dos escolhidos no Mailing (ACS-8). Confere de
-- novo na hora do envio: quem saiu ou foi excluído depois de a tela abrir não
-- recebe.
create or replace function public.mailing_targets(candidate_ids uuid[], subscriber_ids uuid[])
returns table (id uuid, email text, unsubscribe_token uuid)
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select s.id, s.email, s.unsubscribe_token
  from public.speaker_submissions s
  where s.id = any (candidate_ids)
    and s.deleted_at is null
    and not public.mailing_blocked(s.email)
  union all
  select n.id, n.email, n.unsubscribe_token
  from public.newsletter_subscribers n
  where n.id = any (subscriber_ids)
    and n.deleted_at is null
    and n.unsubscribed_at is null;
$$;

revoke execute on function public.admin_emails() from public, anon, authenticated;
revoke execute on function public.mailing_targets(uuid[], uuid[]) from public, anon, authenticated;
revoke execute on function public.claim_submission_copy(uuid, int) from public, anon, authenticated;
grant execute on function public.claim_submission_copy(uuid, int) to service_role;
grant execute on function public.admin_emails() to service_role;
grant execute on function public.mailing_targets(uuid[], uuid[]) to service_role;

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

-- Tabela profiles, is_admin(), can_access() e os triggers que protegem o acesso
-- já foram criados no topo deste arquivo (precisam vir antes das policies
-- acima, que chamam essas funções).

-- Permissões de tabela para a API. Desde 2026 o Supabase não libera mais
-- tabela nova sozinho (erro 42501, "permission denied for table"): sem isto,
-- a chave certa e as policies certas não bastam. Isto só abre a porta; quem
-- vê ou grava cada linha continua sendo decidido pelas policies acima.
grant select on public.group_content, public.manual_events to anon;
grant insert on public.speaker_submissions, public.newsletter_subscribers to anon;

grant select, insert, update on public.profiles to authenticated;
grant select on public.panel_roles to authenticated;
grant update (menus) on public.panel_roles to authenticated;
-- Nessas duas o painel só altera as colunas abaixo, e não apaga linha nenhuma
-- em definitivo. O revoke cobre banco antigo, em que o Supabase dava tudo.
revoke insert, update, delete on public.speaker_submissions, public.newsletter_subscribers from authenticated;
grant select on public.speaker_submissions, public.newsletter_subscribers to authenticated;
grant update (
  name, email, city, whatsapp, bio, talk_title, abstract, level, format, already_presented,
  status, review_notes, reviewed_at, deleted_at
) on public.speaker_submissions to authenticated;
grant update (email, deleted_at) on public.newsletter_subscribers to authenticated;
grant select on public.events_count_history to authenticated;
grant select, insert, update, delete on public.manual_events, public.campaigns to authenticated;

grant select, insert, update on public.group_content, public.events_count_history to service_role;
-- Funções do servidor (pasta api/): gravam o nome de quem é cadastrado e
-- marcam a proposta que já teve cópia enviada.
grant select, insert, update on public.profiles to service_role;
grant select, update on public.speaker_submissions to service_role;
