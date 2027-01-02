import CoreImage
import Foundation

/// LumiStudio Film Engine 1.0 + 2.0 merged, integrated into JachinCamera.
/// 1.0 supplies the negative->print density pipeline; 2.0 supplies per-recipe
/// shadow/highlight tint, fade and halation-tint refinement parameters
/// (shadow lift scaled down: the 2.0 cube LUTs lift black to 0.24-0.33,
/// which washes out on a phone display).
///
/// Pipeline (per channel, in linear light):
///   scene exposure -> negative dye density (H&D-style sigmoid curve)
///   -> transmitted print light  L = 10^(-D)
///   -> paper print stage        y = lift + (1-lift-shoulder) * (1 - (L/L0)^gamma)
/// Channel coupling models unwanted dye absorptions / color crossover.
/// The whole transform is baked into a 32^3 color cube LUT per profile and
/// applied with CIColorCubeWithColorSpace, so rendering stays GPU-fast.
///
/// Profile parameters are independent engineering calibrations guided by the
/// published character of each look (soft vs. hard contrast, warm vs. cool
/// balance, saturation). They are not manufacturer data or copied LUTs.
enum FilmEngine {

    struct Profile {
        /// Minimum density (film base + fog) per channel R/G/B.
        var dMin: (Double, Double, Double)
        /// Maximum additional density per channel; higher = harder contrast.
        var dMax: (Double, Double, Double)
        /// Exposure midpoint per channel; lower = brighter / warmer channel.
        var mid: (Double, Double, Double)
        /// Toe exponent of the negative characteristic curve.
        var toe: Double
        /// Paper gamma per channel.
        var paperGamma: (Double, Double, Double)
        /// Black lift (faded shadows) and highlight shoulder, 0...0.2.
        var lift: Double
        var shoulder: Double
        /// Post saturation multiplier.
        var saturation: Double
        /// 3x3 exposure coupling matrix (rows = dye channels C/M/Y).
        var coupling: [[Double]]
    }

    private static func coupling(_ off: Double) -> [[Double]] {
        [[1, off, off * 0.6],
         [off * 0.8, 1, off],
         [off * 0.5, off * 0.8, 1]]
    }

    /// Real, distinct parameters for every curated preset in FilmSettings.
    static let profiles: [String: Profile] = [
        // Fuji NC: soft contrast, gentle saturation, slight warm-green shadows.
        "fuji_nc": Profile(dMin: (0.10, 0.11, 0.13), dMax: (2.23, 2.31, 2.39),
                           mid: (1.65, 1.76, 1.98), toe: 1.15,
                           paperGamma: (0.90, 0.87, 0.84), lift: 0.020, shoulder: 0.030,
                           saturation: 0.88, coupling: coupling(0.05)),
        // Fuji CC: harder contrast, cooler, muted color, deeper blacks.
        "fuji_cc": Profile(dMin: (0.13, 0.12, 0.10), dMax: (2.89, 2.97, 3.05),
                           mid: (1.98, 1.92, 1.76), toe: 1.45,
                           paperGamma: (1.13, 1.16, 1.19), lift: 0.006, shoulder: 0.012,
                           saturation: 0.80, coupling: coupling(0.04)),
        // Hasselblad HNCS Natural: neutral balance, smooth transitions.
        "hasselblad_natural": Profile(dMin: (0.11, 0.11, 0.11), dMax: (2.56, 2.56, 2.56),
                                      mid: (1.82, 1.82, 1.82), toe: 1.30,
                                      paperGamma: (1.01, 1.01, 1.01), lift: 0.008, shoulder: 0.018,
                                      saturation: 1.00, coupling: coupling(0.02)),
        // Leica Natural: clear tonal separation, restrained warm color.
        "leica_natural": Profile(dMin: (0.12, 0.11, 0.10), dMax: (2.80, 2.77, 2.72),
                                 mid: (1.71, 1.82, 1.92), toe: 1.40,
                                 paperGamma: (1.10, 1.09, 1.07), lift: 0.004, shoulder: 0.010,
                                 saturation: 0.98, coupling: coupling(0.03)),
        // Leica Chrome: low saturation, documentary, cool shadows.
        "leica_chrome": Profile(dMin: (0.14, 0.13, 0.11), dMax: (2.97, 3.00, 3.05),
                                mid: (1.92, 1.87, 1.76), toe: 1.50,
                                paperGamma: (1.16, 1.17, 1.20), lift: 0.010, shoulder: 0.014,
                                saturation: 0.72, coupling: coupling(0.06)),
        // Lumix Cinelike D: flat, wide latitude, movie-like roll-off.
        "lumix_cinema": Profile(dMin: (0.09, 0.10, 0.12), dMax: (1.90, 1.95, 2.01),
                                mid: (1.87, 1.87, 1.98), toe: 1.00,
                                paperGamma: (0.75, 0.75, 0.72), lift: 0.035, shoulder: 0.045,
                                saturation: 0.82, coupling: coupling(0.04)),
        // Lumix Cinelike V: vivid movie contrast.
        "lumix_cinelike_v": Profile(dMin: (0.12, 0.11, 0.10), dMax: (3.05, 3.05, 3.00),
                                    mid: (1.76, 1.76, 1.82), toe: 1.50,
                                    paperGamma: (1.19, 1.19, 1.16), lift: 0.004, shoulder: 0.016,
                                    saturation: 0.96, coupling: coupling(0.03)),
        // Ricoh Positive Film: punchy, transparent, strong contrast.
        "ricoh_positive": Profile(dMin: (0.11, 0.10, 0.12), dMax: (3.13, 3.10, 3.05),
                                  mid: (1.59, 1.71, 1.87), toe: 1.55,
                                  paperGamma: (1.23, 1.22, 1.19), lift: 0.003, shoulder: 0.010,
                                  saturation: 1.10, coupling: coupling(0.03)),
        // Ricoh Negative Film: warm, soft, lifted faded shadows.
        "ricoh_negative": Profile(dMin: (0.09, 0.11, 0.15), dMax: (2.15, 2.23, 2.34),
                                  mid: (1.49, 1.71, 2.09), toe: 1.10,
                                  paperGamma: (0.87, 0.84, 0.78), lift: 0.045, shoulder: 0.035,
                                  saturation: 0.88, coupling: coupling(0.07)),
    ]


    /// Film Engine 2.0 refinement parameters (shadow/highlight tint, fade,
    /// halation tint), keyed by the same preset IDs. Leica Chrome and
    /// Cinelike V have no 2.0 counterpart; theirs are derived from the
    /// Leica / Panasonic entries in the same spirit.
    struct Refinement {
        var shadowTint: (Double, Double, Double)
        var highlightTint: (Double, Double, Double)
        var fade: Double
        var halation: Double
    }

    static let refinements: [String: Refinement] = [
        "fuji_nc": Refinement(shadowTint: (0.965, 1.012, 1.025), highlightTint: (1.025, 1.012, 0.982), fade: 0.018, halation: 0.012),
        "fuji_cc": Refinement(shadowTint: (0.925, 1.018, 1.075), highlightTint: (1.045, 1.012, 0.955), fade: 0.006, halation: 0.009),
        "ricoh_positive": Refinement(shadowTint: (0.975, 1.012, 0.985), highlightTint: (1.025, 1.018, 1.000), fade: 0.000, halation: 0.006),
        "ricoh_negative": Refinement(shadowTint: (1.018, 0.995, 0.965), highlightTint: (1.035, 1.012, 0.975), fade: 0.035, halation: 0.020),
        "hasselblad_natural": Refinement(shadowTint: (0.985, 1.008, 1.012), highlightTint: (1.018, 1.012, 1.000), fade: 0.008, halation: 0.004),
        "leica_natural": Refinement(shadowTint: (0.985, 0.995, 1.018), highlightTint: (1.035, 1.012, 0.985), fade: 0.004, halation: 0.008),
        "leica_chrome": Refinement(shadowTint: (0.970, 0.995, 1.030), highlightTint: (1.020, 1.008, 0.980), fade: 0.006, halation: 0.006),
        "lumix_cinema": Refinement(shadowTint: (0.990, 1.008, 1.018), highlightTint: (1.012, 1.008, 1.000), fade: 0.006, halation: 0.003),
        "lumix_cinelike_v": Refinement(shadowTint: (0.985, 1.005, 1.015), highlightTint: (1.020, 1.010, 0.995), fade: 0.003, halation: 0.005),
    ]

    static func supports(_ presetID: String) -> Bool { profiles[presetID] != nil }

    // MARK: - LUT generation

    private static let cubeSize = 32
    private static var cache: [String: Data] = [:]
    private static let cacheLock = NSLock()

    /// Creates a configured Core Image cube filter for the camera preview.
    /// The same cached LUT data is used by still-photo development.
    static func cubeFilter(for presetID: String) -> CIFilter? {
        guard let profile = profiles[presetID],
              let filter = CIFilter(name: "CIColorCubeWithColorSpace") else { return nil }
        filter.setValue(cubeSize, forKey: "inputCubeDimension")
        filter.setValue(lutData(for: presetID, profile: profile), forKey: "inputCubeData")
        if let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) {
            filter.setValue(colorSpace, forKey: "inputColorSpace")
        }
        return filter
    }

    static func apply(_ presetID: String, to input: CIImage) -> CIImage {
        guard let filter = cubeFilter(for: presetID) else { return input }
        filter.setValue(input, forKey: kCIInputImageKey)
        return filter.outputImage?.cropped(to: input.extent) ?? input
    }

    private static func lutData(for id: String, profile: Profile) -> Data {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        if let cached = cache[id] { return cached }

        let size = cubeSize
        var floats = [Float]()
        floats.reserveCapacity(size * size * size * 4)
        for blue in 0..<size {
            for green in 0..<size {
                for red in 0..<size {
                    let r = Double(red) / Double(size - 1)
                    let g = Double(green) / Double(size - 1)
                    let b = Double(blue) / Double(size - 1)
                    let out = render(r: r, g: g, b: b, profile: profile, refinement: refinements[id])
                    floats.append(Float(out.0))
                    floats.append(Float(out.1))
                    floats.append(Float(out.2))
                    floats.append(1)
                }
            }
        }
        let data = floats.withUnsafeBufferPointer { Data(buffer: $0) }
        cache[id] = data
        return data
    }

    private static func smoothstep(_ a: Double, _ b: Double, _ x: Double) -> Double {
        let t = min(1, max(0, (x - a) / (b - a)))
        return t * t * (3 - 2 * t)
    }

    /// One pixel through negative -> print. Input/output are sRGB-encoded;
    /// the density model runs in linear light.
    static func render(r: Double, g: Double, b: Double, profile p: Profile, refinement: Refinement? = nil) -> (Double, Double, Double) {
        let linear = [pow(max(0, r), 2.2), pow(max(0, g), 2.2), pow(max(0, b), 2.2)]
        let dMin = [p.dMin.0, p.dMin.1, p.dMin.2]
        let dMax = [p.dMax.0, p.dMax.1, p.dMax.2]
        let mid = [p.mid.0, p.mid.1, p.mid.2]
        let gamma = [p.paperGamma.0, p.paperGamma.1, p.paperGamma.2]

        var out = [0.0, 0.0, 0.0]
        for i in 0..<3 {
            let exposure = max(0, p.coupling[i][0] * linear[0]
                                  + p.coupling[i][1] * linear[1]
                                  + p.coupling[i][2] * linear[2])
            let density: Double
            if exposure <= 0 {
                density = dMin[i]
            } else {
                let x = pow(exposure, p.toe)
                let m = pow(mid[i], p.toe)
                density = dMin[i] + dMax[i] * x / (x + m)
            }
            let transmitted = pow(10, -density)
            let baseTransmitted = pow(10, -dMin[i])
            let printed = p.lift + (1 - p.lift - p.shoulder)
                * (1 - pow(transmitted / baseTransmitted, gamma[i]))
            out[i] = min(1, max(0, printed))
        }

        // Saturation in linear light around Rec.709 luma.
        let luma = 0.2126 * out[0] + 0.7152 * out[1] + 0.0722 * out[2]
        for i in 0..<3 {
            out[i] = min(1, max(0, luma + (out[i] - luma) * p.saturation))
        }

        // Film Engine 2.0 refinement: shadow/highlight split tint, gentle
        // fade and a red-leaning halation tint on bright areas.
        if let refinement {
            let lum = min(1, max(0, 0.2126 * out[0] + 0.7152 * out[1] + 0.0722 * out[2]))
            let high = smoothstep(0.38, 0.98, lum)
            let shadow = [refinement.shadowTint.0, refinement.shadowTint.1, refinement.shadowTint.2]
            let highlight = [refinement.highlightTint.0, refinement.highlightTint.1, refinement.highlightTint.2]
            for i in 0..<3 {
                out[i] *= shadow[i] + (highlight[i] - shadow[i]) * high
            }
            out[0] += refinement.fade * 0.030
            out[1] += refinement.fade * 0.026
            out[2] += refinement.fade * 0.021
            let bloom = smoothstep(0.72, 1.0, lum) * refinement.halation
            out[0] += bloom
            out[1] += bloom * 0.22
            out[2] += bloom * 0.08
            for i in 0..<3 { out[i] = min(1, max(0, out[i])) }
        }
        return (pow(out[0], 1 / 2.2), pow(out[1], 1 / 2.2), pow(out[2], 1 / 2.2))
    }
}
