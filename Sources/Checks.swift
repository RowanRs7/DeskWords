import AppKit
import Combine

func runChecks(words: [Word]) throws {
    guard let iconFile = Bundle.main.object(forInfoDictionaryKey: "CFBundleIconFile") as? String,
          let iconURL = Bundle.main.url(forResource: iconFile, withExtension: nil),
          let icon = NSImage(contentsOf: iconURL), icon.isValid else {
        preconditionFailure("Missing or unreadable application icon")
    }
    let iconSizes = Set(icon.representations.map { $0.pixelsWide })
    precondition(iconSizes.isSuperset(of: [16, 32, 128, 256, 512, 1024]))
    print("PASS: bundled application icon includes standard and Retina sizes")

    precondition(words.count == 4794 && Set(words.map(\.english)).count == words.count)
    precondition(words.first?.english == "abbreviation" && words.last?.english == "zoology")
    precondition(words.allSatisfy { !$0.ipa.contains("/") && !$0.meaning.isEmpty })
    precondition(words[0].part == "n." && words[0].meaning.hasPrefix("缩写词"))
    precondition(words.first { $0.english == "booklist" }?.part == "")
    let suite = "local.zhuoci.test." + UUID().uuidString
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
    let url = directory.appendingPathComponent("zhuoci.sqlite")
    defer { try? FileManager.default.removeItem(at: directory) }
    let settings = UserDefaults(suiteName: suite)!
    defer { settings.removePersistentDomain(forName: suite) }
    settings.set("old-sample", forKey: "word")
    settings.set(["old-sample"], forKey: "saved")
    let test = Desktop(deck: try Deck(words: words, preferences: settings, databaseURL: url))
    let panel = test.panel, deck = test.deck, card = test.card
    precondition(deck.index == 0 && !deck.marked)
    panel.center()
    test.showCard()
    panel.display()
    RunLoop.current.run(until:Date().addingTimeInterval(0.15))
    func event(_ type: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat) -> NSEvent {
        NSEvent.mouseEvent(with: type, location: card.convert(NSPoint(x:x, y:y), to:nil),
                           modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                           windowNumber: panel.windowNumber, context:nil, eventNumber:1, clickCount:1, pressure:1)!
    }
    func click(_ x: CGFloat, _ y: CGFloat) {
        panel.sendEvent(event(.leftMouseDown,x,y))
        panel.sendEvent(event(.leftMouseUp,x,y))
    }
    func snapshot(_ name: String) {
        let rep = NSBitmapImageRep(bitmapDataPlanes:nil, pixelsWide:Int(cardSize.width)*2, pixelsHigh:Int(cardSize.height)*2,
                            bitsPerSample:8, samplesPerPixel:4, hasAlpha:true, isPlanar:false, colorSpaceName:.deviceRGB, bytesPerRow:0, bitsPerPixel:0)!
        rep.size = cardSize
        // The WindowServer renders live blur outside the view. Supply a stand-in
        // desktop tint for exported previews, leaving the actual app unchanged.
        NSGraphicsContext.saveGraphicsState()
        let buffer = NSGraphicsContext(bitmapImageRep:rep)!
        NSGraphicsContext.current = NSGraphicsContext(cgContext:buffer.cgContext, flipped:true)
        let transform = NSAffineTransform()
        transform.translateX(by:0, yBy:cardSize.height)
        transform.scaleX(by:1,yBy:-1)
        transform.concat()
        let shape = NSBezierPath(roundedRect:card.bounds, xRadius:24, yRadius:24)
        shape.addClip()
        let dark = card.effectiveAppearance.bestMatch(from:[.darkAqua,.aqua]) == .darkAqua
        let colors: [NSColor] = dark ?
          [NSColor(srgbRed:0.24, green:0.34, blue:0.44, alpha:1), NSColor(srgbRed:0.15, green:0.18, blue:0.25, alpha:1),NSColor(srgbRed:0.32, green:0.30, blue:0.36, alpha:1)] :
          [NSColor(srgbRed:0.79,green:0.88,blue:0.96,alpha:1),NSColor(srgbRed:0.94,green:0.96,blue:0.99,alpha:1),NSColor(srgbRed:0.91,green:0.87,blue:0.94,alpha:1)]
        NSGradient(colors:colors)?.draw(in:card.bounds,angle:26)
        card.effectiveAppearance.performAsCurrentDrawingAppearance { card.drawFace() }
        NSGraphicsContext.restoreGraphicsState()
        let url = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent(".build/" + name + ".png")
        try! rep.representation(using:.png,properties:[:])!.write(to:url)
    }
    precondition(panel.styleMask.contains(.nonactivatingPanel))
    precondition(card.acceptsFirstMouse(for:event(.leftMouseDown,70,70)))
    let today = Date()
    let log = deck.log
    precondition(log.totalDays == 0 && log.streak(today) == 0)
    for (daysAgo, count) in [(-9, 3), (-6, 11), (-5, 6), (-4, 0), (-3, 16), (-2, 8), (-1, 12), (0, 0)] {
        let date = log.offset(daysAgo, from: today)
        for word in words.prefix(count) { try log.record(word.english, on: date) }
    }
    precondition(log.totalDays == 6 && log.streak(today) == 3 && log.count(today) == 0)
    precondition(log.week(0, today:today).map(\.count) == [11,6,0,16,8,12,0])
    precondition(log.streak(log.offset(1, from:today)) == 0)
    click(70,70)
    precondition(deck.index == 1 && log.count(today) == 1 && log.streak(today) == 4)
    click(290,22)
    precondition(deck.index == 1 && deck.marked && log.count(today) == 1)
    let restored = try Deck(words: words, preferences: settings, databaseURL: url)
    precondition(restored.saved.contains("old-sample"))
    precondition(restored.index == 1 && restored.marked && restored.log.count(today) == 1)
    click(260,120)
    precondition(deck.index == 2)
    click(300,201)
    precondition(deck.index == 3)
    click(24,199)
    precondition(deck.index == 2 && log.count(today) == 3)
    click(200,140)
    precondition(deck.index == 3 && log.count(today) == 3)
    let origin = panel.frame.origin
    panel.sendEvent(event(.leftMouseDown,75,140))
    panel.sendEvent(event(.leftMouseDragged,121,165))
    panel.sendEvent(event(.leftMouseUp,75,140))
    precondition(panel.frame.origin != origin && deck.index == 3 && log.count(today) == 3)
    for _ in 0..<6 { click(180,145) }
    for name in ["psycholinguistics", "set", "booklist", "zoology"] {
        test.go(words.firstIndex { $0.english == name }!)
        snapshot(name)
    }
    test.go(0)
    snapshot("card")
    click(65,20)
    precondition(card.history && log.count(today) == 9)
    snapshot("history")
    click(292,22)
    precondition(card.page == 1)
    click(292,22)
    precondition(card.page == 1)
    click(326,22)
    precondition(card.page == 0)
    click(265,197)
    precondition(!card.history && deck.index == 0 && log.count(today) == 9)
    test.openCenter()
    guard let center = test.centerWindow, let view = center.contentView?.subviews.last else {
        fatalError("Personal center unavailable")
    }
    func centerPreview(_ name: String) {
        RunLoop.current.run(until:Date().addingTimeInterval(0.18))
        center.displayIfNeeded()
        let bounds = view.bounds
        let rep = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:Int(bounds.width)*2,pixelsHigh:Int(bounds.height)*2,
                    bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        rep.size = bounds.size
        view.cacheDisplay(in:bounds,to:rep)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep:rep)!
        let dark = view.effectiveAppearance.bestMatch(from:[.darkAqua,.aqua]) == .darkAqua
        let color = dark ? NSColor(srgbRed:0.19,green:0.22,blue:0.27,alpha:1) : NSColor(srgbRed:0.89,green:0.92,blue:0.96,alpha:1)
        color.setFill()
        bounds.fill(using:.destinationOver)
        NSGraphicsContext.restoreGraphicsState()
        let url = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent(".build/" + name + ".png")
        try! rep.representation(using:.png,properties:[:])!.write(to:url)
    }
    precondition(center.isVisible && !test.panel.isVisible)
    let todaysIndices = try deck.studiedIndices(on: today)
    precondition(todaysIndices.count == 9)
    test.mark(words[2])
    test.mark(words[3])
    centerPreview("center")
    test.dayOffset = -4
    let emptyDay = try deck.studiedIndices(on: log.offset(-4, from: today))
    precondition(emptyDay.isEmpty)
    test.choose(.bookmarks)
    precondition(test.libraryIndices == [1,2,3])
    centerPreview("bookmarks")
    test.query = "才干"
    precondition(test.libraryIndices == [1])
    test.choose(.all)
    precondition(test.libraryIndices.count == words.count)
    test.query = "ZOOLOGY"
    precondition(test.libraryIndices == [words.count - 1])
    test.choose(.settings)
    test.speechRate = 0.32
    precondition(test.speechRate == 0.32)
    centerPreview("settings")
    test.returnToCard(10)
    precondition(test.panel.isVisible && deck.index == 10 && !card.history && test.centerWindow == nil)
    precondition(log.count(today) == 9)
    test.go(0)
    test.openCenter()
    test.centerWindow?.close()
    precondition(test.panel.isVisible && test.centerWindow == nil)
    print("PASS: personal center, selected day, local search, favorites, speech rate, panel restoration")
    click(31,200)
    precondition(deck.index == words.count - 1)
    click(65,145)
    precondition(deck.index == 0 && log.count(today) == 10)
    click(180,145)
    precondition(deck.index == 1 && log.count(today) == 10)
    let tomorrow = log.offset(1, from:today)
    try log.record(words[0].english, on:tomorrow)
    precondition(log.count(tomorrow) == 1 && log.streak(tomorrow) == 5)
    test.togglePin()
    precondition(panel.level == .normal)
    test.togglePin()
    precondition(panel.level == .floating)
    print("PASS: \(words.count) IELTS words, first mouse policy, word, card body, next, back, save, resume, drag, cycle, pin, streak, rollover, deduplication, history navigation")

    test.go(20)
    test.openCenter()
    test.choose(.bookmarks)
    test.query = "才干"
    test.startReview(query: test.query)
    precondition(test.centerWindow == nil && panel.isVisible && deck.index == 1 && deck.isLastReviewWord)
    snapshot("review-last")
    click(24,199)
    precondition(deck.index == 1 && deck.isReviewing)
    click(290,200)
    precondition(!deck.isReviewing && deck.index == 20 && log.count(today) == 10)

    func selectMenuItem(_ title: String) {
        let menu = test.menu()
        let index = menu.indexOfItem(withTitle: title)
        precondition(index >= 0)
        menu.performActionForItem(at: index)
    }
    selectMenuItem("复习收藏")
    precondition(deck.length == 3 && deck.index == 1)
    click(70,70)
    precondition(deck.position == 2 && deck.index == 2)
    snapshot("review")
    click(65,20)
    precondition(card.history)
    click(265,197)
    precondition(!card.history && deck.position == 2)
    click(24,199)
    precondition(deck.index == 1)
    selectMenuItem("结束复习，回到原词卡")
    precondition(!deck.isReviewing && deck.index == 20 && log.count(today) == 10)
    let reopened = try Deck(words: words, preferences: settings, databaseURL: url)
    let studied = try reopened.studiedIndices(on: today)
    precondition(reopened.index == 20 && reopened.saved == deck.saved && !reopened.isReviewing)
    precondition(studied == Array(0..<9) + [words.count - 1] && reopened.log.streak(today) == 4)
    precondition(settings.string(forKey: "word") == "old-sample" && settings.object(forKey: "studyByDate") == nil)
    precondition(settings.string(forKey: "position") != nil && settings.float(forKey: "speechRate") == 0.32)
    print("PASS: reopened SQLite history, bookmarks and position, isolated app preferences")
    for word in words.prefix(125) { try log.record(word.english, on: today) }
    snapshot("three-digit-count")
    print("PASS: filtered review, card navigation, history, menu start and exit, study position restored")

    let countBeforeJump = log.count(today)
    selectMenuItem("隐藏词卡")
    selectMenuItem("个人中心")
    precondition(test.centerWindow?.isVisible == true && !panel.isVisible)
    test.centerWindow?.close()
    precondition(test.centerWindow == nil && !panel.isVisible)
    selectMenuItem("显示词卡")
    precondition(panel.isVisible && deck.index == 20)
    print("PASS: opening and closing the personal center preserves a hidden card")

    // Leave an unstudied card so daily deduplication cannot hide an accidental record on jump.
    test.mark(words[129])
    selectMenuItem("复习收藏")
    selectMenuItem("个人中心")
    test.choose(.bookmarks)
    test.mark(words[129])
    test.mark(words[130])
    precondition(test.libraryIndices == [1, 2, 3, 130])
    test.returnToCard()
    for _ in 0..<3 { click(70,70) }
    precondition(deck.isLastReviewWord && deck.index == 129 && !deck.marked)
    selectMenuItem("学习记录")
    precondition(card.history)
    guard let bookmarks = test.menu().item(withTitle: "我的收藏  (4)")?.submenu else {
        preconditionFailure("Missing bookmarks submenu")
    }
    precondition(bookmarks.items.map(\.tag) == [1, 2, 3, 130])
    bookmarks.performActionForItem(at: 3)
    precondition(!deck.isReviewing && !card.history && panel.isVisible && deck.index == 130)
    let afterJump = try Deck(words: words, preferences: settings, databaseURL: url)
    precondition(afterJump.index == 130 && afterJump.marked && afterJump.log.count(today) == countBeforeJump)
    precondition(afterJump.libraryIndices(bookmarksOnly: true) == [1, 2, 3, 130])
    print("PASS: center edits preserve the active round, menu jump exits review and persists without counting")

    let screens = NSScreen.screens.filter {
        $0.visibleFrame.width >= panel.frame.width && $0.visibleFrame.height >= panel.frame.height
    }
    precondition(!screens.isEmpty)
    let change = Notification(name: NSApplication.didChangeScreenParametersNotification, object: NSApp)
    selectMenuItem("复习收藏")
    let reviewIndex = deck.index
    // Use global coordinates, including displays above or to the left of the main screen.
    for screen in screens + screens.prefix(1) {
        let area = screen.visibleFrame
        let dx = area.midX - panel.frame.midX
        let dy = area.midY - panel.frame.midY
        if hypot(dx, dy) >= 5 {
            panel.sendEvent(event(.leftMouseDown, 75, 140))
            panel.sendEvent(event(.leftMouseDragged, 75 + dx, 140 - dy))
            panel.sendEvent(event(.leftMouseUp, 75, 140))
            precondition(settings.string(forKey: "position") == NSStringFromPoint(panel.frame.origin))
        }
        precondition(panel.screen == screen && area.contains(panel.frame))
        for origin in [NSPoint(x: area.minX - 10, y: area.maxY - panel.frame.height + 10),
                       NSPoint(x: area.maxX - panel.frame.width + 10, y: area.minY - 10)] {
            panel.setFrameOrigin(origin)
            test.applicationDidChangeScreenParameters(change)
            precondition(panel.screen == screen && area.contains(panel.frame))
        }
        test.togglePanel()
        test.showCard()
        precondition(panel.isVisible && panel.screen == screen && panel.level == .floating)
        precondition(deck.index == reviewIndex && deck.position == 1 && deck.isReviewing)
    }
    // Simulate a saved location on a display no longer in the desktop layout.
    let rightEdge = NSScreen.screens.map { $0.frame.maxX }.max()!
    panel.setFrameOrigin(NSPoint(x: rightEdge + 100, y: 0))
    test.applicationDidChangeScreenParameters(change)
    precondition(screens.contains { $0.visibleFrame.contains(panel.frame) })
    test.endReview()
    precondition(deck.index == 130 && log.count(today) == countBeforeJump)
    print("PASS: drag, clipping, show/hide and offscreen recovery across \(screens.count) available display(s)")

    // Exercise the same subscriptions as a normal launch. Keep simulated events in this process.
    test.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
    if let status = test.status {
        NSStatusBar.system.removeStatusItem(status)
        test.status = nil
    }
    test.reviewBookmarks()
    let original = deck.index
    let workspace = NSWorkspace.shared.notificationCenter
    var refreshes = 0
    let updates = test.objectWillChange.sink { refreshes += 1 }
    for hidden in [false, true] {
        if hidden { test.togglePanel() }
        for _ in 0..<5 {
            workspace.post(name: NSWorkspace.willSleepNotification, object: NSWorkspace.shared)
            let before = refreshes
            workspace.post(name: NSWorkspace.didWakeNotification, object: NSWorkspace.shared)
            precondition(refreshes == before + 1)
            precondition(panel.isVisible == !hidden && panel.level == .floating)
            precondition(deck.isReviewing && deck.index == original && deck.position == 1)
            precondition(log.count(today) == countBeforeJump)
        }
    }
    updates.cancel()
    test.endReview()
    precondition(deck.index == 130 && panel.isVisible)
    print("PASS: 10 simulated sleep/wake cycles refresh once each and preserve visibility and review progress")
}
