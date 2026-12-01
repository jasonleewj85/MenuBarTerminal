import SwiftUI
import AppKit
import SwiftTerm
import Carbon

// Swizzle NSStatusBarButton highlight to allow locking native highlight state while panel is visible
extension NSStatusBarButton {
    private static var swizzleOnce: () = {
        let originalMethod = class_getInstanceMethod(NSStatusBarButton.self, #selector(NSStatusBarButton.highlight(_:)))
        let swizzledMethod = class_getInstanceMethod(NSStatusBarButton.self, #selector(NSStatusBarButton.mt_highlight(_:)))
        if let orig = originalMethod, let swiz = swizzledMethod {
            method_exchangeImplementations(orig, swiz)
        }
    }()
    
    static func enableHighlightLocking() {
        _ = swizzleOnce
    }
    
    @objc func mt_highlight(_ flag: Bool) {
        if AppDelegate.isStatusButtonHighlightLocked && !flag {
            return // Prevent AppKit's mouseUp from clearing the native highlight while window is open
        }
        self.mt_highlight(flag)
    }
}

@main
@MainActor
class AppDelegate: NSObject, NSApplicationDelegate {
    static weak var shared: AppDelegate?
    static var isStatusButtonHighlightLocked: Bool = false
    var statusItem: NSStatusItem!
    var panel: ControlCenterPanel!
    let tabManager = TabManager()
    private var eventMonitor: Any?
    private var localEventMonitor: Any?
    private var lastCloseTime: Date = .distantPast
    private var hotKeyRef: EventHotKeyRef?
    
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.run()
    }
    
    func applicationDidFinishLaunching(_ notification: Notification) {
        AppDelegate.shared = self
        setupGlobalHotKey()
        NSStatusBarButton.enableHighlightLocking()
        
        // Standard Edit Menu so system shortcuts (⌘C, ⌘V, ⌘A) are recognized
        let mainMenu = NSMenu()
        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)
        NSApp.mainMenu = mainMenu
        
        let savedIcon = UserDefaults.standard.string(forKey: "selectedMenuBarIcon") ?? "terminal"
        
        // 1. Native Control Center Style Floating Panel (Matches Apple Wi-Fi Popover)
        let panel = ControlCenterPanel(
            contentRect: NSRect(x: 0, y: 0, width: 620, height: 430)
        )
        
        let contentView = ControlCenterTerminalView(tabManager: tabManager, selectedIcon: savedIcon) { [weak self] newIcon in
            self?.updateIcon(newIcon)
        }
        
        let hostingView = NSHostingView(rootView: contentView)
        hostingView.wantsLayer = true
        hostingView.layer?.cornerRadius = 20
        hostingView.layer?.masksToBounds = true
        panel.contentView = hostingView
        self.panel = panel
        
        // 2. Native System Menu Bar Item
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.image = createMenuBarIcon(name: savedIcon)
        }
        
        // 3. Auto-dismiss when clicking outside the panel (global: other apps / desktop)
        eventMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            guard let self = self, self.panel.isVisible else { return }
            
            // If the click is on the menu bar icon itself, ignore here so local monitor handles it
            if let button = self.statusItem.button, let buttonWindow = button.window {
                let mouseLocation = NSEvent.mouseLocation
                var buttonFrame = buttonWindow.frame
                buttonFrame = buttonFrame.insetBy(dx: -4, dy: -4)
                if buttonFrame.contains(mouseLocation) {
                    return
                }
            }
            
            self.closePanel()
        }
        
        // 4. Intercept clicks on status bar button locally to maintain native clicked highlight state
        localEventMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .leftMouseUp, .rightMouseUp]) { [weak self] event in
            guard let self = self, let button = self.statusItem.button else { return event }
            
            if event.window == button.window {
                let pointInButton = button.convert(event.locationInWindow, from: nil)
                if button.bounds.contains(pointInButton) {
                    if event.type == .leftMouseDown || event.type == .rightMouseDown {
                        self.togglePanel()
                    }
                    return nil // Consume both mouse down and mouse up so AppKit does not reset highlight
                }
            }
            return event
        }
    }
    
    @objc func togglePanel() {
        if panel.isVisible {
            closePanel()
        } else {
            openPanel()
        }
    }
    
    func openPanel() {
        guard let button = statusItem.button, let buttonWindow = button.window else { return }
        
        // Prevent rapid accidental reopen if just closed
        if Date().timeIntervalSince(lastCloseTime) < 0.25 {
            return
        }
        
        // Lock Apple's 100% genuine native menu bar selection highlight
        AppDelegate.isStatusButtonHighlightLocked = true
        button.highlight(true)
        
        let buttonRect = button.convert(button.bounds, to: nil)
        let screenRect = buttonWindow.convertToScreen(buttonRect)
        
        let panelWidth: CGFloat = 620
        let panelHeight: CGFloat = 430
        let gapBelowMenuBar: CGFloat = 6
        
        let screenVisibleFrame = button.window?.screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1920, height: 1080)
        
        // Align nicely under the status item, keeping within screen bounds
        var x = screenRect.midX - (panelWidth / 2)
        if x + panelWidth > screenVisibleFrame.maxX - 8 {
            x = screenVisibleFrame.maxX - panelWidth - 8
        }
        if x < screenVisibleFrame.minX + 8 {
            x = screenVisibleFrame.minX + 8
        }
        
        let y = screenRect.minY - panelHeight - gapBelowMenuBar
        
        panel.setFrame(NSRect(x: x, y: y, width: panelWidth, height: panelHeight), display: true)
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        if let tv = tabManager.activeTab?.terminalView {
            panel.makeFirstResponder(tv)
        }
    }
    
    func closePanel() {
        lastCloseTime = Date()
        AppDelegate.isStatusButtonHighlightLocked = false
        statusItem.button?.highlight(false)
        panel.orderOut(nil)
    }
    
    private func createMenuBarIcon(name: String) -> NSImage? {
        let image = NSImage(systemSymbolName: name, accessibilityDescription: "Terminal")
        image?.isTemplate = true
        return image
    }
    
    func updateIcon(_ name: String) {
        UserDefaults.standard.set(name, forKey: "selectedMenuBarIcon")
        if let button = statusItem.button {
            button.image = createMenuBarIcon(name: name)
            if panel.isVisible {
                button.highlight(true)
            }
        }
    }
    
    // Global Quake-style Hotkey: ⌃ + ` (Control + Grave/Tilde)
    private func setupGlobalHotKey() {
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let hotKeyID = EventHotKeyID(signature: OSType(0x4D54484B), id: 1) // "MTHK", 1
        
        InstallEventHandler(
            GetApplicationEventTarget(),
            { (_, _, _) -> OSStatus in
                DispatchQueue.main.async {
                    AppDelegate.shared?.togglePanel()
                }
                return noErr
            },
            1,
            &eventType,
            nil,
            nil
        )
        
        RegisterEventHotKey(
            UInt32(kVK_ANSI_Grave),
            UInt32(controlKey),
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )
    }
}

// Borderless panel matching Apple Control Center / Wi-Fi popover architecture
class ControlCenterPanel: NSPanel {
    init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        level = .popUpMenu
        hasShadow = true
        isOpaque = false
        backgroundColor = .clear
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        isMovableByWindowBackground = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        animationBehavior = .utilityWindow
    }
    
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

struct MenuBarIconOption: Identifiable {
    let id = UUID()
    let name: String
    let symbol: String
}

let availableMenuBarIcons: [MenuBarIconOption] = [
    // Core Terminal & Prompts
    MenuBarIconOption(name: "Terminal Prompt (>_)", symbol: "terminal"),
    MenuBarIconOption(name: "Terminal Solid", symbol: "terminal.fill"),
    MenuBarIconOption(name: "macOS Terminal Screen", symbol: "apple.terminal"),
    MenuBarIconOption(name: "macOS Terminal Solid", symbol: "apple.terminal.fill"),
    MenuBarIconOption(name: "CLI Prompt Box [ > ]", symbol: "greaterthan.square.fill"),
    MenuBarIconOption(name: "Command Prompt (>)", symbol: "greaterthan"),
    
    // Code & Scripting
    MenuBarIconOption(name: "Developer Code (</>)", symbol: "chevron.left.forwardslash.chevron.right"),
    MenuBarIconOption(name: "Curly Braces { }", symbol: "curlybraces"),
    MenuBarIconOption(name: "Code Block { ... }", symbol: "ellipsis.curlybraces"),
    MenuBarIconOption(name: "Braces Badge [ { } ]", symbol: "curlybraces.square.fill"),
    
    // Git & Version Control
    MenuBarIconOption(name: "Git Branch (⌥)", symbol: "arrow.triangle.branch"),
    
    // Docker, Containers & DevOps
    MenuBarIconOption(name: "Docker Container Box", symbol: "shippingbox.fill"),
    MenuBarIconOption(name: "Microservice Cube", symbol: "cube.transparent"),
    MenuBarIconOption(name: "Server Rack", symbol: "server.rack"),
    MenuBarIconOption(name: "Network & SOCKS5", symbol: "network"),
    MenuBarIconOption(name: "Proxy Waves", symbol: "antenna.radiowaves.left.and.right"),
    MenuBarIconOption(name: "Connected Nodes", symbol: "point.3.connected.trianglepath.dotted"),
    MenuBarIconOption(name: "TTY / Serial Cable", symbol: "cable.connector"),
    
    // System, Tools & Hardware
    MenuBarIconOption(name: "Apple Command (⌘)", symbol: "command"),
    MenuBarIconOption(name: "Apple Silicon (CPU)", symbol: "cpu"),
    MenuBarIconOption(name: "Memory / RAM Chip", symbol: "memorychip"),
    MenuBarIconOption(name: "Activity ECG Monitor", symbol: "waveform.path.ecg"),
    MenuBarIconOption(name: "Lightning Fast (⚡︎)", symbol: "bolt.fill"),
    MenuBarIconOption(name: "Security Shield", symbol: "shield.lefthalf.filled"),
    MenuBarIconOption(name: "Build & Compile Hammer", symbol: "hammer.fill"),
    MenuBarIconOption(name: "DevOps Tools", symbol: "wrench.and.screwdriver.fill"),
    MenuBarIconOption(name: "Layered Workspace", symbol: "square.3.layers.3d")
]

enum TabExecutionStatus {
    case idle
    case running
    case success
    case failed
}

// Enhanced LocalProcessTerminalView with text selection highlight, context menu, and keyboard shortcuts
class InteractiveTerminalView: LocalProcessTerminalView {
    override init(frame: NSRect) {
        super.init(frame: frame)
        setupInteractiveBehaviors()
    }
    
    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setupInteractiveBehaviors()
    }
    
    private func setupInteractiveBehaviors() {
        // Vibrant native macOS selection styling
        selectedTextBackgroundColor = NSColor.systemBlue.withAlphaComponent(0.45)
        selectedTextForegroundColor = NSColor.white
    }
    
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        return true
    }
    
    // Native macOS Right-Click Context Menu
    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = NSMenu(title: "Terminal Context Menu")
        menu.autoenablesItems = false
        
        let hasSelection = self.selectionActive
        let selectedText = self.getSelection()?.trimmingCharacters(in: .whitespacesAndNewlines)
        
        // 1. Copy (⌘C)
        let copyItem = NSMenuItem(title: "Copy", action: #selector(copyAction), keyEquivalent: "c")
        copyItem.target = self
        copyItem.isEnabled = hasSelection
        menu.addItem(copyItem)
        
        // 2. Paste (⌘V)
        let pasteItem = NSMenuItem(title: "Paste", action: #selector(pasteAction), keyEquivalent: "v")
        pasteItem.target = self
        let canPaste = NSPasteboard.general.string(forType: .string) != nil
        pasteItem.isEnabled = canPaste
        menu.addItem(pasteItem)
        
        // 3. Select All (⌘A)
        let selectAllItem = NSMenuItem(title: "Select All", action: #selector(selectAllAction), keyEquivalent: "a")
        selectAllItem.target = self
        menu.addItem(selectAllItem)
        
        menu.addItem(NSMenuItem.separator())
        
        // 4. Search Google (if text is selected)
        if let text = selectedText, !text.isEmpty {
            let displaySnippet = text.count > 25 ? "\(text.prefix(25))…" : text
            let searchItem = NSMenuItem(title: "Search Google for \"\(displaySnippet)\"", action: #selector(searchGoogleAction), keyEquivalent: "")
            searchItem.target = self
            menu.addItem(searchItem)
            menu.addItem(NSMenuItem.separator())
        }
        
        // 5. Clear Screen (⌘K)
        let clearItem = NSMenuItem(title: "Clear Screen", action: #selector(clearAction), keyEquivalent: "k")
        clearItem.target = self
        menu.addItem(clearItem)
        
        return menu
    }
    
    @objc func copyAction() {
        self.copy(self)
    }
    
    @objc func pasteAction() {
        self.paste(self)
    }
    
    @objc func selectAllAction() {
        self.selectAll(self)
    }
    
    @objc func clearAction() {
        self.send(txt: "\u{0C}") // Ctrl+L clears terminal screen
    }
    
    @objc func searchGoogleAction() {
        guard let text = self.getSelection()?.trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty,
              let encoded = text.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://www.google.com/search?q=\(encoded)") else { return }
        NSWorkspace.shared.open(url)
    }
}

// Model for an individual terminal tab
@MainActor
class TerminalTabItem: NSObject, Identifiable, ObservableObject, LocalProcessTerminalViewDelegate {
    let id = UUID()
    @Published var title: String
    @Published var status: TabExecutionStatus = .idle {
        didSet {
            onStatusChange?()
        }
    }
    @Published var isTerminated: Bool = false
    var onStatusChange: (() -> Void)?
    let terminalView: InteractiveTerminalView
    
    init(title: String) {
        self.title = title
        let tv = InteractiveTerminalView(frame: .zero)
        self.terminalView = tv
        super.init()
        
        tv.processDelegate = self
        
        // Native Terminal Styling
        tv.font = NSFont.monospacedSystemFont(ofSize: 12.5, weight: .regular)
        tv.nativeBackgroundColor = NSColor(calibratedRed: 0.08, green: 0.09, blue: 0.11, alpha: 0.98)
        tv.nativeForegroundColor = NSColor(calibratedRed: 0.94, green: 0.95, blue: 0.97, alpha: 1.0)
        tv.selectedTextBackgroundColor = NSColor.systemBlue.withAlphaComponent(0.45)
        tv.selectedTextForegroundColor = NSColor.white
        tv.caretColor = NSColor.systemTeal
        tv.layer?.cornerRadius = 14
        tv.layer?.masksToBounds = true
        
        let homeDir = NSHomeDirectory()
        
        // Setup isolated ZDOTDIR hooks to catch real-time command exit codes
        let zdotdir = "\(homeDir)/.miniterminal/zsh"
        let fm = FileManager.default
        try? fm.createDirectory(atPath: zdotdir, withIntermediateDirectories: true)
        
        let zshenv = "[ -f \"$HOME/.zshenv\" ] && source \"$HOME/.zshenv\"\n"
        let zprofile = "[ -f \"$HOME/.zprofile\" ] && source \"$HOME/.zprofile\"\n"
        let zshrc = """
        [ -f "$HOME/.zshrc" ] && source "$HOME/.zshrc"
        autoload -Uz add-zsh-hook 2>/dev/null
        __mt_preexec() {
            print -n "\\e]0;STATUS:RUNNING:$1\\a"
        }
        __mt_precmd() {
            local code=$?
            if [ $code -eq 0 ]; then
                print -n "\\e]0;STATUS:SUCCESS\\a"
            else
                print -n "\\e]0;STATUS:FAILED:$code\\a"
            fi
        }
        add-zsh-hook preexec __mt_preexec 2>/dev/null
        add-zsh-hook precmd __mt_precmd 2>/dev/null
        """
        let zlogin = "[ -f \"$HOME/.zlogin\" ] && source \"$HOME/.zlogin\"\n"
        
        try? zshenv.write(toFile: "\(zdotdir)/.zshenv", atomically: true, encoding: .utf8)
        try? zprofile.write(toFile: "\(zdotdir)/.zprofile", atomically: true, encoding: .utf8)
        try? zshrc.write(toFile: "\(zdotdir)/.zshrc", atomically: true, encoding: .utf8)
        try? zlogin.write(toFile: "\(zdotdir)/.zlogin", atomically: true, encoding: .utf8)
        
        // Environment preparation with all developer paths
        var envDict = ProcessInfo.processInfo.environment
        let extraPaths = [
            "/opt/homebrew/bin",
            "/opt/homebrew/sbin",
            "/usr/local/bin",
            "/usr/local/sbin",
            "\(homeDir)/.docker/bin",
            "\(homeDir)/bin",
            "\(homeDir)/.local/bin",
            "/usr/bin",
            "/bin",
            "/usr/sbin",
            "/sbin"
        ]
        let currentPath = envDict["PATH"] ?? ""
        envDict["PATH"] = extraPaths.joined(separator: ":") + ":" + currentPath
        envDict["TERM"] = "xterm-256color"
        envDict["ZDOTDIR"] = zdotdir
        
        let envArray = envDict.map { "\($0.key)=\($0.value)" }
        
        // Start full interactive zsh login shell
        tv.startProcess(
            executable: "/bin/zsh",
            args: ["--login"],
            environment: envArray,
            execName: "-zsh",
            currentDirectory: homeDir
        )
    }
    
    // MARK: - LocalProcessTerminalViewDelegate
    func sizeChanged(source: LocalProcessTerminalView, newCols: Int, newRows: Int) {}
    
    func setTerminalTitle(source: LocalProcessTerminalView, title: String) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            if title.contains("STATUS:RUNNING:") {
                self.status = .running
            } else if title.contains("STATUS:SUCCESS") {
                self.status = .success
            } else if title.contains("STATUS:FAILED:") {
                self.status = .failed
            }
        }
    }
    
    func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}
    
    func processTerminated(source: TerminalView, exitCode: Int32?) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.isTerminated = true
            if let code = exitCode, code == 0 {
                self.status = .success
            } else {
                self.status = .failed
            }
        }
    }
    
    func sendCommand(_ cmd: String) {
        let commandWithNewline = cmd.hasSuffix("\n") ? cmd : cmd + "\n"
        let bytes = Array(commandWithNewline.utf8)[...]
        terminalView.send(source: terminalView, data: bytes)
    }
    
    func terminate() {
        terminalView.terminate()
        isTerminated = true
    }
}

// Tab Manager with automatic sequential reindexing and aggregated status
@MainActor
class TabManager: ObservableObject {
    @Published var tabs: [TerminalTabItem] = []
    @Published var activeTabId: UUID = UUID()
    var onOverallStatusChange: ((TabExecutionStatus) -> Void)?
    
    init() {
        let firstTab = TerminalTabItem(title: "Tab 1")
        setupTab(firstTab)
        tabs = [firstTab]
        activeTabId = firstTab.id
    }
    
    var overallStatus: TabExecutionStatus {
        if tabs.contains(where: { $0.status == .failed }) {
            return .failed
        } else if tabs.contains(where: { $0.status == .running }) {
            return .running
        } else if tabs.contains(where: { $0.status == .success }) {
            return .success
        } else {
            return .idle
        }
    }
    
    private func setupTab(_ tab: TerminalTabItem) {
        tab.onStatusChange = { [weak self] in
            guard let self = self else { return }
            self.onOverallStatusChange?(self.overallStatus)
        }
    }
    
    var activeTab: TerminalTabItem? {
        tabs.first(where: { $0.id == activeTabId }) ?? tabs.first
    }
    
    func addNewTab() {
        let newTab = TerminalTabItem(title: "Tab \(tabs.count + 1)")
        setupTab(newTab)
        tabs.append(newTab)
        activeTabId = newTab.id
        reindexTabs()
        onOverallStatusChange?(overallStatus)
    }
    
    func closeTab(_ tab: TerminalTabItem) {
        guard tabs.count > 1 else { return }
        tab.terminate()
        if let idx = tabs.firstIndex(where: { $0.id == tab.id }) {
            tabs.remove(at: idx)
            if activeTabId == tab.id {
                activeTabId = tabs[max(0, idx - 1)].id
            }
        }
        reindexTabs()
        onOverallStatusChange?(overallStatus)
    }
    
    private func reindexTabs() {
        for (index, tab) in tabs.enumerated() {
            tab.title = "Tab \(index + 1)"
        }
    }
}

// MARK: - Customizable Quick Actions
struct CustomQuickAction: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var title: String
    var command: String
    var icon: String = "terminal"
    var isDefault: Bool = false
}

@MainActor
class QuickActionManager: ObservableObject {
    @Published var actions: [CustomQuickAction] = []
    private let storageKey = "customQuickActions_v1"
    
    init() {
        loadActions()
    }
    
    func loadActions() {
        if let data = UserDefaults.standard.data(forKey: storageKey),
           let decoded = try? JSONDecoder().decode([CustomQuickAction].self, from: data),
           !decoded.isEmpty {
            self.actions = decoded.filter { $0.title != "Run vpn.sh" && $0.command != "vpn.sh" }
            saveActions()
        } else {
            // Initial default actions
            self.actions = [
                CustomQuickAction(title: "Check SOCKS5", command: "curl -x socks5h://127.0.0.1:1080 -s ifconfig.me", icon: "antenna.radiowaves.left.and.right", isDefault: false),
                CustomQuickAction(title: "Docker PS", command: "docker ps", icon: "shippingbox.fill", isDefault: false),
                CustomQuickAction(title: "My IP", command: "curl -s ifconfig.me", icon: "globe.asia.australia.fill", isDefault: false),
                CustomQuickAction(title: "Flush DNS", command: "sudo dscacheutil -flushcache; sudo killall -HUP mDNSResponder; echo 'DNS Flushed'", icon: "arrow.clockwise", isDefault: false),
                CustomQuickAction(title: "Clear", command: "clear", icon: "trash", isDefault: false)
            ]
            saveActions()
        }
    }
    
    func saveActions() {
        if let encoded = try? JSONEncoder().encode(actions) {
            UserDefaults.standard.set(encoded, forKey: storageKey)
        }
    }
    
    func addAction(title: String, command: String, icon: String = "terminal") {
        let newAction = CustomQuickAction(title: title, command: command, icon: icon, isDefault: false)
        actions.append(newAction)
        saveActions()
    }
    
    func removeAction(id: UUID) {
        actions.removeAll { $0.id == id }
        saveActions()
    }
    
    func resetToDefaults() {
        UserDefaults.standard.removeObject(forKey: storageKey)
        loadActions()
    }
}

// MARK: - 1-Click Port Killer Inspector
struct ListeningPortInfo: Identifiable, Equatable {
    var id: String { "\(pid)-\(port)" }
    let command: String
    let pid: Int32
    let user: String
    let port: Int
    let rawAddress: String
}

@MainActor
class PortInspectorManager: ObservableObject {
    @Published var ports: [ListeningPortInfo] = []
    @Published var isLoading: Bool = false
    @Published var statusMessage: String?
    
    func scanPorts() {
        isLoading = true
        statusMessage = nil
        DispatchQueue.global(qos: .userInitiated).async {
            let task = Process()
            task.executableURL = URL(fileURLWithPath: "/usr/sbin/lsof")
            task.arguments = ["-iTCP", "-sTCP:LISTEN", "-n", "-P"]
            
            let pipe = Pipe()
            task.standardOutput = pipe
            task.standardError = Pipe()
            
            do {
                try task.run()
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                task.waitUntilExit()
                
                guard let output = String(data: data, encoding: .utf8) else {
                    DispatchQueue.main.async { self.isLoading = false }
                    return
                }
                
                var results: [ListeningPortInfo] = []
                var seen = Set<String>()
                
                for line in output.components(separatedBy: .newlines) {
                    guard line.contains("(LISTEN)") else { continue }
                    let parts = line.split(whereSeparator: { $0.isWhitespace }).map(String.init)
                    guard parts.count >= 9 else { continue }
                    let command = parts[0]
                    guard let pid = Int32(parts[1]) else { continue }
                    let user = parts[2]
                    
                    if let listenIdx = parts.firstIndex(of: "(LISTEN)"), listenIdx > 0 {
                        let addr = parts[listenIdx - 1]
                        if let colon = addr.lastIndex(of: ":") {
                            let portStr = String(addr[addr.index(after: colon)...])
                            if let port = Int(portStr) {
                                let key = "\(pid)-\(port)"
                                if !seen.contains(key) {
                                    seen.insert(key)
                                    results.append(ListeningPortInfo(
                                        command: command,
                                        pid: pid,
                                        user: user,
                                        port: port,
                                        rawAddress: addr
                                    ))
                                }
                            }
                        }
                    }
                }
                
                results.sort { $0.port < $1.port }
                
                DispatchQueue.main.async {
                    self.ports = results
                    self.isLoading = false
                }
            } catch {
                DispatchQueue.main.async {
                    self.isLoading = false
                    self.statusMessage = "Scan error"
                }
            }
        }
    }
    
    func killProcess(pid: Int32, port: Int) {
        kill(pid, SIGKILL)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            self.scanPorts()
        }
    }
    
    func killPortDirectly(port: Int) {
        DispatchQueue.global(qos: .userInitiated).async {
            let task = Process()
            task.executableURL = URL(fileURLWithPath: "/bin/sh")
            task.arguments = ["-c", "/usr/sbin/lsof -ti :\(port) | xargs kill -9 2>/dev/null || true"]
            try? task.run()
            task.waitUntilExit()
            
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                self.scanPorts()
            }
        }
    }
}

// Native Apple Control Center Content View (Exact 20pt Squircle Geometry)
struct ControlCenterTerminalView: View {
    @ObservedObject var tabManager: TabManager
    @StateObject private var actionManager = QuickActionManager()
    @StateObject private var portManager = PortInspectorManager()
    
    @State var selectedIcon: String
    let onIconChange: (String) -> Void
    @State private var showIconPicker: Bool = false
    @State private var showPortInspector: Bool = false
    @State private var showAddActionPopover: Bool = false
    
    @State private var newActionTitle: String = ""
    @State private var newActionCommand: String = ""
    
    var body: some View {
        VStack(spacing: 8) {
            // Header Bar: Title, Tabs, Port Inspector, Icon Picker & Quit
            HStack(alignment: .center, spacing: 8) {
                HStack(spacing: 5) {
                    Text("Terminal")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(.primary)
                    
                    Text("⌃~")
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .foregroundColor(.secondary.opacity(0.85))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(Color(nsColor: .controlBackgroundColor).opacity(0.6))
                        .clipShape(Capsule())
                        .help("Global Quake Hotkey: Press ⌃ + ` anywhere to toggle MiniTerminal")
                }
                
                Spacer()
                
                // Segmented Tab Switcher
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 3) {
                        ForEach(tabManager.tabs) { tab in
                            ModernTabPill(
                                tab: tab,
                                isSelected: tab.id == tabManager.activeTabId,
                                canClose: tabManager.tabs.count > 1,
                                onSelect: { tabManager.activeTabId = tab.id },
                                onClose: { tabManager.closeTab(tab) }
                            )
                        }
                        
                        Button(action: { tabManager.addNewTab() }) {
                            Image(systemName: "plus")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundColor(.secondary)
                                .frame(width: 22, height: 22)
                                .background(Color(nsColor: .controlBackgroundColor).opacity(0.6))
                                .clipShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .help("New Tab")
                    }
                    .padding(3)
                    .background(Color(nsColor: .controlBackgroundColor).opacity(0.5))
                    .clipShape(Capsule())
                }
                
                // Right Accessory Controls: [ 🔌 Ports ] [ Icon  ⌄ ] [ Power ]
                HStack(spacing: 6) {
                    // 1-Click Port Killer Inspector Button: [ 🔌 Ports ]
                    Button {
                        showPortInspector.toggle()
                        if showPortInspector {
                            portManager.scanPorts()
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "bolt.horizontal.circle.fill")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(.teal)
                            Text("Ports")
                                .font(.system(size: 11, weight: .medium))
                        }
                        .foregroundColor(.primary.opacity(0.85))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 4)
                        .background(Color(nsColor: .controlBackgroundColor).opacity(0.7))
                        .clipShape(Capsule())
                        .overlay(
                            Capsule()
                                .stroke(Color(nsColor: .separatorColor).opacity(0.3), lineWidth: 0.5)
                        )
                    }
                    .buttonStyle(.plain)
                    .help("Inspect and kill active listening ports")
                    .popover(isPresented: $showPortInspector, arrowEdge: .bottom) {
                        PortInspectorPopoverView(manager: portManager)
                    }
                    
                    // Visible Dropdown Capsule Button: [ Icon  ⌄ ]
                    Button {
                        showIconPicker.toggle()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: selectedIcon)
                                .font(.system(size: 13, weight: .semibold))
                            Image(systemName: "chevron.down")
                                .font(.system(size: 8, weight: .bold))
                        }
                        .foregroundColor(.primary.opacity(0.85))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color(nsColor: .controlBackgroundColor).opacity(0.7))
                        .clipShape(Capsule())
                        .overlay(
                            Capsule()
                                .stroke(Color(nsColor: .separatorColor).opacity(0.3), lineWidth: 0.5)
                        )
                    }
                    .buttonStyle(.plain)
                    .help("Change Menu Bar Icon")
                    .popover(isPresented: $showIconPicker, arrowEdge: .bottom) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Menu Bar Icon Style")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(.secondary)
                                .padding(.horizontal, 10)
                                .padding(.top, 8)
                                .padding(.bottom, 2)
                            
                            ScrollView {
                                VStack(alignment: .leading, spacing: 3) {
                                    ForEach(availableMenuBarIcons) { item in
                                        Button {
                                            selectedIcon = item.symbol
                                            onIconChange(item.symbol)
                                            showIconPicker = false
                                        } label: {
                                            HStack(spacing: 8) {
                                                Image(systemName: item.symbol)
                                                    .font(.system(size: 13, weight: .medium))
                                                    .frame(width: 22)
                                                Text(item.name)
                                                    .font(.system(size: 12))
                                                Spacer()
                                                if selectedIcon == item.symbol {
                                                    Image(systemName: "checkmark")
                                                        .font(.system(size: 10, weight: .bold))
                                                        .foregroundColor(.teal)
                                                }
                                            }
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 5)
                                            .background(selectedIcon == item.symbol ? Color.accentColor.opacity(0.15) : Color.clear)
                                            .cornerRadius(6)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                                .padding(.horizontal, 6)
                                .padding(.bottom, 6)
                            }
                        }
                        .frame(width: 245, height: 340)
                    }
                    
                    // Native Quit button
                    Button(action: {
                        for tab in tabManager.tabs { tab.terminate() }
                        NSApplication.shared.terminate(nil)
                    }) {
                        Image(systemName: "power")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(.secondary)
                            .frame(width: 22, height: 22)
                            .background(Color(nsColor: .controlBackgroundColor).opacity(0.6))
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .help("Quit Terminal")
                }
            }
            .padding(.horizontal, 2)
            .padding(.top, 2)
            
            Divider()
                .opacity(0.6)
            
            // Customizable Quick Action Pills Row
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(actionManager.actions) { action in
                        ActionChipView(action: action, onRun: {
                            tabManager.activeTab?.sendCommand(action.command)
                        }, onDelete: {
                            actionManager.removeAction(id: action.id)
                        })
                    }
                    
                    // Add Custom Action Button: [ + Add ]
                    Button {
                        newActionTitle = ""
                        newActionCommand = ""
                        showAddActionPopover.toggle()
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "plus")
                                .font(.system(size: 9, weight: .bold))
                            Text("Add")
                                .font(.system(size: 10, weight: .medium))
                        }
                        .foregroundColor(.primary.opacity(0.85))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.accentColor.opacity(0.15))
                        .clipShape(Capsule())
                        .overlay(
                            Capsule()
                                .stroke(Color.accentColor.opacity(0.35), lineWidth: 0.5)
                        )
                    }
                    .buttonStyle(.plain)
                    .help("Add Custom One-Liner Command")
                    .popover(isPresented: $showAddActionPopover, arrowEdge: .bottom) {
                        AddActionPopoverView(
                            title: $newActionTitle,
                            command: $newActionCommand,
                            onAdd: { t, c in
                                actionManager.addAction(title: t, command: c)
                                showAddActionPopover = false
                            },
                            onCancel: {
                                showAddActionPopover = false
                            }
                        )
                    }
                }
                .padding(.vertical, 1)
            }
            
            // Terminal Viewport with Native Card Frame (14pt continuous squircle)
            if let activeTab = tabManager.activeTab {
                SwiftTermRepresentable(terminalView: activeTab.terminalView)
                    .id(activeTab.id)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .stroke(Color(nsColor: .separatorColor).opacity(0.3), lineWidth: 0.5)
                            .allowsHitTesting(false)
                    )
            }
        }
        .padding(14)
        .frame(width: 620, height: 430)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(.ultraThinMaterial)
        )
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(Color(nsColor: .separatorColor).opacity(0.35), lineWidth: 0.5)
        )
    }
}

// Modern Tab Pill (Showing Green/Red Status Badge)
struct ModernTabPill: View {
    @ObservedObject var tab: TerminalTabItem
    let isSelected: Bool
    let canClose: Bool
    let onSelect: () -> Void
    let onClose: () -> Void
    
    private var statusDotColor: SwiftUI.Color {
        switch tab.status {
        case .success:
            return SwiftUI.Color(red: 0.16, green: 0.79, blue: 0.38)
        case .failed:
            return SwiftUI.Color(red: 1.0, green: 0.36, blue: 0.34)
        case .running:
            return SwiftUI.Color.cyan
        case .idle:
            return SwiftUI.Color(red: 0.16, green: 0.79, blue: 0.38).opacity(0.7)
        }
    }
    
    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(statusDotColor)
                .frame(width: 7, height: 7)
            
            Text(tab.title)
                .font(.system(size: 11, weight: isSelected ? .semibold : .regular))
                .foregroundColor(isSelected ? .primary : .secondary)
            
            if canClose {
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundColor(isSelected ? .secondary : .gray)
                        .padding(2)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(
            Capsule()
                .fill(isSelected ? Color.white.opacity(0.18) : Color.clear)
        )
        .overlay(
            Capsule()
                .stroke(isSelected ? Color.white.opacity(0.2) : Color.clear, lineWidth: 0.5)
        )
        .contentShape(Rectangle())
        .onTapGesture {
            onSelect()
        }
    }
}

// Action Chip View (with context menu for delete / run)
struct ActionChipView: View {
    let action: CustomQuickAction
    let onRun: () -> Void
    let onDelete: () -> Void
    
    var body: some View {
        Button(action: onRun) {
            HStack(spacing: 4) {
                Image(systemName: action.icon)
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundColor(.teal)
                
                Text(action.title)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(.primary.opacity(0.88))
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Color(nsColor: .controlBackgroundColor).opacity(0.6))
            .clipShape(Capsule())
            .overlay(
                Capsule()
                    .stroke(Color(nsColor: .separatorColor).opacity(0.2), lineWidth: 0.5)
            )
        }
        .buttonStyle(.plain)
        .help("Click to run '\(action.command)' • Right click for options")
        .contextMenu {
            Button("Run '\(action.title)'") {
                onRun()
            }
            Divider()
            Button("Delete Action") {
                onDelete()
            }
        }
    }
}

// Port Inspector Popover View (1-Click Port Killer)
struct PortInspectorPopoverView: View {
    @ObservedObject var manager: PortInspectorManager
    @State private var manualPortText: String = ""
    
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Header
            HStack {
                HStack(spacing: 5) {
                    Image(systemName: "bolt.horizontal.circle.fill")
                        .foregroundColor(.teal)
                    Text("Port Inspector")
                        .font(.system(size: 12, weight: .bold))
                }
                
                Spacer()
                
                Button {
                    manager.scanPorts()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
                .help("Rescan listening ports")
            }
            .padding(.horizontal, 10)
            .padding(.top, 10)
            
            // Manual Kill Field: [ Port: 3000 ] [ Kill ]
            HStack(spacing: 6) {
                TextField("Port (e.g. 3000)", text: $manualPortText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11, design: .monospaced))
                    .padding(5)
                    .background(Color(nsColor: .controlBackgroundColor).opacity(0.6))
                    .cornerRadius(6)
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .stroke(Color(nsColor: .separatorColor).opacity(0.3), lineWidth: 0.5)
                    )
                
                Button {
                    if let p = Int(manualPortText.trimmingCharacters(in: .whitespaces)) {
                        manager.killPortDirectly(port: p)
                        manualPortText = ""
                    }
                } label: {
                    Text("Kill")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.red.opacity(0.85))
                        .cornerRadius(6)
                }
                .buttonStyle(.plain)
                .disabled(manualPortText.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(.horizontal, 10)
            
            Divider()
                .opacity(0.4)
            
            // List of Listening Ports
            if manager.isLoading && manager.ports.isEmpty {
                VStack(spacing: 6) {
                    Spacer()
                    ProgressView()
                        .scaleEffect(0.8)
                    Text("Scanning listening ports…")
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if manager.ports.isEmpty {
                VStack(spacing: 4) {
                    Spacer()
                    Text("No listening TCP ports found")
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(spacing: 4) {
                        ForEach(manager.ports) { item in
                            HStack(spacing: 6) {
                                Text(":\(item.port)")
                                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                                    .foregroundColor(.teal)
                                    .frame(width: 48, alignment: .leading)
                                
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(item.command)
                                        .font(.system(size: 11, weight: .medium))
                                        .foregroundColor(.primary)
                                        .lineLimit(1)
                                    Text("PID \(item.pid) • \(item.user)")
                                        .font(.system(size: 9))
                                        .foregroundColor(.secondary)
                                }
                                
                                Spacer()
                                
                                Button {
                                    manager.killProcess(pid: item.pid, port: item.port)
                                } label: {
                                    Text("Kill")
                                        .font(.system(size: 9, weight: .bold))
                                        .foregroundColor(.red)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 3)
                                        .background(Color.red.opacity(0.12))
                                        .clipShape(Capsule())
                                        .overlay(
                                            Capsule()
                                                .stroke(Color.red.opacity(0.35), lineWidth: 0.5)
                                        )
                                }
                                .buttonStyle(.plain)
                                .help("Kill process \(item.command) (PID \(item.pid))")
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color(nsColor: .controlBackgroundColor).opacity(0.45))
                            .cornerRadius(6)
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.bottom, 8)
                }
            }
        }
        .frame(width: 260, height: 280)
    }
}

// Add Custom Quick Action Popover View
struct AddActionPopoverView: View {
    @Binding var title: String
    @Binding var command: String
    let onAdd: (String, String) -> Void
    let onCancel: () -> Void
    
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Add Quick Action")
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(.primary)
            
            VStack(alignment: .leading, spacing: 3) {
                Text("Label")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(.secondary)
                TextField("e.g. npm start", text: $title)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11))
            }
            
            VStack(alignment: .leading, spacing: 3) {
                Text("Command")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(.secondary)
                TextField("e.g. npm run dev", text: $command)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11, design: .monospaced))
            }
            
            HStack {
                Button("Cancel") {
                    onCancel()
                }
                .buttonStyle(.plain)
                .font(.system(size: 11))
                .foregroundColor(.secondary)
                
                Spacer()
                
                Button {
                    let t = title.trimmingCharacters(in: .whitespaces)
                    let c = command.trimmingCharacters(in: .whitespaces)
                    if !t.isEmpty && !c.isEmpty {
                        onAdd(t, c)
                    }
                } label: {
                    Text("Add Action")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Color.accentColor)
                        .cornerRadius(6)
                }
                .buttonStyle(.plain)
                .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty || command.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(12)
        .frame(width: 240)
    }
}

// Container NSView to safely host and swap terminal views without reinitializing them
class TerminalContainerNSView: NSView {
    private var currentTerminalView: InteractiveTerminalView?
    
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor(calibratedRed: 0.08, green: 0.09, blue: 0.11, alpha: 0.98).cgColor
        layer?.cornerRadius = 14
        layer?.masksToBounds = true
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        return true
    }
    
    override func mouseDown(with event: NSEvent) {
        currentTerminalView?.mouseDown(with: event)
    }
    
    override func rightMouseDown(with event: NSEvent) {
        currentTerminalView?.rightMouseDown(with: event)
    }
    
    func setTerminalView(_ newView: InteractiveTerminalView) {
        if currentTerminalView === newView {
            DispatchQueue.main.async {
                newView.window?.makeFirstResponder(newView)
            }
            return
        }
        
        currentTerminalView?.removeFromSuperview()
        currentTerminalView = newView
        
        newView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(newView)
        
        // 6pt inner margin so top-left prompt ~ % is never clipped by rounded corners
        NSLayoutConstraint.activate([
            newView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            newView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            newView.topAnchor.constraint(equalTo: topAnchor, constant: 6),
            newView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -6)
        ])
        
        DispatchQueue.main.async {
            newView.window?.makeFirstResponder(newView)
        }
    }
}

// SwiftUI wrapper for SwiftTerm's InteractiveTerminalView
struct SwiftTermRepresentable: NSViewRepresentable {
    let terminalView: InteractiveTerminalView
    
    func makeNSView(context: Context) -> TerminalContainerNSView {
        let container = TerminalContainerNSView()
        container.setTerminalView(terminalView)
        return container
    }
    
    func updateNSView(_ container: TerminalContainerNSView, context: Context) {
        container.setTerminalView(terminalView)
    }
}
