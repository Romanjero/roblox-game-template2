---
name: roblox-game-template2
description: >-
  Standard high-performance Roblox Luau game template (v1.0.0+) for direct Roblox Studio MCP workflows (no Rojo/Wally).
  Includes Blink buffer networking, Chrono 24-60Hz replication, native RollbackHitbox, Cmdr admin console (romapapajohns + Studio test players),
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
    1. `scripts/install_core_libs.luau` (`ProfileStore` + `Promise`)
    2. `scripts/update_core.luau` (всё ядро `TemplateCore_Shared`, `TemplateCore_Server`, `StarterPlayerScripts.Load`)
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
  - Сообщи текущую версию в плейсе и целевую `TARGET_VERSION`, и предложи обновить **только ядро** (`TemplateCore_Shared`, `TemplateCore_Server`, `StarterPlayerScripts.Load`), **не трогая** `Modules`, `Configs`, `Assets`, `Storage`, `MainGUI`.
  - После подтверждения выполни через `execute_luau` **только** `scripts/install_core_libs.luau` и `scripts/update_core.luau` (НЕ запускай `install_game_scaffold.luau`).
- **Случай C: версии совпадают:**
  - Переходи сразу к задаче пользователя, строго соблюдая правила архитектуры ниже.

### Шаг 1.4 — Команда пользователя «обнови библиотеки»
Когда пользователь говорит «обнови библиотеки» / «обнови ядро»:
1. Проверь свежие релизы upstream-репозиториев из `manifest.json` (`ProfileStore`, `Cmdr`, `Blink`, `Chrono`, `Trove`, `Signal`, `Observers`, `Promise`, `Shake`).
2. Обнови соответствующие файлы в `src/`.
3. Повысь `version` в `manifest.json` и `src/shared/Version.luau` по SemVer (`MAJOR.MINOR.PATCH`), добавь запись в `changelog`.
4. Пересобери установщики (`scripts/build_bundles.ps1`).
5. Если открыт эталонный плейс / настроено GitHub-репо — предложи обновить `template.rbxl` и запушить релиз.

---

## 2. Иерархия проекта (Разделение Ядро / Игра)

### Обновляемое ядро (перезаписывается при апдейте)
- `ReplicatedStorage.TemplateCore_Shared` (`Attribute: Version = "1.0.0"`)
  - `Version` — текущая версия, дата сборки, список пакетов
  - `Packages`: `Blink`, `Chrono`, `CmdrClient`, `Trove`, `Signal`, `Observers`, `Promise`, `Spring`, `ObjectPool`, `SpatialZone`, `Shake`
  - `Utils`: `RollbackHitbox`, `Format`, `Tags`, `TagUtil`, `SoundService`, `VFXService`, `AnimationService`, `Chance`, `Cooldown`, `HighlightPool`, `PopupService`, `Types`
  - `UI`: `UIController`, `UIEffects`, `UITouchController`, `UIStrokeScaler`, `UICurrencyHolders`, `UIMultipliers`
- `ServerScriptService.TemplateCore_Server` (`Attribute: Version = "1.0.0"`)
  - `Load` (`Script`) — серверный бутстраппер
  - `Packages`: `ProfileStore`, `Cmdr` (сервер + команды + хук прав)
  - `CoreServices`: `DataManager`, `Monetization`, `Notification`, `AdminService`
- `StarterPlayer.StarterPlayerScripts.Load` (`LocalScript`) — клиентский бутстраппер

### Игровая часть (1-в-1 структура `Dumpster`, НЕ трогается при обновлении ядра!)
- `ServerScriptService.Modules.Systems` и `ServerScriptService.Modules.Utils` — серверные игровые сервисы (`Init` / `Start`, `Priority`)
- `ReplicatedFirst.Modules.Systems` и `ReplicatedFirst.Modules.Utils` — клиентские игровые контроллеры (`Init` / `Start`, `Priority`, как в `Dumpster`)
- `ReplicatedStorage.Storage` — общие игровые конфиги (`ProfileSettings`, `MonetizationSettings`, `ChronoConfig`, `AdminConfig` и игровые `*Settings`)
- `ReplicatedStorage.Assets` — `SFX`, `VFX`, `UI`, `Billboards`, `Music`
- `ServerStorage.Storage` — `Templates`, `Items`, `Maps`, `Backups`
- `StarterGui.MainGUI` — чистый универсальный UI-каркас (`Notifications`, `SideButtons`, `Tabs`, `HUD`)

---

## 3. Жёсткие стандарты кода и оптимизации

1. **Заголовки файлов:**
   - В КАЖДОМ скрипте: `--!strict`
   - В математических, буферных, сетевых, репликационных и хитбокс-модулях (`Blink`, `Chrono`, `RollbackHitbox`, `Spring`, `SpatialZone`): `--!native` и `--!optimize 2`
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
5. **Chrono и RollbackHitbox:**
   - `Chrono` управляется через `ReplicatedStorage.Configs.ChronoConfig` (`Enabled = false` по умолчанию, `TickRate = 30`, поддержка 24–60Hz).
   - Для серверной валидации попаданий в боёвке/шутерах используй `RollbackHitbox` (откат позиций по пингу + `OBB` / `Sphere` / `Ray` математика в `--!native` без создания физических `Part`).
6. **Админ-права и Cmdr (`F2`):**
   - `romapapajohns` ВСЕГДА получает права администратора (по `UserId` через `GetUserIdFromNameAsync` + фоллбэк по `Name`).
   - В Studio (`RunService:IsStudio()`) права автоматически выдаются `Player1`, `Player2`, ..., `UserId <= 0` и `game.CreatorId`.
   - Доступна команда `admin add/remove/list <username>` с авто-поиском `UserId` в Roblox, а также `version`, `stat`, `notify`, `speed`, `tp`, `heal`, `god`, `chrono`, `kick`, `resetdata`.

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
