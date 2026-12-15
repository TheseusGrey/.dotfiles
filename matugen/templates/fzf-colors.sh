# Generated from wallpaper colors by matugen. Do not hand-edit.
# Source template: ~/.config/matugen/templates/fzf-colors.sh

# fzf color theme (mapped from matugen palette)
export FZF_DEFAULT_OPTS=" \
    --height 62% --layout=reverse \
    --color=fg:{{ colors.on_surface.default.hex }},bg:{{ colors.surface.default.hex }},hl:{{ colors.primary.default.hex }} \
    --color=fg+:{{ colors.on_surface.default.hex }},bg+:{{ colors.surface_container_high.default.hex }},hl+:{{ colors.primary.default.hex }} \
    --color=info:{{ colors.secondary.default.hex }},prompt:{{ colors.error.default.hex }},pointer:{{ colors.tertiary.default.hex }} \
    --color=marker:{{ colors.tertiary.default.hex }},spinner:{{ colors.tertiary.default.hex }},header:{{ colors.secondary.default.hex }} \
    --color=border:{{ colors.outline_variant.default.hex }},label:{{ colors.on_surface_variant.default.hex }} \
    --prompt='❯ ' \
    --pointer='󰅂'"
