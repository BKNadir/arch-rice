# arch-rice

Bureau Wayland pour **Arch Linux** : **Hyprland** (config Lua) avec une interface entièrement
écrite en **Quickshell** (style « verre liquide »), et un **gestionnaire de session** (greeter)
Quickshell aux mêmes couleurs, qui lance Hyprland ou tout autre DE installé (KDE, GNOME, Xfce…).
Interface traduite en 27 langues.

> **Projet en cours de développement** : le dépôt évolue encore, certaines parties peuvent
> changer ou être instables.

## Aperçu

![Bureau](docs/screenshots/desktop.webp)
![Centre de contrôle](docs/screenshots/control-center.webp)
![Lanceur](docs/screenshots/launcher.webp)
![Gestionnaire de session](docs/screenshots/greeter.webp)
![Choix de la session](docs/screenshots/greeter-sessions.webp)

## Installation

Sur un Arch Linux fraîchement installé (base + réseau + un compte avec sudo), une seule commande :

```sh
curl -fsSL https://raw.githubusercontent.com/BKNadir/arch-rice/main/bootstrap.sh | bash
```

Le script récupère le dépôt dans `~/dotfiles` et lance `install.sh`, qui :

- installe les paquets officiels et AUR nécessaires (Hyprland, Quickshell, Plymouth…) ;
- crée les liens de `config/`, `home/`, `bin/` et `applications/` (les fichiers existants sont
  sauvegardés dans `~/.dotfiles-backup-<date>`) ;
- installe le gestionnaire de session Quickshell dans `/usr/share/arch-rice-greeter` (avec sa
  session Hyprland minimale `hyprland.lua` : Quickshell s'affiche en surface de couche plein
  écran, sans fenêtre, à l'échelle de l'écran), son lanceur `/usr/local/bin/arch-rice-greeter`,
  le lanceur de session `/usr/local/bin/arch-rice-greeter-session` (console noire, curseur masqué
  pendant le démarrage de Hyprland, puis écran d'accueil « Bienvenue » affiché immédiatement par
  la configuration légère `quickshell-welcome`, relayé par le DE Quickshell) et la configuration
  greetd (avec repli automatique sur tuigreet si l'interface graphique ne démarre pas) ;
- installe l'écran de démarrage Plymouth `arch-animated` (logo Arch centré sur fond noir),
  ajoute le hook `plymouth` à mkinitcpio et `splash` à la ligne de commande GRUB, puis régénère
  l'initramfs et la configuration GRUB ;
- active les services (greetd, Bluetooth, NetworkManager, profils d'énergie, cache pacman) et la
  règle udev du mode tablette ;
- règle le compte (zsh, dossiers utilisateur, fond d'écran par défaut, thème et traductions du
  greeter).

Il suffit ensuite de redémarrer. Le script peut être relancé sans risque.

```sh
~/dotfiles/install.sh            # tout
~/dotfiles/install.sh --links    # uniquement les liens symboliques
```

**Aperçu du greeter sans se déconnecter** : `~/dotfiles/bin/qs-greeter-demo` (ajouter
`--with-samples` pour voir des sessions d'exemple KDE / GNOME / Xfce).

Le dépôt ne contient que l'interface (Hyprland, Quickshell, greeter, terminal, shell, polices,
thèmes) : les applications personnelles s'installent à part.

## Raccourcis utiles

| Touches | Action |
|---|---|
| `Super + Entrée` | Terminal |
| `Super + D` | Lanceur |
| `Super + I` | Centre de contrôle |
| `Super + H` | Aide : tous les raccourcis |
| `Super + L` | Verrouiller |
| `Super + Ctrl + Q` | Menu d'alimentation |
| `Super + Shift + B` | Redémarrer Quickshell |
