--!strict
-- Tests de la mise en page 3D sous Lune : lune run tests/table3d
-- Chaîne sur le plateau (studs), dominos debout des adversaires, avatars assis, cadrage caméra,
-- caméra qu'on fait tourner, choix 2D/3D.

local process = require("@lune/process")
local ChainLayout = require("../src/client/Controllers/ChainLayout")
local CameraOrbit = require("../src/client/Controllers/CameraOrbit")
local ClientSettings = require("../src/client/Controllers/ClientSettings")
local DeviceProfile = require("../src/client/Controllers/DeviceProfile")
local TableLayout3D = require("../src/client/Controllers/TableLayout3D")
local Projection = require("./lib/Projection")
local RealChains = require("./lib/RealChains")

local TABLE = TableLayout3D.TABLE
local EPSILON = 0.001

local passed, failed = 0, 0

local function test(name: string, body: () -> ())
	local ok, err = pcall(body)
	if ok then
		passed += 1
		print(`  ok     {name}`)
	else
		failed += 1
		print(`  ÉCHEC  {name}\n         {err}`)
	end
end

local function expect(actual: any, expected: any, label: string)
	if actual ~= expected then
		error(`{label} : attendu {expected}, obtenu {actual}`, 2)
	end
end

local function near(actual: number, expected: number, label: string)
	if math.abs(actual - expected) > EPSILON then
		error(`{label} : attendu {expected}, obtenu {actual}`, 2)
	end
end

type Box = { minX: number, maxX: number, minZ: number, maxZ: number }

local function boxOf(x: number, z: number, sizeX: number, sizeZ: number): Box
	return { minX = x - sizeX / 2, maxX = x + sizeX / 2, minZ = z - sizeZ / 2, maxZ = z + sizeZ / 2 }
end

local function overlaps(a: Box, b: Box): boolean
	local overlapX = math.min(a.maxX, b.maxX) - math.max(a.minX, b.minX)
	local overlapZ = math.min(a.maxZ, b.maxZ) - math.max(a.minZ, b.minZ)
	return overlapX > EPSILON and overlapZ > EPSILON
end

local PLAY_AREA: Box = boxOf(0, 0, TABLE.playWidth, TABLE.playDepth)
local CLOTH: Box = boxOf(0, 0, TABLE.clothWidth, TABLE.clothDepth)

print("Chaîne sur le plateau")

local SAMPLES = RealChains.generate(2500)

test("ouverture seule : au centre du plateau, à plat", function()
	local chain3d = TableLayout3D.chain(ChainLayout.layout, { { tileId = 5, left = 2, right = 4 } }, 1)
	local tile = chain3d.tiles[1]
	near(tile.x, 0, "x")
	near(tile.z, 0, "z")
	near(tile.sizeX, 2 * chain3d.unit, "long côté sur X")
	near(tile.sizeZ, chain3d.unit, "petit côté sur Z")
	expect(tile.halves[1].value, 2, "moitié gauche")
	assert(tile.halves[1].x < tile.halves[2].x, "première moitié à gauche")
	assert(tile.thickness > 0, "épaisseur")
end)

test("même placement que la chaîne 2D, converti en studs", function()
	local pps = TableLayout3D.PIXELS_PER_STUD
	for index = 1, #SAMPLES, 25 do
		local sample = SAMPLES[index]
		local flat = ChainLayout.layout(sample.chain, sample.anchor, TABLE.playWidth * pps, TABLE.playDepth * pps)
		local chain3d = TableLayout3D.chain(ChainLayout.layout, sample.chain, sample.anchor)
		expect(#chain3d.tiles, #flat.tiles, "nombre de dominos")
		near(chain3d.unit, flat.unit / pps, "unité")
		for i, tile in chain3d.tiles do
			local laid = flat.tiles[i]
			near(tile.x, laid.x / pps - TABLE.playWidth / 2, "x")
			near(tile.z, laid.y / pps - TABLE.playDepth / 2, "z (le bas de l'écran vient vers moi)")
			near(tile.sizeX, laid.width / pps, "largeur")
			near(tile.sizeZ, laid.height / pps, "profondeur")
		end
	end
end)

test("2500 chaînes réelles : sur le plateau, sans chevauchement, raccords justes", function()
	local smallest = math.huge
	for _, sample in SAMPLES do
		local chain3d = TableLayout3D.chain(ChainLayout.layout, sample.chain, sample.anchor)
		assert(chain3d.fits, `chaîne de {#sample.chain} dominos trop grande pour le plateau`)
		smallest = math.min(smallest, chain3d.unit)
		local boxes: { Box } = {}
		for index, tile in chain3d.tiles do
			local placed = sample.chain[index]
			local box = boxOf(tile.x, tile.z, tile.sizeX, tile.sizeZ)
			assert(
				box.minX >= PLAY_AREA.minX - EPSILON
					and box.maxX <= PLAY_AREA.maxX + EPSILON
					and box.minZ >= PLAY_AREA.minZ - EPSILON
					and box.maxZ <= PLAY_AREA.maxZ + EPSILON,
				"domino hors du plateau"
			)
			local values = { tile.halves[1].value, tile.halves[2].value }
			assert(
				(values[1] == placed.left and values[2] == placed.right)
					or (values[1] == placed.right and values[2] == placed.left),
				"valeurs différentes du domino"
			)
			for other = 1, #boxes do
				assert(not overlaps(box, boxes[other]), `dominos {other} et {index} se chevauchent`)
			end
			table.insert(boxes, box)
		end
		-- raccords : la moitié la plus proche du voisin porte la valeur commune (centre pour un double)
		for i = 1, #sample.chain - 1 do
			local shared = sample.chain[i].right
			local function contacts(tile: TableLayout3D.Tile3D): { TableLayout3D.Half }
				if tile.halves[1].value == tile.halves[2].value then
					return { { x = tile.x, z = tile.z, value = tile.halves[1].value } }
				end
				return tile.halves
			end
			local best = math.huge
			local bestValues = { -1, -1 }
			for _, a in contacts(chain3d.tiles[i]) do
				for _, b in contacts(chain3d.tiles[i + 1]) do
					local distance = math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2)
					if distance < best then
						best = distance
						bestValues = { a.value, b.value }
					end
				end
			end
			assert(bestValues[1] == shared and bestValues[2] == shared, `raccord {i}-{i + 1} faux`)
			assert(best <= chain3d.unit * 1.75 + EPSILON, `dominos {i} et {i + 1} trop éloignés`)
		end
	end
	print(
		`         (plus petit domino sur le plateau : {string.format("%.2f", smallest * 2)} x {string.format(
			"%.2f",
			smallest
		)} studs)`
	)
end)

print("Adversaires autour de la table")

test("dominos debout : sur la nappe, hors de la zone de jeu, sans chevauchement", function()
	for _, position in { "left", "top", "right", "bottom" } :: { TableLayout3D.SeatPosition } do
		for count = 0, 7 do
			local row = TableLayout3D.seatRow(position, count)
			expect(#row, count, `nombre ({position})`)
			local boxes: { Box } = {}
			for index, tile in row do
				local box = boxOf(tile.x, tile.z, tile.sizeX, tile.sizeZ)
				assert(
					box.minX >= CLOTH.minX
						and box.maxX <= CLOTH.maxX
						and box.minZ >= CLOTH.minZ
						and box.maxZ <= CLOTH.maxZ,
					`hors de la nappe ({position}, {count})`
				)
				assert(not overlaps(box, PLAY_AREA), `sur la zone de jeu ({position}, {count})`)
				assert(tile.sizeY > math.max(tile.sizeX, tile.sizeZ), "le domino est debout")
				for other = 1, #boxes do
					assert(not overlaps(box, boxes[other]), `dominos {other} et {index} se chevauchent ({position})`)
				end
				table.insert(boxes, box)
			end
		end
	end
end)

test("chaque siège a son bord : gauche, en face, droite, moi en bas", function()
	local leftX = TableLayout3D.seatAnchor("left")
	local rightX = TableLayout3D.seatAnchor("right")
	local _, topZ = TableLayout3D.seatAnchor("top")
	local _, bottomZ = TableLayout3D.seatAnchor("bottom")
	assert(leftX < 0 and rightX > 0, "gauche et droite")
	assert(topZ < 0 and bottomZ > 0, "en face au fond, moi devant")
end)

print("Caméra")

-- formats d'écran en paysage : tablette 4:3, 3:2, 16:9, téléphones 19.5:9 et 20:9
local ASPECTS = { 4 / 3, 3 / 2, 16 / 9, 19.5 / 9, 20 / 9 }
local FOV = 70

local function screenBox(aspect: number, width: number, depth: number): (number, number, number, number)
	local plan = TableLayout3D.camera(aspect, FOV)
	local minX, maxX, minY, maxY = math.huge, -math.huge, math.huge, -math.huge
	for _, x in { -width / 2, width / 2 } do
		for _, z in { -depth / 2, depth / 2 } do
			local sx, sy, depthFromEye = Projection.project(plan.eye, plan.target, aspect, FOV, { x = x, y = 0, z = z })
			assert(depthFromEye > 0, "coin de table derrière la caméra")
			minX, maxX = math.min(minX, sx), math.max(maxX, sx)
			minY, maxY = math.min(minY, sy), math.max(maxY, sy)
		end
	end
	return minX, maxX, minY, maxY
end

test("caméra derrière mon siège, au-dessus de la table, inclinée vers elle", function()
	for _, aspect in ASPECTS do
		local plan = TableLayout3D.camera(aspect, FOV)
		assert(plan.eye.y > 2, "caméra au-dessus")
		assert(plan.eye.z > TABLE.depth / 2, "caméra de mon côté")
		assert(plan.target.y <= plan.eye.y, "vise vers le bas")
	end
end)

test("cadrage paysage : table entière visible, zone de jeu entre les panneaux et au-dessus de ma main", function()
	-- interface 2D : barre d'état en haut (~9 %), panneaux sur les côtés (15 %), main en bas (à partir de 69 %)
	for _, aspect in ASPECTS do
		-- table entière = bois + nappe qui dépasse
		local outerWidth = TABLE.width + 2 * TABLE.clothOverhang
		local outerDepth = TABLE.depth + 2 * TABLE.clothOverhang
		local woodLeft, woodRight, woodTop, _ = screenBox(aspect, outerWidth, outerDepth)
		local _, _, _, clothBottom = screenBox(aspect, TABLE.clothWidth, TABLE.clothDepth)
		local playLeft, playRight, playTop, playBottom = screenBox(aspect, TABLE.playWidth, TABLE.playDepth)
		local label = string.format("format %.2f", aspect)
		assert(woodLeft >= 0 and woodRight <= 1, `{label} : table coupée sur les côtés`)
		assert(woodTop >= 0.1, `{label} : fond de table sous la barre d'état ({woodTop})`)
		assert(clothBottom <= 0.7, `{label} : nappe sous ma main ({clothBottom})`)
		assert(playLeft >= 0.16 and playRight <= 0.84, `{label} : zone de jeu sous les panneaux`)
		assert(playRight - playLeft >= 0.45, `{label} : zone de jeu trop petite ({playRight - playLeft})`)
		assert(playTop >= 0.12 and playBottom <= 0.68, `{label} : zone de jeu mal placée`)
	end
end)

test("avatars assis : hors de la table, chacun devant son bord, tournés vers le centre", function()
	for _, position in { "bottom", "left", "top", "right" } :: { TableLayout3D.SeatPosition } do
		local pose = TableLayout3D.seatPose(position)
		local outside = math.abs(pose.x) > TABLE.width / 2 or math.abs(pose.z) > TABLE.depth / 2
		assert(outside, `{position} : en dehors du plateau`)
		-- un modèle sans rotation regarde vers -Z ; après rotation de yaw autour de Y :
		local lookX, lookZ = -math.sin(pose.yaw), -math.cos(pose.yaw)
		local toCenterX, toCenterZ = -pose.x, -pose.z
		local length = math.sqrt(toCenterX ^ 2 + toCenterZ ^ 2)
		near(lookX, toCenterX / length, `{position} : regarde le centre (x)`)
		near(lookZ, toCenterZ / length, `{position} : regarde le centre (z)`)
		local anchorX, anchorZ = TableLayout3D.seatAnchor(position)
		assert(anchorX * pose.x >= 0 and anchorZ * pose.z >= 0, `{position} : du côté de son bord`)
	end
end)

test("table à hauteur d'avatar assis (plateau entre 2,5 et 3,3 studs du sol)", function()
	local height = TABLE.thickness + TABLE.legHeight
	assert(height >= 2.5 and height <= 3.3, `hauteur {height}`)
	assert(TABLE.clothDrop < height * 0.4, "la nappe ne cache pas les genoux")
end)

print("Caméra qui tourne")

test("sans geste : exactement la caméra de départ", function()
	local plan = TableLayout3D.camera(16 / 9, FOV)
	local same = TableLayout3D.orbit(plan, 0, 0)
	for _, axis in { "x", "y", "z" } do
		near((same.eye :: any)[axis], (plan.eye :: any)[axis], `œil {axis}`)
		near((same.target :: any)[axis], (plan.target :: any)[axis], `cible {axis}`)
	end
end)

test("demi-tour : la caméra passe de l'autre côté et vise le centre de la table", function()
	local plan = TableLayout3D.camera(16 / 9, FOV)
	local turned = TableLayout3D.orbit(plan, math.pi, 0)
	assert(turned.eye.z < -TABLE.depth / 2, "derrière le joueur d'en face")
	near(turned.target.x, 0, "cible au centre (x)")
	near(turned.target.z, 0, "cible au centre (z)")
	near(turned.eye.y, plan.eye.y, "même hauteur")
	local quarter = TableLayout3D.orbit(plan, math.pi / 2, 0)
	assert(math.abs(quarter.eye.x) > 2 * math.abs(quarter.eye.z), "quart de tour : sur un côté")
end)

test("inclinaison bornée : jamais sous la table, jamais à la verticale", function()
	local plan = TableLayout3D.camera(16 / 9, FOV)
	for _, pitch in { -3, -1, 1, 3 } do
		local view = TableLayout3D.orbit(plan, 0.7, pitch)
		local dx, dy, dz = view.eye.x - view.target.x, view.eye.y - view.target.y, view.eye.z - view.target.z
		local tilt = math.atan2(dy, math.sqrt(dx * dx + dz * dz))
		assert(dy > 0, "au-dessus de la cible")
		assert(tilt <= TableLayout3D.ORBIT.maxTilt + 0.05, `trop à la verticale ({math.deg(tilt)}°)`)
	end
end)

test("glisser fait tourner, sensibilité égale sur tous les écrans, inclinaison bornée", function()
	local small, big = CameraOrbit.new(), CameraOrbit.new()
	small.drag(100, 0, 400)
	big.drag(200, 0, 800)
	near(small.getYaw(), big.getYaw(), "même angle pour le même geste relatif")
	assert(small.getYaw() < 0, "doigt vers la droite : la caméra part vers la gauche")
	local orbit = CameraOrbit.new()
	orbit.drag(0, 100000, 500)
	near(orbit.getPitch(), CameraOrbit.MAX_PITCH, "plafond")
	orbit.drag(0, -100000, 500)
	near(orbit.getPitch(), CameraOrbit.MIN_PITCH, "plancher")
	orbit.drag(1, 1, 0)
	near(orbit.getPitch(), CameraOrbit.MIN_PITCH, "écran de taille nulle ignoré")
end)

test("tour complet : l'angle reste entre -pi et pi, le retour prend le chemin court", function()
	local orbit = CameraOrbit.new()
	for _ = 1, 50 do
		orbit.drag(-60, 0, 400)
	end
	assert(math.abs(orbit.getYaw()) <= math.pi + EPSILON, `angle {orbit.getYaw()}`)
	local before = math.abs(orbit.getYaw())
	orbit.recenter()
	orbit.step(0.05)
	assert(math.abs(orbit.getYaw()) < before, "se rapproche")
end)

test("retour à sa place : en douceur, puis exactement à zéro ; un geste l'interrompt", function()
	local orbit = CameraOrbit.new()
	orbit.drag(150, 40, 500)
	orbit.step(1)
	assert(not orbit.isHome(), "sans demande, la caméra reste où on l'a mise")
	orbit.recenter()
	orbit.step(1 / 60)
	assert(not orbit.isHome(), "pas d'un coup")
	orbit.drag(10, 0, 500)
	orbit.step(5)
	assert(not orbit.isHome(), "un nouveau geste annule le retour")
	orbit.recenter()
	for _ = 1, 120 do
		orbit.step(1 / 60)
	end
	expect(orbit.isHome(), true, "revenue en 2 s")
	expect(orbit.getYaw(), 0, "yaw exact")
	expect(orbit.getPitch(), 0, "pitch exact")
end)

print("Choix 2D / 3D")

test("départ : qualité graphique basse -> 2D, sinon 3D", function()
	expect(DeviceProfile.initialMode(nil), "3d", "automatique")
	expect(DeviceProfile.initialMode(1), "2d", "qualité 1")
	expect(DeviceProfile.initialMode(3), "2d", "qualité 3")
	expect(DeviceProfile.initialMode(4), "3d", "qualité 4")
	expect(DeviceProfile.initialMode(10), "3d", "qualité 10")
end)

test("appareil lent : médiane des images sous 25 par seconde -> 2D", function()
	local function frames(count: number, seconds: number): { number }
		return table.create(count, seconds)
	end
	expect(DeviceProfile.isTooSlow(frames(10, 1 / 10)), false, "trop peu de mesures")
	expect(DeviceProfile.isTooSlow(frames(120, 1 / 60)), false, "60 images/s")
	expect(DeviceProfile.isTooSlow(frames(120, 1 / 30)), false, "30 images/s")
	expect(DeviceProfile.isTooSlow(frames(120, 1 / 15)), true, "15 images/s")
	-- quelques à-coups ne suffisent pas
	local spiky = frames(120, 1 / 50)
	for index = 1, 20 do
		spiky[index] = 0.5
	end
	expect(DeviceProfile.isTooSlow(spiky), false, "à-coups isolés")
end)

test("réglage d'affichage : la détection ne remplace jamais le choix du joueur", function()
	local settings = ClientSettings.new()
	expect(settings.get().viewMode, "3d", "3D par défaut")
	settings.setViewMode("2d", false)
	expect(settings.get().viewMode, "2d", "détection : passe en 2D")
	expect(settings.get().viewModeChosen, false, "pas un choix du joueur")
	settings.setViewMode("3d", true)
	expect(settings.get().viewMode, "3d", "le joueur revient en 3D")
	settings.setViewMode("2d", false)
	expect(settings.get().viewMode, "3d", "la détection ne force plus rien")
	settings.setViewMode("2d", true)
	expect(settings.get().viewMode, "2d", "le joueur choisit la 2D")
end)

print(`\n{passed} réussis, {failed} échoués`)
if failed > 0 then
	process.exit(1)
end
