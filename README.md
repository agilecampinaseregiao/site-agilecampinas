# Site Agile Campinas

Landing page do Agile Campinas: história do grupo, eventos (via Sympla),
Call for Papers contínuo, redes sociais e contato.

Baseado no template do [site-awsugpiracicaba](https://github.com/aws-ug-piracicaba/site-awsugpiracicaba),
trocando a integração com Meetup pela API oficial da Sympla.

Veja [SETUP.md](./SETUP.md) para instalar, configurar e publicar.

## Stack

- [Astro](https://astro.build) — build estático, roda em qualquer host.
- [Supabase](https://supabase.com) — grava as inscrições do Call for Papers
  direto do navegador, e guarda os eventos da Sympla já sincronizados (free
  tier).
- Sincronização com a Sympla via GitHub Action, usando a **API oficial**
  (token de produtor, sem scraping): um script busca os eventos do produtor
  3x ao dia e grava no Supabase — veja o passo 5 do [SETUP.md](./SETUP.md).
- Tradução automática para o idioma do navegador do visitante e tema
  claro/escuro, sem nenhuma configuração.
