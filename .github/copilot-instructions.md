# Instruções do Projeto

## Contexto e arquitetura

- O produto se chama **Controle de Aquário**. “AquaManager” aparece apenas em identificadores internos legados; não o use como nome exibido.
- A aplicação é uma SPA mobile-first e PWA, servida como arquivos estáticos. O frontend usa HTML semântico, CSS próprio e módulos JavaScript ES6+ em `js/`; não há servidor Node.js/Express.
- O `index.html` carrega Tailwind CSS, Font Awesome e Chart.js por CDN. O cliente Supabase v2 é importado por URL em `js/supabaseClient.js`. Reutilize essas dependências e o padrão existente; não adicione frameworks, bundlers ou pacotes sem autorização e explicação completa do objetivo e como será usado.
- As telas e regras ficam em `js/modules/`; `js/app.js` coordena a aplicação e `js/modules/shared.js` concentra utilitários compartilhados. Preserve essa organização e atualize `sw.js` quando adicionar ou renomear arquivos incluídos no cache do PWA.
- O backend e os dados usam Supabase: PostgreSQL, Auth, Storage, RLS, migrations SQL e, quando aplicável, Edge Functions em `supabase/functions/`. Se necessario também usa triggers.
- Nunca entregue uma tarefa sem confirmar se todas as etapas, foram construidas e aplicadas. Caso não tenham sido aplicadas mencione na resposta quais etapas não foram concluidas e motivo exato de não terem sido aplicadas.
- Usamos o Resend como serviço de envio de e-mails.

## Supabase e banco de dados

- O MCP `supabase-aquario` está configurado no workspace. Antes de escrever ou alterar queries, testes SQL ou migrations, consulte por MCP o schema, as colunas, as políticas de RLS e o estado atual do projeto. Não deduza nomes nem suponha que uma migration esteja aplicada.Consulte o MCP apenas quando a tarefa envolver banco de dados, queries ou Edge Functions, caso não envolva não o acione.
- `schema.sql` é um snapshot histórico destinado à instalação em um projeto vazio; não o execute no projeto existente nem reaplique migrations já instaladas. Confira o histórico e o estado atuais antes de propor ou executar alterações no banco.
- Não execute SQL mutável, aplique migrations nem altere dados no Supabase remoto sem pedido explícito do usuário. Ao preparar mudanças, prefira uma migration incremental compatível com os dados existentes e inclua validações e testes SQL pertinentes.
- Mantenha o isolamento por usuário com RLS e as verificações de propriedade já adotadas. Nunca exponha `service_role`, senhas ou outros segredos no frontend. A chave publishable/anon é pública; não a trate como substituta das políticas de RLS.
- Use `async/await`, trate explicitamente `error` nas respostas do Supabase e propague ou apresente falhas de forma clara. Não esconda erros com resultados padrão que pareçam sucesso.

## Código e interface

- Responda ao usuário e escreva comentários novos em português. Mantenha textos da interface em pt-BR, valores monetários em BRL e datas no formato pt-BR, conforme o comportamento existente.
- Reutilize funções e padrões existentes, incluindo os helpers de escape antes de interpolar dados dinâmicos em HTML. Não insira conteúdo do usuário ou do banco sem sanitização; prefira `textContent` quando não for necessário renderizar marcação.
- Use `querySelector` e `addEventListener` seguindo os módulos existentes. Preserve acessibilidade, comportamento mobile, autenticação e compatibilidade com o PWA.
- Faça alterações cirúrgicas, apenas nos arquivos necessários. Não instale dependências nem altere configurações fora do escopo sem autorização.

## Testes e validação

- Para testes locais de regressão, use Node.js e o runner nativo, sem instalar Jest, Mocha ou outro framework:
  `node --experimental-vm-modules --test tests\regressoes.test.mjs`
- Os testes em `supabase/tests/` são scripts SQL; consulte o estado e o schema via MCP e só os execute em um ambiente apropriado, com as permissões e o escopo confirmados.
- Os testes simulados de interface não substituem a validação real no navegador ou no Supabase. Informe claramente o que foi e não foi validado.
- No arquivo configuracoes.js, tem um local chamado "Versão do app" que deve ser mantido atualizado conforme as alterações no projeto forem feitas. Certifique-se de incrementar a versão atualizada a cada mudança do código, e informar isso em todas as respostas que me der.
