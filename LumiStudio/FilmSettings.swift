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

struct FilmPhoto: Identifiable, Codable {
    var id: UUID = UUID()
    var createdAt: Date = .now
    var originalFilename: String
    var developedFilename: String?
    var settings: FilmSettings = FilmSettings()
    var isFavorite: Bool = false
}
