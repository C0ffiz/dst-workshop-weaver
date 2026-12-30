---
name: unir-atualizacao
description: Une a atualização do Workshop na versão editada de um mod. Use para mods de Don't Starve Together neste projeto.
---
<!-- Origem: ai/prompts/unir-atualizacao.md. Gerado por `node workspace/ww.mjs agents`. Mude a origem, não este arquivo. -->

O original de um mod foi atualizado e a versão do jogador precisa receber as novidades sem perder o que ele mudou.

1. `ww_branches`: escolha as que estão em `ready` ou `conflict`.
2. `ww_branch_diff` mostra o que o jogador mudou. Entenda a intenção de cada mudança antes de unir.
3. Em `ready`: `ww_branch_merge`. Sem disputa, termina aqui.
4. Em `conflict`: os arquivos estão em `state/repos/<versão>/merge/`. Edite cada um até não sobrar marcador. Mantenha a intenção do jogador sobre o código novo do autor; se o autor já resolveu a mesma coisa, fique com a dele e conte ao jogador. Um arquivo `.original-novo` ao lado é o do autor, quando não dá para misturar (imagem, som).
5. `ww_branch_resolve`, depois `ww_mod_check` na versão.
6. `ww_message_player` com uma frase: o que entrou e o que mudou no que ele tinha.

Se ficou pior, `ww_branch_log` e `ww_branch_restore` voltam ao ponto anterior.
