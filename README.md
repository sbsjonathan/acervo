# Acervo no GitHub Pages

O Acervo reúne 30 capas de álbum em Cover Flow. A página roda no GitHub Pages. O Supabase guarda as fotos, suas posições, o vínculo entre cada variação e a capa, o autor, a categoria e o coração de cada imagem.

## Publicação

O workflow [pages.yml](.github/workflows/pages.yml) publica a branch `main` e também pode ser executado pelo botão **Run workflow**. A configuração em **Settings → Pages → Build and deployment → Source** é **GitHub Actions**.

## Configuração do Supabase

1. Aplique [schema.sql](supabase/schema.sql) ao projeto que recebe as fotos.
2. Configure na função o segredo `GITHUB_PAGES_ORIGIN` com a origem exata da página, como `https://sbsjonathan.github.io`.
3. Publique a função com `supabase functions deploy acervo-images --remote=SEU-PROJETO --use-api`.
4. Preencha [public/config.js](public/config.js) com a URL do projeto e uma chave pública `publishable` ou `anon`. O GitHub Actions publica essa configuração junto com a página.

Qualquer visitante pode preencher um álbum vazio, adicionar variações, substituir ou apagar fotos e editar seus dados. Os corações são compartilhados entre os aparelhos. O banco protege a posição já preenchida e a função usa a chave de serviço do Supabase no servidor. O esquema disponibiliza leitura pública das fotos.

## Acesso ao Supabase em outro chat

Para continuar o Acervo, abra o repositório `sbsjonathan/acervo`. O projeto Supabase se chama **Acervo** e sua referência é `isbkjxdaqjuvitrytesb`. [Repositório no GitHub](https://github.com/sbsjonathan/acervo) · [Painel do projeto](https://supabase.com/dashboard/project/isbkjxdaqjuvitrytesb)

No terminal do novo chat, verifique se a CLI já tem acesso à conta. Um chat no mesmo ambiente pode aproveitar a sessão existente.

```sh
npx --yes supabase projects list
```

Se a CLI pedir autenticação, rode `npx --yes supabase login` em um terminal interativo. O titular autoriza o acesso pelo navegador. Repita a listagem e confira o nome e a referência do projeto. Para consultar as funções do Acervo, use `npx --yes supabase functions list --remote=isbkjxdaqjuvitrytesb`. Para trabalhar em outro projeto, peça ao titular o nome ou a referência antes de selecioná-lo.

O GitHub Pages carrega a chave pública de [public/config.js](public/config.js). A função `acervo-images` roda no Supabase e usa a credencial de serviço no servidor. A sessão administrativa pertence à CLI. Use o fluxo oficial de login para um novo ambiente e mantenha os tokens fora do chat e do repositório.

## Usar o catálogo

Toque no texto pequeno da capa para escolher o autor e no título grande para escolher a categoria. A opção **Outro** na lista de autores permite digitar um nome. Em álbuns vazios, as escolhas acompanham a foto enviada pelo **+**. Em álbuns com foto, cada alteração é salva automaticamente.

Deslize na horizontal para trocar de capa. Em uma capa com foto, deslize para cima ou toque na seta para abrir as variações. O **+** nessa janela permite escolher várias imagens do aparelho. Cada variação começa com o autor e a categoria da capa e pode ser editada individualmente. Deslize na vertical ou toque nas miniaturas para escolher uma imagem. A seta para baixo fecha a janela.

Toque na capa ou na prévia de uma variação para abrir a foto em tela cheia. No menu **•••**, escolha **Substituir foto** para selecionar outra imagem do aparelho. A nova foto mantém a posição, o autor, a categoria, o coração e o vínculo com o álbum.

Para retirar imagens do catálogo com possibilidade de recuperação, abra o mesmo menu. Na capa, **Arquivar álbum** guarda a capa e todas as suas variações e libera a posição. Em uma variação, **Arquivar foto** guarda só aquela imagem. O administrador pode recuperar os dados pela tabela privada `public.catalog_image_archive` e os arquivos pelo bucket `catalog-images` no Supabase Storage.

Para excluir permanentemente a imagem aberta, escolha **Apagar foto** e confirme. Apagar uma variação preserva as demais fotos. Ao apagar a capa, a variação mais antiga que restar ocupa o lugar dela e mantém seus próprios dados. Se o álbum contiver apenas a capa, ele volta a ficar vazio.

## Teste local

Execute `bash scripts/build-pages.sh` e sirva a pasta `dist`.
