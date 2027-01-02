import Foundation

struct FilmPreset: Identifiable, Hashable {
    let id: String
    let name: String
    let family: String
    let detail: String
    let isManufacturerMode: Bool

    init(id: String, name: String, family: String, detail: String = "", isManufacturerMode: Bool = false) {
        self.id = id
        self.name = name
        self.family = family
        self.detail = detail
        self.isManufacturerMode = isManufacturerMode
    }
}

struct FilmPresetGroup: Identifiable {
    let title: String
    let presets: [FilmPreset]
    var id: String { title }
}

struct FilmSettings: Codable, Equatable {
    var exposure: Double = 0
    var temperature: Double = 0
    var tint: Double = 0
    var contrast: Double = 0
    var saturation: Double = 0
    var grainAmount: Double = 0.18
    var grainSize: Double = 0.35
    var vignette: Double = 0.12
    var softFocus: Double = 0
    var presetID: String = "neutral"
    /// 0 = original negative only, 1 = full filter strength.
    var filterIntensity: Double = 1

    /// Each filter carries its own adjustable parameter defaults. Selecting
    /// a filter loads these into the sliders; the user can then tweak every
    /// value, and the tweaked set is stored with the photo.
    static func defaults(for presetID: String) -> FilmSettings {
        var s = FilmSettings()
        s.presetID = presetID
        switch presetID {
        case "fuji_nc":
            s.exposure = 0.1; s.temperature = 6; s.tint = 2; s.contrast = -4; s.saturation = -6
            s.grainAmount = 0.22; s.grainSize = 0.35; s.vignette = 0.10; s.softFocus = 0.05
        case "fuji_cc":
            s.exposure = 0; s.temperature = -8; s.tint = -3; s.contrast = 8; s.saturation = -10
            s.grainAmount = 0.18; s.grainSize = 0.32; s.vignette = 0.16; s.softFocus = 0
        case "hasselblad_natural":
            s.exposure = 0.05; s.temperature = 2; s.tint = 0; s.contrast = 2; s.saturation = 0
            s.grainAmount = 0.08; s.grainSize = 0.25; s.vignette = 0.06; s.softFocus = 0.02
        case "leica_natural":
            s.exposure = 0; s.temperature = 4; s.tint = 1; s.contrast = 6; s.saturation = -2
            s.grainAmount = 0.12; s.grainSize = 0.28; s.vignette = 0.12; s.softFocus = 0
        case "leica_chrome":
            s.exposure = -0.05; s.temperature = -4; s.tint = -2; s.contrast = 10; s.saturation = -18
            s.grainAmount = 0.20; s.grainSize = 0.34; s.vignette = 0.18; s.softFocus = 0
        case "lumix_cinema":
            s.exposure = 0.1; s.temperature = -3; s.tint = -2; s.contrast = -10; s.saturation = -12
            s.grainAmount = 0.15; s.grainSize = 0.40; s.vignette = 0.08; s.softFocus = 0.08
        case "lumix_cinelike_v":
            s.exposure = 0; s.temperature = -2; s.tint = 0; s.contrast = 12; s.saturation = -4
            s.grainAmount = 0.10; s.grainSize = 0.30; s.vignette = 0.14; s.softFocus = 0
        case "ricoh_positive":
            s.exposure = 0.05; s.temperature = 5; s.tint = 1; s.contrast = 14; s.saturation = 10
            s.grainAmount = 0.10; s.grainSize = 0.26; s.vignette = 0.10; s.softFocus = 0
        case "ricoh_negative":
            s.exposure = 0.15; s.temperature = 14; s.tint = 4; s.contrast = -8; s.saturation = -10
            s.grainAmount = 0.28; s.grainSize = 0.45; s.vignette = 0.12; s.softFocus = 0.10
        default:
            s.grainAmount = 0; s.vignette = 0
        }
        return s
    }

    /// Curated signature looks only. Renderer keeps legacy IDs internally so older
    /// photo records remain renderable even when those presets are no longer listed.
    static let presetGroups: [FilmPresetGroup] = [
        FilmPresetGroup(title: "基础", presets: [
            FilmPreset(id: "neutral", name: "原片 / Neutral", family: "基础", detail: "保持输入图像的原始色彩；可继续进行手动调整。")
        ]),
        FilmPresetGroup(title: "富士 Fujifilm", presets: [
            FilmPreset(id: "fuji_nc", name: "NC · 自然柔和", family: "富士", detail: "LumiStudio 独立调校的自然、柔和、克制色彩配方。"),
            FilmPreset(id: "fuji_cc", name: "CC · 经典色彩", family: "富士", detail: "LumiStudio 独立调校的沉稳色彩与经典反差配方。")
        ]),
        FilmPresetGroup(title: "哈苏 Hasselblad", presets: [
            FilmPreset(id: "hasselblad_natural", name: "HNCS · Natural Color", family: "哈苏", detail: "以哈苏自然色彩理念为参考的中性、细腻色彩配方。")
        ]),
        FilmPresetGroup(title: "徕卡 Leica", presets: [
            FilmPreset(id: "leica_natural", name: "Leica Natural", family: "徕卡", detail: "自然、克制且具有清晰层次的色彩表达。"),
            FilmPreset(id: "leica_chrome", name: "Leica Chrome", family: "徕卡", detail: "低饱和、沉稳纪实感的独立色彩配方。")
        ]),
        FilmPresetGroup(title: "松下 Panasonic Lumix", presets: [
            FilmPreset(id: "lumix_cinema", name: "Cinelike D", family: "松下", detail: "柔和反差与较宽松的亮度层次，偏电影化表达。"),
            FilmPreset(id: "lumix_cinelike_v", name: "Cinelike V", family: "松下", detail: "更鲜明的反差与电影风格色彩。")
        ]),
        FilmPresetGroup(title: "理光 Ricoh", presets: [
            FilmPreset(id: "ricoh_positive", name: "Positive Film · 正片", family: "理光", detail: "鲜明、通透、反差较强的正片风格。"),
            FilmPreset(id: "ricoh_negative", name: "Negative Film · 负片", family: "理光", detail: "温暖、柔和、带有负片氛围的色彩配方。")
        ])
    ]

    static var presets: [FilmPreset] { presetGroups.flatMap(\.presets) }
}

extension FilmSettings {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        exposure = try c.decodeIfPresent(Double.self, forKey: .exposure) ?? 0
        temperature = try c.decodeIfPresent(Double.self, forKey: .temperature) ?? 0
        tint = try c.decodeIfPresent(Double.self, forKey: .tint) ?? 0
        contrast = try c.decodeIfPresent(Double.self, forKey: .contrast) ?? 0
        saturation = try c.decodeIfPresent(Double.self, forKey: .saturation) ?? 0
        grainAmount = try c.decodeIfPresent(Double.self, forKey: .grainAmount) ?? 0.18
        grainSize = try c.decodeIfPresent(Double.self, forKey: .grainSize) ?? 0.35
        vignette = try c.decodeIfPresent(Double.self, forKey: .vignette) ?? 0.12
        softFocus = try c.decodeIfPresent(Double.self, forKey: .softFocus) ?? 0
        presetID = try c.decodeIfPresent(String.self, forKey: .presetID) ?? "neutral"
        filterIntensity = try c.decodeIfPresent(Double.self, forKey: .filterIntensity) ?? 1
    }
}

struct FilmPhoto: Identifiable, Codable {
    var id: UUID = UUID()
    var createdAt: Date = .now
    var originalFilename: String
    var developedFilename: String?
    var settings: FilmSettings = FilmSettings()
    var isFavorite: Bool = false
}
