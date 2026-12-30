// O que o site (src/) e as funções do servidor (api/) precisam saber da
// comunidade. É .js, e não .ts, porque as funções rodam direto no Node da
// Vercel, sem passar pelo build do Astro.
export const group = {
  name: 'Agile Campinas',
  contactEmail: 'agilecampinaseregiao@gmail.com',
  // Endereço público, usado nos links que saem por e-mail.
  url: 'https://www.agilecampinas.com.br',
};
