--!strict
-- Tutoriel de 30 s : 5 cartes de 6 s, « Suivant » et « Passer ». Montré la première fois qu'on s'assoit
-- à une table (pendant l'attente des joueurs), et revu à la demande depuis le menu.
-- Aucun require ni API Roblox (testé sous Lune). Textes du préréglage Martinique.

export type Step = {
	title: string,
	text: string,
}

export type TutorialModel = {
	visible: boolean,
	index: number,
	total: number,
	title: string,
	text: string,
	isLast: boolean,
}

export type Deps = {
	schedule: (seconds: number, callback: () -> ()) -> () -> (),
	onChanged: (model: TutorialModel) -> (),
	markSeen: () -> (), -- enregistre « tutoriel vu » (sauvegardé avec les réglages)
}

export type TutorialClient = {
	-- assis à une table : démarre si jamais vu (et données chargées)
	onSeated: (seen: boolean, dataLoaded: boolean) -> boolean,
	start: () -> (),
	next: () -> (),
	skip: () -> (),
	getModel: () -> TutorialModel,
}

local TutorialClient = {}

TutorialClient.STEP_SECONDS = 6

TutorialClient.STEPS = table.freeze({
	table.freeze({
		title = "Pose tes dominos",
		text = "Pose un domino qui touche un bout de la chaîne : les mêmes chiffres se collent. Les dominos jouables brillent en or.",
	}),
	table.freeze({
		title = "Touche pour jouer",
		text = "Touche un domino doré pour le poser. S'il va aux deux bouts, choisis le côté avec les boutons de couleur.",
	}),
	table.freeze({
		title = "Boudé !",
		text = "Aucun domino ne va ? Tu es boudé : toc toc sur la table, ton tour passe tout seul.",
	}),
	table.freeze({
		title = "Gagner une manche",
		text = "Le premier qui pose tous ses dominos gagne la manche. Si plus personne ne peut jouer, le plus petit total de points gagne.",
	}),
	table.freeze({
		title = "Cochon et capot",
		text = "Premier à 3 manches ! Ceux qui n'en ont gagné aucune sont cochons. Gagner 3 à 0 contre tout le monde : capot !",
	}),
} :: { Step })

function TutorialClient.new(deps: Deps): TutorialClient
	local index = 0 -- 0 = fermé
	local cancelTimer: (() -> ())? = nil
	local steps = TutorialClient.STEPS

	local function buildModel(): TutorialModel
		local step = steps[index]
		return {
			visible = index > 0,
			index = index,
			total = #steps,
			title = if step then step.title else "",
			text = if step then step.text else "",
			isLast = index == #steps,
		}
	end

	local function stopTimer()
		local cancel = cancelTimer
		cancelTimer = nil
		if cancel then
			cancel()
		end
	end

	local client = {} :: TutorialClient

	local function finish()
		stopTimer()
		index = 0
		deps.markSeen()
		deps.onChanged(buildModel())
	end

	local function show(newIndex: number)
		stopTimer()
		if newIndex > #steps then
			finish()
			return
		end
		index = newIndex
		cancelTimer = deps.schedule(TutorialClient.STEP_SECONDS, function()
			cancelTimer = nil
			show(index + 1)
		end)
		deps.onChanged(buildModel())
	end

	function client.onSeated(seen: boolean, dataLoaded: boolean): boolean
		if seen or not dataLoaded or index > 0 then
			return false
		end
		show(1)
		return true
	end

	function client.start()
		show(1)
	end

	function client.next()
		if index > 0 then
			show(index + 1)
		end
	end

	function client.skip()
		if index > 0 then
			finish()
		end
	end

	function client.getModel(): TutorialModel
		return buildModel()
	end

	return client
end

return TutorialClient
