import SwiftUI
import Security
import TweetNacl
import CryptoKit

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

extension String {
    func sha256Hash() -> String {
        let data = Data(self.utf8)
        let hash = SHA256.hash(data: data)
        return hash.compactMap { String(format: "%02x", $0) }.joined()
    }
}

extension View {
    func hideKeyboard() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }
}

struct WorkflowTemplateItem: Identifiable {
    let id = UUID()
    let fileName: String
    var content: String
    var remoteSha: String?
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
    @Published var fullFailureLog: String? = nil
    @Published var workflowDiffWarning: String? = nil
    @Published var useCustomWorkflowMode: Bool = false
    @Published var customWorkflowFiles: [WorkflowTemplateItem] = []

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
        ["api", "github", "com"].joined(separator: ".")
    }
    private var templateRoot: String {
        ["raw", "githubusercontent", "com"].joined(separator: ".")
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
        guard let url = URL(string: "https://\(apiRoot)/abc09-lab/NX2CloudBuilder/releases/tags/cloud-builder-app") else { return }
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
        if useCustomWorkflowMode {
            statusLog = l.t("已開啟自定義模板模式，「一鍵部署工作流」已被禁用。",
                            "已开启自定义模板模式，「一键部署工作流」已被禁用。",
                            "Custom workflow mode enabled, deploy workflows is disabled.")
            return
        }
        saveToken()
        isWorking = true
        defer { isWorking = false }
        workflowDiffWarning = nil
        let files = ["build_nx2apple.yml", "build_nx2apple2.yml", "build_nx2apple_shell.yml"]
        do {
            var needConfirmOverride = false
            var diffFiles: [String] = []
            for (idx, file) in files.enumerated() {
                let s = String(idx + 1)
                statusLog = l.t("正在檢查工作流 (" + s + "/3): " + file,
                                "正在检查工作流 (" + s + "/3): " + file,
                                "Checking workflow (" + s + "/3): " + file)
                guard let tplUrl = URL(string: "https://\(templateRoot)/abc09-lab/NX2CloudBuilder/main/templates/\(file)") else { continue }
                let (tplData, tplResp) = try await URLSession.shared.data(from: tplUrl)
                guard (tplResp as? HTTPURLResponse)?.statusCode == 200 else {
                    throw NSError(domain: "Template", code: 404, userInfo: [NSLocalizedDescriptionKey: "404 \(file)"])
                }
                let tplText = String(data: tplData, encoding: .utf8) ?? ""
                let tplHash = tplText.sha256Hash()
                let targetUrl = URL(string: "https://\(apiRoot)/\(builderRepo)/contents/.github/workflows/\(file)")!
                var existingSha: String? = nil
                var existingText: String? = nil
                if let (getData, getResp) = try? await authorizedRequest(url: targetUrl),
                   (getResp as? HTTPURLResponse)?.statusCode == 200,
                   let json = try? JSONSerialization.jsonObject(with: getData) as? [String: Any] {
                    existingSha = json["sha"] as? String
                    if let b64 = json["content"] as? String,
                       let d = Data(base64Encoded: b64) {
                        existingText = String(data: d, encoding: .utf8)
                    }
                }
                let existingHash = existingText?.sha256Hash() ?? ""
                if existingSha != nil && existingHash != tplHash {
                    needConfirmOverride = true
                    diffFiles.append(file)
                }
            }
            if needConfirmOverride {
                workflowDiffWarning = l.t("⚠️ 檢測到倉庫內工作流與上游模板內容不一致：",
                                          "⚠️ 检测到仓库内工作流与上游模板内容不一致：",
                                          "⚠️ Detected local workflow modifications:") + "\n" + diffFiles.joined(separator: ", ")
                statusLog = workflowDiffWarning!
            }
            for (idx, file) in files.enumerated() {
                let s = String(idx + 1)
                statusLog = l.t("正在部署工作流 (" + s + "/3): " + file,
                                "正在部署工作流 (" + s + "/3): " + file,
                                "Deploying workflow (" + s + "/3): " + file)
                guard let tplUrl = URL(string: "https://\(templateRoot)/abc09-lab/NX2CloudBuilder/main/templates/\(file)") else { continue }
                let (tplData, _) = try await URLSession.shared.data(from: tplUrl)
                let targetUrl = URL(string: "https://\(apiRoot)/\(builderRepo)/contents/.github/workflows/\(file)")!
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

    func loadRepoWorkflowTemplates() async {
        let fileList = ["build_nx2apple.yml", "build_nx2apple2.yml", "build_nx2apple_shell.yml"]
        var items: [WorkflowTemplateItem] = []
        for name in fileList {
            let url = URL(string: "https://\(apiRoot)/\(builderRepo)/contents/.github/workflows/\(name)")!
            do {
                let (data, resp) = try await authorizedRequest(url: url)
                guard (resp as? HTTPURLResponse)?.statusCode == 200 else {
                    items.append(WorkflowTemplateItem(fileName: name, content: "", remoteSha: nil))
                    continue
                }
                guard let json = try JSONSerialization.jsonObject(with: data) as? [String:Any] else {
                    items.append(WorkflowTemplateItem(fileName: name, content: "", remoteSha: nil))
                    continue
                }
                let sha = json["sha"] as? String
                if let b64 = json["content"] as? String, let d = Data(base64Encoded: b64) {
                    let txt = String(data:d, encoding:.utf8) ?? ""
                    items.append(WorkflowTemplateItem(fileName: name, content: txt, remoteSha: sha))
                } else {
                    items.append(WorkflowTemplateItem(fileName: name, content: "", remoteSha: sha))
                }
            } catch {
                items.append(WorkflowTemplateItem(fileName: name, content: "", remoteSha: nil))
            }
        }
        self.customWorkflowFiles = items
    }

    func uploadSingleWorkflowTemplate(item: WorkflowTemplateItem) async throws {
        let targetUrl = URL(string: "https://\(apiRoot)/\(builderRepo)/contents/.github/workflows/\(item.fileName)")!
        var payload: [String:Any] = [
            "message": "Update via Custom Workflow Editor in NX2CloudBuilder",
            "content": Data(item.content.utf8).base64EncodedString()
        ]
        if let sha = item.remoteSha {
            payload["sha"] = sha
        }
        var req = URLRequest(url: targetUrl)
        req.httpMethod = "PUT"
        req.httpBody = try JSONSerialization.data(withJSONObject: payload)
        _ = try await authorizedRequest(request: req)
        await refreshStatus()
    }

    func reloadOfficialTemplatesToCustomBuffer() async throws {
        let fileList = ["build_nx2apple.yml", "build_nx2apple2.yml", "build_nx2apple_shell.yml"]
        var items: [WorkflowTemplateItem] = []
        for name in fileList {
            guard let tplUrl = URL(string: "https://\(templateRoot)/abc09-lab/NX2CloudBuilder/main/templates/\(name)") else { continue }
            let (data, resp) = try await URLSession.shared.data(from: tplUrl)
            guard (resp as? HTTPURLResponse)?.statusCode == 200 else { continue }
            let text = String(data:data, encoding:.utf8) ?? ""
            items.append(WorkflowTemplateItem(fileName: name, content: text, remoteSha: nil))
        }
        self.customWorkflowFiles = items
    }

    private func preflightCheckAndInitRepo(_ repo: String) async throws {
        let cleanRepo = repo.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanRepo.isEmpty else { return }
        let repoUrl = URL(string: "https://\(apiRoot)/\(cleanRepo)")!
        let (data, _) = try await authorizedRequest(url: repoUrl)
        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let size = json["size"] as? Int, size == 0 {
            let readmeUrl = URL(string: "https://\(apiRoot)/\(cleanRepo)/contents/README.md")!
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
        if let url = URL(string: "https://\(apiRoot)/\(builderRepo)/actions/runs/\(runId)/cancel") {
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            _ = try? await authorizedRequest(request: req)
        }
        try? await Task.sleep(nanoseconds: 3_000_000_000)
        await refreshStatus()
        if let target = allRuns.first(where: { $0.id == runId }), target.status == "queued" {
            if let delUrl = URL(string: "https://\(apiRoot)/\(builderRepo)/actions/runs/\(runId)") {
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
        guard let url = URL(string: "https://\(apiRoot)/\(builderRepo)/actions/runs/\(runId)/jobs"),
              let (data, _) = try? await authorizedRequest(url: url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let jobs = json["jobs"] as? [[String: Any]] else {
            return false
        }
        return jobs.isEmpty || (jobs.first?["steps"] as? [Any])?.isEmpty == true
    }

    private func rerunWorkflow(runId: Int) async {
        guard let url = URL(string: "https://\(apiRoot)/\(builderRepo)/actions/runs/\(runId)/rerun") else { return }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        _ = try await authorizedRequest(request: req)
    }

    func refreshStatus() async {
        await checkForAppUpdate()
        guard !githubToken.isEmpty else { return }
        do {
            let runsUrl = URL(string: "https://\(apiRoot)/\(builderRepo)/actions/runs?per_page=15")!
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
                let relUrl = URL(string: "https://\(apiRoot)/\(targetRepo)/releases/tags/\(activeTag)")!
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
        if let url = URL(string: "https://\(apiRoot)/abc09-lab/NX2CloudBuilder/releases/tags/cloud-builder-app"),
           let (data, resp) = try? await publicOrAuthRequest(url: url),
           (resp as? HTTPURLResponse)?.statusCode == 200,
           let rel = try? JSONDecoder().decode(GitHubRelease.self, from: data) {
            self.builderAppTitle = rel.name ?? rel.tag_name
            self.builderAppReleases = rel.assets.filter { !$0.name.lowercased().hasSuffix(".txt") }
        }
        if let url = URL(string: "https://\(apiRoot)/abc09-lab/NX2CloudBuilder/releases/tags/nx2apple-shell"),
           let (data, resp) = try? await publicOrAuthRequest(url: url),
           (resp as? HTTPURLResponse)?.statusCode == 200,
           let rel = try? JSONDecoder().decode(GitHubRelease.self, from: data) {
            self.shellVersionTitle = rel.name ?? rel.tag_name
            self.shellReleases = rel.assets.filter { !$0.name.lowercased().hasSuffix(".txt") }
        }
        let cleanTarget = targetRepo.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanTarget.isEmpty, !githubToken.isEmpty,
           let url = URL(string: "https://\(apiRoot)/\(cleanTarget)/releases?per_page=30"),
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
        if let url = URL(string: "https://\(apiRoot)/\(cleanTarget)/releases/\(rel.id)") {
            var req = URLRequest(url: url)
            req.httpMethod = "DELETE"
            _ = try? await authorizedRequest(request: req)
        }
        if let tagUrl = URL(string: "https://\(apiRoot)/\(cleanTarget)/git/refs/tags/\(rel.tag_name)") {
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
        fullFailureLog = nil
        do {
            let jobsUrl = URL(string: "https://\(apiRoot)/\(builderRepo)/actions/runs/\(run.id)/jobs")!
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
            let logUrl = URL(string: "https://\(apiRoot)/\(builderRepo)/actions/jobs/\(failedJob.id)/logs")!
            let (logData, _) = try await authorizedRequest(url: logUrl)
            let fullLog = String(data: logData, encoding: .utf8) ?? ""
            fullFailureLog = fullLog
            var errorLines: [String] = []
            fullLog.enumerateLines { line,_ in
                if line.contains("FATAL:") || line.contains("curl:") || line.contains("exit code") {
                    errorLines.append(line)
                    if errorLines.count >= 3 { return }
                }
            }
            let errorSnippet = errorLines.joined(separator: "\n")
            let advice = diagnoseError(text: failedStepName + "\n" + fullLog)
            diagnosticMessage = l.t("失敗步驟：[" + failedStepName + "]\n", "失败步骤：[" + failedStepName + "]\n", "Failed Step: [" + failedStepName + "]\n")
            + (errorSnippet.isEmpty ? "" : ("🔍 關鍵錯誤行：\n" + errorSnippet + "\n\n"))
            + advice
            + "\n" + l.t("可展開原始日誌複製全部內容，提供給開發者排錯。", "可展开原始日志复制全部内容，提供给开发者排错。", "You may expand raw log and copy full text for developer debug.")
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
        if low.contains("workflow does not have 'workflow_dispatch' trigger") {
            return l.t("【422 缺少workflow_dispatch觸發器】\n1.檢查工作流是否部署到倉庫預設main分支\n2.yml縮進錯誤、缺失on: workflow_dispatch:\n3.曾手動修改workflow，被一鍵部署覆蓋。\n👉建議：打開倉庫Actions頁，確認該Workflow右邊有「Run workflow」按鈕。",
                       "【422 缺少workflow_dispatch触发器】\n1.检查工作流是否部署到仓库默认main分支\n2.yml缩进错误、缺失on: workflow_dispatch:\n3.曾手动修改workflow，被一键部署覆盖。\n👉建议：打开仓库Actions页，确认该Workflow右边有「Run workflow」按钮。",
                       "[422 Missing workflow_dispatch]\n1.Verify workflow exists on default branch.\n2.Check yaml indent & on: workflow_dispatch:\n3.Manual edits may be overwritten by deploy workflows.\n👉Go to repo Actions page, check for \"Run workflow\" button.")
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
        return l.t("【未知錯誤】請展開原始日誌複製內容，貼給開發者排查。",
                   "【未知错误】请展开原始日志复制内容，贴给开发者排查。",
                   "[Unknown Error] Expand raw log and send log text for debug.")
    }

    private func fetchRepoPublicKey() async throws -> (String, Data) {
        let url = URL(string: "https://\(apiRoot)/\(builderRepo)/actions/secrets/public-key")!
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
        let url = URL(string: "https://\(apiRoot)/\(builderRepo)/actions/secrets/\(name)")!
        var req = URLRequest(url: url)
        req.httpMethod = "PUT"
        req.httpBody = try JSONSerialization.data(withJSONObject: ["encrypted_value": encryptedValue, "key_id": keyId])
        _ = try await authorizedRequest(request: req)
    }

    private func triggerWorkflow(fileName: String) async throws {
        let repoUrl = URL(string: "https://\(apiRoot)/\(builderRepo)")!
        var targetRef = "main"
        do {
            let (repoData,_) = try await authorizedRequest(url: repoUrl)
            if let json = try JSONSerialization.jsonObject(with: repoData) as? [String:Any],
               let br = json["default_branch"] as? String {
                targetRef = br
            }
        } catch {
            statusLog = statusLog + "\n" + l.t("警告：無法讀取預設分支，使用 main 作為備用",
                                               "警告：无法读取默认分支，使用 main 作为备用",
                                               "Warning: cannot get default branch, fallback to main")
        }
        let url = URL(string: "https://\(apiRoot)/\(builderRepo)/actions/workflows/\(fileName)/dispatches")!
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.httpBody = try JSONSerialization.data(withJSONObject: ["ref": targetRef])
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
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 120
        let session = URLSession(configuration: config)
        let (data, resp) = try await session.data(for: req)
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

struct CustomWorkflowEditorView: View {
    @ObservedObject var vm: BuilderViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var selectedItem: WorkflowTemplateItem? = nil
    var l: L10n { L10n(lang: vm.appLang) }
    var body: some View {
        NavigationStack {
            List {
                Section(l.t("模式切換", "模式切换", "Mode Switch")) {
                    Toggle(l.t("使用自定義模板模式", "使用自定义模板模式", "Enable Custom Workflow Mode"), isOn: $vm.useCustomWorkflowMode)
                        .help(l.t("開啟之後，「一鍵部署工作流」按鈕將失效",
                                  "开启之后，「一键部署工作流」按钮将失效",
                                  "When ON: Deploy-Workflows button will be disabled"))
                }
                Section(l.t("Workflow檔案列表（共3個）", "Workflow文件列表（共3个）", "Workflow Files (Total:3)")) {
                    ForEach(vm.customWorkflowFiles) { item in
                        Button {
                            selectedItem = item
                        } label: {
                            VStack(alignment:.leading) {
                                Text(item.fileName).font(.subheadline)
                                Text(item.remoteSha != nil
                                     ? l.t("倉庫已存在", "仓库已存在", "Exists in repo")
                                     : l.t("倉庫尚未存在", "仓库尚未存在", "Not exists"))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                Section {
                    Button(l.t("重新讀取倉庫內Workflow", "重新读取仓库内Workflow", "Reload workflows from repo")) {
                        Task { await vm.loadRepoWorkflowTemplates() }
                    }
                    Button(l.t("載入上游官方模板到編輯器緩存", "载入上游官方模板到编辑器缓存", "Load official upstream templates into editor")) {
                        Task {
                            do {
                                try await vm.reloadOfficialTemplatesToCustomBuffer()
                            } catch {
                                vm.diagnosticMessage = error.localizedDescription
                            }
                        }
                    }
                }
            }
            .navigationTitle(l.t("自定義Workflow模板", "自定义Workflow模板", "Custom Workflow Templates"))
            .toolbar {
                ToolbarItem(placement:.topBarTrailing) {
                    Button(l.t("完成", "完成", "Done")) { dismiss() }
                }
            }
            .task {
                await vm.loadRepoWorkflowTemplates()
            }
            .sheet(item:$selectedItem) { item in
                WorkflowSingleEditSheet(vm:vm, editItem:item)
            }
        }
    }
}

struct WorkflowSingleEditSheet: View {
    @ObservedObject var vm: BuilderViewModel
    let editItem: WorkflowTemplateItem
    @Environment(\.dismiss) private var dismiss
    @State private var editContent: String
    var l: L10n { L10n(lang: vm.appLang) }
    init(vm: BuilderViewModel, editItem: WorkflowTemplateItem) {
        self._editContent = State(initialValue: editItem.content)
        self.editItem = editItem
        self.vm = vm
    }
    var body: some View {
        NavigationStack {
            Text(editItem.fileName).font(.headline)
            TextEditor(text: $editContent)
                .font(.system(size:9, design:.monospaced))
                .padding()
        }
        .navigationTitle(l.t("編輯Workflow", "编辑Workflow", "Edit Workflow"))
        .toolbar {
            ToolbarItem(placement:.topBarLeading) {
                Button(l.t("取消", "取消", "Cancel")) { dismiss() }
            }
            ToolbarItem(placement:.topBarTrailing) {
                Button(l.t("上傳到構建倉庫", "上传到构建仓库", "Upload to builder repo")) {
                    Task {
                        var newItem = editItem
                        newItem.content = editContent
                        do {
                            try await vm.uploadSingleWorkflowTemplate(item: newItem)
                            vm.statusLog = l.t("上傳成功：", "上传成功：", "Upload success: ") + editItem.fileName
                            dismiss()
                        } catch {
                            vm.diagnosticMessage = error.localizedDescription
                        }
                    }
                }
            }
        }
    }
}

struct ContentView: View {
    @StateObject var vm = BuilderViewModel()
    @State var showGuide = false
    @State var showProfiles = false
    @State var showAllRuns = false
    @State var showDownloads = false
    @State var showCustomWorkflowEditor = false

    var body: some View {
        NavigationStack {
            ZStack {
                Color(red: 0.05, green: 0.06, blue: 0.09)
                    .ignoresSafeArea()
                    .onTapGesture { hideKeyboard() }

                ScrollView {
                    VStack(spacing: 16) {
                        if vm.useCustomWorkflowMode {
                            HStack(spacing: 8) {
                                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                                Text(vm.l.t("⚠️ 已開啟自定義Workflow模板模式，一鍵部署工作流已停用",
                                            "⚠️ 已开启自定义Workflow模板模式，一键部署工作流已停用",
                                            "⚠️ Custom Workflow Mode active, deploy-workflows button disabled"))
                                    .font(.caption).foregroundStyle(.orange)
                                Spacer()
                            }
                            .padding(10)
                            .background(Color.orange.opacity(0.12))
                            .cornerRadius(10)
                        }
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
                            Image(systemName: "arrow.down.circle.fill").foregroundStyle(.green)
                        }
                        Button {
                            hideKeyboard()
                            showCustomWorkflowEditor = true
                        } label: {
                            Image(systemName: "doc.text.fill").foregroundStyle(.orange)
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
                        .bold()
                }
            }
            .sheet(isPresented: $showCustomWorkflowEditor) {
                CustomWorkflowEditorView(vm: vm)
            }
            .sheet(isPresented: $showGuide) { GuideSheetView(l: vm.l) }
            .sheet(isPresented: $showProfiles) { ProfilesManagerView(vm: vm) }
            .sheet(isPresented: $showAllRuns) { AllRunsHistoryView(vm: vm) }
            .sheet(isPresented: $showDownloads) { DownloadsCenterView(vm: vm) }
            .task { await vm.refreshStatus() }
        }
    }
}
