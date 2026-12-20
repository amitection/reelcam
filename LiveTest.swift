// Copyright 2026 Amit Prasad. Licensed under the Apache License 2.0: see LICENSE and NOTICE.
import SwiftUI
import AVKit
// Drives the real app code with a video file in place of the camera. The camera and mic are never opened.
let app = NSApplication.shared; app.setActivationPolicy(.prohibited)
setvbuf(stdout, nil, _IONBF, 0)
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
// an effect belongs to your own room: a studio background wins, and the effect is still there when you come back
var l16 = Look(saved: Data(#"{"backdrop":"Portrait","blur":0.59}"#.utf8))!; let moved = l16.backdrop.isEmpty && l16.effect == "Portrait" && l16.behind == "Portrait" && l16.blur == 0.59
l16.backdrop = "Sand"; let studio = l16.behind; l16.backdrop = ""; check(moved && studio == "Sand" && l16.behind == "Portrait", "effects: kept from version 1.6, off with a studio background, back with your room")
// older saved settings survive the update
let old = Look(saved: Data(#"{"zoom":1.3,"x":0.1,"y":0,"brightness":0.2,"contrast":1,"colour":1,"warmth":0.4,"autoCentre":false}"#.utf8))
check(old?.zoom == 1.3 && old?.warmth == 0.4 && old?.autoCentre == false && old?.flip == false && old?.sharpness == 0, "settings from the first version are kept")

let (w1, v1) = view(Main(s: s), 860, 900); s.size = "1920 × 1440"; s.phase = .waiting; wait(0.3); _ = w1
wait(4) { s.phase == .live }; check(s.phase == .live, "preview goes live when the picture arrives")
wait(2) { s.tooClose }; check(s.tooClose, "a head that is too big for a reel gets a move-back hint")
s.look.flip = true
// teleprompter: catalogue on disk, moves with the recording, never jumps
p.load(); check(p.scripts.isEmpty, "no scripts to begin with"); p.add(); p.write((1...60).map { "word\($0)" }.joined(separator: " ")); p.rename("Day 2: intro/hook"); check(p.chosen == "Day 2- intro-hook" && p.script?.words == 60 && p.problem == nil, "a script can be written and named: \(p.chosen)")
p.add(); p.rename("Day 2- intro-hook"); check(p.scripts.count == 2 && p.chosen == "Day 2- intro-hook 2", "the same name twice does not overwrite the first"); let (ws, vs) = view(Scripts(p: p), 820, 560); _ = ws; p.bin(); check(p.scripts.count == 1 && p.script?.words == 60, "deleting one keeps the other")
p.pace = 180; p.play(); check(p.since == nil, "switched off, it stays still")
UserDefaults.standard.set(true, forKey: "prompter"); let (wp, vp) = view(PromptView(p: p), 560, 200); _ = wp
s.toggle(); check(s.recording && s.saving != nil && !files().contains { $0 == s.saving }, "recording; the unfinished file is hidden from the list"); wait(4); shot(v1, "recording")
s.toggle(); wait(5) { s.saving == nil }; wait(0.3)
shot(vs, "scripts")
let one = info(s.last!); check(abs(one.0 - 4.5) < 0.8 && one.1 == 1 && one.2 == 1 && s.last!.lastPathComponent.hasPrefix("ReelCam "), "flipped recording saved: \(String(format: "%.1f", one.0)) s, picture and sound"); shot(v1, "saved"); print("     message:", s.toast!.text)
wait(1.1); s.toggle(); s.toggle(); wait(4) { s.saving == nil }; check(!s.recording && s.saving == nil, "pressing record twice quickly does not get stuck (\(s.toast?.text ?? "-"))")
wait(1.1); s.toggle(); wait(2); var quit = false; s.finishBeforeQuit { quit = true }; wait(5) { quit }; check(quit && info(s.last!).0 > 1.5, "quitting while recording saves first: \(String(format: "%.1f", info(s.last!).0)) s")
wait(1.1); s.toggle(); wait(2); s.toggle(); quit = false; s.finishBeforeQuit { quit = true }; wait(5) { quit }; check(quit && info(s.last!).0 > 1.5, "quitting right after Stop waits for the file")
wait(1.1); s.toggle(); wait(2); feeding = false; wait(6) { !s.recording }; wait(3) { s.saving == nil }; check(!s.recording && info(s.last!).0 > 1.5 && s.toast?.bad == true, "camera stops mid-recording: saved, and says so"); shot(v1, "lost"); feeding = true; wait(4) { s.phase == .live }; check(s.phase == .live, "picture comes back by itself")
wait(1.1); mute = true; wait(0.2); s.toggle(); wait(7); s.toggle(); wait(4) { s.saving == nil }; check(abs(info(s.last!).0 - 7) < 0.5 && s.toast?.text.contains("no sound") == true, "no mic at all: the whole picture is still saved, \(String(format: "%.1f", info(s.last!).0)) of 7 s, and says so"); mute = false
let good = s.folder; s.folder = URL(fileURLWithPath: "/System"); s.toggle(); wait(3) { !s.recording }; check(!s.recording && s.saving == nil && s.toast?.bad == true, "a folder it cannot write to gives a message: \(s.toast?.text ?? "-")"); s.folder = good
s.toast = nil; s.look.flip = false; let (w2, v2) = view(Recordings(s: s), 900, 680); _ = w2; s.picked = s.last; wait(2.5); shot(v2, "recordings")
for (p, n) in [(Studio.Phase.denied, "denied"), (.noCamera, "nocamera")] { feeding = false; wait(2.6); s.phase = p; shot(v1, n) }
feeding = true; wait(3) { s.phase == .live }; s.look.brightness = 0.2; s.look.sharpness = 0.4; shot(v1, "ready")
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
// the same at a steady speed, switched on (without opening the floating window)
UserDefaults.standard.set(false, forKey: "follow"); let p2 = Prompter(); p2.folder = p.folder; p2.load(); p2.chosen = p.chosen; p2.pace = 180; check(p2.on, "switched on is remembered"); p2.play(); wait(3); let a1 = p2.read; check(abs(a1 - 6) < 0.6, "after a 1 second start, 2 seconds at 180 words a minute is 6 words: \(String(format: "%.1f", a1))")
let a2 = p2.read; p2.pace = 90; check(abs(p2.read - a2) < 0.3, "changing the speed does not make it jump"); p2.pause(); let a3 = p2.read; wait(1); check(p2.read == a3 && a3 > 5, "pause holds the place"); p2.pause(); wait(1); check(abs(p2.read - a3 - 1.5) < 0.4, "and it goes on from there"); let (wq, vq) = view(PromptView(p: p2), 560, 200); _ = wq; shot(vq, "prompter"); p2.reset(); check(p2.read == 0, "back to the start after recording")
UserDefaults.standard.set(true, forKey: "follow"); let p3 = Prompter(); p3.folder = dir.appendingPathComponent("voice"); p3.load(); p3.add(); p3.write(text); p3.size = 26; p3.listening = true; let (wv, vv) = view(PromptView(p: p3), 560, 200); _ = wv; var said: [String] = []; for w in text.split(separator: " ").prefix(26).map(String.init) { said.append(w); p3.hear(Array(said.suffix(9))); wait(0.04) }; check(p3.place.at == 26, "the window follows the voice"); wait(0.8); shot(vv, "voice"); p3.listening = false
UserDefaults.standard.removeObject(forKey: "prompter"); UserDefaults.standard.removeObject(forKey: "follow")
s.macBackground = true; s.look.backdrop = "Sand"; UserDefaults.standard.set(1, forKey: "tab"); let r0 = v1.bitmapImageRepForCachingDisplay(in: v1.bounds)!; wait(0.15); v1.cacheDisplay(in: v1.bounds, to: r0); try! r0.representation(using: .png, properties: [:])!.write(to: dir.appendingPathComponent("twice.png")); wait(0.5); check(!s.macBackground, "the double background warning goes away when macOS stops")
// a backdrop, live
s.look = Look(); s.look.backdrop = "Charcoal"; wait(1); let t0 = s.takes().count; wait(1.1); s.toggle(); wait(4); s.toggle(); wait(4) { s.saving == nil }; check(s.takes().count == t0 + 1 && info(s.last!).0 > 3.5, "recording with a backdrop: \(String(format: "%.1f", info(s.last!).0)) s")
for (i, n) in ["framing", "looktab", "scripttab"].enumerated() { UserDefaults.standard.set(i, forKey: "tab"); shot(v1, n) }; UserDefaults.standard.removeObject(forKey: "tab")
print(fails == 0 ? "ALL PASSED" : "\(fails) FAILED"); exit(fails == 0 ? 0 : 1)
