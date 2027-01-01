// O que a conta logada pode ver no painel. Serve só para montar a tela: quem
// barra de verdade é o banco (can_access e as policies do schema.sql).
import { supabase } from './supabase';

export type PanelAccess = {
  isAdmin: boolean;
  menus: string[];
  displayName: string | null;
  avatar: string | null;
};

const cacheKey = (userId: string) => `painel-acesso:${userId}`;

export function cachedAccess(userId: string): PanelAccess | null {
  try {
    return JSON.parse(sessionStorage.getItem(cacheKey(userId)) ?? 'null');
  } catch {
    return null;
  }
}

/** null: a conta existe, mas não tem acesso ao painel. */
export async function loadAccess(userId: string): Promise<PanelAccess | null | 'error'> {
  const { data, error } = await supabase
    .from('profiles')
    .select('display_name, avatar_emoji, is_admin, role_id, panel_roles(menus)')
    .eq('id', userId)
    .maybeSingle();

  if (error) return 'error';
  if (!data?.is_admin && !data?.role_id) {
    sessionStorage.removeItem(cacheKey(userId));
    return null;
  }

  const role = data.panel_roles as unknown as { menus: string[] } | null;
  const access: PanelAccess = {
    isAdmin: data.is_admin,
    menus: role?.menus ?? [],
    displayName: data.display_name,
    avatar: data.avatar_emoji,
  };
  sessionStorage.setItem(cacheKey(userId), JSON.stringify(access));
  return access;
}
