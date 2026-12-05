# Architecture and pipeline flow

This document describes how the self-hosted GitLab CI/CD setup for `secure-cpp-pipeline` is put together, and what happens during one pipeline run. All diagrams are Mermaid, which GitLab renders directly in Markdown.

## 1. Components

```mermaid
flowchart TB
    GL["GitLab.com<br/>repo, YAML, variables"]

    subgraph MAC["Your MacBook (Docker)"]
        CFG[("config.toml<br/>read from Mac disk")]
        RUN["Runner container<br/>on cicd-net"]
        SOCK["docker.sock<br/>starts job containers"]
        JOB["Job container<br/>secure-cpp-build:1.0"]
        NEX["Nexus<br/>on cicd-net"]
    end

    RUN -- "polls for jobs" --> GL
    CFG -- "volume mount" --> RUN
    RUN --> SOCK
    SOCK --> JOB
    JOB -- "fmt, gtest" --> NEX
```

### What each component is

| Component | Where it lives | Purpose |
|---|---|---|
| GitLab.com | Cloud | Stores the repo, `.gitlab-ci.yml` and CI variables. Decides *what* jobs to run. It never sees `config.toml`. |
| Runner container | Your Mac (Docker) | Polls GitLab for jobs and runs them. Decides *how* to run them. |
| `config.toml` | Your Mac disk, `runner/config/` | Runner settings and token. Excluded from Git because it contains a secret. |
| `docker.sock` | Your Mac | Docker's control channel. Lets the runner container start job containers. |
| Job container | Created per job, deleted after | Fresh `secure-cpp-build:1.0` environment where the build and tests run. |
| Nexus | Your Mac (Docker) | Internal Conan repository. Proxies public packages and hosts our own. |
| `cicd-net` | Docker network on your Mac | Shared network that lets job containers reach Nexus by the name `nexus`. |

## 2. Pipeline run, step by step

```mermaid
flowchart TD
    S1["1. You push to main<br/>from your Mac or GitLab UI"]
    S2["2. GitLab.com creates two jobs<br/>Debug and Release, in parallel"]
    S3["3. Runner picks up the jobs<br/>matches tags docker, cpp, local"]
    S4["4. Runner starts job containers"]
    CFG[("config.toml<br/>network, pull policy")]
    SOCK["docker.sock<br/>controls Docker"]
    S5["5. Job container builds<br/>Nexus, Conan, CMake, ctest"]
    NEX["Nexus<br/>serves fmt and gtest"]
    S6["6. Results return to GitLab<br/>logs, artifacts, pass or fail"]

    S1 --> S2 --> S3 --> S4 --> S5 --> S6
    CFG --> S4
    SOCK --> S4
    S5 <--> NEX
```

### Walkthrough

1. **Push.** A commit lands on `main`, from a local `git push` or from the GitLab web editor.
2. **Jobs created.** GitLab reads `.gitlab-ci.yml` and creates the Debug and Release jobs from the `parallel: matrix` definition.
3. **Pickup.** The runner asks GitLab for work. A job is only handed to a runner that has every tag the job lists. The runner authenticates with the token stored in `config.toml`.
4. **Container start.** The runner reads `[runners.docker]` in `config.toml` and calls Docker through `docker.sock` to start a job container with those settings.
5. **Build.** Inside the container, `docker/setup-remotes.sh` points Conan at Nexus, then `docker/build.sh` runs Conan, CMake and ctest. Dependencies come only from Nexus.
6. **Report.** The runner sends logs, artifacts and the pass or fail result back to GitLab, then deletes the job container.

## 3. How `config.toml` reaches the runner

`config.toml` is not part of the repository. The runner container sees it through a Docker volume mount defined in `runner/docker-compose.yml`:

```yaml
volumes:
  - ./config:/etc/gitlab-runner
  - /var/run/docker.sock:/var/run/docker.sock
```

- `./config:/etc/gitlab-runner` links the Mac folder `runner/config/` to the path where the runner looks for its configuration. Both paths are the **same files**, not copies, so an edit on the Mac takes effect immediately.
- `/var/run/docker.sock` gives the runner the power to start containers on the host Docker daemon.

The two lines split the roles: `config.toml` says what settings to use, and `docker.sock` provides the ability to start containers.

### Settings that matter

| Setting | Section | Effect |
|---|---|---|
| `concurrent = 4` | top level | Up to four jobs run at once, which allows the Debug and Release jobs to run in parallel. |
| `network_mode = "cicd-net"` | `[runners.docker]` | Job containers join the shared network, so `nexus` resolves. Without it jobs fail with `Name or service not known`. |
| `pull_policy = ["if-not-present"]` | `[runners.docker]` | Uses the locally built `secure-cpp-build` image instead of pulling from a registry. |
| `privileged = false` | `[runners.docker]` | Denies job containers special host privileges. Keep it `false` unless a job truly needs it. |

### Reproducing the setup

The real `config.toml` is never committed. To recreate the runner on another machine:

1. Start the runner container with `docker compose up -d` in `runner/`.
2. Create a new runner in the GitLab UI and copy its token.
3. Register it with the flags `--executor docker`, `--docker-network-mode cicd-net` and `--docker-pull-policy if-not-present`.
4. Set `concurrent = 4` in the generated `config.toml`.

## 4. Known risks and mitigations

| Risk | Why it matters | Mitigation |
|---|---|---|
| Mounting `docker.sock` | Anything that controls the socket effectively has root access to the Docker host. | Use this runner only for this private project, restrict it to protected branches later, and consider rootless Docker or a dedicated host for shared setups. |
| Runner token in `config.toml` | A leaked token lets someone register as your runner. | Keep `runner/config/` in `.gitignore`. If the token leaks, delete the runner in GitLab and register a new one. |
| Nexus credentials in CI | Jobs need to read from Nexus. | Use the limited `ci-bot` user, stored as masked GitLab variables, with read and browse privileges only. |
