// Cópia de cada proposta de palestra para a comunidade e os Administradores
// (ACS-9). O formulário grava a proposta direto no banco e depois avisa aqui,
// só com o id. É pública, mas não serve para mandar e-mail a ninguém: conteúdo
// e destinatários saem do banco, e cada proposta gera uma cópia só (claim_submission_copy, no schema.sql).
import { group } from '../src/data/group.js';
import { HttpError, jsonHandler } from '../server/http.js';
import { mailReady, withMailer } from '../server/mail.js';
import { serviceClient } from '../server/supabase.js';

// O que passar disso fica gravado, e o painel mostra que a cópia não saiu.
const DAILY_LIMIT = 50;

const LEVEL = { iniciante: 'Iniciante', intermediario: 'Intermediário', avancado: 'Avançado' };
const FORMAT = { presencial: 'Presencial', online: 'Online' };

function messageFor(s) {
  return [
    `Chegou uma proposta de palestra pelo site do ${group.name}.`,
    '',
    `Título: ${s.talk_title}`,
    `Nível: ${LEVEL[s.level] ?? s.level}`,
    `Formato: ${FORMAT[s.format] ?? s.format ?? 'Sem preferência'}`,
    '',
    'Proposta:',
    s.abstract,
    '',
    `Nome: ${s.name}`,
    `E-mail: ${s.email}`,
    `WhatsApp: ${s.whatsapp || 'não informou'}`,
    `Cidade: ${s.city || 'não informou'}`,
    `Já palestrou: ${s.already_presented ? 'sim' : 'não, será a primeira vez'}`,
    ...(s.bio ? ['', 'Minibio:', s.bio] : []),
    '',
    `Para avaliar: ${group.url}/admin/palestrantes`,
    // O Gmail ignora o "responder para" de mensagem que a conta manda para ela
    // mesma: na caixa da comunidade, o jeito certo é escrever para o endereço.
    `Para falar com ${s.name}, escreva para ${s.email}.`,
  ].join('\n');
}

export const POST = jsonHandler(async (_request, body) => {
  if (!/^[0-9a-f-]{36}$/i.test(String(body.id))) throw new HttpError(400, 'Pedido inválido.');
  if (!mailReady()) throw new HttpError(503, 'O envio de e-mail ainda não foi configurado (passo 10 do SETUP.md).');

  const db = serviceClient();
  const claimed = await db.rpc('claim_submission_copy', { target: body.id, daily_limit: DAILY_LIMIT });
  if (claimed.error?.message === 'daily_limit') {
    throw new HttpError(429, 'Limite de cópias do dia atingido. Tente amanhã.');
  }
  if (claimed.error) throw new Error(`claim_submission_copy: ${claimed.error.message}`);
  const submission = claimed.data[0];
  if (!submission) return { sent: false };
  const mark = (change) => db.from('speaker_submissions').update(change).eq('id', submission.id);

  try {
    const admins = await db.rpc('admin_emails');
    if (admins.error) throw new Error(`admin_emails: ${admins.error.message}`);
    await withMailer((send) =>
      send({
        to: [group.contactEmail],
        // Oculta: quem responder a todos não expõe os Administradores.
        bcc: admins.data.filter((email) => email.toLowerCase() !== group.contactEmail),
        replyTo: { name: submission.name, address: submission.email },
        subject: `Nova proposta de palestra: ${submission.talk_title}`,
        text: messageFor(submission),
      }),
    );
  } catch (error) {
    console.error('[proposta] cópia não enviada:', error?.message);
    // Se isto também falhar, a reserva vence sozinha em 5 minutos.
    await mark({ copy_claimed_at: null });
    throw new HttpError(502, 'A cópia não saiu agora. A proposta continua gravada.');
  }

  const done = await mark({ notified_at: new Date().toISOString() });
  if (done.error) console.error('[proposta] cópia enviada, mas não marcada:', done.error.message);
  return { sent: true };
});
