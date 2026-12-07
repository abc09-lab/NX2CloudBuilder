# NX2CloudBuilder (NX2 雲端一鍵構建器)

**Zero-PC iOS Cloud Build Console for NX2Apple via GitHub Actions (E2E Encrypted)**  
**無需電腦的 NX2Apple iOS 雲端一鍵構建器（Curve25519 + Blake2b-192 端對端加密）**  
**无需电脑的 NX2Apple iOS 云端一键构建器（Curve25519 + Blake2b-192 端对端加密）**

---

## Language / 語言切換
- [繁體中文說明](#繁體中文說明)
- [简体中文说明](#简体中文说明)
- [English Guide](#english-guide)

---

## 繁體中文說明

### 1. 專案簡介
`NX2CloudBuilder` 是一款專為 iPhone / iPad 設計的原生 SwiftUI 控制端 App。透過直接對接 GitHub REST API，用家**完全無需使用 Windows 或 macOS 電腦**，即可在手機上加密配置遊戲參數、點火啟動 GitHub Actions 雲端 macOS ARM64 編譯環境，並自動下載預編譯 Metal 著色器後的成品。

### 2. 核心功能與三種輸出模式
- **共享殼熱載入 (`build_nx2apple2.yml`)**：自動編譯遊戲專屬 `DmGame<TitleID>.framework` 與合併 `DMMSLTR1` 著色器尾部的單一 `.img` 檔，適合多遊戲統一管理。
- **獨立完整包 (`build_nx2apple.yml`)**：產出獨立 `.ipa` 與分離式 `.img`，適合 15GB 以上超大型遊戲直接匯入 LiveContainer 運行。
- **純淨共享殼主程式 (`build_nx2apple_shell.yml`)**：僅編譯最新乾淨共享殼底座（`NX2Apple_Shell.ipa`），不綁定任何遊戲，方便隨時覆蓋升級引擎。
- **端對端本地加密**：所有遊戲連結與金鑰均在 iPhone 本地透過 Curve25519 SealedBox 加密後寫入 GitHub Secrets，安全不外洩。

### 3. 快速開始（4 步完成）
1. **下載與安裝 App**：前往本倉庫 **[Releases](../../releases)** 下載最新 **`NX2CloudBuilder.ipa`**（可選同時下載純淨底座 **`NX2Apple_Shell.ipa`**），使用 **SideStore** 或 **LiveContainer** 安裝至 iPhone。
2. **準備個人倉庫**：
   - 前往 GitHub 搜尋原作者 **[LNPANDY/NX2Apple](https://github.com)** 並點擊 **Fork** 到你自己帳號下（設為 `Public` 可享無限免費 Actions 時數）。
   - 另外建立一個 **`Private`（私人）倉庫** 專門接收編譯好的遊戲成品。
3. **申請 GitHub PAT Token（支援以下任一種）**：
   前往 GitHub `Settings -> Developer settings -> Personal access tokens`，按需求選擇其一並貼入 App 第 1 區儲存：

   | Token 類型 | 適用場景 | 必須勾選的權限設定 |
   | :--- | :--- | :--- |
   | **Fine-grained tokens**<br>*(精細權限，推薦)* | 安全性最高，僅限授權指定倉庫使用 | • **Repository access**：勾選你 Fork 的 `NX2Apple` 與私人成品倉庫<br>• **Actions**：`Read and write`<br>• **Secrets**：`Read and write`<br>• **Contents**：`Read and write`<br>• **Workflows**：`Read and write` *(用於一鍵部署工作流)* |
   | **Tokens (classic)**<br>*(傳統全權限)* | 設定最簡單，支援永久不過期 | • 直接勾選 **`repo`** 與 **`workflow`** 兩大項即可 |

4. **一鍵部署工作流並啟動構建**：
   - 填好你 Fork 的倉庫名稱與 Token 後，點擊第 1 區的 **「一鍵部署工作流」**，App 會自動將 3 個雲端編譯腳本寫入你的倉庫。
   - 選擇輸出模式，填寫獨立的 **`RELEASE_TAG`**（每款遊戲使用不同代號，雲端自動保留最多 4 款著色器快取以實現 4 分鐘極速重編）與遊戲下載直鏈，點擊 **「一鍵加密並啟動雲端構建」** 即可。

> **⚠️ 平台合規與版權提醒**：成品倉庫請務必設為 `Private`，切勿在公開倉庫分享任何遊戲本體或版權金鑰；善用雲端快取避免重複編譯，合理使用 GitHub Actions 免費算力。

---

## 简体中文说明

### 1. 项目简介
`NX2CloudBuilder` 是一款专为 iPhone / iPad 设计的原生 SwiftUI 控制端 App。通过直接对接 GitHub REST API，用户**完全无需使用 Windows 或 macOS 电脑**，即可在手机上加密配置游戏参数、点火启动 GitHub Actions 云端 macOS ARM64 编译环境，并自动下载预编译 Metal 着色器后的成品。

### 2. 核心功能与三种输出模式
- **共享壳热加载 (`build_nx2apple2.yml`)**：自动编译游戏专属 `DmGame<TitleID>.framework` 与合并 `DMMSLTR1` 着色器尾部的单一 `.img` 文件，适合多游戏统一管理。
- **独立完整包 (`build_nx2apple.yml`)**：产出独立 `.ipa` 与分离式 `.img`，适合 15GB 以上超大型游戏直接导入 LiveContainer 运行。
- **纯净共享壳主程序 (`build_nx2apple_shell.yml`)**：仅编译最新干净共享壳底座（`NX2Apple_Shell.ipa`），不绑定任何游戏，方便随时覆盖升级引擎。
- **端对端本地加密**：所有游戏链接与密钥均在 iPhone 本地通过 Curve25519 SealedBox 加密后写入 GitHub Secrets。

### 3. 快速开始（4 步完成）
1. **下载与安装 App**：前往本仓库 **[Releases](../../releases)** 下载最新 **`NX2CloudBuilder.ipa`**（可选同时下载纯净底座 **`NX2Apple_Shell.ipa`**），使用 **SideStore** 或 **LiveContainer** 安装至 iPhone。
2. **准备个人仓库**：
   - 前往 GitHub 搜索原作者 **[LNPANDY/NX2Apple](https://github.com)** 并点击 **Fork** 到你自己账号下（设为 `Public` 可享无限免费 Actions 时长）。
   - 另外创建一个 **`Private`（私人）仓库** 专门接收编译好的游戏成品。
3. **申请 GitHub PAT Token（支持以下任一种）**：
   前往 GitHub `Settings -> Developer settings -> Personal access tokens`，按需求选择其一并贴入 App 第 1 区保存：

   | Token 类型 | 适用场景 | 必须勾选的权限设置 |
   | :--- | :--- | :--- |
   | **Fine-grained tokens**<br>*(精细权限，推荐)* | 安全性最高，仅限授权指定仓库使用 | • **Repository access**：勾选你 Fork 的 `NX2Apple` 与私人成品仓库<br>• **Actions**：`Read and write`<br>• **Secrets**：`Read and write`<br>• **Contents**：`Read and write`<br>• **Workflows**：`Read and write` *(用于一键部署工作流)* |
   | **Tokens (classic)**<br>*(传统全权限)* | 设置最简单，支持永久不过期 | • 直接勾选 **`repo`** 与 **`workflow`** 两大项即可 |

4. **一键部署工作流并启动构建**：
   - 填好你 Fork 的仓库名称与 Token 后，点击第 1 区的 **“一键部署工作流”**，App 会自动将 3 个云端编译脚本写入你的仓库。
   - 选择输出模式，填写独立的 **`RELEASE_TAG`**（每款游戏使用不同代号，云端自动保留最多 4 款着色器缓存以实现 4 分钟极速重编）与游戏下载直链，点击 **“一键加密并启动云端构建”** 即可。

> **⚠️ 平台合规与版权提醒**：成品仓库请务必设为 `Private`，切勿在公开仓库分享任何游戏本体或版权密钥；善用云端缓存避免重复编译，合理使用 GitHub Actions 免费算力。
---

## English Guide

### 1. Overview
`NX2CloudBuilder` is a native SwiftUI iOS controller app that lets you trigger cloud macOS ARM64 builds for `NX2Apple` directly from your iPhone or iPad—**zero PC or Mac required**. Build parameters are encrypted locally on-device using Curve25519 + Blake2b-192 before updating your GitHub Actions Secrets.

### 2. Build Modes
- **Shared Shell Hotload (`build_nx2apple2.yml`)**: Compiles `DmGame<TitleID>.framework` and appends precompiled Metal shaders (`DMMSLTR1` trailer) into a single merged `.img` file for the shared shell.
- **Standalone Package (`build_nx2apple.yml`)**: Outputs a standalone `.ipa` with separate `.img` files, ideal for 15GB+ titles running inside LiveContainer.
- **Clean Shared Shell App (`build_nx2apple_shell.yml`)**: Compiles an empty, clean `NX2Apple_Shell.ipa` base shell without bundled games for seamless in-place upgrades.

### 3. Quick Setup (4 Steps)
1. **Install the App**: Download **`NX2CloudBuilder.ipa`** (and optionally **`NX2Apple_Shell.ipa`**) from **[Releases](../../releases)** and sideload via **SideStore** or **LiveContainer**.
2. **Prepare Repositories**:
   - Fork the upstream **[LNPANDY/NX2Apple](https://github.com)** repository to your own GitHub account (keep it **Public** for free unlimited Actions minutes).
   - Create a separate **Private** repository to store your compiled releases.
3. **Generate a GitHub PAT Token (2 Supported Options)**:
   Go to GitHub `Settings -> Developer settings -> Personal access tokens`, create either type, and save it in Section 1 of the app:

   | Token Type | Best For | Required Permissions |
   | :--- | :--- | :--- |
   | **Fine-grained tokens**<br>*(Recommended)* | Maximum security scoped strictly to selected repos | • **Repository access**: Select your forked `NX2Apple` and target release repo<br>• **Actions**: `Read and write`<br>• **Secrets**: `Read and write`<br>• **Contents**: `Read and write`<br>• **Workflows**: `Read and write` *(for One-Tap Deploy)* |
   | **Tokens (classic)** | Quickest setup with optional no-expiration | • Simply check **`repo`** and **`workflow`** scopes |

4. **One-Tap Deploy Workflows & Launch**:
   - Enter your forked repository name and Token in Section 1, then tap **Deploy Workflows** to automatically install all 3 cloud build scripts into your fork.
   - Choose your build mode, enter a unique **`RELEASE_TAG`** per game (cloud cache preserves shaders for up to 4 games for ~4-minute rebuilds), paste your direct game URL, and tap **Encrypt & Start Cloud Build**.

> **⚠️ Compliance & Copyright Notice**: Always keep your release repository **Private** and never share copyrighted game files or decryption keys publicly. Leverage shader caching to avoid redundant builds and use GitHub Actions compute responsibly.

---

## Disclaimer / 免責聲明
This tool is purely an open-source GitHub Actions API client and workflow automation controller. It does not host, distribute, or provide any copyrighted game files or decryption keys. Users must supply their own legally obtained backups and repositories.
