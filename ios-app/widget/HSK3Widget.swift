// Widget cho app HSK 3 (WidgetKit + SwiftUI, iOS 17+): Từ vựng, Câu ví dụ, Hôm nay, Bộ thủ.
// 2026.12.07: "Từ vựng" bỏ phần hay quên/số lần quên, lấy từ đã học theo lộ trình (offline) + câu ví dụ nhúng sẵn.
// Màn hình chính: nhỏ / vừa / lớn. Màn hình khoá: vòng tròn, chữ nhật, một dòng.
// Dữ liệu: 10 từ hay quên trong file tóm tắt mà app đẩy lên gist (hsk3-summary.json → weak);
// mất mạng thì dùng bản đã lưu lần trước; chưa có từ hay quên thì lấy các từ vừa học theo lịch (bắt đầu 30/11/2026).
// Chữ Hán vẽ bằng nét Khải (dữ liệu nét giống trong app) trên ô 田字格.
// Chạm: hsk3://word?w=<chữ> mở thẻ từ; hsk3://review?w=a,b,c ôn đúng các từ đó.
// Chạm ô chữ Hán hoặc nút ‹ › → đổi từ ngay trên widget (StepIntent, không mở app).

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
    var ex: Example? = nil
}

/// câu ví dụ: hz có từ đích trong 【】, py pinyin cả câu, vi nghĩa Việt
struct Example: Hashable {
    let hz: String
    let py: String
    let vi: String
}

final class Store {
    static let shared = Store()
    var words: [WordInfo] = []
    var byWord: [String: WordInfo] = [:]
    var strokes: [String: [String]] = [:]
    var rads: [RadInfo] = []
    var radBy: [String: RadInfo] = [:]
    var chx: [String: String] = [:]      // chữ → bộ tra từ điển
    var start: Date = Date()

    private init() {
        guard let url = Bundle.main.url(forResource: "widgetdata", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        let exs = obj["ex"] as? [Any] ?? []
        if let arr = obj["words"] as? [[Any]] {
            for (k, a) in arr.enumerated() where a.count >= 8 {
                var wi = WordInfo(w: a[0] as? String ?? "", py: a[1] as? String ?? "",
                                  sy: (a[2] as? String ?? "").split(separator: "|").map(String.init),
                                  hv: a[3] as? String ?? "", vi: a[4] as? String ?? "",
                                  book: (a[5] as? NSNumber)?.intValue ?? 0, lesson: (a[6] as? NSNumber)?.intValue ?? 0,
                                  day: (a[7] as? NSNumber)?.intValue ?? 0)
                if k < exs.count, let x = exs[k] as? [Any], x.count >= 3 {
                    wi.ex = Example(hz: x[0] as? String ?? "", py: x[1] as? String ?? "", vi: x[2] as? String ?? "")
                }
                words.append(wi)
                if byWord[wi.w] == nil { byWord[wi.w] = wi }
            }
        }
        strokes = obj["g"] as? [String: [String]] ?? [:]
        if let rs = obj["rs"] as? [String: [String]] { for (k, v) in rs where strokes[k] == nil { strokes[k] = v } }
        chx = obj["chx"] as? [String: String] ?? [:]
        if let arr = obj["rad"] as? [[Any]] {
            for a in arr where a.count >= 7 {
                let r = RadInfo(g: a[0] as? String ?? "", name: a[1] as? String ?? "", py: a[2] as? String ?? "", vi: a[3] as? String ?? "",
                                kangxi: (a[4] as? NSNumber)?.intValue ?? 0, chars: a[5] as? String ?? "", cls: (a[6] as? NSNumber)?.boolValue ?? false)
                rads.append(r); radBy[r.g] = r
            }
        }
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

struct RadInfo: Hashable {
    let g: String       // bộ
    let name: String    // tên gọi (giữ như file lớp nếu có)
    let py: String
    let vi: String
    let kangxi: Int
    let chars: String   // các chữ trong sách thuộc bộ này (theo thứ tự học)
    let cls: Bool       // bộ trong tài liệu lớp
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
    var ex: Example? = nil
}

func makeCard(w: String, py: String?, vi: String?, lapses: Int) -> Card {
    let info = Store.shared.byWord[w]
    let p = (py?.isEmpty == false ? py! : info?.py) ?? ""
    let sy = info?.sy ?? p.split(separator: " ").map(String.init)
    let les = info.map { "HSK \($0.book) B\($0.lesson)" } ?? ""
    return Card(w: w, py: p, sy: sy, vi: (vi?.isEmpty == false ? vi! : info?.vi) ?? "", hv: info?.hv ?? "", lesson: les, lapses: lapses, ex: info?.ex)
}

func makeCard(_ wi: WordInfo) -> Card {
    Card(w: wi.w, py: wi.py, sy: wi.sy, vi: wi.vi, hv: wi.hv, lesson: "HSK \(wi.book) B\(wi.lesson)", lapses: 0, ex: wi.ex)
}

/// bộ sinh số giả ngẫu nhiên có hạt giống (để thứ tự trộn cố định trong ngày)
struct SeededRNG: RandomNumberGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed &+ 0x9E3779B97F4A7C15 }
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}

// MARK: - Lấy dữ liệu từ gist

enum Feed {
    static let gist = "https://api.github.com/gists/ff92db5a53fa05da7072c9dca262528b"
    static let cacheKey = "hsk3.summary.v1"

    /// file tóm tắt mới nhất (mất mạng thì bản đã lưu lần trước)
    static func summary() async -> [String: Any]? {
        // vừa chạm ‹ › (trong 15 giây) → dùng bản đã lưu cho nhanh, không chờ mạng
        let tapAt = UserDefaults.standard.double(forKey: Step.tapKey)
        if Date().timeIntervalSince1970 - tapAt < 15, let d = UserDefaults.standard.data(forKey: cacheKey),
           let old = try? JSONSerialization.jsonObject(with: d) as? [String: Any] { return old }
        if let fresh = await fetch() {
            if let d = try? JSONSerialization.data(withJSONObject: fresh) { UserDefaults.standard.set(d, forKey: cacheKey) }
            return fresh
        }
        if let d = UserDefaults.standard.data(forKey: cacheKey), let old = try? JSONSerialization.jsonObject(with: d) as? [String: Any] { return old }
        return nil
    }

    /// trả về (danh sách từ hay quên, true nếu là từ hay quên thật)
    static func load() async -> ([Card], Bool) {
        if let sum = await summary(), let weak = sum["weak"] as? [[String: Any]] {
            let cards = parse(weak)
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
    /// Từ đã học theo lộ trình: từ mới hôm nay trước, rồi 2 ngày trước đó, rồi từ cũ trộn theo ngày
    static func studyPool(_ n: Int) -> [Card] {
        let all = Store.shared.words, today = max(1, n)
        var seen = Set<String>()
        func uniq(_ a: [WordInfo]) -> [WordInfo] { a.filter { seen.insert($0.w).inserted } }
        var recent: [WordInfo] = []
        for d in stride(from: today, through: max(1, today - 2), by: -1) { recent += uniq(all.filter { $0.day == d }) }
        var older = uniq(all.filter { $0.day < today - 2 })
        var rng = SeededRNG(seed: UInt64(today) &* 2654435761)
        older.shuffle(using: &rng)
        let list = recent + older
        return (list.isEmpty ? Array(all.prefix(6)) : list).map { makeCard($0) }
    }

    static func recent() -> [Card] {
        let n = max(1, Store.shared.dayN())
        let ws = Store.shared.words.filter { $0.day <= n }
        let pick = ws.suffix(10).reversed()
        let list = pick.isEmpty ? Array(Store.shared.words.prefix(6)) : Array(pick)
        return list.map { makeCard(w: $0.w, py: $0.py, vi: $0.vi, lapses: 0) }
    }

    static func fetch() async -> [String: Any]? {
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
        return sum
    }
}

// MARK: - Cấu hình: widget thứ mấy (để 2 widget nhỏ đặt cạnh nhau hiện 2 từ khác nhau)

struct OffsetIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Từ vựng"
    static var description = IntentDescription("Chọn bắt đầu từ từ thứ mấy, để 2 widget cạnh nhau hiện 2 từ khác nhau.")
    @Parameter(title: "Bắt đầu từ từ thứ", default: 1)
    var start: Int
}

// MARK: - Chạm để đổi từ (widget tương tác, iOS 17+)

enum Step {
    static let tapKey = "hsk3.tap.at"
    static func key(_ kind: String) -> String { "hsk3.offset." + kind }
    static func offset(_ kind: String) -> Int { UserDefaults.standard.integer(forKey: key(kind)) }
    /// chỉ số vòng tròn, chịu được số âm
    static func wrap(_ x: Int, _ n: Int) -> Int { let m = max(1, n); return ((x % m) + m) % m }
}

/// kind: "w" = từ hay quên, "r" = bộ thủ; step: +1 từ sau, -1 từ trước
struct StepIntent: AppIntent {
    static var title: LocalizedStringResource = "Đổi từ"
    static var isDiscoverable: Bool = false
    @Parameter(title: "Bước") var step: Int
    @Parameter(title: "Loại") var kind: String
    init() {}
    init(step: Int, kind: String) { self.step = step; self.kind = kind }
    func perform() async throws -> some IntentResult {
        let d = UserDefaults.standard
        d.set(Step.offset(kind) + step, forKey: Step.key(kind))
        d.set(Date().timeIntervalSince1970, forKey: Step.tapKey)
        WidgetCenter.shared.reloadAllTimelines()   // ô Từ vựng và ô Câu ví dụ đổi cùng lúc
        return .result()
    }
}

/// nút tròn nhỏ ‹ hoặc ›
struct StepButton: View {
    let step: Int
    let kind: String
    let p: Pal
    var size: CGFloat = 22
    var body: some View {
        Button(intent: StepIntent(step: step, kind: kind)) {
            Image(systemName: step < 0 ? "chevron.left" : "chevron.right")
                .font(.system(size: size * 0.45, weight: .bold)).foregroundColor(p.acc)
                .frame(width: size, height: size).background(Circle().fill(p.acc2))
        }
        .buttonStyle(.plain)
    }
}

/// ‹ 3/10 ›
struct StepBar: View {
    let i: Int
    let n: Int
    let kind: String
    let p: Pal
    var body: some View {
        HStack(spacing: 6) {
            StepButton(step: -1, kind: kind, p: p)
            Text("\(i + 1)/\(n)").font(.system(size: 11.5, weight: .semibold, design: .rounded)).foregroundColor(p.faint)
                .monospacedDigit().frame(minWidth: 30)
            StepButton(step: 1, kind: kind, p: p)
        }
    }
}

// MARK: - Timeline

struct Entry: TimelineEntry {
    let date: Date
    let cards: [Card]
    let index: Int      // từ đang hiện
    let day: Int        // Ngày N của lộ trình
}

/// Màn hình chính: đầu ngày = từ mới đầu tiên của hôm nay, 20 phút sang từ sau, chạm ‹ › cộng/trừ thêm.
/// Màn hình khoá: 5 phút đổi 1 từ, chỉ theo giờ (không cộng lần chạm) → ô Từ vựng và ô Câu ví dụ luôn cùng 1 từ.
/// (iOS chỉ chắc chắn vẽ lại đúng widget được chạm; lệnh vẽ lại widget bên cạnh hay bị hoãn trên máy thật.)
let LOCK_STEP: TimeInterval = 5 * 60, HOME_STEP: TimeInterval = 20 * 60

func isLock(_ f: WidgetFamily) -> Bool { f == .accessoryRectangular || f == .accessoryCircular || f == .accessoryInline }

func studyIndex(_ d: Date, start: Int, count: Int, lock: Bool) -> Int {
    var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh") ?? .current
    let tick = Int(d.timeIntervalSince(cal.startOfDay(for: d)) / (lock ? LOCK_STEP : HOME_STEP))
    return lock ? Step.wrap(tick, count) : Step.wrap(tick + max(0, start - 1) + Step.offset("w"), count)
}

func studyEntries(start: Int, lock: Bool) -> [Entry] {
    let n = Store.shared.dayN()
    let cards = Feed.studyPool(n)
    let now = Date(), step = lock ? LOCK_STEP : HOME_STEP
    let slot = floor(now.timeIntervalSince1970 / step) * step
    // khoá: 48 mốc × 5 phút = 4 giờ; chính: 9 mốc × 20 phút = 3 giờ (mốc tính sẵn, không tốn lượt làm mới của iOS)
    return (0..<(lock ? 48 : 9)).map { k -> Entry in
        let d = k == 0 ? now : Date(timeIntervalSince1970: slot + Double(k) * step)
        return Entry(date: d, cards: cards, index: studyIndex(d, start: start, count: cards.count, lock: lock), day: n)
    }
}

struct Provider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> Entry {
        Entry(date: Date(), cards: Feed.studyPool(8), index: 0, day: 8)
    }
    func snapshot(for configuration: OffsetIntent, in context: Context) async -> Entry {
        if context.isPreview { return placeholder(in: context) }
        return studyEntries(start: configuration.start, lock: isLock(context.family))[0]
    }
    func timeline(for configuration: OffsetIntent, in context: Context) async -> Timeline<Entry> {
        // không cần mạng: từ và câu ví dụ nhúng sẵn trong widgetdata.json
        Timeline(entries: studyEntries(start: configuration.start, lock: isLock(context.family)), policy: .atEnd)
    }
}

struct SentProvider: TimelineProvider {
    func placeholder(in context: Context) -> Entry { Entry(date: Date(), cards: Feed.studyPool(8), index: 0, day: 8) }
    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : studyEntries(start: 1, lock: isLock(context.family))[0])
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        completion(Timeline(entries: studyEntries(start: 1, lock: isLock(context.family)), policy: .atEnd))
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

// MARK: - Phần chung cho widget Từ vựng / Câu ví dụ

struct WHeader: View {
    let icon: String
    let title: String
    let p: Pal
    var body: some View {
        HStack(spacing: 6) {
            Text(icon).font(.system(size: 11, weight: .bold)).foregroundColor(p.onAcc)
                .frame(width: 18, height: 18).background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(p.acc))
            Text(title).font(.system(size: 11.5, weight: .semibold, design: .rounded)).foregroundColor(p.mute).lineLimit(1)
            Spacer(minLength: 0)
        }
    }
}

/// câu ví dụ: từ đích (trong 【】) tô đỏ đậm; màn hình khoá thì đậm + gạch chân
func exText(_ s: String, p: Pal?, size: CGFloat, weight: Font.Weight = .medium) -> Text {
    var out = Text("")
    var rest = Substring(s)
    while let a = rest.firstIndex(of: "【"), let b = rest[a...].firstIndex(of: "】") {
        if a > rest.startIndex {
            let t = Text(String(rest[rest.startIndex..<a])).font(.system(size: size, weight: weight))
            out = out + (p.map { t.foregroundColor($0.ink) } ?? t)
        }
        let w = Text(String(rest[rest.index(after: a)..<b])).font(.system(size: size, weight: .bold))
        out = out + (p.map { w.foregroundColor($0.acc) } ?? w.underline())
        rest = rest[rest.index(after: b)...]
    }
    if !rest.isEmpty {
        let t = Text(String(rest)).font(.system(size: size, weight: weight))
        out = out + (p.map { t.foregroundColor($0.ink) } ?? t)
    }
    return out
}

/// khối câu ví dụ trên màn hình chính
struct ExBlock: View {
    let c: Card
    let p: Pal
    var size: CGFloat = 16
    var lines: Int = 2
    var body: some View {
        if let x = c.ex {
            VStack(alignment: .leading, spacing: 1) {
                exText(x.hz, p: p, size: size).lineLimit(lines).minimumScaleFactor(0.75)
                Text(x.py).font(.system(size: 11.5, weight: .medium, design: .rounded)).foregroundColor(p.faint).lineLimit(1).minimumScaleFactor(0.7)
                Text(x.vi).font(.system(size: 12.5, weight: .medium)).foregroundColor(p.mute).lineLimit(2)
            }
        } else {
            Text(c.hv.isEmpty ? " " : "Hán Việt: " + c.hv).font(.system(size: 12.5, weight: .medium)).foregroundColor(p.faint)
        }
    }
}

func lessonLine(_ c: Card) -> String { ([c.hv, c.lesson].filter { !$0.isEmpty }).joined(separator: " · ") }

// MARK: - Nhỏ

struct SmallView: View {
    let e: Entry
    let p: Pal
    var body: some View {
        let c = e.cards[e.index % max(1, e.cards.count)]
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) { WHeader(icon: "词", title: "Ngày \(e.day)", p: p); StepButton(step: 1, kind: "w", p: p) }
            Spacer(minLength: 6)
            Button(intent: StepIntent(step: 1, kind: "w")) { Tiles(word: c.w, size: tileSize(c.w, base: 46), p: p) }.buttonStyle(.plain)
            Spacer(minLength: 6)
            pinyinText(c, p).font(.system(size: 16, weight: .semibold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.7)
            Text(c.vi).font(.system(size: 12.5, weight: .medium)).foregroundColor(p.mute).lineLimit(1).padding(.top, 1)
        }
        .widgetURL(wordURL(c.w))
    }
}

// MARK: - Vừa: chữ + nghĩa + câu ví dụ

struct MediumView: View {
    let e: Entry
    let p: Pal
    var body: some View {
        let n = max(1, e.cards.count), i = e.index % n, c = e.cards[i]
        HStack(alignment: .center, spacing: 14) {
            Button(intent: StepIntent(step: 1, kind: "w")) { Tiles(word: c.w, size: tileSize(c.w, base: 56), p: p) }.buttonStyle(.plain)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 6) { WHeader(icon: "词", title: "Ngày \(e.day)", p: p); StepBar(i: i, n: n, kind: "w", p: p) }
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    pinyinText(c, p).font(.system(size: 19, weight: .semibold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.6).layoutPriority(1)
                    Text(c.vi).font(.system(size: 14, weight: .medium)).foregroundColor(p.ink).lineLimit(1).minimumScaleFactor(0.8)
                }
                .padding(.top, 5)
                Text(lessonLine(c).uppercased()).font(.system(size: 10.5, weight: .semibold)).tracking(0.6).foregroundColor(p.faint).lineLimit(1).padding(.top, 1)
                Rectangle().fill(p.line).frame(height: 1).padding(.vertical, 6)
                ExBlock(c: c, p: p, size: 15.5, lines: 1)
                Spacer(minLength: 0)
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
            HStack(spacing: 6) { WHeader(icon: "词", title: "Từ vựng · Ngày \(e.day)", p: p); StepBar(i: i, n: n, kind: "w", p: p) }
            Link(destination: wordURL(c.w)) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 14) {
                        Tiles(word: c.w, size: tileSize(c.w, base: 58), p: p)
                        VStack(alignment: .leading, spacing: 2) {
                            pinyinText(c, p).font(.system(size: 20, weight: .semibold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.6)
                            Text(c.vi).font(.system(size: 14.5, weight: .medium)).foregroundColor(p.ink).lineLimit(2)
                            Text(lessonLine(c).uppercased()).font(.system(size: 10.5, weight: .semibold)).tracking(0.6).foregroundColor(p.faint).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.top, 10)
                    Rectangle().fill(p.line).frame(height: 1).padding(.vertical, 8)
                    ExBlock(c: c, p: p, size: 17, lines: 2)
                }
            }
            Spacer(minLength: 8)
            ForEach(Array(rest.enumerated()), id: \.offset) { _, r in
                Rectangle().fill(p.line.opacity(0.6)).frame(height: 1)
                Link(destination: wordURL(r.w)) {
                    HStack(spacing: 12) {
                        Text(r.w).font(.system(size: 21, weight: .medium)).foregroundColor(p.ink).frame(width: 66, alignment: .leading).lineLimit(1).minimumScaleFactor(0.6)
                        VStack(alignment: .leading, spacing: 1) {
                            pinyinText(r, p).font(.system(size: 14, weight: .semibold, design: .rounded)).lineLimit(1)
                            Text(r.vi).font(.system(size: 12)).foregroundColor(p.mute).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 6)
                }
            }
            Spacer(minLength: 8)
            Link(destination: todayURL) {
                Text("Ôn từ hôm nay").font(.system(size: 14, weight: .semibold, design: .rounded)).foregroundColor(p.onAcc)
                    .frame(maxWidth: .infinity).padding(.vertical, 10)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(p.acc))
            }
        }
    }
}

// MARK: - Màn hình khoá

// MARK: - Màn hình khoá: khung chung (nền mờ iOS + chữ Khải + 3 dòng chữ)

/// chữ Hán nét Khải tô theo màu iOS đang dùng cho màn hình khoá
struct LockGlyph: View {
    let ch: String
    let size: CGFloat
    var body: some View {
        if let st = Store.shared.strokes[ch] {
            Canvas { ctx, sz in
                let k = sz.width / 1024
                for s in st {
                    let path = svgPath(s, scale: k)
                    ctx.fill(path, with: .foreground)
                    ctx.stroke(path, with: .foreground, lineWidth: max(0.5, sz.width / 90))   // nét đậm hơn cho dễ đọc
                }
            }
            .frame(width: size, height: size)
        } else {
            Text(ch).font(.system(size: size * 0.8, weight: .medium)).frame(width: size, height: size)
        }
    }
}

/// ô chữ: 1 chữ thì có lưới 田字格 nhạt; 2–3 chữ thì xếp ngang
struct LockTile: View {
    let text: String
    let h: CGFloat
    var body: some View {
        let chars = Array(text.prefix(3)).map(String.init)
        let n = max(1, chars.count)
        let cell: CGFloat = n == 1 ? h * 0.8 : (n == 2 ? h * 0.5 : h * 0.38)
        let w: CGFloat = n == 1 ? h : CGFloat(n) * cell + 10
        ZStack {
            RoundedRectangle(cornerRadius: 13, style: .continuous).fill(Color.primary.opacity(0.10))
            RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(Color.primary.opacity(0.55), lineWidth: 1.2)
            if n == 1 {
                Canvas { ctx, sz in
                    var g = Path()
                    g.move(to: CGPoint(x: sz.width / 2, y: 6)); g.addLine(to: CGPoint(x: sz.width / 2, y: sz.height - 6))
                    g.move(to: CGPoint(x: 6, y: sz.height / 2)); g.addLine(to: CGPoint(x: sz.width - 6, y: sz.height / 2))
                    ctx.stroke(g, with: .foreground, style: StrokeStyle(lineWidth: 0.6, dash: [2.5, 2.5]))
                }
                .opacity(0.35)
            }
            HStack(spacing: 0) { ForEach(Array(chars.enumerated()), id: \.offset) { LockGlyph(ch: $0.element, size: cell) } }
        }
        .frame(width: w, height: h)
    }
}

/// bố cục chữ nhật dùng chung cho 3 widget
struct LockCard<Tile: View>: View {
    let tile: Tile
    let caption: String
    let main: String
    let sub: String
    let extra: String
    var body: some View {
        HStack(spacing: 8) {
            tile
            VStack(alignment: .leading, spacing: 1) {
                Text(caption.uppercased()).font(.system(size: 10, weight: .bold, design: .rounded)).tracking(0.5).opacity(0.62).lineLimit(1).widgetAccentable()
                Text(main).font(.system(size: 16, weight: .bold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.7)
                Text(sub).font(.system(size: 12.5, weight: .medium)).lineLimit(1).minimumScaleFactor(0.8)
                if !extra.isEmpty { Text(extra).font(.system(size: 11.5, weight: .medium)).opacity(0.7).lineLimit(1) }
            }
            Spacer(minLength: 0)
        }
    }
}

// MARK: - Màn hình khoá: chữ trắng thoáng như hình mẫu, chạm = từ tiếp theo

/// ô trái: từ · pinyin · nghĩa
struct RectView: View {
    let e: Entry
    var body: some View {
        let c = e.cards[e.index % max(1, e.cards.count)]
        Group {
            VStack(alignment: .leading, spacing: 1) {
                Text(c.w).font(.system(size: 24, weight: .bold)).lineLimit(1).minimumScaleFactor(0.6).widgetAccentable()
                Text(c.py).font(.system(size: 14, weight: .semibold, design: .rounded)).opacity(0.85).lineLimit(1).minimumScaleFactor(0.7)
                Text(c.vi).font(.system(size: 13.5, weight: .medium)).opacity(0.85).lineLimit(1).minimumScaleFactor(0.75)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
        .widgetURL(wordURL(c.w))
    }
}

/// ô phải: câu ví dụ (có pinyin nếu câu đủ 1 dòng) + nghĩa Việt
struct SentRect: View {
    let e: Entry
    var body: some View {
        let c = e.cards[e.index % max(1, e.cards.count)]
        Group {
            Group {
                if let x = c.ex {
                    ViewThatFits(in: .vertical) {
                        VStack(alignment: .leading, spacing: 1) {
                            exText(x.hz, p: nil, size: 16, weight: .semibold).lineLimit(1).fixedSize(horizontal: false, vertical: true)
                            Text(x.py).font(.system(size: 11.5, weight: .semibold, design: .rounded)).opacity(0.8).lineLimit(1)
                            Text(x.vi).font(.system(size: 12.5, weight: .medium)).opacity(0.85).lineLimit(2)
                        }
                        VStack(alignment: .leading, spacing: 1) {
                            exText(x.hz, p: nil, size: 15.5, weight: .semibold).lineLimit(2).minimumScaleFactor(0.8)
                            Text(x.vi).font(.system(size: 12.5, weight: .medium)).opacity(0.85).lineLimit(2).minimumScaleFactor(0.85)
                        }
                    }
                } else {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(c.w).font(.system(size: 18, weight: .bold))
                        Text(c.vi).font(.system(size: 12.5, weight: .medium)).opacity(0.85).lineLimit(2)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
        .widgetURL(wordURL(c.w))
    }
}

struct CircularView: View {
    let e: Entry
    var body: some View {
        let c = e.cards[e.index % max(1, e.cards.count)]
        Group {
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 0) {
                    if c.w.count == 1 { LockGlyph(ch: c.w, size: 36) }
                    else { Text(c.w).font(.system(size: c.w.count == 2 ? 19 : 14, weight: .bold)).lineLimit(1).minimumScaleFactor(0.6) }
                    Text(c.py).font(.system(size: 9.5, weight: .semibold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.6).opacity(0.85)
                }
                .padding(.horizontal, 6)
            }
        }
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

// MARK: - Widget "Câu ví dụ" (màn hình chính)

struct SentSmall: View {
    let e: Entry
    let p: Pal
    var body: some View {
        let c = e.cards[e.index % max(1, e.cards.count)]
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) { WHeader(icon: "句", title: "Câu ví dụ", p: p); StepButton(step: 1, kind: "w", p: p) }
            Spacer(minLength: 4)
            ExBlock(c: c, p: p, size: 17, lines: 3)
        }
        .widgetURL(wordURL(c.w))
    }
}

struct SentMedium: View {
    let e: Entry
    let p: Pal
    var body: some View {
        let n = max(1, e.cards.count), i = e.index % n, c = e.cards[i]
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) { WHeader(icon: "句", title: "Câu ví dụ · Ngày \(e.day)", p: p); StepBar(i: i, n: n, kind: "w", p: p) }
            Spacer(minLength: 4)
            ExBlock(c: c, p: p, size: 20, lines: 2)
            Spacer(minLength: 4)
            HStack(spacing: 8) {
                Text(c.w).font(.system(size: 15, weight: .semibold)).foregroundColor(p.acc)
                pinyinText(c, p).font(.system(size: 13, weight: .semibold, design: .rounded)).lineLimit(1)
                Text(c.vi).font(.system(size: 12.5, weight: .medium)).foregroundColor(p.mute).lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(p.acc2.opacity(0.7)))
        }
        .widgetURL(wordURL(c.w))
    }
}


// MARK: - Widget "Hôm nay"

struct DayEntry: TimelineEntry {
    let date: Date
    let day: Int            // ngày N (1…168)
    let left: Int           // còn bao nhiêu ngày tới thi
    let streak: Int?
    let due: Int?
    let behind: Int?
    let words: [Card]       // từ mới hôm nay
    let asOf: Date?
}

let EXAM_N = 168

func vnDateString(_ d: Date) -> String {
    let f = DateFormatter(); f.calendar = Calendar(identifier: .gregorian); f.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh"); f.dateFormat = "yyyy-MM-dd"
    return f.string(from: d)
}

struct DayProvider: TimelineProvider {
    func placeholder(in context: Context) -> DayEntry {
        DayEntry(date: Date(), day: 3, left: 165, streak: 2, due: 12, behind: 0,
                 words: ["学生", "大家", "您", "同学"].map { makeCard(w: $0, py: nil, vi: nil, lapses: 0) }, asOf: Date())
    }
    func getSnapshot(in context: Context, completion: @escaping (DayEntry) -> Void) {
        if context.isPreview { completion(placeholder(in: context)); return }
        Task { completion(await make(Date())) }
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<DayEntry>) -> Void) {
        Task {
            let now = Date()
            let e = await make(now)
            // sang ngày mới thì vẽ lại; trong ngày làm mới mỗi giờ
            var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh") ?? .current
            let midnight = cal.startOfDay(for: now.addingTimeInterval(86400)).addingTimeInterval(60)
            let next = min(now.addingTimeInterval(3600), midnight)
            completion(Timeline(entries: [e], policy: .after(next)))
        }
    }
    func make(_ now: Date) async -> DayEntry {
        let n = Store.shared.dayN(now)
        let sum = await Feed.summary()
        var words: [Card] = []
        if let plan = sum?["plan7d"] as? [[String: Any]], let today = plan.first(where: { ($0["date"] as? String) == vnDateString(now) }),
           let nw = today["newWords"] as? [[Any]] {
            words = nw.compactMap { a in
                guard let w = a.first as? String else { return nil }
                return makeCard(w: w, py: a.count > 1 ? a[1] as? String : nil, vi: a.count > 3 ? a[3] as? String : nil, lapses: 0)
            }
        }
        if words.isEmpty { words = Store.shared.words.filter { $0.day == n }.map { makeCard(w: $0.w, py: $0.py, vi: $0.vi, lapses: 0) } }
        var asOf: Date? = nil
        if let s = sum?["asOf"] as? String { asOf = ISO8601DateFormatter().date(from: s) ?? { let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f.date(from: s) }() }
        let fresh = asOf.map { now.timeIntervalSince($0) < 36 * 3600 } ?? false
        return DayEntry(date: now, day: n, left: max(0, EXAM_N - n), streak: fresh ? (sum?["streak"] as? NSNumber)?.intValue : nil,
                        due: fresh ? (sum?["dueToday"] as? NSNumber)?.intValue : nil, behind: fresh ? (sum?["behindPlan"] as? NSNumber)?.intValue : nil,
                        words: words, asOf: asOf)
    }
}

let todayURL = URL(string: "hsk3://today?start=1")!

struct Seal: View {
    let left: Int
    let p: Pal
    var size: CGFloat = 1
    var body: some View {
        VStack(spacing: 1 * size) {
            Text("\(left)").font(.system(size: 21 * size, weight: .heavy, design: .rounded))
            Text("ngày tới thi").font(.system(size: 9 * size, weight: .bold, design: .rounded))
        }
        .foregroundColor(p.onAcc)
        .frame(width: 64 * size, height: 56 * size)
        .background(RoundedRectangle(cornerRadius: 12 * size, style: .continuous).fill(p.acc))
        .overlay(RoundedRectangle(cornerRadius: 10 * size, style: .continuous).inset(by: 3 * size).stroke(p.onAcc.opacity(0.9), lineWidth: 1.2))
        .rotationEffect(.degrees(4))
    }
}

struct Stat: View {
    let value: String
    let label: String
    let p: Pal
    var hot = false
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(value).font(.system(size: 17, weight: .bold, design: .rounded)).foregroundColor(hot ? p.acc : p.ink)
            Text(label).font(.system(size: 10.5, weight: .medium)).foregroundColor(p.mute).lineLimit(1)
        }
    }
}

struct DaySmall: View {
    let e: DayEntry
    let p: Pal
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Hôm nay").font(.system(size: 11.5, weight: .semibold, design: .rounded)).foregroundColor(p.mute)
                    Text("Ngày \(e.day)").font(.system(size: 26, weight: .heavy, design: .rounded)).foregroundColor(p.ink).minimumScaleFactor(0.7).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            Text("/\(EXAM_N) · còn \(e.left) ngày").font(.system(size: 11.5, weight: .semibold, design: .rounded)).foregroundColor(p.acc)
            Spacer(minLength: 4)
            HStack(spacing: 12) {
                Stat(value: "\(e.words.count)", label: "từ mới", p: p, hot: true)
                Stat(value: e.due.map { "\($0)" } ?? "–", label: "thẻ ôn", p: p)
                Stat(value: e.streak.map { "\($0)" } ?? "–", label: "chuỗi", p: p)
            }
        }
        .widgetURL(todayURL)
    }
}

struct DayMedium: View {
    let e: DayEntry
    let p: Pal
    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 0) {
                Text("Hôm nay").font(.system(size: 11.5, weight: .semibold, design: .rounded)).foregroundColor(p.mute)
                Text("Ngày \(e.day)").font(.system(size: 26, weight: .heavy, design: .rounded)).foregroundColor(p.ink).lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength: 4)
                Seal(left: e.left, p: p, size: 0.86)
                Spacer(minLength: 4)
                HStack(spacing: 10) {
                    Stat(value: e.due.map { "\($0)" } ?? "–", label: "thẻ ôn", p: p)
                    Stat(value: e.streak.map { "\($0)" } ?? "–", label: "chuỗi", p: p)
                }
            }
            .frame(width: 112, alignment: .leading)
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text(e.words.isEmpty ? "Hôm nay không có từ mới" : "\(e.words.count) từ mới").font(.system(size: 11.5, weight: .semibold, design: .rounded)).foregroundColor(p.mute)
                    Spacer(minLength: 0)
                    if let b = e.behind, b > 0 { Text("trễ \(b)").font(.system(size: 11, weight: .semibold, design: .rounded)).foregroundColor(p.acc) }
                }
                ForEach(Array(e.words.prefix(3).enumerated()), id: \.offset) { k, c in
                    HStack(spacing: 8) {
                        Text(c.w).font(.system(size: 18, weight: .medium)).foregroundColor(p.ink).lineLimit(1).minimumScaleFactor(0.6).frame(width: 52, alignment: .leading)
                        VStack(alignment: .leading, spacing: 0) {
                            pinyinText(c, p).font(.system(size: 12.5, weight: .semibold, design: .rounded)).lineLimit(1)
                            Text(c.vi).font(.system(size: 11)).foregroundColor(p.mute).lineLimit(1)
                        }
                    }
                    .padding(.top, k == 0 ? 5 : 3)
                }
                Spacer(minLength: 0)
                HStack(spacing: 4) {
                    Text(e.words.count > 3 ? "+\(e.words.count - 3) từ · " : "").font(.system(size: 11.5, weight: .medium)).foregroundColor(p.mute)
                    Text("Chạm để bắt đầu học ›").font(.system(size: 11.5, weight: .semibold, design: .rounded)).foregroundColor(p.acc)
                }
            }
        }
        .widgetURL(todayURL)
    }
}

struct DayCircular: View {
    let e: DayEntry
    var body: some View {
        Gauge(value: Double(min(e.day, EXAM_N)), in: 0...Double(EXAM_N)) {
            Text("thi")
        } currentValueLabel: {
            Text("\(e.left)").font(.system(size: 18, weight: .bold, design: .rounded))
        }
        .gaugeStyle(.accessoryCircular)
        .widgetURL(todayURL)
    }
}

struct DayRect: View {
    let e: DayEntry
    var body: some View {
        let tile = ZStack {
            RoundedRectangle(cornerRadius: 13, style: .continuous).fill(Color.primary.opacity(0.10))
            RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(Color.primary.opacity(0.55), lineWidth: 1.2)
            VStack(spacing: -2) {
                Text("\(e.left)").font(.system(size: 22, weight: .heavy, design: .rounded)).minimumScaleFactor(0.7).widgetAccentable()
                Text("ngày thi").font(.system(size: 9, weight: .semibold, design: .rounded)).opacity(0.75)
            }
        }
        .frame(width: 54, height: 54)
        LockCard(tile: tile,
                 caption: "Ngày \(e.day)",
                 main: "\(e.words.count) từ mới",
                 sub: [e.due.map { "\($0) thẻ ôn" }, e.streak.map { "chuỗi \($0)" }].compactMap { $0 }.joined(separator: " · ").ifEmpty("Chạm để bắt đầu học"),
                 extra: e.words.prefix(3).map { $0.w }.joined(separator: " "))
            .widgetURL(todayURL)
    }
}

extension String { func ifEmpty(_ d: String) -> String { isEmpty ? d : self } }

struct DayView: View {
    @Environment(\.widgetFamily) var family
    @Environment(\.colorScheme) var scheme
    let e: DayEntry
    var body: some View {
        let p = Pal(dark: scheme == .dark)
        Group {
            switch family {
            case .systemSmall: DaySmall(e: e, p: p)
            case .accessoryCircular: DayCircular(e: e)
            case .accessoryRectangular: DayRect(e: e)
            case .accessoryInline: Text("Ngày \(e.day) · còn \(e.left) ngày · \(e.words.count) từ mới").widgetURL(todayURL)
            default: DayMedium(e: e, p: p)
            }
        }
        .containerBackground(for: .widget) {
            if family == .accessoryCircular || family == .accessoryRectangular || family == .accessoryInline { Color.clear } else { p.card }
        }
    }
}

struct TodayWidget: Widget {
    let kind = "HSK3Today"
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: DayProvider()) { e in DayView(e: e) }
            .configurationDisplayName("Hôm nay")
            .description("Ngày học, số ngày tới thi, thẻ cần ôn và từ mới hôm nay. Chạm để bắt đầu học.")
            .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

// MARK: - Widget "Bộ thủ"

struct RadEntry: TimelineEntry {
    let date: Date
    let r: RadInfo?
    let seen: [String]      // chữ đã học có bộ này
    let fromToday: Bool
    let index: Int
    let total: Int
}

func radicalsForToday(_ n: Int) -> ([RadInfo], Int) {
    let st = Store.shared
    var list: [RadInfo] = []
    var seen = Set<String>()
    // bộ của các chữ trong từ mới hôm nay (bỏ bộ một nét)
    for w in st.words where w.day == n {
        for ch in w.w { if let g = st.chx[String(ch)], let r = st.radBy[g], r.kangxi > 6 || r.cls, !seen.contains(g) { list.append(r); seen.insert(g) } }
    }
    let todayCount = list.count
    // rồi tới các bộ trong tài liệu lớp
    for r in st.rads where r.cls && !seen.contains(r.g) { list.append(r); seen.insert(r.g) }
    return (list, todayCount)
}

struct RadProvider: TimelineProvider {
    func placeholder(in context: Context) -> RadEntry { entry(Date(), slotShift: 0) }
    func getSnapshot(in context: Context, completion: @escaping (RadEntry) -> Void) { completion(entry(Date(), slotShift: 0)) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<RadEntry>) -> Void) {
        let now = Date(), step: TimeInterval = 2 * 3600
        let slot = Int(now.timeIntervalSince1970 / step)
        var es: [RadEntry] = []
        for k in 0..<6 { let d = Date(timeIntervalSince1970: TimeInterval(slot + k) * step); es.append(entry(k == 0 ? now : d, slotShift: k)) }
        completion(Timeline(entries: es, policy: .atEnd))
    }
    func entry(_ d: Date, slotShift: Int) -> RadEntry {
        let n = max(1, Store.shared.dayN(d))
        let (list, todayCount) = radicalsForToday(n)
        guard !list.isEmpty else { return RadEntry(date: d, r: nil, seen: [], fromToday: false, index: 0, total: 0) }
        // trong ngày: xoay vòng các bộ của chữ hôm nay trước (2 giờ đổi 1 bộ)
        let pool = todayCount > 0 ? Array(list.prefix(max(todayCount, 3))) : list
        let slot = Int(d.timeIntervalSince1970 / 7200)
        let i = Step.wrap(slot + n * 7 + Step.offset("r"), pool.count)
        let r = pool[i]
        let learned = Set(Store.shared.words.filter { $0.day <= n }.flatMap { $0.w.map(String.init) })
        let seen = r.chars.map(String.init).filter { learned.contains($0) && $0 != r.g }
        return RadEntry(date: d, r: r, seen: Array(seen.prefix(6)), fromToday: i < todayCount, index: i, total: pool.count)
    }
}

func radURL(_ g: String) -> URL {
    var c = URLComponents(); c.scheme = "hsk3"; c.host = "radical"; c.queryItems = [URLQueryItem(name: "g", value: g)]
    return c.url ?? URL(string: "hsk3://open")!
}

struct RadHeader: View {
    let e: RadEntry
    let p: Pal
    var next: Bool = false
    var body: some View {
        HStack(spacing: 6) {
            Text("部").font(.system(size: 11, weight: .bold)).foregroundColor(p.onAcc)
                .frame(width: 18, height: 18).background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(p.acc))
            Text(e.fromToday ? "Bộ thủ hôm nay" : "Bộ thủ của lớp").font(.system(size: 11.5, weight: .semibold, design: .rounded)).foregroundColor(p.mute).lineLimit(1)
            Spacer(minLength: 0)
            if next { StepButton(step: 1, kind: "r", p: p) }
        }
    }
}

struct RadSmall: View {
    let e: RadEntry
    let p: Pal
    var body: some View {
        if let r = e.r {
            VStack(alignment: .leading, spacing: 0) {
                RadHeader(e: e, p: p, next: true)
                Spacer(minLength: 6)
                HStack(spacing: 10) {
                    Button(intent: StepIntent(step: 1, kind: "r")) { GridTile(ch: r.g, size: 60, p: p) }.buttonStyle(.plain)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(e.seen.prefix(3).joined(separator: " ")).font(.system(size: 17, weight: .medium)).foregroundColor(p.ink).lineLimit(1)
                        if !r.py.isEmpty { Text(r.py).font(.system(size: 12, weight: .semibold, design: .rounded)).foregroundColor(p.tone(toneOf(r.py))) }
                    }
                }
                Spacer(minLength: 6)
                Text(r.name).font(.system(size: 15, weight: .bold, design: .rounded)).foregroundColor(p.ink).lineLimit(1).minimumScaleFactor(0.7)
                Text(r.vi).font(.system(size: 12, weight: .medium)).foregroundColor(p.mute).lineLimit(1)
            }
            .widgetURL(radURL(r.g))
        }
    }
}

struct RadMedium: View {
    let e: RadEntry
    let p: Pal
    var body: some View {
        if let r = e.r {
            HStack(spacing: 14) {
                Button(intent: StepIntent(step: 1, kind: "r")) { GridTile(ch: r.g, size: 112, p: p) }.buttonStyle(.plain)
                VStack(alignment: .leading, spacing: 0) {
                    RadHeader(e: e, p: p, next: true)
                    Text(r.name).font(.system(size: 20, weight: .bold, design: .rounded)).foregroundColor(p.ink).lineLimit(1).minimumScaleFactor(0.7).padding(.top, 6)
                    HStack(spacing: 6) {
                        if !r.py.isEmpty { Text(r.py).font(.system(size: 14, weight: .semibold, design: .rounded)).foregroundColor(p.tone(toneOf(r.py))) }
                        Text(r.vi).font(.system(size: 13.5, weight: .medium)).foregroundColor(p.ink).lineLimit(2)
                    }
                    .padding(.top, 2)
                    Spacer(minLength: 4)
                    if !e.seen.isEmpty {
                        Text("Chữ đã học").font(.system(size: 10.5, weight: .semibold)).tracking(0.4).foregroundColor(p.faint)
                        Text(e.seen.joined(separator: "  ")).font(.system(size: 19, weight: .medium)).foregroundColor(p.ink).lineLimit(1).minimumScaleFactor(0.6)
                    } else {
                        Text(r.kangxi > 0 ? "Bộ số \(r.kangxi) (Khang Hy)" : "Bộ phận hay gặp").font(.system(size: 11.5, weight: .medium)).foregroundColor(p.faint)
                    }
                }
            }
            .widgetURL(radURL(r.g))
        }
    }
}

struct RadRect: View {
    let e: RadEntry
    var body: some View {
        if let r = e.r {
            LockCard(tile: Button(intent: StepIntent(step: 1, kind: "r")) { LockTile(text: r.g, h: 54) }.buttonStyle(.plain),
                     caption: r.kangxi > 0 ? "Bộ số \(r.kangxi)" : "Bộ phận chữ",
                     main: r.name,
                     sub: (r.py.isEmpty ? "" : r.py + " · ") + r.vi,
                     extra: e.seen.isEmpty ? "" : "Trong: " + e.seen.prefix(4).joined(separator: " "))
                .widgetURL(radURL(r.g))
        }
    }
}

struct RadCircular: View {
    let e: RadEntry
    var body: some View {
        if let r = e.r {
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 0) {
                    LockGlyph(ch: r.g, size: 38)
                    Text(r.name.replacingOccurrences(of: "Bộ ", with: "")).font(.system(size: 9, weight: .bold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.6).opacity(0.85).widgetAccentable()
                }
                .padding(.top, 2)
            }
            .widgetURL(radURL(r.g))
        }
    }
}

struct RadView: View {
    @Environment(\.widgetFamily) var family
    @Environment(\.colorScheme) var scheme
    let e: RadEntry
    var body: some View {
        let p = Pal(dark: scheme == .dark)
        Group {
            if e.r == nil { Text("Mở app HSK 3").font(.system(size: 13)).foregroundColor(p.mute) }
            else {
                switch family {
                case .systemSmall: RadSmall(e: e, p: p)
                case .accessoryRectangular: RadRect(e: e)
                case .accessoryCircular: RadCircular(e: e)
                default: RadMedium(e: e, p: p)
                }
            }
        }
        .containerBackground(for: .widget) { if family == .accessoryRectangular || family == .accessoryCircular { Color.clear } else { p.card } }
    }
}

struct RadicalWidget: Widget {
    let kind = "HSK3Radical"
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: RadProvider()) { e in RadView(e: e) }
            .configurationDisplayName("Bộ thủ")
            .description("Bộ thủ trong chữ hôm nay và 31 bộ của lớp. Chạm ô chữ để đổi bộ; tự đổi mỗi 2 giờ.")
            .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryCircular])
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
                Text("Mở app HSK 3").font(.system(size: 13, weight: .medium, design: .rounded)).foregroundColor(p.mute)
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

struct SentView: View {
    @Environment(\.widgetFamily) var family
    @Environment(\.colorScheme) var scheme
    let e: Entry
    var body: some View {
        let p = Pal(dark: scheme == .dark)
        Group {
            if e.cards.isEmpty {
                Text("Mở app HSK 3").font(.system(size: 13, weight: .medium, design: .rounded)).foregroundColor(p.mute)
            } else {
                switch family {
                case .systemSmall: SentSmall(e: e, p: p)
                case .accessoryRectangular: SentRect(e: e)
                default: SentMedium(e: e, p: p)
                }
            }
        }
        .containerBackground(for: .widget) { if family == .accessoryRectangular { Color.clear } else { p.card } }
    }
}

// kind giữ "HSK3WeakWords" để widget m đã đặt không bị mất
struct WeakWordsWidget: Widget {
    let kind = "HSK3WeakWords"
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: OffsetIntent.self, provider: Provider()) { e in
            EntryView(e: e)
        }
        .configurationDisplayName("Từ vựng")
        .description("Từ đã học theo lộ trình (từ mới hôm nay trước) kèm câu ví dụ. Màn hình khoá 5 phút đổi từ, luôn khớp với widget Câu ví dụ.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

struct SentenceWidget: Widget {
    let kind = "HSK3Sentence"
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: SentProvider()) { e in SentView(e: e) }
            .configurationDisplayName("Câu ví dụ")
            .description("Câu ví dụ của từ đang học, có pinyin và nghĩa. Đặt cạnh widget Từ vựng trên màn hình khoá: 2 ô cùng đổi từ mỗi 5 phút.")
            .supportedFamilies([.accessoryRectangular, .systemSmall, .systemMedium])
    }
}

@main
struct HSK3WidgetBundle: WidgetBundle {
    var body: some Widget {
        WeakWordsWidget()
        SentenceWidget()
        TodayWidget()
        RadicalWidget()
    }
}
