\o /dev/null
begin;

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-00000000000a', 'admin@exemplo.com'),
  ('00000000-0000-0000-0000-00000000000b', 'operador@exemplo.com'),
  ('00000000-0000-0000-0000-00000000000c', 'sem-acesso@exemplo.com');

-- Primeiro Administrador, como manda o SETUP.md.
insert into public.profiles (id, is_admin)
select id, true from auth.users where email = 'admin@exemplo.com'
on conflict (id) do update set is_admin = true;

insert into public.manual_events (title, date_time) values ('Evento', now());
insert into public.newsletter_subscribers (email, consent) values ('leitor@exemplo.com', true);
insert into public.events_count_history (date, events_count) values ('2026-12-30', 31);

-- Visitante envia proposta só como pendente (ACS-3).
select t.login(null);
insert into public.speaker_submissions (name, email, talk_title, abstract, level, consent)
values ('Pessoa', 'pessoa@exemplo.com', 'Kanban', 'Resumo', 'iniciante', true);
select t.fails($$insert into public.speaker_submissions (name, email, talk_title, abstract, level, consent, status)
  values ('X', 'x@exemplo.com', 'T', 'R', 'iniciante', true, 'approved')$$, 'row-level security', 'proposta já aprovada');
select t.fails($$insert into public.speaker_submissions (name, email, talk_title, abstract, level, consent, review_notes)
  values ('X', 'x@exemplo.com', 'T', 'R', 'iniciante', true, 'ok')$$, 'row-level security', 'proposta com nota');
select t.fails($$insert into public.speaker_submissions (name, email, talk_title, abstract, level, consent, reviewed_at)
  values ('X', 'x@exemplo.com', 'T', 'R', 'iniciante', true, now())$$, 'row-level security', 'proposta com data de avaliação');
select t.fails('select * from public.speaker_submissions', 'permission denied', 'visitante lê propostas');
select t.fails('select * from public.panel_roles', 'permission denied', 'visitante lê perfis');
select t.fails('select * from public.panel_users()', 'permission denied', 'visitante lista contas');

-- Conta sem acesso não vê nada e não se promove.
select t.login('00000000-0000-0000-0000-00000000000c');
select t.is((select count(*)::int from public.speaker_submissions), 0, 'sem acesso: propostas');
select t.is((select count(*)::int from public.manual_events), 0, 'sem acesso: eventos');
select t.is((select count(*)::int from public.panel_roles), 0, 'sem acesso: perfis');
insert into public.profiles (id, is_admin, role_id) values (auth.uid(), true, 'operador')
on conflict (id) do update set is_admin = true, role_id = 'operador';
update public.profiles set is_admin = true, role_id = 'operador' where id = auth.uid();
select t.is(public.can_access('eventos'), false, 'sem acesso não se promove');
select t.is(public.is_admin(auth.uid()), false, 'sem acesso não vira administrador');
select t.fails('select * from public.panel_users()', 'forbidden', 'sem acesso lista contas');
select t.fails($$select public.set_panel_access(auth.uid(), true)$$, 'forbidden', 'sem acesso muda acesso');

-- Administrador libera o Operador pelo painel.
select t.login('00000000-0000-0000-0000-00000000000a');
select t.is((select count(*)::int from public.panel_users()), 3, 'administrador vê as três contas');
select public.set_panel_access('00000000-0000-0000-0000-00000000000b', false, 'operador');
select t.fails($$select public.set_panel_access('00000000-0000-0000-0000-00000000000b', false, 'inventado')$$, 'foreign key', 'perfil inexistente');
update public.panel_roles set menus = '{eventos}' where id = 'operador';
select t.fails($$update public.panel_roles set menus = '{usuarios}' where id = 'operador'$$, 'panel_roles_menus_check', 'menu Usuários para outro perfil');
select t.fails($$update public.panel_roles set name = 'X' where id = 'operador'$$, 'permission denied', 'renomear perfil pela API');

-- Operador só com Eventos.
select t.login('00000000-0000-0000-0000-00000000000b');
select t.is((select count(*)::int from public.manual_events), 1, 'operador: eventos');
select t.is((select count(*)::int from public.speaker_submissions), 0, 'operador: propostas');
select t.is((select count(*)::int from public.newsletter_subscribers), 0, 'operador: newsletter');
select t.is((select count(*)::int from public.events_count_history), 0, 'operador: dashboard');
select t.is((select count(*)::int from public.mailing_candidates()), 0, 'operador: candidatos');
select t.is((select array_length(menus, 1) from public.panel_roles), 1, 'operador lê o próprio perfil');
select t.is(t.touched($$update public.panel_roles set menus = '{eventos,mailing}'$$), 0, 'operador não muda menus');
select t.fails($$select public.set_panel_access(auth.uid(), true)$$, 'forbidden', 'operador não se promove');
insert into public.manual_events (title, date_time) values ('Do operador', now());

-- Mailing sem Palestrantes: destinatários sim, propostas não.
select t.login('00000000-0000-0000-0000-00000000000a');
update public.panel_roles set menus = '{mailing}' where id = 'operador';
select t.login('00000000-0000-0000-0000-00000000000b');
select t.is((select count(*)::int from public.mailing_candidates()), 1, 'mailing: candidatos');
select t.is((select count(*)::int from public.newsletter_subscribers), 1, 'mailing: newsletter');
select t.is((select count(*)::int from public.speaker_submissions), 0, 'mailing não abre propostas');
select t.is((select count(*)::int from public.manual_events), 0, 'menu Eventos removido vale na hora');

-- Último Administrador.
select t.login('00000000-0000-0000-0000-00000000000a');
select t.fails($$select public.set_panel_access(auth.uid(), false, 'operador')$$, 'last_admin', 'último administrador se rebaixa');
select t.fails($$update public.profiles set is_admin = false where id = auth.uid()$$, 'last_admin', 'último administrador direto na tabela');
select public.set_panel_access('00000000-0000-0000-0000-00000000000b', true, 'operador');
select t.is((select role_id from public.panel_users() where email = 'operador@exemplo.com'), null::text, 'administrador não guarda perfil');
select public.set_panel_access(auth.uid(), false, null);
select t.is(public.can_access('eventos'), false, 'acesso retirado vale na hora');

reset role;
select t.fails($$delete from auth.users where email = 'operador@exemplo.com'$$, 'last_admin', 'apagar a conta do último administrador');
select t.is(t.touched($$delete from auth.users where email = 'admin@exemplo.com'$$), 1, 'conta comum pode ser apagada');

rollback;
