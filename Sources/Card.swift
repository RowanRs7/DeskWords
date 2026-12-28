import AppKit

let cardSize = NSSize(width: 352, height: 226)

enum Action: CaseIterable {
    case speak, save, menu, previous, next, history
    var rect: NSRect {
        switch self {
        case .history: return NSMakeRect(8, 5, 154, 35)
        case .speak: return NSMakeRect(242, 6, 32, 32)
        case .save: return NSMakeRect(276, 6, 32, 32)
        case .menu: return NSMakeRect(310, 6, 32, 32)
        case .previous: return NSMakeRect(12, 181, 38, 36)
        case .next: return NSMakeRect(238, 180, 96, 34)
        }
    }
}

final class Card: NSView {
    let deck: Deck
    var history = false
    var page = 0
    var act: ((Action) -> Void)?
    private var ink: NSColor { NSColor.labelColor }
    private var muted: NSColor { ink.withAlphaComponent(0.68) }
    private var press: (origin: NSPoint, cursor: NSPoint, action: Action?)?
    private var moving = false
    private var definitionTip: NSString = ""
    private var hover: Action? { didSet { if hover != oldValue { needsDisplay = true } } }
    override var isFlipped: Bool { true }

    init(deck: Deck) {
        self.deck = deck
        super.init(frame: NSRect(origin: .zero, size: cardSize))
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved,.mouseEnteredAndExited,.activeAlways], owner: self))
        updateContent()
    }

    required init?(coder: NSCoder) { fatalError() }

    func updateContent() {
        removeAllToolTips()
        if history {
            addToolTip(Action.save.rect, owner: "前七天" as NSString, userData: nil)
            addToolTip(Action.menu.rect, owner: "后七天" as NSString, userData: nil)
        } else {
            addToolTip(Action.history.rect, owner: "查看每日学习记录" as NSString, userData: nil)
            addToolTip(Action.speak.rect, owner: "播放美式发音" as NSString, userData: nil)
            if deck.canGoPrevious {
                addToolTip(Action.previous.rect, owner: "上一张" as NSString, userData: nil)
            }
            if deck.isLastReviewWord {
                addToolTip(Action.next.rect, owner: "记录此词并回到原词卡" as NSString, userData: nil)
            }
            addToolTip(Action.menu.rect, owner: "更多" as NSString, userData: nil)
            addToolTip(Action.save.rect, owner: "收藏或取消收藏" as NSString, userData: nil)
            definitionTip = deck.word.definition as NSString
            addToolTip(NSMakeRect(16, 117, bounds.width - 32, 50), owner: definitionTip, userData: nil)
        }
        addToolTip(NSMakeRect(163, 5, 75, 32), owner: "拖动移动词卡" as NSString, userData: nil)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        let progress = deck.isReviewing ? "收藏复习，第\(deck.position)个，共\(deck.length)个，" : ""
        let next = deck.isLastReviewWord ? "完成复习" : "下一张"
        setAccessibilityLabel(history ? "学习记录，返回词卡" : "\(progress)\(deck.word.english)，\(deck.word.definition)，\(next)")
        window?.invalidateCursorRects(for: self)
        needsDisplay = true
    }

    override func accessibilityPerformPress() -> Bool { act?(history ? .history : .next); return true }

    func actionAt(_ p: NSPoint) -> Action? {
        let actions: [Action] = history ? [.save, .menu, .next] : Action.allCases
        return actions.first { $0.rect.contains(p) }
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .pointingHand)
        addCursorRect(NSMakeRect(163, 0, 77, 40), cursor: .openHand)
        if !history && !deck.canGoPrevious { addCursorRect(Action.previous.rect, cursor: .arrow) }
    }
    override func mouseMoved(with event: NSEvent) { hover = actionAt(convert(event.locationInWindow, from: nil)) }
    override func mouseEntered(with event: NSEvent) { mouseMoved(with: event) }
    override func mouseExited(with event: NSEvent) { hover = nil }
    override func rightMouseDown(with event: NSEvent) { act?(.menu) }
    override func mouseDown(with event: NSEvent) {
        guard let window else { return }
        let action = actionAt(convert(event.locationInWindow, from: nil))
        press = (window.frame.origin, window.convertPoint(toScreen: event.locationInWindow), action)
        moving = false
        needsDisplay = true
    }
    override func mouseDragged(with event: NSEvent) {
        guard let press, let window else { return }
        let p = window.convertPoint(toScreen: event.locationInWindow)
        let dx = p.x - press.cursor.x, dy = p.y - press.cursor.y
        if !moving && hypot(dx,dy) < 5 { return }
        moving = true
        guard press.action == nil || press.action == .history else { return }
        window.setFrameOrigin(NSPoint(x: press.origin.x + dx, y: press.origin.y + dy))
    }
    override func mouseUp(with event: NSEvent) {
        guard let down = press else { return }
        press = nil
        needsDisplay = true
        if moving {
            moving = false
            if down.action == nil || down.action == .history, let window {
                keepVisible(window)
                deck.preferences.set(NSStringFromPoint(window.frame.origin), forKey: "position")
            }
            return
        }
        let p = convert(event.locationInWindow, from: nil)
        guard bounds.contains(p), down.action == actionAt(p) else { return }
        if history {
            switch down.action {
            case .save:
                if deck.log.canGoBack(page, today: Date()) { page += 1 }
            case .menu: page = max(0, page-1)
            case .next: act?(.history)
            default: break
            }
            needsDisplay = true
        } else {
            act?(down.action ?? .next)
        }
    }

    private func label(_ text: String, _ font: NSFont, _ color: NSColor) -> NSAttributedString {
        NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color])
    }

    private func fittedLabel(_ value: String, size: CGFloat, weight: NSFont.Weight, color: NSColor, width: CGFloat) -> NSAttributedString {
        let text = label(value, .systemFont(ofSize: size, weight: weight), color)
        guard text.size().width > width else { return text }
        let fitted = floor(size * width / text.size().width)
        return label(value, .systemFont(ofSize: fitted, weight: weight), color)
    }

    private func drawText(_ str: NSAttributedString, _ x: CGFloat, _ mid: CGFloat) {
        str.draw(at: NSPoint(x: x, y: round(mid - str.size().height/2)))
    }

    private func symbol(_ name: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat, _ color: NSColor, weight: NSFont.Weight = .medium) {
        guard let icon = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: size, weight: weight))?
            .withSymbolConfiguration(.init(paletteColors: [color])) else { return }
        icon.draw(in: NSRect(x: x-icon.size.width/2, y: y-icon.size.height/2, width: icon.size.width, height: icon.size.height),
                  from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }

    private func footerButton(_ title: String, icon: String) {
        let pressed = press != nil && (press?.action ?? .next) == .next
        let button = NSBezierPath(roundedRect: Action.next.rect, xRadius: 17, yRadius: 17)
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let fill: CGFloat = dark ? 0.15 : 0.4
        NSColor.white.withAlphaComponent(pressed ? 0.08 : hover == .next ? fill + 0.13 : fill).setFill()
        button.fill()
        NSColor.white.withAlphaComponent(dark ? 0.24 : 0.55).setStroke()
        button.lineWidth = 0.75
        button.stroke()
        let text = label(title, .systemFont(ofSize: 13, weight: .semibold), ink)
        let start = round(Action.next.rect.midX - (text.size().width + 23) / 2)
        drawText(text, start, 197)
        symbol(icon, start + text.size().width + 16, 197, 13, ink, weight: .semibold)
    }

    private func drawHistory(_ date: Date) {
        let log = deck.log
        let days = log.week(page, today: date)
        let maxValue = max(1, days.map(\.count).max() ?? 0)
        drawText(label("学习记录", .systemFont(ofSize: 15, weight: .semibold), ink), 20, 23)
        let end = log.offset(-7*page, from: date)
        let year = Calendar(identifier: .gregorian).component(.year, from:end)
        drawText(label(page == 0 ? "近 7 天" : "\(year) 年", .systemFont(ofSize: 12), muted), 95, 23)
        symbol("chevron.left", 292, 22, 13, log.canGoBack(page, today:date) ? ink : ink.withAlphaComponent(0.22))
        symbol("chevron.right", 326, 22, 13, page > 0 ? ink : ink.withAlphaComponent(0.22))
        for (i,day) in days.enumerated() {
            let x = CGFloat(44 + i*44)
            let active = i == 6 && page == 0
            let h = max(3, CGFloat(day.count)*65/CGFloat(maxValue))
            let bar = NSBezierPath(roundedRect: NSMakeRect(x-9, 126-h, 18, h), xRadius:5, yRadius:5)
            (day.count == 0 ? ink.withAlphaComponent(0.15) : active ? NSColor.systemOrange : ink.withAlphaComponent(0.42)).setFill()
            bar.fill()
            let value = label(String(day.count), .monospacedDigitSystemFont(ofSize:12, weight:.semibold), day.count > 0 ? ink : muted)
            drawText(value, round(x-value.size().width/2), 115-h)
            let dayLabel = label(day.label, .systemFont(ofSize:11, weight:active ? .semibold : .regular), active ? ink : muted)
            drawText(dayLabel, round(x-dayLabel.size().width/2), 144)
        }
        drawText(label("累计 \(log.totalDays) 天   ·   连续 \(log.streak(date)) 天", .systemFont(ofSize:13, weight:.medium), ink), 20, 197)
        footerButton("回词卡", icon:"return")
    }

    override func draw(_ dirtyRect: NSRect) {
        drawFace()
    }

    func drawFace() {
        let w = deck.word
        let outline = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 24, yRadius: 24)
        NSColor.white.withAlphaComponent(0.28).setStroke()
        outline.stroke()
        let today = Date()
        ink.withAlphaComponent(0.12).setFill()
        NSMakeRect(19, 168, bounds.width-38, 0.75).fill()
        if history { drawHistory(today); return }
        if let focus = press?.action ?? hover, focus != .next && focus != .history,
           focus != .previous || deck.canGoPrevious {
            ink.withAlphaComponent(press == nil ? 0.08 : 0.15).setFill()
            NSBezierPath(ovalIn: focus.rect.insetBy(dx: focus == .previous ? 4 : 1, dy: focus == .previous ? 3 : 1)).fill()
        }
        let streak = deck.log.streak(today)
        let count = deck.log.count(today)
        symbol("flame.fill", 25, 22, 14, streak > 0 ? .systemOrange : muted)
        let statsColor = hover == .history ? ink : muted
        let statsWidth = Action.history.rect.maxX - 38
        var stats = label("连续 \(streak) 天  ·  今日 \(count) 词", .systemFont(ofSize: 12, weight: .medium), statsColor)
        if stats.size().width > statsWidth {
            let compact = "连续\(streak)天 · 今日\(count)词"
            stats = fittedLabel(compact, size: 12, weight: .medium, color: statsColor, width: statsWidth)
        }
        drawText(stats, 38, 22)
        ink.withAlphaComponent(0.25).setFill()
        for x in [170,176,182] {
            for y in [20,25] { NSBezierPath(ovalIn: NSMakeRect(CGFloat(x)-1.25, CGFloat(y)-1.25, 2.5, 2.5)).fill() }
        }
        symbol("speaker.wave.2", 258, 22, 14, muted)
        symbol(deck.marked ? "bookmark.fill" : "bookmark", 292, 22, 15, deck.marked ? .systemOrange : muted)
        symbol("ellipsis", 325, 22, 15, muted, weight: .bold)

        let available = bounds.width - 36
        func center(_ value: String, size: CGFloat, weight: NSFont.Weight, color: NSColor, y: CGFloat) {
            let text = fittedLabel(value, size: size, weight: weight, color: color, width: available)
            drawText(text, round((bounds.width - text.size().width)/2), y)
        }
        center(w.english, size: 38, weight: .semibold, color: ink, y: 71)
        center("/\(w.ipa)/", size: 14, weight: .regular, color: muted, y: 105)
        let definition = NSMutableAttributedString()
        if !w.part.isEmpty {
            definition.append(label(w.part + "  ", .systemFont(ofSize: 14, weight: .medium), muted))
        }
        definition.append(label(w.meaning, .systemFont(ofSize: 16, weight: .medium), ink))
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        style.lineBreakMode = .byWordWrapping
        definition.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: definition.length))
        let height: CGFloat = definition.size().width > available ? 46 : 23
        definition.draw(with: NSMakeRect(18, 141 - height/2, available, height),
                        options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], context: nil)

        symbol("chevron.left", 31, 197, 13, deck.canGoPrevious ? muted : ink.withAlphaComponent(0.22), weight: .semibold)
        var x: CGFloat = 53
        if deck.isReviewing {
            drawText(label("收藏复习", .systemFont(ofSize: 12, weight: .semibold), .systemOrange), x, 197)
            x += 59
        }
        let countFont = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .semibold)
        let position = label(deck.isReviewing ? String(deck.position) : String(format: "%02d", deck.position), countFont, ink)
        drawText(position, x, 197)
        drawText(label("/  \(deck.length)", .systemFont(ofSize: 13), muted), x + 8 + position.size().width, 197)
        if deck.isLastReviewWord { footerButton("完成复习", icon:"checkmark") }
        else { footerButton("下一张", icon:"arrow.right") }
    }
}

func keepVisible(_ window: NSWindow) {
    guard let area = (window.screen ?? NSScreen.main)?.visibleFrame else { return }
    let f = window.frame
    window.setFrameOrigin(NSPoint(x: max(area.minX, min(f.minX, area.maxX - f.width)),
                                  y: max(area.minY, min(f.minY, area.maxY - f.height))))
}
