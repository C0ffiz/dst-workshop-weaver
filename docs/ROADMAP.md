# Situação do projeto

Atualizado em 2026-12-30, versão 0.3.0. Quem continuar deve atualizar este arquivo.

## Pronto e testado fora do jogo

- Gerenciar mods: ligar, desligar, configurar, dependências, etiquetas, grupos (ligar e desligar inteiros), perfis com volta ao anterior, favoritos, ordem, busca; cliente e servidor separados.
- Workshop: buscar, instalar, atualizar, atualizar sozinho (opcional).
- Versões editadas de mods com união de atualizações, mudanças linha a linha e pontos de retorno, tudo pela tela.
- Interface nos 11 idiomas do jogo, seguindo o dele; inglês para os demais.
- Setas e controle alcançam tudo o que o mouse alcança.
- Desempenho: por fase, por mod, por tipo de objeto, teste de desenho, comparação.
- Quedas: registro, culpado provável, desligar só ele; conflitos e mods repetidos.
- IA: 38 ferramentas por MCP ou terminal, tarefas, memória compartilhada, avisos na tela do jogo, execução de Lua autorizada pelo jogador.
- Criar, importar e conferir mods; PNG para `.tex`.
- Instalador que desfaz só o que fez.
- Reconectar e aplicar: trocar mods no meio da partida. Provado no jogo em 30/12/2026, num servidor de teste com senha e num servidor de verdade, na superfície e nas cavernas.
- Cópia para a Oficina da Steam, com página em 12 idiomas (`oficina/`), publicada em 30/12/2026: item 3866393074.

## Falta verificar no jogo de verdade

Já visto no cliente (23/12/2026): carrega com outros 46 mods, a tela de Mods abre, mede dentro de um mundo e grava. Gravar, ler e medir também estão provados no motor (`tests/motor`). Falta olhar, com a lista de `docs/TESTING.md`:

- cada página, por alguém;
- navegação com um controle de verdade;
- inscrição e download pelo Steam;
- o jogo reconhecer uma versão recém-criada sem reabrir;
- custo da medição em mundo grande;
- a conta de tempo por mod quando um embrulha o outro.

## Ecossistema

Os mods feitos com o Weaver conversam entre si: `docs/ECOSYSTEM.md` tem a porta, os serviços e os próximos passos. O primeiro é `mods/weaver_missoes` (fora deste repositório), no lugar do DST Memorandum.

## Ideias para depois

- Mostrar no jogo as notas de atualização que o autor escreve no Workshop.
