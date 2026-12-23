#!/usr/bin/env bash
# Installation des dotfiles (Arch Linux + Hyprland + Quickshell).
#
#   ./install.sh            installe les paquets, crée les liens, configure le système
#   ./install.sh --links    crée uniquement les liens symboliques
#
# Sur une machine neuve, le plus simple est bootstrap.sh (une seule commande, voir README).
# Le script peut être relancé sans risque : il ne refait que ce qui manque.
#
# Les fichiers existants sont déplacés dans ~/.dotfiles-backup-<date> avant d'être remplacés.
set -euo pipefail

[ "$(id -u)" -ne 0 ] || { echo "Lance install.sh avec ton compte utilisateur, pas en root." >&2; exit 1; }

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
    for f in "$DOT"/applications/*.desktop; do
        link "$f" "$HOME/.local/share/applications/$(basename "$f")"
    done
    for f in "$DOT"/dbus/*.service; do
        link "$f" "$HOME/.local/share/dbus-1/services/$(basename "$f")"
    done
    # Folders open in the DE's file manager
    xdg-mime default arch-rice-folder.desktop inode/directory || true
    # KDE, if it is installed too: its own file manager there, and it leaves the GTK theme of the DE alone
    [ -e "$HOME/.config/kde-mimeapps.list" ] ||
        printf '[Default Applications]\ninode/directory=org.kde.dolphin.desktop;\n' > "$HOME/.config/kde-mimeapps.list"
    grep -qs '^\[Module-gtkconfig\]' "$HOME/.config/kded5rc" ||      # KDE 6 still reads this name
        printf '[Module-gtkconfig]\nautoload=false\n' >> "$HOME/.config/kded5rc"
    # KDE writes its icons, cursor and buttons in the GNOME settings: give it its own database
    mkdir -p "$HOME/.config/arch-rice" "$HOME/.config/plasma-workspace/env" "$HOME/.config/plasma-workspace/shutdown"
    printf 'user-db:kde\nuser-db:user\n' > "$HOME/.config/arch-rice/dconf-kde.profile"
    printf 'export DCONF_PROFILE="$HOME/.config/arch-rice/dconf-kde.profile"\n' \
        > "$HOME/.config/plasma-workspace/env/arch-rice-dconf.sh"
    printf '#!/bin/sh\n# Keep the KDE database out of a session opened right after\nsystemctl --user unset-environment DCONF_PROFILE\n' \
        > "$HOME/.config/plasma-workspace/shutdown/arch-rice-dconf.sh"
    chmod +x "$HOME/.config/plasma-workspace/shutdown/arch-rice-dconf.sh"
}

install_packages() {
    info "Mise à jour du système"
    sudo pacman -Syu

    info "Installation des paquets officiels"
    local pkgs=() p local_v repo_v
    while read -r p; do
        [ -z "$p" ] && continue
        if pacman -Q "$p" >/dev/null 2>&1; then
            local_v="$(pacman -Q "$p" | awk '{print $2}')"
            repo_v="$(pacman -Si "$p" 2>/dev/null | awk -F': ' '/^Version/{print $2; exit}')"
            if [ -n "$repo_v" ] && [ "$(vercmp "$local_v" "$repo_v")" -gt 0 ]; then
                warn "$p $local_v est plus récent que le dépôt ($repo_v) : conservé"
                continue
            fi
        fi
        pkgs+=("$p")
    done < <(grep -vE '^\s*(#|$)' "$DOT/packages/pacman.txt")
    printf '%s\n' "${pkgs[@]}" | sudo pacman -S --needed -

    if ! command -v yay >/dev/null; then
        info "Installation de yay"
        local tmp; tmp="$(mktemp -d)"
        git clone https://aur.archlinux.org/yay-bin.git "$tmp/yay-bin"
        (cd "$tmp/yay-bin" && makepkg -si --noconfirm --needed)
        rm -rf "$tmp"
    fi
    info "Installation des paquets AUR"
    grep -vE '^\s*(#|$)' "$DOT/packages/aur.txt" | yay -S --needed --answerdiff None --answerclean None -
}

install_system() {
    info "Gestionnaire de session (greeter Quickshell) et écran de connexion greetd"
    sudo install -Dm644 "$DOT/system/etc/greetd/config.toml" /etc/greetd/config.toml
    # Unlock the GNOME keyring (login keyring) with the login password at session start
    sudo install -Dm644 "$DOT/system/etc/pam.d/greetd" /etc/pam.d/greetd
    # Scheduled user rename (applied before greetd on next boot, from the settings)
    sudo install -Dm755 "$DOT/system/usr/local/bin/arch-rice-rename-user" /usr/local/bin/arch-rice-rename-user
    sudo install -Dm644 "$DOT/system/etc/systemd/system/arch-rice-rename-user.service" /etc/systemd/system/arch-rice-rename-user.service
    sudo systemctl daemon-reload
    sudo install -Dm755 "$DOT/system/usr/local/bin/arch-rice-greeter" /usr/local/bin/arch-rice-greeter
    sudo install -Dm755 "$DOT/system/usr/local/bin/arch-rice-greeter-session" /usr/local/bin/arch-rice-greeter-session
    sudo install -Dm755 "$DOT/system/usr/local/lib/arch-rice/fast-start/lspci" /usr/local/lib/arch-rice/fast-start/lspci
    # Greeter files, outside $HOME so the `greeter` user can read them
    sudo rm -rf /usr/share/arch-rice-greeter
    sudo install -d -m755 /usr/share/arch-rice-greeter
    sudo cp -r "$DOT/config/quickshell-greeter/." /usr/share/arch-rice-greeter/
    sudo cp "$DOT/config/hypr/screens.lua" /usr/share/arch-rice-greeter/      # the same screens as the desktop
    sudo chown -R root:root /usr/share/arch-rice-greeter
    sudo chmod -R u=rwX,go=rX /usr/share/arch-rice-greeter
    # Appearance shared with the greeter: written by the DE (this user), read by `greeter`
    sudo install -d -m755 -o "$USER" -g "$(id -gn)" /var/lib/arch-rice-greeter
    sudo install -d -m755 -o "$USER" -g "$(id -gn)" /var/lib/arch-rice-greeter/i18n
    # Its cache, kept between two starts (greetd's package creates the `greeter` user)
    sudo install -d -m700 -o greeter -g greeter /var/cache/arch-rice-greeter

    info "Écran de démarrage Plymouth (logo Arch animé)"
    sudo rm -rf /usr/share/plymouth/themes/arch-animated
    sudo install -d -m755 /usr/share/plymouth/themes/arch-animated
    sudo install -m644 "$DOT/system/usr/share/plymouth/themes/arch-animated/"* /usr/share/plymouth/themes/arch-animated/
    sudo install -Dm644 "$DOT/system/etc/plymouth/plymouthd.conf" /etc/plymouth/plymouthd.conf
    if [ -f /etc/mkinitcpio.conf ] && ! grep -qE '^[[:space:]]*HOOKS=.*\bplymouth\b' /etc/mkinitcpio.conf; then
        sudo sed -i -E 's/^(HOOKS=\(.*)\budev\b/\1udev plymouth/' /etc/mkinitcpio.conf
    fi
    if [ -f /etc/default/grub ] && ! grep -qE '^GRUB_CMDLINE_LINUX_DEFAULT=.*\bsplash\b' /etc/default/grub; then
        sudo sed -i -E 's/^(GRUB_CMDLINE_LINUX_DEFAULT=")([^"]*)"/\1\2 splash"/' /etc/default/grub
    fi
    # The text console settles at power-on, not for more than a second on the way to the desktop
    if [ -f /etc/default/grub ] && ! grep -qE '^GRUB_CMDLINE_LINUX_DEFAULT=.*\bfbcon=nodefer\b' /etc/default/grub; then
        sudo sed -i -E 's/^(GRUB_CMDLINE_LINUX_DEFAULT=")([^"]*)"/\1\2 fbcon=nodefer"/' /etc/default/grub
    fi
    [ -f /etc/grub.d/10_linux ] && sudo "$DOT/system/boot/quiet-grub.sh"
    if [ -f /boot/grub/grub.cfg ] && command -v grub-mkconfig >/dev/null; then
        sudo grub-mkconfig -o /boot/grub/grub.cfg >/dev/null
    fi
    if command -v mkinitcpio >/dev/null; then
        sudo mkinitcpio -P
    fi

    info "Mode tablette : interrupteur « écran replié » lisible par la session"
    sudo install -Dm644 "$DOT/system/etc/udev/rules.d/70-tablet-switch.rules" /etc/udev/rules.d/70-tablet-switch.rules
    info "Batterie : limite de charge modifiable depuis les réglages"
    sudo install -Dm644 "$DOT/system/etc/udev/rules.d/71-battery-charge-limit.rules" /etc/udev/rules.d/71-battery-charge-limit.rules
    sudo udevadm control --reload && sudo udevadm trigger
    info "Bluetooth : le PC s'annonce comme un ordinateur"
    # BlueZ does not know every chassis ("convertible" for one) and then announces no kind of device at all.
    if [ -f /etc/bluetooth/main.conf ]; then
        local class=0x000104   # desktop computer
        compgen -G "/sys/class/power_supply/BAT*" >/dev/null && class=0x00010c   # laptop
        sudo sed -i -E "s/^#?Class *=.*/Class = $class/" /etc/bluetooth/main.conf
    fi
    sudo systemctl disable sddm gdm lightdm 2>/dev/null || true
    sudo systemctl enable greetd bluetooth NetworkManager power-profiles-daemon paccache.timer

    info "VPN : service Tailscale, réglable sans mot de passe depuis les réglages"
    sudo systemctl enable --now tailscaled || warn "tailscaled n'a pas démarré : il le fera au redémarrage"
    sudo tailscale set --operator="$USER" || warn "Tailscale : relance « sudo tailscale set --operator=$USER » après le redémarrage"
    info "VPN : service ZeroTier, réglable sans mot de passe depuis les réglages"
    "$DOT/bin/qs-vpn" zerotier-setup || warn "ZeroTier : à terminer depuis Réglages > Réseau et Internet"

    info "Thème, fond d'écran et traductions du gestionnaire de session"
    "$DOT/bin/arch-rice-greeter-sync" || true
    printf '%s\n' "$USER" > /var/lib/arch-rice-greeter/last-user 2>/dev/null || true
}

install_my_phone() {
    info "My Phone : service du téléphone"
    (cd "$DOT/my-phone" && cargo build --release --locked)
    install -Dm755 "$DOT/my-phone/target/release/my-phone" "$HOME/.local/bin/my-phone"
}

install_user() {
    info "Dossiers utilisateur (Images, Documents…)"
    xdg-user-dirs-update || true

    if [ "$(getent passwd "$USER" | cut -d: -f7)" != "/usr/bin/zsh" ]; then
        info "Shell par défaut : zsh"
        sudo chsh -s /usr/bin/zsh "$USER"
    fi

    # Fond d'écran : images dans ~/Pictures/wallpaper
    local wall="$HOME/Pictures/wallpaper"
    mkdir -p "$wall"
    if ! find "$wall" -maxdepth 2 -type f \( -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.png' -o -iname '*.webp' \) 2>/dev/null | grep -q .; then
        info "Fond d'écran par défaut : $wall/arch-rice.png"
        mkdir -p "$wall"
        magick -size 3840x2160 -define gradient:angle=135 gradient:'#1b1f3a'-'#5b3a8c' \
            \( -size 3840x2160 radial-gradient:'#7aa2ff66'-'#00000000' \) -compose screen -composite \
            "$wall/arch-rice.png"
    fi

    info "Synchronisation du thème pour le gestionnaire de session"
    "$DOT/bin/arch-rice-greeter-sync" || true
}

if [ "${1:-}" = "--links" ]; then
    install_links
else
    install_packages
    install_links
    install_system
    install_user
    install_my_phone || warn "My Phone n'a pas pu être installé"
    info "Terminé. Redémarre : le gestionnaire de session Quickshell s'affiche, puis Hyprland démarre avec l'interface Quickshell."
    info "Raccourcis : Super + H. Réglages : clic sur l'icône des réglages dans la barre."
fi
