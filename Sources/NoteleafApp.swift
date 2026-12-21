import AppKit
import SwiftUI
import Carbon.HIToolbox

extension Notification.Name {
    static let focusTodoInput = Notification.Name("Noteleaf.focusTodoInput")
    static let shortcutChanged = Notification.Name("Noteleaf.shortcutChanged")
}

// MARK: - Model

struct TodoItem: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var text: String
    var isDone: Bool = false
    var createdAt: Date = Date()
    var completedAt: Date?
}

// MARK: - Persistence and 24h expiration

final class TodoStore: ObservableObject {
    @Published private(set) var items: [TodoItem] = []

    private let saveURL: URL
    private let completedLifetime: TimeInterval = 24 * 60 * 60
    private var purgeTimer: Timer?

    init() {
        let directory = Self.resolveDataDirectory()
        saveURL = directory.appendingPathComponent("todos.json")

        load()
        normalizeCompletedDates()
        purgeExpired(animated: false)

        purgeTimer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            self?.purgeExpired(animated: true)
        }
    }

    /// 数据目录解析顺序：
    /// 1. NOTELEAF_DATA_DIR（用于隔离测试）；
    /// 2. Noteleaf 自己的目录；
    /// 3. 首次启动时，从旧版 FnTodo 目录复制 todos.json，但不移动或删除原文件。
    private static func resolveDataDirectory() -> URL {
        let fileManager = FileManager.default

        if let override = ProcessInfo.processInfo.environment["NOTELEAF_DATA_DIR"],
           !override.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let url = URL(fileURLWithPath: override, isDirectory: true)
            try? fileManager.createDirectory(
                at: url,
                withIntermediateDirectories: true
            )
            return url
        }

        let appSupport = fileManager.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        )[0]

        let noteleafDirectory = appSupport.appendingPathComponent("Noteleaf", isDirectory: true)
        let noteleafDataURL = noteleafDirectory.appendingPathComponent("todos.json")
        let legacyDirectory = appSupport.appendingPathComponent("FnTodo", isDirectory: true)
        let legacyDataURL = legacyDirectory.appendingPathComponent("todos.json")

        if !fileManager.fileExists(atPath: noteleafDataURL.path),
           fileManager.fileExists(atPath: legacyDataURL.path) {
            do {
                try fileManager.createDirectory(
                    at: noteleafDirectory,
                    withIntermediateDirectories: true
                )
                try fileManager.copyItem(at: legacyDataURL, to: noteleafDataURL)
                NSLog("Noteleaf: 已从旧版 FnTodo 复制便签数据，原数据保持不变")
            } catch {
                NSLog("Noteleaf: 复制旧版 FnTodo 数据失败：\(error.localizedDescription)")
            }
        }

        try? fileManager.createDirectory(
            at: noteleafDirectory,
            withIntermediateDirectories: true
        )
        return noteleafDirectory
    }

    func add(_ rawText: String) {
        let text = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }

        withAnimation(.easeOut(duration: 0.18)) {
            items.append(TodoItem(text: text))
        }
        save()
    }

    func toggle(_ item: TodoItem) {
        guard let index = items.firstIndex(where: { $0.id == item.id }) else { return }

        withAnimation(.easeInOut(duration: 0.2)) {
            items[index].isDone.toggle()
            items[index].completedAt = items[index].isDone ? Date() : nil
        }
        save()
    }

    func delete(_ item: TodoItem) {
        withAnimation(.easeInOut(duration: 0.22)) {
            items.removeAll { $0.id == item.id }
        }
        save()
    }

    func clearCompleted() {
        withAnimation(.easeInOut(duration: 0.25)) {
            items.removeAll { $0.isDone }
        }
        save()
    }

    private func normalizeCompletedDates() {
        let now = Date()
        var changed = false

        for index in items.indices where items[index].isDone && items[index].completedAt == nil {
            items[index].completedAt = now
            changed = true
        }

        if changed {
            save()
        }
    }

    private func load() {
        guard let data = try? Data(contentsOf: saveURL) else { return }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        if let decoded = try? decoder.decode([TodoItem].self, from: data) {
            items = decoded
        }
    }

    private func save() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted]

        guard let data = try? encoder.encode(items) else { return }
        try? data.write(to: saveURL, options: [.atomic])
    }

    func purgeExpired(animated: Bool) {
        let now = Date()
        let expiredIDs = items
            .filter { item in
                guard item.isDone else { return false }
                let completedDate = item.completedAt ?? item.createdAt
                return completedDate.addingTimeInterval(completedLifetime) <= now
            }
            .map(\.id)

        guard !expiredIDs.isEmpty else { return }

        let remove = { [weak self] in
            self?.items.removeAll { expiredIDs.contains($0.id) }
        }

        if animated {
            withAnimation(.easeInOut(duration: 0.7)) {
                remove()
            }
        } else {
            remove()
        }

        save()
    }
}

// MARK: - SwiftUI interface

struct ContentView: View {
    @ObservedObject var store: TodoStore
    @State private var shortcutText: String
    @State private var draft = ""
    @FocusState private var inputFocused: Bool

    init(store: TodoStore, shortcutText: String) {
        self.store = store
        _shortcutText = State(initialValue: shortcutText)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            titleBar

            HStack(spacing: 8) {
                Image(systemName: "plus")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)

                TextField("输入待办，回车添加", text: $draft)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .onSubmit(addDraft)

                if !trimmedDraft.isEmpty {
                    Button(action: addDraft) {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.system(size: 16))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.green)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(
                Color.primary.opacity(0.07),
                in: RoundedRectangle(cornerRadius: 9, style: .continuous)
            )

            ScrollView(showsIndicators: true) {
                LazyVStack(spacing: 6) {
                    ForEach(store.items) { item in
                        TodoRow(
                            item: item,
                            onToggle: { store.toggle(item) },
                            onDelete: { store.delete(item) }
                        )
                    }
                }
                .padding(.vertical, 2)
            }
            .overlay {
                if store.items.isEmpty {
                    emptyState
                        .allowsHitTesting(false)
                }
            }

            if store.items.contains(where: \.isDone) {
                HStack {
                    Text("已完成事项保留 24 小时后自动消散")
                        .font(.system(size: 9.5))
                        .foregroundStyle(.tertiary)

                    Spacer()

                    Button("立即清除") {
                        store.clearCompleted()
                    }
                    .font(.system(size: 9.5))
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 2)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(
            VisualEffectBlur()
                .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .stroke(Color.primary.opacity(0.12), lineWidth: 1)
        )
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                inputFocused = true
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .focusTodoInput)) { _ in
            inputFocused = true
        }
        .onReceive(NotificationCenter.default.publisher(for: .shortcutChanged)) { notification in
            if let text = notification.object as? String {
                shortcutText = text
            }
        }
    }

    private var trimmedDraft: String {
        draft.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var titleBar: some View {
        HStack(spacing: 7) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 14))
                .foregroundStyle(.green)

            Text("拾笺 Noteleaf")
                .font(.system(size: 13, weight: .semibold))

            Spacer()

            Text("\(shortcutText) 显隐")
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 2)
        .background(WindowDragArea())
    }

    private var emptyState: some View {
        VStack(spacing: 7) {
            Image(systemName: "checkmark.seal")
                .font(.system(size: 28))
                .foregroundStyle(.tertiary)

            Text("还没有待办")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)

            Text("勾选完成后，会在 24 小时后消散")
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func addDraft() {
        store.add(draft)
        draft = ""
        inputFocused = true
    }
}

struct TodoRow: View {
    let item: TodoItem
    let onToggle: () -> Void
    let onDelete: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            Button(action: onToggle) {
                Image(systemName: item.isDone ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 17))
                    .foregroundStyle(item.isDone ? Color.green : Color.secondary)
            }
            .buttonStyle(.plain)
            .help(item.isDone ? "标记为未完成" : "标记为完成")

            Text(item.text)
                .font(.system(size: 13))
                .strikethrough(item.isDone, color: .secondary)
                .foregroundStyle(item.isDone ? .secondary : .primary)
                .opacity(item.isDone ? 0.68 : 1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture(perform: onToggle)
                .help(item.isDone ? "完成后保留 24 小时，随后自动消散" : "点击标记完成")

            Button(action: onDelete) {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.tertiary)
                    .frame(width: 18, height: 18)
                    .background(Color.primary.opacity(0.06), in: Circle())
            }
            .buttonStyle(.plain)
            .help("删除")
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 8)
        .background(
            item.isDone
                ? Color.green.opacity(0.08)
                : Color.primary.opacity(0.045),
            in: RoundedRectangle(cornerRadius: 9, style: .continuous)
        )
        .transition(
            .opacity
                .combined(with: .scale(scale: 0.96))
                .combined(with: .move(edge: .top))
        )
    }
}

struct VisualEffectBlur: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

/// 让顶部区域可以按住拖动无边框感窗口。
struct WindowDragArea: NSViewRepresentable {
    func makeNSView(context: Context) -> DraggableNSView {
        DraggableNSView()
    }

    func updateNSView(_ nsView: DraggableNSView, context: Context) {}

    final class DraggableNSView: NSView {
        override var mouseDownCanMoveWindow: Bool { true }
    }
}

// MARK: - Floating panel

final class FloatingPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

// MARK: - Global hotkey

struct HotkeyShortcut: Equatable {
    let keyCode: UInt32
    let carbonModifiers: UInt32
    let displayName: String

    static let `default` = HotkeyShortcut(
        keyCode: UInt32(kVK_F2),
        carbonModifiers: 0,
        displayName: "F2"
    )

    static let functionKeyCodes: Set<UInt16> = [
        UInt16(kVK_F1), UInt16(kVK_F2), UInt16(kVK_F3), UInt16(kVK_F4),
        UInt16(kVK_F5), UInt16(kVK_F6), UInt16(kVK_F7), UInt16(kVK_F8),
        UInt16(kVK_F9), UInt16(kVK_F10), UInt16(kVK_F11), UInt16(kVK_F12),
        UInt16(kVK_F13), UInt16(kVK_F14), UInt16(kVK_F15)
    ]

    private static let functionKeyNames: [UInt16: String] = [
        UInt16(kVK_F1): "F1", UInt16(kVK_F2): "F2", UInt16(kVK_F3): "F3",
        UInt16(kVK_F4): "F4", UInt16(kVK_F5): "F5", UInt16(kVK_F6): "F6",
        UInt16(kVK_F7): "F7", UInt16(kVK_F8): "F8", UInt16(kVK_F9): "F9",
        UInt16(kVK_F10): "F10", UInt16(kVK_F11): "F11", UInt16(kVK_F12): "F12",
        UInt16(kVK_F13): "F13", UInt16(kVK_F14): "F14", UInt16(kVK_F15): "F15"
    ]

    var menuText: String {
        let symbols = modifierSymbols
        if HotkeyShortcut.functionKeyCodes.contains(UInt16(keyCode)) {
            return "fn + \(symbols)\(displayName)"
        }
        return "\(symbols)\(displayName)"
    }

    private var modifierSymbols: String {
        var result = ""
        if carbonModifiers & UInt32(controlKey) != 0 { result += "⌃" }
        if carbonModifiers & UInt32(optionKey) != 0 { result += "⌥" }
        if carbonModifiers & UInt32(shiftKey) != 0 { result += "⇧" }
        if carbonModifiers & UInt32(cmdKey) != 0 { result += "⌘" }
        return result
    }

    static func carbonModifiers(from flags: NSEvent.ModifierFlags) -> UInt32 {
        var result: UInt32 = 0
        if flags.contains(.command) { result |= UInt32(cmdKey) }
        if flags.contains(.option) { result |= UInt32(optionKey) }
        if flags.contains(.control) { result |= UInt32(controlKey) }
        if flags.contains(.shift) { result |= UInt32(shiftKey) }
        return result
    }

    static func displayName(for event: NSEvent) -> String {
        let code = event.keyCode
        if let name = functionKeyNames[code] {
            return name
        }

        let characters = event.charactersIgnoringModifiers?
            .trimmingCharacters(in: .controlCharacters)
            .uppercased()

        if let characters, !characters.isEmpty {
            return characters
        }
        return "Key\(code)"
    }
}

final class HotKeyManager {
    static let shared = HotKeyManager()

    private var hotKeyRef: EventHotKeyRef?
    private var eventHandlerRef: EventHandlerRef?
    private var action: (() -> Void)?

    @discardableResult
    func register(_ shortcut: HotkeyShortcut, action: @escaping () -> Void) -> OSStatus {
        self.action = action
        installEventHandlerIfNeeded()

        if let hotKeyRef {
            UnregisterEventHotKey(hotKeyRef)
            self.hotKeyRef = nil
        }

        let hotKeyID = EventHotKeyID(
            signature: OSType(0x4E4F5445), // "NOTE"
            id: 1
        )

        let status = RegisterEventHotKey(
            shortcut.keyCode,
            shortcut.carbonModifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )

        if status != noErr {
            NSLog("Noteleaf: 全局快捷键注册失败，错误码 \(status)")
        }
        return status
    }

    private func installEventHandlerIfNeeded() {
        guard eventHandlerRef == nil else { return }

        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        let userData = Unmanaged.passUnretained(self).toOpaque()

        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, _, userData in
                guard let userData else { return noErr }
                let manager = Unmanaged<HotKeyManager>
                    .fromOpaque(userData)
                    .takeUnretainedValue()

                DispatchQueue.main.async {
                    manager.action?()
                }
                return noErr
            },
            1,
            &eventType,
            userData,
            &eventHandlerRef
        )
    }
}

// MARK: - App delegate

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var panel: FloatingPanel?
    private var store = TodoStore()
    private var statusItem: NSStatusItem?
    private var toggleMenuItem: NSMenuItem?
    private var shortcut: HotkeyShortcut = .default

    private let hotkeyKeyCodeKey = "Noteleaf.hotkey.keyCode"
    private let hotkeyModifiersKey = "Noteleaf.hotkey.carbonModifiers"
    private let hotkeyNameKey = "Noteleaf.hotkey.displayName"

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        shortcut = loadShortcut()

        setupPanel()
        setupStatusItem()
        registerCurrentShortcut()
        showPanel()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    @objc func togglePanel() {
        guard let panel else { return }

        if panel.isVisible {
            panel.orderOut(nil)
        } else {
            showPanel()
        }
        updateToggleMenuItem()
    }

    @objc func showPanel() {
        guard let panel else { return }

        ensurePanelIsOnscreen(panel)
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        NotificationCenter.default.post(name: .focusTodoInput, object: nil)
        updateToggleMenuItem()
    }

    private func setupPanel() {
        let width: CGFloat = 320
        let height: CGFloat = 360

        let panel = FloatingPanel(
            contentRect: NSRect(x: 0, y: 0, width: width, height: height),
            styleMask: [
                .titled,
                .fullSizeContentView,
                .resizable,
                .nonactivatingPanel
            ],
            backing: .buffered,
            defer: false
        )

        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isMovable = true
        panel.isMovableByWindowBackground = true
        panel.hidesOnDeactivate = false
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.minSize = NSSize(width: 260, height: 220)

        panel.standardWindowButton(.closeButton)?.isHidden = true
        panel.standardWindowButton(.miniaturizeButton)?.isHidden = true
        panel.standardWindowButton(.zoomButton)?.isHidden = true

        let hostingView = NSHostingView(
            rootView: ContentView(store: store, shortcutText: shortcut.menuText)
        )
        hostingView.autoresizingMask = [.width, .height]
        hostingView.frame = panel.contentView?.bounds
            ?? NSRect(x: 0, y: 0, width: width, height: height)
        panel.contentView = hostingView
        panel.setContentSize(NSSize(width: width, height: height))

        if !panel.setFrameAutosaveName("NoteleafFloatingFrameV1") {
            placeNearTopRight(panel)
        }
        ensurePanelIsOnscreen(panel)

        self.panel = panel
    }

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem?.button?.image = NSImage(
            systemSymbolName: "checkmark.circle",
            accessibilityDescription: "拾笺 Noteleaf"
        )

        let menu = NSMenu()

        let toggleItem = NSMenuItem(
            title: "隐藏拾笺 Noteleaf",
            action: #selector(togglePanel),
            keyEquivalent: ""
        )
        toggleItem.target = self
        menu.addItem(toggleItem)
        toggleMenuItem = toggleItem

        let settingsItem = NSMenuItem(
            title: "设置快捷键…",
            action: #selector(captureHotkey),
            keyEquivalent: ","
        )
        settingsItem.target = self
        menu.addItem(settingsItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(
            title: "退出拾笺 Noteleaf",
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )
        menu.addItem(quitItem)

        statusItem?.menu = menu
    }

    private func updateToggleMenuItem() {
        let visible = panel?.isVisible ?? false
        let actionName = visible ? "隐藏" : "显示"
        toggleMenuItem?.title = "\(actionName)拾笺 Noteleaf（\(shortcut.menuText)）"
    }

    private func registerCurrentShortcut() {
        let status = HotKeyManager.shared.register(shortcut) { [weak self] in
            self?.togglePanel()
        }

        if status != noErr, shortcut != .default {
            shortcut = .default
            saveShortcut()
            _ = HotKeyManager.shared.register(shortcut) { [weak self] in
                self?.togglePanel()
            }
        }

        updateToggleMenuItem()
    }

    private func loadShortcut() -> HotkeyShortcut {
        let defaults = UserDefaults.standard
        guard
            let keyCode = defaults.object(forKey: hotkeyKeyCodeKey) as? NSNumber,
            let modifiers = defaults.object(forKey: hotkeyModifiersKey) as? NSNumber,
            let displayName = defaults.string(forKey: hotkeyNameKey),
            !displayName.isEmpty
        else {
            return .default
        }

        return HotkeyShortcut(
            keyCode: keyCode.uint32Value,
            carbonModifiers: modifiers.uint32Value,
            displayName: displayName
        )
    }

    private func saveShortcut() {
        UserDefaults.standard.set(NSNumber(value: shortcut.keyCode), forKey: hotkeyKeyCodeKey)
        UserDefaults.standard.set(NSNumber(value: shortcut.carbonModifiers), forKey: hotkeyModifiersKey)
        UserDefaults.standard.set(shortcut.displayName, forKey: hotkeyNameKey)
    }

    @objc private func captureHotkey() {
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = "设置显示/隐藏快捷键"
        alert.informativeText = "请按下新的组合键。可直接按 F1–F15，或使用 ⌘/⌥/⌃ 搭配普通键；按 Esc 取消。"

        let cancelButton = alert.addButton(withTitle: "取消")
        cancelButton.keyEquivalent = "\u{1b}"
        alert.addButton(withTitle: "恢复默认 \(HotkeyShortcut.default.displayName)")

        var capturedShortcut: HotkeyShortcut?

        let monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 {
                NSApp.abortModal()
                return nil
            }

            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            let isFunctionKey = HotkeyShortcut.functionKeyCodes.contains(event.keyCode)
            let hasModifier = flags.contains(.command)
                || flags.contains(.option)
                || flags.contains(.control)

            guard isFunctionKey || hasModifier else {
                return event
            }

            capturedShortcut = HotkeyShortcut(
                keyCode: UInt32(event.keyCode),
                carbonModifiers: HotkeyShortcut.carbonModifiers(from: flags),
                displayName: HotkeyShortcut.displayName(for: event)
            )
            NSApp.abortModal()
            return nil
        }

        NSApp.activate(ignoringOtherApps: true)
        let response = alert.runModal()

        if let monitor {
            NSEvent.removeMonitor(monitor)
        }

        if let candidate = capturedShortcut {
            applyShortcut(candidate)
        } else if response == .alertSecondButtonReturn {
            applyShortcut(.default)
        }
    }

    private func applyShortcut(_ candidate: HotkeyShortcut) {
        let previous = shortcut
        let status = HotKeyManager.shared.register(candidate) { [weak self] in
            self?.togglePanel()
        }

        guard status == noErr else {
            _ = HotKeyManager.shared.register(previous) { [weak self] in
                self?.togglePanel()
            }

            let errorAlert = NSAlert()
            errorAlert.alertStyle = .warning
            errorAlert.messageText = "快捷键设置失败"
            errorAlert.informativeText = "该组合可能已被其他应用或系统占用（错误码 \(status)），请换一个组合。"
            errorAlert.addButton(withTitle: "好")
            errorAlert.runModal()
            return
        }

        shortcut = candidate
        saveShortcut()
        updateToggleMenuItem()
        NotificationCenter.default.post(
            name: .shortcutChanged,
            object: candidate.menuText
        )
    }

    private func placeNearTopRight(_ panel: NSPanel) {
        guard let screen = NSScreen.screens.first else { return }

        let visibleFrame = screen.visibleFrame
        let size = panel.frame.size
        let origin = NSPoint(
            x: visibleFrame.maxX - size.width - 24,
            y: visibleFrame.maxY - size.height - 24
        )
        panel.setFrameOrigin(origin)
    }

    private func ensurePanelIsOnscreen(_ panel: NSPanel) {
        guard let screen = NSScreen.screens.first else { return }

        let intersection = panel.frame.intersection(screen.visibleFrame)
        if intersection.width < 100 || intersection.height < 100 {
            placeNearTopRight(panel)
        }
    }
}

@main
enum NoteleafMain {
    static func main() {
        let application = NSApplication.shared
        let delegate = AppDelegate()
        application.delegate = delegate
        application.run()
    }
}
