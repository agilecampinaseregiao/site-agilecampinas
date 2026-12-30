// Disparo do Mailing (ACS-8). A tela manda os escolhidos em lotes; aqui se
// confere o menu, se busca o endereço de cada um no banco e se envia um e-mail
// por pessoa, com o link de descadastro dela.
import { group } from '../src/data/group.js';
import { HttpError, json, jsonHandler } from '../server/http.js';
import { mailReady, withMailer } from '../server/mail.js';
import { requireMenu, serviceClient } from '../server/supabase.js';

const MAX_BATCH = 20;
const UUID = /^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i;

/** A tela pergunta se o envio está configurado, para saber que botão mostrar. */
export const GET = () => json(200, { ready: mailReady() });

function ids(value) {
  if (!Array.isArray(value) || !value.every((id) => UUID.test(id))) throw new HttpError(400, 'Pedido inválido.');
  return value;
}

export const POST = jsonHandler(async (request, body) => {
  await requireMenu(request, 'mailing');

  const subject = String(body.subject ?? '').trim();
  const message = String(body.message ?? '').trim();
  if (!subject || subject.length > 200) throw new HttpError(400, 'Preencha o assunto, com até 200 letras.');
  if (!message || message.length > 20_000) throw new HttpError(400, 'Preencha a mensagem, com até 20 mil letras.');
  const candidates = ids(body.candidates);
  const subscribers = ids(body.subscribers);
  const total = candidates.length + subscribers.length;
  if (total === 0 || total > MAX_BATCH) throw new HttpError(400, `Envie de 1 a ${MAX_BATCH} pessoas por vez.`);

  const targets = await serviceClient().rpc('mailing_targets', {
    candidate_ids: candidates,
    subscriber_ids: subscribers,
  });
  if (targets.error) throw new Error(`mailing_targets: ${targets.error.message}`);

  return withMailer(async (send) => {
    const results = await Promise.allSettled(
      targets.data.map((person) => {
        const leave = `${group.url}/descadastrar#${person.unsubscribe_token}`;
        return send({
          to: [person.email],
          subject,
          text: `${message}\n\n--\n${group.name}\nPara parar de receber estes e-mails: ${leave}`,
          list: { unsubscribe: { url: leave, comment: 'Parar de receber' } },
        });
      }),
    );
    results.forEach((result) => {
      if (result.status === 'rejected') console.error('[mailing] não enviado:', result.reason?.message);
    });
    // Quem não aparece em nenhuma das listas saiu ou foi excluído no meio tempo.
    const pick = (status) => targets.data.filter((_, i) => results[i].status === status).map((person) => person.id);
    return { sent: pick('fulfilled'), failed: pick('rejected') };
  });
});
