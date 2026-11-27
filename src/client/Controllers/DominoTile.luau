--!strict
-- Dessin d'un domino en interface 2D : face (points) ou dos. Aucun effet.

local IVORY = Color3.fromRGB(246, 241, 226)
local BORDER = Color3.fromRGB(60, 50, 40)
local PIP = Color3.fromRGB(25, 25, 25)
local BACK = Color3.fromRGB(150, 32, 44)
local BACK_BORDER = Color3.fromRGB(70, 15, 20)
local PIP_SIZE = 0.2

-- Points d'une moitié carrée, en échelle 0..1 (moitié verticale).
local TL, TR = Vector2.new(0.27, 0.27), Vector2.new(0.73, 0.27)
local ML, MR = Vector2.new(0.27, 0.5), Vector2.new(0.73, 0.5)
local BL, BR = Vector2.new(0.27, 0.73), Vector2.new(0.73, 0.73)
local C = Vector2.new(0.5, 0.5)

local PIP_LAYOUTS: { [number]: { Vector2 } } = {
	[0] = {},
	[1] = { C },
	[2] = { TL, BR },
	[3] = { TL, C, BR },
	[4] = { TL, TR, BL, BR },
	[5] = { TL, TR, C, BL, BR },
	[6] = { TL, ML, BL, TR, MR, BR },
}

export type TileGui = {
	root: GuiObject,
	stroke: UIStroke,
	dim: Frame,
}

local DominoTile = {}

local function addCorner(parent: Instance, scale: number)
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(scale, 0)
	corner.Parent = parent
end

local function drawHalf(parent: Instance, value: number, position: UDim2, size: UDim2, transpose: boolean)
	local half = Instance.new("Frame")
	half.Name = "Half"
	half.BackgroundTransparency = 1
	half.Position = position
	half.Size = size
	half.Parent = parent
	for _, point in PIP_LAYOUTS[value] or {} do
		local pip = Instance.new("Frame")
		pip.Name = "Pip"
		pip.AnchorPoint = Vector2.new(0.5, 0.5)
		pip.Position = if transpose then UDim2.fromScale(point.Y, point.X) else UDim2.fromScale(point.X, point.Y)
		pip.Size = UDim2.fromScale(PIP_SIZE, PIP_SIZE)
		pip.BackgroundColor3 = PIP
		pip.BorderSizePixel = 0
		addCorner(pip, 0.5)
		pip.Parent = half
	end
end

-- Face visible. vertical : a en haut, b en bas ; sinon a à gauche, b à droite.
-- La taille (ratio 1:2) est fixée par l'appelant.
function DominoTile.create(a: number, b: number, vertical: boolean, clickable: boolean): TileGui
	local root: GuiObject
	if clickable then
		local button = Instance.new("TextButton")
		button.Text = ""
		button.AutoButtonColor = false
		root = button
	else
		root = Instance.new("Frame")
	end
	root.Name = `Domino{a}{b}`
	root.BackgroundColor3 = IVORY
	root.BorderSizePixel = 0
	addCorner(root, 0.12)

	local stroke = Instance.new("UIStroke")
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Color = BORDER
	stroke.Thickness = 1
	stroke.Parent = root

	if vertical then
		drawHalf(root, a, UDim2.fromScale(0, 0), UDim2.fromScale(1, 0.5), false)
		drawHalf(root, b, UDim2.fromScale(0, 0.5), UDim2.fromScale(1, 0.5), false)
	else
		drawHalf(root, a, UDim2.fromScale(0, 0), UDim2.fromScale(0.5, 1), true)
		drawHalf(root, b, UDim2.fromScale(0.5, 0), UDim2.fromScale(0.5, 1), true)
	end

	local divider = Instance.new("Frame")
	divider.Name = "Divider"
	divider.AnchorPoint = Vector2.new(0.5, 0.5)
	divider.Position = UDim2.fromScale(0.5, 0.5)
	divider.Size = if vertical then UDim2.new(0.8, 0, 0, 1) else UDim2.new(0, 1, 0.8, 0)
	divider.BackgroundColor3 = BORDER
	divider.BorderSizePixel = 0
	divider.Parent = root

	-- voile sombre pour les dominos injouables
	local dim = Instance.new("Frame")
	dim.Name = "Dim"
	dim.Size = UDim2.fromScale(1, 1)
	dim.BackgroundColor3 = Color3.new(0, 0, 0)
	dim.BackgroundTransparency = 0.55
	dim.BorderSizePixel = 0
	dim.ZIndex = 2
	dim.Visible = false
	addCorner(dim, 0.12)
	dim.Parent = root

	return { root = root, stroke = stroke, dim = dim }
end

-- Dos d'un domino (mains des adversaires).
function DominoTile.createBack(): Frame
	local back = Instance.new("Frame")
	back.Name = "Back"
	back.BackgroundColor3 = BACK
	back.BorderSizePixel = 0
	addCorner(back, 0.15)
	local stroke = Instance.new("UIStroke")
	stroke.Color = BACK_BORDER
	stroke.Thickness = 1
	stroke.Parent = back
	return back
end

return DominoTile
