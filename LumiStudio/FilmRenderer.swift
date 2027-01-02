import CoreImage
import CoreImage.CIFilterBuiltins
import ImageIO
import UniformTypeIdentifiers
import UIKit

/// Original, adjustable color recipes inspired by broad photographic rendering traits.
/// These are not manufacturer LUTs or proprietary Silverphase assets.
struct FilmRenderer {
    private let context = CIContext(options: [.useSoftwareRenderer: false])

    func render(_ image: UIImage, settings: FilmSettings) -> UIImage? {
        guard var output = makeInput(image) else { return nil }
        let original = output
        output = applyPreset(settings.presetID, to: output)
        // Filter intensity: blend the filtered result over the retained
        // original negative. 0 keeps the negative untouched.
        let intensity = min(1, max(0, settings.filterIntensity))
        if intensity < 1 {
            let alpha = CIFilter.colorMatrix()
            alpha.inputImage = output
            alpha.aVector = CIVector(x: 0, y: 0, z: 0, w: CGFloat(intensity))
            if let faded = alpha.outputImage {
                let blend = CIFilter.sourceOverCompositing()
                blend.inputImage = faded
                blend.backgroundImage = original
                output = blend.outputImage?.cropped(to: original.extent) ?? output
            }
        }

        let exposure = CIFilter.exposureAdjust()
        exposure.inputImage = output
        exposure.ev = Float(settings.exposure)
        output = exposure.outputImage ?? output

        let temperature = CIFilter.temperatureAndTint()
        temperature.inputImage = output
        temperature.neutral = CIVector(x: 6500 + settings.temperature * 18,
                                       y: settings.tint * 1.5)
        temperature.targetNeutral = CIVector(x: 6500, y: 0)
        output = temperature.outputImage ?? output

        let controls = CIFilter.colorControls()
        controls.inputImage = output
        controls.contrast = Float(1 + settings.contrast / 100)
        controls.saturation = Float(max(0, 1 + settings.saturation / 100))
        output = controls.outputImage ?? output

        if settings.vignette > 0 {
            let vignette = CIFilter.vignette()
            vignette.inputImage = output
            vignette.intensity = Float(settings.vignette * 1.8)
            vignette.radius = Float(max(output.extent.width, output.extent.height) * 0.72)
            output = vignette.outputImage ?? output
        }

        if settings.softFocus > 0 {
            let bloom = CIFilter.bloom()
            bloom.inputImage = output
            bloom.intensity = Float(settings.softFocus * 0.8)
            bloom.radius = Float(4 + settings.softFocus * 18)
            output = bloom.outputImage ?? output
        }

        if settings.grainAmount > 0 {
            let rawNoise = CIFilter.randomGenerator().outputImage?.cropped(to: output.extent)
            let pixelated = CIFilter.pixellate()
            pixelated.inputImage = rawNoise
            pixelated.scale = Float(1 + settings.grainSize * 4)
            if let noise = pixelated.outputImage?.cropped(to: output.extent) {
                let monochrome = CIFilter.colorControls()
                monochrome.inputImage = noise
                monochrome.saturation = 0
                monochrome.contrast = 1.6
                if let noiseImage = monochrome.outputImage {
                    let alpha = CIFilter.colorMatrix()
                    alpha.inputImage = noiseImage
                    alpha.aVector = CIVector(x: 0, y: 0, z: 0, w: settings.grainAmount * 0.16)
                    alpha.rVector = CIVector(x: 0.65, y: 0, z: 0, w: 0)
                    alpha.gVector = CIVector(x: 0, y: 0.65, z: 0, w: 0)
                    alpha.bVector = CIVector(x: 0, y: 0, z: 0.65, w: 0)
                    if let grain = alpha.outputImage {
                        let blend = CIFilter.softLightBlendMode()
                        blend.inputImage = grain
                        blend.backgroundImage = output
                        output = blend.outputImage?.cropped(to: output.extent) ?? output
                    }
                }
            }
        }

        guard let cgImage = context.createCGImage(output, from: output.extent) else { return nil }
        return UIImage(cgImage: cgImage, scale: image.scale, orientation: .up)
    }

    private struct Recipe {
        var contrast: Double = 1
        var saturation: Double = 1
        var warmth: Double = 0
        var tint: Double = 0
        var lift: Double = 0
        var red: Double = 0
        var green: Double = 0
        var blue: Double = 0
        var shadow: Double = 0
        var highlight: Double = 0
        var vibrance: Double = 0
        var curve: Double = 0
    }

    private func applyPreset(_ id: String, to input: CIImage) -> CIImage {
        // Curated presets run through the Film Engine negative->print pipeline
        // (baked 32^3 LUT). Legacy IDs below keep their Core Image recipes so
        // older photo records still render.
        if FilmEngine.supports(id) {
            return FilmEngine.apply(id, to: input)
        }
        let recipe: Recipe
        switch id {
        case "warm": recipe = Recipe(contrast: 1.04, saturation: 1.02, warmth: 280, tint: 4, lift: 0.02, red: 0.02, blue: -0.01, highlight: 0.04)
        case "fade": recipe = Recipe(contrast: 0.84, saturation: 0.78, warmth: 120, tint: 2, lift: 0.10, red: 0.02, green: 0.01, blue: 0.02, shadow: 0.12, highlight: 0.08)
        case "mono", "leica_mono", "ricoh_mono", "fuji_acros", "fuji_mono", "fuji_acros_ye", "fuji_acros_r", "fuji_acros_g", "fuji_mono_ye", "fuji_mono_r", "fuji_mono_g", "lumix_lmono":
            recipe = Recipe(contrast: id.contains("acros") ? 1.12 : 1.16, saturation: 0, curve: 0.12)
        case "cinematic", "lumix_cinema": recipe = Recipe(contrast: 1.08, saturation: 0.82, warmth: -80, tint: -3, lift: 0.035, blue: 0.02, shadow: 0.18, highlight: 0.16, curve: -0.04)
        case "lumix_cinelike_v": recipe = Recipe(contrast: 1.18, saturation: 0.94, warmth: -20, lift: 0.015, shadow: 0.04, highlight: 0.12, curve: 0.10)
        case "cool", "night_cool": recipe = Recipe(contrast: 1.06, saturation: 0.92, warmth: -360, tint: -4, lift: 0.02, blue: 0.03, shadow: 0.05, curve: 0.06)
        case "vintage", "ricoh_retro": recipe = Recipe(contrast: 0.90, saturation: 0.72, warmth: 420, tint: 8, lift: 0.09, red: 0.035, blue: -0.02, shadow: 0.16, highlight: 0.12, curve: -0.08)
        case "vivid", "lumix_vivid": recipe = Recipe(contrast: 1.10, saturation: 1.22, warmth: 35, red: 0.006, green: 0.006, vibrance: 0.18, curve: 0.06)

        // Fujifilm modes: independent approximations guided by public descriptions of tone and color.
        case "fuji_fujicolor": recipe = Recipe(contrast: 1.08, saturation: 0.78, warmth: 35, tint: 1, lift: 0.012, shadow: 0.06, curve: 0.08)
        case "fuji_provia": recipe = Recipe(contrast: 1.02, saturation: 1.02, curve: 0.015)
        case "fuji_velvia", "fuji_vivid": recipe = Recipe(contrast: 1.16, saturation: 1.34, highlight: 0.04, vibrance: 0.32, curve: 0.12)
        case "fuji_astia", "fuji_mellow": recipe = Recipe(contrast: 0.94, saturation: 1.04, warmth: 55, tint: 2, shadow: 0.16, highlight: 0.18, curve: -0.06)
        case "fuji_classic_chrome": recipe = Recipe(contrast: 1.12, saturation: 0.76, warmth: -65, tint: -3, lift: 0.012, red: 0.006, blue: 0.018, shadow: 0.04, curve: 0.10)
        case "fuji_reala_ace": recipe = Recipe(contrast: 1.10, saturation: 0.98, warmth: 8, shadow: 0.025, highlight: 0.02, curve: 0.08)
        case "fuji_pro_neg_hi": recipe = Recipe(contrast: 1.12, saturation: 0.92, warmth: 70, tint: 2, shadow: 0.10, highlight: 0.12, curve: 0.10)
        case "fuji_pro_neg_std": recipe = Recipe(contrast: 0.91, saturation: 0.84, warmth: 90, tint: 4, lift: 0.015, shadow: 0.20, highlight: 0.22, curve: -0.10)
        case "fuji_classic_negative": recipe = Recipe(contrast: 1.18, saturation: 0.86, warmth: 160, tint: 5, red: 0.018, green: 0.006, blue: -0.012, shadow: 0.02, curve: 0.16)
        case "fuji_nostalgic_negative": recipe = Recipe(contrast: 0.94, saturation: 0.98, warmth: 310, tint: 7, lift: 0.018, red: 0.025, blue: -0.018, shadow: 0.18, highlight: 0.20, curve: -0.06)
        case "fuji_eterna": recipe = Recipe(contrast: 0.86, saturation: 0.72, warmth: 35, tint: 1, lift: 0.025, shadow: 0.22, highlight: 0.20, curve: -0.12)
        case "fuji_eterna_bleach": recipe = Recipe(contrast: 1.28, saturation: 0.48, warmth: -25, tint: -2, shadow: -0.04, highlight: 0.08, curve: 0.20)
        case "fuji_forte_chrome": recipe = Recipe(contrast: 1.14, saturation: 0.90, warmth: 25, tint: 1, red: 0.01, green: 0.004, blue: 0.008, curve: 0.12)
        case "fuji_nc": recipe = Recipe(contrast: 0.96, saturation: 0.88, warmth: 75, tint: 2, lift: 0.025, red: 0.005, green: 0.01, shadow: 0.12, highlight: 0.14, curve: -0.04)
        case "fuji_cc": recipe = Recipe(contrast: 1.10, saturation: 0.80, warmth: -55, tint: -4, lift: 0.025, blue: 0.016, shadow: 0.06, curve: 0.10)

        // Hasselblad-inspired HNCS looks: neutral balance, controlled saturation and smooth transitions.
        case "hasselblad_natural": recipe = Recipe(contrast: 1.02, saturation: 1.00, warmth: 12, shadow: 0.04, highlight: 0.05, curve: 0.025)
        case "hasselblad_portrait": recipe = Recipe(contrast: 0.96, saturation: 0.94, warmth: 115, tint: 3, red: 0.012, shadow: 0.14, highlight: 0.18, curve: -0.05)
        case "hasselblad_landscape": recipe = Recipe(contrast: 1.08, saturation: 1.08, warmth: -12, green: 0.004, blue: 0.008, vibrance: 0.12, curve: 0.08)
        case "hasselblad_vivid": recipe = Recipe(contrast: 1.08, saturation: 1.16, vibrance: 0.20, curve: 0.06)

        // Leica-inspired looks: clear tonal separation and restrained color styling.
        case "leica_natural": recipe = Recipe(contrast: 1.08, saturation: 0.98, warmth: 45, tint: 1, red: 0.008, curve: 0.08)
        case "leica_vivid": recipe = Recipe(contrast: 1.14, saturation: 1.14, warmth: 20, vibrance: 0.16, curve: 0.12)
        case "leica_chrome": recipe = Recipe(contrast: 1.10, saturation: 0.72, warmth: -20, lift: 0.012, shadow: 0.04, curve: 0.10)

        // Panasonic Lumix-inspired photo styles.
        case "lumix_natural": recipe = Recipe(contrast: 1.00, saturation: 0.98, warmth: 10, shadow: 0.04, highlight: 0.06)
        case "lumix_standard": recipe = Recipe(contrast: 1.06, saturation: 1.04, curve: 0.04)

        // Ricoh GR-inspired color modes.
        case "ricoh_positive": recipe = Recipe(contrast: 1.18, saturation: 1.18, warmth: 70, tint: 2, red: 0.012, blue: -0.008, vibrance: 0.12, curve: 0.12)
        case "ricoh_negative": recipe = Recipe(contrast: 0.90, saturation: 0.88, warmth: 250, tint: 6, lift: 0.07, red: 0.02, blue: -0.012, shadow: 0.18, highlight: 0.14, curve: -0.08)
        case "ricoh_bleach": recipe = Recipe(contrast: 1.26, saturation: 0.48, warmth: -25, tint: -2, curve: 0.18)

        case "teal_orange": recipe = Recipe(contrast: 1.14, saturation: 1.06, warmth: 65, tint: -7, red: 0.016, green: -0.004, blue: 0.018, curve: 0.10)
        case "pastel": recipe = Recipe(contrast: 0.88, saturation: 0.78, warmth: 135, tint: 4, lift: 0.075, shadow: 0.18, highlight: 0.18, curve: -0.10)
        case "golden_hour": recipe = Recipe(contrast: 1.04, saturation: 1.06, warmth: 500, tint: 6, red: 0.03, blue: -0.018, highlight: 0.08)
        default: recipe = Recipe()
        }

        var output = input
        let monochromeIDs: Set<String> = ["mono", "leica_mono", "ricoh_mono", "fuji_acros", "fuji_mono", "fuji_acros_ye", "fuji_acros_r", "fuji_acros_g", "fuji_mono_ye", "fuji_mono_r", "fuji_mono_g", "lumix_lmono"]
        if monochromeIDs.contains(id) {
            let weights: (CGFloat, CGFloat, CGFloat)
            if id.hasSuffix("_ye") { weights = (0.42, 0.52, 0.06) }
            else if id.hasSuffix("_r") { weights = (0.65, 0.25, 0.10) }
            else if id.hasSuffix("_g") { weights = (0.30, 0.59, 0.11) }
            else { weights = (0.2126, 0.7152, 0.0722) }
            let mono = CIFilter.colorMatrix()
            mono.inputImage = output
            let luminance = CIVector(x: weights.0, y: weights.1, z: weights.2, w: 0)
            mono.rVector = luminance
            mono.gVector = luminance
            mono.bVector = luminance
            output = mono.outputImage ?? output
        } else if id == "fuji_sepia" {
            let sepia = CIFilter.sepiaTone()
            sepia.inputImage = output
            sepia.intensity = 0.88
            output = sepia.outputImage ?? output
        }

        let controls = CIFilter.colorControls()
        controls.inputImage = output
        controls.contrast = Float(recipe.contrast)
        controls.saturation = Float(recipe.saturation)
        output = controls.outputImage ?? output

        if recipe.vibrance != 0, let vibrance = CIFilter(name: "CIVibrance") {
            vibrance.setValue(output, forKey: kCIInputImageKey)
            vibrance.setValue(recipe.vibrance, forKey: "inputAmount")
            output = vibrance.outputImage ?? output
        }

        if recipe.shadow != 0 || recipe.highlight != 0, let tonal = CIFilter(name: "CIHighlightShadowAdjust") {
            tonal.setValue(output, forKey: kCIInputImageKey)
            tonal.setValue(recipe.shadow, forKey: "inputShadowAmount")
            tonal.setValue(recipe.highlight, forKey: "inputHighlightAmount")
            output = tonal.outputImage ?? output
        }

        if recipe.curve != 0, let toneCurve = CIFilter(name: "CIToneCurve") {
            toneCurve.setValue(output, forKey: kCIInputImageKey)
            let amount = recipe.curve
            toneCurve.setValue(CIVector(x: 0, y: max(0, amount * 0.10)), forKey: "inputPoint0")
            toneCurve.setValue(CIVector(x: 0.25, y: 0.25 - amount * 0.035), forKey: "inputPoint1")
            toneCurve.setValue(CIVector(x: 0.5, y: 0.5), forKey: "inputPoint2")
            toneCurve.setValue(CIVector(x: 0.75, y: 0.75 + amount * 0.035), forKey: "inputPoint3")
            toneCurve.setValue(CIVector(x: 1, y: min(1, 1 - amount * 0.10)), forKey: "inputPoint4")
            output = toneCurve.outputImage ?? output
        }

        if recipe.warmth != 0 || recipe.tint != 0 {
            let temp = CIFilter.temperatureAndTint()
            temp.inputImage = output
            temp.neutral = CIVector(x: 6500 + recipe.warmth, y: recipe.tint * 1.5)
            temp.targetNeutral = CIVector(x: 6500, y: 0)
            output = temp.outputImage ?? output
        }

        if recipe.lift != 0 || recipe.red != 0 || recipe.green != 0 || recipe.blue != 0 {
            let matrix = CIFilter.colorMatrix()
            matrix.inputImage = output
            matrix.biasVector = CIVector(x: recipe.lift + recipe.red,
                                         y: recipe.lift + recipe.green,
                                         z: recipe.lift + recipe.blue, w: 0)
            output = matrix.outputImage ?? output
        }
        return output
    }

    func jpegData(_ image: UIImage, quality: CGFloat = 0.94) -> Data? {
        image.jpegData(compressionQuality: quality)
    }

    func writeTIFF(_ image: UIImage, to url: URL) throws {
        guard let ciImage = makeInput(image), let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) else {
            throw FilmRenderError.cannotCreateImage
        }
        try context.writeTIFFRepresentation(of: ciImage, to: url, format: .RGBA8,
                                             colorSpace: colorSpace, options: [:])
    }

    private func makeInput(_ image: UIImage) -> CIImage? {
        if let cgImage = image.cgImage {
            return CIImage(cgImage: cgImage).oriented(image.imageOrientation.cgImagePropertyOrientation)
        }
        return CIImage(image: image)
    }
}

enum FilmRenderError: LocalizedError {
    case cannotCreateImage
    var errorDescription: String? { "无法生成可导出的图像。" }
}

private extension UIImage.Orientation {
    var cgImagePropertyOrientation: CGImagePropertyOrientation {
        switch self {
        case .up: .up
        case .down: .down
        case .left: .left
        case .right: .right
        case .upMirrored: .upMirrored
        case .downMirrored: .downMirrored
        case .leftMirrored: .leftMirrored
        case .rightMirrored: .rightMirrored
        @unknown default: .up
        }
    }
}
