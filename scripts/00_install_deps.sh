#!/usr/bin/env bash
set -euo pipefail

export DEBIAN_FRONTEND=noninteractive

echo "[00] Installing LineageOS 4.9 kernel build dependencies..."

if [[ "$(id -u)" -eq 0 ]]; then
    APT_PREFIX=()
else
    APT_PREFIX=(sudo)
fi

"${APT_PREFIX[@]}" apt-get update -qq
"${APT_PREFIX[@]}" apt-get install -y --no-install-recommends \
    bc \
    bison \
    ca-certificates \
    cpio \
    curl \
    file \
    flex \
    gcc \
    gcc-aarch64-linux-gnu \
    gcc-arm-linux-gnueabi \
    git \
    gzip \
    kmod \
    libelf-dev \
    libncurses-dev \
    libssl-dev \
    lz4 \
    make \
    patch \
    perl \
    python3 \
    rsync \
    unzip \
    xz-utils \
    zip

required_commands=(
    git
    make
    bc
    bison
    flex
    perl
    python3
    cpio
    gzip
    lz4
    xz
    zip
    unzip
    curl
    patch
    sha256sum
    file
    aarch64-linux-gnu-gcc
    arm-linux-gnueabi-gcc
)

missing=()
for cmd in "${required_commands[@]}"; do
    if ! command -v "$cmd" >/dev/null 2>&1; then
        missing+=("$cmd")
    fi
done

if (( ${#missing[@]} > 0 )); then
    echo "ERROR: required build command(s) missing after apt install: ${missing[*]}" >&2
    exit 1
fi

echo "[00] Build dependencies are ready."
