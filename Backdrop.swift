// Copyright 2026 Amit Prasad. Licensed under the Apache License 2.0: see LICENSE and NOTICE.
// Studio backdrops: plain paper walls in a few shades, drawn at the exact size of the recording, and the cut-out that puts you in front of them.
import AVFoundation
import CoreImage.CIFilterBuiltins
import Vision

enum Shade: String, CaseIterable, Identifiable { case white = "White", pearl = "Light grey", stone = "Stone", sand = "Sand", sage = "Sage", slate = "Slate blue", charcoal = "Charcoal", black = "Black"
    var id: String { rawValue }
    var rgb: (Double, Double, Double) { switch self { case .white: (240, 239, 236); case .pearl: (200, 201, 203); case .stone: (178, 170, 160); case .sand: (212, 193, 167); case .sage: (160, 168, 153); case .slate: (119, 131, 146); case .charcoal: (76, 79, 84); case .black: (36, 37, 40) } }

    /// A real paper wall is never one flat colour: one soft light behind you, darker towards the corners and the floor, a little uneven, fine grain (which also stops banding).
    func draw(_ w: Int, _ h: Int) -> CIImage {
        let lin = { (v: Double) in pow(v / 255, 2.2) }, c = (lin(rgb.0), lin(rgb.1), lin(rgb.2)), fall = self == .white ? 0.30 : self == .pearl ? 0.42 : 0.58
        var seed: UInt64 = 7; func rnd() -> Double { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Double(seed >> 40) / Double(1 << 24) }
        let gw = 8, gh = 14, grid = (0..<(gw * gh)).map { _ in rnd() - 0.5 }                  // slow, barely visible unevenness
        func uneven(_ x: Double, _ y: Double) -> Double { let fx = x * Double(gw - 2), fy = y * Double(gh - 2), i = Int(fx), j = Int(fy); let s = { (t: Double) in t * t * (3 - 2 * t) }; let u = s(fx - Double(i)), v = s(fy - Double(j))
            return (grid[j * gw + i] * (1 - u) + grid[j * gw + i + 1] * u) * (1 - v) + (grid[(j + 1) * gw + i] * (1 - u) + grid[(j + 1) * gw + i + 1] * u) * v }
        var px = [Float](repeating: 1, count: w * h * 4)
        for y in 0..<h { for x in 0..<w {
            let nx = Double(x) / Double(w), ny = Double(y) / Double(h), dx = (nx - 0.46) / 0.75, dy = (ny - 0.36) / 0.62
            let glow = exp(-(dx * dx + dy * dy) * 1.15), l = (1 - fall + fall * glow) * (1 + uneven(nx, ny) * 0.035) * (1 + (rnd() + rnd() - 1) * 0.022), i = (y * w + x) * 4
            px[i] = Float(c.0 * l); px[i + 1] = Float(c.1 * l); px[i + 2] = Float(c.2 * l) } }
        return CIImage(bitmapData: px.withUnsafeBytes { Data($0) }, bytesPerRow: w * 16, size: CGSize(width: w, height: h), format: .RGBAf, colorSpace: CGColorSpace(name: CGColorSpace.linearSRGB)!)
    }
}

final class Cutout {
    private let req = VNGeneratePersonSegmentationRequest(), seq = VNSequenceRequestHandler(); private var wall: CIImage?, shade: Shade?, view: CVPixelBuffer?, before: [Float] = [], seen: [Float] = [], now: [Float] = []
    init() { req.qualityLevel = .balanced;   // .accurate takes 50 ms a frame, too slow for 30 a second, and left a light line around hair
         req.outputPixelFormat = kCVPixelFormatType_OneComponent8 }

    /// The person as a black and white picture, sharpened along the real edges of the photo. person: already cropped and scaled to the finished frame.
    /// Vision's outline is only 384x512 whatever it is given, so it gets just the part that is shown: zoomed in, that is far more detail on you.
    func mask(_ person: CIImage, _ frame: CGRect, _ ci: CIContext) -> CIImage? {
        if view == nil { CVPixelBufferCreate(nil, 576, 1024, kCVPixelFormatType_32BGRA, [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &view) }
        guard let view else { return nil }
        ci.render(person.transformed(by: .init(scaleX: 576 / frame.width, y: 1024 / frame.height)), to: view, bounds: CGRect(x: 0, y: 0, width: 576, height: 1024), colorSpace: Processor.rec709)
        guard (try? seq.perform([req], on: view)) != nil, let m = req.results?.first?.pixelBuffer else { return nil }
        steady(m, view)
        let small = CIImage(cvPixelBuffer: m, options: [.colorSpace: NSNull()])
        let big = small.clampedToExtent().samplingLinear().transformed(by: .init(scaleX: frame.width / small.extent.width, y: frame.height / small.extent.height)).cropped(to: frame)
        let g = CIFilter(name: "CIGuidedFilter", parameters: ["inputImage": big, "inputGuideImage": person.cropped(to: frame), "inputRadius": 8, "inputEpsilon": 0.0008])
        return (g?.outputImage ?? big).cropped(to: frame).clampedToExtent()
    }
    /// Vision changes its mind about things near you, like the table you sit at, many times a second. So the outline only moves where the photo itself changed.
    /// Where nothing moves, "this is you" is taken over gradually and let go very slowly. Measured on 43 seconds at a table: it switched 222 times before, 3 times now.
    func steady(_ m: CVPixelBuffer, _ photo: CVPixelBuffer) {
        CVPixelBufferLockBaseAddress(m, []); CVPixelBufferLockBaseAddress(photo, .readOnly); defer { CVPixelBufferUnlockBaseAddress(m, []); CVPixelBufferUnlockBaseAddress(photo, .readOnly) }
        let w = CVPixelBufferGetWidth(m), h = CVPixelBufferGetHeight(m), row = CVPixelBufferGetBytesPerRow(m), p = CVPixelBufferGetBaseAddress(m)!.assumingMemoryBound(to: UInt8.self), n = w * h, fresh = before.count != n
        let pw = CVPixelBufferGetWidth(photo), ph = CVPixelBufferGetHeight(photo), pr = CVPixelBufferGetBytesPerRow(photo), c = CVPixelBufferGetBaseAddress(photo)!.assumingMemoryBound(to: UInt8.self)
        if fresh { before = [Float](repeating: 0, count: n); seen = before; now = before }
        let col: [Int] = (0..<w).map { $0 * pw / w * 4 + 1 }                    // the green part stands in for brightness
        for y in 0..<h { let r = c + y * ph / h * pr, v = y * w; for x in 0..<w { now[v + x] = Float(r[col[x]]) } }
        before.withUnsafeMutableBufferPointer { b in seen.withUnsafeMutableBufferPointer { s in now.withUnsafeBufferPointer { g in
            for y in 0..<h { Self.line(y, w, h, p + y * row, b.baseAddress!, s.baseAddress!, g.baseAddress!, fresh) } } } }
    }
    private static func line(_ y: Int, _ w: Int, _ h: Int, _ p: UnsafeMutablePointer<UInt8>, _ b: UnsafeMutablePointer<Float>, _ s: UnsafeMutablePointer<Float>, _ g: UnsafePointer<Float>, _ fresh: Bool) {
        let up = g + max(0, y - 1) * w, mid = g + y * w, low = g + min(h - 1, y + 1) * w
        for x in 0..<w {
            let l = max(0, x - 1), e = min(w - 1, x + 1), i = y * w + x, want = Float(p[x])
            let top: Float = up[l] + up[x] + up[e], centre: Float = mid[l] + mid[x] + mid[e], bottom: Float = low[l] + low[x] + low[e]
            let light: Float = (top + centre + bottom) / 9                      // nine together, so camera grain is not taken for movement
            if fresh { b[i] = want; s[i] = light; continue }
            let moved: Float = min(1, max(0, (abs(light - s[i]) - 3) / 7)), gap: Float = want - b[i], slow: Float = gap > 0 ? 0.12 : 0.003, quick: Float = min(1, 0.3 + abs(gap) / 160)
            s[i] += (light - s[i]) * 0.5; b[i] += gap * (slow + (quick - slow) * moved); p[x] = UInt8(min(255, max(0, b[i] + 0.5)))
        }
    }
    private func levels(_ m: CIImage, _ lo: Double, _ hi: Double) -> CIImage { let k = CIFilter.colorMatrix(), s = 1 / (hi - lo); k.inputImage = m; k.rVector = .init(x: s, y: 0, z: 0, w: 0); k.gVector = k.rVector; k.bVector = k.rVector; k.aVector = .init(x: 0, y: 0, z: 0, w: 0); k.biasVector = .init(x: -lo * s, y: -lo * s, z: -lo * s, w: 1)
        let c = CIFilter.colorClamp(); c.inputImage = k.outputImage; return c.outputImage! }
    private func blend(_ top: CIImage, _ under: CIImage, _ m: CIImage) -> CIImage { let k = CIFilter.blendWithMask(); k.inputImage = top; k.backgroundImage = under; k.maskImage = m; return k.outputImage! }

    /// Person and mask already cropped and scaled to the finished frame. blur: 0 to 1, how strong Portrait and Blur are.
    func place(_ person: CIImage, _ m: CIImage, on backdrop: String, blur: Double, _ frame: CGRect) -> CIImage {
        let behind: CIImage
        if let s = Shade(rawValue: backdrop) { if shade != s { wall = s.draw(Int(frame.width), Int(frame.height)); shade = s }; behind = wall! }
        else {   // your own room. You are taken out first, so you do not smear into it. Worked out at a quarter of the size: a blur has no fine detail to lose
            let faint = CIFilter.colorMatrix(); faint.inputImage = person; faint.aVector = .init(x: 0, y: 0, z: 0, w: 0.02)      // a trace of the picture stays, for places with no room nearby to fill from (they were black)
            let small = CGAffineTransform(scaleX: 0.25, y: 0.25), room = blend(faint.outputImage!, person, levels(m, 0, 0.15)).cropped(to: frame.insetBy(dx: -240, dy: -240)).transformed(by: small), far: CIImage
            if backdrop == "Portrait" { let lens = CIFilter.bokehBlur(); lens.inputImage = room; lens.radius = Float(1.5 + 7 * blur); lens.ringSize = 0.1; lens.ringAmount = 0; lens.softness = 1; far = lens.outputImage! }   // like a camera lens: lights turn into soft discs
            else { let fog = CIFilter.gaussianBlur(); fog.inputImage = room; fog.radius = Float(8 + 24 * blur); far = fog.outputImage! }                                                                                  // hides the room
            let full = CIFilter.colorMatrix(); full.inputImage = far.samplingLinear().transformed(by: small.inverted()); full.aVector = .init(x: 0, y: 0, z: 0, w: 0); full.biasVector = .init(x: 0, y: 0, z: 0, w: 1); behind = full.outputImage!
            return blend(person, behind, levels(m, 0.2, 0.8)).cropped(to: frame) }   // same room, same colours: your real edges fit in as they are
        // the old room shows through at the edges of hair and shoulders: replace that thin rim with your own colour from just inside
        let inner = CIFilter.gaussianBlur(); inner.inputImage = m; inner.radius = 5; let deep = inner.outputImage!
        let inside = blend(person, CIImage(color: .clear), levels(deep, 0.97, 1)).cropped(to: frame)
        let soft = CIFilter.gaussianBlur(); soft.inputImage = inside; soft.radius = 14
        let solid = CIFilter.colorMatrix(); solid.inputImage = soft.outputImage; solid.aVector = .init(x: 0, y: 0, z: 0, w: 6)          // on thin parts, like a finger, there is no inside to copy from: they stay as they are
        let clamp = CIFilter.colorClamp(); clamp.inputImage = solid.outputImage
        let clean = blend(person, clamp.outputImage!.composited(over: person), levels(m, 0.6, 0.95))
        return blend(clean, behind, levels(m, 0.4, 0.95)).cropped(to: frame)
    }
}
