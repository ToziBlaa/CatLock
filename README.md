# CatLock

Verrou anti-chat pour Mac : bloque le clavier et le pad intégrés.
Les périphériques externes et la prise en main à distance (RustDesk) restent libres.

- Maintenir les deux touches ⌘ pendant 1 s : verrouille ou déverrouille.
- Aussi disponible depuis l'icône de la barre des menus (avec une souris externe ou à distance pour déverrouiller).
- Secours : verrouiller l'écran (Touch ID) ou mettre le Mac en veille déverrouille CatLock.

## Installer

```bash
gh repo clone ToziBlaa/CatLock && cd CatLock && ./build.sh
```

L'appli va dans `~/Applications`. Au premier lancement, l'autoriser dans
Réglages Système > Confidentialité et sécurité > Accessibilité.
