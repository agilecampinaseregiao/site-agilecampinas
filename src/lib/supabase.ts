// Cliente Supabase usado no navegador pelo formulário de Call for Papers.
// Só a chave anônima (pública) roda aqui — ela só tem permissão de INSERT
// na tabela speaker_submissions (veja supabase/schema.sql).
import { createClient } from '@supabase/supabase-js';

const supabaseUrl = import.meta.env.PUBLIC_SUPABASE_URL;
const supabaseAnonKey = import.meta.env.PUBLIC_SUPABASE_ANON_KEY;

// Sem as env vars configuradas, usa um placeholder válido em vez de deixar
// createClient() lançar — assim toda chamada falha como um erro de rede
// normal (tratado nos componentes), em vez de quebrar a página inteira.
export const supabase = createClient(
  supabaseUrl || 'https://placeholder.invalid',
  supabaseAnonKey || 'placeholder-anon-key',
  // O site público é sempre visitante anônimo. Se usasse a sessão de quem está
  // logado no painel, essa pessoa cairia nas policies de "authenticated" e não
  // veria os eventos nem conseguiria enviar os formulários públicos.
  { auth: { persistSession: window.location.pathname.startsWith('/admin') } },
);
