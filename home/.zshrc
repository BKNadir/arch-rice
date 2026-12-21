# ~/.zshrc

export EDITOR=nvim
export PATH="$HOME/.local/bin:$PATH"

# --- oh-my-zsh -------------------------------------------------------
export ZSH="$HOME/.oh-my-zsh"
plugins=(
    git sudo archlinux
    zsh-autosuggestions fast-syntax-highlighting
    copyfile copybuffer dirhistory
)
source "$ZSH/oh-my-zsh.sh"

# --- Historique et recherche floue (Ctrl+R) ---------------------------
HISTFILE=~/.zsh_history
HISTSIZE=10000
SAVEHIST=10000
setopt appendhistory hist_ignore_dups
source <(fzf --zsh)

# --- Invite -------------------------------------------------------------
eval "$(oh-my-posh init zsh --config "$HOME/.config/ohmyposh/EDM115-newline.omp.json")"

# --- Alias -----------------------------------------------------------
alias c='clear'
alias ff='fastfetch'
alias ls='eza -a --icons=always'
alias ll='eza -al --icons=always'
alias lt='eza -a --tree --level=1 --icons=always'
alias v='$EDITOR'
alias vim='$EDITOR'
alias shutdown='systemctl poweroff'
alias update-grub='sudo grub-mkconfig -o /boot/grub/grub.cfg'
alias wifi='qs ipc call panel toggle wifi'
alias raccourcis='qs ipc call help toggle'
alias dots='cd ~/dotfiles && git status -sb'

# --- Accueil dans les terminaux graphiques ------------------------------
[[ $(tty) == *pts* ]] && fastfetch --config examples/13
