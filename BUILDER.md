# OpenBot fork builder

Builders change tracked files. Read this before creating a branch or worktree.

This file owns the branch, pull request, merge, and worktree flow for the
`mda-co/openbot` fork. Trunk is `mda`, not the upstream `main`. The upstream
product rules in `AGENTS.md`, `CONTRIBUTING.md`, and `docs/` still apply.

## Branch and PR policy

- **Trunk:** Trunk is the repository default branch, `mda`. Never commit or push
  directly to `mda`; never force-push `mda`. Start each task from the latest
  `mda` after `git fetch --prune`. Upstream `openbot-hub/openbot` uses `main`;
  work sent upstream follows `CONTRIBUTING.md` and targets `main`.
- **Topic branches:** One short-lived topic branch per pull request, named
  `feat/<topic>`, `fix/<topic>`, or `chore/<topic>`. Keep one focused PR per
  concern and state what changed, why, tests run, and risks. Commit as you work;
  do not rewrite branch history after review starts. If trunk moves, bring it
  into the topic branch without force-pushing shared branches. CI must pass
  before merge.
- **Merging:** Bots never merge on their own initiative. A bot may ask Matt for
  explicit permission to merge a specific feature, fix, or PR. If Matt
  explicitly approves, the bot uses GitHub **Squash and merge** and deletes the
  head branch; otherwise Matt reviews and merges in GitHub. No auto-merge unless
  Matt explicitly sets it up for that repository.
- **Local and remote builders:** The same branch, PR, merge, and cleanup rules
  apply to local agents on Matt's machine and remote bots. The only difference
  is who merges: Matt can merge in GitHub, bots ask permission first.
- **Worktrees:** Worktrees are optional working copies. Each person or bot uses
  at most one worktree per repo at a time and reuses it across topics, or works
  from a dedicated clone. After a PR merges or a branch is abandoned, delete the
  topic branch, remove its worktree if any, and run `git fetch --prune` and
  `git worktree prune`. Never delete or clean someone else's worktree or dirty
  files.
- **Deployment history:** Use tags or releases for deployment history, not
  long-lived branches.

## Standard flow

Run commands from the repository root. `<remote>` is the Git remote that points
at GitHub (`origin` in a clone of `mda-co/openbot`).

```bash
git fetch --prune <remote>
git switch -c feat/<topic> <remote>/mda
# work, verify, commit as you go
git push -u <remote> feat/<topic>
```

Open one focused PR into `mda`. State what changed, why, tests run, and risks.
Push only the topic branch, never `mda`. If `mda` moves while the PR is open,
bring it into the topic branch (for example, `git fetch --prune <remote>` then
`git merge <remote>/mda`) without force-pushing shared branches.

After the PR merges or the branch is abandoned, clean up:

```bash
git fetch --prune <remote>
git worktree remove <worktree-path>   # only if you used a worktree
git branch -D feat/<topic>
git worktree prune
```

`git worktree remove` refuses when tracked or untracked changes remain; resolve
or move them before removal. It does not delete the branch.

## Fork workflow notes

- Open a PR only when asked, as `AGENTS.md` says. Use
  `.github/PULL_REQUEST_TEMPLATE.md` and write comments as the developer
  without mentioning AI, agents, or skills.
- Most GitHub workflows in `.github/workflows/` target upstream `main`,
  including `ci.yml`, `changelog.yml`, and `main-history.yml`.
  `norbiai-review.yml` and `cla.yml` also respond to pull requests against
  other branches; `mda-desktop.yml` runs on pushes to `mda` that touch
  `mda/desktop/**` or by manual dispatch. A docs-only fork PR can therefore
  lack the normal CI suite; run the relevant focused checks locally, report
  them in the PR, and note the gap as a risk. When CI does run, it must pass
  before merge. Matt applies branch protection and workflow settings in GitHub.
- `CONTRIBUTING.md` describes upstream `openbot-hub/openbot` specifics: what
  you can send (approved-issue requirement for new features and behavior
  changes from outside the organization), the pull request process, CLA,
  dependencies, licensing, and writing guides. Follow those rules; for fork
  PRs use `mda` where `CONTRIBUTING.md` says `main`, and never sign or send the
  CLA for another author. A PR sent upstream still targets `main`.
- Do not commit generated `out`, `dist`, coverage, local browser profiles,
  Electron `userData`, CLI state, `.env` files, credentials, real
  conversations, or user attachments.

## Checks and tests

Follow `AGENTS.md#checks` and `AGENTS.md#tests`. Do not run broad checks
locally (`bun run lint`, `bun run typecheck`, `bun run format`,
`bun run typecheck:mobile`, or parallel checks); leave broad validation to CI.

1. In a fresh worktree, run `bun install --frozen-lockfile` first.
2. Run focused tests one at a time on one worker: `bun run test:changed`,
   `bun run test:related -- <source>`, or `bun run test:desktop -- <path>`.
3. Run one matching typecheck project (`bun run typecheck:node`,
   `bun run typecheck:renderer`, or the changed workspace's `typecheck`).
4. Lint changed files only with
   `biome check --write --max-diagnostics=none <paths>`.
5. Never bypass `.githooks/pre-commit` with `--no-verify`.
6. For Markdown-only changes, run `bun run check:doc-links` when Bun is
   available; report if the check could not run.

Prefer E2E scripts (`scripts/*-e2e.ts`) over unit tests as `AGENTS.md#tests`
requires. Write release notes in `changelog.d/<branch>.md` (or
`apps/mobile/changelog.d/<branch>.md` for iPhone) for product changes that need
them; see `docs/RELEASING.md`. Report focused checks only.

## Upstream OpenBot rules that still apply

- **Non-negotiable rules:** Read `AGENTS.md#non-negotiable` and
  `CONTRIBUTING.md#security-sensitive-changes` before changing security
  boundaries. Keep irreversible migrations, the 60-day Team API support window,
  the renderer-to-main trust boundary, secret redaction, and the PolyForm
  Noncommercial 1.0.0 license unchanged unless a developer explicitly decides
  otherwise.
- **Change rules:** Follow `docs/architecture/change-rules.md` and the nested
  `AGENTS.md` for each area you change. Keep change boundaries, provider
  isolation, contract rules, shared UI and phone-screen rules, comment rules,
  i18n, and joined-server behavior from `AGENTS.md`.
- **Security-sensitive changes:** Preserve the boundaries and tests in
  `CONTRIBUTING.md#security-sensitive-changes` (Electron sandboxing and IPC
  validation, attachment checks, queue durability, browser preload exposure,
  secret redaction, child-process cleanup). New privileges or network surfaces
  need a threat-model note in the PR.
- **Dependencies and licensing:** Keep the platform and existing dependencies
  where possible; new dependencies must remove more complexity than they add,
  have a compatible license, and be justified in the PR. Keep the CLA and
  contribution rules in `CONTRIBUTING.md`.

## Recommended GitHub settings (Matt applies in GitHub)

Protect `mda`; require pull requests and CI; require linear history; block
force pushes and deletions; allow **Squash and merge** only; automatically
delete head branches.
