#!/usr/bin/env bash
# arch-rice : installation complète en une commande, sur un Arch Linux fraîchement installé.
#
#   curl -fsSL https://raw.githubusercontent.com/BKNadir/arch-rice/main/bootstrap.sh | bash
#
# Variables facultatives : ARCH_RICE_DIR (dossier du dépôt, ~/dotfiles par défaut),
# ARCH_RICE_REPO (URL du dépôt), ARCH_RICE_BRANCH (branche, main par défaut).
# Tout le script est dans main(), appelée à la dernière ligne : un téléchargement
# interrompu n'exécute rien.

main() {
    set -euo pipefail
    local repo="${ARCH_RICE_REPO:-https://github.com/BKNadir/arch-rice.git}"
    local branch="${ARCH_RICE_BRANCH:-main}"
    local dir="${ARCH_RICE_DIR:-$HOME/dotfiles}"

    info() { printf '\033[1;34m::\033[0m %s\n' "$*"; }
    die()  { printf '\033[1;31m!!\033[0m %s\n' "$*" >&2; exit 1; }

    [ -f /etc/arch-release ] || die "Ce script est prévu pour Arch Linux."
    [ "$(id -u)" -ne 0 ] || die "Lance-le avec ton compte utilisateur, pas en root (sudo sera demandé)."
    command -v sudo >/dev/null || die "sudo est nécessaire : pacman -S sudo, puis ajoute ton compte au groupe wheel."
    [ -r /dev/tty ] || die "Un terminal est nécessaire (mot de passe sudo, confirmations)."

    info "Paquets de base : git, base-devel"
    sudo pacman -Sy --needed --noconfirm git base-devel </dev/tty

    if [ -d "$dir/.git" ]; then
        info "Dépôt déjà présent : mise à jour de $dir"
        git -C "$dir" pull --ff-only
    else
        [ ! -e "$dir" ] || die "$dir existe déjà et n'est pas le dépôt : déplace-le ou choisis ARCH_RICE_DIR."
        info "Récupération du dépôt dans $dir"
        git clone --branch "$branch" "$repo" "$dir"
    fi

    # Le script arrive par un tube : redonner le clavier à l'installation
    info "Lancement de l'installation"
    exec "$dir/install.sh" "$@" </dev/tty
}

main "$@"
