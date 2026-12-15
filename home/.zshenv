. "$HOME/.cargo/env"

export DOTFILES=~/.dotfiles
export EDITOR=nvim
export TERMINAL=kitty
export MANPAGER="nvim +Man!"

# FZF colors are generated from matugen theme. Keep fallback minimal.
export FZF_DEFAULT_OPTS="${FZF_DEFAULT_OPTS:-} --height 62% --layout=reverse --prompt='❯ ' --pointer='󰅂'"
[ -f "$HOME/.config/zsh/matugen-fzf.sh" ] && source "$HOME/.config/zsh/matugen-fzf.sh"

