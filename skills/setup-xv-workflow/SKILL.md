---
name: setup-xv-workflow
description: "Install or update the xv agent workflow in a new or legacy repository: AGENTS.md, human-only HINTS.md, WSL verification and lock scripts, local tracker docs, optional WSL clone, and per-repo skill copies."
disable-model-invocation: true
---

# Setup XV Workflow

Install the xv workflow into a **new or existing (legacy)** repository: source code is edited in Windows git worktrees, builds and tests run in WSL mirrors under a machine-wide RAM lock, tickets live locally in `.scratch/<feature>/`, and `dispatch-tickets` runs frontier tickets in parallel.

This setup is prompt-driven: explore first, report findings, then walk through sections in order, leading each question with a recommended default. Converse with the user in English. Skip sections already satisfied and say so. Never commit automatically; leave tracked edits for the user to review and commit.

**Out of scope**: creating the GitHub repository, writing CI workflows, authoring `GLOSSARY.md`/ADR content, or opening the first feature PR.

## Sources

- Scripts and templates: this skill folder (`scripts/`, `templates/`, `templates/docs/`).
- Skills copied into the target repo: `<xvstack>/skills/` (every folder except `setup-xv-workflow`).

## Section 0: Explore

Inspect the target repository before asking anything:

- `git rev-parse --show-toplevel`, primary branch name (`main` / `master`), and `git remote -v`.
- Existing repo docs: `CLAUDE.md`, `CONSTITUTION.md`, `CONTRIBUTING.md`, `CODING_STANDARDS.md`, `AGENTS.md`, `HINTS.md`. Note whether this is a **new (greenfield)** or **existing (legacy)** codebase.
- Existing domain/agent docs: `GLOSSARY.md`, `GLOSSARY-MAP.md`, `docs/adr/`, `docs/agents/`, `.scratch/`.
- Existing scripts: `scripts/_*`, `scripts/verify.sh`, `.justfile`, `Makefile`, `CMakeLists.txt`, `pyproject.toml`, `package.json`, `Cargo.toml`, etc.
- Ignore files: `.git/info/exclude` and `.gitignore`.
- Installed skills: `.agents/skills/`.
- Monorepo signals (`pnpm-workspace.yaml`, `workspaces` in `package.json`, multiple `packages/*/src`).

Present a concise status table (present / missing / stale) and state whether the repo looks greenfield or legacy.

## Section 1: Project basics & environment

Confirm defaults one short block at a time:

1. **Project name**: directory name (lowercase slug preferred for WSL build directory `~/build/<project>`).
2. **One-line description**: first line of `AGENTS.md`.
3. **Remote**: GitHub `owner/name`, or `none` (local-only workflow without push/PR). If set, verify reachability via `gh repo view <owner/name>`.
4. **Paths & WSL**:
   - Windows main worktree (current repo root)
   - WSL distro (default `Ubuntu`)
   - xvstack source checkout (default `D:\课外项目\xvstack`)
   - **Optional WSL git clone**: ask explicitly whether this project needs a persistent WSL git clone (for running services or E2E directly in WSL, e.g., `~/coding_projects/<project>`). Default: **no** (mirror-only under `~/build/<project>/` is enough for building and testing).

## Section 2: Model configuration

Ask the user to pick the **model + reasoning effort** (or `inherit` to use the caller's default) for each of the four distinct agent roles. Record all four in `AGENTS.md`:

1. **Execution (`run-ticket`, plus `prototype` and `task` tickets dispatched by `dispatch-tickets`)**: model + reasoning effort.
2. **Grilling (`grilling` tickets dispatched by `dispatch-tickets`)**: model + reasoning effort.
3. **Research (in-session research subagents and `research` tickets)**: model + reasoning effort + optional max concurrent subagents.
4. **Code review (the two parallel Standards/Spec subagents in `code-review`)**: model + reasoning effort.

## Section 3: Verification entry & toolchain

All builds and tests run inside WSL through `scripts/_verify-worktree.sh`, which mirrors the selected Windows worktree to `~/build/<project>/<slot>/src`, exports `XV_BUILD_DIR=~/build/<project>/<slot>/build`, and executes the repository's verification entry (default `scripts/verify.sh`).

- **If the repo already has a test/build entry** (legacy repo): ask which command runs full verification (lint + format check + build + tests) and which runs a targeted subset. Create or adapt `scripts/verify.sh` (or record an existing entry path) and note any legacy rules (such as existing `CLAUDE.md` / `CONSTITUTION.md` or known baseline quirks).
- **If the repo is empty (greenfield)**: ask the planned language/toolchain, install the starter `scripts/verify.sh` (or leave it to the first scaffold ticket with `**Test exception:** no-test-entry`), and note the planned toolchain in `AGENTS.md`.

## Section 4: `AGENTS.md` (agent-facing) & `HINTS.md` (human-only)

Keep a strict separation, and keep `AGENTS.md` concise (~25–40 lines) following `writing-for-agents` pruning rules:

- **`AGENTS.md`** is a lean, always-loaded router for agents only. Fill [templates/AGENTS.md](templates/AGENTS.md) with:
  - Project identity (1-liner) + Windows worktree / WSL verification rule.
  - `## Local Config`: primary branch & remote/merge rule, WSL distro & pointer to `scripts/_with-lock.ps1` / `scripts/_wsl-run.ps1` / `.agents/skills/run-ticket/reference/commands.md` (do **not** repeat command tables, branch/worktree layout, or `.git/info/exclude` file lists already owned by skills/git), and one terse `Docs` bullet listing authoritative repo docs (`CLAUDE.md`, `CONSTITUTION.md`, `CONTRIBUTING.md`, if any — never overwrite them) alongside `docs/agents/*`.
  - `## Model Configuration`: compact bullets for the four roles from Section 2 (collapse to one bullet when all roles share a single model).
  - `## Guardrails`: only non-automated operational, security, and git hygiene rules (secrets, `git clean -fdx`, no direct primary commits, no rebasing/force-pushing `feat/<feature>`, plus project-specific rails). Push mechanical rules into linters, tests, verify scripts, or `.git/hooks/` and omit prose once enforced.
  - `## Coding Standards` (read by `code-review`): genuine judgment calls only — omit rules already enforced by linters, formatters, or `_verify-worktree.sh`.
  - `## Language Rules`: user chat, `.scratch/`, and repo/commit language.
  - **Do not** duplicate `docs/agents/*` in a separate `## Agent skills` section, and **do not** point agents to `HINTS.md` from `AGENTS.md`.
- **`HINTS.md`** is for the **human only** (agents never read it). Fill [templates/HINTS.md](templates/HINTS.md) as a concise personal runbook reminding the user how to kick off planning, run `dispatch-tickets`, handle manual checkpoints (SIM/E2E/reviewers), and close a feature in this repo.

If either file already exists, summarize the proposed diff and confirm before overwriting.

## Section 5: Scripts & optional local git hooks

Copy scripts from `scripts/` into `<repo>\scripts\` (ten with a remote, nine without — skip `_merge-sync.ps1` when remote is `none`):

- `_with-lock.ps1` (machine-wide verification lock + per-repo tracker lock; supports `-Stdin`)
- `_worktree.ps1`
- `_waves.ps1` (shared PR-wave manifest parser and atomic updater; supports optional `**Branch prefix:**`, default `feat`)
- `_verify-worktree.sh` (ensure **LF** line endings! Supports `incremental`, `clean`, `hygiene`, `run`/`sync-exec`, `exec`, `sync-exec-b64`, `exec-b64`, and `cleanup`; resolves `waves.md` `**Branch prefix:**`, preserves `.env*.example`, exempts `.bat`/`.cmd` CRLF, falls back to untracked `$main_dir/$entry` verify scripts, and rejects reserved feature slugs)
- `_wsl-run.ps1` (Base64 + `-Stdin` targeted WSL command wrapper avoiding PowerShell quote/CRLF issues)
- `_ticket.ps1` (atomic locked ticket CLI for `claim`/`comment`/`tick-ac`/`ready`/`stop`/`wait-human`/`resolve`/`set-status`/`abandon`/`publish`/`rewire`; rejects reserved feature slugs)
- `_merge-ticket.ps1` (resolves wave integration branch and optional `**Branch prefix:**` / `-BranchPrefix`, rejects reserved feature slugs, and enforces zero unchecked AC boxes before verification/merge)
- `_merge-branch.ps1` (locked rebase + WSL verify + ff-only merge for ad-hoc non-ticket branches; supports `**Branch prefix:**` / `-BranchPrefix` and rejects reserved feature slugs)
- `_merge-sync.ps1` (remote only; supports single-PR features, `sequential` waves, and `sub-pr` waves)
- `_lint-tickets.ps1` (ticket & `waves.md` lint run by `to-tickets` / `_ticket.ps1 publish` and by the dispatcher on warnings; rejects reserved feature slugs)

Replace every `__TOKEN__` (`__PROJECT__`, `__DISTRO__`, `__WSL_CLONE__`). Verify:
- No `__` placeholders remain in installed scripts.
- `_verify-worktree.sh` has LF line endings (no `\r`).
- Lock dry-run succeeds: `pwsh -NoProfile -File scripts/_with-lock.ps1 -CommandLine "Write-Output ok"` prints `ok` and exits 0.

**Optional local git hooks** (recommended to enforce mechanical guardrails instead of relying on prose): copy [templates/hooks/pre-commit](templates/hooks/pre-commit) into `<repo>\.git\hooks\pre-commit` (replacing `__PRIMARY_BRANCH__`, removing any path the repo intentionally tracks in git, and keeping LF endings). When `remote` is `none`, also copy [templates/hooks/pre-push](templates/hooks/pre-push) into `<repo>\.git\hooks\pre-push` (LF endings). Skip or confirm before overwriting if a hook already exists.

## Section 6: Ignore rules

- **`.git/info/exclude`** (local, uncommitted): append missing workflow entries idempotently:
  `AGENTS.md`, `HINTS.md`, `GLOSSARY.md`, `/.agents/`, `/.worktrees/`, `/.scratch/`, `/docs/adr/`, `/docs/agents/`, `scripts/_*`, `tmp/` (omit any entry the repository already tracks in git, such as tracked `docs/adr/` or `AGENTS.md`).
- **`.gitignore`** (tracked): append missing build/secret entries (`build/`, `data/`, `.env`, `.env.*`) only if not already covered, and tell the user to commit `.gitignore`.

## Section 7: `docs/agents/`

Write files from `templates/docs/` into `<repo>\docs\agents\`:

- `docs/agents/issue-tracker.md` (local `.scratch/<feature>/` tracker protocol — always local regardless of remote).
- `docs/agents/domain.md` (single-context `GLOSSARY.md` + `docs/adr/` by default; confirm multi-context `GLOSSARY-MAP.md` only if monorepo signals were found).
- `docs/agents/testing-policy.md` *(optional — install and customize when the repo has stateful lifecycles, persistence/migrations, concurrency, queues/quotas, clocks/cutoffs, or auth/protocol boundaries; activates `INV-*`/`F-*` spec tables and the 3rd Adversarial review axis)*.

## Section 8: Skills

Copy every skill directory from `<xvstack>/skills/` into `<repo>/.agents/skills/`, excluding `setup-xv-workflow`. If local skill copies already exist and differ, list the differing names and ask once whether to overwrite all from xvstack or keep local copies.

Grep the copied skills for stale project names (`spica`, `tickthing`, `speedrun`) or leftover `__TOKEN__` strings; if any appear, fix them in `<xvstack>` first.

## Section 9: Optional WSL clone

Only if the user answered **yes** in Section 1: check if the WSL clone exists; if missing, clone it inside WSL (`wsl.exe -d <distro> --exec bash -lc "git clone <source> <wsl-clone>"`) and create `data/` if needed.

## Section 10: Verify

Report a checklist confirming:

1. Scripts installed (`10` with remote, `9` without), zero `__` tokens, LF endings on `.sh` (and any installed `.git/hooks/*`) files, lock dry-run exited 0.
2. Concise `AGENTS.md` (with all 4 model roles), `HINTS.md` (human-only), `docs/agents/issue-tracker.md`, `docs/agents/domain.md`, and optional `docs/agents/testing-policy.md` written.
3. `.git/info/exclude` updated without clobbering tracked repo files.
4. `.agents/skills/` populated cleanly from `<xvstack>/skills/`.
5. Optional WSL clone created (or explicitly skipped).
6. Next steps for the user: review/commit `.gitignore` (and `scripts/verify.sh` if tracked), then start planning with `$grill-with-docs` or `$wayfinder`.
