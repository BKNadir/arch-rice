# ~/.bashrc
[[ $- != *i* ]] && return

export EDITOR=nvim
export PATH="$HOME/.local/bin:$PATH"

HISTSIZE=10000
HISTCONTROL=ignoredups

eval "$(oh-my-posh init bash --config "$HOME/.config/ohmyposh/EDM115-newline.omp.json")"
eval "$(fzf --bash)"

alias c='clear'
alias ff='fastfetch'
alias ls='eza -a --icons=always'
alias ll='eza -al --icons=always'
alias lt='eza -a --tree --level=1 --icons=always'
alias v='$EDITOR'
alias vim='$EDITOR'
alias shutdown='systemctl poweroff'
alias wifi='qs ipc call panel toggle wifi'
alias raccourcis='qs ipc call help toggle'

# --- Claude Code sur Ollama Cloud : claude-lama ---------------------------
# Au premier lancement, demande la clé API (ollama.com/settings/keys) et l'enregistre
# dans ~/.config/ollama-cloud/api-key (hors dépôt, lisible par toi seul).
claude-lama() {
    local key_file="$HOME/.config/ollama-cloud/api-key" key
    if [[ ! -s $key_file ]]; then
        printf 'Clé API Ollama Cloud (une seule fois) : '
        read -rs key; echo
        [[ -z $key ]] && return 1
        mkdir -p "${key_file%/*}" && chmod 700 "${key_file%/*}"
        (umask 077; printf '%s' "$key" > "$key_file")
    fi
    ANTHROPIC_BASE_URL=https://ollama.com \
    ANTHROPIC_AUTH_TOKEN="$(<"$key_file")" \
    ANTHROPIC_API_KEY="" \
    claude --model glm-5.3-flash "$@"
}

[[ $(tty) == *pts* ]] && fastfetch --config examples/13
