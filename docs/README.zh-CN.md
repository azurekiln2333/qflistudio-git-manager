# QFLIStudio Git Manager
[English](../README.md) | 简体中文 | [繁體中文](README.zh-TW.md)

## 简介

QFLIStudio Git Manager 让同一个本地仓库同时同步到多个远程仓库。一个项目可以同时推送到 GitHub、Gitee、GitCode 或自建服务器，不必手动切换远程配置。

它既是一个独立桌面应用，支持 Windows、Linux 和 macOS，也把引擎和界面拆成独立的包，方便其他 QFLIStudio 应用内嵌使用。

## 功能

- 多仓库侧边栏与仓库工作区。
- 单仓库支持多个远程，可按远程组管理。
- 每个远程独立配置分支映射和拉取/推送策略。
- 并发拉取、选择性推送、批量推送，以及一键同步远程组。
- 逐个远程报告结果：某个远程失败不会中断其他远程。
- 支持取消排队中和正在执行的操作。
- 结构化的命令日志，输出中的凭据会被移除。
- 凭据保险库接口，按仓库、远程主机和远程名称隔离。
- 环境检查页面，显示本机系统 Git 的版本和路径。
- 官方 Git 安装流程，解压前先校验 SHA-256。

## 桌面架构

| 层 | 包 | 职责 |
|---|---|---|
| 核心 | `packages/git_multi_remote_core` | 纯 Dart 模型、Git 后端、编排器、安装器、凭据契约 |
| 界面 | `packages/git_multi_remote_ui` | 可复用的 Flutter 组件与页面 |
| 应用 | `apps/git_manager_app` | 桌面外壳、路由、平台适配器 |

桌面端直接调用系统官方 `git` 命令行工具，不把 `qfli_git`、`libgit2` 等移动端实现移植到桌面。

## 官方 Git 来源

| 平台 | 来源 | 验证方式 |
|---|---|---|
| Windows | Git for Windows / MinGit 官方发布资源 | 官方 GitHub 发布元数据中该资源的 `digest` 字段（`sha256:<hex>`），解压前校验 |
| macOS | Apple 官方开发工具（`xcode-select --install`） | 由系统官方流程处理 |
| Linux | 发行版官方仓库 `apt`、`dnf`、`pacman`，或官方 Homebrew 渠道 | 发行版签名的软件包元数据 |

无法校验可信校验值时，安装流程会直接失败，不改动现有安装。

## 支持平台

- Windows 10 及以上
- 带 `tar` 和桌面会话的 Linux 桌面发行版
- macOS 11 及以上

## 文档

- [开发说明](development.md)
- [English](../README.md)
- [繁體中文](README.zh-TW.md)

## 状态

初始开发阶段。包结构与工作流已建立，最新 CI 结果见开发说明。
