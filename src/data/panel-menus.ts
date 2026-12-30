// Menus do painel (/admin), na ordem em que aparecem.
//
// `key` é o nome do menu no banco: é ele que vai em panel_roles.menus e que as
// policies conferem com can_access() (supabase/schema.sql). Menu novo precisa
// entrar também no check "panel_roles_menus_check" de lá.
export type PanelMenu = {
  key: string;
  href: string;
  label: string;
  /** Só Administrador vê, e não pode ser dado a outro perfil. */
  adminOnly?: boolean;
  /** Fora do menu para todo mundo. A tela e os dados continuam existindo. */
  hidden?: boolean;
  icon: string;
};

const allMenus: PanelMenu[] = [
  {
    key: 'palestrantes',
    href: '/admin/palestrantes',
    label: 'Palestrantes',
    icon: '<path d="M12 2a3 3 0 0 0-3 3v7a3 3 0 0 0 6 0V5a3 3 0 0 0-3-3Z"></path><path d="M19 10v2a7 7 0 0 1-14 0v-2"></path><line x1="12" x2="12" y1="19" y2="22"></line>',
  },
  {
    key: 'eventos',
    href: '/admin/eventos',
    label: 'Eventos',
    icon: '<rect width="18" height="18" x="3" y="4" rx="2" ry="2"></rect><line x1="16" x2="16" y1="2" y2="6"></line><line x1="8" x2="8" y1="2" y2="6"></line><line x1="3" x2="21" y1="10" y2="10"></line>',
  },
  {
    key: 'mailing',
    href: '/admin/mailing',
    label: 'Mailing',
    icon: '<rect width="20" height="16" x="2" y="4" rx="2"></rect><path d="m22 7-8.97 5.7a1.94 1.94 0 0 1-2.06 0L2 7"></path>',
  },
  {
    key: 'campanhas',
    href: '/admin/campanhas',
    label: 'Campanhas',
    adminOnly: true,
    // Fora de uso por enquanto (ACS-11). Para o menu voltar, é só apagar a
    // linha abaixo.
    hidden: true,
    icon: '<path d="m3 11 18-5v12L3 14v-3z"></path><path d="M11.6 16.8a3 3 0 1 1-5.8-1.6"></path>',
  },
  {
    key: 'dashboard',
    href: '/admin/dashboard',
    label: 'Dashboard',
    icon: '<rect width="7" height="9" x="3" y="3" rx="1"></rect><rect width="7" height="5" x="14" y="3" rx="1"></rect><rect width="7" height="9" x="14" y="12" rx="1"></rect><rect width="7" height="5" x="3" y="16" rx="1"></rect>',
  },
  {
    key: 'usuarios',
    href: '/admin/usuarios',
    label: 'Usuários',
    adminOnly: true,
    icon: '<path d="M16 21v-2a4 4 0 0 0-4-4H6a4 4 0 0 0-4 4v2"></path><circle cx="9" cy="7" r="4"></circle><path d="M22 21v-2a4 4 0 0 0-3-3.87"></path><path d="M16 3.13a4 4 0 0 1 0 7.75"></path>',
  },
];

export const panelMenus = allMenus.filter((menu) => !menu.hidden);

/** Os que o Administrador pode marcar para os outros perfis. */
export const grantableMenus = panelMenus.filter((menu) => !menu.adminOnly);
