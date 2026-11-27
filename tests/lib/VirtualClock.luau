--!strict
-- Horloge virtuelle pour les tests Lune : les évènements s'exécutent dans l'ordre
-- (heure, puis ordre de création). Un callback n'est jamais appelé immédiatement.

type Event = { at: number, seq: number, callback: () -> () }

export type Clock = {
	now: () -> number,
	schedule: (seconds: number, callback: () -> ()) -> () -> (),
	step: () -> boolean,
	advance: (seconds: number) -> (),
}

local function newClock(): Clock
	local time = 0
	local seq = 0
	local events: { Event } = {}

	local function runNext(limit: number?): boolean
		local best: number? = nil
		for i, event in events do
			local current = if best then events[best] else nil
			if current == nil or event.at < current.at or (event.at == current.at and event.seq < current.seq) then
				best = i
			end
		end
		if best == nil or (limit ~= nil and events[best].at > limit) then
			return false
		end
		local event = table.remove(events, best) :: Event
		time = math.max(time, event.at)
		event.callback()
		return true
	end

	return {
		now = function(): number
			return time
		end,
		schedule = function(seconds: number, callback: () -> ()): () -> ()
			seq += 1
			local event: Event = { at = time + seconds, seq = seq, callback = callback }
			table.insert(events, event)
			return function()
				local index = table.find(events, event)
				if index then
					table.remove(events, index)
				end
			end
		end,
		step = function(): boolean
			return runNext(nil)
		end,
		advance = function(seconds: number)
			local limit = time + seconds
			local more = true
			while more do
				more = runNext(limit)
			end
			time = limit
		end,
	}
end

return { new = newClock }
