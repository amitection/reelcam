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
    private let req = VNGeneratePersonSegmentationRequest(), seq = VNSequenceRequestHandler(); private var wall: CIImage?, shade: Shade?
    init() { req.qualityLevel = .balanced;   // .accurate takes 50 ms a frame, too slow for 30 a second, and left a light line around hair
         req.outputPixelFormat = kCVPixelFormatType_OneComponent8 }

    /// The person as a black and white picture, sharpened along the real edges of the photo.
    func mask(_ b: CVPixelBuffer) -> CIImage? {
        guard (try? seq.perform([req], on: b)) != nil, let m = req.results?.first?.pixelBuffer else { return nil }
        let src = CIImage(cvPixelBuffer: b), small = CIImage(cvPixelBuffer: m, options: [.colorSpace: NSNull()])
        let big = small.clampedToExtent().samplingLinear().transformed(by: .init(scaleX: src.extent.width / small.extent.width, y: src.extent.height / small.extent.height)).cropped(to: src.extent)
        let g = CIFilter(name: "CIGuidedFilter", parameters: ["inputImage": big, "inputGuideImage": src, "inputRadius": src.extent.height / 180, "inputEpsilon": 0.0008])
        return (g?.outputImage ?? big).cropped(to: src.extent).clampedToExtent()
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
            let full = CIFilter.colorMatrix(); full.inputImage = far.samplingLinear().transformed(by: small.inverted()); full.aVector = .init(x: 0, y: 0, z: 0, w: 0); full.biasVector = .init(x: 0, y: 0, z: 0, w: 1); behind = full.outputImage! }
        // the old room shows through at the edges of hair and shoulders: replace that thin rim with your own colour from just inside
        let inner = CIFilter.gaussianBlur(); inner.inputImage = m; inner.radius = 10; let deep = inner.outputImage!
        let inside = blend(person, CIImage(color: .clear), levels(deep, 0.97, 1)).cropped(to: frame)
        let soft = CIFilter.gaussianBlur(); soft.inputImage = inside; soft.radius = 14
        let solid = CIFilter.colorMatrix(); solid.inputImage = soft.outputImage; solid.aVector = .init(x: 0, y: 0, z: 0, w: 0); solid.biasVector = .init(x: 0, y: 0, z: 0, w: 1)
        let clean = blend(person, solid.outputImage!, levels(deep, 0.9, 1))
        return blend(clean, behind, levels(m, 0.5, 0.97)).cropped(to: frame)
    }
}
