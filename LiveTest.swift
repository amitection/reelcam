// Copyright 2026 Amit Prasad. Licensed under the Apache License 2.0: see LICENSE and NOTICE.
import SwiftUI
import AVKit
// Drives the real app code with a video file in place of the camera. The camera and mic are never opened.
let app = NSApplication.shared; app.setActivationPolicy(.prohibited)
setvbuf(stdout, nil, _IONBF, 0); for k in ["prompter", "follow", "camera", "tab"] { UserDefaults.standard.removeObject(forKey: k) }   // an interrupted run leaves these behind
UserDefaults.standard.set(0, forKey: "countdown")
let src = URL(fileURLWithPath: CommandLine.arguments[1]), dir = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let s = Studio(); s.look = Look(); s.folder = dir.appendingPathComponent("movies")
let p = s.prompter; p.folder = dir.appendingPathComponent("scripts")
var fails = 0
func check(_ ok: Bool, _ t: String) { print(ok ? "ok  " : "FAIL", t); if !ok { fails += 1 } }
func wait(_ sec: Double, until: () -> Bool = { false }) { let e = Date().addingTimeInterval(sec); while Date() < e, !until() { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) } }
var feeding = true, mute = false
Thread.detachNewThread {
    while true { let asset = AVURLAsset(url: src), r = try! AVAssetReader(asset: asset)
        let v = AVAssetReaderTrackOutput(track: asset.tracks(withMediaType: .video)[0], outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange])
        let a = AVAssetReaderTrackOutput(track: asset.tracks(withMediaType: .audio)[0], outputSettings: [AVFormatIDKey: kAudioFormatLinearPCM]); r.add(v); r.add(a); r.startReading()
        let base = CACurrentMediaTime(); var nextA = a.copyNextSampleBuffer()
        func shift(_ b: CMSampleBuffer) -> CMSampleBuffer { var o: CMSampleBuffer?; var n = 0; CMSampleBufferGetSampleTimingInfoArray(b, entryCount: 0, arrayToFill: nil, entriesNeededOut: &n); var t = [CMSampleTimingInfo](repeating: .init(), count: n); CMSampleBufferGetSampleTimingInfoArray(b, entryCount: n, arrayToFill: &t, entriesNeededOut: &n)
            for i in 0..<n { t[i].presentationTimeStamp = t[i].presentationTimeStamp + CMTime(seconds: base, preferredTimescale: 48000); t[i].decodeTimeStamp = .invalid }; CMSampleBufferCreateCopyWithNewTiming(allocator: nil, sampleBuffer: b, sampleTimingEntryCount: n, sampleTimingArray: t, sampleBufferOut: &o); return o! }
        while let b = v.copyNextSampleBuffer() { let t = CMSampleBufferGetPresentationTimeStamp(b).seconds; let w = base + t - CACurrentMediaTime(); if w > 0 { Thread.sleep(forTimeInterval: w) }
            while !feeding { Thread.sleep(forTimeInterval: 0.01) }
            while let x = nextA, CMSampleBufferGetPresentationTimeStamp(x).seconds <= t { let y = shift(x); if !mute { s.q.sync { s.sound(y) } }; nextA = a.copyNextSampleBuffer() }
            let y = shift(b); s.q.sync { s.picture(y) } } } }
func files() -> [URL] { s.takes().map(\.url) }
func info(_ u: URL) -> (Double, Int, Int) { let a = AVURLAsset(url: u); return (a.duration.seconds, a.tracks(withMediaType: .video).count, a.tracks(withMediaType: .audio).count) }
func view<V: View>(_ v: V, _ w: CGFloat, _ h: CGFloat) -> (NSWindow, NSView) { let n = NSHostingView(rootView: v); n.frame = .init(x: 0, y: 0, width: w, height: h); let win = NSWindow(contentRect: n.frame, styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false); win.appearance = NSAppearance(named: .darkAqua); win.contentView = n; n.layoutSubtreeIfNeeded(); return (win, n) }
func shot(_ v: NSView, _ name: String) { wait(0.5); let r = v.bitmapImageRepForCachingDisplay(in: v.bounds)!; v.cacheDisplay(in: v.bounds, to: r); try! r.representation(using: .png, properties: [:])!.write(to: dir.appendingPathComponent(name + ".png")) }

// the two blurs: a small light on a grey wall spreads out, more with Blur than with Portrait, and more at a higher strength
let box = CGRect(x: 0, y: 0, width: W, height: H), ctx = CIContext(), cut = Cutout()
func spotLight(_ kind: String, _ blur: Double, mask: Double = 0) -> Int { let grey = { (v: Double, r: CGRect) in CIImage(color: CIColor(red: v, green: v, blue: v)).cropped(to: r) }
    let o = cut.place(grey(1, CGRect(x: 520, y: 940, width: 40, height: 40)).composited(over: grey(0.3, box)), grey(mask, box), on: kind, blur: blur, box); var px = [UInt8](repeating: 0, count: 4); ctx.render(o, toBitmap: &px, rowBytes: 4, bounds: CGRect(x: 540, y: 960, width: 1, height: 1), format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!); return Int(px[0]) }
let lights = [spotLight("Portrait", 0.1), spotLight("Portrait", 0.9), spotLight("Blur", 0.1), spotLight("Blur", 0.9)]; check(lights[0] > lights[1] && lights[2] > lights[3] && lights[0] > lights[2] && lights[1] > lights[3] && lights[3] >= 74, "Portrait is softer than Blur, and the strength slider works: \(lights)")
check(spotLight("Portrait", 0.5, mask: 0.3) > 70 && spotLight("Blur", 0.5, mask: 0.3) > 70, "no black patches where the cut-out is unsure: \(spotLight("Portrait", 0.5, mask: 0.3)) \(spotLight("Blur", 0.5, mask: 0.3))")
// thin parts of you keep their own colour on every background: a raised fingertip once came out black, and ears were painted over
func finger(_ on: String) -> [Int] { let skin = CIImage(color: CIColor(red: 0.8, green: 0.5, blue: 0.4)).cropped(to: box), strip = CIImage(color: .white).cropped(to: CGRect(x: 520, y: 600, width: 40, height: 700)).composited(over: CIImage(color: .black).cropped(to: box))
    var px = [UInt8](repeating: 0, count: 4); ctx.render(cut.place(skin, strip, on: on, blur: 0.6, box), toBitmap: &px, rowBytes: 4, bounds: CGRect(x: 540, y: 1270, width: 1, height: 1), format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!); return px.prefix(3).map(Int.init) }
for k in ["Portrait", "Blur", "Sand", "Black"] { let c = finger(k); check(abs(c[0] - 204) < 6 && abs(c[1] - 128) < 6 && abs(c[2] - 102) < 6, "a raised finger keeps its colour with \(k): \(c)") }
// the outline only moves where the photo moves: a table no longer switches between sharp and blurred, and a moving hand is followed at once
func plane(_ w: Int, _ h: Int, _ f: OSType, _ v: UInt8) -> CVPixelBuffer { var b: CVPixelBuffer?; CVPixelBufferCreate(nil, w, h, f, nil, &b); CVPixelBufferLockBaseAddress(b!, []); memset(CVPixelBufferGetBaseAddress(b!)!, Int32(v), CVPixelBufferGetDataSize(b!)); CVPixelBufferUnlockBaseAddress(b!, []); return b! }
func middle(_ b: CVPixelBuffer) -> Int { CVPixelBufferLockBaseAddress(b, .readOnly); defer { CVPixelBufferUnlockBaseAddress(b, .readOnly) }; return Int(CVPixelBufferGetBaseAddress(b)!.assumingMemoryBound(to: UInt8.self)[256 * CVPixelBufferGetBytesPerRow(b) + 190]) }
let calm = Cutout(); var kept: [Int] = []; for i in 0..<60 { let m = plane(384, 512, kCVPixelFormatType_OneComponent8, i % 2 == 0 ? 255 : 0); calm.steady(m, plane(576, 1024, kCVPixelFormatType_32BGRA, UInt8(120 + i % 3))); kept.append(middle(m)) }
let gone = plane(384, 512, kCVPixelFormatType_OneComponent8, 0); calm.steady(gone, plane(576, 1024, kCVPixelFormatType_32BGRA, 180)); check(kept.min()! > 240 && middle(gone) < 10, "a still table stays as it is (never below \(kept.min()!) of 255), and real movement is followed at once (\(middle(gone)))")
// an effect belongs to your own room: a studio background wins, and the effect is still there when you come back
var l16 = Look(saved: Data(#"{"backdrop":"Portrait","blur":0.59}"#.utf8))!; let moved = l16.backdrop.isEmpty && l16.effect == "Portrait" && l16.behind == "Portrait" && l16.blur == 0.59
l16.backdrop = "Sand"; let studio = l16.behind; l16.backdrop = ""; check(moved && studio == "Sand" && l16.behind == "Portrait", "effects: kept from version 1.6, off with a studio background, back with your room")
// older saved settings survive the update
let old = Look(saved: Data(#"{"zoom":1.3,"x":0.1,"y":0,"brightness":0.2,"contrast":1,"colour":1,"warmth":0.4,"autoCentre":false}"#.utf8))
check(old?.zoom == 1.3 && old?.warmth == 0.4 && old?.autoCentre == false && old?.flip == false && old?.sharpness == 0, "settings from the first version are kept")

if ProcessInfo.processInfo.processName == "script" {
p.load(); p.add(); p.write((1...60).map { "word\($0)" }.joined(separator: " ")); UserDefaults.standard.set(true, forKey: "prompter")
// following a voice: the words arrive one at a time, as they do from the recogniser
let text = "Hi, I'm filming this on my Mac. The wall behind me isn't real, it's one of eight studio backdrops. I changed it with one click. My script moves when I speak, and it waits when I stop. When I'm done, the video is saved on my Mac, ready to post."
func follow(_ spoken: String, from f: Follower = Follower(text)) -> (Follower, worst: Int) { var f = f, said: [String] = [], worst = 0; for w in spoken.split(separator: " ").map(String.init) { let was = f.at; said.append(w); f.hear(Array(said.suffix(9))); worst = max(worst, abs(f.at - was)) }; return (f, worst) }
func spot(_ f: Follower) -> String { f.words[max(0, f.at - 3)..<f.at].joined(separator: " ") }
let full = follow(text); check(full.0.at == full.0.words.count && full.worst <= 1, "every word said: it reaches the end one word at a time")
let rough = follow("hi I am filming this on my Mark the war behind me is not real its one of ate studio back drops I changed it with one clique my scripts move when I speak and it weights when I stop"); check(spot(rough.0) == "when i stop", "misheard words: still in the right place (\(spot(rough.0)))")
let extra = follow("hi I'm filming this on my mac so um yeah basically what I wanted to say is the wall behind me isn't real"); check(spot(extra.0) == "me isnt real", "extra words are ignored (\(spot(extra.0)))")
let aside = follow("well anyway let me tell you about my dog who is called Max", from: follow("hi I'm filming this on my mac").0); check(aside.0.at == 7, "talking about something else does not move it (\(aside.0.at))")
let skip = follow("hi I'm filming this on my mac my script moves when I speak"); check(spot(skip.0) == "when i speak", "skipping two lines: it catches up (\(spot(skip.0)))")
let again = follow("the wall behind me isn't real it's one of", from: follow("hi I'm filming this on my mac the wall behind me isn't real it's one of eight studio backdrops I changed it").0); check(spot(again.0) == "its one of", "saying a line again: it goes back (\(spot(again.0)))")
// typing in the middle of a script: the cursor stays where you type
func editor(_ v: NSView) -> NSTextView? { if let t = v as? NSTextView, t.isEditable, !t.isFieldEditor { return t }; for k in v.subviews { if let t = editor(k) { return t } }; return nil }
let (we, ve) = view(Scripts(p: p), 820, 560); p.write("one two three four"); wait(0.4)
if let t = editor(ve) { we.makeFirstResponder(t); t.setSelectedRange(NSRange(location: 4, length: 0)); for c in "and a " { t.insertText(String(c), replacementRange: t.selectedRange()); wait(0.08) }
    let typed = p.script!.text; let spot = t.selectedRange().location; t.deleteBackward(nil); wait(0.1); check(typed == "one and a two three four" && spot == 10 && p.script!.text == "one and atwo three four" && t.selectedRange().location == 9, "typing and deleting in the middle of a script leaves the cursor there: \"\(typed)\", cursor at \(spot) of 10") } else { check(false, "the script editor was found") }
p.write((1...60).map { "word\($0)" }.joined(separator: " "))
// the same at a steady speed, switched on (without opening the floating window)
UserDefaults.standard.set(false, forKey: "follow"); let p2 = Prompter(); p2.folder = p.folder; p2.load(); p2.chosen = p.chosen; p2.pace = 180; check(p2.on, "switched on is remembered"); p2.play(); wait(3); let a1 = p2.read; check(abs(a1 - 6) < 0.6, "after a 1 second start, 2 seconds at 180 words a minute is 6 words: \(String(format: "%.1f", a1))")
let a2 = p2.read; p2.pace = 90; check(abs(p2.read - a2) < 0.3, "changing the speed does not make it jump"); p2.pause(); let a3 = p2.read; wait(1); check(p2.read == a3 && a3 > 5, "pause holds the place"); p2.pause(); wait(1); check(abs(p2.read - a3 - 1.5) < 0.4, "and it goes on from there"); let (wq, vq) = view(PromptView(p: p2), 560, 200); _ = wq; shot(vq, "prompter"); p2.reset(); check(p2.read == 0, "back to the start after recording")
UserDefaults.standard.set(true, forKey: "follow"); let p3 = Prompter(); p3.folder = dir.appendingPathComponent("voice"); p3.load(); p3.add(); p3.write(text); p3.size = 26; p3.listening = true; let (wv, vv) = view(PromptView(p: p3), 560, 200); _ = wv; var said: [String] = []; for w in text.split(separator: " ").prefix(26).map(String.init) { said.append(w); p3.hear(Array(said.suffix(9))); wait(0.04) }; check(p3.place.at == 26, "the window follows the voice"); wait(0.8); shot(vv, "voice"); p3.listening = false
UserDefaults.standard.removeObject(forKey: "prompter"); UserDefaults.standard.removeObject(forKey: "follow")
print(fails == 0 ? "ALL PASSED" : "\(fails) FAILED"); exit(fails == 0 ? 0 : 1) }
let (w1, v1) = view(Main(s: s), 860, 900); s.size = "1920 × 1440"; s.phase = .waiting; wait(0.3); _ = w1
wait(4) { s.phase == .live }; check(s.phase == .live, "preview goes live when the picture arrives")
if ProcessInfo.processInfo.processName == "cable" {
if CommandLine.arguments.count < 3 { wait(1.1); s.toggle(); wait(8); s.toggle(); wait(4) { s.saving == nil } }   // the film the stand-in phone will send
// the iPhone by cable: a stand-in for macOS's USB service and Moblin plays a video to the real receiving code
let film = URL(fileURLWithPath: CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : s.last!.path), plug = dir.appendingPathComponent("mux").path; var plugged = false, serving = false, line: Int32 = -1
func big(_ v: Int, _ n: Int) -> Data { Data((0..<n).reversed().map { UInt8(v >> (8 * $0) & 255) }) }
Thread.detachNewThread {
    let l = socket(AF_UNIX, SOCK_STREAM, 0); var a = sockaddr_un(); a.sun_family = sa_family_t(AF_UNIX); withUnsafeMutableBytes(of: &a.sun_path) { $0.copyBytes(from: plug.utf8) }; withUnsafePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { _ = bind(l, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) } }; listen(l, 4); signal(SIGPIPE, SIG_IGN)
    func out(_ c: Int32, _ d: Data) -> Bool { d.withUnsafeBytes { p in var at = 0; while at < d.count { let n = write(c, p.baseAddress! + at, d.count - at); if n <= 0 { return false }; at += n }; return true } }
    func take(_ c: Int32, _ n: Int) -> Data { var d = Data(count: n); let k = d.withUnsafeMutableBytes { recv(c, $0.baseAddress!, n, MSG_WAITALL) }; return k == n ? d : Data() }
    while true { let c = accept(l, nil, nil); Thread.detachNewThread { defer { close(c) }
        while true { let h = take(c, 16); guard h.count == 16 else { return }; let body = take(c, (Int(h[0]) | Int(h[1]) << 8) - 16); guard let q = (try? PropertyListSerialization.propertyList(from: body, format: nil)) as? [String: Any] else { return }
            let connect = q["MessageType"] as? String == "Connect", port = connect && q["PortNumber"] as? Int == Int(UInt16(7790).bigEndian)
            let r = try! PropertyListSerialization.data(fromPropertyList: connect ? ["Number": serving && port ? 0 : 3] : ["DeviceList": [["DeviceID": 4, "Properties": ["ConnectionType": "Network"]]] + (plugged ? [["DeviceID": 7, "Properties": ["ConnectionType": "USB"]]] : [])], format: .xml, options: 0)
            _ = out(c, Data([UInt8((16 + r.count) & 255), UInt8((16 + r.count) >> 8), 0, 0, 1, 0, 0, 0, 8, 0, 0, 0, 1, 0, 0, 0]) + r); if connect, serving, port { break }; if connect { return } }
        guard take(c, 6) == Data([1, 0, 0, 0, 1, 1]) else { return }; line = c; _ = out(c, Data([2]) + big(7, 4) + Data([1]) + big(2, 4) + Data("{}".utf8))
        var clock = 5_000_000.0                                                    // the phone's clock has nothing to do with the Mac's
        while true { let asset = AVURLAsset(url: film), r = try! AVAssetReader(asset: asset), v = AVAssetReaderTrackOutput(track: asset.tracks(withMediaType: .video)[0], outputSettings: nil); r.add(v); r.startReading(); let t0 = CACurrentMediaTime(); var first = true, span = 0.0
            while let b = v.copyNextSampleBuffer() { guard let data = CMSampleBufferGetDataBuffer(b), CMBlockBufferGetDataLength(data) > 0 else { continue }; let f = CMSampleBufferGetFormatDescription(b)!, t = CMSampleBufferGetPresentationTimeStamp(b).seconds
                if first { let d = CMVideoFormatDescriptionGetDimensions(f), atoms = CMFormatDescriptionGetExtension(f, extensionKey: kCMFormatDescriptionExtension_SampleDescriptionExtensionAtoms) as! [String: Any], rec = atoms["hvcC"] as! Data; let m = Data([1]) + big(Int(d.width), 2) + big(Int(d.height), 2) + big(rec.count, 4) + rec; guard out(c, Data([3]) + big(m.count, 4) + m) else { return } }
                let w = t0 + t - CACurrentMediaTime(); if w > 0 { Thread.sleep(forTimeInterval: w) }
                var bytes = Data(count: CMBlockBufferGetDataLength(data)); _ = bytes.withUnsafeMutableBytes { CMBlockBufferCopyDataBytes(data, atOffset: 0, dataLength: $0.count, destination: $0.baseAddress!) }
                let key = first || (CMSampleBufferGetSampleAttachmentsArray(b, createIfNecessary: false) as? [[CFString: Any]])?.first?[kCMSampleAttachmentKey_NotSync] as? Bool != true
                guard out(c, Data([4]) + big(9 + bytes.count, 4) + big(Int((clock + t) * 1e6), 8) + Data([key ? 1 : 0]) + bytes) else { return }; first = false; span = t }
            clock += span + 1 / 30 } } } }
feeding = false; s.look = Look(); s.cable.mux = plug; s.pickCamera(Cable.id); wait(2.6); check(s.phase == .waiting && s.phone == .unplugged, "by cable: asks you to plug the iPhone in"); shot(v1, "plugin")
plugged = true; wait(3) { s.phone == .quiet }; check(s.phone == .quiet, "by cable: plugged in, asks you to press Go live"); shot(v1, "golive")
serving = true; wait(5) { s.phase == .live }; check(s.phase == .live && s.phone == .live, "by cable: the picture arrives, \(s.size)"); UserDefaults.standard.set(1, forKey: "tab"); wait(1); shot(v1, "cable")
wait(1.1); s.toggle(); wait(2); plugged = false; serving = false; shutdown(line, SHUT_RDWR); wait(6) { !s.recording }; wait(3) { s.saving == nil }; check(!s.recording && info(s.last!).0 > 1.5 && s.toast?.bad == true, "cable pulled out mid-recording: saved, and says so"); plugged = true; serving = true; wait(5) { s.phase == .live }; check(s.phase == .live, "plugged back in, the picture returns by itself")
wait(120) { FileManager.default.fileExists(atPath: "alone") }                                          // speed only means something when nothing else is running: build.sh says when
s.look.effect = "Portrait"; s.look.zoom = 1.86; s.look.sharpness = 1; wait(2)                                     // the heaviest case: 4K, cut out, zoomed, sharpened
wait(1.1); s.toggle(); wait(6); s.toggle(); wait(4) { s.saving == nil }; let byCable = AVURLAsset(url: s.last!).tracks(withMediaType: .video)[0]; check(abs(info(s.last!).0 - 6) < 0.6 && abs(Double(byCable.nominalFrameRate) - 30) < 1.5, "by cable with Portrait: recorded \(String(format: "%.1f", info(s.last!).0)) of 6 s at \(String(format: "%.1f", byCable.nominalFrameRate)) pictures a second (\(s.toast?.text ?? "-"))")
s.pickCamera("none"); wait(2.6); check(s.phase != .live && s.phone == .unplugged, "picking another camera lets go of the iPhone")
print(fails == 0 ? "ALL PASSED" : "\(fails) FAILED"); exit(fails == 0 ? 0 : 1) }
wait(2) { s.tooClose }; check(s.tooClose, "a head that is too big for a reel gets a move-back hint")
s.look.flip = true
// teleprompter: catalogue on disk, moves with the recording, never jumps
p.load(); check(p.scripts.isEmpty, "no scripts to begin with"); p.add(); p.write((1...60).map { "word\($0)" }.joined(separator: " ")); p.rename("Day 2: intro/hook"); check(p.chosen == "Day 2- intro-hook" && p.script?.words == 60 && p.problem == nil, "a script can be written and named: \(p.chosen)")
p.add(); p.rename("Day 2- intro-hook"); check(p.scripts.count == 2 && p.chosen == "Day 2- intro-hook 2", "the same name twice does not overwrite the first"); let (ws, vs) = view(Scripts(p: p), 820, 560); _ = ws; p.bin(); check(p.scripts.count == 1 && p.script?.words == 60, "deleting one keeps the other")
p.pace = 180; p.play(); check(p.since == nil, "switched off, it stays still")
UserDefaults.standard.set(true, forKey: "prompter"); let (wp, vp) = view(PromptView(p: p), 560, 200); _ = wp
let began = Date(); s.toggle(); check(s.recording && s.saving != nil && !files().contains { $0 == s.saving }, "recording; the unfinished file is hidden from the list"); wait(4); shot(v1, "recording")
let took = Date().timeIntervalSince(began); s.toggle(); wait(5) { s.saving == nil }; wait(0.3)
shot(vs, "scripts")
let one = info(s.last!); check(abs(one.0 - took) < 0.5 && one.1 == 1 && one.2 == 1 && s.last!.lastPathComponent.hasPrefix("ReelCam "), "flipped recording saved: \(String(format: "%.1f", one.0)) of \(String(format: "%.1f", took)) s, picture and sound"); shot(v1, "saved"); print("     message:", s.toast!.text)
UserDefaults.standard.set(2, forKey: "countdown"); s.toggle(); check(s.count == 2 && !s.recording, "a countdown comes first"); shot(v1, "countdown"); s.toggle(); wait(2.5); check(s.count == 0 && !s.recording, "pressing again cancels it")
let c0 = Date(); s.toggle(); wait(4) { s.recording }; let held = Date().timeIntervalSince(c0); check(s.recording && s.count == 0 && abs(held - 2) < 0.3, "recording starts by itself after \(String(format: "%.1f", held)) of 2 s"); wait(1.5); s.toggle(); wait(4) { s.saving == nil }; UserDefaults.standard.set(0, forKey: "countdown")
wait(1.1); s.toggle(); s.toggle(); wait(4) { s.saving == nil }; check(!s.recording && s.saving == nil, "pressing record twice quickly does not get stuck (\(s.toast?.text ?? "-"))")
wait(1.1); s.toggle(); wait(2); var quit = false; s.finishBeforeQuit { quit = true }; wait(5) { quit }; check(quit && info(s.last!).0 > 1.5, "quitting while recording saves first: \(String(format: "%.1f", info(s.last!).0)) s")
wait(1.1); s.toggle(); wait(2); s.toggle(); quit = false; s.finishBeforeQuit { quit = true }; wait(5) { quit }; check(quit && info(s.last!).0 > 1.5, "quitting right after Stop waits for the file")
wait(1.1); s.toggle(); wait(2); feeding = false; wait(6) { !s.recording }; wait(3) { s.saving == nil }; check(!s.recording && info(s.last!).0 > 1.5 && s.toast?.bad == true, "camera stops mid-recording: saved, and says so"); shot(v1, "lost"); feeding = true; wait(4) { s.phase == .live }; check(s.phase == .live, "picture comes back by itself")
wait(1.1); mute = true; wait(0.2); s.toggle(); wait(7); s.toggle(); wait(4) { s.saving == nil }; check(abs(info(s.last!).0 - 7) < 0.5 && s.toast?.text.contains("no sound") == true, "no mic at all: the whole picture is still saved, \(String(format: "%.1f", info(s.last!).0)) of 7 s, and says so"); mute = false
let good = s.folder; s.folder = URL(fileURLWithPath: "/System"); s.toggle(); wait(3) { !s.recording }; check(!s.recording && s.saving == nil && s.toast?.bad == true, "a folder it cannot write to gives a message: \(s.toast?.text ?? "-")"); s.folder = good
s.toast = nil; s.look.flip = false; let (w2, v2) = view(Recordings(s: s), 900, 680); _ = w2; s.picked = s.last; wait(2.5); shot(v2, "recordings")
for (p, n) in [(Studio.Phase.denied, "denied"), (.noCamera, "nocamera")] { feeding = false; wait(2.6); s.phase = p; shot(v1, n) }
feeding = true; wait(3) { s.phase == .live }; s.look.brightness = 0.2; s.look.sharpness = 0.4; shot(v1, "ready")
s.macBackground = true; s.look.backdrop = "Sand"; UserDefaults.standard.set(1, forKey: "tab"); let r0 = v1.bitmapImageRepForCachingDisplay(in: v1.bounds)!; wait(0.15); v1.cacheDisplay(in: v1.bounds, to: r0); try! r0.representation(using: .png, properties: [:])!.write(to: dir.appendingPathComponent("twice.png")); wait(0.5); check(!s.macBackground, "the double background warning goes away when macOS stops")
// a backdrop, live
s.look = Look(); s.look.backdrop = "Charcoal"; wait(1); let t0 = s.takes().count; wait(1.1); s.toggle(); wait(4); s.toggle(); wait(4) { s.saving == nil }; check(s.takes().count == t0 + 1 && info(s.last!).0 > 3.5, "recording with a backdrop: \(String(format: "%.1f", info(s.last!).0)) s")
for (i, n) in ["framing", "looktab", "scripttab"].enumerated() { UserDefaults.standard.set(i, forKey: "tab"); shot(v1, n) }; UserDefaults.standard.removeObject(forKey: "tab")
print(fails == 0 ? "ALL PASSED" : "\(fails) FAILED"); exit(fails == 0 ? 0 : 1)
