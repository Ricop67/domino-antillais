--!strict
-- Casse de table (coup final réussi) : éclair, éclat blanc, onde de choc, plateau qui éclate en morceaux,
-- dominos projetés, échardes et poussière. Purement visuel, côté client ; tout est réparé ensuite
-- (restore), pour la partie suivante. Pièces libres seulement pendant l'animation (téléphones modestes).

local TweenService = game:GetService("TweenService")

local LIGHTNING = Color3.fromRGB(205, 225, 255)
local SHOCKWAVE = Color3.fromRGB(255, 214, 140)
local DUST = ColorSequence.new(Color3.fromRGB(170, 140, 110), Color3.fromRGB(120, 100, 84))
local GRID_X, GRID_Z = 4, 2 -- morceaux du plateau
local SPLINTERS = 16
local BOLT_POINTS = 8

export type At = (x: number, y: number, z: number) -> CFrame

export type Rect = { x: number, z: number, width: number, depth: number } -- centre et taille (repère de la table)

export type Params = {
	folder: Instance,
	screenGui: ScreenGui,
	at: At,
	tableSize: Vector3, -- bois : largeur, épaisseur, profondeur
	wood: Color3,
	cloth: Color3, -- couleur de fond de la nappe
	mat: Color3,
	matRect: Rect,
	hidden: { BasePart }, -- plateau, nappe, tapis : cachés et remplacés par les morceaux
	dropped: { BasePart }, -- pieds, pans de nappe : libérés puis remis en place
	thrown: { BasePart }, -- dominos (chaîne et debout) : projetés, détruits à la réparation
}

local TableBreak3D = {}

local function piece(parent: Instance, size: Vector3, cframe: CFrame, color: Color3, material: Enum.Material): Part
	local part = Instance.new("Part")
	part.Size = size
	part.CFrame = cframe
	part.Color = color
	part.Material = material
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.Parent = parent
	return part
end

local function throw(part: BasePart, from: Vector3, random: Random, strength: number)
	local away = part.Position - from
	local flat = Vector3.new(away.X, 0, away.Z)
	local direction = if flat.Magnitude > 0.01 then flat.Unit else Vector3.new(random:NextNumber(-1, 1), 0, 1).Unit
	part.Anchored = false
	part.CanCollide = true
	part.AssemblyLinearVelocity = direction * random:NextNumber(6, 14) * strength
		+ Vector3.new(0, random:NextNumber(14, 26) * strength, 0)
	part.AssemblyAngularVelocity =
		Vector3.new(random:NextNumber(-12, 12), random:NextNumber(-12, 12), random:NextNumber(-12, 12))
end

-- Éclair en zigzag tombant du ciel sur le centre de la table.
local function lightning(effects: Folder, at: At, random: Random)
	local previous = at(random:NextNumber(-4, 4), 34, random:NextNumber(-6, -2)).Position
	local target = at(0, 0.3, 0).Position
	for index = 1, BOLT_POINTS do
		local t = index / BOLT_POINTS
		local point = previous:Lerp(target, 1 / (BOLT_POINTS - index + 1))
		if index < BOLT_POINTS then
			point += Vector3.new(random:NextNumber(-1.6, 1.6), 0, random:NextNumber(-1.6, 1.6)) * (1 - t)
		end
		local length = (point - previous).Magnitude
		local segment = piece(
			effects,
			Vector3.new(0.28, 0.28, length),
			CFrame.lookAt((previous + point) / 2, point),
			LIGHTNING,
			Enum.Material.Neon
		)
		TweenService:Create(segment, TweenInfo.new(0.45), { Transparency = 1 }):Play()
		previous = point
	end
	local flash = piece(effects, Vector3.one, CFrame.new(target + Vector3.new(0, 2, 0)), LIGHTNING, Enum.Material.Neon)
	flash.Transparency = 1
	local light = Instance.new("PointLight")
	light.Color = LIGHTNING
	light.Range = 40
	light.Brightness = 8
	light.Parent = flash
	TweenService:Create(light, TweenInfo.new(0.6), { Brightness = 0 }):Play()
end

local function screenFlash(screenGui: ScreenGui): Frame
	local frame = Instance.new("Frame")
	frame.Name = "BreakFlash"
	frame.Size = UDim2.fromScale(1, 1)
	frame.BackgroundColor3 = Color3.new(1, 1, 1)
	frame.BackgroundTransparency = 0.1
	frame.BorderSizePixel = 0
	frame.ZIndex = 50
	frame.Parent = screenGui
	TweenService:Create(frame, TweenInfo.new(0.6, Enum.EasingStyle.Quad), { BackgroundTransparency = 1 }):Play()
	return frame
end

local function shockwave(effects: Folder, at: At)
	local ring = piece(
		effects,
		Vector3.new(0.1, 2, 2),
		at(0, 0.2, 0) * CFrame.Angles(0, 0, math.rad(90)),
		SHOCKWAVE,
		Enum.Material.Neon
	)
	ring.Shape = Enum.PartType.Cylinder
	ring.Transparency = 0.2
	TweenService
		:Create(ring, TweenInfo.new(0.7, Enum.EasingStyle.Quad), { Size = Vector3.new(0.1, 34, 34), Transparency = 1 })
		:Play()
end

local function dust(effects: Folder, at: At)
	local emitterPart = piece(effects, Vector3.one, at(0, 0.5, 0), Color3.new(), Enum.Material.SmoothPlastic)
	emitterPart.Transparency = 1
	local emitter = Instance.new("ParticleEmitter")
	emitter.Color = DUST
	emitter.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1.5), NumberSequenceKeypoint.new(1, 4.5) })
	emitter.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.3), NumberSequenceKeypoint.new(1, 1) })
	emitter.Lifetime = NumberRange.new(1.2, 2.2)
	emitter.Speed = NumberRange.new(6, 14)
	emitter.SpreadAngle = Vector2.new(180, 180)
	emitter.Drag = 3
	emitter.Rate = 0
	emitter.Parent = emitterPart
	emitter:Emit(60)
end

-- Morceaux du plateau, chacun avec sa nappe (et le tapis s'il passe dessous), soudés ensemble.
local function fragments(effects: Folder, params: Params, random: Random): { BasePart }
	local size = params.tableSize
	local cellX, cellZ = size.X / GRID_X, size.Z / GRID_Z
	local mat = params.matRect
	local list: { BasePart } = {}
	for ix = 1, GRID_X do
		for iz = 1, GRID_Z do
			local x = -size.X / 2 + (ix - 0.5) * cellX
			local z = -size.Z / 2 + (iz - 0.5) * cellZ
			local wood = piece(
				effects,
				Vector3.new(cellX * 0.97, size.Y, cellZ * 0.97),
				params.at(x, -size.Y / 2, z),
				params.wood,
				Enum.Material.Wood
			)
			local cloth = piece(
				effects,
				Vector3.new(cellX * 0.97, 0.05, cellZ * 0.97),
				params.at(x, 0.025, z),
				params.cloth,
				Enum.Material.Fabric
			)
			local weld = Instance.new("WeldConstraint")
			weld.Part0 = wood
			weld.Part1 = cloth
			weld.Parent = cloth
			-- part du tapis de jeu au-dessus de ce morceau
			local minX = math.max(x - cellX / 2, mat.x - mat.width / 2)
			local maxX = math.min(x + cellX / 2, mat.x + mat.width / 2)
			local minZ = math.max(z - cellZ / 2, mat.z - mat.depth / 2)
			local maxZ = math.min(z + cellZ / 2, mat.z + mat.depth / 2)
			if maxX - minX > 0.05 and maxZ - minZ > 0.05 then
				local matPiece = piece(
					effects,
					Vector3.new(maxX - minX, 0.03, maxZ - minZ),
					params.at((minX + maxX) / 2, 0.065, (minZ + maxZ) / 2),
					params.mat,
					Enum.Material.Fabric
				)
				local matWeld = Instance.new("WeldConstraint")
				matWeld.Part0 = wood
				matWeld.Part1 = matPiece
				matWeld.Parent = matPiece
				matPiece.Anchored = false
			end
			cloth.Anchored = false
			table.insert(list, wood)
		end
	end
	for _ = 1, SPLINTERS do
		local splinter = piece(
			effects,
			Vector3.new(0.12, 0.12, random:NextNumber(0.5, 1.1)),
			params.at(random:NextNumber(-2, 2), 0.1, random:NextNumber(-1, 1))
				* CFrame.Angles(random:NextNumber(0, 3), random:NextNumber(0, 3), 0),
			params.wood,
			Enum.Material.Wood
		)
		table.insert(list, splinter)
	end
	return list
end

type Saved = { part: BasePart, cframe: CFrame, transparency: number, anchored: boolean, canCollide: boolean }

-- Lance la casse ; renvoie la fonction qui répare la table (et nettoie tous les débris).
function TableBreak3D.run(params: Params): () -> ()
	local random = Random.new()
	local effects = Instance.new("Folder")
	effects.Name = "TableBreak"
	effects.Parent = params.folder
	local center = params.at(0, 0, 0).Position

	local saved: { Saved } = {}
	local function save(part: BasePart)
		table.insert(saved, {
			part = part,
			cframe = part.CFrame,
			transparency = part.Transparency,
			anchored = part.Anchored,
			canCollide = part.CanCollide,
		})
	end
	local hiddenGuis: { SurfaceGui } = {}

	lightning(effects, params.at, random)
	local flash = screenFlash(params.screenGui)
	shockwave(effects, params.at)
	dust(effects, params.at)

	for _, part in params.hidden do
		save(part)
		part.Transparency = 1
		for _, child in part:GetChildren() do
			if child:IsA("SurfaceGui") and child.Enabled then
				child.Enabled = false
				table.insert(hiddenGuis, child)
			end
		end
	end
	for _, part in fragments(effects, params, random) do
		throw(part, center, random, 1)
	end
	for _, part in params.dropped do
		save(part)
		throw(part, center, random, 0.35)
	end
	for _, part in params.thrown do
		part.Parent = effects -- détruit avec les débris
		throw(part, center, random, 1.2)
	end

	return function()
		flash:Destroy()
		effects:Destroy()
		for _, entry in saved do
			local part = entry.part
			if part.Parent then
				part.Anchored = entry.anchored
				part.CanCollide = entry.canCollide
				part.AssemblyLinearVelocity = Vector3.zero
				part.AssemblyAngularVelocity = Vector3.zero
				part.CFrame = entry.cframe
				part.Transparency = entry.transparency
			end
		end
		for _, gui in hiddenGuis do
			gui.Enabled = true
		end
	end
end

return TableBreak3D
