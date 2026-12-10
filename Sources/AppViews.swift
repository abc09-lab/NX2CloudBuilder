import SwiftUI
import Security

// MARK: - ContentView 計算屬性（卡片區塊）

extension ContentView {

    var headerBanner: some View {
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

    func updateBanner(url: URL) -> some View {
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

    var languageBar: some View {
        Picker("Language", selection: $vm.appLang) {
            ForEach(AppLang.allCases) { lang in
                Text(lang.rawValue).tag(lang)
            }
        }
        .pickerStyle(.segmented)
    }

    var githubCard: some View {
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

    var buildConfigCard: some View {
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
                    .foregroundStyle(.cyan.opacity(0.9))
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

    var launchButtonCard: some View {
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

    var statusAndAssetsCard: some View {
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
                        .font(.caption).bold()
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                }
                .buttonStyle(.bordered)
                .tint(.cyan)

                Button {
                    hideKeyboard()
                    showAllRuns = true
                } label: {
                    Label(vm.l.t("全部歷史任務", "全部历史任务", "All Runs"), systemImage: "list.bullet.rectangle")
                        .font(.caption).bold()
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                }
                .buttonStyle(.bordered)
                .tint(.purple)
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

// MARK: - 構建任務列

struct RunRowView: View {
    let run: WorkflowRun
    var vm: BuilderViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(run.name ?? "Workflow").font(.footnote).bold().foregroundStyle(.white)
                    Text(run.created_at.replacingOccurrences(of: "T", with: " ").replacingOccurrences(of: "Z", with: ""))
                        .font(.caption2).foregroundStyle(.secondary)
                }
                Spacer()
                StatusBadge(status: run.status, conclusion: run.conclusion)
            }
            if run.conclusion == "failure" {
                HStack(spacing: 8) {
                    Button {
                        Task { await vm.inspectRunFailure(run) }
                    } label: {
                        Label(vm.l.t("一鍵診斷失敗原因", "一键诊断失败原因", "Diagnose Failure"), systemImage: "stethoscope")
                            .font(.caption2).bold()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.red.opacity(0.35))

                    if let webUrl = URL(string: run.html_url) {
                        Link(destination: webUrl) {
                            Label(vm.l.t("網頁日誌", "网页日志", "Web Log"), systemImage: "safari")
                                .font(.caption2)
                        }
                        .buttonStyle(.bordered)
                        .tint(.gray)
                    }
                }
            }
        }
        .padding(10)
        .background(Color.white.opacity(0.05))
        .cornerRadius(10)
    }
}

// MARK: - 全部歷史任務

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
                    Button {
                        Task { await vm.refreshStatus() }
                    } label: {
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

// MARK: - 下載與成品中心

struct DownloadsCenterView: View {
    @ObservedObject var vm: BuilderViewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if vm.isLoadingDownloads {
                    HStack {
                        Spacer()
                        ProgressView()
                        Text(vm.l.t("載入成品中...", "载入成品中...", "Loading releases..."))
                            .font(.caption).foregroundStyle(.secondary)
                        Spacer()
                    }
                }

                // 本 App 最新版本
                Section {
                    if vm.builderAppReleases.isEmpty {
                        Text(vm.l.t("暫無可下載的 Builder 版本", "暂无可下载的 Builder 版本", "No Builder app release yet"))
                            .font(.caption).foregroundStyle(.secondary)
                    } else {
                        ForEach(vm.builderAppReleases) { asset in
                            assetRow(asset)
                        }
                    }
                } header: {
                    Text(vm.l.t("NX2CloudBuilder 本機 App", "NX2CloudBuilder 本机 App", "NX2CloudBuilder App")
                         + (vm.builderAppTitle.isEmpty ? "" : " · " + vm.builderAppTitle))
                }

                // 純殼版本
                Section {
                    if vm.shellReleases.isEmpty {
                        Text(vm.l.t("暫無純殼成品", "暂无纯壳成品", "No shell release yet"))
                            .font(.caption).foregroundStyle(.secondary)
                    } else {
                        ForEach(vm.shellReleases) { asset in
                            assetRow(asset)
                        }
                    }
                } header: {
                    Text(vm.l.t("純淨共享殼 (Shell Only)", "纯净共享壳 (Shell Only)", "Clean Shared Shell")
                         + (vm.shellVersionTitle.isEmpty ? "" : " · " + vm.shellVersionTitle))
                }

                // 目標倉庫遊戲成品（可刪除）
                Section {
                    if vm.targetGameReleases.isEmpty {
                        Text(vm.l.t("暫無遊戲成品紀錄", "暂无游戏成品记录", "No game releases yet"))
                            .font(.caption).foregroundStyle(.secondary)
                    } else {
                        ForEach(vm.targetGameReleases) { rel in
                            releaseRow(rel)
                        }
                    }
                } header: {
                    Text(vm.l.t("目標倉庫遊戲成品", "目标仓库游戏成品", "Target Repo Game Releases"))
                }
            }
            .navigationTitle(vm.l.t("下載與成品中心", "下载与成品中心", "Downloads Center"))
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        Task { await vm.loadAllDownloads() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(vm.l.t("完成", "完成", "Done")) { dismiss() }
                }
            }
            .onAppear {
                Task { await vm.loadAllDownloads() }
            }
        }
    }

    private func assetRow(_ asset: ReleaseAsset) -> some View {
        Group {
            if let url = URL(string: asset.browser_download_url) {
                Link(destination: url) {
                    HStack {
                        Image(systemName: "arrow.down.circle.fill").foregroundStyle(.green)
                        Text(asset.name).font(.footnote).lineLimit(1)
                        Spacer()
                        Text(ByteCountFormatter.string(fromByteCount: Int64(asset.size), countStyle: .file))
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                }
            } else {
                HStack {
                    Image(systemName: "doc.richtext").foregroundStyle(.secondary)
                    Text(asset.name).font(.footnote)
                }
            }
        }
        .listRowSeparator(.hidden)
    }

    private func releaseRow(_ rel: GitHubRelease) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(rel.tag_name).font(.subheadline).bold().foregroundStyle(.cyan)
                Spacer()
                Button(role: .destructive) {
                    Task { await vm.deleteTargetRelease(rel) }
                } label: {
                    Image(systemName: "trash").foregroundStyle(.red)
                }
                .buttonStyle(.borderless)
            }
            if !rel.assets.isEmpty {
                ForEach(rel.assets) { asset in
                    assetRow(asset)
                }
            } else {
                Text(vm.l.t("（此版本無附件）", "（此版本无附件）", "(No assets)"))
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
        .listRowSeparator(.hidden)
        .padding(.vertical, 4)
    }
}

// MARK: - 遊戲配置管理庫

struct ProfilesManagerView: View {
    @ObservedObject var vm: BuilderViewModel
    @Environment(\.dismiss) private var dismiss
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

    var body: some View {
        NavigationStack {
            List {
                Section(vm.l.t("已保存的遊戲配置（點擊直接載入）", "已保存的游戏配置（点击直接载入）", "Saved Game Profiles (Tap to Load)")) {
                    if vm.savedProfiles.isEmpty {
                        Text(vm.l.t("暫無保存的配置，啟動一次構建後會自動記憶。",
                                    "暂无保存的配置，启动一次构建后会自动记忆。",
                                    "No saved profiles yet. Profiles auto-save when you launch a build."))
                            .font(.caption).foregroundStyle(.secondary)
                    } else {
                        ForEach(vm.savedProfiles) { prof in
                            HStack {
                                Button {
                                    vm.applyProfile(prof)
                                    dismiss()
                                } label: {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(prof.releaseTag).font(.headline).foregroundStyle(.cyan)
                                        Text(prof.mode.title(vm.l)).font(.caption2).foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                                Button {
                                    editingProfile = prof
                                } label: {
                                    Image(systemName: "pencil.circle.fill").font(.title3).foregroundStyle(.orange).padding(6)
                                }
                                .buttonStyle(.borderless)
                                Button(role: .destructive) {
                                    activeAlert = .confirmDelete(prof)
                                } label: {
                                    Image(systemName: "trash").foregroundStyle(.red).padding(6)
                                }
                                .buttonStyle(.borderless)
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }

                Section(vm.l.t("跨版本備份與還原（剪貼簿 JSON）", "跨版本备份与还原（剪贴板 JSON）", "Backup & Restore (Clipboard JSON)")) {
                    Button {
                        UIPasteboard.general.string = vm.exportProfilesJSON()
                        activeAlert = .info(vm.l.t("已將全部配置複製到剪貼簿！重裝新版後點下方還原即可。",
                                                   "已将全部配置复制到剪贴簿！重装新版后点下方还原即可。",
                                                   "All profiles copied to clipboard!"))
                    } label: {
                        Label(vm.l.t("導出全部配置到剪貼簿", "导出全部配置到剪贴簿", "Export Profiles to Clipboard"), systemImage: "doc.on.doc.fill")
                    }

                    Button {
                        let txt = UIPasteboard.general.string ?? ""
                        if vm.importProfilesJSON(txt) {
                            activeAlert = .info(vm.l.t("已成功從剪貼簿還原配置！",
                                                       "已成功从剪贴簿还原配置！",
                                                       "Profiles successfully restored from clipboard!"))
                        } else {
                            activeAlert = .info(vm.l.t("剪貼簿內容格式無效。",
                                                       "剪贴簿内容格式无效。",
                                                       "Invalid JSON format in clipboard."))
                        }
                    } label: {
                        Label(vm.l.t("從剪貼簿導入還原配置", "从剪贴簿导入还原配置", "Import Profiles from Clipboard"), systemImage: "arrow.down.doc.fill")
                    }
                }
            }
            .navigationTitle(vm.l.t("遊戲配置管理", "游戏配置管理", "Game Profiles"))
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(vm.l.t("完成", "完成", "Done")) { dismiss() }
                }
            }
            .sheet(item: $editingProfile) { prof in
                ProfileDetailEditor(profile: prof, l: vm.l) { updated in
                    vm.updateProfile(updated)
                }
            }
            .alert(item: $activeAlert) { alert in
                switch alert {
                case .confirmDelete(let prof):
                    return Alert(
                        title: Text(vm.l.t("刪除配置？", "删除配置？", "Delete Profile?")),
                        message: Text(vm.l.t("確定要刪除「" + prof.releaseTag + "」的配置嗎？",
                                             "确定要删除「" + prof.releaseTag + "」的配置吗？",
                                             "Delete saved profile '" + prof.releaseTag + "'?")),
                        primaryButton: .destructive(Text(vm.l.t("刪除", "删除", "Delete"))) {
                            vm.deleteProfile(prof)
                        },
                        secondaryButton: .cancel(Text(vm.l.t("取消", "取消", "Cancel")))
                    )
                case .info(let msg):
                    return Alert(
                        title: Text(vm.l.t("提示", "提示", "Notice")),
                        message: Text(msg),
                        dismissButton: .default(Text("OK"))
                    )
                }
            }
        }
    }
}

// MARK: - 配置編輯器

struct ProfileDetailEditor: View {
    @State var profile: BuildProfile
    let l: L10n
    let onSave: (BuildProfile) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section(l.t("基本設定", "基本设定", "Basic Settings")) {
                    Text(profile.releaseTag).font(.headline).foregroundStyle(.cyan)
                    Picker(l.t("構建模式", "构建模式", "Build Mode"), selection: $profile.mode) {
                        ForEach(BuildMode.allCases) { m in Text(m.title(l)).tag(m) }
                    }
                    TextField(l.t("成品存放倉庫", "成品存放仓库", "Target Repo"), text: $profile.targetRepo)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                Section(l.t("直鏈網址修改", "直链网址修改", "Edit Direct Links")) {
                    TextField("GAME_URL_1", text: $profile.gameUrl1).textInputAutocapitalization(.never).autocorrectionDisabled()
                    TextField("GAME_URL_2", text: $profile.gameUrl2).textInputAutocapitalization(.never).autocorrectionDisabled()
                    TextField("UPDATE_URL", text: $profile.updateUrl).textInputAutocapitalization(.never).autocorrectionDisabled()
                    TextField("DLC_URL", text: $profile.dlcUrl).textInputAutocapitalization(.never).autocorrectionDisabled()
                    TextField("PROD_KEYS_URL", text: $profile.keysUrl).textInputAutocapitalization(.never).autocorrectionDisabled()
                    TextField("GAME_ZIP_PASS", text: $profile.zipPass).textInputAutocapitalization(.never).autocorrectionDisabled()
                }
            }
            .navigationTitle(l.t("編輯遊戲配置", "编辑游戏配置", "Edit Profile"))
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(l.t("取消", "取消", "Cancel")) { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(l.t("保存", "保存", "Save")) {
                        onSave(profile)
                        dismiss()
                    }
                }
            }
        }
    }
}

// MARK: - 使用教學

struct GuideSheetView: View {
    let l: L10n
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    guideBox(num: "01", icon: "key.fill", color: .cyan,
                             title: l.t("獲取 GitHub PAT 權限", "获取 GitHub PAT 权限", "Get GitHub PAT Token"),
                             items: [
                                l.t("前往 GitHub Settings -> Developer settings -> Fine-grained tokens。", "前往 GitHub Settings -> Developer settings -> Fine-grained tokens。", "Go to GitHub Settings -> Developer settings -> Fine-grained tokens."),
                                l.t("授權構建與成品倉庫，並開啟 Actions、Secrets、Contents 與 Workflows 的 Read & Write 權限。", "授权构建与成品仓库，并开启 Actions、Secrets、Contents 与 Workflows 的 Read & Write 权限。", "Grant Actions, Secrets, Contents & Workflows Read/Write permissions.")
                             ])
                    guideBox(num: "02", icon: "arrow.triangle.2.circlepath", color: .indigo,
                             title: l.t("一鍵部署與安全加密", "一键部署与安全加密", "Deploy & End-to-End Encryption"),
                             items: [
                                l.t("首次使用點擊「一鍵部署工作流」自動配置三個雲端編譯腳本。", "首次点击“一键部署工作流”自动配置三个云端编译脚本。", "Tap 'Deploy Workflows' once to install the 3 cloud build scripts."),
                                l.t("所有遊戲直鏈均在 iPhone 本地使用 Curve25519 加密後傳入 GitHub Secrets。", "所有游戏直链均在 iPhone 本地使用 Curve25519 加密后传入 GitHub Secrets。", "All links are encrypted locally on iPhone using Curve25519 before upload.")
                             ])
                    guideBox(num: "03", icon: "tag.fill", color: .green,
                             title: l.t("模式選擇與標籤緩存（優先推薦獨立完整包）", "模式选择与标签缓存（优先推荐独立完整包）", "Modes & Caching (Standalone Recommended)"),
                             items: [
                                l.t("✅ 獨立完整包（已實機驗證 100% 滿畫質暢玩）：產出完整 IPA 與分離 IMG，最穩定推薦優先選用。", "✅ 独立完整包（已实机验证 100% 满画质畅玩）：产出完整 IPA 与分离 IMG，最稳定推荐优先选用。", "✅ Standalone Package (100% Verified): Full IPA + separate IMG. Most stable & recommended."),
                                l.t("⚠️ 共享殼熱載入與純殼模式目前仍在持續優化相容性中；RELEASE_TAG 不可含空格（如 silksong-v1）。", "⚠️ 共享壳热加载与纯壳模式目前仍在持续优化兼容性中；RELEASE_TAG 不可含空格（如 silksong-v1）。", "⚠️ Shared Shell & Hotload modes are still being refined. No spaces in RELEASE_TAG.")
                             ])
                }
                .padding()
            }
            .background(Color(red: 0.05, green: 0.06, blue: 0.09).ignoresSafeArea())
            .navigationTitle(l.t("使用教學與說明", "使用教学与说明", "User Guide"))
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(l.t("完成", "完成", "Done")) { dismiss() }
                }
            }
        }
    }

    private func guideBox(num: String, icon: String, color: Color, title: String, items: [String]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(num).font(.caption).bold().padding(.horizontal, 6).padding(.vertical, 2).background(color.opacity(0.2)).foregroundStyle(color).cornerRadius(5)
                Image(systemName: icon).foregroundStyle(color)
                Text(title).font(.subheadline).bold().foregroundStyle(.white)
            }
            ForEach(items, id: \.self) { line in
                Text("• " + line).font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.05))
        .cornerRadius(12)
    }
}

// MARK: - 基礎 UI 元件

struct TechCard<Content: View>: View {
    let title: String
    let icon: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: icon).foregroundStyle(.cyan)
                Text(title).font(.subheadline).bold().foregroundStyle(.white)
            }
            content
        }
        .padding()
        .background(Color.white.opacity(0.04))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.white.opacity(0.1), lineWidth: 1))
        .cornerRadius(16)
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
        let info: (String, Color) = {
            if status == "queued" { return ("QUEUED", .orange) }
            if status == "in_progress" { return ("RUNNING", .cyan) }
            switch conclusion {
            case "success": return ("SUCCESS", .green)
            case "failure": return ("FAILED", .red)
            case "cancelled": return ("CANCELLED", .gray)
            default: return (status.uppercased(), .secondary)
            }
        }()
        Text(info.0)
            .font(.system(size: 10, weight: .bold, design: .monospaced))
            .padding(.horizontal, 7).padding(.vertical, 3)
            .background(info.1.opacity(0.2))
            .foregroundStyle(info.1)
            .cornerRadius(6)
    }
}

// MARK: - 鑰匙圈

enum KeychainHelper {
    static func save(key: String, value: String) {
        let data = Data(value.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: key
        ]
        SecItemDelete(query as CFDictionary)
        var addQuery = query
        addQuery[kSecValueData as String] = data
        SecItemAdd(addQuery as CFDictionary, nil)
    }

    static func load(key: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: key,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
}
