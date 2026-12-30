-- Workshop Weaver — mod gerenciador de mods com ponte para IAs.
-- Só-cliente: roda no menu e no seu jogo; não exige nada de quem hospeda nem
-- dos outros jogadores. Documentação: docs/ARCHITECTURE.md ·
-- Protocolo de arquivos: docs/BRIDGE-PROTOCOL.md

-- Este arquivo roda isolado (sem require), então os textos dele moram aqui. O resto do
-- mod usa scripts/ww_lang. "locale" é o idioma do jogo; sem tradução, vale o inglês.
local TEXT = {
    en = {
        description = "Manage your mods without leaving the game.\n\n- Turn mods on and off, configure and organize them with tags, groups, favorites and profiles.\n- Change mods in the middle of a game: Reconnect and apply brings you back to the same place, without the menu.\n- Search and install Steam Workshop mods and keep everything up to date.\n- Measure performance: how much of each frame goes to the engine, the game and each mod.\n- When a mod crashes the game, see which one and turn off only that one.",
        github = "\n- Make your own version of a mod without losing the author's updates.\n- Connect AI assistants to create and fix mods (optional).",
        open = "\n\nOpen it from the main menu, the pause menu or the key chosen below.",
        key = "Weaver key", key_hover = "Opens and closes the Weaver in the menu and inside a world. You can pick any other key in Settings.", none = "None",
        menu = "Button in the main menu", menu_hover = "Shows Workshop Weaver in the game's menu.", yes = "Yes", no = "No",
    },
    pt = {
        description = "Gerencie seus mods sem sair do jogo.\n\n- Ligue, desligue, configure e organize mods com etiquetas, grupos, favoritos e perfis.\n- Troque mods no meio da partida: Reconectar e aplicar traz você de volta ao mesmo lugar, sem passar pelo menu.\n- Busque e instale mods do Steam Workshop e mantenha tudo atualizado.\n- Meça o desempenho: quanto de cada quadro vai para o motor, para o jogo e para cada mod.\n- Quando um mod derruba o jogo, veja qual foi e desligue só ele.",
        github = "\n- Crie versões suas de um mod sem perder as atualizações do original.\n- Conecte assistentes de IA para criar e consertar mods (opcional).",
        open = "\n\nAbra pelo menu principal, pelo menu de pausa ou pela tecla escolhida abaixo.",
        key = "Tecla do Weaver", key_hover = "Abre e fecha o Weaver no menu e dentro do mundo. Dá para trocar por qualquer tecla em Ajustes.", none = "Nenhuma",
        menu = "Botão no menu principal", menu_hover = "Mostra Workshop Weaver no menu do jogo.", yes = "Sim", no = "Não",
    },
    es = {
        description = "Gestiona tus mods sin salir del juego.\n\n- Activa, desactiva, configura y organiza mods con etiquetas, grupos, favoritos y perfiles.\n- Cambia mods en mitad de la partida: Reconectar y aplicar te devuelve al mismo sitio, sin pasar por el menú.\n- Busca e instala mods de Steam Workshop y mantén todo al día.\n- Mide el rendimiento: cuánto de cada fotograma va al motor, al juego y a cada mod.\n- Cuando un mod tira el juego, mira cuál fue y desactiva solo ese.",
        github = "\n- Crea versiones tuyas de un mod sin perder las actualizaciones del original.\n- Conecta asistentes de IA para crear y arreglar mods (opcional).",
        open = "\n\nÁbrelo desde el menú principal, el menú de pausa o la tecla elegida abajo.",
        key = "Tecla del Weaver", key_hover = "Abre y cierra el Weaver en el menú y dentro del mundo. Puedes elegir cualquier otra tecla en Ajustes.", none = "Ninguna",
        menu = "Botón en el menú principal", menu_hover = "Muestra Workshop Weaver en el menú del juego.", yes = "Sí", no = "No",
    },
    fr = {
        description = "Gérez vos mods sans quitter le jeu.\n\n- Activez, désactivez, configurez et organisez vos mods avec étiquettes, groupes, favoris et profils.\n- Changez de mods en pleine partie : Reconnecter et appliquer vous ramène au même endroit, sans passer par le menu.\n- Cherchez et installez des mods du Steam Workshop et gardez tout à jour.\n- Mesurez les performances : quelle part de chaque image va au moteur, au jeu et à chaque mod.\n- Quand un mod fait planter le jeu, voyez lequel et désactivez seulement celui-là.",
        github = "\n- Créez vos versions d'un mod sans perdre les mises à jour de l'original.\n- Connectez des assistants IA pour créer et réparer des mods (facultatif).",
        open = "\n\nOuvrez-le par le menu principal, le menu pause ou la touche choisie ci-dessous.",
        key = "Touche du Weaver", key_hover = "Ouvre et ferme le Weaver dans le menu et dans un monde. Vous pouvez choisir une autre touche dans Réglages.", none = "Aucune",
        menu = "Bouton dans le menu principal", menu_hover = "Affiche Workshop Weaver dans le menu du jeu.", yes = "Oui", no = "Non",
    },
    de = {
        description = "Verwalte deine Mods, ohne das Spiel zu verlassen.\n\n- Schalte Mods ein und aus, stelle sie ein und ordne sie mit Etiketten, Gruppen, Favoriten und Profilen.\n- Wechsle Mods mitten im Spiel: Neu verbinden bringt dich ohne das Menü an dieselbe Stelle zurück.\n- Suche und installiere Mods aus dem Steam Workshop und halte alles aktuell.\n- Miss die Leistung: wie viel von jedem Bild an Engine, Spiel und jede Mod geht.\n- Wenn eine Mod das Spiel abstürzen lässt, sieh nach, welche, und schalte nur sie aus.",
        github = "\n- Erstelle eigene Versionen einer Mod, ohne die Updates des Originals zu verlieren.\n- Verbinde KI-Assistenten, um Mods zu erstellen und zu reparieren (optional).",
        open = "\n\nÖffne ihn über das Hauptmenü, das Pausenmenü oder die unten gewählte Taste.",
        key = "Taste für den Weaver", key_hover = "Öffnet und schließt den Weaver im Menü und in der Welt. Unter Optionen kannst du jede andere Taste wählen.", none = "Keine",
        menu = "Knopf im Hauptmenü", menu_hover = "Zeigt Workshop Weaver im Menü des Spiels.", yes = "Ja", no = "Nein",
    },
    it = {
        description = "Gestisci le tue mod senza uscire dal gioco.\n\n- Attiva, disattiva, configura e organizza le mod con etichette, gruppi, preferite e profili.\n- Cambia mod a metà partita: Riconnetti e applica ti riporta nello stesso posto, senza passare dal menu.\n- Cerca e installa mod dallo Steam Workshop e tieni tutto aggiornato.\n- Misura le prestazioni: quanto di ogni fotogramma va al motore, al gioco e a ogni mod.\n- Quando una mod fa crashare il gioco, vedi quale e disattiva solo quella.",
        github = "\n- Crea tue versioni di una mod senza perdere gli aggiornamenti dell'originale.\n- Collega assistenti IA per creare e riparare mod (facoltativo).",
        open = "\n\nAprilo dal menu principale, dal menu di pausa o con il tasto scelto qui sotto.",
        key = "Tasto del Weaver", key_hover = "Apre e chiude il Weaver nel menu e nel mondo. In Opzioni puoi scegliere qualsiasi altro tasto.", none = "Nessuno",
        menu = "Pulsante nel menu principale", menu_hover = "Mostra Workshop Weaver nel menu del gioco.", yes = "Sì", no = "No",
    },
    pl = {
        description = "Zarządzaj modami bez wychodzenia z gry.\n\n- Włączaj, wyłączaj, ustawiaj i porządkuj mody za pomocą etykiet, grup, ulubionych i profili.\n- Zmieniaj mody w trakcie gry: Połącz i zastosuj wraca w to samo miejsce, bez menu.\n- Szukaj i instaluj mody z Warsztatu Steam i miej wszystko aktualne.\n- Mierz wydajność: ile każdej klatki zabiera silnik, gra i każdy mod.\n- Gdy mod wywali grę, sprawdź który i wyłącz tylko jego.",
        github = "\n- Twórz własne wersje moda bez utraty aktualizacji oryginału.\n- Podłącz asystentów AI do tworzenia i naprawiania modów (opcjonalnie).",
        open = "\n\nOtwórz z menu głównego, menu pauzy lub klawiszem wybranym poniżej.",
        key = "Klawisz Weavera", key_hover = "Otwiera i zamyka Weavera w menu i w świecie. W Ustawieniach można wybrać dowolny inny klawisz.", none = "Brak",
        menu = "Przycisk w menu głównym", menu_hover = "Pokazuje Workshop Weaver w menu gry.", yes = "Tak", no = "Nie",
    },
    ru = {
        description = "Управляйте модами, не выходя из игры.\n\n- Включайте, выключайте, настраивайте и упорядочивайте моды: метки, группы, избранное и профили.\n- Меняйте моды посреди игры: переподключение вернёт вас на то же место без меню.\n- Ищите и ставьте моды из Мастерской Steam и держите всё обновлённым.\n- Измеряйте производительность: сколько от каждого кадра занимают движок, игра и каждый мод.\n- Если мод уронил игру, узнайте какой и выключите только его.",
        github = "\n- Создавайте свои версии мода, не теряя обновлений оригинала.\n- Подключайте ИИ-помощников, чтобы создавать и чинить моды (по желанию).",
        open = "\n\nОткрывается из главного меню, меню паузы или клавишей, выбранной ниже.",
        key = "Клавиша Weaver", key_hover = "Открывает и закрывает Weaver в меню и в мире. В настройках можно выбрать любую другую клавишу.", none = "Нет",
        menu = "Кнопка в главном меню", menu_hover = "Показывает Workshop Weaver в меню игры.", yes = "Да", no = "Нет",
    },
    ko = {
        description = "게임을 나가지 않고 모드를 관리하세요.\n\n- 태그, 그룹, 즐겨찾기, 프로필로 모드를 켜고 끄고 설정하고 정리합니다.\n- 게임 도중에 모드를 바꾸세요. 다시 접속해서 적용하면 메뉴 없이 같은 자리로 돌아옵니다.\n- Steam 창작마당 모드를 검색해 설치하고 모두 최신으로 유지합니다.\n- 성능 측정: 각 프레임에서 엔진, 게임, 각 모드가 차지하는 비율을 봅니다.\n- 모드가 게임을 멈추면 어느 것인지 보고 그것만 끕니다.",
        github = "\n- 원본 업데이트를 잃지 않고 나만의 모드 버전을 만듭니다.\n- AI 도우미를 연결해 모드를 만들고 고칩니다 (선택).",
        open = "\n\n메인 메뉴, 일시정지 메뉴 또는 아래에서 고른 키로 여세요.",
        key = "Weaver 키", key_hover = "메뉴와 월드에서 Weaver를 열고 닫습니다. 환경설정에서 다른 키를 고를 수 있습니다.", none = "없음",
        menu = "메인 메뉴 버튼", menu_hover = "게임 메뉴에 Workshop Weaver를 표시합니다.", yes = "예", no = "아니요",
    },
    zh = {
        description = "无需离开游戏即可管理模组。\n\n- 开启、关闭、设置模组，并用标签、分组、收藏和方案整理。\n- 在游戏途中更换模组：重新连接并应用会让你不经主菜单回到同一位置。\n- 搜索并安装 Steam 创意工坊模组，保持全部最新。\n- 测量性能：每帧有多少用于引擎、游戏和每个模组。\n- 模组导致崩溃时，查明是哪一个并只关闭它。",
        github = "\n- 创建你自己的模组版本，而不丢失原版更新。\n- 连接 AI 助手来制作和修复模组（可选）。",
        open = "\n\n可从主菜单、暂停菜单或下方选择的按键打开。",
        key = "Weaver 按键", key_hover = "在菜单和世界中打开或关闭 Weaver。可在“选项”中改为任意按键。", none = "无",
        menu = "主菜单按钮", menu_hover = "在游戏菜单中显示 Workshop Weaver。", yes = "是", no = "否",
    },
    zht = {
        description = "無需離開遊戲即可管理模組。\n\n- 開啟、關閉、設定模組，並用標籤、分組、收藏和方案整理。\n- 在遊戲途中更換模組：重新連線並應用會讓你不經主選單回到同一位置。\n- 搜尋並安裝 Steam 工作坊模組，保持全部最新。\n- 測量效能：每幀有多少用於引擎、遊戲和每個模組。\n- 模組導致崩潰時，查明是哪一個並只關閉它。",
        github = "\n- 建立你自己的模組版本，而不遺失原版更新。\n- 連接 AI 助手來製作和修復模組（選用）。",
        open = "\n\n可從主選單、暫停選單或下方選擇的按鍵開啟。",
        key = "Weaver 按鍵", key_hover = "在選單和世界中開啟或關閉 Weaver。可在「選項」中改為任意按鍵。", none = "無",
        menu = "主選單按鈕", menu_hover = "在遊戲選單中顯示 Workshop Weaver。", yes = "是", no = "否",
    },
}
TEXT.mex, TEXT.zhr = TEXT.es, TEXT.zh
local L = locale ~= nil and TEXT[locale] or TEXT.en

name = "Workshop Weaver"
-- as versões editadas e as IAs usam o companheiro, que a Steam não entrega
local steam = folder_name ~= nil and folder_name:sub(1, 9) == "workshop-"
description = L.description .. (steam and "" or L.github) .. L.open
author = "C0FFiz"
version = "0.3.0"
api_version = 10
dst_compatible = true
dont_starve_compatible = false
reign_of_giants_compatible = false
shipwrecked_compatible = false
client_only_mod = true
all_clients_require_mod = false
server_only_mod = false
-- Carrega por último: assim os ganchos de medição envolvem o que os outros
-- mods instalaram, e a atribuição de custo por mod fica correta.
priority = -2000
server_filter_tags = {}

icon_atlas = "modicon.xml"
icon = "modicon.tex"

local function key(label, name)
    return { description = label, data = "KEY_" .. name }
end

-- O resto dos ajustes fica dentro do jogo, na página Ajustes do Weaver.
configuration_options =
{
    {
        name = "KEY_PANEL",
        label = L.key,
        hover = L.key_hover,
        options = {
            key("\\", "BACKSLASH"), key("F8", "F8"), key("F12", "F12"), key("Page Up", "PAGEUP"), key("Page Down", "PAGEDOWN"),
            key("Num 0", "KP_0"), key("Num 5", "KP_5"), { description = L.none, data = "none" },
        },
        default = "KEY_BACKSLASH",
    },
    {
        name = "MENU_BUTTON",
        label = L.menu,
        hover = L.menu_hover,
        options = { { description = L.yes, data = true }, { description = L.no, data = false } },
        default = true,
    },
}
