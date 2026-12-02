import AppKit
import UniformTypeIdentifiers

private let ink = NSColor(calibratedRed: 21/255, green: 35/255, blue: 45/255, alpha: 1)
private let mint = NSColor(calibratedRed: 99/255, green: 215/255, blue: 193/255, alpha: 1)
private let muted = NSColor(calibratedRed: 145/255, green: 168/255, blue: 170/255, alpha: 1)
private let defaultFadeDuration = 4.0
private let minFadeDuration = 0.1
private let sliderMinDuration = 0.5
private let sliderMaxDuration = 10.0

func formatDuration(_ seconds: Double) -> String {
    let rounded = (seconds * 100).rounded() / 100
    if rounded.rounded() == rounded {
        return String(format: "%.0f", rounded)
    }
    if (rounded * 10).rounded() == rounded * 10 {
        return String(format: "%.1f", rounded)
    }
    return String(format: "%.2f", rounded)
}

func parseDuration(_ text: String) -> Double? {
    let normalized = text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")
    guard !normalized.isEmpty, let value = Double(normalized), value.isFinite else { return nil }
    return (value * 100).rounded() / 100
}

func parseUpdateProgressLine(_ line: String) -> (percent: Int?, message: String)? {
    let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
    if trimmed.hasPrefix("[Обновление] ") {
        return (nil, String(trimmed.dropFirst("[Обновление] ".count)))
    }
    let prefix = "[Обновление "
    guard trimmed.hasPrefix(prefix), let close = trimmed.range(of: "%]") else { return nil }
    let pctStr = String(trimmed[trimmed.index(trimmed.startIndex, offsetBy: prefix.count)..<close.lowerBound])
    guard let pct = Int(pctStr), pct >= 0, pct <= 100 else { return nil }
    let msg = trimmed[close.upperBound...].trimmingCharacters(in: .whitespaces)
    return (pct, msg)
}

func selectedDirectory(_ urls: [URL]) -> URL? {
    guard urls.count == 1, let url = urls.first, url.isFileURL else { return nil }
    var isDirectory: ObjCBool = false
    guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), isDirectory.boolValue else { return nil }
    return url.standardizedFileURL
}

func droppedDirectory(_ info: NSDraggingInfo) -> URL? {
    let urls = info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
    return selectedDirectory(urls)
}

final class DropView: NSView {
    var accept: ((URL) -> Void)?
    var canDrop: (() -> Bool)?
    var hover: ((Bool) -> Void)?
    override init(frame: NSRect) {
        super.init(frame: frame)
        registerForDraggedTypes([.fileURL])
        wantsLayer = true
        layer?.backgroundColor = ink.cgColor
    }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        let valid = canDrop?() == true && droppedDirectory(sender) != nil
        hover?(valid)
        return valid ? .copy : []
    }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { draggingEntered(sender) }
    override func draggingExited(_ sender: NSDraggingInfo?) { hover?(false) }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        hover?(false)
        guard canDrop?() == true, let folder = droppedDirectory(sender) else { return false }
        accept?(folder)
        return true
    }
}

final class FolderBox: NSComboBox {
    var accept: ((URL) -> Void)?
    var canDrop: (() -> Bool)?
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        canDrop?() == true && droppedDirectory(sender) != nil ? .copy : []
    }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { draggingEntered(sender) }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard canDrop?() == true, let folder = droppedDirectory(sender) else { return false }
        accept?(folder)
        return true
    }
}

final class FolderDropZone: NSView {
    private let icon = NSWorkspace.shared.icon(for: .folder)
    var highlighted = false { didSet { if highlighted != oldValue { refresh() } } }
    var selected = false { didSet { if selected != oldValue { refresh() } } }

    private var message: String {
        if highlighted { return "Отпустите, чтобы выбрать" }
        return selected ? "Папка выбрана" : "Перетащите папку сюда"
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        refresh()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:)") }

    private func refresh() {
        setAccessibilityLabel(message)
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let outline = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 14, yRadius: 14)
        let fill = highlighted
            ? NSColor(calibratedRed: 35/255, green: 71/255, blue: 72/255, alpha: 1)
            : NSColor(calibratedRed: 25/255, green: 45/255, blue: 55/255, alpha: 1)
        fill.setFill()
        outline.fill()
        (highlighted || selected ? mint : muted).setStroke()
        outline.lineWidth = highlighted ? 2 : 1
        if !highlighted && !selected { outline.setLineDash([5, 4], count: 2, phase: 0) }
        outline.stroke()

        icon.draw(in: NSRect(x: bounds.midX - 63, y: bounds.midY - 51, width: 126, height: 126))
        let title = message as NSString
        let style: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 19, weight: .semibold),
            .foregroundColor: highlighted || selected ? mint : NSColor.white
        ]
        title.draw(at: NSPoint(x: bounds.midX - title.size(withAttributes: style).width / 2, y: bounds.midY - 78), withAttributes: style)
    }
}

final class BrandView: NSView {
    private let sprite: NSImage?
    private var tracking: NSTrackingArea?
    private var timer: Timer?
    private var start: TimeInterval = 0
    private var frameIndex = 0
    init(frame: NSRect, resource: URL?) {
        sprite = resource.flatMap { NSImage(contentsOf: $0) }
        super.init(frame: frame)
        if let sprite { sprite.size = NSSize(width: 2880, height: 1521) }
        setAccessibilityLabel("by IG")
    }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        tracking = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self)
        if let tracking { addTrackingArea(tracking) }
    }
    override func mouseEntered(with event: NSEvent) {
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion, sprite != nil else { return }
        reset()
        start = ProcessInfo.processInfo.systemUptime
        let timer = Timer(timeInterval: 1/60, repeats: true) { [weak self] _ in
            guard let self else { return }
            let elapsed = ProcessInfo.processInfo.systemUptime - self.start
            if elapsed >= 3.5 { self.reset(); return }
            self.frameIndex = min(104, Int(elapsed * 30))
            self.needsDisplay = true
        }
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
    }
    override func mouseExited(with event: NSEvent) { reset() }
    private func reset() { timer?.invalidate(); timer = nil; frameIndex = 0; needsDisplay = true }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { reset() }
    }
    override func draw(_ dirtyRect: NSRect) {
        ("by" as NSString).draw(at: NSPoint(x: 0, y: 24), withAttributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: muted])
        guard let sprite else { return }
        let height = 48.0 * 169 / 192
        let source = NSRect(x: (frameIndex % 15) * 192, y: (8 - frameIndex / 15) * 169, width: 192, height: 169)
        sprite.draw(in: NSRect(x: 22, y: (62-height)/2, width: 48, height: height), from: source, operation: .sourceOver, fraction: 1, respectFlipped: false, hints: [.interpolation: NSImageInterpolation.high.rawValue])
    }
    deinit { timer?.invalidate() }
}

func userFacingError(_ message: String) -> String {
    if message.contains("operation not permitted") || message.contains("permission denied") {
        return "Нет доступа к папке. Выберите её через «Обзор…» и повторите."
    }
    return message
}

struct EngineResult: Decodable {
    let output: String
    let done: Int
    let failed: Int
    let error: String
}

struct UpdateStatus: Decodable {
    let current: String
    let latest: String
    let available: Bool
    let notes: String
    let error: String
    let target: String
}

extension UpdateStatus {
    private enum CodingKeys: String, CodingKey { case current, latest, available, notes, error, target }
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        current = try values.decodeIfPresent(String.self, forKey: .current) ?? ""
        latest = try values.decodeIfPresent(String.self, forKey: .latest) ?? ""
        available = try values.decodeIfPresent(Bool.self, forKey: .available) ?? false
        notes = try values.decodeIfPresent(String.self, forKey: .notes) ?? ""
        error = try values.decodeIfPresent(String.self, forKey: .error) ?? ""
        target = try values.decodeIfPresent(String.self, forKey: .target) ?? ""
    }
}

struct UpdateInstallResult: Decodable {
    let target: String
    let error: String
}

func versionBanner(_ update: UpdateStatus, fallback: String) -> String {
    let current = update.current.isEmpty ? fallback : update.current
    if update.available { return "Версия \(current) · Доступно обновление \(update.latest)" }
    if !update.target.isEmpty { return "Версия \(current) · Обновление готово к запуску" }
    if !update.error.isEmpty { return "Версия \(current) · Не удалось проверить обновления" }
    return "Версия \(current) · Установлена последняя версия"
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSComboBoxDelegate {
    private var window: NSWindow!
    private let folders = FolderBox(frame: NSRect(x: 28, y: 174, width: 486, height: 28))
    private let dropZone = FolderDropZone(frame: NSRect(x: 28, y: 218, width: 604, height: 222))
    private let scroll = NSScrollView(frame: NSRect(x: 28, y: 218, width: 604, height: 222))
    private var browse: NSButton!
    private var durationSlider: NSSlider!
    private var durationField: NSTextField!
    private var resetDurationButton: NSButton!
    private var noteLabel: NSTextField!
    private var durationSeconds: Double = defaultFadeDuration
    private var start: NSButton!
    private var stop: NSButton!
    private var reveal: NSButton!
    private var anotherFolder: NSButton!
    private var status: NSTextField!
    private var versionLabel: NSTextField!
    private var updateBanner: NSView!
    private var updateButton: NSButton!
    private var updateCard: NSView!
    private var updateCardTitle: NSTextField!
    private var updateCardStage: NSTextField!
    private var updateProgress: NSProgressIndicator!
    private var cancelUpdateButton: NSButton!
    private var wasShowingLogBeforeUpdate = false
    private var updateTimer: Timer?
    private var checkProcess: Process?
    private let checkCleanup = DispatchGroup()
    private var updateProcess: Process?
    private var updateAvailable = false
    private var latestVersion = ""
    private var updateNotes = ""
    private var cachedTarget = ""
    private var openingUpdate = false
    private var currentVersion: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.3.0" }
    private let log = NSTextView()
    private var logBytes = Data()
    private var process: Process?
    private var output: URL?
    private var quitAfterStop = false
    private var pendingFolder: URL?
    private var busy: Bool { process != nil || updateProcess != nil || openingUpdate }
    private var historyURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("LenaDJ/SCurve/folders.json")
    }
    private var durationURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("LenaDJ/SCurve/duration.json")
    }
    func applicationDidFinishLaunching(_ notification: Notification) {
        durationSeconds = loadSavedDuration()
        buildWindow()
        refreshHistory()
        applyDurationUI(syncTextField: true)
        if let index = CommandLine.arguments.firstIndex(of: "--folder"), index + 1 < CommandLine.arguments.count,
           let folder = selectedDirectory([URL(fileURLWithPath: CommandLine.arguments[index + 1])]) { pendingFolder = folder }
        if let folder = pendingFolder { setFolder(folder); pendingFolder = nil }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        checkForUpdates(atLaunch: true)
        let timer = Timer(timeInterval: 60 * 60, repeats: true) { [weak self] _ in
            self?.checkForUpdates()
        }
        RunLoop.main.add(timer, forMode: .common)
        updateTimer = timer
    }
    private func label(_ text: String, _ frame: NSRect, size: CGFloat = 13, color: NSColor = .white, bold: Bool = false) -> NSTextField {
        let field = NSTextField(labelWithString: text)
        field.frame = frame
        field.font = bold ? .boldSystemFont(ofSize: size) : .systemFont(ofSize: size)
        field.textColor = color
        window.contentView?.addSubview(field)
        return field
    }
    private func button(_ title: String, _ frame: NSRect, _ action: Selector) -> NSButton {
        let button = NSButton(title: title, target: self, action: action)
        button.frame = frame
        button.bezelStyle = .rounded
        window.contentView?.addSubview(button)
        return button
    }
    private func buildWindow() {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 660, height: 556), styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
        window.title = "S-кривая · \(formatDuration(durationSeconds)) сек"
        window.delegate = self
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .darkAqua)
        let root = DropView(frame: NSRect(x: 0, y: 0, width: 660, height: 556))
        root.canDrop = { [weak self] in self?.busy == false }
        root.accept = { [weak self] in self?.setFolder($0) }
        root.hover = { [weak self] active in self?.dropZone.highlighted = active }
        window.contentView = root
        updateBanner = NSView(frame: NSRect(x: 20, y: 506, width: 620, height: 38))
        updateBanner.wantsLayer = true
        updateBanner.layer?.cornerRadius = 8
        updateBanner.layer?.backgroundColor = mint.withAlphaComponent(0.08).cgColor
        updateBanner.layer?.borderColor = mint.withAlphaComponent(0.35).cgColor
        updateBanner.layer?.borderWidth = 1
        updateBanner.isHidden = true
        root.addSubview(updateBanner)
        versionLabel = label("Версия \(currentVersion) · Проверяем обновления…", NSRect(x: 28, y: 514, width: 450, height: 24), size: 12, color: muted)
        versionLabel.lineBreakMode = .byTruncatingTail
        updateButton = button("Обновить", NSRect(x: 490, y: 510, width: 142, height: 30), #selector(installUpdate))
        updateButton.isHidden = true
        updateButton.isEnabled = false
        _ = label("Плавное начало музыки", NSRect(x: 28, y: 451, width: 604, height: 36), size: 26, bold: true)
        root.addSubview(dropZone)
        folders.numberOfVisibleItems = 6
        folders.isEditable = true
        folders.completes = false
        folders.delegate = self
        folders.registerForDraggedTypes([.fileURL])
        folders.setAccessibilityLabel("Папка с музыкой")
        folders.canDrop = { [weak self] in self?.busy == false }
        folders.accept = { [weak self] in self?.setFolder($0) }
        root.addSubview(folders)
        browse = button("Обзор…", NSRect(x: 526, y: 172, width: 106, height: 32), #selector(chooseFolder))
        _ = label("Длительность", NSRect(x: 28, y: 138, width: 98, height: 20))
        durationSlider = NSSlider(value: defaultFadeDuration, minValue: sliderMinDuration, maxValue: sliderMaxDuration, target: self, action: #selector(durationSliderChanged))
        durationSlider.frame = NSRect(x: 130, y: 136, width: 254, height: 24)
        durationSlider.isContinuous = true
        durationSlider.setAccessibilityLabel("Длительность S-кривой")
        root.addSubview(durationSlider)
        durationField = NSTextField(frame: NSRect(x: 394, y: 136, width: 62, height: 24))
        durationField.alignment = .center
        durationField.font = .monospacedDigitSystemFont(ofSize: 13, weight: .medium)
        durationField.delegate = self
        durationField.setAccessibilityLabel("Длительность в секундах")
        durationField.toolTip = "Можно ввести любое значение от 0.1 сек"
        root.addSubview(durationField)
        _ = label("сек", NSRect(x: 462, y: 138, width: 30, height: 20), color: muted)
        resetDurationButton = button("По умолчанию", NSRect(x: 500, y: 132, width: 132, height: 30), #selector(resetDuration))
        resetDurationButton.toolTip = "Сбросить на 4 сек (по умолчанию)"
        noteLabel = label("", NSRect(x: 28, y: 105, width: 604, height: 24), color: muted)
        status = label("", NSRect(x: 28, y: 80, width: 604, height: 22))
        status.lineBreakMode = .byTruncatingMiddle
        scroll.isHidden = true
        scroll.setAccessibilityLabel("Журнал обработки")
        scroll.hasVerticalScroller = true
        scroll.borderType = .noBorder
        scroll.wantsLayer = true
        scroll.layer?.cornerRadius = 8
        log.frame = NSRect(origin: .zero, size: scroll.contentSize)
        log.minSize = NSSize(width: 0, height: scroll.contentSize.height)
        log.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        log.isEditable = false
        log.isSelectable = true
        log.isRichText = false
        log.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        log.textColor = NSColor(calibratedWhite: 0.88, alpha: 1)
        log.backgroundColor = NSColor(calibratedWhite: 0.06, alpha: 1)
        log.textContainerInset = NSSize(width: 10, height: 10)
        log.autoresizingMask = [.width]
        log.isVerticallyResizable = true
        log.isHorizontallyResizable = false
        log.textContainer?.widthTracksTextView = true
        scroll.documentView = log
        root.addSubview(scroll)
        buildUpdateCard(in: root)
        let brand = BrandView(frame: NSRect(x: 28, y: 22, width: 112, height: 62), resource: Bundle.main.url(forResource: "brand", withExtension: "png"))
        root.addSubview(brand)
        anotherFolder = button("Другая папка", NSRect(x: 148, y: 38, width: 136, height: 32), #selector(showFolderSelection))
        anotherFolder.isHidden = true
        reveal = button("Результаты", NSRect(x: 288, y: 38, width: 104, height: 32), #selector(showOutput))
        reveal.isEnabled = false
        stop = button("Остановить", NSRect(x: 396, y: 38, width: 110, height: 32), #selector(stopProcessing))
        stop.isEnabled = false
        start = button("Обработать", NSRect(x: 510, y: 38, width: 122, height: 32), #selector(startProcessing))
        start.contentTintColor = mint
        start.keyEquivalent = "\r"
        window.center()
        let menu = NSMenu()
        let appItem = NSMenuItem()
        menu.addItem(appItem)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Завершить S-кривую", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        let editItem = NSMenuItem(title: "Правка", action: nil, keyEquivalent: "")
        menu.addItem(editItem)
        let editMenu = NSMenu(title: "Правка")
        editMenu.addItem(withTitle: "Копировать", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Вставить", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Выделить всё", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = editMenu
        NSApp.mainMenu = menu
    }
    private func buildUpdateCard(in root: NSView) {
        updateCard = NSView(frame: NSRect(x: 28, y: 218, width: 604, height: 222))
        updateCard.wantsLayer = true
        updateCard.layer?.cornerRadius = 14
        updateCard.layer?.backgroundColor = NSColor(calibratedRed: 25/255, green: 45/255, blue: 55/255, alpha: 1).cgColor
        updateCard.layer?.borderColor = mint.withAlphaComponent(0.55).cgColor
        updateCard.layer?.borderWidth = 1.5
        updateCard.isHidden = true

        updateCardTitle = NSTextField(labelWithString: "Обновление программы")
        updateCardTitle.frame = NSRect(x: 24, y: 178, width: 556, height: 26)
        updateCardTitle.alignment = .center
        updateCardTitle.font = .boldSystemFont(ofSize: 18)
        updateCardTitle.textColor = .white
        updateCard.addSubview(updateCardTitle)

        updateCardStage = NSTextField(labelWithString: "Подготавливаем загрузку…")
        updateCardStage.frame = NSRect(x: 24, y: 148, width: 556, height: 22)
        updateCardStage.alignment = .center
        updateCardStage.font = .systemFont(ofSize: 13, weight: .medium)
        updateCardStage.textColor = mint
        updateCardStage.lineBreakMode = .byTruncatingTail
        updateCard.addSubview(updateCardStage)

        updateProgress = NSProgressIndicator(frame: NSRect(x: 52, y: 120, width: 500, height: 18))
        updateProgress.style = .bar
        updateProgress.minValue = 0
        updateProgress.maxValue = 100
        updateProgress.isIndeterminate = true
        updateCard.addSubview(updateProgress)

        let amber = NSColor(calibratedRed: 239/255, green: 189/255, blue: 75/255, alpha: 1)
        let warnBox = NSView(frame: NSRect(x: 36, y: 54, width: 532, height: 54))
        warnBox.wantsLayer = true
        warnBox.layer?.cornerRadius = 8
        warnBox.layer?.backgroundColor = amber.withAlphaComponent(0.10).cgColor
        warnBox.layer?.borderColor = amber.withAlphaComponent(0.45).cgColor
        warnBox.layer?.borderWidth = 1
        updateCard.addSubview(warnBox)

        let warnLabel = NSTextField(wrappingLabelWithString: "Не закрывайте окно и не отключайте интернет — после проверки программа перезапустится автоматически. При отмене или обрыве текущая версия останется рабочей.")
        warnLabel.frame = NSRect(x: 12, y: 6, width: 508, height: 42)
        warnLabel.font = .systemFont(ofSize: 11.5)
        warnLabel.textColor = NSColor(calibratedRed: 247/255, green: 216/255, blue: 139/255, alpha: 1)
        warnLabel.alignment = .center
        warnBox.addSubview(warnLabel)

        cancelUpdateButton = NSButton(title: "Отменить обновление", target: self, action: #selector(stopProcessing))
        cancelUpdateButton.frame = NSRect(x: 212, y: 14, width: 180, height: 30)
        cancelUpdateButton.bezelStyle = .rounded
        updateCard.addSubview(cancelUpdateButton)

        root.addSubview(updateCard)
    }
    private func showUpdateCard(stage: String, canCancel: Bool) {
        if updateCard.isHidden {
            wasShowingLogBeforeUpdate = !scroll.isHidden
        }
        dropZone.isHidden = true
        scroll.isHidden = true
        updateCard.isHidden = false
        updateCardTitle.stringValue = latestVersion.isEmpty ? "Обновление программы" : "Обновление до версии \(latestVersion)"
        updateCardStage.stringValue = stage
        updateProgress.isIndeterminate = true
        updateProgress.doubleValue = 0
        updateProgress.startAnimation(nil)
        cancelUpdateButton.isEnabled = canCancel
    }
    private func updateCardProgress(percent: Int?, stage: String) {
        if let percent {
            if updateProgress.isIndeterminate {
                updateProgress.stopAnimation(nil)
                updateProgress.isIndeterminate = false
            }
            updateProgress.doubleValue = Double(percent)
        }
        if !stage.isEmpty {
            updateCardStage.stringValue = percent != nil && !stage.contains("%") ? "\(stage) (\(percent!)%)" : stage
            status.stringValue = stage
        }
    }
    private func hideUpdateCard() {
        updateProgress.stopAnimation(nil)
        updateCard.isHidden = true
        scroll.isHidden = !wasShowingLogBeforeUpdate
        dropZone.isHidden = wasShowingLogBeforeUpdate
    }
    private func refreshHistory() {
        let prior = folders.stringValue
        let history = (try? Data(contentsOf: historyURL)).flatMap { try? JSONDecoder().decode([String].self, from: $0) } ?? []
        folders.removeAllItems()
        folders.addItems(withObjectValues: Array(history.prefix(6)))
        folders.stringValue = prior.isEmpty ? (history.first ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Music").path) : prior
    }
    private func loadSavedDuration() -> Double {
        guard let data = try? Data(contentsOf: durationURL),
              let value = try? JSONDecoder().decode(Double.self, from: data),
              value.isFinite, value >= minFadeDuration else {
            return defaultFadeDuration
        }
        return (value * 100).rounded() / 100
    }
    private func saveDuration(_ value: Double) {
        let dir = durationURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode((value * 100).rounded() / 100) {
            try? data.write(to: durationURL, options: .atomic)
        }
    }
    private func applyDurationUI(syncTextField: Bool) {
        let formatted = formatDuration(durationSeconds)
        durationSlider.doubleValue = min(max(durationSeconds, sliderMinDuration), sliderMaxDuration)
        if syncTextField {
            durationField.stringValue = formatted
        }
        window.title = "S-кривая · \(formatted) сек"
        noteLabel.stringValue = "Только треки этой папки. Результаты — в «S-кривая \(formatted) сек»."
        resetDurationButton.isEnabled = !busy && abs(durationSeconds - defaultFadeDuration) > 0.001
    }
    @objc private func durationSliderChanged() {
        guard !busy else { return }
        let snapped = (durationSlider.doubleValue * 2).rounded() / 2
        durationSeconds = max(sliderMinDuration, snapped)
        applyDurationUI(syncTextField: true)
        saveDuration(durationSeconds)
    }
    @objc private func resetDuration() {
        guard !busy else { return }
        durationSeconds = defaultFadeDuration
        applyDurationUI(syncTextField: true)
        saveDuration(durationSeconds)
    }
    @discardableResult
    private func commitDurationField(reportError: Bool) -> Bool {
        guard let parsed = parseDuration(durationField.stringValue), parsed >= minFadeDuration else {
            if reportError {
                status.stringValue = "Длительность должна быть не меньше \(formatDuration(minFadeDuration)) сек."
            }
            applyDurationUI(syncTextField: true)
            return false
        }
        durationSeconds = parsed
        applyDurationUI(syncTextField: true)
        saveDuration(durationSeconds)
        return true
    }
    func controlTextDidChange(_ notification: Notification) {
        if let field = notification.object as? NSTextField, field === durationField {
            if let parsed = parseDuration(durationField.stringValue), parsed >= minFadeDuration {
                durationSeconds = parsed
                applyDurationUI(syncTextField: false)
                saveDuration(durationSeconds)
            }
            return
        }
        dropZone.selected = false
        if !dropZone.isHidden { status.stringValue = "" }
    }
    func controlTextDidEndEditing(_ notification: Notification) {
        if let field = notification.object as? NSTextField, field === durationField {
            commitDurationField(reportError: true)
        }
    }
    func comboBoxSelectionDidChange(_ notification: Notification) {
        let path = folders.objectValueOfSelectedItem as? String ?? ""
        dropZone.selected = !path.isEmpty && selectedDirectory([URL(fileURLWithPath: path)]) != nil
        if !dropZone.isHidden { status.stringValue = "" }
    }
    private func setFolder(_ url: URL) {
        guard !busy else { return }
        showFolderSelection()
        folders.stringValue = url.path
        dropZone.selected = true
        status?.stringValue = "Папка выбрана. Нажмите «Обработать»."
    }
    @objc private func showFolderSelection() {
        guard !busy else { return }
        dropZone.highlighted = false
        dropZone.selected = false
        dropZone.isHidden = false
        scroll.isHidden = true
        anotherFolder.isHidden = true
        status.stringValue = ""
    }
    @objc private func chooseFolder() {
        guard !busy else { return }
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Выбрать"
        panel.directoryURL = selectedDirectory([URL(fileURLWithPath: folders.stringValue)])
        panel.beginSheetModal(for: window) { [weak self] response in
            if response == .OK, let folder = selectedDirectory(panel.urls) { self?.setFolder(folder) }
        }
    }
    @objc private func startProcessing() {
        guard !busy else { return }
        guard commitDurationField(reportError: true) else { return }
        let path = (folders.stringValue.trimmingCharacters(in: .whitespacesAndNewlines) as NSString).expandingTildeInPath
        guard !path.isEmpty, let folder = selectedDirectory([URL(fileURLWithPath: path)]) else {
            status.stringValue = "Выберите существующую папку."
            return
        }
        guard let resources = Bundle.main.resourceURL, let executable = Bundle.main.executableURL else { return }
        dropZone.isHidden = true
        scroll.isHidden = false
        anotherFolder.isHidden = false
        logBytes.removeAll()
        log.string = ""
        let temporary = FileManager.default.temporaryDirectory.appendingPathComponent("ig-fade-" + UUID().uuidString, isDirectory: true)
        do { try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: true) }
        catch { status.stringValue = "Не удалось подготовить запуск: \(error.localizedDescription)"; return }
        let resultURL = temporary.appendingPathComponent("result.json")
        let task = Process()
        task.executableURL = executable.deletingLastPathComponent().appendingPathComponent("fade-engine")
        task.arguments = ["--folder", folder.path, "--duration", formatDuration(durationSeconds), "--tools", resources.appendingPathComponent("tools").path, "--result", resultURL.path]
        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError = pipe
        task.standardInput = FileHandle.nullDevice
        output = nil
        reveal.isEnabled = false
        folders.stringValue = folder.path
        do { try task.run() }
        catch {
            try? FileManager.default.removeItem(at: temporary)
            status.stringValue = "Не удалось запустить обработку: \(error.localizedDescription)"
            return
        }
        process = task
        setBusy(true)
        refreshHistory()
        status.stringValue = "Обработка… Исходные треки остаются на месте."
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            while true {
                let data = pipe.fileHandleForReading.availableData
                if data.isEmpty { break }
                DispatchQueue.main.async { [weak self] in self?.appendLog(data) }
            }
            task.waitUntilExit()
            let result = (try? Data(contentsOf: resultURL)).flatMap { try? JSONDecoder().decode(EngineResult.self, from: $0) }
            try? FileManager.default.removeItem(at: temporary)
            DispatchQueue.main.async { [weak self] in self?.finished(result, exitCode: task.terminationStatus) }
        }
    }
    private func appendLog(_ data: Data) {
        logBytes.append(data)
        if logBytes.count > 262_144 { logBytes.removeFirst(logBytes.count - 262_144) }
        log.string = String(decoding: logBytes, as: UTF8.self)
        log.scrollToEndOfDocument(nil)
    }
    private func setBusy(_ value: Bool) {
        folders.isEnabled = !value
        browse.isEnabled = !value
        durationSlider.isEnabled = !value
        durationField.isEnabled = !value
        resetDurationButton.isEnabled = !value && abs(durationSeconds - defaultFadeDuration) > 0.001
        start.isEnabled = !value
        anotherFolder.isEnabled = !value
        reveal.isEnabled = !value && output != nil
        stop.isEnabled = value && (process != nil || updateProcess != nil)
        cancelUpdateButton.isEnabled = updateProcess != nil && !openingUpdate
        updateButton.isEnabled = !value && checkProcess == nil && updateAvailable
    }
    private func finished(_ result: EngineResult?, exitCode: Int32) {
        process = nil
        setBusy(false)
        refreshHistory()
        if let result {
            if !result.output.isEmpty { output = URL(fileURLWithPath: result.output) }
            if exitCode == 2 { status.stringValue = "Остановлено. Готово: \(result.done). Ошибок: \(result.failed)." }
            else if !result.error.isEmpty { status.stringValue = userFacingError(result.error) }
            else { status.stringValue = "Готово: \(result.done). Ошибок: \(result.failed)." }
        } else { status.stringValue = "Обработка завершилась с кодом \(exitCode). Подробности — в журнале." }
        reveal.isEnabled = output != nil
        if quitAfterStop { NSApp.reply(toApplicationShouldTerminate: true) }
    }
    @objc private func showOutput() { if let output { NSWorkspace.shared.open(output) } }
    @objc private func stopProcessing() {
        if let updateProcess, updateProcess.isRunning {
            stop.isEnabled = false
            cancelUpdateButton.isEnabled = false
            updateCardStage.stringValue = "Отменяем загрузку и очищаем временные файлы…"
            status.stringValue = "Отменяем загрузку обновления…"
            updateProcess.interrupt()
            return
        }
        guard let process, process.isRunning else { return }
        stop.isEnabled = false
        status.stringValue = "Останавливаем обработку…"
        process.interrupt()
    }
    // The updater runs separately from audio conversion. Checking availability
    // never blocks the window, and installation cannot start while music is busy.
    private func launchUpdateCommand(_ mode: String, cleanupCache: Bool = false, refresh: Bool = false, onOutputLine: ((String) -> Void)? = nil, completion: @escaping (Data?, Int32) -> Void) throws -> Process {
        guard let executable = Bundle.main.executableURL else {
            throw NSError(domain: "IGUpdater", code: 1, userInfo: [NSLocalizedDescriptionKey: "Не найден движок обновления."])
        }
        let temporary = FileManager.default.temporaryDirectory.appendingPathComponent("ig-update-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: true)
        let resultURL = temporary.appendingPathComponent("result.json")
        let task = Process()
        task.executableURL = executable.deletingLastPathComponent().appendingPathComponent("fade-engine")
        task.arguments = [mode, "--result", resultURL.path]
        if refresh { task.arguments?.append("--refresh") }
        if cleanupCache {
            task.arguments?.append("--cleanup-cache")
            let running = NSWorkspace.shared.runningApplications.filter { $0.bundleIdentifier == Bundle.main.bundleIdentifier }.compactMap { $0.bundleURL?.standardizedFileURL.path }
            for path in Set(running + [Bundle.main.bundleURL.standardizedFileURL.path]) {
                task.arguments?.append(contentsOf: ["--protect-app", path])
            }
        }
        let pipe = onOutputLine != nil ? Pipe() : nil
        task.standardOutput = pipe ?? FileHandle.nullDevice
        task.standardError = FileHandle.nullDevice
        task.standardInput = FileHandle.nullDevice
        do { try task.run() }
        catch { try? FileManager.default.removeItem(at: temporary); throw error }
        let cleanup = mode == "--update-status" ? checkCleanup : nil
        cleanup?.enter()
        DispatchQueue.global(qos: .utility).async {
            if let pipe, let onOutputLine {
                var pending = Data()
                while true {
                    let chunk = pipe.fileHandleForReading.availableData
                    if chunk.isEmpty { break }
                    pending.append(chunk)
                    while let nl = pending.firstIndex(of: 0x0A) {
                        let lineData = pending.prefix(upTo: nl)
                        pending.removeSubrange(...nl)
                        let line = String(decoding: lineData, as: UTF8.self)
                        DispatchQueue.main.async { onOutputLine(line) }
                    }
                }
                if !pending.isEmpty {
                    let line = String(decoding: pending, as: UTF8.self)
                    DispatchQueue.main.async { onOutputLine(line) }
                }
            }
            task.waitUntilExit()
            let data = try? Data(contentsOf: resultURL)
            try? FileManager.default.removeItem(at: temporary)
            cleanup?.leave()
            DispatchQueue.main.async { completion(data, task.terminationStatus) }
        }
        return task
    }
    private func checkForUpdates(atLaunch: Bool = false) {
        guard checkProcess == nil, updateProcess == nil, !openingUpdate, !quitAfterStop else { return }
        do {
            checkProcess = try launchUpdateCommand("--update-status", cleanupCache: atLaunch, refresh: !atLaunch) { [weak self] data, _ in
                guard let self else { return }
                self.checkProcess = nil
                guard !self.quitAfterStop else { return }
                defer { self.updateButton.isEnabled = self.updateAvailable && !self.busy }
                guard let data, let update = try? JSONDecoder().decode(UpdateStatus.self, from: data) else {
                    if !self.updateAvailable {
                        self.versionLabel.stringValue = "Версия \(self.currentVersion) · Не удалось проверить обновления"
                    }
                    return
                }
                if !update.error.isEmpty && self.updateAvailable { return }
                self.versionLabel.stringValue = versionBanner(update, fallback: self.currentVersion)
                self.versionLabel.toolTip = update.error.isEmpty ? update.notes : update.error
                self.latestVersion = update.latest
                self.updateNotes = update.notes.trimmingCharacters(in: .whitespacesAndNewlines)
                self.cachedTarget = update.target
                self.updateAvailable = update.available || !update.target.isEmpty
                self.updateBanner.isHidden = !self.updateAvailable
                self.versionLabel.textColor = self.updateAvailable ? mint : muted
                self.updateButton.isHidden = !self.updateAvailable
                self.updateButton.title = update.target.isEmpty ? "Обновить" : "Перезапустить"
                if atLaunch && !update.target.isEmpty && !self.busy { self.openUpdatedApp(update.target) }
            }
            updateButton.isEnabled = false
        } catch {
            if !updateAvailable { versionLabel.stringValue = "Версия \(currentVersion) · Не удалось проверить обновления" }
        }
    }
    @objc private func installUpdate() {
        guard !busy, checkProcess == nil, updateAvailable else { return }
        if !cachedTarget.isEmpty { openUpdatedApp(cachedTarget); return }
        let confirm = NSAlert()
        confirm.messageText = latestVersion.isEmpty ? "Установить обновление?" : "Обновить S-кривую до версии \(latestVersion)?"
        let baseInfo = "Программа скачает новую версию, проверит её и автоматически перезапустится. Во время обновления нельзя обрабатывать музыку."
        confirm.informativeText = updateNotes.isEmpty ? baseInfo : "\(updateNotes)\n\n\(baseInfo)"
        confirm.addButton(withTitle: "Обновить")
        confirm.addButton(withTitle: "Позже")
        if confirm.runModal() != .alertFirstButtonReturn { return }
        do {
            showUpdateCard(stage: "Подключаемся к серверу обновлений…", canCancel: true)
            updateProcess = try launchUpdateCommand("--install-update", onOutputLine: { [weak self] line in
                guard let self, let parsed = parseUpdateProgressLine(line) else { return }
                self.updateCardProgress(percent: parsed.percent, stage: parsed.message)
            }) { [weak self] data, exitCode in
                guard let self else { return }
                self.updateProcess = nil
                self.setBusy(false)
                if self.quitAfterStop { NSApp.reply(toApplicationShouldTerminate: true); return }
                guard let data, let result = try? JSONDecoder().decode(UpdateInstallResult.self, from: data) else {
                    self.hideUpdateCard()
                    self.status.stringValue = exitCode == 2 ? "Загрузка отменена. Текущая версия сохранена." : "Не удалось установить обновление. Текущая версия сохранена."
                    return
                }
                if !result.error.isEmpty {
                    self.hideUpdateCard()
                    self.status.stringValue = exitCode == 2 ? "Загрузка отменена. Текущая версия сохранена." : "Обновление не установлено: \(result.error)"
                    return
                }
                guard !result.target.isEmpty else {
                    self.hideUpdateCard()
                    self.status.stringValue = "Обновление не найдено. Текущая версия сохранена."
                    return
                }
                self.cachedTarget = result.target
                self.updateButton.title = "Перезапустить"
                self.openUpdatedApp(result.target)
            }
            setBusy(true)
            status.stringValue = "Загружаем и проверяем обновление…"
        } catch {
            hideUpdateCard()
            status.stringValue = "Не удалось начать обновление: \(error.localizedDescription)"
        }
    }
    private func openUpdatedApp(_ path: String) {
        guard !busy else { return }
        let target = URL(fileURLWithPath: path).standardizedFileURL
        guard target.pathExtension == "app", selectedDirectory([target]) != nil,
              target != Bundle.main.bundleURL.standardizedFileURL else {
            hideUpdateCard()
            status.stringValue = "Не удалось открыть обновление. Текущая версия доступна."
            return
        }
        openingUpdate = true
        showUpdateCard(stage: "Перезапускаем программу…", canCancel: false)
        updateCardProgress(percent: 100, stage: "Перезапускаем программу…")
        setBusy(true)
        status.stringValue = "Открываем обновлённую версию…"
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        configuration.arguments = ["--folder", folders.stringValue]
        NSWorkspace.shared.openApplication(at: target, configuration: configuration) { [weak self] _, error in
            DispatchQueue.main.async {
                guard let self else { return }
                self.openingUpdate = false
                if let error {
                    self.hideUpdateCard()
                    self.setBusy(false)
                    self.status.stringValue = "Не удалось открыть обновление: \(error.localizedDescription)"
                } else { NSApp.terminate(nil) }
            }
        }
    }
    func application(_ sender: NSApplication, openFiles filenames: [String]) {
        guard !busy, let folder = selectedDirectory(filenames.map { URL(fileURLWithPath: $0) }) else {
            sender.reply(toOpenOrPrint: .failure)
            return
        }
        if window == nil { pendingFolder = folder } else { setFolder(folder); window.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true) }
        sender.reply(toOpenOrPrint: .success)
    }
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        NSApp.terminate(nil)
        return false
    }
    func applicationWillTerminate(_ notification: Notification) {
        updateTimer?.invalidate()
        if let checkProcess, checkProcess.isRunning { checkProcess.interrupt() }
        checkCleanup.wait()
    }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard !openingUpdate else { return .terminateCancel }
        guard busy else { return .terminateNow }
        if quitAfterStop { return .terminateLater }
        let alert = NSAlert()
        alert.messageText = updateProcess == nil ? "Остановить обработку и закрыть программу?" : "Отменить обновление и закрыть программу?"
        alert.informativeText = updateProcess == nil ? "Уже готовые файлы останутся в папке результатов. Исходные треки сохранятся." : "Текущая версия останется доступной. Незавершённая загрузка будет удалена."
        alert.addButton(withTitle: updateProcess == nil ? "Остановить и выйти" : "Отменить и выйти")
        alert.addButton(withTitle: updateProcess == nil ? "Продолжить обработку" : "Продолжить обновление")
        if alert.runModal() != .alertFirstButtonReturn { return .terminateCancel }
        guard busy else { return .terminateNow }
        quitAfterStop = true
        stopProcessing()
        return .terminateLater
    }
}

func selfTest() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("ig-ui-test-" + UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let folder = root.appendingPathComponent("Папка с пробелами & [1]")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let file = root.appendingPathComponent("track.mp3")
    try Data([1]).write(to: file)
    precondition(selectedDirectory([folder]) == folder.standardizedFileURL)
    precondition(selectedDirectory([]) == nil)
    precondition(selectedDirectory([folder, root]) == nil)
    precondition(selectedDirectory([file]) == nil)
    precondition(selectedDirectory([root.appendingPathComponent("missing")]) == nil)
    precondition(selectedDirectory([URL(string: "https://example.com")!]) == nil)
    precondition(userFacingError("open /Users/test/Desktop/music: operation not permitted").contains("Обзор"))
    precondition(userFacingError("permission denied").contains("Обзор"))
    precondition(userFacingError("в этой папке не найдены аудиофайлы") == "в этой папке не найдены аудиофайлы")
    let update = try JSONDecoder().decode(UpdateStatus.self, from: Data("{\"current\":\"1.2.0\",\"latest\":\"1.3.0\",\"available\":true,\"notes\":\"Исправления\",\"error\":\"\",\"target\":\"\"}".utf8))
    precondition(update.available && versionBanner(update, fallback: "1.2.0").contains("1.3.0"))
    let ordinary = try JSONDecoder().decode(UpdateStatus.self, from: Data("{\"current\":\"1.2.0\",\"latest\":\"1.3.0\",\"available\":true,\"notes\":\"Fix\",\"error\":\"\"}".utf8))
    precondition(ordinary.available && ordinary.target.isEmpty)
    let cached = try JSONDecoder().decode(UpdateStatus.self, from: Data("{\"current\":\"1.2.0\",\"target\":\"/tmp/New.app\"}".utf8))
    precondition(cached.target == "/tmp/New.app" && versionBanner(cached, fallback: "1.2.0").contains("готово"))
    let offline = UpdateStatus(current: "1.2.0", latest: "", available: false, notes: "", error: "offline", target: "")
    precondition(versionBanner(offline, fallback: "1.2.0").contains("Не удалось"))
    let installed = try JSONDecoder().decode(UpdateInstallResult.self, from: Data("{\"target\":\"/tmp/S-кривая.app\",\"error\":\"\"}".utf8))
    precondition(installed.target.hasSuffix(".app") && installed.error.isEmpty)
    let result = try JSONDecoder().decode(EngineResult.self, from: Data("{\"output\":\"/tmp/папка\",\"done\":2,\"failed\":1,\"error\":\"\"}".utf8))
    precondition(result.done == 2 && result.failed == 1 && result.output == "/tmp/папка")
    let updPct = parseUpdateProgressLine("[Обновление 42%] Загружаем новую версию… 34 из 81 МБ")
    precondition(updPct?.percent == 42 && updPct?.message.contains("34 из 81") == true)
    let updIndet = parseUpdateProgressLine("[Обновление] Проверяем информацию…")
    precondition(updIndet?.percent == nil && updIndet?.message == "Проверяем информацию…")
    if let path = Bundle.main.url(forResource: "brand", withExtension: "png"), let image = NSImage(contentsOf: path), let rep = image.representations.first {
        precondition(rep.pixelsWide == 192*15 && rep.pixelsHigh == 169*9)
    }
    print("macOS UI self-test passed: one folder, Unicode/spaces, files/multiple/missing rejected; engine/update results decoded; online/offline version banner.")
}

if CommandLine.arguments.contains("--self-test") {
    do { try selfTest() }
    catch { fputs("Self-test failed: \(error)\n", stderr); exit(1) }
} else {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.regular)
    app.run()
}
