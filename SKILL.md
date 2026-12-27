---
name: roblox-game-template2
description: >-
  Standard high-performance Roblox Luau game template (v1.0.0+) for direct Roblox Studio MCP workflows (no Rojo/Wally).
  Includes Blink buffer networking, Quanta delta-compressed replication (improved Chrono fork), native RollbackHitbox, Cmdr admin console (automatic game creator + Studio test players),
  ProfileStore DataManager, Trove/Signal/Observers/Promise/Spring/ObjectPool/SpatialZone, leak-free UIController + MainGUI,
  deterministic Load bootstrappers, and automatic version checking / remote GitHub core updates.
---

# `roblox-game-template2` — Эталонный Luau-темплейт для Roblox Studio (MCP)

Этот скилл задаёт единый стандарт архитектуры, оптимизации и автоматической установки/обновления ядра темплейта напрямую в открытом Roblox Studio через MCP (`execute_luau`), **без Rojo и Wally**.

Папка скилла: `C:\Users\romanjero\.gemini\config\skills\roblox-game-template2\`

---

## 1. Обязательный протокол при КАЖДОМ обращении к Roblox-проекту

Перед тем как писать или менять код в открытом плейсе Roblox Studio, **ВСЕГДА** выполни 4 шага:

### Шаг 1.1 — Определи открытый Studio и проверь версию в плейсе
1. Вызови `list_roblox_studios` (MCP `Roblox_Studio`).
2. Выполни через `execute_luau` проверку ядра:
```luau
local RS = game:GetService("ReplicatedStorage")
local SSS = game:GetService("ServerScriptService")
local shared = RS:FindFirstChild("TemplateCore_Shared")
local server = SSS:FindFirstChild("TemplateCore_Server")
return {
	hasShared = shared ~= nil,
	hasServer = server ~= nil,
	sharedVersion = shared and shared:GetAttribute("Version") or nil,
	serverVersion = server and server:GetAttribute("Version") or nil,
}
```

### Шаг 1.2 — Проверь свежую версию в сети (GitHub) и локально
1. Выполни синхронизацию с GitHub (`https://github.com/Romanjero/roblox-game-template2`):
   ```powershell
   powershell -ExecutionPolicy Bypass -File "C:\Users\romanjero\.gemini\config\skills\roblox-game-template2\scripts\sync_remote.ps1"
   ```
   Если в сети версия новее — скрипт автоматически подтянет свежие `manifest.json`, `SKILL.md` и бандлы `scripts/*.luau`.
2. Прочитай актуальную `"version"` из `C:\Users\romanjero\.gemini\config\skills\roblox-game-template2\manifest.json` — это `TARGET_VERSION`.

### Шаг 1.3 — Принятие решения
- **Случай A: `hasShared == false` или `hasServer == false` (темплейт не найден в плейсе):**
  - **ОБЯЗАТЕЛЬНО** спроси пользователя:
    > «Темплейт `roblox-game-template2` (v`TARGET_VERSION`) не найден в проекте. Установить его сейчас?»
  - После подтверждения последовательно выполни через `execute_luau` 3 файла из `scripts/`:
    1. `scripts/install_core_libs.luau` (`ProfileStore` + `Promise` + `Quanta`)
    2. `scripts/update_core.luau` (всё ядро `TemplateCore_Shared`, `TemplateCore_Server`, `StarterPlayerScripts.Load`, `StarterPlayerScripts.HideTabsOnJoin`)
    3. `scripts/install_game_scaffold.luau` (игровые папки `Modules`, `Configs`, `Assets`, `Storage` и `StarterGui.MainGUI` — не перезаписывает существующие!)
  - **Проверка существующей логики (Rewrite / Migration Mode):**
    - Сразу после установки (или до неё) просканируй `ServerScriptService`, `StarterPlayerScripts`, `StarterCharacterScripts`, `ReplicatedStorage`, `StarterGui` на наличие **старых скриптов игры** (не относящихся к `TemplateCore_*`).
    - Если найдена существующая игровая логика — **ОБЯЗАТЕЛЬНО** кратко перечисли найденные скрипты и предложи пользователю:
      > «В проекте найдена существующая игровая логика (...). Хочешь переписать (мигрировать) её на архитектуру `roblox-game-template2` (`Init`/`Start`, `Blink`, `Trove`, `ProfileStore`, `UIController`), чтобы весь геймплей остался прежним, но без утечек памяти и на новом ядре?»
    - При согласии пользователя выполняй **Безопасный Rewrite**:
      1. Сначала скопируй/перемести оригинальные старые скрипты в `ServerStorage.Storage.Backups.LegacyScripts` (выключив их `Disabled = true`), чтобы ничего не потерять.
      2. Перенеси серверную логику в `ServerScriptService.Modules.<ServiceName>` (с `Priority`, `Init()`, `Start()`, `Trove`, `--!strict`).
      3. Перенеси клиентскую логику в `ReplicatedStorage.Modules.Client.<ControllerName>` и общие данные/типы в `ReplicatedStorage.Modules.Shared` / `ReplicatedStorage.Configs`.
      4. Замени старые `RemoteEvent`/`RemoteFunction`/`Networker`/`Net` на `Blink` (`Blink.RegisterCustom` или встроенные события).
      5. Замени старый `DataStoreService` на `DataManager` (`ProfileStore`), а `BindableEvent` на `Signal`.
      6. Сохрани 100% исходного геймплея, баланса, UI и фич, затем проверь запуск в Playtest (без ошибок в Output).
- **Случай B: темплейт есть, но `sharedVersion ~= TARGET_VERSION` или `serverVersion ~= TARGET_VERSION` (устаревшая версия):**
  - Сообщи текущую версию в плейсе и целевую `TARGET_VERSION`, и предложи обновить **только ядро** (`TemplateCore_Shared`, `TemplateCore_Server`, `StarterPlayerScripts.Load`, `StarterPlayerScripts.HideTabsOnJoin`), **не трогая** `Modules`, `Configs`, `Assets`, `Storage`, `MainGUI`.
  - После подтверждения выполни через `execute_luau` **только** `scripts/install_core_libs.luau` и `scripts/update_core.luau` (НЕ запускай `install_game_scaffold.luau`).
- **Случай C: версии совпадают:**
  - Переходи сразу к задаче пользователя, строго соблюдая правила архитектуры ниже.

### Шаг 1.4 — Версионирование и команда «обнови библиотеки»
- **ЖЁСТКОЕ ПРАВИЛО ВЕРСИОНИРОВАНИЯ**: **НИКОГДА не меняй версию (`manifest.json`, `Version.luau`, атрибуты `Version`) самостоятельно** при правках, багфиксах или доработках! Меняй версию **ТОЛЬКО когда пользователь сам прямо попросит** (например, «поставь версию X.Y.Z» или «подними версию»).
- Когда пользователь говорит «обнови библиотеки»:
  1. Проверь свежие релизы upstream-репозиториев из `manifest.json` (`ProfileStore`, `Cmdr`, `Blink`, `Quanta`, `Trove`, `Signal`, `Observers`, `Promise`, `Shake`).
  2. Обнови соответствующие файлы в `src/`.
  3. Пересобери установщики (`scripts/build_bundles.ps1`) и спроси, какую версию поставить, прежде чем менять `manifest.json`.

---

## 2. Иерархия проекта (1-в-1 структура `Dumpster`)

### Обновляемое ядро (атрибут `Version` на `ReplicatedStorage.Packages` и `ServerScriptService.Load`)
- `ServerScriptService.Load` (`Script`, `Attribute: Version = "1.3.0"`) — серверный бутстраппер
- `ServerScriptService.Modules`: `DataManager` (внутри `ProfileStore`), `Monetization`, `Notification`, `AdminService` (внутри `Cmdr`)
- `ReplicatedStorage.Packages` (`Attribute: Version = "1.3.0"`): `Blink`, `Quanta`, `CmdrClient`, `Trove`, `Signal`, `Observers`, `Promise`, `Spring`, `ObjectPool`, `SpatialZone`, `Shake`
- `ReplicatedStorage.Utils`: `Version`, `RollbackHitbox`, `ClientProfile`, `Format`, `Tags`, `TagUtil`, `SoundService`, `VFXService`, `AnimationService`, `Chance`, `Cooldown`, `HighlightPool`, `Types`
- `ReplicatedFirst.Modules.Utils.UIHandlers.UIController`
- `StarterPlayer.StarterPlayerScripts.Load` (`LocalScript`) — клиентский бутстраппер
- `StarterPlayer.StarterPlayerScripts.HideTabsOnJoin` (`LocalScript`) — при входе игрока сразу ставит `Visible = false` всем `GuiObject` в `MainGUI.Tabs` (чтобы забытый открытым при редактировании UI-таб не показывался на старте)

### Игровая часть (НЕ трогается при обновлении ядра!)
- `ServerScriptService.Modules.Systems` и `ServerScriptService.Modules.Utils` — серверные игровые сервисы (`Init` / `Start`, `Priority`)
- `ReplicatedFirst.Modules.Systems` и `ReplicatedFirst.Modules.Utils` — клиентские игровые контроллеры (`Init` / `Start`, `Priority`)
- `ReplicatedStorage.Storage` — игровые конфиги (`ProfileSettings`, `MonetizationSettings`, `QuantaConfig`, `AdminConfig` и игровые `*Settings`)
- `ReplicatedStorage.Assets` — `SFX`, `VFX`, `UI`, `Billboards`, `Music` (+ игровые папки вроде `Weapons`)
- `ServerStorage` — `Templates`, `Items`, `Maps`, `Backups`
- `StarterGui.MainGUI` — чистый универсальный UI-каркас (`Notifications`, `SideButtons`, `Tabs`, `HUD`)

---

## 3. Жёсткие стандарты кода и оптимизации

1. **Заголовки файлов:**
   - В КАЖДОМ скрипте: `--!strict`
   - В математических, буферных, сетевых, репликационных и хитбокс-модулях (`Blink`, `Quanta`, `RollbackHitbox`, `Spring`, `SpatialZone`): `--!native` и `--!optimize 2`
   - **Никаких многострочных комментариев-шапок `--[[ ... ]]` в начале скриптов** — пиши чистый лаконичный код без «водяных» описаний.
2. **Ноль утечек памяти (Zero Memory Leaks):**
   - Никаких «висячих» `RBXScriptConnection`, `RunService` циклов, `task.spawn`/`task.delay` или временных `Instance`.
   - Всё привязывается к `Trove.new()` (у каждого сервиса/контроллера/класса/игрока свой `Trove`, очистка в `Destroy()` / при `PlayerRemoving`).
   - Таблицы, индексированные по `Instance` (например, `GuiObject` или `BasePart`), должны использовать `setmetatable({}, { __mode = "k" })` или очищаться по `Destroying`.
3. **Сеть — ТОЛЬКО через `Blink`:**
   - Запрещено создавать сырые `RemoteEvent`/`RemoteFunction` или использовать `Networker`/`Net`.
   - Системные ивенты работают через `TemplateCore_Shared.Packages.Blink` (`Blink.Server` / `Blink.Client`) на `buffer` + batching (`UnreliableRemoteEvent` для высокочастотных данных, `RemoteEvent` для надёжных).
   - При добавлении новых игровых событий обновляй `TemplateCore_Shared.Packages.Blink.Schema` (совместимо с Blink Studio Plugin) И сразу регистрируй/генерируй сериализатор в `Blink`.
4. **Детерминированный порядок загрузки (`Load`):**
   - Сервер: `TemplateCore_Shared` → `TemplateCore_Server.CoreServices` → `ServerScriptService.Modules` (сортировка по `Priority` по убыванию, атрибут `Ignore = true` пропускает модуль).
   - Каждый `Init()` и `Start()` защищён `xpcall` — ошибка в одном модуле не роняет сервер.
   - Сервер выставляет `ReplicatedStorage:SetAttribute("ServerSystemsReady", true)` и печатает `[TemplateCore vX.Y.Z] Server booted in ...s`.
   - Клиент ждёт `game.Loaded` → `ServerSystemsReady` → `LocalPlayer:GetAttribute("DataLoaded")`, затем грузит `TemplateCore_Shared.UI` → `ReplicatedStorage.Modules.Shared` → `ReplicatedStorage.Modules.Client`.
   - `StarterPlayer.StarterPlayerScripts.HideTabsOnJoin` (`LocalScript`) всегда ставится вместе с ядром и выполняется сразу при входе (до ожидания `DataLoaded`), выставляя `Visible = false` всем `GuiObject` внутри `MainGUI.Tabs`. Если `not game:IsLoaded()`, временно слушает `tabs.ChildAdded` и отключает соединение сразу после `game.Loaded`.
5. **Quanta и RollbackHitbox:**
   - `Quanta` (v1.1.0 — улучшенный форк Chrono с delta-сжатием буферов, proximity LOD, кастомными битовыми полями и историей снапшотов) управляется через `ReplicatedStorage.Storage.QuantaConfig` (`Enabled = false` по умолчанию, `rate = 30`, `players = true`).
   - Для серверной валидации попаданий в боёвке/шутерах используй `RollbackHitbox` (откат позиций по пингу через `Quanta.GetAtTime` + `OBB` / `Sphere` / `Ray` математика в `--!native` без создания физических `Part`).
6. **Админ-права и Cmdr (`F2`):**
   - Создатель игры (Game Creator — `game.CreatorId` для личных плейсов или владелец группы с рангом 255 для групповых плейсов) ВСЕГДА автоматически получает права администратора.
   - В Studio (`RunService:IsStudio()`) права дополнительно автоматически выдаются тестовым игрокам `Player1`, `Player2`, ..., `UserId <= 0`.
   - Доступна команда `admin add/remove/list <username>` с авто-поиском `UserId` в Roblox, а также `version`, `stat`, `notify`, `speed`, `tp`, `heal`, `god`, `quanta`, `kick`, `resetdata`.

---

## 4. Шаблон нового игрового сервиса / контроллера

```luau
--!strict
--!optimize 2

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Core = ReplicatedStorage:WaitForChild("TemplateCore_Shared")
local Trove = require(Core.Packages.Trove)

local MyService = {}
MyService.Priority = 10
MyService._trove = Trove.new()

function MyService:Init()
	-- Синхронная инициализация, подписки, регистрация Blink-обработчиков
end

function MyService:Start()
	-- Асинхронный запуск (выполняется в task.spawn)
end

function MyService:Destroy()
	self._trove:Clean()
end

return MyService
```
