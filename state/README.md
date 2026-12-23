# state/ — dados locais

Tudo aqui é gerado no uso e fica **na máquina do jogador** (não é versionado, exceto
estes arquivos de semente). Apagar o conteúdo desta pasta reseta a organização, a memória
das IA e os relatórios; o mod continua funcionando.

| Pasta | O que guarda | Quem grava |
| --- | --- | --- |
| `catalog.json` | etiquetas, grupos, ordem, favoritos e notas dos mods | jogo e companion |
| `game/` | caixa de saída do jogo (`outbox.jsonl`), caixa de entrada (`inbox.json`), último id visto (`seen.json`) | jogo / companion |
| `shared/` | quadro de tarefas, linha do tempo, índices, adendos entre IA, consolidação de funcionalidades | companion |
| `agents/<id>/` | memória e diário de cada IA (só a própria IA escreve) | via MCP |
| `mods/<mod>/` | memória e lista de funcionalidades de cada mod | via MCP |
| `perf/` | sessões de medição de desempenho | jogo e companion |
| `reports/` | relatórios de crash e análise | companion |
| `requests/` | pedidos antigos do jogo, já processados | companion |
| `repos/` | repositórios git das branches de mods | companion |
| `log/` | log do companion e erros capturados dentro do jogo | jogo e companion |
| `workshop/` | cache de buscas no workshop | companion |
| `dev/` | canal opcional de execução de Lua (desligado por padrão) | ver `dev/README.md` |

O formato de cada arquivo está em `docs/BRIDGE-PROTOCOL.md`.
