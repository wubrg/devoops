#!/usr/bin/env bash

set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
PACKAGES_FILE="$ROOT/config/apt/packages.txt"
APPS_FILE="$ROOT/config/ubuntu/apps.optional.txt"
APPS_SOURCES_FILE="$ROOT/config/ubuntu/apps-apt-sources.txt"
HOMELAB_PACKAGES_FILE="$ROOT/config/ubuntu/homelab/packages.txt"
HOMELAB_HOLDS_FILE="$ROOT/config/ubuntu/homelab/holds.txt"
HOMELAB_SOURCES_FILE="$ROOT/config/ubuntu/homelab/apt-sources.txt"
SSHD_HARDENING_SOURCE="$ROOT/dotfiles/ssh/sshd-hardening.conf"
SSHD_HARDENING_TARGET="/etc/ssh/sshd_config.d/10-devoops-hardening.conf"
DEVOOPS_DIR="$HOME/.config/devoops"

apply=false
include_apps=false
list_only=false
link_dotfiles=false
dotfiles_only=false
setup_shell=false
SPACESHIP_TAG='v4.22.7'
SPACESHIP_COMMIT='ef7f71da63075ac5f842babfe11d9d8a5184feb4'
homelab=false
harden_ssh=false
new_hostname=""

usage() {
  cat <<'EOF'
Usage: devoops bootstrap [options]   (or scripts/bootstrap-ubuntu.sh)

Options:
  --list                         Print the reviewed inventory and exit.
  --dry-run                      Print planned actions without changing the device.
  --apply                        Permit package, link, or shell changes.
  --include-apps                 Include optional GUI applications (snap/apt).
  --link-dotfiles                Manage templates under ~/.config/devoops, and link
                                 the `devoops` command into ~/.local/bin.
  --setup-shell                  Install oh-my-zsh, create ~/.zshrc and the Kitty
                                 entrypoint if absent, and make zsh the login shell.
  --dotfiles-only                Skip package actions.

Homelab host profile:
  --homelab                      Install server tooling and apt-mark hold pinned
                                 packages (config/ubuntu/homelab/).
  --hostname NAME                Set the static hostname and the 127.0.1.1 entry.
  --harden-ssh                   Install the sshd drop-in (no passwords, no root).
                                 Refuses unless ~/.ssh/authorized_keys has a key.
                                 Only use after key login is confirmed working.
  -h, --help                     Show this help.

The default is a dry run. The script never uninstalls packages, manages secrets,
or replaces an existing non-symlink configuration target. Package installs use
sudo, so run --apply from an interactive terminal.
EOF
}

read_items() {
  sed -e 's/[[:space:]]*#.*$//' -e '/^[[:space:]]*$/d' "$1"
}

print_items() {
  echo "$1"
  read_items "$2" | sed 's/^/  /'
}

run_or_print() {
  if "$apply"; then
    "$@"
  else
    printf '[dry-run]'
    printf ' %q' "$@"
    printf '\n'
  fi
}

link_template() {
  local source="$1" target="$2"
  if [[ -e "$target" && ! -L "$target" ]]; then
    echo "Refusing to replace existing non-symlink: $target" >&2
    exit 2
  fi
  if "$apply"; then
    mkdir -p "$(dirname "$target")"
  fi
  run_or_print ln -sfn "$source" "$target"
}

# Create a file with the given content only if nothing exists at the path.
write_if_absent() {
  local target="$1" content="$2"
  if [[ -e "$target" || -L "$target" ]]; then
    echo "exists, left unchanged: $target"
    if ! grep -qF "$content" "$target" 2>/dev/null; then
      echo "  add this line after review: $content"
    fi
    return
  fi
  if "$apply"; then
    mkdir -p "$(dirname "$target")"
    printf '%s\n' "$content" >"$target"
    echo "created: $target"
  else
    echo "[dry-run] create $target containing: $content"
  fi
}

# Alfred-style launcher hotkey: Alt+Space (Option+Space on a Mac keyboard) runs ulauncher-toggle.
# On Wayland, Ulauncher cannot grab a global hotkey itself, so it is a GNOME custom shortcut.
# GNOME's window menu also uses Alt+Space; that binding is cleared.
setup_launcher_hotkey() {
  command -v gsettings >/dev/null 2>&1 || { echo "gsettings not found; skipping launcher hotkey"; return; }
  local schema=org.gnome.settings-daemon.plugins.media-keys
  local path=/org/gnome/settings-daemon/plugins/media-keys/custom-keybindings/devoops-ulauncher/
  local list; list=$(gsettings get "$schema" custom-keybindings)
  if [[ $list == *"$path"* ]] \
     && [[ $(gsettings get "$schema.custom-keybinding:$path" binding) == "'<Alt>space'" ]]; then
    echo "launcher hotkey already set: Alt+Space -> ulauncher-toggle"
  else
    if [[ $list != *"$path"* ]]; then
      if [[ $list == "@as []" || $list == "[]" ]]; then list="['$path']"; else list="${list%]}, '$path']"; fi
      run_or_print gsettings set "$schema" custom-keybindings "$list"
    fi
    run_or_print gsettings set "$schema.custom-keybinding:$path" name 'Ulauncher'
    run_or_print gsettings set "$schema.custom-keybinding:$path" command 'ulauncher-toggle'
    run_or_print gsettings set "$schema.custom-keybinding:$path" binding '<Alt>space'
  fi
  if [[ $(gsettings get org.gnome.desktop.wm.keybindings activate-window-menu) == *"<Alt>space"* ]]; then
    run_or_print gsettings set org.gnome.desktop.wm.keybindings activate-window-menu "[]"
  fi
  # Start Ulauncher at login (the package ships a systemd user unit).
  if systemctl --user is-enabled ulauncher >/dev/null 2>&1; then
    echo "ulauncher user service already enabled"
  else
    run_or_print systemctl --user enable --now ulauncher
  fi
}

# Install a third-party apt source with a fingerprint-checked keyring.
# Sets sources_changed=true when anything had to be added.
add_apt_source() {
  local name="$1" fpr="$2" key_url="$3" deb="$4"
  local keyring="/usr/share/keyrings/$name-archive-keyring.gpg"
  local list="/etc/apt/sources.list.d/$name.list"
  local codename; codename=$(sed -n 's/^VERSION_CODENAME=//p' /etc/os-release)
  local line="${deb//\{keyring\}/$keyring}"
  line="${line//\{codename\}/$codename}"
  if [[ -r $keyring && -r $list ]] && grep -qxF "$line" "$list" \
     && gpg --show-keys --with-colons "$keyring" 2>/dev/null | grep -q "^fpr:::::::::$fpr:"; then
    echo "apt source already configured: $name"
    return
  fi
  local tmp; tmp=$(mktemp -d -t devoops-apt.XXXXXX)
  curl -fsSL "${key_url//\{codename\}/$codename}" -o "$tmp/key"
  if grep -q -- '-----BEGIN PGP' "$tmp/key"; then
    gpg --dearmor <"$tmp/key" >"$tmp/key.gpg"
  else
    cp "$tmp/key" "$tmp/key.gpg"
  fi
  if ! gpg --show-keys --with-colons "$tmp/key.gpg" 2>/dev/null | grep -q "^fpr:::::::::$fpr:"; then
    echo "Refusing $name: key at $key_url does not match fingerprint $fpr" >&2
    rm -rf "$tmp"
    exit 2
  fi
  printf '%s\n' "$line" >"$tmp/list"
  echo "verified key for $name: $fpr"
  run_or_print sudo install -m 0644 "$tmp/key.gpg" "$keyring"
  run_or_print sudo install -m 0644 "$tmp/list" "$list"
  rm -rf "$tmp"
  sources_changed=true
}

is_installed() {
  dpkg-query -W -f='${Status}' "$1" 2>/dev/null | grep -q 'install ok installed'
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --list) list_only=true ;;
    --dry-run) apply=false ;;
    --apply) apply=true ;;
    --include-apps) include_apps=true ;;
    --link-dotfiles) link_dotfiles=true ;;
    --setup-shell) setup_shell=true ;;
    --dotfiles-only) dotfiles_only=true ;;
    --homelab) homelab=true ;;
    --harden-ssh) harden_ssh=true ;;
    --hostname)
      new_hostname="${2:-}"
      if [[ ! "$new_hostname" =~ ^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?$ ]]; then
        echo "Invalid hostname: '$new_hostname'" >&2; exit 2
      fi
      shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown argument: $1" >&2; usage >&2; exit 2 ;;
  esac
  shift
done

if "$list_only"; then
  print_items 'apt packages:' "$PACKAGES_FILE"
  print_items 'Optional apps:' "$APPS_FILE"
  print_items 'Homelab packages:' "$HOMELAB_PACKAGES_FILE"
  print_items 'Homelab holds:' "$HOMELAB_HOLDS_FILE"
  exit 0
fi

if ! command -v apt-get >/dev/null 2>&1; then
  echo 'This script targets Ubuntu (apt-get not found).' >&2
  exit 2
fi

if ! "$dotfiles_only"; then
  missing=()
  sources_changed=false
  if "$homelab"; then
    while IFS='|' read -r name fpr key_url deb; do
      add_apt_source "$name" "$fpr" "$key_url" "$deb"
    done < <(read_items "$HOMELAB_SOURCES_FILE")
  fi
  if "$include_apps"; then
    while IFS='|' read -r name fpr key_url deb; do
      add_apt_source "$name" "$fpr" "$key_url" "$deb"
    done < <(read_items "$APPS_SOURCES_FILE")
  fi
  while IFS= read -r pkg; do
    if is_installed "$pkg"; then
      echo "package already installed: $pkg"
    else
      missing+=("$pkg")
    fi
  done < <(read_items "$PACKAGES_FILE")

  if "$homelab"; then
    while IFS= read -r pkg; do
      if is_installed "$pkg"; then
        echo "package already installed: $pkg"
      else
        missing+=("$pkg")
      fi
    done < <(read_items "$HOMELAB_PACKAGES_FILE")
  fi

  if (( ${#missing[@]} )) || "$sources_changed"; then
    run_or_print sudo apt-get update
  fi
  if (( ${#missing[@]} )); then
    run_or_print sudo apt-get install -y "${missing[@]}"
  fi

  if "$homelab"; then
    held=$(apt-mark showhold)
    while IFS= read -r pkg; do
      if grep -qx "$pkg" <<<"$held"; then
        echo "package already held: $pkg"
      else
        run_or_print sudo apt-mark hold "$pkg"
      fi
    done < <(read_items "$HOMELAB_HOLDS_FILE")
  fi

  # Register the NVIDIA runtime with Docker so `docker run --gpus all` works.
  # (k3s detects the runtime itself; this is only for Docker.)
  if "$homelab" && grep -qx 'nvidia-container-toolkit' < <(read_items "$HOMELAB_PACKAGES_FILE" | awk '{print $1}'); then
    if grep -q '"nvidia"' /etc/docker/daemon.json 2>/dev/null; then
      echo "docker nvidia runtime already configured"
    else
      run_or_print sudo nvidia-ctk runtime configure --runtime=docker
      run_or_print sudo systemctl restart docker
    fi
  fi

  # Docker Engine: let the current user talk to the daemon without sudo.
  if ! id -nG "$USER" | tr ' ' '\n' | grep -qx docker; then
    run_or_print sudo usermod -aG docker "$USER"
    echo 'note: docker group membership takes effect after logging out and back in.'
  fi

  # rustup ships without a default toolchain.
  if ! rustup default >/dev/null 2>&1; then
    run_or_print rustup default stable
  fi

  if "$include_apps"; then
    while read -r manager pkg flags; do
      case "$manager" in
        snap)
          if snap list "$pkg" >/dev/null 2>&1; then
            echo "snap already installed: $pkg"
          else
            # shellcheck disable=SC2086
            run_or_print sudo snap install "$pkg" $flags
          fi
          ;;
        apt)
          if is_installed "$pkg"; then
            echo "package already installed: $pkg"
          else
            run_or_print sudo apt-get install -y "$pkg"
          fi
          ;;
        *) echo "Unknown app manager '$manager' for $pkg" >&2; exit 2 ;;
      esac
    done < <(read_items "$APPS_FILE")
    setup_launcher_hotkey
  fi
fi

if "$link_dotfiles"; then
  link_template "$ROOT/dotfiles/shell/zshrc" "$DEVOOPS_DIR/shell/zshrc"
  link_template "$ROOT/dotfiles/shell/path.zsh" "$DEVOOPS_DIR/shell/path.zsh"
  link_template "$ROOT/dotfiles/shell/aliases.common.zsh" "$DEVOOPS_DIR/shell/aliases.common.zsh"
  link_template "$ROOT/dotfiles/shell/functions.common.zsh" "$DEVOOPS_DIR/shell/functions.common.zsh"
  link_template "$ROOT/dotfiles/kitty/kitty.conf" "$DEVOOPS_DIR/kitty/kitty.conf"
  link_template "$ROOT/bin/devoops" "$HOME/.local/bin/devoops"   # `devoops bootstrap ...` on PATH
  if [[ ! -e "$DEVOOPS_DIR/shell/local.zsh" ]]; then
    run_or_print cp "$ROOT/dotfiles/shell/local.example.zsh" "$DEVOOPS_DIR/shell/local.zsh"
  fi
  if [[ ! -e "$DEVOOPS_DIR/kitty/local.conf" ]]; then
    run_or_print cp "$ROOT/dotfiles/kitty/local.example.conf" "$DEVOOPS_DIR/kitty/local.conf"
  fi
fi

if "$setup_shell"; then
  if [[ -d "$HOME/.oh-my-zsh" ]]; then
    echo "oh-my-zsh already present: $HOME/.oh-my-zsh"
  else
    # Plain clone instead of the upstream installer, which rewrites ~/.zshrc.
    run_or_print git clone --depth 1 https://github.com/ohmyzsh/ohmyzsh.git "$HOME/.oh-my-zsh"
  fi

  # Spaceship prompt (same theme as the Mac), pinned to a release tag and its commit.
  spaceship_dir="$HOME/.oh-my-zsh/custom/themes/spaceship-prompt"
  if [[ -d "$spaceship_dir" ]]; then
    echo "spaceship-prompt already present: $spaceship_dir"
  else
    run_or_print git clone --quiet --depth 1 --branch "$SPACESHIP_TAG" \
      https://github.com/spaceship-prompt/spaceship-prompt.git "$spaceship_dir"
    if "$apply"; then
      got=$(git -C "$spaceship_dir" rev-parse HEAD)
      if [[ "$got" != "$SPACESHIP_COMMIT" ]]; then
        rm -rf "$spaceship_dir"
        echo "spaceship-prompt $SPACESHIP_TAG is $got, expected $SPACESHIP_COMMIT; removed" >&2
        exit 1
      fi
    fi
  fi
  run_or_print ln -sfn "$spaceship_dir/spaceship.zsh-theme" \
    "$HOME/.oh-my-zsh/custom/themes/spaceship.zsh-theme"

  # shellcheck disable=SC2016  # $HOME must stay literal in ~/.zshrc
  write_if_absent "$HOME/.zshrc" 'source "$HOME/.config/devoops/shell/zshrc"'
  write_if_absent "$HOME/.config/kitty/kitty.conf" 'include ~/.config/devoops/kitty/kitty.conf'

  zsh_path=$(command -v zsh || echo /usr/bin/zsh)
  current_shell=$(getent passwd "$USER" | cut -d: -f7)
  if [[ "$current_shell" == "$zsh_path" ]]; then
    echo "login shell already zsh: $zsh_path"
  else
    run_or_print chsh -s "$zsh_path"
  fi
fi

if [[ -n "$new_hostname" ]]; then
  if [[ "$(hostnamectl --static)" == "$new_hostname" ]]; then
    echo "hostname already set: $new_hostname"
  else
    run_or_print sudo hostnamectl set-hostname "$new_hostname"
    run_or_print sudo sed -i "s/^127\.0\.1\.1[[:space:]].*/127.0.1.1\t$new_hostname/" /etc/hosts
  fi
fi

if "$harden_ssh"; then
  if ! grep -qE '^(ssh-|ecdsa-|sk-)' "$HOME/.ssh/authorized_keys" 2>/dev/null; then
    echo "Refusing --harden-ssh: no key in $HOME/.ssh/authorized_keys (would lock out password login)." >&2
    exit 2
  fi
  if cmp -s "$SSHD_HARDENING_SOURCE" "$SSHD_HARDENING_TARGET"; then
    echo "sshd hardening already installed: $SSHD_HARDENING_TARGET"
  else
    run_or_print sudo install -m 0644 "$SSHD_HARDENING_SOURCE" "$SSHD_HARDENING_TARGET"
    run_or_print sudo sshd -t
    run_or_print sudo systemctl reload ssh
    echo 'note: confirm a NEW key-based session works before closing the current one.'
  fi
fi
