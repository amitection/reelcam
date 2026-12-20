// Copyright 2026 Amit Prasad. Licensed under the Apache License 2.0: see LICENSE and NOTICE.
// Teleprompter: a small window that floats near the camera and scrolls your script while you record. It is never in the video.
// Scripts are plain text files in Movies/ReelCam Scripts, so you can also write them in any other app.
import SwiftUI

struct Script: Identifiable, Hashable { var name: String, text: String; var id: String { name }
    var words: Int { text.split(whereSeparator: \.isWhitespace).count } }

final class Prompter: ObservableObject {
    private static let d = UserDefaults.standard
    @Published var on = Prompter.d.bool(forKey: "prompter") { didSet { Self.d.set(on, forKey: "prompter"); reset(); sync() } }
    @Published var scripts: [Script] = []
    @Published var chosen = Prompter.d.string(forKey: "script") ?? "" { didSet { Self.d.set(chosen, forKey: "script"); if chosen != oldValue { reset() } } }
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
    func play() { guard on, script != nil else { return }; base = 0; since = CACurrentMediaTime() + 1 }          // a second to look up before it moves
    func reset() { since = nil; base = 0; objectWillChange.send() }
    func pause() { if since == nil { if share >= 1 { base = 0 }; since = CACurrentMediaTime() } else { base = read; since = nil } }
    private func rebase() { if let s = since { base = read; since = max(s, CACurrentMediaTime()) } }             // a new speed goes on from here: no jump

    // MARK: the catalogue
    private func file(_ n: String) -> URL { folder.appendingPathComponent(n + ".txt") }
    func load() {
        let f = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
        let new = f.filter { $0.pathExtension == "txt" }.compactMap { u in (try? String(contentsOf: u, encoding: .utf8)).map { Script(name: u.deletingPathExtension().lastPathComponent, text: $0) } }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        if new != scripts { scripts = new }; if script == nil { chosen = scripts.first?.name ?? "" }
    }
    private func safe(_ n: String) -> String { String(n.map { "/:\n".contains($0) ? "-" : $0 }.prefix(80)).trimmingCharacters(in: .whitespaces.union(.init(charactersIn: "."))) }
    private func free(_ n: String) -> String { var t = n, i = 2; while FileManager.default.fileExists(atPath: file(t).path) { t = "\(n) \(i)"; i += 1 }; return t }
    private func doing(_ work: () throws -> Void) { do { try work(); problem = nil } catch { problem = "Not saved: \(error.localizedDescription)" } }
    func add() { let n = free("New script"); doing { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true); try "".write(to: file(n), atomically: true, encoding: .utf8) }; load(); if scripts.contains(where: { $0.name == n }) { chosen = n } }
    func write(_ text: String) { guard let i = scripts.firstIndex(where: { $0.name == chosen }), scripts[i].text != text else { return }; scripts[i].text = text; doing { try text.write(to: file(chosen), atomically: true, encoding: .utf8) } }
    func rename(_ to: String) { let t = safe(to); guard script != nil, !t.isEmpty, t != chosen else { return }
        let n = t.lowercased() == chosen.lowercased() ? t : free(t); doing { try FileManager.default.moveItem(at: file(chosen), to: file(n)); chosen = n }; load() }
    func bin() { guard script != nil else { return }; doing { try FileManager.default.trashItem(at: file(chosen), resultingItemURL: nil) }; load() }

    // MARK: the floating window
    func start() {
        load(); sync()
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in self?.load() }
        keys = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in      // while it runs: space pauses, up and down change the speed
            guard let self, on, since != nil || base > 0, e.modifierFlags.intersection([.command, .option, .control]).isEmpty, !(NSApp.keyWindow?.firstResponder is NSTextView) else { return e }
            switch e.keyCode { case 49: pause(); case 126: pace = min(260, pace + 10); case 125: pace = max(80, pace - 10); default: return e }; return nil }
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
    @State private var tall: CGFloat = 0
    @State private var over = false
    var body: some View { GeometryReader { g in let line = g.size.height * 0.2
        ZStack(alignment: .topLeading) {
            if let s = p.script, s.words > 0 {
                TimelineView(.animation(paused: p.since == nil)) { _ in
                    Text(s.text).font(.system(size: p.size, weight: .semibold)).lineSpacing(p.size * 0.22).foregroundStyle(.white).multilineTextAlignment(.leading).frame(width: max(50, g.size.width - 76), alignment: .leading).fixedSize(horizontal: false, vertical: true)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { tall = $0 }.offset(x: 42, y: line - tall * p.share) }
                .frame(width: g.size.width, height: g.size.height, alignment: .topLeading).mask { LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .white, location: 0.18), .init(color: .white, location: 0.72), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom) }
                Image(systemName: "arrowtriangle.right.fill").font(.system(size: 13)).foregroundStyle(accent).position(x: 21, y: line + p.size * 0.6)
            } else { Text(p.script == nil ? "No script yet. Press ⌘2 to write one." : "This script is empty. Press ⌘2 to write it.").font(.title3).foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity) }
            if over { HStack(spacing: 14) {
                key(p.since == nil ? "play.fill" : "pause.fill", p.since == nil ? "Start scrolling" : "Pause") { p.pause() }; key("backward.end.fill", "Back to the start") { p.reset() }
                Divider().frame(height: 14); key("tortoise.fill", "Slower") { p.pace = max(80, p.pace - 10) }; Text("\(Int(p.pace))").monospacedDigit().font(.system(size: 12)); key("hare.fill", "Faster") { p.pace = min(260, p.pace + 10) }
                Divider().frame(height: 14); key("textformat.size.smaller", "Smaller text") { p.size = max(18, p.size - 2) }; key("textformat.size.larger", "Larger text") { p.size = min(60, p.size + 2) }
                Divider().frame(height: 14); key("xmark", "Turn the teleprompter off") { p.on = false }
            }.foregroundStyle(.white).padding(.horizontal, 14).padding(.vertical, 8).background(.black.opacity(0.75), in: .capsule).overlay { Capsule().strokeBorder(.white.opacity(0.15)) }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom).padding(.bottom, 10).transition(.opacity) }
        } }
    .background(Color.black.opacity(0.86)).clipShape(.rect(cornerRadius: 18)).overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(.white.opacity(0.14)) }.onHover { h in withAnimation(.easeOut(duration: 0.15)) { over = h } }.environment(\.colorScheme, .dark) }
    private func key(_ i: String, _ n: String, _ f: @escaping () -> Void) -> some View { Button(action: f) { Image(systemName: i).font(.system(size: 12, weight: .semibold)).frame(width: 18, height: 18).contentShape(.rect) }.buttonStyle(.plain).help(n).accessibilityLabel(n) } }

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
            TextEditor(text: Binding { s.text } set: { p.write($0) }).font(.system(size: 17)).lineSpacing(6).scrollContentBackground(.hidden).padding(12).background(.white.opacity(0.05), in: .rect(cornerRadius: 12)).id(s.name)
            Text(p.problem ?? "\(time(s)) at your speed. Saved as you type.").font(.callout).foregroundStyle(p.problem == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(.yellow)).monospacedDigit()
        }.padding(18).confirmationDialog("Move “\(s.name)” to the Trash?", isPresented: $asking) { Button("Move to Trash", role: .destructive) { p.bin() } } message: { Text("You can still get it back from the Trash.") }
        } else { VStack(spacing: 12) { Logo(size: 72); Text("No scripts yet").font(.title3.weight(.semibold)); Text(p.problem ?? "Write them here in advance, then pick one before you record.").foregroundStyle(.secondary) }.frame(maxWidth: .infinity, maxHeight: .infinity) }
    }.frame(minWidth: 680, minHeight: 440).background(Color(white: 0.1)).preferredColorScheme(.dark).onAppear { p.load(); name = p.chosen }.onChange(of: p.chosen) { name = p.chosen } }
    private func done() { if name != p.chosen { p.rename(name); name = p.chosen } } }
