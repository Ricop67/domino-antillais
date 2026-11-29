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

local function near(actual: number, expected: number, label: string, tolerance: number?)
	if math.abs(actual - expected) > (tolerance or EPSILON) then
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
local WOOD: Box = boxOf(0, 0, TABLE.width, TABLE.depth)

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

test("dominos debout : sur la table, entre le support et le joueur, hors du jeu, sans chevauchement", function()
	for _, position in { "left", "top", "right", "bottom" } :: { TableLayout3D.SeatPosition } do
		for count = 0, 7 do
			local row = TableLayout3D.seatRow(position, count)
			expect(#row, count, `nombre ({position})`)
			local boxes: { Box } = {}
			for index, tile in row do
				local box = boxOf(tile.x, tile.z, tile.sizeX, tile.sizeZ)
				assert(
					box.minX >= WOOD.minX and box.maxX <= WOOD.maxX and box.minZ >= WOOD.minZ and box.maxZ <= WOOD.maxZ,
					`hors de la table ({position}, {count})`
				)
				assert(not overlaps(box, PLAY_AREA), `sur la zone de jeu ({position}, {count})`)
				local rack = TableLayout3D.rack(position)
				assert(not overlaps(box, boxOf(rack.x, rack.z, rack.sizeX, rack.sizeZ)), `dans le support ({position})`)
				assert(tile.sizeY > math.max(tile.sizeX, tile.sizeZ), "le domino est debout")
				for other = 1, #boxes do
					assert(not overlaps(box, boxes[other]), `dominos {other} et {index} se chevauchent ({position})`)
				end
				table.insert(boxes, box)
			end
		end
	end
end)

test("supports en bois : un par côté, sur le bois, hors du tapis madras, assez longs pour 7 dominos", function()
	for _, position in { "left", "top", "right", "bottom" } :: { TableLayout3D.SeatPosition } do
		local rack = TableLayout3D.rack(position)
		local box = boxOf(rack.x, rack.z, rack.sizeX, rack.sizeZ)
		assert(
			box.minX >= WOOD.minX and box.maxX <= WOOD.maxX and box.minZ >= WOOD.minZ and box.maxZ <= WOOD.maxZ,
			`{position} : sur la table`
		)
		assert(not overlaps(box, CLOTH), `{position} : pas sur le tapis madras`)
		local seven = TableLayout3D.seatRow(position, 7)
		local first, last = seven[1], seven[7]
		local span = math.max(math.abs(last.x - first.x), math.abs(last.z - first.z)) + TableLayout3D.STANDING_UNIT
		assert(span <= math.max(rack.sizeX, rack.sizeZ), `{position} : 7 dominos cachés derrière le support`)
	end
	assert(CLOTH.maxX <= WOOD.maxX and CLOTH.maxZ <= WOOD.maxZ, "le tapis est sur la table")
	assert(PLAY_AREA.maxX <= CLOTH.maxX and PLAY_AREA.maxZ <= CLOTH.maxZ, "la chaîne se joue sur le tapis")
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

local function project(aspect: number, point: Projection.Vec3): (number, number, number)
	local plan = TableLayout3D.camera(aspect, FOV)
	return Projection.project(plan.eye, plan.target, aspect, FOV, point)
end

test("caméra à hauteur des yeux : derrière mon siège, au-dessus de la table, qui regarde vers elle", function()
	for _, aspect in ASPECTS do
		local plan = TableLayout3D.camera(aspect, FOV)
		assert(plan.eye.y > 3 and plan.eye.y < 8, `à hauteur d'yeux d'un joueur assis ({plan.eye.y})`)
		assert(plan.eye.z > TABLE.depth / 2, "caméra de mon côté")
		assert(plan.target.y <= plan.eye.y, "vise vers le bas")
	end
end)

test("cadrage : zone de jeu entière au-dessus de ma main, mon support visible, les adversaires en vue", function()
	-- interface 2D : barre d'état en haut (~9 %), ma main en bas (à partir de 69 %)
	for _, aspect in ASPECTS do
		local label = string.format("format %.2f", aspect)
		local playLeft, playRight, playTop, playBottom = screenBox(aspect, TABLE.playWidth, TABLE.playDepth)
		assert(playLeft >= 0.05 and playRight <= 0.95, `{label} : zone de jeu coupée sur les côtés`)
		assert(playTop >= 0.1, `{label} : fond de la zone de jeu sous la barre d'état ({playTop})`)
		assert(playBottom <= 0.69, `{label} : zone de jeu sous ma main ({playBottom})`)
		assert(playBottom - playTop >= 0.3, `{label} : zone de jeu trop petite ({playBottom - playTop})`)
		-- mon support : juste au-dessus de ma main, comme assis à la table
		local rack = TableLayout3D.rack("bottom")
		local _, rackY = project(aspect, { x = 0, y = rack.sizeY, z = rack.z })
		assert(rackY > 0.55 and rackY < 0.95, `{label} : mon support hors de vue ({rackY})`)
		-- la tête des adversaires (assis) : à l'écran
		for _, position in { "left", "top", "right" } :: { TableLayout3D.SeatPosition } do
			local pose = TableLayout3D.seatPose(position)
			local x, y, depth = project(aspect, { x = pose.x, y = 1.8, z = pose.z })
			assert(depth > 0 and x >= 0 and x <= 1 and y >= 0.02, `{label} : tête du joueur {position} hors champ`)
		end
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

test("tourner la tête : limité comme un vrai cou (~105° de chaque côté), le retour revient au centre", function()
	local orbit = CameraOrbit.new()
	for _ = 1, 50 do
		orbit.drag(-60, 0, 400)
	end
	near(orbit.getYaw(), CameraOrbit.MAX_YAW, "butée à gauche")
	for _ = 1, 100 do
		orbit.drag(60, 0, 400)
	end
	near(orbit.getYaw(), -CameraOrbit.MAX_YAW, "butée à droite")
	local before = math.abs(orbit.getYaw())
	orbit.recenter()
	orbit.step(0.05)
	assert(math.abs(orbit.getYaw()) < before, "se rapproche du centre")
end)

test(
	"regard envoyé : seulement s'il a bougé, ~6 fois par seconde au plus, la position finale part toujours",
	function()
		local sent: { { number } } = {}
		local sender = CameraOrbit.newLookSender(function(yaw: number, pitch: number)
			table.insert(sent, { yaw, pitch })
		end)
		sender.update(0, 0, 0)
		expect(#sent, 0, "regard de départ : rien à envoyer")
		-- on tourne la tête d'un degré par image pendant 2 s (60 images par seconde)
		local t = 0
		for frame = 1, 120 do
			t = frame / 60
			sender.update(frame, 0, t)
		end
		assert(#sent <= math.ceil(2 / CameraOrbit.LOOK_MIN_INTERVAL), `pas trop souvent ({#sent})`)
		assert(#sent >= 8, `assez souvent pour suivre la tête ({#sent})`)
		for i = 2, #sent do
			assert(sent[i][1] - sent[i - 1][1] >= CameraOrbit.LOOK_STEP_DEGREES, "chaque envoi a bougé")
		end
		-- arrêt sur 121° après un petit mouvement : la valeur exacte part une fois le regard posé
		sender.update(121, 1, t + 0.01)
		for frame = 1, 60 do
			sender.update(121, 1, t + 0.01 + frame / 60)
		end
		expect(sent[#sent][1], 121, "position finale envoyée")
		expect(sent[#sent][2], 1, "position finale envoyée")
		local count = #sent
		for frame = 1, 120 do
			sender.update(121, 1, t + 2 + frame / 60)
		end
		expect(#sent, count, "immobile : plus rien n'est envoyé")
	end
)

test("tête des autres : le cou tourne moins que le regard et revient en douceur", function()
	local orbit = CameraOrbit.new()
	for _ = 1, 20 do
		orbit.drag(-60, 30, 400) -- vers la gauche et vers le bas
	end
	local yaw, pitch = CameraOrbit.lookOf(orbit)
	assert(yaw > 0, "à gauche : yaw positif")
	assert(pitch < 0, "doigt vers le bas : on baisse les yeux")
	expect(yaw, math.round(math.deg(CameraOrbit.MAX_YAW)), "butée du regard")
	local neckYaw, neckPitch = CameraOrbit.neck(yaw, pitch)
	expect(neckYaw, CameraOrbit.NECK_YAW, "le cou ne se tord pas jusqu'au bout")
	assert(neckPitch >= -CameraOrbit.NECK_PITCH, "le menton ne rentre pas dans le torse")
	local _, restPitch = CameraOrbit.neck(0, 0)
	expect(restPitch, CameraOrbit.NECK_REST_PITCH, "au repos, on regarde la table")
	-- la tête rejoint sa cible sans à-coup, à la même vitesse à 30 ou 60 images par seconde
	local slow, fast = 0, 0
	for _ = 1, 15 do
		slow = CameraOrbit.approach(slow, 60, 1 / 30)
	end
	for _ = 1, 30 do
		fast = CameraOrbit.approach(fast, 60, 1 / 60)
	end
	near(slow, fast, "même vitesse quel que soit l'écran", 0.01)
	local angle, biggest = 0, 0
	for _ = 1, 120 do
		local nextAngle = CameraOrbit.approach(angle, 60, 1 / 60)
		biggest = math.max(biggest, nextAngle - angle)
		angle = nextAngle
	end
	expect(angle, 60, "arrive exactement")
	assert(biggest < 12, `aucun à-coup ({biggest}° en une image)`)
end)

test("regard : l'œil ne bouge pas, la tête pivote ; à gauche on voit le joueur de gauche", function()
	local plan = TableLayout3D.camera(16 / 9, FOV)
	local same = TableLayout3D.look(plan, 0, 0)
	for _, axis in { "x", "y", "z" } do
		near((same.target :: any)[axis], (plan.target :: any)[axis], `sans geste : même cible ({axis})`)
	end
	for _, yaw in { 0.5, -0.9, 1.6 } do
		local turned = TableLayout3D.look(plan, yaw, 0.2)
		near(turned.eye.x, plan.eye.x, "l'œil reste à ma place (x)")
		near(turned.eye.z, plan.eye.z, "l'œil reste à ma place (z)")
	end
	-- tourner la tête vers chaque adversaire : il passe au centre de l'écran
	for _, case in { { "left", 1 }, { "right", -1 } } do
		local pose = TableLayout3D.seatPose(case[1] :: TableLayout3D.SeatPosition)
		local head = { x = pose.x, y = 1.8, z = pose.z }
		local dx, dz = head.x - plan.eye.x, head.z - plan.eye.z
		local base = math.atan2(-(plan.target.x - plan.eye.x), -(plan.target.z - plan.eye.z))
		local yaw = math.atan2(-dx, -dz) - base
		assert(yaw * case[2] > 0, `{case[1]} : on tourne du bon côté`)
		assert(math.abs(yaw) <= CameraOrbit.MAX_YAW, `{case[1]} : atteignable sans se tordre le cou`)
		local view = TableLayout3D.look(plan, yaw, 0)
		local x = Projection.project(view.eye, view.target, 16 / 9, FOV, head)
		near(x, 0.5, `{case[1]} : au milieu de l'écran`, 0.02)
	end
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
