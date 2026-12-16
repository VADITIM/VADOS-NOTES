import NotesCore
import SwiftUI
import UIKit

final class CameraHolder {
    var camera = CanvasCamera()
}

@MainActor
final class KeyboardObserver: ObservableObject {
    @Published private(set) var height: CGFloat = 0
    private var observer: NSObjectProtocol?

    init() {
        observer = NotificationCenter.default.addObserver(forName: UIResponder.keyboardWillChangeFrameNotification, object: nil, queue: .main) { [weak self] notification in
            guard let frame = notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
            let screenHeight = UIScreen.main.bounds.height
            MainActor.assumeIsolated {
                withAnimation(Motion.powerTwoOut(Motion.overlayEnterMilliseconds)) {
                    self?.height = max(0, screenHeight - frame.minY)
                }
            }
        }
    }

    deinit {
        if let observer {
            NotificationCenter.default.removeObserver(observer)
        }
    }
}

private enum ColorTarget: Equatable {
    case tool(Tool)
    case text
    case selection

    init?(key: String) {
        switch key {
        case "text-color": self = .text
        case "selection-color": self = .selection
        default:
            guard let tool = Tool(rawValue: key) else { return nil }
            self = .tool(tool)
        }
    }

    var key: String {
        switch self {
        case .tool(let tool): return tool.rawValue
        case .text: return "text-color"
        case .selection: return "selection-color"
        }
    }

    var groupPrefix: String {
        switch self {
        case .tool(let tool): return tool.rawValue
        case .text: return "text"
        case .selection: return "selection"
        }
    }

    var presetTool: Tool {
        if case .tool(let tool) = self {
            return tool
        }
        return .pen
    }
}

struct PageScreen: View {
    let notebookId: String
    let pageId: String

    private var paperStyle: PaperStyle {
        preferences.paperStyle(for: library.page(pageId))
    }

    @EnvironmentObject private var library: Library
    @EnvironmentObject private var navigator: Navigator
    @EnvironmentObject private var menu: MenuController
    @EnvironmentObject private var preferences: Preferences
    @Environment(\.windowPush) private var windowPush
    @Environment(\.screenInsets) private var screenInsets
    @StateObject private var keyboard = KeyboardObserver()
    @Namespace private var ringSpace
    @State private var overlayCamera: CanvasCamera?
    @State private var cameraHolder = CameraHolder()
    @Environment(\.chromeLayout) private var chrome
    @State private var subNavKey: String?
    @State private var lastSubNavKey: String?
    @State private var panelKey: String?
    @State private var variationColors: [String] = []
    @State private var variationMain: String?
    @State private var variationSlot: String?
    @State private var selectionColorIds: [String] = []
    @State private var eraserReturn: ActiveTool?
    @State private var previousTool: ActiveTool?
    @State private var textStyleState = TextStyleState()
    @State private var textStyleRequest: TextStyleRequest?
    @State private var textDragOrigin: TextBox?
    @State private var flightTile: CGRect?
    @State private var flightProgress: CGFloat = 1
    @State private var selectionMenu: SelectionMenuRequest?
    @State private var isColorPicking = false
    @State private var selectionCommand: SelectionCommand?
    @State private var equalWidth = Tokens.shared.tools.pen.width
    @State private var equalWidthStart: Double?

    private static let previewDiameterRange: (CGFloat, CGFloat) = (4 * NavMetrics.scale, 20 * NavMetrics.scale)
    private static let millimetresPerPoint = 0.35278
    private static let collapsedGroupCount = 2
    private static let minimumTextWidth = 20.0
    private static let handleSize = CGSize(width: 8, height: 36)
    private static let editorInset = EdgeInsets(top: 6, leading: 22, bottom: 6, trailing: 22)
    private static let equalWidthTravel: CGFloat = 240

    private var isChromeShown: Bool {
        navigator.isPageChromeShown
    }

    private var activeTool: ActiveTool {
        preferences.activeTool
    }

    private var canvasTool: CanvasTool {
        switch activeTool {
        case .text: return .text
        case .lasso: return .lasso
        case .eraser: return .eraser(preferences.eraserMode)
        case .pen: return .ink(.pen)
        case .marker: return .ink(.marker)
        }
    }

    private var session: TextEditingSession? {
        library.textEditing.flatMap { $0.pageId == pageId ? $0 : nil }
    }

    private static let guidesToggleMargin: CGFloat = 24

    private var guidesToggle: some View {
        let isOn = preferences.showsGuides
        return RoundIconButton(glyph: "guides", color: isOn ? Palette.accent : Palette.textMuted, isTinted: isOn) {
            Haptics.tick()
            preferences.setShowsGuides(!isOn)
        }
        .accessibilityLabel(isOn ? "Hide grid lines" : "Show grid lines")
    }

    var body: some View {
        let _ = library.revision
        let _ = preferences.revision
        GeometryReader { proxy in
            let canvasTop = proxy.frame(in: .global).minY - windowPush.height
            ZStack(alignment: .topLeading) {
                Group {
                    if let page = library.page(pageId) {
                        canvas(for: page, topInset: max(0, chrome.bottom - canvasTop))
                    } else {
                        VStack {
                            Spacer()
                            MicroLabel(text: "This note was deleted")
                            Spacer()
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .modifier(TileFlight(progress: flightProgress, tile: flightTile))
                EraserEdges(share: activeTool == .eraser ? 1 : 0)
                    .fill(Palette.destructive.opacity(Tokens.shared.tools.eraser.edgeOpacity))
                    .animation(activeTool == .eraser ? Motion.powerTwoOut(Motion.stateMilliseconds) : Motion.powerTwoIn(Motion.stateMilliseconds), value: activeTool == .eraser)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                ZStack {
                    if let selectionMenu {
                        selectionNav(selectionMenu, layer: proxy.size, origin: proxy.frame(in: .global).origin)
                            .transition(.popTogether)
                    }
                }
                guidesToggle
                    .padding(.leading, Self.guidesToggleMargin + screenInsets.leading)
                    .padding(.bottom, Self.guidesToggleMargin + screenInsets.bottom)
                    .frame(width: proxy.size.width, height: proxy.size.height, alignment: .bottomLeading)
                toolNav
                if isColorPicking {
                    ColorPickLayer(onPick: { hex in
                        isColorPicking = false
                        applyPickedColor(hex)
                    }, onCancel: {
                        isColorPicking = false
                    })
                    .transition(.opacity.animation(Motion.powerTwoOut(Motion.pressMilliseconds)))
                }
            }
        }
        .background(KeyboardCommands(onUndo: { library.undo(pageId) }, onRedo: { library.redo(pageId) }))
        .onChange(of: session?.element.id) { _, _ in
            subNavKey = nil
            panelKey = nil
            textStyleState = TextStyleState()
        }
        .onChange(of: subNavKey) { _, key in
            if let key {
                lastSubNavKey = key
            }
        }
        .onAppear {
            library.noteOpened(pageId)
            Thumbnails.shared.removeAll()
            startFlight()
        }
        .onDisappear {
            library.noteClosed(pageId)
            ImportImages.shared.purge()
        }
        .onChange(of: navigator.isChromeLeaving) { _, leaving in
            guard leaving else { return }
            library.finishText()
            withAnimation(Motion.powerTwoOut(Motion.stateMilliseconds)) {
                selectionMenu = nil
            }
        }
    }

    private func startFlight() {
        guard let tile = navigator.openingTile else {
            DispatchQueue.main.async {
                navigator.showPageChrome(true)
            }
            return
        }
        navigator.openingTile = nil
        flightTile = tile
        flightProgress = 0
        withAnimation(Motion.powerTwoOut(Motion.viewerEnterMilliseconds)) {
            flightProgress = 1
        }
        let arrival = Motion.seconds(Motion.viewerEnterMilliseconds) * Motion.shares.chromeArrival
        DispatchQueue.main.asyncAfter(deadline: .now() + arrival) {
            navigator.showPageChrome(true)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + Motion.seconds(Motion.viewerEnterMilliseconds)) {
            flightTile = nil
        }
    }

    @ViewBuilder
    private func canvas(for page: Page, topInset: CGFloat) -> some View {
        let inkTool = canvasTool.inkTool
        CanvasView(
            page: page,
            tool: canvasTool,
            inkColor: inkTool.map { preferences.color($0) } ?? "#1A1A1A",
            inkWidth: inkTool.map { preferences.width($0) } ?? 0.5,
            eraserRadius: preferences.eraserRadius,
            paperStyle: paperStyle,
            writingFont: preferences.writingFont,
            showsGuides: preferences.showsGuides,
            showsDividers: preferences.showsDividers,
            showsBackdrop: preferences.showsAsciiBackground,
            inkSmoothing: preferences.inkSmoothing,
            textSnap: preferences.activeTextSnap,
            hiddenElementIds: session.map { Set([$0.element.id]) } ?? [],
            isReadOnly: library.isReadOnly(pageId),
            topInset: topInset,
            selectionCommand: selectionCommand,
            callbacks: callbacks()
        )
        .overlay(alignment: .topLeading) {
            if let session, let camera = overlayCamera, let box = session.element.box {
                textEditor(session, box: box, camera: camera, extent: page.extent)
            }
        }
        .clipped()
    }

    private func textEditor(_ session: TextEditingSession, box: TextBox, camera: CanvasCamera, extent: Extent) -> some View {
        TextBlockEditor(
            text: session.element.content ?? "",
            zoom: camera.scale,
            color: UIColor(hex: Palette.inkOnPaper(session.element.color ?? Tokens.shared.text.color, style: paperStyle)),
            paperStyle: paperStyle,
            styleRequest: textStyleRequest,
            onChange: { library.updateText($0) },
            onStyleState: { textStyleState = $0 }
        )
        .frame(width: CGFloat(box.width) * camera.scale)
        .fixedSize(horizontal: false, vertical: true)
        .padding(Self.editorInset)
        .overlay(Rectangle().stroke(Palette.borderHover, style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
        .simultaneousGesture(textDrag(box: box, camera: camera, extent: extent) { origin, translation in
            TextRhythm.snapped(TextBox(x: origin.x + translation.x, y: origin.y + translation.y, width: origin.width), from: origin, mode: preferences.activeTextSnap)
        })
        .overlay(alignment: .leading) {
            textHandle
                .offset(x: -Self.handleSize.width / 2)
                .gesture(textDrag(box: box, camera: camera, extent: extent) { origin, translation in
                    let shift = min(translation.x, origin.width - Self.minimumTextWidth)
                    return TextBox(x: origin.x + shift, y: origin.y, width: origin.width - shift)
                })
        }
        .overlay(alignment: .trailing) {
            textHandle
                .offset(x: Self.handleSize.width / 2)
                .gesture(textDrag(box: box, camera: camera, extent: extent) { origin, translation in
                    TextBox(x: origin.x, y: origin.y, width: max(Self.minimumTextWidth, origin.width + translation.x))
                })
        }
        .offset(x: CGFloat(box.x) * camera.scale + camera.offset.x - Self.editorInset.leading, y: CGFloat(box.y) * camera.scale + camera.offset.y - Self.editorInset.top)
    }

    private var textHandle: some View {
        Capsule()
            .fill(Palette.accent)
            .frame(width: Self.handleSize.width, height: Self.handleSize.height)
            .padding(12)
            .contentShape(Rectangle())
    }

    private func textDrag(box: TextBox, camera: CanvasCamera, extent: Extent, change: @escaping (TextBox, Point) -> TextBox) -> some Gesture {
        DragGesture(minimumDistance: 6, coordinateSpace: .global)
            .onChanged { value in
                let origin = textDragOrigin ?? box
                if textDragOrigin == nil {
                    textDragOrigin = box
                }
                let translation = Point(x: Double(value.translation.width / camera.scale), y: Double(value.translation.height / camera.scale))
                let height = Double(session.flatMap { PageRenderer.textRect(for: $0.element)?.height } ?? 0)
                library.placeText(TextRhythm.placed(change(origin, translation), extent: extent, height: height, snapsToRow: preferences.activeTextSnap == .absolute))
            }
            .onEnded { _ in
                textDragOrigin = nil
            }
    }

    private func callbacks() -> CanvasCallbacks {
        CanvasCallbacks(
            onCameraChange: { camera in
                cameraHolder.camera = camera
                if library.textEditing != nil {
                    overlayCamera = camera
                }
            },
            onStroke: { tool, color, pieces, width in
                library.addStrokes(to: pageId, tool: tool, color: color, width: width, pieces: pieces)
            },
            onShape: { tool, color, shape, width in
                library.addShape(to: pageId, tool: tool, color: color, width: width, shape: shape)
            },
            onShapeEdit: { elementId, shape in
                library.updateShape(elementId, on: pageId, to: shape)
            },
            onLineEdit: { elementId, points in
                library.updateLine(elementId, on: pageId, to: points)
            },
            onErase: { ids in library.erase(ids, on: pageId) },
            onEraseArea: { replacements in library.replaceStrokes(on: pageId, replacements) },
            onTextTap: { point, elementId in
                if library.textEditing != nil {
                    library.finishText()
                    return
                }
                overlayCamera = cameraHolder.camera
                if let elementId {
                    library.editText(elementId, on: pageId)
                } else if let page = library.page(pageId) {
                    let box = TextRhythm.placed(TextBox(x: point.x, y: point.y, width: Tokens.shared.text.boxWidth), extent: page.extent, height: Double(TextRhythm.rowGap), snapsToRow: preferences.activeTextSnap != nil)
                    library.beginText(on: pageId, at: Point(x: box.x, y: box.y))
                }
            },
            onTextMove: { elementId, box in library.moveText(elementId, on: pageId, to: box) },
            onMoveElements: { ids, offset in library.moveElements(ids, on: pageId, by: offset) },
            onScaleElements: { ids, anchor, factor in library.scaleElements(ids, on: pageId, about: anchor, by: factor) },
            onSelectionMenu: { request in
                if subNavKey == ColorTarget.selection.key {
                    closeSubNav()
                }
                if let request {
                    showSelectionMenu(request)
                } else if selectionMenu != nil {
                    withAnimation(Motion.powerTwoOut(Motion.stateMilliseconds)) {
                        selectionMenu = nil
                    }
                }
            },
            onInput: {
                library.noteInput(on: pageId)
                closePanel()
            },
            onHold: { point, pagePoint in showPageMenu(at: point, pagePoint: pagePoint) },
            onHoldMove: { point in menu.drag(to: point) },
            onHoldEnd: { point in menu.release(at: point) },
            onUndo: { library.undo(pageId) },
            onRedo: { library.redo(pageId) },
            onPencilTap: pencilTapped,
            onEraseLift: returnFromEraser
        )
    }

    private func closePanel() {
        guard panelKey != nil else { return }
        withAnimation(Motion.powerTwoOut(Motion.overlayLeaveMilliseconds)) {
            panelKey = nil
        }
    }

    private func pencilTapped() {
        switch UIPencilInteraction.preferredTapAction {
        case .switchEraser:
            if let eraserReturn {
                self.eraserReturn = nil
                switchTool(eraserReturn)
            } else if activeTool != .eraser {
                eraserReturn = activeTool
                switchTool(.eraser)
            } else if let previousTool {
                switchTool(previousTool)
            }
        case .switchPrevious:
            if let previousTool {
                switchTool(previousTool)
            }
        default:
            break
        }
    }

    private func returnFromEraser() {
        guard let eraserReturn else { return }
        self.eraserReturn = nil
        switchTool(eraserReturn)
    }

    private func switchTool(_ tool: ActiveTool) {
        guard tool != activeTool else { return }
        previousTool = activeTool
        Haptics.tick()
        preferences.setActiveTool(tool)
        guard subNavKey != nil else { return }
        withAnimation(Motion.powerTwoOut(Motion.stateMilliseconds)) {
            panelKey = nil
            switch tool {
            case .lasso, .text: subNavKey = nil
            default: subNavKey = tool.rawValue
            }
        }
    }

    private func closeSubNav() {
        subNavKey = nil
        panelKey = nil
    }

    private func selectionNav(_ request: SelectionMenuRequest, layer: CGSize, origin: CGPoint) -> some View {
        let range = Tokens.shared.tools.pen.widthRange ?? [0.2, 2]
        let halfWidth: CGFloat = 150
        let x = min(layer.width - halfWidth - NavMetrics.edgeMargin, max(halfWidth + NavMetrics.edgeMargin, request.frame.midX - origin.x))
        let above = request.frame.minY - origin.y - NavMetrics.besideGap - 27
        let y = above > max(chrome.bottom - origin.y, 0) + 27 ? above : request.frame.maxY - origin.y + NavMetrics.besideGap + 27
        return HStack(spacing: NavMetrics.spacing) {
            Button {
                Haptics.landed()
                library.setStrokeWidth(request.ids, on: pageId, to: equalWidth)
            } label: {
                Text("Resize to equal px".uppercased())
                    .font(Typography.monoBold(12))
                    .tracking(1)
                    .foregroundColor(Palette.textBright)
                    .padding(.horizontal, 16)
                    .frame(height: NavMetrics.itemSize(.horizontal).height)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle())
            NavSeparator(orientation: .horizontal)
            Text(Self.pixelCaption(equalWidth))
                .font(Typography.monoBold(15))
                .foregroundColor(Palette.accent)
                .frame(width: 84, height: NavMetrics.itemSize(.horizontal).height)
                .background(Capsule().fill(Palette.pressedWash))
                .contentShape(Capsule())
                .gesture(
                    DragGesture(minimumDistance: NavMetrics.sizingSlop)
                        .onChanged { value in
                            let start = equalWidthStart ?? Self.share(equalWidth, range)
                            if equalWidthStart == nil {
                                equalWidthStart = start
                                Haptics.tick()
                            }
                            equalWidth = Self.value(min(1, max(0, start + Double(value.translation.width / Self.equalWidthTravel))), range)
                        }
                        .onEnded { _ in
                            equalWidthStart = nil
                            Haptics.landed()
                        }
                )
                .accessibilityLabel("Stroke width")
        }
        .padding(NavMetrics.padding)
        .background(Capsule().fill(Palette.panelSolid))
        .overlay(Capsule().stroke(Palette.border, lineWidth: 1))
        .fixedSize()
        .position(x: x, y: y)
    }

    private func toggleTextSnap() {
        withAnimation(Motion.powerTwoOut(Motion.stateMilliseconds)) {
            panelKey = nil
            if !preferences.isTextSnapping {
                preferences.setTextSnapping(true)
                subNavKey = "text-snap"
            } else if subNavKey == "text-snap" {
                preferences.setTextSnapping(false)
                subNavKey = nil
            } else {
                subNavKey = "text-snap"
            }
        }
    }

    private func toggleSubNav(_ key: String) {
        withAnimation(Motion.powerTwoOut(Motion.stateMilliseconds)) {
            panelKey = nil
            subNavKey = subNavKey == key ? nil : key
        }
    }

    private func togglePanel() {
        withAnimation(Motion.powerTwoOut(Motion.overlayEnterMilliseconds)) {
            panelKey = isWheelOpen ? nil : "wheel-\(subNavKey ?? "")"
        }
    }

    private var isWheelOpen: Bool {
        panelKey?.hasPrefix("wheel-") ?? false
    }

    private static func variationsKey(_ target: ColorTarget) -> String {
        NavMetrics.pillPanelPrefix + target.key
    }

    private func isVariationAnchor(_ color: String, for target: ColorTarget) -> Bool {
        panelKey == Self.variationsKey(target) && variationSlot == color.uppercased()
    }

    private func currentColor(_ target: ColorTarget) -> String {
        switch target {
        case .tool(let tool):
            return preferences.color(tool).uppercased()
        case .text:
            return (session?.element.color ?? Tokens.shared.text.color).uppercased()
        case .selection:
            let element = library.page(pageId)?.liveElements.first { selectionColorIds.contains($0.id) && $0.type != .importPage }
            return (element?.color ?? Tokens.shared.text.color).uppercased()
        }
    }

    private func applyColor(_ color: String, to target: ColorTarget) {
        let normalized = color.uppercased()
        switch target {
        case .tool(let tool):
            preferences.setColor(normalized, for: tool)
        case .text:
            library.styleText(color: normalized)
        case .selection:
            guard !selectionColorIds.isEmpty else { return }
            library.setColor(selectionColorIds, on: pageId, to: normalized)
        }
    }

    private func chooseColor(_ color: String, for target: ColorTarget) {
        applyColor(color, to: target)
        let normalized = color.uppercased()
        guard !isVariationAnchor(normalized, for: target) else {
            closePanel()
            return
        }
        let isOpen = panelKey == Self.variationsKey(target)
        withAnimation(isOpen ? Motion.placement : nil) {
            variationMain = normalized
            variationSlot = normalized
            variationColors = ColorVariations.around(normalized)
        }
        withAnimation(Motion.powerTwoOut(Motion.overlayEnterMilliseconds)) {
            panelKey = Self.variationsKey(target)
        }
    }

    private func pickVariation(_ variation: String, for target: ColorTarget) {
        let tool = target.presetTool
        guard let slot = variationSlot, variation != slot, !preferences.colorPresets(tool).contains(variation) else { return }
        Haptics.tick()
        preferences.replaceColorPreset(slot, with: variation, for: tool)
        applyColor(variation, to: target)
        variationSlot = variation
    }

    private func displayColor(_ tool: Tool) -> String {
        Palette.inkOnPaper(preferences.color(tool), style: paperStyle)
    }

    private static func pixelCaption(_ millimetres: Double) -> String {
        let pixels = millimetres / millimetresPerPoint
        return pixels < 10 ? String(format: "%.1fpx", pixels) : "\(Int(pixels.rounded()))px"
    }

    private var navFace: String {
        session == nil ? "page-tools" : "page-typing"
    }

    private var navGroups: [[NavItem]] {
        if let session {
            let color = Palette.inkOnPaper(session.element.color ?? Tokens.shared.text.color, style: paperStyle)
            return [[
                NavItem(id: "text-style", caption: ".md", label: "Text styles", tint: Palette.markdownTint, isTinted: true, action: { _ in toggleSubNav("text-style") }),
                NavItem(id: "text-code", glyph: "code", label: "Code", tint: Palette.codeTint, isTinted: true, action: { _ in toggleSubNav("text-code") }),
                NavItem(id: "text-color", glyph: "text", label: "Text colour", tint: Palette.isLight(color) ? Color(hex: color) : Palette.textBright, isTinted: true, swatch: Color(hex: color), action: { _ in toggleSubNav("text-color") }),
                NavItem(id: "text-snap", glyph: "snap", label: preferences.isTextSnapping ? "Snap on" : "Snap off", tint: Palette.accent, isTinted: preferences.isTextSnapping, action: { _ in toggleTextSnap() }),
            ], [
                NavItem(id: "finish-text", glyph: "check", label: "Done", tint: Palette.create, isTinted: true, action: { _ in library.finishText() }),
            ]]
        }
        let tools: [NavItem] = preferences.toolOrder.compactMap { raw in
            guard let active = ActiveTool(rawValue: raw) else { return nil }
            switch active {
            case .pen, .marker:
                guard let tool = active.inkTool else { return nil }
                let color = displayColor(tool)
                return NavItem(id: active.rawValue, glyph: active.rawValue, label: active.rawValue.capitalized, tint: active == .marker ? Palette.markerTint : Palette.textBright, isTinted: true, swatch: Color(hex: color), sizing: inkSizing(tool), action: { _ in press(active) })
            case .eraser:
                return NavItem(id: "eraser", glyph: "eraser_ring", label: "Eraser", tint: Palette.destructive, isTinted: true, sizing: eraserSizing(), action: { _ in press(.eraser) })
            case .text:
                return NavItem(id: "text", glyph: "text", label: "Text", tint: Palette.navigation, isTinted: true, action: { _ in press(.text) })
            case .lasso:
                return NavItem(id: "lasso", glyph: "lasso", label: "Lasso", tint: Palette.accent, isTinted: true, action: { _ in press(.lasso) })
            }
        }
        return [tools]
    }

    private func inkSizing(_ tool: Tool) -> NavSizing {
        let range = Preferences.inkTokens(tool).widthRange ?? [0.2, 2]
        return NavSizing(
            share: Self.share(preferences.width(tool), range),
            color: Color(hex: displayColor(tool)).opacity(max(0.6, Preferences.inkTokens(tool).opacity)),
            previewDiameter: Self.previewDiameter,
            caption: { share in Self.pixelCaption(Self.value(share, range)) },
            onChange: { share in preferences.setWidth(Self.value(share, range), for: tool) },
            canvasPreview: SizePreview(
                diameter: { share in CGFloat(Self.value(share, range)) * cameraHolder.camera.scale },
                color: Color(hex: displayColor(tool)).opacity(Preferences.inkTokens(tool).opacity)
            )
        )
    }

    private func eraserSizing() -> NavSizing {
        let range = Tokens.shared.tools.eraser.radiusRange
        return NavSizing(
            share: Self.share(preferences.eraserRadius, range),
            color: Palette.destructive.opacity(0.85),
            previewDiameter: Self.previewDiameter,
            caption: { share in Self.pixelCaption(Self.value(share, range) * 2) },
            onChange: { share in preferences.setEraserRadius(Self.value(share, range)) },
            canvasPreview: SizePreview(
                diameter: { share in CGFloat(Self.value(share, range) * 2) * cameraHolder.camera.scale },
                color: Palette.destructive,
                isRing: true
            )
        )
    }

    private func press(_ tool: ActiveTool) {
        if activeTool == tool {
            guard tool != .lasso, tool != .text else { return }
            toggleSubNav(tool.rawValue)
            return
        }
        previousTool = activeTool
        eraserReturn = nil
        preferences.setActiveTool(tool)
        if subNavKey != nil, tool != .lasso, tool != .text {
            withAnimation(Motion.powerTwoOut(Motion.stateMilliseconds)) {
                panelKey = nil
                subNavKey = tool.rawValue
            }
        } else {
            closeSubNav()
        }
    }

    private var toolNav: some View {
        ToolNav(
            face: navFace,
            groups: navGroups,
            selectedId: session == nil ? activeTool.rawValue : nil,
            subNavKey: subNavKey,
            subNavigationGroups: orderedSubNavigationGroups,
            panelKey: panelKey,
            obstacles: chrome.frames.filter { $0.key != "title" }.map(\.value),
            keyboardHeight: keyboard.height,
            isShown: isChromeShown,
            onReorderTools: { order in preferences.setToolOrder(order) },
            onReorderSubNavigation: { order in
                if let subNavKey {
                    preferences.setSubNavigationOrder(order, for: subNavKey)
                }
            },
            panel: { key, orientation in panel(key, orientation) }
        )
    }

    @ViewBuilder
    private func panel(_ shownKey: String, _ orientation: NavOrientation) -> some View {
        if shownKey.hasPrefix(NavMetrics.pillPanelPrefix), let target = ColorTarget(key: String(shownKey.dropFirst(NavMetrics.pillPanelPrefix.count))), let main = variationMain {
            VariationPanel(colors: variationColors, main: main, selected: variationSlot ?? main, orientation: orientation, display: { Color(hex: Palette.inkOnPaper($0, style: paperStyle)) }) { variation in
                pickVariation(variation, for: target)
            }
        } else if let key = subNavKey, let target = ColorTarget(key: key) {
            ColorPanel(color: Palette.inkOnPaper(currentColor(target), style: paperStyle), isPicking: isColorPicking, onPick: { isColorPicking.toggle() }) { hex in
                applyColor(Palette.inkOnPaper(hex, style: paperStyle), to: target)
            }
        }
    }

    private func applyPickedColor(_ hex: String) {
        guard let key = subNavKey, let target = ColorTarget(key: key) else { return }
        applyColor(Palette.inkOnPaper(hex, style: paperStyle), to: target)
    }

    private static func share(_ value: Double, _ range: [Double]) -> Double {
        log(value / range[0]) / log(range[1] / range[0])
    }

    private static func value(_ share: Double, _ range: [Double]) -> Double {
        range[0] * pow(range[1] / range[0], share)
    }

    private static func previewDiameter(_ share: Double) -> CGFloat {
        previewDiameterRange.0 + (previewDiameterRange.1 - previewDiameterRange.0) * CGFloat(share)
    }

    private var orderedSubNavigationGroups: [SubNavigationGroup] {
        guard let key = subNavKey ?? lastSubNavKey else { return [] }
        let groups = subNavigationGroups(key)
        let order = preferences.subNavigationOrder(key)
        return order.compactMap { id in groups.first { $0.id == id } } + groups.filter { !order.contains($0.id) }
    }

    private func group<Content: View>(_ id: String, onCollapse: ((Bool) -> Bool)? = nil, @ViewBuilder content: @escaping (NavOrientation) -> Content) -> SubNavigationGroup {
        SubNavigationGroup(id: id, content: { orientation in AnyView(content(orientation)) }, onCollapse: onCollapse)
    }

    private func isCollapsed(_ id: String, count: Int) -> Bool {
        count > Self.collapsedGroupCount && preferences.isSubNavigationGroupCollapsed(id)
    }

    private func setCollapsed(_ isCollapsing: Bool, id: String, count: Int) -> Bool {
        guard count > Self.collapsedGroupCount, isCollapsed(id, count: count) != isCollapsing else { return false }
        withAnimation(Motion.powerThreeInOut(Motion.navigationSwitchMilliseconds * 2)) {
            preferences.setSubNavigationGroupCollapsed(isCollapsing, for: id)
        }
        return true
    }

    private func subNavigationGroups(_ key: String) -> [SubNavigationGroup] {
        switch key {
        case "pen":
            return inkGroups(.pen)
        case "marker":
            return inkGroups(.marker)
        case "eraser":
            return eraserGroups()
        case "text-color":
            return colourGroups(.text)
        case "selection-color":
            return colourGroups(.selection)
        case "text-style":
            return textStyleGroups()
        case "text-code":
            return textCodeGroups()
        case "text-snap":
            return textSnapGroups()
        default:
            return []
        }
    }

    private func stack(_ orientation: NavOrientation, spacing: CGFloat = 0) -> AnyLayout {
        orientation == .horizontal ? AnyLayout(HStackLayout(spacing: spacing)) : AnyLayout(VStackLayout(spacing: spacing))
    }

    private func inkGroups(_ tool: Tool) -> [SubNavigationGroup] {
        let range = Preferences.inkTokens(tool).widthRange ?? [0.2, 2]
        let width = preferences.width(tool)
        let inkColor = Color(hex: displayColor(tool)).opacity(max(0.6, Preferences.inkTokens(tool).opacity))
        let presets = preferences.widthPresets(tool)
        let sizesId = "\(tool.rawValue)-sizes"
        let areSizesCollapsed = isCollapsed(sizesId, count: presets.count)
        let shownPresets = areSizesCollapsed ? Array(presets.prefix(Self.collapsedGroupCount)) : presets
        return [
            group(sizesId, onCollapse: { isCollapsing in setCollapsed(isCollapsing, id: sizesId, count: presets.count) }) { orientation in
                let layout = stack(orientation)
                layout {
                    PresetStrip(items: shownPresets, orientation: orientation, onReorder: { reordered in
                        preferences.setWidthPresets(reordered + presets.dropFirst(shownPresets.count), for: tool)
                    }) { preset, lift in
                        SwatchButton(color: inkColor, diameter: Self.previewDiameter(Self.share(preset, range)), isSelected: Preferences.isSameWidth(preset, width), isSizePreset: true, orientation: orientation, ring: ("\(tool.rawValue)-size-ring", ringSpace), onSelect: { preferences.setWidth(preset, for: tool) }, onRemove: { preferences.removeWidthPreset(preset, for: tool) }, isMoving: lift.isMoving)
                            .transition(.elementLeave)
                    }
                    GroupEndButton(isCollapsed: areSizesCollapsed, isEnabled: areSizesCollapsed || !presets.contains { Preferences.isSameWidth($0, width) }, orientation: orientation) {
                        if areSizesCollapsed {
                            _ = setCollapsed(false, id: sizesId, count: presets.count)
                        } else {
                            preferences.addWidthPreset(width, for: tool)
                        }
                    }
                }
            },
        ] + colourGroups(.tool(tool))
    }

    private func colourGroups(_ target: ColorTarget) -> [SubNavigationGroup] {
        let tool = target.presetTool
        let current = currentColor(target)
        let colors = preferences.colorPresets(tool)
        let coloursId = "\(target.groupPrefix)-colours"
        let areColoursCollapsed = isCollapsed(coloursId, count: colors.count)
        let shownColors = areColoursCollapsed ? Array(colors.prefix(Self.collapsedGroupCount)) : colors
        let collapseColours = { (isCollapsing: Bool) -> Bool in
            guard setCollapsed(isCollapsing, id: coloursId, count: colors.count) else { return false }
            if isCollapsing, panelKey == Self.variationsKey(target) {
                closePanel()
            }
            return true
        }
        return [
            group(coloursId, onCollapse: collapseColours) { orientation in
                let layout = stack(orientation)
                layout {
                    PresetStrip(items: shownColors, orientation: orientation, isKeyedByPosition: true, onReorder: { reordered in
                        preferences.setColorPresets(reordered + colors.dropFirst(shownColors.count), for: tool)
                    }) { color, lift in
                        SwatchButton(color: Color(hex: Palette.inkOnPaper(color, style: paperStyle)), isSelected: color.uppercased() == current, orientation: orientation, ring: ("\(target.groupPrefix)-colour-ring", ringSpace), isPanelAnchor: isVariationAnchor(color, for: target), onSelect: { chooseColor(color, for: target) }, onRemove: { preferences.removeColorPreset(color, for: tool) }, isMoving: lift.isMoving)
                            .transition(.elementLeave)
                    }
                    GroupEndButton(isCollapsed: areColoursCollapsed, isEnabled: areColoursCollapsed || !colors.contains(current), orientation: orientation) {
                        if areColoursCollapsed {
                            _ = setCollapsed(false, id: coloursId, count: colors.count)
                        } else {
                            preferences.addColorPreset(current, for: tool)
                        }
                    }
                }
            },
            group("\(target.groupPrefix)-wheel") { orientation in
                WheelButton(isOpen: isWheelOpen, orientation: orientation, action: togglePanel)
            },
        ]
    }

    private func eraserGroups() -> [SubNavigationGroup] {
        [
            group("eraser-modes") { orientation in
                let layout = stack(orientation)
                layout {
                    NavIconButton(glyph: "erase_stroke", tint: Palette.destructive, isSelected: preferences.eraserMode == .stroke, orientation: orientation, ring: ("eraser-mode-ring", ringSpace)) {
                        preferences.setEraserMode(.stroke)
                    }
                    NavIconButton(glyph: "erase_area", tint: Palette.destructive, isSelected: preferences.eraserMode == .area, orientation: orientation, ring: ("eraser-mode-ring", ringSpace)) {
                        preferences.setEraserMode(.area)
                    }
                }
            },
        ]
    }

    private static let inlineStyleButtons: [(glyph: String, flag: WritableKeyPath<MarkdownStyle, Bool>)] = [
        ("bold", \.isBold),
        ("italic", \.isItalic),
        ("underline", \.isUnderlined),
        ("strikethrough", \.isStruck),
        ("underline_dashed", \.isDashedUnderlined),
        ("code", \.isCode),
    ]

    private static let lineStyleButtons: [(glyph: String, kind: MarkdownBlockKind)] = [
        ("heading", .heading),
        ("list_bullet", .bullet),
        ("list_numbered", .numbered),
    ]

    private func requestTextStyle(_ command: TextStyleCommand) {
        textStyleRequest = TextStyleRequest(serial: (textStyleRequest?.serial ?? 0) + 1, command: command)
    }

    private static func languageCaption(_ language: CodeLanguage) -> String {
        switch language {
        case .javascript: return "JS"
        case .csharp: return "C#"
        case .java: return "JAVA"
        case .python: return "PY"
        }
    }

    private func textCodeGroups() -> [SubNavigationGroup] {
        let state = textStyleState
        return [
            group("code-languages") { orientation in
                let layout = stack(orientation)
                layout {
                    ForEach(CodeLanguage.allCases, id: \.self) { language in
                        CaptionButton(caption: Self.languageCaption(language), isSelected: state.codeLanguage == language, ring: ("code-language-ring", ringSpace)) {
                            requestTextStyle(.code(language))
                        }
                        .accessibilityLabel(language.title)
                    }
                }
            },
            group("code-plain") { orientation in
                CaptionButton(caption: "Aa", isSelected: state.isPlainText, ring: ("code-language-ring", ringSpace)) {
                    requestTextStyle(.code(nil))
                }
                .accessibilityLabel("Normal text")
            },
        ]
    }

    private func textSnapGroups() -> [SubNavigationGroup] {
        let mode = preferences.textSnapMode
        return [
            group("text-snap-modes") { orientation in
                let layout = stack(orientation)
                layout {
                    NavIconButton(glyph: "snap_absolute", tint: Palette.accent, isSelected: mode == .absolute, orientation: orientation, ring: ("text-snap-ring", ringSpace)) {
                        preferences.setTextSnapMode(.absolute)
                    }
                    .accessibilityLabel("Absolute: snap to the page grid")
                    NavIconButton(glyph: "snap_relative", tint: Palette.accent, isSelected: mode == .relative, orientation: orientation, ring: ("text-snap-ring", ringSpace)) {
                        preferences.setTextSnapMode(.relative)
                    }
                    .accessibilityLabel("Relative: move in grid steps from where the block was")
                }
            },
        ]
    }

    private func textStyleGroups() -> [SubNavigationGroup] {
        let state = textStyleState
        return [
            group("text-inline-styles") { orientation in
                let layout = stack(orientation)
                layout {
                    ForEach(Self.inlineStyleButtons.indices, id: \.self) { index in
                        let button = Self.inlineStyleButtons[index]
                        NavIconButton(glyph: button.glyph, tint: Palette.edit, isSelected: state.style[keyPath: button.flag], orientation: orientation) {
                            requestTextStyle(.inline(button.flag))
                        }
                    }
                }
            },
            group("text-line-styles") { orientation in
                let layout = stack(orientation)
                layout {
                    ForEach(Self.lineStyleButtons.indices, id: \.self) { index in
                        let button = Self.lineStyleButtons[index]
                        NavIconButton(glyph: button.glyph, tint: Palette.edit, isSelected: state.lineKind == button.kind, orientation: orientation) {
                            requestTextStyle(.line(button.kind))
                        }
                    }
                }
            },
        ]
    }

    private func select(_ ids: [String]) {
        guard !ids.isEmpty else { return }
        selectionCommand = SelectionCommand(ids: ids, serial: (selectionCommand?.serial ?? 0) + 1)
    }

    private func showSelectionMenu(_ request: SelectionMenuRequest) {
        let page = library.page(pageId)
        let selected = page?.liveElements.filter { request.ids.contains($0.id) } ?? []
        let point = CGPoint(x: request.frame.maxX, y: request.frame.minY)
        let slots = MenuSlot.fromTokens(
            Tokens.shared.menus.selection,
            title: { action in
                switch action {
                case "cut": return "Cut"
                case "copy": return "Copy"
                case "duplicate": return "Duplicate"
                case "color": return "Colour"
                case "equal_width": return "Equal width"
                default: return action
                }
            },
            isEnabled: { action in
                switch action {
                case "color": return selected.contains { $0.type != .importPage }
                case "equal_width": return selected.contains { $0.type == .stroke }
                default: return !selected.isEmpty
                }
            },
            perform: { action in
                switch action {
                case "cut":
                    library.cutElements(request.ids, on: pageId)
                case "copy":
                    library.copyElements(request.ids, on: pageId)
                case "duplicate":
                    select(library.duplicate(request.ids, on: pageId))
                case "color":
                    showSelectionColors(for: selected)
                case "equal_width":
                    withAnimation(Motion.powerTwoOut(Motion.stateMilliseconds)) {
                        selectionMenu = request
                    }
                default:
                    break
                }
            }
        )
        menu.present(slots, at: point, title: "Selection")
    }

    private func showSelectionColors(for elements: [Element]) {
        selectionColorIds = elements.filter { $0.type != .importPage }.map(\.id)
        guard !selectionColorIds.isEmpty else { return }
        withAnimation(Motion.powerTwoOut(Motion.stateMilliseconds)) {
            panelKey = nil
            subNavKey = ColorTarget.selection.key
        }
    }

    private func showPageMenu(at point: CGPoint, pagePoint: Point) {
        let page = library.page(pageId)
        let isReadOnly = library.isReadOnly(pageId)
        let showsGuides = preferences.showsGuides
        let showsDividers = preferences.showsDividers
        let hasClipboard = !library.clipboard.isEmpty
        let heldImport = page?.liveElements.first { element in
            element.type == .importPage && PageRenderer.importRect(for: element)?.contains(CGPoint(x: pagePoint.x, y: pagePoint.y)) == true
        }
        let isImportInverted = heldImport.map { ImportImages.shared.isInverted($0, isDark: paperStyle == .dark) } ?? false
        let actions = ["paste", "expand_columns", "shrink_columns", "expand_rows", "shrink_rows", "toggle_guides", "toggle_dividers", "invert_import", "delete_page"]
        let slots = MenuSlot.fromTokens(
            Tokens.shared.menus.page.filter { actions.contains($0.action) },
            title: { action in
                switch action {
                case "paste": return "Paste"
                case "expand_columns": return "Add column"
                case "shrink_columns": return "Remove column"
                case "expand_rows": return "Add row"
                case "shrink_rows": return "Remove row"
                case "toggle_guides": return showsGuides ? "Guides off" : "Guides on"
                case "toggle_dividers": return showsDividers ? "Cell lines off" : "Cell lines on"
                case "invert_import": return isImportInverted ? "Original PDF" : "Invert PDF"
                case "delete_page": return "Delete note"
                default: return action
                }
            },
            isEnabled: { action in
                switch action {
                case "paste": return hasClipboard && page != nil && !isReadOnly
                case "expand_columns", "expand_rows": return page != nil && !isReadOnly
                case "shrink_columns": return !isReadOnly && (page?.extent.columns ?? 1) > 1
                case "shrink_rows": return !isReadOnly && (page?.extent.rows ?? 1) > 1
                case "toggle_dividers": return (page?.extent.cellCount ?? 1) > 1
                case "invert_import": return heldImport != nil && !isReadOnly
                case "delete_page": return page != nil
                default: return true
                }
            },
            perform: { action in
                switch action {
                case "paste":
                    select(library.paste(on: pageId, centredAt: pagePoint))
                case "expand_columns":
                    library.expand(pageId, columns: true)
                case "shrink_columns":
                    if let page {
                        library.removeCell(pageId, along: .columns, at: page.extent.cell(containing: pagePoint, along: .columns))
                    }
                case "expand_rows":
                    library.expand(pageId, columns: false)
                case "shrink_rows":
                    if let page {
                        library.removeCell(pageId, along: .rows, at: page.extent.cell(containing: pagePoint, along: .rows))
                    }
                case "toggle_guides":
                    preferences.setShowsGuides(!showsGuides)
                case "toggle_dividers":
                    preferences.setShowsDividers(!showsDividers)
                case "invert_import":
                    if let heldImport {
                        library.setInverted([heldImport.id], on: pageId, to: !isImportInverted)
                    }
                case "delete_page":
                    library.deletePage(pageId)
                    navigator.go(.notebook(notebookId))
                default:
                    break
                }
            }
        )
        menu.present(slots, at: point, title: "Note")
    }
}

private extension CanvasTool {
    var inkTool: Tool? {
        if case .ink(let tool) = self {
            return tool
        }
        return nil
    }
}

private struct KeyboardCommands: View {
    let onUndo: () -> Void
    let onRedo: () -> Void

    var body: some View {
        ZStack {
            Button("Undo", action: onUndo)
                .keyboardShortcut("z", modifiers: .command)
            Button("Redo", action: onRedo)
                .keyboardShortcut("z", modifiers: [.command, .shift])
        }
        .opacity(0)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct EraserEdges: Shape {
    var share: CGFloat

    var animatableData: CGFloat {
        get { share }
        set { share = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let reach = CGFloat(Tokens.shared.tools.eraser.edgeReach) * share
        var path = Path()
        path.addLines([CGPoint(x: rect.minX, y: rect.minY), CGPoint(x: rect.minX + reach, y: rect.minY), CGPoint(x: rect.minX, y: rect.minY + reach)])
        path.closeSubpath()
        path.addLines([CGPoint(x: rect.maxX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.minY + reach), CGPoint(x: rect.maxX - reach, y: rect.minY)])
        path.closeSubpath()
        path.addLines([CGPoint(x: rect.maxX, y: rect.maxY), CGPoint(x: rect.maxX - reach, y: rect.maxY), CGPoint(x: rect.maxX, y: rect.maxY - reach)])
        path.closeSubpath()
        path.addLines([CGPoint(x: rect.minX, y: rect.maxY), CGPoint(x: rect.minX, y: rect.maxY - reach), CGPoint(x: rect.minX + reach, y: rect.maxY)])
        path.closeSubpath()
        return path
    }
}
