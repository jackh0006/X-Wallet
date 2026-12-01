#!/usr/bin/env bash
# Disposable-host package smoke without root or Docker.
#
# Runs the repository's real scripts/package-smoke.sh inside a freshly
# extracted Ubuntu base rootfs executed with proot (a userspace chroot). The
# .deb is installed with apt exactly as a user would; nothing is installed on
# the host and no host path is writable from inside.
#
# The caller supplies the two artifacts explicitly so this script performs no
# downloads of its own:
#
#   PROOT=/abs/path/proot                 static proot binary
#   ROOTFS_TARBALL=/abs/ubuntu-base.tar.gz ubuntu-base release tarball
#
# Usage:
#   PROOT=... ROOTFS_TARBALL=... scripts/package-smoke-proot.sh \
#     --deb /abs/path/x-wallet-<version>-amd64.deb \
#     [--previous /abs/path/verified-previous.deb] [--seconds N]
#
# Set PREVIOUS_PKG when the previous package name differs from the default
# ("bnb-wallet"), for example PREVIOUS_PKG=x-wallet.
#
# The tarball and proot binary are test infrastructure, not wallet dependencies.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
: "${PROOT:?PROOT must point to a static proot binary}"
: "${ROOTFS_TARBALL:?ROOTFS_TARBALL must point to an ubuntu-base tarball}"
[ -x "$PROOT" ] || { echo "ERROR: PROOT is not executable: $PROOT" >&2; exit 2; }
[ -f "$ROOTFS_TARBALL" ] || { echo "ERROR: rootfs tarball not found: $ROOTFS_TARBALL" >&2; exit 2; }

DEB=""
PREVIOUS=""
SECONDS_WINDOW="20"

while [ "$#" -gt 0 ]; do
  case "$1" in
    --deb) DEB="${2:?--deb needs a value}"; shift 2 ;;
    --previous) PREVIOUS="${2:?--previous needs a value}"; shift 2 ;;
    --seconds) SECONDS_WINDOW="${2:?--seconds needs a value}"; shift 2 ;;
    -h|--help) sed -n '2,20p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "ERROR: unsupported argument: $1" >&2; exit 2 ;;
  esac
done
[ -n "$DEB" ] || { echo "ERROR: --deb is required" >&2; exit 2; }
[ -f "$DEB" ] || { echo "ERROR: package not found: $DEB" >&2; exit 2; }
DEB="$(cd "$(dirname "$DEB")" && pwd)/$(basename "$DEB")"
DEB_DIR="$(dirname "$DEB")"
DEB_NAME="$(basename "$DEB")"
PREV_NAME=""
if [ -n "$PREVIOUS" ]; then
  [ -f "$PREVIOUS" ] || { echo "ERROR: previous package not found: $PREVIOUS" >&2; exit 2; }
  PREVIOUS="$(cd "$(dirname "$PREVIOUS")" && pwd)/$(basename "$PREVIOUS")"
  PREV_NAME="$(basename "$PREVIOUS")"
fi

WORK="$(mktemp -d /tmp/xw-smoke-rootfs-XXXXXX)"
trap 'rm -rf "$WORK"' EXIT
echo "Disposable rootfs: $WORK/rootfs"

mkdir -p "$WORK/rootfs"
tar -xzf "$ROOTFS_TARBALL" -C "$WORK/rootfs" --exclude=./dev/*
cp /etc/resolv.conf "$WORK/rootfs/etc/resolv.conf"
mkdir -p "$WORK/rootfs/art"
cp "$DEB" "$WORK/rootfs/art/$DEB_NAME"
# Checksums sit beside the package so the script can be extended to verify
# them without another bind mount.
if [ -f "$DEB_DIR/SHA256SUMS" ]; then
  cp "$DEB_DIR/SHA256SUMS" "$WORK/rootfs/art/SHA256SUMS"
fi
if [ -n "$PREV_NAME" ]; then
  cp "$PREVIOUS" "$WORK/rootfs/art/$PREV_NAME"
fi

set +e
"$PROOT" -0 -r "$WORK/rootfs" \
  -b /proc -b /sys -b /dev \
  -b "$ROOT/scripts:/scripts" \
  -w /root \
  /usr/bin/env -i \
  HOME=/root \
  PATH=/usr/sbin:/usr/bin:/sbin:/bin \
  DEBIAN_FRONTEND=noninteractive \
  TERM=dumb \
  PREVIOUS_PKG="${PREVIOUS_PKG:-bnb-wallet}" \
  /bin/bash -lc "
    set -e
    apt-get update -qq
    apt-get install -y -qq xvfb xauth ca-certificates curl
    bash /scripts/package-smoke.sh --deb /art/$DEB_NAME --seconds $SECONDS_WINDOW \
      ${PREV_NAME:+--previous /art/$PREV_NAME}
  "
code=$?
set -e
exit "$code"
