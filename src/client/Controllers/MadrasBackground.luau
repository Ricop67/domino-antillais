--!strict
-- Nappe madras générée par code (aucune image) : bandes jaune, rouge et vert qui se croisent.
-- Les bandes sont semi-transparentes : leurs croisements créent les carreaux mélangés.

local BASE = Color3.fromRGB(240, 184, 30) -- jaune
local RED = Color3.fromRGB(196, 28, 40)
local DEEP_RED = Color3.fromRGB(120, 16, 30)
local GREEN = Color3.fromRGB(18, 118, 62)
local WHITE = Color3.fromRGB(255, 250, 235)

local REPEAT = 150 -- taille d'un motif, en pixels

type Band = { offset: number, width: number, color: Color3, transparency: number }

-- Un motif ; il est répété sur tout l'écran, à la verticale et à l'horizontale.
local BANDS: { Band } = {
	{ offset = 0, width = 38, color = RED, transparency = 0.35 },
	{ offset = 44, width = 4, color = WHITE, transparency = 0.45 },
	{ offset = 54, width = 24, color = GREEN, transparency = 0.35 },
	{ offset = 84, width = 3, color = DEEP_RED, transparency = 0.4 },
	{ offset = 96, width = 14, color = RED, transparency = 0.5 },
	{ offset = 118, width = 4, color = GREEN, transparency = 0.45 },
	{ offset = 132, width = 2, color = WHITE, transparency = 0.5 },
}

local MadrasBackground = {}

local function addBand(parent: Instance, band: Band, start: number, horizontal: boolean)
	local frame = Instance.new("Frame")
	frame.Name = "Band"
	frame.BackgroundColor3 = band.color
	frame.BackgroundTransparency = band.transparency
	frame.BorderSizePixel = 0
	if horizontal then
		frame.Position = UDim2.fromOffset(0, start + band.offset)
		frame.Size = UDim2.new(1, 0, 0, band.width)
	else
		frame.Position = UDim2.fromOffset(start + band.offset, 0)
		frame.Size = UDim2.new(0, band.width, 1, 0)
	end
	frame.Parent = parent
end

-- Remplit `parent` avec le motif ; reconstruit si la taille de l'écran change.
function MadrasBackground.build(parent: Frame)
	parent.BackgroundColor3 = BASE
	parent.BackgroundTransparency = 0
	parent.ClipsDescendants = true

	local pattern = Instance.new("Frame")
	pattern.Name = "Madras"
	pattern.BackgroundTransparency = 1
	pattern.Size = UDim2.fromScale(1, 1)
	pattern.Parent = parent

	local builtFor = Vector2.zero
	local function rebuild()
		local size = parent.AbsoluteSize
		if size == builtFor or size.X <= 0 or size.Y <= 0 then
			return
		end
		builtFor = size
		pattern:ClearAllChildren()
		for start = 0, size.X, REPEAT do
			for _, band in BANDS do
				addBand(pattern, band, start, false)
			end
		end
		for start = 0, size.Y, REPEAT do
			for _, band in BANDS do
				addBand(pattern, band, start, true)
			end
		end
	end

	parent:GetPropertyChangedSignal("AbsoluteSize"):Connect(rebuild)
	rebuild()
end

return MadrasBackground
