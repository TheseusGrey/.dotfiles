
# Preflight to install package deps,
# This includes EVERYTHING for the dotfiles, not just programming stuffs
setup:
  echo 'setup'

# This will handle symlinking all the config to where it needs to be, basically what the 
# current setup.sh does
link:
  echo 'link'

# Eventually we might more complex stuff, such as pulling Nvidia drivers (if we still need it)
# Got a few other things I'd wanna set up as well, but one step at a time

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
  cd quickshell/scripts && go build -trimpath -ldflags="-s -w" -o {{ home_directory() }}/.local/bin/qsh ./cmd/qsh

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

system-setup:
  xdg-mime default yazi.desktop inode/directory
