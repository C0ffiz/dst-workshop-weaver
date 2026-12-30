---
description: Estuda um mod e guarda o que ele faz e como funciona
---
Estude o mod {{mod}} e deixe o que aprendeu para as próximas IAs.

1. `ww_memory_list` e `ww_features_list`: não refaça o que já está lá.
2. `ww_mod_structure` dá o mapa. Leia `modmain.lua` e só os arquivos que ele aponta.
3. `ww_features_append` para cada função que o jogador percebe, com nome curto e comparável ("minimapa na tela", "luz automática"). É isso que revela mods repetidos.
4. `ww_memory_append` para o que custou a descobrir: onde fica cada valor, o que quebra se mudar, com `arquivo.lua:linha` em `refs`.
5. Termine com um resumo de até dez linhas para o jogador: o que faz, o que pesa, com o que pode brigar.
