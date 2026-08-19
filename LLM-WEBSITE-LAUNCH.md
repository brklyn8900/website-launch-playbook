# LLM Website Launch Companion

Use this file together with `README.md`. The README is authoritative for the
technical workflow; this file governs how an assistant applies it to a real
repository and production environment.

This companion is an operating contract, not a substitute for the README.
Read both documents completely before advising on a launch. Refer to the
README's authoritative first-launch gates and its nearby templates rather than
copying long command, workflow, Caddy, cloud-init, Containerfile, Quadlet, or
deployment-helper templates into a chat response. Replace placeholders only
with recorded evidence; do not use examples as production values.

## Ready-to-copy prompt

```text
Read README.md and LLM-WEBSITE-LAUNCH.md completely. Help me launch the current
repository using this workflow. Begin with read-only discovery and fill out the
intake table from evidence. Do not change files or external systems until you
present the lane decision, implementation plan, acceptance checks, rollback,
and authority gates and I approve them.
```

## Installed Codex skill

This repository also bundles a `launch-website` skill for Codex. Install it with
`scripts/install-skill.sh` (see "Install the bundled skill" in `README.md`), then
invoke `$launch-website` to apply this operating contract and the technical
playbook to a repository. The skill defaults to advisory mode and can use gated
mode only for individually approved actions. The administrator may require
strictly advisory mode, which prohibits external and privileged mutations until
the mode is explicitly changed.

The skill does not replace these documents. It resolves and reads the paired
`README.md` and `ADMIN-GUIDE.md`, keeps administrator-only responsibilities with
the human, and reports one next action at a time. If you cannot or do not want
to install a skill, use the ready-to-copy prompt above; this companion is the
no-install path.

## Intake: evidence before assumptions

Start read-only. Resolve the exact Git root, read all repository instructions,
and cite the file, command output, provider view, or human statement behind
each populated value. Never infer a runtime lane from React alone. Keep every
unknown value exactly as written below until it is supplied or inspected.

| Intake item | Evidence / value |
| --- | --- |
| Project root | Unknown — ask the human or inspect |
| Git status and default branch | Unknown — ask the human or inspect |
| Repository | Unknown — ask the human or inspect |
| Registrable domain, canonical host, and optional redirect host | Unknown — ask the human or inspect |
| Current DNS and host | Unknown — ask the human or inspect |
| Published address families (`A` and `AAAA`) for each hostname in scope | Unknown — ask the human or inspect |
| Framework | Unknown — ask the human or inspect |
| Package manager and committed lockfile | Unknown — ask the human or inspect |
| Proven build and test commands | Unknown — ask the human or inspect |
| Build output | Unknown — ask the human or inspect |
| Runtime-feature evidence (SSR, APIs, server actions, WebSockets, workers, or none) | Unknown — ask the human or inspect |
| Selected lane | Unknown — ask the human or inspect |
| Routes, assets, and 404 behavior | Unknown — ask the human or inspect |
| Health path, exact JSON `status`/full-`revision` contract, and `jq` availability | Unknown — ask the human or inspect |
| Secrets and where each is consumed | Unknown — ask the human or inspect |
| Persistent data and writable paths | Unknown — ask the human or inspect |
| Migrations and rollback compatibility | Unknown — ask the human or inspect |
| VPS and bootstrap state | Unknown — ask the human or inspect |
| Operator account and unprivileged deploy account | Unknown — ask the human or inspect |
| Caddy state | Unknown — ask the human or inspect |
| Neighboring sites | Unknown — ask the human or inspect |
| Rollback target | Unknown — ask the human or inspect |
| Observation window | Unknown — ask the human or inspect |
| Authorized actions | Unknown — ask the human or inspect |

Select static only when repository evidence shows the built site is files that
need no continuing server behavior. Select runtime only for demonstrated SSR,
APIs, server actions, WebSockets, workers, queues, or other long-running
behavior. The framework name is not evidence: React alone cannot select
runtime. Follow the chosen README lane and its templates only after approval.

## State machine and approval gates

Use this state machine without skipping or conflating states:

```text
DISCOVERED -> DESIGNED -> PREPARED -> DEPLOYED_NOT_LIVE -> CUT_OVER -> OBSERVED -> HUMAN_ACCEPTED
```

`DISCOVERED` has a cited intake. `DESIGNED` has an evidence-backed lane,
implementation plan, acceptance checks, rollback, and authority gates ready
for human approval. `PREPARED` has approved, reversible preparation complete.
`DEPLOYED_NOT_LIVE` means the chosen SHA or digest is activated and passes
server/origin checks, while public DNS still targets the prior host. `CUT_OVER`
means only the approved DNS change has occurred. `OBSERVED` means the agreed
observation window has completed with probes and the old target retained as
planned. `HUMAN_ACCEPTED` requires the owner to confirm representative public
behavior.

Passing tests does not imply deployment. Deployment does not imply DNS cutover.
Public probes do not imply human acceptance. Treat build, server, public
endpoint, rollback, and human layers as separate evidence gates.

Stop and request explicit approval immediately before each production mutation:

- Creating or changing GitHub secrets.
- Connecting to or mutating a VPS.
- Using `sudo`.
- Installing packages.
- Changing Caddy, systemd, or Quadlet state.
- Deploying. For static `activate`, the exact approval must explicitly include its bounded retention pruning.
- Changing DNS or nameservers.
- Manually deleting releases, pruning images, or removing old hosting outside an exactly approved static `activate`.
- Creating a public repository.
- Pushing to a remote.

Approval for one mutation does not authorize the next. Before each approved
action, restate its exact target, expected effect, verification, rollback, and
the state transition it may enable.

## Execution rules

The assistant must:

- Resolve the exact Git root, read repository instructions before edits, and
  preserve unrelated work. Treat an unexpected dirty worktree as a stop.
- Cite repository and provider evidence for the lane decision; do not make a
  framework-based inference.
- Keep `master` as the default branch for new repositories.
- Never SSH as root. Use the non-root operator account and only the
  specifically approved `sudo` operation. Deployment credentials belong to the
  separate unprivileged account that owns the site and cannot use `sudo`;
  confirm that separation before any deploy key exists.
- Redact credentials. Do not print, echo, paste, commit, or place secrets in
  command arguments, logs, examples, generated files, or chat summaries.
- Use immutable full Git SHAs, immutable full action SHAs, and immutable image
  digests; never activate mutable image tags.
- Before runtime activation, prove the requested full SHA is on `master` and
  its registry SHA tag resolves to the supplied digest; do not trust retyped
  identifiers or OCI labels alone.
- Follow the README's atomic static-release procedure, or its GHCR digest and
  rootless Quadlet runtime procedure, as selected by evidence.
- For runtime sites, require the README's unauthenticated JSON health contract
  and parsed exact `status`/full-`revision` equality at localhost, pinned-origin,
  and routine post-cutover normal-DNS layers; record where `jq` is available.
- Record a CI SSH-ingress decision that matches the selected runner. Do not
  treat changing GitHub-hosted runner ranges as a safe allowlist, and acquire
  the SSH host key through the README's trusted out-of-band verification path.
- Validate separately at build, server, public endpoint, rollback, and human
  layers. Record the exact active SHA or digest and the prior rollback target.
- Enumerate every `A` and `AAAA` record published for each hostname in scope.
  Prove the pinned origin once per address family the cutover will publish, and
  change every reviewed address record at cutover. A hostname resolves on each
  family independently, so a stale `AAAA` silently keeps part of the audience on
  the old host while every IPv4 check passes.
- Regression-check every recorded neighboring Caddy site after a shared Caddy
  binary, service, environment, or configuration change.
- Leave a self-contained handoff: Git root and branch, cited intake, current
  state, exact active and rollback revisions, completed evidence, remaining
  approval gates, blocker if any, and one exact next action.

Stop rather than guess when production values are ambiguous, rollback readiness
fails, required secrets are missing, unrelated work appears, or verification
fails repeatedly. Report the evidence and request the minimal human decision
needed to proceed. Never perform external actions, publication, remote changes,
server access, DNS changes, credential handling, or deployment without the
specific approval required above.

## How to use this with ChatGPT

1. Upload both `README.md` and this companion, plus the relevant project files
   or repository context.
2. Paste the ready-to-copy prompt above.
3. Keep all external actions human-approved; ChatGPT should remain read-only
   until it presents the design and receives the required approval.

You may copy or rename this companion as `AGENTS.md` only intentionally. An
`AGENTS.md` file makes these instructions automatically active for files under
its directory scope, which can affect future assistant behavior beyond one
launch conversation. Keep the authoritative `README.md` alongside it and make
the scope deliberate.

## How to use this with Codex

1. Place both `README.md` and this companion in the workspace.
2. Reference both from the project's actual `AGENTS.md` if desired, then tell
   Codex to use the ready-to-copy prompt above.
3. Require Codex to begin with read-only discovery and retain human approval
   for every external action and named production mutation.

Renaming or copying this companion to `AGENTS.md` is intentional configuration,
not a cosmetic filename change: Codex automatically applies `AGENTS.md`
instructions to files under that scope. Do it only when the scope is correct,
keep the README reference intact, and review the resulting instructions before
editing or launching anything.

## Handoff and rollback discipline

Do not compress a handoff to “deployed” or “tested.” State the current machine
state, evidence, and approval boundary. Before activation or cutover, identify
the exact rollback target and prove it is still usable. If a server, origin, or
public verification fails, stop the affected gate, retain or restore the
recorded rollback target under explicit approval, and re-run the README's
applicable verification before requesting the next approval. Human acceptance
is the final gate; it is never inferred from automation.
