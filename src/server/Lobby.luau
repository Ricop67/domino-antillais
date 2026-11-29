--!strict
-- Salon : bouton « Jouer » (tables publiques), tables privées avec code, quitter une table,
-- reprise d'une place après déconnexion. Les requêtes clients sont validées ici.
-- Aucune API Roblox ni require : dépendances injectées (Main.server.luau en jeu, tests/lobby.luau sous Lune).

export type PlayerHandle = any

export type TablePhase = "Waiting" | "Dealing" | "Playing" | "RoundEnd" | "MatchEnd" | "Closed"

-- Ce que le salon utilise d'une table (GameService.GameTable).
export type GameTableApi = {
	addPlayer: (player: PlayerHandle, userId: number, name: string) -> boolean,
	removePlayer: (userId: number, permanent: boolean?) -> (),
	hasReservedSeat: (userId: number) -> boolean,
	isJoinable: () -> boolean,
	startNow: () -> boolean,
	handlePlay: (userId: number, payload: any) -> boolean,
	handlePass: (userId: number, payload: any) -> boolean,
	getSeatOf: (userId: number) -> number?,
	forEachHuman: (callback: (player: PlayerHandle, seat: number) -> ()) -> (),
	debugFinisher: (userId: number) -> boolean, -- Studio uniquement (voir GameService)
	handleLook: (userId: number, payload: any) -> { seat: number, yaw: number, pitch: number }?,
}

export type TableOptions = {
	tableId: string,
	isPrivate: boolean,
	onClosed: () -> (),
}

export type LobbyError = "server_full" | "invalid_code" | "code_not_found" | "table_unavailable"

-- Envoyé au client : où il en est (menu ou assis à une table).
export type LobbyState = {
	status: "menu" | "seated",
	isPrivate: boolean,
	code: string?, -- table privée : code à partager
	isOwner: boolean, -- table privée : peut lancer la partie
	error: LobbyError?,
}

export type Deps = {
	createTable: (options: TableOptions) -> GameTableApi,
	send: (player: PlayerHandle, state: LobbyState) -> (),
	rng: (min: number, max: number) -> number,
	now: () -> number,
	maxTables: number,
}

export type Lobby = {
	playerJoined: (player: PlayerHandle, userId: number, name: string) -> (),
	playerLeft: (userId: number) -> (),
	-- payload vient du client : non fiable
	handleRequest: (userId: number, payload: any) -> boolean,
	getTable: (userId: number) -> GameTableApi?,
	getTableCount: () -> number,
}

type Entry = {
	id: string,
	gameTable: GameTableApi,
	isPrivate: boolean,
	code: string?,
	ownerUserId: number?,
}

type Member = {
	player: PlayerHandle,
	name: string,
}

local Lobby = {}

-- Sans 0/O ni 1/I/L : facile à lire et à dicter.
Lobby.CODE_ALPHABET = "ABCDEFGHJKMNPQRSTUVWXYZ23456789"
Lobby.CODE_LENGTH = 4
Lobby.MAX_REQUESTS_PER_SECOND = 3
local MAX_CODE_INPUT = 16

-- Code saisi par un joueur : espaces ignorés, majuscules ; nil s'il est invalide.
function Lobby.normalizeCode(value: any): string?
	if typeof(value) ~= "string" or #value > MAX_CODE_INPUT then
		return nil
	end
	local code = string.upper((string.gsub(value, "%s", "")))
	if #code ~= Lobby.CODE_LENGTH then
		return nil
	end
	for index = 1, #code do
		if not string.find(Lobby.CODE_ALPHABET, string.sub(code, index, index), 1, true) then
			return nil
		end
	end
	return code
end

function Lobby.new(deps: Deps): Lobby
	local entries: { Entry } = {}
	local byCode: { [string]: Entry } = {}
	local seatedIn: { [number]: Entry } = {}
	local members: { [number]: Member } = {}
	local requestLog: { [number]: { number } } = {}
	local tableCounter = 0

	local function stateFor(userId: number, err: LobbyError?): LobbyState
		local entry = seatedIn[userId]
		if entry == nil then
			return { status = "menu", isPrivate = false, code = nil, isOwner = false, error = err }
		end
		return {
			status = "seated",
			isPrivate = entry.isPrivate,
			code = entry.code,
			isOwner = entry.ownerUserId == userId,
			error = err,
		}
	end

	local function push(userId: number, err: LobbyError?)
		local member = members[userId]
		if member then
			deps.send(member.player, stateFor(userId, err))
		end
	end

	-- Plafond de requêtes par joueur (fenêtre glissante d'une seconde) : freine aussi la devinette de codes.
	local function allowRequest(userId: number): boolean
		local now = deps.now()
		local recent: { number } = {}
		for _, t in requestLog[userId] or {} do
			if now - t < 1 then
				table.insert(recent, t)
			end
		end
		local allowed = #recent < Lobby.MAX_REQUESTS_PER_SECOND
		if allowed then
			table.insert(recent, now)
		end
		requestLog[userId] = recent
		return allowed
	end

	local function newCode(): string
		local alphabet = Lobby.CODE_ALPHABET
		for _ = 1, 1000 do
			local letters: { string } = {}
			for _ = 1, Lobby.CODE_LENGTH do
				local index = deps.rng(1, #alphabet)
				table.insert(letters, string.sub(alphabet, index, index))
			end
			local code = table.concat(letters)
			if byCode[code] == nil then
				return code
			end
		end
		error("Aucun code libre")
	end

	local function removeEntry(entry: Entry)
		local index = table.find(entries, entry)
		if index then
			table.remove(entries, index)
		end
		local code = entry.code
		if code and byCode[code] == entry then
			byCode[code] = nil
		end
		for userId, seated in seatedIn do
			if seated == entry then
				seatedIn[userId] = nil
				push(userId)
			end
		end
	end

	local function createEntry(isPrivate: boolean, ownerUserId: number?): Entry?
		if #entries >= deps.maxTables then
			return nil
		end
		tableCounter += 1
		local entry: Entry = {
			id = `T{tableCounter}`,
			gameTable = nil :: any,
			isPrivate = isPrivate,
			code = if isPrivate then newCode() else nil,
			ownerUserId = ownerUserId,
		}
		entry.gameTable = deps.createTable({
			tableId = entry.id,
			isPrivate = isPrivate,
			onClosed = function()
				removeEntry(entry)
			end,
		})
		table.insert(entries, entry)
		local code = entry.code
		if code then
			byCode[code] = entry
		end
		return entry
	end

	local function seat(userId: number, entry: Entry): boolean
		local member = members[userId]
		if member == nil or not entry.gameTable.addPlayer(member.player, userId, member.name) then
			return false
		end
		seatedIn[userId] = entry
		return true
	end

	-- Le créateur d'une table privée s'en va : un autre joueur assis peut lancer la partie.
	local function handOverOwnership(entry: Entry, leavingUserId: number)
		if entry.ownerUserId ~= leavingUserId then
			return
		end
		entry.ownerUserId = nil
		for userId, seated in seatedIn do
			if seated == entry then
				entry.ownerUserId = userId
				push(userId)
				return
			end
		end
	end

	local lobby = {} :: Lobby

	function lobby.playerJoined(player: PlayerHandle, userId: number, name: string)
		members[userId] = { player = player, name = name }
		-- reprise d'une place gardée après une déconnexion
		for _, entry in entries do
			if entry.gameTable.hasReservedSeat(userId) and seat(userId, entry) then
				push(userId)
				return
			end
		end
		push(userId)
	end

	function lobby.playerLeft(userId: number)
		local entry = seatedIn[userId]
		seatedIn[userId] = nil
		members[userId] = nil
		requestLog[userId] = nil
		if entry then
			handOverOwnership(entry, userId)
			entry.gameTable.removePlayer(userId) -- place réservée 60 s
		end
	end

	function lobby.handleRequest(userId: number, payload: any): boolean
		if members[userId] == nil or not allowRequest(userId) then
			return false
		end
		if typeof(payload) ~= "table" then
			return false
		end
		local action = rawget(payload, "action")

		if action == "play" then
			if seatedIn[userId] then
				return false
			end
			for _, entry in entries do
				if not entry.isPrivate and entry.gameTable.isJoinable() and seat(userId, entry) then
					push(userId)
					return true
				end
			end
			local entry = createEntry(false, nil)
			if entry == nil or not seat(userId, entry) then
				push(userId, "server_full")
				return false
			end
			push(userId)
			return true
		elseif action == "createPrivate" then
			if seatedIn[userId] then
				return false
			end
			local entry = createEntry(true, userId)
			if entry == nil or not seat(userId, entry) then
				push(userId, "server_full")
				return false
			end
			push(userId)
			return true
		elseif action == "joinPrivate" then
			if seatedIn[userId] then
				return false
			end
			local code = Lobby.normalizeCode(rawget(payload, "code"))
			if code == nil then
				push(userId, "invalid_code")
				return false
			end
			local entry = byCode[code]
			if entry == nil then
				push(userId, "code_not_found")
				return false
			end
			if not entry.gameTable.isJoinable() or not seat(userId, entry) then
				push(userId, "table_unavailable")
				return false
			end
			push(userId)
			return true
		elseif action == "start" then
			local entry = seatedIn[userId]
			if entry == nil or not entry.isPrivate or entry.ownerUserId ~= userId then
				return false
			end
			return entry.gameTable.startNow()
		elseif action == "leave" then
			local entry = seatedIn[userId]
			if entry == nil then
				return false
			end
			seatedIn[userId] = nil
			handOverOwnership(entry, userId)
			entry.gameTable.removePlayer(userId, true)
			push(userId)
			return true
		end
		return false
	end

	function lobby.getTable(userId: number): GameTableApi?
		local entry = seatedIn[userId]
		return if entry then entry.gameTable else nil
	end

	function lobby.getTableCount(): number
		return #entries
	end

	return lobby
end

return Lobby
