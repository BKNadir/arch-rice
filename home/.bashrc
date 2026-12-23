# ~/.bashrc
[[ $- != *i* ]] && return

for EDITOR in nvim vim nano; do command -v "$EDITOR" >/dev/null && break; done; export EDITOR
export PATH="$HOME/.local/bin:$PATH"

HISTSIZE=10000
HISTCONTROL=ignoredups

command -v oh-my-posh >/dev/null && eval "$(oh-my-posh init bash --config "$HOME/.config/ohmyposh/EDM115-newline.omp.json")"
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

# --- Claude Code on Ollama Cloud: claude-lama ------------------------------
#   claude-lama              launch Claude Code with the last selected model
#   claude-lama -l           list Ollama Cloud models (tool-capable), pick one, then launch
#   claude-lama -c           continue the most recent Claude Code session in the current directory
#   claude-lama --continue   same as -c (both options are forwarded to Claude Code)
# On first launch, the API key (ollama.com/settings/keys) is requested once and saved
# in ~/.config/ollama-cloud/ (outside the repository, readable only by you) with the last chosen model.
claude-lama() {
    local dir="$HOME/.config/ollama-cloud" key model
    local key_file="$dir/api-key" model_file="$dir/model"
    mkdir -p "$dir" && chmod 700 "$dir"

    if [[ ! -s $key_file ]]; then
        printf 'Clé API Ollama Cloud (une seule fois) : '
        read -rs key; echo
        [[ -z $key ]] && return 1
        (umask 077; printf '%s' "$key" > "$key_file")
    fi

    model="glm-5.3-flash"
    [[ -s $model_file ]] && model="$(<"$model_file")"

    if [[ $1 == -l || $1 == --liste ]]; then
        shift
        local choice
        choice=$(curl -fsS -m 15 https://ollama.com/api/tags \
            | jq -r '.models | map(select(.capabilities | index("tools")))
                     | sort_by(.modified_at) | reverse | .[]
                     | "\(.name)\t\(.modified_at[:10])\t\(.capabilities - ["completion","tools"] | join(", "))"' \
            | column -t -s $'\t' \
            | fzf --height 60% --reverse --prompt "Modèle > " \
                  --header "Actuel : $model   (Entrée pour choisir, Échap pour annuler)" \
            | awk '{print $1}')
        [[ -z $choice ]] && return 1
        model="$choice"
        printf '%s' "$model" > "$model_file"
    fi

    echo "Claude Code sur Ollama Cloud — modèle : $model"
    ANTHROPIC_BASE_URL=https://ollama.com \
    ANTHROPIC_AUTH_TOKEN="$(<"$key_file")" \
    ANTHROPIC_API_KEY="" \
    claude --model "$model" "$@"
}

[[ $(tty) == *pts* ]] && fastfetch --config examples/13
