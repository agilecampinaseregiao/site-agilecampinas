// Clientes do Supabase usados pelas funções em api/.
import { createClient } from '@supabase/supabase-js';
import { HttpError } from './http.js';

const options = { auth: { persistSession: false, autoRefreshToken: false } };

function env(name) {
  const value = process.env[name];
  if (!value) throw new HttpError(503, `Falta configurar ${name} na Vercel (passo 9 do SETUP.md).`);
  return value;
}

/**
 * Chave de serviço: passa por cima das policies. Só existe no servidor, e só
 * depois de requireMenu() ou em função que não devolve nada do banco.
 */
export function serviceClient() {
  return createClient(env('PUBLIC_SUPABASE_URL'), env('SUPABASE_SERVICE_ROLE_KEY'), options);
}

/**
 * Exige uma conta logada com o menu liberado, conferido no banco com a sessão
 * dela. Devolve um cliente que age como essa conta. "usuarios" nunca está nos
 * menus de um perfil, então só Administrador passa.
 */
export async function requireMenu(request, menu) {
  const token = /^Bearer (.+)$/.exec(request.headers.get('authorization') ?? '')?.[1];
  if (!token) throw new HttpError(401, 'Entre no painel de novo.');

  const caller = createClient(env('PUBLIC_SUPABASE_URL'), env('PUBLIC_SUPABASE_ANON_KEY'), {
    ...options,
    global: { headers: { Authorization: `Bearer ${token}` } },
  });
  const { data, error, status } = await caller.rpc('can_access', { menu });
  if (status === 401) throw new HttpError(401, 'Sua sessão venceu. Entre no painel de novo.');
  if (error) throw new Error(`can_access: ${error.message}`);
  if (!data) throw new HttpError(403, 'Seu perfil não tem acesso a isto.');
  return caller;
}
