// The MSI builds this with the Windows .NET Framework compiler. No extra runtime download.
using System;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Linq;
using System.Net;
using System.Net.Sockets;
using System.Security.Cryptography;
using System.Speech.Recognition;
using System.Speech.Synthesis;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading.Tasks;
using System.Web.Script.Serialization;
using System.Windows.Forms;

public sealed class Profile {
    public string url = "", vendor = "custom-responses", main = "", aux = "", key = "";
    public string app = "", language = "zh-CN";
    public int mode = 0, seconds = 120;
    public bool readAloud;

    public void Validate(bool listing) {
        Uri uri;
        if (!Uri.TryCreate(url, UriKind.Absolute, out uri) || uri.Host.Length == 0 ||
            (uri.Scheme != "https" && !(uri.Scheme == "http" && uri.IsLoopback)) ||
            uri.UserInfo.Length != 0 || url.IndexOfAny(new char[] {'?', '#', '\\', '@', '"'}) >= 0 ||
            url.Any(Char.IsWhiteSpace) || uri.Port < 1)
            throw new ArgumentException("请使用 HTTPS 地址。本机地址也可使用 HTTP。请勿在地址中包含密钥或查询参数。");
        if (vendor != "custom-chat" && vendor != "custom-responses") throw new ArgumentException("请选择接口协议。");
        if (String.IsNullOrWhiteSpace(key) || key.Any(Char.IsControl)) throw new ArgumentException("请输入此地址的 API 密钥。");
        if (!listing && new[] {main, aux}.Any(s => String.IsNullOrWhiteSpace(s) || s.Length > 256 || s.Any(Char.IsControl)))
            throw new ArgumentException("请选择或输入主模型与辅助模型。");
    }

    public byte[] Encrypt() {
        var data = Encoding.UTF8.GetBytes(new JavaScriptSerializer().Serialize(this));
        return ProtectedData.Protect(data, null, DataProtectionScope.CurrentUser);
    }

    public static Profile Decrypt(byte[] data) {
        var json = Encoding.UTF8.GetString(ProtectedData.Unprotect(data, null, DataProtectionScope.CurrentUser));
        return new JavaScriptSerializer().Deserialize<Profile>(json);
    }
}

public sealed class Settings : Form {
    static readonly string Root = AppDomain.CurrentDomain.BaseDirectory;
    static readonly string Store = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                                                 "ScreenKing", "settings.dat");
    static readonly string[] Modes = {"dry-run", "guide", "background"};
    static readonly string[] Languages = {"zh-CN", "zh-TW", "en-US"};
    readonly TabControl tabs = new TabControl { Dock = DockStyle.Fill };
    readonly TextBox url = new TextBox(), key = new TextBox { UseSystemPasswordChar = true }, app = new TextBox();
    readonly ComboBox vendor = Options("Responses 接口", "Chat Completions 接口"), main = new ComboBox(), aux = new ComboBox();
    readonly ComboBox mode = Options("试运行（仅预览）", "引导（自己操作）", "后台（自动操作）");
    readonly ComboBox language = Options("中文（简体）", "中文（繁体）", "英语（美国）");
    readonly NumericUpDown seconds = new NumericUpDown { Minimum = 10, Maximum = 1800, Value = 120 };
    readonly CheckBox speak = new CheckBox { Text = "使用 Windows 本机语音朗读回复", AutoSize = true };
    readonly TextBox request = new TextBox { Multiline = true, Height = 75, ScrollBars = ScrollBars.Vertical };
    readonly TextBox result = new TextBox { Multiline = true, ReadOnly = true, Height = 150, ScrollBars = ScrollBars.Vertical };
    readonly Label status = new Label { Dock = DockStyle.Fill, TextAlign = ContentAlignment.MiddleLeft };
    readonly Button stop = new Button { Text = "停止", AutoSize = true, Enabled = false };
    readonly Button listen = new Button { Text = "开启本地实时模式", AutoSize = true };
    Profile saved = new Profile();
    Process brain, client, check;
    SpeechRecognitionEngine recognizer;
    SpeechSynthesizer speaker;
    bool cancelled, busy;
    int port;

    static ComboBox Options(params string[] items) {
        var box = new ComboBox { DropDownStyle = ComboBoxStyle.DropDownList };
        box.Items.AddRange(items);
        box.SelectedIndex = 0;
        return box;
    }
    TableLayoutPanel Page(string title) {
        var page = new TabPage(title) { BackColor = SystemColors.Window, Padding = new Padding(16), AutoScroll = true };
        var layout = new TableLayoutPanel { Dock = DockStyle.Top, AutoSize = true, ColumnCount = 2 };
        layout.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute, 116));
        layout.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));
        page.Controls.Add(layout);
        tabs.TabPages.Add(page);
        return layout;
    }
    static void Row(TableLayoutPanel panel, string title, Control field) {
        int row = panel.RowCount++;
        panel.RowStyles.Add(new RowStyle(SizeType.AutoSize));
        if (title != "") {
            panel.Controls.Add(new Label { Text = title, AutoSize = true, Anchor = AnchorStyles.Left }, 0, row);
            field.AccessibleName = title;
        }
        field.Margin = new Padding(3, 7, 3, 7);
        field.Anchor = AnchorStyles.Left | AnchorStyles.Right;
        panel.Controls.Add(field, title == "" ? 0 : 1, row);
        if (title == "") panel.SetColumnSpan(field, 2);
    }
    static void Note(TableLayoutPanel panel, string message) {
        Row(panel, "", new Label { AutoSize = true, MaximumSize = new Size(600, 0), Text = message, ForeColor = Color.DimGray });
    }
    static Button ActionButton(string title, EventHandler action) {
        var button = new Button { Text = title, AutoSize = true, Padding = new Padding(6, 2, 6, 2) };
        button.Click += action;
        return button;
    }
    static FlowLayoutPanel Actions(params Control[] controls) {
        var row = new FlowLayoutPanel { AutoSize = true };
        row.Controls.AddRange(controls);
        return row;
    }

    Settings(bool testing) {
        Text = "ScreenKing 设置与任务";
        Font = new Font("Microsoft YaHei UI", 10);
        AutoScaleMode = AutoScaleMode.Dpi;
        StartPosition = FormStartPosition.CenterScreen;
        ClientSize = new Size(730, 585);
        MinimumSize = new Size(630, 525);
        var models = Page("模型");
        Row(models, "接口协议", vendor);
        Row(models, "服务地址", url);
        Row(models, "API 密钥", key);
        Row(models, "主模型", main);
        Row(models, "辅助模型", aux);
        Note(models, "地址示例 https://example.com/v1。可手动输入或拉取后选择模型。主模型负责规划，辅助模型负责判断与验证。两者共用地址和密钥。");
        Note(models, "已保存的密钥留空沿用，更换地址后需重新输入。测试会向两个模型发送不含屏幕内容的请求，可能产生费用。");
        Row(models, "", Actions(ActionButton("拉取模型", async delegate { await Probe("list"); }),
                                 ActionButton("测试连通性", async delegate { await Probe("test"); })));
        url.TextChanged += delegate { main.Items.Clear(); aux.Items.Clear(); key.Clear(); };

        var privacy = Page("通用与隐私");
        Row(privacy, "执行方式", mode);
        Row(privacy, "任务超时（秒）", seconds);
        Row(privacy, "限制应用", app);
        Note(privacy, "填入正在运行的应用进程名（如 notepad）可仅共享并操作该应用。留空将共享主显示器的整个屏幕。");
        Note(privacy, "试运行只显示计划。引导模式由你操作。后台模式可操作应用，涉及风险且需要确认的操作一律拒绝。驱动模式暂不可用。");
        Note(privacy, "每次运行前都会确认接收方和共享范围。连按两次 Esc 可停止任务。管理员窗口位于前台时，请先切换到普通窗口。");
        var voice = Page("语音");
        Row(voice, "识别语言", language);
        Row(voice, "", speak);
        Note(voice, "本地实时模式使用 Windows 已安装的桌面语音识别包。请在系统语言设置中安装对应的语音包，并允许桌面应用访问麦克风。");
        Note(voice, "在「任务」中开启后，说话停顿时自动转写到任务框。核对后点击运行。说“停止”或点击停止可关闭麦克风。音频不会发送到模型。");
        Note(voice, "云端实时模式暂仅适用于 macOS。");
        var tasks = Page("任务");
        Row(tasks, "任务指令", request);
        listen.Click += delegate { ToggleListening(); };
        Row(tasks, "", Actions(ActionButton("运行任务", async delegate { await RunTask(); }), listen));
        Row(tasks, "执行结果", result);
        Note(tasks, "运行时使用上次保存的设置。快捷键 Esc 连按两次可停止当前任务。");
        var about = Page("关于");
        Note(about, "ScreenKing 0.2.3 · Windows x64");
        Note(about, "密钥与设置由 Windows 当前用户账户加密保存在本机。不会将密钥传给桌面操作客户端。");
        Row(about, "", Actions(ActionButton("清除已保存的配置", delegate {
            if (MessageBox.Show("确定清除本机设置和密钥？", Text, MessageBoxButtons.YesNo,
                MessageBoxIcon.Warning, MessageBoxDefaultButton.Button2) != DialogResult.Yes) return;
            try { File.Delete(Store); LoadProfile(new Profile()); status.Text = "已清除配置"; }
            catch { status.Text = "无法清除配置，请检查文件权限。"; }
        })));
        var bar = new Panel { Dock = DockStyle.Bottom, Height = 78, Padding = new Padding(12, 6, 12, 6) };
        var controls = Actions(ActionButton("保存设置", delegate { SaveProfile(); }), stop);
        controls.Dock = DockStyle.Right;
        controls.WrapContents = false;
        bar.Controls.Add(status);
        bar.Controls.Add(controls);
        Controls.Add(tabs);
        Controls.Add(bar);
        stop.Click += delegate { StopAll(); };
        FormClosing += delegate { StopAll(); };
        if (!testing && File.Exists(Store)) {
            try { LoadProfile(Profile.Decrypt(File.ReadAllBytes(Store))); status.Text = "已加载加密配置，密钥留空可沿用。"; }
            catch { status.Text = "配置无法解密，请重新输入并保存。"; }
        } else status.Text = "请先配置模型。";
    }

    void LoadProfile(Profile p) {
        saved = p;
        url.Text = p.url; key.Clear(); main.Text = p.main; aux.Text = p.aux;
        vendor.SelectedIndex = p.vendor == "custom-chat" ? 1 : 0;
        mode.SelectedIndex = p.mode; app.Text = p.app; seconds.Value = p.seconds;
        language.SelectedIndex = Math.Max(0, Array.IndexOf(Languages, p.language));
        speak.Checked = p.readAloud;
    }
    Profile Draft(bool listing) {
        string address = url.Text.Trim().TrimEnd('/');
        var p = new Profile {
            url = address, vendor = vendor.SelectedIndex == 1 ? "custom-chat" : "custom-responses",
            main = main.Text.Trim(), aux = aux.Text.Trim(), mode = mode.SelectedIndex,
            key = key.Text.Trim().Length > 0 ? key.Text.Trim() : address == saved.url ? saved.key : "",
            seconds = (int)seconds.Value, app = app.Text.Trim(), language = Languages[language.SelectedIndex],
            readAloud = speak.Checked
        };
        p.Validate(listing);
        return p;
    }
    void SaveProfile() {
        if (busy) return;
        StopListening();
        try {
            var p = Draft(false);
            Directory.CreateDirectory(Path.GetDirectoryName(Store));
            var tmp = Store + "." + Guid.NewGuid().ToString("N");
            File.WriteAllBytes(tmp, p.Encrypt());
            if (File.Exists(Store)) File.Replace(tmp, Store, null); else File.Move(tmp, Store);
            saved = p; key.Clear();
            status.Text = "已保存。请在「任务」中输入指令。";
        } catch (ArgumentException ex) { status.Text = ex.Message; }
        catch { status.Text = "无法保存，请检查当前账户的文件权限。"; }
    }
    void SetBusy(bool value) {
        busy = value; tabs.Enabled = !value; stop.Enabled = value || recognizer != null;
        if (value) cancelled = false;
    }
    // Quote a single CommandLineToArgvW argument. Never pass settings or text to a shell.
    static string Quote(string text) {
        return "\"" + Regex.Replace(text, "(\\\\*)(\"|$)", m =>
            new string('\\', 2 * m.Groups[1].Length) + (m.Groups[2].Value == "\"" ? "\\\"" : "")) + "\"";
    }
    static Process Launch(string file, string arguments, string secret) {
        var info = new ProcessStartInfo(Path.Combine(Root, file), arguments) {
            UseShellExecute = false, CreateNoWindow = true, RedirectStandardInput = true,
            RedirectStandardOutput = true, RedirectStandardError = true, StandardOutputEncoding = Encoding.UTF8,
            WorkingDirectory = Root
        };
        if (secret != null) {
            info.EnvironmentVariables["OPENAI_COMPATIBLE_API_KEY"] = secret;
            info.EnvironmentVariables["FREEFALL_EXIT_WITH_APP"] = "1";
        } else info.EnvironmentVariables.Remove("OPENAI_COMPATIBLE_API_KEY");
        var process = Process.Start(info);
        process.BeginErrorReadLine(); // Drain diagnostics without exposing credentials in the UI or logs.
        return process;
    }
    static void End(Process proc) {
        if (proc == null) return;
        try { if (!proc.HasExited) proc.Kill(); } catch (InvalidOperationException) {}
        proc.Dispose();
    }
    void StopAll() {
        cancelled = true;
        StopListening();
        if (speaker != null) { speaker.Dispose(); speaker = null; }
        End(check); check = null;
        End(client); client = null;
        End(brain); brain = null;
        status.Text = "已停止";
    }
    const string Python = @"brain\python\python.exe";
    const string Cli = "-I -B -X utf8 -m freefall.cli ";
    async Task Probe(string action) {
        StopListening();
        SetBusy(true);
        try {
            var p = Draft(action == "list");
            status.Text = action == "list" ? "正在拉取模型…" : "正在测试主模型与辅助模型…";
            var json = new JavaScriptSerializer();
            check = Launch(Python, Cli + "custom-check", p.key);
            var payload = json.Serialize(new { action, p.url, p.vendor, p.main, p.aux });
            var input = Encoding.UTF8.GetBytes(payload);
            check.StandardInput.BaseStream.Write(input, 0, input.Length);
            check.StandardInput.Close();
            var output = await check.StandardOutput.ReadToEndAsync();
            if (cancelled) return;
            var reply = json.Deserialize<Reply>(output);
            if (reply.models != null) {
                foreach (var box in new[] {main, aux}) {
                    var previous = box.Text;
                    box.Items.Clear(); box.Items.AddRange(reply.models); box.Text = previous;
                }
            }
            status.Text = reply.message;
        } catch (ArgumentException ex) { status.Text = ex.Message; }
        catch { if (!cancelled) status.Text = "无法调用内置服务，请检查安装。"; }
        finally { End(check); check = null; SetBusy(false); }
    }
    public sealed class Reply { public string[] models; public string message; }

    async Task StartBrain(Profile p) {
        var listener = new TcpListener(IPAddress.Loopback, 0);
        listener.Start();
        port = ((IPEndPoint)listener.LocalEndpoint).Port;
        listener.Stop();
        string args = "serve --host 127.0.0.1 --port " + port + " --custom-base-url " + Quote(p.url)
            + " --provider " + Quote(p.vendor + ":" + p.main) + " --decider " + Quote("structured:" + p.vendor + ":" + p.aux);
        brain = Launch(Python, Cli + args, p.key);
        brain.BeginOutputReadLine();
        for (int i = 0; i < 100; ++i) {
            await Task.Delay(120);
            if (cancelled || brain.HasExited) break;
            try {
                using (var socket = new TcpClient()) socket.Connect(IPAddress.Loopback, port);
                if (!brain.HasExited) return;
            } catch (SocketException) {}
        }
        throw new IOException();
    }
    async Task RunTask() {
        StopListening();
        if (request.Text.Trim().Length == 0) { status.Text = "请输入任务指令。"; return; }
        var p = saved;
        try { p.Validate(false); }
        catch { status.Text = "请先保存模型设置。"; tabs.SelectedIndex = 0; return; }
        string scope = p.app == "" ? "整个主屏幕" : "仅应用 " + p.app;
        string warning = "将向 " + new Uri(p.url).Authority + " 发送指令、" + scope + "的画面与应用文字。\n"
            + "主模型为 " + p.main + "，辅助模型为 " + p.aux + "。\n执行方式为 " + mode.Items[p.mode] + "。是否继续？";
        if (MessageBox.Show(warning, "确认共享与执行", MessageBoxButtons.YesNo, MessageBoxIcon.Question,
            MessageBoxDefaultButton.Button2) != DialogResult.Yes) return;
        SetBusy(true);
        result.Clear();
        try {
            status.Text = "正在启动本机服务…";
            await StartBrain(p);
            status.Text = "正在执行，连按两次 Esc 可停止。";
            var args = "--brain ws://127.0.0.1:" + port + "/v1/session --mode " + Modes[p.mode]
                + " --seconds " + p.seconds + (p.app == "" ? "" : " --private " + Quote(p.app))
                + " --text " + Quote(request.Text.Trim());
            client = Launch(@"bin\freefall-windows.exe", args, null);
            var output = await client.StandardOutput.ReadToEndAsync();
            if (cancelled) return;
            client.WaitForExit();
            var lines = output.Split(new[] {'\r', '\n'}, StringSplitOptions.RemoveEmptyEntries);
            result.Text = String.Join(Environment.NewLine, lines.Where(x => x.StartsWith("say: ")).Select(x => x.Substring(5)));
            if (lines.Any(x => x.StartsWith("stopped:"))) status.Text = "已停止";
            else status.Text = client.ExitCode == 0 ? "任务已结束" : "任务未完成，请检查共享应用、超时时间和模型设置。";
            if (p.readAloud && result.Text.Length > 0) {
                if (speaker == null) speaker = new SpeechSynthesizer();
                speaker.SpeakAsync(result.Text);
            }
        } catch { if (!cancelled) status.Text = "运行失败，请检查模型、应用及本机服务。"; }
        finally { End(client); client = null; End(brain); brain = null; SetBusy(false); }
    }
    void ToggleListening() {
        if (recognizer != null) { StopListening(); status.Text = "麦克风已关闭"; return; }
        try {
            if (speaker != null) speaker.SpeakAsyncCancelAll();
            var engine = new SpeechRecognitionEngine(new System.Globalization.CultureInfo(saved.language));
            recognizer = engine;
            engine.LoadGrammar(new DictationGrammar());
            engine.SpeechRecognized += delegate(object source, SpeechRecognizedEventArgs e) {
                if (!IsHandleCreated || IsDisposed) return;
                BeginInvoke(new Action(delegate {
                    if (recognizer != engine || e.Result.Confidence < 0.45f) return;
                    var text = e.Result.Text.Trim();
                    if (text.TrimEnd('。', '.').ToLowerInvariant() == "停止" || text.ToLowerInvariant() == "stop") StopAll();
                    else request.AppendText(text + " ");
                }));
            };
            engine.SetInputToDefaultAudioDevice();
            engine.RecognizeAsync(RecognizeMode.Multiple);
            listen.Text = "关闭本地实时模式"; stop.Enabled = true;
            status.Text = "麦克风已开启，语音在本机转为文字。";
        } catch { StopListening(); status.Text = "请检查麦克风权限和 Windows 桌面语音识别包。"; }
    }
    void StopListening() {
        var old = recognizer; recognizer = null;
        if (old != null) old.Dispose();
        listen.Text = "开启本地实时模式"; stop.Enabled = busy;
    }
    [STAThread]
    public static int Main(string[] args) {
        Application.EnableVisualStyles();
        bool testing = args.Contains("--self-test");
        using (var window = new Settings(testing)) {
            if (!testing) { Application.Run(window); return 0; }
            // Render each settings pane and exercise an isolated DPAPI round trip without a network or microphone.
            window.Show();
            foreach (TabPage tab in window.tabs.TabPages) { window.tabs.SelectedTab = tab; Application.DoEvents(); }
            window.url.Text = "http://127.0.0.1:3425/v1";
            window.key.Text = Guid.NewGuid().ToString("N");
            window.main.Text = "model-a"; window.aux.Text = "model-b";
            var profile = window.Draft(false);
            var restored = Profile.Decrypt(profile.Encrypt());
            if (profile.key != restored.key || restored.aux != "model-b" || restored.main != "model-a") return 2;
            window.LoadProfile(restored);
            window.url.Text = "https://other.example/v1";
            try { window.Draft(false); return 3; } catch (ArgumentException) {}
            window.Close();
            return 0;
        }
    }
}
