set shell := ["bash", "-euo", "pipefail", "-c"]
dotfiles := justfile_directory()
home_dir := env_var('HOME')

# Default: show available recipes.
default:
  @just --list

# ─── Setup / linking (canonical; setup.sh is deprecated) ──────────────

# Ensure generated theme outputs exist before stowing (matugen/qsh fill them).
ensure-generated:
  #!/usr/bin/env bash
  set -euo pipefail
  DOTFILES="{{dotfiles}}"
  files=(
    quickshell/services/Colors.qml
    hypr/themes/matugen_colors.lua
    hypr/hyprpaper.conf
    chrome/matugen-chrome.css
    chrome/matugen-content.css
    kitty/matugen.conf
    zsh/matugen-fzf.sh
  )
  for f in "${files[@]}"; do
    mkdir -p "$(dirname "$DOTFILES/$f")"
    [ -e "$DOTFILES/$f" ] || : > "$DOTFILES/$f"
  done
  # Matugen outputs for KDE/Qt theming (live paths outside the repo).
  mkdir -p "$HOME/.local/share/color-schemes" "$HOME/.config/qt6ct/colors" "$HOME/.config/Kvantum/Matugen"
  [ -e "$HOME/.local/share/color-schemes/Matugen.colors" ] || : > "$HOME/.local/share/color-schemes/Matugen.colors"
  [ -e "$HOME/.config/qt6ct/colors/matugen.conf" ] || : > "$HOME/.config/qt6ct/colors/matugen.conf"
  [ -e "$HOME/.config/Kvantum/Matugen/Matugen.kvconfig" ] || : > "$HOME/.config/Kvantum/Matugen/Matugen.kvconfig"

# Symlink dotfiles into place (replaces deprecated setup.sh).
link: ensure-generated
  #!/usr/bin/env bash
  set -euo pipefail
  DOTFILES="{{dotfiles}}"
  link() { stow -v -R -d "$DOTFILES" -t "$2" "$1"; }

  # Home dotfiles (~/.zshrc, ~/.config/kdeglobals, etc.)
  link home "$HOME"

  # Librewolf chrome (profile dir varies)
  for d in "$HOME"/.config/librewolf/librewolf/*.default-release/chrome; do
    [ -d "$d" ] && link chrome "$d"
  done

  # Desktop entries (override system entries, e.g. yazi).
  mkdir -p "$HOME/.local/share/applications"
  link applications "$HOME/.local/share/applications"

  # xdg-desktop-portal config (routes FileChooser to termfilechooser/yazi on Hyprland).
  mkdir -p "$HOME/.config/xdg-desktop-portal"
  link xdg-desktop-portal "$HOME/.config/xdg-desktop-portal"

  # Config dirs stowed into ~/.config/<name>
  configs=(zsh nvim hypr kitty waybar quickshell matugen qt6ct Kvantum xdg-desktop-portal-termfilechooser)
  for config in "${configs[@]}"; do
    mkdir -p "$HOME/.config/$config"
    link "$config" "$HOME/.config/$config"
  done

# Full local setup: link configs, install cursor theme, build qsh, bootstrap theme.
setup: link install-cursors
  #!/usr/bin/env bash
  set -euo pipefail
  if command -v matugen >/dev/null 2>&1; then
    if command -v go >/dev/null 2>&1; then
      just --justfile "{{dotfiles}}/justfile" build-qsh >/dev/null
    fi
    if [ -x "$HOME/.local/bin/qsh" ]; then
      "$HOME/.local/bin/qsh" bootstrap || echo "warning: qsh bootstrap failed; run 'qsh theme default' manually" >&2
    else
      echo "warning: qsh is not installed; run 'just build-qsh' and then 'qsh bootstrap'" >&2
    fi
  else
    echo "warning: matugen is not installed; generated theme files will stay empty" >&2
  fi

# ─── Neovim ───────────────────────────────────────────────────────────

# Run all neovim tests
nvim-test:
  nvim --headless -c "PlenaryBustedDirectory nvim/tests/ {minimal_init = 'nvim/init.lua'}"

# Run a specific neovim test file
nvim-test-file file:
  nvim --headless -c "PlenaryBustedFile {{file}}"

# ─── Cursors ──────────────────────────────────────────────────────────
# Install the pinned Calcite Cursors Light theme (idempotent, cached archive)
install-cursors:
  ./bin/install-calcite-cursors

# ─── qsh (Quickshell TUI shell CLI) ────────────────────────────────────
# Build the qsh CLI into ~/.local/bin (replaces the old finder/socket recipes)
build-qsh:
  cd quickshell/scripts && go build -trimpath -ldflags="-s -w" -o {{ home_dir }}/.local/bin/qsh ./cmd/qsh

# Run the qsh test suite
test-qsh:
  cd quickshell/scripts && go test ./...

# Format, vet, and test everything under quickshell/scripts
check-qsh:
  cd quickshell/scripts && test -z "$(gofmt -l .)" && go vet ./... && go test ./...

# ─── AppArmor ─────────────────────────────────────────────────────────
# Summarise AppArmor denials and print candidate profile rules (minutes back)
aa-denials minutes="30":
  ./bin/aa-denials {{minutes}}

# ─── System defaults (cannot be stowed) ───────────────────────────────
# Apply system-level defaults. Run after `just link`.
system-setup:
  # Apply default apps (browser/terminal/file manager/editor) from qsh settings.
  # Falls back to built-in defaults when no settings exist.
  if [ -x "{{home_dir}}/.local/bin/qsh" ]; then {{home_dir}}/.local/bin/qsh apps apply; fi
