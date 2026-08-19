# Website Launch Playbook

This playbook teaches a small, repeatable way to launch websites on a DigitalOcean virtual private server (VPS) while Cloudflare remains the registrar and authoritative DNS provider. It is written for a person learning the workflow and as the technical source of truth for an LLM companion. Commands are templates: read the explanation and expected result before running them.

## Contents

- [Use the playbook as a person or with an assistant](#use-the-playbook-as-a-person-or-with-an-assistant)
  - [Install the bundled skill](#install-the-bundled-skill)
- [What this workflow gives you](#what-this-workflow-gives-you)
- [Architecture at a glance](#architecture-at-a-glance)
- [Choose the deployment lane](#choose-the-deployment-lane)
- [Shared security model](#shared-security-model)
- [Values used throughout this guide](#values-used-throughout-this-guide)
- [Part I: Bootstrap a DigitalOcean VPS](#part-i-bootstrap-a-digitalocean-vps)
  - [1. Create the non-root operator with cloud-init](#1-create-the-non-root-operator-with-cloud-init)
  - [2. Attach the DigitalOcean Cloud Firewall](#2-attach-the-digitalocean-cloud-firewall)
  - [3. Verify non-root access](#3-verify-non-root-access)
  - [4. Install the host Caddy service](#4-install-the-host-caddy-service)
  - [5. Store the zone-scoped Cloudflare token](#5-store-the-zone-scoped-cloudflare-token)
  - [6. Install and verify rootless Podman](#6-install-and-verify-rootless-podman)
  - [7. Establish the per-site filesystem contract](#7-establish-the-per-site-filesystem-contract)
  - [8. Define the restricted deployment boundary](#8-define-the-restricted-deployment-boundary)
  - [Bootstrap acceptance boundary](#bootstrap-acceptance-boundary)
- [Part II: Launch a website](#part-ii-launch-a-website)
  - [Authoritative first-launch gates](#authoritative-first-launch-gates)
  - [1. Record repository and hosting evidence](#1-record-repository-and-hosting-evidence)
  - [2. Rehearse the build locally](#2-rehearse-the-build-locally)
  - [3. Prepare the restricted deployment interface](#3-prepare-the-restricted-deployment-interface)
  - [4. Static lane: install the Caddy server prerequisite](#4-static-lane-install-the-caddy-server-prerequisite)
  - [5. Static lane: build, stage, and atomically activate](#5-static-lane-build-stage-and-atomically-activate)
  - [6. Runtime lane: install Quadlet and Caddy server prerequisites](#6-runtime-lane-install-quadlet-and-caddy-server-prerequisites)
  - [7. Runtime lane: publish an immutable image, activate, and roll back](#7-runtime-lane-publish-an-immutable-image-activate-and-roll-back)
  - [8. Validate shared Caddy changes before reload](#8-validate-shared-caddy-changes-before-reload)
  - [9. Execute the common first-launch and DNS gates](#9-execute-the-common-first-launch-and-dns-gates)
- [Part III: Operate and maintain the platform](#part-iii-operate-and-maintain-the-platform)
  - [Routine release verification](#routine-release-verification)
  - [Capacity, logs, and retention](#capacity-logs-and-retention)
  - [Certificates, credentials, and patching](#certificates-credentials-and-patching)
  - [Backups and neighboring sites](#backups-and-neighboring-sites)
  - [Rollback drills and retirement](#rollback-drills-and-retirement)
- [Templates](#templates)
- [Troubleshooting](#troubleshooting)
- [Glossary](#glossary)
- [Primary references](#primary-references)

## Use the playbook as a person or with an assistant

This README is the technical source of truth for both deployment lanes. Choose the entry point that fits how you want to work:

- Read [`ADMIN-GUIDE.md`](ADMIN-GUIDE.md) for the step-by-step human administrator path: accounts, recovery, spending, credentials, VPS bootstrap, GitHub settings, DNS approval, acceptance, and retirement.
- Give [`LLM-WEBSITE-LAUNCH.md`](LLM-WEBSITE-LAUNCH.md) to ChatGPT or another assistant together with this README. It supplies the discovery, evidence, approval, and state-transition contract without requiring an installed skill.
- Install the bundled [`launch-website` Codex skill](skills/launch-website/SKILL.md) when you want the same workflow available by name. The repository remains authoritative; the skill is a concise operating layer over these documents.

The assistant workflow defaults to **advisory mode**: it can inspect, explain, and prepare, while the administrator performs external and privileged actions. **Gated mode** permits one specifically approved action at a time. **Strictly advisory mode** prevents the assistant from performing external or privileged mutations until the administrator explicitly changes modes. See the administrator guide before handling accounts or production.

### Install the bundled skill

The installer copies `SKILL.md`, its interface metadata, and **snapshots of this playbook and the administrator guide** into one skill directory, so the skill keeps working outside this repository.

Run on your computer:

```bash
scripts/install-skill.sh
```

Expected: the skill is written to `${CODEX_HOME:-$HOME/.codex}/skills/launch-website` with `references/WEBSITE-LAUNCH-PLAYBOOK.md`, `references/ADMIN-GUIDE.md`, and `references/SOURCE-DIGEST.txt` beside it, and the installer prints that exact destination. Pass `--target <skills-root>` to install elsewhere. Start a new Codex session before invoking `$launch-website`.

A plain run never overwrites: it refuses any existing destination, including a dangling symlink. Because the reference documents are **copies taken at install time**, an installed skill does not track later edits to this repository, so reinstall after changing either document.

Run on your computer to refresh an existing installation:

```bash
scripts/install-skill.sh --force
```

Expected: the installer reports `Replaced launch-website at: ...`. It stages and fully verifies the new copy against its sources *before* touching the existing one, moves the old installation aside rather than deleting it, and restores it if publication fails — so a failed reinstall leaves the working skill in place. `--force` still refuses to replace a symlink or any directory that does not contain an installed `launch-website` skill, which keeps a mistyped `--target` from deleting something else.

`references/SOURCE-DIGEST.txt` records where an installed copy came from: the source commit (suffixed `-dirty` when it was installed from a modified worktree, or `unknown` outside a Git checkout), the source repository path, and the SHA-256 of each installed file. Compare those digests against this repository to tell whether an installed skill is current without reading the documents.

Run on your computer:

```bash
cat "${CODEX_HOME:-$HOME/.codex}/skills/launch-website/references/SOURCE-DIGEST.txt"
```

Expected: a commit line and four digest lines. A digest that no longer matches this repository's file means the installed skill is stale; reinstall with `--force`.

Run on your computer:

```bash
bash tests/install-skill.sh
```

Expected: `PASS: installer behavior`. The suite exercises a clean install, the refusals above, forced replacement and its refusals, a failed publication with its restore, provenance-digest correctness, a publication race, both validation paths, and a missing-source repository, each in a temporary directory that it removes afterward. It touches no installed skill. This is also what the repository's own CI runs on every push and pull request.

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
3. Administrators SSH as `<ADMIN_USER>`, never as root. That account has passwordless sudo for deliberate operator work. Sites live under a **separate** unprivileged `<DEPLOY_USER>` that has no sudo at all, and automated deploys reach only that account through a restricted helper rather than a general shell. The credential exposed to automation therefore cannot become root even if the helper itself is defective.
4. Host Caddy is the only process listening publicly on ports 80 and 443. Runtime workloads listen on unused localhost ports.
5. Runtime workloads run as rootless Podman user services. Root inside a container is not host root, but images and mounts must still be treated as untrusted inputs.
6. Static releases are immutable directories named by full Git SHA. Runtime releases are immutable image digests, never mutable tags at activation time.
7. Secrets are not committed, copied into build artifacts, printed in command arguments, or embedded in the Caddyfile. Files containing secrets use the narrowest owner and mode that can work.

Security is shared across the workflow. A correct Caddyfile cannot compensate for a public container port, a broad Cloudflare token, routine root SSH, an arbitrary remote shell, or a second permissive firewall.

## Values used throughout this guide

Replace each angle-bracketed value deliberately. Keep the same value everywhere after selecting it.

| Placeholder | Meaning |
| --- | --- |
| `<DOMAIN>` | Registrable DNS zone and Cloudflare-token scope, such as `example.com`; it is not automatically the canonical site hostname |
| `<CANONICAL_HOST>` | Primary public hostname Caddy serves, such as `www.example.com` or `example.com` |
| `<APP_SLUG>` | Lowercase filesystem and service identifier |
| `<ADMIN_USER>` | Non-root operator account with sudo, created by cloud-init; the account humans SSH into |
| `<DEPLOY_USER>` | Unprivileged service account that owns the site, runs its rootless containers, and receives automated deploys; it has **no** sudo |
| `<VPS_IP>` | DigitalOcean public IPv4 address |
| `<VPS_IPV6>` | DigitalOcean public IPv6 address, required only when an `AAAA` record is published |
| `<VPS_SSH_HOST>` | Exact hostname or IP placed in `VPS_HOST` and the SSH `known_hosts` entry |
| `<GITHUB_REPOSITORY>` | `owner/repository` |
| `<BUILD_COMMAND>` | Reproducible production build command |
| `<BUILD_DIR>` | Static output directory, such as `dist` or `out` |
| `<PROJECT_TEST_COMMAND>` | Repository-proven test command |
| `<PROJECT_LINT_COMMAND>` | Repository-proven lint command |
| `<HOST_PORT>` | Unused loopback port on the VPS |
| `<CONTAINER_PORT>` | Port listened to inside the runtime image |
| `<HEALTH_PATH>` | Unauthenticated JSON liveness route, such as `/healthz`, that returns exact `status` and full `revision` fields |
| `<HEALTHCHECK_SCRIPT_PATH>` | Repository path of the committed, executable in-image health-check script |
| `<IMAGE_DIGEST>` | Published `sha256:` digest from the build job |
| `<SUPPORTED_RUNTIME_IMAGE>` | Supported fully qualified runtime base image |
| `<RUNTIME_IMAGE_DIGEST>` | Digest pin for that runtime base image |
| `<LOCKFILE_AND_PACKAGE_MANIFESTS>` | Manifest and committed lockfile paths copied before dependency installation |
| `<DETERMINISTIC_INSTALL_COMMAND>` | Lockfile-enforcing install command |
| `<RUNTIME_ARTIFACTS>` | Minimal built files and production dependencies copied into the final image |
| `<RUNTIME_EXECUTABLE>` | Final image's executable |
| `<RUNTIME_ARGUMENT>` | Application-specific argument passed to that executable |
| `<NON_ROOT_UID>` | Numeric non-root UID used inside the image |
| `<NON_ROOT_GID>` | Numeric non-root GID used inside the image |
| `<SSH_PUBLIC_KEY>` | Operator's complete public SSH key line used by cloud-init |
| `<DEPLOY_SSH_PUBLIC_KEY>` | Dedicated forced-command deploy public key line |
| `<DEPLOY_KEY_PATH>` | Trusted workstation path to the matching restricted private key |
| `<GHCR_USER>` | Account owning the pull-only classic PAT |
| `<GIT_SHA>` | Full 40-character Git commit SHA naming a static release |
| `<STATIC_ROLLBACK_RECORD>` | Server-owned filename containing the previous static SHA |
| `<KNOWN_ASSET_PATH>` | Recorded public asset path used for origin proof |
| `<UNKNOWN_PATH>` | Deliberately absent route used to verify 404 or SPA semantics |
| `<CLOUDFLARE_AUTHORITATIVE_NAMESERVER>` | One authoritative nameserver assigned to the zone |
| `<REVIEWED_SPACE_SEPARATED_HOSTNAMES>` | Explicit neighboring-host list for a trusted local probe loop |

`<SSH_PUBLIC_KEY>` is not a private key or token and must never be replaced with one. Other prose values, such as the operator's known source CIDR, are selected in provider controls rather than copied into commands.

Every shell command block has one execution label:

- `Run on your computer:` means a trusted local workstation.
- `Run in GitHub Actions:` means an automated workflow runner. No Actions commands are needed during the one-time bootstrap.
- `Run on the VPS as <ADMIN_USER>:` means an SSH session for the non-root human operator. Commands that need elevation include `sudo` explicitly.
- `Run on the VPS in the <DEPLOY_USER> service session:` means the unprivileged service session opened from that operator account as described in Part I, step 6. Nothing in such a block uses `sudo`, and nothing in it can.

Every command is followed by its expected result. Stop when the result differs; do not continue and hope a later step repairs it. Never paste a real token into a shell command, command argument, repository file, workflow log, or this guide.

## Part I: Bootstrap a DigitalOcean VPS

Complete this part once per VPS before launching either lane. Use a currently supported Ubuntu image so the distribution packages and systemd behavior described here are available. This part creates the operator, network boundary, host Caddy service, rootless Podman prerequisites, and per-site filesystem contract. It does not deploy a website or change DNS.

### 1. Create the non-root operator with cloud-init

DigitalOcean user data is consumed by cloud-init during the Droplet's first boot. Cloud-init performs this initial provisioning as root, which makes it the safe place to create both accounts and install the operator's public key **before the first SSH login**. User data cannot be changed after Droplet creation, so validate it first and retain a reviewed copy without private material.

Cloud-init creates two accounts with deliberately different powers. `<ADMIN_USER>` is the human operator: it carries the operator's public key and passwordless sudo. `<DEPLOY_USER>` owns the websites, runs their rootless containers, and is the only account automation ever reaches; it has no sudo, no password, and no authorized key yet — the restricted deploy key is added later, after its forced command has been tested. Keeping these apart is what stops a defective deploy helper from becoming a root compromise.

Save the following as `cloud-init.yaml`, replace `<ADMIN_USER>`, `<DEPLOY_USER>`, and `<SSH_PUBLIC_KEY>`, and do not provision while any marker remains. The public key normally begins with an SSH key type and ends with an optional comment; never put the corresponding private key here.

Run on your computer:

```yaml
#cloud-config
users:
  - default
  - name: <ADMIN_USER>
    groups:
      - sudo
    shell: /bin/bash
    sudo: ALL=(ALL) NOPASSWD:ALL
    lock_passwd: true
    ssh_authorized_keys:
      - <SSH_PUBLIC_KEY>
  - name: <DEPLOY_USER>
    shell: /bin/bash
    sudo: false
    lock_passwd: true
ssh_pwauth: false
disable_root: true
```

Expected: a local cloud-config containing one non-root operator with sudo and one public key, one unprivileged service account with neither sudo nor any key, password login disabled, and direct root SSH disabled. YAML indentation is spaces, not tabs. `<DEPLOY_USER>` keeps a real shell because the restricted forced command in step 8 is executed through it; `sudo: false` and the absent `groups` entry are what make it unprivileged.

The first list entry, `- default`, is not decoration: it preserves the distribution's own default account, which on an Ubuntu Droplet is `ubuntu` and which DigitalOcean populates with the SSH keys selected in the Droplet creation panel and with sudo rights. `<DEPLOY_USER>` is therefore not necessarily the only administrator this Droplet boots with. Keeping `- default` is the safer choice — removing it changes a first-boot path you cannot re-run — but the account it creates is unreviewed until you look at it. Step 3 enumerates every account that boots with login access so the result is a recorded decision rather than a surprise.

Validate the YAML with cloud-init's schema checker in a trusted Linux environment that has `cloud-init` installed. Validation checks structure, not whether the chosen username or key belongs to the intended person.

Run on your computer:

```bash
cloud-init schema --config-file cloud-init.yaml
```

Expected: `Valid cloud-config: cloud-init.yaml` (or an equivalent successful message) and exit status 0. Treat any warning or error as a stop; repair and revalidate before provisioning.

In DigitalOcean's Droplet creation flow, choose the reviewed supported Ubuntu image, paste the validated file into **User data**, and create the Droplet. Record its public IPv4 address as `<VPS_IP>`. Do not enable password authentication or begin routine root SSH use.

**Why this matters:** creating the operator at first boot avoids a period where the only normal management path is direct root SSH.

### 2. Attach the DigitalOcean Cloud Firewall

Attach one reviewed Cloud Firewall to the Droplet with these rules. SSH administration and CI deployment are separate ingress decisions even though both use TCP 22.

| Direction | Protocol and port | Source or destination | Purpose |
| --- | --- | --- | --- |
| Inbound | TCP 22 | Operator's known source CIDR when practical | SSH administration |
| Inbound | TCP 22 | The selected, explicitly reviewed CI source below | Restricted forced-command deploys only |
| Inbound | TCP 80 | All IPv4 and IPv6 | HTTP and ACME redirect/challenge traffic to Caddy |
| Inbound | TCP 443 | All IPv4 and IPv6 | Public HTTPS to Caddy |
| Outbound | All required traffic | All destinations | OS updates, ACME, GitHub, and GHCR |

DigitalOcean Cloud Firewalls deny traffic that no rule permits. When outbound rules are present, keep the traffic needed for updates, ACME, GitHub, and GHCR allowed; the simple baseline is to leave outbound traffic allowed. Restrict administrative SSH to the operator's stable public address as a single-address CIDR when practical. If the address changes frequently, choose and document an access strategy rather than locking yourself out.

Choose exactly one CI SSH-ingress model and record it with the firewall review:

- **Fixed-egress runner:** use a managed runner whose documented stable egress address is controlled by the operator, allowlist only that address at DigitalOcean, and verify the observed source during a restricted deploy. This is the preferred model when available.
- **Governed self-hosted/private path:** use a separately administered runner or private access path with patching, isolation, credential, and egress controls appropriate for production access. Do not place an Actions runner in the website container or give it the unrestricted operator key.
- **Reviewed public-SSH exception:** permit TCP 22 from `0.0.0.0/0` and `::/0` only after confirming direct root login, password authentication, and keyboard-interactive authentication are disabled and the CI key is bound to the per-site forced command. This is an explicit public exposure exception, not an allowlist.

The copyable `ubuntu-latest` deploy jobs in Part II select the third model and require the repository variable `CI_SSH_INGRESS_MODE=reviewed-public-forced-command`. Standard GitHub-hosted runner egress changes over time, and GitHub's published address ranges are too broad and dynamic to treat as a safe DigitalOcean allowlist. If public SSH is not approved, do not run those jobs unchanged: adapt each SSH-capable job's `runs-on` value to a fixed-egress or governed private runner, allowlist its exact source, and change the reviewed mode assertion with it.

Cloud Firewall rules are **additive**. If two firewalls are attached, traffic permitted by either is permitted overall; a second permissive firewall can therefore defeat the intended SSH restriction. Review every firewall attached directly or by tag.

No site container or application port belongs in the public firewall. Caddy is the only public HTTP/TLS listener.

### 3. Verify non-root access

Wait for cloud-init to finish, then test the exact account and non-interactive sudo behavior from the workstation.

Run on your computer:

```bash
ssh <ADMIN_USER>@<VPS_IP> 'id && sudo -n true'
```

Expected: `id` reports a numeric UID other than 0, and the command exits 0 without asking for a sudo password. If it fails, use the DigitalOcean recovery console to inspect cloud-init logs and repair provisioning. Do not turn routine root SSH into the workaround.

Now enumerate every account that can actually log in, because the cloud-config in step 1 is not the only thing that placed keys on this host. Public keys are not secrets, so this output is safe to review and record.

Run on the VPS as <ADMIN_USER>:

```bash
awk -F: '$3 >= 1000 && $1 != "nobody" { print $1 }' /etc/passwd
sudo find /home /root -maxdepth 3 -name authorized_keys -exec ls -l {} +
sudo grep -rn '' /etc/sudoers.d/
```

Expected: the first command lists the interactive accounts, which normally means `<ADMIN_USER>`, `<DEPLOY_USER>`, and the distribution default account preserved by `- default`. The second lists every `authorized_keys` file with its owner and mode; each one is a way into this host. The third prints the sudo grants cloud-init created, and prints nothing if the directory is empty.

Decide and record one outcome for every account other than `<ADMIN_USER>` that holds keys or sudo rights: keep it deliberately as a named recovery path, or remove its `authorized_keys` entries. An account you did not intend to grant is a second administrator with the same reach as the first, and the restricted deploy boundary later in this part does not constrain it.

Then prove the service account is actually unprivileged. This is the assertion the whole deployment boundary rests on, so test it rather than assuming cloud-init did what the file said.

Run on the VPS as <ADMIN_USER>:

```bash
id <DEPLOY_USER>
sudo -l -U <DEPLOY_USER>
```

Expected: `<DEPLOY_USER>` exists, is not in the `sudo` or `admin` group, and `sudo -l -U` reports that it may not run sudo commands on this host. If it can, stop and remove the grant before any deploy credential exists; a deploy key attached to a sudo-capable account defeats the restricted helper no matter how careful the helper is.

### 4. Install the host Caddy service

Use Caddy's official stable Debian/Ubuntu package first. It installs the maintained systemd service files, service account, configuration location, and standard binary.

Run on the VPS as <ADMIN_USER>:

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

The standard Caddy binary contains only standard modules. The Cloudflare DNS provider is **not** included. Use Caddy's official [download page](https://caddyserver.com/download) to obtain a Linux binary with only `github.com/caddy-dns/cloudflare` added, or build the same selection with the official `xcaddy` procedure. Match the VPS architecture and do not add unrelated modules. Place the resulting binary as `./caddy` in `<ADMIN_USER>`'s VPS home directory, then use Caddy's official Debian/Ubuntu custom-build support procedure so package service files remain authoritative.

Run on the VPS as <ADMIN_USER>:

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

Run on the VPS as <ADMIN_USER>:

```bash
caddy list-modules | grep '^dns.providers.cloudflare$'
```

Expected: exactly `dns.providers.cloudflare`. Zero lines means the active binary lacks the required module; inspect the selected `update-alternatives` entry and the custom build before continuing. The download or build selection is the separate check that no unrelated modules were added.

### 5. Store the zone-scoped Cloudflare token

Create one Cloudflare API token for Caddy. Start from the **Edit Zone DNS** template, add `Zone.Zone:Read` if it is not already present, keep `Zone.DNS:Edit`, and restrict zone resources to the one `<DOMAIN>` zone. Do not use a Global API Key or grant access to all zones.

Create an empty root-owned environment file and open it with an editor that does not put its contents in the shell history.

Run on the VPS as <ADMIN_USER>:

```bash
sudo install -o root -g root -m 600 /dev/null /etc/caddy/caddy.env
sudoedit /etc/caddy/caddy.env
```

Expected: `/etc/caddy/caddy.env` remains owned by root with mode `600`. In the editor, create one assignment whose key is `CF_API_TOKEN` and paste the token after the equals sign. Never echo the token, pass it as a command argument, or commit the file.

Tell the packaged Caddy service to receive that file through systemd. Open its drop-in editor:

Run on the VPS as <ADMIN_USER>:

```bash
sudo systemctl edit caddy
```

Expected: a systemd drop-in editor opens. Add these two lines, save, and exit:

Run on the VPS as <ADMIN_USER>:

```ini
[Service]
EnvironmentFile=/etc/caddy/caddy.env
```

Expected: the drop-in contains only the environment-file declaration; the token itself is not present.

Reload systemd and restart Caddy after the Caddyfile has been configured for a site.

Run on the VPS as <ADMIN_USER>:

```bash
sudo systemctl daemon-reload
sudo systemctl restart caddy
```

Expected: Caddy restarts without printing the token. Its Caddyfile refers to the value only as `{env.CF_API_TOKEN}`, for example inside the Cloudflare DNS provider configuration; it never contains the token itself.

**Why this matters:** a zone-scoped token limits a Caddy credential leak to the DNS records it actually needs, while systemd can read the root-owned environment file and pass the value to the less-privileged service.

### 6. Install and verify rootless Podman

Install Podman from the supported Ubuntu packages. Do not run the site container as a root system service.

The runtime lane is built on Quadlet, which does not exist in every supported Ubuntu release. Quadlet requires **Podman 4.4 or newer**, and this playbook's unit additionally uses `Pull=`, `HealthOnFailure=`, and `Tmpfs=`, each of which has its own version floor. Ubuntu 22.04 LTS is still a supported release but ships Podman 3.4, where Quadlet is absent entirely and the runtime lane cannot work at all. Record the installed version as a bootstrap fact and check every key used in step 6 of Part II against `podman-systemd.unit(5)` **for that version** before writing the unit. Do not discover a missing key by debugging a service that was never generated.

Run on the VPS as <ADMIN_USER>:

```bash
sudo apt update
sudo apt install -y podman jq
podman --version
man 5 podman-systemd.unit | grep -c .
```

Expected: `podman` and the `jq` JSON parser install successfully from the configured Ubuntu repositories; `podman --version` reports 4.4 or newer and is recorded in the launch evidence; and the Quadlet manual page exists on the host, which is the version-accurate reference for every key this playbook uses. If the version is older, stop: choose a supported Ubuntu release that carries a new enough Podman rather than hand-writing systemd units. The server-side deploy helper uses `jq` for exact runtime health-field validation rather than substring matching.

Rootless Podman also requires subordinate UID and GID ranges for `<DEPLOY_USER>` and the mapping helpers that apply those ranges. Verify all four prerequisites before creating any container state.

Run on the VPS as <ADMIN_USER>:

```bash
grep -E '^<DEPLOY_USER>:[0-9]+:[1-9][0-9]*$' /etc/subuid
grep -E '^<DEPLOY_USER>:[0-9]+:[1-9][0-9]*$' /etc/subgid
command -v newuidmap
command -v newgidmap
```

Expected: each `grep` prints at least one well-formed range for `<DEPLOY_USER>`, and each `command -v` prints the executable path for its mapping helper. If either range is absent, stop: an administrator must first audit all existing subordinate ranges and assign unique, non-overlapping UID and GID ranges with `usermod --add-subuids` and `usermod --add-subgids`. Do not copy numeric ranges from another user or an example. If either helper is absent, install Ubuntu's supported `uidmap` package and repeat all four checks. If mappings are changed after the user has already created Podman state, stop its containers and run `podman system migrate` as `<DEPLOY_USER>` before resuming, as directed by Podman's rootless setup documentation.

Rootless Podman services need a user systemd manager that remains available without a login session, because `<DEPLOY_USER>` never has one. Enabling linger is an approved one-time sudo action performed by the operator for this specific service account; it does not make containers rootful and grants the service account nothing.

Run on the VPS as <ADMIN_USER>:

```bash
sudo loginctl enable-linger <DEPLOY_USER>
loginctl show-user <DEPLOY_USER> --property=Linger
```

Expected: `Linger=yes`.

#### Open the service session

The remaining container work belongs to `<DEPLOY_USER>`, which has no password and is never an SSH destination for a human. Enter it from the operator account instead. Linger is what makes this possible without a login: it keeps `/run/user/<uid>` and the user systemd manager alive, and `XDG_RUNTIME_DIR` is how a non-login session finds them. Without that variable, every `systemctl --user` and `podman` command reports “Failed to connect to bus” even though the manager is running.

Run on the VPS as <ADMIN_USER>:

```bash
sudo -iu <DEPLOY_USER>
export XDG_RUNTIME_DIR=/run/user/$(id -u)
```

Expected: the prompt now belongs to `<DEPLOY_USER>`, `id -un` reports that account, and `sudo` is unavailable in it. Every block labelled `Run on the VPS in the <DEPLOY_USER> service session:` assumes exactly this session. Append the `export` line to the service account's `~/.bashrc` if you would rather not repeat it; the value is derived, not secret. Leave the session with `exit`.

Check the remaining runtime prerequisites in that session.

Run on the VPS in the <DEPLOY_USER> service session:

```bash
podman info --format '{{.Host.CgroupsVersion}}'
systemctl --user status
```

Expected: the first command prints `v2`; the second connects to a working user systemd manager and reports its state rather than “Failed to connect to bus.” Stop if either prerequisite is missing. Podman is being exercised here as the account that will actually run the site, which is the only context whose success means anything.

### 7. Establish the per-site filesystem contract

Each site lives under one server-side allowlisted application directory, owned by `<DEPLOY_USER>` and created in its service session. The operator account owns none of it; it reaches these paths through `sudo` or the service session, and the deploy helper reaches them as the account that owns them.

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

Automation must not receive a generic remote shell. A server-owned deploy helper is the only deployment entrypoint and implements a small command grammar. It is owned by root, is not writable by `<DEPLOY_USER>`, and acts only within that account's own site directories — so the account automation authenticates as cannot rewrite the program that constrains it. Its required behavior is:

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

- `<ADMIN_USER>` logs in with a public key, has UID other than 0, and passes `sudo -n true`.
- `<DEPLOY_USER>` exists as a separate account, is absent from every sudo group, is refused by `sudo -l -U`, and owns its own site directories.
- The intended Cloud Firewall is attached, operator and CI SSH scopes are separately reviewed, the chosen CI path matches the workflow runner, ports 80 and 443 are public, required outbound traffic is allowed, and no additive firewall defeats the restriction.
- The active Caddy binary contains exactly the required Cloudflare DNS provider module, and Caddy remains the sole public HTTP/TLS listener.
- The Cloudflare token is scoped to one zone with `Zone.Zone:Read` and `Zone.DNS:Edit`, stored outside configuration and repositories in a root-owned mode-`600` environment file.
- `<DEPLOY_USER>` has unique subordinate ranges in both `/etc/subuid` and `/etc/subgid`, both `newuidmap` and `newgidmap` are available, Podman is 4.4 or newer with its version recorded, Podman reports cgroup v2 in the service session, and the account has a working lingering systemd manager.
- Every account with UID 1000 or above has been enumerated, and each one holding an `authorized_keys` entry or sudo grant is either intended and recorded or has had its access removed.
- The per-site layout and restricted helper contract are understood before deploy credentials are created.

These checks prove bootstrap readiness, not website readiness. No DNS record, site configuration, artifact upload, container activation, production request, or rollback has been completed yet.

## Part II: Launch a website

Preparation, server deployment, origin proof, DNS cutover, observation, and human acceptance are separate gates in that order; rollback remains available across the post-activation gates. Passing one does not authorize the next. Complete the discovery record first, select one lane from repository evidence, and stop whenever a production value or rollback target is unknown.

### Authoritative first-launch gates

This is the one authoritative first-launch sequence. Begin with Gate 1 here before running either lane's server steps. Lane sections map their work into Gates 2 and 3; they do not start or reorder the common sequence.

1. **Gate 1 — authority-preserving preparation:** record and test the old host and DNS rollback target, enumerating every `A` and `AAAA` record published for each hostname in scope; copy all required old-target records into Cloudflare; under explicit approval establish Cloudflare as registrar and authoritative DNS; and confirm authoritative answers still preserve the old target. Only after that proof may Caddy be validated/reloaded for DNS-01. Rehearse the application and prepare the static build inputs or publish the runtime image during this gate, but do not mutate or activate the server.
2. **Gate 2 — lane/server preparation, certificate, staging, and activation:** install the selected static Caddy site and file access, or the digest-specific rootless Quadlet and runtime Caddy site. Back up Caddy, validate it with `/etc/caddy/caddy.env`, reload it, and confirm DNS-01 produced the intended hostname certificate while public origin records still point to the old host. Only then stage the exact static SHA or runtime digest and invoke the separate `activate` verb. Pass filesystem or Podman health and localhost checks. Gate 2 does not authorize an origin-record change.
3. **Gate 3 — pinned origin proof:** probe the new VPS by hostname with `curl --resolve` for every request, once per address family the cutover will publish. Do not follow redirects. Pin and inspect canonical HTTP and, when configured, both HTTP and HTTPS for the optional redirect hostname; only then probe the separately pinned canonical HTTPS destination. Prove static routes/assets/TLS/unknown-path behavior or parse runtime JSON for exact `status` and full `revision` equality.
4. **Gate 4 — DNS cutover:** after explicit approval and successful Gate 3, change every reviewed DNS-only origin record for the hostname — both the `A` and the `AAAA` record when both are published — to the new VPS, and no other record. Changing one address family and leaving the other is a partial cutover that sends an unpredictable share of visitors to the old host over a certificate and release nobody proved.
5. **Gate 5 — observation:** compare authoritative, fresh recursive, and possibly stale resolver answers; monitor both hosts; and retain the old host for the chosen window.
6. **Gate 6 — human acceptance:** the owner checks representative production behavior after observation. Automated probes do not substitute for acceptance.

Rollback is available across the post-activation gates. Before cutover, restore the application target if Gate 3 fails. After cutover, restore the recorded DNS target as well and keep the old host serving while caches converge.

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
| Health path, exact JSON `status`/`revision` contract, and `jq` availability | Defines runtime readiness and exact release evidence at every probe layer |
| Registrable domain, canonical hostname, optional redirect hostname, and current DNS target | Separates token scope, TLS/site routing, redirects, and cutover |
| Every published address record — `A` **and** `AAAA` — for the canonical and any redirect hostname | A hostname answers on both address families independently; an unreviewed `AAAA` keeps part of the audience on the old host after cutover |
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

The chosen lockfile must be committed. Run the project's tests and lint before its build, confirm that `<BUILD_DIR>` exists and contains the expected routes, and review unexpectedly large assets. Opening `index.html` directly is not equivalent because browser URL and asset behavior differ under `file://`.

Run on your computer:

```bash
git status --short --branch
git ls-files '*lock*'
<PROJECT_TEST_COMMAND>
<PROJECT_LINT_COMMAND>
<BUILD_COMMAND>
test -d <BUILD_DIR>
find <BUILD_DIR> -type f -print | sort
du -ah <BUILD_DIR> | sort -h | tail -n 20
```

Expected: the intended branch and worktree state are understood; one committed lockfile matches the install command; tests, lint, and build exit 0; the output contains every expected route and asset; and large files are explained. The `find` form is portable across BSD/macOS and GNU systems and intentionally lists the complete artifact.

For a quick asset and basic HTTP check only, Python's simple server is acceptable. It does **not** emulate Caddy's extensionless lookup, directory-index order, or SPA fallback, so it cannot prove direct deep-link or unknown-path behavior.

Run on your computer:

```bash
python3 -m http.server 4173 --directory <BUILD_DIR>
```

Expected: `http://127.0.0.1:4173` serves recorded files and assets over HTTP. Stop it with Control-C. Do not count this basic check as lane-aware routing acceptance.

For the required routing rehearsal, install a reviewed local Caddy binary and save exactly one of these two no-TLS configurations as `Caddyfile.rehearsal`. Use this multi-page/static-export version for real-file, extensionless, and directory-index lookup:

Run on your computer:

```caddyfile
:4173 {
	root * <BUILD_DIR>
	try_files {path} {path}.html {path}/index.html
	file_server
}
```

Expected: the rehearsal configuration contains the same lookup order as the production multi-page subtype and no SPA fallback.

Or use this client-routed SPA version:

Run on your computer:

```caddyfile
:4173 {
	root * <BUILD_DIR>
	try_files {path} /index.html
	file_server
}
```

Expected: the rehearsal configuration contains the same `index.html` fallback as the production SPA subtype.

Validate and run the selected subtype, then check every recorded route, direct deep link, asset, and intended unknown path.

Run on your computer:

```bash
caddy validate --config Caddyfile.rehearsal --adapter caddyfile
caddy run --config Caddyfile.rehearsal --adapter caddyfile
```

Expected: validation exits 0; `http://127.0.0.1:4173` matches the selected subtype's production routing semantics; and the recorded route, asset, and unknown-path results match the launch record. Stop Caddy with Control-C.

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

This line belongs in `/home/<DEPLOY_USER>/.ssh/authorized_keys` — the unprivileged service account — and never in the operator account's file. That placement is half of the boundary: the forced command limits *what* the key can ask for, and the account it lives in limits *what the answer can reach*. A deploy key in `<ADMIN_USER>`'s `authorized_keys` would inherit passwordless sudo no matter how strict the helper is.

Run on the VPS as <ADMIN_USER>:

```text
restrict,command="/usr/local/libexec/site-deploy-gate" <DEPLOY_SSH_PUBLIC_KEY>
```

Expected: the dedicated public key is on exactly one reviewed line; authenticating with its private key can invoke only `stage`, `activate`, or `rollback` for the allowlisted `<APP_SLUG>` and cannot open a shell, select a path, forward a port, or run an extra flag. Do not add `${{ secrets.DEPLOY_SSH_KEY }}` until negative tests prove those rejections.

The repository intentionally does not ship a universal helper. A generic helper that trusts a client path, interpolates an argument into a shell command, or grants `rsync`, `scp`, or arbitrary SSH access would violate the deployment boundary even if the workflow around it looked restricted.

Acquire the SSH host key through a trusted out-of-band path before creating `VPS_SSH_HOST_KEY`. From the DigitalOcean web console—not an unverified network SSH session—inspect the server's active Ed25519 public host key and fingerprint. Replace `<VPS_SSH_HOST>` with the exact value later stored in `VPS_HOST`.

Run on the VPS as <ADMIN_USER> through the DigitalOcean console:

```bash
sudo ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub
sudo awk '{print "<VPS_SSH_HOST> " $1 " " $2}' /etc/ssh/ssh_host_ed25519_key.pub
```

Expected: the first line shows the console-observed Ed25519 fingerprint, and the second prints one `known_hosts`-compatible line beginning with the exact SSH destination. Store that complete second line as the reviewed `VPS_SSH_HOST_KEY` repository variable and record the fingerprint with the launch evidence. Never trust `ssh-keyscan` alone: it reports the key presented on the current network path without authenticating that key. If a scan is used for transport convenience, compare its fingerprint to the console-observed fingerprint before use.

Before enabling the reference workflows' public-SSH exception, verify the effective SSH daemon controls from the console after the forced-command key has passed its positive and negative tests.

Run on the VPS as <ADMIN_USER> through the DigitalOcean console:

```bash
sudo sshd -T | grep -E '^(permitrootlogin no|passwordauthentication no|kbdinteractiveauthentication no|pubkeyauthentication yes)$'
```

Expected: all four effective settings are printed exactly once: root login, password authentication, and keyboard-interactive authentication are `no`, while public-key authentication is `yes`. If any line is absent or differs, keep the public firewall exception closed, harden and validate the SSH daemon through the console, and rerun the forced-command tests before review.

### 4. Static lane: install the Caddy server prerequisite

Enter this Gate 2 section only after common Gate 1 has established Cloudflare authority, authoritative answers still preserve the old target, and rollback readiness is recorded. Complete this section before the first static artifact is staged or activated. Grant the `caddy` service only traversal and read access to this site's active path using a reviewed group or ACL; the deploy helper must preserve those permissions while denying Caddy write access.

Use the multi-page/static-export variant when the build contains one HTML file per route or Next.js export output. Extensionless and directory-index lookups are allowed, but an unknown route remains a genuine HTTP 404.

Run on the VPS as <ADMIN_USER>:

```caddyfile
<CANONICAL_HOST> {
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

Run on the VPS as <ADMIN_USER>:

```caddyfile
<CANONICAL_HOST> {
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

Add the selected site block to `/etc/caddy/Caddyfile`, then complete step 8's environment-aware validation and reload. Confirm Caddy obtained the hostname certificate through DNS-01 while authoritative origin records still preserve the old target. A missing `current` target may return 404 until activation; that does not weaken the certificate prerequisite. Do not enter step 5 until the server configuration, validation, reload, and certificate proof are complete.

### 5. Static lane: build, stage, and atomically activate

The static helper treats a full Git SHA as the release identity. `stage` verifies the archive name and embedded `MANIFEST.git-sha`, rejects unsafe members, extracts into a new `releases/<GIT_SHA>/` directory on the same filesystem as `current`, and never overwrites an existing release with different content. `activate` records the old target in `rollback/`, creates a temporary relative symlink, and renames that symlink over `current` atomically. As the final part of that same allowed `activate` verb, it removes every release except the new current and its recorded rollback target, then reports the exact new active SHA. The exact approval for `activate` therefore includes this bounded, named pruning transition: the first activation retains one release, and every later successful activation retains exactly two. It does not authorize any manual deletion or broad pruning. Bounded activation pruning does not wait for public acceptance because the one rollback target remains available throughout origin proof and observation.

**Static mapping into the authoritative gates:** common Gate 1 is already complete before step 4. In Gate 2, finish static Caddy/file permissions, validate and reload with the Caddy env file, confirm the DNS-01 certificate, build the SHA-named artifact, `stage` it without changing `current`, then separately `activate` it and retain the rollback target. In Gate 3, prove the new origin with the workflow's pinned, no-follow redirect check and separately pinned canonical HTTPS checks. Continue to common Gate 4 in step 9 only after Gate 3 passes; this lane never starts the common sequence itself. Normal-DNS workflow checks are not Gate 3 origin proof.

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

permissions: {}

concurrency:
  group: production-static-${{ github.repository }}
  cancel-in-progress: false

jobs:
  build:
    if: >-
      github.event_name == 'push' ||
      (github.event_name == 'workflow_dispatch' && inputs.confirm == 'DEPLOY')
    runs-on: ubuntu-latest
    permissions:
      contents: read
    outputs:
      release_sha: ${{ steps.archive.outputs.release_sha }}
      archive: ${{ steps.archive.outputs.archive }}
      archive_sha256: ${{ steps.archive.outputs.archive_sha256 }}
    env:
      RELEASE_SHA: ${{ github.event_name == 'push' && github.sha || inputs.revision }}
      APP_SLUG: ${{ vars.APP_SLUG }}
      BUILD_DIR: ${{ vars.STATIC_BUILD_DIR }}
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
        id: archive
        shell: bash
        run: |
          set -euo pipefail
          install -d release
          cp -a "$BUILD_DIR"/. release/
          printf '%s\n' "$RELEASE_SHA" > release/MANIFEST.git-sha
          ARCHIVE="${APP_SLUG}-${RELEASE_SHA}.tar.gz"
          tar --sort=name --mtime='UTC 1970-01-01' --owner=0 --group=0 --numeric-owner -czf "$ARCHIVE" -C release .
          {
            printf 'release_sha=%s\n' "$RELEASE_SHA"
            printf 'archive=%s\n' "$ARCHIVE"
            printf 'archive_sha256=%s\n' "$(sha256sum "$ARCHIVE" | cut -d ' ' -f 1)"
          } >> "$GITHUB_OUTPUT"

      - name: Hand the sealed artifact to the deployment job
        uses: actions/upload-artifact@043fb46d1a93c77aae656e7c1c64a875d1fc6a0a # v7.0.1
        with:
          name: static-release-${{ steps.archive.outputs.release_sha }}
          path: ${{ steps.archive.outputs.archive }}
          if-no-files-found: error
          retention-days: 7

  deploy:
    needs: build
    runs-on: ubuntu-latest
    environment: production
    permissions: {}
    env:
      RELEASE_SHA: ${{ needs.build.outputs.release_sha }}
      ARCHIVE: ${{ needs.build.outputs.archive }}
      ARCHIVE_SHA256: ${{ needs.build.outputs.archive_sha256 }}
      APP_SLUG: ${{ vars.APP_SLUG }}
      CANONICAL_HOST: ${{ vars.CANONICAL_HOST }}
      REGISTRABLE_DOMAIN: ${{ vars.REGISTRABLE_DOMAIN }}
      REDIRECT_HOST: ${{ vars.REDIRECT_HOST }}
      CI_SSH_INGRESS_MODE: ${{ vars.CI_SSH_INGRESS_MODE }}
      VPS_ORIGIN_IP: ${{ vars.VPS_ORIGIN_IP }}
      VPS_ORIGIN_IPV6: ${{ vars.VPS_ORIGIN_IPV6 }}
      VPS_HOST: ${{ vars.VPS_HOST }}
      VPS_USER: ${{ vars.VPS_USER }}
      SMOKE_ASSET_PATH: ${{ vars.SMOKE_ASSET_PATH }}
      EXPECTED_UNKNOWN_STATUS: ${{ vars.EXPECTED_UNKNOWN_STATUS }}
    steps:
      - name: Retrieve the exact artifact the build job sealed
        uses: actions/download-artifact@3e5f45b2cfb9172054b4087a40e8e0b5a5461e7c # v8.0.1
        with:
          name: static-release-${{ needs.build.outputs.release_sha }}

      - name: Validate the deployment boundary and artifact identity
        shell: bash
        run: |
          set -euo pipefail
          [[ "$RELEASE_SHA" =~ ^[0-9a-f]{40}$ ]]
          [[ "$APP_SLUG" =~ ^[a-z0-9][a-z0-9-]*$ ]]
          test "$ARCHIVE" = "${APP_SLUG}-${RELEASE_SHA}.tar.gz"
          printf '%s  %s\n' "$ARCHIVE_SHA256" "$ARCHIVE" | sha256sum --check --strict
          test "$CI_SSH_INGRESS_MODE" = "reviewed-public-forced-command"
          if [[ -n "$REDIRECT_HOST" ]]; then
            test "$REDIRECT_HOST" != "$CANONICAL_HOST"
            test "$REDIRECT_HOST" = "$REGISTRABLE_DOMAIN"
          fi

      - name: Configure the restricted SSH identity
        shell: bash
        env:
          DEPLOY_SSH_KEY: ${{ secrets.DEPLOY_SSH_KEY }}
          VPS_SSH_HOST_KEY: ${{ vars.VPS_SSH_HOST_KEY }}
        run: |
          set -euo pipefail
          [[ "$VPS_SSH_HOST_KEY" == "$VPS_HOST ssh-ed25519 "* ]]
          install -d -m 700 ~/.ssh
          install -m 600 /dev/null ~/.ssh/deploy_key
          printf '%s\n' "$DEPLOY_SSH_KEY" > ~/.ssh/deploy_key
          printf '%s\n' "$VPS_SSH_HOST_KEY" > ~/.ssh/known_hosts
          chmod 600 ~/.ssh/known_hosts
          ssh-keygen -F "$VPS_HOST" -f ~/.ssh/known_hosts >/dev/null

      - name: Stage through the forced command without activation
        shell: bash
        run: |
          set -euo pipefail
          SSH=(ssh -i ~/.ssh/deploy_key -o IdentitiesOnly=yes -o StrictHostKeyChecking=yes -o BatchMode=yes)
          "${SSH[@]}" "$VPS_USER@$VPS_HOST" stage "$APP_SLUG" "$RELEASE_SHA" < "$ARCHIVE"

      - name: Activate the staged release separately
        shell: bash
        run: |
          set -euo pipefail
          SSH=(ssh -i ~/.ssh/deploy_key -o IdentitiesOnly=yes -o StrictHostKeyChecking=yes -o BatchMode=yes)
          active=$("${SSH[@]}" "$VPS_USER@$VPS_HOST" activate "$APP_SLUG" "$RELEASE_SHA")
          grep -F "active_revision=$RELEASE_SHA" <<<"$active"

      - name: Prove the origin directly before DNS cutover
        shell: bash
        run: |
          set -euo pipefail
          prove_canonical_https() {
            local pin=$1
            curl --fail --silent --show-error --resolve "$CANONICAL_HOST:443:$pin" "https://$CANONICAL_HOST/" >/dev/null
            curl --fail --silent --show-error --head --resolve "$CANONICAL_HOST:443:$pin" "https://$CANONICAL_HOST$SMOKE_ASSET_PATH" >/dev/null
            curl --fail --silent --show-error --proto '=https' --tlsv1.2 --resolve "$CANONICAL_HOST:443:$pin" "https://$CANONICAL_HOST/" >/dev/null
            local unknown
            unknown=$(curl --silent --output /dev/null --write-out '%{http_code}' --resolve "$CANONICAL_HOST:443:$pin" "https://$CANONICAL_HOST/__deployment-missing-$RELEASE_SHA")
            test "$unknown" = "$EXPECTED_UNKNOWN_STATUS"
          }
          if [[ -n "$REDIRECT_HOST" ]]; then
            redirect_http_headers=$(curl --silent --show-error --head --resolve "$REDIRECT_HOST:80:$VPS_ORIGIN_IP" "http://$REDIRECT_HOST/")
            grep -Eq '^HTTP/[0-9.]+ (301|308) ' <<<"$redirect_http_headers"
            grep -Fqi "location: https://$REDIRECT_HOST/" <<<"$redirect_http_headers"
            redirect_https_headers=$(curl --silent --show-error --head --resolve "$REDIRECT_HOST:443:$VPS_ORIGIN_IP" "https://$REDIRECT_HOST/")
            grep -Eq '^HTTP/[0-9.]+ (301|308) ' <<<"$redirect_https_headers"
            grep -Fqi "location: https://$CANONICAL_HOST/" <<<"$redirect_https_headers"
          fi
          redirect_headers=$(curl --silent --show-error --head --resolve "$CANONICAL_HOST:80:$VPS_ORIGIN_IP" "http://$CANONICAL_HOST/")
          grep -Eq '^HTTP/[0-9.]+ (301|308) ' <<<"$redirect_headers"
          grep -Fqi "location: https://$CANONICAL_HOST/" <<<"$redirect_headers"
          prove_canonical_https "$VPS_ORIGIN_IP"
          if [[ -n "$VPS_ORIGIN_IPV6" ]]; then
            prove_canonical_https "[$VPS_ORIGIN_IPV6]"
          fi

      - name: Routine normal-DNS verification after cutover only
        if: vars.DNS_CUTOVER_COMPLETE == 'true'
        shell: bash
        run: |
          set -euo pipefail
          curl --fail --silent --show-error --location "https://$CANONICAL_HOST/" >/dev/null
          curl --fail --silent --show-error --head "https://$CANONICAL_HOST$SMOKE_ASSET_PATH" >/dev/null
          unknown=$(curl --silent --output /dev/null --write-out '%{http_code}' "https://$CANONICAL_HOST/__deployment-missing-$RELEASE_SHA")
          test "$unknown" = "$EXPECTED_UNKNOWN_STATUS"
```

Expected: checks run before the build; the archive name and manifest both contain the selected full SHA; no unpinned Action executes; a live activation is allowed to finish rather than being cancelled; and the restricted helper reports that exact active SHA.

**Building and deploying are separate jobs, and only one of them can reach production.** The `build` job compiles untrusted third-party code — `npm ci` alone executes dependency lifecycle scripts from the whole transitive tree — so it holds `contents: read` and nothing else: no deploy key, no SSH session, no production environment. It ends by publishing the archive and its SHA-256 as job outputs. The `deploy` job holds the credential but never runs project code: it downloads that exact archive, re-derives its name from `APP_SLUG` and `RELEASE_SHA`, verifies the recorded digest, and only then opens the restricted SSH session. The digest check is what makes "the exact artifact tested by automation is the artifact activated" an enforced property rather than a claim about job ordering; `actions/download-artifact` also fails closed on a transport digest mismatch of its own. Because `environment: production` now sits on the deploy job, any required reviewer sees a finished, checksummed build before approving, instead of approving a job that has not compiled anything yet. Where a runner's dependency tree is untrusted, add `--ignore-scripts` to `npm ci` and allowlist the packages that genuinely need a build step.

The hosted deploy job stops unless the explicit public-forced-command ingress decision is recorded, and its trusted console-acquired host-key line must match `VPS_HOST`. In Gate 3, every configured redirect hop is pinned and inspected without following it before separate pinned canonical HTTPS requests prove content, the smoke asset, TLS, and unknown-path behavior; no redirect can escape to normal DNS. `SMOKE_ASSET_PATH` must name a file whose path is stable across builds, such as `/favicon.ico` — a content-hashed bundle name passes once and then fails every later deploy for a reason that has nothing to do with the release. Set `REDIRECT_HOST` to `REGISTRABLE_DOMAIN` exactly when the optional apex block is installed, and leave it empty otherwise. Set `VPS_ORIGIN_IPV6` exactly when the cutover will publish an `AAAA` record: the canonical HTTPS proof then runs once per address family, because a host that answers on IPv4 is not thereby proven on IPv6. Leave it empty for an IPv4-only launch. The normal-DNS step is explicitly routine-deploy verification and runs only after the reviewed `DNS_CUTOVER_COMPLETE` variable is `true`. GitHub repository variables are appropriate for non-secret metadata such as `VPS_HOST`, `VPS_ORIGIN_IP`, `VPS_ORIGIN_IPV6`, verified host-key material, paths, and expected statuses because they need reviewable configuration but not encryption; the private key remains `${{ secrets.DEPLOY_SSH_KEY }}`.

If any post-activation check fails, do not rebuild. Invoke the recorded rollback through the same restricted key, then repeat the same direct-origin `curl --resolve` checks before cutover; use normal DNS only for routine deploys after cutover.

Run on your computer:

```bash
ssh -i <DEPLOY_KEY_PATH> -o IdentitiesOnly=yes -o StrictHostKeyChecking=yes <DEPLOY_USER>@<VPS_IP> rollback <APP_SLUG>
```

Expected: the helper atomically restores the one recorded previous symlink target, prints its full SHA as `active_revision=...`, and leaves the failed release inactive. Before cutover, rollback is successful only after routes, assets, redirect, TLS, and 404 semantics are probed again with `curl --resolve` against the origin.

### 6. Runtime lane: install Quadlet and Caddy server prerequisites

Enter this Gate 2 section only after common Gate 1 has established Cloudflare authority, authoritative answers still preserve the old target, rollback readiness is recorded, and the publish-only operation in step 7 has produced `<IMAGE_DIGEST>` without touching the server. Install the Quadlet and Caddy prerequisites before using the separate activation operation. Place the unit at `/home/<DEPLOY_USER>/.config/containers/systemd/<APP_SLUG>.container`, written from that account's own service session so its ownership is right. The helper strictly parses one image reference in `image.env`, atomically updates that state file, and renders its exact digest into the Quadlet's `Image=` line without sourcing `image.env` as shell code. It records the previous value before replacement. `NoNewPrivileges`, a read-only root filesystem, and the bounded `/tmp` are the baseline; writable application state, user identity mapping, capabilities, memory limits, or additional mounts require application-specific review. Never weaken all hardening merely because one path needs to be writable. If the application has no runtime environment values, omit `EnvironmentFile=` rather than creating an empty secret file; otherwise keep `app.env` owned by `<DEPLOY_USER>` at mode `600`.

Run on the VPS in the <DEPLOY_USER> service session:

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
HealthCmd=/usr/local/bin/site-healthcheck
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

Expected: every placeholder is replaced from evidence; the immutable bootstrap digest is present; the only published address is `127.0.0.1:<HOST_PORT>`; secrets remain in the mode-`600` `app.env`; and the generated service uses the chosen hardening. `<HOST_PORT>` must be above 1023: a rootless user cannot bind a privileged port unless the host has been deliberately reconfigured, which this workflow does not do.

The health check is an executable committed to the repository and copied into the final image, not an inline shell command. Quadlet renders `HealthCmd=` into the generated unit's `ExecStart=` line, and systemd expands `$NAME` in `ExecStart=` using the **service's** environment before Podman ever runs. `APP_REVISION` exists only in the *container's* environment, so an inline `--arg revision "$APP_REVISION"` is replaced with an empty string, the revision comparison silently compares against `""`, and `HealthOnFailure=kill` turns that into a restart loop. A self-contained executable reads the variable inside the container, where it is actually set. Confirm this directly in the generated unit below rather than assuming it: the printed `ExecStart=` must contain the literal health-check path and no expanded or empty value.

The image therefore contains `wget`, `jq`, and the health-check script, and `APP_REVISION` is the full build SHA, so health becomes `healthy` only when parsed JSON has exact `status == "ok"` and exact `revision == APP_REVISION`. A reviewed application-native health binary may replace `wget` and `jq` only if it performs those same parsed equality checks, reads `APP_REVISION` from its own environment, and is exercised inside the final image.

After saving the Quadlet, reload the user manager so it generates the service, but do not start it in this prerequisite gate. Do not run `systemctl enable <APP_SLUG>.service`; Quadlet generates the service and the `[Install]` section governs startup. The separate activation operation in step 7 runs `systemctl --user start <APP_SLUG>.service` on first launch or restart on later deploys.

Run on the VPS in the <DEPLOY_USER> service session:

```bash
systemctl --user daemon-reload
systemctl --user cat <APP_SLUG>.service
```

Expected: the user manager generates `<APP_SLUG>.service` from the reviewed Quadlet and prints the generated unit, but no container has been started or activated yet; no root system service or public container port is created. Read the generated `ExecStart=` line and confirm that `--health-cmd` names the in-image executable and that no `$`-prefixed value was consumed by systemd. If Quadlet prints an unsupported-key warning instead of generating the service, the installed Podman predates one of the keys above; recheck the version floor recorded in Part I before editing the unit.

Host Caddy terminates TLS and proxies to the one loopback port. The container does not obtain certificates or publish ports 80/443.

Run on the VPS as <ADMIN_USER>:

```caddyfile
<CANONICAL_HOST> {
	tls {
		dns cloudflare {env.CF_API_TOKEN}
	}
	encode zstd gzip
	reverse_proxy 127.0.0.1:<HOST_PORT>
}
```

Expected: after the shared Caddy validation gate, the hostname proxies only to the recorded loopback port and does not expose the application port publicly.

Add the site block to `/etc/caddy/Caddyfile`, then complete step 8's environment-aware validation and reload. Confirm Caddy obtained the hostname certificate through DNS-01 while authoritative origin records still preserve the old target, before staging or activating the launch digest. Caddy may return an upstream error until the service is healthy; its certificate readiness is still established first.

### 7. Runtime lane: publish an immutable image, activate, and roll back

The runtime image is built after repository tests pass. Its `Containerfile` must use a supported runtime that can be pinned by digest, install dependencies deterministically from the committed lockfile, separate build and runtime stages, copy only runtime material into a minimal final stage, run as a non-root UID, expose only the application port, and label both source and revision. The unauthenticated `<HEALTH_PATH>` must return JSON with `Content-Type: application/json`, stable string field `status` equal to `ok`, and string field `revision` equal to the exact full 40-character build SHA, for example `{"status":"ok","revision":"<GIT_SHA>"}`. It must not expose secrets or dependency details. Localhost, pinned-origin, and normal-DNS checks all parse this JSON with `jq` and test field equality; substring matching and response headers are not part of this contract.

**Runtime mapping into the authoritative gates:** in common Gate 1, establish authority while preserving the old target, then run only the publish operation below and record its SHA/digest; publication has no server authority. In Gate 2, return to step 6, install the digest-specific Quadlet and runtime Caddy site without starting the service, validate and reload with the Caddy env file, confirm the DNS-01 certificate, then run the separate guarded activation operation. Its `stage` pull does not change service state; the distinct `activate` verb starts the service and proves Podman plus localhost health. In Gate 3, prove public-hostname health and exact revision with the pinned request. Continue to common Gate 4 in step 9 only after Gate 3 passes; this lane never starts the common sequence itself. Normal-DNS workflow checks are not Gate 3 origin proof.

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
ENV APP_REVISION=${REVISION}
LABEL org.opencontainers.image.source="https://github.com/<GITHUB_REPOSITORY>" \
      org.opencontainers.image.revision="${REVISION}"
COPY --from=build --chown=<NON_ROOT_UID>:<NON_ROOT_GID> /app/<RUNTIME_ARTIFACTS> ./
COPY <HEALTHCHECK_SCRIPT_PATH> /usr/local/bin/site-healthcheck
USER <NON_ROOT_UID>:<NON_ROOT_GID>
EXPOSE <CONTAINER_PORT>
CMD ["<RUNTIME_EXECUTABLE>", "<RUNTIME_ARGUMENT>"]
```

Expected: the selected base is supported and digest-pinned; a clean build uses the lockfile; the final image has no compiler or unnecessary source material; `podman inspect` reports a non-root user, the OCI source URL, and the full Git revision; `APP_REVISION` is that same full SHA; the process listens on `<CONTAINER_PORT>`; and `<HEALTH_PATH>` returns the exact JSON contract consumed by the Quadlet health check. The exact base, user-creation mechanism, runtime artifacts, health-tool installation, and command are application-specific and require image inspection rather than cargo-cult substitution.

Commit the health-check script at `<HEALTHCHECK_SCRIPT_PATH>` with mode `0755` so the plain `COPY` above preserves its executable bit, and keep the check self-contained: it reads `APP_REVISION` from the container environment rather than receiving it from the unit file. This is the executable that step 6's `HealthCmd=` names.

Run on your computer:

```bash
#!/bin/sh
# <HEALTHCHECK_SCRIPT_PATH> — committed executable, mode 0755.
set -eu
wget -qO- "http://127.0.0.1:<CONTAINER_PORT><HEALTH_PATH>" \
  | jq -e --arg revision "$APP_REVISION" \
      'type == "object" and .status == "ok" and .revision == $revision' >/dev/null
```

Expected: the script exits 0 only when the application's own health response parses as JSON whose `status` is exactly `ok` and whose `revision` is exactly the full 40-character build SHA baked into the image. Run it once inside the built image before publishing—`podman run --rm --entrypoint /usr/local/bin/site-healthcheck <IMAGE>` cannot reach a stopped server, so exercise it against a running container—and confirm both `wget` and `jq` exist in the final image.

This workflow makes image publication and server activation separate operations. A push to `master` tests, builds, and publishes only; it never holds the deploy key and never activates a server. Record the resulting full SHA and digest, complete step 6's Quadlet/Caddy prerequisite and step 8's validation gate, then use a guarded manual `activate` dispatch for that already-published digest. The publish job grants only `contents: read` and `packages: write`; the activation job grants only `contents: read` and `packages: read`. Production operations are serialized and never deploy `latest`.

Run in GitHub Actions:

```yaml
# .github/workflows/runtime-release.yml
name: Publish or activate runtime release

on:
  push:
    branches: [master]
  workflow_dispatch:
    inputs:
      operation:
        description: Publish an image or activate an existing digest
        required: true
        type: choice
        options: [publish, activate]
      revision:
        description: Full 40-character Git SHA from master
        required: true
      image_digest:
        description: Required only for activate; sha256 plus 64 lowercase hex characters
        required: false
      confirm:
        description: Type PUBLISH or DEPLOY to match the operation
        required: true

permissions: {}

concurrency:
  group: production-runtime-${{ github.repository }}
  cancel-in-progress: false

env:
  REGISTRY: ghcr.io
  IMAGE_NAME: ${{ github.repository }}

jobs:
  publish:
    if: >-
      github.event_name == 'push' ||
      (github.event_name == 'workflow_dispatch' &&
       inputs.operation == 'publish' && inputs.confirm == 'PUBLISH')
    runs-on: ubuntu-latest
    permissions:
      contents: read
      packages: write
    env:
      RELEASE_SHA: ${{ github.event_name == 'push' && github.sha || inputs.revision }}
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
          printf 'revision=%s\nimage=%s/%s@%s\n' "$RELEASE_SHA" "$REGISTRY" "$IMAGE_NAME" "$IMAGE_DIGEST" >> "$GITHUB_STEP_SUMMARY"

  activate:
    if: >-
      github.event_name == 'workflow_dispatch' &&
      inputs.operation == 'activate' && inputs.confirm == 'DEPLOY'
    runs-on: ubuntu-latest
    environment: production
    permissions:
      contents: read
      packages: read
    env:
      RELEASE_SHA: ${{ inputs.revision }}
      IMAGE_DIGEST: ${{ inputs.image_digest }}
      APP_SLUG: ${{ vars.APP_SLUG }}
      CANONICAL_HOST: ${{ vars.CANONICAL_HOST }}
      REGISTRABLE_DOMAIN: ${{ vars.REGISTRABLE_DOMAIN }}
      REDIRECT_HOST: ${{ vars.REDIRECT_HOST }}
      CI_SSH_INGRESS_MODE: ${{ vars.CI_SSH_INGRESS_MODE }}
      HEALTH_PATH: ${{ vars.HEALTH_PATH }}
      VPS_ORIGIN_IP: ${{ vars.VPS_ORIGIN_IP }}
      VPS_ORIGIN_IPV6: ${{ vars.VPS_ORIGIN_IPV6 }}
      VPS_HOST: ${{ vars.VPS_HOST }}
      VPS_USER: ${{ vars.VPS_USER }}
    steps:
      - name: Check out the selected activation revision
        uses: actions/checkout@11bd71901bbe5b1630ceea73d27597364c9af683 # v4.2.2
        with:
          ref: ${{ env.RELEASE_SHA }}
          fetch-depth: 0
          persist-credentials: false

      - name: Validate the recorded release identifiers
        shell: bash
        run: |
          set -euo pipefail
          [[ "$RELEASE_SHA" =~ ^[0-9a-f]{40}$ ]]
          [[ "$IMAGE_DIGEST" =~ ^sha256:[0-9a-f]{64}$ ]]
          test "$(git rev-parse HEAD)" = "$RELEASE_SHA"
          git merge-base --is-ancestor "$RELEASE_SHA" origin/master
          test "$CI_SSH_INGRESS_MODE" = "reviewed-public-forced-command"
          if [[ -n "$REDIRECT_HOST" ]]; then
            test "$REDIRECT_HOST" != "$CANONICAL_HOST"
            test "$REDIRECT_HOST" = "$REGISTRABLE_DOMAIN"
          fi
          printf 'IMAGE_REF=%s/%s@%s\n' "$REGISTRY" "$IMAGE_NAME" "$IMAGE_DIGEST" >> "$GITHUB_ENV"

      - name: Log in to GHCR to verify the recorded tag
        uses: docker/login-action@65b78e6e13532edd9afa3aa52ac7964289d1a9c1 # v3, official publishing-guide pin
        with:
          registry: ${{ env.REGISTRY }}
          username: ${{ github.actor }}
          password: ${{ secrets.GITHUB_TOKEN }}

      - name: Prove the SHA tag resolves to the supplied digest
        shell: bash
        run: |
          set -euo pipefail
          resolved_digest=$(docker buildx imagetools inspect "$REGISTRY/$IMAGE_NAME:$RELEASE_SHA" | awk '$1 == "Digest:" { print $2; exit }')
          [[ "$resolved_digest" =~ ^sha256:[0-9a-f]{64}$ ]]
          test "$resolved_digest" = "$IMAGE_DIGEST"

      - name: Configure the restricted SSH identity
        shell: bash
        env:
          DEPLOY_SSH_KEY: ${{ secrets.DEPLOY_SSH_KEY }}
          VPS_SSH_HOST_KEY: ${{ vars.VPS_SSH_HOST_KEY }}
        run: |
          set -euo pipefail
          [[ "$VPS_SSH_HOST_KEY" == "$VPS_HOST ssh-ed25519 "* ]]
          install -d -m 700 ~/.ssh
          install -m 600 /dev/null ~/.ssh/deploy_key
          printf '%s\n' "$DEPLOY_SSH_KEY" > ~/.ssh/deploy_key
          printf '%s\n' "$VPS_SSH_HOST_KEY" > ~/.ssh/known_hosts
          chmod 600 ~/.ssh/known_hosts
          ssh-keygen -F "$VPS_HOST" -f ~/.ssh/known_hosts >/dev/null

      - name: Stage and inspect the digest without activation
        shell: bash
        run: |
          set -euo pipefail
          SSH=(ssh -i ~/.ssh/deploy_key -o IdentitiesOnly=yes -o StrictHostKeyChecking=yes -o BatchMode=yes)
          staged=$("${SSH[@]}" "$VPS_USER@$VPS_HOST" stage "$APP_SLUG" "$IMAGE_REF")
          grep -F "staged_revision=$RELEASE_SHA" <<<"$staged"

      - name: Activate the staged digest separately
        shell: bash
        run: |
          set -euo pipefail
          SSH=(ssh -i ~/.ssh/deploy_key -o IdentitiesOnly=yes -o StrictHostKeyChecking=yes -o BatchMode=yes)
          active=$("${SSH[@]}" "$VPS_USER@$VPS_HOST" activate "$APP_SLUG" "$IMAGE_REF")
          grep -F "active_image=$IMAGE_REF" <<<"$active"

      - name: Prove origin health and exact revision before DNS cutover
        shell: bash
        run: |
          set -euo pipefail
          command -v jq >/dev/null
          if [[ -n "$REDIRECT_HOST" ]]; then
            redirect_http_headers=$(curl --silent --show-error --head --resolve "$REDIRECT_HOST:80:$VPS_ORIGIN_IP" "http://$REDIRECT_HOST/")
            grep -Eq '^HTTP/[0-9.]+ (301|308) ' <<<"$redirect_http_headers"
            grep -Fqi "location: https://$REDIRECT_HOST/" <<<"$redirect_http_headers"
            redirect_https_headers=$(curl --silent --show-error --head --resolve "$REDIRECT_HOST:443:$VPS_ORIGIN_IP" "https://$REDIRECT_HOST/")
            grep -Eq '^HTTP/[0-9.]+ (301|308) ' <<<"$redirect_https_headers"
            grep -Fqi "location: https://$CANONICAL_HOST/" <<<"$redirect_https_headers"
          fi
          canonical_redirect_headers=$(curl --silent --show-error --head --resolve "$CANONICAL_HOST:80:$VPS_ORIGIN_IP" "http://$CANONICAL_HOST/")
          grep -Eq '^HTTP/[0-9.]+ (301|308) ' <<<"$canonical_redirect_headers"
          grep -Fqi "location: https://$CANONICAL_HOST/" <<<"$canonical_redirect_headers"
          prove_canonical_health() {
            local pin=$1 health
            health=$(curl --fail --silent --show-error --resolve "$CANONICAL_HOST:443:$pin" "https://$CANONICAL_HOST$HEALTH_PATH")
            jq -e --arg revision "$RELEASE_SHA" 'type == "object" and .status == "ok" and .revision == $revision' <<<"$health" >/dev/null
          }
          prove_canonical_health "$VPS_ORIGIN_IP"
          if [[ -n "$VPS_ORIGIN_IPV6" ]]; then
            prove_canonical_health "[$VPS_ORIGIN_IPV6]"
          fi

      - name: Routine normal-DNS verification after cutover only
        if: vars.DNS_CUTOVER_COMPLETE == 'true'
        shell: bash
        run: |
          set -euo pipefail
          command -v jq >/dev/null
          health=$(curl --fail --silent --show-error "https://$CANONICAL_HOST$HEALTH_PATH")
          jq -e --arg revision "$RELEASE_SHA" 'type == "object" and .status == "ok" and .revision == $revision' <<<"$health" >/dev/null
```

Expected: the publish operation passes tests and lint before the push, uses four full-SHA-pinned Actions, authenticates to GHCR with `GITHUB_TOKEN`, tags the image with the full Git SHA, records a valid `steps.push.outputs.digest`, and has no deploy key or activation step. Only a separate guarded `activate` dispatch can receive the deploy key. That job checks out the requested full SHA, proves it is on `origin/master`, authenticates with read-only package access, and proves the SHA tag resolves to the supplied digest before the helper stages it. The helper then verifies the digest's OCI revision before changing service state. The hosted activation stops unless the public-forced-command ingress decision and trusted host-key line are present. On first launch, optional redirect hops and canonical HTTP are pinned and inspected before separately pinned canonical HTTPS health JSON is parsed for exact `status` and `revision` equality, once per address family the cutover will publish; set `VPS_ORIGIN_IPV6` exactly when an `AAAA` record is planned and leave it empty otherwise. The routine normal-DNS probe performs the same exact JSON check only after the reviewed `DNS_CUTOVER_COMPLETE` variable is `true`; `jq` availability is asserted in both runner paths.

Public GHCR images can be pulled anonymously. A private image requires server-side authentication under GitHub's current registry rules: use a dedicated classic personal access token limited to `read:packages` (and authorize organization SSO if required), never the broader `repo`, `write:packages`, or `delete:packages` scopes for a pull-only server. Store it only in the rootless Podman user's auth file, not in the Quadlet, environment file, command argument, or Actions secret.

Run on the VPS in the <DEPLOY_USER> service session:

```bash
umask 077
install -d -m 700 "$HOME/.config/containers"
read -rsp 'GHCR pull token: ' GHCR_PULL_TOKEN
printf '%s' "$GHCR_PULL_TOKEN" | podman login --authfile "$HOME/.config/containers/auth.json" --username <GHCR_USER> --password-stdin ghcr.io
unset GHCR_PULL_TOKEN
chmod 600 "$HOME/.config/containers/auth.json"
```

Expected: Podman reports login success without displaying the token, and `$HOME/.config/containers/auth.json` is owned by `<DEPLOY_USER>` with mode `600`. The operator account never holds this credential; only the account that pulls the image does. The audited runtime `stage` action passes this path to its explicit `podman pull --authfile ...` invocation. The container Quadlet needs no registry credential because `Pull=never` starts only the already-staged local digest. Public images omit the login and pull anonymously.

The audited helper executes runtime activation only after step 6 is complete, in this order: validate and pull the allowlisted `ghcr.io/<GITHUB_REPOSITORY>@<IMAGE_DIGEST>`; inspect its source/revision labels and require the exact requested full SHA; record the currently active digest; atomically update the strictly parsed `image.env` and render only that digest into the Quadlet; run `systemctl --user daemon-reload`; restart the generated service; wait for Podman health; fetch `127.0.0.1:<HOST_PORT><HEALTH_PATH>`; use server-installed `jq -e --arg revision "$inspected_revision" 'type == "object" and .status == "ok" and .revision == $revision'` to require exact localhost JSON equality; and only then report the active image. The workflow has already proved master ancestry and SHA-tag-to-digest resolution, then uses `curl --resolve` to prove the hostname with the same JSON contract without depending on public DNS. `Pull=never` ensures the service uses the digest explicitly staged by the helper rather than pulling implicitly during restart.

This baseline restart has a brief downtime window. Zero-downtime blue-green deployment, a second loopback port, and traffic switching are explicitly out of scope.

If health, localhost, or origin verification fails, restore the recorded digest rather than using `latest` or rebuilding.

Run on your computer:

```bash
ssh -i <DEPLOY_KEY_PATH> -o IdentitiesOnly=yes -o StrictHostKeyChecking=yes <DEPLOY_USER>@<VPS_IP> rollback <APP_SLUG>
```

Expected: the helper restores the previous digest in the Quadlet, reloads the user manager, restarts the service, waits for healthy status, proves localhost health, and prints the exact restored `active_image=ghcr.io/...@sha256:...`. Before cutover, repeat the `curl --resolve` origin health and exact-revision probe before declaring rollback successful.

### 8. Validate shared Caddy changes before reload

Every selected static or runtime primary site block must be keyed by `<CANONICAL_HOST>`. `<DOMAIN>` remains the registrable zone and token scope. Only when `<CANONICAL_HOST>` differs from `<DOMAIN>` **and** the owner has approved the registrable-domain apex as a redirect hostname, add this optional block beside the selected primary block. Otherwise omit it and leave the workflows' `REDIRECT_HOST` variable empty.

Run on the VPS as <ADMIN_USER> only for the approved optional apex redirect:

```caddyfile
<DOMAIN> {
	tls {
		dns cloudflare {env.CF_API_TOKEN}
	}
	redir https://<CANONICAL_HOST>{uri} permanent
}
```

Expected: `<DOMAIN>` has its own DNS-01 certificate and redirects HTTPS requests to the canonical hostname while preserving the request URI. Caddy's automatic HTTP-to-HTTPS redirect first targets `https://<DOMAIN>`; Gate 3 therefore pins and inspects both apex redirect hops before separately pinning canonical HTTPS. No redirect block is installed when the registrable apex is not intentionally public.

Common Gate 1 is a hard prerequisite to this Gate 2 mutation: Cloudflare authority must already be confirmed while authoritative records still preserve the old target and rollback. Back up the active configuration before editing it. Before every reload, validate the complete Caddyfile, including all neighboring sites. The validation process must load the same reviewed Cloudflare environment file documented in Part I so `{env.CF_API_TOKEN}` can be provisioned without placing or printing the token in the Caddyfile or command. In the sequence below, run the first line before the edit and the last two lines after the edit. The fixed backup filename is only the immediately previous copy; prefer a timestamped or configuration-managed history whenever multiple changes are in flight.

Run on the VPS as <ADMIN_USER>:

```bash
sudo cp /etc/caddy/Caddyfile /etc/caddy/Caddyfile.backup
sudo caddy validate --config /etc/caddy/Caddyfile --adapter caddyfile --envfile /etc/caddy/caddy.env
sudo systemctl reload caddy
```

Expected: Gate 1 authority and old-target preservation have already been proved; the backup exists; validation reads `/etc/caddy/caddy.env` without displaying token values; validation succeeds before reload; and reload exits 0. If validation fails, do not run the reload. Separately confirm that the `caddy` service user can traverse and read required site files and that the packaged service receives `/etc/caddy/caddy.env` through the Part I systemd drop-in; successful root-run validation does not prove either service-time permission. Before artifact staging or activation, confirm the reload obtained the hostname certificate through DNS-01. If a reload harms any site, restore the reviewed backup, validate it with the same `--envfile`, reload it, and probe every hostname again.

#### Certificate authority limits during rehearsal

Every reload that introduces a new hostname asks the certificate authority for a real certificate. Let's Encrypt — Caddy's default issuer — limits both how many identical certificates one hostname set may receive in a rolling window and how many validation failures an account may accumulate per hour. Repeatedly rehearsing Gate 2 against the same production hostname therefore has a budget, and exhausting it blocks issuance for hours or days at exactly the moment a launch needs it. Read the current limits before planning repeated rehearsals; the published numbers change, which is why none are copied here.

Two consequences shape the work:

- **Failed challenges are not free.** A wrong token scope, a missing `dns.providers.cloudflare` module, or a `CAA` record that forbids the issuer each consume failure budget. Verify the token, the module, and `CAA` before the first reload rather than discovering them through repeated ACME attempts.
- **Iterate against the staging endpoint, prove against production.** While you are still debugging DNS-01 mechanics, add the staging CA to the selected site block's `tls` stanza, reload, and confirm a certificate is issued at all.

Run on the VPS as <ADMIN_USER> only while rehearsing the challenge:

```caddyfile
	tls {
		dns cloudflare {env.CF_API_TOKEN}
		ca https://acme-staging-v02.api.letsencrypt.org/directory
	}
```

Expected: the temporary stanza replaces only the `tls` block inside the site you are debugging, and a reload obtains a staging certificate without touching the production issuance budget.

**A staging certificate cannot satisfy any gate in this playbook.** It is deliberately not publicly trusted, so every pinned-origin `curl` in Gate 3 fails certificate validation against it — and reaching for `--insecure` to get past that would delete the exact property Gate 3 exists to prove. Remove the `ca` line as soon as the challenge mechanism works, reload, confirm a publicly trusted certificate was issued for `<CANONICAL_HOST>`, and record that switch in the launch evidence before entering Gate 3.

### 9. Execute the common first-launch and DNS gates

This section does not start a second sequence. Common Gate 1 at the beginning of Part II already controls the launch, and the selected lane has mapped its work through Gate 2. Continue here with the Gate 3 pinned-origin commands. Only after they pass may Gate 4 change the reviewed **DNS-only** origin record, Gate 5 observe fresh and stale resolvers while both hosts remain available, and Gate 6 request human acceptance.

If the optional apex redirect is configured, run these checks first. Each redirect request is independently pinned and is inspected without following it.

Run on your computer:

```bash
redirect_http_headers=$(curl --silent --show-error --head --resolve '<DOMAIN>:80:<VPS_IP>' 'http://<DOMAIN>/')
grep -Eq '^HTTP/[0-9.]+ (301|308) ' <<<"$redirect_http_headers"
grep -Fqi 'location: https://<DOMAIN>/' <<<"$redirect_http_headers"
redirect_https_headers=$(curl --silent --show-error --head --resolve '<DOMAIN>:443:<VPS_IP>' 'https://<DOMAIN>/')
grep -Eq '^HTTP/[0-9.]+ (301|308) ' <<<"$redirect_https_headers"
grep -Fqi 'location: https://<CANONICAL_HOST>/' <<<"$redirect_https_headers"
```

Expected: the separately pinned apex HTTP hop redirects to apex HTTPS, and the separately pinned apex HTTPS hop presents a valid apex certificate and redirects to canonical HTTPS. Neither request follows a redirect or consults normal DNS for its origin.

For either lane, inspect canonical HTTP before separately probing canonical HTTPS.

Run on your computer:

```bash
redirect_headers=$(curl --silent --show-error --head --resolve '<CANONICAL_HOST>:80:<VPS_IP>' 'http://<CANONICAL_HOST>/')
grep -Eq '^HTTP/[0-9.]+ (301|308) ' <<<"$redirect_headers"
grep -Fqi 'location: https://<CANONICAL_HOST>/' <<<"$redirect_headers"
```

Expected: the pinned canonical HTTP request does not follow its redirect; its status is 301 or 308 and its `Location` names the canonical HTTPS URL.

For a static origin, test all recorded canonical routes and use direct-origin checks like these before DNS cutover.

Run on your computer:

```bash
curl --fail --silent --show-error --resolve '<CANONICAL_HOST>:443:<VPS_IP>' 'https://<CANONICAL_HOST>/' >/dev/null
curl --fail --silent --show-error --head --resolve '<CANONICAL_HOST>:443:<VPS_IP>' 'https://<CANONICAL_HOST><KNOWN_ASSET_PATH>'
curl --fail --silent --show-error --proto '=https' --tlsv1.2 --resolve '<CANONICAL_HOST>:443:<VPS_IP>' 'https://<CANONICAL_HOST>/' >/dev/null
curl --silent --output /dev/null --write-out '%{http_code}\n' --resolve '<CANONICAL_HOST>:443:<VPS_IP>' 'https://<CANONICAL_HOST><UNKNOWN_PATH>'
```

Expected: the separately pinned HTTPS requests prove the new VPS presents a valid certificate for `<CANONICAL_HOST>`, negotiates at least TLS 1.2, and serves the root and known asset. The unknown path matches the selected multi-page or SPA contract before DNS changes. Every public-hostname request names its requested hostname and port at the new origin with `--resolve`. `<KNOWN_ASSET_PATH>` must be a path whose name does not change between builds, such as `/favicon.ico`; a content-hashed bundle filename stops existing at the next release and turns this proof into a false failure.

If the cutover will publish an `AAAA` record, repeat the whole canonical HTTPS set over IPv6 before proceeding. Pinning only IPv4 proves one of the two paths the public will actually take.

Run on your computer:

```bash
curl --fail --silent --show-error --resolve '<CANONICAL_HOST>:443:[<VPS_IPV6>]' 'https://<CANONICAL_HOST>/' >/dev/null
curl --fail --silent --show-error --head --resolve '<CANONICAL_HOST>:443:[<VPS_IPV6>]' 'https://<CANONICAL_HOST><KNOWN_ASSET_PATH>'
curl --silent --output /dev/null --write-out '%{http_code}\n' --resolve '<CANONICAL_HOST>:443:[<VPS_IPV6>]' 'https://<CANONICAL_HOST><UNKNOWN_PATH>'
```

Expected: identical certificate, content, and unknown-path results over IPv6. A failure here means the VPS, the firewall, or Caddy is not reachable on the address family you are about to publish; resolve it before Gate 4 rather than after. Skip this block entirely — and publish no `AAAA` record — when the launch is deliberately IPv4-only.

For a runtime origin, the pre-DNS proof must cover both health and the exact full Git revision served by the new digest.

Run on your computer:

```bash
command -v jq >/dev/null
health=$(curl --fail --silent --show-error --resolve '<CANONICAL_HOST>:443:<VPS_IP>' 'https://<CANONICAL_HOST><HEALTH_PATH>')
jq -e --arg revision '<GIT_SHA>' 'type == "object" and .status == "ok" and .revision == $revision' <<<"$health" >/dev/null
```

Expected: `jq` is available, the new VPS presents a valid canonical certificate, and parsed health JSON has exact `status == "ok"` and exact `revision == <GIT_SHA>` equality. This proof does not query normal DNS. When an `AAAA` record will be published, repeat the same request with `--resolve '<CANONICAL_HOST>:443:[<VPS_IPV6>]'` and require the same parsed equality before Gate 4.

After the approved record change, compare authoritative and recursive answers instead of treating one resolver as universal truth. The unmodified-hostname `curl` below is a post-cutover observation only. In both GitHub Actions patterns, equivalent normal-DNS application probes are explicitly routine-deploy checks guarded by `DNS_CUTOVER_COMPLETE == 'true'`; they are never first-launch origin proof.

Run on your computer:

```bash
dig +short A <CANONICAL_HOST> @<CLOUDFLARE_AUTHORITATIVE_NAMESERVER>
dig +short AAAA <CANONICAL_HOST> @<CLOUDFLARE_AUTHORITATIVE_NAMESERVER>
dig +short A <CANONICAL_HOST> @1.1.1.1
dig +short AAAA <CANONICAL_HOST> @1.1.1.1
dig +short A <CANONICAL_HOST>
dig +short AAAA <CANONICAL_HOST>
curl --fail --silent --show-error 'https://<CANONICAL_HOST>/' >/dev/null
```

Expected: both address families are queried explicitly, because a bare `dig` returns only `A` and would hide a stale `AAAA` still pointing at the old host. The authoritative answers show the reviewed new target first and return nothing for a family you deliberately do not publish; fresh recursive answers converge according to TTL; a local resolver may temporarily show the old target; and HTTPS stays healthy throughout. Retain the old host until the entire observation window and human acceptance are complete.

For a runtime site, also prove the exact revision through routine normal DNS after cutover.

Run on your computer:

```bash
command -v jq >/dev/null
health=$(curl --fail --silent --show-error 'https://<CANONICAL_HOST><HEALTH_PATH>')
jq -e --arg revision '<GIT_SHA>' 'type == "object" and .status == "ok" and .revision == $revision' <<<"$health" >/dev/null
```

Expected: the normal-DNS health response parses as JSON with exact `status == "ok"` and exact full revision equality. This is post-cutover observation, not a substitute for the pinned origin proof.

## Part III: Operate and maintain the platform

Routine operation preserves the same evidence boundaries as launch. A green build is not a deployed release, an active service is not a healthy public site, and an automated probe is not human acceptance.

### Routine release verification

For every static deploy, record the workflow URL, full Git SHA, helper-reported active SHA, route and asset probes, redirect/TLS result, unknown-path behavior, previous SHA, and human acceptance. For every runtime deploy, record the workflow URL, full Git SHA, GHCR digest, OCI revision label, active Quadlet digest, Podman health, localhost probe, public health revision, previous digest, and human acceptance.

Run on the VPS in the <DEPLOY_USER> service session:

```bash
readlink -f /home/<DEPLOY_USER>/apps/<APP_SLUG>/current
for release in /home/<DEPLOY_USER>/apps/<APP_SLUG>/releases/*; do
  test -d "$release" && printf '%s\n' "$release"
done
cat /home/<DEPLOY_USER>/apps/<APP_SLUG>/rollback/<STATIC_ROLLBACK_RECORD>
```

Expected: for a static site, `current` resolves to the deployed full-SHA directory. The first activation has one release and no prior target; every later `activate` completion has exactly two release directories—current plus the rollback target—and the rollback record names that previous SHA. The `rollback` verb atomically swaps back to the recorded target while retaining the same two directories. These paths do not apply to a runtime-only site.

Run on the VPS in the <DEPLOY_USER> service session:

```bash
systemctl --user status <APP_SLUG>.service --no-pager
podman ps --filter name=^<APP_SLUG>$
podman healthcheck run <APP_SLUG>
podman inspect <APP_SLUG> --format '{{.ImageName}} {{.State.Health.Status}} {{index .Config.Labels "org.opencontainers.image.revision"}}'
expected_revision=$(podman inspect <APP_SLUG> --format '{{index .Config.Labels "org.opencontainers.image.revision"}}')
[[ "$expected_revision" =~ ^[0-9a-f]{40}$ ]]
health=$(curl --fail --silent --show-error 'http://127.0.0.1:<HOST_PORT><HEALTH_PATH>')
jq -e --arg revision "$expected_revision" 'type == "object" and .status == "ok" and .revision == $revision' <<<"$health" >/dev/null
journalctl --user -u <APP_SLUG>.service --since '30 minutes ago' --no-pager
```

Expected: for a runtime site, the user service is active; exactly the intended container is running; the explicit health check exits 0; inspection shows the immutable image reference, `healthy`, and expected full revision; localhost JSON parses with exact healthy status and revision equality; and recent logs contain no restart loop or secret material. Part I installed `jq` on the VPS for this check.

### Capacity, logs, and retention

Inspect disk use before every pruning decision. Static pruning is already the completion phase of the allowlisted `activate` verb: it leaves one release after the first activation and exactly current plus one rollback release thereafter. Runtime retention must preserve the active digest and one tested rollback digest; additional unreferenced images may be removed only after comparing them with the Quadlet and rollback record. Never run a broad prune while another deployment is building, pulling, or rolling back.

Run on the VPS in the <DEPLOY_USER> service session:

```bash
df -h /home /var/lib/caddy
du -sh /home/<DEPLOY_USER>/apps/<APP_SLUG>/*
podman system df
podman image list --digests
journalctl --user -u <APP_SLUG>.service --disk-usage
```

Run on the VPS as <ADMIN_USER>:

```bash
sudo journalctl -u caddy --since '24 hours ago' --no-pager
```

Expected: filesystem headroom is known; current and rollback artifacts are identified before deletion; container storage has an attributable size; and Caddy/application logs can be reviewed without exposing credentials. Site storage and the host Caddy journal are read by different accounts because they belong to different accounts. The already-documented bounded static pruning occurs only inside an exactly approved `activate`; any manual static deletion, runtime image pruning, or broader prune remains a separate destructive approval gate and is not an automatic response to this inspection.

### Certificates, credentials, and patching

Monitor Caddy logs and public certificate dates; alert before expiry rather than relying on a browser report. Record the Cloudflare API token owner, one-zone scope, rotation procedure, and expiry policy. Rotate it through the root-owned environment file, then reload the systemd configuration and restart Caddy without printing the token. Reconfirm both `Zone.Zone:Read` and `Zone.DNS:Edit` and the one-zone resource restriction.

Review supported Ubuntu, Caddy, the Cloudflare DNS module, and Podman updates on a schedule. Take backups and verify rollback first; patch in a maintenance window; re-run module, Caddy, rootless Podman, site, and neighboring-site checks afterward. Package availability does not itself authorize installation or restart.

Run on the VPS as <ADMIN_USER>:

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
| Static GitHub Actions workflow | Part II, step 5 |
| Multi-page and SPA Caddy sites | Part II, step 4 |
| Runtime `Containerfile` contract and publish/activate workflow | Part II, step 7 |
| Rootless container Quadlet | Part II, step 6 |
| Runtime reverse-proxy Caddy site | Part II, step 6 |
| Environment-aware Caddy validation | Part II, step 8 |

A template is not authorization and is not self-validating. Replace every placeholder from recorded evidence, audit the restricted helper separately, perform the stated negative tests, and preserve the gate between preparation and each production mutation.

## Troubleshooting

- **Cloud-init access failed:** use the DigitalOcean recovery console and cloud-init logs; do not normalize direct root SSH.
- **SSH unexpectedly remains public:** inspect every firewall attached directly and through tags because DigitalOcean firewall permissions are additive.
- **The selected lane fights the application:** return to runtime-feature evidence. React, Vite, or Next.js naming is not proof; exported files belong in the static lane, while SSR, API routes, server actions, WebSockets, and workers require runtime.
- **A Vite SPA deep link returns Caddy 404:** confirm the built route is client-owned and use the SPA `try_files {path} /index.html` variant. Do not apply that fallback to a multi-page site.
- **A Next static extensionless route returns 404:** confirm `out/` actually contains the route as `<route>.html` or `<route>/index.html`, then use the multi-page lookup order. Fix export configuration if the file is absent.
- **Old HTML requests deleted chunks:** remove immutable caching from HTML and manifests, require revalidation, confirm only fingerprinted assets get immutable caching, and roll back to the retained release if users are broken.
- **Cloudflare reports token or DNS-challenge errors:** verify the token has `Zone.Zone:Read` and `Zone.DNS:Edit` on exactly `<DOMAIN>`, that Caddy received `CF_API_TOKEN`, and that it was not pasted into the Caddyfile or logs.
- **The challenge succeeds but issuance is refused or throttled:** check the zone's `CAA` records, which can forbid the issuer outright, and check whether repeated rehearsals exhausted the certificate authority's duplicate-certificate or failed-validation budget. Fix `CAA` first, then wait out the window rather than retrying into it; rehearse further work against the staging endpoint described in Part II, step 8.
- **Caddy cannot find `dns.providers.cloudflare`:** confirm the custom binary is the selected alternative and rebuild or download it with only `github.com/caddy-dns/cloudflare`.
- **Only some visitors see the new site after cutover:** query `A` and `AAAA` separately for the canonical and redirect hostnames. A hostname resolves on each address family independently, so an `AAAA` left pointing at the old host silently splits the audience while every IPv4 check passes. Change every reviewed address record or publish none of the family.
- **DNS appears inconsistent after cutover:** compare the authoritative nameserver, a fresh recursive resolver, and the local cache; respect the previous TTL and keep both hosts healthy during the observation window.
- **Quadlet does not generate the service:** verify the file is at `/home/<DEPLOY_USER>/.config/containers/systemd/<APP_SLUG>.container` and is owned by `<DEPLOY_USER>` rather than by the operator account after an edit made with `sudo`, run `systemctl --user daemon-reload`, and inspect the user manager's generator errors. Do not move it to the root system directory as a shortcut.
- **Rootless systemd cannot connect to its bus after logout:** confirm the command is running as `<DEPLOY_USER>`, that `XDG_RUNTIME_DIR` is exported as described in Part I, step 6, and that `loginctl show-user <DEPLOY_USER> --property=Linger` reports `yes`. A `sudo -iu` session does not set that variable for you.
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
- [Let's Encrypt rate limits](https://letsencrypt.org/docs/rate-limits/) — current duplicate-certificate and failed-validation budgets, and the staging environment.
- [Podman Quadlet and systemd units](https://docs.podman.io/en/latest/markdown/podman-systemd.unit.5.html) — rootless search paths, generation, and systemd integration.
- [Podman container Quadlet units](https://docs.podman.io/en/latest/markdown/podman-container.unit.5.html) — container keys, health checks, ports, pull policy, and hardening.
- [Podman rootless setup and use](https://github.com/containers/podman/blob/main/docs/tutorials/rootless_tutorial.md) — subordinate-ID, mapping-helper, and rootless prerequisites.
- [GitHub Actions container publishing](https://docs.github.com/en/actions/tutorials/publish-packages/publish-docker-images) — GHCR login, build/push actions, digest output, and workflow permissions.
- [GitHub Container Registry authentication](https://docs.github.com/en/packages/working-with-a-github-packages-registry/working-with-the-container-registry) — anonymous public pulls, classic PAT scopes, package access, and digest pulls.
- [GitHub Actions secure use](https://docs.github.com/en/actions/reference/security/secure-use) — least privilege and immutable full-length action-SHA guidance.

**Last verified: 2026-08-17.** Recheck these sources before relying on time-sensitive package commands, action pins, registry authentication rules, or provider behavior.
