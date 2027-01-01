import AppKit
import CoreText
import SwiftUI

// The menu bar panel, drawn as the window is: the shop sign hangs from the menu bar item,
// with the library under it.

extension RGB {
    var color: Color { Color(.sRGB, red: r, green: g, blue: b, opacity: 1) }
}

/// The window's heading font, from Flutter's own assets.
enum Sora {
    private static let loaded: Bool = {
        let file = Bundle.main.bundleURL.appendingPathComponent(
            "Contents/Frameworks/App.framework/Resources/flutter_assets/assets/fonts/Sora-SemiBold.ttf")
        return CTFontManagerRegisterFontsForURL(file as CFURL, .process, nil)
    }()

    static func font(_ size: CGFloat) -> Font {
        loaded ? .custom("Sora-SemiBold", fixedSize: size) : .system(size: size, weight: .bold)
    }
}

struct MenuPanel: View {
    @ObservedObject var model: MenuPanelModel
    /// Told the panel's size whenever it changes.
    let resized: (CGSize) -> Void

    var body: some View {
        let p = model.palette
        VStack(spacing: 0) {
            SignBoard(sign: model.status.sign, palette: p, run: model.run)
            TabStrip(model: model)
            ScrollView(.vertical) {
                card.padding(1) // the border isn't cut off
            }
            .padding(.horizontal, -1) // as wide as the sign
            .frame(maxHeight: max(model.room - 290, 200))
            .fixedSize(horizontal: false, vertical: true)
            foot
        }
        .padding(.horizontal, 13)
        .padding(.bottom, 13)
        .frame(width: StatusPanel.width)
        .fixedSize(horizontal: false, vertical: true)
        .background(p.bg.color)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(p.buttonBorder.color))
        .background(GeometryReader { g in
            Color.clear
                .onAppear { resized(g.size) }
                .onChange(of: g.size) { resized($0) }
        })
        .frame(maxHeight: .infinity, alignment: .top)
        .font(.system(size: 13))
        .foregroundColor(p.tx.color)
        .environment(\.colorScheme, p.dark ? .dark : .light)
        .tint(p.accent.color)
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 0) {
            switch model.tab {
            case .shop: ShopTab(model: model)
            case .devices: DevicesTab(model: model)
            case .folders: FoldersTab(model: model)
            }
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(model.palette.card.color)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(model.palette.hair.color))
    }

    private var foot: some View {
        VStack(spacing: 8) {
            Text(model.uptime)
                .font(.system(size: 12))
                .foregroundColor(model.palette.t2.color)
            if let version = model.update {
                PanelButton(Updater.menuTitle(available: version), model.palette, wide: true) { model.checkForUpdates() }
            }
            HStack(spacing: 7) {
                PanelButton("Open LCS", model.palette, primary: true, wide: true) { model.go(nil) }
                    .keyboardShortcut("o")
                PanelButton("Settings…", model.palette, wide: true) { model.go(.settings) }
                    .keyboardShortcut(",")
                PanelButton("Quit", model.palette, wide: true) { model.quit() }
                    .keyboardShortcut("q")
                    .accessibilityLabel("Quit LCS")
            }
        }
        .padding(.top, 9)
    }
}

// MARK: the sign

private struct SignBoard: View {
    let sign: PanelSign
    let palette: ShopPalette
    let run: (PanelAction) -> Void
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var swing = 0.0

    var body: some View {
        let cream = ShopPalette.onSign.color
        let board = (sign.open ? palette.sign : palette.closedSign).color
        VStack(spacing: 0) {
            Chain()
                .stroke(palette.t2.color, lineWidth: 2)
                .overlay(alignment: .top) { Circle().fill(palette.t2.color).frame(width: 8, height: 8) }
                .frame(height: 26)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 7) {
                    Text(sign.word)
                        .font(Sora.font(34))
                        .tracking(-1)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .accessibilityLabel(sign.spoken)
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 4)
                    ForEach(sign.buttons, id: \.title) { b in
                        Button(b.title) { run(b.action) }
                            .buttonStyle(SignButtonStyle(filled: b.filled, ink: sign.open ? board : ShopPalette.ink.color))
                            .fixedSize()
                    }
                }
                Text(sign.line)
                    .fontWeight(.semibold)
                    .fixedSize(horizontal: false, vertical: true)
                if let progress = sign.progress {
                    Bar(value: progress, fill: cream, back: cream.opacity(0.25), height: 4)
                        .padding(.top, 6)
                        .accessibilityHidden(true) // the line says it
                }
            }
            .padding(.horizontal, 13)
            .padding(.top, 7)
            .padding(.bottom, 11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(cream, lineWidth: 1.5))
            .padding(5)
            .foregroundColor(cream)
            .background(board)
            .clipShape(RoundedRectangle(cornerRadius: 12))
        }
        .rotationEffect(.degrees(swing), anchor: .top)
        // Turned over, it swings to rest.
        .onChange(of: sign.word) { _ in
            guard !still else { return }
            swing = 2.5
            withAnimation(.interpolatingSpring(stiffness: 90, damping: 5)) { swing = 0 }
        }
    }
}

private struct Chain: Shape {
    func path(in r: CGRect) -> Path {
        Path { p in
            p.move(to: CGPoint(x: r.width * 0.255, y: r.maxY))
            p.addLine(to: CGPoint(x: r.midX, y: r.minY + 3))
            p.addLine(to: CGPoint(x: r.width * 0.745, y: r.maxY))
        }
    }
}

private struct SignButtonStyle: ButtonStyle {
    let filled: Bool
    let ink: Color

    func makeBody(configuration: Configuration) -> some View {
        let cream = ShopPalette.onSign.color
        let shape = RoundedRectangle(cornerRadius: 7)
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .lineLimit(1)
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .foregroundColor(filled ? ink : cream)
            .background(shape.fill(filled ? cream : cream.opacity(configuration.isPressed ? 0.2 : 0.001)))
            .overlay(shape.strokeBorder(cream, lineWidth: 1.5))
            .opacity(filled && configuration.isPressed ? 0.8 : 1)
            .contentShape(shape)
    }
}

// MARK: the tabs

private struct TabStrip: View {
    @ObservedObject var model: MenuPanelModel

    var body: some View {
        let p = model.palette
        HStack(spacing: 3) {
            ForEach(Array(MenuPanelModel.Tab.allCases.enumerated()), id: \.element) { i, tab in
                let on = model.tab == tab
                let alert = tab == .folders && !model.status.offline.isEmpty
                Button { model.tab = tab } label: {
                    HStack(spacing: 6) {
                        Image(systemName: tab.symbol).font(.system(size: 13, weight: .medium))
                        Text(tab.title).font(.system(size: 12.5, weight: .semibold))
                        if alert { Circle().fill((on ? p.onAccent : p.warn).color).frame(width: 7, height: 7) }
                    }
                    .foregroundColor((on ? p.onAccent : p.t2).color)
                    .frame(maxWidth: .infinity, minHeight: 30)
                    .background(RoundedRectangle(cornerRadius: 7).fill(on ? p.accent.color : p.well.color))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .keyboardShortcut(KeyEquivalent(Character("\(i + 1)")))
                .accessibilityLabel(alert ? "\(tab.title), a folder is offline" : tab.title)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(3)
        .background(RoundedRectangle(cornerRadius: 10).fill(p.well.color))
        .padding(.vertical, 11)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Tabs")
    }
}

private extension MenuPanelModel.Tab {
    var title: String {
        switch self {
        case .shop: return "Shop"
        case .devices: return "Devices"
        case .folders: return "Folders"
        }
    }
    var symbol: String {
        switch self {
        case .shop: return "house"
        case .devices: return "ipad"
        case .folders: return "folder"
        }
    }
}

// MARK: Shop

private struct ShopTab: View {
    @ObservedObject var model: MenuPanelModel

    var body: some View {
        let p = model.palette
        let devices = model.devices
        let reading = devices.filter(\.reading)
        let last = devices.filter { $0.readAt != nil }.max { $0.lastUsed < $1.lastUsed }
        ForEach(model.status.warnings(series: PanelWords.seriesByFolder(model.facts)), id: \.title) { w in
            InfoRow(symbol: "exclamationmark.triangle", tint: p.warn, title: w.title, line: w.line, palette: p) {
                if let b = w.button { PanelButton(b.title, p) { model.run(b.action) } }
            }
            Rule(palette: p)
        }
        Heading(reading.isEmpty && last != nil ? "Last read" : "Reading now", model: model)
        if !reading.isEmpty {
            VStack(alignment: .leading, spacing: 9) {
                ForEach(reading.prefix(3)) { ReaderRow(device: $0, model: model) }
                if reading.count > 3 {
                    Quiet("And \(PanelWords.count(reading.count - 3, "more device")).", palette: p)
                }
            }
        } else if let last {
            ReaderRow(device: last, model: model)
        } else {
            Quiet(model.facts == nil ? "What your devices read shows here." : "Nobody is reading a comic right now.", palette: p)
        }
        if let facts = model.facts {
            Rule(palette: p)
            Tiles(facts: facts, palette: p)
            // Not while something needs doing, as in the drawings.
            let shelf = model.status.isUp && model.status.offline.isEmpty && !facts.just_in.isEmpty
            if shelf {
                Rule(palette: p)
                Heading("Just in", model: nil)
                Shelf(series: facts.just_in, model: model)
            }
            if model.status.isUp, let review = PanelWords.review(facts.review) {
                Button { model.go(.inbox) } label: {
                    InfoRow(symbol: "tray", tint: p.t2, title: review.title, line: review.line, palette: p) {
                        Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold))
                            .foregroundColor(p.t2.color).accessibilityHidden(true)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.top, shelf ? 8 : 12)
                .accessibilityHint("Opens the Inbox")
            }
        }
    }
}

/// A comic on a device: how far it is, or when it was read.
private struct ReaderRow: View {
    let device: PanelDevice
    @ObservedObject var model: MenuPanelModel

    var body: some View {
        let p = model.palette
        HStack(spacing: 11) {
            Cover(image: device.comicID.flatMap { model.covers[MenuPanelModel.cover(comic: $0)] }, width: 38, palette: p)
            VStack(alignment: .leading, spacing: 2) {
                Text(device.title ?? "").fontWeight(.semibold).lineLimit(2)
                HStack(spacing: 4) {
                    Image(systemName: device.kind.symbol).font(.system(size: 11))
                    Text(line)
                }
                .font(.system(size: 12))
                .foregroundColor(p.t2.color)
                if device.reading {
                    HStack(spacing: 9) {
                        Bar(value: Double(device.percent) / 100, fill: p.accent.color, back: p.well.color, height: 5)
                        Text("\(device.percent)%").font(.system(size: 12, weight: .semibold).monospacedDigit())
                    }
                    .padding(.top, 1)
                }
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(device.title ?? ""). \(line)")
    }

    private var line: String {
        device.reading ? "\(device.name), page \(device.page) of \(device.total)"
            : "\(device.name), \(PanelWords.when(device.lastUsed, now: model.now))"
    }
}

extension PanelDevice.Kind {
    var symbol: String {
        switch self {
        case .pad: return "ipad"
        case .phone: return "iphone"
        case .mac: return "desktopcomputer"
        }
    }
}

private struct Tiles: View {
    let facts: NowFacts
    let palette: ShopPalette

    var body: some View {
        let bars = PanelWords.week(facts), most = max(bars.map(\.pages).max() ?? 0, 1)
        let sum = bars.reduce(0) { $0 + $1.pages }
        HStack(alignment: .bottom, spacing: 13) {
            number(facts.series, "series on the shelves")
                .frame(width: 104, alignment: .leading)
            HStack(alignment: .bottom, spacing: 8) {
                number(sum, "pages this week")
                Spacer(minLength: 0)
                HStack(alignment: .bottom, spacing: 3) {
                    ForEach(bars) { b in
                        VStack(spacing: 2) {
                            UnevenTop().fill(palette.accent.color.opacity(b.today ? 1 : 0.5))
                                .frame(height: max(2, CGFloat(b.pages) / CGFloat(most) * 26))
                            Text(b.letter).font(.system(size: 9)).foregroundColor(palette.t2.color)
                        }
                        .frame(width: 9)
                    }
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(sum) pages this week. "
                + bars.map { "\($0.today ? "Today" : $0.day) \($0.pages)" }.joined(separator: ", "))
        }
        .overlay(alignment: .leading) {
            Rectangle().fill(palette.hair.color).frame(width: 1).padding(.vertical, -12).offset(x: 110)
        }
    }

    private func number(_ n: Int, _ what: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(n.formatted()).font(Sora.font(25)).tracking(-0.5).lineLimit(1).minimumScaleFactor(0.6)
            Text(what).font(.system(size: 12)).foregroundColor(palette.t2.color)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Rounded at the top only: it stands on its day.
private struct UnevenTop: Shape {
    func path(in r: CGRect) -> Path {
        let k = min(2, r.height / 2)
        return Path { p in
            p.move(to: CGPoint(x: r.minX, y: r.maxY))
            p.addLine(to: CGPoint(x: r.minX, y: r.minY + k))
            p.addQuadCurve(to: CGPoint(x: r.minX + k, y: r.minY), control: CGPoint(x: r.minX, y: r.minY))
            p.addLine(to: CGPoint(x: r.maxX - k, y: r.minY))
            p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY + k), control: CGPoint(x: r.maxX, y: r.minY))
            p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
            p.closeSubpath()
        }
    }
}

/// The newest series on the window's wooden shelf.
private struct Shelf: View {
    let series: [NowFacts.Series]
    @ObservedObject var model: MenuPanelModel

    var body: some View {
        let p = model.palette
        VStack(spacing: 0) {
            HStack(alignment: .bottom, spacing: 8) {
                ForEach(series, id: \.id) { s in
                    Button { model.go(.series(s.id)) } label: {
                        Cover(image: model.covers[MenuPanelModel.cover(series: s.id)], width: 46, palette: p)
                    }
                    .buttonStyle(.plain)
                    .help(s.name)
                    .accessibilityLabel(s.name)
                    .accessibilityHint("Opens it in LCS")
                }
            }
            .padding(.horizontal, 9)
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(spacing: 0) {
                p.plank.color.frame(height: 8)
                p.plankEdge.color.frame(height: 3)
            }
            .clipShape(RoundedRectangle(cornerRadius: 2))
            .accessibilityHidden(true)
        }
        .padding(.top, 4)
        .padding(.bottom, 3)
    }
}

/// The whole cover, never cropped; a blank one until it is there.
private struct Cover: View {
    let image: NSImage?
    let width: CGFloat
    let palette: ShopPalette

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fit)
            } else {
                palette.well.color.aspectRatio(0.65, contentMode: .fit)
            }
        }
        .frame(width: width)
        .clipShape(RoundedRectangle(cornerRadius: 2))
        .shadow(color: .black.opacity(0.35), radius: 1.5, y: 1)
    }
}

// MARK: Devices

private struct DevicesTab: View {
    @ObservedObject var model: MenuPanelModel
    private static let most = 5

    var body: some View {
        let p = model.palette
        let devices = model.devices.filter { $0.kind != .mac }
        Heading("Connect an iPad or iPhone", model: model)
        if !model.status.isUp {
            Quiet("Your scan code shows here once the server is running.", palette: p)
        } else if let url = model.status.urls.first {
            connect
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text(PanelWords.bare(url)).fontWeight(.semibold).textSelection(.enabled)
                    Text("This Mac’s address").font(.system(size: 12)).foregroundColor(p.t2.color)
                }
                .accessibilityElement(children: .combine)
                Spacer(minLength: 8)
                PanelButton("Copy", p) { model.copy(url) }.accessibilityLabel("Copy this Mac’s address")
            }
            .padding(.top, 11)
        } else {
            Quiet("This Mac isn’t on a network right now. Connect it to Wi-Fi, and your scan code shows here.", palette: p)
        }
        Rule(palette: p)
        Heading("Your devices", model: nil)
        if devices.isEmpty {
            Quiet("No iPad or iPhone has connected yet.", palette: p)
        }
        ForEach(devices.prefix(Self.most)) { d in
            InfoRow(symbol: d.kind.symbol, tint: p.t2, title: d.name, line: d.title ?? "No comic read yet", palette: p) {
                if d.reading {
                    Pill("Reading", palette: p, warn: false)
                } else {
                    Text(PanelWords.when(d.lastUsed, now: model.now))
                        .font(.system(size: 12).monospacedDigit())
                        .foregroundColor(p.t2.color)
                        .accessibilityLabel("\(d.readAt == nil ? "Last connected" : "Last read") \(PanelWords.when(d.lastUsed, now: model.now))")
                }
            }
            .accessibilityElement(children: .combine)
        }
        if devices.count > Self.most {
            Quiet("And \(devices.count - Self.most) more.", palette: p)
        }
    }

    private var connect: some View {
        let p = model.palette
        return HStack(spacing: 13) {
            ZStack {
                RoundedRectangle(cornerRadius: 7).fill(Color.white)
                if let code = model.code, let png = ServerChannel.qrPNG(code), let img = NSImage(data: png) {
                    Image(nsImage: img).resizable().interpolation(.none).padding(9)
                        .accessibilityLabel("Scan code for this Mac")
                } else {
                    Image(systemName: "qrcode").font(.system(size: 44)).foregroundColor(.black.opacity(0.25))
                        .accessibilityHidden(true)
                }
            }
            .frame(width: 122, height: 122)
            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(p.hair.color))
            VStack(alignment: .leading, spacing: 9) {
                Text("In SpinRack, pick LCS and tap Scan the code in LCS.")
                    .font(.system(size: 12.5))
                    .foregroundColor(p.t2.color)
                    .fixedSize(horizontal: false, vertical: true)
                if model.passwordInCode {
                    Text(model.codeFailed ? "Couldn’t make the code. Hide it, then try again."
                         : "One scan lets one device in. Until then, anyone who sees the code can get in.")
                        .font(.system(size: 12.5))
                        .foregroundColor(p.t2.color)
                        .fixedSize(horizontal: false, vertical: true)
                    PanelButton(model.codeShown ? "Hide Code" : "Show Code", p) {
                        model.codeShown ? model.hideCode() : model.showCode()
                    }
                } else {
                    Text("You type the password on your device.")
                        .font(.system(size: 12.5))
                        .foregroundColor(p.t2.color)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

// MARK: Folders

private struct FoldersTab: View {
    @ObservedObject var model: MenuPanelModel

    var body: some View {
        let p = model.palette
        let folders = PanelWords.folders(model.status, model.facts)
        Heading("Folders", model: model)
        if folders.isEmpty {
            Quiet("LCS has no comics folder yet.", palette: p)
        }
        ForEach(folders) { f in
            InfoRow(symbol: f.onDrive ? "externaldrive" : "folder", tint: f.online && !f.denied ? p.t2 : p.warn,
                    title: f.name, line: f.line, palette: p) {
                Pill(!f.online ? "Offline" : f.denied ? "Blocked" : "Online", palette: p, warn: !f.online || f.denied)
            }
            .help(f.path)
            .accessibilityElement(children: .combine)
        }
        HStack(spacing: 7) {
            if let retry = model.status.retry { PanelButton(retry.title, p) { model.run(retry.action) } }
            PanelButton("Add Folder…", p) { model.addFolder() }
        }
        .padding(.top, 7)
        if !folders.isEmpty {
            Rule(palette: p)
            let scanning = model.status.state == .scanning || model.scanAsked
            InfoRow(symbol: "arrow.clockwise", tint: p.t2, title: scanTitle, line: scanLine, palette: p) {
                PanelButton(scanning ? "Scanning…" : "Scan Now", p) { model.scanNow() }
                    .disabled(scanning || model.status.state != .running)
            }
        }
    }

    private var scanTitle: String {
        guard let at = model.lastScan else { return "No scan yet" }
        return "Last scan \(PanelWords.when(at, now: model.now))"
    }

    private var scanLine: String? {
        let s = model.status
        if s.state == .scanning { return s.total > 0 ? "\(s.scanned) of \(s.total) series scanned" : "Looking through your comics folders" }
        return PanelWords.date(model.scan?.last_scan_at) == nil ? nil : model.scan?.line
    }
}

// MARK: parts

private struct Heading: View {
    let title: String
    /// Given for a tab's first heading, which has the … menu.
    let model: MenuPanelModel?
    init(_ title: String, model: MenuPanelModel?) { (self.title, self.model) = (title, model) }

    var body: some View {
        HStack {
            Text(title).font(Sora.font(15)).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            if let model { MoreMenu(model: model) }
        }
        .frame(minHeight: 22)
        .padding(.bottom, 7)
    }
}

private struct MoreMenu: View {
    @ObservedObject var model: MenuPanelModel

    var body: some View {
        Menu {
            if model.status.isUp || model.status.state == .starting {
                if model.status.urls.count == 1, let url = model.status.urls.first {
                    Button("Copy Server Address") { model.copy(url) }
                } else if !model.status.urls.isEmpty {
                    Menu("Copy Server Address") {
                        ForEach(model.status.urls, id: \.self) { url in Button(url) { model.copy(url) } }
                    }
                }
            }
            Button("Show Logs") { model.run(.showLogs) }
            Divider()
            Button(Updater.menuTitle(available: model.update)) { model.checkForUpdates() }
            Button("About LCS") { model.go(.about) }
        } label: {
            Image(systemName: "ellipsis").font(.system(size: 14, weight: .bold))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .tint(model.palette.t2.color) // the menu's label takes no other colour
        .fixedSize()
        .accessibilityLabel("More")
    }
}

private struct InfoRow<Trailing: View>: View {
    let symbol: String
    let tint: RGB
    let title: String
    let line: String?
    let palette: ShopPalette
    @ViewBuilder let trailing: () -> Trailing

    var body: some View {
        HStack(spacing: 10) {
            HStack(alignment: .top, spacing: 10) { // the icon beside the title, however long the line
                Image(systemName: symbol).font(.system(size: 15)).foregroundColor(tint.color)
                    .frame(width: 18).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).fontWeight(.semibold).fixedSize(horizontal: false, vertical: true)
                    if let line {
                        Text(line).font(.system(size: 12)).foregroundColor(palette.t2.color)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            Spacer(minLength: 0)
            trailing().layoutPriority(1)
        }
        .padding(.vertical, 5)
    }
}

private struct PanelButton: View {
    let title: String
    let palette: ShopPalette
    let primary, wide: Bool
    let action: () -> Void

    init(_ title: String, _ palette: ShopPalette, primary: Bool = false, wide: Bool = false, action: @escaping () -> Void) {
        (self.title, self.palette, self.primary, self.wide, self.action) = (title, palette, primary, wide, action)
    }

    var body: some View {
        Button(title, action: action).buttonStyle(PanelButtonStyle(palette: palette, primary: primary, wide: wide))
    }
}

private struct PanelButtonStyle: ButtonStyle {
    let palette: ShopPalette
    let primary, wide: Bool
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 7)
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .lineLimit(1)
            .padding(.horizontal, wide ? 4 : 11)
            .padding(.vertical, wide ? 6 : 4)
            .frame(maxWidth: wide ? .infinity : nil)
            .fixedSize(horizontal: !wide, vertical: true)
            .foregroundColor((primary ? palette.onAccent : palette.tx).color)
            .background(shape.fill((primary ? palette.accent : palette.button).color))
            .overlay(shape.strokeBorder((primary ? palette.accent : palette.buttonBorder).color))
            .opacity(enabled ? configuration.isPressed ? 0.75 : 1 : 0.5)
            .contentShape(shape)
    }
}

private struct Pill: View {
    let text: String
    let palette: ShopPalette
    let warn: Bool
    init(_ text: String, palette: ShopPalette, warn: Bool) { (self.text, self.palette, self.warn) = (text, palette, warn) }

    var body: some View {
        Text(text)
            .font(.system(size: 11.5, weight: .semibold))
            .fixedSize()
            .padding(.horizontal, 9)
            .padding(.vertical, 2)
            .foregroundColor((warn ? palette.warn : palette.onAccent).color)
            .background(Capsule().fill(warn ? Color.clear : palette.accent.color))
            .overlay(Capsule().strokeBorder(warn ? palette.warn.color : Color.clear, lineWidth: 1.5))
    }
}

private struct Bar: View {
    let value: Double
    let fill, back: Color
    let height: CGFloat

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(back)
                Capsule().fill(fill).frame(width: g.size.width * min(max(value, 0), 1))
            }
        }
        .frame(height: height)
    }
}

/// A line across the card.
private struct Rule: View {
    let palette: ShopPalette
    var body: some View {
        palette.hair.color.frame(height: 1).padding(.horizontal, -13).padding(.vertical, 12).accessibilityHidden(true)
    }
}

private struct Quiet: View {
    let text: String
    let palette: ShopPalette
    init(_ text: String, palette: ShopPalette) { (self.text, self.palette) = (text, palette) }

    var body: some View {
        Text(text).font(.system(size: 12.5)).foregroundColor(palette.t2.color)
            .fixedSize(horizontal: false, vertical: true)
    }
}
