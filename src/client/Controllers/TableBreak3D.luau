--!strict
-- Casse de la table au coup final, selon le style du coup final (FinisherCatalog.BreakStyle) :
-- grid (morceaux), halves (deux moitiés), petals (fleur qui s'ouvre), star (éclats en étoile),
-- launch / sink / vacuum (la table devient un seul bloc que le script du coup final emporte),
-- confetti (la table disparaît en confettis). Les effets d'écran (flash, onomatopée) sont dans FinisherEngine.
-- Tout est réparé ensuite, en douceur (reconstruction visible). Pièces libres seulement le temps de l'animation.

local TweenService = game:GetService("TweenService")

local VfxConfig = require(script.Parent.VfxConfig)

local DUST = ColorSequence.new(Color3.fromRGB(170, 140, 110), Color3.fromRGB(120, 100, 84))
local CONFETTI = ColorSequence.new({
	ColorSequenceKeypoint.new(0, Color3.fromRGB(230, 40, 40)),
	ColorSequenceKeypoint.new(0.33, Color3.fromRGB(250, 200, 40)),
	ColorSequenceKeypoint.new(0.66, Color3.fromRGB(30, 150, 70)),
	ColorSequenceKeypoint.new(1, Color3.fromRGB(240, 240, 240)),
})
local SPLINTERS = 14
local REBUILD_SECONDS = 1.2

export type At = (x: number, y: number, z: number) -> CFrame

export type Rect = { x: number, z: number, width: number, depth: number } -- centre et taille (repère de la table)

export type Style = "grid" | "halves" | "petals" | "star" | "launch" | "sink" | "confetti" | "vacuum" | "explode"

export type Params = {
	style: Style,
	folder: Instance,
	at: At,
	tableSize: Vector3, -- bois : largeur, épaisseur, profondeur
	wood: Color3,
	cloth: Color3, -- couleur de fond de la nappe
	mat: Color3,
	matRect: Rect,
	hidden: { BasePart }, -- plateau, nappe, tapis : cachés et remplacés
	dropped: { BasePart }, -- pieds, pans de nappe : libérés (ou cachés) puis remis en place
	thrown: { BasePart }, -- dominos (chaîne et debout) : projetés ou emportés, détruits à la réparation
}

-- restore(animated) : remet la table ; proxy : la table d'un seul bloc (launch, sink, vacuum).
export type Broken = {
	restore: (animated: boolean) -> (),
	proxy: Model?,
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

local function weld(root: BasePart, part: BasePart)
	local constraint = Instance.new("WeldConstraint")
	constraint.Part0 = root
	constraint.Part1 = part
	constraint.Parent = part
	part.Anchored = false
end

-- Lance une pièce (et ce qui lui est soudé) : vers l'extérieur, vers le haut, en tournant.
local function throw(part: BasePart, from: Vector3, random: Random, outward: number, upward: number)
	local away = part.Position - from
	local flat = Vector3.new(away.X, 0, away.Z)
	local direction = if flat.Magnitude > 0.01 then flat.Unit else Vector3.new(random:NextNumber(-1, 1), 0, 1).Unit
	part.Anchored = false
	part.CanCollide = true
	part.AssemblyLinearVelocity = direction * random:NextNumber(0.6, 1.2) * outward
		+ Vector3.new(0, random:NextNumber(0.7, 1.2) * upward, 0)
	part.AssemblyAngularVelocity =
		Vector3.new(random:NextNumber(-12, 12), random:NextNumber(-12, 12), random:NextNumber(-12, 12))
end

local function dust(effects: Instance, at: At, amount: number)
	local holder = piece(effects, Vector3.one, at(0, 0.5, 0), Color3.new(), Enum.Material.SmoothPlastic)
	holder.Transparency = 1
	local emitter = Instance.new("ParticleEmitter")
	emitter.Color = DUST
	emitter.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1.5), NumberSequenceKeypoint.new(1, 4.5) })
	emitter.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.3), NumberSequenceKeypoint.new(1, 1) })
	emitter.Lifetime = NumberRange.new(1.2, 2.2)
	emitter.Speed = NumberRange.new(6, 14)
	emitter.SpreadAngle = Vector2.new(180, 180)
	emitter.Drag = 3
	emitter.Rate = 0
	local smoke = VfxConfig.get("smoke")
	if smoke then
		emitter.Texture = smoke
		emitter.FlipbookLayout = Enum.ParticleFlipbookLayout.Grid4x4
		emitter.FlipbookMode = Enum.ParticleFlipbookMode.OneShot
		emitter.Transparency = NumberSequence.new(0)
		emitter.Rotation = NumberRange.new(0, 360)
	end
	emitter.Parent = holder
	emitter:Emit(amount)
end

local function confetti(effects: Instance, at: At, amount: number)
	local holder = piece(effects, Vector3.new(6, 0.5, 4), at(0, 0.5, 0), Color3.new(), Enum.Material.SmoothPlastic)
	holder.Transparency = 1
	local emitter = Instance.new("ParticleEmitter")
	emitter.Color = CONFETTI
	emitter.Size = NumberSequence.new(0.25)
	emitter.Lifetime = NumberRange.new(2, 3.2)
	emitter.Speed = NumberRange.new(14, 26)
	emitter.SpreadAngle = Vector2.new(50, 50)
	emitter.Acceleration = Vector3.new(0, -14, 0)
	emitter.Drag = 1.5
	emitter.RotSpeed = NumberRange.new(-300, 300)
	emitter.Rotation = NumberRange.new(0, 360)
	emitter.EmissionDirection = Enum.NormalId.Top
	emitter.Rate = 0
	local texture = VfxConfig.get("confetti")
	if texture then
		emitter.Texture = texture
	end
	emitter.Parent = holder
	emitter:Emit(amount)
end

-- Un morceau de plateau : bois + nappe (+ tapis s'il passe dessus), soudés au bois.
local function slab(effects: Instance, params: Params, minX: number, maxX: number, minZ: number, maxZ: number): Part
	local size = params.tableSize
	local x, z = (minX + maxX) / 2, (minZ + maxZ) / 2
	local width, depth = (maxX - minX) * 0.98, (maxZ - minZ) * 0.98
	local wood =
		piece(effects, Vector3.new(width, size.Y, depth), params.at(x, -size.Y / 2, z), params.wood, Enum.Material.Wood)
	local cloth =
		piece(effects, Vector3.new(width, 0.05, depth), params.at(x, 0.025, z), params.cloth, Enum.Material.Fabric)
	weld(wood, cloth)
	local mat = params.matRect
	local mMinX, mMaxX = math.max(minX, mat.x - mat.width / 2), math.min(maxX, mat.x + mat.width / 2)
	local mMinZ, mMaxZ = math.max(minZ, mat.z - mat.depth / 2), math.min(maxZ, mat.z + mat.depth / 2)
	if mMaxX - mMinX > 0.05 and mMaxZ - mMinZ > 0.05 then
		local matPiece = piece(
			effects,
			Vector3.new(mMaxX - mMinX, 0.03, mMaxZ - mMinZ),
			params.at((mMinX + mMaxX) / 2, 0.065, (mMinZ + mMaxZ) / 2),
			params.mat,
			Enum.Material.Fabric
		)
		weld(wood, matPiece)
	end
	wood.Anchored = true
	return wood
end

local function grid(effects: Instance, params: Params, columns: number, rows: number): { Part }
	local size = params.tableSize
	local list: { Part } = {}
	for ix = 1, columns do
		for iz = 1, rows do
			local minX = -size.X / 2 + (ix - 1) * size.X / columns
			local minZ = -size.Z / 2 + (iz - 1) * size.Z / rows
			table.insert(list, slab(effects, params, minX, minX + size.X / columns, minZ, minZ + size.Z / rows))
		end
	end
	return list
end

local function splinters(effects: Instance, params: Params, random: Random, center: Vector3)
	for _ = 1, SPLINTERS do
		local splinter = piece(
			effects,
			Vector3.new(0.12, 0.12, random:NextNumber(0.5, 1.1)),
			params.at(random:NextNumber(-2, 2), 0.1, random:NextNumber(-1, 1))
				* CFrame.Angles(random:NextNumber(0, 3), random:NextNumber(0, 3), 0),
			params.wood,
			Enum.Material.Wood
		)
		throw(splinter, center, random, 12, 20)
	end
end

-- Table d'un seul bloc (copie du plateau, de la nappe, du tapis et des dominos), ancrée : le script l'emporte.
local function proxyOf(effects: Instance, params: Params): Model
	local model = Instance.new("Model")
	model.Name = "FlyingTable"
	local size = params.tableSize
	local root = slab(model, params, -size.X / 2, size.X / 2, -size.Z / 2, size.Z / 2)
	root.Name = "Root"
	for _, part in model:GetChildren() do
		if part:IsA("BasePart") then
			part.Anchored = true
		end
	end
	for _, domino in params.thrown do
		domino.Anchored = true
		domino.Parent = model
	end
	model.PrimaryPart = root
	model.Parent = effects
	return model
end

-- Casse la table ; renvoie la réparation (et le bloc de table pour les styles qui l'emportent).
function TableBreak3D.run(params: Params): Broken
	local random = Random.new()
	local effects = Instance.new("Folder")
	effects.Name = "TableBreak"
	effects.Parent = params.folder
	local center = params.at(0, 0, 0).Position

	type Saved = { part: BasePart, cframe: CFrame, transparency: number, anchored: boolean, canCollide: boolean }
	local saved: { Saved } = {}
	local hiddenGuis: { SurfaceGui } = {}
	local function save(part: BasePart)
		table.insert(saved, {
			part = part,
			cframe = part.CFrame,
			transparency = part.Transparency,
			anchored = part.Anchored,
			canCollide = part.CanCollide,
		})
	end
	local function hide(part: BasePart)
		save(part)
		part.Transparency = 1
		for _, child in part:GetChildren() do
			if child:IsA("SurfaceGui") and child.Enabled then
				child.Enabled = false
				table.insert(hiddenGuis, child)
			end
		end
	end

	for _, part in params.hidden do
		hide(part)
	end

	local style = params.style
	local proxy: Model? = nil
	if style == "launch" or style == "sink" or style == "vacuum" then
		proxy = proxyOf(effects, params)
		for _, part in params.dropped do
			if part.Name ~= "Leg" then
				hide(part) -- rebord, supports, cahier : partis avec le plateau ; les pieds restent
			end
		end
	elseif style == "confetti" then
		for _, part in params.dropped do
			hide(part)
		end
		confetti(effects, params.at, 160)
		for _, domino in params.thrown do
			domino.Parent = effects
			throw(domino, center, random, 6, 26)
		end
	else
		local fragments: { Part }
		local outward, upward = 10, 20
		if style == "halves" then
			fragments = grid(effects, params, 2, 1)
			outward, upward = 9, 9
		elseif style == "explode" then
			-- plongeon : tout part vers le haut et l'extérieur, beaucoup plus fort
			fragments = grid(effects, params, 4, 2)
			outward, upward = 24, 32
		elseif style == "star" then
			fragments = grid(effects, params, 3, 2)
			outward, upward = 22, 8
		else -- grid et petals : 8 morceaux
			fragments = grid(effects, params, 4, 2)
		end
		if style == "petals" then
			-- les pétales basculent vers le haut sur leur bord extérieur, puis retombent
			for _, fragment in fragments do
				local away = fragment.Position - center
				local outwardDir = Vector3.new(away.X, 0, away.Z).Unit
				local hinge = fragment.Position + outwardDir * (math.max(fragment.Size.X, fragment.Size.Z) / 2)
				local axis = outwardDir:Cross(Vector3.yAxis)
				local value = Instance.new("NumberValue")
				value.Parent = effects
				local start = fragment.CFrame
				value.Changed:Connect(function(angle: number)
					local turn = CFrame.fromAxisAngle(axis, math.rad(-angle))
					fragment.CFrame = CFrame.new(hinge) * turn * (CFrame.new(-hinge) * start)
				end)
				TweenService:Create(value, TweenInfo.new(0.9, Enum.EasingStyle.Back), { Value = 70 }):Play()
				task.delay(1.1, function()
					if fragment.Parent then
						throw(fragment, center, random, 4, 4)
					end
				end)
			end
			-- dominos en suspension, puis pluie
			for _, domino in params.thrown do
				domino.Parent = effects
				domino.Anchored = true
				local up = domino.CFrame + Vector3.new(0, random:NextNumber(2, 3.5), 0)
				TweenService:Create(domino, TweenInfo.new(0.5, Enum.EasingStyle.Quad), { CFrame = up }):Play()
				task.delay(1.2 + random:NextNumber(0, 0.4), function()
					if domino.Parent then
						throw(domino, center, random, 3, 2)
					end
				end)
			end
		else
			for _, fragment in fragments do
				throw(fragment, center, random, outward, upward)
			end
			local explode = style == "explode"
			for _, domino in params.thrown do
				domino.Parent = effects
				local spread = if explode then 20 elseif style == "star" then 18 else 12
				throw(domino, center, random, spread, if explode then 42 else 24)
			end
		end
		for _, part in params.dropped do
			save(part)
			if style == "explode" then
				throw(part, center, random, 10, 14) -- pieds et pans arrachés
			else
				throw(part, center, random, 3, 5)
			end
		end
		splinters(effects, params, random, center)
		if style == "explode" then
			splinters(effects, params, random, center) -- deux fois plus d'éclats
		end
		dust(effects, params.at, if style == "halves" then 40 elseif style == "explode" then 120 else 60)
	end

	local restored = false
	local function restore(animated: boolean)
		if restored then
			return
		end
		restored = true
		for _, entry in saved do
			local part = entry.part
			if part.Parent then
				part.Anchored = entry.anchored
				part.CanCollide = entry.canCollide
				part.AssemblyLinearVelocity = Vector3.zero
				part.AssemblyAngularVelocity = Vector3.zero
				part.CFrame = entry.cframe
				if animated then
					-- reconstruction visible : la table réapparaît en douceur
					part.Transparency = 1
					TweenService:Create(part, TweenInfo.new(REBUILD_SECONDS), { Transparency = entry.transparency })
						:Play()
				else
					part.Transparency = entry.transparency
				end
			end
		end
		for _, gui in hiddenGuis do
			gui.Enabled = true
		end
		if animated then
			for _, descendant in effects:GetDescendants() do
				if descendant:IsA("BasePart") then
					TweenService:Create(descendant, TweenInfo.new(REBUILD_SECONDS * 0.6), { Transparency = 1 }):Play()
				end
			end
			task.delay(REBUILD_SECONDS, function()
				effects:Destroy()
			end)
		else
			effects:Destroy()
		end
	end

	return { restore = restore, proxy = proxy }
end

return TableBreak3D
