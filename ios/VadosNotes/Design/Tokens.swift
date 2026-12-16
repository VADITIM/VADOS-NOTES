import Foundation

struct Tokens: Decodable {
    struct PaperStyleTokens: Decodable {
        let paper: String
        let guide: String
        let cellBoundary: String
    }

    struct PaperStyles: Decodable {
        let dark: PaperStyleTokens
        let light: PaperStyleTokens
    }

    struct PageTokens: Decodable {
        let cellWidth: Double
        let cellHeight: Double
        let gridSpacing: Double
        let paper: String
        let guide: String
        let cellBoundary: String
        let outside: String
        let defaultStyle: String
        let neutralInkChroma: Double
        let cornerRadius: Double
        let styles: PaperStyles
    }

    struct PaletteTokens: Decodable {
        let ground: String
        let panel: String
        let panelSolid: String
        let sunkenDeep: String
        let sunken: String
        let raised: String
        let border: String
        let borderStrong: String
        let borderControl: String
        let borderHover: String
        let pressedWash: String
        let textPrimary: String
        let textBright: String
        let textBody: String
        let textMuted: String
        let textLabel: String
        let textIcon: String
        let textFaint: String
        let accent: String
    }

    struct SemanticTokens: Decodable {
        let destructive: String
        let destructiveHard: String
        let create: String
        let navigation: String
        let view: String
        let edit: String
        let `import`: String
        let undo: String
        let redo: String
    }

    struct ToolTintTokens: Decodable {
        let marker: String
        let code: String
        let markdown: String
    }

    struct InkToolTokens: Decodable {
        let layer: String
        let width: Double
        let widthRange: [Double]?
        let widthPresets: [Double]?
        let opacity: Double
        let colors: [String]
    }

    struct EraserTokens: Decodable {
        let radius: Double
        let radiusRange: [Double]
        let modes: [String]
        let edgeReach: Double
        let edgeOpacity: Double
    }

    struct ToolTokens: Decodable {
        let pen: InkToolTokens
        let pencil: InkToolTokens
        let marker: InkToolTokens
        let eraser: EraserTokens
    }

    struct InkTokens: Decodable {
        let sampleSpacingPoints: Double
        let smoothingPoints: Double
        let smoothingRange: [Double]
        let simplifyPoints: Double
        let straightenTolerancePoints: Double
        let straightenAxisSnapDegrees: Double
        let straightenLineDeviation: Double
        let straightenLineDetour: Double
        let straightenReleaseShare: Double
        let markerStraightenLength: Double
        let markerStraightenDeviation: Double
        let markerStraightenDetour: Double
    }

    struct TextTokens: Decodable {
        let font: String
        let fonts: [String]
        let fontSize: Double
        let lineHeight: Double
        let boxWidth: Double
        let color: String
        let fontSizeRange: [Double]
        let fontSizePresets: [Double]
        let colors: [String]
        let rowFontScale: Double
        let baselineLift: Double
    }

    struct CurveTokens: Decodable {
        let backOut: [Double]
        let backIn: [Double]
        let powerTwoOut: [Double]
        let powerTwoIn: [Double]
        let powerThreeInOut: [Double]
        let keyboard: [Double]
    }

    struct DurationTokens: Decodable {
        let press: Int
        let release: Int
        let state: Int
        let sectionEnter: Int
        let sectionEnterDelay: Int
        let sectionLeave: Int
        let overlayEnter: Int
        let overlayLeave: Int
        let sweepGrow: Int
        let sweepRetract: Int
        let menuHold: Int
        let navSlide: Int
        let navTrail: Int
        let navCarryHold: Int
        let tileDragHold: Int
        let strokeStraightenHold: Int
        let strokeStraightenSnap: Int
        let undo: Int
        let textMoveHold: Int
        let viewerEnter: Int
        let viewerClose: Int
        let chromeStagger: Int
        let stack: Int
        let riseDelay: Int
        let riseStagger: Int
        let sheetDrop: Int
        let navigationPop: Int
        let navigationSpread: Int
        let navigationSpreadDelay: Int
        let navigationElement: Int
        let navigationSwitch: Int
        let navigationLeaveElement: Int
        let navigationLeaveSpread: Int
        let navigationLeavePop: Int
        let navigationMutateLeave: Int
        let keyboard: Int
        let type: Int
        let undoTap: Int
        let navEdgeHide: Int
        let explorerEnter: Int
        let explorerLeave: Int
        let explorerRowStagger: Int
    }

    struct SpringToken: Decodable {
        let response: Double
        let dampingFraction: Double
    }

    struct SpringTokens: Decodable {
        let placement: SpringToken
        let wash: SpringToken
        let selection: SpringToken
        let morph: SpringToken
        let bubbleFollow: SpringToken
        let dock: SpringToken
        let unfold: SpringToken
    }

    struct ScaleTokens: Decodable {
        let pressPop: Double
        let held: Double
        let folderEnter: Double
        let holdGrow: Double
        let holdPop: Double
        let sliderEnter: Double
    }

    struct ShareTokens: Decodable {
        let chromeArrival: Double
        let stackStagger: Double
        let flightCornerFade: Double
        let panGlideDecay: Double
        let navEdgeHide: Double
        let navEdgeRubber: Double
    }

    struct CarryTokens: Decodable {
        let morphStart: Double
        let morphFull: Double
        let throwVelocity: Double
        let throwVelocityLimit: Double
        let restVelocity: Double
        let throwDecay: Double
        let bounce: Double
        let bubbleDiameter: Double
        let cornerZone: Double
        let edgeShare: Double
        let throwEdgeShare: Double
        let dockVelocity: Double
        let fingerCentreFrom: Double
        let stretchPerVelocity: Double
        let stretchLimit: Double
        let velocityWindow: Double
        let tapSlop: Double
        let grabberLength: Double
        let grabberThickness: Double
        let grabberInset: Double
        let grabberReach: Double
    }

    struct MotionTokens: Decodable {
        let curves: CurveTokens
        let durations: DurationTokens
        let springs: SpringTokens
        let scales: ScaleTokens
        let shares: ShareTokens
        let carry: CarryTokens
    }

    struct BackgroundTokens: Decodable {
        let fontSize: Double
        let opacity: Double
        let opacityRange: [Double]
        let angleDegrees: Double
        let speed: Double
        let gap: Double
        let rowShift: Double
        let colors: [String]
    }

    struct SyncTokens: Decodable {
        let idleSeconds: Double
        let maxAgeSeconds: Double
        let backoffSeconds: [Double]
        let assetLimitMegabytes: Int

        var assetByteLimit: Int {
            assetLimitMegabytes * 1024 * 1024
        }
    }

    struct MemoryTokens: Decodable {
        let importCacheMegabytes: Int
        let importDocuments: Int
        let thumbnailCacheMegabytes: Int
        let strokePathSlack: Int
        let textLayoutEntries: Int
        let tileCacheMegabytes: Int
        let undoSteps: Int
        let journalCompactEntries: Int
    }

    struct ImportTokens: Decodable {
        let accents: [String]
    }

    struct TitleTokens: Decodable {
        let shadowOpacity: Double
        let shadowRadius: Double
        let backdropPaddingHorizontal: Double
        let backdropPaddingVertical: Double
        let lines: Int
        let minimumScale: Double
        let tileNameLines: Int
        let tileNameMinimumScale: Double
    }

    struct MenuSlotToken: Decodable {
        let slot: Int
        let action: String
        let role: String
    }

    struct MenuTokens: Decodable {
        let page: [MenuSlotToken]
        let notebook: [MenuSlotToken]
        let pageTile: [MenuSlotToken]
        let grouping: [MenuSlotToken]
        let group: [MenuSlotToken]
        let selection: [MenuSlotToken]
        let explorerFolder: [MenuSlotToken]
        let explorerNote: [MenuSlotToken]
        let explorerRoot: [MenuSlotToken]
    }

    struct FolderTokens: Decodable {
        let defaultColor: String
        let defaultIcon: String
        let noteIcon: String
        let colors: [String]
        let icons: [String]
    }

    struct SyntaxColorTokens: Decodable {
        let background: String
        let keyword: String
        let string: String
        let number: String
        let comment: String
    }

    struct SyntaxTokens: Decodable {
        let dark: SyntaxColorTokens
        let light: SyntaxColorTokens
    }

    private struct GlyphFile: Decodable {
        let glyphs: [String: String]
    }

    let version: Int
    let page: PageTokens
    let palette: PaletteTokens
    let semantic: SemanticTokens
    let toolTints: ToolTintTokens
    let tools: ToolTokens
    let ink: InkTokens
    let text: TextTokens
    let motion: MotionTokens
    let background: BackgroundTokens
    let sync: SyncTokens
    let memory: MemoryTokens
    let imports: ImportTokens
    let title: TitleTokens
    let menus: MenuTokens
    let folders: FolderTokens
    let syntax: SyntaxTokens
    private(set) var glyphs: [String: String] = [:]

    enum CodingKeys: String, CodingKey {
        case version
        case page
        case palette
        case semantic
        case toolTints
        case tools
        case ink
        case text
        case motion
        case background
        case sync
        case memory
        case imports
        case title
        case menus
        case folders
        case syntax
    }

    static let shared: Tokens = {
        guard let url = Bundle.main.url(forResource: "tokens", withExtension: "json") else {
            fatalError("tokens.json is missing from the app bundle")
        }
        do {
            let data = try Data(contentsOf: url)
            let decoder = JSONDecoder()
            decoder.keyDecodingStrategy = .convertFromSnakeCase
            var tokens = try decoder.decode(Tokens.self, from: data)
            tokens.glyphs = try JSONDecoder().decode(GlyphFile.self, from: data).glyphs
            return tokens
        } catch {
            fatalError("tokens.json does not decode: \(error)")
        }
    }()
}
