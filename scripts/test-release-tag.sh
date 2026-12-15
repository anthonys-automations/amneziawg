#!/usr/bin/env bash
# Tests for release-tag.sh against a throwaway git repository.
set -euo pipefail

script=$(cd "$(dirname "$0")" && pwd)/release-tag.sh
repo=$(mktemp -d)
trap 'rm -rf "${repo}"' EXIT
cd "${repo}"
git init -q
git config user.email test@example.invalid
git config user.name test

failures=0
check() {
    local name=$1 expected=$2 actual
    shift 2
    actual=$(bash "${script}" "$@" 2>/dev/null)
    if [[ ${actual} == "${expected}" ]]; then
        echo "ok: ${name}"
    else
        echo "FAIL: ${name}: expected '${expected}', got '${actual}'" >&2
        failures=$((failures + 1))
    fi
}
commit() {
    printf 'ARG AWG_GO_VERSION=%s\nARG AWG_TOOLS_VERSION=%s\n' "$1" "$2" > Dockerfile
    git add Dockerfile
    git commit -qm "$1 $2"
}

commit v3.1.20261116 v3.1.20260812
check 'first release takes the bare version' v3.1.20261116

git tag v3.1.20261116
check 'released build allocates nothing' ''
check '--force allocates a rebuild' v3.1.20261116-2 --force

echo '# docs only' > README.md && git add README.md && git commit -qm docs
check 'changes outside the Dockerfile allocate nothing' ''

commit v3.1.20261116 v3.1.20270101
check 'tools bump rebuilds the same version' v3.1.20261116-2

git tag v3.1.20261116-2
git tag v3.1.20261116-10
git tag v3.1.20261116-rc1
git tag v3.1.2026111
git tag v3.1.20261116.1
commit v3.1.20261116 v3.1.20270202
check 'suffixes compare numerically and foreign tags are ignored' v3.1.20261116-11

commit v3.2.20270301 v3.1.20270202
check 'new amneziawg-go version starts unsuffixed' v3.2.20270301

printf 'FROM scratch\n' > Dockerfile && git commit -qam broken
if bash "${script}" >/dev/null 2>&1; then
    echo "FAIL: missing AWG_GO_VERSION must be an error" >&2
    failures=$((failures + 1))
else
    echo "ok: missing AWG_GO_VERSION is an error"
fi

((failures == 0))
