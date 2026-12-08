import SwiftUI
import Security
import TweetNacl

let kCurrentAppVersion = "2.5.0"

@main
struct NX2CloudBuilderApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
                .preferredColorScheme(.dark)
        }
    }
}

enum AppLang: String, CaseIterable, Identifiable {
    case zhHant = "繁體中文"
    case zhHans = "简体中文"
    case en = "English"
    var id: String { rawValue }
}

struct L10n {
    let lang: AppLang
    func t(_ hant: String, _ hans: String, _ en: String) -> String {
        switch lang {
        case .zhHant: return hant
        case .zhHans: return hans
        case .en: return en
        }
    }
}

enum BuildMode: String, CaseIterable, Identifiable, Codable {
    case standalone = "build_nx2apple.yml"
    case hotload = "build_nx2apple2.yml"
    case shellOnly = "build_nx2apple_shell.yml"
    var id: String { rawValue }

    var needsGameInputs: Bool {
        self == .hotload || self == .standalone
    }

    func title(_ l: L10n) -> String {
        switch self {
        case .standalone:
            return l.t("獨立完整包 (已實測穩定 · 推薦)", "独立完整包 (已实测稳定 · 推荐)", "Standalone Package (Tested & Stable)")
        case .hotload:
            return l.t("共享殼熱載入 (持續優化中)", "共享壳热加载 (持续优化中)", "Shared Shell Hotload (Beta / Optimizing)")
        case .shellOnly:
            return l.t("純淨共享殼主程式 (持續優化中)", "纯净共享壳主程序 (持续优化中)", "Clean Shared Shell App (Beta)")
        }
    }

    func subtitle(_ l: L10n) -> String {
        switch self {
        case .standalone:
            return l.t("✅ 已實機驗證 100% 滿畫質運行！產出完整 IPA + 分離 IMG", "✅ 已实机验证 100% 满画质运行！产出完整 IPA + 分离 IMG", "✅ Verified 100% working! Outputs full IPA + separate IMG")
        case .hotload:
            return l.t("⚠️ 共享殼與框架模式仍在持續優化中，建議優先使用獨立完整包", "⚠️ 共享壳与框架模式仍在持续优化中，建议优先使用独立完整包", "⚠️ Shared Shell & framework mode is still being refined")
        case .shellOnly:
            return l.t("⚠️ 僅編譯共享殼底座（目前仍在持續完善簽名與載入相容性）", "⚠️ 仅编译共享壳底座（目前仍在持续完善签名与加载兼容性）", "⚠️ Base shell IPA only (compatibility still in progress)")
        }
    }
}

struct BuildProfile: Codable, Identifiable, Equatable {
    var id: String { releaseTag }
    var releaseTag: String
    var targetRepo: String
    var mode: BuildMode
    var gameUrl1: String
    var gameUrl2: String
    var updateUrl: String
    var dlcUrl: String
    var keysUrl: String
    var zipPass: String
    var updatedAt: Date
}

struct WorkflowRun: Codable, Identifiable {
    let id: Int
    let name: String?
    let path: String?
    let status: String
    let conclusion: String?
    let created_at: String
    let html_url: String
}

struct ReleaseAsset: Codable, Identifiable {
    let id: Int
    let name: String
    let size: Int
    let browser_download_url: String
}

struct GitHubRelease: Codable, Identifiable {
    let id: Int
    let tag_name: String
    let name: String?
    let published_at: String?
    let assets: [ReleaseAsset]
}

extension View {
    func hideKeyboard() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }
}

@MainActor
class BuilderViewModel: ObservableObject {
    @AppStorage("appLang") var appLang: AppLang = .zhHant
    @AppStorage("builderRepo") var builderRepo = "abc09-lab/NX2Apple"
    @AppStorage("targetRepo") var targetRepo = ""
    @AppStorage("savedReposJSON") var savedReposJSON = "[]"
    @AppStorage("runTagMapJSON") var runTagMapJSON = "{}"
    @AppStorage("releaseTag") var releaseTag = "game-new"
    @AppStorage("selectedMode") var selectedMode: BuildMode = .standalone

    @Published var githubToken = ""
    @Published var gameUrl1 = ""
    @Published var gameUrl2 = "none"
    @Published var updateUrl = "none"
    @Published var dlcUrl = "none"
    @Published var keysUrl = "none"
    @Published var zipPass = "none"

    @Published var statusLog = ""
    @Published var isWorking = false
    @Published var autoPolling = true
    @Published var connectionOk: Bool? = nil
    @Published var allRuns: [WorkflowRun] = []
    @Published var latestAssets: [ReleaseAsset] = []
    @Published var savedProfiles: [BuildProfile] = []
    @Published var savedRepos: [String] = []
    @Published var runTagMap: [String: String] = [:]

    @Published var shellReleases: [ReleaseAsset] = []
    @Published var shellVersionTitle = ""
    @Published var builderAppReleases: [ReleaseAsset] = []
    @Published var builderAppTitle = ""
    @Published var targetGameReleases: [GitHubRelease] = []
    @Published var isLoadingDownloads = false

    @Published var remoteAppVersion: String? = nil
    @Published var updateDownloadUrl: String? = nil
    @Published var hasNewUpdate = false
    @Published var diagnosticMessage: String? = nil

    private var pollTask: Task<Void, Never>? = nil
    private var autoRetryCount = 0
    var l: L10n { L10n(lang: appLang) }

    var filteredRuns: [WorkflowRun] {
        let relevant = allRuns.filter { ($0.path ?? "").lowercased().contains("build_nx2apple") }
        let matchingMode = relevant.filter { ($0.path ?? "").lowercased().hasSuffix(selectedMode.rawValue.lowercased()) }
        return matchingMode.isEmpty ? Array(relevant.prefix(2)) : Array(matchingMode.prefix(2))
    }

    var allBuildRuns: [WorkflowRun] {
        allRuns.filter { ($0.path ?? "").lowercased().contains("build_nx2apple") }
    }

    private var apiRoot: String {
        let host = ["api", "github", "com"].joined(separator: ".")
        return "https://" + host + "/repos"
    }

    private var templateRoot: String {
        let host = ["raw", "githubusercontent", "com"].joined(separator: ".")
        return "https://" + host + "/abc09-lab/NX2CloudBuilder/main/templates"
    }

    private var profilesFileURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("nx2_build_profiles.json")
    }

    init() {
        githubToken = KeychainHelper.load(key: "gh_pat") ?? ""
        loadRepos()
        loadRunTagMap()
        loadProfiles()
    }

    func loadRunTagMap() {
        if let data = runTagMapJSON.data(using: .utf8),
           let dict = try? JSONDecoder().decode([String: String].self, from: data) {
            self.runTagMap = dict
        }
    }

    func bindTagToRun(runId: Int, tag: String) {
        guard !tag.isEmpty else { return }
        runTagMap[String(runId)] = tag
        if runTagMap.count > 60 {
            let keys = Array(runTagMap.keys.sorted().prefix(20))
            for k in keys { runTagMap.removeValue(forKey: k) }
        }
        if let data = try? JSONEncoder().encode(runTagMap),
           let str = String(data: data, encoding: .utf8) {
            runTagMapJSON = str
        }
    }

    func tagForRun(_ run: WorkflowRun) -> String? {
        if let mapped = runTagMap[String(run.id)], !mapped.isEmpty {
            return mapped
        }
        let p = (run.path ?? "").lowercased()
        if p.hasSuffix("build_nx2apple_shell.yml") { return "nx2apple-shell" }
        return nil
    }

    func loadRepos() {
        if let data = savedReposJSON.data(using: .utf8),
           let arr = try? JSONDecoder().decode([String].self, from: data) {
            self.savedRepos = arr
        }
        let cur = targetRepo.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cur.isEmpty && !savedRepos.contains(cur) {
            savedRepos.insert(cur, at: 0)
        }
    }

    func rememberRepo(_ repo: String) {
        let clean = repo.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        savedRepos.removeAll { $0.lowercased() == clean.lowercased() }
        savedRepos.insert(clean, at: 0)
        if let data = try? JSONEncoder().encode(savedRepos),
           let str = String(data: data, encoding: .utf8) {
            savedReposJSON = str
        }
    }

    func saveToken() {
        KeychainHelper.save(key: "gh_pat", value: githubToken.trimmingCharacters(in: .whitespacesAndNewlines))
        rememberRepo(targetRepo)
        statusLog = l.t("Token 已安全加密存入 iOS 鑰匙圈", "Token 已安全加密存入 iOS 钥匙圈", "Token securely saved to iOS Keychain")
    }

    func loadProfiles() {
        guard let data = try? Data(contentsOf: profilesFileURL),
              let list = try? JSONDecoder().decode([BuildProfile].self, from: data) else {
            return
        }
        self.savedProfiles = list.sorted { $0.updatedAt > $1.updatedAt }
        for p in savedProfiles where !p.targetRepo.isEmpty {
            if !savedRepos.contains(p.targetRepo) { savedRepos.append(p.targetRepo) }
        }
    }

    func persistProfiles() {
        if let data = try? JSONEncoder().encode(savedProfiles) {
            try? data.write(to: profilesFileURL, options: .atomic)
        }
    }

    func saveCurrentAsProfile(cleanTag: String) {
        guard selectedMode.needsGameInputs, !cleanTag.isEmpty else { return }
        let cleanRepo = targetRepo.trimmingCharacters(in: .whitespacesAndNewlines)
        rememberRepo(cleanRepo)
        let profile = BuildProfile(
            releaseTag: cleanTag,
            targetRepo: cleanRepo,
            mode: selectedMode,
            gameUrl1: cleanUrl(gameUrl1, allowNone: false),
            gameUrl2: cleanUrl(gameUrl2, allowNone: true),
            updateUrl: cleanUrl(updateUrl, allowNone: true),
            dlcUrl: cleanUrl(dlcUrl, allowNone: true),
            keysUrl: cleanUrl(keysUrl, allowNone: true),
            zipPass: zipPass.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "none" : zipPass.trimmingCharacters(in: .whitespacesAndNewlines),
            updatedAt: Date()
        )
        if let idx = savedProfiles.firstIndex(where: { $0.releaseTag.lowercased() == cleanTag.lowercased() }) {
            savedProfiles[idx] = profile
        } else {
            savedProfiles.insert(profile, at: 0)
        }
        persistProfiles()
    }

    func applyProfile(_ p: BuildProfile) {
        self.releaseTag = p.releaseTag
        if !p.targetRepo.isEmpty {
            self.targetRepo = p.targetRepo
            rememberRepo(p.targetRepo)
        }
        self.selectedMode = p.mode
        self.gameUrl1 = p.gameUrl1
        self.gameUrl2 = p.gameUrl2
        self.updateUrl = p.updateUrl
        self.dlcUrl = p.dlcUrl
        self.keysUrl = p.keysUrl
        self.zipPass = p.zipPass
        self.statusLog = l.t("已載入配置：" + p.releaseTag, "已载入配置：" + p.releaseTag, "Loaded profile: " + p.releaseTag)
        Task { await refreshStatus() }
    }

    func updateProfile(_ updated: BuildProfile) {
        if let idx = savedProfiles.firstIndex(where: { $0.id == updated.id }) {
            var item = updated
            item.updatedAt = Date()
            savedProfiles[idx] = item
            persistProfiles()
        }
    }

    func deleteProfile(_ p: BuildProfile) {
        savedProfiles.removeAll { $0.id == p.id }
        persistProfiles()
    }

    func exportProfilesJSON() -> String {
        guard let data = try? JSONEncoder().encode(savedProfiles),
              let str = String(data: data, encoding: .utf8) else { return "[]" }
        return str
    }

    func importProfilesJSON(_ jsonStr: String) -> Bool {
        guard let data = jsonStr.data(using: .utf8),
              let list = try? JSONDecoder().decode([BuildProfile].self, from: data) else { return false }
        for item in list {
            if let idx = savedProfiles.firstIndex(where: { $0.releaseTag.lowercased() == item.releaseTag.lowercased() }) {
                savedProfiles[idx] = item
            } else {
                savedProfiles.append(item)
            }
        }
        savedProfiles.sort { $0.updatedAt > $1.updatedAt }
        persistProfiles()
        return true
    }

    func cleanUrl(_ raw: String, allowNone: Bool) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed.lowercased() == "none" {
            return allowNone ? "none" : ""
        }
        if let range = trimmed.range(of: "https://") ?? trimmed.range(of: "http://") {
            let sub = String(trimmed[range.lowerBound...])
            return sub.components(separatedBy: .whitespacesAndNewlines).first ?? sub
        }
        return trimmed
    }

    func sanitizeTag(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: " ", with: "-")
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_."))
        let cleaned = trimmed.unicodeScalars.filter { allowed.contains($0) }.map(String.init).joined()
        return cleaned.isEmpty ? "game-build" : cleaned
    }

    func checkForAppUpdate() async {
        guard let url = URL(string: "\(apiRoot)/abc09-lab/NX2CloudBuilder/releases/tags/cloud-builder-app") else { return }
        var req = URLRequest(url: url)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        if !githubToken.isEmpty {
            req.setValue("Bearer \(githubToken)", forHTTPHeaderField: "Authorization")
        }
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let rel = try? JSONDecoder().decode(GitHubRelease.self, from: data) else {
            return
        }
        let rawTitle = rel.name ?? ""
        let ver = rawTitle.components(separatedBy: "v").last?.trimmingCharacters(in: .whitespacesAndNewlines) ?? kCurrentAppVersion
        self.remoteAppVersion = ver
        if let ipa = rel.assets.first(where: { $0.name.hasSuffix(".ipa") }) {
            self.updateDownloadUrl = ipa.browser_download_url
        }
        self.hasNewUpdate = (!ver.isEmpty && ver.compare(kCurrentAppVersion, options: .numeric) == .orderedDescending)
    }

    func deployWorkflows() async {
        guard !githubToken.isEmpty, !builderRepo.isEmpty else {
            statusLog = l.t("請先填寫構建倉庫與 Token", "请先填写构建仓库与 Token", "Please enter Builder Repo & Token first")
            return
        }
        saveToken()
        isWorking = true
        defer { isWorking = false }

        let files = ["build_nx2apple.yml", "build_nx2apple2.yml", "build_nx2apple_shell.yml"]
        do {
            for (idx, file) in files.enumerated() {
                let s = String(idx + 1)
                statusLog = l.t("正在部署工作流 (" + s + "/3): " + file,
                                "正在部署工作流 (" + s + "/3): " + file,
                                "Deploying workflow (" + s + "/3): " + file)
                guard let tplUrl = URL(string: "\(templateRoot)/\(file)") else { continue }
                let (tplData, tplResp) = try await URLSession.shared.data(from: tplUrl)
                guard (tplResp as? HTTPURLResponse)?.statusCode == 200 else {
                    throw NSError(domain: "Template", code: 404, userInfo: [NSLocalizedDescriptionKey: "404 \(file)"])
                }

                let targetUrl = URL(string: "\(apiRoot)/\(builderRepo)/contents/.github/workflows/\(file)")!
                var existingSha: String? = nil
                if let (getData, getResp) = try? await authorizedRequest(url: targetUrl),
                   (getResp as? HTTPURLResponse)?.statusCode == 200,
                   let json = try? JSONSerialization.jsonObject(with: getData) as? [String: Any] {
                    existingSha = json["sha"] as? String
                }

                var payload: [String: Any] = [
                    "message": "Setup \(file) via NX2CloudBuilder",
                    "content": tplData.base64EncodedString()
                ]
                if let sha = existingSha { payload["sha"] = sha }

                var req = URLRequest(url: targetUrl)
                req.httpMethod = "PUT"
                req.httpBody = try JSONSerialization.data(withJSONObject: payload)
                _ = try await authorizedRequest(request: req)
            }
            statusLog = l.t("3 個雲端工作流已自動部署至你的倉庫！",
                            "3 个云端工作流已自动部署至你的仓库！",
                            "All 3 workflows deployed to your repository!")
            await refreshStatus()
        } catch {
            let msg = error.localizedDescription
            statusLog = l.t("部署失敗：", "部署失败：", "Deploy failed: ") + msg
            diagnosticMessage = diagnoseError(text: msg)
        }
    }

    private func preflightCheckAndInitRepo(_ repo: String) async throws {
        let cleanRepo = repo.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanRepo.isEmpty else { return }
        let repoUrl = URL(string: "\(apiRoot)/\(cleanRepo)")!
        let (data, _) = try await authorizedRequest(url: repoUrl)
        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let size = json["size"] as? Int, size == 0 {
            let readmeUrl = URL(string: "\(apiRoot)/\(cleanRepo)/contents/README.md")!
            let contentB64 = Data("# \(cleanRepo)\nPrivate release storage.\n".utf8).base64EncodedString()
            var req = URLRequest(url: readmeUrl)
            req.httpMethod = "PUT"
            req.httpBody = try JSONSerialization.data(withJSONObject: [
                "message": "Initialize repository via NX2CloudBuilder",
                "content": contentB64
            ])
            _ = try? await authorizedRequest(request: req)
        }
    }

    func startCloudBuild() async {
        guard !githubToken.isEmpty else {
            statusLog = l.t("請先填寫 GitHub PAT Token", "请先填写 GitHub PAT Token", "Please enter GitHub PAT Token first")
            return
        }
        let cleanedUrl1 = cleanUrl(gameUrl1, allowNone: false)
        let cleanTag = sanitizeTag(releaseTag)
        if selectedMode.needsGameInputs && (cleanedUrl1.isEmpty || cleanTag.isEmpty) {
            statusLog = l.t("請填寫版本標籤與有效的遊戲主連結", "请填写版本标签与有效的游戏主链接", "Please enter Release Tag and valid Game URL 1")
            return
        }

        self.releaseTag = cleanTag
        self.gameUrl1 = cleanedUrl1
        saveToken()
        saveCurrentAsProfile(cleanTag: cleanTag)
        diagnosticMessage = nil
        autoRetryCount = 0
        isWorking = true
        defer { isWorking = false }

        do {
            statusLog = l.t("1/4 正在檢查目標倉庫並自動初始化...", "1/4 正在检查目标仓库并自动初始化...", "1/4 Preflight checking target repository...")
            if !targetRepo.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                try await preflightCheckAndInitRepo(targetRepo)
            }

            statusLog = l.t("2/4 正在獲取倉庫 Curve25519 公鑰...", "2/4 正在获取仓库 Curve25519 公钥...", "2/4 Fetching repository public key...")
            let (keyId, publicKeyData) = try await fetchRepoPublicKey()

            statusLog = l.t("3/4 正在本地端對端加密構築參數...", "3/4 正在本地端对端加密构筑参数...", "3/4 Encrypting build secrets locally...")
            var secrets: [String: String] = [:]
            if !targetRepo.isEmpty {
                secrets["TARGET_REPO"] = targetRepo.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            if selectedMode.needsGameInputs {
                secrets["RELEASE_TAG"] = cleanTag
                secrets["GAME_URL_1"] = cleanedUrl1
                secrets["GAME_URL_2"] = cleanUrl(gameUrl2, allowNone: true)
                secrets["UPDATE_URL"] = cleanUrl(updateUrl, allowNone: true)
                secrets["DLC_URL"] = cleanUrl(dlcUrl, allowNone: true)
                secrets["PROD_KEYS_URL"] = cleanUrl(keysUrl, allowNone: true)
                let p = zipPass.trimmingCharacters(in: .whitespacesAndNewlines)
                secrets["GAME_ZIP_PASS"] = p.isEmpty ? "none" : p
            }

            for (name, val) in secrets {
                let encryptedB64 = try encryptSecret(value: val, publicKeyData: publicKeyData)
                try await putSecret(name: name, encryptedValue: encryptedB64, keyId: keyId)
            }

            statusLog = l.t("4/4 正在點火啟動雲端 macOS ARM64 編譯...", "4/4 正在点火启动云端 macOS ARM64 编译...", "4/4 Dispatching cloud macOS ARM64 runner...")
            let prevMaxId = allBuildRuns.map(\.id).max() ?? 0
            try await triggerWorkflow(fileName: selectedMode.rawValue)
            statusLog = l.t("已成功點火！雲端 Mac 正在編譯中（已保存配置）", "已成功点火！云端 Mac 正在编译中（已保存配置）", "Build started! Profile auto-saved")
            let tagToBind = selectedMode == .shellOnly ? "nx2apple-shell" : cleanTag
            for _ in 0..<4 {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                await refreshStatus()
                if let newest = allBuildRuns.first(where: { $0.id > prevMaxId && ($0.path ?? "").hasSuffix(selectedMode.rawValue) }) {
                    bindTagToRun(runId: newest.id, tag: tagToBind)
                    break
                }
            }
            startPollingIfNeeded()
        } catch {
            let msg = error.localizedDescription
            statusLog = l.t("錯誤：", "错误：", "Error: ") + msg
            diagnosticMessage = diagnoseError(text: msg)
        }
    }

    func cancelWorkflow(runId: Int) async {
        statusLog = l.t("正在發送取消任務指令...", "正在发送取消任务指令...", "Cancelling workflow run...")
        if let url = URL(string: "\(apiRoot)/\(builderRepo)/actions/runs/\(runId)/cancel") {
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            _ = try? await authorizedRequest(request: req)
        }
        try? await Task.sleep(nanoseconds: 3_000_000_000)
        await refreshStatus()
        if let target = allRuns.first(where: { $0.id == runId }), target.status == "queued" {
            if let delUrl = URL(string: "\(apiRoot)/\(builderRepo)/actions/runs/\(runId)") {
                var dreq = URLRequest(url: delUrl)
                dreq.httpMethod = "DELETE"
                _ = try? await authorizedRequest(request: dreq)
            }
            statusLog = l.t("排隊卡死任務已移除", "排队卡死任务已移除", "Stuck queued run removed")
            await refreshStatus()
        } else {
            statusLog = l.t("任務已取消", "任务已取消", "Workflow cancelled")
        }
    }

    func retryWorkflow(runId: Int) async {
        statusLog = l.t("正在重新啟動該構築任務...", "正在重新启动该构筑任务...", "Re-running workflow...")
        await rerunWorkflow(runId: runId)
        try? await Task.sleep(nanoseconds: 1_500_000_000)
        await refreshStatus()
        startPollingIfNeeded()
    }

    func startPollingIfNeeded() {
        pollTask?.cancel()
        guard autoPolling else { return }
        let hasActive = allBuildRuns.contains { $0.status == "in_progress" || $0.status == "queued" }
        guard hasActive else { return }
        pollTask = Task {
            while !Task.isCancelled && autoPolling {
                try? await Task.sleep(nanoseconds: 20_000_000_000)
                if Task.isCancelled { break }
                await refreshStatus()
                if let latest = filteredRuns.first,
                   (latest.conclusion == "failure" || latest.conclusion == "cancelled"),
                   autoRetryCount < 2 {
                    if await isRunnerQueueFailure(runId: latest.id) {
                        autoRetryCount += 1
                        let c = String(autoRetryCount)
                        statusLog = l.t("雲端 Mac 排隊超時，自動重新排隊 (" + c + "/2)...",
                                        "云端 Mac 排队超时，自动重新排队 (" + c + "/2)...",
                                        "Runner queue error, auto-retrying (" + c + "/2)...")
                        await rerunWorkflow(runId: latest.id)
                        continue
                    }
                }
                let stillActive = allBuildRuns.contains { $0.status == "in_progress" || $0.status == "queued" }
                if !stillActive { break }
            }
        }
    }

    private func isRunnerQueueFailure(runId: Int) async -> Bool {
        guard let url = URL(string: "\(apiRoot)/\(builderRepo)/actions/runs/\(runId)/jobs"),
              let (data, _) = try? await authorizedRequest(url: url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let jobs = json["jobs"] as? [[String: Any]] else {
            return false
        }
        return jobs.isEmpty || (jobs.first?["steps"] as? [Any])?.isEmpty == true
    }

    private func rerunWorkflow(runId: Int) async {
        guard let url = URL(string: "\(apiRoot)/\(builderRepo)/actions/runs/\(runId)/rerun") else { return }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        _ = try? await authorizedRequest(request: req)
    }

    func refreshStatus() async {
        await checkForAppUpdate()
        guard !githubToken.isEmpty else { return }
        do {
            let runsUrl = URL(string: "\(apiRoot)/\(builderRepo)/actions/runs?per_page=15")!
            let (data, _) = try await authorizedRequest(url: runsUrl)
            struct RunsResp: Codable { let workflow_runs: [WorkflowRun] }
            let decoded = try JSONDecoder().decode(RunsResp.self, from: data)
            self.allRuns = decoded.workflow_runs
            self.connectionOk = true
            if statusLog.isEmpty {
                statusLog = l.t("已連線至雲端構建引擎", "已连接至云端构建引擎", "Connected to Cloud Engine")
            }

            let activeTag = selectedMode == .shellOnly ? "nx2apple-shell" : sanitizeTag(releaseTag)
            if !targetRepo.isEmpty && !activeTag.isEmpty {
                let relUrl = URL(string: "\(apiRoot)/\(targetRepo)/releases/tags/\(activeTag)")!
                if let (relData, resp) = try? await authorizedRequest(url: relUrl),
                   (resp as? HTTPURLResponse)?.statusCode == 200,
                   let rel = try? JSONDecoder().decode(GitHubRelease.self, from: relData) {
                    self.latestAssets = rel.assets.filter { !$0.name.lowercased().hasSuffix(".txt") }
                } else {
                    self.latestAssets = []
                }
            }
            startPollingIfNeeded()
        } catch {
            self.connectionOk = false
            let msg = error.localizedDescription
            statusLog = l.t("連線失敗：", "连接失败：", "Connection failed: ") + msg
            diagnosticMessage = diagnoseError(text: msg)
        }
    }

    func loadAllDownloads() async {
        isLoadingDownloads = true
        defer { isLoadingDownloads = false }

        if let url = URL(string: "\(apiRoot)/abc09-lab/NX2CloudBuilder/releases/tags/cloud-builder-app"),
           let (data, resp) = try? await publicOrAuthRequest(url: url),
           (resp as? HTTPURLResponse)?.statusCode == 200,
           let rel = try? JSONDecoder().decode(GitHubRelease.self, from: data) {
            self.builderAppTitle = rel.name ?? rel.tag_name
            self.builderAppReleases = rel.assets.filter { !$0.name.lowercased().hasSuffix(".txt") }
        }

        if let url = URL(string: "\(apiRoot)/abc09-lab/NX2CloudBuilder/releases/tags/nx2apple-shell"),
           let (data, resp) = try? await publicOrAuthRequest(url: url),
           (resp as? HTTPURLResponse)?.statusCode == 200,
           let rel = try? JSONDecoder().decode(GitHubRelease.self, from: data) {
            self.shellVersionTitle = rel.name ?? rel.tag_name
            self.shellReleases = rel.assets.filter { !$0.name.lowercased().hasSuffix(".txt") }
        }

        let cleanTarget = targetRepo.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanTarget.isEmpty, !githubToken.isEmpty,
           let url = URL(string: "\(apiRoot)/\(cleanTarget)/releases?per_page=30"),
           let (data, resp) = try? await authorizedRequest(url: url),
           (resp as? HTTPURLResponse)?.statusCode == 200,
           let list = try? JSONDecoder().decode([GitHubRelease].self, from: data) {

            self.targetGameReleases = list
        } else {
            self.targetGameReleases = []
        }
    }

    func deleteTargetRelease(_ rel: GitHubRelease) async {
        let cleanTarget = targetRepo.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTarget.isEmpty, !githubToken.isEmpty else { return }
        if let url = URL(string: "\(apiRoot)/\(cleanTarget)/releases/\(rel.id)") {
            var req = URLRequest(url: url)
            req.httpMethod = "DELETE"
            _ = try? await authorizedRequest(request: req)
        }
        if let tagUrl = URL(string: "\(apiRoot)/\(cleanTarget)/git/refs/tags/\(rel.tag_name)") {
            var treq = URLRequest(url: tagUrl)
            treq.httpMethod = "DELETE"
            _ = try? await authorizedRequest(request: treq)
        }
        await loadAllDownloads()
        await refreshStatus()
    }

    private func publicOrAuthRequest(url: URL) async throws -> (Data, URLResponse) {
        var req = URLRequest(url: url)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        if !githubToken.isEmpty {
            req.setValue("Bearer \(githubToken)", forHTTPHeaderField: "Authorization")
        }
        return try await URLSession.shared.data(for: req)
    }

    func inspectRunFailure(_ run: WorkflowRun) async {
        diagnosticMessage = l.t("正在拉取失敗任務日誌分析原因...", "正在拉取失败任务日志分析原因...", "Analyzing failed workflow logs...")
        do {
            let jobsUrl = URL(string: "\(apiRoot)/\(builderRepo)/actions/runs/\(run.id)/jobs")!
            let (data, _) = try await authorizedRequest(url: jobsUrl)
            struct StepInfo: Codable { let name: String; let conclusion: String? }
            struct JobInfo: Codable { let id: Int; let name: String; let conclusion: String?; let steps: [StepInfo]? }
            struct JobsResp: Codable { let jobs: [JobInfo] }
            let decoded = try JSONDecoder().decode(JobsResp.self, from: data)

            guard let failedJob = decoded.jobs.first(where: { $0.conclusion == "failure" }) ?? decoded.jobs.first else {
                diagnosticMessage = l.t("找不到失敗工作細節，請點擊「網頁日誌」檢查。", "找不到失败工作细节，请点击“网页日志”检查。", "No job details found. Open web log to inspect.")
                return
            }
            let failedStepName = failedJob.steps?.first(where: { $0.conclusion == "failure" })?.name ?? "Unknown Step"

            let logUrl = URL(string: "\(apiRoot)/\(builderRepo)/actions/jobs/\(failedJob.id)/logs")!
            var logSample = ""
            if let (logData, _) = try? await authorizedRequest(url: logUrl),
               let fullLog = String(data: logData, encoding: .utf8) {
                logSample = String(fullLog.suffix(6000))
            }
            let advice = diagnoseError(text: failedStepName + "\n" + logSample)
            diagnosticMessage = l.t("失敗步驟：[" + failedStepName + "]\n", "失败步骤：[" + failedStepName + "]\n", "Failed Step: [" + failedStepName + "]\n") + advice
        } catch {
            diagnosticMessage = diagnoseError(text: error.localizedDescription)
        }
    }

    func diagnoseError(text: String) -> String {
        let low = text.lowercased()
        if low.contains("not acquired by runner") || low.contains("internal server error") {
            return l.t("【雲端伺服器排隊波動】GitHub macOS 機器分配超時，系統會自動重試或請直接點「重試」即可。",
                       "【云端服务器排队波动】GitHub macOS 机器分配超时，系统会自动重试或请直接点“重试”即可。",
                       "[GitHub Runner Queue Glitch] Hosted macOS runner timed out acquiring a machine. Tap 'Retry'.")
        }
        if low.contains("repository is empty") {
            return l.t("【成品倉庫為空 HTTP 422】新私人倉庫不能空白，請先建立任意檔案（如 README.md）再重試。",
                       "【成品仓库为空 HTTP 422】新私人仓库不能空白，请先新建任意文件（如 README.md）再重试。",
                       "[Empty Repo 422] Target repo cannot be empty. Add a README.md first.")
        }
        if low.contains("tag_name is not well-formed") || low.contains("422") {
            return l.t("【版本標籤無效 HTTP 422】RELEASE_TAG 不可含空格，請用英數與連字號（如 silksong-v1）。",
                       "【版本标签无效 HTTP 422】RELEASE_TAG 不可含空格，请用英数与连字符（如 silksong-v1）。",
                       "[Invalid Tag 422] RELEASE_TAG cannot contain spaces. Use hyphens (e.g. silksong-v1).")
        }
        if low.contains("403") || low.contains("resource not accessible") {
            return l.t("【權限不足 HTTP 403】請確認 Token 已授權構建與成品倉庫，並開啟 Actions/Secrets/Contents/Workflows 寫入。",
                       "【权限不足 HTTP 403】请确认 Token 已授权构建与成品仓库，并开启 Actions/Secrets/Contents/Workflows 写入。",
                       "[403 Forbidden] Grant repo access & Read/Write for Actions, Secrets, Contents, Workflows.")
        }
        if low.contains("401") || low.contains("bad credentials") {
            return l.t("【Token 無效或過期 HTTP 401】請重新生成 PAT Token 並儲存。",
                       "【Token 无效或过期 HTTP 401】请重新生成 PAT Token 并保存。",
                       "[401 Unauthorized] Regenerate your PAT Token and save it.")
        }
        if low.contains("cannot open the file as archive") || low.contains("curl: (22)") || low.contains("curl: (6)") {
            return l.t("【下載連結無效】雲端無法解壓，請勿貼入網頁預覽頁，建議改用支持直鏈的服務。",
                       "【下载链接无效】云端无法解压，请勿贴入网页预览页，建议改用支持直链的服务。",
                       "[Bad Link] Extraction failed. Use a true direct file URL, not a web landing page.")
        }
        if low.contains("404") || (low.contains("workflow") && low.contains("not found")) {
            return l.t("【找不到工作流 404】請檢查倉庫名稱並先按「一鍵部署工作流」。",
                       "【找不到工作流 404】请检查仓库名称并先按“一键部署工作流”。",
                       "[404 Not Found] Check repo name and tap 'Deploy Workflows' first.")
        }
        if low.contains("no space left") {
            return l.t("【雲端磁碟空間不足】建議精簡可選 DLC 後重試。",
                       "【云端磁盘空间不足】建议精简可选 DLC 后重试。",
                       "[Disk Full] Try omitting optional DLCs.")
        }
        return l.t("【未知錯誤】請點擊「網頁日誌」檢查紅字報錯行。",
                   "【未知错误】请点击“网页日志”检查红字报错行。",
                   "[Unknown Error] Tap 'Web Log' to inspect the error line.")
    }

    private func fetchRepoPublicKey() async throws -> (String, Data) {
        let url = URL(string: "\(apiRoot)/\(builderRepo)/actions/secrets/public-key")!
        let (data, _) = try await authorizedRequest(url: url)
        struct PubKeyResp: Codable { let key_id: String; let key: String }
        let res = try JSONDecoder().decode(PubKeyResp.self, from: data)
        guard let keyData = Data(base64Encoded: res.key) else { throw URLError(.badServerResponse) }
        return (res.key_id, keyData)
    }

    private func encryptSecret(value: String, publicKeyData: Data) throws -> String {
        let epk = try NaclBox.keyPair()
        var nonceInput = Data(epk.publicKey)
        nonceInput.append(publicKeyData)
        let nonce = Blake2b192.hash(nonceInput)
        let cipher = try NaclBox.box(message: Data(value.utf8), nonce: nonce, publicKey: publicKeyData, secretKey: epk.secretKey)
        var out = Data(epk.publicKey)
        out.append(cipher)
        return out.base64EncodedString()
    }

    private func putSecret(name: String, encryptedValue: String, keyId: String) async throws {
        let url = URL(string: "\(apiRoot)/\(builderRepo)/actions/secrets/\(name)")!
        var req = URLRequest(url: url)
        req.httpMethod = "PUT"
        req.httpBody = try JSONSerialization.data(withJSONObject: ["encrypted_value": encryptedValue, "key_id": keyId])
        _ = try await authorizedRequest(request: req)
    }

    private func triggerWorkflow(fileName: String) async throws {
        let url = URL(string: "\(apiRoot)/\(builderRepo)/actions/workflows/\(fileName)/dispatches")!
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.httpBody = try JSONSerialization.data(withJSONObject: ["ref": "main"])
        _ = try await authorizedRequest(request: req)
    }

    private func authorizedRequest(url: URL) async throws -> (Data, URLResponse) {
        try await authorizedRequest(request: URLRequest(url: url))
    }

    private func authorizedRequest(request: URLRequest) async throws -> (Data, URLResponse) {
        var req = request
        req.setValue("Bearer \(githubToken)", forHTTPHeaderField: "Authorization")
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        let (data, resp) = try await URLSession.shared.data(for: req)
        if let http = resp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            let msg = String(data: data, encoding: .utf8) ?? "HTTP \(http.statusCode)"
            throw NSError(domain: "GitHubAPI", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: msg])
        }
        return (data, resp)
    }
}

enum Blake2b192 {
    private static let iv: [UInt64] = [
        0x6a09e667f3bcc908, 0xbb67ae8584caa73b, 0x3c6ef372fe94f82b, 0xa54ff53a5f1d36f1,
        0x510e527fade682d1, 0x9b05688c2b3e6c1f, 0x1f83d9abfb41bd6b, 0x5be0cd19137e2179
    ]
    private static let sigmaHex = "000102030405060708090a0b0c0d0e0f0e0a0408090f0d06010c00020b0705030b080c0005020f0d0a0e030607010904070903010d0c0b0e0206050a04000f080900050702040a0f0e010b0c0608030d020c060a000b0803040d07050f0e01090c05010f0e0d040a000706030902080b0d0b070e0c01030905000f040806020a060f0e090b0300080c020d0701040a050a020804070601050f0b090e030c0d00000102030405060708090a0b0c0d0e0f0e0a0408090f0d06010c00020b070503"

    private static func sigmaRow(_ r: Int) -> [Int] {
        let chars = Array(sigmaHex)
        return (0..<16).map { i in
            let idx = (r * 16 + i) * 2
            return Int(String(chars[idx...idx+1]), radix: 16)!
        }
    }

    static func hash(_ input: Data) -> Data {
        var h = iv
        h[0] ^= 0x01010018
        var buf = [UInt8](input)
        let total = buf.count
        let padLen = (total == 0) ? 128 : ((128 - (total % 128)) % 128)
        buf.append(contentsOf: repeatElement(0, count: padLen))
        let blocks = buf.count / 128
        for b in 0..<blocks {
            let isLast = (b == blocks - 1)
            let t = UInt64(isLast ? total : (b + 1) * 128)
            var m = [UInt64](repeating: 0, count: 16)
            for i in 0..<16 {
                let off = b * 128 + i * 8
                var w: UInt64 = 0
                for j in 0..<8 { w |= UInt64(buf[off + j]) << (8 * j) }
                m[i] = w
            }
            var v = h + iv
            v[12] ^= t
            if isLast { v[14] = ~v[14] }
            func g(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ x: UInt64, _ y: UInt64) {
                v[a] = v[a] &+ v[b] &+ x; v[d] = ((v[d] ^ v[a]) >> 32) | ((v[d] ^ v[a]) << 32)
                v[c] = v[c] &+ v[d];      v[b] = ((v[b] ^ v[c]) >> 24) | ((v[b] ^ v[c]) << 40)
                v[a] = v[a] &+ v[b] &+ y; v[d] = ((v[d] ^ v[a]) >> 16) | ((v[d] ^ v[a]) << 48)
                v[c] = v[c] &+ v[d];      v[b] = ((v[b] ^ v[c]) >> 63) | ((v[b] ^ v[c]) << 1)
            }
            for r in 0..<12 {
                let s = sigmaRow(r)
                g(0,4,8,12,m[s[0]],m[s[1]]); g(1,5,9,13,m[s[2]],m[s[3]])
                g(2,6,10,14,m[s[4]],m[s[5]]); g(3,7,11,15,m[s[6]],m[s[7]])
                g(0,5,10,15,m[s[8]],m[s[9]]); g(1,6,11,12,m[s[10]],m[s[11]])
                g(2,7,8,13,m[s[12]],m[s[13]]); g(3,4,9,14,m[s[14]],m[s[15]])
            }
            for i in 0..<8 { h[i] ^= v[i] ^ v[i + 8] }
        }
        var out = Data()
        for i in 0..<3 {
            var w = h[i]
            for _ in 0..<8 { out.append(UInt8(w & 0xff)); w >>= 8 }
        }
        return out
    }
}

struct ContentView: View {
    @StateObject private var vm = BuilderViewModel()
    @State private var showGuide = false
    @State private var showProfiles = false
    @State private var showAllRuns = false
    @State private var showDownloads = false

    var body: some View {
        NavigationStack {
            ZStack {
                Color(red: 0.05, green: 0.06, blue: 0.09)
                    .ignoresSafeArea()
                    .onTapGesture { hideKeyboard() }

                ScrollView {
                    VStack(spacing: 16) {
                        headerBanner
                        if vm.hasNewUpdate, let urlStr = vm.updateDownloadUrl, let url = URL(string: urlStr) {
                            updateBanner(url: url)
                        }
                        languageBar
                        githubCard
                        buildConfigCard
                        launchButtonCard
                        statusAndAssetsCard
                    }
                    .padding()
                    .contentShape(Rectangle())
                    .onTapGesture { hideKeyboard() }
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    HStack(spacing: 10) {
                        Button {
                            hideKeyboard()
                            showProfiles = true
                        } label: {
                            HStack(spacing: 3) {
                                Image(systemName: "folder.badge.gearshape")
                                Text(String(vm.savedProfiles.count)).font(.caption2).bold()
                            }
                            .foregroundStyle(.cyan)
                        }

                        Button {
                            hideKeyboard()
                            showDownloads = true
                        } label: {
                            Image(systemName: "arrow.down.circle.fill")
                                .foregroundStyle(.green)
                        }
                    }
                }
                ToolbarItem(placement: .principal) {
                    HStack(spacing: 6) {
                        Image(systemName: "cpu.fill").foregroundStyle(.cyan)
                        Text("NX2 CLOUD ENGINE").font(.headline).tracking(1.1)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        hideKeyboard()
                        showGuide = true
                    } label: {
                        Image(systemName: "questionmark.circle.fill")
                            .font(.title3)
                            .foregroundStyle(.cyan)
                    }
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button(vm.l.t("完成", "完成", "Done")) { hideKeyboard() }
                        .bold().foregroundStyle(.cyan)
                }
            }
            .sheet(isPresented: $showGuide) { GuideSheetView(l: vm.l) }
            .sheet(isPresented: $showProfiles) { ProfilesManagerView(vm: vm) }
            .sheet(isPresented: $showAllRuns) { AllRunsHistoryView(vm: vm) }
            .sheet(isPresented: $showDownloads) { DownloadsCenterView(vm: vm) }
            .task { await vm.refreshStatus() }
        }
    }

    private var headerBanner: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(vm.l.t("雲端 ARM64 自動構建控制台", "云端 ARM64 自动构建控制台", "Cloud ARM64 Build Console"))
                        .font(.headline).bold().foregroundStyle(.white)
                    Text("v" + kCurrentAppVersion)
                        .font(.caption2).bold()
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .background(Color.cyan.opacity(0.25))
                        .foregroundStyle(.cyan)
                        .clipShape(Capsule())
                }
                Text(vm.l.t("無需電腦 · 自動記憶配置 · 20秒自動輪詢", "无需电脑 · 自动记忆配置 · 20秒自动轮询", "Zero-PC · Auto Profiles · 20s Auto-Poll"))
                    .font(.caption).foregroundStyle(.cyan.opacity(0.85))
            }
            Spacer()
            Button {
                hideKeyboard()
                Task { await vm.checkForAppUpdate() }
            } label: {
                VStack(spacing: 3) {
                    Circle()
                        .fill(vm.connectionOk == true ? Color.green : (vm.connectionOk == false ? Color.red : Color.gray))
                        .frame(width: 9, height: 9)
                    Text(vm.l.t("檢查更新", "检查更新", "Update"))
                        .font(.system(size: 10)).foregroundStyle(.secondary)
                }
            }
        }
        .padding()
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(LinearGradient(colors: [Color.cyan.opacity(0.18), Color.blue.opacity(0.08)], startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.cyan.opacity(0.3), lineWidth: 1))
        )
    }

    private func updateBanner(url: URL) -> some View {
        let ver = vm.remoteAppVersion ?? ""
        return Link(destination: url) {
            HStack {
                Image(systemName: "arrow.down.app.fill").font(.title3).foregroundStyle(.green)
                VStack(alignment: .leading, spacing: 2) {
                    Text(vm.l.t("發現新版本 v" + ver + " 可供下載！",
                                "发现新版本 v" + ver + " 可供下载！",
                                "New Version v" + ver + " Available!"))
                        .font(.subheadline).bold().foregroundStyle(.white)
                    Text(vm.l.t("點擊直接下載最新 NX2CloudBuilder.ipa", "点击直接下载最新 NX2CloudBuilder.ipa", "Tap to download latest NX2CloudBuilder.ipa"))
                        .font(.caption2).foregroundStyle(.green)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.green)
            }
            .padding(12)
            .background(Color.green.opacity(0.16))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.green.opacity(0.5), lineWidth: 1))
            .cornerRadius(12)
        }
    }

    private var languageBar: some View {
        Picker("Language", selection: $vm.appLang) {
            ForEach(AppLang.allCases) { lang in
                Text(lang.rawValue).tag(lang)
            }
        }
        .pickerStyle(.segmented)
    }

    private var githubCard: some View {
        TechCard(title: vm.l.t("01 · GitHub 雲端憑證", "01 · GitHub 云端凭证", "01 · GitHub Credentials"), icon: "key.shield.fill") {
            LabeledField(label: vm.l.t("構建倉庫 (Fork 的 NX2Apple)", "构建仓库 (Fork 的 NX2Apple)", "Builder Repo (Forked NX2Apple)"),
                         placeholder: "your-name/NX2Apple", text: $vm.builderRepo)

            VStack(alignment: .leading, spacing: 5) {
                Text(vm.l.t("私人成品倉庫 (Target Private Repo)", "私人成品仓库 (Target Private Repo)", "Target Private Repo"))
                    .font(.caption).foregroundStyle(.secondary)
                HStack {
                    TextField("your-name/your-private-repo", text: $vm.targetRepo)
                        .textFieldStyle(.plain)
                        .font(.subheadline)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    if !vm.savedRepos.isEmpty {
                        Menu {
                            ForEach(vm.savedRepos, id: \.self) { repo in
                                Button {
                                    vm.targetRepo = repo
                                    hideKeyboard()
                                    Task { await vm.refreshStatus() }
                                } label: {
                                    HStack {
                                        Text(repo)
                                        if repo == vm.targetRepo { Image(systemName: "checkmark") }
                                    }
                                }
                            }
                        } label: {
                            Image(systemName: "chevron.down.circle.fill")
                                .font(.body)
                                .foregroundStyle(.cyan)
                        }
                    }
                }
                .padding(10)
                .background(Color.white.opacity(0.06))
                .cornerRadius(10)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("GitHub PAT Token").font(.caption).foregroundStyle(.secondary)
                HStack {
                    SecureField("ghp_xxxxxxxxxxxxxxxxxxxx", text: $vm.githubToken)
                        .textFieldStyle(.plain)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button {
                        if let clip = UIPasteboard.general.string { vm.githubToken = clip }
                    } label: {
                        Image(systemName: "doc.on.clipboard").foregroundStyle(.cyan)
                    }
                }
                .padding(10)
                .background(Color.white.opacity(0.06))
                .cornerRadius(10)
            }
            HStack(spacing: 10) {
                Button {
                    hideKeyboard()
                    vm.saveToken()
                    Task { await vm.refreshStatus() }
                } label: {
                    Label(vm.l.t("儲存並測試", "保存并测试", "Verify"), systemImage: "checkmark.seal.fill")
                        .font(.caption).bold()
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                }
                .buttonStyle(.borderedProminent)
                .tint(.cyan.opacity(0.25))

                Button {
                    hideKeyboard()
                    Task { await vm.deployWorkflows() }
                } label: {
                    Label(vm.l.t("一鍵部署工作流", "一键部署工作流", "Deploy Workflows"), systemImage: "arrow.triangle.2.circlepath.doc.on.clipboard")
                        .font(.caption).bold()
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                }
                .buttonStyle(.borderedProminent)
                .tint(.purple.opacity(0.35))
                .disabled(vm.isWorking)
            }
            Text(vm.l.t("⚠️ 成品倉庫請務必設為 Private；切勿公開分享遊戲檔案或版權金鑰。",
                        "⚠️ 成品仓库请务必设为 Private；切勿公开分享游戏文件或版权密钥。",
                        "⚠️ Keep target repo Private; never share copyrighted files or keys."))
                .font(.caption2)
                .foregroundStyle(.orange.opacity(0.9))
        }
    }

    private var buildConfigCard: some View {
        TechCard(title: vm.l.t("02 · 構建模式與資源配置", "02 · 构建模式与资源配置", "02 · Build Mode & Game Assets"), icon: "slider.horizontal.3") {
            if !vm.savedProfiles.isEmpty {
                let cStr = String(vm.savedProfiles.count)
                Menu {
                    ForEach(vm.savedProfiles) { prof in
                        Button {
                            hideKeyboard()
                            vm.applyProfile(prof)
                        } label: {
                            Text(prof.releaseTag + " (" + prof.mode.title(vm.l) + ")")
                        }
                    }
                } label: {
                    HStack {
                        Image(systemName: "clock.arrow.circlepath").foregroundStyle(.cyan)
                        Text(vm.l.t("📂 快速回填歷史遊戲配置 (" + cStr + " 筆)",
                                    "📂 快速回填历史游戏配置 (" + cStr + " 笔)",
                                    "📂 Load Saved Game Profile (" + cStr + ")"))
                            .font(.caption).bold().foregroundStyle(.cyan)
                        Spacer()
                        Image(systemName: "chevron.up.chevron.down").font(.caption2).foregroundStyle(.cyan)
                    }
                    .padding(10)
                    .background(Color.cyan.opacity(0.14))
                    .cornerRadius(10)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(vm.l.t("選擇輸出模式", "选择输出模式", "Output Target Mode")).font(.caption).foregroundStyle(.secondary)
                Picker("Mode", selection: $vm.selectedMode) {
                    ForEach(BuildMode.allCases) { mode in
                        Text(mode.title(vm.l)).tag(mode)
                    }
                }
                .pickerStyle(.menu)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(8)
                .background(Color.white.opacity(0.06))
                .cornerRadius(10)
                .onChange(of: vm.selectedMode) { _, _ in
                    Task { await vm.refreshStatus() }
                }

                Text(vm.selectedMode.subtitle(vm.l))
                    .font(.caption2)
                    .foregroundStyle(vm.selectedMode == .standalone ? .green : .orange)
            }

            if vm.selectedMode.needsGameInputs {
                LabeledField(label: vm.l.t("版本標籤 · RELEASE_TAG（自動過濾空格）", "版本标签 · RELEASE_TAG（自动过滤空格）", "Release Tag · RELEASE_TAG (Auto-sanitized)"),
                             placeholder: "silksong-v1", text: $vm.releaseTag)
                LabeledField(label: vm.l.t("遊戲主連結 · GAME_URL_1（必須真實檔案直鏈）", "游戏主链接 · GAME_URL_1（必须真实文件直链）", "Main Game URL · GAME_URL_1 (Direct file link)"),
                             placeholder: "https://...", text: $vm.gameUrl1, allowPaste: true)
                LabeledField(label: vm.l.t("分卷第2檔 · GAME_URL_2（無則保持 none）", "分卷第2档 · GAME_URL_2（无则保持 none）", "Split Part 2 · GAME_URL_2 (Optional)"),
                             placeholder: "none", text: $vm.gameUrl2, allowPaste: true)
                LabeledField(label: vm.l.t("遊戲更新檔 · UPDATE_URL（無則保持 none）", "游戏更新档 · UPDATE_URL（无则保持 none）", "Game Update · UPDATE_URL (Optional)"),
                             placeholder: "none", text: $vm.updateUrl, allowPaste: true)
                LabeledField(label: vm.l.t("DLC 擴充包 · DLC_URL（無則保持 none）", "DLC 扩展包 · DLC_URL（无则保持 none）", "DLC Package · DLC_URL (Optional)"),
                             placeholder: "none", text: $vm.dlcUrl, allowPaste: true)
                LabeledField(label: vm.l.t("金鑰檔案 · PROD_KEYS_URL（無則保持 none）", "密钥文件 · PROD_KEYS_URL（无则保持 none）", "Prod Keys URL · PROD_KEYS_URL (Optional)"),
                             placeholder: "none", text: $vm.keysUrl, allowPaste: true)
                LabeledField(label: vm.l.t("壓縮包密碼 · GAME_ZIP_PASS（無則保持 none）", "压缩包密码 · GAME_ZIP_PASS（无则保持 none）", "Archive Password · GAME_ZIP_PASS (Optional)"),
                             placeholder: "none", text: $vm.zipPass, allowPaste: true)
            }
        }
    }

    private var launchButtonCard: some View {
        VStack(spacing: 10) {
            Button {
                hideKeyboard()
                Task { await vm.startCloudBuild() }
            } label: {
                HStack(spacing: 10) {
                    if vm.isWorking {
                        ProgressView().tint(.black)
                    } else {
                        Image(systemName: "bolt.fill")
                    }
                    Text(vm.isWorking
                         ? vm.l.t("正在體檢、加密並點火...", "正在体检、加密并点火...", "Preflight, Encrypting & Dispatching...")
                         : vm.l.t("一鍵加密並啟動雲端構建", "一键加密并启动云端构建", "Encrypt & Start Cloud Build"))
                        .bold()
                }
                .foregroundStyle(.black)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(
                    LinearGradient(colors: [.cyan, Color(red: 0.2, green: 0.85, blue: 0.75)], startPoint: .leading, endPoint: .trailing)
                )
                .cornerRadius(14)
                .shadow(color: .cyan.opacity(0.4), radius: 10, y: 4)
            }
            .disabled(vm.isWorking)

            if !vm.statusLog.isEmpty {
                Text(vm.statusLog)
                    .font(.caption)
                    .foregroundStyle(.cyan)
                    .multilineTextAlignment(.center)
            }

            if let diag = vm.diagnosticMessage {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Image(systemName: "stethoscope").foregroundStyle(.red)
                        Text(vm.l.t("智能錯誤診斷與解決建議", "智能错误诊断与解决建议", "Smart Error Diagnosis")).font(.caption).bold().foregroundStyle(.red)
                        Spacer()
                        Button { vm.diagnosticMessage = nil } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(.gray)
                        }
                    }
                    Text(diag).font(.caption2).foregroundStyle(.white)
                }
                .padding(12)
                .background(Color.red.opacity(0.15))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.red.opacity(0.45), lineWidth: 1))
                .cornerRadius(12)
            }
        }
    }

    private var statusAndAssetsCard: some View {
        TechCard(title: vm.l.t("03 · 當前構建進度與成品下載", "03 · 当前构建进度与成品下载", "03 · Active Build & Downloads"), icon: "arrow.down.doc.fill") {
            Toggle(isOn: $vm.autoPolling) {
                Text(vm.l.t("編譯進行中每 20 秒自動刷新進度", "编译进行中每 20 秒自动刷新进度", "Auto-refresh every 20s while running"))
                    .font(.caption).foregroundStyle(.secondary)
            }
            .tint(.cyan)
            .onChange(of: vm.autoPolling) { _, _ in vm.startPollingIfNeeded() }

            HStack(spacing: 8) {
                Button {
                    hideKeyboard()
                    Task { await vm.refreshStatus() }
                } label: {
                    Label(vm.l.t("刷新進度", "刷新进度", "Refresh"), systemImage: "arrow.clockwise")
                        .font(.caption2).bold()
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                }
                .buttonStyle(.bordered).tint(.cyan)

                Button {
                    hideKeyboard()
                    showDownloads = true
                } label: {
                    Label(vm.l.t("下載與管理", "下载与管理", "Downloads"), systemImage: "arrow.down.circle.fill")
                        .font(.caption2).bold()
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                }
                .buttonStyle(.bordered).tint(.green)

                Button {
                    hideKeyboard()
                    showAllRuns = true
                } label: {
                    Label(vm.l.t("全部任務", "全部任务", "All Runs"), systemImage: "list.bullet.rectangle")
                        .font(.caption2).bold()
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                }
                .buttonStyle(.bordered).tint(.purple)
            }

            if !vm.latestAssets.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text(vm.l.t("可下載成品分卷 (" + vm.releaseTag + ")：", "可下载成品分卷 (" + vm.releaseTag + ")：", "Ready Assets (" + vm.releaseTag + "):"))
                        .font(.caption).bold().foregroundStyle(.green)
                    ForEach(vm.latestAssets) { asset in
                        if let url = URL(string: asset.browser_download_url) {
                            Link(destination: url) {
                                HStack {
                                    Image(systemName: "arrow.down.circle.fill").foregroundStyle(.green)
                                    Text(asset.name).font(.footnote).lineLimit(1)
                                    Spacer()
                                    Text(ByteCountFormatter.string(fromByteCount: Int64(asset.size), countStyle: .file))
                                        .font(.caption2).foregroundStyle(.secondary)
                                }
                                .padding(10)
                                .background(Color.green.opacity(0.12))
                                .cornerRadius(10)
                            }
                        }
                    }
                }
            }

            if vm.filteredRuns.isEmpty {
                Text(vm.l.t("暫無與當前模式相關的構建紀錄", "暂无与当前模式相关的构建记录", "No recent runs for selected mode"))
                    .font(.caption2).foregroundStyle(.secondary)
            } else {
                VStack(spacing: 8) {
                    ForEach(vm.filteredRuns) { run in
                        RunRowView(run: run, vm: vm)
                    }
                }
            }
        }
    }
}

struct AllRunsHistoryView: View {
    @ObservedObject var vm: BuilderViewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if vm.allBuildRuns.isEmpty {
                    Text(vm.l.t("尚無構建任務紀錄", "尚无构建任务记录", "No build history found"))
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    ForEach(vm.allBuildRuns) { run in
                        RunRowView(run: run, vm: vm)
                            .listRowBackground(Color.clear)
                    }
                }
            }
            .navigationTitle(vm.l.t("全部雲端構建任務", "全部云端构建任务", "All Cloud Build Tasks"))
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { Task { await vm.refreshStatus() } } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(vm.l.t("完成", "完成", "Done")) { dismiss() }
                }
            }
        }
    }
}

struct RunRowView: View {
    let run: WorkflowRun
    @ObservedObject var vm: BuilderViewModel

    private func formatLocalTime(_ iso: String) -> String {
        let f = ISO8601DateFormatter()
        if let date = f.date(from: iso) {
            let out = DateFormatter()
            out.timeZone = .current
            out.dateFormat = "yyyy-MM-dd HH:mm:ss"
            return out.string(from: date)
        }
        return iso.replacingOccurrences(of: "T", with: " ").replacingOccurrences(of: "Z", with: "")
    }

    var body: some View {
        let isActive = (run.status == "in_progress" || run.status == "queued")
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(run.name ?? "Workflow").font(.footnote).bold().foregroundStyle(.white).lineLimit(1)
                        if let tag = vm.tagForRun(run) {
                            Text(tag)
                                .font(.caption2).bold()
                                .padding(.horizontal, 6).padding(.vertical, 1)
                                .background(Color.cyan.opacity(0.22))
                                .foregroundStyle(.cyan)
                                .clipShape(Capsule())
                        }
                    }
                    Text(formatLocalTime(run.created_at))
                        .font(.caption2).foregroundStyle(.secondary)
                }
                Spacer()
                StatusBadge(status: run.status, conclusion: run.conclusion)
            }

            HStack(spacing: 8) {
                if isActive {
                    Button(role: .destructive) {
                        Task { await vm.cancelWorkflow(runId: run.id) }
                    } label: {
                        Label(vm.l.t("取消任務", "取消任务", "Cancel"), systemImage: "stop.circle.fill")
                            .font(.caption2).bold()
                    }
                    .buttonStyle(.borderedProminent).tint(.orange.opacity(0.4))
                } else if run.conclusion == "failure" || run.conclusion == "cancelled" {
                    Button {
                        Task { await vm.retryWorkflow(runId: run.id) }
                    } label: {
                        Label(vm.l.t("直接重試", "直接重试", "Retry"), systemImage: "arrow.clockwise.circle.fill")
                            .font(.caption2).bold()
                    }
                    .buttonStyle(.borderedProminent).tint(.cyan.opacity(0.35))

                    if run.conclusion == "failure" {
                        Button {
                            Task { await vm.inspectRunFailure(run) }
                        } label: {
                            Label(vm.l.t("診斷", "诊断", "Diagnose"), systemImage: "stethoscope")
                                .font(.caption2).bold()
                        }
                        .buttonStyle(.borderedProminent).tint(.red.opacity(0.35))
                    }
                }

                if let webUrl = URL(string: run.html_url) {
                    Link(destination: webUrl) {
                        Label(vm.l.t("日誌", "日志", "Log"), systemImage: "safari")
                            .font(.caption2)
                    }
                    .buttonStyle(.bordered).tint(.gray)
                }
            }
        }
        .padding(10)
        .background(Color.white.opacity(0.05))
        .cornerRadius(10)
    }
}

struct DownloadsCenterView: View {
    @ObservedObject var vm: BuilderViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var releaseToDelete: GitHubRelease? = nil

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    TechCard(title: vm.l.t("官方核心工具（公開發佈）", "官方核心工具（公开发布）", "Official Core Apps (Public)"), icon: "app.badge.checkmark.fill") {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Image(systemName: "app.badge.checkmark.fill").foregroundStyle(.cyan)
                                Text(vm.builderAppTitle.isEmpty ? "NX2CloudBuilder iOS App" : vm.builderAppTitle)
                                    .font(.subheadline).bold()
                            }
                            ForEach(vm.builderAppReleases) { asset in
                                if let url = URL(string: asset.browser_download_url) {
                                    Link(destination: url) {
                                        HStack {
                                            Text(asset.name).font(.caption).foregroundStyle(.cyan)
                                            Spacer()
                                            Text(ByteCountFormatter.string(fromByteCount: Int64(asset.size), countStyle: .file))
                                                .font(.caption2).foregroundStyle(.secondary)
                                            Image(systemName: "arrow.down.circle.fill").foregroundStyle(.cyan)
                                        }
                                    }
                                }
                            }
                        }

                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Image(systemName: "shippingbox.fill").foregroundStyle(.orange)
                                Text(vm.shellVersionTitle.isEmpty ? "NX2Apple Shared Shell App" : vm.shellVersionTitle)
                                    .font(.subheadline).bold()
                            }
                            Text(vm.l.t("⚠️ 共享殼與熱載入模式仍在持續優化中，建議優先選用獨立完整包",
                                        "⚠️ 共享壳与热加载模式仍在持续优化中，建议优先选用独立完整包",
                                        "⚠️ Shared Shell & Hotload are still being improved; Standalone IPA is recommended"))
                                .font(.caption2).foregroundStyle(.orange)
                            ForEach(vm.shellReleases) { asset in
                                if let url = URL(string: asset.browser_download_url) {
                                    Link(destination: url) {
                                        HStack {
                                            Text(asset.name).font(.caption).foregroundStyle(.orange)
                                            Spacer()
                                            Text(ByteCountFormatter.string(fromByteCount: Int64(asset.size), countStyle: .file))
                                                .font(.caption2).foregroundStyle(.secondary)
                                            Image(systemName: "arrow.down.circle.fill").foregroundStyle(.orange)
                                        }
                                    }
                                }
                            }
                        }
                    }

                    TechCard(title: vm.l.t("私人成品倉庫（依遊戲 Tag 管理與刪除）", "私人成品仓库（依游戏 Tag 管理与删除）", "Private Repo Game Releases"), icon: "archivebox.fill") {
                        if vm.isLoadingDownloads {
                            ProgressView()
                        } else if vm.targetGameReleases.isEmpty {
                            Text(vm.l.t("暫無遊戲成品或尚未填寫私人成品倉庫", "暂无游戏成品或尚未填写私人成品仓库", "No game releases found in Target Repo"))
                                .font(.caption).foregroundStyle(.secondary)
                        } else {
                            ForEach(vm.targetGameReleases) { rel in
                                let cleanAssets = rel.assets.filter { !$0.name.lowercased().hasSuffix(".txt") }
                                VStack(alignment: .leading, spacing: 8) {
                                    HStack {
                                        Text(rel.tag_name).font(.headline).foregroundStyle(.green)
                                        Spacer()
                                        Button(role: .destructive) {
                                            releaseToDelete = rel
                                        } label: {
                                            Label(vm.l.t("刪除雲端成品", "删除云端成品", "Delete"), systemImage: "trash")
                                                .font(.caption2)
                                        }
                                        .buttonStyle(.borderless)
                                    }
                                    ForEach(cleanAssets) { asset in
                                        if let url = URL(string: asset.browser_download_url) {
                                            Link(destination: url) {
                                                HStack {
                                                    Image(systemName: "arrow.down.doc.fill").foregroundStyle(.green)
                                                    Text(asset.name).font(.caption).lineLimit(1)
                                                    Spacer()
                                                    Text(ByteCountFormatter.string(fromByteCount: Int64(asset.size), countStyle: .file))
                                                        .font(.caption2).foregroundStyle(.secondary)
                                                }
                                                .padding(.vertical, 3)
                                            }
                                        }
                                    }
                                }
                                .padding(.vertical, 4)
                            }
                        }
                    }
                }
                .padding()
            }
            .navigationTitle(vm.l.t("下載與成品管理", "下载与成品管理", "Downloads & Releases"))
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { Task { await vm.loadAllDownloads() } } label: { Image(systemName: "arrow.clockwise") }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(vm.l.t("完成", "完成", "Done")) { dismiss() }
                }
            }
            .alert(vm.l.t("確定永久刪除此雲端成品？", "确定永久删除此云端成品？", "Delete this cloud release?"), isPresented: Binding(get: { releaseToDelete != nil }, set: { if !$0 { releaseToDelete = nil } })) {
                Button(vm.l.t("確認刪除", "确认删除", "Delete"), role: .destructive) {
                    if let target = releaseToDelete { Task { await vm.deleteTargetRelease(target) } }
                    releaseToDelete = nil
                }
                Button(vm.l.t("取消", "取消", "Cancel"), role: .cancel) { releaseToDelete = nil }
            }
            .task { await vm.loadAllDownloads() }
        }
    }
}

struct TechCard<Content: View>: View {
    let title: String
    let icon: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                Image(systemName: icon).foregroundStyle(.cyan)
                Text(title).font(.subheadline).bold().foregroundStyle(.white)
            }
            content
        }
        .padding()
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(Color(red: 0.09, green: 0.11, blue: 0.16))
                .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.white.opacity(0.08), lineWidth: 1))
        )
    }
}

struct LabeledField: View {
    let label: String
    let placeholder: String
    @Binding var text: String
    var allowPaste: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            HStack {
                TextField(placeholder, text: $text)
                    .textFieldStyle(.plain)
                    .font(.subheadline)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                if allowPaste {
                    Button {
                        if let clip = UIPasteboard.general.string { text = clip }
                    } label: {
                        Image(systemName: "doc.on.clipboard").font(.caption).foregroundStyle(.cyan)
                    }
                    if !text.isEmpty && text != "none" {
                        Button { text = "none" } label: {
                            Image(systemName: "xmark.circle.fill").font(.caption).foregroundStyle(.gray)
                        }
                    }
                }
            }
            .padding(10)
            .background(Color.white.opacity(0.06))
            .cornerRadius(10)
        }
    }
}

struct StatusBadge: View {
    let status: String
    let conclusion: String?

    var body: some View {
        let color: Color = {
            if conclusion == "success" { return .green }
            if conclusion == "failure" || conclusion == "cancelled" { return .red }
            return .orange
        }()
        Text((conclusion ?? status).uppercased())
            .font(.caption2).bold()
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(color.opacity(0.2))
            .foregroundStyle(color)
            .clipShape(Capsule())
    }
}

struct ProfilesManagerView: View {
    @ObservedObject var vm: BuilderViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var searchText = ""
    @State private var editingProfile: BuildProfile? = nil
    enum ProfileAlertType: Identifiable {
        case confirmDelete(BuildProfile)
        case info(String)
        var id: String {
            switch self {
            case .confirmDelete(let p): return "del_" + p.id
            case .info(let msg): return "info_" + msg
            }
        }
    }
    @State private var activeAlert: ProfileAlertType? = nil

    var filtered: [BuildProfile] {
        if searchText.isEmpty { return vm.savedProfiles }
        return vm.savedProfiles.filter {
            $0.releaseTag.localizedCaseInsensitiveContains(searchText) ||
            $0.targetRepo.localizedCaseInsensitiveContains(searchText)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 10) {
                        Button {
                            UIPasteboard.general.string = vm.exportProfilesJSON()
                            activeAlert = .info(vm.l.t("已複製全部配置 JSON！", "已复制全部配置 JSON！", "Profiles JSON copied!"))
                        } label: {
                            Label(vm.l.t("備份全部配置", "备份全部配置", "Export All"), systemImage: "square.and.arrow.up")
                                .font(.caption).bold()
                        }
                        .buttonStyle(.bordered).tint(.cyan)

                        Button {
                            if let clip = UIPasteboard.general.string, vm.importProfilesJSON(clip) {
                                activeAlert = .info(vm.l.t("成功還原配置！", "成功还原配置！", "Profiles restored!"))
                            } else {
                                activeAlert = .info(vm.l.t("剪貼板無有效 JSON", "剪贴板无有效 JSON", "No valid JSON"))
                            }
                        } label: {
                            Label(vm.l.t("從剪貼板還原", "从剪贴板还原", "Import JSON"), systemImage: "square.and.arrow.down")
                                .font(.caption).bold()
                        }
                        .buttonStyle(.bordered).tint(.green)
                    }
                }

                if filtered.isEmpty {
                    Text(vm.l.t("尚無已儲存的遊戲配置，啟動構建後會自動記錄於此。",
                                "尚无已保存的游戏配置，启动构建后会自动记录于此。",
                                "No saved profiles yet. Profiles auto-save when you start a build."))
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    ForEach(filtered) { prof in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text(prof.releaseTag).font(.headline).foregroundStyle(.cyan)
                                Spacer()
                                Text(prof.mode.title(vm.l)).font(.caption2).foregroundStyle(.secondary)
                            }
                            if !prof.targetRepo.isEmpty {
                                Text("Repo: " + prof.targetRepo).font(.caption2).foregroundStyle(.gray)
                            }
                            Text(prof.gameUrl1).font(.caption2).lineLimit(1).foregroundStyle(.white.opacity(0.8))

                            HStack(spacing: 10) {
                                Button {
                                    vm.applyProfile(prof)
                                    dismiss()
                                } label: {
                                    Label(vm.l.t("載入使用", "载入使用", "Load"), systemImage: "arrow.uturn.left.circle.fill")
                                        .font(.caption2).bold()
                                }
                                .buttonStyle(.borderedProminent).tint(.cyan.opacity(0.3))

                                Button { editingProfile = prof } label: {
                                    Label(vm.l.t("檢視 / 修改", "查看 / 修改", "Edit"), systemImage: "pencil.circle")
                                        .font(.caption2)
                                }
                                .buttonStyle(.bordered).tint(.orange)

                                Spacer()

                                Button(role: .destructive) {
                                    activeAlert = .confirmDelete(prof)
                                } label: {
                                    Image(systemName: "trash").font(.caption).padding(6)
                                }
                                .buttonStyle(.borderless)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
            .searchable(text: $searchText, prompt: vm.l.t("搜尋標籤或倉庫...", "搜索标签或仓库...", "Search tag or repo..."))
            .navigationTitle(vm.l.t("歷史配置管理庫", "历史配置管理库", "Saved Build Profiles"))
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(vm.l.t("完成", "完成", "Done")) { dismiss() }
                }
            }
            .sheet(item: $editingProfile) { item in
                ProfileDetailEditor(profile: item, l: vm.l) { vm.updateProfile($0) }
            }
            .alert(item: $activeAlert) { alert in
                switch alert {
                case .confirmDelete(let prof):
                    return Alert(
                        title: Text(vm.l.t("確定要刪除此遊戲配置嗎？", "确定要删除此游戏配置吗？", "Delete this saved profile?")),
                        message: Text(prof.releaseTag),
                        primaryButton: .destructive(Text(vm.l.t("確認刪除", "确认删除", "Delete"))) { vm.deleteProfile(prof) },
                        secondaryButton: .cancel(Text(vm.l.t("取消", "取消", "Cancel")))
                    )
                case .info(let msg):
                    return Alert(title: Text(msg), dismissButton: .default(Text("OK")))
                }
            }
        }
    }
}

struct ProfileDetailEditor: View {
    @State var profile: BuildProfile
    let l: L10n
    var onSave: (BuildProfile) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section(l.t("基本配置", "基本配置", "Basic Settings")) {
                    editRow(title: "RELEASE_TAG", text: $profile.releaseTag)
                    editRow(title: "TARGET_REPO", text: $profile.targetRepo)
                    Picker(l.t("輸出模式", "输出模式", "Build Mode"), selection: $profile.mode) {
                        ForEach(BuildMode.allCases) { m in Text(m.title(l)).tag(m) }
                    }
                }
                Section(l.t("資源連結與參數", "资源链接与参数", "Asset URLs & Secrets")) {
                    editRow(title: "GAME_URL_1", text: $profile.gameUrl1)
                    editRow(title: "GAME_URL_2", text: $profile.gameUrl2)
                    editRow(title: "UPDATE_URL", text: $profile.updateUrl)
                    editRow(title: "DLC_URL", text: $profile.dlcUrl)
                    editRow(title: "PROD_KEYS_URL", text: $profile.keysUrl)
                    editRow(title: "GAME_ZIP_PASS", text: $profile.zipPass)
                }
            }
            .navigationTitle(profile.releaseTag)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button(l.t("取消", "取消", "Cancel")) { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(l.t("儲存", "保存", "Save")) { onSave(profile); dismiss() }.bold()
                }
            }
        }
    }

    private func editRow(title: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).font(.caption).bold().foregroundStyle(.cyan)
                Spacer()
                Button { UIPasteboard.general.string = text.wrappedValue } label: {
                    Image(systemName: "doc.on.doc").font(.caption)
                }.buttonStyle(.borderless)
                Button {
                    if let clip = UIPasteboard.general.string { text.wrappedValue = clip }
                } label: {
                    Image(systemName: "doc.on.clipboard").font(.caption)
                }.buttonStyle(.borderless)
            }
            TextField(title, text: text).font(.footnote).textInputAutocapitalization(.never).autocorrectionDisabled()
        }
    }
}

struct GuideSheetView: View {
    let l: L10n
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    guideBox(num: "01", icon: "folder.badge.plus", color: .cyan,
                             title: l.t("建立雙倉庫（公開構建 + 私人成品）", "建立双仓库（公开构建 + 私人成品）", "Dual Repositories Setup"),
                             items: [
                                l.t("Fork 原作者 LNPANDY/NX2Apple（保持 Public 享免費算力）。", "Fork 原作者 LNPANDY/NX2Apple（保持 Public 享免费算力）。", "Fork LNPANDY/NX2Apple (keep Public for free runner minutes)."),
                                l.t("另建 Private 私人倉庫接收成品（若為空倉庫，本 App 會自動初始化）。", "另建 Private 私人仓库接收成品（若为空仓库，本 App 会自动初始化）。", "Create a Private repo for releases (auto-initialized if empty).")
                             ])

                    guideBox(num: "02", icon: "key.fill", color: .purple,
                             title: l.t("設定 Token 並一鍵部署工作流", "设定 Token 并一键部署工作流", "Token & Deploy Workflows"),
                             items: [
                                l.t("Fine-grained Token 需授權上述兩個倉庫，並開啟 Actions / Contents / Secrets / Workflows 讀寫。", "Fine-grained Token 需授权上述两个仓库，并开启 Actions / Contents / Secrets / Workflows 读写。", "Grant repo access & Read/Write for Actions, Contents, Secrets, Workflows."),
                                l.t("初次使用請按「一鍵部署工作流」自動寫入編譯腳本。", "初次使用请按“一键部署工作流”自动写入编译脚本。", "Tap 'Deploy Workflows' on first setup.")
                             ])

                    guideBox(num: "03", icon: "tag.fill", color: .green,
                             title: l.t("模式選擇與標籤緩存（優先推薦獨立完整包）", "模式选择与标签缓存（优先推荐独立完整包）", "Modes & Caching (Standalone Recommended)"),
                             items: [
                                l.t("✅ 獨立完整包（已實機驗證 100% 滿畫質暢玩）：產出完整 IPA 與分離 IMG，最穩定推薦優先選用。", "✅ 独立完整包（已实机验证 100% 满画质畅玩）：产出完整 IPA 与分离 IMG，最稳定推荐优先选用。", "✅ Standalone Package (100% Verified): Full IPA + separate IMG. Most stable & recommended."),
                                l.t("⚠️ 共享殼熱載入與純殼模式目前仍在持續優化相容性中；RELEASE_TAG 不可含空格（如 silksong-v1）。", "⚠️ 共享壳热加载与纯壳模式目前仍在持续优化兼容性中；RELEASE_TAG 不可含空格（如 silksong-v1）。", "⚠️ Shared Shell & Hotload modes are still being refined. No spaces in RELEASE_TAG.")
                             ])

                    guideBox(num: "04", icon: "link.badge.plus", color: .orange,
                             title: l.t("直鏈要求與免責聲明", "直链要求与免责声明", "Direct Links & Disclaimer"),
                             items: [
                                l.t("必須填入真實檔案直鏈（網頁預覽頁會導致解壓失敗）。", "必须填入真实文件直链（网页预览页会导致解压失败）。", "Use true direct file URLs (web preview pages will fail)."),
                                l.t("第三方網盤僅作技術測試參考，與本工具無關；請僅使用個人合法備份。", "第三方网盘仅作技术测试参考，与本工具无关；请仅使用个人合法备份。", "Third-party hosts are unaffiliated; use legal backups only.")
                             ])

                    guideBox(num: "05", icon: "iphone.and.arrow.forward", color: .pink,
                             title: l.t("匯入共享殼與防閃退守則", "导入共享壳与防闪退守则", "Import & Stability Rules"),
                             items: [
                                l.t("解壓 .001 後將 Frameworks 與 games 貼入共享殼 Documents 目錄。", "解压 .001 后将 Frameworks 与 games 贴入共享壳 Documents 目录。", "Copy extracted Frameworks & games into Shared Shell Documents."),
                                l.t("首次使用請在共享殼設定匯入 .p12 證書進行本地簽名。", "首次使用请在共享壳设置导入 .p12 证书进行本地签名。", "Import your .p12 certificate in Shared Shell Settings."),
                                l.t("切換不同遊戲前，請先從 iOS 多工後台上滑徹底關閉共享殼再重開。", "切换不同游戏前，请先从 iOS 多工后台上滑彻底关闭共享壳再重开。", "Force-close Shared Shell app before switching to a different game.")
                             ])
                }
                .padding()
            }
            .background(Color(red: 0.05, green: 0.06, blue: 0.09).ignoresSafeArea())
            .navigationTitle(l.t("使用教學與排錯", "使用教学与排错", "User Guide & FAQ"))
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(l.t("完成", "完成", "Done")) { dismiss() }
                }
            }
        }
    }

    private func guideBox(num: String, icon: String, color: Color, title: String, items: [String]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(num).font(.caption2).bold()
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(color.opacity(0.25)).foregroundStyle(color).clipShape(Capsule())
                Image(systemName: icon).foregroundStyle(color)
                Text(title).font(.subheadline).bold().foregroundStyle(.white)
            }
            ForEach(items, id: \.self) { line in
                HStack(alignment: .top, spacing: 6) {
                    Text("•").foregroundStyle(color).bold()
                    Text(line).font(.caption).foregroundStyle(.white.opacity(0.85))
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color(red: 0.09, green: 0.11, blue: 0.16)))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(color.opacity(0.25), lineWidth: 1))
    }
}

enum KeychainHelper {
    static func save(key: String, value: String) {
        let data = Data(value.utf8)
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: key]
        SecItemDelete(q as CFDictionary)
        SecItemAdd([kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: key, kSecValueData as String: data] as CFDictionary, nil)
    }
    static func load(key: String) -> String? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: key, kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        var item: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
}
