#!/usr/bin/env bash
# Checks a release archive the way the Ansible role consumes it: exactly the
# three expected files at the top level, both binaries statically linked for
# the right architecture, and (when the host matches) that they run here, on
# the CI runner's Ubuntu rather than the Alpine they were built on.
set -euo pipefail

tarball=${1:?usage: test-release.sh TARBALL ARCH}
arch=${2:?usage: test-release.sh TARBALL ARCH}
temp=$(mktemp -d)
trap 'rm -rf "${temp}"' EXIT

fail() {
    echo "FAIL: $*" >&2
    exit 1
}
pass() {
    echo "ok: $*"
}

listing=$(tar -tzf "${tarball}" | sort | paste -sd' ')
[[ ${listing} == 'amneziawg-go awg awg-quick' ]] || fail "unexpected archive contents: ${listing}"
pass "archive holds amneziawg-go, awg, awg-quick"

tar -xzf "${tarball}" -C "${temp}"
case ${arch} in
    amd64) machine='X86-64' ;;
    arm64) machine='AArch64' ;;
    *) fail "unknown arch ${arch}" ;;
esac
for bin in amneziawg-go awg awg-quick; do
    [[ -x ${temp}/${bin} ]] || fail "${bin} is not executable"
done
for bin in amneziawg-go awg; do
    readelf -h "${temp}/${bin}" | grep -q "Machine:.*${machine}" || fail "${bin} is not ${arch}"
    if readelf -lW "${temp}/${bin}" | grep -q 'Requesting program interpreter'; then
        fail "${bin} is dynamically linked"
    fi
done
pass "binaries are static ${arch}"

host=$(uname -m)
if [[ ${host} == x86_64 && ${arch} == amd64 ]] || [[ ${host} == aarch64 && ${arch} == arm64 ]]; then
    "${temp}/amneziawg-go" --version | head -1
    "${temp}/awg" --version
    bash -n "${temp}/awg-quick"
    # shellcheck source=/dev/null
    pass "binaries run on $(. /etc/os-release && echo "${PRETTY_NAME}")"
else
    echo "skip: host is ${host}, not running ${arch} binaries"
fi
