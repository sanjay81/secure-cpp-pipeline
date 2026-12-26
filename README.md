# Secure C++ Build and Release Pipeline

A small C++20 application built, tested, scanned, packaged, described by an SBOM and signed by a GitLab CI/CD pipeline. The pipeline runs on a **self-hosted runner** (Docker executor) on an Apple Silicon MacBook, and every dependency comes from an **internal Nexus repository**.

The application itself (a tiny calculator) is deliberately simple. The purpose of the project is the pipeline around it.

## Project status

Version 1 is complete. Two planned items are intentionally left out and are listed in the roadmap.

| Requirement | Status | Notes |
|---|---|---|
| C++ application with CMake and Conan | Done | C++20, Conan 2, `fmt` and `gtest` |
| Docker-based reproducible build environment | Done | Ubuntu 24.04, GCC 13, pinned Conan, non-root user, Cosign binary available |
| Self-hosted GitLab runner | Done | Runner in a container, Docker executor |
| Internal Nexus dependency repository | Done | Conan 2 proxy, hosted and group repositories |
| Debug and Release variants | Done | Parallel `matrix` jobs |
| Automated testing | Done | GoogleTest through CTest, in both variants |
| Security scanning | Partly done | Secrets, static analysis and dependencies are scanned. **Not implemented:** build image scan and sanitizers. |
| SBOM generation | Done | CycloneDX, generated on release tags |
| Artifact signing | Done | Cosign, key-based, signs a checksum file covering the tarball and the SBOM |
| Pipeline caching and parallel execution | Done | Conan and Trivy caches, matrix jobs, `concurrent = 4` |
| Build failure simulation and troubleshooting | Done | Troubleshooting log and scanner failure tests below |
| Technical documentation in Markdown | Done | This file and `docs/architecture.md` |

## Architecture

```
GitLab.com  <--polls--  Runner container  --docker.sock-->  Job container (build image)
 (repo, YAML)            (on your Mac)                          |
                              |                                 v
                        config.toml                      Nexus (cicd-net)
                     (Mac disk, not in Git)
```

GitLab.com stores the repository and decides *what* to run. The runner on the Mac decides *how* to run it, using its local `config.toml`, and starts a fresh job container for every job. Job containers reach Nexus by name over the shared Docker network `cicd-net`.

Full diagrams and a step-by-step walkthrough: [docs/architecture.md](docs/architecture.md).

## Repository layout

| Path | Purpose |
|---|---|
| `CMakeLists.txt`, `conanfile.py` | Build definition, hardening flags, packaging (CPack) |
| `conan.lock` | Locked dependency versions and revisions |
| `conan/profiles/linux-armv8-gcc13` | Pinned Conan profile used everywhere |
| `src/`, `include/`, `tests/` | Application and unit tests |
| `docker/Dockerfile` | Reproducible build image |
| `docker/build.sh` | Same build script for local and CI use |
| `docker/setup-remotes.sh` | Points Conan at Nexus only, removes the public remote |
| `runner/docker-compose.yml` | Self-hosted runner container |
| `release/cosign.pub` | Public key used to verify release signatures |
| `.gitlab-ci.yml` | The pipeline |
| `docs/` | Documentation |

## Prerequisites

- Apple Silicon Mac with Docker Desktop or OrbStack (give Docker at least 4 GB of RAM for Nexus)
- A private GitLab.com project with shared runners disabled
- Optional for local iteration: `git`, `cmake`, `ninja`, `conan`
- Cosign 3.1.3 or newer on your Mac, to verify releases

## Setup, in order

### 1. Docker network

```bash
docker network create cicd-net
```

### 2. Build image

```bash
docker build -t secure-cpp-build:<tag> -f docker/Dockerfile .
```

The tag in `.gitlab-ci.yml` (`BUILD_IMAGE`) must match a tag that exists on the machine running the runner. Job containers use the host's Docker daemon, so local images are visible to them.

### 3. Nexus

Run `sonatype/nexus3` (pinned version, Community Edition) on `cicd-net` with a named data volume. Then in the Nexus UI:

```bash
cd nexus                          # folder that contains the compose file
docker compose up -d
docker compose logs -f nexus      # wait for "Started Sonatype Nexus" (1 to 3 minutes), then Ctrl+C
```

Read the one-time admin password, open http://localhost:8081 and sign in as `admin`:

```bash
docker exec nexus cat /nexus-data/admin.password
```

The file is deleted once the setup wizard is finished, so choose a strong new password and store it in a password manager. Then in the Nexus UI, in this order:

1. Disable anonymous access.
2. Activate the **Conan Bearer Token Realm** (Security, Realms).
3. Create three repositories and check that the **format column says `conan`** for each:
   - `conan-center-proxy`: conan (proxy), Conan version 2, remote `https://center2.conan.io`
   - `conan-hosted`: conan (hosted)
   - `conan-group`: conan (group), members `conan-hosted` first, then `conan-center-proxy`
4. Create a read-only role (`browse` and `read` on the Conan repositories) and a user `ci-bot` with that role.

### 4. Runner

1. In GitLab: Settings, CI/CD, Runners, create a project runner (tags `docker, cpp, local`, untagged jobs off) and copy the `glrt-` token.
2. Start and register it:

```bash
cd runner
docker compose up -d
docker compose exec gitlab-runner gitlab-runner register \
  --non-interactive --url https://gitlab.com --token "<token>" \
  --executor docker --docker-image ubuntu:24.04 \
  --docker-network-mode cicd-net --docker-pull-policy if-not-present
```

3. Create the config folder **before** the first start: `mkdir -p ~/config`. After registration, edit `~/config/config.toml`: set `concurrent = 4` and check that `network_mode = "cicd-net"` is present under `[runners.docker]`.

`config.toml` contains the runner token, so it lives outside the repository, in your home folder. The runner container sees it through the volume mount `${HOME}/config:/etc/gitlab-runner`.

`config.toml` contains the runner token and is excluded from Git. It lives on the Mac and reaches the runner container through a volume mount.

### 5. CI/CD variables

In GitLab: Settings, CI/CD, Variables.

| Key | Type and visibility | Protected | Purpose |
|---|---|---|---|
| `CONAN_LOGIN_USERNAME` | Variable | no | Nexus user `ci-bot` |
| `CONAN_PASSWORD` | Variable, masked | no | Password of `ci-bot` |
| `NEXUS_URL` | Variable | no | `http://nexus:8081` |
| `COSIGN_KEY` | Variable, visible (a multi-line key cannot be masked) | **yes** | Encrypted Cosign private key |
| `COSIGN_PASSWORD` | Variable, masked and hidden | **yes** | Password of the private key |

Also add `v*` under Settings, Repository, **Protected tags**. Protected variables are only passed to pipelines on protected branches and tags. Without a protected `v*` tag, the signing job sees empty variables.

### 6. Signing key

```bash
mkdir ~/cosign-keys && cd ~/cosign-keys
cosign generate-key-pair          # use a letters-and-numbers password
```

- Commit `cosign.pub` as `release/cosign.pub`.
- Store `cosign.key` content in `COSIGN_KEY` and the password in `COSIGN_PASSWORD`.
- Keep `cosign.key` and the password in a password manager. Never commit the private key.

## Building locally

Inside the build container, with Nexus as the only Conan remote:

```bash
read -s "CI_PW?ci-bot password: "; echo      # zsh syntax

docker run --rm --network cicd-net \
  -v "$PWD":/workspace \
  -v conan-cache-nexus:/home/builder/.conan2 \
  -e CONAN_LOGIN_USERNAME=ci-bot -e CONAN_PASSWORD="$CI_PW" \
  secure-cpp-build:<tag> \
  bash -c "conan profile detect --force >/dev/null && ./docker/setup-remotes.sh && ./docker/build.sh Release"

unset CI_PW
```

Use `Debug` for the other variant. Expected end of output: `100% tests passed, 0 tests failed out of 3`.

## The pipeline

Stages: `security`, `build`, `release`, `sign`.

| Job | Stage | Runs on | What it does |
|---|---|---|---|
| `secret_scan` | security | every push | Gitleaks over the full git history, with redacted output |
| `static_analysis` | security | every push | cppcheck on `src` and `include`, fails on findings |
| `dependency_scan` | security | every push | Trivy on `conan.lock`, fails on HIGH or CRITICAL |
| `build_and_test` | build | every push | Debug and Release in parallel: Conan install through Nexus, CMake build, CTest |
| `release_package` | release | tags `vX.Y.Z` | Checks the tag equals the CMake version, builds a tarball with the binary and the docs, fails if no docs are inside |
| `release_sbom` | release | tags `vX.Y.Z` | CycloneDX SBOM from the lockfile, fails if it has no Conan components |
| `release_sign` | sign | tags `vX.Y.Z` | Writes one `SHA256SUMS` over the tarball and the SBOM, signs it with Cosign, and verifies the signature against `release/cosign.pub` |

Design choices:

- **Security gates run first.** A leaked secret, a static-analysis finding or a vulnerable dependency stops the pipeline before anything is compiled.
- **Pinned tools.** In the pipeline, Trivy and Cosign are pinned by digest, Gitleaks by version and the build image by tag, and no pipeline job uses `latest`. Two things are not pinned yet: the runner image (`gitlab/gitlab-runner:latest`) and the build image's base (`ubuntu:24.04`, a tag rather than a digest). Both are on the roadmap.
- **Lockfile.** `conan.lock` fixes dependency versions and revisions, so builds are reproducible and the scanner and the SBOM describe what is actually built.
- **Nexus only.** `setup-remotes.sh` removes the public Conan remote, so a Nexus outage fails the build instead of silently going to the internet.
- **Caching.** Conan packages (`.conan2/p/`) and the Trivy vulnerability database are cached.
- **One job per image.** Each job runs in the image that contains its tools. The package job uses the build image, the SBOM job uses the Trivy image, and the signing job uses the Cosign image.
- **Signing self-check.** The signing job verifies its own signature with the public key from the repository, so a mismatched key pair fails the pipeline instead of producing a signature nobody can verify.

## Creating a release

1. Set the same new version in `CMakeLists.txt` and `conanfile.py`, and merge to `main`.
2. Tag the merged commit and check the version before pushing:

```bash
git checkout main && git pull
git tag v0.1.4
git show v0.1.4:CMakeLists.txt | grep "project(secureapp"
git push origin v0.1.4
```

3. When the pipeline is green, download the artifacts of `release_sign`.

Never move or reuse a tag that has been released. If a release is wrong, publish the next version instead.

### Release contents

```
secureapp-<version>-Linux.tar.gz
    bin/secureapp
    share/doc/secureapp/*.md
secureapp-<version>-sbom.cdx.json
SHA256SUMS
SHA256SUMS.bundle
```

## Verifying a release

Download the four files into one folder. Take the public key from this repository (`release/cosign.pub`), not from the download.

```bash
cosign verify-blob --key release/cosign.pub \
  --bundle SHA256SUMS.bundle SHA256SUMS

shasum -a 256 -c SHA256SUMS        # on Linux: sha256sum -c SHA256SUMS
```

Expected: `Verified OK`, then one `OK` line per file. The first command proves the checksum list was signed by the project key. The second proves the files match the list. Both are needed.

Signatures are uploaded to a public transparency log by Cosign's default behaviour. What becomes public is the hash of `SHA256SUMS`, the signature and the public key, not the files.

### Key rotation

If the private key or its password may have leaked, generate a new pair, replace `COSIGN_KEY`, `COSIGN_PASSWORD` and `release/cosign.pub`, and record which release versions each key covers. Keep the old public key so earlier signatures stay verifiable.

## Troubleshooting log

Problems met while building this project, and their fixes.

| Symptom | Cause | Fix |
|---|---|---|
| `Permission denied: /home/builder/.conan2/settings.yml` | A new Docker volume is owned by root, but the job runs as the non-root user `builder` | Create and chown `/home/builder/.conan2` in the Dockerfile |
| `CONAN_PASSWORD: Set CONAN_PASSWORD` | The password variable was empty. In zsh, `read -s -p` is bash syntax. | Use `read -s "VAR?prompt: "` in zsh |
| `Wrong user or password` while credentials were right | Conan asked for a group repository that did not exist, and Nexus answered misleadingly | List repositories through the Nexus API and check names and formats |
| `404 Repository not found` on the group URL | `conan-hosted` and `conan-group` were never created | Create them |
| `403 Forbidden` for `ci-bot` | The role was created before the repositories existed, so it lacked their privileges | Add `browse` and `read` for the Conan repositories to the role |
| Repository showed format `composer` | `composer (proxy)` was selected instead of `conan (proxy)` | Format cannot be changed. Delete and recreate it, using the type filter. |
| `Name or service not known` for `nexus` in CI | Job containers were not on `cicd-net` | Set `network_mode = "cicd-net"` in the runner's `config.toml` |
| `CONAN_LOGIN_USERNAME: Set ...` on a feature branch | The variables were Protected and feature branches are not | Untick Protected for the Conan variables |
| `tag v0.1.1 does not match CMake version v0.1.0` | Tag created before the version bump | Bump the version, delete the unreleased tag, tag the new commit |
| Trivy re-downloaded its database on every run | Missing `$` in `TRIVY_CACHE_DIR`, so the cache path was wrong | `"$CI_PROJECT_DIR/.trivycache"` |
| `conan: command not found` in the package job | The job was given the Trivy image, which has no build tools | One job per image |
| `Unable to create masked variable ... whitespace` | A multi-line private key cannot be masked | Use visibility Visible for the key, and protect it |
| `COSIGN_KEY: parameter not set` | The variable is Protected and the tag was not | Add `v*` as a protected tag and tag again |
| `Enter password for private key ... inappropriate ioctl for device` | `COSIGN_PASSWORD` was not set, so Cosign tried to prompt in a non-interactive job | Set the variable, and add an explicit check that fails with a clear message |

### Scanner failure tests

Each gate should be proven to fail on purpose, on a throwaway branch that is never merged:

| Gate | Test | Expected |
|---|---|---|
| Gitleaks | Commit a file with a fake token (`ghp_` plus random characters) | `secret_scan` fails, build skipped |
| cppcheck | Add a file with an out-of-bounds write and a leak | `static_analysis` fails |
| Trivy dependencies | Use a lockfile that lists an old, vulnerable package | `dependency_scan` fails |
| Release gate | Push a tag that differs from the CMake version | `release_package` fails |
| Signature | Change one byte of the tarball, then change one character of `SHA256SUMS` | The checksum check fails, then the signature check fails |

Record the outcome of each test here before relying on the gate.

## Security notes and known risks

| Risk | Detail | Mitigation |
|---|---|---|
| Docker socket | The runner mounts `/var/run/docker.sock`, which is effectively root on the host | Use the runner only for this private project, protect branches, consider rootless Docker later |
| Runner token | `config.toml` holds the token | Excluded from Git. Rotate by deleting and re-registering the runner. |
| Nexus credentials in CI | Jobs need to read dependencies | Dedicated read-only `ci-bot`, masked variable |
| Plain HTTP to Nexus | Traffic stays on the local Docker network | Acceptable for a lab. Use TLS in a real deployment. |
| Signing key in a CI variable | A maintainer can read `COSIGN_KEY` in the settings. The key is encrypted, and the password is hidden. | Protected variable on a protected tag. Anything in `.gitlab-ci.yml` at a release tag can read the key, so review pipeline changes before tagging. Production would use keyless signing or a KMS-held key. |
| Public transparency log | Signatures are recorded publicly and cannot be removed | Accepted for this project. Only hashes and the public key are published. |
| Local build image | The build image exists only on the runner host, not in a registry | Push to the GitLab registry and pull from there (roadmap) |
| Build image not scanned | Packages inside the build image are not checked for vulnerabilities | Image scan (roadmap) |
| Scanner supply chain | Trivy releases were compromised in March 2026 | Pin by digest, avoid `latest`, read advisories before upgrading |
| Conan vulnerability coverage | Trivy's Conan data is thinner than for other ecosystems, so a clean scan is not proof of safety | Treat scanning as one layer of defence |
| SBOM scope | The SBOM lists locked Conan runtime dependencies. It excludes test-only packages and dynamically linked OS libraries. | Add an image SBOM later |

## Roadmap

1. **Image scanning**: pin `ubuntu:24.04` by digest, push the build image to the GitLab registry, scan it with Trivy in CI, and make the build jobs pull from the registry so that what is scanned is what is used.
2. **Sanitizers**: an ASan and UBSan test job on Debug.
3. **Keyless or KMS signing** instead of a key stored in a CI variable.
4. **Documentation site** with MkDocs and GitLab Pages.