--!strict
-- Avatars des bots (« tontons et tatas »), fabriqués une fois au démarrage du serveur :
-- Players:CreateHumanoidModelFromDescription n'existe que côté serveur. Le client les copie
-- pour les asseoir autour de sa table 3D. Couleurs du jeu, aucun article du catalogue ni marque.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local FOLDER_NAME = "BotAvatars"

type Preset = {
	skin: Color3,
	shirt: Color3,
	trousers: Color3,
	headwear: "hat" | "wrap",
	accent: Color3, -- ruban du chapeau ou foulard madras
}

local STRAW = Color3.fromRGB(222, 192, 128)
local RED = Color3.fromRGB(196, 28, 40)
local YELLOW = Color3.fromRGB(244, 196, 40)
local GREEN = Color3.fromRGB(18, 118, 62)

local PRESETS: { Preset } = {
	{
		skin = Color3.fromRGB(92, 56, 36),
		shirt = Color3.fromRGB(240, 236, 224),
		trousers = Color3.fromRGB(60, 54, 48),
		headwear = "hat",
		accent = Color3.fromRGB(30, 30, 30),
	},
	{
		skin = Color3.fromRGB(141, 85, 54),
		shirt = YELLOW,
		trousers = Color3.fromRGB(40, 48, 72),
		headwear = "wrap",
		accent = RED,
	},
	{
		skin = Color3.fromRGB(198, 134, 66),
		shirt = Color3.fromRGB(36, 104, 160),
		trousers = Color3.fromRGB(226, 218, 196),
		headwear = "hat",
		accent = RED,
	},
	{
		skin = Color3.fromRGB(66, 40, 28),
		shirt = RED,
		trousers = Color3.fromRGB(30, 30, 30),
		headwear = "wrap",
		accent = YELLOW,
	},
	{
		skin = Color3.fromRGB(120, 72, 44),
		shirt = GREEN,
		trousers = Color3.fromRGB(70, 60, 50),
		headwear = "hat",
		accent = GREEN,
	},
	{
		skin = Color3.fromRGB(224, 172, 120),
		shirt = Color3.fromRGB(236, 120, 24),
		trousers = Color3.fromRGB(46, 40, 60),
		headwear = "wrap",
		accent = GREEN,
	},
}

local BotAvatarService = {}

local function newHandle(size: Vector3, color: Color3, material: Enum.Material): Part
	local handle = Instance.new("Part")
	handle.Name = "Handle"
	handle.Size = size
	handle.Color = color
	handle.Material = material
	handle.CanCollide = false
	handle.CanQuery = false
	handle.CanTouch = false
	handle.Massless = true
	return handle
end

local function weldTo(handle: Part, part: Part, offset: CFrame)
	part.CFrame = handle.CFrame * offset
	local weld = Instance.new("WeldConstraint")
	weld.Part0 = handle
	weld.Part1 = part
	weld.Parent = part
	part.Parent = handle
end

-- Chapeau de paille à large bord (tontons) ou foulard madras noué (tatas), en quelques pièces.
local function headwear(preset: Preset): Accessory
	local accessory = Instance.new("Accessory")
	accessory.Name = if preset.headwear == "hat" then "StrawHat" else "HeadWrap"
	local attachment = Instance.new("Attachment")
	attachment.Name = "HatAttachment"
	local handle: Part
	if preset.headwear == "hat" then
		-- bord : disque plat ; calotte : petit cylindre ; ruban
		handle = newHandle(Vector3.new(0.12, 2.1, 2.1), STRAW, Enum.Material.Fabric)
		handle.Shape = Enum.PartType.Cylinder
		-- l'axe du cylindre (X de la pièce) pointe vers le haut ; le bord descend un peu sur la tête
		attachment.CFrame = CFrame.new(0.25, 0, 0) * CFrame.Angles(0, 0, math.rad(-90))
		local crown = newHandle(Vector3.new(0.5, 1.15, 1.15), STRAW, Enum.Material.Fabric)
		crown.Name = "Crown"
		crown.Shape = Enum.PartType.Cylinder
		weldTo(handle, crown, CFrame.new(0.3, 0, 0))
		local band = newHandle(Vector3.new(0.14, 1.2, 1.2), preset.accent, Enum.Material.Fabric)
		band.Name = "Band"
		band.Shape = Enum.PartType.Cylinder
		weldTo(handle, band, CFrame.new(0.13, 0, 0))
	else
		-- foulard : bloc arrondi autour du haut de la tête, nœud sur le devant
		handle = newHandle(Vector3.new(1.35, 0.75, 1.3), preset.accent, Enum.Material.Fabric)
		attachment.CFrame = CFrame.new(0, 0.15, 0.05) -- un peu sous le sommet du crâne
		local mesh = Instance.new("SpecialMesh")
		mesh.MeshType = Enum.MeshType.Sphere
		mesh.Parent = handle
		local knot = newHandle(Vector3.new(0.5, 0.4, 0.35), YELLOW, Enum.Material.Fabric)
		knot.Name = "Knot"
		weldTo(handle, knot, CFrame.new(0, 0.2, -0.55))
	end
	attachment.Parent = handle
	handle.Parent = accessory
	return accessory
end

local function build(preset: Preset, index: number): Model?
	local description = Instance.new("HumanoidDescription")
	description.HeadColor = preset.skin
	description.LeftArmColor = preset.skin
	description.RightArmColor = preset.skin
	description.TorsoColor = preset.shirt
	description.LeftLegColor = preset.trousers
	description.RightLegColor = preset.trousers
	local ok, model = pcall(function(): Model
		return Players:CreateHumanoidModelFromDescription(description, Enum.HumanoidRigType.R15)
	end)
	if not ok or model == nil then
		warn(`[BotAvatars] avatar {index} impossible : {model}`)
		return nil
	end
	model.Name = `Bot{index}`
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	if humanoid then
		humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
		pcall(function()
			humanoid:AddAccessory(headwear(preset))
		end)
	end
	for _, descendant in model:GetDescendants() do
		if descendant:IsA("BaseScript") then
			descendant:Destroy()
		end
	end
	return model
end

-- À appeler une fois au démarrage (en tâche de fond : la fabrication attend le chargement des corps).
function BotAvatarService.start()
	local folder = Instance.new("Folder")
	folder.Name = FOLDER_NAME
	for index, preset in PRESETS do
		local model = build(preset, index)
		if model then
			model.Parent = folder
		end
	end
	folder.Parent = ReplicatedStorage
end

return BotAvatarService
