# dotfiles

Bureau Wayland minimal sur **Arch Linux** : **Hyprland** (config Lua, 0.57+) avec une interface
entièrement écrite en **Quickshell**. Style « verre liquide » : surfaces translucides avec
réfraction, animations à ressort.

## Contenu

| Dossier | Rôle |
|---|---|
| `config/quickshell` | Toute l'interface : barre, lanceur, menus, notifications, verrouillage, réglages |
| `config/hypr` | `hyprland.lua` + `qs-settings.lua` (généré par le panneau Réglages) |
| `config/kitty`, `zshrc`, `bashrc`, `ohmyposh`, `fastfetch`, `nvim`, `vim` | Terminal et shell |
| `config/gtk-3.0`, `gtk-4.0`, `qt6ct` | Thèmes des applications |
| `config/pacman/makepkg.conf` | Pas de paquets `-debug` pour les builds AUR |
| `home/` | `.zshrc`, `.bashrc` |
| `bin/qs-restart` | Redémarre Quickshell proprement (une seule instance), lié dans `~/.local/bin` |
| `system/etc/greetd` | Écran de connexion (tuigreet → `start-hyprland`) |
| `packages/` | Listes des paquets officiels et AUR |

Les dossiers de `config/` sont reliés à `~/.config/` par des liens symboliques : modifier
`~/.config/quickshell/...` modifie directement le dépôt.

## Installation

```sh
git clone <ce dépôt> ~/dotfiles
cd ~/dotfiles
./install.sh            # paquets + liens + greetd
./install.sh --links    # uniquement les liens
```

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
- Lanceur d'applications, historique du presse-papiers, notifications, OSD du volume,
  écran de verrouillage (PAM), agent polkit, gestion de l'inactivité, fond d'écran (`~/wallpaper`).

## Raccourcis

| Touches | Action |
|---|---|
| `Super + Entrée` | Terminal |
| `Super + H` | **Aide : tous les raccourcis** |
| `Super + D` | Lanceur |
| `Super + V` | Presse-papiers |
| `Super + N` | Menu Wi-Fi |
| `Super + I` | Réglages de l'interface |
| `Super + L` | Verrouiller |
| `Super + Ctrl + Q` | Menu d'alimentation |
| `Super + Shift + W` | Fond d'écran au hasard |
| `Super + Shift + S` | Capture d'une zone |
| `Super + Shift + B` | Redémarrer Quickshell |
| `Super + &é"'(§è!çà` | Workspaces 1 à 10 (AZERTY belge) |

## Contrôle en ligne de commande

```sh
qs ipc call panel toggle wifi|bluetooth|audio|system|media|settings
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
ollama-cloud-key                         # enregistre la clé (ollama.com/settings/keys), une seule fois
claude-ollama                            # Claude Code sur Ollama Cloud (modèle glm-5.3-flash)
OLLAMA_CLAUDE_MODEL=kimi-k2.7-code claude-ollama   # autre modèle
```

La clé est stockée dans `~/.config/ollama-cloud/api-key` (droits 600), jamais dans ce dépôt.
