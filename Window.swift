// Copyright 2026 Amit Prasad. Licensed under the Apache License 2.0: see LICENSE and NOTICE.
// The main window and the recordings window.
import SwiftUI
import AVKit

let red = Color(red: 1, green: 0.27, blue: 0.25), accent = Color(red: 0.76, green: 0.27, blue: 1)   // the violet in the logo

// MARK: logo: art/mark.png, cut from art/logo-original.png
struct Logo: View { var size: CGFloat
    var body: some View { Image(nsImage: NSImage(named: "mark") ?? NSImage()).resizable().interpolation(.high).frame(width: size, height: size).accessibilityHidden(true) } }

// MARK: preview
struct Preview: NSViewRepresentable { let layer: CALayer
    func makeNSView(context: Context) -> NSView { let v = NSView(); v.layer = layer; v.wantsLayer = true; return v }
    func updateNSView(_ v: NSView, context: Context) {} }

/// Where things go on a reel (measured on 1080x1920). Only on the preview, never in the recording.
struct Guides: View { var tooClose = false, zoomed = false
    var body: some View { GeometryReader { g in let s = g.size.width / 1080
    let box = { (x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat) in CGRect(x: x * s, y: y * s, width: w * s, height: h * s) }
    let tag = { (t: String, x: CGFloat, y: CGFloat) in Text(t).font(.system(size: 10, weight: .medium)).padding(.horizontal, 7).padding(.vertical, 3).background(.black.opacity(0.45), in: .capsule).foregroundStyle(.white).position(x: x * s, y: y * s) }
    ZStack(alignment: .topLeading) {
        Path { p in p.addRect(box(0, 0, 1080, 210)); p.addRect(box(0, 1595, 1080, 325)); p.addRect(box(929, 900, 151, 695)) }.fill(red.opacity(0.2))
        // head outline: hair at 320, chin at 920, so the eyes land on 650 and the chin stays above the captions
        Ellipse().strokeBorder(tooClose ? .yellow : .white.opacity(0.75), style: .init(lineWidth: tooClose ? 2 : 1, dash: [5, 5])).frame(width: 440 * s, height: 600 * s).offset(x: 320 * s, y: 320 * s)
        Path { p in for x in [235.0, 765] { p.move(to: .init(x: x * s, y: 650 * s)); p.addLine(to: .init(x: (x + 80) * s, y: 650 * s)) } }.stroke(.white.opacity(0.75), style: .init(lineWidth: 1, dash: [5, 5]))
        RoundedRectangle(cornerRadius: 6).strokeBorder(.white.opacity(0.75), style: .init(lineWidth: 1, dash: [5, 5])).frame(width: 780 * s, height: 110 * s).offset(x: 140 * s, y: 1000 * s)
        tag("Eyes", 160, 650); tag(tooClose ? (zoomed ? "Zoom out or move back, so your head fits" : "Move back until your head fits") : "Head", 540, 270); tag("Captions", 530, 1055); tag("Covered by Instagram", 540, 1757)
    } }.allowsHitTesting(false).accessibilityHidden(true) } }

struct Stage: View { @ObservedObject var s: Studio; let guides: Bool; @Environment(\.accessibilityReduceMotion) private var still
    private let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
    var body: some View { ZStack {
        Color(white: 0.04); Preview(layer: s.layer).opacity(s.phase == .live ? 1 : 0)
        if s.phase == .live { if guides { Guides(tooClose: s.tooClose, zoomed: s.look.zoom > 1.05).transition(.opacity) } } else if s.camera == Cable.id, s.phase == .waiting { Plug(state: s.phone) } else { Waiting(phase: s.phase) }
    }
    .aspectRatio(9 / 16, contentMode: .fit).clipShape(shape)
    .overlay { shape.strokeBorder(s.recording ? red : .white.opacity(0.1), lineWidth: s.recording ? 2 : 1) }
    .overlay(alignment: .top) { if s.recording { TimelineView(.periodic(from: s.began, by: 1)) { t in let n = max(0, Int(t.date.timeIntervalSince(s.began)))
        HStack(spacing: 7) { Circle().fill(.white).frame(width: 8, height: 8).opacity(n % 2 == 0 || still ? 1 : 0.35); Text(String(format: "%d:%02d", n / 60, n % 60)).monospacedDigit() }.font(.system(size: 14, weight: .semibold)).foregroundStyle(.white).padding(.horizontal, 13).padding(.vertical, 6).background(red, in: .capsule).padding(16).accessibilityElement(children: .ignore).accessibilityLabel("Recording, \(n) seconds") }.transition(.move(edge: .top).combined(with: .opacity)) } }
    .overlay { if s.count > 0 { VStack(spacing: 4) { Text("\(s.count)").font(.system(size: 190, weight: .bold, design: .rounded)).monospacedDigit().contentTransition(.numericText(countsDown: true)); Text("⌘R to cancel").font(.callout.weight(.medium)).opacity(0.85) }
        .foregroundStyle(.white).shadow(color: .black.opacity(0.55), radius: 14, y: 2).transition(.opacity).allowsHitTesting(false).accessibilityElement(children: .ignore).accessibilityLabel("Recording starts in \(s.count)") } }
    .overlay(alignment: .bottom) { if let t = s.toast { Note(s: s, t: t).padding(14).transition(.move(edge: .bottom).combined(with: .opacity)) } }
    .shadow(color: s.recording ? red.opacity(0.28) : .black.opacity(0.45), radius: 26, y: 8)
    .animation(.snappy(duration: 0.28), value: s.toast).animation(.snappy(duration: 0.28), value: s.recording).animation(still ? nil : .snappy(duration: 0.25), value: s.count).animation(.easeOut(duration: 0.2), value: guides)
} }
/// The iPhone by cable: what to do next, and the one-time setup.
struct Plug: View { let state: Cable.State
    var body: some View { VStack(spacing: 14) {
        Image(systemName: state == .unplugged ? "cable.connector" : "iphone.gen3").font(.system(size: 38, weight: .light)).foregroundStyle(.secondary)
        Text(state == .unplugged ? "Plug in your iPhone" : "Tap Go Live in Moblin").font(.title3.weight(.semibold))
        Text(state == .unplugged ? "Use a USB cable, and tap Trust if the iPhone asks." : "The iPhone is connected. On Moblin's main screen, tap Go Live twice. It only sends to this Mac.").font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
        if let c = Cable.code { Divider().frame(width: 120).padding(.vertical, 4); Text("First time?").font(.callout.weight(.semibold))
            Image(decorative: c, scale: 1).resizable().interpolation(.none).frame(width: 190, height: 190).padding(12).background(.white, in: .rect(cornerRadius: 12)).accessibilityLabel("Setup code for the Moblin app")
            Text("Install the free app Moblin, then scan this with the iPhone's Camera. In Moblin, switch on Portrait and Auto go live under Settings > Streams > ReelCam.").font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center) }
    }.padding(34) } }
struct Waiting: View { let phase: Studio.Phase
    var body: some View { VStack(spacing: 14) {
        if phase == .waiting { ProgressView().controlSize(.large) } else { Image(systemName: phase == .denied ? "lock.fill" : "iphone.gen3").font(.system(size: 38, weight: .light)).foregroundStyle(.secondary) }
        Text(phase == .asking ? "Allow the camera and microphone" : phase == .denied ? "ReelCam can't use the camera" : phase == .noCamera ? "No camera found" : "Waiting for the picture").font(.title3.weight(.semibold))
        Text(phase == .asking ? "Your Mac is asking for permission. Nothing you record leaves this Mac." : phase == .denied ? "Turn it on in System Settings, then reopen ReelCam." : "Using your iPhone? Quit Camo, lock the phone, and place it nearby with the back camera facing you.").font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
        if phase == .denied { Button("Open System Settings") { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera")!) }.controlSize(.large) }
    }.padding(34) } }
struct Note: View { @ObservedObject var s: Studio; let t: Studio.Toast; @Environment(\.openWindow) private var openWindow
    var body: some View { VStack(alignment: .leading, spacing: 10) {
        HStack(alignment: .top, spacing: 9) { Image(systemName: t.bad ? "exclamationmark.triangle.fill" : "checkmark.circle.fill").foregroundStyle(t.bad ? .yellow : .green); Text(t.text).fixedSize(horizontal: false, vertical: true); Spacer(minLength: 4)
            Button { s.toast = nil } label: { Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).padding(4).contentShape(.rect) }.buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel("Close") }
        if t.saved { HStack { Button("Play") { s.ask += 1; s.picked = s.last; openWindow(id: "recordings") }; Button("Show in Finder") { s.reveal() } } }
    }.font(.callout).padding(13).background(.ultraThickMaterial, in: .rect(cornerRadius: 14)).overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(.white.opacity(0.12)) }
    .task(id: t) { if !t.bad { try? await Task.sleep(for: .seconds(8)); if !Task.isCancelled, s.toast == t { s.toast = nil } } } } }
extension Studio {
    func reveal(_ u: URL? = nil) { if let u = u ?? last { NSWorkspace.shared.activateFileViewerSelecting([u]) } } }

// MARK: controls under the preview
struct Press: ButtonStyle { func makeBody(configuration c: Configuration) -> some View { c.label.scaleEffect(c.isPressed ? 0.94 : 1).animation(.easeOut(duration: 0.12), value: c.isPressed) } }
struct Controls: View { @ObservedObject var s: Studio; @Binding var guides: Bool; @Environment(\.openWindow) private var openWindow; @AppStorage("countdown") private var wait = 3
    var body: some View { ZStack { record; HStack(spacing: 12) {
        Button { s.picked = s.last; openWindow(id: "recordings") } label: { ZStack { RoundedRectangle(cornerRadius: 11).fill(.white.opacity(0.07)); if let i = s.thumb { Image(nsImage: i).resizable().scaledToFill() } else { Image(systemName: "film").foregroundStyle(.secondary) } }.frame(width: 46, height: 46).clipShape(.rect(cornerRadius: 11)).overlay { RoundedRectangle(cornerRadius: 11).strokeBorder(.white.opacity(0.18)) } }
            .buttonStyle(Press()).disabled(s.last == nil || s.recording).help("Your recordings (⌘1)").accessibilityLabel("Open your recordings").contextMenu { Button("Show in Finder") { s.reveal() } }
        Spacer()
        Menu { Picker("Countdown before recording", selection: $wait) { Text("No countdown").tag(0); ForEach([3, 5, 10], id: \.self) { Text("\($0) seconds").tag($0) } }.pickerStyle(.inline) } label: { VStack(spacing: 1) { Image(systemName: "timer").font(.system(size: 15, weight: .medium)); Text(wait == 0 ? "Off" : "\(wait)s").font(.system(size: 10, weight: .semibold)) }.foregroundStyle(.white).frame(width: 46, height: 46).background(.white.opacity(0.09), in: .circle).contentShape(.circle) }
            .menuStyle(.button).buttonStyle(Press()).menuIndicator(.hidden).fixedSize().disabled(s.recording || s.count > 0).help("Countdown before recording").accessibilityLabel("Countdown before recording: \(wait == 0 ? "off" : "\(wait) seconds")")
        Button { guides.toggle() } label: { Image(systemName: "viewfinder").font(.system(size: 19, weight: .medium)).foregroundStyle(.white).frame(width: 46, height: 46).background(guides ? AnyShapeStyle(accent) : AnyShapeStyle(.white.opacity(0.09)), in: .circle) }
            .buttonStyle(Press()).help("Show where things go on a reel (⌘L)").accessibilityLabel("Reel layout").accessibilityAddTraits(guides ? .isSelected : [])
    } }.frame(maxWidth: 320) }
    private var record: some View {
        Button { s.toggle() } label: { ZStack { Circle().strokeBorder(.white, lineWidth: 4); RoundedRectangle(cornerRadius: s.recording ? 7 : 28, style: .continuous).fill(red).frame(width: s.recording ? 28 : 54, height: s.recording ? 28 : 54) }.frame(width: 68, height: 68).contentShape(.circle) }
            .buttonStyle(Press()).opacity(s.phase == .live ? 1 : 0.35).disabled(s.phase != .live && !s.recording).animation(.snappy(duration: 0.25), value: s.recording).help(s.recording ? "Stop (⌘R)" : "Record (⌘R)").accessibilityLabel(s.recording ? "Stop recording" : s.count > 0 ? "Cancel the countdown" : "Record") } }

// MARK: side panel
struct Card<C: View>: View { let title: String; var reset: (() -> Void)?; @ViewBuilder let c: C
    var body: some View { VStack(alignment: .leading, spacing: 13) {
        HStack { Text(title).font(.system(size: 13, weight: .semibold)); Spacer(); if let reset { Button("Reset", action: reset).buttonStyle(.plain).font(.system(size: 12)).foregroundStyle(.secondary).accessibilityLabel("Reset \(title)") } }.frame(height: 16); c
    }.padding(15).background(.white.opacity(0.055), in: .rect(cornerRadius: 16)).overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(.white.opacity(0.07)) } } }
struct Dial: View { let icon: String, name: String; @Binding var v: Double; let r: ClosedRange<Double>, rest: Double; var text: String?
    private var shown: String { if let text { return text }; if v == rest { return "0" }; let n = Int(((v - rest) / (v > rest ? r.upperBound - rest : rest - r.lowerBound) * 100).rounded()); return n > 0 ? "+\(n)" : "\(n)" }
    var body: some View { VStack(spacing: 5) { HStack(spacing: 8) { Image(systemName: icon).frame(width: 16).foregroundStyle(.secondary); Text(name); Spacer(); Text(shown).monospacedDigit().foregroundStyle(v == rest ? .tertiary : .primary) }.font(.system(size: 12))
        Slider(value: $v, in: r).controlSize(.small).tint(accent).accessibilityLabel(name).accessibilityValue(shown) } } }
struct Switch: View { let icon: String, name: String; @Binding var on: Bool
    var body: some View { Toggle(isOn: $on) { HStack(spacing: 8) { Image(systemName: icon).frame(width: 16).foregroundStyle(.secondary); Text(name); Spacer() } }.toggleStyle(.switch).controlSize(.mini).tint(accent).font(.system(size: 12)) } }
struct Level: View { @ObservedObject var m: Meter; private let n = 26
    var body: some View { let on = Int(Float(n) * max(0, min(1, (m.level + 55) / 52)))
        HStack(spacing: 3) { ForEach(0..<n, id: \.self) { i in Capsule().fill(i < on ? (i > 23 ? red : i > 19 ? .yellow : .green) : .white.opacity(0.1)).frame(height: 8) } }.animation(.linear(duration: 0.07), value: on).accessibilityElement().accessibilityLabel("Microphone level").accessibilityValue("\(on * 100 / n) percent") } }
struct Source: View { let icon: String, name: String, all: [(id: String, name: String)]; let pick: Binding<String>
    var body: some View { HStack(spacing: 8) { Image(systemName: icon).frame(width: 16).foregroundStyle(.secondary).accessibilityHidden(true)
        Picker(name, selection: pick) { if all.isEmpty { Text("None found").tag("") }; ForEach(all, id: \.id) { Text($0.name).tag($0.id) } }.labelsHidden().frame(maxWidth: .infinity) } } }

/// A tiny picture of you in front of a background.
struct Mini: View { let shade: Shade?, effect: String
    private func paint(_ c: GraphicsContext, _ h: Int, _ x: Double, _ y: Double, _ w: Double, _ t: Double) { c.fill(Path(CGRect(x: x, y: y, width: w, height: t)), with: .color(tint(h))) }
    private func tint(_ h: Int) -> Color { Color(red: Double(h >> 16 & 255) / 255, green: Double(h >> 8 & 255) / 255, blue: Double(h & 255) / 255) }
    var body: some View { ZStack {
        if let s = shade { let c = Color(red: s.rgb.0 / 255, green: s.rgb.1 / 255, blue: s.rgb.2 / 255); RadialGradient(colors: [c, c.mix(with: .black, by: 0.28)], center: .init(x: 0.46, y: 0.36), startRadius: 2, endRadius: 46) }
        else { tint(0xC9B69C); Canvas { g, _ in if !effect.isEmpty { g.addFilter(.blur(radius: effect == "Portrait" ? 1.7 : 6)) }; g.drawLayer { c in paint(c, 0x8A6A4C, 5, 6, 18, 24); paint(c, 0xEAF4FA, 7, 8, 6.5, 20); paint(c, 0xEAF4FA, 14.5, 8, 6.5, 20); paint(c, 0x7A5638, 50, 22, 20, 1.6)
            for (i, k) in [0xC2503C, 0x3E7C8C, 0xE0A93B, 0x5F8B4C, 0x8B4F86].enumerated() { let t = 9 + Double(i * 37 % 26) / 6; paint(c, k, 51.5 + Double(i) * 3.6, 22 - t, 2.8, t) }; paint(c, 0x6F8F9B, -20, 37, 112, 30) } } }
        Canvas { c, s in let x = s.width / 2, u = s.height, t = GraphicsContext.Shading.color(shade == nil ? .black.opacity(0.78) : [.slate, .charcoal, .black].contains(shade) ? .white.opacity(0.34) : .black.opacity(0.42))
            c.fill(Path(ellipseIn: CGRect(x: x - u * 0.16, y: u * 0.24, width: u * 0.32, height: u * 0.38)), with: t); c.fill(Path(roundedRect: CGRect(x: x - u * 0.4, y: u * 0.69, width: u * 0.8, height: u * 0.7), cornerRadius: u * 0.3), with: t) }
    }.frame(width: 72, height: 46).clipShape(.rect(cornerRadius: 10)).overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(.white.opacity(0.14)) } } }
/// Pick a background first. An effect only exists on your own room, so it only shows there.
struct Backgrounds: View { @Binding var look: Look
    private func tile(_ shade: Shade?) -> some View { let id = shade?.rawValue ?? "", name = shade?.rawValue ?? "Your room", on = look.backdrop == id
        return Button { look.backdrop = id } label: { VStack(spacing: 4) { Mini(shade: shade, effect: look.effect).padding(3).overlay { if on { RoundedRectangle(cornerRadius: 13).strokeBorder(accent, lineWidth: 2) } }; Text(name).font(.system(size: 10.5, weight: on ? .semibold : .regular)).foregroundStyle(on ? .primary : .secondary) }.contentShape(.rect) }
            .buttonStyle(Press()).accessibilityLabel(name).accessibilityAddTraits(on ? .isSelected : []) }
    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 3), spacing: 9) { tile(nil); ForEach(Shade.allCases) { tile($0) } }
        if look.backdrop.isEmpty {
            HStack(spacing: 8) { Image(systemName: "camera.aperture").frame(width: 16).foregroundStyle(.secondary).accessibilityHidden(true); Text("Effect"); Spacer(); Picker("Effect", selection: $look.effect) { Text("None").tag(""); Text("Portrait").tag("Portrait"); Text("Blur").tag("Blur") }.pickerStyle(.segmented).labelsHidden().controlSize(.small).fixedSize() }.font(.system(size: 12))
            if !look.effect.isEmpty { Dial(icon: "circle.dotted", name: "Strength", v: $look.blur, r: 0...1, rest: 0.5, text: "\(Int((look.blur * 100).rounded()))%") } }
    } }

struct ScriptTab: View { @ObservedObject var p: Prompter; @Environment(\.openWindow) private var openWindow
    var body: some View { Card(title: "Teleprompter") {
        Switch(icon: "text.alignleft", name: "Show my script while I record", on: $p.on)
        if !p.scripts.isEmpty { HStack(spacing: 8) { Image(systemName: "doc.text").frame(width: 16).foregroundStyle(.secondary).accessibilityHidden(true); Picker("Script", selection: $p.chosen) { ForEach(p.scripts) { Text($0.name).tag($0.name) } }.labelsHidden().frame(maxWidth: .infinity) } }
        Switch(icon: "waveform", name: "Follow my voice", on: $p.follow)
        if let d = p.deaf, p.follow { Text(d).font(.system(size: 11)).foregroundStyle(.yellow).fixedSize(horizontal: false, vertical: true) }
        if !p.byVoice { Dial(icon: "hare", name: "Speed", v: $p.pace, r: 80...260, rest: 170, text: "\(Int(p.pace)) words a minute") }
        Dial(icon: "textformat.size", name: "Text size", v: $p.size, r: 18...60, rest: 30, text: "\(Int(p.size))")
        Button { openWindow(id: "scripts") } label: { Label(p.scripts.isEmpty ? "Write a script" : "All scripts", systemImage: "square.and.pencil").frame(maxWidth: .infinity) }
        Text(p.byVoice ? "It starts with the recording and moves as you speak. It waits when you stop, and goes back if you say a line again. Space pauses it, ↑ ↓ move it. Drag it next to the camera you look at." : "It starts with the recording and never shows in the video. Drag it next to the camera you look at. While it runs, space pauses and ↑ ↓ change the speed.").font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    } } }

struct Panel: View { @ObservedObject var s: Studio; @AppStorage("tab") private var tab = 0; private let z = Look()
    var body: some View { ScrollView { VStack(alignment: .leading, spacing: 12) {
        HStack(spacing: 10) { Logo(size: 36); Text("ReelCam").font(.system(size: 19, weight: .bold, design: .rounded)) }.padding(.leading, 4).padding(.bottom, 4)
        Card(title: "Source") {
            Source(icon: s.camera == Cable.id || s.cameras.first { $0.uniqueID == s.camera }?.isContinuityCamera == true ? "iphone.gen3" : "video.fill", name: "Camera", all: s.cameras.map { ($0.uniqueID, $0.localizedName) } + [(Cable.id, Cable.name)], pick: Binding { s.camera } set: { s.pickCamera($0) }).disabled(s.recording)
            Source(icon: "mic.fill", name: "Microphone", all: s.mics.map { ($0.uniqueID, $0.localizedName) }, pick: Binding { s.mic } set: { s.pickMic($0) }).disabled(s.recording)
            Level(m: s.meter).padding(.leading, 24)
            if !s.size.isEmpty { Text("Camera picture: \(s.size)").font(.system(size: 11)).foregroundStyle(.secondary).padding(.leading, 24) }
        }
        Picker("Settings", selection: $tab) { Text("Framing").tag(0); Text("Look").tag(1); Text("Script").tag(2) }.pickerStyle(.segmented).labelsHidden().controlSize(.large)
        if tab == 0 { Card(title: "Framing", reset: s.look.zoom == z.zoom && s.look.x == z.x && s.look.y == z.y ? nil : { s.look.zoom = z.zoom; s.look.x = z.x; s.look.y = z.y }) {
            Switch(icon: "person.crop.rectangle", name: "Keep my face centred", on: $s.look.autoCentre)
            Switch(icon: "arrow.left.and.right.righttriangle.left.righttriangle.right", name: "Flip left to right", on: $s.look.flip).disabled(s.recording).help("Mirrors the picture and the recording (⌘F). Any text in view will read backwards.")
            Dial(icon: "plus.magnifyingglass", name: "Zoom", v: $s.look.zoom, r: 1...2, rest: 1, text: String(format: "%.1f×", s.look.zoom))
            Dial(icon: "arrow.left.and.right", name: "Left and right", v: $s.look.x, r: -0.4...0.4, rest: 0)
            Dial(icon: "arrow.up.and.down", name: "Down and up", v: $s.look.y, r: -0.3...0.3, rest: 0)
        } } else if tab == 1 {
        Card(title: "Background") { Backgrounds(look: $s.look).disabled(s.recording)
            if s.macBackground, !s.look.behind.isEmpty { Text("Your Mac is also replacing your background, which makes rough edges. Turn off Background in Apple's menu, or pick Your room with no effect here.").font(.system(size: 11)).foregroundStyle(.yellow).fixedSize(horizontal: false, vertical: true) }
            Button { AVCaptureDevice.showSystemUserInterface(.videoEffects) } label: { Label("Apple's backgrounds and effects", systemImage: "sparkles").frame(maxWidth: .infinity) }.disabled(s.phase != .live || s.camera == Cable.id).help("Opens Apple's own menu: picture backgrounds, blur, studio light")
            if s.camera == Cable.id { Text("Apple's effects don't work with the iPhone by cable. The backgrounds, Portrait and Blur above do.").font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) } }
        Card(title: "Colour", reset: s.look.brightness == z.brightness && s.look.contrast == z.contrast && s.look.colour == z.colour && s.look.warmth == z.warmth && s.look.sharpness == z.sharpness ? nil : { s.look.brightness = z.brightness; s.look.contrast = z.contrast; s.look.colour = z.colour; s.look.warmth = z.warmth; s.look.sharpness = z.sharpness }) {
            Dial(icon: "sun.max.fill", name: "Brightness", v: $s.look.brightness, r: -1...1, rest: 0)
            Dial(icon: "circle.lefthalf.filled", name: "Contrast", v: $s.look.contrast, r: 0.75...1.25, rest: 1)
            Dial(icon: "drop.fill", name: "Saturation", v: $s.look.colour, r: 0.4...1.6, rest: 1)
            Dial(icon: "thermometer.medium", name: "Warmth", v: $s.look.warmth, r: -1...1, rest: 0)
            Dial(icon: "triangle", name: "Sharpness", v: $s.look.sharpness, r: 0...1, rest: 0)
        } } else { ScriptTab(p: s.prompter) }
        Text("⌘R record    ⌘P play last    ⌘1 recordings    ⌘2 scripts").font(.system(size: 10.5)).lineLimit(1).minimumScaleFactor(0.8).foregroundStyle(.tertiary).frame(maxWidth: .infinity)
    }.padding(.horizontal, 18).padding(.vertical, 20) }.scrollIndicators(.never).frame(width: 310) } }

struct Main: View { @ObservedObject var s: Studio; @AppStorage("guides") private var guides = true
    var body: some View { HStack(spacing: 0) {
        VStack(spacing: 18) { Stage(s: s, guides: guides); Controls(s: s, guides: $guides) }.padding(.top, 34).padding(.bottom, 20).padding(.horizontal, 26).frame(minWidth: 380, maxWidth: .infinity, maxHeight: .infinity)
        Panel(s: s).background(.black.opacity(0.18))
    }.frame(minHeight: 620).background(LinearGradient(colors: [Color(white: 0.135), Color(white: 0.075)], startPoint: .top, endPoint: .bottom)).ignoresSafeArea().preferredColorScheme(.dark) } }

// MARK: your recordings: everything in Movies, to watch, share or bin
struct Film: NSViewRepresentable { let player: AVPlayer
    func makeNSView(context: Context) -> AVPlayerView { let v = AVPlayerView(); v.player = player; v.controlsStyle = .floating; v.showsFullScreenToggleButton = true; return v }
    func updateNSView(_ v: AVPlayerView, context: Context) {} }
struct Facts { var thumb: NSImage?, length = 0.0, size = CGSize.zero
    var time: String { let n = Int(length.rounded()); return String(format: "%d:%02d", n / 60, n % 60) }
    static func read(_ u: URL) async -> Facts { let a = AVURLAsset(url: u); var f = Facts(); f.length = ((try? await a.load(.duration))?.seconds).flatMap { $0.isFinite ? $0 : nil } ?? 0
        if let t = try? await a.loadTracks(withMediaType: .video).first, let (n, m) = try? await t.load(.naturalSize, .preferredTransform) { let r = CGRect(origin: .zero, size: n).applying(m); f.size = r.size }
        let g = AVAssetImageGenerator(asset: a); g.appliesPreferredTrackTransform = true; g.maximumSize = CGSize(width: 240, height: 240)
        if let i = try? await g.image(at: CMTime(value: 1, timescale: 2)).image { f.thumb = NSImage(cgImage: i, size: .zero) }; return f } }
struct Recordings: View { @ObservedObject var s: Studio
    @State private var takes: [Take] = []
    @State private var facts: [URL: Facts] = [:]
    @State private var player = AVPlayer()
    @State private var played = 0
    @State private var asking = false
    private static let day = { let f = DateFormatter(); f.dateStyle = .long; f.doesRelativeDateFormatting = true; return f }()
    private var days: [(String, [Take])] { Dictionary(grouping: takes) { Calendar.current.startOfDay(for: $0.made) }.sorted { $0.key > $1.key }.map { (Self.day.string(from: $0.key), $0.value) } }
    private var now: Take? { takes.first { $0.url == s.picked } }
    var body: some View { HStack(spacing: 0) {
        ScrollViewReader { to in ScrollView { LazyVStack(alignment: .leading, spacing: 4) { ForEach(days, id: \.0) { d in
            Text(d.0).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary).padding(.leading, 8).padding(.top, 10)
            ForEach(d.1) { row($0).id($0.url) }
        } }.padding(10) }.onChange(of: s.picked) { if let u = s.picked { to.scrollTo(u) } } }.frame(width: 250).background(.black.opacity(0.18))
        Group { if let t = now { detail(t) } else { VStack(spacing: 12) { Logo(size: 72); Text(takes.isEmpty ? "No recordings yet" : "Pick a recording").font(.title3.weight(.semibold)); if takes.isEmpty { Text("Press ⌘R in ReelCam to make the first one.").foregroundStyle(.secondary) } }.frame(maxWidth: .infinity, maxHeight: .infinity) } }
    }
    .frame(minWidth: 700, minHeight: 520).background(Color(white: 0.1)).preferredColorScheme(.dark)
    .task(id: s.last) { await load() }
    .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in Task { await load() } }
    .task(id: [s.picked?.path ?? "", "\(s.ask)"]) { show() }
    .onChange(of: s.recording) { player.pause() }          // or the mic would record it
    .onDisappear { player.pause() } }

    private func row(_ t: Take) -> some View { let f = facts[t.url], on = t.url == s.picked
        return Button { s.picked = t.url } label: { HStack(spacing: 10) {
            ZStack { Color.white.opacity(0.07); if let i = f?.thumb { Image(nsImage: i).resizable().scaledToFill() } }.frame(width: 44, height: 44).clipShape(.rect(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 2) { Text(t.url.deletingPathExtension().lastPathComponent.replacingOccurrences(of: #" \d{4}-\d\d-\d\d at"#, with: "", options: .regularExpression)).font(.system(size: 12, weight: .medium)).lineLimit(1).truncationMode(.middle)
                Text("\(t.made.formatted(date: .omitted, time: .shortened))\(f.map { " · \($0.time)" } ?? "")").font(.system(size: 11)).foregroundStyle(.secondary).monospacedDigit() }
            Spacer(minLength: 0) }.padding(7).background(on ? AnyShapeStyle(.white.opacity(0.14)) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 11)).contentShape(.rect) }
        .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : []) }
    private func detail(_ t: Take) -> some View { let f = facts[t.url]
        return VStack(alignment: .leading, spacing: 14) {
            Film(player: player).clipShape(.rect(cornerRadius: 14)).frame(maxWidth: .infinity, maxHeight: .infinity)
            HStack(spacing: 8) { VStack(alignment: .leading, spacing: 3) { Text(t.url.deletingPathExtension().lastPathComponent).font(.headline).lineLimit(1).truncationMode(.middle)
                    Text([f?.time, f.map { "\(Int($0.size.width)) × \(Int($0.size.height))" }, t.bytes.formatted(.byteCount(style: .file))].compactMap { $0 }.joined(separator: "  ·  ")).font(.callout).foregroundStyle(.secondary).monospacedDigit() }
                Spacer()
                ShareLink(item: t.url) { Label("Share", systemImage: "square.and.arrow.up") }.help("AirDrop it to your phone")
                Button { s.reveal(t.url) } label: { Image(systemName: "folder") }.help("Show in Finder").accessibilityLabel("Show in Finder")
                Button { asking = true } label: { Image(systemName: "trash") }.help("Move to Trash").accessibilityLabel("Move to Trash") }.controlSize(.large)
        }.padding(18).confirmationDialog("Move “\(t.url.deletingPathExtension().lastPathComponent)” to the Trash?", isPresented: $asking) { Button("Move to Trash", role: .destructive) { bin(t) } } message: { Text("You can still get it back from the Trash.") } }

    private func load() async { takes = s.takes(); if now == nil { s.picked = takes.first?.url }
        for t in takes where facts[t.url] == nil { facts[t.url] = await Facts.read(t.url) } }
    private func show() { guard let u = s.picked else { return player.replaceCurrentItem(with: nil) }
        if (player.currentItem?.asset as? AVURLAsset)?.url != u { player.replaceCurrentItem(with: AVPlayerItem(url: u)) }
        if s.ask != played { played = s.ask; player.seek(to: .zero); player.play() } }
    private func bin(_ t: Take) { player.replaceCurrentItem(with: nil)
        NSWorkspace.shared.recycle([t.url]) { _, e in DispatchQueue.main.async { if let e { s.toast = .init(text: "Not moved: \(e.localizedDescription)", bad: true) }; s.picked = nil; s.last = s.takes().first?.url; Task { await load() } } } } }

// MARK: app
final class Delegate: NSObject, NSApplicationDelegate { static var studio: Studio?
    func applicationShouldTerminateAfterLastWindowClosed(_ a: NSApplication) -> Bool { true }
    func applicationShouldTerminate(_ a: NSApplication) -> NSApplication.TerminateReply { guard let s = Self.studio, s.saving != nil else { return .terminateNow }; s.finishBeforeQuit { a.reply(toApplicationShouldTerminate: true) }; return .terminateLater } }
struct Menus: Commands { @ObservedObject var s: Studio; @AppStorage("guides") private var guides = true; @Environment(\.openWindow) private var openWindow
    var body: some Commands { CommandMenu("Record") {
        Button(s.recording ? "Stop Recording" : "Start Recording") { s.toggle() }.keyboardShortcut("r")
        Button("Play Last Recording") { s.ask += 1; s.picked = s.last; openWindow(id: "recordings") }.keyboardShortcut("p").disabled(s.last == nil || s.recording)
        Button("Recordings") { openWindow(id: "recordings") }.keyboardShortcut("1")
        Button("Scripts") { openWindow(id: "scripts") }.keyboardShortcut("2"); Divider()
        Toggle("Teleprompter", isOn: Binding { s.prompter.on } set: { s.prompter.on = $0 }).keyboardShortcut("t").disabled(s.recording)
        Toggle("Flip Left to Right", isOn: $s.look.flip).keyboardShortcut("f").disabled(s.recording)
        Toggle("Show Reel Layout", isOn: $guides).keyboardShortcut("l") } } }
struct ReelCam: App { @NSApplicationDelegateAdaptor(Delegate.self) private var d; @StateObject private var s: Studio
    init() { let x = Studio(); Delegate.studio = x; _s = StateObject(wrappedValue: x) }
    var body: some Scene {
        Window("ReelCam", id: "main") { Main(s: s).onAppear { s.open() }.onDisappear { NSApp.terminate(nil) } }.windowStyle(.hiddenTitleBar).defaultSize(width: 860, height: 900).commands { Menus(s: s) }   // closing it ends the app, so the camera never stays on unseen
        Window("Recordings", id: "recordings") { Recordings(s: s) }.defaultSize(width: 900, height: 680).defaultLaunchBehavior(.suppressed).restorationBehavior(.disabled).commandsRemoved()
        Window("Scripts", id: "scripts") { Scripts(p: s.prompter) }.defaultSize(width: 820, height: 560).defaultLaunchBehavior(.suppressed).restorationBehavior(.disabled).commandsRemoved() } }
