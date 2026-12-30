---
name: melhorar-desempenho
description: Lê a última medição do jogo, acha o que pesa e propõe ou faz a correção. Use para mods de Don't Starve Together neste projeto.
---
<!-- Origem: ai/prompts/melhorar-desempenho.md. Gerado por `node workspace/ww.mjs agents`. Mude a origem, não este arquivo. -->

O jogo está lento ou engasgando. Trabalhe com a medição, não com palpite.

1. `ww_perf`: `findings` já diz o que está fora do normal; `budget` diz se o tempo vai para o Lua (mods e regras do jogo) ou para o motor (desenho, animação, física, rede); `mods_cpu` lista o custo por mod.
2. Motor acima de 60%: nenhum mod de Lua resolve. Olhe `entities` (o que há em volta) e `draw`, o teste que diz que tipo de objeto pesa na tela.
3. Um mod acima do limite: `ww_mod_structure` lista os trechos que rodam muito. As receitas estão em `ai/PERFORMANCE-PLAYBOOK.md`.
4. Mude uma coisa por vez, numa versão (`ww_branch_create`) ou num mod novo (`ww_mod_create`).
5. Vários mods dispensáveis pesando: `ww_profile_save` sugere um conjunto mais leve, que o jogador liga e desliga quando quiser. Diga o que ele perde.
6. Peça outra medição no mesmo lugar do mundo e compare com `ww_perf` (`before`, `after`). Sem ganho medido, desfaça.

Comando de console só se o jogador hospeda ou é administrador. Em servidor de outra pessoa, proponha apenas mods de cliente.
