# devoops

Personal macOS and Ubuntu development-device setup.

This repository contains a small, personal-only baseline for portable command-line tools, optional development applications, and opt-in shell/Kitty templates. It is intentionally separate from work-owned infrastructure and agent-specific configuration.

## Scope

Included:

- Homebrew formulae (macOS) and apt packages (Ubuntu) for general development work.
- Optional GUI applications for development and personal productivity.
- Portable zsh and Kitty templates with untracked machine-local override hooks.
- Dry-run-first bootstrap commands.

Excluded:

- Work cloud, VPN, jump-host, Chef, OCI, Kubernetes, Jira, and enterprise aliases.
- Agent runtimes, model configuration, MCP settings, role profiles, and orchestration.
- Secrets, credentials, SSH keys, cloud profiles, personal app data, and machine-specific paths.

## Preview

`devoops bootstrap` runs the bootstrap for the current OS (`scripts/bootstrap-mac.sh` on macOS, `scripts/bootstrap-ubuntu.sh` on Ubuntu). It is idempotent: re-run it with the same flags to bring a machine up to date. `--link-dotfiles` puts the `devoops` command on PATH at `~/.local/bin/devoops`; on a new machine, run the script directly the first time (for example `scripts/bootstrap-ubuntu.sh --link-dotfiles --dotfiles-only --apply`).

```bash
devoops bootstrap --list
devoops bootstrap --dry-run
devoops bootstrap --include-casks --dry-run
devoops bootstrap --link-dotfiles --dotfiles-only --dry-run
```

Applying packages or linking local configuration requires an explicit `--apply` invocation. The script never uninstalls packages and refuses to replace an existing non-symlink target.

On Ubuntu, the same command runs the Ubuntu bootstrap:

```bash
devoops bootstrap --list
devoops bootstrap --include-apps --link-dotfiles --setup-shell --dry-run
devoops bootstrap --homelab --hostname waltr --dry-run   # homelab host profile
```

See [docs/mac-bootstrap.md](docs/mac-bootstrap.md) and [docs/ubuntu-bootstrap.md](docs/ubuntu-bootstrap.md) for the setup contract and review gates.
