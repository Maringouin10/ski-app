# SkiTrack

App iOS de suivi de ski (dans l'esprit de Slopes / Skipal).
Cette première version se concentre sur **le suivi des séances** : nombre de descentes, vitesse max, dénivelé, distance, carte et détail de chaque descente.

## Fonctionnalités

- **Enregistrement en direct sur l'iPhone** : GPS + baromètre, continue écran verrouillé.
  - Compteur de vitesse, descentes, vitesse max, dénivelé, distance, altitude, temps de ski.
  - Phase en cours détectée automatiquement : en descente / remontée / à l'arrêt.
  - **Live Activity** : stats sur l'écran verrouillé et dans la Dynamic Island.
  - Sauvegarde automatique toutes les 30 s : si l'app est fermée en pleine journée, la séance est récupérée au prochain lancement.
- **Import Apple Watch** (via Apple Santé) : les séances « Ski » / « Snowboard » de l'app Exercice sont importées avec leur parcours GPS, le cardio et les calories.
- **Fusion iPhone + Watch** : si les deux ont enregistré la même sortie, une seule séance est gardée. La trace de l'iPhone sert de base, les points de la Watch bouchent les trous (perte de GPS), et la Watch apporte cardio et calories.
- **Export vers Santé** des séances enregistrées sur l'iPhone (avec le parcours).
- **Historique** : totaux de la saison, séances par mois, détail avec carte satellite en relief, graphiques d'altitude et de vitesse, liste des descentes (la plus rapide est marquée ⚡), détail de chaque descente.

## Structure

```
project.yml                 Projet Xcode (généré par XcodeGen)
Packages/SkiCore/           Logique pure, testée : détection des descentes,
                            filtrage de la vitesse, fusion de traces
SkiTrack/                   L'app iOS (SwiftUI, SwiftData, HealthKit, MapKit, Charts)
  Services/                 GPS, Santé, Live Activity, enregistrement
  Views/                    Écrans
SkiTrackWidgets/            Extension Live Activity / Dynamic Island
Shared/                     Code commun à l'app et à l'extension
```

### Comment les descentes sont détectées

`RunDetector` lisse l'altitude puis cherche les sommets et les creux avec une hystérésis de 20 m : une descente se termine quand on remonte de plus de 20 m depuis le point le plus bas. Une descente doit faire au moins 30 m de dénivelé. Deux descentes sans remontée entre elles (bosse, replat où l'on pousse) sont fusionnées. Les temps d'arrêt en haut et en bas sont retirés.

La vitesse utilise la vitesse Doppler du GPS quand elle est fiable, et un filtre médian supprime les pics aberrants.

## Lancer le projet (sur un Mac)

Prérequis : Xcode 15 ou plus récent, un iPhone sous iOS 17+.

1. Installe XcodeGen :
   ```bash
   brew install xcodegen
   ```
2. Génère le projet :
   ```bash
   xcodegen generate
   ```
3. Ouvre le projet :
   ```bash
   open SkiTrack.xcodeproj
   ```
4. Dans Xcode, cible **SkiTrack** puis **SkiTrackWidgets** → *Signing & Capabilities* : choisis ton équipe (un compte Apple gratuit suffit pour tester sur ton iPhone). Si l'identifiant `com.maringouin10.SkiTrack` est déjà pris, change-le dans `project.yml`.
5. Branche ton iPhone et lance (⌘R).

> Le GPS, le baromètre, Apple Santé et la Live Activity ne fonctionnent vraiment que sur un iPhone physique. Dans le simulateur, *Features → Location → Freeway Drive* permet de simuler un déplacement (mais pas le dénivelé).

### Tests

La logique de détection est testée indépendamment de l'iPhone :

```bash
cd Packages/SkiCore && swift test
```
