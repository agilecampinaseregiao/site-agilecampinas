-- Cada arquivo de teste roda numa transação desfeita no fim.
create schema if not exists t;

-- Passa a agir como uma conta logada (ou visitante, com id nulo).
create or replace function t.login(who uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', case when who is null then '' else json_build_object('sub', who)::text end, true);
  perform set_config('role', case when who is null then 'anon' else 'authenticated' end, true);
end $$;

create or replace function t.is(got anyelement, want anyelement, label text) returns void language plpgsql as $$
begin
  if got is distinct from want then
    raise exception 'FALHOU: % (veio %, esperava %)', label, got, want;
  end if;
end $$;

-- O comando precisa falhar, com um trecho esperado no erro.
create or replace function t.fails(cmd text, expected text, label text) returns void language plpgsql as $$
begin
  begin
    execute cmd;
  exception when others then
    if position(expected in sqlerrm) = 0 then
      raise exception 'FALHOU: % (erro inesperado: %)', label, sqlerrm;
    end if;
    return;
  end;
  raise exception 'FALHOU: % (deveria ter sido recusado)', label;
end $$;

-- Quantas linhas o comando alterou.
create or replace function t.touched(cmd text) returns int language plpgsql as $$
declare n int;
begin
  execute cmd;
  get diagnostics n = row_count;
  return n;
end $$;

grant usage on schema t to public;
grant execute on all functions in schema t to public;
