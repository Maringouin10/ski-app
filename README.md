# SkiTrack

App iOS de suivi de ski (dans l'esprit de Slopes / Skipal).
Cette première version se concentre sur **le suivi des séances** : nombre de descentes, vitesse max, dénivelé, distance, carte et détail de chaque descente.

## Fonctionnalités

- **Enregistrement en direct sur l'iPhone** : GPS + baromètre, continue écran verrouillé.
  - Compteur de vitesse, descentes, vitesse max, dénivelé, distance, altitude, temps de ski.
  - Phase en cours détectée automatiquement : en descente / remontée / à l'arrêt.
  - **Live Activity** : stats sur l'écran verrouillé et dans la Dynamic Island.
  - Sauvegarde automatique toutes les 30 s : si l'app est fermée en pleine journée, la séance est récupérée au prochain lancement.
- **App Apple Watch** (`SkiTrackWatch`) : autonome, elle marche sans l'iPhone. Elle lance une séance « Ski alpin » dans Santé (GPS, baromètre, cardio, calories) et affiche en direct la vitesse, le nombre de descentes, la vitesse max, le dénivelé, la distance, l'altitude et le cardio, sur trois pages (vitesse, statistiques, commandes pause/terminer). Un petit tap au poignet signale chaque nouvelle descente. À la fin, la séance est enregistrée dans Santé avec son parcours ; l'iPhone l'importe et la fusionne avec sa propre trace.
- **Import Apple Watch** (via Apple Santé) : les séances « Ski » / « Snowboard » de l'app Exercice sont importées avec leur parcours GPS, le cardio et les calories.
- **Fusion iPhone + Watch** : si les deux ont enregistré la même sortie, une seule séance est gardée. La trace de l'iPhone sert de base, les points de la Watch bouchent les trous (perte de GPS), et la Watch apporte cardio et calories.
- **Export vers Santé** des séances enregistrées sur l'iPhone (avec le parcours).
- **Carte 3D des stations** (onglet Carte) : choix de la montagne en haut (**Bromont**, **Mont Orford** et **Mont Saint-Bruno**), relief satellite en 3D, pistes tracées dans leur couleur (verte, bleue, noire ; double noire avec un liseré rouge ; hors-piste en orange pointillé) et remontées. Deux fonds au choix : **Satellite**, ou **Relief** (fond clair avec ombrage du terrain et courbes de niveau tous les 10 m, une marquée tous les 50 m avec son altitude quand on zoome, d'après le LiDAR de Ressources naturelles Canada), toujours en 3D. L'épaisseur des traits s'adapte au zoom. Un toucher sur une piste ou une remontée affiche son nom et sa longueur ; la légende du bas sert de filtre. Les noms apparaissent quand on zoome.
- **Reconnaissance des pistes** : chaque descente est comparée aux pistes de la station (Bromont, Orford ou Saint-Bruno) pour retrouver celle où tu as skié. Elle porte le nom de la piste au lieu de « Descente 6 », et si tu as changé de piste en route : « Brome puis Saskatoon ». Un bloc « Tes pistes » donne la piste la plus descendue, la plus rapide et le plus gros dénivelé, avec le détail par piste.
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
SkiTrackWatch/              App Apple Watch (watchOS 10)
SharedSensors/              GPS et baromètre, partagés entre l'iPhone et la montre
Shared/                     Code commun à l'app et à l'extension
Tools/build_resort.py       Fabrique les données d'une station à partir d'OpenStreetMap
Tools/build_terrain.py      Ajoute le relief : courbes de niveau et ombrage (LiDAR)
```

### Ajouter une station

Les pistes viennent d'OpenStreetMap (© contributeurs OpenStreetMap, licence ODbL) et sont embarquées dans l'app (`Packages/SkiCore/Sources/SkiCore/Resources/<station>.json`), donc la carte marche sans réseau en montagne. Pour en ajouter une : récupère les données avec la requête Overpass décrite en tête de `Tools/build_resort.py`, lance le script, puis ajoute l'identifiant de la station dans `ResortCatalog.all` (`Resort.swift`). Pour le mode Relief, lance ensuite `Tools/build_terrain.py <station>` : il lit le modèle de terrain LiDAR de Ressources naturelles Canada (1 m, sol nu) sur la zone de la station et en tire les courbes de niveau et l'ombrage dans le même fichier. Hors Canada il faudra une autre source d'altitudes. Les couleurs viennent du tag OSM `piste:difficulty` : la qualité de la carte dépend donc de la complétude d'OSM pour la station.

### Comment la piste est reconnue

`PisteMatcher` cherche pour chaque point GPS la piste la plus proche (à moins de 40 m). Quand deux pistes sont presque aussi proches (croisement, pistes parallèles), il garde celle qu'on suivait déjà. Les portions de moins de 80 m (ou 12 % de la descente) sont absorbées par leurs voisines, pour qu'un croisement ne compte pas comme un changement de piste. Si moins de la moitié de la descente suit une piste connue (hors-piste, station absente), la descente garde son numéro. Les pistes fermées ne sont jamais proposées. Testé sur la géométrie réelle de chaque station : des skieurs simulés avec du bruit GPS de ±8 m sur chaque piste, retrouvées dans la grande majorité des cas.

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
4. Dans Xcode, cibles **SkiTrack**, **SkiTrackWidgets** puis **SkiTrackWatch** → *Signing & Capabilities* : choisis ton équipe (un compte Apple gratuit suffit pour tester sur ton iPhone). Si l'identifiant `com.maringouin10.SkiTrack` est déjà pris, change-le dans `project.yml`.
5. Branche ton iPhone et lance (⌘R). L'app de la montre s'installe avec celle de l'iPhone (sur la montre jumelée) ; pour la tester seule, choisis le schéma **SkiTrackWatch** et ta montre comme destination.

> Le GPS, le baromètre, Apple Santé et la Live Activity ne fonctionnent vraiment que sur un iPhone physique. Dans le simulateur, *Features → Location → Freeway Drive* permet de simuler un déplacement (mais pas le dénivelé).

### Tests

La logique de détection est testée indépendamment de l'iPhone :

```bash
cd Packages/SkiCore && swift test
```
