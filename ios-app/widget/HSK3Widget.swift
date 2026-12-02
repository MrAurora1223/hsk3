// Widget "Từ hay quên" cho app HSK 3 (WidgetKit + SwiftUI, iOS 17+).
// Màn hình chính: nhỏ / vừa / lớn. Màn hình khoá: vòng tròn, chữ nhật, một dòng.
// Dữ liệu: 10 từ hay quên trong file tóm tắt mà app đẩy lên gist (hsk3-summary.json → weak);
// mất mạng thì dùng bản đã lưu lần trước; chưa có từ hay quên thì lấy các từ vừa học theo lịch (bắt đầu 30/11/2026).
// Chữ Hán vẽ bằng nét Khải (dữ liệu nét giống trong app) trên ô 田字格.
// Chạm: hsk3://word?w=<chữ> mở thẻ từ; hsk3://review?w=a,b,c ôn đúng các từ đó.

import WidgetKit
import SwiftUI
import AppIntents

// MARK: - Dữ liệu nhúng (widgetdata.json)

struct WordInfo {
    let w: String       // chữ Hán
    let py: String      // pinyin như trong sách (có dấu cách)
    let sy: [String]    // từng âm tiết có dấu
    let hv: String      // Hán Việt
    let vi: String      // nghĩa
    let book: Int
    let lesson: Int
    let day: Int        // ngày học trong lộ trình
}

final class Store {
    static let shared = Store()
    var words: [WordInfo] = []
    var byWord: [String: WordInfo] = [:]
    var strokes: [String: [String]] = [:]
    var start: Date = Date()

    private init() {
        guard let url = Bundle.main.url(forResource: "widgetdata", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        if let arr = obj["words"] as? [[Any]] {
            for a in arr where a.count >= 8 {
                let wi = WordInfo(w: a[0] as? String ?? "", py: a[1] as? String ?? "",
                                  sy: (a[2] as? String ?? "").split(separator: "|").map(String.init),
                                  hv: a[3] as? String ?? "", vi: a[4] as? String ?? "",
                                  book: (a[5] as? NSNumber)?.intValue ?? 0, lesson: (a[6] as? NSNumber)?.intValue ?? 0,
                                  day: (a[7] as? NSNumber)?.intValue ?? 0)
                words.append(wi)
                if byWord[wi.w] == nil { byWord[wi.w] = wi }
            }
        }
        strokes = obj["g"] as? [String: [String]] ?? [:]
        var c = DateComponents(); c.year = 2026; c.month = 11; c.day = 30
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh") ?? .current
        start = cal.date(from: c) ?? Date()
    }

    /// Ngày N trong lộ trình (Ngày 1 = 30/11/2026)
    func dayN(_ d: Date = Date()) -> Int {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh") ?? .current
        let n = cal.dateComponents([.day], from: cal.startOfDay(for: start), to: cal.startOfDay(for: d)).day ?? 0
        return n + 1
    }
}

// MARK: - Từ hiển thị

struct Card: Hashable {
    let w: String
    let py: String
    let sy: [String]
    let vi: String
    let hv: String
    let lesson: String
    let lapses: Int
}

func makeCard(w: String, py: String?, vi: String?, lapses: Int) -> Card {
    let info = Store.shared.byWord[w]
    let p = (py?.isEmpty == false ? py! : info?.py) ?? ""
    let sy = info?.sy ?? p.split(separator: " ").map(String.init)
    let les = info.map { "HSK \($0.book) B\($0.lesson)" } ?? ""
    return Card(w: w, py: p, sy: sy, vi: (vi?.isEmpty == false ? vi! : info?.vi) ?? "", hv: info?.hv ?? "", lesson: les, lapses: lapses)
}

// MARK: - Lấy dữ liệu từ gist

enum Feed {
    static let gist = "https://api.github.com/gists/ff92db5a53fa05da7072c9dca262528b"
    static let cacheKey = "hsk3.weak.v1"
    static let cacheTime = "hsk3.weak.time"

    /// trả về (danh sách từ hay quên, true nếu là từ hay quên thật)
    static func load() async -> ([Card], Bool) {
        if let fresh = await fetch() {
            if let d = try? JSONSerialization.data(withJSONObject: fresh) {
                UserDefaults.standard.set(d, forKey: cacheKey)
                UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: cacheTime)
            }
            let cards = parse(fresh)
            if !cards.isEmpty { return (cards, true) }
        } else if let d = UserDefaults.standard.data(forKey: cacheKey),
                  let old = try? JSONSerialization.jsonObject(with: d) as? [[String: Any]] {
            let cards = parse(old)
            if !cards.isEmpty { return (cards, true) }
        }
        return (recent(), false)
    }

    static func parse(_ arr: [[String: Any]]) -> [Card] {
        arr.compactMap { o in
            guard let w = o["w"] as? String, !w.isEmpty else { return nil }
            return makeCard(w: w, py: o["py"] as? String, vi: o["nghia"] as? String, lapses: (o["lapses"] as? NSNumber)?.intValue ?? 0)
        }
    }

    /// chưa có từ hay quên: 10 từ học gần nhất theo lịch
    static func recent() -> [Card] {
        let n = max(1, Store.shared.dayN())
        let ws = Store.shared.words.filter { $0.day <= n }
        let pick = ws.suffix(10).reversed()
        let list = pick.isEmpty ? Array(Store.shared.words.prefix(6)) : Array(pick)
        return list.map { makeCard(w: $0.w, py: $0.py, vi: $0.vi, lapses: 0) }
    }

    static func fetch() async -> [[String: Any]]? {
        guard let url = URL(string: gist) else { return nil }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        guard let res = try? await URLSession.shared.data(for: req),
              (res.1 as? HTTPURLResponse)?.statusCode == 200,
              let g = try? JSONSerialization.jsonObject(with: res.0) as? [String: Any],
              let files = g["files"] as? [String: Any],
              let f = files["hsk3-summary.json"] as? [String: Any] else { return nil }
        var content = f["content"] as? String ?? ""
        if (f["truncated"] as? Bool) == true, let raw = f["raw_url"] as? String, let ru = URL(string: raw),
           let r2 = try? await URLSession.shared.data(from: ru), let s = String(data: r2.0, encoding: .utf8) { content = s }
        guard let cd = content.data(using: .utf8),
              let sum = try? JSONSerialization.jsonObject(with: cd) as? [String: Any] else { return nil }
        return sum["weak"] as? [[String: Any]] ?? []
    }
}

// MARK: - Cấu hình: widget thứ mấy (để 2 widget nhỏ đặt cạnh nhau hiện 2 từ khác nhau)

struct OffsetIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Từ hay quên"
    static var description = IntentDescription("Chọn bắt đầu từ từ thứ mấy, để 2 widget cạnh nhau hiện 2 từ khác nhau.")
    @Parameter(title: "Bắt đầu từ từ thứ", default: 1)
    var start: Int
}

// MARK: - Timeline

struct Entry: TimelineEntry {
    let date: Date
    let cards: [Card]
    let real: Bool      // true = từ hay quên, false = từ vừa học
    let index: Int      // từ đang hiện
    let updated: Date
}

struct Provider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> Entry {
        Entry(date: Date(), cards: sample(), real: true, index: 0, updated: Date())
    }
    func snapshot(for configuration: OffsetIntent, in context: Context) async -> Entry {
        if context.isPreview { return placeholder(in: context) }
        let (cards, real) = await Feed.load()
        return Entry(date: Date(), cards: cards, real: real, index: max(0, configuration.start - 1) % max(1, cards.count), updated: Date())
    }
    func timeline(for configuration: OffsetIntent, in context: Context) async -> Timeline<Entry> {
        let (cards, real) = await Feed.load()
        let now = Date(), step: TimeInterval = 20 * 60
        let slot = Int(now.timeIntervalSince1970 / step)
        let count = max(1, cards.count)
        var entries: [Entry] = []
        for k in 0..<9 {
            let d = Date(timeIntervalSince1970: TimeInterval(slot + k) * step)
            let i = ((slot + k) + max(0, configuration.start - 1)) % count
            entries.append(Entry(date: k == 0 ? now : d, cards: cards, real: real, index: i, updated: now))
        }
        // làm mới dữ liệu sau khoảng 1 giờ (app cũng gọi làm mới ngay sau khi đồng bộ)
        return Timeline(entries: entries, policy: .after(now.addingTimeInterval(60 * 60)))
    }
    func sample() -> [Card] {
        ["学生", "老师", "不客气", "再见", "大家", "您"].enumerated().map { makeCard(w: $1, py: nil, vi: nil, lapses: max(1, 3 - $0 / 2)) }
    }
}

// MARK: - Màu (giống app)

struct Pal {
    let dark: Bool
    func c(_ l: UInt32, _ d: UInt32) -> Color { Color(hex: dark ? d : l) }
    var card: Color { c(0xFFFDF8, 0x1C1F24) }
    var ink: Color { c(0x20242B, 0xECE8DE) }
    var mute: Color { c(0x635E55, 0x9B978D) }
    var faint: Color { c(0x9A958B, 0x7D7A73) }
    var line: Color { c(0xE3DBC9, 0x2D3037) }
    var acc: Color { c(0xC5281C, 0xFF6F5E) }
    var acc2: Color { c(0xFBE5DF, 0x3A201C) }
    var onAcc: Color { c(0xFFFFFF, 0x1D0A08) }
    var tile: Color { c(0xF7F1E6, 0x23262C) }
    var grid: Color { Color(hex: 0xD9534F).opacity(dark ? 0.45 : 0.55) }
    func tone(_ t: Int) -> Color {
        switch t {
        case 1: return c(0xD1432F, 0xFF7A6A)
        case 2: return c(0xBD7F10, 0xF0B54A)
        case 3: return c(0x23875A, 0x5FD29A)
        case 4: return c(0x2C69BD, 0x6FA8FF)
        default: return c(0x8B8B8B, 0x9A9A9A)
        }
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

// MARK: - Pinyin tô màu thanh điệu

let toneMarks: [Character: Int] = {
    var m: [Character: Int] = [:]
    for s in ["āēīōūǖ", "áéíóúǘ", "ǎěǐǒǔǚ", "àèìòùǜ"].enumerated() { for ch in s.element { m[ch] = s.offset + 1 } }
    return m
}()
func toneOf(_ s: String) -> Int { for ch in s { if let t = toneMarks[ch] { return t } }; return 0 }

func pinyinText(_ card: Card, _ p: Pal) -> Text {
    let src = card.py
    var out = Text("")
    var idx = src.startIndex
    for s in card.sy {
        guard let r = src.range(of: s, options: [.caseInsensitive], range: idx..<src.endIndex) else { return Text(src).foregroundColor(p.ink) }
        if idx < r.lowerBound { out = out + Text(String(src[idx..<r.lowerBound])).foregroundColor(p.mute) }
        out = out + Text(String(src[r])).foregroundColor(p.tone(toneOf(s)))
        idx = r.upperBound
    }
    if idx < src.endIndex { out = out + Text(String(src[idx...])).foregroundColor(p.mute) }
    return out
}

// MARK: - Chữ Hán nét Khải (từ dữ liệu nét SVG, hệ 1024, y lật)

func svgPath(_ d: String, scale k: CGFloat) -> Path {
    var p = Path()
    let toks = d.split(separator: " ")
    var i = 0
    var cmd: Character = "M"
    func num() -> CGFloat? {
        guard i < toks.count, let v = Double(toks[i]) else { return nil }
        i += 1; return CGFloat(v)
    }
    func pt() -> CGPoint? {
        guard let x = num(), let y = num() else { return nil }
        return CGPoint(x: x * k, y: (900 - y) * k)
    }
    while i < toks.count {
        let t = toks[i]
        if let c = t.first, c.isLetter { cmd = c; i += 1; if c == "Z" || c == "z" { p.closeSubpath() }; continue }
        switch cmd {
        case "M": if let a = pt() { p.move(to: a) }; cmd = "L"
        case "L": if let a = pt() { p.addLine(to: a) }
        case "Q": if let c1 = pt(), let a = pt() { p.addQuadCurve(to: a, control: c1) }
        case "C": if let c1 = pt(), let c2 = pt(), let a = pt() { p.addCurve(to: a, control1: c1, control2: c2) }
        default: i += 1
        }
    }
    return p
}

struct Glyph: View {
    let ch: String
    let size: CGFloat
    let p: Pal
    var body: some View {
        if let st = Store.shared.strokes[ch] {
            Canvas { ctx, sz in
                let k = sz.width / 1024
                for s in st { ctx.fill(svgPath(s, scale: k), with: .color(p.ink)) }
            }
            .frame(width: size, height: size)
        } else {
            Text(ch).font(.system(size: size * 0.78)).foregroundColor(p.ink).frame(width: size, height: size)
        }
    }
}

struct GridTile: View {
    let ch: String
    let size: CGFloat
    let p: Pal
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.14, style: .continuous).fill(p.tile)
            Canvas { ctx, sz in
                let w = sz.width, h = sz.height
                let border = Path(CGRect(x: 0.5, y: 0.5, width: w - 1, height: h - 1))
                ctx.stroke(border, with: .color(p.grid), lineWidth: 0.8)
                var g = Path()
                g.move(to: CGPoint(x: w / 2, y: 0)); g.addLine(to: CGPoint(x: w / 2, y: h))
                g.move(to: CGPoint(x: 0, y: h / 2)); g.addLine(to: CGPoint(x: w, y: h / 2))
                g.move(to: .zero); g.addLine(to: CGPoint(x: w, y: h))
                g.move(to: CGPoint(x: w, y: 0)); g.addLine(to: CGPoint(x: 0, y: h))
                ctx.stroke(g, with: .color(p.grid.opacity(0.55)), style: StrokeStyle(lineWidth: 0.6, dash: [3, 3]))
            }
            .clipShape(RoundedRectangle(cornerRadius: size * 0.14, style: .continuous))
            Glyph(ch: ch, size: size * 0.9, p: p)
        }
        .frame(width: size, height: size)
    }
}

struct Tiles: View {
    let word: String
    let size: CGFloat
    let p: Pal
    var body: some View {
        HStack(spacing: size * 0.08) { ForEach(Array(word.enumerated()), id: \.offset) { GridTile(ch: String($0.element), size: size, p: p) } }
    }
}

// MARK: - Các phần dùng chung

func wordURL(_ w: String) -> URL {
    var c = URLComponents(); c.scheme = "hsk3"; c.host = "word"; c.queryItems = [URLQueryItem(name: "w", value: w)]
    return c.url ?? URL(string: "hsk3://open")!
}
func reviewURL(_ ws: [String]) -> URL {
    var c = URLComponents(); c.scheme = "hsk3"; c.host = "review"; c.queryItems = [URLQueryItem(name: "w", value: ws.joined(separator: ","))]
    return c.url ?? URL(string: "hsk3://open")!
}

struct Header: View {
    let real: Bool
    let p: Pal
    var trailing: String = ""
    var body: some View {
        HStack(spacing: 6) {
            Text(real ? "复" : "新").font(.system(size: 11, weight: .bold)).foregroundColor(p.onAcc)
                .frame(width: 18, height: 18).background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(p.acc))
            Text(real ? "Từ hay quên" : "Từ vừa học").font(.system(size: 11.5, weight: .semibold, design: .rounded)).foregroundColor(p.mute)
            Spacer(minLength: 0)
            if !trailing.isEmpty { Text(trailing).font(.system(size: 11, weight: .semibold, design: .rounded)).foregroundColor(p.faint) }
        }
    }
}

struct Pill: View {
    let text: String
    let p: Pal
    var body: some View {
        Text(text).font(.system(size: 11, weight: .semibold, design: .rounded)).foregroundColor(p.acc)
            .padding(.horizontal, 9).padding(.vertical, 3).background(Capsule().fill(p.acc2))
    }
}

func tileSize(_ w: String, base: CGFloat) -> CGFloat {
    switch w.count { case 1: return base * 1.1; case 2: return base; case 3: return base * 0.78; default: return base * 0.6 }
}

// MARK: - Nhỏ

struct SmallView: View {
    let e: Entry
    let p: Pal
    var body: some View {
        let c = e.cards[e.index % max(1, e.cards.count)]
        VStack(alignment: .leading, spacing: 0) {
            Header(real: e.real, p: p, trailing: "\(e.index % max(1, e.cards.count) + 1)/\(e.cards.count)")
            Spacer(minLength: 6)
            Tiles(word: c.w, size: tileSize(c.w, base: 46), p: p)
            Spacer(minLength: 6)
            pinyinText(c, p).font(.system(size: 16, weight: .semibold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.7)
            Text(c.vi).font(.system(size: 12.5, weight: .medium)).foregroundColor(p.mute).lineLimit(1).padding(.top, 1)
        }
        .widgetURL(wordURL(c.w))
    }
}

// MARK: - Vừa

struct MediumView: View {
    let e: Entry
    let p: Pal
    var body: some View {
        let n = max(1, e.cards.count), i = e.index % n, c = e.cards[i]
        HStack(spacing: 14) {
            Tiles(word: c.w, size: tileSize(c.w, base: 62), p: p)
            VStack(alignment: .leading, spacing: 0) {
                Header(real: e.real, p: p)
                pinyinText(c, p).font(.system(size: 20, weight: .semibold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.6).padding(.top, 6)
                Text(c.vi).font(.system(size: 14.5, weight: .medium)).foregroundColor(p.ink).lineLimit(2).padding(.top, 1)
                Text(([c.hv.uppercased(), c.lesson].filter { !$0.isEmpty }).joined(separator: " · "))
                    .font(.system(size: 10.5, weight: .semibold)).tracking(0.6).foregroundColor(p.faint).lineLimit(1).padding(.top, 3)
                Spacer(minLength: 4)
                HStack {
                    if c.lapses > 0 { Pill(text: "Quên \(c.lapses) lần", p: p) } else { Pill(text: c.lesson.isEmpty ? "Ôn lại" : c.lesson, p: p) }
                    Spacer(minLength: 0)
                    HStack(spacing: 4) {
                        ForEach(0..<min(n, 8), id: \.self) { k in
                            Capsule().fill(k == i % 8 ? p.acc : p.line).frame(width: k == i % 8 ? 12 : 5, height: 5)
                        }
                    }
                }
            }
        }
        .widgetURL(wordURL(c.w))
    }
}

// MARK: - Lớn

struct LargeView: View {
    let e: Entry
    let p: Pal
    var body: some View {
        let n = max(1, e.cards.count), i = e.index % n, c = e.cards[i]
        let rest = (1...3).compactMap { k -> Card? in n > k ? e.cards[(i + k) % n] : nil }
        VStack(alignment: .leading, spacing: 0) {
            Header(real: e.real, p: p, trailing: "\(e.cards.count) từ · " + e.updated.formatted(date: .omitted, time: .shortened))
            Link(destination: wordURL(c.w)) {
                HStack(spacing: 14) {
                    Tiles(word: c.w, size: tileSize(c.w, base: 60), p: p)
                    VStack(alignment: .leading, spacing: 2) {
                        pinyinText(c, p).font(.system(size: 20, weight: .semibold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.6)
                        Text(c.vi).font(.system(size: 14.5, weight: .medium)).foregroundColor(p.ink).lineLimit(2)
                        if c.lapses > 0 { Pill(text: "Quên \(c.lapses) lần", p: p).padding(.top, 4) }
                    }
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 10)
            }
            Rectangle().fill(p.line).frame(height: 1)
            ForEach(Array(rest.enumerated()), id: \.offset) { k, r in
                Link(destination: wordURL(r.w)) {
                    HStack(spacing: 12) {
                        Text(r.w).font(.system(size: 21, weight: .medium)).foregroundColor(p.ink).frame(width: 66, alignment: .leading).lineLimit(1).minimumScaleFactor(0.6)
                        VStack(alignment: .leading, spacing: 1) {
                            pinyinText(r, p).font(.system(size: 14, weight: .semibold, design: .rounded)).lineLimit(1)
                            Text(r.vi).font(.system(size: 12)).foregroundColor(p.mute).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                        if r.lapses > 0 {
                            Text("\(r.lapses)").font(.system(size: 12, weight: .bold, design: .rounded)).foregroundColor(p.acc)
                                .frame(minWidth: 22, minHeight: 22).background(Circle().fill(p.acc2))
                        }
                    }
                    .padding(.vertical, 6)
                }
                if k < rest.count - 1 { Rectangle().fill(p.line.opacity(0.6)).frame(height: 1) }
            }
            Spacer(minLength: 6)
            Link(destination: reviewURL(e.cards.map { $0.w })) {
                Text(e.real ? "Ôn \(e.cards.count) từ ngay" : "Ôn các từ vừa học")
                    .font(.system(size: 14, weight: .semibold, design: .rounded)).foregroundColor(p.onAcc)
                    .frame(maxWidth: .infinity).padding(.vertical, 10)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(p.acc))
            }
        }
    }
}

// MARK: - Màn hình khoá

struct CircularView: View {
    let e: Entry
    var body: some View {
        let n = e.cards.filter { $0.lapses > 0 }.count
        ZStack {
            AccessoryWidgetBackground()
            Circle().stroke(Color.primary.opacity(0.25), lineWidth: 5).padding(3)
            Circle().trim(from: 0, to: CGFloat(min(n, 10)) / 10).stroke(Color.primary, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                .rotationEffect(.degrees(-90)).padding(3)
            VStack(spacing: -1) {
                Text(e.real ? "\(n)" : "\(e.cards.count)").font(.system(size: 20, weight: .bold, design: .rounded))
                Text(e.real ? "quên" : "mới").font(.system(size: 9, weight: .semibold, design: .rounded)).opacity(0.8)
            }
        }
        .widgetURL(reviewURL(e.cards.map { $0.w }))
    }
}

struct RectView: View {
    let e: Entry
    var body: some View {
        let n = max(1, e.cards.count), i = e.index % n, c = e.cards[i]
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Text(c.w).font(.system(size: 16, weight: .bold))
                Text(c.py).font(.system(size: 14, weight: .semibold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.7)
            }
            Text(c.vi).font(.system(size: 13, weight: .medium)).lineLimit(1)
            Text((c.lapses > 0 ? "Quên \(c.lapses) lần · " : "") + "\(i + 1)/\(n)").font(.system(size: 11)).opacity(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .widgetURL(wordURL(c.w))
    }
}

struct InlineView: View {
    let e: Entry
    var body: some View {
        let c = e.cards[e.index % max(1, e.cards.count)]
        Text("\(c.w) \(c.py) · \(c.vi)").widgetURL(wordURL(c.w))
    }
}

// MARK: - Widget

struct EntryView: View {
    @Environment(\.widgetFamily) var family
    @Environment(\.colorScheme) var scheme
    let e: Entry
    var body: some View {
        let p = Pal(dark: scheme == .dark)
        Group {
            if e.cards.isEmpty {
                Text("Mở app HSK 3 để đồng bộ").font(.system(size: 13, weight: .medium, design: .rounded)).foregroundColor(p.mute)
            } else {
                switch family {
                case .systemSmall: SmallView(e: e, p: p)
                case .systemMedium: MediumView(e: e, p: p)
                case .systemLarge: LargeView(e: e, p: p)
                case .accessoryCircular: CircularView(e: e)
                case .accessoryRectangular: RectView(e: e)
                case .accessoryInline: InlineView(e: e)
                default: MediumView(e: e, p: p)
                }
            }
        }
        .containerBackground(for: .widget) {
            if family == .accessoryCircular || family == .accessoryRectangular || family == .accessoryInline { Color.clear } else { p.card }
        }
    }
}

struct WeakWordsWidget: Widget {
    let kind = "HSK3WeakWords"
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: OffsetIntent.self, provider: Provider()) { e in
            EntryView(e: e)
        }
        .configurationDisplayName("Từ hay quên")
        .description("Ôn chữ Hán, pinyin và nghĩa các từ m hay quên. Đổi từ mỗi 20 phút.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

@main
struct HSK3WidgetBundle: WidgetBundle {
    var body: some Widget { WeakWordsWidget() }
}
