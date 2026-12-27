import json
from pathlib import Path

ROOT = Path(r"C:\Users\romanjero\.gemini\config\skills\roblox-game-template2")
SRC = ROOT / "src"
MANIFEST = json.loads((ROOT / "manifest.json").read_text(encoding="utf-8"))
VERSION = MANIFEST["version"]
STUDIO_ID = args["studio_id"]
INSTALL_SCAFFOLD = args.get("install_scaffold", False)

def luau_str(text: str) -> str:
    eq = ""
    while f"]{eq}]" in text or f"[{eq}[" in text:
        eq += "="
    return f"[{eq}[{text}]{eq}]"

HDR = """
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local StarterPlayer = game:GetService("StarterPlayer")
local function ensureFolder(p: Instance, n: string): Folder
	local e = p:FindFirstChild(n)
	if e and e:IsA("Folder") then return e end
	local f = Instance.new("Folder"); f.Name = n; f.Parent = p; return f
end
local function writeScript(p: Instance, cls: string, n: string, src: string)
	local e = p:FindFirstChild(n)
	if e and e.ClassName == cls then (e :: any).Source = src; return e end
	if e then e:Destroy() end
	local s = Instance.new(cls); s.Name = n; (s :: any).Source = src; s.Parent = p; return s
end
local function appendScript(p: Instance, cls: string, n: string, part: string, reset: boolean)
	local e = p:FindFirstChild(n)
	if not e or e.ClassName ~= cls then
		if e then e:Destroy() end
		e = Instance.new(cls); e.Name = n; (e :: any).Source = ""; e.Parent = p
	end
	if reset then (e :: any).Source = part else (e :: any).Source ..= part end
end
"""

async def exec_luau(code: str, label: str):
    res = await call_tool(
        "call_mcp_tool",
        ServerName="Roblox_Studio",
        ToolName="execute_luau",
        Arguments={"studio_id": STUDIO_ID, "datamodel_type": "Edit", "code": code},
    )
    log(f"[{label}] {res}")
    return res

async def deploy_large(file_path: Path, target_expr: str, name: str):
    raw = file_path.read_text(encoding="utf-8")
    step = 32000
    part = 1
    for i in range(0, len(raw), step):
        chunk = raw[i : i + step]
        reset = "true" if part == 1 else "false"
        code = f'{HDR}\n{target_expr}\nappendScript(target, "ModuleScript", "{name}", {luau_str(chunk)}, {reset})\nreturn "{name} part {part} OK"'
        await exec_luau(code, f"{name}#p{part}")
        part += 1

phase("Deploy External Libs")
await deploy_large(SRC / "server/Packages/ProfileStore.luau", 'local target = ensureFolder(ensureFolder(ServerScriptService, "TemplateCore_Server"), "Packages")', "ProfileStore")
await deploy_large(SRC / "shared/Packages/Promise.luau", 'local target = ensureFolder(ensureFolder(ReplicatedStorage, "TemplateCore_Shared"), "Packages")', "Promise")

quanta_dir = SRC / "shared/Packages/Quanta"
if (quanta_dir / "init.luau").exists():
    quanta_parent = 'local target = ensureFolder(ensureFolder(ReplicatedStorage, "TemplateCore_Shared"), "Packages")'
    await deploy_large(quanta_dir / "init.luau", quanta_parent, "Quanta")
    quanta_child_target = 'local target = ensureFolder(ensureFolder(ReplicatedStorage, "TemplateCore_Shared"), "Packages"):WaitForChild("Quanta")'
    for sub in sorted(quanta_dir.glob("*.luau")):
        if sub.name == "init.luau":
            continue
        await deploy_large(sub, quanta_child_target, sub.stem)

phase("Deploy TemplateCore")
items = [
    (SRC / "shared/Version.luau", "coreShared", "ModuleScript", "Version"),
    (SRC / "server/Load.luau", "coreServer", "Script", "Load"),
    (SRC / "client/Load.luau", "sps", "LocalScript", "Load"),
    (SRC / "client/HideTabsOnJoin.luau", "sps", "LocalScript", "HideTabsOnJoin"),
]
for p in sorted((SRC / "shared/Packages").glob("*.luau")):
    if p.stem != "Promise":
        items.append((p, "sharedPkgs", "ModuleScript", p.stem))
for p in sorted((SRC / "shared/Utils").glob("*.luau")):
    items.append((p, "sharedUtils", "ModuleScript", p.stem))
for p in sorted((SRC / "shared/UI").glob("*.luau")):
    items.append((p, "sharedUI", "ModuleScript", p.stem))
for p in sorted((SRC / "server/Packages").glob("*.luau")):
    if p.stem != "ProfileStore":
        items.append((p, "serverPkgs", "ModuleScript", p.stem))
for p in sorted((SRC / "server/CoreServices").glob("*.luau")):
    items.append((p, "serverServices", "ModuleScript", p.stem))

SETUP = HDR + """
local coreShared = ensureFolder(ReplicatedStorage, "TemplateCore_Shared")
local sharedPkgs = ensureFolder(coreShared, "Packages")
local sharedUtils = ensureFolder(coreShared, "Utils")
local sharedUI = ensureFolder(coreShared, "UI")
local coreServer = ensureFolder(ServerScriptService, "TemplateCore_Server")
local serverPkgs = ensureFolder(coreServer, "Packages")
local serverServices = ensureFolder(coreServer, "CoreServices")
local sps = StarterPlayer:WaitForChild("StarterPlayerScripts")
"""

buf = SETUP
batch = 1
for path, folder, cls, name in items:
    src = path.read_text(encoding="utf-8")
    line = f'writeScript({folder}, "{cls}", "{name}", {luau_str(src)})\n'
    if len(buf) + len(line) > 34000 and len(buf) > len(SETUP):
        await exec_luau(buf + f'return "Core batch {batch} OK"', f"CoreBatch{batch}")
        batch += 1
        buf = SETUP
    buf += line

buf += f'coreShared:SetAttribute("Version", "{VERSION}")\ncoreServer:SetAttribute("Version", "{VERSION}")\nreturn "Core batch {batch} + v{VERSION} OK"'
await exec_luau(buf, f"CoreBatch{batch}")

if INSTALL_SCAFFOLD:
    phase("Deploy Game Scaffold")
    scaffold_code = (ROOT / "scripts/install_game_scaffold.luau").read_text(encoding="utf-8")
    await exec_luau(scaffold_code, "Scaffold")

print(f"DONE: Deployed TemplateCore v{VERSION} to studio {STUDIO_ID}")
