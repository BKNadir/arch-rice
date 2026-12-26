#!/usr/bin/env bash
# Installs the dotfiles (Arch Linux + Hyprland + Quickshell).
#
#   ./install.sh            installs the packages, creates the links, sets up the system
#   ./install.sh --links    only creates the symbolic links
#   ./install.sh --apps     chooses programs to add (browser, office, VPN…)
#   ./install.sh --gpu      shows the graphics drivers this computer needs, installs nothing
#
# On a new computer, the easiest is bootstrap.sh (a single command, see the README).
# The script can safely be run again: it only does what is missing.
#
# Existing files are moved to ~/.dotfiles-backup-<date> before they are replaced.
set -euo pipefail

# simple-arch update runs the files of the system as root, with the name and the home of the user
if [ "${1:-}" = "--refresh-system" ]; then sudo() { "$@"; }
else [ "$(id -u)" -ne 0 ] || { echo "Run install.sh with your user account, not as root." >&2; exit 1; }
fi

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
        warn "saved: $dst -> $BACKUP/"
    fi
    mkdir -p "$(dirname "$dst")"
    ln -s "$src" "$dst"
    info "link: $dst"
}

# ---- Everything is asked at the start: the rest goes on by itself
NOT_DONE=()      # told again at the end, the warnings are far up by then
missed() { warn "$*"; NOT_DONE+=("$*"); }

# The password is asked once, and stays valid until the end
keep_sudo() {
    export PACMAN_AUTH=sudo      # on its own, makepkg runs "sudo -k", which asks for the password every time
    sudo -v
    (while sleep 50 && kill -0 $$; do sudo -n -v; done) </dev/null >/dev/null 2>&1 &
}

ready() {
    local a
    if [ -t 0 ]; then
        echo
        read -rp "Start now? The password is asked once, then nothing more until the end. [Y/n] " a || a=""
        [[ ! "$a" =~ ^[nN] ]] || { info "Nothing was installed. To start again: $DOT/install.sh"; exit 0; }
    fi
    keep_sudo
}

# pacman without its questions. What the desktop needs gets a second try with them, when somebody is there
pac() {
    sudo pacman --noconfirm "$@" && return
    [ -t 0 ] || return 1
    warn "pacman stopped: once more, with its questions this time"
    sudo pacman "$@"
}

link_files() {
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
    for f in "$DOT"/wireplumber/*.conf; do     # beside those of the user; read when the session starts
        link "$f" "$HOME/.config/wireplumber/wireplumber.conf.d/$(basename "$f")"
    done
}

# Archives open in the DE's file manager, unless something else was chosen for them
archives_default() {
    local list="$HOME/.config/mimeapps.list"
    ! grep -qs '^application/zip=' "$list" || return 0
    # shellcheck disable=SC2046
    xdg-mime default simple-arch-archives.desktop $(sed -n 's/^MimeType=//p' "$DOT/applications/simple-arch-archives.desktop" | tr ';' ' ') || true
}

install_links() {
    link_files
    # Folders open in the DE's file manager
    xdg-mime default simple-arch-folder.desktop inode/directory || true
    archives_default
    # KDE, if it is installed too: its own file manager there, and it leaves the GTK theme of the DE alone
    [ -e "$HOME/.config/kde-mimeapps.list" ] ||
        printf '[Default Applications]\ninode/directory=org.kde.dolphin.desktop;\n' > "$HOME/.config/kde-mimeapps.list"
    grep -qs '^\[Module-gtkconfig\]' "$HOME/.config/kded5rc" ||      # KDE 6 still reads this name
        printf '[Module-gtkconfig]\nautoload=false\n' >> "$HOME/.config/kded5rc"
    # KDE writes its icons, cursor and buttons in the GNOME settings: give it its own database
    mkdir -p "$HOME/.config/simple-arch" "$HOME/.config/plasma-workspace/env" "$HOME/.config/plasma-workspace/shutdown"
    printf 'user-db:kde\nuser-db:user\n' > "$HOME/.config/simple-arch/dconf-kde.profile"
    printf 'export DCONF_PROFILE="$HOME/.config/simple-arch/dconf-kde.profile"\n' \
        > "$HOME/.config/plasma-workspace/env/simple-arch-dconf.sh"
    printf '#!/bin/sh\n# Keep the KDE database out of a session opened right after\nsystemctl --user unset-environment DCONF_PROFILE\n' \
        > "$HOME/.config/plasma-workspace/shutdown/simple-arch-dconf.sh"
    chmod +x "$HOME/.config/plasma-workspace/shutdown/simple-arch-dconf.sh"
}

# ---- Programs offered (packages/apps.txt): everything is asked first, then installed in one go
FLATPAKS="" APPS_REPO=() APPS_AUR=() WANT_YAY="" WANT_FLATPAK="" WANT_MULTILIB=""
has_aur() { command -v yay >/dev/null || command -v paru >/dev/null; }
installed() { pacman -T "$@" >/dev/null 2>&1; }             # or another package that does the same
itself() { [ "$(pacman -Qq "$1" 2>/dev/null)" = "$1" ]; }     # "pacman -Q rust" also answers for rustup

ask_yes() {   # <question>
    local a
    read -rp "$1 [y/N] " a || a=""
    [[ "$a" =~ ^[yY] ]]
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
    [ -n "$FLATPAKS" ] || FLATPAKS="$(printf '\n'; flatpak list --app --columns=name 2>/dev/null; printf '\n.')"
    local -a choice=() found=()
    printf '\n\033[1m%s\033[0m\n' "$title"
    for line; do
        IFS='|' read -r _ source pkgs name text <<<"$line"
        # shellcheck disable=SC2086
        if installed $pkgs; then
            printf '   \033[1;32m✓\033[0m %s — already installed\n' "$name"
        elif [[ "${FLATPAKS,,}" == *$'\n'"${name,,}"$'\n'* ]]; then
            printf '   \033[1;32m✓\033[0m %s — already installed (Flatpak)\n' "$name"
        elif [ "$source" = aur ] && [ -z "$WANT_YAY" ]; then
            found+=("$name")
        else
            # There, but without what usually goes with it (VLC without its plugins)
            # shellcheck disable=SC2086
            if [[ "$pkgs" == *" "* ]] && installed ${pkgs%% *}; then text="installed, to add: ${pkgs#* }"; fi
            choice+=("$source|$pkgs"); n=$((n + 1))
            printf '  %2d) %s — %s%s\n' "$n" "$name" "$text" "$([ "$source" != aur ] || echo ' (AUR)')"
        fi
    done
    [ ${#found[@]} -eq 0 ] || printf '      Only with yay: %s\n' "$(printf '%s, ' "${found[@]}" | sed 's/, $//')"
    [ $n -gt 0 ] || return 0
    while :; do
        read -rp "Numbers to install, separated by spaces (Enter: none): " answer || answer=""
        answer="${answer//,/ }" ok=1
        for a in $answer; do
            [[ "$a" =~ ^[0-9]{1,3}$ ]] && [ $((10#$a)) -ge 1 ] && [ $((10#$a)) -le $n ] || { warn "'$a' is not in the list"; ok=""; }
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
        warn "No keyboard: no program offered. Later: $DOT/install.sh --apps"
        return
    fi
    info "Programs to install (press Enter to skip any question)"
    if command -v yay >/dev/null; then
        info "yay is already installed"; WANT_YAY=1
    elif command -v paru >/dev/null; then
        info "paru is already installed: it is used for the AUR"; WANT_YAY=1
    elif ask_yes "Install yay? It gives access to the programs of the AUR (Brave, ONLYOFFICE…), and the updates icon of the bar needs it to update them."; then
        WANT_YAY=1
    fi
    if command -v flatpak >/dev/null; then
        info "Flatpak is already installed"
    elif ask_yes "Install Flatpak? It gives access to the programs of Flathub."; then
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
    [ -z "$WANT_YAY" ] || has_aur || all=(yay "${all[@]}")
    if [ ${#all[@]} -gt 0 ]; then info "To install: ${all[*]}"; else info "No program to add"; fi
}

# Steam needs the 32-bit repository, and the 32-bit side of the graphics drivers
enable_multilib() {
    [ -n "$WANT_MULTILIB" ] || return 0
    if ! grep -qE '^\[multilib\]' /etc/pacman.conf; then
        info "Enabling the multilib repository"
        sudo sed -i '/^#\[multilib\]$/,/^#Include/s/^#//' /etc/pacman.conf
    fi
    local p
    APPS_REPO+=(lib32-mesa)
    for p in "${GPU_PKGS[@]}"; do
        case "$p" in vulkan-intel|vulkan-radeon|vulkan-nouveau|nvidia-utils) APPS_REPO+=("lib32-$p") ;; esac
    done
    [[ " ${GPU_PKGS[*]} " != *" vulkan-virtio "* ]] || APPS_REPO+=(lib32-vulkan-virtio)
    if [[ " ${GPU_AUR[*]} " == *" nvidia-580xx-utils "* ]] || pacman -Q nvidia-580xx-utils >/dev/null 2>&1; then
        APPS_AUR=(lib32-nvidia-580xx-utils "${APPS_AUR[@]}")
    elif pacman -Q nvidia-utils >/dev/null 2>&1; then
        APPS_REPO+=(lib32-nvidia-utils)
    fi
    # No known card: without this, pacman takes the first driver of its list, NVIDIA's
    [[ " ${GPU_PKGS[*]} ${GPU_AUR[*]} " =~ \ (vulkan-|nvidia) ]] || installed vulkan-driver || APPS_REPO+=(vulkan-swrast)
    [[ " ${APPS_REPO[*]} ${APPS_AUR[*]} " =~ \ lib32-(vulkan-|nvidia) ]] || installed lib32-vulkan-driver || APPS_REPO+=(lib32-vulkan-swrast)
}

# yay installs what comes from the AUR; not wanted on the computer, it only serves from a temporary folder
YAY=""
get_yay() {
    [ -z "$YAY" ] || return 0
    if command -v yay >/dev/null; then YAY=yay; return; fi
    if command -v paru >/dev/null; then YAY=paru; return; fi
    local tmp; tmp="$(mktemp -d)"
    git clone -q https://aur.archlinux.org/yay-bin.git "$tmp/yay-bin"
    if [ -n "$WANT_YAY" ]; then
        info "Installing yay"
        (cd "$tmp/yay-bin" && makepkg -si --noconfirm --needed)
        rm -rf "$tmp"
        YAY=yay
    else
        info "Temporary tool for the AUR (yay will not be installed)"
        (cd "$tmp/yay-bin" && PKGDEST="$tmp" makepkg -s --noconfirm && bsdtar -xf "$tmp"/yay-bin-[0-9]*.pkg.tar* -C "$tmp" usr/bin/yay)
        YAY="$tmp/usr/bin/yay"
        # shellcheck disable=SC2064
        trap "rm -rf '$tmp'" EXIT
    fi
}
# What was built is removed once installed; the rest of the user's cache is left alone
from_aur() {
    get_yay || return
    local start; start="$(date +%s)"
    if [ "$YAY" = paru ]; then paru -S --needed --noconfirm --skipreview "$@"; else "$YAY" -S --needed --noconfirm --answerdiff None --answerclean None "$@"; fi || return
    "$DOT/bin/qs-aur-clean" "$start"
}

# On their own: a program that fails does not stop the desktop
install_apps() {
    local p
    if [ ${#APPS_REPO[@]} -gt 0 ]; then
        info "Installing the chosen programs"
        # One by one when it does not work together: a program that fails stops no other
        sudo pacman -S --needed --noconfirm "${APPS_REPO[@]}" ||
            for p in "${APPS_REPO[@]}"; do sudo pacman -S --needed --noconfirm "$p" || missed "$p was not installed: $DOT/install.sh --apps"; done
    fi
    if [ -n "$WANT_YAY" ]; then get_yay || missed "yay could not be installed"; fi
    if [ ${#APPS_AUR[@]} -gt 0 ]; then
        for p in "${APPS_AUR[@]}"; do from_aur "$p" || missed "$p (AUR) was not installed: $DOT/install.sh --apps"; done
    fi
    if [ -n "$WANT_FLATPAK" ] && command -v flatpak >/dev/null; then
        sudo flatpak remote-add --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo ||
            warn "Flathub could not be added"
    fi
}

# Services of the VPN programs that are there
install_vpn() {
    if command -v tailscale >/dev/null; then
        info "VPN: Tailscale service, managed from the settings without a password"
        sudo systemctl enable --now tailscaled || warn "tailscaled did not start: it will after a restart"
        sudo tailscale set --operator="$USER" || warn "Tailscale: run 'sudo tailscale set --operator=$USER' after the restart"
    fi
    if command -v zerotier-cli >/dev/null; then
        info "VPN: ZeroTier service, managed from the settings without a password"
        "$DOT/bin/qs-vpn" zerotier-setup || warn "ZeroTier: to be finished from Settings > Network & Internet"
    fi
    if command -v netbird >/dev/null; then
        info "VPN: NetBird service, managed from the settings without a password"
        "$DOT/bin/qs-vpn" netbird-setup || warn "NetBird: to be finished from Settings > Network & Internet"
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
        info "Graphics card: $name"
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
            *) warn "Unknown card: generic driver" ;;
        esac
    done < <(LC_ALL=C lspci -nn)

    list="$(kernels)"
    if [ "$nvidia" = old ]; then
        warn "Old NVIDIA card, no longer supported by NVIDIA: free driver nouveau"
        GPU_PKGS+=(vulkan-nouveau)
    elif [ -n "$nvidia" ] && pacman -T NVIDIA-MODULE >/dev/null; then
        info "NVIDIA driver already installed: kept"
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
    info "Drivers: ${GPU_PKGS[*]} ${GPU_AUR[*]/%/ (AUR)} ${GPU_LAST[*]}"
}

install_packages() {
    local p; local -a replace=()
    choose_apps
    for p in pulseaudio jack2; do
        ! itself "$p" || { warn "$p gives way to PipeWire"; replace=(--ask 4); }      # yes to "remove it?"
    done
    ready
    info "Graphics drivers"
    command -v lspci >/dev/null || pac -S --needed pciutils
    detect_gpus
    enable_multilib

    info "Updating the system"
    pac -Syu

    info "Installing the official packages"
    local pkgs=() local_v repo_v
    while read -r p; do
        [ -z "$p" ] && continue
        case "$p" in greetd|greetd-tuigreet|xorg-xinit) [ -n "$WANT_GREETER" ] || continue ;; esac     # only for the login screen
        if itself "$p"; then
            local_v="$(pacman -Q "$p" | awk '{print $2}')"
            repo_v="$(pacman -Si "$p" 2>/dev/null | awk -F': ' '/^Version/{print $2; exit}')"
            if [ -n "$repo_v" ] && [ "$(vercmp "$local_v" "$repo_v")" -gt 0 ]; then
                warn "$p $local_v is newer than the repository ($repo_v): kept"
                continue
            fi
        elif installed "$p"; then       # rustup for rust, hyprland-git for hyprland…
            info "$p: another package already does it, kept"
            continue
        fi
        pkgs+=("$p")
    done < <(printf '%s\n' "${GPU_PKGS[@]}"; grep -vE '^\s*(#|$)' "$DOT/packages/pacman.txt")
    [ ${#pkgs[@]} -eq 0 ] || pac -S --needed "${replace[@]}" "${pkgs[@]}"

    if [ ${#GPU_AUR[@]} -gt 0 ]; then
        info "NVIDIA driver for an older card (AUR, built here)"
        # On its own: the desktop still gets installed if it fails, with the free driver
        if from_aur "${GPU_AUR[@]}"; then
            [ ${#GPU_LAST[@]} -eq 0 ] || pac -S --needed "${GPU_LAST[@]}"
        else
            missed "The NVIDIA driver could not be installed: run install.sh again"
        fi
    fi
    info "Installing the AUR packages"
    local -a aur; mapfile -t aur < <(grep -vE '^\s*(#|$)' "$DOT/packages/aur.txt")
    installed "${aur[@]}" || from_aur "${aur[@]}"
    install_apps
}

# ---- Login screen: ours, or the one this computer already has
REPLACED="$HOME/.config/simple-arch/replaced-login-screen"
WANT_GREETER=1
login_screen() { basename "$(readlink /etc/systemd/system/display-manager.service || true)"; }     # empty: none
our_greeter() { grep -qs '/usr/local/bin/simple-arch-greeter' /etc/greetd/config.toml; }

choose_greeter() {
    local dm a hint="Y/n"; dm="$(login_screen)"
    if [ "$dm" = greetd.service ] && our_greeter; then dm=""
    elif [ "$(readlink -f "$HOME/.config/quickshell")" = "$DOT/config/quickshell" ]; then
        WANT_GREETER="" hint="y/N"          # refused the last time
    fi
    if [ -t 0 ]; then
        info "Login screen"
        if [ -n "$dm" ]; then echo "   No: ${dm%.service} stays, choose Hyprland there."
        elif [ -s "$REPLACED" ]; then echo "   No: $(sed 's/\.service$//' "$REPLACED") comes back."
        else echo "   No: you log in on the text console, then type start-hyprland."; fi
        read -rp "Install the login screen of simple-arch? It matches the desktop and also opens the other desktops. [$hint] " a || a=""
        case "$a" in [yY]*) WANT_GREETER=1 ;; [nN]*) WANT_GREETER="" ;; esac
    fi
}

# Not wanted: another login screen is left alone, ours gives its place back
without_greeter() {
    local dm; dm="$(login_screen)"
    if [ "$dm" = greetd.service ] && our_greeter; then
        sudo systemctl disable greetd
        dm="$(cat "$REPLACED" 2>/dev/null || true)"
        if [ -f /etc/greetd/config.toml.before-simple-arch ]; then
            sudo mv /etc/greetd/config.toml.before-simple-arch /etc/greetd/config.toml
            dm=greetd.service
        fi
        if [ -n "$dm" ]; then sudo systemctl enable "$dm" || { warn "$dm could not be put back"; dm=""; }; fi
        rm -f "$REPLACED"
    fi
    if [ -n "$dm" ]; then info "Login screen: ${dm%.service} is kept, choose Hyprland there"
    else warn "No login screen: log in on the text console, then type start-hyprland"; fi
}

greeter_files() {
    sudo install -Dm644 "$DOT/system/etc/greetd/config.toml" /etc/greetd/config.toml
    # Unlock the GNOME keyring (login keyring) with the login password at session start
    sudo install -Dm644 "$DOT/system/etc/pam.d/greetd" /etc/pam.d/greetd
    sudo install -Dm755 "$DOT/system/usr/local/bin/simple-arch-greeter" /usr/local/bin/simple-arch-greeter
    sudo install -Dm755 "$DOT/system/usr/local/bin/simple-arch-greeter-session" /usr/local/bin/simple-arch-greeter-session
    sudo install -Dm755 "$DOT/system/usr/local/lib/simple-arch/fast-start/lspci" /usr/local/lib/simple-arch/fast-start/lspci
    # Greeter files, outside $HOME so the `greeter` user can read them
    sudo rm -rf /usr/share/simple-arch-greeter
    sudo install -d -m755 /usr/share/simple-arch-greeter
    sudo cp -r "$DOT/config/quickshell-greeter/." /usr/share/simple-arch-greeter/
    sudo cp "$DOT/config/hypr/screens.lua" /usr/share/simple-arch-greeter/      # the same screens as the desktop
    sudo chown -R root:root /usr/share/simple-arch-greeter
    sudo chmod -R u=rwX,go=rX /usr/share/simple-arch-greeter
    # Appearance shared with the greeter: written by the DE (this user), read by `greeter`
    sudo install -d -m755 -o "$USER" -g "$(id -gn "$USER")" /var/lib/simple-arch-greeter
    sudo install -d -m755 -o "$USER" -g "$(id -gn "$USER")" /var/lib/simple-arch-greeter/i18n
    # Its cache, kept between two starts (greetd's package creates the `greeter` user)
    sudo install -d -m700 -o greeter -g greeter /var/cache/simple-arch-greeter
}

install_greeter() {
    info "Login screen (greetd and the Quickshell greeter)"
    if [ -f /etc/greetd/config.toml ] && ! our_greeter && ! grep -qs 'agreety' /etc/greetd/config.toml; then
        sudo cp /etc/greetd/config.toml /etc/greetd/config.toml.before-simple-arch
        warn "saved: /etc/greetd/config.toml -> /etc/greetd/config.toml.before-simple-arch"
    fi
    greeter_files

    # Only one login screen can start: the one already there (SDDM, Plasma's, GDM, ly…) leaves its place, still installed
    local dm; dm="$(login_screen)"
    if [ -n "$dm" ] && [ "$dm" != greetd.service ]; then
        info "Login screen: $dm is replaced by greetd (to go back: run install.sh again and answer no)"
        mkdir -p "$(dirname "$REPLACED")"
        printf '%s\n' "$dm" > "$REPLACED"
        sudo systemctl disable "$dm" || true
    fi
    sudo systemctl enable greetd

    info "Theme, wallpaper and translations of the login screen"
    "$DOT/bin/simple-arch-greeter-sync" || true
    printf '%s\n' "$USER" > /var/lib/simple-arch-greeter/last-user 2>/dev/null || true
}

rename_files() {
    sudo install -Dm755 "$DOT/system/usr/local/bin/simple-arch-rename-user" /usr/local/bin/simple-arch-rename-user
    sudo install -Dm644 "$DOT/system/etc/systemd/system/simple-arch-rename-user.service" /etc/systemd/system/simple-arch-rename-user.service
    sudo systemctl daemon-reload
}

boot_files() {
    sudo rm -rf /usr/share/plymouth/themes/arch-animated
    sudo install -d -m755 /usr/share/plymouth/themes/arch-animated
    sudo install -m644 "$DOT/system/usr/share/plymouth/themes/arch-animated/"* /usr/share/plymouth/themes/arch-animated/
    sudo install -Dm644 "$DOT/system/etc/plymouth/plymouthd.conf" /etc/plymouth/plymouthd.conf
}

rule_files() {
    info "Tablet mode: the 'screen folded' switch, readable by the session"
    sudo install -Dm644 "$DOT/system/etc/udev/rules.d/70-tablet-switch.rules" /etc/udev/rules.d/70-tablet-switch.rules
    info "Battery: charge limit, changed from the settings"
    sudo install -Dm644 "$DOT/system/etc/udev/rules.d/71-battery-charge-limit.rules" /etc/udev/rules.d/71-battery-charge-limit.rules
    sudo udevadm control --reload && sudo udevadm trigger
}

install_system() {
    # Scheduled user rename (applied before the login screen on next boot, from the settings)
    rename_files

    # The desktop and the login screen take the keyboard of the console. systemd knows the matching layout.
    local keymap; keymap="$(sed -n 's/^KEYMAP=//p' /etc/vconsole.conf 2>/dev/null | tr -d "\"'" | tail -1 || true)"
    if [ -n "$keymap" ] && ! grep -q '^XKBLAYOUT=.' /etc/vconsole.conf; then
        info "Keyboard: $keymap, as in the console"
        sudo localectl set-keymap "$keymap" || true
        grep -q '^XKBLAYOUT=.' /etc/vconsole.conf ||
            warn "No layout known for the keyboard '$keymap': US keyboard at the login screen. To choose yours first: sudo localectl set-x11-keymap <layout>"
    fi

    info "Plymouth boot screen (animated Arch logo)"
    boot_files
    if [ -f /etc/mkinitcpio.conf ] && ! grep -qE '^[[:space:]]*HOOKS=.*\bplymouth\b' /etc/mkinitcpio.conf; then
        # After "systemd" (what Arch sets up now) or "udev" (before)
        sudo sed -i -E 's/^([[:space:]]*HOOKS=\((.* )?)(systemd|udev)([ )])/\1\3 plymouth\4/' /etc/mkinitcpio.conf
        grep -qE '^[[:space:]]*HOOKS=.*\bplymouth\b' /etc/mkinitcpio.conf ||
            warn "Boot screen: add 'plymouth' to HOOKS in /etc/mkinitcpio.conf, then run 'sudo mkinitcpio -P'"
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

    rule_files
    info "Bluetooth: this PC shows up as a computer"
    # BlueZ does not know every chassis ("convertible" for one) and then announces no kind of device at all.
    if [ -f /etc/bluetooth/main.conf ]; then
        local class=0x000104   # desktop computer
        compgen -G "/sys/class/power_supply/BAT*" >/dev/null && class=0x00010c   # laptop
        sudo sed -i -E "s/^#?Class *=.*/Class = $class/" /etc/bluetooth/main.conf
    fi
    if [ -n "$WANT_GREETER" ]; then install_greeter; else without_greeter; fi
    local service
    for service in bluetooth NetworkManager power-profiles-daemon paccache.timer; do
        sudo systemctl enable "$service" || warn "$service could not be enabled"
    done

    install_vpn
}

install_my_phone() {
    info "My Phone: the phone service"
    # rustup kept in place of the rust package, with no version of Rust chosen yet
    if command -v rustup >/dev/null && ! cargo --version >/dev/null 2>&1; then rustup default stable || return; fi
    # Built aside, and removed once installed: about 550 MB. After a failure it stays, for the next try to go on
    local build="${XDG_CACHE_HOME:-$HOME/.cache}/simple-arch/my-phone" old="$DOT/my-phone/target"
    (cd "$DOT/my-phone" && CARGO_TARGET_DIR="$build" cargo build --release --locked) || return
    install -Dm755 "$build/release/my-phone" "$HOME/.local/bin/my-phone" || return
    rm -rf "$build"
    # Left by the versions before; with a "debug" folder, it belongs to somebody who works on it
    [ -d "$old/debug" ] || rm -rf "$old"
}

# One per color of the theme, beside the wallpapers of the user: "wallpaper" in their pictures folder
install_wallpapers() {
    local wall file; wall="$("$DOT/bin/wallpaper-thumbs" --dir)"
    mkdir -p "$wall"
    for file; do [ -e "$wall/${file##*/}" ] || cp "$file" "$wall/"; done
}

install_user() {
    info "User folders (Pictures, Documents…)"
    xdg-user-dirs-update || true

    if [ "$(getent passwd "$USER" | cut -d: -f7)" != "/usr/bin/zsh" ]; then
        info "Default shell: zsh"
        sudo chsh -s /usr/bin/zsh "$USER"
    fi

    # The terminal's zsh plugins
    local omz="$HOME/.oh-my-zsh" plug
    [ -e "$omz" ] || git clone -q --depth 1 https://github.com/ohmyzsh/ohmyzsh.git "$omz" || warn "oh-my-zsh could not be downloaded"
    for plug in zsh-users/zsh-autosuggestions zdharma-continuum/fast-syntax-highlighting; do
        [ ! -d "$omz" ] || [ -e "$omz/custom/plugins/${plug#*/}" ] ||
            git clone -q --depth 1 "https://github.com/$plug.git" "$omz/custom/plugins/${plug#*/}" || warn "$plug could not be downloaded"
    done

    install_wallpapers "$DOT"/wallpapers/*.jpg

    if [ -n "$WANT_GREETER" ]; then
        info "Sharing the theme with the login screen"
        "$DOT/bin/simple-arch-greeter-sync" || true
    fi
}

# What an update changed outside the repository (bin/simple-arch), and nothing the user may have set otherwise
refresh_system() {
    local part; local -a pkgs=()
    for part; do [[ "$part" != package:* ]] || pkgs+=("${part#package:}"); done
    [ ${#pkgs[@]} -eq 0 ] || pacman -S --needed --noconfirm --noprogressbar "${pkgs[@]}"
    for part; do
        case "$part" in
            rename) rename_files ;;
            rules) rule_files ;;
            greeter) greeter_files ;;
            boot)
                boot_files
                ! grep -qsE '^[[:space:]]*HOOKS=.*\bplymouth\b' /etc/mkinitcpio.conf || mkinitcpio -P ;;
            grub)
                [ ! -f /etc/grub.d/10_linux ] || "$DOT/system/boot/quiet-grub.sh"
                [ ! -f /boot/grub/grub.cfg ] || grub-mkconfig -o /boot/grub/grub.cfg >/dev/null ;;
        esac
    done
}

finished() {
    local m
    [ ${#NOT_DONE[@]} -eq 0 ] || { warn "Not done, the rest is:"; for m in "${NOT_DONE[@]}"; do echo "   - $m"; done; }
}

if [ "${1:-}" = "--links" ]; then
    install_links
elif [ "${1:-}" = "--refresh-links" ]; then
    link_files
    archives_default
elif [ "${1:-}" = "--refresh-system" ]; then
    refresh_system "${@:2}"
elif [ "${1:-}" = "--wallpapers" ]; then
    install_wallpapers "${@:2}"
elif [ "${1:-}" = "--my-phone" ]; then
    install_my_phone
elif [ "${1:-}" = "--gpu" ]; then
    detect_gpus
elif [ "${1:-}" = "--apps" ]; then
    choose_apps
    if [ ${#APPS_REPO[@]} -gt 0 ] || [ ${#APPS_AUR[@]} -gt 0 ] || { [ -n "$WANT_YAY" ] && ! has_aur; }; then
        ready
        [ -z "$WANT_MULTILIB" ] || detect_gpus
        enable_multilib
        pac -Syu
        install_apps
        install_vpn
        finished
    fi
else
    choose_greeter
    install_packages
    install_links
    install_system
    install_user
    install_my_phone || missed "My Phone could not be installed"
    if [ -n "$WANT_GREETER" ]; then info "Done. Restart: the login screen appears, then Hyprland starts with the Quickshell interface."
    elif [ -n "$(login_screen)" ]; then info "Done. Restart, then choose Hyprland on your login screen."
    else info "Done. Restart, log in on the text console, then type start-hyprland."; fi
    info "Updates: an icon appears in the bar when there are some (simple-arch, pacman$(! has_aur || printf ', AUR')$(! command -v flatpak >/dev/null || printf ', Flatpak')$(! command -v snap >/dev/null || printf ', Snap'))."
    finished
    info "Shortcuts: Super + H. Settings: click the settings icon in the bar."
fi
