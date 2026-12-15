#!/usr/bin/env bash
# Packs the binaries exported by `--target artifacts` into the release archive
# the Ansible role downloads: amneziawg-linux-<arch>.tar.gz with amneziawg-go,
# awg and awg-quick at the top level. Owner, order and timestamps are fixed
# (mtime from SOURCE_DATE_EPOCH, else the HEAD commit) so the same binaries
# always give the same archive.
set -euo pipefail

src=${1:?usage: package.sh SRC_DIR ARCH DIST_DIR}
arch=${2:?usage: package.sh SRC_DIR ARCH DIST_DIR}
dist=${3:?usage: package.sh SRC_DIR ARCH DIST_DIR}
epoch=${SOURCE_DATE_EPOCH:-$(git log -1 --format=%ct 2>/dev/null || echo 0)}

mkdir -p "${dist}"
tar -C "${src}" --sort=name --owner=0 --group=0 --numeric-owner --mtime="@${epoch}" \
    -cf - amneziawg-go awg awg-quick | gzip -n > "${dist}/amneziawg-linux-${arch}.tar.gz"
echo "${dist}/amneziawg-linux-${arch}.tar.gz"
