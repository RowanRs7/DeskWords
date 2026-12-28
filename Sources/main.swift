import AppKit
import SwiftUI
import AVFoundation

final class Desktop: NSObject, NSApplicationDelegate, NSWindowDelegate, ObservableObject {
    var centerWindow: NSWindow?
    var restorePanel = false
    @Published var section: CenterSection = .overview
    @Published var dayOffset = 0
    @Published var query = ""
    var speechRate: Float {
        get {
            let value = deck.preferences.float(forKey: "speechRate")
            return value == 0 ? 0.43 : value
        }
        set {
            objectWillChange.send()
            deck.preferences.set(newValue, forKey: "speechRate")
        }
    }
    let deck: Deck
    let card: Card
    let panel: NSPanel
    let speaker = AVSpeechSynthesizer()
    var status: NSStatusItem?
    var pinned: Bool {
        get { !deck.preferences.bool(forKey: "unpinned") }
        set { deck.preferences.set(!newValue, forKey: "unpinned") }
    }

    init(deck: Deck) {
        self.deck = deck
        card = Card(deck: deck)
        panel = NSPanel(contentRect: card.bounds, styleMask: [.borderless,.nonactivatingPanel],
                        backing: .buffered, defer: false)
        super.init()
        panel.title = "桌词"
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenNone, .ignoresCycle]
        panel.level = pinned ? .floating : .normal
        let frost = NSVisualEffectView(frame: card.bounds)
        frost.blendingMode = .behindWindow
        frost.material = .popover
        frost.state = .active
        frost.wantsLayer = true
        frost.layer?.cornerRadius = 24
        frost.layer?.masksToBounds = true
        card.autoresizingMask = [.width, .height]
        if #available(macOS 26.0, *) {
            let glass = NSGlassEffectView(frame: card.bounds)
            glass.style = .clear
            glass.cornerRadius = 24
            glass.contentView = card
            glass.autoresizingMask = [.width, .height]
            frost.addSubview(glass)
        } else {
            frost.addSubview(card)
        }
        panel.contentView = frost
        card.act = { [weak self] action in self?.handle(action) }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "book.closed", accessibilityDescription: "桌词")
        item.button?.toolTip = "桌词"
        item.button?.target = self
        item.button?.action = #selector(statusClicked)
        status = item
        if let str = deck.preferences.string(forKey: "position") {
            panel.setFrameOrigin(NSPointFromString(str))
        } else if let frame = NSScreen.main?.visibleFrame {
            panel.setFrameOrigin(NSPoint(x: frame.maxX - cardSize.width - 32, y: frame.maxY - cardSize.height - 40))
        }
        for event in [NSNotification.Name.NSCalendarDayChanged, .NSSystemTimeZoneDidChange, NSNotification.Name.NSSystemClockDidChange] {
            NotificationCenter.default.addObserver(self, selector: #selector(refresh), name: event, object: nil)
        }
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(refresh), name: NSWorkspace.didWakeNotification, object: nil)
        if CommandLine.arguments.contains("--center") {
            openCenter()
            restorePanel = true
        } else { showCard() }
    }

    @objc func refresh() {
        objectWillChange.send()
        card.updateContent()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if centerWindow != nil { openCenter() } else { showCard() }
        return true
    }

    func applicationDidChangeScreenParameters(_ notification: Notification) { keepVisible(panel) }

    func showCard() {
        if centerWindow != nil { restorePanel = false; centerWindow?.close() }
        keepVisible(panel)
        panel.orderFrontRegardless()
    }

    @discardableResult
    func go(_ index: Int) -> Bool {
        guard saveChange({ try deck.show(index) }) else { return false }
        wordChanged()
        return true
    }

    private func saveChange(_ change: () throws -> Void) -> Bool {
        do {
            try change()
            return true
        } catch {
            reportError("未能保存学习数据，本次操作未生效。", error)
            return false
        }
    }

    @objc func reviewBookmarks() { startReview(query: "") }

    func startReview(query: String) {
        guard deck.startReview(query: query) else { return }
        wordChanged()
        showCard()
    }

    @objc func endReview() {
        deck.endReview()
        wordChanged()
        showCard()
    }

    private func wordChanged() {
        speaker.stopSpeaking(at: .immediate)
        card.history = false
        refresh()
    }

    func speak(_ word: Word) {
        speaker.stopSpeaking(at: .immediate)
        let utterance = AVSpeechUtterance(string: word.english)
        utterance.voice = AVSpeechSynthesisVoice(language: "en-US")
        utterance.rate = speechRate
        speaker.speak(utterance)
    }

    func mark(_ word: Word) {
        guard saveChange({ try deck.toggleMark(word) }) else { return }
        refresh()
    }

    func handle(_ action: Action) {
        switch action {
        case .history:
            card.page = 0
            card.history.toggle()
            card.updateContent()
        case .next:
            guard saveChange({ try deck.next() }) else { return }
            wordChanged()
        case .previous:
            guard deck.canGoPrevious else { return }
            guard saveChange({ try deck.previous() }) else { return }
            wordChanged()
        case .save: mark(deck.word)
        case .speak: speak(deck.word)
        case .menu:
            menu().popUp(positioning: nil, at: NSPoint(x: 282, y: 38), in: card)
        }
    }

    func menu() -> NSMenu {
        let menu = NSMenu()
        func add(_ title: String, _ action: Selector) -> NSMenuItem {
            let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
            item.target = self
            return item
        }
        _ = add("个人中心", #selector(openCenter))
        _ = add("学习记录", #selector(openHistory))
        add("保持置顶", #selector(togglePin)).state = pinned ? .on : .off
        if deck.isReviewing {
            _ = add("结束复习，回到原词卡", #selector(endReview))
        } else if deck.bookmarkCount > 0 {
            _ = add("复习收藏", #selector(reviewBookmarks))
        }
        let bookmarks = NSMenu()
        for i in deck.libraryIndices(bookmarksOnly: true) {
            let w = deck.words[i]
            let preview = w.meaning.count > 22 ? String(w.meaning.prefix(21)) + "…" : w.meaning
            let item = bookmarks.addItem(withTitle: "\(w.english)   \(preview)", action: #selector(jump(_:)), keyEquivalent: "")
            item.toolTip = w.definition
            item.target = self
            item.tag = i
        }
        let saved = menu.addItem(withTitle: "我的收藏  (\(bookmarks.items.count))", action: nil, keyEquivalent: "")
        if !bookmarks.items.isEmpty { saved.submenu = bookmarks }
        menu.addItem(.separator())
        _ = add(panel.isVisible ? "隐藏词卡" : "显示词卡", #selector(togglePanel))
        _ = add("退出桌词", #selector(quit))
        return menu
    }

    @objc func statusClicked() {
        guard let status else { return }
        status.menu = menu()
        status.button?.performClick(nil)
        status.menu = nil
    }

    @objc func openHistory() {
        card.page = 0
        card.history = true
        card.updateContent()
        showCard()
    }

    @objc func togglePanel() {
        if panel.isVisible { panel.orderOut(nil) } else { showCard() }
    }
    @objc func togglePin() {
        objectWillChange.send()
        pinned.toggle()
        panel.level = pinned ? .floating : .normal
    }
    @objc func jump(_ sender: NSMenuItem) { if go(sender.tag) { showCard() } }
    @objc func quit() { NSApp.terminate(nil) }
}

let app = NSApplication.shared
func reportError(_ message: String, _ error: Error) {
    if CommandLine.arguments.contains("--check") {
        FileHandle.standardError.write(Data("\(message) \(error)\n".utf8))
        exit(1)
    }
    let alert = NSAlert()
    alert.messageText = message
    alert.informativeText = error.localizedDescription
    alert.runModal()
}

func loadWords() -> [Word] {
    do {
        guard let url = Bundle.main.url(forResource: "ielts", withExtension: "json") else {
            throw CocoaError(.fileNoSuchFile)
        }
        return try Word.load(from: url)
    } catch {
        reportError("无法加载雅思词库 ielts.json，请重新构建或安装桌词。", error)
        exit(1)
    }
}

app.setActivationPolicy(.accessory)
do {
    let words = loadWords()
    if CommandLine.arguments.contains("--check") {
        app.finishLaunching()
        try runChecks(words: words)
    } else {
        let deck = try Deck(words: words, preferences: .standard, databaseURL: StudyStore.defaultURL())
        let desktop = Desktop(deck: deck)
        app.delegate = desktop
        withExtendedLifetime(desktop) { app.run() }
    }
} catch {
    reportError("无法打开本地学习数据库，请检查存储空间和文件权限。", error)
    exit(1)
}
