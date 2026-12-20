// Copyright 2026 Amit Prasad. Licensed under the Apache License 2.0: see LICENSE and NOTICE.
// Teleprompter: a small window that floats near the camera and scrolls your script while you record, at the speed you speak. It is never in the video.
// Scripts are plain text files in Movies/ReelCam Scripts, so you can also write them in any other app.
import SwiftUI
import Speech

struct Script: Identifiable, Hashable { var name: String, text: String; var id: String { name }
    var words: Int { text.split(whereSeparator: \.isWhitespace).count } }

final class Prompter: ObservableObject {
    private static let d = UserDefaults.standard
    @Published var on = Prompter.d.bool(forKey: "prompter") { didSet { Self.d.set(on, forKey: "prompter"); reset(); sync(); if on { ask() } } }
    @Published var scripts: [Script] = []
    @Published var chosen = Prompter.d.string(forKey: "script") ?? "" { didSet { Self.d.set(chosen, forKey: "script"); if chosen != oldValue { reset() } } }
    @Published var follow = Prompter.d.object(forKey: "follow") as? Bool ?? true { didSet { Self.d.set(follow, forKey: "follow"); reset(); if follow { ask() } } }   // move with your voice, not at a fixed speed
    @Published var deaf: String?                                              // why it cannot follow your voice, if it cannot
    @Published var listening = false
    @Published private(set) var place = Follower("")
    let ear = Ear()
    @Published var pace = Prompter.d.object(forKey: "pace") as? Double ?? 170 { willSet { rebase() } didSet { Self.d.set(pace, forKey: "pace") } }   // words a minute
    @Published var size = Prompter.d.object(forKey: "textSize") as? Double ?? 30 { didSet { Self.d.set(size, forKey: "textSize") } }
    @Published private(set) var since: Double?                                // when it started moving; nil: standing still
    @Published var problem: String?
    var folder = FileManager.default.urls(for: .moviesDirectory, in: .userDomainMask)[0].appendingPathComponent("ReelCam Scripts")
    private var base = 0.0, window: NSPanel?, keys: Any?                      // base: words read before `since`

    // MARK: moving
    var script: Script? { scripts.first { $0.name == chosen } }
    var read: Double { let n = Double(script?.words ?? 0); guard let since else { return min(n, base) }; return min(n, base + max(0, CACurrentMediaTime() - since) * pace / 60) }
    var share: Double { let n = Double(script?.words ?? 0); return n > 0 ? read / n : 0 }
    var moving: Bool { since != nil || listening }
    var byVoice: Bool { follow && deaf == nil }
    func play() { guard on, script != nil else { return }; reset(); if !listen() { since = CACurrentMediaTime() + 1 } }          // a second to look up before it moves
    func reset() { if listening { listening = false; ear.stop() }; since = nil; base = 0; place = Follower(script?.text ?? "") }
    func hear(_ w: [String]) { if listening { let was = place.at; place.hear(w); if place.at == was { return } } }
    func nudge(_ n: Int) { place.at = max(0, min(place.words.count, place.at + n)) }
    private func listen() -> Bool {
        guard follow, let t = script?.text else { return false }
        guard Ear.mayAsk, SFSpeechRecognizer.authorizationStatus() == .authorized else { if Ear.mayAsk { ask() }; return false }
        guard let r = Ear.recogniser(for: t) else { deaf = "Your Mac cannot recognise this script's language offline, so it scrolls at a steady speed."; return false }
        deaf = nil; ear.heard = { [weak self] in self?.hear($0) }; ear.gaveUp = { [weak self] e in guard let self else { return }; deaf = "Voice following stopped: \(e)"; listening = false; base = Double(place.at); since = CACurrentMediaTime() }
        ear.start(t, with: r); listening = true; return true
    }
    private func ask() { guard on, follow, Ear.mayAsk else { return }
        SFSpeechRecognizer.requestAuthorization { a in DispatchQueue.main.async { self.deaf = a == .authorized ? nil : "To follow your voice, allow ReelCam in System Settings > Privacy & Security > Speech Recognition. Until then it scrolls at a steady speed." } } }
    func pause() { if listening { listening = false; ear.stop(); return }; if byVoice, place.at > 0 || base == 0, listen() { return }; if since == nil { if share >= 1 { base = 0 }; since = CACurrentMediaTime() } else { base = read; since = nil } }
    private func rebase() { if let s = since { base = read; since = max(s, CACurrentMediaTime()) } }             // a new speed goes on from here: no jump

    // MARK: the catalogue
    private func file(_ n: String) -> URL { folder.appendingPathComponent(n + ".txt") }
    func load() {
        let f = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
        let was = script?.text; let new = f.filter { $0.pathExtension == "txt" }.compactMap { u in (try? String(contentsOf: u, encoding: .utf8)).map { Script(name: u.deletingPathExtension().lastPathComponent, text: $0) } }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        if new != scripts { scripts = new }; defer { if script?.text != was || place.words.isEmpty { reset() } }; if script == nil { chosen = scripts.first?.name ?? "" }
    }
    private func safe(_ n: String) -> String { String(n.map { "/:\n".contains($0) ? "-" : $0 }.prefix(80)).trimmingCharacters(in: .whitespaces.union(.init(charactersIn: "."))) }
    private func free(_ n: String) -> String { var t = n, i = 2; while FileManager.default.fileExists(atPath: file(t).path) { t = "\(n) \(i)"; i += 1 }; return t }
    private func doing(_ work: () throws -> Void) { do { try work(); problem = nil } catch { problem = "Not saved: \(error.localizedDescription)" } }
    func add() { let n = free("New script"); doing { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true); try "".write(to: file(n), atomically: true, encoding: .utf8) }; load(); if scripts.contains(where: { $0.name == n }) { chosen = n } }
    func write(_ text: String) { guard let i = scripts.firstIndex(where: { $0.name == chosen }), scripts[i].text != text else { return }; scripts[i].text = text; reset(); doing { try text.write(to: file(chosen), atomically: true, encoding: .utf8) } }
    func rename(_ to: String) { let t = safe(to); guard script != nil, !t.isEmpty, t != chosen else { return }
        let n = t.lowercased() == chosen.lowercased() ? t : free(t); doing { try FileManager.default.moveItem(at: file(chosen), to: file(n)); chosen = n }; load() }
    func bin() { guard script != nil else { return }; doing { try FileManager.default.trashItem(at: file(chosen), resultingItemURL: nil) }; load() }

    // MARK: the floating window
    func start() {
        load(); sync(); ask()
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in self?.load() }
        keys = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in      // while it runs: space pauses, up and down move it (by voice) or change the speed
            guard let self, on, moving || base > 0 || place.at > 0, e.modifierFlags.intersection([.command, .option, .control]).isEmpty, !(NSApp.keyWindow?.firstResponder is NSTextView) else { return e }
            switch e.keyCode { case 49: pause(); case 126: byVoice ? nudge(-6) : (pace = min(260, pace + 10)); case 125: byVoice ? nudge(6) : (pace = max(80, pace - 10)); default: return e }; return nil }
    }
    private func sync() {
        guard on else { window?.orderOut(nil); return }
        if window == nil {
            let w = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel, .resizable], backing: .buffered, defer: false)
            w.level = .floating; w.hidesOnDeactivate = false; w.isMovableByWindowBackground = true; w.backgroundColor = .clear; w.isOpaque = false; w.hasShadow = true; w.minSize = CGSize(width: 320, height: 130); w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            w.contentView = Touchy(rootView: PromptView(p: self))
            if !w.setFrameUsingName("prompter") || !NSScreen.screens.contains(where: { $0.visibleFrame.intersects(w.frame) }), let s = NSScreen.main?.visibleFrame { w.setFrame(CGRect(x: s.midX - 280, y: s.maxY - 210, width: 560, height: 200), display: false) }   // just under the Mac's camera
            w.setFrameAutosaveName("prompter"); window = w
        }
        window?.orderFrontRegardless()
    }
}
private final class Touchy<V: View>: NSHostingView<V> { override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true } }   // buttons work without clicking the window first

struct PromptView: View { @ObservedObject var p: Prompter
    @State private var over = false
    var body: some View { GeometryReader { g in let line = g.size.height * 0.2
        ZStack(alignment: .topLeading) {
            if let s = p.script, s.words > 0 {
                Moving(p: p, text: s.text, size: p.size, line: line).padding(.leading, 42).padding(.trailing, 34).mask { LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .white, location: 0.18), .init(color: .white, location: 0.72), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom) }
                Image(systemName: "arrowtriangle.right.fill").font(.system(size: 13)).foregroundStyle(accent).position(x: 21, y: line + p.size * 0.6)
            } else { Text(p.script == nil ? "No script yet. Press ⌘2 to write one." : "This script is empty. Press ⌘2 to write it.").font(.title3).foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity) }
            if over { HStack(spacing: 14) {
                key(p.moving ? "pause.fill" : "play.fill", p.moving ? "Pause" : "Rehearse") { p.pause() }; key("backward.end.fill", "Back to the start") { p.reset() }
                if p.byVoice { Image(systemName: "waveform").font(.system(size: 12, weight: .semibold)).foregroundStyle(p.listening ? accent : .secondary).symbolEffect(.variableColor, isActive: p.listening).help("Follows your voice") } else { Divider().frame(height: 14); key("tortoise.fill", "Slower") { p.pace = max(80, p.pace - 10) }; Text("\(Int(p.pace))").monospacedDigit().font(.system(size: 12)); key("hare.fill", "Faster") { p.pace = min(260, p.pace + 10) } }
                Divider().frame(height: 14); key("textformat.size.smaller", "Smaller text") { p.size = max(18, p.size - 2) }; key("textformat.size.larger", "Larger text") { p.size = min(60, p.size + 2) }
                Divider().frame(height: 14); key("xmark", "Turn the teleprompter off") { p.on = false }
            }.foregroundStyle(.white).padding(.horizontal, 14).padding(.vertical, 8).background(.black.opacity(0.75), in: .capsule).overlay { Capsule().strokeBorder(.white.opacity(0.15)) }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom).padding(.bottom, 10).transition(.opacity) }
        } }
    .background(Color.black.opacity(0.86)).clipShape(.rect(cornerRadius: 18)).overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(.white.opacity(0.14)) }.onHover { h in withAnimation(.easeOut(duration: 0.15)) { over = h } }.environment(\.colorScheme, .dark) }
    private func key(_ i: String, _ n: String, _ f: @escaping () -> Void) -> some View { Button(action: f) { Image(systemName: i).font(.system(size: 12, weight: .semibold)).frame(width: 18, height: 18).contentShape(.rect) }.buttonStyle(.plain).help(n).accessibilityLabel(n) } }

/// The script itself. Said words fade, and the line you are on glides to the arrow.
struct Moving: NSViewRepresentable { let p: Prompter, text: String, size: Double, line: CGFloat
    func makeNSView(context: Context) -> Sheet { Sheet(p) }
    func updateNSView(_ v: Sheet, context: Context) { v.set(text, size, line) }
    final class Sheet: NSView { private let p: Prompter, t = NSTextView(); private var timer: Timer?, size = 0.0, line: CGFloat = 0, wide: CGFloat = 0, y: CGFloat = 0, faded = -1
        init(_ p: Prompter) { self.p = p; super.init(frame: .zero); t.isEditable = false; t.isSelectable = false; t.drawsBackground = false; t.textContainerInset = .zero; t.textContainer?.lineFragmentPadding = 0; addSubview(t); clipsToBounds = true }
        required init?(coder: NSCoder) { nil }
        override var isFlipped: Bool { true }
        override func hitTest(_ q: NSPoint) -> NSView? { nil }                // so the window can be dragged by its text
        override func viewDidMoveToWindow() { timer?.invalidate(); timer = window == nil ? nil : Timer(timeInterval: 1 / 60, repeats: true) { [weak self] _ in self?.step() }; timer.map { RunLoop.main.add($0, forMode: .common) } }
        func set(_ s: String, _ size: Double, _ line: CGFloat) { self.line = line; guard s != t.string || size != self.size || wide != bounds.width else { return }
            self.size = size; wide = bounds.width; let g = NSMutableParagraphStyle(); g.lineSpacing = size * 0.22
            t.textStorage?.setAttributedString(NSAttributedString(string: s, attributes: [.font: NSFont.systemFont(ofSize: size, weight: .semibold), .foregroundColor: NSColor.white, .paragraphStyle: g])); t.frame.size.width = max(50, wide); t.textContainer?.size = CGSize(width: max(50, wide), height: .greatestFiniteMagnitude); t.layoutManager?.ensureLayout(for: t.textContainer!); t.frame.size.height = t.layoutManager!.usedRect(for: t.textContainer!).height; faded = -1; step() }
        private func step() {
            if wide != bounds.width { set(t.string, size, line) }
            let f = p.place, steady = p.since != nil || !p.byVoice; guard let lm = t.layoutManager, let ts = t.textStorage, f.ranges.last.map({ NSMaxRange($0) <= ts.length }) ?? true else { return }
            let said = steady ? 0 : f.at; if said != faded { faded = said; let end = said == 0 ? 0 : NSMaxRange(f.ranges[min(said, f.ranges.count) - 1]); ts.beginEditing(); ts.addAttribute(.foregroundColor, value: NSColor.white.withAlphaComponent(0.38), range: NSRange(location: 0, length: end)); ts.addAttribute(.foregroundColor, value: NSColor.white, range: NSRange(location: end, length: ts.length - end)); ts.endEditing() }
            var to = t.frame.height * p.share; if !steady, let w = f.ranges.isEmpty ? nil : f.ranges[min(f.at, f.ranges.count - 1)] { to = lm.lineFragmentRect(forGlyphAt: lm.glyphIndexForCharacter(at: w.location), effectiveRange: nil).minY }
            y = steady ? to : y + (to - y) * 0.11; if abs(to - y) < 0.3 { y = to }; let o = CGPoint(x: 0, y: line - y); if t.frame.origin != o { t.setFrameOrigin(o) } }
    } }

// MARK: the catalogue window
struct Scripts: View { @ObservedObject var p: Prompter
    @State private var name = ""
    @State private var asking = false
    @FocusState private var naming: Bool
    private func time(_ s: Script) -> String { let n = Int((Double(s.words) / p.pace * 60).rounded()); return "\(s.words) words  ·  about \(n / 60):\(String(format: "%02d", n % 60))" }
    var body: some View { HStack(spacing: 0) {
        VStack(spacing: 0) {
            ScrollView { LazyVStack(spacing: 4) { ForEach(p.scripts) { s in let on = s.name == p.chosen
                Button { done(); p.chosen = s.name } label: { VStack(alignment: .leading, spacing: 2) { Text(s.name).font(.system(size: 13, weight: .medium)).lineLimit(1); Text(time(s)).font(.system(size: 11)).foregroundStyle(.secondary).monospacedDigit() }.frame(maxWidth: .infinity, alignment: .leading).padding(9).background(on ? AnyShapeStyle(.white.opacity(0.14)) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 10)).contentShape(.rect) }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : []) } }.padding(10) }
            Button { done(); p.add(); name = p.chosen; naming = true } label: { Label("New script", systemImage: "plus").frame(maxWidth: .infinity) }.controlSize(.large).keyboardShortcut("n").padding(12)
        }.frame(width: 240).background(.black.opacity(0.18))
        if let s = p.script { VStack(alignment: .leading, spacing: 12) {
            HStack { TextField("Name", text: $name).textFieldStyle(.plain).font(.title2.weight(.semibold)).focused($naming).onSubmit { done() }.onChange(of: naming) { if !naming { done() } }
                Button { NSWorkspace.shared.activateFileViewerSelecting([p.folder.appendingPathComponent(s.name + ".txt")]) } label: { Image(systemName: "folder") }.help("Show in Finder").accessibilityLabel("Show in Finder")
                Button { asking = true } label: { Image(systemName: "trash") }.help("Move to Trash").accessibilityLabel("Move to Trash") }.controlSize(.large)
            TextEditor(text: Binding { p.script?.text ?? "" } set: { p.write($0) }).font(.system(size: 17)).lineSpacing(6).scrollContentBackground(.hidden).padding(12).background(.white.opacity(0.05), in: .rect(cornerRadius: 12)).id(s.name)
            Text(p.problem ?? "\(time(s)). Saved as you type.").font(.callout).foregroundStyle(p.problem == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(.yellow)).monospacedDigit()
        }.padding(18).confirmationDialog("Move “\(s.name)” to the Trash?", isPresented: $asking) { Button("Move to Trash", role: .destructive) { p.bin() } } message: { Text("You can still get it back from the Trash.") }
        } else { VStack(spacing: 12) { Logo(size: 72); Text("No scripts yet").font(.title3.weight(.semibold)); Text(p.problem ?? "Write them here in advance, then pick one before you record.").foregroundStyle(.secondary) }.frame(maxWidth: .infinity, maxHeight: .infinity) }
    }.frame(minWidth: 680, minHeight: 440).background(Color(white: 0.1)).preferredColorScheme(.dark).onAppear { p.load(); name = p.chosen }.onChange(of: p.chosen) { name = p.chosen } }
    private func done() { if name != p.chosen { p.rename(name); name = p.chosen } } }
