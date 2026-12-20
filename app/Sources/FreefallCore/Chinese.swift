import Foundation

/// Dynamic SwiftUI labels and AppKit menus do not localize string variables automatically.
public func zh(_ key: String) -> String {
    let translated = Bundle.main.localizedString(forKey: key, value: key, table: nil)
    if translated != key { return translated }
    if key.contains("Freefall") {
        let branded = key.replacingOccurrences(of: "Freefall", with: "ScreenKing")
        let value = Bundle.main.localizedString(forKey: branded, value: branded, table: nil)
        if value != branded { return value }
    }
    // A few labels are assembled at runtime and therefore bypass SwiftUI's
    // automatic lookup. Keep those labels Chinese even when a new code path
    // reaches this helper before its strings file entry is added.
    let runtime: [String: String] = [
        "General": "通用", "Voice": "语音", "Models": "模型", "Safety": "安全",
        "Accessibility": "辅助功能", "System & App Protection Override": "系统与应用保护覆盖",
        "Shortcuts": "快捷键", "Privacy": "隐私", "About": "关于",
        "Connected": "已连接", "Connecting": "正在连接", "Not connected": "未连接",
        "Not reachable": "无法连接", "Ready": "就绪", "Listening": "正在聆听",
        "Talk": "说话", "Speech recognition": "语音识别", "Sensitive": "灵敏",
        "Standard": "标准", "Assistive": "辅助", "Open": "打开", "Cancel": "取消",
        "Try again": "重试", "Sign in with ChatGPT": "使用 ChatGPT 登录",
        "Finish signing in on the page Codex opened in your browser.": "请在 Codex 已打开的浏览器页面中完成登录。",
        "No page opened? Open the sign-in page": "没有打开页面？打开登录页面",
        "Private: no app picked": "隐私模式 · 未选择应用",
        "Freefall": "ScreenKing",
        "Freefall only asks each tool whether it is signed in. It never opens their sign-in files.": "ScreenKing 只检查工具是否已登录，不会打开或读取登录凭据。",
        "Runs codex login for you, then switches Freefall to your ChatGPT plan. Codex opens its sign-in page and keeps its own sign-in; Freefall never sees it.": "运行 codex login 后切换到 ChatGPT 订阅。登录由 Codex 处理，ScreenKing 不会读取其登录凭据。",
        "The first look needs Freefall to start its own brain on this Mac (Settings > Brain).": "首次演示需要由 ScreenKing 在本机启动智能核心（设置 > 智能核心）。",
        "Google Gemini": "Google Gemini",
        "English": "英语", "Chinese": "中文", "Detect automatically": "自动检测",
        "Starting Freefall on this Mac": "正在本机启动 ScreenKing",
        "Sign-in cancelled.": "登录已取消。",
        "Return": "回车", "Esc Esc": "连按两次 Esc", "Esc": "Esc",
        "No microphone audio": "没有收到麦克风音频",
        "No speech heard": "未听到语音",
        "Check for updates…": "检查更新…",
        "Checking for updates…": "正在检查更新…",
        "The event was posted by Freefall": "此事件由 ScreenKing 发送"
    ]
    let value = runtime[key] ?? key
    return value.replacingOccurrences(of: "Freefall", with: "ScreenKing")
}

/// Resolve the template before inserting host names, app names or other runtime values.
public func zhFormat(_ key: String, _ values: String...) -> String {
    String(format: zh(key), arguments: values)
}

/// Resolve display templates before combining sentences or inserting names.
/// Command-line clients have no app strings table and keep their original text.
public func coreText(_ key: String) -> String {
    Bundle.main.bundleIdentifier == "ai.freefall.app" ? zh(key) : key
}
public func coreFormat(_ key: String, _ values: String...) -> String {
    String(format: coreText(key), arguments: values)
}
