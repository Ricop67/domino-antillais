# Domino Antillais — Roblox

Jeu Roblox de domino antillais (Martinique, Guadeloupe, Guyane) : table avec nappe madras,
claquer des dominos, tchatche en créole, règles locales (boudé, cochon, capot).
Développeur solo. Sortie discrète le 20 décembre 2026 (reportée du 13 par le propriétaire, le 29 nov.).

## Stack et commandes
- Rojo (sync VS Code → Studio) : `rojo serve` (tourne en permanence dans un autre terminal, ne pas le lancer toi-même)
- Tests hors Studio avec Lune : `lune run tests/rules`, `lune run tests/bots`, `lune run tests/simulate`, `lune run tests/client`, `lune run tests/table3d`, `lune run tests/lobby`, `lune run tests/data`, `lune run tests/chat`, `lune run tests/shop`, `lune run tests/jewels`, `lune run tests/studio`, `lune run tests/finishers` et `lune run tests/animation`
- Lint : `selene src tests`
- Format : `stylua src tests`
- Après CHAQUE modification de code : lancer stylua, selene, puis les tests Lune concernés. Ne jamais dire
  « terminé » si un test ou le lint échoue ; donner la sortie exacte.
- Le code se modifie UNIQUEMENT dans `src/`. Jamais dans Studio.

## Conventions Rojo
- `X.server.luau` = Script, `X.client.luau` = LocalScript, `X.luau` = ModuleScript, dossier + `init.luau` = ModuleScript.
- `src/server` → ServerScriptService.Server
- `src/client` → StarterPlayer.StarterPlayerScripts.Client
- `src/shared` → ReplicatedStorage.Shared
- `tests/` n'est PAS synchronisé dans Roblox (tests Lune uniquement).

## Arborescence cible
src/
  server/
    Main.server.luau   (branchement des RemoteEvents, création des tables)
    Lobby.luau         (salon : Jouer, tables privées avec code, quitter, reprise ; testable sous Lune)
    GameService.luau   (une table : sièges, tours, timer, bots, déconnexion ; dépendances injectées, testable sous Lune)
    PlayerStats.luau   (stats, pièces, validation des réglages ; pur, testé sous Lune)
    ChatService.luau   (tchatche : phrase connue + anti-spam ; pur, testé sous Lune)
    Services/  DataService.luau (ProfileStore : chargement, verrou de session, sauvegarde, achats en pièces)
               ShopService.luau (Game Passes Robux : possession vérifiée par le serveur)
               BotAvatarService.luau (avatars des bots « tontons et tatas », fabriqués au démarrage dans ReplicatedStorage)
    Packages/  ProfileStore.luau (dépendance externe v1.0.3, Apache-2.0, NE PAS MODIFIER ;
               exclue de stylua/selene ; licence dans ProfileStore-LICENSE.txt)
  shared/
    Rules/     RulesEngine.luau, RulesConfig.luau, TileDefs.luau
    Bot/       BotAI.luau
    Remotes.luau
    QuickChat.luau     (les 12 phrases créoles prédéfinies : id, texte, sens ; pur)
    ClothCatalog.luau  (nappes madras : motifs générés par code, prix (gratuit / pièces / Robux), GAME_PASS_IDS ; pur)
    JewelCatalog.luau  (bijoux en or créoles : récompenses d'exploits débloquées par les stats, jamais vendus ; pur)
    FinisherCatalog.luau (9 coups finals façon animé : minutage long/court, style de casse, prix, évènements ; pur)
    PackOdds.luau      (chances affichées des sacs madras ; copie de PlayerStats.PACK_ODDS, vérifiée par les tests)
  client/
    Main.client.luau
    Controllers/  GameClient.luau (état + clics, sans API Roblox, testable sous Lune),
                  LobbyClient.luau (salon, testable sous Lune) + LobbyView.luau (menu, code privé),
                  PlayerDataClient.luau (réglages sauvegardés, résumé pièces/victoires ; testable sous Lune),
                  TutorialClient.luau (tutoriel 30 s, testable) + TutorialView.luau,
                  ChainLayout.luau, TableLayout3D.luau, CameraOrbit.luau, DeviceProfile.luau, ClientSettings.luau,
                  EffectsConfig.luau (purs, testés sous Lune),
                  HandAnimator3D.luau (vraie main et vrai bras de l'avatar, étirés depuis l'épaule, qui posent et claquent le domino),
                  Finisher.luau (jauge du coup final, seuil de la casse ; pur, testé sous Lune),
                  FinisherTimeline.luau (horloge des cinématiques : arrêt sur image, passer, 3 flashs/s max ; pur),
                  FinisherEngine.luau (moteur commun des coups finals : barres, lignes de vitesse, impact, FOV, phrase…),
                  Finishers/ (un script par coup final + _Kit : caméras, accessoires, ondes, feux d'artifice,
                              aura Saiyan ; _TontonMoves : feuille d'animation de Tonton Dunk, pure et testée),
                  AvatarActor.luau (l'avatar du gagnant, R15 ou R6 : poses, déplacement, clips d'images clés),
                  KeyframeClip.luau (animation par images clés : courbes souples, dépassement, retard ; pur, testé),
                  JointPose.luau (articulations d'avatar : anciennes Motor6D ou nouvelles AnimationConstraint),
                  TableBreak3D.luau (casse : morceaux, moitiés, fleur, étoile, envol, eau, confettis, aspiration ; réparation),
                  FinisherClient.luau (écran Coups finals, testable) + FinisherView.luau (cartes, « Voir »),
                  PackClient.luau (sacs madras gratuits, testable) + PackView.luau (ouverture animée),
                  VfxConfig.luau (identifiants des textures d'effets générées ; vides = effets simples),
                  SeatAvatars.luau (vrais avatars assis autour de la table 3D, copies locales),
                  LakouScene.luau (décor « lakou le soir » : case créole, guirlande, cocotiers, lumière),
                  TableView.luau (interface 2D par-dessus la table), Board2D.luau / Board3D.luau (table 2D ou 3D,
                  même interface, choisie par le réglage Affichage), HandUI.luau, DominoTile.luau, MadrasBackground.luau,
                  Effects.luau (sons + secousse + voix de tchatche, SoundIds dans EffectsConfig),
                  QuickChatWheel.luau (roue de tchatche ; bulles affichées par TableView),
                  ShopClient.luau (boutique, testable sous Lune) + ShopView.luau (cartes des nappes),
                  JewelClient.luau (écran Bijoux, testable sous Lune) + JewelView.luau (cartes et avancement)
tools/
  generate_sounds.py (sons originaux du jeu, synthétisés : python tools/generate_sounds.py)
  finisher_sounds.py (bandes-son des coups finals, longue et courte, calées sur FinisherCatalog)
  generate_vfx.py    (textures d'effets : impact manga, traits de vitesse, fumée et flamme animées, kira, confetti)
  animation_prompts.md (consignes pour générer les vraies animations des coups finals, moment par moment)
  generate_images.py (icône, vignettes, icônes des Game Passes ; motifs lus dans ClothCatalog : python tools/generate_images.py)
assets/
  sounds/         (11 WAV générés dont chatPop et tableBreak, + finishers/ : 18 bandes-son des coups finals, à importer dans Roblox ; identifiants dans EffectsConfig.SOUND_IDS ;
                   voix de la tchatche reportées : bulle + « pop » en attendant)
  images/         (PNG générés : icon, thumb_*, pass_<nappe> ; à importer sur create.roblox.com)
  vfx/            (textures d'effets générées, à importer ; identifiants dans VfxConfig.TEXTURES)
tests/
  rules.luau      (tests unitaires des règles)
  simulate.luau   (10 000 parties bot contre bot)
  bots.luau       (légalité, anti-triche, tournoi easy / normal / tonton)
  client.luau     (GameClient avec faux serveur + intégration avec GameService)
  table3d.luau    (chaîne sur le plateau 3D, dominos debout, avatars assis, caméra qui tourne, choix 2D/3D)
  lobby.luau      (salon avec de vraies tables : Jouer, tables privées, quitter, reprise ; client du salon)
  data.luau       (stats, pièces, validation des réglages, réglages sauvegardés côté client)
  chat.luau       (phrases, garde-fou mots interdits, anti-spam, diffusion à la seule table)
  shop.luau       (prix, achats serveur, nappes possédées, boutique client avec faux serveur)
  jewels.luau     (déblocage par les stats, bijou porté validé, visible à la table, écran Bijoux)
  studio.luau     (raccourcis de test Studio : F2 tout débloquer, F3 coup final)
  finishers.luau  (catalogue, minutage, bandes-son, possession, écran Coups finals, sacs madras)
  animation.luau  (moteur d'images clés ; Tonton Dunk : limites du corps, aucun à-coup, dunk calé, dix pas)
  lib/            (horloge virtuelle, hasard reproductible, chaînes réelles, projection caméra)

## Conventions Luau
- `--!strict` en tête de chaque fichier. Types exportés (`export type`) pour Tile, Hand, TableState, Move, Config.
- Noms de modules en PascalCase, variables et fonctions en camelCase, constantes en UPPER_SNAKE.
- Identifiants en anglais, commentaires en français, courts.
- `task.wait`/`task.spawn`/`task.delay`, jamais `wait`/`spawn`/`delay`. Aucune API dépréciée.
- Pas de variables globales. Un module = une responsabilité.

## Contrat des modules purs (CRITIQUE)
`shared/Rules/*` et `shared/Bot/*` doivent tourner à la fois dans Roblox ET dans Lune :
- AUCUN `require` dans ces fichiers. Les dépendances (config, RulesEngine pour le bot) sont passées en paramètre.
- AUCUNE API Roblox (pas de game, Instance, workspace, task, Random.new, Vector3…).
- Le hasard est injecté : une fonction `rng(min, max): number` passée en argument
  (Roblox : basée sur Random.new() ; Lune : seed fixe pour des tests reproductibles).
- État immuable autant que possible : `applyMove(state, move) -> newState`.
- Les tests Lune chargent ces fichiers par chemin et leur passent les dépendances.

## Architecture (serveur autoritaire)
- Le serveur décide de tout : distribution, ordre des tours, légalité, score, fin de manche/partie.
- Machine à états par table : Waiting → Dealing → Playing → RoundEnd → MatchEnd.
- Plusieurs tables par serveur (4 à 6), serveur de 16 à 24 joueurs.
- Tour de 15 s ; au timeout, le bot joue à la place du joueur.
- Places vides : remplies par des bots après 10 s. Jamais d'attente de 4 humains.
- Déconnexion : un bot prend la place immédiatement ; le joueur peut la reprendre dans les 60 s (ré-envoi de sa main).
- Sauvegarde avec ProfileStore (verrou de session). Stats : victoires, manches, cochons infligés/subis, pièces.

## Anti-triche (règles non négociables)
- Les mains des autres joueurs ne sont JAMAIS répliquées : pas dans ReplicatedStorage, pas en attributs,
  pas en Values. Chaque client reçoit uniquement SA main via `RemoteEvent:FireClient`.
- Le client envoie seulement une intention : `{ tileId: number, side: "left" | "right" }`.
- Le serveur vérifie : c'est bien son tour, il possède le domino, le coup est légal, plafond de requêtes
  (ex. 5 par seconde). Toute requête invalide est ignorée, sans erreur.
- Mélange et distribution uniquement côté serveur.

## Règles du jeu (tout dans RulesConfig)
Préréglage par défaut « Martinique à 4 » (choix du propriétaire le 29 nov. : tables à 4 chaises) : mêmes règles que
« Martinique » ci-dessous, mais 4 joueurs chacun pour soi, 7 dominos chacun, les 28 dominos distribués.
Préréglage « Martinique » (à 3, gardé et testé) :
- Double-six, 28 dominos. 3 joueurs, 7 dominos chacun, les 7 restants ne sont pas utilisés (pas de pioche).
- Premier coup : 1re manche, le plus haut double ouvre (et doit être posé) ; ensuite le gagnant de la manche
  précédente ouvre avec le domino de son choix (après une manche nulle : de nouveau le plus haut double).
- Boudé : un joueur qui ne peut pas jouer passe son tour sans piocher (effet sonore : toc toc sur la table).
- Blocage (tout le monde boudé) : la main au plus petit total gagne ; égalité au plus petit total = manche nulle.
- Partie : le premier à 3 manches gagne. Les joueurs à 0 manche deviennent ses « cochons ».
- Capot : activé. Gagner la partie sans qu'aucun autre joueur n'ait gagné de manche (3-0). Pas de bonus :
  annoncé en fin de partie et compté dans les stats.
- Mode 4 joueurs en équipes : hors MVP (teamsEnabled = false).
Ne JAMAIS coder une règle en dur : tout passe par RulesConfig, avec un préréglage par île.

## Bots
3 niveaux : `easy` (coup légal aléatoire), `normal` (pose le domino le plus lourd, garde la variété
de numéros), `tonton` (en plus : bloque le joueur suivant, compte les numéros déjà joués).
Un bot ne lit QUE les informations qu'un humain aurait (sa main + table + historique). Pas de triche des bots.

## Tchatche
Pas de chat libre (le chat Roblox exige une vérification d'âge depuis 2026). Roue de 8 à 12 phrases créoles
PRÉDÉFINIES → bulle au-dessus du joueur + son de voix. Phrases propres uniquement (pas d'insultes ni de vulgarité).

## Contraintes Roblox (obligatoires)
- Pas d'alcool (pas de rhum, pas de bouteilles, aucune référence).
- Pas d'argent réel, pas de mises : les pièces se gagnent en jouant et ne se misent JAMAIS sur une partie.
- Pas de boîtes aléatoires payantes.
- Pas de marques, pas de musique commerciale (uniquement la bibliothèque audio Roblox ou des créations originales).

## Périmètre MVP
DEDANS : moteur de règles, bots, une table (madras, claquer, son, tremblement de caméra), bouton « Jouer »
qui met en partie immédiatement, table privée avec code, déconnexion/reprise, tchatche prédéfinie,
sauvegarde des stats, interface mobile d'abord (en français), tutoriel de 30 s, fin de partie cochon/capot simple.
Boutique de nappes : ajoutée à la demande du propriétaire (cosmétique uniquement : pièces gagnées en jouant
ou Game Pass Robux ; jamais de pièces vendues, jamais de hasard payant).
Bijoux en or : ajoutés à la demande du propriétaire. Récompenses d'exploits uniquement (stats sauvegardées),
portés au poignet de la main 3D et vus par toute la table ; jamais vendus.
Coup final et casse de table : ajoutés à la demande du propriétaire. Jauge sur le dernier domino qui fait gagner
la partie ; jauge réussie = la table casse (purement visuel, vu par toute la table, jamais par un bot ni un appui long).
Coups finals façon animé (fiche « finishers en style anime ») : 9 coups finals cosmétiques (Kout Tonnè gratuit, d'autres
en pièces gagnées en jouant ou en Game Pass, Vaval et Soucougnan pendant le Carnaval). Version longue la 1re fois,
courte ensuite, bouton « passer », effets réduits, 3 flashs/s max. Animés par code en attendant de vraies animations.
Sacs madras (booster version A) : GRATUITS, gagnés en jouant (1 de bienvenue, puis 1 toutes les 3 parties), tirage au
serveur, chances affichées. Jamais vendus (pas de boîte aléatoire payante). Booster version B : en réserve.
Ajouts du 29 nov. (demande du propriétaire), dans cet ordre : 1) tête qui tourne (regard visible par la table),
2) animations de table (brassage, lever ses dominos, vie à la table, réactions), 3) place de bourg où l'on marche,
avec 4 à 6 tables partagées (on s'assoit pour jouer ; « Jouer » reste), 4) mode tournage + scénario de bande-annonce.
Précisions du 29 nov. (captures d'un autre jeu de domino comme référence d'ambiance, sans copier son décor) :
vrai personnage qui marche et s'assoit sur une chaise (« Rejoindre le jeu », touche E / appui), caméra 3e personne
libre + bouton vue « par les yeux », 4 chaises et 4 joueurs par table, décor « lakou du soir » (palissade tôle et bois,
guirlande, manguier, cocotiers, fanions madras ; 4 à 6 tables), au-dessus des têtes : nom + titre créole gagné avec
les victoires (ex. Ti-moun → Joueur → Tonton → Maître domino) et icône pour les bots.
HORS MVP (ne pas coder sauf demande explicite) : pouvoirs qui changent la partie (mode Pouvwa, après la sortie),
autres articles de boutique, pass VIP, classement Elo, tournois, quêtes, autres langues, musique dynamique.

## Raccourcis de test (Roblox Studio uniquement)
F2 = stats de tous les bijoux + 1000 pièces ; F3 = coup final préparé (en partie, après le premier domino) ;
F4 = galerie : joue le coup final suivant sur la table (en 3D, hors partie en cours).
Le serveur n'écoute `StudioDebug` que si `RunService:IsStudio()` : inactif sur les vrais serveurs.

## Façon de travailler
- Petites étapes : un module à la fois, testé avant de passer au suivant.
- Avant d'ajouter une dépendance externe : demander.
- Proposer un message de commit à la fin de chaque étape validée.
- Performances : viser les téléphones Android d'entrée de gamme. VFX côté client, désactivables.