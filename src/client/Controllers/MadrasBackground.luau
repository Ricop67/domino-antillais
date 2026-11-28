--!strict
-- Nappe madras générée par code (aucune image) d'après un motif de shared/ClothCatalog.
-- Les bandes sont semi-transparentes : leurs croisements créent les carreaux mélangés.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ClothCatalog = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("ClothCatalog"))

export type Madras = {
	setCloth: (cloth: ClothCatalog.Cloth) -> (),
}

local MadrasBackground = {}

local function toColor(rgb: ClothCatalog.Rgb): Color3
	return Color3.fromRGB(rgb[1], rgb[2], rgb[3])
end

local function addBand(parent: Instance, band: ClothCatalog.Band, start: number, horizontal: boolean)
	local frame = Instance.new("Frame")
	frame.Name = "Band"
	frame.BackgroundColor3 = toColor(band.color)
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

-- Remplit `parent` avec le motif ; reconstruit si la taille change ou si on change de nappe.
function MadrasBackground.build(parent: Frame, initial: ClothCatalog.Cloth?): Madras
	local cloth = initial or ClothCatalog.get(ClothCatalog.DEFAULT_ID)
	parent.BackgroundTransparency = 0
	parent.ClipsDescendants = true

	local pattern = Instance.new("Frame")
	pattern.Name = "Madras"
	pattern.BackgroundTransparency = 1
	pattern.Size = UDim2.fromScale(1, 1)
	pattern.Parent = parent

	-- reflet brillant des nappes Robux : un dégradé blanc en diagonale, par-dessus le motif
	local sheen = Instance.new("Frame")
	sheen.Name = "Sheen"
	sheen.Size = UDim2.fromScale(1, 1)
	sheen.BackgroundColor3 = Color3.new(1, 1, 1)
	sheen.BorderSizePixel = 0
	sheen.ZIndex = 2
	local gradient = Instance.new("UIGradient")
	gradient.Rotation = 35
	gradient.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(0.42, 0.95),
		NumberSequenceKeypoint.new(0.5, 0.62),
		NumberSequenceKeypoint.new(0.58, 0.95),
		NumberSequenceKeypoint.new(1, 1),
	})
	gradient.Parent = sheen
	sheen.Parent = parent

	local builtFor = Vector2.zero
	local builtCloth: ClothCatalog.Cloth? = nil
	local function rebuild()
		local size = parent.AbsoluteSize
		if (size == builtFor and builtCloth == cloth) or size.X <= 0 or size.Y <= 0 then
			return
		end
		builtFor = size
		builtCloth = cloth
		parent.BackgroundColor3 = toColor(cloth.base)
		sheen.Visible = cloth.sheen
		pattern:ClearAllChildren()
		for start = 0, size.X, cloth.repeatPixels do
			for _, band in cloth.bands do
				addBand(pattern, band, start, false)
			end
		end
		for start = 0, size.Y, cloth.repeatPixels do
			for _, band in cloth.bands do
				addBand(pattern, band, start, true)
			end
		end
	end

	parent:GetPropertyChangedSignal("AbsoluteSize"):Connect(rebuild)
	parent.BackgroundColor3 = toColor(cloth.base)
	sheen.Visible = cloth.sheen
	rebuild()

	return {
		setCloth = function(newCloth: ClothCatalog.Cloth)
			if newCloth ~= cloth then
				cloth = newCloth
				rebuild()
			end
		end,
	}
end

return MadrasBackground
