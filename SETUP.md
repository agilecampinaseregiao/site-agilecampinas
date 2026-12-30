# Setup

Site estático (Astro) do Agile Campinas: história, eventos da Sympla, Call
for Papers contínuo, redes sociais e contato.

Builda para HTML/CSS/JS puro e sobe em qualquer hospedagem: Vercel, Netlify,
Cloudflare Pages, GitHub Pages, FTP tradicional. Só o que precisa de servidor
(pasta `api/`, passo 9) depende da Vercel. Tudo que tem custo
(Supabase, GitHub Actions, Vercel) roda no free tier.

O que já vem pronto, sem nenhuma configuração:

- **Tema claro/escuro** com ícone no topo (claro é o padrão).
- **Tradução automática** para o idioma do navegador do visitante (widget do
  Google, roda sozinho, sem botão nem banner visível).
- Ícones de Instagram, LinkedIn e e-mail na seção de contato.

O que ainda precisa de dados reais (coberto passo a passo abaixo): logo,
redes sociais, e as integrações com Supabase e Sympla.

## 1. 🤖 Instalar e rodar localmente

```bash
npm install
cp .env.example .env
npm run dev
```

Abre em `http://localhost:4321`.

## 2. 👤 Dados do grupo

O nome, o e-mail de contato (`agilecampinaseregiao@gmail.com`) e o endereço do
site ficam em `src/data/group.js`. O resto (tagline, textos, redes) fica em
`src/data/site.config.ts`. O que falta confirmar:

- `history` — os dois parágrafos de "Quem somos" estão com um texto genérico
  sobre a comunidade; revise com a liderança do grupo.
- `social.instagram` / `social.linkedin` — estão com URLs de exemplo
  (`instagram.com/agilecampinas`, `linkedin.com/company/agile-campinas`);
  confirme se essas contas existem ou passe as reais.
- `sympla.producerUrl` — URL pública da página do produtor na Sympla (usada
  como link de "ver todos os eventos"); confirme a URL real.

## 3. 🤖 Logo e favicon

Precisa de duas coisas, a partir da arte do grupo:

- `public/logo.png` — a logo completa (como aparece no cabeçalho do site).
- `public/favicon.png` — um recorte **circular**, só do símbolo/ícone da
  marca, sem texto.

Mande o arquivo de logo em PNG (resolução maior possível). Os scripts em
`scripts/process-logo.py` e `scripts/make-favicon.py` (herdados do template
original) cuidam do resto — veja os comentários de cada um para o uso exato.

## 4. 👤🤖 Call for Papers (Supabase — grátis)

O formulário grava direto no Supabase, sem backend próprio.

1. 👤 Crie um projeto grátis em [supabase.com](https://supabase.com).
2. 👤 No **SQL Editor** do projeto, cole e rode o conteúdo de
   `supabase/schema.sql` deste repositório.
3. 👤 Copie a **Project URL** e a **anon public key** (ou, na notação nova do
   Supabase, a **publishable key**, `sb_publishable_...`) em
   **Settings → API** (ou **Project Settings → Data API**).
4. 🤖 Coloque essas duas em `.env` (local) e nas variáveis de ambiente da
   hospedagem (passo 7):
   ```
   PUBLIC_SUPABASE_URL=https://xxxx.supabase.co
   PUBLIC_SUPABASE_ANON_KEY=ey...
   ```

## 5. 👤 Eventos vindos da Sympla (API oficial)

Diferente do Meetup, a Sympla tem uma API oficial de verdade — não precisa de
scraping nem de conta paga.

1. Confirme que o passo 4.2 rodou `supabase/schema.sql` inteiro (cria também
   `group_content` e `events_count_history`, usadas aqui).
2. 👤 Na conta de produtor do Agile Campinas na Sympla: **Minha Conta →
   Integrações**, gere o **token** de API.
3. 👤 No GitHub, em **Settings → Secrets and variables → Actions** do
   repositório, crie três secrets:
   ```
   SUPABASE_URL=https://xxxx.supabase.co
   SUPABASE_SERVICE_ROLE_KEY=ey...      (a service role, nunca a anon key)
   SYMPLA_TOKEN=...                     (token de produtor do passo acima)
   ```
4. O workflow `.github/workflows/sync-sympla.yml` já roda 3x por dia sozinho.
   Para rodar na hora: aba **Actions** do repositório → "Sync Sympla data" →
   **Run workflow**.
5. Para testar localmente:
   ```bash
   SUPABASE_URL=... SUPABASE_SERVICE_ROLE_KEY=... SYMPLA_TOKEN=... node scripts/sync-sympla.mjs
   ```

O topo da página usa os mesmos dados: um carrossel com até 3 eventos em
aberto ou, sem nenhum, um banner com os últimos encontros. O que é "em aberto"
é decidido na hora da visita (evento que já começou sai sozinho), sem esperar
a próxima sincronização.

O site lê a tabela `group_content` direto do navegador, sempre com o dado
mais recente, sem precisar rebuildar. Se a API da Sympla mudar ou cair, o
script falha **sem sobrescrever o cache** (os dados antigos continuam no ar)
e a aba Actions mostra o erro.

## 6. 🤖 Tema e tradução automática — nada a configurar

- O toggle de tema (claro/escuro) no cabeçalho já funciona, com claro como
  padrão; a escolha do visitante fica salva no navegador dele.
- O site se traduz sozinho para o idioma do navegador de quem visita, sem
  clicar em nada. Conteúdo carregado depois (eventos vindos da Sympla) é
  re-traduzido assim que aparece na tela.
- Para desativar manualmente em um navegador específico, rode no console:
  `localStorage.setItem('ug-translate-lang', 'off')` e recarregue.

## 7. 👤 Deploy

🤖 Build de produção:

```bash
npm run build
```

Gera a pasta `dist/` com arquivos estáticos prontos.

- **Vercel / Netlify / Cloudflare Pages (recomendado)**: 👤 conecte o
  repositório pelo painel, comando de build `npm run build`, pasta de saída
  `dist`. Configure lá `PUBLIC_SUPABASE_URL` e `PUBLIC_SUPABASE_ANON_KEY` do
  passo 4 — variáveis novas só valem a partir do próximo build, dispare um
  redeploy manual depois de adicioná-las.
- **GitHub Pages**: 👤 publique o conteúdo de `dist/` numa branch `gh-pages`
  ou via Actions.

## 8. 👤🤖 Painel administrativo (`/admin`) — opcional

Área interna para a liderança gerir Call for Papers, eventos manuais,
mailing e campanhas, igual ao painel original — veja os comentários em cada
tela de `src/pages/admin/`. Para habilitar:

1. 👤 Confirme que rodou `supabase/schema.sql` (seguro rodar quantas vezes
   precisar — usa `create table if not exists`).
2. 👤 No Supabase, em **Authentication**, confirme que o provedor **Email**
   está ativado.
3. 👤 Só para o **primeiro Administrador**: em **Authentication → Users → Add
   user**, crie a sua conta, com **Auto Confirm User** marcado. Depois, no
   **SQL Editor**, troque o e-mail e rode:
   ```sql
   insert into public.profiles (id, is_admin)
   select id, true from auth.users where email = 'email-da-conta@exemplo.com'
   on conflict (id) do update set is_admin = true
   returning id, is_admin;
   ```
   Tem que voltar uma linha com `is_admin = true`. Se não voltar nenhuma, o
   e-mail não bate com o da conta criada.
4. Acesse `/admin` e entre com esse e-mail e senha. Se aparecer que a conta
   "não tem acesso ao painel", falta o passo 3.
5. As outras pessoas você cadastra no próprio painel, em **Usuários** (precisa
   do passo 9). Lá também se troca o perfil, se retira o acesso e se gera um
   link novo para quem esqueceu a senha.

Perfis:

- **Administrador** vê todos os menus e cuida dos usuários. O banco não deixa
  o painel ficar sem nenhum: para trocar o único, promova o novo antes.
- **Operador** vê só os menus marcados em **Usuários → Menus de cada perfil**.
  Começa com Palestrantes, Eventos e Dashboard.

A regra vale no banco (`can_access()` em `supabase/schema.sql`), não só na
tela. Para criar outro perfil, inclua uma linha em `public.panel_roles`; ele
aparece sozinho em **Usuários**.

Excluir em Palestrantes ou no Mailing não apaga: o cadastro sai das listas e
dos envios, fica guardado com quem excluiu e quando, e pode ser restaurado. Quem
se descadastra pelo link do e-mail só volta se se inscrever de novo no site. Se
alguém pedir a remoção definitiva dos dados (LGPD), apague a linha em **Table
Editor**, no Supabase.

## 9. 👤 Chave do servidor

Cadastrar usuário exige a chave de serviço do Supabase, que dá acesso total ao
banco. Ela fica só no servidor da Vercel, usada pelas funções da pasta `api/`.
Sem ela, o site e o resto do painel funcionam; só o cadastro de usuário avisa
que falta configurar.

1. No Supabase, em **Project Settings → API Keys**, copie a **secret key**
   (`sb_secret_...`) ou, na notação antiga, a **service_role**.
2. Na Vercel, no projeto do site, em **Settings → Environment Variables**, crie
   `SUPABASE_SERVICE_ROLE_KEY` com esse valor, marcada como **Sensitive** e só
   para **Production**. Nunca use o prefixo `PUBLIC_`: ele manda a variável
   para o navegador.
3. Faça um **Redeploy**: variável nova só vale a partir do próximo deploy.

O link de criar senha vence no prazo de **Authentication → Sign In / Providers
→ Email → Email OTP Expiration** do Supabase (1 hora, se ninguém mudou).

As funções de `api/` rodam na Vercel. Em hospedagem só de arquivos, o site
funciona, mas o cadastro de usuário não.

## 10. 👤 Envio de e-mail pela conta do Gmail

Com isto ligado:

- cada proposta do Call for Papers manda uma cópia para o e-mail da comunidade
  (`src/data/group.js`) e para todos os Administradores do painel;
- o **Mailing** envia direto, um e-mail por pessoa, com link de descadastro;
- quem é cadastrado em **Usuários** recebe o link para criar a senha.

Sem isto, nada quebra: a proposta fica gravada, o Mailing abre o Gmail e o link
de senha aparece na tela para copiar.

É grátis. O Gmail comum aceita cerca de 500 destinatários por dia.

1. Entre em <https://myaccount.google.com> com a conta da comunidade e ligue a
   **Verificação em duas etapas**, em **Segurança**. O Google só libera senha de
   app com ela ligada.
2. Abra <https://myaccount.google.com/apppasswords>, crie uma senha de app com o
   nome "Site" e copie as 16 letras.
3. Na Vercel, crie a variável `GMAIL_APP_PASSWORD` com esse valor, **Sensitive**
   e só para **Production**. Precisa também da chave do passo 9.
4. Faça um **Redeploy**.

Trocar a senha da conta do Google cancela as senhas de app: aí é só criar outra
e atualizar a Vercel. Se a conta de envio não for a do e-mail de contato, defina
também `GMAIL_USER`. Para usar outro provedor no lugar do Gmail, defina
`SMTP_URL` (`smtps://usuario:senha@servidor`).

## 11. Checklist antes de divulgar o site

- [ ] Logo e favicon reais (hoje `public/logo.png` e `public/favicon.png`
      não existem — substitua os placeholders assim que tiver a arte).
- [ ] Confirmar/ajustar `history`, `social` e `sympla.producerUrl` em
      `site.config.ts` (passo 2).
- [ ] Enviar uma proposta de teste pelo Call for Papers e confirmar em
      **Table Editor → speaker_submissions** no Supabase.
- [ ] Rodar o GitHub Action "Sync Sympla data" manualmente uma vez e
      confirmar que os eventos aparecem no site.
- [ ] Redes sociais e e-mail reais em `site.config.ts`.
- [ ] Se for usar o painel `/admin`: criar ao menos um usuário e confirmar o
      login.

## Diferenças em relação ao template original (site-awsugpiracicaba)

- Integração de eventos trocada de Meetup (scraping da página pública) para
  **Sympla (API oficial)**, autenticada por token de produtor.
- `group_content.about_text` nunca é preenchido automaticamente — a Sympla
  não tem um "sobre o grupo" como o Meetup; o texto de `site.config.history`
  é sempre o que aparece em "Quem somos".
- A métrica do Dashboard (antes "total de membros no Meetup") virou "total
  de eventos publicados na Sympla" — a Sympla não expõe contagem de membros
  de uma comunidade, só eventos do produtor.

## Testes

O `supabase/schema.sql` tem testes de acesso (quem lê, quem grava, quem é
recusado), que rodam num PostgreSQL local descartável, nunca no Supabase:

```bash
tests/db/run.sh
```
