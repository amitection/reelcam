// Copyright 2026 Amit Prasad. Licensed under the Apache License 2.0: see LICENSE and NOTICE.
// ReelCam: records 9:16 reels from an iPhone (Continuity Camera, or by cable) or any Mac camera. What you see is what gets saved.
// This file: picture, recording, camera. Backdrop.swift: studio backdrops. Prompter.swift: teleprompter. Voice.swift: makes it follow your voice. Phone.swift: the iPhone by cable. Window.swift: the main window. Build: ./build.sh    Check without a camera: ./build.sh test <video>
import AVFoundation
import AppKit
import CoreImage.CIFilterBuiltins
import Speech
import Vision

let W = 1080, H = 1920

// MARK: picture settings (remembered between launches)
struct Look: Codable, Equatable {
    var zoom = 1.0, x = 0.0, y = 0.0                                          // x, y: move the picture, in shares of the frame
    var brightness = 0.0, contrast = 1.0, colour = 1.0, warmth = 0.0, sharpness = 0.0
    var autoCentre = true, flip = false, backdrop = ""                        // backdrop: a Shade, or empty for your own room
    var effect = "", blur = 0.5                                               // on your own room only: "Portrait" (out of focus) or "Blur" (hidden), and how strong, 0 to 1
    var behind: String { backdrop.isEmpty ? effect : backdrop }               // what goes behind you; empty: the real room
    /// Settings saved by an older version lack the newer fields: fill those in instead of throwing everything away.
    init() {}
    init?(saved d: Data) {
        guard let all = try? JSONSerialization.jsonObject(with: JSONEncoder().encode(Look())) as? [String: Any], let old = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
              let j = try? JSONSerialization.data(withJSONObject: all.merging(old) { $1 }), let l = try? JSONDecoder().decode(Look.self, from: j) else { return nil }
        self = l; if ["Portrait", "Blur"].contains(backdrop) { effect = backdrop; backdrop = "" }      // 1.6 kept the effect in backdrop
    }
}

// MARK: one frame in, one finished 1080x1920 frame out
final class Processor {
    let ci = CIContext(options: [.cacheIntermediates: false])
    private var pool: CVPixelBufferPool?, n = 0, last = 0.0, busy = false
    private let lock = NSLock(), q = DispatchQueue(label: "face", qos: .userInitiated)
    private var face: (x: Double, y: Double, up: Double)?, seen = 0.0         // middle of the eyes in the source, 0...1, origin bottom left; up: eyes to top of the hair
    private let cutout = Cutout()
    private var room = 1.0                                                    // extra zoom on cameras that are already upright
    private(set) var head = 0.0                                               // eyes to top of the hair, as a share of the finished picture. 0: no face
    private(set) var centre: CGPoint?                                         // where the crop looks now; follows the face calmly

    /// the exact 709 that camera pictures are read as; CGColorSpace.itur_709 has another curve and brightens everything
    static let rec709 = CGColorSpace(name: "kCGColorSpaceCoreMedia709" as CFString)!
    init() { CVPixelBufferPoolCreate(nil, nil, [kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey: W, kCVPixelBufferHeightKey: H, kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &pool) }

    func findFace(_ b: CVPixelBuffer, t: Double, wait: Bool = false) {
        n += 1; guard n % 5 == 1 else { return }
        lock.lock(); let skip = busy; busy = true; lock.unlock(); if skip { return }
        let work = { [self] in
            let r = VNDetectFaceRectanglesRequest(); try? VNImageRequestHandler(cvPixelBuffer: b).perform([r])
            let f = r.results?.max { $0.boundingBox.width < $1.boundingBox.width }?.boundingBox
            lock.lock(); if let f { face = (Double(f.midX), Double(f.minY + f.height * 0.62), Double(f.height) * 0.76); seen = t }; busy = false; lock.unlock()
        }
        wait ? work() : q.async(execute: work)
    }

    func render(_ b: CVPixelBuffer, t: Double, look: Look) -> CVPixelBuffer? {
        let src = CIImage(cvPixelBuffer: b), sw = src.extent.width, sh = src.extent.height
        // largest 9:16 window that fits, made smaller by zoom
        var cw = min(sw, sh * 9 / 16); let dt = min(0.1, max(0, t - last)), k = 1 - exp(-dt * 1.6); last = t
        lock.lock(); let f = t - seen < 3 ? face : nil; lock.unlock()
        // an upright camera has no spare picture at the sides to centre in: zoom in up to 12%, but only while the head stays small enough
        var want = 1.0; if look.autoCentre, cw > sw * 0.9, look.zoom < 1.12 { if let f { let now = f.up * Double(sh) * look.zoom / (Double(cw) * 16 / 9); want = max(1, min(1.12 / look.zoom, 0.2 / now)) } else { want = room } }
        if centre == nil { room = want } else if abs(want - room) > 0.015 || want == 1 { room += (want - room) * k }
        cw /= look.zoom * room
        let ch = cw * 16 / 9; head = (f?.up ?? 0) * sh / ch
        // aim: face in the middle, eyes a third of the way down, or lower when the hair would be cut off
        let mid = CGPoint(x: 0.5, y: 0.5)
        var aim = centre ?? mid
        if look.autoCentre, let f { aim = CGPoint(x: f.x, y: f.y - (0.5 - min(0.42, max(0.34, head + 0.03))) * ch / sh) } else if !look.autoCentre { aim = mid }
        let lim = { (v: Double, half: Double) in min(1 - half, max(half, v)) }
        aim = CGPoint(x: lim(aim.x, cw / sw / 2), y: lim(aim.y, ch / sh / 2))
        var c = centre ?? aim
        if centre != nil {   // ignore small moves, then glide: no jumping
            let dx = aim.x - c.x, dy = aim.y - c.y, dead = look.autoCentre ? 0.018 : 0
            if abs(dx) > dead { c.x += (dx - dead * (dx > 0 ? 1 : -1)) * k }
            if abs(dy) > dead { c.y += (dy - dead * (dy > 0 ? 1 : -1)) * k }
        }
        centre = c
        let px = lim(c.x - (look.flip ? -look.x : look.x) * cw / sw, cw / sw / 2) * sw, py = lim(c.y - look.y * ch / sh, ch / sh / 2) * sh
        let s = CGFloat(W) / cw
        var i = src.clampedToExtent()
        if look.brightness != 0 { let e = CIFilter.exposureAdjust(); e.inputImage = i; e.ev = Float(look.brightness); i = e.outputImage! }
        if look.contrast != 1 || look.colour != 1 { let k = CIFilter.colorControls(); k.inputImage = i; k.contrast = Float(look.contrast); k.saturation = Float(look.colour); i = k.outputImage! }
        if look.warmth != 0 { let k = CIFilter.temperatureAndTint(); k.inputImage = i; k.neutral = CIVector(x: 6500, y: 0); k.targetNeutral = CIVector(x: 6500 - look.warmth * 800, y: 0); i = k.outputImage! }
        let fit = CGAffineTransform(translationX: -(px - cw / 2), y: -(py - ch / 2)).concatenating(.init(scaleX: s, y: s)), frame = CGRect(x: 0, y: 0, width: W, height: H)
        i = i.samplingLinear().transformed(by: fit); let plain = src.clampedToExtent().samplingLinear().transformed(by: fit)      // plain: without your colour settings, which would confuse the cut-out
        if look.sharpness > 0 { let k = CIFilter.sharpenLuminance(); k.inputImage = i; k.sharpness = Float(look.sharpness); k.radius = 2; i = k.outputImage! }
        if !look.behind.isEmpty, let m = cutout.mask(plain, frame, ci) { i = cutout.place(i, m, on: look.behind, blur: look.blur, frame) }
        if look.flip { i = i.transformed(by: .init(a: -1, b: 0, c: 0, d: 1, tx: CGFloat(W), ty: 0)) }
        var out: CVPixelBuffer?; CVPixelBufferPoolCreatePixelBuffer(nil, pool!, &out); guard let out else { return nil }
        for (k, v) in [(kCVImageBufferColorPrimariesKey, kCVImageBufferColorPrimaries_ITU_R_709_2), (kCVImageBufferTransferFunctionKey, kCVImageBufferTransferFunction_ITU_R_709_2), (kCVImageBufferYCbCrMatrixKey, kCVImageBufferYCbCrMatrix_ITU_R_709_2)] { CVBufferSetAttachment(out, k, v, .shouldPropagate) }
        ci.render(i, to: out, bounds: frame, colorSpace: Self.rec709)
        return out
    }
}

// MARK: writes the finished frames and the sound to ~/Movies
final class Recorder {
    let url: URL; private let w: AVAssetWriter, v: AVAssetWriterInput, a: AVAssetWriterInput, ad: AVAssetWriterInputPixelBufferAdaptor
    private(set) var start: CMTime?; private(set) var frames = 0, dropped = 0, sounds = 0
    init(url: URL, audio: CMFormatDescription?, live: Bool = true) throws {
        self.url = url; w = try AVAssetWriter(outputURL: url, fileType: .mov); w.movieFragmentInterval = CMTime(value: 5, timescale: 1)   // a crash costs 5 seconds, not the take
        v = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.hevc, AVVideoWidthKey: W, AVVideoHeightKey: H,
            AVVideoColorPropertiesKey: [AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2, AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2, AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2],
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 24_000_000, AVVideoExpectedSourceFrameRateKey: 30]])
        let ch = min(2, max(1, audio.flatMap { CMAudioFormatDescriptionGetStreamBasicDescription($0)?.pointee.mChannelsPerFrame } ?? 1))
        a = AVAssetWriterInput(mediaType: .audio, outputSettings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 48000, AVNumberOfChannelsKey: ch, AVEncoderBitRateKey: ch == 1 ? 128_000 : 192_000])
        ad = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: v)
        v.expectsMediaDataInRealTime = live; a.expectsMediaDataInRealTime = live; w.add(v); w.add(a)
        guard w.startWriting() else { throw w.error ?? CocoaError(.fileWriteUnknown) }
    }
    func video(_ b: CVPixelBuffer, _ t: CMTime) {
        if start == nil { start = t; w.startSession(atSourceTime: t) }
        if v.isReadyForMoreMediaData, ad.append(b, withPresentationTime: t) { frames += 1 } else { dropped += 1 }
    }
    func sound(_ s: CMSampleBuffer) { guard let start, CMSampleBufferGetPresentationTimeStamp(s) >= start, a.isReadyForMoreMediaData else { return }; if a.append(s) { sounds += 1 } }
    private var soundOver = false
    func endSound() { if !soundOver { soundOver = true; a.markAsFinished() } }
    var failure: Error? { w.status == .failed ? w.error ?? CocoaError(.fileWriteUnknown) : nil }   // for example, the disk is full
    var ready: (Bool, Bool) { (v.isReadyForMoreMediaData, a.isReadyForMoreMediaData) }
    func finish(_ done: @escaping (Error?) -> Void) {
        guard start != nil else { w.cancelWriting(); return done(CocoaError(.fileWriteUnknown, userInfo: [NSLocalizedDescriptionKey: "No picture arrived from the camera."])) }
        guard w.status == .writing else { return done(w.error ?? CocoaError(.fileWriteUnknown)) }
        v.markAsFinished(); endSound(); w.finishWriting { [w] in done(w.status == .completed ? nil : w.error) }
    }
}

struct Take: Identifiable { let url: URL, made: Date, bytes: Int; var id: URL { url } }

// MARK: camera and microphone
final class Meter: ObservableObject { @Published var level: Float = -60 }   // on its own, so the moving bar does not redraw the whole window

final class Studio: NSObject, ObservableObject, AVCaptureVideoDataOutputSampleBufferDelegate, AVCaptureAudioDataOutputSampleBufferDelegate {
    enum Phase { case asking, denied, noCamera, waiting, live }
    struct Toast: Equatable { var text: String, bad = false, saved = false }
    @Published var look = Look() { didSet { lock.lock(); live = look; lock.unlock(); UserDefaults.standard.set(try? JSONEncoder().encode(look), forKey: "look") } }
    @Published var cameras: [AVCaptureDevice] = []
    @Published var mics: [AVCaptureDevice] = []
    @Published var camera = ""
    @Published var mic = ""
    @Published var size = ""
    @Published var phase = Phase.asking
    @Published var phone = Cable.State.unplugged                                                 // only used while the camera is the iPhone by cable
    @Published var recording = false { didSet { if recording != oldValue { recording ? prompter.play() : prompter.reset() } } }
    @Published var began = Date()
    @Published var count = 0                                                                     // seconds left before recording starts
    @Published var toast: Toast?
    @Published var last: URL? { didSet { makeThumb() } }
    @Published var thumb: NSImage?
    @Published var picked: URL?                                                                  // chosen in the Recordings window
    @Published var macBackground = false                                                         // macOS is replacing the background too
    @Published var tooClose = false                                                              // head too big for a reel: move back
    @Published var ask = 0                                                                       // goes up when "play the last one" is pressed
    private(set) var saving: URL?, whenSaved: (() -> Void)?, choseCamera = false
    let layer = AVSampleBufferDisplayLayer(), meter = Meter(), prompter = Prompter()
    var folder = FileManager.default.urls(for: .moviesDirectory, in: .userDomainMask)[0]
    let q = DispatchQueue(label: "capture", qos: .userInteractive)
    private let session = AVCaptureSession(), vo = AVCaptureVideoDataOutput(), ao = AVCaptureAudioDataOutput()
    private let lock = NSLock(); private var live = Look(), lastFrame = 0.0, head = 0.0                  // shared between threads, behind the lock
    private var p = Processor(), rec: Recorder?, audioFormat: CMFormatDescription?, missed = 0   // only on q
    let cable = Cable(); private var queued = 0, cabled = false                                  // queued: behind the lock. cabled: only on q
    private var timers: [Timer] = [], ticking: Timer?, loudest: Float = -120, awake: NSObjectProtocol?

    override init() {
        super.init()
        if let d = UserDefaults.standard.data(forKey: "look"), let l = Look(saved: d) { look = l }; live = look
        layer.videoGravity = .resizeAspect
        vo.alwaysDiscardsLateVideoFrames = true; vo.setSampleBufferDelegate(self, queue: q); ao.setSampleBufferDelegate(self, queue: q)
        cable.state = { [weak self] s in DispatchQueue.main.async { self?.phone = s } }
        cable.sized = { [weak self] w, h in DispatchQueue.main.async { guard let self, self.camera == Cable.id else { return }; self.size = "\(w) × \(h)"; if w > h { self.toast = Toast(text: "The iPhone is sending a sideways picture. For full 4K, switch on Portrait in Moblin: Settings > Streams > ReelCam.", bad: true) } } }
        cable.frame = { [weak self] b, t in guard let self else { return }
            lock.lock(); let full = queued > 6; if !full { queued += 1 }; lock.unlock()                          // behind: skip a picture instead of falling further back
            q.async { if full { if self.rec != nil { self.missed += 1 }; return }; if self.cabled { self.frame(b, t) }; self.lock.lock(); self.queued -= 1; self.lock.unlock() } }
        let n = NotificationCenter.default
        for k in [AVCaptureDevice.wasConnectedNotification, AVCaptureDevice.wasDisconnectedNotification] { n.addObserver(forName: k, object: nil, queue: .main) { [weak self] m in self?.changed(m) } }
        n.addObserver(forName: AVCaptureSession.runtimeErrorNotification, object: session, queue: .main) { [weak self] _ in guard let self else { return }; q.asyncAfter(deadline: .now() + 1) { self.session.startRunning() } }
        timers = [Timer.scheduledTimer(withTimeInterval: 0.07, repeats: true) { [weak self] _ in self?.listen() }, Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in self?.watch() }]
    }
    func open() {
        prompter.start()
        last = takes().first?.url
        AVCaptureDevice.requestAccess(for: .video) { v in AVCaptureDevice.requestAccess(for: .audio) { a in DispatchQueue.main.async { [self] in
            guard v else { phase = .denied; return }
            if !a { toast = Toast(text: "No microphone access, so videos will have no sound. Allow it in System Settings > Privacy & Security > Microphone, then reopen ReelCam.", bad: true) }
            phase = .waiting; refresh(); use()
        } } }
    }
    /// Every video in the Movies folder, newest first, except the one being written right now.
    func takes() -> [Take] {
        let keys: Set<URLResourceKey> = [.creationDateKey, .fileSizeKey]
        return ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles)) ?? []).filter { ["mov", "mp4", "m4v"].contains($0.pathExtension.lowercased()) && $0.lastPathComponent != saving?.lastPathComponent }
            .map { let v = try? $0.resourceValues(forKeys: keys); return Take(url: $0, made: v?.creationDate ?? .distantPast, bytes: v?.fileSize ?? 0) }.sorted { $0.made > $1.made }
    }
    private func listen() {
        let l = ao.connections.first?.audioChannels.map(\.averagePowerLevel).max() ?? -60
        if recording { loudest = max(loudest, l) }; if abs(l - meter.level) > 0.5 { meter.level = l }
    }
    /// Notices when the picture stops for any reason: phone paused, asleep, taken by another app.
    private func watch() {
        lock.lock(); let fresh = CACurrentMediaTime() - lastFrame < 2, h = head; lock.unlock()
        let close = h > (tooClose ? 0.21 : 0.235); if close != tooClose { tooClose = close }
        let mac = AVCaptureDevice.isBackgroundReplacementEnabled; if mac != macBackground { macBackground = mac }
        if fresh, phase != .live { phase = .live } else if !fresh, phase == .live { phase = .waiting; if recording { toggle(); toast = Toast(text: "The picture stopped arriving, so recording stopped. What you had is saved in Movies.", bad: true) } }
    }
    private func refresh() {
        cameras = AVCaptureDevice.DiscoverySession(deviceTypes: [.continuityCamera, .external, .builtInWideAngleCamera], mediaType: .video, position: .unspecified).devices
        mics = AVCaptureDevice.DiscoverySession(deviceTypes: [.microphone, .external], mediaType: .audio, position: .unspecified).devices
        let saved = UserDefaults.standard.string(forKey: "camera"), m = UserDefaults.standard.string(forKey: "mic")
        if saved == Cable.id, camera.isEmpty { camera = Cable.id }
        if camera != Cable.id, !cameras.contains(where: { $0.uniqueID == camera }) { camera = (cameras.first { $0.isContinuityCamera } ?? cameras.first { $0.uniqueID == saved } ?? cameras.first)?.uniqueID ?? "" }
        if !mics.contains(where: { $0.uniqueID == mic }) { mic = (mics.first { $0.uniqueID == m } ?? AVCaptureDevice.default(for: .audio) ?? mics.first)?.uniqueID ?? "" }
    }
    private func changed(_ m: Notification) {
        guard phase != .asking, phase != .denied, let d = m.object as? AVCaptureDevice else { return }
        let gone = m.name == AVCaptureDevice.wasDisconnectedNotification
        if gone, recording, d.uniqueID == camera || d.uniqueID == mic { let cam = d.uniqueID == camera; toggle(); toast = Toast(text: "The \(cam ? "camera" : "microphone") disconnected, so recording stopped. What you had is saved in Movies.", bad: true) }
        let old = (camera, mic); refresh()
        if !gone, !recording {   // the iPhone, or the mic you picked last time, just arrived: switch to it
            if d.hasMediaType(.video), d.uniqueID == UserDefaults.standard.string(forKey: "camera") || d.isContinuityCamera && !choseCamera && camera != Cable.id { camera = d.uniqueID }
            if d.uniqueID == UserDefaults.standard.string(forKey: "mic") { mic = d.uniqueID }
        }
        if old != (camera, mic) { use() }
    }
    func pickCamera(_ id: String) { guard !recording, id != camera else { return }; camera = id; choseCamera = true; UserDefaults.standard.set(id, forKey: "camera"); use() }
    func pickMic(_ id: String) { guard !recording, id != mic else { return }; mic = id; UserDefaults.standard.set(id, forKey: "mic"); use() }

    private func use() {
        cable.stop(); let byCable = camera == Cable.id, c = cameras.first { $0.uniqueID == camera }; phone = .unplugged
        guard c != nil || byCable else { phase = .noCamera; size = ""; return }
        if phase != .live { phase = .waiting }
        let m = mics.first { $0.uniqueID == mic }
        // best shape for 9:16: the format that keeps the most pixels in a 9:16 crop, at 30 frames a second
        let dim = { (f: AVCaptureDevice.Format) in CMVideoFormatDescriptionGetDimensions(f.formatDescription) }
        let crop = { (f: AVCaptureDevice.Format) -> Double in let d = dim(f); return min(Double(d.width), Double(d.height) * 9 / 16) }
        let f = c?.formats.filter { $0.videoSupportedFrameRateRanges.contains { $0.minFrameRate <= 30 && $0.maxFrameRate >= 30 } }.max { (crop($0), Double(dim($0).width)) < (crop($1), Double(dim($1).width)) }
        q.async { [self] in
            cabled = byCable; p = Processor()   // forget where the face was in the old camera
            session.beginConfiguration(); session.inputs.forEach(session.removeInput)
            if !session.outputs.contains(vo) { session.addOutput(vo); session.addOutput(ao) }
            var problem: String?
            if let c { do { let i = try AVCaptureDeviceInput(device: c); if session.canAddInput(i) { session.addInput(i) } else { problem = "\(c.localizedName) is busy in another app. Quit Camo and try again." } } catch { problem = error.localizedDescription } }
            if let m, let i = try? AVCaptureDeviceInput(device: m), session.canAddInput(i) { session.addInput(i) } else if problem == nil { problem = "No microphone, so videos will have no sound." }
            var set: [String: Any] = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange]
            if let f { set[kCVPixelBufferWidthKey as String] = Int(dim(f).width); set[kCVPixelBufferHeightKey as String] = Int(dim(f).height) }
            vo.videoSettings = set; session.commitConfiguration()
            // on a Mac the chosen format only sticks if the camera stays locked until the session runs
            let locked = (try? c?.lockForConfiguration()) != nil
            if locked, let c, let f { c.activeFormat = f; c.activeVideoMinFrameDuration = CMTime(value: 1, timescale: 30) }
            if !session.isRunning { session.startRunning() }
            if locked { c?.unlockForConfiguration() }; if byCable { cable.start() }
            let d = f.map(dim); DispatchQueue.main.async { self.size = d.map { "\($0.width) × \($0.height)" } ?? ""; if let problem { self.toast = Toast(text: problem, bad: true) } }
        }
    }

    // frames and sound arrive here, on q
    func captureOutput(_ o: AVCaptureOutput, didOutput s: CMSampleBuffer, from c: AVCaptureConnection) { o === ao ? sound(s) : picture(s) }
    func captureOutput(_ o: AVCaptureOutput, didDrop s: CMSampleBuffer, from c: AVCaptureConnection) { if o === vo, rec != nil { missed += 1 } }
    func sound(_ s: CMSampleBuffer) { prompter.ear.feed(s); audioFormat = CMSampleBufferGetFormatDescription(s); rec?.sound(s) }
    func picture(_ s: CMSampleBuffer) {
        guard let b = CMSampleBufferGetImageBuffer(s) else { return }
        frame(b, CMSampleBufferGetPresentationTimeStamp(s))
    }
    func frame(_ b: CVPixelBuffer, _ t: CMTime) {
        lock.lock(); let l = live; lastFrame = CACurrentMediaTime(); lock.unlock()
        p.findFace(b, t: t.seconds)
        guard let out = p.render(b, t: t.seconds, look: l) else { return }
        lock.lock(); head = p.head; lock.unlock()
        if let r = rec { r.video(out, t); if let e = r.failure { rec = nil; DispatchQueue.main.async { self.ended(); self.saved(); self.last = r.url; self.toast = Toast(text: "Recording stopped: \(e.localizedDescription) What was saved up to then is in Movies.", bad: true) } } }
        show(out, t)
    }
    private func show(_ b: CVPixelBuffer, _ t: CMTime) {
        var f: CMVideoFormatDescription?; CMVideoFormatDescriptionCreateForImageBuffer(allocator: nil, imageBuffer: b, formatDescriptionOut: &f); guard let f else { return }
        var ti = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: t, decodeTimeStamp: .invalid), s: CMSampleBuffer?
        CMSampleBufferCreateReadyWithImageBuffer(allocator: nil, imageBuffer: b, formatDescription: f, sampleTiming: &ti, sampleBufferOut: &s); guard let s else { return }
        if let a = CMSampleBufferGetSampleAttachmentsArray(s, createIfNecessary: true) as? [NSMutableDictionary] { a.first?[kCMSampleAttachmentKey_DisplayImmediately] = true }
        let r = layer.sampleBufferRenderer; if r.status == .failed { r.flush() }; r.enqueue(s)
    }

    /// Record button: counts down first. Pressing it again while it counts means "not yet".
    func toggle() {
        if recording { return stop() }; if count > 0 { ticking?.invalidate(); count = 0; return }
        let n = UserDefaults.standard.object(forKey: "countdown") as? Int ?? 3; guard n > 0, phase == .live else { return start() }
        count = n; toast = nil; let t = Timer(timeInterval: 1, repeats: true) { [weak self] t in guard let self else { return t.invalidate() }; count -= 1; if count == 0 { t.invalidate(); start() } }
        ticking = t; RunLoop.main.add(t, forMode: .common)                                      // .common: keeps counting while a menu is open
    }
    private func start() {
        guard phase == .live else { toast = Toast(text: "There is no picture to record yet.", bad: true); return }
        recording = true; began = Date(); toast = nil; loudest = -120                         // at once, so a second press always means stop
        awake = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleDisplaySleepDisabled], reason: "Recording")
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        let url = folder.appendingPathComponent("ReelCam \(f.string(from: began)).mov")
        saving = url; q.async { [self] in missed = 0; do { rec = try Recorder(url: url, audio: audioFormat) } catch { DispatchQueue.main.async { self.ended(); self.saved(); self.toast = Toast(text: "Could not start: \(error.localizedDescription)", bad: true) } } }
    }
    private func ended() { recording = false; if let awake { ProcessInfo.processInfo.endActivity(awake) }; awake = nil }
    private func saved() { saving = nil; whenSaved?(); whenSaved = nil }
    private func stop() {
        ended(); let quiet = loudest < -45
        q.async { [self] in guard let r = rec else { return }; rec = nil; let lost = missed + r.dropped
            r.finish { e in DispatchQueue.main.async { [self] in
                saved(); if let e { toast = Toast(text: "Not saved: \(e.localizedDescription)", bad: true) } else {
                    last = r.url; if toast?.bad != true { toast = r.sounds == 0 ? Toast(text: "Saved, but with no sound. Check the mic.", bad: true, saved: true) : quiet ? Toast(text: "Saved, but your voice is very quiet. Check the mic.", bad: true, saved: true)
                        : lost > max(3, r.frames / 50) ? Toast(text: "Saved, but \(lost) frames were missed. Closing other apps helps.", bad: true, saved: true) : Toast(text: "Saved in Movies", saved: true) } }
            } } }
    }
    /// Quitting mid-recording, or right after Stop, waits until the file is complete.
    func finishBeforeQuit(_ done: @escaping () -> Void) { guard saving != nil else { return done() }; whenSaved = done; if recording { stop() } }
    private func makeThumb() {
        guard let last else { thumb = nil; return }
        let g = AVAssetImageGenerator(asset: AVURLAsset(url: last)); g.appliesPreferredTrackTransform = true; g.maximumSize = CGSize(width: 200, height: 356)
        g.generateCGImageAsynchronously(for: CMTime(value: 1, timescale: 2)) { i, _, _ in DispatchQueue.main.async { if self.last == last { self.thumb = i.map { NSImage(cgImage: $0, size: .zero) } } } }
    }
}

// MARK: self-check, no camera needed: runs a video file through the same picture and recording code
func selfCheck(_ path: String, _ out: String, _ look: Look) throws {
    let asset = AVURLAsset(url: URL(fileURLWithPath: path)), r = try AVAssetReader(asset: asset), g = DispatchSemaphore(value: 0)
    var tr: [AVAssetTrack] = []; Task { tr = (try? await asset.load(.tracks)) ?? []; g.signal() }; g.wait()
    let v = AVAssetReaderTrackOutput(track: tr.first { $0.mediaType == .video }!, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange])
    let a = AVAssetReaderTrackOutput(track: tr.first { $0.mediaType == .audio }!, outputSettings: [AVFormatIDKey: kAudioFormatLinearPCM]); r.add(v); r.add(a); r.startReading()
    let p = Processor(), url = URL(fileURLWithPath: out); try? FileManager.default.removeItem(at: url)
    let rec = try Recorder(url: url, audio: nil, live: false)
    var s = v.copyNextSampleBuffer(), b = a.copyNextSampleBuffer(), slow = 0.0, jump = 0.0, n = 0, total = 0.0, prev: CGPoint?
    while s != nil || b != nil {
        let (rv, ra) = rec.ready; var moved = false
        if let x = s, rv { let t = CMSampleBufferGetPresentationTimeStamp(x), i = CMSampleBufferGetImageBuffer(x)!, t0 = CACurrentMediaTime()
            p.findFace(i, t: t.seconds, wait: true); let o = p.render(i, t: t.seconds, look: look)!; let ms = (CACurrentMediaTime() - t0) * 1000; if n > 10 { slow = max(slow, ms) }; total += ms
            if let q = prev, let c = p.centre { jump = max(jump, abs(c.x - q.x)) }; prev = p.centre; rec.video(o, t); n += 1; s = v.copyNextSampleBuffer(); moved = true }
        if let x = b, ra { if s == nil || CMSampleBufferGetPresentationTimeStamp(x) <= CMSampleBufferGetPresentationTimeStamp(s!) || !rv { rec.sound(x); b = a.copyNextSampleBuffer(); moved = true } }
        if b == nil { rec.endSound() }   // or the writer keeps waiting for sound
        if !moved { if s == nil { break }; usleep(500) }   // picture over: the writer takes no more sound
    }
    print("macOS hand-gesture effects:", AVCaptureDevice.reactionEffectGesturesEnabled ? "ON" : "off")
    rec.finish { e in print("frames \(rec.frames) of \(n), dropped \(rec.dropped), sound pieces \(rec.sounds), average \(String(format: "%.1f", total / Double(n))) ms a frame, slowest \(String(format: "%.1f", slow)) ms, biggest sideways step \(String(format: "%.2f", jump * 100))% of the picture, error: \(e.map(String.init(describing:)) ?? "none")"); g.signal() }; g.wait()
}

/// Plays a video's sound to the speech recogniser and prints what it hears and when. Start it with: open ~/Applications/ReelCam.app --stdout <file> --args --hear <video>
func hearCheck(_ path: String) {
    setvbuf(stdout, nil, _IONBF, 0); SFSpeechRecognizer.requestAuthorization { a in print("permission:", a == .authorized ? "yes" : "no (\(a.rawValue))"); guard a == .authorized else { exit(1) }
        DispatchQueue.main.async { let ear = Ear(), t0 = CACurrentMediaTime(); guard let r = Ear.recogniser(for: "This is a script in English.") else { print("no offline recognition"); exit(1) }; print("language:", r.locale.identifier)
            ear.heard = { print(String(format: "%5.1f s", CACurrentMediaTime() - t0), $0.joined(separator: " ")) }; ear.gaveUp = { print("gave up:", $0); exit(1) }; ear.start("", with: r)
            Thread.detachNewThread { let asset = AVURLAsset(url: URL(fileURLWithPath: path)), rd = try! AVAssetReader(asset: asset), o = AVAssetReaderTrackOutput(track: asset.tracks(withMediaType: .audio)[0], outputSettings: [AVFormatIDKey: kAudioFormatLinearPCM]); rd.add(o); rd.startReading()
                while let b = o.copyNextSampleBuffer() { let w = t0 + CMSampleBufferGetPresentationTimeStamp(b).seconds - CACurrentMediaTime(); if w > 0 { Thread.sleep(forTimeInterval: w) }; ear.feed(b) }; Thread.sleep(forTimeInterval: 2); print("done"); exit(0) } } }
    RunLoop.main.run()
}

@main enum Start { static func main() throws {
    let a = CommandLine.arguments
    if a.count >= 4, a[1] == "--check" { guard let l = a.count > 4 ? Look(saved: Data(a[4].utf8)) : Look() else { throw CocoaError(.coderReadCorrupt) }; return try selfCheck(a[2], a[3], l) }
    if a.count == 3, a[1] == "--hear" { return hearCheck(a[2]) }
    ReelCam.main() } }
