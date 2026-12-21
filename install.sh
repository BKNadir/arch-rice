#!/usr/bin/env bash
# Installation des dotfiles (Arch Linux + Hyprland + Quickshell).
#
#   ./install.sh            installe les paquets, crée les liens, configure greetd
#   ./install.sh --links    crée uniquement les liens symboliques
#
# Les fichiers existants sont déplacés dans ~/.dotfiles-backup-<date> avant d'être remplacés.
set -euo pipefail

DOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BACKUP="$HOME/.dotfiles-backup-$(date +%Y%m%d-%H%M%S)"

info() { printf '\033[1;34m::\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m!!\033[0m %s\n' "$*"; }

link() {
    local src="$1" dst="$2"
    if [ -L "$dst" ] && [ "$(readlink -f "$dst")" = "$(readlink -f "$src")" ]; then
        return
    fi
    if [ -e "$dst" ] || [ -L "$dst" ]; then
        mkdir -p "$BACKUP"
        mv "$dst" "$BACKUP/"
        warn "sauvegardé : $dst -> $BACKUP/"
    fi
    mkdir -p "$(dirname "$dst")"
    ln -s "$src" "$dst"
    info "lien : $dst"
}

install_links() {
    for d in "$DOT"/config/*/; do
        d="${d%/}"
        link "$d" "$HOME/.config/$(basename "$d")"
    done
    for f in "$DOT"/home/.[!.]*; do
        link "$f" "$HOME/$(basename "$f")"
    done
    for f in "$DOT"/bin/*; do
        link "$f" "$HOME/.local/bin/$(basename "$f")"
    done
}

install_packages() {
    info "Mise à jour et installation des paquets officiels"
    sudo pacman -Syu --needed - < "$DOT/packages/pacman.txt"

    if ! command -v yay >/dev/null; then
        info "Installation de yay"
        local tmp; tmp="$(mktemp -d)"
        git clone https://aur.archlinux.org/yay-bin.git "$tmp/yay-bin"
        (cd "$tmp/yay-bin" && makepkg -si --noconfirm)
        rm -rf "$tmp"
    fi
    info "Installation des paquets AUR"
    grep -vE '^(yay|yay-bin)$' "$DOT/packages/aur.txt" | yay -S --needed -
}

install_system() {
    info "Écran de connexion greetd + tuigreet"
    sudo install -Dm644 "$DOT/system/etc/greetd/config.toml" /etc/greetd/config.toml
    info "Mode tablette : interrupteur « écran replié » lisible par la session"
    sudo install -Dm644 "$DOT/system/etc/udev/rules.d/70-tablet-switch.rules" /etc/udev/rules.d/70-tablet-switch.rules
    sudo udevadm control --reload && sudo udevadm trigger
    sudo systemctl disable sddm gdm lightdm 2>/dev/null || true
    sudo systemctl enable greetd bluetooth NetworkManager power-profiles-daemon paccache.timer
}

if [ "${1:-}" = "--links" ]; then
    install_links
else
    install_packages
    install_links
    install_system
    info "Terminé. Redémarre pour arriver sur greetd puis Hyprland."
fi
