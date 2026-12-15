# Building AmneziaWG

This repository has one [Dockerfile](../Dockerfile) that produces both the
release binaries and a runtime image, and workflows that test and publish
them.

| | |
|---|---|
| Repository | `amneziawg_release_repo`; set it to `anthonys-automations/amneziawg` |
| Release tag | `amneziawg_version`, e.g. `v3.1.20261116` |
| Checksums | `amneziawg_checksums`, the sha256 of each archive from the release's `SHA256SUMS` |
| Assets | `amneziawg-linux-amd64.tar.gz`, `amneziawg-linux-arm64.tar.gz`, `SHA256SUMS` |
| Archive contents | `amneziawg-go`, `awg`, `awg-quick` at the top level, statically linked |

The role fetches
`https://github.com/<repo>/releases/download/<tag>/amneziawg-linux-<arch>.tar.gz`,
checks it against the sha256 pinned in `amneziawg_checksums`, unpacks it to
`/opt/amneziawg/<tag>/` and symlinks `amneziawg-go` and `awg` into
`/usr/local/bin`. `awg-quick` is shipped for the image and for manual use;
the role runs tunnels through its own `amneziawg@.service` instead.

Tags are named after the amneziawg-go version they build. A rebuild of the
same version (an amneziawg-tools or base image bump, or a forced rebuild)
gets the next suffix: `v3.1.20261116-2`, `-3`, ... The role treats the tag as
an opaque string.

The same build is also published as a multi-arch image,
`anthonysautomations/amneziawg:<tag>` on Docker Hub, with `latest` following the
newest release.

## Dockerfile

- `go-build` cross-compiles amneziawg-go on the build host with
  `CGO_ENABLED=0`, so it is fully static. Upstream's `version.go` is stale
  (its Makefile regenerates it), so the build writes it from the tag.
- `tools-build` compiles `awg` against musl with `LDFLAGS=-static` and takes
  `awg-quick` (`wg-quick/linux.bash`) as is.
- `verify` fails the build if either binary has a program interpreter
  (dynamic linking), if `amneziawg-go --version` does not report the pinned
  version, or if `awg` does not start.
- `artifacts` is the release payload: `--target artifacts --output
  type=local,dest=out`.
- The final stage is the runtime image: Alpine with `bash`, `iproute2`,
  `iptables` and the binaries in `/usr/bin`.

Upstream sources are pinned as tag + commit:

```dockerfile
# renovate: datasource=github-tags depName=amnezia-vpn/amneziawg-go
ARG AWG_GO_VERSION=v3.1.20261116
ARG AWG_GO_COMMIT=08fe3d33bbb116be09a6183d02609311b8b0c9e8
```

The build refuses a tag that resolves to another commit, and Renovate moves
both lines together. Base images (`golang`, `alpine`) are pinned by tag and
digest.

## Workflows

| Workflow | Trigger | Does |
|---|---|---|
| `build.yml` | called by the two below | Per architecture, on native `ubuntu-latest` / `ubuntu-26.04-arm` runners: builds the binaries, packs and checks the archive and runs it on the runner's Ubuntu (`scripts/package.sh`, `scripts/test-release.sh`), builds the image and brings up an obfuscated tunnel between two containers with it (`scripts/test-image.sh`). With `publish`, pushes the image by digest only. |
| `validate.yml` | pull requests; dispatched by Renovate | Shellcheck, release tag tests, `build.yml` without publishing. |
| `release.yml` | push to `main` touching the Dockerfile; daily 04:30 UTC; manual (`force` input) | Allocates the tag (`scripts/release-tag.sh`), runs `build.yml` with publishing, then tags the image manifest (`<tag>`, `latest`) after checking it covers both architectures, and finally creates the GitHub release with the archives and `SHA256SUMS`. |
| `renovate.yml` | Tue/Fri 03:00 UTC; manual | Validates `renovate.json`, tests the custom manager (`scripts/test-renovate.mjs`), runs Renovate, and dispatches `validate.yml` on its branches. |

A release run does nothing unless the Dockerfile changed since the last
release of that amneziawg-go version, so the daily schedule is cheap. It exists
because Renovate merges with `GITHUB_TOKEN`, and those pushes start no
workflows. Nothing is tagged until both architectures have built and passed
their tests, and the GitHub release (which creates the git tag Ansible pins)
comes last, so a failed run leaves no tag and a rerun reuses the version.

Publishing to Docker Hub uses the `DOCKERHUB_USERNAME` and `DOCKERHUB_TOKEN`
repository secrets (a Docker Hub access token with read/write scope). The
first push creates `anthonysautomations/amneziawg` with the account's default
visibility; make it public if it comes up private.

GitHub Actions versions are not bumped automatically: `GITHUB_TOKEN` cannot
push under `.github/workflows`. They appear on Renovate's dependency dashboard
issue; apply them by hand.

## Building by hand

The Go stage cross-compiles; the C stage runs under QEMU for a foreign
architecture, so the builder needs emulation for it (`docker buildx ls` lists
`linux/arm64`; if it doesn't, or builds fail with `exec format error`,
`docker run --privileged --rm tonistiigi/binfmt --install arm64`).

```sh
# binaries for both architectures -> out/linux_amd64, out/linux_arm64
docker buildx build --platform linux/amd64,linux/arm64 \
    --target artifacts --output type=local,dest=out .

# release assets
for arch in amd64 arm64; do
    bash scripts/package.sh "out/linux_${arch}" "${arch}" dist
    bash scripts/test-release.sh "dist/amneziawg-linux-${arch}.tar.gz" "${arch}"
done
(cd dist && sha256sum amneziawg-linux-*.tar.gz > SHA256SUMS)

# runtime image and the tunnel test (needs /dev/net/tun)
docker buildx build --load -t amneziawg:test .
bash scripts/test-image.sh amneziawg:test
```

Behind a TLS-intercepting proxy the build stages don't trust its CA, and
large module downloads from proxy.golang.org may be cut short. Build in
GitHub Actions in that case.

## Upgrading

1. Usually nothing to do: Renovate opens one grouped PR for new upstream
   tags and base images, merges it once `validate.yml` is green, and the next
   daily `release.yml` run publishes it. To release sooner, run
   `release.yml` by hand. To upgrade by hand, update the `*_VERSION` and
   `*_COMMIT` pair in the Dockerfile and merge to `main`.
2. Set `amneziawg_version` to the new tag and `amneziawg_checksums` to the
   values in that release's `SHA256SUMS` (role defaults in
   `roles/amneziawg/defaults/main.yml`, or per environment in `group_vars`).
3. Run the vrouter playbooks one at a time: each restarts that vrouter's
   tunnel on the new binary and BGP fails over to the other one meanwhile.
   Then run `outpost.yml`, which restarts all of the outpost's tunnels;
   expect about a minute without IPv6 until the vrouters re-handshake and
   BGP comes back.
