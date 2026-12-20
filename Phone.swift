// Copyright 2026 Amit Prasad. Licensed under the Apache License 2.0: see LICENSE and NOTICE.
// The iPhone over a USB cable, up to 4K. Apple's Continuity Camera stops at 1920x1440, so here the free app Moblin films on the phone and sends it.
// What travels over the cable: https://github.com/eerimoq/moblin/blob/main/docs/mobcam-protocol.md
import AVFoundation
import CoreImage.CIFilterBuiltins
import VideoToolbox

final class Cable {
    static let id = "iphone-cable", name = "iPhone by cable (4K)"
    enum State { case unplugged, quiet, live }                                 // quiet: the phone is there, but Moblin is not sending
    var frame: (CVPixelBuffer, CMTime) -> Void = { _, _ in }, sized: (Int, Int) -> Void = { _, _ in }, state: (State) -> Void = { _ in }   // all called on the cable's own thread
    var mux = "/var/run/usbmuxd"                                               // the part of macOS that talks to iPhones over USB
    /// How old a picture is when it gets here, in seconds. ponytail: one fixed number; measure it against the sound if lips and voice drift apart on some phone.
    static var lag: Double { UserDefaults.standard.object(forKey: "cableLag") as? Double ?? 0.1 }
    private let lock = NSLock(); private var run = 0, fd: Int32 = -1
    private var decoder: VTDecompressionSession?, format: CMFormatDescription?, clean = false, offset = Double.infinity, last = 0.0

    func start() { lock.lock(); run += 1; let me = run; lock.unlock()
        Thread.detachNewThread { [self] in while current(me) { let s = talk(me); if current(me) { state(s) }; Thread.sleep(forTimeInterval: 0.7) } } }
    func stop() { lock.lock(); run += 1; if fd >= 0 { shutdown(fd, SHUT_RDWR) }; lock.unlock() }
    private func current(_ me: Int) -> Bool { lock.lock(); defer { lock.unlock() }; return run == me }

    /// One conversation with the phone. Returns when it ends, with the reason.
    private func talk(_ me: Int) -> State {
        guard let a = dial() else { return .unplugged }
        let all = ask(a, ["MessageType": "ListDevices"])?["DeviceList"] as? [[String: Any]] ?? []; close(a)
        guard let phone = all.first(where: { ($0["Properties"] as? [String: Any])?["ConnectionType"] as? String == "USB" })?["DeviceID"] as? Int, let s = dial() else { return .unplugged }
        lock.lock(); let ok = run == me; if ok { fd = s }; lock.unlock()
        defer { lock.lock(); if fd == s { fd = -1 }; close(s); lock.unlock(); if let decoder { VTDecompressionSessionInvalidate(decoder) }; decoder = nil }
        guard ok, ask(s, ["MessageType": "Connect", "DeviceID": phone, "PortNumber": Int(UInt16(7790).bigEndian)])?["Number"] as? Int == 0, send(s, Data([1, 0, 0, 0, 1, 1])) else { return .quiet }
        offset = .infinity; last = 0; format = nil
        while current(me), let h = read(s, 5), let n = number(h, 1, 4), n <= 100 << 20, let d = read(s, n) {
            if h[0] == 3 { guard setUp(d) else { return .quiet }; state(.live) } else if h[0] == 4 { picture(d) }
        }
        return .quiet
    }

    // MARK: pictures
    private func setUp(_ d: Data) -> Bool {
        guard let kind = number(d, 0, 1), let w = number(d, 1, 2), let h = number(d, 3, 2), let n = number(d, 5, 4), d.count >= 9 + n, let f = Self.format(Data(d[9..<9 + n]), hevc: kind == 1) else { return false }
        if let decoder { VTDecompressionSessionInvalidate(decoder) }; decoder = nil; format = f; clean = false
        let want = [kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, kCVPixelBufferIOSurfacePropertiesKey: [:], kCVPixelBufferMetalCompatibilityKey: true] as CFDictionary
        guard VTDecompressionSessionCreate(allocator: nil, formatDescription: f, decoderSpecification: nil, imageBufferAttributes: want, outputCallback: nil, decompressionSessionOut: &decoder) == noErr else { return false }
        sized(w, h); return true
    }
    /// The codec's own header, taken apart, so colours are read the way the phone wrote them.
    static func format(_ d: Data, hevc: Bool) -> CMFormatDescription? {
        var sets: [Data] = [], at = hevc ? 23 : 6
        func take(_ count: Int) -> Bool { for _ in 0..<count { guard let n = number(d, at, 2), d.count >= at + 2 + n else { return false }; sets.append(Data(d[at + 2..<at + 2 + n])); at += 2 + n }; return true }
        guard let size = number(d, hevc ? 21 : 4, 1).map({ ($0 & 3) + 1 }) else { return nil }
        if hevc { guard let lists = number(d, 22, 1) else { return nil }; for _ in 0..<lists { guard let n = number(d, at + 1, 2) else { return nil }; at += 3; guard take(n) else { return nil } } }
        else { guard let n = number(d, 5, 1), take(n & 31), let m = number(d, at, 1) else { return nil }; at += 1; guard take(m) else { return nil } }
        var out: CMFormatDescription?; let raw = sets.map { [UInt8]($0) }, keep = raw.map { r in let p = UnsafeMutablePointer<UInt8>.allocate(capacity: max(1, r.count)); p.initialize(from: r, count: r.count); return UnsafePointer(p) }; defer { keep.forEach { $0.deallocate() } }
        if hevc { CMVideoFormatDescriptionCreateFromHEVCParameterSets(allocator: nil, parameterSetCount: raw.count, parameterSetPointers: keep, parameterSetSizes: raw.map(\.count), nalUnitHeaderLength: Int32(size), extensions: nil, formatDescriptionOut: &out) }
        else { CMVideoFormatDescriptionCreateFromH264ParameterSets(allocator: nil, parameterSetCount: raw.count, parameterSetPointers: keep, parameterSetSizes: raw.map(\.count), nalUnitHeaderLength: Int32(size), formatDescriptionOut: &out) }
        return out
    }
    private func picture(_ d: Data) {
        guard let us = number(d, 0, 8), let flags = number(d, 8, 1), let decoder, let format, d.count > 9 else { return }
        if flags & 1 == 1 { clean = true }; guard clean else { return }        // after a hiccup, wait for the next complete picture
        // the phone has its own clock: the quickest delivery so far says how far apart the two are
        let p = Double(us) / 1e6; offset = min(offset, CACurrentMediaTime() - p); let t = p + offset - Self.lag
        let n = d.count - 9; var block: CMBlockBuffer?, s: CMSampleBuffer?, size = n, timing = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: CMTime(seconds: t, preferredTimescale: 1_000_000), decodeTimeStamp: .invalid)
        guard CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: n, blockAllocator: nil, customBlockSource: nil, offsetToData: 0, dataLength: n, flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block) == noErr, let block,
              d.withUnsafeBytes({ CMBlockBufferReplaceDataBytes(with: $0.baseAddress! + 9, blockBuffer: block, offsetIntoDestination: 0, dataLength: n) }) == noErr,
              CMSampleBufferCreateReady(allocator: nil, dataBuffer: block, formatDescription: format, sampleCount: 1, sampleTimingEntryCount: 1, sampleTimingArray: &timing, sampleSizeEntryCount: 1, sampleSizeArray: &size, sampleBufferOut: &s) == noErr, let s else { return }
        let r = VTDecompressionSessionDecodeFrame(decoder, sampleBuffer: s, flags: [], infoFlagsOut: nil) { [self] e, _, b, when, _ in
            guard e == noErr, let b else { clean = false; return }
            if when.seconds > last + 0.001 { last = when.seconds; frame(b, when) }                      // a recording only takes pictures in order
        }
        if r != noErr { clean = false }
    }

    // MARK: the cable
    private func dial() -> Int32? {
        let s = socket(AF_UNIX, SOCK_STREAM, 0); guard s >= 0 else { return nil }; var on: Int32 = 1; setsockopt(s, SOL_SOCKET, SO_NOSIGPIPE, &on, 4)
        var a = sockaddr_un(); a.sun_family = sa_family_t(AF_UNIX); withUnsafeMutableBytes(of: &a.sun_path) { $0.copyBytes(from: mux.utf8.prefix($0.count - 1)) }
        let r = withUnsafePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(s, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) } }
        if r != 0 { close(s); return nil }; return s
    }
    private func ask(_ s: Int32, _ q: [String: Any]) -> [String: Any]? {
        guard let body = try? PropertyListSerialization.data(fromPropertyList: q.merging(["ProgName": "reelcam", "ClientVersionString": "reelcam", "kLibUSBMuxVersion": 3]) { $1 }, format: .xml, options: 0) else { return nil }
        var head = Data(); for v in [UInt32(16 + body.count), 1, 8, 1] { withUnsafeBytes(of: v.littleEndian) { head.append(contentsOf: $0) } }
        guard send(s, head + body), let h = read(s, 16) else { return nil }
        let n = (0..<4).reduce(0) { $0 | Int(h[$1]) << (8 * $1) } - 16; guard n > 0, n < 4 << 20, let d = read(s, n) else { return nil }
        return (try? PropertyListSerialization.propertyList(from: d, format: nil)) as? [String: Any]
    }
    private func send(_ s: Int32, _ d: Data) -> Bool { d.withUnsafeBytes { p in var at = 0; while at < d.count { let n = write(s, p.baseAddress! + at, d.count - at); if n <= 0 { return false }; at += n }; return true } }
    private func read(_ s: Int32, _ n: Int) -> Data? { var d = Data(count: n), at = 0; return d.withUnsafeMutableBytes { p in while at < n { let k = recv(s, p.baseAddress! + at, n - at, 0); if k <= 0 { return false }; at += k }; return true } ? d : nil }

    /// Opens Moblin on the phone with everything set except Portrait, which its link format has no word for.
    static let link: String = { let set = #"{"streams":[{"name":"ReelCam","url":"mobcam://localhost:7790","selected":true,"video":{"resolution":"3840x2160","fps":30,"bitrate":50000000,"codec":"H.265/HEVC","bFrames":false,"maxKeyFrameInterval":1},"audio":{"codec":"AAC","bitrate":128000}}]}"#
        return "moblin://?" + set.addingPercentEncoding(withAllowedCharacters: .alphanumerics)! }()
    static let code: CGImage? = { let f = CIFilter.qrCodeGenerator(); f.message = Data(link.utf8); f.correctionLevel = "L"; return f.outputImage.flatMap { CIContext().createCGImage($0, from: $0.extent) } }()
}
/// A whole number from a message, biggest part first, or nothing if the message is too short.
private func number(_ d: Data, _ at: Int, _ n: Int) -> Int? { guard at >= 0, d.count >= at + n else { return nil }; return d[(d.startIndex + at)..<(d.startIndex + at + n)].reduce(0) { $0 << 8 | Int($1) } }
