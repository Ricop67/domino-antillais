--!strict
-- Sons et effets branchés sur les points d'accroche de GameClient.
-- SoundIds vides dans EffectsConfig : rien n'est joué, sans erreur.
-- Tout est coupable depuis les réglages (animations/secousse, sons).

local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")

local ClientSettings = require(script.Parent.ClientSettings)
local EffectsConfig = require(script.Parent.EffectsConfig)
local GameClient = require(script.Parent.GameClient)

export type Effects = {
	hooks: GameClient.Hooks,
	-- appelé par TableView quand un domino touche la table (fin de l'animation)
	onTileLanded: (isMine: boolean, power: number) -> (),
	-- bulle de tchatche affichée : voix de la phrase si elle existe
	onChat: (phraseId: string, isMine: boolean) -> (),
	-- applique le décalage de secousse en pixels (interface en 2D, caméra en 3D)
	setShakeApplier: (apply: (dx: number, dy: number) -> ()) -> (),
	-- coup final réussi : la table casse (très grosse secousse ; son si aucune bande-son ne joue)
	onTableBreak: (isMine: boolean, withSound: boolean) -> (),
	-- bande-son d'un coup final (« <id>_long » ou « <id>_short »)
	playFinisher: (name: string) -> (),
}

local Effects = {}

function Effects.new(settings: ClientSettings.Settings): Effects
	local folder = Instance.new("Folder")
	folder.Name = "DominoSounds"
	folder.Parent = SoundService

	local sounds: { [EffectsConfig.SoundName]: Sound } = {}
	for name, id in EffectsConfig.SOUND_IDS do
		local assetId = EffectsConfig.toAssetId(id)
		if assetId then
			local sound = Instance.new("Sound")
			sound.Name = name
			sound.SoundId = assetId
			sound.Volume = EffectsConfig.SOUND_VOLUME
			sound.Parent = folder
			sounds[name] = sound
		elseif id ~= "" then
			warn(`[Domino] SoundId ignoré pour « {name} » : {id}`)
		end
	end

	local finisherSounds: { [string]: Sound } = {}
	for name, id in EffectsConfig.FINISHER_SOUND_IDS do
		local assetId = EffectsConfig.toAssetId(id)
		if assetId then
			local sound = Instance.new("Sound")
			sound.Name = `Finisher_{name}`
			sound.SoundId = assetId
			sound.Volume = EffectsConfig.SOUND_VOLUME
			sound.Parent = folder
			finisherSounds[name] = sound
		elseif id ~= "" then
			warn(`[Domino] Bande-son ignorée pour « {name} » : {id}`)
		end
	end

	local voices: { [string]: Sound } = {}
	for phraseId, id in EffectsConfig.CHAT_VOICE_IDS do
		local assetId = EffectsConfig.toAssetId(id)
		if assetId then
			local voice = Instance.new("Sound")
			voice.Name = `Voice_{phraseId}`
			voice.SoundId = assetId
			voice.Volume = EffectsConfig.SOUND_VOLUME
			voice.Parent = folder
			voices[phraseId] = voice
		elseif id ~= "" then
			warn(`[Domino] Voix ignorée pour « {phraseId} » : {id}`)
		end
	end

	-- volume et vitesse de lecture relatifs (claquement plus fort et plus grave quand on frappe fort)
	local function play(name: EffectsConfig.SoundName, volumeScale: number?, pitch: number?)
		if not settings.get().soundEnabled then
			return
		end
		local sound = sounds[name]
		if sound then
			sound.Volume = EffectsConfig.SOUND_VOLUME * (volumeScale or 1)
			sound.PlaybackSpeed = pitch or 1
			sound:Play()
		end
	end

	local applyShake: ((dx: number, dy: number) -> ())? = nil
	local shakeConnection: RBXScriptConnection? = nil
	local random = Random.new()

	local function stopShake()
		local connection = shakeConnection
		shakeConnection = nil
		if connection then
			connection:Disconnect()
		end
		if applyShake then
			applyShake(0, 0)
		end
	end

	-- Secousse amortie de l'interface (désactivée avec les animations ou au niveau "off").
	local function shake(scale: number, seconds: number?)
		local duration = seconds or EffectsConfig.SHAKE_SECONDS
		local values = settings.get()
		local amplitude: number = (EffectsConfig.SHAKE_PIXELS[values.shakeLevel] or 0) * scale
		local apply = applyShake
		if not values.effectsEnabled or amplitude <= 0 or apply == nil then
			return
		end
		stopShake()
		local elapsed = 0
		shakeConnection = RunService.RenderStepped:Connect(function(deltaTime: number)
			elapsed += deltaTime
			if elapsed >= duration then
				stopShake()
				return
			end
			local strength = amplitude * (1 - elapsed / duration)
			apply(random:NextNumber(-1, 1) * strength, random:NextNumber(-1, 1) * strength)
		end)
	end

	settings.onChanged(function(values: ClientSettings.Values)
		if not values.effectsEnabled or values.shakeLevel == "off" then
			stopShake()
		end
	end)

	local hooks: GameClient.Hooks = {
		onDeal = function(_roundNumber: number)
			play("deal")
		end,
		onTurnStart = function(_seat: number, isMine: boolean)
			if isMine then
				play("myTurn")
			end
		end,
		-- le claquement est joué à l'atterrissage (onTileLanded)
		onTilePlaced = function(_seat: number, _tileId: number, _side: GameClient.Side?, _isMine: boolean) end,
		onPass = function(_seat: number, _isMine: boolean)
			play("tocToc")
		end,
		-- TODO : annonce « boudé » ; le toc toc est joué au passage (onPass)
		onBoude = function() end,
		onInvalidTap = function(_tileId: number)
			play("invalid")
		end,
		onRoundEnd = function(result: GameClient.RoundResult, iWon: boolean)
			if result.winner ~= nil then
				play(if iWon then "roundWin" else "roundLose")
			end
		end,
		onMatchEnd = function(_result: GameClient.MatchResult, iWon: boolean, iAmCochon: boolean)
			play(if iWon then "matchWin" elseif iAmCochon then "cochon" else "roundLose")
		end,
	}

	return {
		hooks = hooks,
		onTileLanded = function(_isMine: boolean, power: number)
			local slam = EffectsConfig.slam(power)
			play("clack", slam.volume, slam.pitch)
			shake(slam.shakeScale)
		end,
		onChat = function(phraseId: string, _isMine: boolean)
			local voice = voices[phraseId]
			if EffectsConfig.chatSound(phraseId) == "pop" or not voice then
				play("chatPop")
			elseif settings.get().soundEnabled then
				voice:Play()
			end
		end,
		setShakeApplier = function(apply: (dx: number, dy: number) -> ())
			applyShake = apply
		end,
		onTableBreak = function(_isMine: boolean, withSound: boolean)
			if withSound then
				play("tableBreak")
			end
			shake(EffectsConfig.BREAK_SHAKE_SCALE, EffectsConfig.BREAK_SHAKE_SECONDS)
		end,
		playFinisher = function(name: string)
			local sound = finisherSounds[name]
			if sound and settings.get().soundEnabled then
				sound:Play()
			end
		end,
	}
end

return Effects
