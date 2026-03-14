#!/usr/bin/env bash
# =============================================================================
# build-local.sh — local Docker build for macOS development
# =============================================================================
# Usage:
#   ./build-local.sh                     # build only
#   ./build-local.sh --run               # build + interactive shell
#   ./build-local.sh --run --no-build    # interactive shell from last build
#
# Dotfiles (optional, for testing the entrypoint):
#   DOTFILES_REPO=git@gitlab.example.internal:you/dotfiles.git ./build-local.sh --run
#
# To point at an internal mirror, set before running:
#   MICROMAMBA_URL=https://artifacts.example.internal/...
#   CONDA_CHANNEL=https://artifacts.example.internal/...
# =============================================================================
set -euo pipefail

IMAGE_NAME="devpod"
IMAGE_TAG="local"
FULL_IMAGE="${IMAGE_NAME}:${IMAGE_TAG}"

HOST_UID=$(id -u)
HOST_GID=$(id -g)

RUN_SHELL=false
NO_BUILD=false

for arg in "$@"; do
  case $arg in
  --run) RUN_SHELL=true ;;
  --no-build) NO_BUILD=true ;;
  esac
done

# -----------------------------------------------------------------------------
# Build
# Only pass MICROMAMBA_URL / CONDA_CHANNEL as build-args when they are
# explicitly set in the environment.  If omitted, Docker uses the ARG defaults
# defined in the Dockerfile — passing an empty string would override them.
# -----------------------------------------------------------------------------
if [[ "${NO_BUILD}" == false ]]; then
  echo "▶ Building ${FULL_IMAGE} ..."

  BUILD_ARGS=(
    --platform linux/amd64
    --progress=plain
    --tag "${FULL_IMAGE}"
    --build-arg "DEV_UID=${HOST_UID}"
    --build-arg "DEV_GID=${HOST_GID}"
    --build-arg "CONDA_CHANNEL=${CONDA_CHANNEL:-conda-forge}"
  )

  if [[ -n "${MICROMAMBA_URL:-}" ]]; then
    BUILD_ARGS+=(--build-arg "MICROMAMBA_URL=${MICROMAMBA_URL}")
  fi

  docker build "${BUILD_ARGS[@]}" .
  echo "✔ Build complete: ${FULL_IMAGE}"
fi

# -----------------------------------------------------------------------------
# Run
# SSH keys are mounted read-only from ~/.ssh so the entrypoint can clone via
# SSH.  Remove that --volume line if using HTTPS with a token instead.
# -----------------------------------------------------------------------------
if [[ "${RUN_SHELL}" == true ]]; then
  echo "▶ Starting interactive shell in ${FULL_IMAGE} ..."

  DOCKER_ARGS=(
    --rm
    --interactive
    --tty
    --name devpod-test
    --volume "${PWD}:/workspace"
    --workdir /workspace
    --volume "${HOME}/.ssh:/home/dev/.ssh:ro"
  )

  if [[ -n "${DOTFILES_REPO:-}" ]]; then
    DOCKER_ARGS+=(--env "DOTFILES_REPO=${DOTFILES_REPO}")
  fi

  if [[ -n "${STOW_PACKAGES:-}" ]]; then
    DOCKER_ARGS+=(--env "STOW_PACKAGES=${STOW_PACKAGES}")
  fi

  docker run "${DOCKER_ARGS[@]}" "${FULL_IMAGE}"
fi
