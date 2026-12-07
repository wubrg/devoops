# Personal Ubuntu bootstrap

The Ubuntu counterpart to [mac-bootstrap.md](mac-bootstrap.md). The same contract applies: versioned manifests are the source of truth, each device is a materialized target, nothing is installed by default, and machine-local differences live in untracked overrides.

## Package policy

- `config/apt/packages.txt` mirrors `config/homebrew/formulae.txt` with native apt packages. GNU coreutils, findutils, sed, and tar are Ubuntu defaults and are omitted.
- `config/ubuntu/apps.optional.txt` mirrors the optional casks with snap or apt packages. Mac-only applications are listed in comments with their Linux alternatives.
- Docker Engine (`docker.io` and `docker-compose-v2`) is the container runtime on Ubuntu. Rancher Desktop's VM isn't needed on Linux. The script adds the user to the `docker` group, which takes effect at the next login.
- `rustup` ships without a toolchain; the script runs `rustup default stable`.

## Shell and Kitty policy

The shared templates in `dotfiles/` are linked under `~/.config/devoops/` exactly as on macOS. `path.zsh` and `zshrc` detect Homebrew only when it is present and fall back to the Ubuntu locations for `zsh-autosuggestions` and `autojump`.

`--setup-shell` is the one Ubuntu-specific step. It clones oh-my-zsh into `~/.oh-my-zsh` (without the upstream installer, which rewrites `~/.zshrc`), creates `~/.zshrc` and `~/.config/kitty/kitty.conf` as one-line entrypoints **only if they do not exist**, and runs `chsh` to make zsh the login shell. Existing files are left unchanged, and the script prints the line to add by hand.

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

## Not managed

Git identity (`git config --global user.name/user.email`), SSH keys, `gh auth`, and any credentials stay manual by design.
