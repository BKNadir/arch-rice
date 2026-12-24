# simple-arch

[Read in English](README.md)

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

Sur un Arch Linux installé (base + réseau + un compte avec sudo) :

```sh
curl -fsSL https://raw.githubusercontent.com/BKNadir/simple-arch/main/bootstrap.sh | bash
```

Ou avec le script, depuis le dépôt :

```sh
git clone https://github.com/BKNadir/simple-arch.git ~/dotfiles
~/dotfiles/install.sh
```

Le script demande d'abord quels logiciels ajouter (navigateur, bureautique, discussion, jeux, VPN,
yay, Flatpak…) : ce qui est déjà installé est indiqué, et rien n'est ajouté sans être choisi. Il
installe aussi le pilote de la carte graphique détectée.

```sh
~/dotfiles/install.sh --apps   # choisir d'autres logiciels plus tard
~/dotfiles/install.sh --gpu    # voir les pilotes prévus, sans rien installer
```

La liste proposée est dans `packages/apps.txt`.

Redémarrer une fois l'installation terminée.

## Mises à jour

Une icône apparaît dans la barre quand il y a des mises à jour (pacman, l'AUR avec yay ou paru, Flatpak, Snap). Un
clic demande d'abord confirmation, puis installe tout : un paquet qui ne peut pas être mis à jour est
mis de côté, et une notification en donne la liste avec la raison. Une autre icône prévient quand il
faut redémarrer le PC ou fermer la session. Le mot de passe administrateur n'est demandé que si `sudo`
le demande sur cet ordinateur.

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
