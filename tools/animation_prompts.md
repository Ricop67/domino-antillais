# Animations des coups finals : consignes de génération

Outil : génération d'animation de Roblox Studio (via le Roblox Studio MCP), rig **R15**.
Chaque animation générée est publiée sur Roblox, puis son identifiant est collé dans
`src/shared/FinisherCatalog.luau`, champ `animations` du coup final (ex. `dunk = "1234567"`).
Tant qu'un identifiant est vide, le jeu joue la pose animée par code à la place.

Règles communes :
- Rig R15, personnage tourné vers l'avant (-Z), pieds au sol au début et à la fin.
- Style animé : anticipation marquée, arrêts nets, poses exagérées, retour à l'équilibre à la fin.
- Pas de boucle (Looped = faux). Ajouter des repères (markers) nommés quand indiqué.

## Tonton Dunk (version longue, 16,5 s)

| Moment | Durée | Consigne | Repère |
|---|---|---|---|
| `standUp` | 1,3 s | Un homme costaud, calme, assis sur un tabouret, se lève lentement, se redresse, ajuste son chapeau d'une main, regarde vers le bas devant lui. | — |
| `walkBack` | 3,5 s | Il recule de dix pas en marche arrière, d'abord lents et lourds, puis de plus en plus rapides, bras qui balancent, regard fixé droit devant. | `step` à chaque pas |
| `spinBall` | 1,5 s | Arrêt net, il lève la main droite à hauteur d'épaule, index tendu vers le haut comme pour faire tourner un ballon sur son doigt, léger sourire, buste fier. | — |
| `taunt` | 1,5 s | Il tend le bras droit et pointe le doigt devant lui, lentement, menton levé, puis plie un peu les genoux, prêt à s'élancer. | — |
| `run` | 1,5 s | Il court vers l'avant avec puissance, bras droit en arrière tenant un objet, foulées qui s'allongent. | `step` à chaque appui |
| `jump` | 1,5 s | Grand saut vertical, ralenti : il plie les genoux, s'élance, monte très haut en levant le bras droit tendu au-dessus de la tête, corps cambré. | `apex` en haut du saut |
| `dunk` | 0,3 s | En l'air, il abat le bras droit vers le bas de toutes ses forces, comme pour un dunk au basket. | `hit` à la frappe |
| `land` | 1,4 s | Il retombe accroupi, une main au sol, tête baissée, puis relève lentement la tête avec assurance. | — |

## Les autres coups finals (à faire ensuite, même méthode)

- **Tantie Pilon** : se lever en souriant, soulever un objet très lourd à deux mains au-dessus de la tête en tremblant, frapper vers le bas, essuyer l'objet, sourire.
- **Ti Jean** : sauter d'un rebord, reculer d'un pas, armer la jambe, grand coup de pied, main en visière, clin d'œil.
- **La Ka** : mains posées sur un tambour, trois coups lents, quatre rapides, accélération, mains en l'air, grand coup à deux mains, poing sur le cœur.
- **Le Pêcheur** : plier un filet, tourner le buste en arrière, lancer circulaire ample, tirer une corde d'un coup sec, sourire.
- **Capitaine Yole** : tenir une corde, crier un ordre bras tendu, se pencher en arrière pour l'équilibre, bras en l'air, rire.
- **Vaval** (rig agrandi) : se redresser lentement, lever un poing énorme, l'abattre, rire en reculant, bras écartés, se tasser.
