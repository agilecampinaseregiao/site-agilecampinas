// Envio pela conta de Gmail da comunidade, com uma "senha de app" do Google
// (passo 10 do SETUP.md). Mensagens só em texto: nada do que uma pessoa digitou
// num formulário vira HTML no e-mail de outra.
import nodemailer from 'nodemailer';
import { group } from '../src/data/group.js';
import { HttpError } from './http.js';

export const mailReady = () => Boolean(process.env.GMAIL_APP_PASSWORD || process.env.SMTP_URL);

// Endereço como objeto é sempre uma pessoa só. Como texto, o nodemailer divide
// nas vírgulas, e um cadastro mal-intencionado viraria vários destinatários.
const single = (address) => ({ name: '', address });

/**
 * Abre a conexão, entrega uma função de envio e fecha no fim. `to` e `bcc` são
 * listas de endereços.
 * SMTP_URL (smtps://usuario:senha@servidor) troca o Gmail por outro provedor;
 * os testes usam um servidor de mentira.
 */
export async function withMailer(run) {
  if (!mailReady()) {
    throw new HttpError(503, 'O envio de e-mail ainda não foi configurado (passo 10 do SETUP.md).');
  }
  const account = process.env.GMAIL_USER || group.contactEmail;
  const transport = nodemailer.createTransport(
    process.env.SMTP_URL || {
      host: 'smtp.gmail.com',
      port: 465,
      secure: true,
      pool: true,
      maxConnections: 3,
      // O Google mostra a senha de app com espaços, que não fazem parte dela.
      auth: { user: account, pass: process.env.GMAIL_APP_PASSWORD?.replace(/\s/g, '') },
    },
  );
  try {
    return await run(({ to, bcc = [], ...message }) =>
      transport.sendMail({
        from: { name: group.name, address: account },
        to: to.map(single),
        bcc: bcc.map(single),
        ...message,
      }),
    );
  } finally {
    transport.close();
  }
}
