# Installer SAFiT sur un iPhone, sans Mac

Apple n'autorise la compilation des apps iPhone que sur un Mac. On utilise donc
un Mac prêté par GitHub (GitHub Actions), puis on installe l'app depuis un PC
Windows avec Sideloadly et un identifiant Apple gratuit.

## 1. Préparer le PC Windows (une seule fois)

1. Installer **iTunes** depuis le site d'Apple (apple.com/fr/itunes), **pas**
   la version du Microsoft Store.
2. Installer **Sideloadly** (sideloadly.io).
3. Avoir un **identifiant Apple** (celui d'iCloud convient, gratuit).

## 2. Fabriquer l'app (à chaque nouvelle version)

1. Pousser la branche `iphone` : la compilation démarre toute seule.
   (Quand ce fichier sera sur la branche principale, on pourra aussi la lancer
   à la main : onglet **Actions** › **Build iOS** › **Run workflow**.)
2. Sur github.com, ouvrir le dépôt, onglet **Actions**, puis le build en cours.
3. Attendre 10 à 15 min la coche verte. Une croix rouge = erreur : ouvrir le
   build et copier le message de l'étape en rouge.
4. Ouvrir le build, descendre à **Artifacts**, télécharger **safit-ipa** (.zip)
   et le dézipper : on obtient **safit.ipa**.

## 3. Installer sur l'iPhone

1. Brancher l'iPhone en USB, répondre **« Se fier à cet ordinateur »**.
2. Ouvrir Sideloadly, glisser **safit.ipa**, taper l'identifiant Apple, **Start**.
   Sideloadly demande le mot de passe et parfois un code reçu sur l'iPhone.
3. Sur l'iPhone (la première fois) :
   - **Réglages › Confidentialité et sécurité › Mode développeur** : activer,
     puis redémarrer (iOS 16 et plus) ;
   - **Réglages › Général › VPN et gestion de l'appareil** : toucher
     l'identifiant Apple, puis **Faire confiance**.
4. Ouvrir SAFiT, accepter l'accès à la caméra.

## À savoir

- Avec un identifiant Apple gratuit, l'app **expire au bout de 7 jours** :
  refaire l'étape 3.2 (les données sont gardées). 3 apps installées ainsi au
  maximum en même temps.
- Si Sideloadly refuse l'identifiant de l'app (`fr.ensc.safit` déjà pris),
  cocher dans ses options avancées le changement automatique d'identifiant
  (« Change bundle ID »).
- Les CSV et vidéos de l'écran **Réglage caméra** sont dans l'app **Fichiers**
  › Sur mon iPhone › SAFiT.

## La caméra sur iPhone

Même fonctionnement que sur Android (`ios/Runner/HighSpeedCameraPlugin.swift`,
même pont que `HighSpeedCameraPlugin.kt`) : mode le plus rapide disponible
(240 images/s en 1280×720 sur les iPhone récents), luminosité moyenne de la
zone de détection pour chaque image.

Différence : iOS donne directement chaque image filmée, on la lit sans passer
par un encodeur vidéo. Il ne devrait donc pas y avoir les « trous d'images »
d'Android (4 images perdues d'un coup). À vérifier lors du premier essai avec
le compteur « Images perdues » de l'écran **Réglage caméra**.

Ce code n'a pas encore été essayé sur un vrai iPhone : premier essai à faire
dans l'écran Réglage caméra (aperçu, courbe de luminosité, traits détectés)
avant un vrai test.
