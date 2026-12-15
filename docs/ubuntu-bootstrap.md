# Personal Ubuntu bootstrap

The Ubuntu counterpart to [mac-bootstrap.md](mac-bootstrap.md). The same contract applies: versioned manifests are the source of truth, each device is a materialized target, nothing is installed by default, and machine-local differences live in untracked overrides.

## Package policy

- `config/apt/packages.txt` mirrors `config/homebrew/formulae.txt` with native apt packages. GNU coreutils, findutils, sed, and tar are Ubuntu defaults and are omitted.
- `config/ubuntu/apps.optional.txt` mirrors the optional casks with snap or apt packages. Mac-only applications are listed in comments with their Linux alternatives.
- Third-party apt sources for apps are in `config/ubuntu/apps-apt-sources.txt`, with the same fingerprint check as the homelab sources. Only the Ulauncher PPA is listed.
- **Alfred → Ulauncher.** `--include-apps` installs Ulauncher (stable 5.x from its PPA) and enables its systemd user service, so it starts at login. It also binds **Alt+Space** (the same keys as Option+Space on a Mac) to `ulauncher-toggle` as a GNOME custom shortcut: Ulauncher can't grab a global hotkey itself on Wayland. GNOME's window menu also used Alt+Space; that binding is cleared. Extensions are installed from Ulauncher's own preferences, not by this script. Their system dependencies are in the apps list: `fzf` and `fd-find` for Fuzzy Finder, and `python3-spotipy` for Spotify API. Ubuntu blocks that extension's own `pip install --user` (PEP 668), so its Python module comes from apt. System, Obsidian and Theme Synchronizer need nothing beyond Ulauncher.
- **Deskflow** shares one keyboard, mouse and clipboard between the Mac and Ubuntu. On Ubuntu it's the apt package. On the Mac it's the `.dmg` of the **same version** from github.com/deskflow/deskflow/releases (there's no Homebrew cask). Pair the machines with TLS on and fingerprint checks. To pause sharing, stop it from Deskflow's window or tray icon, or quit the app on either machine. Nothing else depends on it.
- Docker Engine (`docker.io` and `docker-compose-v2`) is the container runtime on Ubuntu. Rancher Desktop's VM isn't needed on Linux. The script adds the user to the `docker` group, which takes effect at the next login.
- `rustup` ships without a toolchain; the script runs `rustup default stable`.

## Shell and Kitty policy

The shared templates in `dotfiles/` are linked under `~/.config/devoops/` exactly as on macOS. `path.zsh` and `zshrc` detect Homebrew only when it is present and fall back to the Ubuntu locations for `zsh-autosuggestions` and `autojump`.

`--setup-shell` is the one Ubuntu-specific step. It clones oh-my-zsh into `~/.oh-my-zsh` (without the upstream installer, which rewrites `~/.zshrc`), installs the Spaceship prompt theme (the Mac's theme) pinned to v4.22.7 and its commit, creates `~/.zshrc` and `~/.config/kitty/kitty.conf` as one-line entrypoints **only if they do not exist**, and runs `chsh` to make zsh the login shell. Existing files are left unchanged, and the script prints the line to add by hand.

## Commands

```bash
scripts/bootstrap-ubuntu.sh --list
scripts/bootstrap-ubuntu.sh --dry-run
scripts/bootstrap-ubuntu.sh --include-apps --link-dotfiles --setup-shell --dry-run
```

Apply from an interactive terminal (sudo and `chsh` prompt for a password):

```bash
scripts/bootstrap-ubuntu.sh --apply
scripts/bootstrap-ubuntu.sh --apply --include-apps
scripts/bootstrap-ubuntu.sh --apply --link-dotfiles --setup-shell --dotfiles-only
```

Log out and back in afterwards so the login shell and `docker` group change take effect.

## Homelab host profile

The opt-in flags below turn an Ubuntu install into the `waltr` homelab host. The cluster platform (k3s, GitOps, workloads) and its docs live in a separate homelab repo. This repo only covers the host baseline.

- `--homelab` installs `config/ubuntu/homelab/packages.txt` (openssh-server, vim, htop, btop, tmux, ncdu, smartmontools, zfsutils-linux, rclone) and runs `apt-mark hold` on everything in `config/ubuntu/homelab/holds.txt`. Only the `nvidia-driver-580` metapackage is held, which keeps the Pascal-compatible branch. Kernel-matched Nvidia modules are left unheld so they follow kernel updates.
- `--homelab` also adds the third-party apt repositories in `config/ubuntu/homelab/apt-sources.txt`. Each line pins the signing key's **fingerprint**: the key is downloaded, de-armored if needed, and refused unless the fingerprint matches, then installed under `/usr/share/keyrings/` with a `signed-by` source line. Currently this covers NVIDIA's `libnvidia-container` repo (for `nvidia-container-toolkit`), Tailscale's repo, and NordVPN's repo (suite `stable`, not per-release). Installing `nordvpn` adds you to the `nordvpn` group; log out and back in before using the CLI, and allowlist the LAN and tailnet before connecting. The toolkit is deliberately not held, because it gets security fixes. When the toolkit is in the package list, the script also registers the NVIDIA runtime with Docker (`nvidia-ctk runtime configure --runtime=docker`). k3s detects the runtime on its own.
- `--hostname NAME` sets the static hostname and rewrites the `127.0.1.1` line in `/etc/hosts`.
- `--harden-ssh` installs `dotfiles/ssh/sshd-hardening.conf` as `/etc/ssh/sshd_config.d/10-devoops-hardening.conf` (no password auth, no root login), validates it with `sshd -t`, and reloads sshd. It refuses to run unless `~/.ssh/authorized_keys` contains a key. Only run it after key login from another machine has been confirmed, and keep the current session open until a new one connects.

```bash
scripts/bootstrap-ubuntu.sh --homelab --hostname waltr --dry-run
scripts/bootstrap-ubuntu.sh --apply --homelab --hostname waltr
# after confirming key login from the Mac:
scripts/bootstrap-ubuntu.sh --apply --dotfiles-only --harden-ssh
```

Authorized keys stay manual: paste the public key into `~/.ssh/authorized_keys` yourself.

## Not managed

Git identity (`git config --global user.name/user.email`), SSH keys, `gh auth`, and any credentials stay manual by design.
