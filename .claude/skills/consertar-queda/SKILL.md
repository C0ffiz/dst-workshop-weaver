---
name: consertar-queda
description: Acha e conserta a causa de uma queda do jogo ou de um mod que não carrega. Use para mods de Don't Starve Together neste projeto.
---
<!-- Origem: ai/prompts/consertar-queda.md. Gerado por `node workspace/ww.mjs agents`. Mude a origem, não este arquivo. -->

Um mod derrubou o jogo ou não carregou. Conserte a causa.

1. `ww_status` e `ww_board_list`: se já existe tarefa desta queda, assuma (`ww_board_update` com `in_progress`) e leia com `ww_board_get`. Senão, `ww_game_errors` mostra as quedas e o log agrupado por mod.
2. No mod suspeito: `ww_memory_list` e `ww_mod_structure` antes de abrir código. Vá direto ao arquivo e à linha do rastro.
3. Descubra a causa, não só a linha que quebrou. O mod do rastro pode ser vítima: outro mod que altera a mesma classe ou arquivo aparece em `state/shared/mods-index.json`.
4. Mod do Workshop: `ww_branch_create` e edite `mods/wwb-…`. Mod local: edite a própria pasta.
5. `ww_mod_check` no que você editou. Se for uma versão, `ww_branch_commit`.
6. Registre a correção com `ww_features_append` (`fix`), conclua a tarefa e diga ao jogador o que testar.

Se o erro for do próprio jogo ou de um servidor de outra pessoa, diga isso e não invente correção.
