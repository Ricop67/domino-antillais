--!strict
-- Tests de l'animation par images clés sous Lune : lune run tests/animation
-- Courbes qui passent par les poses, maintien, dépassement, retard des parties du corps, cycles, miroir,
-- et les animations de Tonton Dunk (continuité, bornes des articulations, minutage du coup final).

local process = require("@lune/process")
local FinisherCatalog = require("../src/shared/FinisherCatalog")
local KeyframeClip = require("../src/client/Controllers/KeyframeClip")
local TontonMoves = require("../src/client/Controllers/Finishers/_TontonMoves")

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

local function near(actual: number, expected: number, label: string, tolerance: number?)
	if math.abs(actual - expected) > (tolerance or 1e-6) then
		error(`{label} : attendu {expected}, obtenu {actual}`, 2)
	end
end

local function clip(keys: { KeyframeClip.Key }, lag: { [string]: number }?): KeyframeClip.Compiled
	return KeyframeClip.compile({ duration = 2, keys = keys, lag = lag })
end

print("Moteur d'images clés")

test("la courbe passe exactement par chaque image", function()
	local c = clip({
		{ t = 0, pose = { RightShoulder = { 0, 0, 0 } } },
		{ t = 0.5, pose = { RightShoulder = { 90, 0, 0 } } },
		{ t = 1, pose = { RightShoulder = { 30, 0, 10 } } },
		{ t = 1.5, pose = { RightShoulder = { 120, 0, 0 } } },
	})
	near(KeyframeClip.sample(c, 0.5).pose.RightShoulder[1], 90, "image 2")
	near(KeyframeClip.sample(c, 1).pose.RightShoulder[1], 30, "image 3")
	near(KeyframeClip.sample(c, 1).pose.RightShoulder[3], 10, "image 3, axe z")
	near(KeyframeClip.sample(c, -1).pose.RightShoulder[1], 0, "avant le début : première pose")
	near(KeyframeClip.sample(c, 5).pose.RightShoulder[1], 120, "après la fin : dernière pose")
end)

test("mouvement continu : pas de saut entre deux images rapprochées", function()
	local c = clip({
		{ t = 0, pose = { Waist = { 0, 0, 0 } } },
		{ t = 0.3, pose = { Waist = { -25, 0, 0 } } },
		{ t = 0.9, pose = { Waist = { 5, 0, 0 } } },
		{ t = 1.3, pose = { Waist = { 0, 0, 0 } } },
	})
	local previous = KeyframeClip.sample(c, 0).pose.Waist[1]
	for step = 1, 130 do
		local value = KeyframeClip.sample(c, step / 100).pose.Waist[1]
		assert(math.abs(value - previous) < 2.5, `saut de {value - previous}° à {step / 100} s`)
		previous = value
	end
end)

test("maintien, accélération, dépassement", function()
	local c = clip({
		{ t = 0, pose = { Neck = { 0, 0, 0 } } },
		{ t = 1, pose = { Neck = { 10, 0, 0 } }, ease = "hold" },
		{ t = 2, pose = { Neck = { 20, 0, 0 } }, ease = "back" },
	})
	near(KeyframeClip.sample(c, 0.99).pose.Neck[1], 0, "maintenu jusqu'à l'image")
	near(KeyframeClip.sample(c, 1).pose.Neck[1], 10, "puis la nouvelle pose d'un coup")
	local peak = -math.huge
	for step = 0, 100 do
		peak = math.max(peak, KeyframeClip.sample(c, 1 + step / 100).pose.Neck[1])
	end
	assert(peak > 20.5, "« back » dépasse la cible avant de s'y poser")
	near(KeyframeClip.sample(c, 2).pose.Neck[1], 20, "et finit pile dessus")
end)

test("retard : la tête suit le corps avec un temps de décalage", function()
	local c = clip({
		{ t = 0, pose = { Waist = { 0, 0, 0 }, Neck = { 0, 0, 0 } }, ease = "linear" },
		{ t = 1, pose = { Waist = { 30, 0, 0 }, Neck = { 30, 0, 0 } }, ease = "linear" },
	}, { Neck = 0.2 })
	local sample = KeyframeClip.sample(c, 0.5)
	near(sample.pose.Waist[1], 15, "taille à l'heure")
	near(sample.pose.Neck[1], 9, "tête en retard de 0,2 s")
end)

test("racine : balancement et accroupi suivent leurs propres images", function()
	local c = clip({
		{ t = 0, root = { 0, 0, 0 } },
		{ t = 0.5, root = { 0, -0.4, 0 }, ease = "linear" },
		{ t = 1, root = { 0, 0, 0 }, ease = "linear" },
	})
	near(KeyframeClip.sample(c, 0.25).root[2], -0.2, "à mi-descente")
	near(KeyframeClip.sample(c, 0.5).root[2], -0.4, "accroupi")
	near(KeyframeClip.sample(clip({ { t = 0, pose = { Neck = { 1, 0, 0 } } } }), 0.3).root[2], 0, "sans racine : 0")
end)

test("cycle de pas : durées qui raccourcissent, un pas sur deux en miroir", function()
	local times: { number } = {}
	local keys = KeyframeClip.cycle(1, { 0.5, 0.4, 0.3 }, function(t: number, _duration: number, index: number)
		table.insert(times, t)
		local pose = { RightHip = { 20, 0, 5 } }
		return { { t = t, pose = if index % 2 == 0 then KeyframeClip.mirror(pose) else pose } }
	end)
	near(times[1], 1, "1er pas")
	near(times[2], 1.5, "2e pas")
	near(times[3], 1.9, "3e pas")
	local second = (keys[2].pose :: any).LeftHip
	near(second[1], 20, "miroir : la jambe gauche fait le même geste")
	near(second[3], -5, "miroir : vers l'extérieur de l'autre côté")
end)

print("Tonton Dunk : la feuille d'animation")

local LONG = KeyframeClip.compile(TontonMoves.long(KeyframeClip :: any) :: any)
local SHORT = KeyframeClip.compile(TontonMoves.short(KeyframeClip :: any) :: any)
local FRAME = 1 / 60

-- limites du corps (degrés, axe x) : au-delà, l'avatar se tord de façon impossible
local LIMITS: { [string]: { number } } = {
	RightShoulder = { -80, 200 },
	LeftShoulder = { -80, 200 },
	RightElbow = { -5, 150 },
	LeftElbow = { -5, 150 },
	RightHip = { -60, 130 },
	LeftHip = { -60, 130 },
	RightKnee = { -135, 5 },
	LeftKnee = { -135, 5 },
	Waist = { -45, 35 },
	Neck = { -40, 40 },
}

test("même minutage que le catalogue (durées et instant de l'impact)", function()
	local entry = FinisherCatalog.get("tonton_dunk")
	near(TontonMoves.LONG.duration, entry.long.seconds, "durée longue")
	near(TontonMoves.LONG.impact, entry.long.impact, "impact long")
	near(TontonMoves.SHORT.duration, entry.short.seconds, "durée courte")
	near(TontonMoves.SHORT.impact, entry.short.impact, "impact court")
	local total = 0
	for _, d in TontonMoves.WALK_STEPS do
		total += d
	end
	near(total, TontonMoves.LONG.stop - TontonMoves.LONG.back, "les dix pas remplissent leur moment")
end)

for _, case in { { name = "longue", clip = LONG }, { name = "courte", clip = SHORT } } do
	test(`version {case.name} : articulations dans les limites du corps, à chaque image`, function()
		local t = 0
		while t <= case.clip.duration do
			local sample = KeyframeClip.sample(case.clip, t)
			for joint, angles in sample.pose do
				local limit = LIMITS[joint]
				if limit then
					assert(
						angles[1] >= limit[1] - 1 and angles[1] <= limit[2] + 1,
						`{joint} à {math.floor(t * 100) / 100} s : {angles[1]}°`
					)
				end
			end
			t += FRAME
		end
	end)

	test(`version {case.name} : aucun à-coup (au plus 30° et 0,25 stud par image), sauf le fouet du dunk`, function()
		local previous = KeyframeClip.sample(case.clip, 0)
		local t = FRAME
		-- seule exception voulue : le coup de fouet du dunk (« smear » des animés), juste avant l'impact
		local m = if case.name == "longue" then TontonMoves.LONG else TontonMoves.SHORT
		while t <= case.clip.duration do
			local sample = KeyframeClip.sample(case.clip, t)
			local whip = t > m.impact - 0.15 and t <= m.impact + FRAME
			for joint, angles in if whip then {} else sample.pose do
				local before = previous.pose[joint]
				if before then
					for axis = 1, 3 do
						local jump = math.abs(angles[axis] - before[axis])
						assert(jump <= 30, `{joint} saute de {math.floor(jump)}° à {math.floor(t * 100) / 100} s`)
					end
				end
			end
			for axis = 1, 3 do
				local jump = math.abs(sample.root[axis] - previous.root[axis])
				assert(jump <= 0.25, `racine : {jump} stud à {math.floor(t * 100) / 100} s`)
			end
			previous = sample
			t += FRAME
		end
	end)
end

test("le dunk : bras armé derrière la tête au sommet, abattu vers le bas à l'impact", function()
	for _, case in { { clip = LONG, m = TontonMoves.LONG }, { clip = SHORT, m = TontonMoves.SHORT } } do
		local apex = KeyframeClip.sample(case.clip, case.m.slam).pose.RightShoulder[1]
		local hit = KeyframeClip.sample(case.clip, case.m.impact).pose.RightShoulder[1]
		assert(apex > 180, `bras armé au sommet ({apex}°)`)
		assert(hit < 60, `bras abattu à l'impact ({hit}°)`)
		local waist = KeyframeClip.sample(case.clip, case.m.impact).pose.Waist[1]
		assert(waist < -25, "le buste suit la frappe")
	end
end)

test("les dix pas : dix appuis (le corps descend à chaque pas), jambes qui alternent", function()
	local L = TontonMoves.LONG
	local lows, previousY, falling = 0, 0, false
	local t = L.back
	local lastLeg = 0
	local switches = 0
	while t < L.stop do
		local sample = KeyframeClip.sample(LONG, t)
		local y = sample.root[2]
		if y > previousY and falling then
			lows += 1
		end
		falling = y < previousY
		previousY = y
		local leg = if sample.pose.RightHip[1] < sample.pose.LeftHip[1] then 1 else -1
		if leg ~= lastLeg then
			switches += 1
			lastLeg = leg
		end
		t += FRAME
	end
	assert(lows >= 9 and lows <= 11, `{lows} appuis au lieu de 10`)
	assert(switches >= 9, `les jambes n'alternent que {switches} fois`)
end)

test("transformation : accroupi jambes écartées, tête rejetée en arrière, il tremble", function()
	local L = TontonMoves.LONG
	local sample = KeyframeClip.sample(LONG, L.power + 0.4)
	assert(sample.pose.Neck[1] > 20, "tête en arrière")
	assert(sample.pose.RightHip[3] > 10 and sample.pose.LeftHip[3] < -10, "jambes écartées")
	assert(sample.root[2] < -0.2, "accroupi")
	local a = KeyframeClip.sample(LONG, L.power + 0.5).root[1]
	local b = KeyframeClip.sample(LONG, L.power + 0.53).root[1]
	assert(math.abs(a - b) > 0.01, "il tremble")
end)

test(
	"l'envol : ramassé tout en bas, détente jambes tendues, en boule pendant le salto, bras armé pour plonger",
	function()
		local L = TontonMoves.LONG
		local coil = KeyframeClip.sample(LONG, L.coil)
		assert(coil.root[2] < -0.5 and coil.pose.RightKnee[1] < -115, "anticipation : tout en bas")
		local launch = KeyframeClip.sample(LONG, L.launch)
		assert(
			launch.pose.RightKnee[1] > -10 and launch.pose.RightShoulder[1] > 150,
			"détente : jambes tendues, bras au ciel"
		)
		local tuck = KeyframeClip.sample(LONG, (L.flipStart + L.flipEnd) / 2)
		assert(tuck.pose.RightHip[1] > 100 and tuck.pose.RightKnee[1] < -110, "en boule pendant le salto")
		local dive = KeyframeClip.sample(LONG, L.dive)
		assert(dive.pose.RightShoulder[1] > 180, "bras armé derrière la tête pour plonger")
	end
)

test("réception de super-héros puis bras croisés à la fin", function()
	local L = TontonMoves.LONG
	local landing = KeyframeClip.sample(LONG, L.land + 0.1)
	assert(landing.root[2] < -0.7, "accroupi bas")
	assert(landing.pose.Neck[1] < -10, "tête baissée")
	local finale = KeyframeClip.sample(LONG, L.duration)
	assert(finale.pose.RightElbow[1] > 100 and finale.pose.LeftElbow[1] > 100, "bras croisés")
	assert(math.abs(finale.root[2]) < 0.05, "debout")
end)

print(`\n{passed} réussis, {failed} échoués`)
if failed > 0 then
	process.exit(1)
end
