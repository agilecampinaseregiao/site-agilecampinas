// Tudo que muda de uma comunidade para outra mora aqui (nome, e-mail e endereço
// ficam em group.js, porque o servidor também usa).
import { group } from './group.js';

export const site = {
  groupName: group.name,
  shortName: group.name,
  tagline: 'Comunidade ágil de Campinas e região.',

  // Usado em <title>, meta description e compartilhamento em redes sociais.
  description:
    'Comunidade Agile Campinas: eventos, troca de conhecimento sobre metodologias ágeis e Call for Papers aberto para quem quer palestrar.',

  // TODO: revisar este texto com a liderança do grupo — só aparece se o
  // Sympla ainda não tiver nenhum evento sincronizado (ver Events.astro).
  history: [
    'O Agile Campinas nasceu da vontade de reunir quem trabalha ou estuda métodos ágeis — Scrum, Kanban, XP e afins — na região de Campinas para trocar experiência, aprender junto e fortalecer a comunidade local.',
    'Realizamos encontros periódicos com palestras técnicas, cases reais e espaço para quem está dando os primeiros passos em agilidade. Todo mundo é bem-vindo — de quem nunca participou de uma dinâmica ágil até quem vive de coaching e facilitação.',
  ],

  // Perfis da comunidade, conferidos em 30/12/2026.
  social: {
    instagram: 'https://www.instagram.com/agilecampinas/',
    linkedin: 'https://www.linkedin.com/company/agilecampinas',
    facebook: 'https://www.facebook.com/agilecampinaseregiao',
    // Convite do grupo, conferido em 31/12/2026. Se alguém redefinir o link no WhatsApp, trocar aqui.
    whatsapp: 'https://chat.whatsapp.com/BiMYjg3qLmw5IKfFQGKOEH',
  },

  contactEmail: group.contactEmail,

  sympla: {
    // Página pública do produtor na Sympla, usada como link de "ver todos os
    // eventos" quando a lista sincronizada ainda está vazia (ver Events.astro
    // e Hero.astro).
    producerUrl: 'https://www.sympla.com.br/produtor/agilecampinas',
  },
} as const;
