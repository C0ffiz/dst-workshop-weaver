# Testes

```powershell
python tests/lua/run.py          # regras em Lua, em Lua 5.1 e LuaJIT
python tests/game/run.py         # o mod inteiro contra os scripts reais do jogo
node tests/node/companion.mjs    # pedidos do jogo, memória, tarefas, vários processos
node tests/node/branches.mjs     # versões: unir, disputar, voltar, apagar
node tests/node/mods.mjs         # análise, criação, importação, imagens, Workshop, log
node tests/node/mcp-smoke.mjs    # servidor MCP por stdio
node tests/node/setup.mjs        # instalador, numa pasta de usuário falsa
node tests/motor/run.mjs         # o mod no motor de verdade, sem tela
```

Os testes em Lua precisam do `lupa` (`python -m pip install lupa`, ou `--target <pasta>` e `WW_LUPA_DIR=<pasta>`). Os de Node não precisam de nada além do Node e do git. Todos usam pastas temporárias (o do motor também): não tocam em `state/`, nos seus mods nem nas suas ferramentas de IA.

## A bancada (`tests/game`)

Carrega os scripts de verdade do seu DST, lidos direto de `scripts.zip`, com o `strict.lua` ligado, e simula só o motor em C++. É ela que pega o tipo de erro que derrubava a primeira versão: a sintaxe estava certa e os testes com objetos falsos passavam, mas o jogo caía ao ligar o mod.

`spec_ponta.lua` liga o companheiro de verdade (Node) ao jogo da bancada: cria uma versão, une uma atualização, atende um pedido e carrega os mods criados por IA. Mudou o protocolo ou o modelo de mod novo? Rode este primeiro: `python tests/game/run.py ponta`.

`spec_sessao.lua` derruba a sessão da conta Klei no meio da partida e trava a troca de mundo em tela preta (`ENGINE.account` é a conta de mentira).

`spec_cliques.lua` clica em tudo, em cada página e janela, no menu e no mundo, e confere no código compilado se todo nome usado existe. Página nova entra sozinha; só precisa de dados na tela para as linhas aparecerem.

`python tests/game/run.py --render <pasta>` desenha cada tela em PNG com as texturas do jogo, para ver o layout sem abrir o jogo. Precisa de Pillow (`WW_PIL_DIR`).

Um mod criado aqui também pode ser testado nela: ponha `tests/spec_*.lua` na pasta dele e rode `python tests/game/run.py --mod <pasta>`. `mods/weaver_missoes/tests` é um exemplo com HUD, mouse e mundo de mentira.

O que ela **não** prova: física, rede, som, desempenho real, foco com controle e o comportamento do Steam (inscrição, download).

## O motor (`tests/motor`)

O jogo vem com um servidor dedicado sem gráficos: o mesmo motor, com as mesmas regras. O teste abre um, offline e com configuração temporária, carrega o Weaver, roda `probe.lua` lá dentro e o encerra antes de criar mundo. São uns 10 segundos e 400 MB; ele se recusa a rodar com menos de 900 MB livres.

É a única prova de que algo grava, lê ou derruba o jogo. A bancada imita as regras medidas aqui (`tests/game/bootstrap.lua`): se uma nova versão do jogo mudar alguma, este teste acusa, e as duas mudam juntas. Para descobrir uma regra nova, escreva a pergunta em `probe.lua` e rode.

Não cobre tela, Steam nem o mundo.

## No jogo

A bancada não substitui isto. Depois de mudar as telas ou os ganchos:

1. Menu > Mods > ligar Workshop Weaver > Aplicar. Se ele estiver "Travado! Desabilitado", ligue de novo: é a marca da queda anterior.
2. O botão Workshop Weaver aparece no menu principal. Abra as sete páginas.
3. Com o companheiro aberto, página Workshop: busque algo e abra a página no Steam. Página Mods: o ícone de pasta abre a pasta do mod. Feche o companheiro: a busca avisa e oferece o navegador.
4. Entre num mundo. A tecla do Weaver abre e fecha, e não reage com o chat aberto.
5. Desempenho > Medir. Termina sozinho e mostra o resultado.
6. Com o companheiro aberto (`install-uninstall.bat`, opção 1), escreva um pedido na página Assistentes e veja em `state/shared/BOARD.md`.
7. Se algo falhar: `node workspace/ww.mjs log`.
