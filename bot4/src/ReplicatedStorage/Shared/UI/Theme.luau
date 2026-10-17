--!nonstrict
-- Theme.luau (Bot 4; Rojo: ReplicatedStorage/Shared/UI/Theme). Colors, type scale, spacing, team cues.
-- Team identity is NEVER color-only: every team cue pairs a distinct SHAPE (Red=circle, Blue=diamond) and a text LABEL.
local Theme = {}

Theme.colors = {
	bg = Color3.fromRGB(14, 18, 30),
	panel = Color3.fromRGB(24, 30, 48),
	panelAlt = Color3.fromRGB(34, 42, 66),
	stroke = Color3.fromRGB(90, 104, 150),
	text = Color3.fromRGB(245, 247, 252), -- on panel: contrast > 12:1
	textDim = Color3.fromRGB(176, 186, 214), -- on panel: contrast > 7:1
	accent = Color3.fromRGB(255, 196, 61),
	accentText = Color3.fromRGB(24, 20, 6), -- on accent
	good = Color3.fromRGB(96, 214, 130),
	warn = Color3.fromRGB(255, 170, 60),
	danger = Color3.fromRGB(255, 96, 96),
	disabled = Color3.fromRGB(70, 76, 98),
	disabledText = Color3.fromRGB(160, 168, 190),
	focus = Color3.fromRGB(255, 255, 255),
}

Theme.team = {
	Red = { id = "Red", label = "RED", shape = "circle", color = Color3.fromRGB(235, 70, 60) },
	Blue = { id = "Blue", label = "BLUE", shape = "diamond", color = Color3.fromRGB(65, 130, 245) },
	Spectator = { id = "Spectator", label = "SPEC", shape = "square", color = Color3.fromRGB(170, 170, 180) },
}

Theme.font = { regular = Enum.Font.Gotham, bold = Enum.Font.GothamBold, black = Enum.Font.GothamBlack }
Theme.textSize = { title = 32, heading = 22, body = 17, small = 14, hud = 26, hudBig = 40 } -- px at 1080p reference
Theme.space = { xs = 4, s = 8, m = 12, l = 16, xl = 24 }
Theme.radius = 10
Theme.minTouch = 48 -- px, minimum interactive size AFTER UIScale
Theme.minText = 12 -- px floor after scale
Theme.referenceHeight = 1080

Theme.zIndex = { hud = 1, touch = 5, scoreboard = 20, lobby = 30, results = 40, modal = 60, toast = 80, loading = 100 }

function Theme.teamOf(id)
	return Theme.team[id] or Theme.team.Spectator
end

return Theme
