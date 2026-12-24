// Sincroniza os eventos do produtor na Sympla (API oficial) para o Supabase.
// Diferente do Meetup (que exige scraping sem conta Pro), a Sympla tem uma
// API pública de verdade: basta o token do produtor, gerado em Minha Conta
// → Integrações, enviado no header `s_token`. O token já identifica a conta
// — não precisa de slug nem urlname de grupo.
//
// Rodado localmente (`node scripts/sync-sympla.mjs`) ou pelo GitHub Action em
// .github/workflows/sync-sympla.yml, com SUPABASE_URL,
// SUPABASE_SERVICE_ROLE_KEY e SYMPLA_TOKEN como secrets (nunca a anon key: só
// a service role tem permissão de escrever nessa tabela).
//
// Se a API da Sympla mudar de formato ou ficar fora do ar, este script passa
// a falhar (exit code != 0) sem sobrescrever o cache existente no Supabase —
// o site continua mostrando os últimos dados bons conhecidos.

import { createClient } from '@supabase/supabase-js';

const SYMPLA_TOKEN = process.env.SYMPLA_TOKEN;
const SUPABASE_URL = process.env.SUPABASE_URL;
const SUPABASE_SERVICE_ROLE_KEY = process.env.SUPABASE_SERVICE_ROLE_KEY;

const SYMPLA_API_BASE = 'https://api.sympla.com.br/public/v1.6.0';

function fail(message) {
  console.error(`[sync-sympla] ${message}`);
  process.exit(1);
}

if (!SYMPLA_TOKEN) {
  fail('SYMPLA_TOKEN é obrigatório (token de produtor, gerado em Minha Conta → Integrações na Sympla).');
}
if (!SUPABASE_URL || !SUPABASE_SERVICE_ROLE_KEY) {
  fail('SUPABASE_URL e SUPABASE_SERVICE_ROLE_KEY são obrigatórios.');
}

function mapEvent(raw) {
  const address = raw.address ?? null;
  return {
    id: String(raw.id),
    title: raw.name,
    eventUrl: raw.url,
    dateTime: raw.start_date,
    venueName: address?.name ?? address?.city ?? null,
    photoUrl: raw.image ?? null,
    source: 'Sympla',
  };
}

// A API não tem uma flag "upcoming"/"past" — filtra pelo start_date no
// cliente, como o próprio script de Meetup fazia com os dados que recebia.
function splitUpcomingPast(events) {
  const now = Date.now();
  const upcoming = [];
  const past = [];
  for (const event of events) {
    const target = event.dateTime ? new Date(event.dateTime).getTime() : NaN;
    if (!Number.isNaN(target) && target >= now) upcoming.push(event);
    else past.push(event);
  }
  upcoming.sort((a, b) => new Date(a.dateTime).getTime() - new Date(b.dateTime).getTime());
  past.sort((a, b) => new Date(b.dateTime).getTime() - new Date(a.dateTime).getTime());
  return { upcoming, past };
}

async function fetchAllEvents() {
  const events = [];
  let cursor;

  do {
    const params = new URLSearchParams({
      published: 'true',
      sort: 'asc',
      field_sort: 'start_date',
      page_size: '200',
    });
    if (cursor) params.set('cursor', cursor);

    const response = await fetch(`${SYMPLA_API_BASE}/events?${params.toString()}`, {
      headers: {
        s_token: SYMPLA_TOKEN,
        Accept: 'application/json',
      },
    });

    if (!response.ok) {
      fail(`Falha ao buscar eventos na Sympla: HTTP ${response.status} — ${await response.text().catch(() => '')}`);
    }

    const body = await response.json();
    const batch = body?.data ?? [];
    events.push(...batch.map(mapEvent));

    cursor = body?.pagination?.next_cursor ?? null;
  } while (cursor);

  return events;
}

async function main() {
  const events = await fetchAllEvents();
  const { upcoming, past } = splitUpcomingPast(events);

  const supabase = createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY);

  // about_text não entra no payload de propósito: a Sympla não tem um
  // "sobre o grupo" para sincronizar, e deixar de fora (em vez de mandar
  // null) faz o upsert preservar o que já estiver lá — o site usa o texto
  // fixo de site.config.ts como fallback (ver History.astro).
  const { error } = await supabase.from('group_content').upsert({
    id: 'main',
    events: { upcoming, past },
    synced_at: new Date().toISOString(),
  });

  if (error) {
    fail(`Erro ao gravar eventos no Supabase: ${error.message}`);
  }

  console.log(`[sync-sympla] OK — eventos ativos: ${upcoming.length}, passados: ${past.length}`);

  // Métrica secundária e best-effort: total de eventos publicados, capturado
  // 1x por dia, como aproximação da atividade do grupo (a Sympla não expõe
  // um "total de membros" como o Meetup). Não falha o sync principal se der
  // erro — os eventos acima já foram gravados com sucesso.
  const today = new Date().toISOString().slice(0, 10);
  const { error: countError } = await supabase.from('events_count_history').upsert({
    date: today,
    events_count: events.length,
    captured_at: new Date().toISOString(),
  });

  if (countError) {
    console.warn(`[sync-sympla] Aviso: falha ao gravar o total de eventos: ${countError.message}`);
  } else {
    console.log(`[sync-sympla] OK — total de eventos publicados hoje: ${events.length}`);
  }
}

main().catch((err) => fail(err?.message ?? String(err)));
