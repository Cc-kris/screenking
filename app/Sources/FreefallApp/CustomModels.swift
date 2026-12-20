import Foundation
import FreefallClient
import FreefallCore
import SwiftUI

/// Only public settings are Codable. Credentials never enter defaults or argv.
struct CustomModels: Codable, Equatable, Sendable {
    static let account = "OPENAI_COMPATIBLE_API_KEY"
    var url = ""
    var vendor = "custom-responses"
    var main = ""
    var aux = ""

    var normalized: Self {
        func trim(_ value: String) -> String { value.trimmingCharacters(in: .whitespacesAndNewlines) }
        var copy = self
        copy.url = trim(url)
        while copy.url.last == "/" { copy.url.removeLast() }
        copy.main = trim(main)
        copy.aux = trim(aux)
        return copy
    }

    var validURL: Bool {
        guard KeyCheck.brainAllows(baseURL: url), let parts = URLComponents(string: url),
              parts.query == nil, parts.fragment == nil, parts.url != nil,
              !url.contains("\\"), !url.contains(where: { $0.isWhitespace }) else { return false }
        return (1...65535).contains(parts.port ?? 443)
    }
    var valid: Bool {
        validURL && ["custom-chat", "custom-responses"].contains(vendor) && [main, aux].allSatisfy {
            !$0.isEmpty && $0.count <= 256 && $0.rangeOfCharacter(from: .controlCharacters) == nil
        }
    }
    var deciderSpec: String { "structured:\(vendor):\(aux)" }
    var arguments: [String] { ["--custom-base-url", url, "--decider", deciderSpec] }
    var spec: String { "\(vendor):\(main)" }

    struct Reply: Decodable, Sendable {
        var models: [String]?
        var ok: Bool?
        var message: String
    }

    /// Use the same installed provider code as a real task, with no screen or user data.
    func check(_ action: String, key: String) throws -> Reply {
        let cmd = try BrainProcess.tool(["custom-check"])
        let task = Process(), input = Pipe(), output = Pipe()
        task.executableURL = URL(fileURLWithPath: cmd.executable)
        task.arguments = cmd.arguments
        var env = ProcessInfo.processInfo.environment
        env[Self.account] = key
        task.environment = env
        task.standardInput = input
        task.standardOutput = output
        task.standardError = FileHandle.nullDevice
        let data = try JSONEncoder().encode(["url": url, "vendor": vendor, "main": main, "aux": aux, "action": action])
        try task.run()
        defer { if task.isRunning { task.terminate() } }
        try input.fileHandleForWriting.write(contentsOf: data)
        try input.fileHandleForWriting.close()
        let result = output.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        return try JSONDecoder().decode(Reply.self, from: result)
    }
}

extension AppState {
    func applyCustom(_ profile: CustomModels, key: String) -> String? {
        guard profile.valid, let data = try? JSONEncoder().encode(profile) else { return "请检查地址和两个模型名称" }
        if key.isEmpty {
            guard profile.url == custom.url, keyIsSaved(CustomModels.account) else { return "新地址需要重新输入密钥" }
        } else if !KeychainStore.save(key, account: CustomModels.account) {
            return "无法写入钥匙串，配置未更改"
        }
        AppState.keyPresence.clear()
        defaults.set(data, forKey: "customModels")
        custom = profile
        provider = "Custom"
        model = profile.main
        // Keep the model-page selection and the actual launch specification in
        // lockstep.  This is also what makes the setting survive a restart
        // after the official 0.3 merge.
        defaults.set("Custom", forKey: "provider")
        defaults.set(profile.main, forKey: "model")
        endContinuous()
        if session == nil && !brain.running && onboarded { connect() } else { applyBrainSettings() }
        return nil
    }
}

struct CustomModelEditor: View {
    @ObservedObject var state: AppState
    @ViewState private var draft = CustomModels()
    @ViewState private var secret = ""
    @ViewState private var choices: [String] = []
    @ViewState private var busy = false
    @ViewState private var note = ""
    @ViewState private var failed = false

    var canReuse: Bool { draft.normalized.url == state.custom.url && !state.custom.url.isEmpty && state.keyIsSaved(CustomModels.account) }
    var key: String { secret.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Picker("接口协议", selection: $draft.vendor) {
                    Text("Responses").tag("custom-responses")
                    Text("Chat Completions").tag("custom-chat")
                }.pickerStyle(.segmented)
            }
            HStack {
                Text("服务地址").frame(width: 68, alignment: .leading)
                TextField("服务地址", text: $draft.url, prompt: Text("https://example.com/v1"))
                    .labelsHidden().onChange(of: draft.url) { _, _ in choices = [] }
            }
            HStack {
                Text("API 密钥").frame(width: 68, alignment: .leading)
                SecureField("API 密钥", text: $secret, prompt: Text(canReuse ? "已存入钥匙串，留空沿用" : "请输入密钥"))
                    .labelsHidden()
            }
            field("主模型", $draft.main)
            field("辅助模型", $draft.aux)
            Text("主模型负责规划，辅助模型负责判断与验证。两者共用地址和密钥。测试会各发一次请求，不含屏幕内容，可能产生费用。")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("拉取模型") { check("list") }
                Button("测试连通性") { check("test") }
                if busy { ProgressView().controlSize(.small) }
                Spacer()
                Button("保存并启用") {
                    if let message = state.applyCustom(draft.normalized, key: key) { report(message, error: true) }
                    else {
                        secret = ""
                        report(state.autoStartBrain && BrainLaunch.localEndpoint(state.brainURL) != nil
                            ? "已保存，本机服务将在连接时使用这两个模型" : "已保存。外部服务使用自己的配置，请切换到本机自动启动。")
                    }
                }.buttonStyle(.borderedProminent)
            }
            if !note.isEmpty { Text(zh(note)).font(.callout).foregroundStyle(failed ? Color.red : P.ink2).fixedSize(horizontal: false, vertical: true) }
        }
        .textFieldStyle(.roundedBorder).disabled(busy)
        .onAppear { draft = state.custom }
        .onChange(of: draft) { _, _ in if !busy { note = "" } }
        .onChange(of: secret) { _, value in if !busy && !value.isEmpty { note = "" } }
    }

    private func field(_ title: String, _ value: Binding<String>) -> some View {
        HStack {
            Text(title).frame(width: 68, alignment: .leading)
            TextField(title, text: value, prompt: Text("手动输入或从列表选择")).labelsHidden()
            Menu("选择") {
                ForEach(choices, id: \.self) { name in Button(name) { value.wrappedValue = name } }
            }.disabled(choices.isEmpty).frame(width: 75)
        }
    }

    private func report(_ message: String, error: Bool = false) { note = message; failed = error }
    private func check(_ action: String) {
        let profile = draft.normalized
        guard profile.validURL else { return report("请输入 HTTPS 地址，本机服务也可用 HTTP。地址中不能含密钥、查询参数或片段。", error: true) }
        guard action == "list" || profile.valid else { return report("请选择或输入两个模型名称", error: true) }
        guard !key.isEmpty || canReuse else { return report("请输入与服务地址对应的密钥", error: true) }
        let credential = key.isEmpty ? KeychainStore.read(account: CustomModels.account) ?? "" : key
        guard !credential.isEmpty else { return report("无法读取钥匙串，请重新输入密钥", error: true) }
        busy = true
        note = ""
        Task { @MainActor in
            defer { busy = false }
            do {
                let reply = try await Task.detached { try profile.check(action, key: credential) }.value
                if let models = reply.models { choices = models }
                report(reply.message, error: reply.ok == false)
            } catch { report("无法调用本机服务，请检查安装后重试", error: true) }
        }
    }
}
