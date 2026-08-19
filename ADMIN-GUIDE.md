# Website Launch Administrator Guide

This guide covers the parts of the website launch workflow that must remain under human administrator control. It is designed to be followed by a person, or used alongside an assistant that reads `README.md` and `LLM-WEBSITE-LAUNCH.md`.

The administrator owns accounts, billing, recovery methods, credentials, production approvals, and final acceptance. An assistant can inspect, explain, prepare commands, and verify returned evidence, but it must not silently cross those boundaries.

The commands and configuration templates live in `README.md`. This guide tells the administrator **when**, **where**, and **why** to use them.

## How to use this guide

Choose an operating mode before starting:

- **Advisory mode (default):** the assistant performs read-only discovery, explains each step, and prepares exact instructions. The administrator performs every external or privileged action and returns non-secret evidence.
- **Gated mode:** the assistant may perform a specific external or privileged action only after it presents a checkpoint and the administrator explicitly approves that exact action. One approval does not authorize later actions.
- **Strictly advisory mode:** a stronger advisory setting. The assistant must never perform external writes, SSH, `sudo`, deployment, DNS changes, secret creation, or provider changes, even if asked casually later. Change modes explicitly before granting such authority.

For a first launch, advisory mode is usually easiest to learn from. It keeps the person who owns the infrastructure in the provider consoles and makes each trust boundary visible.

Use the documents in this order:

1. Read the overview and lane decision in `README.md`.
2. Complete the administrator phases in this guide.
3. If using an assistant without installing the skill, give it `LLM-WEBSITE-LAUNCH.md` too.
4. If using Codex, optionally install and invoke the bundled `launch-website` skill.
5. Keep a launch record containing decisions and proof, but never credential values.

Do not paste passwords, private keys, recovery codes, API tokens, GitHub secrets, or complete secret-bearing configuration into chat. If a real credential is pasted accidentally, stop, revoke or rotate it, and only then continue.

## Responsibility matrix

| Activity | Administrator | Assistant or agent |
| --- | --- | --- |
| Own accounts, billing, terms, and domain registration | Decides and performs | Explains requirements |
| Configure 2FA and store recovery methods | Performs privately | Provides a checklist |
| Inspect the repository and choose a lane | Confirms decision | Collects evidence and recommends |
| Edit local project files | Approves the implementation scope | May edit only within that approved local scope |
| Create or rotate credentials | Performs privately | Names required scope and destination |
| Store GitHub secrets and VPS secret files | Performs privately in every mode | Provides field names and verifies non-secret metadata only |
| Prepare code, workflows, and configuration | Reviews | May draft or implement within repository authority |
| Use SSH, `sudo`, or provider consoles | Performs in advisory mode | May act only in gated mode after an exact checkpoint approval |
| Approve spending and production mutations | Explicitly approves | Presents cost or effect without deciding |
| Verify technical gates | Reviews evidence | Runs or prepares bounded checks |
| Accept public behavior | Personally confirms | Cannot substitute for the owner |
| Preserve or retire the old target | Decides | Prepares rollback and retirement checklist |

**Why this split helps:** automation remains useful without turning a conversational request into broad control of accounts or production. The administrator can see what will change, what proof should result, and how to recover before committing.

## Administrator checkpoint format

Before every administrator action, the assistant should present one checkpoint with these fields in this order:

```markdown
### Checkpoint: <descriptive action>

- **Owner:**
- **Location:**
- **Prerequisites:**
- **Action:**
- **Secret safety:**
- **Expected proof:**
- **Rollback or recovery:**
- **Return to the agent:**
```

1. **Owner:** the person responsible for the account, system, or decision.
2. **Location:** the exact provider console, repository setting, VPS, or local terminal involved.
3. **Prerequisites:** evidence and earlier gates that must already be complete.
4. **Action:** one bounded action to perform now.
5. **Secret safety:** what must remain private and where it should be stored.
6. **Expected proof:** non-secret output or state that shows the action worked.
7. **Rollback or recovery:** how to reverse the change or recover access.
8. **Return to the agent:** the exact non-secret facts to report back.

Example:

> **Owner:** domain administrator
>
> **Location:** Cloudflare dashboard, DNS records for `example.com`
>
> **Prerequisites:** origin and pinned-host probes pass; old DNS target is recorded
>
> **Action:** change only the approved `A` record to the recorded VPS IPv4 address
>
> **Secret safety:** no token or account recovery information is needed in chat
>
> **Expected proof:** Cloudflare shows the intended name, type, value, proxy state, and TTL
>
> **Rollback or recovery:** restore the recorded old value and proxy state
>
> **Return to the agent:** record name, type, redacted value confirmation, proxy state, TTL, and change time

If a checkpoint is missing a field, pause and complete it. If it combines multiple mutations, split it so each approval has a clear result and rollback.

## Phase 1: Accounts and ownership

Complete this phase before creating infrastructure.

### 1. Name the owners

Record, without credentials:

- Primary and backup owner for the GitHub organization or repository.
- Primary and backup owner for the Cloudflare account and domain.
- Primary and backup owner for the DigitalOcean team or account.
- Person authorized to approve spending.
- Person authorized to approve DNS cutover.
- Person who will give final human acceptance.

Avoid a production setup that only one person can recover. The backup owner should have their own account, not a shared password.

### 2. Secure every administrator account

For GitHub, Cloudflare, and DigitalOcean:

1. Use a unique password stored in a password manager.
2. Enable two-factor authentication using the provider's current supported method.
3. Store recovery codes or recovery methods outside the account itself.
4. Confirm the primary email address and recovery email are current.
5. Test that the backup owner can access the appropriate organization, team, zone, or project.
6. Record who holds recovery responsibility, but not the recovery codes.

Do not hand recovery codes to an assistant. Account recovery is an administrator-only process.

### 3. Confirm commercial authority

Before a purchase or resource creation:

1. Identify the paying account and budget owner.
2. Review the provider's currently displayed price, billing interval, taxes, and terms.
3. Set an appropriate budget alert in the provider account if available.
4. Obtain explicit approval for the displayed cost.
5. Record the approval and resource description, not payment details.

This guide intentionally contains no fixed prices. Provider prices and available plans change; the value displayed at the time of purchase is the value the administrator must approve.

### 4. Establish domain ownership

1. Confirm whether the domain is already registered and by whom.
2. If buying a domain through Cloudflare Registrar, verify the account email, review the final registrant data, term, renewal setting, and displayed charge before purchase.
3. Confirm the domain appears in the intended Cloudflare account.
4. Record the registrable domain, current nameservers, renewal owner, and renewal method without exposing billing data.
5. If migrating an existing domain, preserve registrar-lock, transfer, DNSSEC, and nameserver facts before changing anything.

Domain purchase, transfer, and terms acceptance are always human decisions. A suggestion from an assistant is not authorization to buy.

## Phase 2: Complete the launch worksheet

Create one launch worksheet. Unknown values should remain marked `Unknown` until evidence exists.

### 1. Record site identity

- Repository and default branch.
- Registrable domain.
- Canonical public hostname.
- Optional redirect hostname.
- Application slug used for files and services.
- Named owner and final human acceptor.

The registrable domain and canonical hostname are different concepts. For example, the zone may be `example.com` while the site is canonical at `www.example.com`.

### 2. Record repository evidence

- Framework and package manager.
- Committed lockfile.
- Proven build, test, and lint commands.
- Build output directory.
- Routes, assets, and expected 404 behavior.
- Any SSR, API routes, server actions, WebSockets, queues, workers, or scheduled processes.
- Persistent data, migrations, and writable paths.

Select the lane from behavior:

- Choose **static** when production output is only files and no application process must continue running. Plain HTML, Vite/React SPAs, and Next.js with `output: "export"` can use this lane.
- Choose **runtime** when repository evidence proves a continuing process is required for SSR, APIs, server actions, WebSockets, workers, queues, or similar behavior.

React alone is not runtime evidence.

### 3. Record infrastructure state

- Existing VPS or planned VPS, region, public IP, operator account, and unprivileged deploy account.
- Approved GitHub Actions runner ingress source and firewall treatment.
- Current Caddy, Podman, systemd, firewall, and SSH state.
- Existing sites and reserved localhost ports on the VPS.
- Current DNS records, proxy states, TTLs, and old hosting target.
- Static previous SHA or runtime previous image digest for rollback.
- Planned observation window and retirement date for the old target.
- Currently authorized actions and approvals still required.

If the site already exists, the old target is a recovery asset. Keep it available until the observation and human-acceptance gates pass.

### 4. Create a credential inventory without values

For each credential, record:

- Credential name.
- Human owner.
- Provider that issues it.
- Exact scope.
- Destination where the administrator stores it.
- Workload that consumes it.
- Rotation or revocation owner.
- Rotation date and expiration, if any.

Typical entries include a GitHub Actions deploy key, GitHub environment secrets, GHCR access where required, and a zone-scoped Cloudflare token for Caddy. Never put the credential value in the worksheet.

## Phase 3: Bootstrap the VPS once

This phase creates the shared host foundation. Follow the cloud-init and bootstrap templates in `README.md`; do not improvise a second public web stack.

### 1. Prepare administrator access

1. Create a dedicated SSH keypair for administrator access if an appropriate one does not already exist.
2. Protect the private key locally and back it up according to your organization's policy.
3. Put only the public key into the cloud-init template.
4. Choose two account names: the non-root operator account you will SSH into, and the separate unprivileged account that will own the sites and receive automated deploys.
5. Confirm the operator account will have deliberate `sudo` access, that the deploy account will have none, and that routine SSH as root remains disabled.

The private key never belongs in the repository, cloud-init document, GitHub Actions logs, or chat.

### 2. Create the DigitalOcean Droplet

1. Open the DigitalOcean project that should own the site.
2. Choose the supported Ubuntu image stated in the playbook.
3. Choose a region based on users, existing infrastructure, and operational needs.
4. Review the currently displayed Droplet size and cost.
5. Obtain explicit spending approval.
6. Add the approved cloud-init content as user data before creation.
7. Create the Droplet and record its resource name, region, public IPv4 address, and creation time.
8. Use the DigitalOcean console to obtain the initial SSH host-key fingerprints before trusting a network connection.

Creating the Droplet spends money and is a gated action. Its approval does not authorize software changes, deployment, or DNS cutover.

### 3. Create the Cloud Firewall

1. Create a stateful Cloud Firewall attached to the intended Droplet or tag.
2. Allow SSH only from approved administrator or runner source ranges.
3. Allow public TCP 80 and 443.
4. Review default outbound requirements against the playbook.
5. Confirm no runtime container port is public.
6. Record the firewall name, attachment, and rule summary.

The host firewall and DigitalOcean Cloud Firewall are separate layers. Keep their intended rules consistent.

### 4. Verify the bootstrap

Using the exact host-key procedure from `README.md`:

1. Compare the console-observed fingerprint with the key you will store in `known_hosts`.
2. Connect as the non-root operator account, never as root.
3. Verify `sudo` works only as intended, and separately verify that the unprivileged deploy account is refused sudo entirely. That refusal is the boundary every later deploy credential depends on; test it rather than assuming provisioning honoured it.
4. Verify root SSH and password authentication are disabled.
5. Verify Caddy, Podman, the firewall, and required utilities are installed at the expected versions.
6. Verify Caddy includes the Cloudflare DNS module required by the playbook.
7. Verify Caddy is the only service intended to own public ports 80 and 443.
8. Verify rootless Podman user services can remain active through user lingering.
9. Verify the release, configuration, log, and secret directories have the ownership and permissions defined in the playbook.

### 5. Configure the shared Caddy DNS credential

The administrator must create and store this credential privately:

1. In Cloudflare, create a token limited to the required zone and the minimum permissions needed by the playbook's DNS challenge.
2. Copy the value once into the root-owned Caddy environment file described in `README.md`.
3. Set the documented owner and file mode.
4. Restart or reload only through the playbook's validated procedure.
5. Confirm the service can read the file without printing its contents.
6. Record the token name, scope, storage path description, and rotation owner—never its value.

If a real token is ever exposed in chat, a log, a command-line argument, or Git history, revoke it and create a replacement before continuing.

### 6. Verify the restricted deployment interface

1. Install the playbook's forced-command deployment helper.
2. Use separate authorized keys and explicit site permissions as documented.
3. Verify an allowed read-only action succeeds.
4. Verify a disallowed action, unknown site, malformed revision, mutable image reference, and unrestricted shell request are rejected.
5. Confirm static activation, runtime activation, Caddy validation, and rollback each remain separate named operations.

This interface is intentionally narrower than a normal shell, and it terminates in an account that holds no administrative power. GitHub Actions should not receive general-purpose VPS administrator access, and should not authenticate as an account that has any.

## Phase 4: Configure each site's GitHub administration

Repeat this phase for each repository.

### 1. Protect the production environment

1. Create a GitHub Actions environment named for production.
2. Add the appropriate required reviewers where the repository plan supports them.
3. Restrict which branches or tags can deploy.
4. Put production-only secrets in the environment rather than broad repository scope when practical.
5. Confirm administrators understand whether the repository plan permits bypassing environment protection.

A green build is not permission to deploy. The environment gate makes that separation visible in GitHub.

### 2. Configure deploy access

1. Create a dedicated deploy keypair for the repository-to-site path.
2. Store the private half as the documented GitHub Actions secret.
3. Put the public half in the unprivileged deploy account's `authorized_keys` with the exact forced command and restrictions from `README.md`. It never belongs in the operator account's file, where it would inherit sudo.
4. Add the verified SSH host key to the documented GitHub secret or variable without weakening host-key checking.
5. Add the VPS host, deploy account, site slug, hostname, and other non-secret values using the playbook's expected names.
6. Run the playbook's read-only connectivity test before authorizing deployment.

Do not reuse an administrator key, and do not attach the deploy key to the operator account. A compromised workflow should only be able to invoke the narrow deployment actions assigned to that site, in an account that cannot escalate beyond them.

### 3. Configure GHCR for the runtime lane only

For a runtime site:

1. Confirm the repository's package publishing permissions.
2. Decide whether the GHCR package is public or private.
3. Link the package to its repository and grant the workflow only the required package access.
4. Confirm the VPS can pull the package using the minimum required credential, if private access is needed.
5. Keep publishing an image separate from activating that image.
6. Require activation by immutable `sha256:` digest, never a mutable tag.

Static sites do not need GHCR for this workflow.

### 4. Review the workflow boundary

Before enabling the workflow, confirm:

- Actions are pinned as required by the playbook.
- Build and test run before any deployment job, in a job that holds no deploy credential; the job that holds the credential runs no project or dependency code and verifies the artifact digest it received.
- The static lane deploys the exact full commit SHA artifact.
- The runtime lane publishes once, verifies, and activates the exact digest.
- Secrets are not expanded into logs or command arguments.
- SSH host-key verification is strict.
- Static activation approval explicitly includes its bounded retention pruning; unrelated deletion or image pruning remains separately gated.
- A rollback target is captured before activation.

## Phase 5: Prepare Cloudflare and DNS

DNS work is prepared only after the origin is ready.

### 1. Inventory the current zone

Record before changing anything:

- Nameservers and DNSSEC state.
- Existing `A`, `AAAA`, `CNAME`, `CAA`, `MX`, and relevant `TXT` records.
- Record names, targets, proxy states, and TTLs.
- The current website target and how to restore it.
- Any mail, verification, or third-party records that must not change.

Export or otherwise preserve a human-readable snapshot. A website cutover does not authorize changing unrelated records.

### 2. Prepare the intended records

1. Decide the canonical hostname and any separate redirect hostname.
2. Determine the exact `A`, `AAAA`, or `CNAME` records required.
3. Keep records DNS-only while rehearsing origin behavior unless the approved design explicitly requires otherwise.
4. Choose the proxy state and TTL deliberately for cutover.
5. Check whether `CAA` permits the certificate authorities required by Caddy.
6. Record the old and new values side by side.

The apex and `www` names are separate records. Do not assume one exists or should redirect without a recorded decision.

### 3. Rehearse without public cutover

Use the layered checks in `README.md`:

1. Verify the built static artifact or runtime container locally.
2. Verify the active release from localhost on the VPS.
3. Verify Caddy using a pinned hostname-to-VPS mapping, repeated for every address family you intend to publish.
4. For runtime sites, verify exact JSON health `status` and full `revision` at each layer.
5. Verify representative routes, assets, canonical redirects, TLS, and expected 404 behavior.
6. Confirm the old target and rollback steps are still available.

Only a pinned-origin check proves the new server before DNS changes. A normal public lookup may still be testing the old host.

### 4. Authorize one DNS change

Present the administrator checkpoint. It must name:

- Exact record name and type, listed once per published address family.
- Current value and proxy state.
- New value and proxy state.
- TTL.
- Expected propagation behavior.
- Verification probes.
- Exact rollback value.
- Observation owner.

Then change only the approved records. Do not combine domain transfer, nameserver changes, DNSSEC changes, mail changes, or unrelated cleanup with a website cutover.

## Phase 6: Approve and verify the launch gates

Use the README's exact authoritative sequence below. Treat the six gates as separate and ordered; record a pass, failure, or `Not applicable` with evidence for each.

### Gate 1: Authority-preserving preparation

- Record and test the old host and exact DNS rollback target.
- Copy required old-target records into Cloudflare and, under explicit approval, establish Cloudflare as registrar and authoritative DNS.
- Prove authoritative answers still preserve the old target before Caddy is validated or reloaded for DNS-01.
- Rehearse the static build or publish the runtime image, but do not mutate or activate the server.

### Gate 2: Lane/server preparation, certificate, staging, and activation

- Complete Gate 1 first while public origin records still point to the old host.
- Install the reviewed static or runtime site, back up and validate the complete Caddy configuration with its environment, reload it, and prove the intended certificate was issued.
- Stage and separately activate the exact static SHA or immutable runtime digest.
- Pass filesystem or rootless Podman health, localhost, and neighboring-site checks; record the previous release identifier.
- Do not change the public origin record in this gate.

### Gate 3: Pinned origin proof

- Pin every request to the new VPS by hostname with `curl --resolve`, once for each address family the cutover will publish; do not follow redirects.
- Inspect canonical HTTP and any separately configured redirect hostname before separately pinning canonical HTTPS.
- Prove routes, assets, TLS, redirects, and unknown-path behavior for static sites.
- For runtime sites, parse exact JSON `status` and full `revision` equality.

### Gate 4: DNS cutover

- Complete Gate 3 first.
- Obtain explicit approval for one exact DNS mutation, covering every reviewed address record for that hostname.
- Change the reviewed DNS-only origin records — the `A` and the `AAAA` when both are published — to the new VPS, and change nothing else. Leaving one address family on the old host is a partial cutover, not a safer one.

### Gate 5: Observation

- Compare authoritative, fresh recursive, and possibly stale resolver answers.
- Monitor the new and old hosts for the agreed observation window.
- Retain the old host and exact rollback target throughout the window.

### Gate 6: Human acceptance

- Complete the observation window first.
- The named owner personally checks representative desktop and mobile behavior.
- Forms, navigation, content, authentication, or other business-critical journeys are checked as applicable.
- The owner explicitly records acceptance.

Rollback is cross-cutting across all post-activation gates, not a replacement for Gate 5. Before cutover, restore the application target if Gate 3 fails. After cutover, restore the recorded application and DNS targets while keeping the old host available as caches converge.

Automation cannot grant Gate 6. Do not label a launch complete merely because the endpoint returned HTTP 200.

If any gate fails, stop the state transition. Diagnose at that layer, preserve evidence, and choose either a bounded fix or the recorded rollback.

## Phase 7: Operate and eventually retire the site

### 1. Observe after cutover

For the agreed observation window:

1. Monitor Caddy and application logs without exposing secrets or personal data.
2. Check certificate issuance and renewal status.
3. Repeat representative public probes.
4. Watch resource capacity: disk, memory, CPU, inode use, and container image storage.
5. Confirm neighboring sites remain healthy.
6. Keep the old hosting target intact until the owner accepts the launch and the rollback window closes.

### 2. Maintain the shared VPS

Establish an administrator schedule for:

- Ubuntu security updates and supported-release upgrades.
- Caddy, Podman, and module updates.
- Credential review and rotation.
- Firewall and authorized-key review.
- Backup and restore testing for any persistent data.
- Disk and image-retention review.
- Certificate and domain-renewal monitoring.
- Recovery-owner review.

Static release retention and runtime image pruning are different operations. Only the bounded retention included in an explicitly approved static activation may occur automatically; other deletion and pruning requires its own review and approval.

### 3. Roll back when needed

Use the exact playbook procedure for the chosen lane:

- Static rollback re-points the active release to the recorded previous full Git SHA.
- Runtime rollback activates the recorded previous immutable image digest.
- DNS rollback restores the exact old record value, proxy state, and TTL decision.

After rollback, rerun the server, origin, and public checks. Record the incident and do not remove the failed release until diagnosis and retention decisions are complete.

### 4. Retire the old target deliberately

Only after the observation window and human acceptance:

1. Confirm the rollback window is closed by the owner.
2. Preserve required backups and records.
3. Remove obsolete DNS records only through an explicit checkpoint.
4. Revoke credentials that served only the old target.
5. Cancel old hosting only after current billing and data-retention effects are reviewed and approved.
6. Update the ownership and recovery record.

Retirement is a separate production and spending decision. A successful launch does not silently authorize deletion or account cancellation.

## Administrator handoff template

Copy this into the launch record and return only non-secret evidence:

```text
Operating mode: advisory | gated | strictly advisory
Administrator owner:
Backup owner:
Git root, branch, and full revision:
Registrable domain:
Canonical hostname:
Selected lane and evidence:
Current launch state:
Completed checkpoints:
VPS resource, region, and public IP confirmation:
Displayed cost approved by:
Operator account:
Unprivileged deploy account:
Current DNS target and proxy state:
Planned DNS target and proxy state:
Credentials created (names and scopes only):
Credential storage destinations (descriptions only):
Previous static SHA or runtime digest:
Build gate evidence:
Server gate evidence:
Origin gate evidence:
Public endpoint gate evidence:
Rollback gate evidence:
Observation window:
Human acceptor and acceptance status:
Old-target retirement decision:
Remaining approvals:
Blocker or open risks:
Next single action:
```

## Official references

Last verified: **2026-08-18**. Provider interfaces and requirements can change; recheck these primary sources before an irreversible or paid action.

### DigitalOcean

- [Enable two-factor authentication](https://docs.digitalocean.com/platform/accounts/2fa/)
- [Create a Droplet](https://docs.digitalocean.com/products/droplets/how-to/create/)
- [Provide user data during Droplet creation](https://docs.digitalocean.com/products/droplets/how-to/provide-user-data/)
- [Create a Cloud Firewall](https://docs.digitalocean.com/products/networking/firewalls/how-to/create/)
- [Configure Cloud Firewall rules](https://docs.digitalocean.com/products/networking/firewalls/how-to/configure-rules/)

### Cloudflare

- [Enable two-factor authentication](https://developers.cloudflare.com/fundamentals/user-profiles/2fa/)
- [Configure account recovery](https://developers.cloudflare.com/fundamentals/user-profiles/account-recovery/)
- [Register a domain](https://developers.cloudflare.com/registrar/get-started/register-domain/)
- [Create an API token](https://developers.cloudflare.com/fundamentals/api/get-started/create-token/)
- [Create DNS records](https://developers.cloudflare.com/dns/manage-dns-records/how-to/create-dns-records/)

### GitHub

- [Configure two-factor authentication recovery methods](https://docs.github.com/en/authentication/securing-your-account-with-two-factor-authentication-2fa/configuring-two-factor-authentication-recovery-methods)
- [Manage deployment environments](https://docs.github.com/en/actions/how-tos/deploy/configure-and-manage-deployments/manage-environments)
- [Use secrets in GitHub Actions](https://docs.github.com/en/actions/how-tos/write-workflows/choose-what-workflows-do/use-secrets)
- [Configure package access and visibility](https://docs.github.com/en/packages/learn-github-packages/configuring-a-packages-access-control-and-visibility)
- [Secure use of GitHub Actions](https://docs.github.com/en/actions/reference/security/secure-use)
