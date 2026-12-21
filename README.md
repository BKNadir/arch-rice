# dotfiles

Bureau Wayland minimal sur **Arch Linux** : **Hyprland** (config Lua, 0.57+) avec une interface
entièrement écrite en **Quickshell**. Style « verre liquide » : surfaces translucides avec
réfraction, animations à ressort.

## Contenu

| Dossier | Rôle |
|---|---|
| `config/quickshell` | Toute l'interface : barre, lanceur, menus, notifications, verrouillage, réglages |
| `config/quickshell/i18n` | Dictionnaires de traduction de l'interface (`<langue>.json`, le texte français sert de clé) |
| `config/hypr` | `hyprland.lua` + `qs-settings.lua` (généré par le panneau Réglages) |
| `config/kitty`, `zshrc`, `bashrc`, `ohmyposh`, `fastfetch`, `nvim`, `vim` | Terminal et shell |
| `config/gtk-3.0`, `gtk-4.0`, `qt6ct` | Thèmes des applications |
| `config/pacman/makepkg.conf` | Pas de paquets `-debug` pour les builds AUR |
| `home/` | `.zshrc`, `.bashrc` |
| `bin/tablet-switch-watch` | Surveille l'interrupteur « écran replié » pour Quickshell |
| `bin/accel-watch` | Lit l'accéléromètre pour la rotation automatique |
| `bin/media-playing-pid` | Super + Q : un lecteur qui joue passe en arrière-plan au lieu d'être fermé |
| `bin/qs-restart` | Redémarre Quickshell proprement (une seule instance), lié dans `~/.local/bin` |
| `system/etc/greetd` | Écran de connexion (tuigreet → `start-hyprland`) |
| `system/etc/udev` | Règle pour lire l'interrupteur « écran replié » (mode tablette) |
| `packages/` | Listes des paquets officiels et AUR |

Les dossiers de `config/` sont reliés à `~/.config/` par des liens symboliques : modifier
`~/.config/quickshell/...` modifie directement le dépôt.

## Installation

Sur un Arch Linux fraîchement installé (base + réseau + un compte avec sudo), **une seule commande** :

```sh
curl -fsSL https://raw.githubusercontent.com/BKNadir/arch-rice/main/bootstrap.sh | bash
```

Le script installe git, récupère le dépôt dans `~/dotfiles`, puis lance `install.sh`, qui :

1. installe les paquets de l'interface (`packages/pacman.txt`), yay, puis les paquets AUR
   (`packages/aur.txt`) ;
2. crée les liens de `config/`, `home/` et `bin/` (les fichiers existants sont sauvegardés dans
   `~/.dotfiles-backup-<date>`) ;
3. configure le système : greetd + tuigreet, règle udev du mode tablette, services (Bluetooth,
   NetworkManager, profils d'énergie, nettoyage du cache pacman) ;
4. règle le compte : zsh par défaut, dossiers utilisateur, fond d'écran par défaut si
   `~/wallpaper` est vide.

Il suffit ensuite de redémarrer. Le script peut être relancé sans risque.

```sh
~/dotfiles/install.sh            # tout (relance possible)
~/dotfiles/install.sh --links    # uniquement les liens
```

Le dépôt ne contient que l'interface (Hyprland, Quickshell, terminal, shell, polices, thèmes) :
les applications personnelles s'installent à part.

## Interface Quickshell

- **Barre** en trois îlots : workspaces (indicateur « goutte »), horloge + morceau en cours
  (égaliseur animé), tray / réseau / Bluetooth / son / batterie / alimentation.
- **Menus** : Wi-Fi, Bluetooth, Son (sorties débranchées masquées), Système (luminosité, batterie,
  mode d'énergie, ne pas déranger), Lecteur (MPRIS + détection PipeWire), Réglages.
- **Aide** (`Super + H`) : fenêtre listant tous les raccourcis par catégorie, avec recherche.
  Elle lit les descriptions des raccourcis de `hyprland.lua` (`Catégorie|Texte[|Touches]`).
- **Réglages**, en cinq catégories (Thème, Animations, Fenêtres, Barre, OLED) : couleur d'accent, opacité du verre, arrondis, taille du texte, animations
  (liquides / rapides / aucune), effet verre, fenêtres élastiques, espacements, options de la barre,
  **mode OLED** (noir pur, décalage anti-marquage, fond noir, assombrissement des fenêtres inactives).
  Enregistrés dans `config/quickshell/settings.json`.
- **Centre de contrôle** (`Super + I`, icône dédiée dans la barre, bouton dans chaque menu,
  entrée du lanceur, ou `qs ipc call control open <page>`) : grande fenêtre en verre avec
  catégories latérales et recherche dans tous les réglages. Réseau et Internet (Wi-Fi, Ethernet,
  VPN, mode avion, détails de connexion), Bluetooth, Son, Écran (luminosité, résolution,
  éclairage nocturne via `hyprsunset`, veille), Fond d'écran & Apparence (thème, galerie
  `~/wallpaper`, icônes, curseur, police), Notifications, Énergie & Batterie, Clavier/souris/tactile,
  Tablette, Applications par défaut et au démarrage, Région & langue, Date & heure, Comptes &
  sécurité (mot de passe, verrouillage, pare-feu), Stockage, Mises à jour (pacman, AUR, Flatpak),
  Confidentialité, Raccourcis clavier, Accessibilité, et Système / À propos.
- **Zone de notification** : icônes des applications d'arrière-plan dans la barre, tiroir
  déroulant pour les icônes cachées (clic du milieu), ordre réorganisable — dans la barre et
  dans le centre de contrôle (Barre → Zone de notification).
- **Interface traduite** (`config/quickshell/I18n.qml`) : 27 langues, choisies dans le centre de
  contrôle (Région & langue) ou automatiques depuis `LANG`, changement immédiat sans redémarrage.
  Le français est la langue source : `I18n.t("texte français")` consulte
  `config/quickshell/i18n/<langue>.json`. Arabe et hébreu passent l'interface en droite-à-gauche.
  La fenêtre d'aide et le centre de contrôle traduisent aussi les descriptions des raccourcis
  (`Catégorie|Texte`) de `hyprland.lua`. Le clavier tactile suit la langue : AZERTY (fr),
  QWERTZ (de), QWERTY (autres), rangées natives en cyrillique, grec, hébreu et arabe.
- Lanceur d'applications, historique du presse-papiers, notifications, OSD du volume,
  écran de verrouillage (PAM), agent polkit, gestion de l'inactivité, fond d'écran (`~/wallpaper`).

## Mode tablette (portable convertible)

Pensé pour l'ASUS ZenBook Flip 13 (UX363EA), écran tactile + stylet.

- **Bascule automatique** quand l'écran est replié (interrupteur lu par `bin/tablet-switch-watch`,
  règle udev `system/etc/udev`), ou forcée dans Réglages → Tablette (Auto / Tablette / PC).
- **Rotation automatique** de l'écran, du tactile et du stylet (accéléromètre lu par `bin/accel-watch`),
  en mode tablette, toujours ou jamais ; verrou de rotation dans la barre.
- **Assistant d'étalonnage** (lancé automatiquement au premier repli de l'écran, ou Réglages → Tablette) :
  replier l'écran / détacher le clavier (détection vérifiée), tenir la tablette dans 4 positions
  (mesure automatique quand elle est immobile, contrôle du quart de tour), une question sur le sens,
  essai libre puis enregistrement, et dépliage pour vérifier le retour en mode PC. La catégorie
  Tablette n'apparaît que si le PC a un accéléromètre ou un écran repliable / clavier détachable.
- **Clavier tactile** en verre (Quickshell + `wtype`) : glisser vers le haut la petite barre en bas
  de l'écran (le clavier suit le doigt), poignée pour le ranger vers le bas, bouton dans la barre, ouverture automatique
  avec le lanceur, et sur l'écran de verrouillage. Les fenêtres remontent au-dessus.
- **Interface agrandie** (barre, menus, textes), clavier et pavé tactile coupés écran replié,
  glisser à 3 doigts sur l'écran pour changer de workspace.

```sh
qs ipc call tablet status            # état : replié, orientation, rotation…
qs ipc call tablet toggle | auto     # forcer / revenir à la détection automatique
qs ipc call tablet keyboard          # afficher / masquer le clavier
qs ipc call tablet lock              # verrouiller la rotation
qs ipc call tablet calibrate         # assistant d'étalonnage
```

## Raccourcis

| Touches | Action |
|---|---|
| `Super + Entrée` | Terminal |
| `Super + H` | **Aide : tous les raccourcis** |
| `Super + Q` | Fermer (un lecteur qui joue, ex. Tidal, passe en arrière-plan) |
| `Super + M` | Afficher / masquer les lecteurs en arrière-plan |
| `Super + D` | Lanceur |
| `Super + V` | Presse-papiers |
| `Super + N` | Menu Wi-Fi |
| `Super + I` | **Centre de contrôle (tous les réglages)** |
| `Super + Shift + I` | Réglages rapides de l'interface |
| `Super + L` | Verrouiller |
| `Super + Ctrl + Q` | Menu d'alimentation |
| `Super + Shift + W` | Fond d'écran au hasard |
| `Super + Shift + S` | Capture d'une zone |
| `Super + Shift + B` | Redémarrer Quickshell |
| `Super + &é"'(§è!çà` | Workspaces 1 à 10 (AZERTY belge) |

## Contrôle en ligne de commande

```sh
qs ipc call panel toggle wifi|bluetooth|audio|system|media|settings
qs ipc call control toggle
qs ipc call control open reseau    # bluetooth | son | ecran | apparence … (voir ControlCenter.qml)
qs ipc call launcher toggle | clipboard
qs ipc call help toggle
qs ipc call settings open oled      # apparence | animations | fenetres | barre | oled
qs ipc call settings toggle oled
qs ipc call settings set accent '"violet"'
qs ipc call wallpaper random
qs ipc call lock lock
```

## Claude Code avec Ollama Cloud

```sh
claude-lama        # Claude Code avec le dernier modèle utilisé
claude-lama -l     # liste les modèles Ollama Cloud compatibles outils, choisit, puis lance
```

Au premier lancement, la clé API (ollama.com/settings/keys) est demandée. Clé et dernier modèle
sont enregistrés dans `~/.config/ollama-cloud/` (droits 600/700), jamais dans ce dépôt.
