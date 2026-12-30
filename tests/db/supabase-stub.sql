-- O mínimo do Supabase para testar o schema.sql num PostgreSQL vazio: roles da
-- API, auth.users e auth.uid(). Nunca rode isto no Supabase de verdade.
do $$ begin
  if not exists (select from pg_roles where rolname='anon') then create role anon nologin; end if;
  if not exists (select from pg_roles where rolname='authenticated') then create role authenticated nologin; end if;
  if not exists (select from pg_roles where rolname='service_role') then create role service_role nologin bypassrls; end if;
end $$;
create schema auth;
create table auth.users (id uuid primary key default gen_random_uuid(), email varchar unique, password text, otp text, created_at timestamptz default now(), last_sign_in_at timestamptz);
create function auth.uid() returns uuid language sql stable as $$ select (nullif(current_setting('request.jwt.claims', true), '')::json->>'sub')::uuid $$;
grant usage on schema auth to anon, authenticated, service_role;
grant usage on schema public to anon, authenticated, service_role;
-- como o Supabase faz por padrão com funções novas
alter default privileges in schema public grant execute on functions to anon, authenticated, service_role;
