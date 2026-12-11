import AppKit
import SwiftTerm
import UserNotifications

let shellPath: String = {
    let process = Process(); let output = Pipe()
    process.executableURL = URL(fileURLWithPath: "/bin/zsh")
    process.arguments = ["-lic", "printf '\\nQUICKDEX_PATH=%s\\n' \"$PATH\""]
    process.standardOutput = output; process.standardError = FileHandle.nullDevice
    do {
        try process.run(); let data = output.fileHandleForReading.readDataToEndOfFile(); process.waitUntilExit()
        let text = String(data: data, encoding: .utf8) ?? ""
        if let marker = text.components(separatedBy: "QUICKDEX_PATH=").last, marker != text {
            let line = marker.components(separatedBy: .newlines).first ?? ""
            if !line.isEmpty { return "\(NSHomeDirectory())/.local/bin:" + line }
        }
    } catch { }
    return "\(NSHomeDirectory())/.local/bin:\(NSHomeDirectory())/.npm-global/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
}()
var codexPath: String? = shellPath.split(separator: ":").map { String($0) + "/codex" }.first { FileManager.default.isExecutableFile(atPath: $0) }
let fullAccess = "--dangerously-bypass-approvals-and-sandbox"

final class SessionController: NSViewController, LocalProcessTerminalViewDelegate {
    let terminal = LocalProcessTerminalView(frame: .zero)
    let directory: URL?
    let isResume: Bool
    let isLogin: Bool
    var started = false
    init(directory: URL?, resume: Bool, login: Bool = false) { self.directory = directory; self.isResume = resume; self.isLogin = login; super.init(nibName: nil, bundle: nil) }
    required init?(coder: NSCoder) { fatalError() }
    override func loadView() {
        view = NSView()
        terminal.frame = view.bounds
        terminal.autoresizingMask = [.width, .height]
        terminal.processDelegate = self
        applyDisplaySettings()
        view.addSubview(terminal)
    }
    func applyDisplaySettings() {
        let defaults = UserDefaults.standard
        let theme = defaults.string(forKey: "theme") ?? "어두운 화면"
        let size = defaults.double(forKey: "fontSize") > 0 ? defaults.double(forKey: "fontSize") : 14
        let fontName = defaults.string(forKey: "fontName") ?? "Menlo"
        terminal.font = NSFont(name: fontName, size: size) ?? NSFont.monospacedSystemFont(ofSize: size, weight: .regular)
        if theme == "밝은 화면" {
            terminal.nativeBackgroundColor = NSColor(calibratedWhite: 0.97, alpha: 1)
            terminal.nativeForegroundColor = NSColor(calibratedWhite: 0.12, alpha: 1)
        } else if theme == "민트 화면" {
            terminal.nativeBackgroundColor = NSColor(calibratedRed: 0.02, green: 0.09, blue: 0.10, alpha: 1)
            terminal.nativeForegroundColor = NSColor(calibratedRed: 0.70, green: 0.96, blue: 0.86, alpha: 1)
        } else {
            terminal.nativeBackgroundColor = NSColor(calibratedRed: 0.035, green: 0.045, blue: 0.06, alpha: 1)
            terminal.nativeForegroundColor = NSColor(calibratedWhite: 0.91, alpha: 1)
        }
    }
    override func viewDidAppear() {
        super.viewDidAppear()
        guard !started else { return }; started = true
        guard let codexPath = codexPath else { return }
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = shellPath
        env["TERM"] = "xterm-256color"
        let helper = Bundle.main.executablePath ?? ""
        let notifyData = try? JSONSerialization.data(withJSONObject: [helper, "--notify"], options: [.withoutEscapingSlashes])
        let notify = String(data: notifyData ?? Data(), encoding: .utf8) ?? "[]"
        let args = isLogin ? ["login"] : ["-c", "notify=\(notify)"] + (isResume ? ["resume", "--all", fullAccess] : [fullAccess])
        terminal.startProcess(executable: codexPath, args: args, environment: env.map { "\($0.key)=\($0.value)" }, currentDirectory: directory?.path ?? NSHomeDirectory())
        view.window?.makeFirstResponder(terminal)
    }
    func sizeChanged(source: LocalProcessTerminalView, newCols: Int, newRows: Int) {}
    func setTerminalTitle(source: LocalProcessTerminalView, title: String) {}
    func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}
    func processTerminated(source: TerminalView, exitCode: Int32?) {
        guard isLogin, exitCode == 0 else { return }
        DispatchQueue.main.async {
            guard let delegate = NSApp.delegate as? AppDelegate,
                  let controller = delegate.controllers.first(where: { $0.window === self.view.window }) else { return }
            controller.refreshWorkspaces()
            controller.addResume()
        }
    }
}

final class MainWindow: NSWindowController, NSWindowDelegate {
    let tabs = NSTabView()
    var count = 0
    let workspaces = NSPopUpButton()
    var workspaceIDs: [String] = []
    convenience init(startWithLogin: Bool = false) {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 980, height: 680), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        self.init(window: window)
        window.title = "Quickdex"; window.minSize = NSSize(width: 850, height: 400); window.center(); window.delegate = self
        let container = NSView(); window.contentView = container
        tabs.tabViewType = .topTabsBezelBorder; tabs.translatesAutoresizingMaskIntoConstraints = false; container.addSubview(tabs)
        let add = NSButton(title: "+  기존 세션", target: self, action: #selector(addResume))
        let create = NSButton(title: "+  새 세션", target: self, action: #selector(addNew))
        let close = NSButton(title: "탭 닫기", target: self, action: #selector(closeTab))
        let settings = NSButton(title: "화면 설정", target: self, action: #selector(displaySettings))
        let skillsButton = NSButton(title: "스킬", target: self, action: #selector(openSkills))
        for button in [add, create, close, settings, skillsButton] { button.bezelStyle = .rounded; button.translatesAutoresizingMaskIntoConstraints = false; container.addSubview(button) }
        workspaces.translatesAutoresizingMaskIntoConstraints = false
        workspaces.addItem(withTitle: "작업 공간 확인 중…")
        workspaces.isEnabled = false
        workspaces.target = self; workspaces.action = #selector(changeWorkspace)
        container.addSubview(workspaces)
        NSLayoutConstraint.activate([
            workspaces.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 16), workspaces.centerYAnchor.constraint(equalTo: add.centerYAnchor), workspaces.widthAnchor.constraint(lessThanOrEqualToConstant: 180),
            settings.leadingAnchor.constraint(equalTo: workspaces.trailingAnchor, constant: 8), settings.centerYAnchor.constraint(equalTo: add.centerYAnchor),
            skillsButton.leadingAnchor.constraint(equalTo: settings.trailingAnchor, constant: 8), skillsButton.centerYAnchor.constraint(equalTo: add.centerYAnchor),
            add.topAnchor.constraint(equalTo: container.topAnchor, constant: 8), add.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -12),
            create.centerYAnchor.constraint(equalTo: add.centerYAnchor), create.trailingAnchor.constraint(equalTo: add.leadingAnchor, constant: -8),
            close.centerYAnchor.constraint(equalTo: add.centerYAnchor), close.trailingAnchor.constraint(equalTo: create.leadingAnchor, constant: -8),
            tabs.topAnchor.constraint(equalTo: add.bottomAnchor, constant: 5), tabs.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 8), tabs.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -8), tabs.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -8)
        ])
        if startWithLogin { addTab(directory: nil, resume: false, login: true) } else { addResume() }
        refreshWorkspaces()
    }
    @objc func openSkills() { (NSApp.delegate as? AppDelegate)?.showSkills() }
    @objc func displaySettings() {
        let defaults = UserDefaults.standard
        let alert = NSAlert(); alert.messageText = "화면 설정"; alert.informativeText = "터미널 화면의 색상과 글꼴을 선택하세요."
        alert.addButton(withTitle: "적용"); alert.addButton(withTitle: "취소")
        let stack = NSStackView(); stack.orientation = .vertical; stack.alignment = .leading; stack.spacing = 8
        let themes = NSPopUpButton(); themes.addItems(withTitles: ["어두운 화면", "밝은 화면", "민트 화면"]); themes.selectItem(withTitle: defaults.string(forKey: "theme") ?? "어두운 화면")
        let fonts = NSPopUpButton(); fonts.addItems(withTitles: ["Menlo", "Monaco", "SF Mono"]); fonts.selectItem(withTitle: defaults.string(forKey: "fontName") ?? "Menlo")
        let sizes = NSPopUpButton(); sizes.addItems(withTitles: ["12", "14", "16", "18", "20"]); let currentSize = defaults.integer(forKey: "fontSize"); sizes.selectItem(withTitle: String(currentSize > 0 ? currentSize : 14))
        for view in [NSTextField(labelWithString: "화면 색상"), themes, NSTextField(labelWithString: "글꼴"), fonts, NSTextField(labelWithString: "글자 크기"), sizes] as [NSView] { stack.addArrangedSubview(view) }
        alert.accessoryView = stack
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        defaults.set(themes.titleOfSelectedItem, forKey: "theme"); defaults.set(fonts.titleOfSelectedItem, forKey: "fontName"); defaults.set(Int(sizes.titleOfSelectedItem ?? "14") ?? 14, forKey: "fontSize")
        for controller in (NSApp.delegate as? AppDelegate)?.controllers ?? [] {
            for item in controller.tabs.tabViewItems { (item.viewController as? SessionController)?.applyDisplaySettings() }
        }
    }
    @objc func addResume() { addTab(directory: nil, resume: true) }
    @objc func closeTab() {
        guard let item = tabs.selectedTabViewItem else { return }
        let alert = NSAlert(); alert.messageText = "이 탭을 닫을까요?"; alert.informativeText = "진행 중인 Codex가 종료됩니다."
        alert.addButton(withTitle: "탭 닫기"); alert.addButton(withTitle: "취소")
        if alert.runModal() == .alertFirstButtonReturn { (item.viewController as? SessionController)?.terminal.terminate(); tabs.removeTabViewItem(item); if tabs.numberOfTabViewItems == 0 { addResume() } }
    }
    @objc func addNew() {
        let panel = NSOpenPanel(); panel.title = "작업할 폴더 선택"; panel.prompt = "폴더 선택"
        panel.canChooseFiles = false; panel.canChooseDirectories = true; panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url { addTab(directory: url, resume: false) }
    }
    func addTab(directory: URL?, resume: Bool, login: Bool = false) {
        count += 1
        let item = NSTabViewItem(viewController: SessionController(directory: directory, resume: resume, login: login))
        item.label = login ? "로그인" : (directory?.lastPathComponent ?? "세션 \(count)")
        tabs.addTabViewItem(item); tabs.selectTabViewItem(item)
    }
    func runWorkspaceTool(_ arguments: [String], completion: @escaping ([String: Any]) -> Void) {
        guard let script = Bundle.main.path(forResource: "workspace", ofType: "py") else { completion(["error": "설정 파일을 찾을 수 없습니다."]); return }
        DispatchQueue.global(qos: .userInitiated).async {
            let process = Process(); let pipe = Pipe()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
            process.arguments = [script] + arguments; process.standardOutput = pipe; process.standardError = FileHandle.nullDevice
            var env = ProcessInfo.processInfo.environment; env["PATH"] = shellPath; env["QUICKDEX_CODEX"] = codexPath ?? ""; process.environment = env
            let result: [String: Any]
            do {
                try process.run()
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                result = (try JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? ["error": "응답을 읽을 수 없습니다."]
            } catch { result = ["error": error.localizedDescription] }
            DispatchQueue.main.async { completion(result) }
        }
    }
    func refreshWorkspaces() {
        workspaces.isEnabled = false
        runWorkspaceTool([]) { result in
            self.workspaces.removeAllItems(); self.workspaceIDs.removeAll()
            guard let items = result["items"] as? [[String: Any]], !items.isEmpty else {
                self.workspaces.addItem(withTitle: "작업 공간 확인 불가"); return
            }
            let selected = result["selected"] as? String
            for item in items {
                guard let id = item["id"] as? String else { continue }
                self.workspaceIDs.append(id); self.workspaces.addItem(withTitle: item["name"] as? String ?? "작업 공간")
                if id == selected { self.workspaces.selectItem(at: self.workspaceIDs.count - 1) }
            }
            self.workspaces.isEnabled = self.workspaceIDs.count > 1
        }
    }
    @objc func changeWorkspace() {
        let index = workspaces.indexOfSelectedItem
        guard index >= 0 && index < workspaceIDs.count else { return }
        let target = workspaceIDs[index]
        let alert = NSAlert(); alert.messageText = "작업 공간을 바꿀까요?"
        alert.informativeText = "Codex의 로그인 설정이 바뀝니다. 진행 중인 작업에는 영향을 줄 수 있어요. 전환 후 새 탭에서 시작해 주세요."
        alert.addButton(withTitle: "전환"); alert.addButton(withTitle: "취소")
        guard alert.runModal() == .alertFirstButtonReturn else { refreshWorkspaces(); return }
        workspaces.isEnabled = false
        runWorkspaceTool(["switch", target]) { result in
            if let message = result["error"] as? String {
                let error = NSAlert(); error.messageText = "작업 공간을 바꾸지 못했어요"; error.informativeText = message; error.runModal()
            }
            self.refreshWorkspaces()
        }
    }
    func windowWillClose(_ notification: Notification) {
        for item in tabs.tabViewItems { (item.viewController as? SessionController)?.terminal.terminate() }
        (NSApp.delegate as? AppDelegate)?.controllers.removeAll { $0 === self }
    }
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        let alert = NSAlert(); alert.messageText = "Quickdex 창을 닫을까요?"; alert.informativeText = "열려 있는 Codex가 종료됩니다. 나중에 다시 이어갈 수 있습니다."
        alert.addButton(withTitle: "창 닫기"); alert.addButton(withTitle: "취소")
        return alert.runModal() == .alertFirstButtonReturn
    }
}
final class SkillsWindow: NSWindowController, NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate {
    var skills: [[String: Any]] = []
    var detail: [String: Any] = [:]
    let table = NSTableView()
    let search = NSSearchField()
    let mode = NSSegmentedControl(labels: ["인기순", "OpenAI 공식"], trackingMode: .selectOne, target: nil, action: nil)
    let titleLabel = NSTextField(wrappingLabelWithString: "스킬을 선택해 주세요")
    let meta = NSTextField(wrappingLabelWithString: "설치 수와 GitHub 별을 확인할 수 있어요.")
    let descriptionLabel = NSTextField(wrappingLabelWithString: "왼쪽 목록에서 스킬을 선택하면 어디에 쓰는지 보여드려요.")
    let status = NSTextField(labelWithString: "목록을 불러오는 중…")
    let installButton = NSButton(title: "스킬 설치", target: nil, action: nil)
    let githubButton = NSButton(title: "GitHub에서 보기", target: nil, action: nil)
    let translations: [String: String] = [
        "find-skills": "원하는 작업에 맞는 스킬을 찾아줍니다.",
        "agent-browser": "웹사이트를 열고 살펴보거나 반복 작업을 자동화할 때 사용합니다.",
        "design-mobile-apps": "모바일 앱 화면을 디자인하고 개선할 때 사용합니다.",
        "vercel-react-best-practices": "React와 Next.js 코드를 빠르고 효율적으로 작성하거나 점검합니다.",
        "web-design-guidelines": "웹 화면의 사용성과 접근성을 점검합니다.",
        "frontend-design": "웹사이트와 앱의 화면 디자인을 만들고 개선합니다.",
        "pdf": "PDF 문서를 읽고 만들거나 화면 구성을 점검합니다.",
        "tdd": "테스트를 먼저 작성하며 기능을 개발하도록 돕습니다.",
        "grill-me": "질문을 이어가며 아이디어나 계획을 구체화합니다.",
        "improve-codebase-architecture": "코드의 구조를 살펴보고 개선할 부분을 찾습니다.",
        "handoff": "현재 작업 내용과 다음 할 일을 정리해 이어서 작업하도록 돕습니다.",
        "openai-docs": "OpenAI 제품과 API의 공식 문서를 찾아 개발에 활용합니다."
    ]
    convenience init() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 920, height: 640), styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        self.init(window: window); window.title = "스킬 둘러보기"; window.center(); window.minSize = NSSize(width: 720, height: 470)
        window.appearance = NSAppearance(named: .darkAqua)
        let root = NSView(); root.wantsLayer = true; root.layer?.backgroundColor = NSColor(calibratedRed: 0.055, green: 0.075, blue: 0.095, alpha: 1).cgColor; window.contentView = root
        let heading = NSTextField(labelWithString: "내 작업에 맞는 스킬 찾기")
        heading.font = NSFont.systemFont(ofSize: 24, weight: .bold)
        let subtitle = NSTextField(labelWithString: "많이 쓰는 스킬을 둘러보고, 필요한 기능을 추가하세요.")
        subtitle.textColor = .secondaryLabelColor; subtitle.font = NSFont.systemFont(ofSize: 13)
        search.placeholderString = "스킬이나 GitHub 저장소 검색  ·  예: design, react"; search.delegate = self; search.target = self; search.action = #selector(searchNow)
        mode.selectedSegment = 0; mode.target = self; mode.action = #selector(changeCatalogMode)
        let scroll = NSScrollView(); scroll.hasVerticalScroller = true; scroll.borderType = .noBorder; scroll.drawsBackground = true
        scroll.backgroundColor = NSColor(calibratedRed: 0.085, green: 0.105, blue: 0.13, alpha: 1)
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("skill")); column.width = 390
        table.addTableColumn(column); table.headerView = nil; table.delegate = self; table.dataSource = self; table.rowHeight = 57
        table.backgroundColor = scroll.backgroundColor; table.selectionHighlightStyle = .regular; scroll.documentView = table
        titleLabel.font = NSFont.systemFont(ofSize: 20, weight: .semibold); titleLabel.maximumNumberOfLines = 2
        meta.textColor = NSColor(calibratedRed: 0.36, green: 0.86, blue: 0.71, alpha: 1); meta.font = NSFont.systemFont(ofSize: 12, weight: .medium); meta.maximumNumberOfLines = 3
        descriptionLabel.maximumNumberOfLines = 10; descriptionLabel.font = NSFont.systemFont(ofSize: 14); descriptionLabel.textColor = .secondaryLabelColor
        status.font = NSFont.systemFont(ofSize: 11); status.textColor = .secondaryLabelColor; status.lineBreakMode = .byTruncatingTail
        installButton.target = self; installButton.action = #selector(installSelected); installButton.isEnabled = false; installButton.bezelStyle = .rounded; installButton.contentTintColor = NSColor.systemGreen
        githubButton.target = self; githubButton.action = #selector(openSelected); githubButton.isEnabled = false
        let refresh = NSButton(title: "새로고침", target: self, action: #selector(reload))
        for v in [heading, subtitle, search, mode, scroll, titleLabel, meta, descriptionLabel, status, installButton, githubButton, refresh] as [NSView] { v.translatesAutoresizingMaskIntoConstraints = false; root.addSubview(v) }
        NSLayoutConstraint.activate([
            heading.topAnchor.constraint(equalTo: root.topAnchor, constant: 22), heading.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 24),
            subtitle.leadingAnchor.constraint(equalTo: heading.leadingAnchor), subtitle.topAnchor.constraint(equalTo: heading.bottomAnchor, constant: 5),
            search.topAnchor.constraint(equalTo: subtitle.bottomAnchor, constant: 19), search.leadingAnchor.constraint(equalTo: heading.leadingAnchor), search.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -24),
            mode.topAnchor.constraint(equalTo: search.bottomAnchor, constant: 14), mode.leadingAnchor.constraint(equalTo: heading.leadingAnchor),
            refresh.centerYAnchor.constraint(equalTo: mode.centerYAnchor), refresh.trailingAnchor.constraint(equalTo: search.trailingAnchor),
            scroll.topAnchor.constraint(equalTo: mode.bottomAnchor, constant: 12), scroll.leadingAnchor.constraint(equalTo: heading.leadingAnchor), scroll.bottomAnchor.constraint(equalTo: status.topAnchor, constant: -10), scroll.widthAnchor.constraint(equalTo: root.widthAnchor, multiplier: 0.47),
            titleLabel.leadingAnchor.constraint(equalTo: scroll.trailingAnchor, constant: 24), titleLabel.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -24), titleLabel.topAnchor.constraint(equalTo: scroll.topAnchor, constant: 5),
            meta.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor), meta.trailingAnchor.constraint(equalTo: titleLabel.trailingAnchor), meta.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 12),
            descriptionLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor), descriptionLabel.trailingAnchor.constraint(equalTo: titleLabel.trailingAnchor), descriptionLabel.topAnchor.constraint(equalTo: meta.bottomAnchor, constant: 20),
            installButton.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor), installButton.topAnchor.constraint(equalTo: descriptionLabel.bottomAnchor, constant: 22),
            githubButton.leadingAnchor.constraint(equalTo: installButton.trailingAnchor, constant: 8), githubButton.centerYAnchor.constraint(equalTo: installButton.centerYAnchor),
            status.leadingAnchor.constraint(equalTo: heading.leadingAnchor), status.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -24), status.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -18)
        ])
        reload()
    }
    func run(_ name: String, args: [String], completion: @escaping ([String: Any]) -> Void) {
        guard let script = Bundle.main.resourceURL?.appendingPathComponent(name).path else { completion(["error": "설정 파일을 찾지 못했어요."]); return }
        DispatchQueue.global(qos: .userInitiated).async {
            let process = Process(); let pipe = Pipe(); process.executableURL = URL(fileURLWithPath: "/usr/bin/python3"); process.arguments = [script] + args
            process.standardOutput = pipe; process.standardError = FileHandle.nullDevice
            var env = ProcessInfo.processInfo.environment; env["PATH"] = shellPath; process.environment = env
            let result: [String: Any]
            do { try process.run(); let data = pipe.fileHandleForReading.readDataToEndOfFile(); process.waitUntilExit(); result = (try JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? ["error": "응답을 읽을 수 없어요."] }
            catch { result = ["error": error.localizedDescription] }
            DispatchQueue.main.async { completion(result) }
        }
    }
    @objc func reload() {
        if !search.stringValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { searchNow(); return }
        if mode.selectedSegment == 1 { loadOfficial(); return }
        status.stringValue = "skills.sh 인기 목록을 불러오는 중…"; installButton.isEnabled = false
        run("catalog.py", args: ["popular"]) { result in self.showList(result, label: "인기순 · skills.sh 설치 횟수 기준 · GitHub 스킬") }
    }
    @objc func changeCatalogMode() { search.stringValue = ""; reload() }
    @objc func searchNow() {
        let query = search.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if query.isEmpty { reload(); return }
        guard query.count >= 2 else { status.stringValue = "검색어를 두 글자 이상 입력해 주세요."; return }
        status.stringValue = "GitHub 스킬을 검색하는 중…"; mode.selectedSegment = 0; installButton.isEnabled = false
        run("catalog.py", args: ["search", query]) { result in
            guard self.search.stringValue.trimmingCharacters(in: .whitespacesAndNewlines) == query else { return }
            self.showList(result, label: "검색 결과 · 설치 횟수순 · GitHub 스킬")
        }
    }
    func loadOfficial() {
        status.stringValue = "OpenAI 공식 스킬을 불러오는 중…"; installButton.isEnabled = false
        guard let path = Bundle.main.resourceURL?.appendingPathComponent("SkillTools/list-skills.py").path else { return }
        DispatchQueue.global(qos: .userInitiated).async {
            let p = Process(); let pipe = Pipe(); p.executableURL = URL(fileURLWithPath: "/usr/bin/python3"); p.arguments = [path, "--format", "json"]; p.standardOutput = pipe; p.standardError = FileHandle.nullDevice
            do {
                try p.run(); let data = pipe.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit()
                let raw = (try JSONSerialization.jsonObject(with: data) as? [[String: Any]]) ?? []
                let items = raw.map { ["source":"openai/skills", "skill":$0["name"] as? String ?? "", "name":$0["name"] as? String ?? "", "installed":$0["installed"] as? Bool ?? false] as [String: Any] }
                DispatchQueue.main.async { self.showList(["items":items], label: "OpenAI 공식 추천 · 이름순") }
            } catch { DispatchQueue.main.async { self.status.stringValue = "공식 목록을 불러오지 못했어요." } }
        }
    }
    func showList(_ result: [String: Any], label: String) {
        if let error = result["error"] as? String { status.stringValue = "불러오지 못했어요: " + error; return }
        skills = result["items"] as? [[String: Any]] ?? []; table.reloadData()
        status.stringValue = "\(label) · \(skills.count)개 · 설치 수가 안전성을 보장하지는 않아요"
        if !skills.isEmpty { table.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false) }
        else { titleLabel.stringValue = "검색 결과가 없어요"; meta.stringValue = "다른 검색어를 입력해 보세요."; descriptionLabel.stringValue = ""; githubButton.isEnabled = false }
    }
    func numberOfRows(in tableView: NSTableView) -> Int { skills.count }
    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let item = skills[row]; let view = NSView()
        let name = NSTextField(labelWithString: item["name"] as? String ?? "")
        name.font = NSFont.systemFont(ofSize: 13, weight: .semibold); name.lineBreakMode = .byTruncatingTail
        let source = item["source"] as? String ?? ""; let count = item["installs"] as? Int
        let sub = NSTextField(labelWithString: source + (count.map { "   ·   ↓ " + NumberFormatter.localizedString(from: NSNumber(value:$0), number:.decimal) } ?? ""))
        sub.font = NSFont.systemFont(ofSize: 11); sub.textColor = .secondaryLabelColor; sub.lineBreakMode = .byTruncatingTail
        for label in [name, sub] { label.translatesAutoresizingMaskIntoConstraints = false; view.addSubview(label) }
        NSLayoutConstraint.activate([name.leadingAnchor.constraint(equalTo:view.leadingAnchor,constant:10),name.trailingAnchor.constraint(equalTo:view.trailingAnchor,constant:-8),name.topAnchor.constraint(equalTo:view.topAnchor,constant:7), sub.leadingAnchor.constraint(equalTo:name.leadingAnchor),sub.trailingAnchor.constraint(equalTo:name.trailingAnchor),sub.topAnchor.constraint(equalTo:name.bottomAnchor,constant:4)])
        return view
    }
    func selected() -> [String: Any]? { let i=table.selectedRow; return i >= 0 && i < skills.count ? skills[i] : nil }
    func tableViewSelectionDidChange(_ notification: Notification) {
        guard let item = selected(), let source = item["source"] as? String, let skill = item["skill"] as? String else { return }
        detail = [:]; titleLabel.stringValue = item["name"] as? String ?? skill
        let installs = (item["installs"] as? Int).map { "설치 " + NumberFormatter.localizedString(from:NSNumber(value:$0),number:.decimal) + "회" } ?? "OpenAI 공식 추천"
        meta.stringValue = installs + "\n" + source + "  ·  GitHub 별 확인 중"
        descriptionLabel.stringValue = translations[skill] ?? "스킬 설명과 저장소 정보를 확인하는 중…"
        installButton.isEnabled = false; githubButton.isEnabled = true
        run("catalog.py", args: ["detail", source, skill]) { result in
            guard let current=self.selected(), current["source"] as? String == source, current["skill"] as? String == skill else { return }
            if let error=result["error"] as? String { self.meta.stringValue = installs + "\n" + source; self.descriptionLabel.stringValue = error; return }
            self.detail=result
            let stars=(result["stars"] as? Int).map { NumberFormatter.localizedString(from:NSNumber(value:$0),number:.decimal) } ?? "–"
            self.meta.stringValue = installs + "  ·  ★ " + stars + " (저장소)\n" + source
            let original = (result["description"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? (result["repoDescription"] as? String ?? "상세 보기에서 확인할 수 있어요.")
            self.descriptionLabel.stringValue = self.translations[skill] ?? ("원문 설명\n" + original)
            self.installButton.isEnabled = !(item["installed"] as? Bool ?? false)
            self.installButton.title = (item["installed"] as? Bool ?? false) ? "설치됨" : "스킬 설치"
        }
    }
    @objc func openSelected() {
        guard let item=selected(), let source=item["source"] as? String, let url=URL(string:"https://github.com/"+source) else { return }
        NSWorkspace.shared.open(url)
    }
    @objc func installSelected() {
        guard let item=selected(), let source=item["source"] as? String, let skill=item["skill"] as? String else { return }
        let alert=NSAlert(); alert.messageText="\(skill) 스킬을 설치할까요?"
        alert.informativeText="출처: \(source)\n\n스킬에는 Codex가 따를 지침과 스크립트가 포함될 수 있어요. 설치 수와 별은 안전성을 보장하지 않으니 출처와 내용을 확인해 주세요."
        alert.addButton(withTitle:"설치"); alert.addButton(withTitle:"취소")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        installButton.isEnabled=false; status.stringValue="\(skill) 설치 중…"
        run("catalog.py",args:["install",source,skill]) { result in
            if let error=result["error"] as? String { let alert=NSAlert(); alert.messageText="설치하지 못했어요"; alert.informativeText=error; alert.runModal(); self.installButton.isEnabled=true; self.status.stringValue="설치 실패" }
            else { self.installButton.title="설치됨"; self.status.stringValue="\(skill) 설치 완료 · 새 대화에서 사용할 수 있어요" }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    var controllers: [MainWindow] = []
    var skillsWindow: SkillsWindow?
    func showSkills() { if skillsWindow == nil { skillsWindow = SkillsWindow() }; skillsWindow?.showWindow(nil); skillsWindow?.window?.makeKeyAndOrderFront(nil) }
    func applicationDidFinishLaunching(_ notification: Notification) {
        let notifications = UNUserNotificationCenter.current()
        notifications.delegate = self
        notifications.requestAuthorization(options: [.alert, .sound]) { _, _ in }
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(turnFinished), name: Notification.Name("local.quickdex.turnFinished"), object: nil)
        let main = NSMenu(); let appItem = NSMenuItem(); main.addItem(appItem)
        let appMenu = NSMenu(); appMenu.addItem(withTitle: "Quickdex 종료", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"); appItem.submenu = appMenu
        let fileItem = NSMenuItem(); main.addItem(fileItem); let file = NSMenu(title: "파일"); fileItem.submenu = file
        file.addItem(withTitle: "새 창", action: #selector(newWindow), keyEquivalent: "n")
        file.addItem(withTitle: "기존 세션 탭", action: #selector(newTab), keyEquivalent: "t")
        file.addItem(withTitle: "Codex 계정 로그인", action: #selector(login), keyEquivalent: "")
        let editItem = NSMenuItem(); main.addItem(editItem); let edit = NSMenu(title: "편집"); editItem.submenu = edit
        edit.addItem(withTitle: "복사", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "붙여넣기", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "모두 선택", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        app.mainMenu = main
        NSApp.activate(ignoringOtherApps: true)
        if codexPath == nil { offerInstallation() } else { openAfterCheckingLogin() }

    }
    @objc func turnFinished(_ notification: Notification) {
        let content = UNMutableNotificationContent(); content.title = "Quickdex"; content.body = "Codex의 답변이 완료됐어요."; content.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification, withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) { completionHandler([.banner, .sound]) }
    @objc func newWindow() { showWindow(startWithLogin: false) }
    func showWindow(startWithLogin: Bool) { let controller = MainWindow(startWithLogin: startWithLogin); controllers.append(controller); controller.showWindow(nil); controller.window?.makeKeyAndOrderFront(nil) }
    func openAfterCheckingLogin() {
        guard let binary = codexPath else { offerInstallation(); return }
        DispatchQueue.global(qos: .userInitiated).async {
            let process = Process(); process.executableURL = URL(fileURLWithPath: binary); process.arguments = ["login", "status"]
            var env = ProcessInfo.processInfo.environment; env["PATH"] = shellPath; process.environment = env
            process.standardOutput = FileHandle.nullDevice; process.standardError = FileHandle.nullDevice
            let loggedIn: Bool
            do { try process.run(); process.waitUntilExit(); loggedIn = process.terminationStatus == 0 } catch { loggedIn = false }
            DispatchQueue.main.async {
                if !loggedIn {
                    let alert = NSAlert(); alert.messageText = "Codex 계정에 로그인해 주세요"
                    alert.informativeText = "OpenAI 로그인 창이 열립니다. 로그인은 OpenAI에서 직접 진행해 주세요."
                    alert.addButton(withTitle: "로그인"); alert.addButton(withTitle: "나중에")
                    if alert.runModal() == .alertFirstButtonReturn { self.showWindow(startWithLogin: true); return }
                }
                self.showWindow(startWithLogin: false)
            }
        }
    }
    func offerInstallation() {
        let alert = NSAlert(); alert.messageText = "Codex CLI를 설치할까요?"
        alert.informativeText = "Quickdex에서 OpenAI의 공식 Codex CLI를 다운로드하고 설치합니다. 설치 후 OpenAI 계정으로 로그인해 주세요."
        alert.addButton(withTitle: "설치하기"); alert.addButton(withTitle: "종료")
        guard alert.runModal() == .alertFirstButtonReturn else { NSApp.terminate(nil); return }
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 390, height: 120), styleMask: [.titled], backing: .buffered, defer: false)
        panel.title = "Codex 설치 중"; panel.center()
        let text = NSTextField(labelWithString: "Codex CLI를 설치하고 있어요. 잠시만 기다려 주세요.")
        text.frame = NSRect(x: 22, y: 64, width: 350, height: 24)
        let spinner = NSProgressIndicator(frame: NSRect(x: 22, y: 28, width: 350, height: 16)); spinner.style = .bar; spinner.isIndeterminate = true; spinner.startAnimation(nil)
        panel.contentView?.addSubview(text); panel.contentView?.addSubview(spinner); panel.makeKeyAndOrderFront(nil)
        DispatchQueue.global(qos: .userInitiated).async {
            let temp = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("quickdex-codex-install-\(UUID().uuidString).sh")
            defer { try? FileManager.default.removeItem(at: temp) }
            func run(_ executable: String, _ args: [String], environment: [String: String]? = nil) throws {
                let process = Process(); let output = Pipe(); process.executableURL = URL(fileURLWithPath: executable); process.arguments = args
                process.environment = environment; process.standardOutput = output; process.standardError = output
                try process.run(); let data = output.fileHandleForReading.readDataToEndOfFile(); process.waitUntilExit()
                if process.terminationStatus != 0 {
                    let message = String(data: data.suffix(3000), encoding: .utf8) ?? "설치 프로그램이 종료되었습니다."
                    throw NSError(domain: "QuickdexInstall", code: Int(process.terminationStatus), userInfo: [NSLocalizedDescriptionKey: message])
                }
            }
            do {
                try run("/usr/bin/curl", ["-fsSL", "--connect-timeout", "15", "--max-time", "120", "https://chatgpt.com/codex/install.sh", "-o", temp.path])
                var env = ProcessInfo.processInfo.environment; env["PATH"] = shellPath; env["CODEX_NON_INTERACTIVE"] = "true"; env["CODEX_INSTALL_DIR"] = NSHomeDirectory() + "/.local/bin"
                try run("/bin/sh", [temp.path], environment: env)
                let installed = NSHomeDirectory() + "/.local/bin/codex"
                guard FileManager.default.isExecutableFile(atPath: installed) else { throw NSError(domain: "QuickdexInstall", code: 1, userInfo: [NSLocalizedDescriptionKey: "설치된 Codex를 찾을 수 없습니다."]) }
                DispatchQueue.main.async { panel.orderOut(nil); codexPath = installed; self.openAfterCheckingLogin() }
            } catch {
                let message = error.localizedDescription
                DispatchQueue.main.async {
                    panel.orderOut(nil)
                    let failure = NSAlert(); failure.messageText = "Codex 설치를 완료하지 못했어요"
                    failure.informativeText = "인터넷 연결을 확인한 뒤 다시 시도해 주세요.\n\n" + message
                    failure.addButton(withTitle: "다시 시도"); failure.addButton(withTitle: "종료")
                    if failure.runModal() == .alertFirstButtonReturn { self.offerInstallation() } else { NSApp.terminate(nil) }
                }
            }
        }
    }
    @objc func login() { (controllers.first { $0.window === NSApp.keyWindow } ?? controllers.last)?.addTab(directory: nil, resume: false, login: true) }
    @objc func newTab() { (controllers.first { $0.window === NSApp.keyWindow } ?? controllers.last)?.addResume() }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool { newWindow(); return true }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
if CommandLine.arguments.contains("--notify") {
    DistributedNotificationCenter.default().postNotificationName(Notification.Name("local.quickdex.turnFinished"), object: nil, userInfo: nil, deliverImmediately: true)
    exit(0)
}
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
