// Contas do painel (/admin/usuarios). Criar conta e gerar link de senha exigem
// a chave de serviço do Supabase, que não pode ir para o navegador; por isso
// passam por aqui. Listar e mudar acesso vão direto ao banco (schema.sql).
import { group } from '../src/data/group.js';
import { HttpError, jsonHandler } from '../server/http.js';
import { mailReady, withMailer } from '../server/mail.js';
import { requireMenu, serviceClient } from '../server/supabase.js';

const EMAIL = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;

/**
 * Link de uso único para a pessoa criar a própria senha. O código vai depois
 * do #, que o navegador não manda a servidor nenhum, e só é gasto quando ela
 * clica em salvar: pré-visualização de link no e-mail ou no WhatsApp não gasta.
 */
async function passwordLink(service, request, email) {
  const { data, error } = await service.auth.admin.generateLink({ type: 'recovery', email });
  if (error) throw new Error(`generateLink: ${error.message}`);
  return `${new URL(request.url).origin}/admin/definir-senha#${data.properties.hashed_token}`;
}

/**
 * Gera o link e, se o envio estiver configurado, manda para a pessoa. O link
 * volta para a tela de qualquer jeito: se o e-mail falhar ou cair no spam, o
 * Administrador manda por outro caminho.
 */
async function deliverLink(service, request, email) {
  const link = await passwordLink(service, request, email);
  let emailed = false;
  if (mailReady()) {
    try {
      await withMailer((send) =>
        send({
          to: [email],
          subject: `Seu acesso ao painel do ${group.name}`,
          text: [
            `Você tem uma conta no painel do site do ${group.name}.`,
            '',
            'Crie a sua senha neste link, que vale uma vez e vence em pouco tempo:',
            link,
            '',
            'Se vencer, peça outro a um Administrador do site.',
            'Se você não esperava este e-mail, pode ignorar.',
          ].join('\n'),
        }),
      );
      emailed = true;
    } catch (error) {
      console.error('[usuarios] link não enviado:', error?.message);
    }
  }
  return { link, emailed };
}

async function create(request, caller, body) {
  const email = String(body.email ?? '').trim().toLowerCase();
  const name = String(body.name ?? '').trim();
  const isAdmin = body.isAdmin === true;
  const roleId = isAdmin ? null : String(body.roleId ?? '');
  if (!EMAIL.test(email) || email.length > 254) throw new HttpError(400, 'Confira o e-mail.');
  if (!name || name.length > 80) throw new HttpError(400, 'Preencha o nome, com até 80 letras.');
  if (!isAdmin && !roleId) throw new HttpError(400, 'Escolha o perfil.');

  const service = serviceClient();
  // Sem senha: ninguém escolhe nem vê a senha de outra pessoa. O e-mail entra
  // confirmado porque quem cadastra é um Administrador.
  const { data, error } = await service.auth.admin.createUser({ email, email_confirm: true });
  if (error?.code === 'email_exists') {
    throw new HttpError(409, 'Esse e-mail já tem conta. Libere o acesso na lista.');
  }
  if (error) throw new Error(`createUser: ${error.message}`);

  const profile = await service.from('profiles').upsert({ id: data.user.id, display_name: name });
  if (profile.error) throw new Error(`profiles: ${profile.error.message}`);

  // Com a sessão de quem pediu, e não com a chave de serviço: é o banco que
  // decide se essa pessoa pode dar acesso.
  const access = await caller.rpc('set_panel_access', {
    target: data.user.id,
    make_admin: isAdmin,
    new_role: roleId,
  });
  if (access.error) throw new Error(`set_panel_access: ${access.error.message}`);

  return deliverLink(service, request, email);
}

async function newLink(request, body) {
  const service = serviceClient();
  const { data, error } = await service.auth.admin.getUserById(String(body.userId ?? ''));
  if (error || !data.user?.email) throw new HttpError(404, 'Conta não encontrada.');
  return deliverLink(service, request, data.user.email);
}

export const POST = jsonHandler(async (request, body) => {
  const caller = await requireMenu(request, 'usuarios');
  if (body.action === 'create') return create(request, caller, body);
  if (body.action === 'link') return newLink(request, body);
  throw new HttpError(400, 'Pedido inválido.');
});
