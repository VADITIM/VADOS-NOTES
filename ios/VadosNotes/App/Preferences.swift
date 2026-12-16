import Foundation
import NotesCore

enum ActiveTool: String, CaseIterable {
    case pen
    case marker
    case eraser
    case text
    case lasso

    static let drawing: [ActiveTool] = [.pen, .marker]

    var inkTool: Tool? {
        switch self {
        case .pen: return .pen
        case .marker: return .marker
        default: return nil
        }
    }
}

enum EraserMode: String {
    case stroke
    case area
}

enum TextSnapMode: String {
    case absolute
    case relative
}

enum NavOrientation: String {
    case horizontal
    case vertical
}

struct DeviceGroup: Codable {
    var id: String
    var title: String
    var isFolders: Bool
    var members: [String]
}

struct NavPlacement: Codable, Equatable {
    var x: Double
    var y: Double
    var orientation: String
    var corner: String? = nil
}

@MainActor
final class Preferences: ObservableObject {
    static let shared = Preferences()

    private let defaults = UserDefaults.standard
    private let tokens = Tokens.shared
    @Published private(set) var revision = 0

    private func read<Value>(_ key: String, _ fallback: Value) -> Value {
        defaults.object(forKey: key) as? Value ?? fallback
    }

    private func write(_ key: String, _ value: Any?) {
        defaults.set(value, forKey: key)
        revision += 1
    }

    private func clamp(_ value: Double, _ range: [Double]) -> Double {
        min(range[1], max(range[0], value))
    }

    nonisolated static func inkTokens(_ tool: Tool) -> Tokens.InkToolTokens {
        switch tool {
        case .pen: return Tokens.shared.tools.pen
        case .pencil: return Tokens.shared.tools.pencil
        case .marker: return Tokens.shared.tools.marker
        }
    }

    private func widthRange(_ tool: Tool) -> [Double] {
        Self.inkTokens(tool).widthRange ?? [0.1, 20]
    }

    var paperStyle: PaperStyle {
        PaperStyle(rawValue: read("paperStyle", tokens.page.defaultStyle)) ?? .dark
    }

    func paperStyle(for page: Page?) -> PaperStyle {
        page?.style.flatMap(PaperStyle.init(rawValue:)) ?? paperStyle
    }

    func setPaperStyle(_ style: PaperStyle) {
        write("paperStyle", style.rawValue)
    }

    private nonisolated static let earlierWritingFonts = ["Mono": "Space Mono", "Sans": "General Sans"]

    nonisolated static var writingFont: String {
        let fallback = Tokens.shared.text.fonts[0]
        guard let stored = UserDefaults.standard.string(forKey: "writingFont"), !stored.isEmpty else { return fallback }
        return earlierWritingFonts[stored] ?? stored
    }

    nonisolated static var isWritingMono: Bool {
        writingFont == Tokens.shared.text.fonts[0]
    }

    var writingFont: String {
        Self.writingFont
    }

    func setWritingFont(_ family: String) {
        write("writingFont", family)
    }

    var showsAsciiBackground: Bool {
        read("showsAsciiBackground", false)
    }

    func setShowsAsciiBackground(_ value: Bool) {
        write("showsAsciiBackground", value)
    }

    var isAsciiBackgroundMoving: Bool {
        read("isAsciiBackgroundMoving", true)
    }

    func setAsciiBackgroundMoving(_ value: Bool) {
        write("isAsciiBackgroundMoving", value)
    }

    var asciiBackgroundOpacity: Double {
        clamp(read("asciiBackgroundOpacity", tokens.background.opacity), tokens.background.opacityRange)
    }

    func setAsciiBackgroundOpacity(_ value: Double) {
        write("asciiBackgroundOpacity", clamp(value, tokens.background.opacityRange))
    }

    var doesAsciiBackgroundMoveInCanvas: Bool {
        read("doesAsciiBackgroundMoveInCanvas", true)
    }

    func setAsciiBackgroundMovesInCanvas(_ value: Bool) {
        write("doesAsciiBackgroundMoveInCanvas", value)
    }

    var asciiBackgroundColor: String {
        read("asciiBackgroundColor", tokens.background.colors[0])
    }

    func setAsciiBackgroundColor(_ color: String) {
        write("asciiBackgroundColor", color.uppercased())
    }

    var showsGuides: Bool {
        read("showsGuides", true)
    }

    var showsDividers: Bool {
        read("showsDividers", true)
    }

    func setShowsGuides(_ value: Bool) {
        write("showsGuides", value)
    }

    func setShowsDividers(_ value: Bool) {
        write("showsDividers", value)
    }

    var activeTool: ActiveTool {
        ActiveTool(rawValue: read("activeTool", "pen")) ?? .pen
    }

    func setActiveTool(_ tool: ActiveTool) {
        write("activeTool", tool.rawValue)
    }

    func color(_ tool: Tool) -> String {
        read("\(tool.rawValue)Color", Self.inkTokens(tool).colors[0])
    }

    func setColor(_ color: String, for tool: Tool) {
        write("\(tool.rawValue)Color", color.uppercased())
    }

    func width(_ tool: Tool) -> Double {
        clamp(read("\(tool.rawValue)Width", Self.inkTokens(tool).width), widthRange(tool))
    }

    func setWidth(_ width: Double, for tool: Tool) {
        write("\(tool.rawValue)Width", clamp(width, widthRange(tool)))
    }

    static func roundedWidth(_ width: Double) -> Double {
        (width * 100).rounded() / 100
    }

    static func isSameWidth(_ first: Double, _ second: Double) -> Bool {
        roundedWidth(first) == roundedWidth(second)
    }

    func widthPresets(_ tool: Tool) -> [Double] {
        read("\(tool.rawValue)WidthPresets", Self.inkTokens(tool).widthPresets ?? [])
    }

    func addWidthPreset(_ width: Double, for tool: Tool) {
        let rounded = Self.roundedWidth(clamp(width, widthRange(tool)))
        let presets = widthPresets(tool)
        guard !presets.contains(where: { Self.isSameWidth($0, rounded) }) else { return }
        write("\(tool.rawValue)WidthPresets", presets + [rounded])
    }

    func setWidthPresets(_ widths: [Double], for tool: Tool) {
        write("\(tool.rawValue)WidthPresets", widths)
    }

    func setColorPresets(_ colors: [String], for tool: Tool) {
        write("\(tool.rawValue)Presets", colors.map { $0.uppercased() })
    }

    func removeWidthPreset(_ width: Double, for tool: Tool) {
        write("\(tool.rawValue)WidthPresets", widthPresets(tool).filter { $0 != width })
    }

    func colorPresets(_ tool: Tool) -> [String] {
        read("\(tool.rawValue)Presets", Self.inkTokens(tool).colors)
    }

    func addColorPreset(_ color: String, for tool: Tool) {
        addColorPreset(color, to: colorPresets(tool), key: "\(tool.rawValue)Presets")
    }

    func removeColorPreset(_ color: String, for tool: Tool) {
        write("\(tool.rawValue)Presets", colorPresets(tool).filter { $0 != color })
    }

    var folderColorPresets: [String] {
        read(Self.folderColorPresetsKey, Tokens.shared.folders.colors)
    }

    func addFolderColorPreset(_ color: String) {
        addColorPreset(color, to: folderColorPresets, key: Self.folderColorPresetsKey)
    }

    func removeFolderColorPreset(_ color: String) {
        write(Self.folderColorPresetsKey, folderColorPresets.filter { $0 != color })
    }

    private static let folderColorPresetsKey = "folderPresets"

    private func addColorPreset(_ color: String, to presets: [String], key: String) {
        let normalized = color.uppercased()
        guard !presets.contains(normalized) else { return }
        write(key, presets + [normalized])
    }

    func replaceColorPreset(_ color: String, with replacement: String, for tool: Tool) {
        let normalized = replacement.uppercased()
        let presets = colorPresets(tool)
        guard presets.contains(color), !presets.contains(normalized) else { return }
        write("\(tool.rawValue)Presets", presets.map { $0 == color ? normalized : $0 })
    }

    var inkSmoothing: Double {
        clamp(read("inkSmoothing", tokens.ink.smoothingPoints), tokens.ink.smoothingRange)
    }

    func setInkSmoothing(_ value: Double) {
        write("inkSmoothing", clamp(value, tokens.ink.smoothingRange))
    }

    var eraserRadius: Double {
        clamp(read("eraserRadius", tokens.tools.eraser.radius), tokens.tools.eraser.radiusRange)
    }

    func setEraserRadius(_ radius: Double) {
        write("eraserRadius", clamp(radius, tokens.tools.eraser.radiusRange))
    }

    var eraserMode: EraserMode {
        EraserMode(rawValue: read("eraserMode", tokens.tools.eraser.modes[0])) ?? .stroke
    }

    func setEraserMode(_ mode: EraserMode) {
        write("eraserMode", mode.rawValue)
    }

    var isTextSnapping: Bool {
        read("textSnapping", false)
    }

    func setTextSnapping(_ isSnapping: Bool) {
        write("textSnapping", isSnapping)
    }

    var textSnapMode: TextSnapMode {
        TextSnapMode(rawValue: read("textSnapMode", TextSnapMode.absolute.rawValue)) ?? .absolute
    }

    func setTextSnapMode(_ mode: TextSnapMode) {
        write("textSnapMode", mode.rawValue)
    }

    var activeTextSnap: TextSnapMode? {
        isTextSnapping ? textSnapMode : nil
    }

    var toolOrder: [String] {
        let stored = read("toolOrder", [String]())
        let all = ActiveTool.allCases.map(\.rawValue)
        return stored.filter(all.contains) + all.filter { !stored.contains($0) }
    }

    func setToolOrder(_ order: [String]) {
        write("toolOrder", order)
    }

    func subNavigationOrder(_ key: String) -> [String] {
        read("subNavigationOrder.\(key)", [String]())
    }

    func setSubNavigationOrder(_ order: [String], for key: String) {
        write("subNavigationOrder.\(key)", order)
    }

    func isSubNavigationGroupCollapsed(_ id: String) -> Bool {
        read("subNavigationCollapsed.\(id)", false)
    }

    func setSubNavigationGroupCollapsed(_ isCollapsed: Bool, for id: String) {
        write("subNavigationCollapsed.\(id)", isCollapsed)
    }

    func takeDeviceGroups() -> [(parentId: String?, groups: [DeviceGroup])] {
        let prefix = "groups."
        var taken: [(parentId: String?, groups: [DeviceGroup])] = []
        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix(prefix) {
            let parent = String(key.dropFirst(prefix.count))
            if let data = defaults.data(forKey: key), let groups = try? JSONDecoder().decode([DeviceGroup].self, from: data) {
                taken.append((parent == "root" ? nil : parent, groups))
            }
            defaults.removeObject(forKey: key)
        }
        return taken
    }

    var navPlacement: NavPlacement? {
        guard let data = defaults.data(forKey: "navPlacement") else { return nil }
        return try? JSONDecoder().decode(NavPlacement.self, from: data)
    }

    func setNavPlacement(_ placement: NavPlacement) {
        defaults.set(try? JSONEncoder().encode(placement), forKey: "navPlacement")
    }
}
