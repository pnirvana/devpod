# =============================================================================
# Java Devpod — Ubuntu 20.04 base
# =============================================================================
# Build args with local-friendly defaults.
# Override in CI via --build-arg or GitLab CI variables to point at internal
# mirrors instead of the public internet.
# =============================================================================

ARG UBUNTU_VERSION=20.04
FROM --platform=linux/amd64 ubuntu:${UBUNTU_VERSION}

# -----------------------------------------------------------------------------
# Build arguments
# -----------------------------------------------------------------------------

# micromamba static binary — single file, no installer script needed.
# Local default: GitHub releases.  CI override: internal artifact URL.

ARG MICROMAMBA_PLATFORM=linux-64
ARG MICROMAMBA_URL=https://github.com/mamba-org/micromamba-releases/releases/latest/download/micromamba-${MICROMAMBA_PLATFORM}

# Conda channel used for all mamba installs.
# Local default: conda-forge.  CI override: internal conda mirror URL.
ARG CONDA_CHANNEL=conda-forge

# Dev user inside the container
ARG DEV_USER=dev
ARG DEV_UID=1000
ARG DEV_GID=1000

# -----------------------------------------------------------------------------
# Environment variables
# -----------------------------------------------------------------------------
ENV DEBIAN_FRONTEND=noninteractive \
    TZ=Europe/Zurich \
    MAMBA_ROOT_PREFIX=/opt/micromamba \
    MAMBA_EXE=/usr/local/bin/micromamba \
    MAMBA_NO_BANNER=1 \
    LANG=en_US.UTF-8 \
    LC_ALL=en_US.UTF-8 \
    PATH="/opt/micromamba/bin:${PATH}"

# -----------------------------------------------------------------------------
# 1. Unminimize the Ubuntu base image
# The official ubuntu:20.04 image ships stripped of manpages, docs, locale
# data, and other content removed by the minimization process.  We pay this
# cost once at build time so the running container behaves like a normal
# Ubuntu install.  The `yes |` answers the interactive confirmation prompt.
# -----------------------------------------------------------------------------
RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        apt-utils \
        dialog \
    && yes | unminimize \
    && rm -rf /var/lib/apt/lists/*

# -----------------------------------------------------------------------------
# 2. System packages via apt
# Kept strictly minimal — only things that are:
#   a) genuine system-level dependencies (compilers, shared libs, sudo), OR
#   b) not available via micromamba
#
# NOT here: ripgrep, fd, fzf, git, lazygit, nvim — all go through
# micromamba so we get current versions instead of whatever Ubuntu 20.04 ships.
# -----------------------------------------------------------------------------
RUN apt-get update && apt-get install -y --no-install-recommends \
        # Shell
        zsh \
        # Network tools needed before micromamba is bootstrapped
        curl \
        wget \
        ca-certificates \
        # Locale
        locales \
        # Sudo for the dev user
        sudo \
        # Build toolchain — compiles treesitter grammars and luarocks C extensions
        build-essential \
        cmake \
        pkg-config \
        # Shared libs that Neovim / LSP servers commonly link against
        libstdc++6 \
        libgcc-s1 \
        # unzip / tar / gzip needed by Mason (nvim LSP installer)
        unzip \
        tar \
        gzip \
        # openssh client — needed for git over SSH (dotfiles clone)
        openssh-client \
        # GNU Stow — dotfile manager; not in conda-forge, apt version (2.2.2) is fine
        stow \
    && locale-gen en_US.UTF-8 \
    && rm -rf /var/lib/apt/lists/*

# -----------------------------------------------------------------------------
# 3. Install micromamba (static binary, no dependencies)
# -----------------------------------------------------------------------------
RUN curl -fsSL --compressed "${MICROMAMBA_URL}" -o "${MAMBA_EXE}" \
    && chmod +x "${MAMBA_EXE}" \
    && micromamba --version

# -----------------------------------------------------------------------------
# 4. Configure micromamba
# strict priority ensures only the configured channel is used — critical for
# air-gapped environments where only the internal mirror must be hit.
# -----------------------------------------------------------------------------
RUN micromamba config set channel_priority strict \
    && micromamba config prepend channels "${CONDA_CHANNEL}" \
    && micromamba config set always_yes true

# -----------------------------------------------------------------------------
# 5. Install packages via micromamba
# Driven by environment.yml — the single source of truth for mamba packages.
# -----------------------------------------------------------------------------
COPY environment.yml /tmp/environment.yml
RUN micromamba install --name base --file /tmp/environment.yml \
    && micromamba clean --all --yes

# -----------------------------------------------------------------------------
# 6. Create non-root dev user
# UID/GID are parameterised to match the host user, avoiding bind-mount
# permission issues with devpod volume mounts.
# -----------------------------------------------------------------------------
RUN \
    # If the GID already exists in the image (common on macOS where GID 20 is \
    # 'staff' but Ubuntu already has it as 'dialout'), reuse it rather than \
    # failing.  Otherwise create a fresh group. \
    if ! getent group "${DEV_GID}" > /dev/null 2>&1; then \
        groupadd --gid "${DEV_GID}" "${DEV_USER}"; \
    fi \
    && useradd \
        --uid "${DEV_UID}" \
        --gid "${DEV_GID}" \
        --shell /usr/bin/zsh \
        --create-home \
        "${DEV_USER}" \
    && echo "${DEV_USER} ALL=(ALL) NOPASSWD:ALL" >> /etc/sudoers.d/devpod \
    && chmod 0440 /etc/sudoers.d/devpod

# Give the dev user ownership of the micromamba prefix so they can install
# additional packages at runtime without sudo.
RUN chown -R "${DEV_UID}:${DEV_GID}" "${MAMBA_ROOT_PREFIX}"

# -----------------------------------------------------------------------------
# 7. Set zsh as default login shell for root too (useful in CI exec)
# -----------------------------------------------------------------------------
RUN chsh -s /usr/bin/zsh root

# -----------------------------------------------------------------------------
# 8. Entrypoint script
# Handles first-run initialisation: dotfiles clone + stow.
# -----------------------------------------------------------------------------
COPY entrypoint.sh /usr/local/bin/entrypoint.sh
RUN chmod +x /usr/local/bin/entrypoint.sh

# -----------------------------------------------------------------------------
# 9. Switch to dev user for the remaining build steps and as runtime default
# -----------------------------------------------------------------------------
USER ${DEV_USER}
WORKDIR /home/${DEV_USER}

# Smoke-test: verify key tools are on PATH and functional
RUN zsh -c 'nvim --version | head -1' \
    && zsh -c 'rg --version | head -1' \
    && zsh -c 'fd --version' \
    && zsh -c 'lazygit --version' \
    && zsh -c 'micromamba --version'

# -----------------------------------------------------------------------------
# Runtime environment variables
# Set at `docker run` / devpod time — never baked in.
# -----------------------------------------------------------------------------

# SSH or HTTPS URL of your internal GitLab dotfiles repository.
# e.g. git@gitlab.example.internal:yourname/dotfiles.git
ENV DOTFILES_REPO=""

# Space-separated list of stow package names (subdirectory names in the
# dotfiles repo) to apply on first start.
# e.g. "zsh nvim git"
ENV STOW_PACKAGES="zsh nvim git"

ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
CMD ["/usr/bin/zsh", "-l"]
