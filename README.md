# Java Devpod Image

Ubuntu 20.04 based container for Java remote development with Neovim / LazyVim.

## File structure

```
devpod/
├── Dockerfile          # OCI-compatible, works with Docker (local) and Podman (CI)
├── environment.yml     # micromamba package spec — single source of truth
├── entrypoint.sh       # first-run initialisation: dotfiles clone + stow
├── .gitlab-ci.yml      # build → test → publish pipeline
└── build-local.sh      # local build convenience script (macOS)
```

## Local build (macOS + Docker)

```bash
chmod +x build-local.sh

# Build only
./build-local.sh

# Build and drop into interactive shell (no dotfiles)
./build-local.sh --run

# Build and drop into shell with dotfiles applied
DOTFILES_REPO=git@gitlab.example.internal:you/dotfiles.git \
  ./build-local.sh --run

# Run shell without rebuilding
./build-local.sh --run --no-build
```

SSH keys are mounted read-only from `~/.ssh` when using `--run`.  
For HTTPS with a token: `DOTFILES_REPO=https://oauth2:TOKEN@gitlab.example.internal/you/dotfiles.git`

## Dotfiles

The entrypoint runs once on first container start (guarded by `~/.dotfiles-initialized`):

1. Clones `DOTFILES_REPO` to `~/.dotfiles`
2. Runs `stow --restow --target=$HOME <package>` for each package in `STOW_PACKAGES`

Expected dotfiles repo layout (standard GNU Stow structure):

```
dotfiles/
├── zsh/
│   └── .zshrc
├── nvim/
│   └── .config/nvim/...
└── git/
    └── .gitconfig
```

To re-run dotfiles setup: `rm ~/.dotfiles-initialized` and restart the container.

## CI build (GitLab + Podman)

Configure these in **GitLab → Settings → CI/CD → Variables**:

| Variable | Description |
|---|---|
| `MICROMAMBA_URL` | Internal artifact URL for the micromamba static binary |
| `CONDA_CHANNEL` | Internal Nexus/Artifactory conda-forge proxy URL |
| `INTERNAL_REGISTRY` | Internal container registry hostname |
| `REGISTRY_USER` | Registry login (not masked) |
| `REGISTRY_PASSWORD` | Registry password (**masked**) |

## Package management philosophy

| Tool | Source | Reason |
|---|---|---|
| `zsh` | apt | System shell; 5.8 from focal is sufficient |
| `stow` | apt | Not in conda-forge; 2.2.2 from focal is fine |
| `build-essential`, `cmake` | apt | Compiler toolchain; system-level |
| `neovim` | micromamba | apt ships 0.4.3; need 0.10+ for LazyVim |
| `ripgrep` | micromamba | apt ships 11.x; need 14.x |
| `fd` | micromamba | apt ships 7.4; need 10.x (breaking changes in 8.x) |
| `lazygit`, `fzf`, `git` | micromamba | More recent versions than apt provides |
| LSP servers, formatters | Mason (runtime) | No network at build time; managed by Neovim |
| Neovim plugins | lazy.nvim (runtime) | Managed by LazyVim on first start |
| JDK | TBD | Separate layer once base is stable |
