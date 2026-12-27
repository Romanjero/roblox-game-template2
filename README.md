# roblox-game-template2 (v1.0.0)

High-performance, leak-free Luau game template for direct **Roblox Studio (MCP)** workflows — no Rojo or Wally required.

## What's Inside
- **Updateable Core (`TemplateCore_Shared` & `TemplateCore_Server`)**:
  - **Blink** — compiled buffer-based networking (`Reliable` + `Unreliable` batched channels)
  - **Quanta (v1.1.0)** — high-frequency delta-compressed character & entity replication (improved Chrono fork with proximity LOD, bit-packed custom fields, and lag-compensation history; toggleable via `Storage.QuantaConfig`)
  - **RollbackHitbox** — `--!native` zero-Part lag-compensated OBB/Sphere/Raycast hit validation backed by Quanta history
  - **Cmdr (`F2`)** — admin console with automatic admin for the game creator (place/group owner) and Studio test players (`Player1`, `Player2`), live `admin add/remove/list <username>`, `version`, `stat`, `notify`, `speed`, `tp`, `heal`, `god`, `quanta`, `kick`, `resetdata`
  - **ProfileStore + DataManager** — strict, leak-free persistence synced via Blink
  - **Packages**: `Trove`, `Signal`, `Observers`, `Promise`, `Spring`, `ObjectPool`, `SpatialZone`, `Shake`
  - **Utils & UI**: `UIController` (weak-table, leak-free), `Format`, `Tags`, `TagUtil`, `SoundService`, `VFXService`, `AnimationService`, `Chance`, `Cooldown`, `HighlightPool`, `ClientProfile`
  - **Deterministic `Load` Bootstrappers** — `Priority`-sorted `Init()` -> `Start()` with `xpcall` isolation and version banner
- **Protected Game Scaffold (never overwritten on core updates)**:
  - `ServerScriptService.Modules`, `ReplicatedStorage.Modules/{Client,Shared}`, `ReplicatedStorage.Configs`, `ReplicatedStorage.Assets`, `ServerStorage.Storage`, `StarterGui.MainGUI`

## Usage
1. Open any place in Roblox Studio with MCP connected and use the `roblox-game-template2` skill — it automatically checks `Version` against this repository and offers to install or update only the core.
2. Or open `template.rbxl` directly in Roblox Studio.
