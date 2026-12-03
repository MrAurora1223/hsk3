import Foundation
import Capacitor
import AVFoundation
import MediaPlayer
import WidgetKit

/// Plugin đọc của app HSK 3 (Capacitor 8, iOS 15+).
/// - say: đọc 1 câu (thẻ từ, câu ví dụ), trả về khi đọc xong.
/// - play: nhận cả danh sách câu (Nghe thụ động) rồi tự đọc nối tiếp ở phía native,
///   nên vẫn đọc khi khoá màn hình (cần UIBackgroundModes = audio trong Info.plist).
/// - Sự kiện gửi về JS: "progress" {seg, item, line}, "state" {playing, reason?, ended?}.
@objc(HskAudioPlugin)
public class HskAudioPlugin: CAPPlugin, CAPBridgedPlugin, AVSpeechSynthesizerDelegate {
    public let identifier = "HskAudioPlugin"
    public let jsName = "HskAudio"
    public let pluginMethods: [CAPPluginMethod] = [
        CAPPluginMethod(name: "voices", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "say", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "play", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "pause", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "resume", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "stop", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "setSleep", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "reloadWidgets", returnType: CAPPluginReturnPromise)
    ]

    private struct Seg {
        let text: String
        let lang: String
        let rate: Float
        let pitch: Float
        let voice: String
        let post: Double
        let item: Int
        let line: Int
    }

    private let synth = AVSpeechSynthesizer()
    private var segs: [Seg] = []
    private var titles: [String] = []
    private var loopMode = "list"      // list | item | once
    private var startAt = 0
    private var tail = -1              // chỉ số câu cuối cùng đã đưa vào hàng đợi
    private var queued = 0             // số câu đang nằm trong hàng đợi của synthesizer
    private var gen = 0                // tăng mỗi lần dừng/nhảy để bỏ qua sự kiện của câu cũ
    private var uttMap: [ObjectIdentifier: (Int, Int)] = [:]   // câu → (gen, chỉ số; -1 = say)
    private var sayCalls: [ObjectIdentifier: CAPPluginCall] = [:]
    private var listMode = false
    private var paused = false
    private var sleepAt: Date? = nil
    private var curItem = -1
    private var remoteReady = false

    override public func load() {
        synth.delegate = self
    }

    // MARK: - tiện ích

    private func num(_ v: JSValue?, _ d: Double) -> Double {
        if let x = v as? Double { return x }
        if let x = v as? Int { return Double(x) }
        if let x = v as? NSNumber { return x.doubleValue }
        if let x = v as? Float { return Double(x) }
        return d
    }

    private func activateSession() {
        let s = AVAudioSession.sharedInstance()
        do {
            try s.setCategory(.playback, mode: .spokenAudio, options: [])
            try s.setActive(true)
        } catch {
            CAPLog.print("HskAudio: không bật được audio session: \(error)")
        }
    }

    private func makeUtt(_ text: String, _ lang: String, _ rate: Float, _ pitch: Float, _ voice: String, _ post: Double) -> AVSpeechUtterance {
        let u = AVSpeechUtterance(string: text)
        var v: AVSpeechSynthesisVoice? = nil
        if voice == "sys" {
            // 2026.12.03a: "Theo Cài đặt iPhone" — dùng giọng/tốc độ/cao độ ở Trợ năng → Nội dung được đọc
            if #available(iOS 14.0, *) { u.prefersAssistiveTechnologySettings = true }
        } else if !voice.isEmpty { v = AVSpeechSynthesisVoice(identifier: voice) }
        u.voice = v ?? AVSpeechSynthesisVoice(language: lang)
        let r = AVSpeechUtteranceDefaultSpeechRate * rate
        u.rate = min(max(r, AVSpeechUtteranceMinimumSpeechRate), AVSpeechUtteranceMaximumSpeechRate)
        u.pitchMultiplier = min(max(pitch, 0.5), 2.0)
        u.postUtteranceDelay = max(0, post)
        return u
    }

    // MARK: - API cho JS

    @objc func voices(_ call: CAPPluginCall) {
        var res: [[String: Any]] = []
        for v in AVSpeechSynthesisVoice.speechVoices() {
            var g = "unknown"
            if v.gender == .male { g = "male" } else if v.gender == .female { g = "female" }
            res.append(["id": v.identifier, "name": v.name, "lang": v.language, "quality": v.quality.rawValue, "gender": g])
        }
        call.resolve(["voices": res])
    }

    @objc func say(_ call: CAPPluginCall) {
        let text = call.getString("text") ?? ""
        let lang = call.getString("lang") ?? "zh-CN"
        let rate = Float(num(call.getValue("rate"), 1))
        let pitch = Float(num(call.getValue("pitch"), 1))
        let voice = call.getString("voice") ?? ""
        DispatchQueue.main.async {
            self.stopAll(notify: true, reason: "say")
            self.activateSession()
            let u = self.makeUtt(text, lang, rate, pitch, voice, 0)
            let k = ObjectIdentifier(u)
            self.uttMap[k] = (self.gen, -1)
            self.sayCalls[k] = call
            self.synth.speak(u)
        }
    }

    @objc func play(_ call: CAPPluginCall) {
        guard let arr = call.getArray("segs", JSObject.self) else {
            call.reject("Thiếu segs")
            return
        }
        let ttl = call.getArray("titles", String.self) ?? []
        let start = call.getInt("start") ?? 0
        let loop = call.getString("loop") ?? "list"
        var list: [Seg] = []
        list.reserveCapacity(arr.count)
        for o in arr {
            list.append(Seg(
                text: (o["text"] as? String) ?? "",
                lang: (o["lang"] as? String) ?? "zh-CN",
                rate: Float(num(o["rate"], 1)),
                pitch: Float(num(o["pitch"], 1)),
                voice: (o["voice"] as? String) ?? "",
                post: num(o["post"], 0.8),
                item: Int(num(o["item"], 0)),
                line: Int(num(o["line"], 0))))
        }
        DispatchQueue.main.async {
            self.stopAll(notify: false)
            self.segs = list
            self.titles = ttl
            self.loopMode = loop
            self.listMode = !list.isEmpty
            self.paused = false
            self.startAt = list.isEmpty ? 0 : max(0, min(start, list.count - 1))
            self.tail = -1
            self.curItem = -1
            self.activateSession()
            self.setupRemote()
            self.fill()
            self.notifyListeners("state", data: ["playing": self.listMode])
            call.resolve()
        }
    }

    @objc func pause(_ call: CAPPluginCall) {
        DispatchQueue.main.async { self.doPause(); call.resolve() }
    }

    @objc func resume(_ call: CAPPluginCall) {
        DispatchQueue.main.async { self.doResume(); call.resolve() }
    }

    @objc func stop(_ call: CAPPluginCall) {
        DispatchQueue.main.async { self.stopAll(notify: true, reason: "stop"); call.resolve() }
    }

    /// 2026.12.02b: app vừa đồng bộ xong → widget "Từ hay quên" tải lại ngay
    @objc func reloadWidgets(_ call: CAPPluginCall) {
        if #available(iOS 14.0, *) { WidgetCenter.shared.reloadAllTimelines() }
        call.resolve()
    }

    @objc func setSleep(_ call: CAPPluginCall) {
        let m = num(call.getValue("minutes"), 0)
        DispatchQueue.main.async {
            self.sleepAt = m > 0 ? Date().addingTimeInterval(m * 60) : nil
            call.resolve()
        }
    }

    // MARK: - hàng đợi

    private func firstOfItem(_ it: Int) -> Int {
        return segs.firstIndex(where: { $0.item == it }) ?? 0
    }

    private func nextIndex(_ i: Int) -> Int {
        if segs.isEmpty { return -1 }
        if i < 0 { return startAt }
        let n = i + 1
        if loopMode == "item" {
            if n >= segs.count || segs[n].item != segs[i].item { return firstOfItem(segs[i].item) }
            return n
        }
        if n >= segs.count { return loopMode == "list" ? 0 : -1 }
        return n
    }

    /// Luôn giữ sẵn 4 câu trong hàng đợi của synthesizer để đọc liền mạch khi màn hình khoá.
    private func fill() {
        guard listMode, !paused else { return }
        while queued < 4 {
            let n = nextIndex(tail)
            if n < 0 { break }
            let s = segs[n]
            let u = makeUtt(s.text, s.lang, s.rate, s.pitch, s.voice, s.post)
            uttMap[ObjectIdentifier(u)] = (gen, n)
            queued += 1
            tail = n
            synth.speak(u)
        }
    }

    private func stopAll(notify: Bool, reason: String = "stop") {
        let wasList = listMode
        gen += 1
        queued = 0
        tail = -1
        listMode = false
        paused = false
        for (_, c) in sayCalls { c.resolve() }
        sayCalls.removeAll()
        uttMap.removeAll()
        if synth.isSpeaking || synth.isPaused { synth.stopSpeaking(at: .immediate) }
        if notify && wasList { notifyListeners("state", data: ["playing": false, "reason": reason]) }
        updateNowPlaying()
    }

    private func doPause() {
        guard listMode, !paused else { return }
        paused = true
        synth.pauseSpeaking(at: .immediate)
        notifyListeners("state", data: ["playing": false, "reason": "pause"])
        updateNowPlaying()
    }

    private func doResume() {
        guard listMode else { return }
        paused = false
        activateSession()
        if synth.isPaused { synth.continueSpeaking() } else { fill() }
        notifyListeners("state", data: ["playing": true])
        updateNowPlaying()
    }

    private func skip(_ d: Int) {
        guard !segs.isEmpty else { return }
        let lastItem = segs[segs.count - 1].item
        let it = max(0, min((curItem < 0 ? 0 : curItem) + d, lastItem))
        let idx = firstOfItem(it)
        gen += 1
        queued = 0
        uttMap.removeAll()
        if synth.isSpeaking || synth.isPaused { synth.stopSpeaking(at: .immediate) }
        listMode = true
        paused = false
        startAt = idx
        tail = -1
        curItem = -1
        activateSession()
        fill()
        notifyListeners("state", data: ["playing": true])
    }

    // MARK: - màn hình khoá / tai nghe

    private func setupRemote() {
        if remoteReady { return }
        remoteReady = true
        let cc = MPRemoteCommandCenter.shared()
        cc.playCommand.isEnabled = true
        cc.pauseCommand.isEnabled = true
        cc.togglePlayPauseCommand.isEnabled = true
        cc.nextTrackCommand.isEnabled = true
        cc.previousTrackCommand.isEnabled = true
        cc.playCommand.addTarget { [weak self] _ in self?.doResume(); return .success }
        cc.pauseCommand.addTarget { [weak self] _ in self?.doPause(); return .success }
        cc.togglePlayPauseCommand.addTarget { [weak self] _ in
            guard let s = self else { return .commandFailed }
            if s.paused || !s.listMode { s.doResume() } else { s.doPause() }
            return .success
        }
        cc.nextTrackCommand.addTarget { [weak self] _ in self?.skip(1); return .success }
        cc.previousTrackCommand.addTarget { [weak self] _ in self?.skip(-1); return .success }
    }

    private func updateNowPlaying() {
        var info: [String: Any] = [MPMediaItemPropertyArtist: "HSK 3 · Nghe thụ động"]
        info[MPMediaItemPropertyTitle] = (curItem >= 0 && curItem < titles.count) ? titles[curItem] : "HSK 3"
        info[MPNowPlayingInfoPropertyPlaybackRate] = (listMode && !paused) ? 1.0 : 0.0
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    // MARK: - AVSpeechSynthesizerDelegate

    public func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didStart utterance: AVSpeechUtterance) {
        let k = ObjectIdentifier(utterance)
        DispatchQueue.main.async {
            guard let m = self.uttMap[k], m.0 == self.gen, m.1 >= 0, m.1 < self.segs.count else { return }
            if let t = self.sleepAt, Date() >= t {
                self.sleepAt = nil
                self.stopAll(notify: true, reason: "sleep")
                return
            }
            let s = self.segs[m.1]
            if s.item != self.curItem {
                self.curItem = s.item
                self.updateNowPlaying()
            }
            self.notifyListeners("progress", data: ["seg": m.1, "item": s.item, "line": s.line])
        }
    }

    public func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let k = ObjectIdentifier(utterance)
        DispatchQueue.main.async { self.done(k) }
    }

    public func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        let k = ObjectIdentifier(utterance)
        DispatchQueue.main.async { self.done(k) }
    }

    private func done(_ k: ObjectIdentifier) {
        if let c = sayCalls.removeValue(forKey: k) { c.resolve() }
        guard let m = uttMap.removeValue(forKey: k) else { return }
        guard m.0 == gen, m.1 >= 0 else { return }
        queued = max(0, queued - 1)
        if listMode && !paused {
            fill()
            if queued == 0 {
                listMode = false
                notifyListeners("state", data: ["playing": false, "ended": true])
                updateNowPlaying()
            }
        }
    }
}
