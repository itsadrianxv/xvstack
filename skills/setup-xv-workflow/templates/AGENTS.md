# __PROJECT__

__ONE_LINER__

Local untracked `AGENTS.md` (excluded via `.git/info/exclude`). Edit source code only in Windows git worktrees via absolute paths (`git -C`); run builds, checks, and tests in WSL.

## Local Config

- **Primary branch / remote**: `__PRIMARY_BRANCH__` · `remote: __REMOTE__` (never merge PRs or mark draft PRs ready without explicit user approval; when `remote: none`, never push or open PRs — squash-merge `feat/<feature>` into `__PRIMARY_BRANCH__` only with explicit user approval).
- **WSL verification (`__DISTRO__`)**: wrap full checks/merges in `scripts/_with-lock.ps1`; run targeted tests/lint via `scripts/_wsl-run.ps1`; see `.agents/skills/run-ticket/reference/commands.md`. *(Add non-default verify entry, subset command, or `__WSL_CLONE__` note only if needed.)*
- **Docs**: `docs/agents/issue-tracker.md` (`.scratch/` tracker & waves), `docs/agents/domain.md` (`GLOSSARY.md` / `docs/adr/`). *(Prepend authoritative tracked repo docs such as `CLAUDE.md`/`CONSTITUTION.md` and append `docs/agents/testing-policy.md` if present.)*

## Model Configuration

*(Use `inherit` to follow the caller's default; collapse into one bullet when all roles share a single model.)*

- **Execution** (`run-ticket`, `prototype`, `task`): `__EXEC_MODEL__`
- **Grilling** (`grilling`): `__GRILLING_MODEL__`
- **Research** (`research` tickets & subagents): `__RESEARCH_MODEL__` · concurrency limit: `__RESEARCH_LIMIT__`
- **Code review** (`code-review` parallel axes): `__REVIEW_MODEL__`

## Guardrails

- **Secrets & external boundaries**: never open, print, commit, or implicitly load `.env`/`.env.*` (except `*.example`) or credential files; redact secrets in logs/output.
- **Git hygiene**: never run `git clean -fdx` (destroys `.git/info/exclude` local harness files); never commit directly on `__PRIMARY_BRANCH__`; never rebase/force-push `feat/<feature>` (or `feat/<feature>-w<N>`).
- **Project guardrails**: *(Add only non-automated operational/data/safety rules here; push mechanical checks into linters, tests, or `.git/hooks/` and delete prose once enforced.)*

## Coding Standards

*(Read by `code-review` Standards axis alongside any tracked repo standards. Keep genuine judgment calls only — omit rules already enforced by linters, formatters, or `_verify-worktree.sh`.)*

- **Design & boundaries**: __DESIGN_STANDARDS__
- **Layout & testing**: __LAYOUT_STANDARDS__

## Language Rules

- **User chat**: English.
- **Local `.scratch/` specs, maps, tickets**: __SCRATCH_LANG__
- **Git commits, PRs, code & repo docs**: __REPO_TEXT_LANG__
