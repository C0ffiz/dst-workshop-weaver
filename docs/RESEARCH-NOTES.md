# Notas de pesquisa — o que foi verificado, onde e quando

Este arquivo registra **fatos conferidos em código ou em teste**, para que IAs e
pessoas não precisem repetir a investigação. Cada item diz o que foi verificado e onde.
Data da verificação: **2026-12-22**. Versão do jogo na máquina de teste:
**768736 (WIN32_STEAM, build 745)**. Convenções de ferramentas de IA mudam rápido:
confira a data antes de confiar num caminho.

> Os scripts do jogo (`data/databundles/scripts.zip`) são da Klei. Eles foram
> extraídos para uma pasta temporária apenas para leitura e **não fazem parte
> deste repositório**. Aqui ficam apenas conclusões escritas por nós.

## 1. Como o jogo carrega mods (verificado em `scripts/mods.lua`, `modindex.lua`, `main.lua`)

- `ModManager:LoadMods()` é chamado em `main.lua` (`ModSafeStartup`) **no menu e ao entrar num mundo**.
- Ambiente de um mod (`CreateEnvironment`): `GLOBAL` (tabela global real), `modname`,
  `MODROOT = MODS_ROOT..modname.."/"` (relativo, ex.: `../mods/dst-workshop-weaver/`),
  `modimport(arquivo)` e `env.modinfo`. O `package.path` recebe `mods/<nome>/scripts/?.lua`.
- Arquivos de entrada citados nos scripts Lua do jogo: `modmain.lua`, `modworldgenmain.lua`,
  `modservercreationmain.lua`. `modclientmain.lua` e `modfrontendmain.lua` **não aparecem
  nos scripts** (são tratados pelo motor). Entre 131 mods instalados na máquina de teste,
  1 usa `modclientmain.lua` (com `all_clients_require_mod = true`) e 0 usam `modfrontendmain.lua`.
  O nome `modfrontendmain.lua` foi confirmado em logs públicos (ver fontes).
- Um mod `client_only_mod = true` tem o `modmain.lua` executado no menu na inicialização
  (confirmado no `client_log.txt` da máquina: "Loading mod: ..." para mods só-cliente).
  Por isso o Workshop Weaver não depende de arquivos carregados pelo motor.
- Esse ambiente **não tem** `pcall`, `rawget`, `os`, `io`, `tonumber` nem `setmetatable`: só por `GLOBAL`.
  Já um arquivo carregado com `require` roda em `_G` com `strict.lua`, onde `GLOBAL` não existe e lê-lo é erro
  fatal. A versão 0.1 confundia os dois e derrubava o jogo ao ser ligada (`ww_env.lua:12: variable 'GLOBAL' is
  not declared`).
- Mod que erra ao carregar vai para `ModManager.failedmods` (lista `{name, error}`),
  recebe `KnownModIndex:DisableBecauseBad(name)` e `modinfo.failed = true`.
- No menu, mods de servidor são desabilitados antes do carregamento (`DisableAllServerMods`);
  os de mundo entram pelo `modoverrides.lua`.

## 2. Habilitar e desabilitar (verificado em `modindex.lua`, `shardsaveindex.lua`, `shardindex.lua`)

- Estado global: `KnownModIndex.savedata.known_mods[modname]` (`enabled`, `disabled_bad`,
  `temp_enabled`, `temp_disabled`, `favorite`). Funções: `Enable`, `Disable`, `Save(callback)`,
  `IsModEnabled`, `IsModKnownBad`, `IsModNewlyBad`, `GetModInfo`, `GetModFancyName`.
- Para mexer na pasta de mods com segurança: `TheSim:TryLockModDir()` → `KnownModIndex:UpdateModInfo()`
  → `TheSim:UnlockModDir()` (padrão da tela de mods do jogo).
- Mods de servidor **por mundo** (no menu): `ShardSaveGameIndex:GetValidSlots()`,
  `GetSlotEnabledServerMods(slot)` (tabela viva `{ [mod] = { enabled, configuration_options } }`),
  `GetShardIndex(slot, "Master")`, `ShardIndex:SetEnabledServerMods`, `MarkDirty()`,
  `ShardSaveGameIndex:Save()`. O servidor grava o `modoverrides.lua` a partir disso.
- Formato do `modoverrides.lua`: `return { ["workshop-123"] = { enabled = true, configuration_options = {...} }, client_mods_disabled = false }`.
  Nome pode ser o id puro: o jogo tenta o prefixo `workshop-` (`ResolveModname`).
- Mods `workshop-<id>` funcionam tanto na pasta de conteúdo do Steam
  (`steamapps/workshop/content/322330/<id>`) quanto copiados para `mods/workshop-<id>/`
  (a máquina de teste tem 7 assim).

## 3. Funções do motor usadas pelos scripts do jogo (nomes conferidos por busca nos scripts)

| Área | Funções |
| --- | --- |
| Workshop | `TheSim:StartWorkshopQuery()`, `TheSim:GetWorkshopVersion(modname)`, `TheSim:UpdateWorkshopMod(modname)`, `TheSim:SubscribeToMod(modname)`, `TheSim:GetClientModsDownloading()`, `TheSim:GetServerModsDownloading()`, `TheSim:CleanAllMods()`, `TheSim:IsLoggedOn()`, `TheSim:QueryWorkshopModName(id, cb)`, `TheSim:QueryTopMods(cb)`, `TheSim:QueueDownloadTempMod`, `TheSim:StartDownloadTempMods(cb)`, `CanDownloadWorkshopMods()` |
| Lista de mods | `TheSim:GetModDirectoryNames()`, `kleiloadlua`, `kleifileexists`, `ModManager:GetEnabledServerModNames()`, `ModManager:GetServerModsNames()`, `TheNet:GetServerModNames()`, `TheNet:GetServerModsDescription()`, `IsWorkshopMod`, `GetWorkshopIdNumber` |
| Arquivos | `io.open` (19 usos nos scripts; caminhos relativos à pasta `data/`), `loadfile`, `os.time/date/clock/difftime/execute`, `TheSim:GetPersistentString`, `TheSim:SetPersistentString`, `TheSim:GetPersistentStringInClusterSlot`, `SavePersistentString` |
| Tempo | `GetTimeReal()` (ms), `GetTimeRealSeconds()`, `GetTime()`, `GetTick()`, `GetStaticTickData()`, relógio global `walltime()` (segundos) |
| Medição | `TheSim:ProfilerPush/Pop`, `TheSim:ToggleFrameProfiler`, `TheSim:DumpMemoryStats`, `TheSim:SetMemoryTracking`, `TheSim:GetNumberOfEntities`, módulo `profiler` (`newProfiler("time", n)`, `debug.sethook`) |
| Rede | `TheSim:QueryServer(url, cb(body, success, status), "POST", payload)`, `TheNet:SendRemoteExecute(fnstr, x, z)` (o que `c_remote` usa), `TheNet:GetIsServerAdmin()`, `TheNet:GetServerIsClientHosted()`, `TheNet:GetIsServer()` |
| Abrir links | `VisitURL(url)` |
| Console | `ExecuteConsoleCommand(fnstr)` roda `loadstring(fnstr)` no ambiente global |

- **Há sandbox de arquivos, e ele é silencioso.** Um mod lê de qualquer lugar, mas só grava em `unsafedata/`.
  Esta nota dizia o contrário, deduzido dos scripts do jogo, que têm permissões que os mods não têm. Medido no
  motor em 2026-12-23: a tabela está em `ai/MOD-DEVELOPMENT.md` e o teste em `tests/motor`.
- **Sem DLLs necessárias**: a comunicação com o processo externo pode ser por arquivos
  (`io`) ou por HTTP local (`TheSim:QueryServer`). O projeto `dst-mcp` usa
  `QueryServer` com POST para `http://127.0.0.1:8766/exchange` no cliente real no Windows.
- `TheSim:QueryServer` **recusa domínios fora de uma lista fixa** (medido no jogo em 2026-12-26, versão 768999): só os da
  Klei, `127.0.0.1` e `localhost`. No resto, escreve no log `tried to access a URL not permitted by the game` e **nunca
  chama a função de resposta**: quem espera por ela espera para sempre. `VisitURL` abre só `http://` e `https://`.

## 4. Interface (verificado em `widgets/redux/templates.lua` e telas do jogo)

- Telas: `Class(Screen, ...)`, `TEMPLATES.ScreenRoot`, `TEMPLATES.PlainBackground()`,
  `TEMPLATES.ScreenTitle(título, subtítulo)`, `TEMPLATES.RectangleWindow(w, h, título, botões, espaçamento, texto)`
  (limita a 1190×620 e aplica escala 0,7; `window:InsertWidget(w)`), `TEMPLATES.BackButton`,
  `TEMPLATES.StandardButton(onclick, texto, {w, h})`, `TEMPLATES.MenuButton`,
  `TEMPLATES.IconButton(atlas, tex, rótulo, lado, sempreMostrar, onclick)`,
  `TEMPLATES.ListItemBackground(w, h, onclick)`, `TEMPLATES.StandardSingleLineTextEntry`,
  `TEMPLATES.ScrollingGrid`, `Menu:AddCustomItem(widget, offset)`, `TheFrontEnd:PushScreen/PopScreen`.
- O despacho de controles vai para a tela do topo da pilha (`FrontEnd:OnControl`), e clique
  primário do mouse chega como `CONTROL_ACCEPT`.
- Atualização por frame: tela do topo recebe `OnUpdate(dt)`; widget com `StartUpdating()` recebe `OnUpdate(dt)` (dt em segundos).
- Botões de menu: `Menu:AddCustomItem` permite inserir um botão num menu já montado.
- Ícones existentes em `images/button_icons.xml`: `mods.tex`, `update.tex`, `updateall.tex`,
  `configure_mod.tex`, `info.tex`, `folder.tex`, `goto_url.tex`, entre outros.
- Cores: `UICOLOURS.GOLD_SELECTED`, `GOLD_CLICKABLE`, `GOLD_FOCUS`, `GOLD_UNIMPORTANT`,
  `WHITE`, `GREY`, `RED`, `BLUE`, `BROWN_DARK`, `IVORY`, `SLATE` (não há verde).
- Fontes: `HEADERFONT`, `BODYTEXTFONT`, `CHATFONT`, `NEWFONT`, `NEWFONT_OUTLINE`.
- O jogo traz um profiler Lua por amostragem (`scripts/profiler.lua`); cada função guarda
  `func_info.source`, o que permite atribuir tempo a arquivos e, portanto, a mods.

## 5. Steam Workshop (testado em 2026-12-22 com requisições reais)

- `https://api.steampowered.com/ISteamRemoteFile/GetPublishedFileDetails/v1/` → **404 "Interface not found"**.
- `IPublishedFileService/GetDetails` → exige chave (`401` sem `key=`).
- Busca sem chave: `https://steamcommunity.com/workshop/browse/?appid=322330&searchtext=<q>&browsesort=textsearch&p=<n>&l=english`
  traz `<script type="application/json" id="valve-ssr-data">` com `results[]`:
  `publishedfileid`, `title`, `short_description`, `creator`, `preview_url`, `file_size`,
  `time_created`, `time_updated`, `subscriptions`, `favorited`, `views`, `tags[]`
  (inclui `client_only_mod`, `server_only_mod`, `version:x.y`). 30 resultados por página.
  As classes CSS da página são ofuscadas: não depende delas.
- Página de detalhes sem chave: `sharedfiles/filedetails/?id=<id>&l=english` expõe
  `og:title`, `workshopItemTitle`, tamanho e datas de publicação/atualização.
- `steamcmd` não está instalado na máquina de teste; `workshop_download_item` **não foi testado**.

## 5a. Sessão da conta Klei e troca de mundo (verificado em 2026-12-27, versão 768999)

De 26 registros (`client_log`) da máquina de teste e dos scripts do jogo:

- `[200] Account Communication Success (3)` é a entrada pela Steam; `(6)` é a conferência da sessão, de 30 em 30
  minutos e ao voltar ao menu; `(13)` é a entrada num servidor.
- `Account Failed (6): "E_INVALID_TOKEN"` = a sessão caiu. No menu, o jogo entra de novo no segundo seguinte. Dentro
  do mundo, não: segue sem sessão, e aparece `Trying to send Multi key values when there is no authentication token!`.
- Sem sessão, trocar de mundo dá `HTTP_403 E_AUTH_FAILURE`, `OnDestinationInfoResponse migration info: |0` e tela
  preta sem fim: `OnPlayerDeactivated` (`gamelogic.lua`) já tirou as telas e apagou a imagem. Foi assim nas 3 trocas
  sem sessão; nas 28 com sessão, o endereço veio certo. Reabrindo o jogo e entrando no servidor, ele leva o
  personagem direto para as cavernas.
- Na versão 768736, 46 conferências da sessão e nenhuma falha. Na 768999, 23 certas e 9 falhas, em 5 de 15 aberturas do jogo. **A causa de a sessão cair não
  foi achada**: a versão nova e o Weaver chegaram à máquina na mesma época, então os registros não separam os dois.
  Nenhum mod instalado que se possa ler chama o `AccountManager`.
- `TheFrontEnd:GetAccountManager()` tem `HasAuthToken`, `IsWaitingForResponse` e `Login("Client Login")`, que é o que
  `screens/redux/mainscreen.lua` chama. **Chamar `Login` com o mundo aberto ainda não foi visto no jogo de verdade**;
  por isso `ww_session` conta as tentativas a que o jogo não sobreviveu e, na segunda, passa só a avisar.

## 6. Onde cada ferramenta de IA lê seus arquivos

A tabela que estava aqui vinha de listas da comunidade e tinha caminhos errados (Junie, Kilo, Windsurf).
Foi refeita a partir da documentação oficial de cada ferramenta: `docs/AI-SETUP.md`.

## 7. Projetos relacionados

Indicados pelo mantenedor em `Links.txt`. Lidos em 2026-12-22; nenhum código deles foi copiado,
porque três não têm licença que permita.

## 8. Ambiente da máquina de teste

Windows 10, Node 22, Python 3.15, Git 2.56, PowerShell 5.1. Sem `gh`, `steamcmd` nem Lua
instalado. Servidor dedicado disponível em `bin64/dontstarve_dedicated_server_nullrenderer_x64.exe`.
Pasta da Klei: `Documents/Klei/DoNotStarveTogether` (logs em `client_log.txt` e
`<id>/Cluster_N/Master/server_log.txt`).

## 9. Fontes

- Agent Skills (especificação): <https://agentskills.io/specification>
- ruler (tabela de agentes e caminhos): <https://github.com/intellectronica/ruler>
- augent (tabela de plataformas): <https://github.com/asyrjasalo/augent/blob/main/docs/platforms.md>
- Log com `modfrontendmain.lua` (bug tracker da Klei): <https://kleiforums.com/klei-bug-tracker/dont-starve-together/bug-please-help-me-found-and-told-me-what-i-can-do-with-it-an-error-occurred-while-starting-the-game-check-your-log-for-details-r24159>
- PorkLand (mod com `modfrontendmain.lua`): <https://github.com/DST-Hamlet/PorkLand>
- Wiki de modding (índice de guias): <https://dont-starve-modding.fandom.com/wiki/Guides>
- Wiki de API (Modmain): <https://dst-api-docs.fandom.com/wiki/Modmain.lua>
