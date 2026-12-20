# Repository Policy — QFLIStudio Git Manager

These rules apply to every agent and every contributor working in this repository.
They are versioned so a fresh clone on another machine keeps the same constraints.

## 1. Cloud-only execution

- Do NOT run local builds, tests, analyzers, formatters, benchmarks, code generation, emulators, or native compilation.
- Do NOT run `flutter`, `dart`, `pub`, `gradle`, `cmake`, `ninja`, `cargo`, `npm`, `hvigor`, or any package-manager command that generates output.
- Do NOT install SDKs, dependencies, toolchains, or download build artifacts, caches, or installers into the workspace.
- ALL validation runs on GitHub-hosted runners. Read results with `gh run list`, `gh run view <id>`, `gh run view <id> --log-failed`.
- Inspect source, diffs, and Git metadata locally; keep the checkout free of generated output.

## 2. Search discipline

- Never invoke `rg`, `rg.exe`, ripgrep, or any multi-threaded full-disk scan command.
- Never invoke Everything (`es.exe`, Everything CLI) or any LocalMCP `search_files` / Everything-backed search.
- Inspect code with targeted file reads, or single-file / small-directory lookups only.
- Keep local CPU usage low: no high-concurrency heavy commands and no scanning.

## 3. CI throttling

- At most 2 pull-request pipelines per repository may be running at the same time. Check `gh run list --event pull_request --limit 100` before pushing.
- One push per review round: batch commits, then push once.
- A failed job may be re-run at most once (`gh run rerun <id> --failed`). If it fails again, fix the code.
- Never run `workflow_dispatch`. Never cancel, disable, or delete workflow runs.
- Documentation-only or Trellis-only commits pushed straight to `main` carry `[skip ci]`.

## 4. Branches, PRs, and history

- Code and workflow changes go through a branch and a pull request. Every PR check must be `success` before merge.
- `main` is the only long-lived branch. After a pull request merges, the local and remote feature branch is listed for the user to delete personally; nobody deletes it themselves.
- Commit each logical change separately. Conventional Commits, English imperative mood, subject line at most 72 characters, for example `feat(core): add multi-remote orchestrator`.
- No AI attribution: never add `Co-Authored-By`, `Generated with`, or similar trailers.
- Look at `git status` before every commit. Stage only the files you changed; leave other agents' work untouched.
- Push to GitHub after committing. GitHub is the only remote; verify both fetch and push URLs.

## 5. Scope discipline

- Change only what the task asks for. Do not rename, restructure, restyle, or "improve" unrelated code, UI, copy, defaults, or API behavior.
- Never remove or hide an existing user-facing capability: exports, filters, list modes, buttons, shortcuts, routes.
- When a fix unavoidably touches shared code, stop and report the blast radius before proceeding.

## 6. Workspace hygiene

- Temporary worktrees, repository copies, and scratch files live only under `E:\MyNewProjects\Temp\<repo>-<purpose>-<YYYYMMDD>`.
- Never create `_handoff/`, `_wt/`, or any temporary file inside the project directory or the user home directory.
- DELETE NOTHING YOURSELF. Never run `rm`, `del`, `Remove-Item`, `rmdir`, `git clean`, `git branch -d/-D`, `git push --delete`, `git worktree remove`, or delete any file, directory, branch, or worktree. The only removal-like Git operations allowed are merging a pull request on GitHub without `--delete-branch`, adding `.gitignore` entries, and `git rm --cached -r` to untrack index entries while keeping disk files.
- Anything that should be deleted (merged branches, old worktrees, untracked `.agents/`, `.claude/`, `.codex/`, `.pi/`, `.cursor/`, `.opencode/`, `.trae/`, `.workbuddy-ai/` directories) is reported as an exact path and ref list; the user deletes it personally.
- Recycle a finished worktree by `git switch --detach` then `git worktree move <src> E:\MyNewProjects\Temp\ARecyclerBin\`; the recycle directory is emptied by the user.
- Never commit runtime state, caches, logs, downloaded artifacts, coverage output, or secrets.
- Project-local agent directories are forbidden and ignored from day one: `.agents/`, `.claude/`, `.codex/`, `.pi/`, `.cursor/`, `.opencode/`, `.trae/`, `.workbuddy-ai/`, `.gemini/`, `.iflow/`, `.kilo/`, `.kiro/`, `.qwen/`, `.roo/`, `.windsurf/`. Global skills, hooks, and prompts under the user profile are the single source of truth.
- Keep `.trellis/` and this `AGENTS.md` in version control.

## 7. Architecture boundaries

- `packages/git_multi_remote_core` is a pure Dart package: zero Flutter imports, zero UI imports, zero platform channels.
- `packages/git_multi_remote_ui` is a reusable Flutter package. It must not depend on app routing, global service locators, or the standalone shell.
- `apps/git_manager_app` is a thin desktop shell. It owns platform adapters, routes, and branding only.
- Desktop Git access goes through the official system `git` CLI. Never link, port, or bundle `qfli_git`, `libgit2`, or mobile native Git code into desktop targets.
- Credentials are never written to `.git/config`, logs, or persisted plain text. Remote URLs containing user, password, or token material are rejected on save; legacy credential-bearing URLs are redacted and flagged.
- An installer must verify a provider-published SHA-256 before extraction and fail closed. A locally computed digest is never presented as trusted verification.

## 8. YAML and deployment conventions

- YAML files use `.yaml`. Do not add new `.yml` files.
- Workflow files must trigger on `pull_request` so PRs run checks.
- Desktop artifacts produced by CI are unsigned. Signing keys are never stored in this repository; signed releases are produced by the private `qflistudio-release` repository.

## 9. Evidence and retained data

- Any record that must prove something later (audit event, rejected request, review verdict, security incident, billing dispute) is copied in full into its own table at decision time. Storing only an id, ref, or foreign key into lifecycle-managed logs is forbidden.
- Copy only the records that were judged. Ordinary logs may still be purged freely.
- Clearing, expiring, truncating, or migrating the source logs must not affect the evidence. A test must clear the source and assert the evidence is still complete.
- Integrity is proven by an audit hash chain, not by encryption that a rotated secret can render unreadable.
- Design review question: "if every other table were emptied, would this evidence still prove what it claims?" If the answer is no, it is not approved.

## 10. Reporting

- Report to your workspace coordinator only, never to another workspace.
- Lead with the conclusion, then the evidence: `file:line`, command output, commit SHA, workflow run id.
- State unknown facts once, in one sentence, together with the concrete check that will resolve them.
