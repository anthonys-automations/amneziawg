# syntax=docker/dockerfile:1.29

# Upstream source pins. Renovate moves each *_VERSION tag together with the
# commit it points at (*_COMMIT); the build refuses a tag that resolves to
# another commit. AWG_GO_VERSION also names the release (see release.yml).
# renovate: datasource=github-tags depName=amnezia-vpn/amneziawg-go
ARG AWG_GO_VERSION=v3.1.20261116
ARG AWG_GO_COMMIT=08fe3d33bbb116be09a6183d02609311b8b0c9e8
# renovate: datasource=github-tags depName=amnezia-vpn/amneziawg-tools
ARG AWG_TOOLS_VERSION=v3.1.20260812
ARG AWG_TOOLS_COMMIT=ee0f0a9aa34ff0a0da4b3433b9512781cfe02843

# amneziawg-go: pure Go, cross-compiled on the build host, fully static.
FROM --platform=$BUILDPLATFORM golang:1.27.5-alpine@sha256:116c17d8c68fa18fe4d06e6701246279c4640780f2b45d91282fa33b3bc8e3b1 AS go-build
ARG AWG_GO_VERSION AWG_GO_COMMIT TARGETOS TARGETARCH
ENV CGO_ENABLED=0 \
    GOTOOLCHAIN=local \
    GOFLAGS=-mod=readonly
RUN apk add --no-cache git
RUN <<'EOF'
set -eu
git -c advice.detachedHead=false clone --quiet --depth 1 --branch "${AWG_GO_VERSION}" \
    https://github.com/amnezia-vpn/amneziawg-go /src
actual=$(git -C /src rev-parse HEAD)
if [ "${actual}" != "${AWG_GO_COMMIT}" ]; then
    echo "error: amneziawg-go ${AWG_GO_VERSION} is commit ${actual}, expected ${AWG_GO_COMMIT}" >&2
    exit 1
fi
EOF
WORKDIR /src
# version.go in the repository is stale; upstream's Makefile regenerates it.
# go build fetches only the modules it compiles and checks each against go.sum.
RUN --mount=type=cache,target=/go/pkg/mod \
    --mount=type=cache,target=/root/.cache/go-build \
    printf 'package main\n\nconst Version = "%s"\n' "${AWG_GO_VERSION#v}" > version.go \
    && GOOS="${TARGETOS}" GOARCH="${TARGETARCH}" \
       go build -trimpath -ldflags '-s -w' -o /out/amneziawg-go .

# awg / awg-quick: C, linked statically against musl so it runs on any distro.
FROM alpine:3.25.0@sha256:69447917796609cfd4bc55d0e4989e311549510ca3c5ee4eb768e25dce5f78bc AS tools-build
ARG AWG_TOOLS_VERSION AWG_TOOLS_COMMIT
RUN apk add --no-cache git build-base linux-headers
RUN <<'EOF'
set -eu
git -c advice.detachedHead=false clone --quiet --depth 1 --branch "${AWG_TOOLS_VERSION}" \
    https://github.com/amnezia-vpn/amneziawg-tools /src
actual=$(git -C /src rev-parse HEAD)
if [ "${actual}" != "${AWG_TOOLS_COMMIT}" ]; then
    echo "error: amneziawg-tools ${AWG_TOOLS_VERSION} is commit ${actual}, expected ${AWG_TOOLS_COMMIT}" >&2
    exit 1
fi
EOF
RUN make -C /src/src LDFLAGS=-static \
    && strip /src/src/wg \
    && install -D -m 0755 /src/src/wg /out/awg \
    && install -D -m 0755 /src/src/wg-quick/linux.bash /out/awg-quick

# Runs for every target platform, natively in CI, so nothing is released whose
# binaries are dynamically linked, mis-stamped or fail to start.
FROM alpine:3.25.0@sha256:69447917796609cfd4bc55d0e4989e311549510ca3c5ee4eb768e25dce5f78bc AS verify
ARG AWG_GO_VERSION
RUN apk add --no-cache bash binutils
COPY --from=go-build /out/amneziawg-go /out/
COPY --from=tools-build /out/awg /out/awg-quick /out/
RUN <<'EOF'
set -eu
for bin in /out/amneziawg-go /out/awg; do
    if readelf -lW "${bin}" | grep -q 'Requesting program interpreter'; then
        echo "error: ${bin} is dynamically linked" >&2
        exit 1
    fi
done
/out/amneziawg-go --version | grep -qxF "amneziawg-go ${AWG_GO_VERSION#v}"
/out/awg --version
bash -n /out/awg-quick
EOF

# Release payload:
#   docker buildx build --target artifacts --output type=local,dest=out .
FROM scratch AS artifacts
COPY --from=verify /out/ /

# Runtime image
FROM alpine:3.25.0@sha256:69447917796609cfd4bc55d0e4989e311549510ca3c5ee4eb768e25dce5f78bc
RUN apk add --no-cache bash iproute2 iptables
COPY --from=artifacts / /usr/bin/
CMD ["amneziawg-go", "--version"]
LABEL org.opencontainers.image.description="AmneziaWG: amneziawg-go userspace daemon with the awg and awg-quick tools"
