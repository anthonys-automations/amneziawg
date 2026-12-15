# amnesiawg

Builds and publishes [AmneziaWG](https://amnezia.org) for Linux amd64 and arm64:

- **Release binaries**: statically linked `amneziawg-go`, `awg` and `awg-quick`
  as `amneziawg-linux-<arch>.tar.gz` plus `SHA256SUMS` on the
  [releases page](https://github.com/anthonys-automations/amnesiawg/releases).
  They run on any distribution (Debian, Ubuntu, Alpine, ...).
- **Container image**: [`anthonysautomations/amneziawg:<tag>`](https://hub.docker.com/r/anthonysautomations/amneziawg) (and
  `latest`), Alpine with the same binaries, `bash`, `iproute2` and `iptables`.

Upstream ([amneziawg-go](https://github.com/amnezia-vpn/amneziawg-go),
[amneziawg-tools](https://github.com/amnezia-vpn/amneziawg-tools)) publishes no
binaries for these. Releases are tagged after the amneziawg-go version they
build, e.g. `v3.1.20261116`; a rebuild of the same version gets a suffix
(`v3.1.20261116-2`).

## Using the image

```sh
docker run -d --name awg --cap-add NET_ADMIN --device /dev/net/tun \
    -v /path/to/awg0.conf:/etc/amnezia/amneziawg/awg0.conf:ro \
    anthonysautomations/amneziawg:latest \
    sh -c 'awg-quick up awg0 && exec sleep infinity'
```

## How it works

| Path | Purpose |
|---|---|
| [Dockerfile](Dockerfile) | Builds both binaries from pinned upstream tags, verifies them, exports the release payload (`--target artifacts`) and the runtime image |
| [.github/workflows/release.yml](.github/workflows/release.yml) | Publishes a release and image when the Dockerfile changed since the last release (push to `main`, daily, or manual) |
| [.github/workflows/validate.yml](.github/workflows/validate.yml) | Builds and tests pull requests and Renovate branches without publishing |
| [.github/workflows/build.yml](.github/workflows/build.yml) | Reusable build and test on native amd64 and arm64 runners |
| [.github/workflows/renovate.yml](.github/workflows/renovate.yml), [renovate.json](renovate.json) | Keeps upstream tags and base images current, automerging once validated |
| [scripts/](scripts) | Packaging, release tag allocation and the tests the workflows run |

Upgrades are hands-off: Renovate bumps the pins, the merge is validated, and
the next daily release run publishes it. See
[docs/amneziawg-build.md](docs/amneziawg-build.md) for the details, building
by hand, and how the Ansible role consumes the releases.
