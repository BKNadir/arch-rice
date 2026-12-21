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

# --- Claude Code sur Ollama Cloud -------------------------------------------
# Clé API dans ~/.config/ollama-cloud/api-key (hors dépôt, droits 600).
# Modèle par défaut modifiable : OLLAMA_CLAUDE_MODEL=kimi-k2.7-code claude-ollama
claude-ollama() {
    local key_file="$HOME/.config/ollama-cloud/api-key"
    if [[ ! -r $key_file ]]; then
        echo "Clé Ollama Cloud absente. Enregistre-la avec : ollama-cloud-key" >&2
        return 1
    fi
    ANTHROPIC_BASE_URL=https://ollama.com \
    ANTHROPIC_AUTH_TOKEN="$(<"$key_file")" \
    ANTHROPIC_API_KEY="" \
    claude --model "${OLLAMA_CLAUDE_MODEL:-glm-5.3-flash}" "$@"
}

# Enregistre (ou remplace) la clé Ollama Cloud sans l'afficher à l'écran
ollama-cloud-key() {
    local dir="$HOME/.config/ollama-cloud" key
    mkdir -p "$dir" && chmod 700 "$dir"
    printf 'Clé API Ollama Cloud : '
    read -rs key; echo
    [[ -z $key ]] && { echo "Aucune clé saisie." >&2; return 1; }
    (umask 077; printf '%s' "$key" > "$dir/api-key")
    echo "Clé enregistrée dans $dir/api-key"
}

# --- Accueil dans les terminaux graphiques ------------------------------
[[ $(tty) == *pts* ]] && fastfetch --config examples/13
