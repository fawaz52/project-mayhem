--!nonstrict
-- Client bootstrap stub (OWNER Bot 1 until Bot 4/Bot 2 take over their controllers). Logs match state for smoke testing.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Remotes = require(Shared.Remotes)
local Constants = require(Shared.Constants)

-- [v1.3.0] Bot 4 UI entry point (pcall: a UI failure must not break the match client).
task.spawn(function()
	local ok, err = pcall(function()
		require(script:WaitForChild("UI"):WaitForChild("UIMain")).start()
	end)
	if not ok then
		warn("[Mayhem] UIMain.start failed: " .. tostring(err))
	end
end)

Remotes.Get(Constants.Remotes.MatchStateChanged).OnClientEvent:Connect(function(p)
	print(("[Mayhem] state=%s endsAt=%s"):format(tostring(p.state), tostring(p.endsAt)))
end)
Remotes.Get(Constants.Remotes.ScoreUpdated).OnClientEvent:Connect(function(p)
	print(("[Mayhem] score Red %d - Blue %d"):format(p.red, p.blue))
end)
