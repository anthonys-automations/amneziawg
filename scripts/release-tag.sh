#!/usr/bin/env bash
# Prints the tag the next release should get, or nothing when HEAD's build is
# already released. Releases are named after the amneziawg-go version they
# build (AWG_GO_VERSION in the Dockerfile); a rebuild of the same version, e.g.
# after an amneziawg-tools or base image bump, gets the next -N suffix
# (v3.1.20261116, v3.1.20261116-2, ...). Run from the repository root with
# tags fetched. --force allocates a rebuild even when nothing changed.
set -euo pipefail

force=false
[[ ${1:-} == --force ]] && force=true

base=$(sed -n 's/^ARG AWG_GO_VERSION=//p' Dockerfile)
if [[ ! ${base} =~ ^v[0-9][0-9A-Za-z.]*$ ]]; then
    echo "error: cannot read AWG_GO_VERSION from Dockerfile (got '${base}')" >&2
    exit 1
fi

latest=
n=0
while read -r tag; do
    [[ -n ${tag} ]] || continue
    if [[ ${tag} == "${base}" ]]; then
        seq=1
    else
        seq=${tag#"${base}-"}
        [[ ${seq} =~ ^[1-9][0-9]*$ ]] || continue
    fi
    if ((seq > n)); then
        n=${seq}
        latest=${tag}
    fi
done < <(git tag -l "${base}" "${base}-*")

if ((n == 0)); then
    echo "${base}"
elif ! ${force} && git diff --quiet "${latest}" HEAD -- Dockerfile; then
    echo "${latest} already contains this Dockerfile; nothing to release" >&2
else
    echo "${base}-$((n + 1))"
fi
