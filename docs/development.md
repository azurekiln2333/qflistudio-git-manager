# Development Guide

All repository documentation for contributors lives here. The user-facing guides are `README.md`, `docs/README.zh-CN.md`, and `docs/README.zh-TW.md`.

## 1. Repository layout

```text
AGENTS.md                         Versioned repository policy
README.md                         English user guide (title, then language switch)
docs/
  README.zh-CN.md                 Simplified Chinese user guide
  README.zh-TW.md                 Traditional Chinese (Taiwan) user guide
  development.md                  This file
.github/workflows/
  ci.yaml                         Unit, integration, widget, smoke tests on three operating systems
  desktop-packages.yaml           Unsigned desktop bundles on three operating systems
packages/
  git_multi_remote_core/          Pure Dart engine, no Flutter imports
  git_multi_remote_ui/            Reusable Flutter widgets and pages
apps/
  git_manager_app/                Standalone desktop shell
```

Ownership boundaries:

- `packages/git_multi_remote_core/**` owns the engine: models, Git backend, configuration store, credential contracts, orchestration, installer.
- `packages/git_multi_remote_ui/**` owns the reusable Flutter surface.
- `apps/git_manager_app/**` owns the desktop shell, routing, and platform adapters.
- Root documents, `.gitignore`, and `.github/workflows/*.yaml` are owned by the integrator.

## 2. Architecture rules

1. The core package has no Flutter, UI, or platform-channel dependency. `dart analyze` in a plain Dart SDK must pass with no Flutter resolution.
2. The UI package depends on the core package by relative path and exposes injectable contracts. It must not reach for global service locators or the app's routing table.
3. The app package is the only layer allowed to use OS plugins such as `file_selector`, `path_provider`, and `flutter_secure_storage`.
4. Desktop Git access uses the official system `git` executable through an injected process runner. `qfli_git`, `libgit2`, and mobile native Git code are not part of desktop targets.
5. Credentials never enter `.git/config`, log text, or plain-text persistence. Remote URLs containing user, password, or token material are rejected on save and redacted when displayed.
6. Installers verify a provider-published SHA-256 before extracting, reject archive path traversal, and fail closed on mismatch.

## 3. Local work is source-only

The build and test policy is cloud-only, as stated in `AGENTS.md`:

- Do not run `dart pub get`, `flutter pub get`, `dart analyze`, `dart test`, `flutter test`, `flutter build`, or any generator locally.
- Do not install SDKs or download artifacts into the checkout.
- Read code and diffs locally; run every check on GitHub Actions.

Forbidden local invocations include `flutter`, `dart`, `pub`, `gradle`, `cmake`, `ninja`, `cargo`, `npm`, `hvigor`, code formatters, code generators, emulators, and WSL.

Never invoke `rg`, `rg.exe`, ripgrep, Everything (`es.exe`, Everything CLI), LocalMCP `search_files`, or any other full-disk or broad scanning tool. Use targeted reads of specific files or small directories only, and keep local CPU usage low: no high-concurrency heavy commands, no scanning.

## 4. Continuous integration

Two workflows run on GitHub-hosted runners. Both trigger on `pull_request` and on pushes to `main`, and neither exposes `workflow_dispatch`.

### `ci.yaml`

| Job | Runners | Commands |
|---|---|---|
| `core-tests` | `ubuntu-latest`, `windows-latest`, `macos-latest` | `dart pub get`, `dart analyze`, `dart test` |
| `ui-tests` | same three | `flutter pub get`, `flutter analyze`, `flutter test` |
| `app-tests` | same three | `flutter pub get`, `flutter analyze`, `flutter test` |

Failure log: `gh run view <run-id> --log-failed`.

### `desktop-packages.yaml`

| Job | Runner | Bundle |
|---|---|---|
| `windows-bundle` | `windows-latest` | `flutter build windows --release`, zipped `build/windows/x64/runner/Release` |
| `linux-bundle` | `ubuntu-latest` | `flutter build linux --release`, `tar.gz` of `build/linux/x64/release/bundle` |
| `macos-bundle` | `macos-latest` | `flutter build macos --release`, zipped `.app` from `build/macos/Build/Products/Release` |

Each job fails when the expected executable or bundle is missing, and uploads the archive as an unsigned artifact. Signing and notarization are out of scope for pull-request CI.

## 5. CI throttling

- At most two pull-request pipelines may run at once. Check `gh run list --event pull_request --limit 100` before pushing.
- Batch one review round into a single push.
- A failed job may be re-run at most once with `gh run rerun <id> --failed`; a second failure is fixed in code.
- Never use `workflow_dispatch`, never cancel runs, never disable workflows.
- Documentation-only or Trellis-only commits to `main` include `[skip ci]`.

## 6. Branch and commit workflow

```bash
git status
git add <intended files>
git commit -m "feat(core): describe the change"
git push origin <branch>
```

- Conventional Commits, English imperative mood, subject at most 72 characters.
- One logical change per commit. No AI attribution, no `Co-Authored-By`, no `Generated with`.
- Stage only your own files; another contributor's work may be present in the same worktree.
- Code and workflow changes reach `main` only through a pull request whose checks are all `success`.

## 7. Official Git sources

| Platform | Provider | Verification |
|---|---|---|
| Windows | Official Git for Windows / MinGit release asset | Provider-published SHA-256 verified before extraction |
| macOS | Official Apple developer tools via `xcode-select --install` | Provider-driven system flow |
| Linux | Official distribution packages via `apt`, `dnf`, `pacman`, or the official Homebrew channel | Provider signed package metadata |

A locally computed digest is never presented as trusted verification. When the provider publishes no matching digest, the app shows the official guidance instead of downloading a binary it cannot verify.

## 8. Unsigned artifacts

CI produces unsigned Windows zips, Linux `tar.gz` bundles, and unsigned macOS `.app` zips. Signing keys are never stored in this repository. Signed public releases are built by the private `qflistudio-release` repository.

## 9. Workspace hygiene

- Temporary worktrees and scratch files live under `E:\MyNewProjects\Temp\<repo>-<purpose>-<YYYYMMDD>` only.
- Never create `_handoff/`, `_wt/`, or scratch files inside the project directory.
- Project-local `.agents/`, `.claude/`, `.codex/`, `.pi/`, `.cursor/`, `.opencode/`, `.trae/`, `.workbuddy-ai/` and related directories are ignored and must not be created. Global skills and hooks live in the user profile.
- Delete nothing yourself: no `rm`, `del`, `Remove-Item`, `rmdir`, `git clean`, `git branch -d/-D`, `git push --delete`, or `git worktree remove`. Untracking with `git rm --cached -r` keeps disk files and is allowed. Everything that should disappear is reported as an exact path and ref list for the user to delete.
- Keep `.trellis/` and `AGENTS.md` under version control.
