\o /dev/null
begin;

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-00000000000a', 'admin@exemplo.com'),
  ('00000000-0000-0000-0000-00000000000b', 'operador@exemplo.com');
insert into public.profiles (id, is_admin) values ('00000000-0000-0000-0000-00000000000a', true);
insert into public.profiles (id, role_id) values ('00000000-0000-0000-0000-00000000000b', 'operador');
insert into public.speaker_submissions (id, name, email, talk_title, abstract, level, consent) values
  ('00000000-0000-0000-0000-0000000000f1', 'Um', 'um@exemplo.com', 'T', 'R', 'iniciante', true),
  ('00000000-0000-0000-0000-0000000000f2', 'Dois', 'dois@exemplo.com', 'T', 'R', 'iniciante', true);
insert into public.newsletter_subscribers (id, email, consent) values
  ('00000000-0000-0000-0000-0000000000e1', 'leitor@exemplo.com', true),
  ('00000000-0000-0000-0000-0000000000e2', 'saiu@exemplo.com', true);

-- Nem visitante nem conta logada chegam nas funções do servidor.
select t.login(null);
select t.fails('select public.admin_emails()', 'permission denied', 'visitante lê e-mails de administradores');
select t.fails($$select public.mailing_targets('{}', '{}')$$, 'permission denied', 'visitante lê destinatários');
select t.fails($$insert into public.speaker_submissions (name, email, talk_title, abstract, level, consent, notified_at)
  values ('X', 'x@exemplo.com', 'T', 'R', 'iniciante', true, now())$$, 'row-level security', 'proposta que esconde a falta de aviso');
select t.login('00000000-0000-0000-0000-00000000000a');
select t.fails($$select public.claim_submission_copy(gen_random_uuid(), 50)$$, 'permission denied', 'conta logada reserva cópia');
select t.fails('select public.admin_emails()', 'permission denied', 'conta logada lê e-mails de administradores');
select t.fails($$update public.speaker_submissions set notified_at = now()$$, 'permission denied', 'marcar aviso à mão');

reset role;
set local role service_role;
select t.is((select string_agg(e, ',') from public.admin_emails() e), 'admin@exemplo.com', 'só administradores recebem a cópia');
select t.is((select count(*)::int from public.claim_submission_copy('00000000-0000-0000-0000-0000000000f1', 50)), 1, 'reserva a cópia');
select t.is((select count(*)::int from public.claim_submission_copy('00000000-0000-0000-0000-0000000000f1', 50)), 0, 'não reserva duas vezes');
select t.fails($$select public.claim_submission_copy('00000000-0000-0000-0000-0000000000f2', 1)$$, 'daily_limit', 'limite diário');
update public.speaker_submissions set copy_claimed_at = now() - interval '6 minutes' where email = 'um@exemplo.com';
select t.is((select count(*)::int from public.claim_submission_copy('00000000-0000-0000-0000-0000000000f1', 50)), 1, 'reserva vencida pode ser refeita');
update public.speaker_submissions set notified_at = now() where email = 'um@exemplo.com';

reset role;
update public.speaker_submissions set deleted_at = now() where email = 'um@exemplo.com';
update public.newsletter_subscribers set unsubscribed_at = now() where email = 'saiu@exemplo.com';
set local role service_role;
select t.is(
  (select string_agg(email, ',' order by email) from public.mailing_targets(
    array['00000000-0000-0000-0000-0000000000f1', '00000000-0000-0000-0000-0000000000f2']::uuid[],
    array['00000000-0000-0000-0000-0000000000e1', '00000000-0000-0000-0000-0000000000e2']::uuid[])),
  'dois@exemplo.com,leitor@exemplo.com', 'quem saiu ou foi excluído não é destinatário');

rollback;
