---
name: criar-mod
description: Cria um mod novo a partir de uma ideia. Use para mods de Don't Starve Together neste projeto.
---
<!-- Origem: ai/prompts/criar-mod.md. Gerado por `node workspace/ww.mjs agents`. Mude a origem, não este arquivo. -->

Ideia do jogador: (ideia indicado pelo jogador)

1. `ww_features_list` e `ww_workshop_search`: se um mod instalado ou do Workshop já faz isso, conte antes de criar. Leia `docs/ECOSYSTEM.md`: os mods do jogador se ajudam; use os serviços que existem e ofereça o seu.
2. Decida o tipo. `client` roda só no PC dele e entra em qualquer servidor; `server` muda as regras do mundo e só quem hospeda pode ligar. Na dúvida, `client`.
3. `ww_mod_create` gera um mod que já abre. Complete a partir dele, seguindo `ai/MOD-DEVELOPMENT.md`.
4. O que o jogo oferece está em `data/databundles/scripts.zip`. Confira ali o nome de cada componente, evento e textura que usar: não confie na memória.
5. `ww_mod_check`, corrija tudo, e `ww_features_append` para cada função do mod.
6. Diga ao jogador como ligar (Weaver > Mods), qual tecla usar e o que observar no teste.
