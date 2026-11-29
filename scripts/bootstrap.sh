#!/usr/bin/env bash
#
# Bootstrap Rust development environment.
#
# Responsibilities:
#   - Validate required system tools.
#   - Validate available disk space.
#   - Read the pinned Rust toolchain.
#   - Install the required Rust toolchain and components.
#   - Verify Rust and Cargo installations.
#   - Bootstrap workspace dependencies with a locked Cargo check.
#
# Usage:
#   bash scripts/bootstrap.sh
#
# Optional environment variables:
#   RUST_TOOLCHAIN=1.92.0
#   MIN_FREE_GB=5
#
# Safety:
#   - Does not remove files.
#   - Does not modify system packages.
#   - Does not delete Cargo caches or build artifacts.

set -Eeuo pipefail

# --------------------------------------------------
# Configuration
# --------------------------------------------------

ROOT="$(
  cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
  pwd
)"

TOOLCHAIN_FILE="$ROOT/rust-toolchain.toml"
CARGO_MANIFEST="$ROOT/Cargo.toml"
CARGO_LOCK="$ROOT/Cargo.lock"

MIN_FREE_GB="${MIN_FREE_GB:-5}"

# --------------------------------------------------
# Logging
# --------------------------------------------------

log() {
  printf '\033[1;34m[bootstrap]\033[0m %s\n' "$*"
}

success() {
  printf '\033[1;32m[success]\033[0m %s\n' "$*"
}

warn() {
  printf '\033[1;33m[warning]\033[0m %s\n' "$*" >&2
}

error() {
  printf '\033[1;31m[error]\033[0m %s\n' "$*" >&2
}

die() {
  error "$*"
  exit 1
}

# --------------------------------------------------
# Required commands
# --------------------------------------------------

check_commands() {
  log "Checking required commands..."

  local commands=(
    git
    rustup
    cargo
    rustc
    df
    awk
  )

  local missing=()

  for cmd in "${commands[@]}"; do
    if ! command -v "$cmd" >/dev/null 2>&1; then
      missing+=("$cmd")
    fi
  done

  if (( ${#missing[@]} > 0 )); then
    die "Missing required commands: ${missing[*]}. Install Git and Rust using rustup."
  fi

  git --version
  rustup --version

  success "Required commands are available."
}

# --------------------------------------------------
# Repository validation
# --------------------------------------------------

check_repository() {
  log "Validating project files..."

  [[ -f "$CARGO_MANIFEST" ]] || die "Cargo.toml not found."
  [[ -f "$CARGO_LOCK" ]] || die "Cargo.lock not found."
  [[ -f "$TOOLCHAIN_FILE" ]] || die "rust-toolchain.toml not found."

  cd "$ROOT"

  success "Project files validated."
}

# --------------------------------------------------
# Disk space validation
# --------------------------------------------------

check_disk_space() {
  log "Checking available disk space..."

  if [[ ! "$MIN_FREE_GB" =~ ^[0-9]+$ ]]; then
    die "MIN_FREE_GB must be a non-negative integer."
  fi

  if (( MIN_FREE_GB == 0 )); then
    warn "Disk-space validation disabled."
    return
  fi

  local available_kb
  local required_kb

  available_kb="$(
    df -Pk "$ROOT" | awk 'NR == 2 { print $4 }'
  )"

  [[ "$available_kb" =~ ^[0-9]+$ ]] ||
    die "Unable to determine available disk space."

  required_kb=$((MIN_FREE_GB * 1024 * 1024))

  local available_gb=$((available_kb / 1024 / 1024))

  log "Available space: ${available_gb} GiB"
  log "Minimum required: ${MIN_FREE_GB} GiB"

  if (( available_kb < required_kb )); then
    error "Insufficient disk space."
    error "Available: ${available_gb} GiB"
    error "Required: ${MIN_FREE_GB} GiB"

    echo
    echo "Run the disk audit:"
    echo "  bash scripts/disk-audit.sh"
    echo
    echo "Review cleanup options before removing anything."

    exit 2
  fi

  success "Disk-space validation passed."
}

# --------------------------------------------------
# Read Rust toolchain
# --------------------------------------------------

read_toolchain() {
  log "Reading Rust toolchain configuration..."

  local pinned_toolchain

  pinned_toolchain="$(
    awk '
      /^\[toolchain\][[:space:]]*$/ {
        in_toolchain = 1
        next
      }

      /^\[/ {
        in_toolchain = 0
      }

      in_toolchain && /^[[:space:]]*channel[[:space:]]*=/ {
        value = $0

        if (match(value, /"[^"]+"/)) {
          print substr(value, RSTART + 1, RLENGTH - 2)
          exit
        }
      }
    ' "$TOOLCHAIN_FILE"
  )"

  [[ -n "$pinned_toolchain" ]] ||
    die "Unable to read channel from rust-toolchain.toml."

  # Allow an explicit environment override for CI or local development.
  TOOLCHAIN="${RUST_TOOLCHAIN:-$pinned_toolchain}"

  log "Configured toolchain: $pinned_toolchain"
  log "Selected toolchain:   $TOOLCHAIN"

  success "Rust toolchain configuration loaded."
}

# --------------------------------------------------
# Install Rust toolchain
# --------------------------------------------------

install_toolchain() {
  log "Installing Rust toolchain: $TOOLCHAIN"

  rustup toolchain install "$TOOLCHAIN" \
    --profile minimal \
    --component rustfmt \
    --component clippy

  success "Rust toolchain installed."
}

# --------------------------------------------------
# Install required Rust components
# --------------------------------------------------

install_components() {
  log "Ensuring required Rust components are installed..."

  rustup component add \
    rustfmt \
    clippy \
    --toolchain "$TOOLCHAIN"

  success "Rust components are available."
}

# --------------------------------------------------
# Verify Rust installation
# --------------------------------------------------

verify_toolchain() {
  log "Verifying Rust installation..."

  rustc "+${TOOLCHAIN}" --version
  cargo "+${TOOLCHAIN}" --version

  rustup component list --toolchain "$TOOLCHAIN" --installed

  success "Rust installation verified."
}

# --------------------------------------------------
# Bootstrap dependencies
# --------------------------------------------------

bootstrap_dependencies() {
  log "Fetching locked Cargo dependencies..."

  cargo "+${TOOLCHAIN}" fetch --locked

  success "Cargo dependencies fetched."

  log "Running locked workspace check..."

  cargo "+${TOOLCHAIN}" check \
    --workspace \
    --all-targets \
    --locked

  success "Workspace dependency check completed."
}

# --------------------------------------------------
# Main
# --------------------------------------------------

main() {
  echo
  log "Starting Rust Starter bootstrap..."
  echo

  check_commands
  check_repository
  check_disk_space
  read_toolchain
  install_toolchain
  install_components
  verify_toolchain
  bootstrap_dependencies

  echo
  success "Bootstrap completed successfully."
  echo

  log "Rust toolchain: $TOOLCHAIN"
  log "Project:        $ROOT"

  echo
  log "Next steps:"
  echo "  make check"
  echo "  make test"
  echo "  make release"
  echo
}

main "$@"
