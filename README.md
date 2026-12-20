# QFLIStudio Git Manager
English | [简体中文](docs/README.zh-CN.md) | [繁體中文](docs/README.zh-TW.md)

## Overview

QFLIStudio Git Manager keeps a single local repository in sync with several remote repositories. Push the same project to GitHub, Gitee, GitCode, or a self-hosted server without juggling remotes by hand.

It is built as a standalone desktop application for Windows, Linux, and macOS, and its engine and UI are packaged so that other QFLIStudio applications can embed them.

## Features

- Repository workspace with a multi-repository sidebar.
- Several remotes per repository, organized into remote groups.
- Per-remote branch mapping and fetch/push policies.
- Concurrent fetch, selective or batch push, and one-click group sync.
- Per-remote result reporting: one failing remote does not stop the others.
- Cancellation of queued and running operations.
- Structured command log with credentials removed.
- Credential vault interface scoped by repository, remote host, and remote name.
- Environment check page that reports the installed system Git version.
- Official Git installation flow with SHA-256 verification before extraction.

## Desktop architecture

| Layer | Package | Responsibility |
|---|---|---|
| Core | `packages/git_multi_remote_core` | Pure Dart models, Git backend, orchestrator, installer, credential contracts |
| UI | `packages/git_multi_remote_ui` | Reusable Flutter widgets and pages |
| App | `apps/git_manager_app` | Desktop shell, routing, platform adapters |

Desktop builds use the official system `git` command line tool. Mobile Git implementations such as `qfli_git` and `libgit2` are not ported to desktop.

## Official Git sources

| Platform | Source | Verification |
|---|---|---|
| Windows | Official Git for Windows / MinGit release asset | Release asset `digest` (`sha256:<hex>`) from the official GitHub release metadata, checked before extraction |
| macOS | Official Apple developer tools (`xcode-select --install`) | Provider handled system install flow |
| Linux | Official distribution packages via `apt`, `dnf`, or `pacman`, or the official Homebrew channel | Provider signed package metadata |

An installer that cannot verify a trusted checksum fails closed and leaves the existing installation untouched.

## Platforms

- Windows 10 and later
- Linux desktop distributions with `tar` and a desktop session
- macOS 11 and later

## Documentation

- [Development guide](docs/development.md): structure, workflows, and release notes.
- [简体中文](docs/README.zh-CN.md)
- [繁體中文](docs/README.zh-TW.md)

## Status

Initial development. Packages and workflows are established; see the development guide for current CI results.
