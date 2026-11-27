--!strict
-- Tchatche : phrases créoles PRÉDÉFINIES (pas de chat libre). Partagé : le serveur valide l'identifiant,
-- le client affiche le texte. Aucun require ni API Roblox (testé sous Lune).
-- Règle : phrases propres, on chambre le jeu, jamais la personne. Pas d'insulte, pas de vulgarité, pas d'alcool.
-- Orthographe à faire relire par une personne créolophone avant la sortie.

export type Phrase = {
	id: string, -- envoyé sur le réseau (jamais le texte)
	text: string, -- créole, affiché dans la bulle
	meaning: string, -- français, affiché sous le bouton de la roue
}

local QuickChat = {}

QuickChat.PHRASES = table.freeze({
	table.freeze({ id = "bonjou", text = "Bonjou tout moun !", meaning = "Bonjour tout le monde !" }),
	table.freeze({ id = "dormi", text = "Ou ka dòmi ?", meaning = "Tu dors ?" }),
	table.freeze({ id = "soley", text = "Fè vit, solèy ka kouché !", meaning = "Dépêche, le soleil se couche !" }),
	table.freeze({
		id = "lekol",
		text = "Lékòl domino té fèmé jòdi a ?",
		meaning = "L'école de domino était fermée ?",
	}),
	table.freeze({ id = "lou", text = "Domino'w two lou pou'w !", meaning = "Tes dominos sont trop lourds !" }),
	table.freeze({ id = "leson", text = "Tonton ka ba'w an leson !", meaning = "Tonton te donne une leçon !" }),
	table.freeze({
		id = "kochon",
		text = "Mi an kochon ka pwonmennen !",
		meaning = "Tiens, un cochon qui se promène !",
	}),
	table.freeze({ id = "ayayay", text = "Ayayay !", meaning = "Aïe aïe aïe !" }),
	table.freeze({ id = "misa", text = "Mi sa !", meaning = "Regarde-moi ça !" }),
	table.freeze({ id = "ayen", text = "Mwen pa ni ayen !", meaning = "J'ai rien à jouer !" }),
	table.freeze({ id = "anko", text = "Annou ankò !", meaning = "On remet ça !" }),
	table.freeze({ id = "mesi", text = "Mèsi pou bèl pati a !", meaning = "Merci pour la belle partie !" }),
} :: { Phrase })

-- Durée d'affichage d'une bulle (secondes).
QuickChat.BUBBLE_SECONDS = 3.5

local byId: { [string]: Phrase } = {}
for _, phrase in QuickChat.PHRASES do
	byId[phrase.id] = phrase
end

function QuickChat.get(id: any): Phrase?
	if typeof(id) ~= "string" then
		return nil
	end
	return byId[id]
end

return QuickChat
