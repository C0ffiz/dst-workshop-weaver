# Workshop Weaver

Gerenciador de mods para *Don't Starve Together*, dentro do próprio jogo, com uma ponte opcional para assistentes de IA criarem, consertarem e otimizarem mods.

É um mod só de cliente: funciona em qualquer servidor e ninguém mais precisa instalar.

## Instalar

Pela [Oficina da Steam](https://steamcommunity.com/sharedfiles/filedetails/?id=3866393074) vem só a parte do jogo, sem a busca do Workshop, as versões suas e as IAs. Para ter tudo, instale por aqui; com as duas cópias ligadas, só esta trabalha.

1. Baixe o repositório (Code > Download ZIP) e extraia.
2. Mova a pasta que tem `modinfo.lua` dentro para `Steam\steamapps\common\Don't Starve Together\mods\`.
3. No jogo: **Mods > Mods de Cliente > Workshop Weaver**, ligue e clique em Aplicar.

Abra pelo botão no menu principal, pelo menu de pausa ou com a tecla `\`.

Para remover: rode `install-uninstall.bat` e escolha Remover, se tiver usado a instalação das IAs; depois apague a pasta.

## O que faz

| Página | |
| --- | --- |
| **Mods** | Liga, desliga e configura mods, avisando do que um precisa do outro. Abre a pasta de cada um. Etiquetas, grupos (que ligam inteiros), favoritos, ordem e anotações. Perfis trocam o conjunto inteiro de uma vez, mostrando antes o que muda. |
| **Workshop** | Busca, instala e atualiza mods do Steam sem sair do jogo. A busca usa o companheiro; sem ele, abre no navegador. |
| **Versões suas** | Edita um mod do Workshop numa cópia sua e une as atualizações do autor depois, sem perder o que você mudou. Mostra as mudanças linha a linha e volta a qualquer ponto guardado. |
| **Desempenho** | Mede quanto de cada quadro vai para o motor, para o jogo e para cada mod, e diz o que está fora do normal. |
| **Assistentes** | Pedidos para as IAs, o que está em andamento e as respostas delas. |
| **Diagnóstico** | Que mod derrubou o jogo, com um botão para desligar só ele. Mods que brigam e mods repetidos. |
| **Ajustes** | Tecla, avisos, atualização automática, idioma, permissões e, se quiser, esconder o botão "Mods" do menu do jogo (desligado de fábrica). |

O Weaver também renova a sessão da conta Klei quando ela expira no meio da partida. Sem isso, entrar nas cavernas termina em tela preta; se ela acontecer mesmo assim, uma janela oferece voltar ao menu.

Mods de cliente e de servidor aparecem separados. Os de servidor são ligados por mundo, nos mundos que você hospeda. Mudanças valem ao recarregar o menu ou o mundo: o jogo não troca mods com o mundo aberto. Num servidor, **Reconectar e aplicar** sai e volta ao mesmo lugar em uns 20 segundos, sem passar pelo menu. Funciona também nas cavernas. Se ele tem senha, a janela do próprio jogo a pede de novo; o Weaver não a guarda.

## Companheiro e IAs (opcional)

O jogo não deixa um mod acessar a Steam nem abrir pastas. A busca no Workshop, o botão que abre a pasta do mod, as versões, a importação, a análise de mods e as IAs usam um programa pequeno que roda fora do jogo. Ele precisa do [Node.js](https://nodejs.org) 18 ou mais novo (testado no 22) e, para as versões, do [git](https://git-scm.com).

Dê dois cliques em `install-uninstall.bat`:

- **Abrir o companheiro agora** deixa uma janela cuidando dos pedidos do jogo, e pergunta se ele deve abrir junto com o Windows.
- **Instalar** registra o Weaver nas ferramentas de IA que você tem (Claude Code, Codex, Cursor, Gemini CLI e outras).
- **Remover** desfaz só o que a instalação fez.

Depois é só pedir, no jogo ou na ferramenta: "o jogo caiu, conserte", "crie um mod que mostra a fase da lua", "o que está pesando?". Cada IA lê o que as outras já descobriram e não repete trabalho. Lista completa em [docs/AI-SETUP.md](docs/AI-SETUP.md).

Suas informações ficam só no seu computador, em dois lugares: `state/`, na pasta do mod, e `Documentos/Klei/DoNotStarveTogether/<sua conta>/client_save/unsafedata/` (arquivos `weaver.*`), onde o jogo guarda sua organização, perfis, ajustes e medições. Apagar a pasta do mod não apaga a segunda.

## Para quem desenvolve

- [Como funciona](docs/ARCHITECTURE.md)
- [Arquivos trocados entre jogo, companheiro e IAs](docs/BRIDGE-PROTOCOL.md)
- [Testes](docs/TESTING.md), que rodam o mod contra os scripts reais do jogo sem abri-lo
- [Situação e próximos passos](docs/ROADMAP.md)
