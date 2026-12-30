# CatLock

Verrou anti-chat pour MacBook : bloque le clavier et le pad intégrés.
Les périphériques externes et la prise en main à distance restent libres.

## Utiliser

- Maintenir les deux touches ⌘ pendant 1 s : verrouille ou déverrouille.
- L'icône dans la barre des menus permet aussi de verrouiller et de déverrouiller
  (avec une souris externe ou à distance pour déverrouiller).
- Secours : verrouiller l'écran (Touch ID) ou mettre le Mac en veille déverrouille CatLock.

## Installer

Il faut un MacBook et les outils en ligne de commande d'Xcode (`xcode-select --install`).

```bash
git clone https://github.com/ToziBlaa/CatLock.git && cd CatLock && ./build.sh
```

`build.sh` lance les tests, compile et installe l'appli dans `~/Applications`.
Au premier lancement, l'autoriser dans
Réglages Système > Confidentialité et sécurité > Accessibilité.

Sans certificat « Apple Development », l'appli est signée localement : il faudra
alors redonner cette autorisation après chaque recompilation.

## Confidentialité

L'autorisation Accessibilité permet à une appli de voir tout ce qui est tapé :
voici ce que CatLock en fait.

- Aucune connexion réseau, aucun fichier écrit.
- Les frappes ne sont ni enregistrées ni affichées.
- Quand le verrou est actif, le journal système reçoit le type et l'origine
  matérielle des événements (une ligne par couple), jamais les touches.

## Limites

- Testé sur un seul MacBook, sous macOS 27.
- Repose sur deux fonctions non publiques de macOS. Si une mise à jour les retire,
  CatLock refuse de verrouiller.
- Le bouton d'alimentation / Touch ID n'est pas bloqué.
- Pendant la saisie d'un mot de passe, macOS peut ne pas transmettre les frappes
  aux autres applis : CatLock ne peut alors pas les bloquer.

## Licence

[MIT](LICENSE)
