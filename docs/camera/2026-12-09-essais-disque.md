# Essais caméra du 09/12/2026 : disque, détection des secteurs, réglages

Journée d'essais du prototype caméra (écran *Réglage caméra*) sur l'ergocycle.
Objectif : savoir si la mesure de la vitesse du volant par la caméra est fiable,
comprendre pourquoi des traits étaient « sautés », et corriger.

Branche : `fix/camera-exposition-focus`, fusionnée dans `frontend`.

## 1. Rappel : comment on mesure

- La caméra filme le disque du volant en haute vitesse (240 images/s, 1280×720).
- Pour chaque image, l'app calcule la **luminosité moyenne de la zone de
  détection** (le rectangle placé sur l'aperçu).
- `MarkDetector` repère chaque **passage du clair au sombre** (« trait »). Le
  seuil s'adapte tout seul : milieu entre le plus clair et le plus sombre des
  1,5 dernières secondes.
- La vitesse se calcule sur **un tour complet** : temps entre un trait et le
  trait situé *N* traits plus loin (*N* = traits par tour, réglage de
  l'ergocycle).

## 2. Les quatre essais

Les CSV et vidéos sont dans `test_video/` sur le poste de Nathan (hors git :
les vidéos font 30 à 70 Mo). Fichiers : `safit_camera_2026-12-09T<heure>.csv`
et `safit_video_2026-12-09T<heure>.mp4`.

| | 15h53 | 16h29 | 16h55 | 17h20 |
|---|---|---|---|---|
| Disque | 8 traits fins | 4 noirs + 4 blancs | 4 noirs + 4 blancs | 4 noirs + 4 blancs |
| Version de l'app | ancienne | ancienne | nouvelle | nouvelle |
| Exposition / focus bloqués | non / non | non / non | oui / oui | oui / oui |
| Temps de pose, ISO | ? | ? | 4,0 ms, ISO 2528 | 4,0 ms, ISO 1997 |
| Zone (largeur × hauteur) | 0,091 × 0,145 | 0,063 × 0,210 | 0,053 × 0,198 | 0,054 × 0,441 |
| Trous d'images (temps sans image) | 655 (24 %) | 268 (24 %) | **15 (1,2 %)** | 67 (5,9 %) |
| Contraste (sombre ↔ clair) | 0,43 ↔ 0,50 | 0,17 ↔ 0,68 | 0,15 ↔ 0,75 | 0,16 ↔ 0,92 |
| Traits détectés | 257 | 275 | 323 | 277 |
| Secteurs manqués | ~110 | ~13 | 1 | 5 |
| Faux traits | ~50 | 7 (volant arrêté) | 0 | 0 |
| Plus grand écart entre l'instant d'un trait et l'image qui l'a détecté | 18 s (bug) | 0,75 s (bug) | 11,5 ms | 41,5 ms¹ |
| Vitesse max du volant | — | ~400 tr/min | ~460 tr/min | ~460 tr/min |

¹ 15h53 et 16h29 : vraies erreurs (instants à côté, voire dans le futur ; bug
corrigé, §4.1). 16h55 et 17h20 : écart normal. L'instant est celui où le signal
passe sous le milieu ; la détection a lieu un peu plus tard, quand il passe sous
le seuil bas, parfois après un trou d'images.

Notes :
- 16h29 a été enregistré avec `marqueurs_par_tour=8` alors que le disque n'a que
  4 secteurs noirs : les vitesses affichées étaient **divisées par deux**.
- Un « trou » dure presque toujours 20,9 ms (4 images perdues d'un coup). Ces
  trous sont aussi dans la vidéo enregistrée : ils viennent de la caméra, pas de
  l'analyse.

## 3. Conclusions

### 3.1 Le disque : 4 secteurs noirs + 4 blancs (décision)

Les traits fins (15h53) ne marchaient pas : trait fin par rapport à la zone →
contraste de 0,07 seulement, du même ordre que les variations dues au voile du
disque (le fond sombre entre et sort de la zone) → beaucoup de faux traits et de
traits manqués.

Avec des secteurs noir/blanc à 50 % : contraste de 0,5 à 0,75, signal en
créneaux, fronts nets.

**Ne pas passer à 8 secteurs noirs.** À 460 tr/min, un tour dure ~130 ms :

| | 4 noirs + 4 blancs | 8 noirs + 8 blancs |
|---|---|---|
| Durée d'un secteur noir | ~17 ms (4 images) | ~8 ms (2 images) |
| Passage du blanc au noir (80 % → 20 %) | ~8 ms | ~8 ms (ne dépend pas du nombre de secteurs) |
| Contraste à vitesse max | complet | jamais complètement noir |
| Secteur avalé par un trou de 21 ms | parfois | presque à chaque trou |

Le gain serait faible : la vitesse est calculée sur un tour complet, sa
précision dépend du rapport (erreur sur l'instant, ~1 ms) / (durée du tour), pas
du nombre de secteurs. Pour supprimer les secteurs manqués côté disque, il
faudrait au contraire **2 noirs + 2 blancs** (~33 ms par secteur, plus long qu'un
trou), au prix de 2 points par tour.

Les 4 secteurs ne sont pas parfaitement égaux : un des quatre est ~10 % plus
court (motif qui revient tous les 4 intervalles). Sans effet sur la vitesse,
puisqu'elle est calculée sur un tour complet. En revanche, la « Variation
(écart-type) » de l'écran caméra reste un peu élevée à cause de ça.

### 3.2 La caméra filme bien à 240 images/s

Pendant la journée, on a d'abord conclu à tort que seule 1 image sur 4 était
vraiment nouvelle (~60 images/s réelles). **C'était faux** : l'analyse portait
sur toute la vidéo, y compris volant arrêté. Quand le volant tourne, **toutes**
les images consécutives sont différentes, dans les quatre essais.

Ce qui a trompé : scène immobile → images consécutives identiques, sauf un petit
saut de luminosité (~0,03) une image sur 4. Ce saut existe toujours (cause
inconnue : réglage que la caméra applique toutes les 4 images, ou éclairage). Il
causait les faux traits volant arrêté, d'où le contraste minimal à 0,10
(§4.2).

### 3.3 Les trous d'images : la vraie limite

- À vitesse max, un secteur dure ~17 ms ; un trou dure 21 ms. **Tous** les
  secteurs manqués de 16h55 et 17h20 sont des secteurs (noir ou blanc) passés en
  grande partie pendant un trou.
- Le nombre de trous varie beaucoup d'un enregistrement à l'autre, **avec les
  mêmes réglages** : 1,2 % à 16h55, 5,9 % à 17h20 (exposition et focus bloqués
  les deux fois). Entre 16h29 (24 %) et 16h55 (1,2 %), le seul réglage changé
  était le blocage de l'exposition et du focus : c'est le suspect principal,
  mais 17h20 montre que ce n'est pas la seule cause (chauffe du téléphone,
  applis ouvertes, éclairage ?). Voir §6.
- Le compteur « Images perdues » de l'écran caméra permet de le surveiller.

### 3.4 Placer la zone de détection

- **Étroite dans le sens du défilement** : nettement moins large qu'un secteur
  noir (un quart à un tiers). Plus elle est large, plus le passage noir/blanc
  est lent à la traverser (instant moins précis). Si elle est aussi large qu'un
  secteur noir, elle n'est plus jamais complètement noire ; à deux secteurs (un
  noir + un blanc), le signal devient plat et plus rien n'est détecté. Inutile
  de la faire très fine : avec 4 ms de pose, le flou de mouvement (~¼ de secteur
  à vitesse max) fixe la limite de netteté.
- **Longue le long des limites noir/blanc**, sans sortir de la bande peinte
  (garder une marge : le disque se décale un peu en tournant). Plus de pixels =
  moins de bruit, sans surcoût de calcul (l'app lit au plus ~32 × 32 points).
- **Parallèle aux limites des secteurs**, pour qu'une limite recouvre toute la
  zone d'un coup.
- **Vérification** : volant en rotation, la courbe de luminosité doit montrer
  des créneaux (paliers plats, fronts raides). Paliers arrondis ou penchés →
  zone trop large ou de travers ; palier qui ondule → la zone déborde du disque.
- Les zones de 16h55 (0,053 × 0,198) et 17h20 (0,054 × 0,441) sont bonnes :
  passage du blanc au noir en ~8 ms à vitesse max dans les deux cas.

### 3.5 Exposition et lumière

- Temps de pose mesuré : 4,0 ms, soit presque toute la durée d'une image
  (4,17 ms) : la scène est sombre (ISO 2000 à 2500). Plus de lumière sur le
  disque → pose plus courte possible → fronts plus nets, moins de bruit.
- En mode 240 images/s, Android ne permet pas de fixer le temps de pose : seule
  la correction d'exposition (EV) est réglable. Il faut regarder le temps de
  pose affiché pour voir l'effet.

## 4. Changements de code (branche `fix/camera-exposition-focus`)

### 4.1 Instant d'un trait borné — `d5cfe78`

Bug : l'instant d'un trait est calculé avec une droite ajustée sur la descente
du signal. Quand un reflet plaçait le haut de la descente au-dessus de tout le
signal récent, la droite était ajustée sur toute la fenêtre de 1,5 s et donnait
des instants à plusieurs secondes de la réalité, parfois dans le futur (15h53 :
102 traits sur 257 à plus de 20 ms d'erreur).

Correction : l'ajustement ne prend que les 60 dernières ms de descente, et son
résultat doit tomber entre les deux images qui encadrent le seuil ; sinon on
interpole entre ces deux images. Si un trou tombe pendant le passage, l'erreur
reste donc limitée à la durée du trou.

### 4.2 Réglages du détecteur pour le disque à secteurs — `9e1b65f`

| Paramètre | Avant | Après | Pourquoi |
|---|---|---|---|
| `hysteresis` | 0,15 | 0,05 | Après un trait, le signal doit remonter au-dessus de « milieu + hystérésis » pour que le trait suivant compte. Quand un secteur blanc tombe en partie dans un trou, il ne remonte pas assez haut. Le bruit (~2 % du contraste) reste bien sous 5 %. |
| `minContrast` | 0,04 | 0,10 | Supprime les faux traits volant arrêté (saut de ~0,03 une image sur 4). Toujours loin sous le contraste du disque (~0,5). |

⚠ Ces réglages ne conviennent plus à l'ancien disque à traits fins (contraste
~0,07 < 0,10).

### 4.3 Compensation des secteurs manqués — `d1ecbc4`

Quand un secteur passe dans un trou d'images, un trait manque : le tour compté
couvre 5 quarts de tour au lieu de 4, et la vitesse paraît ~20 % trop basse.

Un trait manquant est ajouté au milieu de l'écart si :
1. l'écart vaut 2 fois (± 0,3), ou 3 fois, la médiane des 3 écarts précédents ;
2. **et** un trou d'images a eu lieu pendant cet écart, assez long pour cacher
   un secteur (durée du trou + 2 images ≥ moitié de l'écart habituel).

La condition 2 évite les fausses corrections : quand le volant s'arrête, les
écarts s'allongent beaucoup, mais aucun trou ne peut cacher un secteur aussi
long, donc rien n'est ajouté.

Rejeu des enregistrements avec le détecteur actuel :

| Essai | Secteurs manqués | Traits ajoutés | Arrêt du volant |
|---|---|---|---|
| 16h29 | 12 | 10 | pas touché |
| 16h55 | 1 | 1 | pas touché |
| 17h20 | 5 | 5 | pas touché |

Limites :
- le trait ajouté est estimé, pas mesuré. Avec des secteurs inégaux de ~10 %,
  il peut être décalé de 1 à 2 ms, soit ~1 % d'erreur sur le tour, et seulement
  s'il est le premier ou le dernier trait du tour ;
- la compensation ne marche qu'à partir du 4e trait (il faut 3 écarts de
  référence), ce qui ne gêne pas : au démarrage le volant est lent ;
- elle se coupe avec `MarkDetector(compensateMissed: false)`.

Écran caméra : compteur « Traits ajoutés (manqués) ». CSV : colonne
`traits_ajoutes`.

### 4.4 Écran Réglage caméra — `c5e679f`, `9e1b65f`, `2c83e85`

- Curseur de **correction d'exposition** (EV), affichage du **temps de pose et
  de l'ISO** réellement appliqués.
- Interrupteur **Bloquer la mise au point** (fige l'autofocus à sa position du
  moment ; à activer une fois l'image nette ; relâché à chaque redémarrage de la
  caméra).
- **Zoom de l'aperçu** ×1 / ×2 / ×4, centré sur la zone, pour la placer
  finement (affichage seulement, la caméra et l'analyse ne changent pas).
- Courbe de luminosité et réglages placés juste sous l'aperçu.
- En-tête du CSV : correction d'exposition, état du focus, temps de pose et ISO
  au début de l'enregistrement.

## 5. Réglages à utiliser

- **Traits sur le volant : 4** (un par secteur noir). Réglage dans l'écran
  caméra, enregistré dans les paramètres de l'ergocycle.
- Bloquer l'exposition **et** la mise au point avant d'enregistrer.
- Zone de détection : voir §3.4.
- Le plus de lumière possible sur le disque.

## 6. Questions ouvertes

1. **Le vrai test ne bloque ni l'exposition ni le focus.** Ces blocages
   n'existent que dans l'écran caméra et ne sont pas mémorisés ;
   `RealTestService` démarre la caméra sans eux. À faire : les mémoriser et
   les appliquer au démarrage du test.
2. **Pourquoi le nombre de trous d'images varie** (1,2 % à 5,9 % avec les mêmes
   réglages, 24 % sans blocage). Essai proposé : même éclairage, enregistrer
   avec exposition et focus débloqués puis bloqués, et comparer le compteur
   « Images perdues » ; surveiller aussi la chauffe du téléphone.
3. **Détecteur aveuglé par un reflet** : le seuil s'adaptant au plus clair et au
   plus sombre des 1,5 dernières secondes, un reflet très clair peut empêcher la
   détection pendant jusqu'à 1,5 s (reproduit sur signal simulé). Pas observé
   avec le disque à secteurs, à garder en tête.
4. **Plus de lumière** pour raccourcir le temps de pose (actuellement au maximum).
5. **Rejouer les CSV dans les tests** : mettre les CSV de 16h55 et 17h20
   (~120 Ko chacun) dans `test/fixtures/` avec un test de rejeu, pour que ces
   conclusions restent vérifiées automatiquement.
