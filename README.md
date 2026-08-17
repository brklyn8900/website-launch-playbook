# Website Launch Playbook

This playbook teaches a small, repeatable way to launch websites on a DigitalOcean virtual private server (VPS) while Cloudflare remains the registrar and authoritative DNS provider. It is written for a person learning the workflow and as the technical source of truth for an LLM companion. Commands are templates: read the explanation and expected result before running them.

## What this workflow gives you

- **Provider independence from application platforms.** The application is a standard static artifact or OCI image rather than a proprietary platform configuration. DigitalOcean is the VPS provider in this guide, but the application artifact stays portable.
- **Reproducible Git-based deploys.** GitHub Actions builds from a known commit instead of rebuilding an unknown working tree on the server.
- **Low idle cost for static sites.** Plain files need no per-site application process.
- **Process isolation for runtime sites.** Each server application runs in its own rootless Podman service and exposes only a loopback port.
- **Central TLS and routing.** One host Caddy service owns public ports 80 and 443, certificates, host matching, static file serving, and reverse proxying.
- **A small credential blast radius.** Every credential has one job and the narrowest practical scope; deploy access is constrained to named actions and sites.
- **Build-once deployment.** The exact artifact tested by automation is the artifact activated on the VPS.
- **Exact-revision evidence.** A full Git commit SHA identifies a static release, and an immutable `sha256:` image digest identifies a runtime release.
- **Rollback.** The previous static SHA or image digest is recorded before activation so a bad release can be reversed without rebuilding it.

**Why this matters:** a launch is not merely “the page loaded once.” It is a traceable path from source revision to immutable artifact to active release, with a small and understandable recovery path.

## Architecture at a glance

```mermaid
flowchart TD
    DNS[Cloudflare Registrar and DNS] --> VPS[DigitalOcean VPS]
    VPS --> Caddy[Host Caddy :80 and :443]
    Caddy --> Static[Static current release]
    Caddy --> Runtime[Rootless Podman on localhost]
    Actions[GitHub Actions] --> Static
    Actions --> GHCR[GHCR immutable image]
    GHCR --> Runtime
```

In text: Cloudflare answers authoritative DNS and points the public hostname at the DigitalOcean VPS. Host Caddy is the **only** public HTTP/TLS listener. It either serves the active static release or proxies to a rootless Podman service bound to localhost. GitHub Actions sends a static artifact directly to the restricted deployment interface, or publishes one immutable image to GitHub Container Registry (GHCR) for that interface to activate by digest.

Caddy, not a site container, owns ports 80 and 443. Runtime containers never publish a public interface; they bind only to `127.0.0.1:<HOST_PORT>`. This keeps certificate management and public routing in one inspectable place.

## Choose the deployment lane

Choose from runtime behavior, not from a framework name. React alone does not require a server.

| Requirement | Lane |
| --- | --- |
| Plain HTML/CSS/JS | Static |
| Vite/React SPA | Static |
| Next.js `output: "export"` | Static |
| SSR, API routes, server actions, WebSockets, or workers | Runtime |

The **static lane** uploads build output and atomically changes a `current` symlink. It has two subtypes:

- A multi-page site or static export uses real-file and extensionless lookup. A missing route stays missing instead of silently becoming the home page.
- A client-routed single-page application (SPA) uses an `index.html` fallback. It therefore intentionally returns the app shell for client routes; the browser-side router decides whether the route exists.

The **runtime lane** is for behavior that must continue after the build finishes: server-side rendering, APIs, server actions, WebSockets, queues, scheduled workers, or other long-running processes. GitHub Actions builds the image once, publishes it to GHCR, records its immutable digest, and the VPS runs that digest with rootless Podman.

**Why this matters:** choosing the static lane whenever the output is only files removes an application process, image registry dependency, and restart surface. Choosing the runtime lane when the application truly needs a process prevents static-hosting surprises.

## Shared security model

This workflow uses several narrow boundaries instead of one powerful deployment credential:

1. Cloudflare is the registrar and authoritative DNS provider. Its Caddy token is limited to one zone and only the permissions needed for DNS-based certificate challenges.
2. DigitalOcean supplies the VPS and a stateful Cloud Firewall. Only SSH, HTTP, and HTTPS are allowed inbound as described below.
3. Administrators SSH as `<DEPLOY_USER>`, never as root. That user has passwordless sudo for deliberate operator work, while automated deploys use a restricted helper rather than a general shell.
4. Host Caddy is the only process listening publicly on ports 80 and 443. Runtime workloads listen on unused localhost ports.
5. Runtime workloads run as rootless Podman user services. Root inside a container is not host root, but images and mounts must still be treated as untrusted inputs.
6. Static releases are immutable directories named by full Git SHA. Runtime releases are immutable image digests, never mutable tags at activation time.
7. Secrets are not committed, copied into build artifacts, printed in command arguments, or embedded in the Caddyfile. Files containing secrets use the narrowest owner and mode that can work.

Security is shared across the workflow. A correct Caddyfile cannot compensate for a public container port, a broad Cloudflare token, routine root SSH, an arbitrary remote shell, or a second permissive firewall.

## Values used throughout this guide

Replace each angle-bracketed value deliberately. Keep the same value everywhere after selecting it.

| Placeholder | Meaning |
| --- | --- |
| `<DOMAIN>` | Registrable domain, such as `example.com` |
| `<CANONICAL_HOST>` | Public hostname Caddy serves |
| `<APP_SLUG>` | Lowercase filesystem and service identifier |
| `<DEPLOY_USER>` | Non-root sudo/deploy user created by cloud-init |
| `<VPS_IP>` | DigitalOcean public IPv4 address |
| `<GITHUB_REPOSITORY>` | `owner/repository` |
| `<BUILD_COMMAND>` | Reproducible production build command |
| `<BUILD_DIR>` | Static output directory, such as `dist` or `out` |
| `<HOST_PORT>` | Unused loopback port on the VPS |
| `<CONTAINER_PORT>` | Port listened to inside the runtime image |
| `<HEALTH_PATH>` | Unauthenticated liveness route, such as `/healthz` |
| `<IMAGE_DIGEST>` | Published `sha256:` digest from the build job |
| `<SSH_PUBLIC_KEY>` | Operator's complete public SSH key line used by cloud-init |
| `<GIT_SHA>` | Full 40-character Git commit SHA naming a static release |

`<SSH_PUBLIC_KEY>` is not a private key or token and must never be replaced with one. Other prose values, such as the operator's known source CIDR, are selected in provider controls rather than copied into commands.

Every shell command block has one execution label:

- `Run on your computer:` means a trusted local workstation.
- `Run in GitHub Actions:` means an automated workflow runner. No Actions commands are needed during the one-time bootstrap.
- `Run on the VPS as <DEPLOY_USER>:` means an SSH session for the non-root operator. Commands that need elevation include `sudo` explicitly.

Every command is followed by its expected result. Stop when the result differs; do not continue and hope a later step repairs it. Never paste a real token into a shell command, command argument, repository file, workflow log, or this guide.

## Part I: Bootstrap a DigitalOcean VPS

Complete this part once per VPS before launching either lane. Use a currently supported Ubuntu image so the distribution packages and systemd behavior described here are available. This part creates the operator, network boundary, host Caddy service, rootless Podman prerequisites, and per-site filesystem contract. It does not deploy a website or change DNS.

### 1. Create the non-root operator with cloud-init

DigitalOcean user data is consumed by cloud-init during the Droplet's first boot. Cloud-init performs this initial provisioning as root, which makes it the safe place to create `<DEPLOY_USER>` and install the operator's public key **before the first SSH login**. User data cannot be changed after Droplet creation, so validate it first and retain a reviewed copy without private material.

Save the following as `cloud-init.yaml`, replace `<DEPLOY_USER>` and `<SSH_PUBLIC_KEY>`, and do not provision while either marker remains. The public key normally begins with an SSH key type and ends with an optional comment; never put the corresponding private key here.

Run on your computer:

```yaml
#cloud-config
users:
  - default
  - name: <DEPLOY_USER>
    groups:
      - sudo
    shell: /bin/bash
    sudo: ALL=(ALL) NOPASSWD:ALL
    lock_passwd: true
    ssh_authorized_keys:
      - <SSH_PUBLIC_KEY>
ssh_pwauth: false
disable_root: true
```

Expected: a local cloud-config containing one non-root operator, one public key, password login disabled, and direct root SSH disabled. YAML indentation is spaces, not tabs.

Validate the YAML with cloud-init's schema checker in a trusted Linux environment that has `cloud-init` installed. Validation checks structure, not whether the chosen username or key belongs to the intended person.

Run on your computer:

```bash
cloud-init schema --config-file cloud-init.yaml
```

Expected: `Valid cloud-config: cloud-init.yaml` (or an equivalent successful message) and exit status 0. Treat any warning or error as a stop; repair and revalidate before provisioning.

In DigitalOcean's Droplet creation flow, choose the reviewed supported Ubuntu image, paste the validated file into **User data**, and create the Droplet. Record its public IPv4 address as `<VPS_IP>`. Do not enable password authentication or begin routine root SSH use.

**Why this matters:** creating the operator at first boot avoids a period where the only normal management path is direct root SSH.

### 2. Attach the DigitalOcean Cloud Firewall

Attach one reviewed Cloud Firewall to the Droplet with these rules:

| Direction | Protocol and port | Source or destination | Purpose |
| --- | --- | --- | --- |
| Inbound | TCP 22 | Operator's known source CIDR when practical | SSH administration |
| Inbound | TCP 80 | All IPv4 and IPv6 | HTTP and ACME redirect/challenge traffic to Caddy |
| Inbound | TCP 443 | All IPv4 and IPv6 | Public HTTPS to Caddy |
| Outbound | All required traffic | All destinations | OS updates, ACME, GitHub, and GHCR |

DigitalOcean Cloud Firewalls deny traffic that no rule permits. When outbound rules are present, keep the traffic needed for updates, ACME, GitHub, and GHCR allowed; the simple baseline is to leave outbound traffic allowed. Restrict SSH to the operator's stable public address as a single-address CIDR when practical. If the address changes frequently, choose and document an access strategy rather than locking yourself out.

Cloud Firewall rules are **additive**. If two firewalls are attached, traffic permitted by either is permitted overall; a second permissive firewall can therefore defeat the intended SSH restriction. Review every firewall attached directly or by tag.

No site container or application port belongs in the public firewall. Caddy is the only public HTTP/TLS listener.

### 3. Verify non-root access

Wait for cloud-init to finish, then test the exact account and non-interactive sudo behavior from the workstation.

Run on your computer:

```bash
ssh <DEPLOY_USER>@<VPS_IP> 'id && sudo -n true'
```

Expected: `id` reports a numeric UID other than 0, and the command exits 0 without asking for a sudo password. If it fails, use the DigitalOcean recovery console to inspect cloud-init logs and repair provisioning. Do not turn routine root SSH into the workaround.

### 4. Install the host Caddy service

Use Caddy's official stable Debian/Ubuntu package first. It installs the maintained systemd service files, service account, configuration location, and standard binary.

Run on the VPS as <DEPLOY_USER>:

```bash
sudo apt install -y debian-keyring debian-archive-keyring apt-transport-https curl
curl -1sLf 'https://dl.cloudsmith.io/public/caddy/stable/gpg.key' | sudo gpg --dearmor -o /usr/share/keyrings/caddy-stable-archive-keyring.gpg
curl -1sLf 'https://dl.cloudsmith.io/public/caddy/stable/debian.deb.txt' | sudo tee /etc/apt/sources.list.d/caddy-stable.list
sudo chmod o+r /usr/share/keyrings/caddy-stable-archive-keyring.gpg
sudo chmod o+r /etc/apt/sources.list.d/caddy-stable.list
sudo apt update
sudo apt install -y caddy
systemctl is-enabled caddy
systemctl is-active caddy
```

Expected: package installation succeeds and the last two commands print `enabled` and `active`.

The standard Caddy binary contains only standard modules. The Cloudflare DNS provider is **not** included. Use Caddy's official [download page](https://caddyserver.com/download) to obtain a Linux binary with only `github.com/caddy-dns/cloudflare` added, or build the same selection with the official `xcaddy` procedure. Match the VPS architecture and do not add unrelated modules. Place the resulting binary as `./caddy` in `<DEPLOY_USER>`'s VPS home directory, then use Caddy's official Debian/Ubuntu custom-build support procedure so package service files remain authoritative.

Run on the VPS as <DEPLOY_USER>:

```bash
sudo dpkg-divert --divert /usr/bin/caddy.default --rename /usr/bin/caddy
sudo mv ./caddy /usr/bin/caddy.custom
sudo chown root:root /usr/bin/caddy.custom
sudo chmod 0755 /usr/bin/caddy.custom
sudo update-alternatives --install /usr/bin/caddy caddy /usr/bin/caddy.default 10
sudo update-alternatives --install /usr/bin/caddy caddy /usr/bin/caddy.custom 50
sudo systemctl restart caddy
```

Expected: the custom binary becomes the selected alternative and the packaged `caddy` systemd service restarts successfully.

Verify the required module before configuring DNS challenges.

Run on the VPS as <DEPLOY_USER>:

```bash
caddy list-modules | grep '^dns.providers.cloudflare$'
```

Expected: exactly `dns.providers.cloudflare`. Zero lines means the active binary lacks the required module; inspect the selected `update-alternatives` entry and the custom build before continuing. The download or build selection is the separate check that no unrelated modules were added.

### 5. Store the zone-scoped Cloudflare token

Create one Cloudflare API token for Caddy. Start from the **Edit Zone DNS** template, add `Zone.Zone:Read` if it is not already present, keep `Zone.DNS:Edit`, and restrict zone resources to the one `<DOMAIN>` zone. Do not use a Global API Key or grant access to all zones.

Create an empty root-owned environment file and open it with an editor that does not put its contents in the shell history.

Run on the VPS as <DEPLOY_USER>:

```bash
sudo install -o root -g root -m 600 /dev/null /etc/caddy/caddy.env
sudoedit /etc/caddy/caddy.env
```

Expected: `/etc/caddy/caddy.env` remains owned by root with mode `600`. In the editor, create one `CF_API_TOKEN=` assignment and paste the token after the equals sign. Never echo the token, pass it as a command argument, or commit the file.

Tell the packaged Caddy service to receive that file through systemd. Open its drop-in editor:

Run on the VPS as <DEPLOY_USER>:

```bash
sudo systemctl edit caddy
```

Expected: a systemd drop-in editor opens. Add these two lines, save, and exit:

Run on the VPS as <DEPLOY_USER>:

```ini
[Service]
EnvironmentFile=/etc/caddy/caddy.env
```

Expected: the drop-in contains only the environment-file declaration; the token itself is not present.

Reload systemd and restart Caddy after the Caddyfile has been configured for a site.

Run on the VPS as <DEPLOY_USER>:

```bash
sudo systemctl daemon-reload
sudo systemctl restart caddy
```

Expected: Caddy restarts without printing the token. Its Caddyfile refers to the value only as `{env.CF_API_TOKEN}`, for example inside the Cloudflare DNS provider configuration; it never contains the token itself.

**Why this matters:** a zone-scoped token limits a Caddy credential leak to the DNS records it actually needs, while systemd can read the root-owned environment file and pass the value to the less-privileged service.

### 6. Install and verify rootless Podman

Install Podman from the supported Ubuntu packages. Do not run the site container as a root system service.

Run on the VPS as <DEPLOY_USER>:

```bash
sudo apt update
sudo apt install -y podman
```

Expected: `podman` installs successfully from the configured Ubuntu repositories.

Rootless Podman also requires subordinate UID and GID ranges for `<DEPLOY_USER>` and the mapping helpers that apply those ranges. Verify all four prerequisites before creating any container state.

Run on the VPS as <DEPLOY_USER>:

```bash
grep -E '^<DEPLOY_USER>:[0-9]+:[1-9][0-9]*$' /etc/subuid
grep -E '^<DEPLOY_USER>:[0-9]+:[1-9][0-9]*$' /etc/subgid
command -v newuidmap
command -v newgidmap
```

Expected: each `grep` prints at least one well-formed range for `<DEPLOY_USER>`, and each `command -v` prints the executable path for its mapping helper. If either range is absent, stop: an administrator must first audit all existing subordinate ranges and assign unique, non-overlapping UID and GID ranges with `usermod --add-subuids` and `usermod --add-subgids`. Do not copy numeric ranges from another user or an example. If either helper is absent, install Ubuntu's supported `uidmap` package and repeat all four checks. If mappings are changed after the user has already created Podman state, stop its containers and run `podman system migrate` as `<DEPLOY_USER>` before resuming, as directed by Podman's rootless setup documentation.

Rootless Podman services need a user systemd manager that remains available after logout. Enabling linger is an approved one-time sudo action for this specific service account; it does not make containers rootful.

Run on the VPS as <DEPLOY_USER>:

```bash
sudo loginctl enable-linger <DEPLOY_USER>
loginctl show-user <DEPLOY_USER> --property=Linger
```

Expected: `Linger=yes`.

Check the remaining runtime prerequisites in the rootless user context.

Run on the VPS as <DEPLOY_USER>:

```bash
podman info --format '{{.Host.CgroupsVersion}}'
systemctl --user status
```

Expected: the first command prints `v2`; the second connects to a working user systemd manager and reports its state rather than “Failed to connect to bus.” Stop if either prerequisite is missing.

### 7. Establish the per-site filesystem contract

Each site lives under one server-side allowlisted application directory:

```text
/home/<DEPLOY_USER>/apps/<APP_SLUG>/
├── current -> releases/<GIT_SHA>/       # static lane
├── releases/                            # static lane
├── incoming/                            # static staging
├── app.env                              # runtime secrets, mode 600
├── image.env                            # runtime digest reference
└── rollback/                            # prior static SHA or image digest
```

Only lane-relevant entries are created. A static site uses `current`, `releases`, `incoming`, and a rollback record. A runtime site uses `app.env`, `image.env`, and a rollback record. A site does not get empty secret files, container state, or release trees merely for symmetry. When a later static-lane step grants Caddy read access, it must grant only the traversal and read permissions needed for that site's active files.

`current` points only to an immutable release directory named by a full Git SHA. `app.env` contains runtime secrets and has mode `600`; it is never sourced into a GitHub Actions log. `image.env` contains the selected immutable image reference by digest, not a mutable tag. `rollback/` records the last known active SHA or digest before an activation changes it.

### 8. Define the restricted deployment boundary

Automation must not receive a generic remote shell. A server-owned deploy helper is the only deployment entrypoint and implements a small command grammar. Its required behavior is:

- Match `<APP_SLUG>` against a server-side allowlist; never trust a path supplied by the client.
- Accept static revisions only when they are full 40-character lowercase hexadecimal Git SHAs.
- Accept runtime revisions only when they contain a `sha256:` digest followed by exactly 64 lowercase hexadecimal characters.
- Reject absolute paths, `..` traversal, symlinks, hard links, device entries, duplicate or escaping paths, and any archive member that the selected static artifact format does not expect.
- Permit only `stage`, `activate`, and `rollback` actions, with action-specific arguments and ownership checks.
- Keep staging separate from activation. Validation failure must leave the current release untouched.
- Record the prior static SHA or image digest before activation and report the exact active revision afterward.
- Reject arbitrary commands, shell fragments, environment assignments, extra flags, and unknown arguments. The helper never evaluates client text as shell code.

The SSH credential used by GitHub Actions is attached to this restricted interface, not to an unrestricted interactive login. Later parts will provide lane-specific helper and workflow templates; this foundation intentionally defines behavior without pretending one generic remote-shell script is safe.

**Why this matters:** a deploy credential will eventually be exposed to an automated runner. Restricting what the server accepts reduces the impact of a compromised workflow, malformed artifact, or quoting mistake.

### Bootstrap acceptance boundary

Part I is complete only when all of these are true:

- `<DEPLOY_USER>` logs in with a public key, has UID other than 0, and passes `sudo -n true`.
- The intended Cloud Firewall is attached, SSH scope is reviewed, ports 80 and 443 are public, required outbound traffic is allowed, and no additive firewall defeats the restriction.
- The active Caddy binary contains exactly the required Cloudflare DNS provider module, and Caddy remains the sole public HTTP/TLS listener.
- The Cloudflare token is scoped to one zone with `Zone.Zone:Read` and `Zone.DNS:Edit`, stored outside configuration and repositories in a root-owned mode-`600` environment file.
- `<DEPLOY_USER>` has unique subordinate ranges in both `/etc/subuid` and `/etc/subgid`, both `newuidmap` and `newgidmap` are available, Podman reports cgroup v2, and the user has a working lingering systemd manager.
- The per-site layout and restricted helper contract are understood before deploy credentials are created.

These checks prove bootstrap readiness, not website readiness. No DNS record, site configuration, artifact upload, container activation, production request, or rollback has been completed yet.

## Part II: Launch a website

Preparation, artifact deployment, DNS cutover, observation, rollback, and human acceptance are separate gates. Passing one does not authorize the next. Complete the discovery record first, select one lane from repository evidence, and stop whenever a production value or rollback target is unknown.

### 1. Record repository and hosting evidence

Record the following before changing a repository, workflow, VPS, or DNS record. An LLM must cite the file, command output, provider view, or operator statement behind every lane-selection claim; it must not infer a runtime merely because the project uses React.

| Evidence to record | Why it matters |
| --- | --- |
| Clean or dirty worktree and the exact changed files | Prevents packaging unreviewed local work |
| Default branch and intended deployment revision | Binds automation to `master` and a full SHA |
| Package manager and committed lockfile | Selects the deterministic install command |
| Test, lint, and build commands | Defines the pre-build gate |
| Build output directory and route inventory | Defines the artifact and public probes |
| Runtime features: SSR, APIs, server actions, WebSockets, workers, or none | Selects static versus runtime from behavior |
| Secrets and where each is consumed | Prevents client bundles and logs from receiving server secrets |
| Persistent data, writable paths, and backups | Determines mounts and whether `ReadOnly=true` can work |
| Database migrations and compatibility direction | Prevents an image rollback from meeting an incompatible schema |
| Health path and exact revision signal | Defines runtime readiness and release evidence |
| Canonical hostname and current DNS target | Defines TLS, Caddy routing, and cutover |
| Current host rollback target | Keeps DNS rollback possible during observation |
| Every neighboring site on the VPS | Defines shared-Caddy regression checks |

Expected: a reviewable launch record with no invented values. Unknown evidence remains a blocker, not a placeholder silently replaced by an assumption.

### 2. Rehearse the build locally

Use this matrix only after inspecting the repository. A custom script or non-npm lockfile takes precedence when the repository proves it is authoritative.

| Project | Build command | Typical output |
| --- | --- | --- |
| Plain static files | validation only | chosen site directory |
| Vite/React | `npm ci && npm run build` | `dist/` |
| Next.js static export | `npm ci && npm run build` | `out/` |

The chosen lockfile must be committed. Run the project's tests and lint before its build, confirm that `<BUILD_DIR>` exists and contains the expected routes, review unexpectedly large assets, and serve the built directory over local HTTP. Opening `index.html` directly is not equivalent because browser URL and asset behavior differ under `file://`.

Run on your computer:

```bash
git status --short --branch
git ls-files '*lock*'
<PROJECT_TEST_COMMAND>
<PROJECT_LINT_COMMAND>
<BUILD_COMMAND>
test -d <BUILD_DIR>
find <BUILD_DIR> -type f -maxdepth 4 -print | sort
du -ah <BUILD_DIR> | sort -h | tail -n 20
python3 -m http.server 4173 --directory <BUILD_DIR>
```

Expected: the intended branch and worktree state are understood; one committed lockfile matches the install command; tests, lint, and build exit 0; the output contains every expected route and asset; large files are explained; and `http://127.0.0.1:4173` serves the built site. Stop the rehearsal server with Control-C after checking all recorded routes, direct deep links, assets, and the intended unknown path.

For a Next.js static export, `output: "export"` and `images: { unoptimized: true }` are application changes, not universal deployment defaults. Use them only when the application is designed to export without server features. An unoptimized image setting also removes the built-in image optimization service, so document the replacement image strategy, responsive sizes, formats, and caching before accepting it.

Run on your computer:

```js
// next.config.js — application-specific example
module.exports = {
  output: "export",
  images: { unoptimized: true },
};
```

Expected: `npm run build` produces `out/` without runtime-only feature errors, and the project's reviewed image strategy does not depend on a missing optimization server.

### 3. Prepare the restricted deployment interface

Do not point an Actions SSH key at an interactive shell. Before creating the deploy secret, a server administrator must implement, test, and audit the Part I helper contract for the one allowlisted site. The forced-command entry in `authorized_keys` invokes only that fixed helper; the helper parses `SSH_ORIGINAL_COMMAND` without `eval`, validates the action and revision grammar, derives all paths server-side, and rejects forwarding, PTY, agent, X11, and arbitrary commands. For static `stage`, it reads exactly one size-limited archive from standard input, validates every member before extraction, and leaves `current` untouched. Runtime `stage` accepts only an allowlisted GHCR repository plus a valid digest and performs the pull itself.

Run on the VPS as <DEPLOY_USER>:

```text
restrict,command="/usr/local/libexec/site-deploy-gate" <DEPLOY_SSH_PUBLIC_KEY>
```

Expected: the dedicated public key is on exactly one reviewed line; authenticating with its private key can invoke only `stage`, `activate`, or `rollback` for the allowlisted `<APP_SLUG>` and cannot open a shell, select a path, forward a port, or run an extra flag. Do not add `${{ secrets.DEPLOY_SSH_KEY }}` until negative tests prove those rejections.

The repository intentionally does not ship a universal helper. A generic helper that trusts a client path, interpolates an argument into a shell command, or grants `rsync`, `scp`, or arbitrary SSH access would violate the deployment boundary even if the workflow around it looked restricted.

### 4. Static lane: build, stage, and atomically activate

The static helper treats a full Git SHA as the release identity. `stage` verifies the archive name and embedded `MANIFEST.git-sha`, rejects unsafe members, extracts into a new `releases/<GIT_SHA>/` directory on the same filesystem as `current`, and never overwrites an existing release with different content. `activate` records the old target in `rollback/`, creates a temporary relative symlink, and renames that symlink over `current` atomically. It reports the exact new active SHA and retains only that release plus the immediately previous rollback release. Pruning happens only after the new release is healthy and neither retained directory is referenced by `current` or the rollback record. Before first activation, grant the `caddy` service only traversal and read access to this site's active path using a reviewed group or ACL; the helper must preserve those permissions while denying Caddy write access.

This Vite-oriented workflow is a pattern: adapt the tested commands and `<BUILD_DIR>` from the repository evidence instead of blindly applying npm to every project. The manual trigger is guarded by an exact `DEPLOY` confirmation, a full revision input, and the protected `production` environment. Configure required reviewers on that environment when the repository's governance requires them.

Run in GitHub Actions:

```yaml
# .github/workflows/deploy-static.yml
name: Deploy static site

on:
  push:
    branches: [master]
  workflow_dispatch:
    inputs:
      revision:
        description: Full 40-character Git SHA from master
        required: true
      confirm:
        description: Type DEPLOY
        required: true

permissions:
  contents: read

concurrency:
  group: production-static-${{ github.repository }}
  cancel-in-progress: false

jobs:
  deploy:
    if: >-
      github.event_name == 'push' ||
      (github.event_name == 'workflow_dispatch' && inputs.confirm == 'DEPLOY')
    runs-on: ubuntu-latest
    environment: production
    env:
      RELEASE_SHA: ${{ github.event_name == 'push' && github.sha || inputs.revision }}
      APP_SLUG: ${{ vars.APP_SLUG }}
      BUILD_DIR: ${{ vars.STATIC_BUILD_DIR }}
      CANONICAL_HOST: ${{ vars.CANONICAL_HOST }}
      VPS_HOST: ${{ vars.VPS_HOST }}
      VPS_USER: ${{ vars.VPS_USER }}
      SMOKE_ASSET_PATH: ${{ vars.SMOKE_ASSET_PATH }}
      EXPECTED_UNKNOWN_STATUS: ${{ vars.EXPECTED_UNKNOWN_STATUS }}
    steps:
      - name: Check out the selected revision
        uses: actions/checkout@11bd71901bbe5b1630ceea73d27597364c9af683 # v4.2.2
        with:
          ref: ${{ env.RELEASE_SHA }}
          fetch-depth: 0
          persist-credentials: false

      - name: Validate immutable inputs
        shell: bash
        run: |
          set -euo pipefail
          [[ "$RELEASE_SHA" =~ ^[0-9a-f]{40}$ ]]
          test "$(git rev-parse HEAD)" = "$RELEASE_SHA"
          git merge-base --is-ancestor "$RELEASE_SHA" origin/master
          [[ "$APP_SLUG" =~ ^[a-z0-9][a-z0-9-]*$ ]]
          [[ "$BUILD_DIR" != /* && "$BUILD_DIR" != *..* ]]

      - name: Test, lint, and build reproducibly
        shell: bash
        run: |
          set -euo pipefail
          npm ci
          npm test -- --run
          npm run lint
          npm run build
          test -d "$BUILD_DIR"

      - name: Create revision-named archive
        shell: bash
        run: |
          set -euo pipefail
          install -d release
          cp -a "$BUILD_DIR"/. release/
          printf '%s\n' "$RELEASE_SHA" > release/MANIFEST.git-sha
          ARCHIVE="${APP_SLUG}-${RELEASE_SHA}.tar.gz"
          tar --sort=name --mtime='UTC 1970-01-01' --owner=0 --group=0 --numeric-owner -czf "$ARCHIVE" -C release .
          printf 'ARCHIVE=%s\n' "$ARCHIVE" >> "$GITHUB_ENV"

      - name: Configure the restricted SSH identity
        shell: bash
        env:
          DEPLOY_SSH_KEY: ${{ secrets.DEPLOY_SSH_KEY }}
          VPS_SSH_HOST_KEY: ${{ vars.VPS_SSH_HOST_KEY }}
        run: |
          set -euo pipefail
          install -d -m 700 ~/.ssh
          install -m 600 /dev/null ~/.ssh/deploy_key
          printf '%s\n' "$DEPLOY_SSH_KEY" > ~/.ssh/deploy_key
          printf '%s\n' "$VPS_SSH_HOST_KEY" > ~/.ssh/known_hosts
          chmod 600 ~/.ssh/known_hosts

      - name: Stage and activate through the forced command
        shell: bash
        run: |
          set -euo pipefail
          SSH=(ssh -i ~/.ssh/deploy_key -o IdentitiesOnly=yes -o StrictHostKeyChecking=yes)
          "${SSH[@]}" "$VPS_USER@$VPS_HOST" stage "$APP_SLUG" "$RELEASE_SHA" < "$ARCHIVE"
          active=$("${SSH[@]}" "$VPS_USER@$VPS_HOST" activate "$APP_SLUG" "$RELEASE_SHA")
          grep -F "active_revision=$RELEASE_SHA" <<<"$active"

      - name: Verify public behavior
        shell: bash
        run: |
          set -euo pipefail
          curl --fail --silent --show-error --location "https://$CANONICAL_HOST/" >/dev/null
          curl --fail --silent --show-error --head "https://$CANONICAL_HOST$SMOKE_ASSET_PATH" >/dev/null
          redirect=$(curl --silent --output /dev/null --write-out '%{http_code}' "http://$CANONICAL_HOST/")
          [[ "$redirect" = 301 || "$redirect" = 308 ]]
          curl --fail --silent --show-error --proto '=https' --tlsv1.2 "https://$CANONICAL_HOST/" >/dev/null
          unknown=$(curl --silent --output /dev/null --write-out '%{http_code}' "https://$CANONICAL_HOST/__deployment-missing-$RELEASE_SHA")
          test "$unknown" = "$EXPECTED_UNKNOWN_STATUS"
```

Expected: checks run before the build; the archive name and manifest both contain the selected full SHA; no unpinned Action executes; a live activation is allowed to finish rather than being cancelled; the restricted helper reports that exact active SHA; and recorded routes, a fingerprinted asset, HTTP-to-HTTPS redirect, TLS, and unknown-path behavior all match the selected static subtype. GitHub repository variables are appropriate for non-secret metadata such as `VPS_HOST`, host-key material, paths, and expected statuses because they need reviewable configuration but not encryption; the private key remains `${{ secrets.DEPLOY_SSH_KEY }}`.

If any post-activation check fails, do not rebuild. Invoke the recorded rollback through the same restricted key, then repeat the public checks.

Run on your computer:

```bash
ssh -i <DEPLOY_KEY_PATH> -o IdentitiesOnly=yes -o StrictHostKeyChecking=yes <DEPLOY_USER>@<VPS_IP> rollback <APP_SLUG>
```

Expected: the helper atomically restores the one recorded previous symlink target, prints its full SHA as `active_revision=...`, and leaves the failed release inactive. A rollback is successful only after routes, assets, redirect, TLS, and 404 semantics are probed again.

### 5. Static lane: configure Caddy and caching

Use the multi-page/static-export variant when the build contains one HTML file per route or Next.js export output. Extensionless and directory-index lookups are allowed, but an unknown route remains a genuine HTTP 404.

Run on the VPS as <DEPLOY_USER>:

```caddyfile
<DOMAIN> {
	tls {
		dns cloudflare {env.CF_API_TOKEN}
	}
	encode zstd gzip
	root * /home/<DEPLOY_USER>/apps/<APP_SLUG>/current
	try_files {path} {path}.html {path}/index.html
	file_server
}
```

Expected: after placeholder replacement and the shared validation gate below, existing files, extensionless HTML routes, and directory indexes are served from `current`; an unrecorded path returns 404.

Use this separate variant for a client-routed Vite/React SPA. The fallback intentionally changes unknown-path semantics: Caddy returns `index.html`, normally with HTTP 200, and the client router must render the application's not-found state.

Run on the VPS as <DEPLOY_USER>:

```caddyfile
<DOMAIN> {
	tls {
		dns cloudflare {env.CF_API_TOKEN}
	}
	encode zstd gzip
	root * /home/<DEPLOY_USER>/apps/<APP_SLUG>/current
	try_files {path} /index.html
	file_server
}
```

Expected: after validation, direct requests to recorded client routes load the SPA shell, assets resolve, and the client router—not Caddy—owns the visible unknown-route behavior.

Cache only content-addressed files whose filenames change when bytes change, such as bundler-generated hashes, as long-lived immutable assets. HTML, route manifests, service-worker metadata, and any unfingerprinted file must revalidate so a browser does not retain old HTML that names chunks removed by the one-rollback retention policy. Adapt Caddy header matchers to the repository's proven fingerprint format; never mark all `/assets/*` immutable merely because of the directory name. Test response headers for one HTML route and one fingerprinted asset before cutover.

### 6. Runtime lane: define and publish an immutable image

The runtime image is built after repository tests pass. Its `Containerfile` must use a supported runtime that can be pinned by digest, install dependencies deterministically from the committed lockfile, separate build and runtime stages, copy only runtime material into a minimal final stage, run as a non-root UID, expose only the application port, and label both source and revision. The unauthenticated `<HEALTH_PATH>` must prove liveness and expose the full build revision in a stable field or response header; it must not expose secrets or dependency details.

Run on your computer:

```dockerfile
# Contract skeleton: replace every angle-bracketed application value.
ARG RUNTIME_IMAGE=<SUPPORTED_RUNTIME_IMAGE>@sha256:<RUNTIME_IMAGE_DIGEST>

FROM ${RUNTIME_IMAGE} AS build
WORKDIR /app
COPY <LOCKFILE_AND_PACKAGE_MANIFESTS> ./
RUN <DETERMINISTIC_INSTALL_COMMAND>
COPY . .
ARG REVISION
RUN <BUILD_COMMAND>

FROM ${RUNTIME_IMAGE} AS runtime
WORKDIR /app
ENV NODE_ENV=production
ARG REVISION
LABEL org.opencontainers.image.source="https://github.com/<GITHUB_REPOSITORY>" \
      org.opencontainers.image.revision="${REVISION}"
COPY --from=build --chown=<NON_ROOT_UID>:<NON_ROOT_GID> /app/<RUNTIME_ARTIFACTS> ./
USER <NON_ROOT_UID>:<NON_ROOT_GID>
EXPOSE <CONTAINER_PORT>
CMD ["<RUNTIME_EXECUTABLE>", "<RUNTIME_ARGUMENT>"]
```

Expected: the selected base is supported and digest-pinned; a clean build uses the lockfile; the final image has no compiler or unnecessary source material; `podman inspect` reports a non-root user, the OCI source URL, and the full Git revision; the process listens on `<CONTAINER_PORT>`; and `<HEALTH_PATH>` returns healthy plus that same revision. The exact base, user-creation mechanism, runtime artifacts, and command are application-specific and require image inspection rather than cargo-cult substitution.

This workflow grants only `contents: read` and `packages: write`, publishes the full-SHA tag, captures the registry digest emitted by the build action, and activates `ghcr.io/<GITHUB_REPOSITORY>@sha256:...`. Production jobs are serialized and never deploy `latest`.

Run in GitHub Actions:

```yaml
# .github/workflows/deploy-runtime.yml
name: Deploy runtime site

on:
  push:
    branches: [master]
  workflow_dispatch:
    inputs:
      revision:
        description: Full 40-character Git SHA from master
        required: true
      confirm:
        description: Type DEPLOY
        required: true

permissions:
  contents: read
  packages: write

concurrency:
  group: production-runtime-${{ github.repository }}
  cancel-in-progress: false

env:
  REGISTRY: ghcr.io
  IMAGE_NAME: ${{ github.repository }}

jobs:
  build-publish-deploy:
    if: >-
      github.event_name == 'push' ||
      (github.event_name == 'workflow_dispatch' && inputs.confirm == 'DEPLOY')
    runs-on: ubuntu-latest
    environment: production
    env:
      RELEASE_SHA: ${{ github.event_name == 'push' && github.sha || inputs.revision }}
      APP_SLUG: ${{ vars.APP_SLUG }}
      CANONICAL_HOST: ${{ vars.CANONICAL_HOST }}
      HEALTH_PATH: ${{ vars.HEALTH_PATH }}
      VPS_HOST: ${{ vars.VPS_HOST }}
      VPS_USER: ${{ vars.VPS_USER }}
    steps:
      - name: Check out the selected revision
        uses: actions/checkout@11bd71901bbe5b1630ceea73d27597364c9af683 # v4.2.2
        with:
          ref: ${{ env.RELEASE_SHA }}
          fetch-depth: 0
          persist-credentials: false

      - name: Test and validate the revision
        shell: bash
        run: |
          set -euo pipefail
          [[ "$RELEASE_SHA" =~ ^[0-9a-f]{40}$ ]]
          test "$(git rev-parse HEAD)" = "$RELEASE_SHA"
          git merge-base --is-ancestor "$RELEASE_SHA" origin/master
          npm ci
          npm test -- --run
          npm run lint

      - name: Log in to GHCR with the workflow token
        uses: docker/login-action@65b78e6e13532edd9afa3aa52ac7964289d1a9c1 # v3, official publishing-guide pin
        with:
          registry: ${{ env.REGISTRY }}
          username: ${{ github.actor }}
          password: ${{ secrets.GITHUB_TOKEN }}

      - name: Create immutable image metadata
        id: meta
        uses: docker/metadata-action@9ec57ed1fcdbf14dcef7dfbe97b2010124a938b7 # v5, official publishing-guide pin
        with:
          images: ${{ env.REGISTRY }}/${{ env.IMAGE_NAME }}
          tags: type=raw,value=${{ env.RELEASE_SHA }}
          labels: |
            org.opencontainers.image.source=https://github.com/${{ github.repository }}
            org.opencontainers.image.revision=${{ env.RELEASE_SHA }}

      - name: Build and push after tests pass
        id: push
        uses: docker/build-push-action@f2a1d5e99d037542a71f64918e516c093c6f3fc4 # v6, official publishing-guide pin
        with:
          context: .
          push: true
          tags: ${{ steps.meta.outputs.tags }}
          labels: ${{ steps.meta.outputs.labels }}
          build-args: REVISION=${{ env.RELEASE_SHA }}

      - name: Capture and validate the pushed digest
        shell: bash
        env:
          IMAGE_DIGEST: ${{ steps.push.outputs.digest }}
        run: |
          set -euo pipefail
          [[ "$IMAGE_DIGEST" =~ ^sha256:[0-9a-f]{64}$ ]]
          printf 'IMAGE_REF=%s/%s@%s\n' "$REGISTRY" "$IMAGE_NAME" "$IMAGE_DIGEST" >> "$GITHUB_ENV"

      - name: Configure the restricted SSH identity
        shell: bash
        env:
          DEPLOY_SSH_KEY: ${{ secrets.DEPLOY_SSH_KEY }}
          VPS_SSH_HOST_KEY: ${{ vars.VPS_SSH_HOST_KEY }}
        run: |
          set -euo pipefail
          install -d -m 700 ~/.ssh
          install -m 600 /dev/null ~/.ssh/deploy_key
          printf '%s\n' "$DEPLOY_SSH_KEY" > ~/.ssh/deploy_key
          printf '%s\n' "$VPS_SSH_HOST_KEY" > ~/.ssh/known_hosts
          chmod 600 ~/.ssh/known_hosts

      - name: Stage and activate the digest
        shell: bash
        run: |
          set -euo pipefail
          SSH=(ssh -i ~/.ssh/deploy_key -o IdentitiesOnly=yes -o StrictHostKeyChecking=yes)
          "${SSH[@]}" "$VPS_USER@$VPS_HOST" stage "$APP_SLUG" "$IMAGE_REF"
          active=$("${SSH[@]}" "$VPS_USER@$VPS_HOST" activate "$APP_SLUG" "$IMAGE_REF")
          grep -F "active_image=$IMAGE_REF" <<<"$active"

      - name: Verify public health and exact revision
        shell: bash
        run: |
          set -euo pipefail
          health=$(curl --fail --silent --show-error "https://$CANONICAL_HOST$HEALTH_PATH")
          grep -F "$RELEASE_SHA" <<<"$health"
```

Expected: tests and lint pass before any push; all four Actions use full commit SHAs with upstream-version comments; GHCR authentication uses the workflow's `GITHUB_TOKEN`; the image has the full Git SHA tag; `steps.push.outputs.digest` is a valid digest; the helper activates that digest rather than a tag; and the public health response proves the exact source revision after restart.

Public GHCR images can be pulled anonymously. A private image requires server-side authentication under GitHub's current registry rules: use a dedicated classic personal access token limited to `read:packages` (and authorize organization SSO if required), never the broader `repo`, `write:packages`, or `delete:packages` scopes for a pull-only server. Store it only in the rootless Podman user's auth file, not in the Quadlet, environment file, command argument, or Actions secret.

Run on the VPS as <DEPLOY_USER>:

```bash
umask 077
install -d -m 700 "$HOME/.config/containers"
read -rsp 'GHCR pull token: ' GHCR_PULL_TOKEN
printf '%s' "$GHCR_PULL_TOKEN" | podman login --authfile "$HOME/.config/containers/auth.json" --username <GHCR_USER> --password-stdin ghcr.io
unset GHCR_PULL_TOKEN
chmod 600 "$HOME/.config/containers/auth.json"
```

Expected: Podman reports login success without displaying the token, and `$HOME/.config/containers/auth.json` is owned by `<DEPLOY_USER>` with mode `600`. The audited runtime `stage` action passes this path to its explicit `podman pull --authfile ...` invocation. The container Quadlet needs no registry credential because `Pull=never` starts only the already-staged local digest. Public images omit the login and pull anonymously.

### 7. Runtime lane: create the rootless Quadlet

Place the unit at `~/.config/containers/systemd/<APP_SLUG>.container`. The helper strictly parses one image reference in `image.env`, atomically updates that state file, and renders its exact digest into the Quadlet's `Image=` line without sourcing `image.env` as shell code. It records the previous value before replacement. `NoNewPrivileges`, a read-only root filesystem, and the bounded `/tmp` are the baseline; writable application state, user identity mapping, capabilities, memory limits, or additional mounts require application-specific review. Never weaken all hardening merely because one path needs to be writable. If the application has no runtime environment values, omit `EnvironmentFile=` rather than creating an empty secret file; otherwise keep `app.env` owned by `<DEPLOY_USER>` at mode `600`.

Run on the VPS as <DEPLOY_USER>:

```ini
[Unit]
Description=<APP_SLUG> web application
Wants=network-online.target
After=network-online.target

[Container]
Image=ghcr.io/<GITHUB_REPOSITORY>@<IMAGE_DIGEST>
ContainerName=<APP_SLUG>
PublishPort=127.0.0.1:<HOST_PORT>:<CONTAINER_PORT>
EnvironmentFile=%h/apps/<APP_SLUG>/app.env
NoNewPrivileges=true
ReadOnly=true
Tmpfs=/tmp:rw,size=64m
HealthCmd=["CMD-SHELL", "wget -qO- http://127.0.0.1:<CONTAINER_PORT><HEALTH_PATH> >/dev/null || exit 1"]
HealthInterval=30s
HealthTimeout=5s
HealthRetries=3
HealthOnFailure=kill
Pull=never
LogDriver=journald

[Service]
Restart=on-failure
TimeoutStartSec=900

[Install]
WantedBy=default.target
```

Expected: every placeholder is replaced from evidence; the immutable digest is present; the only published address is `127.0.0.1:<HOST_PORT>`; secrets remain in the mode-`600` `app.env`; and the generated service uses the chosen hardening. The image must contain `wget` for this `HealthCmd`; if it does not, substitute an equivalent health binary actually present in the final image and test that exact command inside the image.

After saving the Quadlet, reload the user manager and start the generated service. Do not run `systemctl enable <APP_SLUG>.service`; Quadlet generates the service and the `[Install]` section governs startup.

Run on the VPS as <DEPLOY_USER>:

```bash
systemctl --user daemon-reload
systemctl --user start <APP_SLUG>.service
systemctl --user status <APP_SLUG>.service --no-pager
```

Expected: the user manager generates and starts `<APP_SLUG>.service`, status is active, and no root system service or public container port is created.

### 8. Runtime lane: configure Caddy, deploy, and roll back

Host Caddy terminates TLS and proxies to the one loopback port. The container does not obtain certificates or publish ports 80/443.

Run on the VPS as <DEPLOY_USER>:

```caddyfile
<DOMAIN> {
	tls {
		dns cloudflare {env.CF_API_TOKEN}
	}
	encode zstd gzip
	reverse_proxy 127.0.0.1:<HOST_PORT>
}
```

Expected: after the shared Caddy validation gate, the hostname proxies only to the recorded loopback port and does not expose the application port publicly.

The audited helper must execute runtime activation in this order: validate and pull the allowlisted `ghcr.io/<GITHUB_REPOSITORY>@<IMAGE_DIGEST>`; inspect its source/revision labels; record the currently active digest; atomically update the strictly parsed `image.env` and render only that digest into the Quadlet; run `systemctl --user daemon-reload`; restart the generated service; wait for Podman health; probe `127.0.0.1:<HOST_PORT><HEALTH_PATH>`; and only then report the active image. The workflow probes the public hostname and exact revision afterward. `Pull=never` ensures the service uses the digest explicitly staged by the helper rather than pulling implicitly during restart.

This baseline restart has a brief downtime window. Zero-downtime blue-green deployment, a second loopback port, and traffic switching are explicitly out of scope.

If health, localhost, or public verification fails, restore the recorded digest rather than using `latest` or rebuilding.

Run on your computer:

```bash
ssh -i <DEPLOY_KEY_PATH> -o IdentitiesOnly=yes -o StrictHostKeyChecking=yes <DEPLOY_USER>@<VPS_IP> rollback <APP_SLUG>
```

Expected: the helper restores the previous digest in the Quadlet, reloads the user manager, restarts the service, waits for healthy status, proves localhost health, and prints the exact restored `active_image=ghcr.io/...@sha256:...`. Repeat the public health and exact-revision probe before declaring rollback successful.

### 9. Validate shared Caddy changes before reload

Back up the active configuration before editing it. Before every reload, validate the complete Caddyfile, including all neighboring sites. In the sequence below, run the first line before the edit and the last two lines after the edit. The fixed backup filename is only the immediately previous copy; prefer a timestamped or configuration-managed history whenever multiple changes are in flight.

Run on the VPS as <DEPLOY_USER>:

```bash
sudo cp /etc/caddy/Caddyfile /etc/caddy/Caddyfile.backup
sudo caddy validate --config /etc/caddy/Caddyfile --adapter caddyfile
sudo systemctl reload caddy
```

Expected: the backup exists, validation succeeds before reload, and reload exits 0. If validation fails, do not run the reload. If a reload harms any site, restore the reviewed backup, validate it, reload it, and probe every hostname again.

### 10. Cut DNS over only after origin proof

Keep the launch gates explicit:

1. **Preparation:** record the old DNS target, old-host access and rollback method, TTL, Cloudflare authority status, every hostname, and the observation window. Do not decommission anything.
2. **Deploy:** activate the selected static SHA or runtime digest and pass local/server checks. Deployment does not authorize DNS changes.
3. **Certificate and origin proof:** establish Cloudflare as authoritative DNS first, keep the intended A/AAAA/CNAME records **DNS-only**, load the validated Caddy site, and let Caddy obtain the certificate with DNS-01. Then bypass normal DNS and test the new VPS directly.
4. **DNS cutover:** after explicit approval and successful origin proof, change only the reviewed Cloudflare record to the new VPS. Do not enable the Cloudflare proxy as part of the baseline launch.
5. **Observation:** probe from a fresh resolver and from environments that may still cache the old answer. Monitor both hosts and keep the old host available for the chosen window.
6. **Rollback:** if acceptance fails, restore the recorded DNS target, continue serving the old host while caches converge, and independently roll back the application release if needed.
7. **Human acceptance:** the owner checks representative pages and behavior after observation. Public probes do not substitute for that decision.

Run on your computer:

```bash
curl --fail --silent --show-error --resolve '<CANONICAL_HOST>:443:<VPS_IP>' 'https://<CANONICAL_HOST>/' >/dev/null
curl --fail --silent --show-error --head --resolve '<CANONICAL_HOST>:443:<VPS_IP>' 'https://<CANONICAL_HOST><KNOWN_ASSET_PATH>'
curl --silent --output /dev/null --write-out '%{http_code}\n' --resolve '<CANONICAL_HOST>:443:<VPS_IP>' 'https://<CANONICAL_HOST><UNKNOWN_PATH>'
```

Expected: the new VPS presents a valid certificate for `<CANONICAL_HOST>`, the root and known asset succeed, and the unknown path matches the selected multi-page, SPA, or runtime contract before DNS changes.

After the approved record change, compare authoritative and recursive answers instead of treating one resolver as universal truth.

Run on your computer:

```bash
dig +short <CANONICAL_HOST> @<CLOUDFLARE_AUTHORITATIVE_NAMESERVER>
dig +short <CANONICAL_HOST> @1.1.1.1
dig +short <CANONICAL_HOST>
curl --fail --silent --show-error 'https://<CANONICAL_HOST>/' >/dev/null
```

Expected: the authoritative answer shows the reviewed new target first; fresh recursive answers converge according to TTL; a local resolver may temporarily show the old target; and HTTPS stays healthy throughout. Retain the old host until the entire observation window and human acceptance are complete.

## Part III: Operate and maintain the platform

Routine operation preserves the same evidence boundaries as launch. A green build is not a deployed release, an active service is not a healthy public site, and an automated probe is not human acceptance.

### Routine release verification

For every static deploy, record the workflow URL, full Git SHA, helper-reported active SHA, route and asset probes, redirect/TLS result, unknown-path behavior, previous SHA, and human acceptance. For every runtime deploy, record the workflow URL, full Git SHA, GHCR digest, OCI revision label, active Quadlet digest, Podman health, localhost probe, public health revision, previous digest, and human acceptance.

Run on the VPS as <DEPLOY_USER>:

```bash
readlink -f /home/<DEPLOY_USER>/apps/<APP_SLUG>/current
find /home/<DEPLOY_USER>/apps/<APP_SLUG>/releases -mindepth 1 -maxdepth 1 -type d -print
cat /home/<DEPLOY_USER>/apps/<APP_SLUG>/rollback/<STATIC_ROLLBACK_RECORD>
```

Expected: for a static site, `current` resolves to the deployed full-SHA directory, the release set contains only current plus one previous release, and the rollback record names that previous SHA. These paths do not apply to a runtime-only site.

Run on the VPS as <DEPLOY_USER>:

```bash
systemctl --user status <APP_SLUG>.service --no-pager
podman ps --filter name=^<APP_SLUG>$
podman healthcheck run <APP_SLUG>
podman inspect <APP_SLUG> --format '{{.ImageName}} {{.State.Health.Status}} {{index .Config.Labels "org.opencontainers.image.revision"}}'
journalctl --user -u <APP_SLUG>.service --since '30 minutes ago' --no-pager
```

Expected: for a runtime site, the user service is active; exactly the intended container is running; the explicit health check exits 0; inspection shows the immutable image reference, `healthy`, and expected full revision; and recent logs contain no restart loop or secret material.

### Capacity, logs, and retention

Inspect disk use before every pruning decision. Static retention is current plus one previous release. Runtime retention must preserve the active digest and one tested rollback digest; additional unreferenced images may be removed only after comparing them with the Quadlet and rollback record. Never run a broad prune while another deployment is building, pulling, or rolling back.

Run on the VPS as <DEPLOY_USER>:

```bash
df -h /home /var/lib/caddy
du -sh /home/<DEPLOY_USER>/apps/<APP_SLUG>/*
podman system df
podman image list --digests
journalctl --user -u <APP_SLUG>.service --disk-usage
sudo journalctl -u caddy --since '24 hours ago' --no-pager
```

Expected: filesystem headroom is known; current and rollback artifacts are identified before deletion; container storage has an attributable size; and Caddy/application logs can be reviewed without exposing credentials. Pruning is a separate destructive approval gate, not an automatic response to this inspection.

### Certificates, credentials, and patching

Monitor Caddy logs and public certificate dates; alert before expiry rather than relying on a browser report. Record the Cloudflare API token owner, one-zone scope, rotation procedure, and expiry policy. Rotate it through the root-owned environment file, then reload the systemd configuration and restart Caddy without printing the token. Reconfirm both `Zone.Zone:Read` and `Zone.DNS:Edit` and the one-zone resource restriction.

Review supported Ubuntu, Caddy, the Cloudflare DNS module, and Podman updates on a schedule. Take backups and verify rollback first; patch in a maintenance window; re-run module, Caddy, rootless Podman, site, and neighboring-site checks afterward. Package availability does not itself authorize installation or restart.

Run on the VPS as <DEPLOY_USER>:

```bash
systemctl is-active caddy
sudo journalctl -u caddy --since '24 hours ago' --no-pager
caddy list-modules | grep '^dns.providers.cloudflare$'
podman version
apt list --upgradable
```

Expected: Caddy is active, renewal or DNS-challenge errors are visible, the Cloudflare module remains present, the installed Podman version is recorded, and available OS updates are listed without claiming they were applied.

### Backups and neighboring sites

Name a human owner for each backup, what it contains, encryption and retention, restore procedure, and last restore test. Static source and build artifacts are reproducible, but DNS records, reviewed Caddy configuration, root-owned token configuration, runtime environment files, and persistent application data are not recreated merely by cloning Git. Never copy secrets into a public repository or an unencrypted release archive.

Any Caddy binary, service, environment, or Caddyfile change is shared infrastructure. Probe every neighboring hostname's root, one representative route or asset, redirect, TLS, and expected 404 behavior before and after the change.

Run on your computer:

```bash
for host in <REVIEWED_SPACE_SEPARATED_HOSTNAMES>; do
  curl --fail --silent --show-error --location "https://$host/" >/dev/null
  curl --fail --silent --show-error --proto '=https' --tlsv1.2 "https://$host/" >/dev/null
done
```

Expected: every explicitly reviewed neighboring hostname succeeds before and after the shared change. Expand this minimal loop with each site's recorded route, asset, redirect, and unknown-path checks; do not feed it untrusted text.

### Rollback drills and retirement

Exercise each site's single rollback while the current and previous artifacts are known-good, then restore the intended current release and repeat all probes. A database migration must be backward-compatible with both digests during the rollback window or have a separately tested data rollback; image rollback alone cannot undo a schema change.

Retirement is its own project: preserve required data, remove DNS only after approval, observe caches, revoke site deploy and registry credentials, remove the Caddy site only after neighboring checks, disable the user service, and delete releases/images/old hosting only after their backup and retention gates. No launch workflow receives retirement authority.

## Templates

The copyable templates live next to their safety and expected-result explanations:

| Template | Location |
| --- | --- |
| Cloud-init and Caddy service environment | Part I, steps 1 and 5 |
| Restricted forced-command contract | Part I, step 8 and Part II, step 3 |
| Static GitHub Actions workflow | Part II, step 4 |
| Multi-page and SPA Caddy sites | Part II, step 5 |
| Runtime `Containerfile` contract and Actions workflow | Part II, step 6 |
| Rootless container Quadlet | Part II, step 7 |
| Runtime reverse-proxy Caddy site | Part II, step 8 |

A template is not authorization and is not self-validating. Replace every placeholder from recorded evidence, audit the restricted helper separately, perform the stated negative tests, and preserve the gate between preparation and each production mutation.

## Troubleshooting

- **Cloud-init access failed:** use the DigitalOcean recovery console and cloud-init logs; do not normalize direct root SSH.
- **SSH unexpectedly remains public:** inspect every firewall attached directly and through tags because DigitalOcean firewall permissions are additive.
- **The selected lane fights the application:** return to runtime-feature evidence. React, Vite, or Next.js naming is not proof; exported files belong in the static lane, while SSR, API routes, server actions, WebSockets, and workers require runtime.
- **A Vite SPA deep link returns Caddy 404:** confirm the built route is client-owned and use the SPA `try_files {path} /index.html` variant. Do not apply that fallback to a multi-page site.
- **A Next static extensionless route returns 404:** confirm `out/` actually contains the route as `<route>.html` or `<route>/index.html`, then use the multi-page lookup order. Fix export configuration if the file is absent.
- **Old HTML requests deleted chunks:** remove immutable caching from HTML and manifests, require revalidation, confirm only fingerprinted assets get immutable caching, and roll back to the retained release if users are broken.
- **Cloudflare reports token or DNS-challenge errors:** verify the token has `Zone.Zone:Read` and `Zone.DNS:Edit` on exactly `<DOMAIN>`, that Caddy received `CF_API_TOKEN`, and that it was not pasted into the Caddyfile or logs.
- **Caddy cannot find `dns.providers.cloudflare`:** confirm the custom binary is the selected alternative and rebuild or download it with only `github.com/caddy-dns/cloudflare`.
- **DNS appears inconsistent after cutover:** compare the authoritative nameserver, a fresh recursive resolver, and the local cache; respect the previous TTL and keep both hosts healthy during the observation window.
- **Quadlet does not generate the service:** verify the file is at `~/.config/containers/systemd/<APP_SLUG>.container` for `<DEPLOY_USER>`, run `systemctl --user daemon-reload`, and inspect the user manager's generator errors. Do not move it to the root system directory as a shortcut.
- **Rootless systemd cannot connect to its bus after logout:** confirm the command is running as `<DEPLOY_USER>` and `loginctl show-user <DEPLOY_USER> --property=Linger` reports `yes`.
- **Podman reports cgroup v1:** stop. Quadlet requires cgroup v2; use a supported VPS image/configuration rather than bypassing the prerequisite.
- **GHCR pull is unauthorized:** public packages need no login; private packages require the rootless user's restrictive auth file and a classic PAT limited to `read:packages`, with organization SSO authorization when applicable. Confirm the package grants the intended account access.
- **The image stays unhealthy:** run the configured health command inside the final image, confirm its binary exists, inspect the application log and read-only filesystem needs, and verify that the health path does not depend on unavailable external systems.
- **The loopback port is already in use:** inspect host listeners and neighboring Quadlets, choose a different recorded `<HOST_PORT>`, update both Quadlet and Caddy, validate Caddy, and regression-test every site. Never solve the collision by binding publicly.
- **Rollback fails:** stop further deployment. Verify that the recorded static SHA/digest still exists, the helper did not prune it, the Caddy configuration still matches the lane, and any database schema remains compatible. Restore DNS to the preserved old target when origin recovery cannot meet the observation window.

## Glossary

- **ACME:** The protocol Caddy uses to obtain and renew TLS certificates.
- **Authoritative DNS:** The DNS service that publishes the final records for a domain; Cloudflare fills this role here.
- **Build once:** Produce one artifact, test it, and promote that same artifact without rebuilding on the VPS.
- **Client-routed:** Browser JavaScript owns route selection after Caddy returns the SPA shell.
- **Caddy:** The host web server and reverse proxy that owns public HTTP/TLS ports in this architecture.
- **Cloud-init:** First-boot provisioning software that consumes DigitalOcean user data.
- **Digest:** An immutable content identifier for an OCI image, written as `sha256:` plus its hexadecimal hash.
- **DNS-only:** A Cloudflare DNS record whose traffic goes directly to the origin rather than through Cloudflare's reverse proxy.
- **Forced command:** An SSH key restriction that always invokes one server-owned program instead of the command requested by the client.
- **GHCR:** GitHub Container Registry, which stores runtime-lane OCI images.
- **Git SHA:** The 40-character commit identifier used to name a static release.
- **Immutable asset:** A file whose content-derived filename changes whenever its bytes change and may therefore receive long-lived caching.
- **Linger:** A systemd-logind setting that keeps a user's service manager available without an interactive login.
- **Origin proof:** Testing the new VPS directly, including its hostname certificate, before public DNS points to it.
- **Quadlet:** Podman's systemd generator format for declarative container services.
- **Rollback target:** The one previously active SHA, digest, or DNS target deliberately retained for recovery.
- **Rootless container:** A container managed by an unprivileged host user rather than the host root account.
- **SPA:** A client-routed single-page application that intentionally serves its app shell for browser routes.
- **VPS:** A virtual private server; this guide uses a DigitalOcean Droplet.

## Primary references

Authoritative primary documentation for this playbook:

- [DigitalOcean user data and cloud-init](https://docs.digitalocean.com/products/droplets/how-to/provide-user-data/) — first-boot user-data behavior and provisioning boundaries.
- [DigitalOcean Cloud Firewall quickstart](https://docs.digitalocean.com/products/networking/firewalls/getting-started/quickstart/) — stateful inbound/outbound rules and firewall attachment.
- [Cloudflare API token templates](https://developers.cloudflare.com/fundamentals/api/reference/template/) — token templates, permissions, and zone-resource scoping.
- [Caddy installation](https://caddyserver.com/docs/install) — official packages and service installation.
- [Caddy custom builds](https://caddyserver.com/docs/build) — custom binaries and Debian/Ubuntu package support.
- [Caddy command line](https://caddyserver.com/docs/command-line) — configuration validation and module inspection.
- [Caddy `reverse_proxy`](https://caddyserver.com/docs/caddyfile/directives/reverse_proxy) — host reverse-proxy behavior and configuration.
- [Caddy Cloudflare DNS module](https://github.com/caddy-dns/cloudflare) — module name and Cloudflare credential behavior.
- [Podman Quadlet and systemd units](https://docs.podman.io/en/latest/markdown/podman-systemd.unit.5.html) — rootless search paths, generation, and systemd integration.
- [Podman container Quadlet units](https://docs.podman.io/en/latest/markdown/podman-container.unit.5.html) — container keys, health checks, ports, pull policy, and hardening.
- [Podman rootless setup and use](https://github.com/containers/podman/blob/main/docs/tutorials/rootless_tutorial.md) — subordinate-ID, mapping-helper, and rootless prerequisites.
- [GitHub Actions container publishing](https://docs.github.com/en/actions/tutorials/publish-packages/publish-docker-images) — GHCR login, build/push actions, digest output, and workflow permissions.
- [GitHub Container Registry authentication](https://docs.github.com/en/packages/working-with-a-github-packages-registry/working-with-the-container-registry) — anonymous public pulls, classic PAT scopes, package access, and digest pulls.
- [GitHub Actions secure use](https://docs.github.com/en/actions/reference/security/secure-use) — least privilege and immutable full-length action-SHA guidance.

**Last verified: 2026-08-17.** Recheck these sources before relying on time-sensitive package commands, action pins, registry authentication rules, or provider behavior.
