import Foundation

/// What the companion says when something goes wrong, in two sizes: a plain
/// line that fits the 40-character overlay label, and the full reason for the
/// answer card. Pure, so every message is testable without a window.
public struct CompanionNotice: Equatable, Sendable {
    /// The overlay label's limit, in characters.
    public static let limit = 40

    /// At most `limit` characters, plain words, never cut mid-word.
    public let short: String
    /// Everything we know, for the answer card.
    public let full: String

    public init(short: String, full: String) {
        self.short = Self.fit(short)
        self.full = full
    }

    /// `text` on one line within `limit` characters: whole words, then "…".
    public static func fit(_ text: String, limit: Int = limit) -> String {
        let one = text.split(whereSeparator: \.isNewline).joined(separator: " ")
            .split(separator: " ", omittingEmptySubsequences: true).joined(separator: " ")
        guard one.count > limit else { return one }
        var out = ""
        for word in one.split(separator: " ") {
            let next = out.isEmpty ? String(word) : out + " " + word
            if next.count > limit - 1 { break }
            out = next
        }
        if out.isEmpty { out = String(one.prefix(limit - 1)) }  // one long word
        while let last = out.last, ",;:-".contains(last) { out.removeLast() }
        return out + "…"
    }

    // MARK: - Errors from the brain (`error` events)

    /// A plain line for an `error` event. Short messages pass as they are;
    /// long ones get a plain summary by code, and the card keeps the message.
    public static func error(code: String, message: String) -> CompanionNotice {
        let msg = message.trimmingCharacters(in: .whitespacesAndNewlines)
        if code == "unverified", Bundle.main.bundleIdentifier == "ai.freefall.app" {
            let reason: String
            if msg.contains("TimeoutError") { reason = "辅助模型核验超时。" }
            else if msg.contains("ValueError") { reason = "辅助模型返回的核验结果格式无效。" }
            else if msg.contains("step_done") { reason = "辅助模型未能确认任务结果。" }
            else { reason = "未能通过屏幕内容确认任务结果。" }
            return CompanionNotice(short: "结果待确认", full: reason + "操作可能已生效，请查看当前页面，避免重复执行。")
        }
        if msg.count <= limit, !msg.isEmpty {
            let text = Bundle.main.bundleIdentifier == "ai.freefall.app" ? zh(msg) : msg
            return CompanionNotice(short: text, full: localizedMessage(withNextStep(msg, code: code)))
        }
        let lower = msg.lowercased()
        let short: String
        switch code {
        case "timeout":
            short = coreText("Took too long, so I stopped")
        case "stuck":
            short = coreText("Stuck on the same step, so I stopped")
        case "max_turns":
            short = coreText("Ran out of steps before finishing")
        case "unverified":
            short = coreText("Done, but I could not confirm it")
        case "instant":
            short = coreText("That command did not run")
        case "insert":
            short = coreText("The text was not inserted")
        case "agent_acting":
            short = coreText("Another agent is acting")
        case "acting_lock":
            short = coreText("Could not create the task lock")
        case "audio", "audio_busy", "audio_empty":
            short = coreText("I could not hear that")
        case "capture_start":
            short = coreText("Screen capture stopped")
        default:
            short = modelProblem(lower)?.short ?? "That did not work"
        }
        let full = localizedMessage(withNextStep(msg.isEmpty ? short : msg, code: code))
        return CompanionNotice(short: short, full: full)
    }

    private static func localizedMessage(_ message: String) -> String {
        guard Bundle.main.bundleIdentifier == "ai.freefall.app" else { return message }
        return zh(message)
            .replacingOccurrences(of: "Re-enter the key in Settings > Models.", with: "请在「设置 > 模型」中重新输入密钥。")
            .replacingOccurrences(of: "Wait a minute or pick another model.", with: "请稍后重试，或选择其他模型。")
            .replacingOccurrences(of: "Try again, or pick a faster model.", with: "请重试，或选择响应更快的模型。")
            .replacingOccurrences(of: "Check your connection or proxy, then try again.", with: "请检查网络或代理设置，然后重试。")
    }

    /// The next step for each model failure, in the words the brain uses
    /// (providers/base.py `next_step`).
    static let keyStep = "Re-enter the key in Settings > Models."
    static let quotaStep = "Wait a minute or pick another model."
    static let slowStep = "Try again, or pick a faster model."
    static let networkStep = "Check your connection or proxy, then try again."

    static func modelProblem(_ lower: String) -> (short: String, step: String)? {
        if lower.contains("401") || lower.contains("403") || lower.contains("api key") || lower.contains("unauthorized") {
            return (coreText("The model refused the key"), coreText(keyStep))
        } else if lower.contains("429") || lower.contains("quota") || lower.contains("rate limit") {
            return (coreText("The model is busy or out of quota"), coreText(quotaStep))
        } else if lower.contains("timed out") || lower.contains("took longer") || lower.contains("timeout") {
            return (coreText("The model took too long"), coreText(slowStep))
        } else if lower.contains("connect") || lower.contains("network") || lower.contains("offline") {
            return (coreText("Could not reach the model"), coreText(networkStep))
        }
        return nil
    }

    /// The card says what to do next for a model failure, unless the brain
    /// already did (it leads its message with the step).
    static func withNextStep(_ full: String, code: String) -> String {
        let named = ["timeout", "stuck", "max_turns", "unverified", "instant", "insert", "agent_acting", "acting_lock",
                     "audio", "audio_busy", "audio_empty", "capture_start"]
        guard !named.contains(code), let step = modelProblem(full.lowercased())?.step else { return full }
        let known = [keyStep, quotaStep, slowStep, networkStep, "Re-enter the key", "Wait a minute",
                     "Try again in a minute", "Check your connection"]
        if known.contains(where: { full.contains($0) }) { return full }
        return full + (full.hasSuffix(".") ? " " : ". ") + step
    }

    // MARK: - The connection to the brain

    /// Lost the connection; ScreenKing is trying again by itself.
    public static func reconnecting(reason: String, attempt: Int, of total: Int) -> CompanionNotice {
        let why = reason.trimmingCharacters(in: .whitespacesAndNewlines)
        return CompanionNotice(
            short: coreText("Lost the brain. Reconnecting"),
            full: coreText("ScreenKing lost its connection to the brain") + (why.isEmpty ? "" : " (\(why))")
                + coreFormat(". It is reconnecting by itself (try %@ of %@). Nothing runs until it is back.", String(attempt), String(total)))
    }

    /// Back after a lost connection.
    public static let reconnected = CompanionNotice(
        short: coreText("Back online"),
        full: coreText("ScreenKing is connected to the brain again. A task that was running when the connection dropped was stopped; ask again to run it."))

    /// Every try failed: the user decides what next.
    public static func gaveUp(reason: String, tries: Int) -> CompanionNotice {
        let why = reason.trimmingCharacters(in: .whitespacesAndNewlines)
        return CompanionNotice(
            short: coreText("Can't reach the brain"),
            full: coreFormat("ScreenKing could not reach the brain after %@ tries", String(tries)) + (why.isEmpty ? "" : " (\(why))")
                + coreText(". Check Settings > Brain, or ask again to try once more."))
    }

    // MARK: - Live

    /// Live was refused because the voice stays on this Mac. Names what keeps
    /// Live off: the speech `model` picked, the "Voice stays on this Mac"
    /// switch (`whisperServer`), or, with neither set in the app, the
    /// connected brain's own choice. Both settings are named when both are
    /// on: changing only one would leave Live refused. What to do comes
    /// first, because the bubble cuts long text. For a setting it never says
    /// the voice stays here: a brain someone else started can ignore it.
    public static func liveRefused(model: LocalSpeechModel?, whisperServer: Bool) -> CompanionNotice {
        let why = " 云端实时模式会将语音发送给所选服务商。"
        if let model {
            return CompanionNotice(
                short: "\(model.name) 已选中，云端实时模式未开启",
                full: (whisperServer
                    ? "如需使用云端实时模式，请在「设置 > 语音」中选择云端识别，并关闭“仅在本机处理语音”。"
                    : "如需使用云端实时模式，请在「设置 > 语音 > 语音识别」中选择云端识别，而不是 \(model.name)。") + why)
        }
        if whisperServer {
            return CompanionNotice(
                short: "语音仅在本机处理，云端实时模式未开启",
                full: "如需使用云端实时模式，请在「设置 > 语音」中关闭“仅在本机处理语音”。" + why)
        }
        return CompanionNotice(
            short: "智能核心在本机处理语音，云端实时模式未开启",
            full: "如需使用云端实时模式，请为智能核心配置云端语音识别。若刚更改设置，请稍后重试。" + why)
    }
}

/// When to try the brain again after the connection drops: a few quick tries
/// that back off, then stop and say so. Pure, so the schedule is testable.
public struct ReconnectPolicy: Equatable, Sendable {
    public let delays: [Double]

    public init(delays: [Double] = [0.5, 1, 2, 4, 8]) { self.delays = delays }

    public var tries: Int { delays.count }

    /// Seconds before try `attempt` (1-based), or nil when every try is used.
    public func delay(before attempt: Int) -> Double? {
        attempt >= 1 && attempt <= delays.count ? delays[attempt - 1] : nil
    }
}
