# Escrever mods para o DST

Conferido nos scripts do jogo e em testes. A fonte da verdade é `data/databundles/scripts.zip` da instalação: abra ali o arquivo do componente, prefab ou tela que for usar. Não confie na memória para nome de evento, textura ou função.

## Arquivos

```
<mod>/
  modinfo.lua                nome, versão, tipo, opções
  modmain.lua                entrada; roda no menu e ao entrar num mundo
  modworldgenmain.lua        geração de mundo (opcional)
  modservercreationmain.lua  tela de criar mundo (opcional)
  scripts/                   módulos (require), prefabs, componentes, widgets
  images/ anim/ sound/       .tex + .xml, .zip, .fev + .fsb
```

`ww_mod_create` gera um mod que já abre, com o essencial no lugar.

`modinfo.lua` precisa de `name`, `description`, `author`, `version`, `api_version = 10`, `dst_compatible = true` e o tipo:

| Tipo | Campos | Onde funciona |
| --- | --- | --- |
| cliente | `client_only_mod = true`, `all_clients_require_mod = false` | em qualquer servidor, só no PC de quem usa |
| servidor | `client_only_mod = false`, `all_clients_require_mod = true` | só onde quem hospeda ligou; todos baixam |

`priority` maior carrega antes. `mod_dependencies` lista outros mods (`{ workshop = "workshop-123" }`); o jogo só resolve isso sozinho para mods de servidor.

## Os dois ambientes (o erro mais comum)

| | `modmain.lua` e `modimport` | arquivo carregado com `require` |
| --- | --- | --- |
| Globais do jogo | `GLOBAL.TheWorld` | `TheWorld` |
| `GLOBAL` | existe | **não existe, e ler derruba o jogo** |
| `pcall`, `os`, `io`, `tonumber`, `setmetatable`, `rawget` | `GLOBAL.pcall`… | direto |
| `AddPrefabPostInit`, `GetModConfigData`… | direto | não existem; receba por parâmetro |

Fora do `modmain`, o jogo usa `strict.lua`: ler uma global que não foi declarada é erro fatal. Para testar se existe, `rawget(_G, "TheWorld")`. Foi esse o defeito que derrubava o jogo ao ligar a primeira versão do Weaver.

```lua
-- modmain.lua
AddClassPostConstruct("widgets/controls", function(self)
    local Panel = require("widgets/meu_painel")   -- <mod>/scripts/widgets/meu_painel.lua
    self.meu_painel = self:AddChild(Panel(self.owner))
end)
```

Dois mods com `scripts/widgets/painel.lua` brigam pelo mesmo nome de `require`: use um prefixo seu.

## Mudar o jogo sem atropelar os outros mods

Da melhor para a pior opção:

1. Escutar um evento: `inst:ListenForEvent("onhitother", fn)`.
2. Post init: `AddPrefabPostInit("torch", fn)`, `AddComponentPostInit("combat", fn)`, `AddClassPostConstruct("widgets/controls", fn)`, `AddPlayerPostInit(fn)`, `AddStategraphPostInit`, `AddBrainPostInit`.
3. Embrulhar uma função, chamando a original e devolvendo **tudo** o que ela devolve:
   ```lua
   local old = self.OnUpdate
   function self:OnUpdate(...)
       antes(self)
       return old(self, ...)
   end
   ```
4. Copiar um arquivo do jogo para `scripts/` do mod: troca o arquivo inteiro, quebra a cada atualização e apaga o que outro mod fez. Evite.

`ww_mod_structure` mostra quais destes um mod usa. `state/shared/mods-index.json` mostra quem mais mexe no mesmo lugar.

## Cliente e servidor

- Num prefab, tudo antes de `if not TheWorld.ismastersim then return inst end` roda nos dois lados. Componentes de servidor não existem no cliente: use `inst.replica.<componente>` e confira se é `nil`.
- `ThePlayer` é `nil` no menu e nos primeiros quadros do mundo.
- Um mod de cliente só enxerga o que o servidor manda: não vê o conteúdo de um baú fechado.
- Ação no mundo passa por RPC: `AddModRPCHandler` e `SendModRPCToServer`. O servidor precisa conferir distância e dono, porque o cliente pode mentir.

## Interface

- Telas: `Screen` com `TEMPLATES` de `widgets/redux/templates` (`RectangleWindow`, `StandardButton`, `ScrollingGrid`).
- HUD: `AddClassPostConstruct("widgets/controls", …)`. Âncoras `ANCHOR_*` e `SCALEMODE_PROPORTIONAL`, para acompanhar a resolução.
- Tecla: `TheInput:AddKeyUpHandler(KEY_F8, fn)`. Antes de agir, ignore se `ThePlayer.HUD:HasInputFocus()` (chat ou console aberto).
- Imagem: `ww_make_tex` converte PNG para `.tex` + `.xml`. Lados em potência de 2. Um `.tex` com a plataforma errada no cabeçalho **fecha o jogo sem erro de Lua** (`Assert failure 'Platform() == PLATFORM_OPENGL'`), e o ícone de um mod desligado já basta: a tela de Mods carrega todos. O certo é 0.
- Emoji aparece como quadrado vermelho: as fontes do jogo não têm.

## Lua no Windows

- Lua 5.1: sem `goto`, sem `//`, sem operadores de bits, sem inteiros de 64 bits.
- `string.lower`, `string.upper`, `%w`, `%a`, `%d`, `%s` e `%c` seguem o idioma do Windows e quebram acentos e chinês em UTF-8. Use classes explícitas: `[A-Za-z0-9]`, `[0-9]`.
- `modinfo.lua` roda quase sem nada: não há `ipairs`, `pairs` nem `string`. Use `for i = 1, #t` e concatenação.
- `local lista = Lista(function() lista:Set() end)` fecha o jogo ao clicar: dentro da função, `lista` ainda não é a variável local. Separe: `local lista` numa linha, `lista = Lista(...)` na outra. O `ww_mod_check` acusa.
- `json.encode` transforma tabela vazia em `[]`.
- Texto vindo de fora (nome de jogador, nome de mod) pode ter `%`: escape antes de usar em `gsub` ou `string.format`.

## Guardar dados

O motor não deixa um mod gravar onde quiser. Medido no jogo (versão 768999):

| | |
| --- | --- |
| Ler | qualquer arquivo: `io.open("../mods/<mod>/arquivo.json", "rb")` |
| Gravar | só `io.open("unsafedata/nome.json", "w")`. O modo é `"w"` exato, sem subpasta, terminando em `.json`, `.txt` ou `.xml` |
| Fora disso | volta `nil` com "No such file or directory", ou erro `invalid filepath`. **Nada aparece no log** |
| `"a"` | abre se o arquivo existe, mas não escreve. Leia tudo e grave de novo |
| `os.rename`, `os.remove`, `os.execute`, `os.getenv`, `io.popen` | não existem |
| `arquivo:seek()` | **fecha o jogo** |

`unsafedata/` fica em `Documentos/Klei/DoNotStarveTogether/<conta>/client_save/`. Para poucos dados, `TheSim:SetPersistentString("nome", texto, false, cb)` e `GetPersistentString` fazem o mesmo em `client_save/`. Confira sempre o retorno e avise quando não gravar.

## Internet e outros programas

- `TheSim:QueryServer` só aceita endereços da Klei e deste computador (`127.0.0.1`, `localhost`). Em qualquer outro, a função de resposta **nunca é chamada**: ponha sempre um prazo.
- `VisitURL` abre só `http://` e `https://`, no navegador. Não há como abrir uma pasta ou um programa.
- Precisa de algo de fora? Peça ao companheiro do Weaver (`docs/BRIDGE-PROTOCOL.md`), como faz `scripts/ww_workshop.lua`.

## Testar

0. Regras e telas: `python tests/game/run.py --mod <mod>` roda `<mod>/tests/spec_*.lua` contra os scripts reais do jogo e, com `--render`, desenha as telas.
1. `ww_mod_check <mod>`: acha `GLOBAL` no lugar errado, nome que não existe no `modmain` e `modinfo` incompleto. Não compila o Lua.
2. No jogo, com o jogador: ligar o mod em Weaver > Mods e entrar num mundo. `ww_game_errors` lê o log e aponta o mod.
3. Com "Deixar a IA rodar código no jogo" ligado em Ajustes, `ww_game_exec` responde na hora: `return ThePlayer.prefab`.

Mod de servidor, ou parte sem tela: o servidor dedicado que vem com o jogo roda o motor de verdade em 10 segundos. `tests/motor/run.mjs` mostra como.

Não há como garantir que um mod funciona só lendo o código. Se não testou no jogo, diga.
