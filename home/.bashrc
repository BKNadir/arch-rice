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

[[ $(tty) == *pts* ]] && fastfetch --config examples/13
