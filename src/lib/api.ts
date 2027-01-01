// Chamada às funções do servidor (pasta api/) com a sessão de quem está logado.
import { supabase } from './supabase';

export async function callApi<T>(
  path: string,
  body: unknown,
): Promise<{ data: T; error: null } | { data: null; error: string }> {
  const { data: auth } = await supabase.auth.getSession();
  try {
    const response = await fetch(path, {
      method: 'POST',
      headers: {
        'content-type': 'application/json',
        ...(auth.session && { authorization: `Bearer ${auth.session.access_token}` }),
      },
      body: JSON.stringify(body),
    });
    const result = await response.json();
    return response.ok ? { data: result, error: null } : { data: null, error: result.error };
  } catch {
    return { data: null, error: 'Não deu para falar com o servidor agora. Tente de novo em instantes.' };
  }
}
