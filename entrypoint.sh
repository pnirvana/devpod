#!/usr/bin/env zsh
# =============================================================================
# entrypoint.sh — devpod first-run initialisation
# =============================================================================
# Responsibilities:
#   1. On first container start: clone the dotfiles repo and run stow
#   2. On subsequent starts: skip initialisation (sentinel file present)
#   3. Exec the CMD passed to the container (default: zsh -l)
#
# Environment variables (set at `docker run` time):
#   DOTFILES_REPO     SSH or HTTPS URL of the dotfiles GitLab repo.
#                     If empty, dotfiles setup is skipped entirely.
#   STOW_PACKAGES     Space-separated stow package names to apply.
#                     Defaults to "zsh nvim git" (set in Dockerfile).
#
# SSH authentication:
#   For SSH URLs, mount your SSH key into the container:
#     docker run -v ~/.ssh:/home/dev/.ssh:ro ...
#   For HTTPS URLs with a token, use:
#     DOTFILES_REPO=https://oauth2:TOKEN@gitlab.example.internal/user/dotfiles.git
# =============================================================================

set -euo pipefail

DOTFILES_DIR="${HOME}/.dotfiles"
SENTINEL="${HOME}/.dotfiles-initialized"

# ANSI colours for readable output
_info()    { print -P "%F{cyan}[devpod]%f $*" }
_success() { print -P "%F{green}[devpod]%f $*" }
_warn()    { print -P "%F{yellow}[devpod]%f $*" }
_error()   { print -P "%F{red}[devpod]%f $*" >&2 }

# -----------------------------------------------------------------------------
# Dotfiles initialisation
# Guarded by a sentinel file so this only runs once per container lifetime.
# If you want to re-run (e.g. after adding a new stow package), delete the
# sentinel:  rm ~/.dotfiles-initialized
# -----------------------------------------------------------------------------
if [[ ! -f "${SENTINEL}" ]]; then

    if [[ -z "${DOTFILES_REPO:-}" ]]; then
        _warn "DOTFILES_REPO is not set — skipping dotfiles setup."
        _warn "Set DOTFILES_REPO at container start to enable automatic dotfiles."
    else
        _info "First run — initialising dotfiles from ${DOTFILES_REPO}"

        # -- Clone -----------------------------------------------------------
        if [[ -d "${DOTFILES_DIR}" ]]; then
            _info "Dotfiles directory already exists — pulling latest changes"
            git -C "${DOTFILES_DIR}" pull --ff-only
        else
            _info "Cloning dotfiles repository..."

            # Accept the host key automatically for known GitLab-shaped hosts.
            # In production you should instead pre-populate ~/.ssh/known_hosts
            # via a mounted file or a build step.
            export GIT_SSH_COMMAND="ssh -o StrictHostKeyChecking=accept-new"

            if ! git clone "${DOTFILES_REPO}" "${DOTFILES_DIR}"; then
                _error "Failed to clone dotfiles repo."
                _error "Check DOTFILES_REPO and ensure SSH key / token is available."
                # Don't abort the container — fall through to the shell so you
                # can diagnose the problem interactively.
            fi
        fi

        # -- Stow ------------------------------------------------------------
        if [[ -d "${DOTFILES_DIR}" ]]; then
            _info "Applying stow packages: ${STOW_PACKAGES}"

            # stow working directory must be the dotfiles root
            cd "${DOTFILES_DIR}"

            for pkg in ${=STOW_PACKAGES}; do   # ${=...} word-splits in zsh
                if [[ -d "${pkg}" ]]; then
                    _info "  stow ${pkg}"
                    # --restow handles already-linked files gracefully
                    stow --restow --target="${HOME}" "${pkg}"
                else
                    _warn "  Package '${pkg}' not found in ${DOTFILES_DIR} — skipping"
                fi
            done

            cd "${HOME}"
            _success "Dotfiles applied successfully"
        fi
    fi

    # Mark initialisation complete regardless of outcome, so a broken repo
    # doesn't cause the setup to re-run (and fail again) on every start.
    touch "${SENTINEL}"

else
    _info "Dotfiles already initialised (delete ${SENTINEL} to re-run)"
fi

# -----------------------------------------------------------------------------
# Hand off to the container's CMD
# Using `exec` replaces this shell with the target process so it receives
# signals correctly (PID 1 behaviour).
# -----------------------------------------------------------------------------
exec "$@"
