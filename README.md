# NX2CloudBuilder

無需電腦的 iOS 雲端構建控制台（端對端本地加密）

## 繁體中文說明

### 核心特色
- **共享殼熱載入**：自動編譯專屬動態庫並合併著色器緩存。
- **獨立完整包**：產出獨立安裝包與分離數據檔，適合超大型遊戲。
- **純淨共享殼**：一鍵編譯最新乾淨底座，隨時升級引擎。
- **歷史配置庫與自動診斷**：自動記憶每次構築參數，支援一鍵回填、逐項複製編輯、JSON 備份還原及失敗日誌分析。

### 快速開始
1. 前往 **Releases** 下載最新 **NX2CloudBuilder.ipa**，透過 SideStore 或 LiveContainer 安裝。
2. 前往 GitHub Fork 原作者 **LNPANDY/NX2Apple**（保持 Public），另建一個 **Private** 私人倉庫接收成品。
3. 建立 GitHub PAT Token（支援 Fine-grained 勾選 Actions/Secrets/Contents/Workflows 讀寫，或 Classic 勾選 repo 與 workflow），填入 App 第 01 區並按 **「一鍵部署工作流」**。
4. 選擇模式、填寫無空格的 **RELEASE_TAG**（每款遊戲獨立代號，雲端保留最多 4 款快取）與檔案直鏈，點擊啟動即可。

### 直鏈要求與免責提示
- 必須填入真實檔案直鏈（建議使用支援直接拉取的託管服務，避免需要網頁點擊或掃描確認的網盤分享頁）。
- 第三方託管服務僅作技術相容性測試參考，與本工具無關；請務必將成品倉庫設為 Private，僅使用個人合法備份。
## 简体中文说明

- **核心功能**：支持共享壳热加载、独立完整包、纯净底座三种模式，本地端对端加密参数，内置历史配置管理库与错误诊断。
- **使用步骤**：下载安装最新 IPA -> Fork 原作者仓库并另建私人成品仓库 -> 填入 PAT Token 后点击一键部署工作流 -> 填写无空格标签与真实文件直链即可构建。
- **免责声明**：仅支持真实直链拉取，第三方网盘仅作技术测试参考；请务必将成品仓库设为私人，仅使用个人合法备份。
## English Guide

- **Features**: Zero-PC iOS cloud build controller with E2E encrypted Secrets, Hotload / Standalone / Clean Shell modes, saved Build Profiles manager, and smart failure diagnostics.
- **Quick Setup**: Install the IPA -> Fork upstream repo (Public) & create a Private release repo -> Save PAT Token & tap Deploy Workflows -> Enter a space-free tag and direct file URL to build.
- **Disclaimer**: Direct file links only. Third-party hosts are referenced strictly for technical testing and are unaffiliated. Keep release repos Private and use legal backups only.

---

## Changelog

<!-- CHANGELOG_START -->
- **v2.3.3** (2026-12-08): Add files via upload
- **v2.3.2** (2026-12-08): Add files via upload
- **v2.3.1** (2026-12-08): Add files via upload
- **v2.3.0** (2026-12-08): Add files via upload
- **v2.2.3** (2026-12-08): Add files via upload
- **v2.2.2** (2026-12-08): Add files via upload
- **v2.2.1** (2026-12-08): Update build_app.yml
- **Shared Shell (v1.5.4)** (2026-12-07): Auto-synced and rebuilt clean Shared Shell IPA from upstream.
- **v2.3.0** (2026-12-07): Added Build Profiles Manager, preflight repo check, 20s auto-polling, and semantic version update check.
- **v2.2.0** (2026-12-07): Added in-app version badge, update banner, and smart failure diagnostics.
