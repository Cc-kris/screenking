import FreefallClient
import FreefallCore
import SwiftUI

/// Settings: 700 x 520, sidebar + grouped forms.
struct SettingsView: View {
    enum Pane: String, CaseIterable, Identifiable {
        case general = "General", voice = "Voice", models = "Models", safety = "Safety", shortcuts = "Shortcuts", privacy = "Privacy", about = "About"
        var id: String { rawValue }
        var icon: (String, Color) {
            switch self {
            case .general: return ("gearshape.fill", .gray)
            case .voice: return ("mic.fill", P.canopy)
            case .models: return ("cpu", P.sky)
            case .safety: return ("shield.fill", P.hold)
            case .shortcuts: return ("command", .gray)
            case .privacy: return ("lock.fill", P.landed)
            case .about: return ("info", .gray)
            }
        }
    }

    @ObservedObject var state: AppState
    @ViewState var pane: Pane? = .general
    @StateObject var mic = MicrophonePermission()
    @StateObject var appNotes = AppNotesModel()
    @ViewState var reportNote: String?
    @ViewState var noteApp = ""
    @ViewState var noteText = ""
    /// The app whose notes Remove is about to delete (asks first).
    @ViewState var removeNotesApp: String?

    var body: some View {
        NavigationSplitView {
            List(Pane.allCases, selection: $pane) { p in
                Label {
                    Text(zh(p.rawValue)).font(T.body)
                } icon: {
                    Image(systemName: p.icon.0).font(.system(size: 10, weight: .semibold)).foregroundStyle(.white)
                        .frame(width: 20, height: 20)
                        .background(RoundedRectangle(cornerRadius: 5).fill(p.icon.1.opacity(0.85)))
                }
                .tag(p)
            }
            .navigationSplitViewColumnWidth(170)
        } detail: {
            Group {
                switch pane ?? .general {
                case .general: general
                case .models: models
                case .safety: safety
                case .privacy: privacy
                case .shortcuts: shortcuts
                case .voice: voice
                case .about: about
                }
            }
            .formStyle(.grouped)
            .toggleStyle(CanopySwitch())
            .safeAreaInset(edge: .top, spacing: 0) {
                Text(zh((pane ?? .general).rawValue)).font(T.title).foregroundStyle(P.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20).padding(.top, 14)
            }
        }
        .tint(P.canopy)
        .frame(width: 700, height: 520)
    }

    var general: some View {
        Form {
            Section(header: FormHeader("行为")) {
                LabeledContent("输入模式") {
                    ModeSegments(mode: $state.mode, driveAllowed: state.driveConsent).frame(width: 320)
                }
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text("速度").accessibilityHidden(true)
                        Spacer()
                        Text("谨慎").font(T.caption).foregroundStyle(P.ink3)
                        Slider(value: $state.speed, in: 0...1, step: 0.5).frame(width: 150)
                            .accessibilityLabel("速度")
                        Text("快速").font(T.caption).foregroundStyle(P.ink3)
                    }
                    Text("谨慎模式会在每一步操作后等待屏幕稳定。").font(T.callout).foregroundStyle(P.ink2)
                }
                Toggle("显示伙伴形象", isOn: $state.showBuddy)
                Toggle("空闲时跟随光标", isOn: $state.followCursor)
            }
            Section(header: FormHeader("屏幕绘图")) {
                Toggle(isOn: $state.drawingOn) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("允许 ScreenKing 在屏幕上绘图")
                        Text("可绘制方框、箭头、步骤编号、备注和文字回答。按 Esc 清除，点击单项可将其关闭。")
                            .font(T.callout).foregroundStyle(P.ink2)
                    }
                }
                Toggle(isOn: $state.drawingsVisible) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("允许模型看到绘图内容")
                        Text("开启后，截图会包含绘图，模型可以核对绘制位置。隐私模式始终不会包含绘图。")
                            .font(T.callout).foregroundStyle(P.ink2)
                    }
                }
                Picker("指针速度", selection: $state.cursorSpeed) {
                    Text("慢").tag(Theme.Buddy.Speed.slow)
                    Text("正常").tag(Theme.Buddy.Speed.normal)
                    Text("快速").tag(Theme.Buddy.Speed.fast)
                }
                .pickerStyle(.segmented)
            }
            startupSection
            safetySection
            Section(header: FormHeader("设置")) {
                LabeledContent("首次设置") {
                    Button("重新运行首次设置") { state.runOnboarding() }
                        .accessibilityHint("从头打开首次设置。现有设置和授权会保留。")
                }
            }
        }
    }

    var safetySection: some View {
        Section(header: FormHeader("安全")) {
            Toggle(isOn: $state.confirmRisky) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Ask before sending, deleting, paying or entering a password")
                    Text("Off: Freefall asks only before quitting an app or closing a window or tab.").font(T.callout).foregroundStyle(P.ink2)
                }
            }
            Stepper(value: $state.countdown, in: 1...10) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack { Text("确认倒计时"); Spacer(); Text("\(state.countdown) 秒").font(T.mono.monospacedDigit()).foregroundStyle(P.ink2) }
                    Text("确认提示会等待多久。如果你没有选择“立即”，ScreenKing 就不会执行。").font(T.callout).foregroundStyle(P.ink2)
                }
            }
            Toggle(isOn: $state.driveConsent) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("允许驱动模式")
                    Text("驱动模式会使用真实鼠标和键盘。连按两次 Esc 可停止。").font(T.callout).foregroundStyle(P.ink2)
                }
            }
            LabeledContent("停止") { Text("连按两次 Esc 停止，此功能始终启用").foregroundStyle(P.ink2) }
            VStack(alignment: .leading, spacing: 4) {
                Picker("指针容差", selection: $state.pointerTolerance) {
                    ForEach(PointerTolerance.allCases, id: \.self) { Text(zh($0.title)).tag($0) }
                }
                .pickerStyle(.segmented)
                Text(zh(state.pointerTolerance.note) + "适用于驱动模式和试运行。").font(T.callout).foregroundStyle(P.ink2)
            }
        }
    }

    var brainSection: some View {
        Section(header: FormHeader("智能核心")) {
            LabeledContent("智能核心") {
                HStack(spacing: 8) {
                    statusDot
                    TextField("", text: $state.brainURL).font(T.mono).textFieldStyle(.roundedBorder).frame(width: 230)
                    if case .unreachable = state.status { Button("重试") { state.connect() } }
                }
            }
            if let note = state.brainNote {
                Text(note).font(T.callout).foregroundStyle(P.ink2).textSelection(.enabled)
            }
            Toggle(isOn: $state.autoStartBrain) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("自动启动智能核心")
                    Text("本机地址没有服务响应时，ScreenKing 会使用所选模型和密钥启动本机服务。")
                        .font(T.callout).foregroundStyle(P.ink2)
                }
            }
            LabeledContent("服务商和模型") {
                HStack {
                    Picker("", selection: Binding(get: { state.provider }, set: { name in
                        state.provider = name
                        state.model = ModelChoice.preselectedModel(provider: name)
                        state.brainSettingsChanged()
                    })) {
                        ForEach(BrainLaunch.providers, id: \.name) { Text(zh($0.name)).tag($0.name) }
                    }.labelsHidden().frame(width: 110)
                    if state.provider == "Custom" {
                        Text(state.custom.main.isEmpty ? "请在模型页配置" : state.custom.main).lineLimit(1).frame(width: 130)
                    } else {
                        TextField("", text: $state.model).font(T.mono).textFieldStyle(.roundedBorder).frame(width: 130)
                            .onSubmit { state.brainSettingsChanged() }
                    }
                }
            }
            ModelPicksNote(provider: state.provider, model: state.model)
            ChatGPTPlanRow(state: state)
        }
    }

    var statusDot: some View {
        let (text, color): (String, Color) = {
            switch state.status {
            case .connected: return ("Connected", P.landed)
            case .connecting: return ("Connecting", P.hold)
            case .unreachable: return ("Not reachable", P.cutaway)
            case .off: return ("Not connected", P.ink3)
            }
        }()
        return HStack(spacing: 5) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(zh(text)).font(T.caption).foregroundStyle(P.ink2)
        }
    }

    @ViewState var keyDraft = KeychainDraft()
    @ViewState var keyAccount = "OPENAI_API_KEY"

    var models: some View {
        Form {
            brainSection
            if state.provider != "Custom" {
            Section(header: FormHeader("API 密钥")) {
                Picker("密钥", selection: $keyAccount) {
                    ForEach(BrainLaunch.providers.filter { $0.name == state.provider }.compactMap(\.keyAccount), id: \.self) {
                        Text($0).font(T.mono)
                    }
                }
                .onChange(of: keyAccount) { _, _ in
                    keyDraft = KeychainDraft()
                }
                if KeychainStore.has(account: keyAccount) && !keyDraft.replacing {
                    LabeledContent("已存入钥匙串") {
                        Button("更换") { keyDraft.beginReplacement() }
                    }
                } else {
                    HStack {
                        SecureField("粘贴密钥", text: $keyDraft.value)
                        Button("保存") {
                            if keyDraft.save(using: { KeychainStore.save($0, account: keyAccount) }) {
                                state.keySaved(account: keyAccount)
                            }
                        }.disabled(!keyDraft.canSave)
                    }
                }
                if keyDraft.saveFailed { Text("无法保存到钥匙串，请重试。").foregroundStyle(.red) }
                Text("密钥保存在登录钥匙串中。ScreenKing 只会把当前模型服务商和语音服务商的密钥交给这台 Mac 上由它启动的本机服务进程。密钥不会通过网络发送，也不会写入文件或日志。保存密钥或更改模型后会重启本机服务。自行启动或远程服务使用其自身环境中的密钥。")
                    .font(T.callout).foregroundStyle(P.ink2)
            }
            }
        }
    }

    var safety: some View { Form { safetySection } }

    var privacy: some View {
        Form {
            Section(header: FormHeader("哪些内容会离开 Mac")) {
                Picker("共享", selection: $state.captureMode) {
                    Text("整个屏幕").tag(CaptureMode.screen)
                    Text("隐私模式：单个应用").tag(CaptureMode.app)
                }
                if state.captureMode == .app {
                    Picker("App to share", selection: $state.privateApp) {
                        Text("选择应用").tag("")
                        ForEach(Self.appChoices(state.privateApp), id: \.self) { Text($0).tag($0) }
                    }
                }
                Text(state.sendingText + ".").font(T.callout).foregroundStyle(P.ink2)
                Text(state.captureMode == .screen
                     ? "模型会收到当前显示器上的窗口和使用中应用的文字。启用本机语音识别时，语音只在本机处理。"
                    : "仅发送所选应用的窗口，其他区域会遮黑。ScreenKing 只会读取和操作所选应用。")
                    .font(T.callout).foregroundStyle(P.ink2)
                if state.companion.memoryEnabled {
                    Text(state.shownRecipients.isEmpty ? Disclosure.memoryLocal : Disclosure.memorySent)
                        .font(T.callout).foregroundStyle(P.ink2)
                }
                if appNotes.answer.enabled, !appNotes.answer.apps.isEmpty {
                    Text(Disclosure.appNotesLine(recipient: state.notesRecipient))
                        .font(T.callout).foregroundStyle(P.ink2)
                }
            }
            Section(header: FormHeader("模型可以看到的内容")) {
                Toggle("允许模型看到 ScreenKing", isOn: $state.letModelSeeFreefall)
                Text("关闭后，屏幕捕获将隐藏伙伴形象、提示条和弹出窗口。").font(T.callout).foregroundStyle(P.ink2)
            }
            memorySection
            appNotesSection
            Section(header: FormHeader("Permissions")) {
                let granted = state.currentPermissions()
                permissionRow("Screen Recording", granted.screenRecordingWorks) {
                    PermissionsModel.open("Privacy_ScreenCapture")
                }
                permissionRow(ControlPermission.name(), granted.accessibility) {
                    PermissionsModel.open("Privacy_Accessibility")
                }
                if let note = ControlPermission.note() {
                    Text(note).font(T.callout).foregroundStyle(P.ink2)
                }
                if let stale = InputReadiness.staleGrantNote(granted) {
                    Text(stale).font(T.callout).foregroundStyle(P.ink2)
                }
                permissionRow("Microphone", mic.status == .authorized,
                              button: mic.status == .notDetermined ? "Allow" : "Open") {
                    Task { await mic.resolve { PermissionsModel.open("Privacy_Microphone") } }
                }
                .disabled(mic.requesting)
                .onAppear { mic.refresh() }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                    mic.refresh()
                }
            }
        }
    }

    /// Running apps for the Private mode picker, keeping the saved one listed.
    static func appChoices(_ saved: String) -> [String] {
        var apps = AppState.shareableApps()
        if !saved.isEmpty, !apps.contains(saved) { apps.insert(saved, at: 0) }
        return apps
    }

    func permissionRow(_ name: String, _ ok: Bool, button: String = "Open", action: @escaping () -> Void) -> some View {
        LabeledContent(zh(name)) {
            HStack {
                Image(systemName: ok ? "checkmark.circle.fill" : "circle").foregroundStyle(ok ? P.landed : P.ink3)
                Button(zh(button), action: action)
            }
        }
    }

    var shortcuts: some View {
        Form {
            Section(header: FormHeader("快捷键")) {
                LabeledContent("按住说话") {
                    ShortcutRecorder(current: state.companion.talk, others: [state.companion.stop, state.companion.open],
                                     clearable: false) { s in
                        if let s { state.companion.talk = s }
                    }
                }
                LabeledContent("打开命令输入框") {
                    ShortcutRecorder(current: state.companion.open, others: [state.companion.talk, state.companion.stop],
                                     clearable: true) { s in
                        state.companion.open = s
                    }
                }
                if let note = state.openShortcutNote { Text(note).font(T.callout).foregroundStyle(P.cutaway) }
                LabeledContent("停止所有操作") { Keycap(text: "Esc Esc") }
                LabeledContent("其他停止方式") {
                    ShortcutRecorder(current: state.companion.stop, others: [state.companion.talk, state.companion.open],
                                     clearable: true) { s in
                        state.companion.stop = s
                    }
                }
                LabeledContent("确认 / 取消") { HStack { Keycap(text: "Return"); Keycap(text: "Esc") } }
                if let note = state.shortcutNote { Text(note).font(T.callout).foregroundStyle(P.cutaway) }
                Text("连按两次 Esc 始终会停止所有任务，无法关闭。macOS 已占用的快捷键（如 Spotlight、截图和应用切换）不可使用。")
                    .font(T.callout).foregroundStyle(P.ink2)
                if state.companion.talk != .defaultTalk {
                    Button("恢复 ⌃Space") { state.companion.talk = .defaultTalk }.buttonStyle(LinkButton())
                }
            }
        }
    }

    @ViewState var microphoneList: [AudioInputDevice] = []

    var voice: some View {
        Form {
            Section(header: FormHeader("语音")) {
                Picker("麦克风", selection: Binding(get: { state.companion.microphoneUID ?? "" },
                                                        set: { state.companion.microphoneUID = $0.isEmpty ? nil : $0 })) {
                    Text("系统默认").tag("")
                    ForEach(microphoneList) { Text($0.name).tag($0.uid) }
                    if let uid = state.companion.microphoneUID, MicrophoneChoice.resolve(uid: uid, in: microphoneList) == nil {
                        Text("未连接（系统默认）").tag(uid)
                    }
                }
                LabeledContent("格式") { Text("24 kHz 单声道，每 40 ms 一段").font(T.mono).foregroundStyle(P.ink2) }
                Text("按住说话快捷键时麦克风会开启，本地实时模式或云端实时模式期间也会保持开启。如果选定的麦克风未连接，将改用系统默认麦克风。")
                    .font(T.callout).foregroundStyle(P.ink2)
            }
            Section(header: FormHeader("Speech to text")) {
                Toggle(isOn: Binding(get: { state.voiceLocal }, set: { on in state.setVoiceLocal(on) })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Voice stays on this Mac")
                        Text(state.speechModel.isEmpty
                             ? "使用本机 Whisper 服务（\(BrainLaunch.Voice.localURL)）转录。若要本地实时模式，请先下载并选择下方的本机模型。"
                             : "当前由 \(state.speechModel) 在本机识别，无需另设 Whisper 服务。可在菜单栏开启本地实时模式。识别文字仍会发送给所选模型。")
                            .font(T.callout).foregroundStyle(P.ink2)
                        if let m = LocalSpeechModel.named(state.speechModel) {
                            // The model wins over this switch, so off here does not mean Live can start.
                            Text("\(m.name) is picked below, in Speech recognition. Live mode stays off while it is, even with this switch off.")
                                .font(T.callout).foregroundStyle(P.ink2)
                        }
                    }
                }
                Picker("Language", selection: Binding(get: { state.voiceLanguage }, set: { code in
                    state.voiceLanguage = code
                    state.brainSettingsChanged()
                })) {
                    ForEach(BrainLaunch.Voice.languages, id: \.code) { Text(zh($0.name)).tag($0.code) }
                }
                Text("此语言会用于语音转录，也会帮助任务模型理解你的请求。")
                    .font(T.callout).foregroundStyle(P.ink2)
            }
            SpeechRecognitionSection(state: state)
            Section(header: FormHeader("语音播报")) {
                Toggle(isOn: $state.voiceOn) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("朗读回复")
                        Text("默认关闭。回答始终会显示在屏幕上，开启后也会朗读。")
                            .font(T.callout).foregroundStyle(P.ink2)
                    }
                }
                Picker("播报方式", selection: $state.voiceEngine) {
                    Text("在这台 Mac 上").tag(SpeechSettings.Engine.system)
                    Text("OpenAI（云端）").tag(SpeechSettings.Engine.openai)
                }
                .disabled(!state.voiceOn)
                .onChange(of: state.voiceEngine) { _, _ in state.voiceName = "" }
                Picker("语音", selection: $state.voiceName) {
                    Text("默认").tag("")
                    if state.voiceEngine == .system {
                        ForEach(SystemSpeech.voices, id: \.id) { v in Text(v.name).tag(v.id) }
                    } else {
                        ForEach(SpeechSettings.cloudVoices, id: \.self) { Text($0.capitalized).tag($0) }
                    }
                }
                .disabled(!state.voiceOn)
                HStack {
                    Text("语速").accessibilityHidden(true)
                    Spacer()
                    Text("慢").font(T.caption).foregroundStyle(P.ink3)
                    Slider(value: $state.voiceRate, in: 0...1).frame(width: 150)
                        .accessibilityLabel("语速")
                    Text("快速").font(T.caption).foregroundStyle(P.ink3)
                }
                .disabled(!state.voiceOn)
                LabeledContent("测试") {
                    Button("试听回复") { state.playTestReply() }
                        .accessibilityHint("试听所选语音，无需使用麦克风。")
                }
                .disabled(!state.voiceOn)
                Text(state.voiceEngine == .system
                     ? "在这台 Mac 上朗读，无需密钥，也不会发送数据。按说话快捷键或 Esc 可立即停止。"
                     : (KeychainStore.has(account: "OPENAI_API_KEY")
                        ? "使用你的密钥将回复文字发送到 OpenAI，边接收边播放。按说话快捷键或 Esc 即可停止。"
                        : "需要在「设置」的「模型」中添加 OpenAI 密钥。添加前会使用本机语音播报。"))
                    .font(T.callout).foregroundStyle(P.ink2)
            }
        }
        .onAppear { microphoneList = state.microphones.inputDevices() }
    }

    @ViewState var launchAtLogin = false
    @ViewState var launchNote: String?

    var startupSection: some View {
        Section(header: FormHeader("启动")) {
            Toggle("登录时打开 ScreenKing", isOn: Binding(get: { launchAtLogin }, set: { on in
                state.loginItem.set(on)
                launchAtLogin = state.loginItem.isOn
                launchNote = state.loginItem.note
            }))
            if let launchNote { Text(launchNote).font(T.callout).foregroundStyle(P.ink2) }
            Text("更新检查只访问 ScreenKing 官方仓库 Cc-kris/screenking。")
                .font(T.callout).foregroundStyle(P.ink2)
        }
        .onAppear {
            launchAtLogin = state.loginItem.isOn
            launchNote = state.loginItem.note
        }
    }

    @ViewState var memoryContents = MemoryStore.Contents()

    var memorySection: some View {
        Section(header: FormHeader("记忆")) {
            Toggle(isOn: $state.companion.memoryEnabled) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("记住最近的任务和偏好")
                    Text("内容仅保存在这台 Mac 的 ~/.freefall/memory.json 中，只有你可以读取。每次请求会把简短摘要发送给所选模型，帮助它结合上下文规划。其他内容不会离开本机。")
                        .font(T.callout).foregroundStyle(P.ink2)
                }
            }
            if memoryContents.isEmpty {
                Text("还没有记忆内容。").font(T.callout).foregroundStyle(P.ink3)
            } else {
                ForEach(memoryContents.preferences) { e in
                    LabeledContent("偏好") { Text(e.text).font(T.callout).lineLimit(2).textSelection(.enabled) }
                }
                ForEach(memoryContents.tasks) { e in
                    LabeledContent("任务") { Text(e.text).font(T.callout).lineLimit(1).truncationMode(.middle).textSelection(.enabled) }
                }
            }
            Button("清除记忆") {
                state.clearMemory()
                memoryContents = state.memory.load()
            }
            .disabled(memoryContents.isEmpty)
        }
        .onAppear { memoryContents = state.memory.load() }
    }

    /// Per-app notes (#143): the brain keeps them and sends an app's notes
    /// only while that app is the one ScreenKing works in or the one in front.
    var appNotesSection: some View {
        Section(header: FormHeader("单个应用的备注")) {
            Text("为单个应用保存模型应遵循的说明，例如邮件签名规则。只有 ScreenKing 正在操作该应用或该应用位于前台时，说明才会随请求发送。它们不会关闭操作确认。")
                .font(T.callout).foregroundStyle(P.ink2)
            Text(Disclosure.appNotesLine(recipient: state.notesRecipient)).font(T.callout).foregroundStyle(P.ink2)
            if !appNotes.answer.enabled {
                Text("智能核心配置已关闭应用说明，因此不会发送任何内容。")
                    .font(T.callout).foregroundStyle(P.ink3)
            }
            ForEach(appNotes.answer.appNames, id: \.self) { app in
                LabeledContent(app) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 2) {
                            // Keyed by position, never by the text: two equal notes
                            // would make SwiftUI log a fault that quotes them.
                            ForEach(Array((appNotes.answer.apps[app] ?? []).enumerated()), id: \.offset) { _, line in
                                Text(line).font(T.callout).lineLimit(2).textSelection(.enabled)
                            }
                        }
                        Button("移除") { removeNotesApp = app }
                            .disabled(appNotes.working)
                    }
                }
            }
            Picker("App", selection: $noteApp) {
                Text("选择正在运行的应用").tag("")
                ForEach(appNotes.choices, id: \.self) { Text($0).tag($0) }
            }
            TextField("备注", text: $noteText, prompt: Text("一行，最多 200 个字符"))
            Button("添加备注") {
                appNotes.add(app: noteApp, note: noteText) { ok in if ok { noteText = "" } }
            }
            .disabled(appNotes.working || noteApp.isEmpty || noteText.trimmingCharacters(in: .whitespaces).isEmpty)
            if let why = appNotes.error { Text(why).font(T.callout).foregroundStyle(.red) }
        }
        .confirmationDialog(
            "移除 \(removeNotesApp ?? "此应用") 的所有备注？",
            isPresented: Binding(get: { removeNotesApp != nil }, set: { if !$0 { removeNotesApp = nil } }),
            titleVisibility: .visible
        ) {
            Button("移除所有备注", role: .destructive) {
                if let app = removeNotesApp { appNotes.remove(app: app) }
                removeNotesApp = nil
            }
            Button("取消", role: .cancel) { removeNotesApp = nil }
        } message: {
            Text("此应用的所有备注都会被删除，且无法撤销。")
        }
        .onAppear {
            appNotes.refreshChoices()
            appNotes.refresh()
        }
    }

    var about: some View {
        Form {
            Section {
                HStack(spacing: 12) {
                    DropMark(size: 36)
                    VStack(alignment: .leading) {
                        Text("ScreenKing").font(T.title)
                        Text("版本 \(Freefall.version)。开源，支持多种模型。").font(T.callout).foregroundStyle(P.ink2)
                    }
                }
            }
            Section(header: FormHeader("Something not working?")) {
                HStack {
                    Button("Copy a report") { reportNote = state.pasteboard.write(state.diagnosticReport()) ? "Copied" : "Could not copy" }
                    if let reportNote { Text(reportNote).font(T.caption).foregroundStyle(P.ink2) }
                }
                Text(DiagnosticReport.contents).font(T.callout).foregroundStyle(P.ink2)
            }
        }
    }
}
