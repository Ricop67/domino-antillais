--!strict
-- Dessin d'un domino en interface 2D : face (points, ombre, bords arrondis) ou dos.
-- La taille (ratio 1:2) est fixée par l'appelant ; tout le reste est à l'échelle.

local FACE_TOP = Color3.fromRGB(255, 253, 246)
local FACE_BOTTOM = Color3.fromRGB(228, 219, 197)
local BORDER = Color3.fromRGB(70, 58, 44)
local PIP = Color3.fromRGB(20, 22, 30)
local SPINNER = Color3.fromRGB(196, 160, 72)
local SHADOW_TRANSPARENCY = 0.6
local SHADOW_OFFSET = 3
local CORNER = 0.14
local PIP_SIZE = 0.22

local BACK_TOP = Color3.fromRGB(176, 40, 52)
local BACK_BOTTOM = Color3.fromRGB(112, 20, 32)
local BACK_BORDER = Color3.fromRGB(60, 12, 18)

-- Points d'une moitié carrée, en échelle 0..1 (moitié verticale).
local TL, TR = Vector2.new(0.26, 0.26), Vector2.new(0.74, 0.26)
local ML, MR = Vector2.new(0.26, 0.5), Vector2.new(0.74, 0.5)
local BL, BR = Vector2.new(0.26, 0.74), Vector2.new(0.74, 0.74)
local C = Vector2.new(0.5, 0.5)

local PIP_LAYOUTS: { [number]: { Vector2 } } = {
	[0] = {},
	[1] = { C },
	[2] = { TR, BL },
	[3] = { TR, C, BL },
	[4] = { TL, TR, BL, BR },
	[5] = { TL, TR, C, BL, BR },
	[6] = { TL, ML, BL, TR, MR, BR },
}

export type TileGui = {
	root: GuiObject, -- conteneur transparent : position, taille, clic
	face: Frame,
	stroke: UIStroke, -- contour de la face (mise en valeur)
	dim: Frame, -- voile des dominos injouables
	scale: UIScale, -- animation de pose
}

local DominoTile = {}

local function addCorner(parent: Instance, scale: number)
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(scale, 0)
	corner.Parent = parent
end

local function addGradient(parent: Instance, top: Color3, bottom: Color3)
	local gradient = Instance.new("UIGradient")
	gradient.Color = ColorSequence.new(top, bottom)
	gradient.Rotation = 90
	gradient.Parent = parent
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
	root.BackgroundTransparency = 1
	root.BorderSizePixel = 0

	local scale = Instance.new("UIScale")
	scale.Parent = root

	local shadow = Instance.new("Frame")
	shadow.Name = "Shadow"
	shadow.Position = UDim2.fromOffset(SHADOW_OFFSET, SHADOW_OFFSET)
	shadow.Size = UDim2.fromScale(1, 1)
	shadow.BackgroundColor3 = Color3.new(0, 0, 0)
	shadow.BackgroundTransparency = SHADOW_TRANSPARENCY
	shadow.BorderSizePixel = 0
	shadow.ZIndex = 1
	addCorner(shadow, CORNER)
	shadow.Parent = root

	local face = Instance.new("Frame")
	face.Name = "Face"
	face.Size = UDim2.fromScale(1, 1)
	face.BackgroundColor3 = Color3.new(1, 1, 1)
	face.BorderSizePixel = 0
	face.ZIndex = 2
	addCorner(face, CORNER)
	addGradient(face, FACE_TOP, FACE_BOTTOM)
	face.Parent = root

	local stroke = Instance.new("UIStroke")
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Color = BORDER
	stroke.Thickness = 1
	stroke.Parent = face

	if vertical then
		drawHalf(face, a, UDim2.fromScale(0, 0), UDim2.fromScale(1, 0.5), false)
		drawHalf(face, b, UDim2.fromScale(0, 0.5), UDim2.fromScale(1, 0.5), false)
	else
		drawHalf(face, a, UDim2.fromScale(0, 0), UDim2.fromScale(0.5, 1), true)
		drawHalf(face, b, UDim2.fromScale(0.5, 0), UDim2.fromScale(0.5, 1), true)
	end

	local divider = Instance.new("Frame")
	divider.Name = "Divider"
	divider.AnchorPoint = Vector2.new(0.5, 0.5)
	divider.Position = UDim2.fromScale(0.5, 0.5)
	divider.Size = if vertical then UDim2.new(0.78, 0, 0, 1) else UDim2.new(0, 1, 0.78, 0)
	divider.BackgroundColor3 = BORDER
	divider.BackgroundTransparency = 0.2
	divider.BorderSizePixel = 0
	divider.Parent = face

	-- clou central, comme sur les vrais dominos
	local spinner = Instance.new("Frame")
	spinner.Name = "Spinner"
	spinner.AnchorPoint = Vector2.new(0.5, 0.5)
	spinner.Position = UDim2.fromScale(0.5, 0.5)
	spinner.Size = if vertical then UDim2.fromScale(0.14, 0.07) else UDim2.fromScale(0.07, 0.14)
	spinner.BackgroundColor3 = SPINNER
	spinner.BorderSizePixel = 0
	addCorner(spinner, 0.5)
	spinner.Parent = face

	local dim = Instance.new("Frame")
	dim.Name = "Dim"
	dim.Size = UDim2.fromScale(1, 1)
	dim.BackgroundColor3 = Color3.new(0, 0, 0)
	dim.BackgroundTransparency = 0.5
	dim.BorderSizePixel = 0
	dim.ZIndex = 3
	dim.Visible = false
	addCorner(dim, CORNER)
	dim.Parent = face

	return { root = root, face = face, stroke = stroke, dim = dim, scale = scale }
end

-- Points d'une seule moitié, sur fond transparent (face d'un domino 3D, dans une SurfaceGui carrée).
function DominoTile.createPips(value: number): Frame
	local holder = Instance.new("Frame")
	holder.Name = `Pips{value}`
	holder.BackgroundTransparency = 1
	holder.Size = UDim2.fromScale(1, 1)
	drawHalf(holder, value, UDim2.fromScale(0, 0), UDim2.fromScale(1, 1), false)
	return holder
end

-- Dos d'un domino (mains des adversaires).
function DominoTile.createBack(): Frame
	local back = Instance.new("Frame")
	back.Name = "Back"
	back.BackgroundColor3 = Color3.new(1, 1, 1)
	back.BorderSizePixel = 0
	addCorner(back, 0.18)
	addGradient(back, BACK_TOP, BACK_BOTTOM)
	local stroke = Instance.new("UIStroke")
	stroke.Color = BACK_BORDER
	stroke.Thickness = 1
	stroke.Parent = back
	return back
end

return DominoTile
