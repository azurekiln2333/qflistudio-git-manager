# QFLIStudio Git Manager
[English](../README.md) | [简体中文](README.zh-CN.md) | 繁體中文

## 簡介

QFLIStudio Git Manager 讓同一個本機儲存庫同時同步到多個遠端儲存庫。一個專案可以同時推送到 GitHub、Gitee、GitCode 或自架伺服器，不必手動切換遠端設定。

它既是一個獨立桌面程式，支援 Windows、Linux 與 macOS，也把引擎與介面拆成獨立的套件，方便其他 QFLIStudio 軟體內嵌使用。

## 功能

- 多儲存庫側邊欄與儲存庫工作區。
- 單一儲存庫支援多個遠端，並以遠端群組管理。
- 每個遠端獨立設定分支對應與抓取/推送策略。
- 並行抓取、選擇性推送、批次推送，以及一鍵同步遠端群組。
- 逐一遠端回報結果：某個遠端失敗不會中斷其他遠端。
- 可取消排隊中與執行中的操作。
- 結構化的命令記錄，輸出中的憑證會被移除。
- 憑證保管庫介面，依儲存庫、遠端主機與遠端名稱區隔。
- 環境檢查頁面，顯示本機系統 Git 的版本與路徑。
- 官方 Git 安裝流程，解壓縮前先驗證 SHA-256。

## 桌面上架構

| 層 | 套件 | 職責 |
|---|---|---|
| 核心 | `packages/git_multi_remote_core` | 純 Dart 模型、Git 後端、協調器、安裝器、憑證契約 |
| 介面 | `packages/git_multi_remote_ui` | 可重用的 Flutter 元件與頁面 |
| 應用程式 | `apps/git_manager_app` | 桌面外殼、路由、平台轉接器 |

桌面端直接呼叫系統官方 `git` 命令列工具，不把 `qfli_git`、`libgit2` 等行動裝置實作移植到桌面。

## 官方 Git 來源

| 平台 | 來源 | 驗證方式 |
|---|---|---|
| Windows | Git for Windows / MinGit 官方發行檔 | 官方 GitHub 發行中介資料中該檔案的 `digest` 欄位（`sha256:<hex>`），解壓縮前驗證 |
| macOS | Apple 官方開發工具（`xcode-select --install`） | 由系統官方流程處理 |
| Linux | 發行版官方套件庫 `apt`、`dnf`、`pacman`，或官方 Homebrew 管道 | 發行版簽章的套件中繼資料 |

無法驗證可信核對值時，安裝流程會直接失敗，不改動現有安裝。

## 支援平台

- Windows 10 以上
- 具備 `tar` 與桌面工作階段的 Linux 桌面發行版
- macOS 11 以上

## 文件

- [開發說明](development.md)
- [English](../README.md)
- [简体中文](README.zh-CN.md)

## 狀態

初始開發階段。套件結構與工作流程已建立，最新 CI 結果見開發說明。
