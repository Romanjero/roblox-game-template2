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
local target = ensureFolder(ensureFolder(ServerScriptService, "TemplateCore_Server"), "Packages")
appendScript(target, "ModuleScript", "ProfileStore", [[sing profiles can trigger listeners that release other profiles, so check active state:
		for _, profile in ipairs(active_profiles) do
			if profile:IsActive() == true then
				on_close_save_job_count = on_close_save_job_count + 1
				task.spawn(function() -- Save profile on new thread
					SaveProfileAsync(profile, true, nil, "Shutdown")
					on_close_save_job_count = on_close_save_job_count - 1
				end)
			end
		end

		-- Yield until all active profile jobs are finished:
		while on_close_save_job_count > 0 or ActiveProfileLoadJobs > 0 or ActiveProfileSaveJobs > 0 do
			task.wait()
		end

		return -- We're done!

	end)

end)

return ProfileStore]], false)
return "ProfileStore part 3 OK"
