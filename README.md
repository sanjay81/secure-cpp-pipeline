# Secure C++ Pipeline

A proof of concept for building and checking a small C++20 application with GitLab CI/CD. The pipeline combines dependency management, unit tests, static analysis, secret detection, and dependency vulnerability scanning.

## What it demonstrates

- C++20 build with CMake and Conan 2
- Debug and Release jobs run in parallel
- GoogleTest unit tests and `fmt` dependency
- Cppcheck static analysis
- Gitleaks secret scanning
- Trivy dependency vulnerability scanning
- A self-hosted GitLab Runner using Docker, with Nexus as a Conan package proxy

The app is a small calculator. Its purpose is to make the pipeline easy to follow; the repository is a CI/CD security PoC, not a production application.

## Pipeline overview

The `.gitlab-ci.yml` defines two stages:

1. **Security:** Gitleaks scans for secrets, Cppcheck analyzes the C++ source, and Trivy scans dependencies for vulnerabilities.
2. **Build:** Debug and Release builds run in parallel. Each job installs dependencies with Conan, configures and builds with CMake, then runs tests with CTest.

Security reports and build metadata are saved as short lived GitLab job artifacts. See [the architecture notes](docs/architecture.md) for the self-hosted runner and Nexus flow.

## Requirements

- Git and Docker with Docker Compose
- CMake 3.23 or newer, Ninja, Python 3, and Conan 2.9.2 for local builds
- A C++20 compiler
- For the included build script, an ARMv8 Linux environment and GCC 13 profile
- For the full pipeline: a GitLab project, a registered Docker GitLab Runner, a `secure-cpp-build:1.0` image, and a reachable Conan repository at Nexus

The runner configuration and Nexus service are optional for local builds, but the current CI configuration expects the self-hosted runner tags `docker`, `cpp`, and `local`, plus the prebuilt job image. CI jobs also need the configured Nexus remote and credentials.

## Build and run locally

The supplied script uses the ARMv8/GCC 13 Conan profile and expects Conan remotes and credentials to be configured. For builds that use Nexus, set `CONAN_LOGIN_USERNAME` and `CONAN_PASSWORD` in your shell or CI variables; do not put credentials in the repository. `NEXUS_URL` defaults to `http://nexus:8081`.

```bash
./docker/build.sh Release
```

Use `Debug` instead of `Release` to build the debug configuration. The script runs `conan install`, CMake configure/build, and CTest. For a different host architecture or compiler, create an appropriate Conan profile and update `docker/build.sh` to use it.

The executable prints:

```text
2 + 3 = 5
10 / 2 = 5
```

## Repository layout

| Path | Purpose |
|---|---|
| `.gitlab-ci.yml` | Security and build pipeline jobs |
| `src/`, `include/`, `tests/` | Calculator source, public header, and unit tests |
| `conanfile.py`, `conan.lock` | Conan requirements and resolved dependency versions |
| `docker/` | Build image and helper scripts |
| `runner/` | GitLab Runner Docker Compose definition |
| `nexus/` | Nexus Docker Compose definition |
| `docs/architecture.md` | Self-hosted CI architecture and security notes |

## Security and public repository notes

- Store `CONAN_LOGIN_USERNAME` and `CONAN_PASSWORD` as masked, protected GitLab CI/CD variables. Keep runner registration data under `runner/config/`; that directory is ignored by Git.
- The Runner Compose file mounts the host Docker socket. Treat the runner host as sensitive and use a dedicated machine or project scoped runner.
- Update the sample runner, Nexus, and build image configuration for your environment. Do not commit credentials, runner tokens, private keys, internal hostnames, or private repository URLs.
- Review Git history before making a repository public. Removing a secret from the current files does not remove it from earlier commits; rotate any credential that has ever been committed.
- `build/`, `.vscode/`, local CMake presets, logs, runner configuration, and the Trivy cache are ignored. Check `git status --ignored` before sharing a local checkout.

This repository is provided as a learning PoC. Review the pipeline, runner permissions, dependency sources, and image tags before using it with production code or infrastructure.

## License

No license is currently included. Add a license file before accepting reuse or contributions under a specific license.
