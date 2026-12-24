#!/usr/bin/env bash
# simple-arch: full installation in one command, on a freshly installed Arch Linux.
#
#   curl -fsSL https://raw.githubusercontent.com/BKNadir/simple-arch/main/bootstrap.sh | bash
#
# Optional variables: SIMPLE_ARCH_DIR (folder of the repository, ~/dotfiles by default),
# SIMPLE_ARCH_REPO (its URL), SIMPLE_ARCH_BRANCH (branch, main by default).
# The whole script is in main(), called on the last line: an interrupted download
# runs nothing.

main() {
    set -euo pipefail
    local repo="${SIMPLE_ARCH_REPO:-https://github.com/BKNadir/simple-arch.git}"
    local branch="${SIMPLE_ARCH_BRANCH:-main}"
    local dir="${SIMPLE_ARCH_DIR:-$HOME/dotfiles}"

    info() { printf '\033[1;34m::\033[0m %s\n' "$*"; }
    die()  { printf '\033[1;31m!!\033[0m %s\n' "$*" >&2; exit 1; }

    [ -f /etc/arch-release ] || die "This script is made for Arch Linux."
    [ "$(id -u)" -ne 0 ] || die "Run it with your user account, not as root (sudo will ask for the password)."
    command -v sudo >/dev/null || die "sudo is needed: pacman -S sudo, then add your account to the wheel group."
    [ -r /dev/tty ] || die "A terminal is needed (sudo password, confirmations)."

    info "Base packages: git, base-devel"
    sudo pacman -Sy --needed --noconfirm git base-devel </dev/tty

    if [ -d "$dir/.git" ]; then
        info "Repository already there: updating $dir"
        git -C "$dir" pull --ff-only
    else
        [ ! -e "$dir" ] || die "$dir already exists and is not the repository: move it or choose SIMPLE_ARCH_DIR."
        info "Downloading the repository to $dir"
        git clone --branch "$branch" "$repo" "$dir"
    fi

    # The script comes through a pipe: give the keyboard back to the installation
    info "Starting the installation"
    exec "$dir/install.sh" "$@" </dev/tty
}

main "$@"
