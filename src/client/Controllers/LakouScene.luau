--!strict
-- Décor « lakou le soir » autour de la table 3D : cour en terre battue et dalles, case créole en bois
-- (volets, fenêtres éclairées, toit de tôle), guirlande d'ampoules chaudes, cocotiers et bananiers,
-- lumière du soir. Construit par code (aucun modèle ni image), côté client seulement.
-- Peu de pièces et 3 lumières au plus : pensé pour les téléphones d'entrée de gamme.

local Lighting = game:GetService("Lighting")

export type At = (x: number, y: number, z: number) -> CFrame

export type Lakou = {
	destroy: () -> (), -- rend la lumière d'avant (le salon)
}

local LakouScene = {}

local EARTH = Color3.fromRGB(112, 82, 58)
local FLAGSTONE = Color3.fromRGB(156, 144, 126)
local WALL = Color3.fromRGB(86, 168, 176) -- case turquoise
local TRIM = Color3.fromRGB(244, 238, 222)
local SHUTTER = Color3.fromRGB(240, 186, 48)
local DOOR = Color3.fromRGB(168, 58, 40)
local ROOF = Color3.fromRGB(150, 54, 40)
local STONE = Color3.fromRGB(120, 112, 100)
local WINDOW_GLOW = Color3.fromRGB(255, 184, 110)
local POST = Color3.fromRGB(84, 56, 36)
local WIRE = Color3.fromRGB(30, 26, 22)
local BULB = Color3.fromRGB(255, 206, 140)
local TRUNK = Color3.fromRGB(110, 84, 60)
local PALM_LEAF = Color3.fromRGB(46, 118, 52)
local BANANA_LEAF = Color3.fromRGB(78, 152, 62)
local BANANA_TRUNK = Color3.fromRGB(96, 120, 60)
local COCONUT = Color3.fromRGB(92, 64, 36)

local BULBS_PER_STRING = 9
local SAG = 0.9

local function newPart(
	parent: Instance,
	name: string,
	size: Vector3,
	cframe: CFrame,
	color: Color3,
	material: Enum.Material
): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.Size = size
	part.CFrame = cframe
	part.Color = color
	part.Material = material
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.Parent = parent
	return part
end

local function addLight(part: BasePart, range: number, brightness: number)
	local light = Instance.new("PointLight")
	light.Color = BULB
	light.Range = range
	light.Brightness = brightness
	light.Shadows = false
	light.Parent = part
end

-- Case créole au fond de la cour (derrière le joueur d'en face).
local function house(folder: Instance, at: At, floorY: number)
	local z = -13.5
	local width, height = 24, 7.5
	newPart(
		folder,
		"Foundation",
		Vector3.new(width + 0.4, 0.8, 1.2),
		at(0, floorY + 0.4, z),
		STONE,
		Enum.Material.Cobblestone
	)
	newPart(
		folder,
		"Wall",
		Vector3.new(width, height, 0.6),
		at(0, floorY + 0.8 + height / 2, z),
		WALL,
		Enum.Material.WoodPlanks
	)
	-- toit de tôle en pente, débordant vers la cour, avec sa planche de rive blanche
	local roofY = floorY + 0.8 + height
	newPart(
		folder,
		"Roof",
		Vector3.new(width + 2, 0.25, 6),
		at(0, roofY + 0.9, z + 1.2) * CFrame.Angles(math.rad(-20), 0, 0),
		ROOF,
		Enum.Material.CorrodedMetal
	)
	newPart(
		folder,
		"Fascia",
		Vector3.new(width + 2, 0.35, 0.15),
		at(0, roofY - 0.05, z + 4.0),
		TRIM,
		Enum.Material.SmoothPlastic
	)
	local front = z + 0.32
	-- porte au milieu
	newPart(
		folder,
		"DoorFrame",
		Vector3.new(2.9, 5.3, 0.1),
		at(0, floorY + 0.8 + 2.65, front),
		TRIM,
		Enum.Material.SmoothPlastic
	)
	newPart(
		folder,
		"Door",
		Vector3.new(2.4, 5, 0.12),
		at(0, floorY + 0.8 + 2.5, front + 0.03),
		DOOR,
		Enum.Material.Wood
	)
	-- deux fenêtres éclairées, volets ouverts
	for _, x in { -6.5, 6.5 } do
		local y = floorY + 0.8 + 4
		newPart(folder, "WindowFrame", Vector3.new(3, 3, 0.1), at(x, y, front), TRIM, Enum.Material.SmoothPlastic)
		local glow = newPart(
			folder,
			"WindowGlow",
			Vector3.new(2.5, 2.5, 0.12),
			at(x, y, front + 0.02),
			WINDOW_GLOW,
			Enum.Material.Neon
		)
		glow.Transparency = 0.15
		for _, side in { -1, 1 } do
			newPart(
				folder,
				"Shutter",
				Vector3.new(1.4, 2.8, 0.12),
				at(x + side * 2.25, y, front + 0.12),
				SHUTTER,
				Enum.Material.WoodPlanks
			)
		end
	end
end

-- Guirlande entre deux points : ampoules sur un fil qui pend un peu, éclairage par deux ampoules seulement.
local function lightString(folder: Instance, at: At, from: Vector3, to: Vector3, lit: boolean)
	local previous: Vector3? = nil
	for index = 0, BULBS_PER_STRING do
		local t = index / BULBS_PER_STRING
		local point = from:Lerp(to, t) - Vector3.new(0, SAG * 4 * t * (1 - t), 0)
		if index > 0 and index < BULBS_PER_STRING then
			local bulb = newPart(
				folder,
				"Bulb",
				Vector3.new(0.28, 0.28, 0.28),
				at(point.X, point.Y - 0.18, point.Z),
				BULB,
				Enum.Material.Neon
			)
			bulb.Shape = Enum.PartType.Ball
			bulb.CastShadow = false
			if lit and (index == 3 or index == BULBS_PER_STRING - 3) then
				addLight(bulb, 14, 0.9)
			end
		end
		if previous then
			local middle = (previous + point) / 2
			local length = (point - previous).Magnitude
			local wire = newPart(
				folder,
				"Wire",
				Vector3.new(0.04, 0.04, length),
				at(middle.X, middle.Y, middle.Z) * CFrame.lookAt(Vector3.zero, point - previous).Rotation,
				WIRE,
				Enum.Material.SmoothPlastic
			)
			wire.CastShadow = false
		end
		previous = point
	end
end

local function post(folder: Instance, at: At, floorY: number, x: number, z: number, height: number): Vector3
	newPart(folder, "Post", Vector3.new(0.35, height, 0.35), at(x, floorY + height / 2, z), POST, Enum.Material.Wood)
	return Vector3.new(x, floorY + height - 0.2, z)
end

-- Cocotier : tronc légèrement penché en segments, couronne de palmes retombantes, noix de coco.
local function palm(folder: Instance, at: At, floorY: number, x: number, z: number, lean: number)
	local segments, segmentHeight = 6, 2.2
	local top = Vector3.new(x, floorY, z)
	for index = 1, segments do
		local offset = lean * (index / segments) ^ 2
		local center = Vector3.new(x + offset, floorY + (index - 0.5) * segmentHeight, z)
		local trunk = newPart(
			folder,
			"PalmTrunk",
			Vector3.new(segmentHeight + 0.1, 0.75 - index * 0.04, 0.75 - index * 0.04),
			at(center.X, center.Y, center.Z) * CFrame.Angles(0, 0, math.rad(90 - lean * 4)),
			TRUNK,
			Enum.Material.Wood
		)
		trunk.Shape = Enum.PartType.Cylinder
		top = Vector3.new(x + lean, floorY + segments * segmentHeight, z)
	end
	for index = 1, 8 do
		local heading = index / 8 * math.pi * 2
		local leaf = newPart(
			folder,
			"PalmLeaf",
			Vector3.new(0.9, 0.08, 4.6),
			at(top.X, top.Y, top.Z)
				* CFrame.Angles(0, heading, 0)
				* CFrame.Angles(math.rad(-25), 0, 0) -- palmes qui retombent
				* CFrame.new(0, 0, -2.1),
			PALM_LEAF,
			Enum.Material.Grass
		)
		leaf.CastShadow = false
	end
	for index = 1, 3 do
		local heading = index / 3 * math.pi * 2
		local nut = newPart(
			folder,
			"Coconut",
			Vector3.new(0.5, 0.5, 0.5),
			at(top.X + math.cos(heading) * 0.35, top.Y - 0.45, top.Z + math.sin(heading) * 0.35),
			COCONUT,
			Enum.Material.SmoothPlastic
		)
		nut.Shape = Enum.PartType.Ball
	end
end

-- Bananier : tronc court et vert, grandes feuilles larges dressées.
local function banana(folder: Instance, at: At, floorY: number, x: number, z: number)
	local height = 3.6
	local trunk = newPart(
		folder,
		"BananaTrunk",
		Vector3.new(height, 0.8, 0.8),
		at(x, floorY + height / 2, z) * CFrame.Angles(0, 0, math.rad(90)),
		BANANA_TRUNK,
		Enum.Material.Grass
	)
	trunk.Shape = Enum.PartType.Cylinder
	for index = 1, 6 do
		local heading = index / 6 * math.pi * 2 + 0.4
		local leaf = newPart(
			folder,
			"BananaLeaf",
			Vector3.new(1.6, 0.06, 4.2),
			at(x, floorY + height, z)
				* CFrame.Angles(0, heading, 0)
				* CFrame.Angles(math.rad(40 - (index % 2) * 18), 0, 0) -- feuilles dressées
				* CFrame.new(0, 0, -2),
			BANANA_LEAF,
			Enum.Material.Grass
		)
		leaf.CastShadow = false
	end
end

type LightingState = {
	ClockTime: number,
	Brightness: number,
	Ambient: Color3,
	OutdoorAmbient: Color3,
	ExposureCompensation: number,
}

-- at : CFrame dans le repère de la table ; floorY : dessus du sol dans ce repère.
function LakouScene.build(folder: Instance, at: At, floorY: number): Lakou
	local decor = Instance.new("Folder")
	decor.Name = "Lakou"
	decor.Parent = folder

	-- sol : terre battue, dalles sous la table
	-- solides : les morceaux de la table cassée retombent dessus
	local earth = newPart(decor, "Earth", Vector3.new(160, 1, 160), at(0, floorY - 0.5, 0), EARTH, Enum.Material.Ground)
	earth.CanCollide = true
	local flagstones =
		newPart(decor, "Flagstones", Vector3.new(22, 0.1, 17), at(0, floorY + 0.05, 0), FLAGSTONE, Enum.Material.Slate)
	flagstones.CanCollide = true

	house(decor, at, floorY)

	-- guirlande : poteaux aux coins de la cour, fils le long des côtés et du fond (jamais entre la caméra et la table)
	local backLeft = post(decor, at, floorY, -11, -8, 7)
	local backRight = post(decor, at, floorY, 11, -8, 7)
	local frontLeft = post(decor, at, floorY, -11, 9, 7)
	local frontRight = post(decor, at, floorY, 11, 9, 7)
	lightString(decor, at, backLeft, backRight, true)
	lightString(decor, at, backLeft, frontLeft, false)
	lightString(decor, at, backRight, frontRight, false)

	palm(decor, at, floorY, -16, -6, -1.6)
	palm(decor, at, floorY, 17, -2, 1.8)
	palm(decor, at, floorY, -18, 12, -1.2)
	banana(decor, at, floorY, -13.5, 3)
	banana(decor, at, floorY, 14, 6)
	banana(decor, at, floorY, 9, -11)

	-- lumière du soir (rendue en partant : le salon garde la sienne)
	local saved: LightingState = {
		ClockTime = Lighting.ClockTime,
		Brightness = Lighting.Brightness,
		Ambient = Lighting.Ambient,
		OutdoorAmbient = Lighting.OutdoorAmbient,
		ExposureCompensation = Lighting.ExposureCompensation,
	}
	Lighting.ClockTime = 18.9
	Lighting.Brightness = 1.4
	Lighting.Ambient = Color3.fromRGB(58, 44, 62)
	Lighting.OutdoorAmbient = Color3.fromRGB(112, 84, 116)
	Lighting.ExposureCompensation = 0
	local atmosphere: Atmosphere? = nil
	if Lighting:FindFirstChildOfClass("Atmosphere") == nil then
		local created = Instance.new("Atmosphere")
		created.Name = "LakouAtmosphere"
		created.Density = 0.32
		created.Offset = 0.1
		created.Color = Color3.fromRGB(198, 150, 170)
		created.Decay = Color3.fromRGB(92, 62, 110)
		created.Glare = 0.2
		created.Haze = 1.2
		created.Parent = Lighting
		atmosphere = created
	end

	return {
		destroy = function()
			Lighting.ClockTime = saved.ClockTime
			Lighting.Brightness = saved.Brightness
			Lighting.Ambient = saved.Ambient
			Lighting.OutdoorAmbient = saved.OutdoorAmbient
			Lighting.ExposureCompensation = saved.ExposureCompensation
			if atmosphere then
				atmosphere:Destroy()
			end
			decor:Destroy()
		end,
	}
end

return LakouScene
