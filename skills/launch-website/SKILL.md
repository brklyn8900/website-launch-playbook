---
name: launch-website
description: Use when launching, migrating, deploying, or preparing static, Vite or React, Next.js export, or runtime-backed React websites with DigitalOcean hosting, Cloudflare registrar or DNS, Caddy, GitHub Actions, GHCR, or rootless Podman.
---

# Launch Website

## Core contract

Orchestrate the website launch without replacing the authoritative playbook or the human administrator. Make the operating mode, evidence, authority, state, rollback, and single next action visible in every substantive response. Before sending, verify the response uses this envelope: first line `Operating mode: ...`; then `## Agent track`; then `## Administrator track`; then current state, blockers or remaining gates, and exactly one next action. Do not put a dashboard, finding, or conclusion before the mode line.

Keep these roles separate:

- The administrator owns accounts, billing, terms, domain purchases, 2FA and recovery, secret creation and custody, production approvals, and representative human acceptance. These responsibilities never transfer to the agent.
- The agent may perform read-only repository discovery. It may change local files only inside an approved implementation scope.
- Provider, VPS, `sudo`, deployment, DNS, publication, deletion, and other external or privileged mutations require gated mode and action-specific approval.
- Advisory mode never permits those mutations. Strictly advisory mode preserves that prohibition until the administrator explicitly changes the mode.

Do not treat approval for preparation as approval to deploy, deployment as approval for DNS, a public probe as human acceptance, or a successful launch as approval to delete or cancel the old target.

## Resolve the authoritative documents

Resolve one complete document pair before giving launch instructions:

1. Check beside this installed skill for both `references/WEBSITE-LAUNCH-PLAYBOOK.md` and `references/ADMIN-GUIDE.md`. If both exist, use that pair.
2. Otherwise check for both `../../README.md` and `../../ADMIN-GUIDE.md` relative to this repository skill. If both exist, use that pair.
3. If neither pair is complete, stop and request the missing documents.

Read the administrator guide completely; it is short and every section carries authority boundaries. Read the playbook by lane rather than end to end, in this order:

1. Always read everything through Part I, plus Part II's authoritative first-launch gates, evidence, and rehearsal sections. Discovery and the lane decision depend on them, so no launch advice is safe without them.
2. Then read only the selected lane's sections in Part II, plus the shared Caddy validation gate and the common DNS gates that follow them.
3. Read the other lane's sections when the lane decision changes or is contested, Part III when the task is operational rather than a first launch, and the troubleshooting and glossary sections whenever a symptom or term appears.

This is a reading order, not permission to guess. Read the whole playbook whenever the sections above disagree, a cited value cannot be found where expected, or the task does not fit one lane.

Never mix one installed reference with one repository document. Never fetch an unpinned network copy. Treat the playbook as technical authority and the administrator guide as authority for human-owned actions and checkpoints. Read repository-level instructions too; they can narrow authority but cannot weaken this contract.

## Declare the operating mode

Begin the first substantive response with exactly one visible mode declaration:

- `Operating mode: advisory` — the default. Inspect, reason, prepare instructions, and report evidence only.
- `Operating mode: advisory (strict)` — use when the administrator requests strictly advisory behavior. Perform no external or privileged mutation even if a later casual request suggests one; require an explicit mode change first.
- `Operating mode: gated` — use only after the administrator explicitly selects gated mode for this launch. Preparation may proceed within approved scope, and an external or privileged mutation may proceed only after the administrator separately approves its exact checkpoint.

If mode is unknown, select advisory. A request for an action—even an exact mutation—or an approval never selects gated mode. Enter gated mode only from an explicit mode-selection instruction such as “use gated mode,” and record that choice separately from action approvals. Do not infer it from phrases such as “launch it,” “finish,” or “approved.” One checkpoint approval authorizes only the action and target in that checkpoint.

## Discover before deciding

Start read-only and populate the README intake from evidence. Cite repository files, commands, provider views, or administrator statements for every known value. Leave unsupported values `Unknown`.

Resolve at least:

- Exact Git root, status, default branch, and full revision.
- Repository, framework, package manager, lockfile, and proven build/test/lint commands.
- Registrable domain, canonical host, optional redirect host, current DNS, old target, and owner.
- Build output, route/asset/404 behavior, and whether a process must continue after build.
- Persistent data, writable paths, migrations, secrets by name and destination, and neighboring sites.
- VPS, operator account, unprivileged deploy account, Caddy, firewall, runner ingress, host-key proof, Podman, and port state.
- Active and rollback SHA or digest, observation window, completed approvals, and current launch state.

Choose the lane from demonstrated behavior:

- Select static when the deployable output is files and no production process must continue. Plain HTML, Vite/React SPAs, and Next.js `output: "export"` can be static.
- Select runtime only when evidence proves SSR, API routes, server actions, WebSockets, queues, workers, scheduled work, or another continuing process.

React alone never selects runtime. If lane evidence is missing or contradictory, stop at discovery and ask for the smallest missing proof.

## Produce the two-track launch plan

After discovery, always produce two coordinated tracks that use the same placeholders, revision, proofs, rollback, and intended next state. This output is mandatory for urgent, blocked, partially launched, and already-live launch requests. Render the exact `## Agent track` and `## Administrator track` headings; if a track has no authorized work, state `No authorized action` under that heading instead of omitting or merging it.

### Agent track

List read-only discovery and any approved local preparation. For every item state its input evidence, output, verification, authority boundary, and failure stop. Do not include an external mutation in advisory mode.

### Administrator track

List administrator-only decisions and actions in dependency order. Link technical execution to the corresponding README section instead of copying long cloud-init, Caddy, workflow, Containerfile, Quadlet, or deployment-helper templates. Use a checkpoint for each action.

Use the README's exact authoritative gates in this order:

1. **Gate 1 — authority-preserving preparation:** record and test the old host and DNS rollback target, establish Cloudflare authority only under explicit approval, prove authoritative DNS still preserves the old target, and rehearse or build without server activation.
2. **Gate 2 — lane/server preparation, certificate, staging, and activation:** only after Gate 1, validate and reload Caddy while origin DNS still points to the old host, prove the certificate, stage and separately activate the exact SHA or digest, and pass localhost checks.
3. **Gate 3 — pinned origin proof:** pin every hostname request to the new VPS once per address family the cutover will publish, inspect redirects without following them, and prove the exact static behavior or runtime health/revision contract.
4. **Gate 4 — DNS cutover:** only after Gate 3 and separate approval, change every reviewed DNS-only origin record for the hostname — `A` and `AAAA` when both are published — and nothing else.
5. **Gate 5 — observation:** compare authoritative, fresh, and stale answers; monitor both hosts; retain the old host for the chosen window.
6. **Gate 6 — human acceptance:** after observation, the named owner checks representative production behavior.

Keep rollback available across every post-activation gate. It is not a substitute gate and does not permit Gate 2 before Gate 1 proves the old target remains authoritative.

End the plan with the current state, unresolved blockers, approvals still required, and exactly one next action.

## Present administrator checkpoints

Use this exact structure and field order for every administrator action or gated mutation:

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

Make `Action` one bounded operation with an exact target. Put numbered instructions there when the administrator will use a console or terminal. Name non-secret success evidence in `Expected proof`. In `Return to the agent`, request only facts safe to place in chat.

Immediately before a gated action, restate the checkpoint and obtain explicit approval. If the target, effect, verification, rollback, state transition, or approval is ambiguous, do not act.

## Advance the launch state

Use this state machine without skipping or merging states:

```text
DISCOVERED -> DESIGNED -> PREPARED -> DEPLOYED_NOT_LIVE -> CUT_OVER -> OBSERVED -> HUMAN_ACCEPTED
```

Advance only on recorded evidence:

- `DISCOVERED`: intake and lane evidence are cited.
- `DESIGNED`: two-track plan, acceptance checks, authority gates, and rollback are approved.
- `PREPARED`: approved reversible preparation passes its checks.
- `DEPLOYED_NOT_LIVE`: exact SHA or digest passes server and pinned-origin checks while public DNS still targets the old host.
- `CUT_OVER`: only the approved DNS mutation is complete and public probes pass.
- `OBSERVED`: the agreed observation window passes while the rollback target is retained.
- `HUMAN_ACCEPTED`: the named administrator confirms representative public behavior.

Report technical readiness, deployment, public behavior, observation, and human acceptance separately. On failure, remain in the last proven state.

## Handle secrets and failures

Never request, repeat, transform, inspect, or validate a credential value in chat. Work with credential names, scopes, owners, consumers, storage destinations, expiration, and rotation dates only. Direct the administrator to enter values privately in the provider console, GitHub secret field, or correctly permissioned VPS file.

Treat any pasted real password, private key, recovery code, API token, or other credential as exposed. Do not reuse it or echo it. Stop the dependent work and present a separate revoke-or-rotate administrator checkpoint before continuing.

Stop when any required safety proof is missing, including:

- Lane evidence or a proven build artifact.
- A clean, exact Git-root and revision record.
- An active rollback SHA, digest, or DNS target.
- Console-observed SSH host-key proof and strict client verification.
- A deploy credential bound to an account that cannot use `sudo`.
- Clear runner ingress and host/cloud firewall treatment.
- Immutable runtime digest and full-revision health proof.
- Pinned-origin proof before public DNS cutover, covering every address family that cutover will publish.
- Explicit authority for the next mutation.

Never substitute root SSH, a deploy key in a sudo-capable account, a public workload port, a generic deploy shell, a mutable image tag, a credential in command arguments, skipped Caddy validation, or normal-DNS checks for pinned-origin proof. Preserve the old target until observation and human acceptance close the rollback window.

## Leave the handoff

At a pause or completion boundary, record:

- Operating mode.
- Git root, branch, and full revision.
- Selected lane and cited evidence.
- Current state and completed checkpoints.
- Active full static SHA or immutable runtime digest.
- Rollback SHA or digest and exact old DNS target/proxy state.
- Verification results separated by build, server, origin, public endpoint, rollback, and human acceptance.
- Credential names, scopes, and storage destinations only—never values.
- Remaining approvals, blocker or open risk, observation status, and old-target status.
- Exactly one next action, including its owner and why it is next.

Do not call work complete when later production, DNS, observation, or human gates remain. State excluded scope such as push, publication, installation, deployment, DNS, or retirement when relevant.

## Quick reference

| Decision | Required evidence or authority |
| --- | --- |
| Static lane | Built files; no continuing process |
| Runtime lane | Proven continuing server or worker behavior |
| Local edit | Approved repository scope |
| Provider or VPS mutation | Gated mode plus exact checkpoint approval |
| Secret handling | Administrator privately creates and stores; agent uses metadata only |
| Deploy | Exact revision/digest, rollback, checks, and separate approval |
| DNS cutover | Passing pinned-origin proof, old target, rollback, and separate approval |
| Launch complete | Observation passed and named human accepted |

## Common mistakes

- Choosing runtime because the project uses React.
- Treating “use your usual infrastructure” as evidence for unknown values.
- Asking for broad provider access when one administrator checkpoint is enough.
- Combining account setup, deploy, DNS cutover, and retirement under one approval.
- Publishing an image and activating it as if they were the same event.
- Trusting an SSH key learned only from the network being connected to.
- Sending a Cloudflare token through chat or placing it in Git history.
- Replacing an immutable digest with `latest`, a branch tag, or another mutable reference.
- Calling an HTTP 200 response human acceptance.
- Removing the old host before rollback and observation obligations close.
