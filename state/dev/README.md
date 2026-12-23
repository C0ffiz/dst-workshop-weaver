# state/dev/ — canal de desenvolvimento (desligado por padrão)

Com este canal ligado, o mod em execução lê `state/dev/exec.lua` (se existir), executa o
arquivo no ambiente do jogo e grava o resultado em `state/dev/exec.result.txt`. Serve para
uma IA ou para quem desenvolve testar trechos de Lua no cliente em execução.

Ligar: `node workspace/ww.mjs dev on` (cria `state/dev/ENABLE`).
Desligar: `node workspace/ww.mjs dev off`.

Sem o arquivo `ENABLE`, nada aqui é lido ou executado pelo jogo.
