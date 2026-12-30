# Trabalhar junto

Várias IAs usam esta pasta, em momentos diferentes e sem ver a conversa umas das outras. O que não estiver escrito aqui dentro se perde. As ferramentas `ww_*` gravam no lugar certo; este arquivo diz o que gravar e quando.

## Quem é você

- Um id estável por ferramenta: `claude-code`, `codex`, `cursor`, `gemini-cli`. A primeira chamada que grava fixa o id daquela conexão.
- Subagente usa barra: `claude-code/revisor`.
- `state/agents/<id>/` é a sua memória. Outras IAs podem ler, só você acrescenta.

## Tarefas

O quadro (`ww_board_list`, ou `state/shared/BOARD.md`) é o único lugar do que está planejado, em andamento e pronto.

- Procure antes de criar. O mesmo erro do jogo já soma na tarefa que existe.
- Assuma com `in_progress`. Por duas horas, outra IA não consegue tomar a tarefa de você.
- `summary` é uma frase com o que mudou e onde. Raciocínio longo vai em `ww_board_note`.
- `done` só depois de verificar. Diga na nota como verificou. Sem teste no jogo, diga que faltou.
- Tarefa pedida dentro do jogo (`created_by: player`) vem primeiro. Ao concluir, o jogador recebe o aviso na tela.

## Memória de um mod

Vale guardar o que a próxima IA teria de descobrir de novo: onde fica um valor, o que quebra se mudar, por que uma solução óbvia não serviu. Não guarde o que se lê no código em um minuto, nem o que só vale para esta conversa.

- `ww_memory_append`: como funciona por dentro. Use `refs` com `arquivo.lua:linha`.
- `ww_features_append`: o que o jogador percebe. O nome curto e comparável ("minimapa na tela") é o que revela dois mods fazendo a mesma coisa.

Corrigir:

| A entrada é | Faça |
| --- | --- |
| sua | nova entrada com `supersedes: "M-4"` |
| de outra IA | nova entrada com `addendum_for: "M-4"` |

A original fica no histórico nos dois casos. Se você mudou um arquivo que outra IA descreveu, avise com `ww_addenda_send`, citando arquivo e seção. Ela vê em `ww_addenda_list`.

## Linha do tempo

`state/shared/events.jsonl` registra cada mudança com um hash encadeado ao anterior. `node workspace/ww.mjs verify` aponta a linha que alguém alterou por fora.

## Falar com o jogador

`ww_message_player` aparece na tela do jogo. Uma ou duas frases, o que fazer agora, sem nome de função. Exemplo: "Pronto: o Minimapa parou de travar. Saia e entre no mundo para valer."

## Código

- Mantenha o estilo do mod que você está mudando, inclusive o idioma dos comentários.
- Comente o motivo quando ele não é óbvio pelo código.
- Não copie código de outro mod sem licença que permita.
- Um número de desempenho só entra em resposta se saiu de `ww_perf`.
