#!/usr/bin/env bash
# Installation des dotfiles (Arch Linux + Hyprland + Quickshell).
#
#   ./install.sh            installe les paquets, crée les liens, configure le système
#   ./install.sh --links    crée uniquement les liens symboliques
#   ./install.sh --apps     choisit des logiciels à ajouter (navigateur, bureautique, VPN…)
#   ./install.sh --gpu      montre les pilotes graphiques prévus pour ce PC, sans rien installer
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

# ---- Programs offered (packages/apps.txt): everything is asked first, then installed in one go
APPS_REPO=() APPS_AUR=() WANT_YAY="" WANT_FLATPAK="" WANT_MULTILIB=""
installed() { pacman -T "$@" >/dev/null 2>&1; }

ask_yes() {   # <question>
    local a
    read -rp "$1 [o/N] " a || a=""
    [[ "$a" =~ ^[oOyY] ]]
}

# Language of the system for the programs that have a package per language: "<prefix>-fr"
language_pack() {   # <prefix>
    local l p; l="$( . /etc/locale.conf 2>/dev/null; echo "${LANG:-}")"; l="${l%%.*}"; l="${l,,}"
    for p in "${l/_/-}" "${l%%_*}"; do
        if [ -n "$p" ] && pacman -Si "$1-$p" >/dev/null 2>&1; then APPS_REPO+=("$1-$p"); return; fi
    done
}

choose_category() {   # <category> <lines of apps.txt>…
    local title="$1" line source pkgs name text n=0 answer a ok; shift
    local -a choice=() found=()
    printf '\n\033[1m%s\033[0m\n' "$title"
    for line; do
        IFS='|' read -r _ source pkgs name text <<<"$line"
        # shellcheck disable=SC2086
        if installed $pkgs; then
            printf '   \033[1;32m✓\033[0m %s — déjà installé\n' "$name"
        elif [ "$source" = aur ] && [ -z "$WANT_YAY" ]; then
            found+=("$name")
        else
            choice+=("$source|$pkgs"); n=$((n + 1))
            printf '  %2d) %s — %s%s\n' "$n" "$name" "$text" "$([ "$source" != aur ] || echo ' (AUR)')"
        fi
    done
    [ ${#found[@]} -eq 0 ] || printf '      Avec yay seulement : %s\n' "$(printf '%s, ' "${found[@]}" | sed 's/, $//')"
    [ $n -gt 0 ] || return 0
    while :; do
        read -rp "Numéros à installer, séparés par des espaces (Entrée : aucun) : " answer || answer=""
        answer="${answer//,/ }" ok=1
        for a in $answer; do
            [[ "$a" =~ ^[0-9]{1,3}$ ]] && [ $((10#$a)) -ge 1 ] && [ $((10#$a)) -le $n ] || { warn "« $a » n'est pas dans la liste"; ok=""; }
        done
        [ -z "$ok" ] || break
    done
    for a in $answer; do
        IFS='|' read -r source pkgs <<<"${choice[$((10#$a - 1))]}"
        # shellcheck disable=SC2206
        case "$source" in
            aur) APPS_AUR+=($pkgs) ;;
            multilib) WANT_MULTILIB=1; APPS_REPO+=($pkgs) ;;
            *) APPS_REPO+=($pkgs) ;;
        esac
        case "$pkgs" in
            firefox) language_pack firefox-i18n ;;
            thunderbird) language_pack thunderbird-i18n ;;
            libreoffice-fresh) language_pack libreoffice-fresh ;;
        esac
    done
}

choose_apps() {
    if [ ! -t 0 ]; then
        warn "Pas de clavier : aucun logiciel proposé. Plus tard : $DOT/install.sh --apps"
        return
    fi
    info "Logiciels à installer (tout peut être passé avec Entrée)"
    if command -v yay >/dev/null; then
        info "yay est déjà installé"; WANT_YAY=1
    elif ask_yes "Installer yay ? Il donne accès aux logiciels de l'AUR (Brave, ONLYOFFICE…) et les met à jour."; then
        WANT_YAY=1
    fi
    if command -v flatpak >/dev/null; then
        info "Flatpak est déjà installé"
    elif ask_yes "Installer Flatpak ? Il donne accès aux logiciels de Flathub."; then
        WANT_FLATPAK=1; APPS_REPO+=(flatpak)
    fi
    local c line; local -a lines=() categories=() part
    mapfile -t lines < <(grep -vE '^\s*(#|$)' "$DOT/packages/apps.txt")
    mapfile -t categories < <(printf '%s\n' "${lines[@]}" | cut -d'|' -f1 | awk '!seen[$0]++')
    for c in "${categories[@]}"; do
        part=()
        for line in "${lines[@]}"; do [ "${line%%|*}" != "$c" ] || part+=("$line"); done
        choose_category "$c" "${part[@]}"
    done
    echo
    local -a all=("${APPS_REPO[@]}" "${APPS_AUR[@]}")
    [ -z "$WANT_YAY" ] || command -v yay >/dev/null || all=(yay "${all[@]}")
    if [ ${#all[@]} -gt 0 ]; then info "À installer : ${all[*]}"; else info "Aucun logiciel à ajouter"; fi
}

# Steam needs the 32-bit repository, and the 32-bit side of the graphics drivers
enable_multilib() {
    [ -n "$WANT_MULTILIB" ] || return 0
    if ! grep -qE '^\[multilib\]' /etc/pacman.conf; then
        info "Activation du dépôt multilib"
        sudo sed -i '/^#\[multilib\]$/,/^#Include/s/^#//' /etc/pacman.conf
    fi
    local p
    APPS_REPO+=(lib32-mesa)
    for p in "${GPU_PKGS[@]}"; do
        case "$p" in vulkan-intel|vulkan-radeon|vulkan-nouveau|nvidia-utils) APPS_REPO+=("lib32-$p") ;; esac
    done
    if [[ " ${GPU_AUR[*]} " == *" nvidia-580xx-utils "* ]] || pacman -Q nvidia-580xx-utils >/dev/null 2>&1; then
        APPS_AUR=(lib32-nvidia-580xx-utils "${APPS_AUR[@]}")
    elif pacman -Q nvidia-utils >/dev/null 2>&1; then
        APPS_REPO+=(lib32-nvidia-utils)
    fi
}

# yay installs what comes from the AUR; not wanted on the computer, it only serves from a temporary folder
YAY=""
get_yay() {
    [ -z "$YAY" ] || return 0
    if command -v yay >/dev/null; then YAY=yay; return; fi
    local tmp; tmp="$(mktemp -d)"
    git clone -q https://aur.archlinux.org/yay-bin.git "$tmp/yay-bin"
    if [ -n "$WANT_YAY" ]; then
        info "Installation de yay"
        (cd "$tmp/yay-bin" && makepkg -si --noconfirm --needed)
        rm -rf "$tmp"
        YAY=yay
    else
        info "Outil temporaire pour l'AUR (yay ne sera pas installé)"
        (cd "$tmp/yay-bin" && PKGDEST="$tmp" makepkg -s --noconfirm && bsdtar -xf "$tmp"/yay-bin-[0-9]*.pkg.tar* -C "$tmp" usr/bin/yay)
        YAY="$tmp/usr/bin/yay"
        # shellcheck disable=SC2064
        trap "rm -rf '$tmp'" EXIT
    fi
}
from_aur() { get_yay && "$YAY" -S --needed --answerdiff None --answerclean None "$@"; }

# On their own: a program that fails does not stop the desktop
install_apps() {
    if [ ${#APPS_REPO[@]} -gt 0 ]; then
        info "Installation des logiciels choisis"
        sudo pacman -S --needed "${APPS_REPO[@]}" || warn "Des logiciels n'ont pas été installés : relance $DOT/install.sh --apps"
    fi
    if [ -n "$WANT_YAY" ]; then get_yay || warn "yay n'a pas pu être installé"; fi
    if [ ${#APPS_AUR[@]} -gt 0 ]; then
        from_aur "${APPS_AUR[@]}" || warn "Des logiciels de l'AUR n'ont pas été installés : relance $DOT/install.sh --apps"
    fi
    if [ -n "$WANT_FLATPAK" ] && command -v flatpak >/dev/null; then
        sudo flatpak remote-add --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo ||
            warn "Flathub n'a pas pu être ajouté"
    fi
}

# Services of the VPN programs that are there
install_vpn() {
    if command -v tailscale >/dev/null; then
        info "VPN : service Tailscale, réglable sans mot de passe depuis les réglages"
        sudo systemctl enable --now tailscaled || warn "tailscaled n'a pas démarré : il le fera au redémarrage"
        sudo tailscale set --operator="$USER" || warn "Tailscale : relance « sudo tailscale set --operator=$USER » après le redémarrage"
    fi
    if command -v zerotier-cli >/dev/null; then
        info "VPN : service ZeroTier, réglable sans mot de passe depuis les réglages"
        "$DOT/bin/qs-vpn" zerotier-setup || warn "ZeroTier : à terminer depuis Réglages > Réseau et Internet"
    fi
}

# ---- Graphics drivers: fills GPU_PKGS (official packages) and GPU_AUR for every card of this computer.
GPU_PKGS=() GPU_AUR=() GPU_LAST=()     # LAST: once the AUR driver is there, or they would bring the recent one

# Which driver an NVIDIA card needs: open (Turing and later), 580 (Maxwell to Volta) or old
nvidia_family() {   # <name given by lspci> <device number, in hexadecimal>
    case "$1" in
        *" GM"[12]*|*" GP1"*|*" GV1"*) echo 580 ;;
        *" TU1"*|*" GA1"*|*" AD1"*|*" GB"[12]*|*" GH1"*) echo open ;;
        *) if [ $((16#$2)) -ge $((16#1e00)) ]; then echo open; else echo old; fi ;;   # too new for the list, or old
    esac
}

# Modules must match the kernels installed: ready-made ones for linux or linux-lts, built here (DKMS) otherwise
kernels() { cat "${KERNEL_DIR:-/usr/lib/modules}"/*/pkgbase 2>/dev/null | sort -u; }

detect_gpus() {
    local line name id vendor nvidia="" others="" k list
    GPU_PKGS=(mesa) GPU_AUR=() GPU_LAST=()
    while read -r line; do
        [[ "$line" =~ \[03[0-9a-f]{2}\]:\ (.*)\ \[([0-9a-f]{4}):([0-9a-f]{4})\] ]] || continue
        name="${BASH_REMATCH[1]}" vendor="${BASH_REMATCH[2]}" id="${BASH_REMATCH[3]}"
        info "Carte graphique : $name"
        case "$vendor" in
            8086) GPU_PKGS+=(vulkan-intel intel-media-driver libva-intel-driver); others=1 ;;   # video: since Broadwell, and before
            1002) GPU_PKGS+=(vulkan-radeon); others=1 ;;
            10de) # Several cards share one driver: the oldest one decides
                case "$(nvidia_family " $name" "$id")" in
                    old) nvidia=old ;;
                    580) [ "$nvidia" = old ] || nvidia=580 ;;
                    open) [ -n "$nvidia" ] || nvidia=open ;;
                esac ;;
            1af4|15ad|1b36|1234|80ee) GPU_PKGS+=(vulkan-virtio); others=1 ;;                     # virtual machines
            *) warn "Carte non reconnue : pilote générique" ;;
        esac
    done < <(LC_ALL=C lspci -nn)

    list="$(kernels)"
    if [ "$nvidia" = old ]; then
        warn "Carte NVIDIA ancienne : NVIDIA ne la prend plus en charge, pilote libre nouveau"
        GPU_PKGS+=(vulkan-nouveau)
    elif [ -n "$nvidia" ] && pacman -T NVIDIA-MODULE >/dev/null; then
        info "Pilote NVIDIA déjà installé : conservé"
    elif [ -n "$nvidia" ]; then
        GPU_PKGS+=(libva-nvidia-driver)
        if [ "$nvidia" = open ] && [ "$list" = linux ]; then
            GPU_PKGS+=(nvidia-open nvidia-utils)
        elif [ "$nvidia" = open ] && [ "$list" = linux-lts ]; then
            GPU_PKGS+=(nvidia-open-lts nvidia-utils)
        else
            for k in $list; do GPU_PKGS+=("$k-headers"); done
            if [ "$nvidia" = open ]; then
                GPU_PKGS+=(nvidia-open-dkms nvidia-utils)
            else
                GPU_PKGS+=(dkms)
                GPU_AUR+=(nvidia-580xx-utils nvidia-580xx-dkms)
            fi
        fi
    fi
    # Two cards: `prime-run <program>` uses the NVIDIA one
    if [ -n "$others" ] && [ "$nvidia" = open ]; then
        GPU_PKGS+=(nvidia-prime)
    elif [ -n "$others" ] && [ "$nvidia" = 580 ]; then
        GPU_LAST+=(nvidia-prime)
    fi
    mapfile -t GPU_PKGS < <(printf '%s\n' "${GPU_PKGS[@]}" | awk '!seen[$0]++')
    info "Pilotes : ${GPU_PKGS[*]} ${GPU_AUR[*]/%/ (AUR)} ${GPU_LAST[*]}"
}

install_packages() {
    choose_apps
    info "Pilotes graphiques"
    command -v lspci >/dev/null || sudo pacman -S --needed pciutils
    detect_gpus
    enable_multilib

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
    done < <(printf '%s\n' "${GPU_PKGS[@]}"; grep -vE '^\s*(#|$)' "$DOT/packages/pacman.txt")
    printf '%s\n' "${pkgs[@]}" | sudo pacman -S --needed -

    if [ ${#GPU_AUR[@]} -gt 0 ]; then
        info "Pilote NVIDIA pour carte ancienne (AUR, compilation)"
        # On its own: the desktop still gets installed if it fails, with the free driver
        if from_aur "${GPU_AUR[@]}"; then
            [ ${#GPU_LAST[@]} -eq 0 ] || sudo pacman -S --needed "${GPU_LAST[@]}"
        else
            warn "Le pilote NVIDIA n'a pas pu être installé : relance install.sh"
        fi
    fi
    info "Installation des paquets AUR"
    local -a aur; mapfile -t aur < <(grep -vE '^\s*(#|$)' "$DOT/packages/aur.txt")
    installed "${aur[@]}" || from_aur "${aur[@]}"
    install_apps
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

    install_vpn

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

    # The terminal's zsh plugins
    local omz="$HOME/.oh-my-zsh" plug
    [ -e "$omz" ] || git clone -q --depth 1 https://github.com/ohmyzsh/ohmyzsh.git "$omz" || warn "oh-my-zsh n'a pas pu être téléchargé"
    for plug in zsh-users/zsh-autosuggestions zdharma-continuum/fast-syntax-highlighting; do
        [ ! -d "$omz" ] || [ -e "$omz/custom/plugins/${plug#*/}" ] ||
            git clone -q --depth 1 "https://github.com/$plug.git" "$omz/custom/plugins/${plug#*/}" || warn "$plug n'a pas pu être téléchargé"
    done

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
elif [ "${1:-}" = "--gpu" ]; then
    detect_gpus
elif [ "${1:-}" = "--apps" ]; then
    choose_apps
    if [ ${#APPS_REPO[@]} -gt 0 ] || [ ${#APPS_AUR[@]} -gt 0 ] || { [ -n "$WANT_YAY" ] && ! command -v yay >/dev/null; }; then
        [ -z "$WANT_MULTILIB" ] || detect_gpus
        enable_multilib
        sudo pacman -Syu
        install_apps
        install_vpn
    fi
else
    install_packages
    install_links
    install_system
    install_user
    install_my_phone || warn "My Phone n'a pas pu être installé"
    info "Terminé. Redémarre : le gestionnaire de session Quickshell s'affiche, puis Hyprland démarre avec l'interface Quickshell."
    info "Raccourcis : Super + H. Réglages : clic sur l'icône des réglages dans la barre."
fi
