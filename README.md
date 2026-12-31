# VOCÊ PRECISA — site do MVP (GitHub Pages + Supabase)

"Você precisa, nós encontramos." O cliente publica um pedido, os profissionais da categoria e do concelho
recebem o cartão e enviam propostas, e o cliente aceita uma. Só então o telefone é partilhado, e apenas com
o profissional escolhido.

- **Site:** ficheiros estáticos (HTML, CSS, JavaScript), publicados pelo GitHub Pages.
- **Banco, contas e fotografias:** Supabase (Postgres, Auth e Storage), região da União Europeia.
- **Regras:** todas no banco (`supabase/schema.sql`). O site só chama funções; nenhuma tabela é acessível
  diretamente, e as fotografias ficam num armazenamento privado.

## Estrutura

```
index.html, cadastro.html, entrar.html, conta.html, painel.html,
pedido-novo.html, pedido.html, como-funciona-prestadores.html, privacidade.html
css/style.css
js/config.js       ← endereço e chave pública do Supabase (o único ficheiro a preencher)
js/supa.js         ← ligação ao Supabase (sessão, funções, fotografias)
js/common.js       ← utilitários partilhados pelas páginas
js/*.js            ← um script por página
supabase/schema.sql  ← tabelas, regras de segurança e funções (executar no SQL Editor)
supabase/admin.sql   ← tornar a sua conta administradora
```

---

## Publicar — passo a passo

### 1. Banco no Supabase

1. Abra o projeto `voce-precisa` em <https://supabase.com/dashboard>.
2. Menu **SQL Editor** → **New query** → cole o conteúdo inteiro de `supabase/schema.sql` → **Run**.
   Deve terminar com "Success. No rows returned".
   O ficheiro pode ser executado de novo mais tarde (para atualizações) sem apagar dados.

### 2. Contas (Authentication)

Em **Authentication → Sign In / Providers → Email**:

- **Confirm email: desligado** durante a fase de testes. No plano gratuito, o e-mail do Supabase só é
  entregue a membros da equipa do projeto e no máximo 2 por hora, por isso as pessoas convidadas não
  receberiam a confirmação. Quando houver um serviço de e-mail próprio (SMTP), volte a ligar.
- **Minimum password length: 8** (o site também pede 8).
- **Save**.

Em **Authentication → URL Configuration**, ponha em **Site URL** o endereço do site do passo 4
(ex.: `https://SEU-UTILIZADOR.github.io/voce-precisa/`).

### 3. Ligar o site ao Supabase

Em **Project Settings → API Keys** (ou no botão **Connect**), copie:

- o **Project URL** (`https://xxxx.supabase.co`);
- a **Publishable key** (`sb_publishable_...`).

Abra `js/config.js` e substitua os dois valores.

> ⚠️ Nunca ponha no site a **Secret key** (`sb_secret_...`) nem a antiga `service_role`.
> A chave publicável é pública por natureza: quem protege os dados são as regras do banco.

### 4. GitHub Pages

1. No repositório público `voce-precisa`: **Add file → Upload files**, arraste **o conteúdo** desta pasta
   (os ficheiros e as pastas `css`, `js`, `supabase`; inclua o ficheiro `.nojekyll`) → **Commit changes**.
2. **Settings → Pages** → *Build and deployment*: **Deploy from a branch**, branch **main**, pasta
   **/ (root)** → **Save**.
3. Passado 1 a 2 minutos, o endereço aparece no topo da mesma página
   (`https://SEU-UTILIZADOR.github.io/voce-precisa/`).

### 5. A sua conta de administração

1. **Authentication → Users → Add user → Create new user**: o seu e-mail e uma senha forte, com
   **Auto Confirm User** marcado.
2. **SQL Editor**: execute `supabase/admin.sql` (já tem o seu e-mail).

### 6. Testar

Num telemóvel crie uma conta de profissional (por exemplo Canalização, Lisboa); noutro navegador ou em
janela anónima crie uma conta de cliente e faça um pedido nessa categoria e concelho. O cartão aparece no
painel do profissional, que envia uma proposta; o cliente aceita e ambos passam a ver o telefone um do outro.

---

## Atualizar o site

Altere os ficheiros e volte a enviá-los no GitHub (**Add file → Upload files**, mesmos nomes).
O GitHub Pages publica sozinho em 1 a 2 minutos. Se mudar `supabase/schema.sql`, execute-o de novo no
SQL Editor.

## Ver e gerir dados

- **Table Editor** mostra as tabelas (só o dono do projeto vê, nunca o público).
- Bloquear uma conta (no SQL Editor):
  `update public.profiles set status = 'blocked' where email = 'pessoa@exemplo.pt';`
- Os registos de autorização de partilha do telefone ficam na tabela `consents`
  (texto aceite, versão, data, pedido, profissional autorizado e revogação).

## Limites a ter em conta

- **Plano gratuito do Supabase:** 500 MB de banco e 1 GB de ficheiros. Um projeto sem atividade durante
  uma semana é **pausado**; reativa-se no painel do Supabase (os dados mantêm-se).
- **Autorização no cadastro:** o Supabase cria a conta diretamente, por isso o registo dessa primeira
  autorização fica com data, versão e texto, mas sem endereço IP. As autorizações do pedido e da aceitação
  têm IP e navegador.
- **E-mail:** sem confirmação de e-mail nem "esqueci a senha" até haver SMTP próprio. Se alguém esquecer a senha,
  apague a conta em **Authentication → Users** e peça um novo cadastro.
- **Fase de testes:** o aviso no topo das páginas pede que não se usem dados reais.
