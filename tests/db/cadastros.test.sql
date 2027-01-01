\o /dev/null
begin;

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-00000000000a', 'admin@exemplo.com'),
  ('00000000-0000-0000-0000-00000000000b', 'operador@exemplo.com');
insert into public.profiles (id, is_admin, display_name) values ('00000000-0000-0000-0000-00000000000a', true, 'Ana');
insert into public.profiles (id, role_id) values ('00000000-0000-0000-0000-00000000000b', 'operador');
update public.panel_roles set menus = '{palestrantes}' where id = 'operador';

select t.login(null);
insert into public.speaker_submissions (id, name, email, talk_title, abstract, level, consent) values
  ('00000000-0000-0000-0000-0000000000f1', 'Um', 'Um@exemplo.com', 'T', 'R', 'iniciante', true),
  ('00000000-0000-0000-0000-0000000000f2', 'Dois', 'dois@exemplo.com', 'T', 'R', 'iniciante', true);
select public.subscribe_newsletter('  Leitor@Exemplo.com ', true);
select public.subscribe_newsletter('leitor@exemplo.com', true);
-- O site antigo, no ar até a publicação, grava direto na tabela.
insert into public.newsletter_subscribers (email, consent) values ('outro@exemplo.com', true);
select t.fails($$select public.subscribe_newsletter('a@b.com', false)$$, 'consent_required', 'inscrição sem aceite');
select t.fails($$select public.subscribe_newsletter('sem-arroba', true)$$, 'invalid_email', 'e-mail inválido');
select t.fails($$insert into public.newsletter_subscribers (email, consent, unsubscribed_at) values ('z@exemplo.com', true, now())$$, 'row-level security', 'inscrição já marcada como saída');
select t.fails($$insert into public.newsletter_subscribers (email, consent) values ('a@x.com, b@y.com', true)$$, 'email_check', 'dois endereços numa inscrição');
select t.fails($$insert into public.speaker_submissions (name, email, talk_title, abstract, level, consent)
  values ('X', 'a,b@x.com', 'T', 'R', 'iniciante', true)$$, 'email_check', 'dois endereços numa proposta');
select t.fails($$select public.mailing_blocked('leitor@exemplo.com')$$, 'permission denied', 'visitante consulta a lista');

-- Operador com Palestrantes edita e exclui proposta; não mexe no mailing.
select t.login('00000000-0000-0000-0000-00000000000b');
update public.speaker_submissions set name = 'Um Silva' where email = 'Um@exemplo.com';
update public.speaker_submissions set deleted_at = '2000-01-01' where email = 'Um@exemplo.com';
select t.is((select name || '|' || deleted_by_name || '|' || (deleted_at = now()) from public.speaker_submissions where email = 'Um@exemplo.com'),
  'Um Silva|operador@exemplo.com|true', 'banco grava quem excluiu e quando');
select t.fails($$update public.speaker_submissions set deleted_by_name = 'Outra pessoa'$$, 'permission denied', 'forjar quem excluiu');
select t.fails($$update public.speaker_submissions set created_at = now()$$, 'permission denied', 'mudar a data de envio');
select t.fails('delete from public.speaker_submissions', 'permission denied', 'apagar em definitivo');
select t.is(t.touched($$update public.newsletter_subscribers set deleted_at = now()$$), 0, 'operador sem Mailing exclui inscrito');

select t.login('00000000-0000-0000-0000-00000000000a');
select t.is((select count(*)::int from public.newsletter_subscribers), 2, 'inscrição repetida não duplica');
select t.is((select string_agg(name, ',') from public.mailing_candidates()), 'Dois', 'excluído sai do mailing');
-- Excluir de novo não troca o autor.
update public.speaker_submissions set deleted_at = now() where email = 'Um@exemplo.com';
select t.is((select deleted_by_name from public.speaker_submissions where email = 'Um@exemplo.com'), 'operador@exemplo.com', 'autor da exclusão não muda');
update public.speaker_submissions set deleted_at = null where email = 'Um@exemplo.com';
select t.is((select deleted_by_name from public.speaker_submissions where email = 'Um@exemplo.com'), null::text, 'restaurar limpa a marca');

-- Excluído do mailing: some, e o painel restaura.
update public.newsletter_subscribers set deleted_at = now() where email = 'leitor@exemplo.com';
select t.is((select deleted_by_name from public.newsletter_subscribers where email = 'leitor@exemplo.com'), 'Ana', 'quem excluiu o inscrito');
select t.fails($$update public.newsletter_subscribers set email = 'novo@exemplo.com' where email = 'leitor@exemplo.com'$$, 'inactive_subscriber', 'trocar o e-mail de excluído');
update public.newsletter_subscribers set deleted_at = null where email = 'leitor@exemplo.com';
update public.newsletter_subscribers set email = 'Leitora@exemplo.com' where email = 'leitor@exemplo.com';
select t.is((select count(*)::int from public.newsletter_subscribers where email = 'leitora@exemplo.com'), 1, 'corrigir o e-mail');
select t.fails($$update public.newsletter_subscribers set email = 'OUTRO@exemplo.com' where email = 'leitora@exemplo.com'$$, 'duplicate key', 'e-mail repetido');
select t.fails($$update public.newsletter_subscribers set unsubscribed_at = null$$, 'permission denied', 'painel desfaz descadastro');

-- Descadastro pelo link: inscrito e candidato.
create temp table token as
  select 'leitora' as who, unsubscribe_token as id from public.newsletter_subscribers where email = 'leitora@exemplo.com'
  union all select 'um', unsubscribe_token from public.speaker_submissions where email = 'Um@exemplo.com';
grant select on token to public;
select t.login(null);
select t.is(public.unsubscribe_mailing(gen_random_uuid()), false, 'token inventado');
select t.is(public.unsubscribe_mailing((select id from token where who = 'leitora')), true, 'inscrito sai');
select t.is(public.unsubscribe_mailing((select id from token where who = 'um')), true, 'candidato sai');
select t.is(public.unsubscribe_mailing((select id from token where who = 'um')), true, 'clicar duas vezes');

select t.login('00000000-0000-0000-0000-00000000000a');
select t.is((select string_agg(name, ',') from public.mailing_candidates()), 'Dois', 'candidato que saiu não recebe');
select t.is((select count(*)::int from public.newsletter_subscribers where unsubscribed_at is not null), 2, 'os dois marcados');
update public.newsletter_subscribers set deleted_at = now() where email = 'um@exemplo.com';
update public.newsletter_subscribers set deleted_at = null where email = 'um@exemplo.com';
select t.is((select count(*)::int from public.mailing_candidates()), 1, 'excluir e restaurar não desfaz o descadastro');

-- Só a própria pessoa volta.
select t.login(null);
select public.subscribe_newsletter('um@exemplo.com', true);
select t.login('00000000-0000-0000-0000-00000000000a');
select t.is((select count(*)::int from public.mailing_candidates()), 2, 'quem se inscreve de novo volta');

rollback;
