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

This part will define the static and runtime launch procedures, GitHub Actions workflows, restricted helper implementation, Caddy site configuration, DNS cutover, exact-revision verification, and lane-specific rollback. Until those procedures are present and reviewed, the foundation above is not authorization to deploy a website.

## Part III: Operate and maintain the platform

This part will define repeatable updates, logs, health checks, backups, patching, certificate and token rotation, disk management, rollback drills, and retirement. Build success, deployment success, public verification, and human acceptance will remain separate gates.

## Templates

This section will collect copyable cloud-init, Caddy, Quadlet, deploy-helper, and GitHub Actions templates after their surrounding teaching sections define the safety contract. A template is never a substitute for selecting the correct lane and replacing every intentional placeholder.

## Troubleshooting

- **Cloud-init access failed:** use the DigitalOcean recovery console and cloud-init logs; do not normalize direct root SSH.
- **SSH unexpectedly remains public:** inspect every firewall attached directly and through tags because DigitalOcean firewall permissions are additive.
- **Caddy cannot find `dns.providers.cloudflare`:** confirm the custom binary is the selected alternative and rebuild or download it with only `github.com/caddy-dns/cloudflare`.
- **Cloudflare reports invalid headers:** confirm the systemd service received `CF_API_TOKEN`; do not paste the token into the Caddyfile while debugging.
- **Rootless systemd cannot connect to its bus:** confirm the command is running as `<DEPLOY_USER>` and that linger is enabled.
- **Podman reports cgroup v1:** stop. Quadlet requires cgroup v2; use a supported VPS image/configuration rather than bypassing the prerequisite.

## Glossary

- **ACME:** The protocol Caddy uses to obtain and renew TLS certificates.
- **Authoritative DNS:** The DNS service that publishes the final records for a domain; Cloudflare fills this role here.
- **Build once:** Produce one artifact, test it, and promote that same artifact without rebuilding on the VPS.
- **Caddy:** The host web server and reverse proxy that owns public HTTP/TLS ports in this architecture.
- **Cloud-init:** First-boot provisioning software that consumes DigitalOcean user data.
- **Digest:** An immutable content identifier for an OCI image, written as `sha256:` plus its hexadecimal hash.
- **GHCR:** GitHub Container Registry, which stores runtime-lane OCI images.
- **Git SHA:** The 40-character commit identifier used to name a static release.
- **Quadlet:** Podman's systemd generator format for declarative container services.
- **Rootless container:** A container managed by an unprivileged host user rather than the host root account.
- **SPA:** A client-routed single-page application that intentionally serves its app shell for browser routes.
- **VPS:** A virtual private server; this guide uses a DigitalOcean Droplet.

## Primary references

Current primary documentation checked while authoring this foundation:

- [DigitalOcean: provide user data with cloud-init](https://docs.digitalocean.com/products/droplets/how-to/provide-user-data/)
- [DigitalOcean: Cloud Firewall quickstart](https://docs.digitalocean.com/products/networking/firewalls/getting-started/quickstart/)
- [Cloudflare: API token templates](https://developers.cloudflare.com/fundamentals/api/reference/template/)
- [Caddy: install](https://caddyserver.com/docs/install)
- [Caddy: custom builds and Debian/Ubuntu package support files](https://caddyserver.com/docs/build)
- [Caddy: command-line validation and module listing](https://caddyserver.com/docs/command-line)
- [Caddy: reverse proxy](https://caddyserver.com/docs/caddyfile/directives/reverse_proxy)
- [caddy-dns/cloudflare module](https://github.com/caddy-dns/cloudflare)
- [Podman: Quadlet and systemd units](https://docs.podman.io/en/latest/markdown/podman-systemd.unit.5.html)
- [Podman: container Quadlet units](https://docs.podman.io/en/latest/markdown/podman-container.unit.5.html)
- [Podman: rootless setup and use](https://github.com/containers/podman/blob/main/docs/tutorials/rootless_tutorial.md)
- [GitHub Actions: publish container images](https://docs.github.com/en/actions/tutorials/publish-packages/publish-docker-images)
- [GitHub: authenticate to GHCR](https://docs.github.com/en/packages/working-with-a-github-packages-registry/working-with-the-container-registry)
- [GitHub Actions: secure use](https://docs.github.com/en/actions/reference/security/secure-use)
