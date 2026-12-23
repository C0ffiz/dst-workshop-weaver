# O que está testado — e como testar

Última atualização: 2026-12-22. Mantenha este documento honesto: aqui separa-se
**o que roda de verdade** de **o que só está escrito**.

## Automatizado (roda fora do jogo)

```bash
py tests/lua/run.py            # 70 testes nas duas máquinas Lua do jogo
node tests/node/smoke.mjs      # 32 verificações do ciclo completo do companheiro
node tests/node/mcp-smoke.mjs  # 17 verificações do servidor MCP (protocolo real)
```

- Testes Lua precisam do `lupa` (`py -m pip install --target <pasta> lupa` e `set WW_LUPA_DIR=<pasta>`);
  testes Node usam só biblioteca padrão e rodam em `state` temporário.
- Cobertura por módulo:
  - `ww_util` — JSON próprio (`{}` × `[]`, ordem estável, UTF-8 intacto inclusive
    chinês/coreano, escapes por byte), arquivos (gravação quase atômica, criação de
    pastas, leitura de cauda de `.jsonl`), texto (UTF-8, fold de acentos), `safe`.
  - `ww_store` — `catalog.json` (gravar/reler/sync entre pontas, corrompido não derruba),
    grupos, etiquetas, ordenação manual, leitura do quadro.
  - `ww_bridge` — caixa de saída/entrada, mensagens não lidas, marcação de visto,
    heartbeat do companheiro, sessões de desempenho e relatórios em disco.
  - `ww_mods` — origem/tipo/estilo, situação, busca sem acento, filtro, ordenação,
    pontos de alteração em comum (conflitos).
  - `ww_perf` — janela ao vivo, sessão (fps, 1% low, p95, engasgos), censo, tendência
    de memória, avaliação normal/atenção/anormal, formato, diff A/B, callbacks por mod.
  - `ww_env`/`ww_game` — com objetos falsos do motor: entradas de mods, mundos,
    ligar/desligar (cliente e por mundo), workshop, censo de entidades, sessão de
    medição com atribuição por origem do arquivo.
  - Arquivos só-de-jogo — `modinfo.lua` (compilado **e** executado num ambiente limpo),
    `ww_ui.lua`, `ww_screen.lua`, `modmain.lua` (compilados).

## Não testado ainda (verdade sobre o estado)

- **Interface no jogo**: a tela e o painel nunca rodaram num cliente real. Os nomes
  de API foram conferidos no código do jogo e nos padrões do `claude_bridge` (que roda
  nesta versão), mas layout, foco e controles só com teste visual.
- **`TheSim:QueryServer` para domínios fora da Klei** — o transporte HTTP do
  companheiro depende disso (opcional; o transporte por arquivos é o principal).
- **Companheiro (`workspace/`)** — concluído e verificado por fumaça: ciclo completo
  da caixa de saída ao quadro/caixa de entrada, cadeia de eventos, idempotência do
  cursor, memória com substituição/adendo, duplicatas, índice, CLI de ponta a ponta
  e o servidor MCP falando JSON-RPC real. Não foi conectado a uma ferramenta de IA
  de verdade nem ao jogo rodando (a caixa de saída do teste é escrita à mão).
- **Servidor dedicado** — o mod não é carregado nele (só-cliente); o teste real é
  entrar num mundo.

## Como fazer o teste visual (quando for fazer)

1. Abrir o DST pelo Steam (versão 768736 na máquina de referência).
2. No menu de Mods, habilitar "Workshop Weaver" e Aplicar (o menu reinicia, como na
   tela de mods original).
3. Conferir: botão "Workshop Weaver" no menu principal; tela abre nas 5 abas; lista
   de mods mostra os instalados com estados corretos (ligado/atualização/baixando).
4. Entrar num mundo: painel visível (recolhido), tecla abre/fecha, "medir" gera
   `state/perf/sessions/*.json` e `perf.session` na caixa de saída.
5. Conferir `state/game/outbox.jsonl` com `hello`, `mods.snapshot`, `event` e,
   se um mod falhar, `loadfail`.
6. `node workspace/ww.mjs` (quando existir) deve processar a caixa de saída e
   responder em `state/game/inbox.json`, que o painel mostra.
