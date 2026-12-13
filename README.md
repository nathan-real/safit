# SAFit - Mesure de puissance sur ergocycle par vision haute fréquence

Projet de Fin d'Études (PFE) - ENSC Bordeaux, en partenariat avec la plateforme SMART de l'Université de Bordeaux (encadré par le Pr Laurent Arsac).

## Objectif
Application mobile Flutter permettant de mesurer la puissance mécanique développée sur un ergocycle via la caméra haute fréquence du smartphone (détection de traits à 240 fps) et la fréquence cardiaque via une ceinture Bluetooth Polar H10.

## Équipe
- Nathan Adelmard
- Alex Marot
- Ahmeda Hadi

## Prérequis et installation

1. **Prérequis :**
   - [Flutter SDK](https://docs.flutter.dev/get-started/install) installé et configuré (vérifier avec `flutter doctor`).
   - Un smartphone physique avec le mode développeur activé (recommandé par rapport à l'émulateur en raison de l'utilisation de la caméra haute fréquence et du Bluetooth Low Energy).

2. **Cloner et lancer le projet :**

## Ceinture Polar H10

- Humidifier les électrodes, serrer la sangle sous les pectoraux, clipser le module.
- **Ne pas l'appairer dans les réglages Bluetooth du téléphone** : dans SAFiT, ouvrir **Polar H10 › Rechercher**, puis toucher la ceinture.
- Après usage, déclipser le module pour économiser la pile.
- Sans ceinture (émulateur) : `flutter run --dart-define=CEINTURE_SIMULEE=true`.
