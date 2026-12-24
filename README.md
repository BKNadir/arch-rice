[Lire en français](README.fr.md)

# simple-arch

A Wayland desktop for **Arch Linux**: **Hyprland** (Lua configuration) with an interface written
entirely in **Quickshell** ("liquid glass" style), and a matching Quickshell **login screen**
(greeter) that starts Hyprland or any other installed desktop (KDE, GNOME, Xfce…).
The interface is translated into 27 languages.

> **Work in progress**: this repository is still changing, and some parts may change or be
> unstable.

## Preview

![Desktop](docs/screenshots/desktop.webp)
![Control center](docs/screenshots/control-center.webp)
![Launcher](docs/screenshots/launcher.webp)
![Login screen](docs/screenshots/greeter.webp)
![Session choice](docs/screenshots/greeter-sessions.webp)

## Installation

On an installed Arch Linux (base system, network and an account with sudo):

```sh
curl -fsSL https://raw.githubusercontent.com/BKNadir/simple-arch/main/bootstrap.sh | bash
```

Or with the script, from the repository:

```sh
git clone https://github.com/BKNadir/simple-arch.git ~/dotfiles
~/dotfiles/install.sh
```

The script first asks which programs to add (browser, office, chat, games, VPN, yay, Flatpak…):
those already installed are marked, and nothing is added unless you choose it. It also installs the
driver for the graphics card it detects.

```sh
~/dotfiles/install.sh --apps   # choose other programs later
~/dotfiles/install.sh --gpu    # show the drivers needed, without installing anything
```

The programs offered are listed in `packages/apps.txt`.

Restart once the installation is finished.

## Useful shortcuts

| Keys | Action |
|---|---|
| `Super + Enter` | Terminal |
| `Super + D` | Launcher |
| `Super + I` | Control center |
| `Super + H` | Help: all the shortcuts |
| `Super + L` | Lock |
| `Super + Ctrl + Q` | Power menu |
| `Super + Shift + B` | Restart Quickshell |
