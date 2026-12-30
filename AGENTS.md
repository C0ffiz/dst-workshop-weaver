# Workshop Weaver

Mod de *Don't Starve Together* que gerencia outros mods, e a ponte entre o jogo e você. Aqui você cria, conserta e otimiza mods do jogador, ou trabalha no próprio Weaver. Fale com o jogador no idioma dele, sem jargão.

## Comece

1. `ww_status` (servidor MCP `dst_mod_bridge`): o que o jogador pediu, o que falhou e o que outras IAs já fizeram.
   Sem MCP, o mesmo pelo terminal: `node workspace/ww.mjs call ww_status` e `node workspace/ww.mjs tools`.
2. Antes de abrir o código de um mod: `ww_memory_list` e `ww_mod_structure`. Custam pouco e evitam refazer trabalho.
3. Há um roteiro pronto para as tarefas comuns em `ai/prompts/`: consertar queda, unir atualização, melhorar desempenho, criar mod, conhecer mod.

## Regras que protegem o jogador

- **Nunca edite um mod do Workshop** (`mods/workshop-*` ou a pasta do Steam): a próxima atualização apaga tudo. Crie uma versão com `ww_branch_create` e edite `mods/wwb-*`. Mod local, sem `workshop-` no nome, pode ser editado direto.
- **Não abra os mods de `ai/excluded-mods.json`**: os autores proíbem que IAs leiam o código.
- **Não edite `state/` à mão.** Várias IAs e o jogo gravam lá ao mesmo tempo; as ferramentas `ww_*` cuidam disso. A exceção é `state/repos/*/merge/`, onde você resolve disputas.
- **Não ligue nem desligue mods, não inscreva no Workshop e não use console em servidor alheio** sem o jogador pedir.
- **Rode `ww_mod_check` antes de dizer que terminou.** Ele acha os erros que mais derrubam o jogo.

## Trabalhar junto com outras IAs

- Use sempre o mesmo id em `agent` (`claude-code`, `codex`, `gemini-cli`…). Subagente: `claude-code/revisor`.
- Assuma a tarefa (`ww_board_update`, `in_progress`) antes de começar; conclua (`done`) só depois de testar.
- Guarde o que custou a descobrir (`ww_memory_append`) e o que o mod faz (`ww_features_append`). Corrija a sua entrada com `supersedes` e a de outra IA com `addendum_for`. Nada é apagado. Detalhes em `ai/RULES.md`.

## Leia quando precisar

| Vai… | Leia |
| --- | --- |
| escrever Lua para o jogo | `ai/MOD-DEVELOPMENT.md` |
| criar um mod do jogador ou ligar um mod ao outro | `docs/ECOSYSTEM.md` |
| investigar lentidão | `ai/PERFORMANCE-PLAYBOOK.md` |
| mudar o próprio Weaver | `docs/ARCHITECTURE.md`, `docs/BRIDGE-PROTOCOL.md`, `docs/TESTING.md` |
| ligar outra ferramenta de IA | `docs/AI-SETUP.md` |
| saber o que falta no projeto | `docs/ROADMAP.md` |
