import SwiftUI
import AppKit

enum CenterSection: String, CaseIterable {
    case overview = "学习概览"
    case bookmarks = "我的收藏"
    case all = "全部单词"
    case settings = "偏好设置"

    var icon: String {
        switch self {
        case .overview: return "chart.bar.fill"
        case .bookmarks: return "bookmark"
        case .all: return "books.vertical"
        case .settings: return "gearshape"
        }
    }
}

private final class CenterWindow: NSWindow {
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command {
            switch event.charactersIgnoringModifiers {
            case "w": performClose(nil); return true
            case "q": NSApp.terminate(nil); return true
            case "c": return NSApp.sendAction(#selector(NSText.copy(_:)), to: nil, from: self)
            case "v": return NSApp.sendAction(#selector(NSText.paste(_:)), to: nil, from: self)
            case "a": return NSApp.sendAction(#selector(NSText.selectAll(_:)), to: nil, from: self)
            case "x": return NSApp.sendAction(#selector(NSText.cut(_:)), to: nil, from: self)
            default: break
            }
        }
        return super.performKeyEquivalent(with: event)
    }
}

extension Desktop {
    @objc func openCenter() {
        if let window = centerWindow {
            if window.isMiniaturized { window.deminiaturize(nil) }
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        restorePanel = panel.isVisible
        panel.orderOut(nil)
        section = .overview
        dayOffset = 0
        query = ""
        let window = CenterWindow(contentRect: NSMakeRect(0,0,846,620),
                                  styleMask:[.titled,.closable,.miniaturizable,.resizable,.fullSizeContentView],
                                  backing:.buffered, defer:false)
        window.title = "桌词 · 个人中心"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.isOpaque = false
        window.backgroundColor = .clear
        let effect = NSVisualEffectView(frame: window.contentView!.bounds)
        effect.material = .sidebar
        effect.blendingMode = .behindWindow
        effect.state = .active
        let host = NSHostingView(rootView: PersonalCenter(app:self).ignoresSafeArea())
        host.frame = effect.bounds
        host.autoresizingMask = [.width, .height]
        effect.addSubview(host)
        window.contentView = effect
        window.minSize = NSSize(width: 760, height: 556)
        window.center()
        if !CommandLine.arguments.contains("--check") {
            window.setFrameAutosaveName("PersonalCenter")
        }
        centerWindow = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps:true)
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow, window === centerWindow else { return }
        centerWindow = nil
        if restorePanel { showCard() }
    }

    func choose(_ target: CenterSection) {
        section = target
        query = ""
    }

    func returnToCard(_ index: Int? = nil) {
        if let index {
            guard go(index) else { return }
        } else {
            card.history = false
            card.updateContent()
        }
        showCard()
    }

    var libraryIndices: [Int] {
        deck.libraryIndices(bookmarksOnly: section == .bookmarks, query: query)
    }
}

struct PersonalCenter: View {
    @ObservedObject var app: Desktop
    @Environment(\.colorScheme) private var scheme
    private var dark: Bool { scheme == .dark }
    private var log: StudyLog { app.deck.log }
    private var accent: Color { dark ? Color(red:1,green:0.64,blue:0.26) : Color(red:0.88,green:0.38,blue:0.05) }
    private var surface: Color { dark ? Color(white:0.115) : Color(white:0.985) }

    var body: some View {
        HStack(spacing:0) {
            sidebar
            Divider()
            VStack(alignment:.leading, spacing:0) {
                HStack {
                    Text(app.section.rawValue).font(.system(size:23,weight:.bold))
                    Spacer()
                    Button { app.returnToCard() } label: {
                        HStack(spacing:6) {
                            Image(systemName:"rectangle.on.rectangle")
                            Text("回到词卡")
                        }.font(.system(size:12,weight:.medium))
                        .padding(.horizontal,13).frame(height:30)
                        .background(.primary.opacity(0.075), in:Capsule())
                    }.buttonStyle(.plain)
                }.padding(.top,34).padding(.bottom,21)
                switch app.section {
                case .overview: overview(Date())
                case .bookmarks, .all: library
                case .settings: preferences
                }
            }
            .padding(.horizontal,30).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
            .background(surface)
        }
        .font(.system(size:13))
        .tint(accent)
        .environment(\.locale, Locale(identifier:"zh_CN"))
    }

    private var sidebar: some View {
        VStack(alignment:.leading, spacing:5) {
            HStack(spacing:11) {
                Image(systemName:"book.fill").font(.system(size:19,weight:.medium)).foregroundStyle(.white)
                    .frame(width:40,height:40)
                    .background(LinearGradient(colors:[Color(red:1,green:0.72,blue:0.28),.orange],startPoint:.topLeading,endPoint:.bottomTrailing),
                                in:RoundedRectangle(cornerRadius:12))
                VStack(alignment:.leading,spacing:2) {
                    Text("桌词").font(.system(size:17,weight:.bold))
                    Text("个人中心").font(.system(size:11)).foregroundStyle(.secondary)
                }
            }.padding(.leading,9).padding(.top,48).padding(.bottom,23)
            ForEach(CenterSection.allCases,id:\.self) { target in
                if target == .settings { Spacer(minLength:12) }
                let active = app.section == target
                Button { app.choose(target) } label: {
                    HStack(spacing:7) {
                        Image(systemName:target.icon).frame(width:18).foregroundColor(active ? accent : .secondary)
                        Text(target.rawValue).fontWeight(active ? .semibold : .regular).fixedSize()
                        Spacer()
                        if target == .bookmarks || target == .all {
                            let count = target == .all ? app.deck.words.count : app.deck.bookmarkCount
                            Text(String(count)).font(.system(size:12)).foregroundStyle(.secondary)
                        }
                    }
                    .padding(.horizontal,12).frame(height:36)
                    .background(active ? Color.primary.opacity(0.085) : .clear, in:RoundedRectangle(cornerRadius:10))
                    .contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
        }
        .padding(.horizontal,12).padding(.bottom,16).frame(width:194)
        .background(dark ? Color.black.opacity(0.10) : Color.white.opacity(0.13))
    }

    private func metric(_ label: String, _ number: Int, _ unit: String, _ symbol: String) -> some View {
        VStack(alignment:.leading,spacing:7) {
            HStack(spacing:6) {
                Image(systemName:symbol).foregroundColor(accent)
                Text(label).foregroundColor(.secondary)
            }.font(.system(size:12,weight:.medium))
            HStack(alignment:.firstTextBaseline,spacing:7) {
                Text(String(number)).font(.system(size:30,weight:.semibold,design:.rounded))
                Text(unit).foregroundStyle(.secondary)
            }
        }.frame(maxWidth:.infinity,alignment:.leading)
    }

    private func overview(_ today: Date) -> some View {
        let selected = log.offset(app.dayOffset, from: today)
        let result = Result { try app.deck.studiedIndices(on: selected) }
        return VStack(alignment:.leading,spacing:0) {
            HStack(spacing:22) {
                metric("今日已背",log.count(today),"词","checkmark.circle.fill")
                Divider().frame(height:40)
                metric("连续学习",log.streak(today),"天","flame.fill")
                Divider().frame(height:40)
                metric("累计学习",log.totalDays,"天","calendar")
            }.padding(.horizontal,6).padding(.bottom,20)
            chart(today)
            HStack(spacing:8) {
                Text(app.dayOffset == 0 ? "今天背过的词" : dateTitle(selected)).font(.system(size:15,weight:.semibold))
                Text("\(log.count(selected)) 词").foregroundStyle(.secondary).font(.system(size:12))
                if case .success(let indices) = result, indices.count < log.count(selected) {
                    Text("其中 \(log.count(selected) - indices.count) 词不在当前词库").font(.caption).foregroundStyle(.secondary)
                }
            }.padding(.top,21).padding(.bottom,10)
            switch result {
            case .failure(let error):
                Text("无法读取当天的学习记录。\(error.localizedDescription)").foregroundStyle(.secondary)
            case .success(let indices):
                rows(indices, empty: log.count(selected) > 0 ? "当天的词不在当前词库中" : app.dayOffset == 0 ? "翻过第一张词卡后，单词会出现在这里" : "这天没有背词记录")
            }
        }
    }

    private func dateTitle(_ date: Date) -> String {
        let parts = Calendar(identifier:.gregorian).dateComponents([.year,.month,.day],from:date)
        return "\(parts.year!)年\(parts.month!)月\(parts.day!)日"
    }

    private func chart(_ today: Date) -> some View {
        let page = -app.dayOffset / 7
        let days = log.week(page,today:today)
        let maximum = max(days.map(\.count).max() ?? 0,1)
        return VStack(alignment:.leading,spacing:10) {
            HStack(spacing:12) {
                Text("每日词数").font(.system(size:14,weight:.semibold))
                Spacer()
                Button { app.dayOffset = 0 } label: { Text("今天").font(.system(size:12)) }
                    .buttonStyle(.plain).disabled(app.dayOffset == 0)
                Button { app.dayOffset = -7*(page+1) } label: { Image(systemName:"chevron.left").frame(width:18,height:18) }
                    .buttonStyle(.plain).help("前七天").disabled(!log.canGoBack(page,today:today))
                Button { app.dayOffset = -7*(page-1) } label: { Image(systemName:"chevron.right").frame(width:18,height:18) }
                    .buttonStyle(.plain).help("后七天").disabled(page == 0)
            }
            HStack(spacing:4) {
                ForEach(0..<7, id:\.self) { i in
                    let offset = i - 6 - page*7
                    let active = app.dayOffset == offset
                    let number = days[i].count
                    Button { app.dayOffset = offset } label: {
                        VStack(spacing:5) {
                            Spacer(minLength:0)
                            Text(String(number)).font(.system(size:12,weight:.semibold,design:.rounded))
                            RoundedRectangle(cornerRadius:5)
                                .fill(active ? accent : Color.primary.opacity(number > 0 ? 0.24 : 0.12))
                                .frame(width:24,height:max(3,CGFloat(number)*62/CGFloat(maximum)))
                            Text(days[i].label).font(.system(size:12,weight:active ? .semibold : .regular))
                        }.frame(maxWidth:.infinity).frame(height:110)
                         .foregroundColor(active ? accent : .secondary).contentShape(Rectangle())
                    }.buttonStyle(.plain).help("查看\(days[i].label)背过的单词")
                }
            }
        }.padding(.horizontal,18).padding(.vertical,14)
         .background(Color.primary.opacity(0.045),in:RoundedRectangle(cornerRadius:16))
    }

    private var library: some View {
        let indices = app.libraryIndices
        let empty = app.query.isEmpty ? "点击词卡上的书签，把想复习的词放到这里" : "没有匹配的单词"
        return VStack(alignment:.leading,spacing:14) {
            HStack(spacing:12) {
                searchField(count: indices.count)
                if app.section == .bookmarks {
                    Button {
                        app.startReview(query: app.query)
                    } label: {
                        Label(app.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "复习收藏" : "复习结果",
                              systemImage: "play.fill")
                            .font(.system(size:13, weight:.medium))
                    }
                    .buttonStyle(.borderedProminent).controlSize(.large)
                    .disabled(indices.isEmpty)
                    .help(app.deck.isReviewing ? "用当前列表重新开始复习" : "依次复习当前列表，结束后回到原词卡")
                }
            }
            rows(indices,empty:empty)
        }
    }

    private func searchField(count: Int) -> some View {
        HStack(spacing:9) {
            Image(systemName:"magnifyingglass").foregroundStyle(.secondary)
            TextField("搜索单词或中文释义",text:$app.query).textFieldStyle(.plain)
            if !app.query.isEmpty {
                Button { app.query = "" } label: { Image(systemName:"xmark.circle.fill").foregroundStyle(.secondary) }
                    .buttonStyle(.plain).help("清除搜索")
            }
            Text("\(count) 词").foregroundStyle(.secondary).font(.system(size:12))
        }.padding(.horizontal,12).frame(height:36)
         .background(Color.primary.opacity(0.055),in:RoundedRectangle(cornerRadius:10))
    }

    @ViewBuilder
    private func rows(_ indices: [Int], empty: String) -> some View {
        if indices.isEmpty {
            VStack(spacing:12) {
                Image(systemName:app.section == .overview ? "calendar" : "book").font(.system(size:25))
                Text(empty)
            }.foregroundStyle(.secondary).frame(maxWidth:.infinity,maxHeight:.infinity)
        } else {
            ScrollView {
                LazyVStack(spacing:0) {
                    ForEach(indices,id:\.self) { index in
                        let word = app.deck.words[index]
                        let saved = app.deck.saved.contains(word.english)
                        Divider()
                        HStack(spacing:12) {
                            Button { app.returnToCard(index) } label: {
                                HStack(spacing:8) {
                                    VStack(alignment:.leading,spacing:3) {
                                        Text(word.english).font(.system(size:15,weight:.semibold))
                                        Text("/\(word.ipa)/").font(.system(size:12)).foregroundStyle(.secondary)
                                    }.lineLimit(1).minimumScaleFactor(0.73).frame(width:164,alignment:.leading)
                                    Text(word.definition).lineLimit(2).multilineTextAlignment(.leading)
                                        .foregroundStyle(.secondary).help(word.definition)
                                    Spacer(minLength:0)
                                }.frame(height:56).contentShape(Rectangle())
                            }.buttonStyle(.plain).help("在桌面词卡中打开 \(word.english)\n\(word.definition)")
                            Button { app.speak(word) } label: { Image(systemName:"speaker.wave.2").frame(width:24,height:30) }
                                .buttonStyle(.plain).foregroundStyle(.secondary).help("播放发音")
                            Button { app.mark(word) } label: {
                                Image(systemName:saved ? "bookmark.fill" : "bookmark")
                                    .foregroundColor(saved ? accent : .secondary).frame(width:24,height:30)
                            }.buttonStyle(.plain).help(saved ? "取消收藏" : "收藏")
                        }.padding(.horizontal,4)
                    }
                }
            }.id("\(app.section.rawValue)-\(app.dayOffset)-\(app.query)")
        }
    }

    private var preferences: some View {
        VStack(alignment:.leading,spacing:20) {
            Toggle("词卡保持置顶",isOn:Binding(get:{app.pinned},set:{ if $0 != app.pinned { app.togglePin() } }))
                .toggleStyle(.switch).frame(maxWidth:.infinity,alignment:.leading)
            Divider()
            HStack(spacing:18) {
                Text("发音速度")
                Picker("发音速度",selection:$app.speechRate) {
                    Text("慢速").tag(Float(0.32))
                    Text("标准").tag(Float(0.43))
                    Text("快速").tag(Float(0.52))
                }.pickerStyle(.segmented).labelsHidden().frame(width:200)
                Button("试听") { app.speak(app.deck.word) }
            }
            Divider()
            Label("学习记录和收藏保存在这台 Mac 上。",systemImage:"internaldrive")
                .font(.system(size:12)).foregroundStyle(.secondary)
            Spacer()
        }
    }
}
