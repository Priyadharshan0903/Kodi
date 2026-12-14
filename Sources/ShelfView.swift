import AppKit
import SwiftUI

@MainActor
final class LineState: ObservableObject {
    @Published var expanded = false
    @Published var transitioning = false
    @Published var fullHeight: CGFloat = 200
    @Published var visibleHeight: CGFloat = 200
}

/// AppKit can locate a card in the unfocused shelf before SwiftUI receives its first hover.
struct PreviewHitArea: NSViewRepresentable {
    let shot: Shot

    final class Area: NSView {
        var shot: Shot?
        func containsPointer(_ point: NSPoint, from view: NSView?) -> Bool {
            !isHiddenOrHasHiddenAncestor && bounds.intersection(visibleRect).contains(convert(point, from: view))
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewWillMove(toWindow newWindow: NSWindow?) {
            (window as? ShelfPanel)?.previewLayoutChanged?()
            (window as? ShelfPanel)?.previewAreas.remove(self)
            super.viewWillMove(toWindow: newWindow)
            (newWindow as? ShelfPanel)?.previewAreas.add(self)
        }

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            (window as? ShelfPanel)?.previewLayoutChanged?()
        }
    }

    func makeNSView(context: Context) -> Area { Area() }
    func updateNSView(_ view: Area, context: Context) { view.shot = shot }
}

struct ShelfActions {
    var settings: () -> Void = {}
    var fold: () -> Void = {}
    var chooseFolder: () -> Void = {}
    var interaction: (Bool) -> Void = { _ in }
    var search: () -> Void = {}
    var share: ([Shot]) -> Void = { _ in }
    var quickLook: (Shot) -> Void = { _ in }
}

extension Animation {
    /// A screenshot hanging up: it drops onto the line and swings a little before it settles.
    static var lineArrival: Animation { .spring(response: 0.55, dampingFraction: 0.5) }
    /// A screenshot leaving: it slips off the line and falls away, and the others close the gap.
    static var lineDeparture: Animation { .easeIn(duration: 0.28) }
}

/// A screenshot hanging from the line. At 0 it is just above the line, tipped and transparent;
/// at 1 it hangs at rest. A springy animation from 0 to 1 overshoots the angle, which reads as a swing.
struct HangEffect: ViewModifier {
    var progress: Double

    func body(content: Content) -> some View {
        content
            .rotationEffect(.degrees((1 - progress) * 10), anchor: .top)
            .offset(y: (1 - progress) * -28)
            .opacity(progress)
    }
}

/// A gentle swing from the peg, a degree each way. It runs from a timeline that pauses when the
/// swing is off, so turning Sway off or pointing at a screenshot always brings it to rest. (A
/// repeating SwiftUI animation keeps running after the value it animates stops changing.)
struct SwayEffect: ViewModifier {
    let active: Bool
    /// Gives each screenshot its own place in the swing, so they don't move in lockstep.
    let seed: String
    private static let period: Double = 5.2

    func body(content: Content) -> some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !active)) { context in
            content.rotationEffect(.degrees(active ? angle(at: context.date) : 0), anchor: .top)
        }
    }

    private func angle(at date: Date) -> Double {
        let offset = Double(seed.utf8.reduce(0) { ($0 &* 31 &+ Int($1)) % 997 }) / 997
        return sin((date.timeIntervalSinceReferenceDate / Self.period + offset) * 2 * .pi)
    }
}

/// A screenshot falling off the line: at 1 it has dropped below the line, turned, and faded out.
struct FallEffect: ViewModifier {
    var progress: Double

    func body(content: Content) -> some View {
        content
            .rotationEffect(.degrees(progress * 16), anchor: .topLeading)
            .offset(y: progress * 80)
            .opacity(1 - progress)
    }
}

extension AnyTransition {
    /// Used only when the store animates a change: arrivals and Put back hang up, Trash falls off.
    /// Screenshots that scroll into view or load with the line simply appear.
    static var lineCard: AnyTransition {
        .asymmetric(
            insertion: .modifier(active: HangEffect(progress: 0), identity: HangEffect(progress: 1)),
            removal: .modifier(active: FallEffect(progress: 1), identity: FallEffect(progress: 0)))
    }

    /// A newly chosen peg style drops onto the line.
    static var pegDrop: AnyTransition {
        .asymmetric(insertion: .offset(y: -16).combined(with: .opacity), removal: .opacity)
    }
}

/// Measurements, in points, for the controls that float over the line.
private enum ShelfLayout {
    /// Below this width, Jump to shot shows only its icon and the search field leaves less room.
    static let compactWidth: CGFloat = 600
    static let searchHeight: CGFloat = 28
    static let searchMaxWidth: CGFloat = 320
    /// Width the search field leaves free beside it for Jump to shot, in compact and full layouts.
    static let searchClearance: CGFloat = 260
    static let compactSearchClearance: CGFloat = 140
    /// Space between the search field and the bottom edge of the line.
    static let footerInset: CGFloat = 2
    /// Space between the lowest point of the wire and a message hung below it.
    static let messageBelowWire: CGFloat = 8
    /// Space between the curved "No matching screenshots" caption and the search field below it.
    static let searchBelowCaption: CGFloat = 10
    static let errorMaxWidth: CGFloat = 380
    static let errorLeading: CGFloat = 24
    static let errorTop: CGFloat = 40
    static let noticeHorizontalInset: CGFloat = 12
}

/// Nothing encloses the line: only the wire, attachments, and screenshots are drawn.
struct ShelfView: View {
    @ObservedObject var preferences: Preferences
    @ObservedObject var store: ScreenshotStore
    @ObservedObject var state: LineState
    var actions = ShelfActions()
    var body: some View {
        Group {
            if state.expanded || state.transitioning {
                ShelfBody(configuration: preferences.configuration, store: store, actions: actions)
            } else {
                Color.clear
            }
        }
        .frame(height: state.fullHeight)
        .offset(y: state.visibleHeight - state.fullHeight)
        .frame(height: max(1, state.visibleHeight), alignment: .top)
        .clipped()
    }
}

struct ShelfBody: View {
    let configuration: Configuration
    @ObservedObject var store: ScreenshotStore
    var actions = ShelfActions()
    @FocusState private var searchFieldFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false
    var body: some View {
        let visible = store.visibleShots
        let emptySearch = visible.isEmpty && store.isFiltering && store.error == nil
        ZStack(alignment: .topLeading) {
            ScreenshotStrip(configuration: configuration, shots: visible, handlers: handlers,
                            emptySearchMessage: emptySearch ? (store.pendingTextCount > 0 ? "Searching screenshots…" : "No matching screenshots") : nil)
            if let error = store.error {
                message {
                    Text(error).font(.system(size: 12)).lineLimit(3)
                    HStack {
                        Button("Retry") { store.reload() }
                        Button("Choose folder…", action: actions.chooseFolder)
                        Button("Hide", action: actions.fold)
                    }
                }
                .frame(maxWidth: ShelfLayout.errorMaxWidth, alignment: .leading)
                .padding(.leading, ShelfLayout.errorLeading).padding(.top, ShelfLayout.errorTop)
            } else if visible.isEmpty && !emptySearch {
                GeometryReader { geometry in
                    let wire = ShelfRail(sag: configuration.wireSag(for: geometry.size.width), hasCaption: false)
                    message(alignment: .center) {
                        if store.loading {
                            Text("Finding screenshots…")
                        } else {
                            Text("Your next screenshot will hang here.")
                            Button("Choose folder…", action: actions.chooseFolder)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, wire.centerY + ShelfLayout.messageBelowWire)
                }
            }
        }
        .overlay {
            GeometryReader { geometry in
                let width = geometry.size.width
                let compact = width < ShelfLayout.compactWidth
                let clearance = compact ? ShelfLayout.compactSearchClearance : ShelfLayout.searchClearance
                let searchWidth = min(ShelfLayout.searchMaxWidth, max(0, width - clearance))
                let halfSearch = ShelfLayout.searchHeight / 2
                let footerY = geometry.size.height - ShelfLayout.footerInset - halfSearch
                let rail = ShelfRail(sag: configuration.wireSag(for: width), hasCaption: emptySearch)
                // An empty search hangs the field just below the caption; otherwise it sits at the foot.
                let belowCaption = rail.centerY + ShelfLayout.searchBelowCaption + halfSearch
                let searchY = emptySearch ? belowCaption : footerY
                searchControl(width: searchWidth, matchCount: visible.count)
                    .position(x: width / 2, y: searchY)
                    .animation(configuration.animate && !reduceMotion ? .easeOut(duration: 0.16) : nil,
                               value: searchY)
            }
        }
        .padding(.bottom, store.undoNotice == nil ? 0 : ClotheslineGeometry.undoRowHeight)
        .overlay(alignment: .bottom) {
            if let text = store.undoNotice, store.canUndo {
                notice(text)
                    .padding(.horizontal, ShelfLayout.noticeHorizontalInset)
                    .frame(height: ClotheslineGeometry.undoRowHeight)
            }
        }
        .contextMenu {
            Button("Search screenshots…", action: actions.search)
            if !store.visibleShots.isEmpty {
                Button("Select all") { store.selectAll() }
            }
            if !store.selection.isEmpty {
                Button("Clear selection") { store.clearSelection() }
            }
            if store.canUndo {
                Button("Undo Move to Trash") { store.undoTrash() }
            }
            Divider()
            Button("Settings…", action: actions.settings)
            Button("Open screenshot folder") { NSWorkspace.shared.open(store.folder) }
            Button("Hide clothesline", action: actions.fold)
        }
        .onHover { inside in
            hovering = inside
            actions.interaction(inside)
        }
    }

    private var handlers: ShotActionHandlers {
        ShotActionHandlers(
            copiedID: store.copiedID, pinned: store.pinned, selection: store.selection,
            perform: { store.perform($0, action: $1) },
            click: { shot in
                store.click(
                    shot, action: configuration.clickAction.shotAction, modifiers: NSEvent.modifierFlags)
            },
            drag: store.dragProvider,
            trash: { store.trash([$0]) },
            trashTargets: { store.trash(store.targets(for: $0)) },
            copyTargets: { store.copy(store.targets(for: $0)) },
            setPinned: { store.setPinned(store.targets(for: $0), $1) },
            share: { actions.share(store.targets(for: $0)) },
            quickLook: { actions.quickLook($0) },
            toggleSelection: { store.select($0, extend: false) },
            hover: { store.hover($0, inside: $1) })
    }

    @ViewBuilder private func searchControl(width: CGFloat, matchCount: Int) -> some View {
        if store.searchActive {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search text in screenshots", text: $store.query)
                    .textFieldStyle(.plain)
                    .focused($searchFieldFocused)
                    // Runs when the field appears and on every later ⌃⌥F, even if it is already shown.
                    .task(id: store.searchRequest) { searchFieldFocused = true }
                    .onSubmit {
                        if let first = store.visibleShots.first { actions.quickLook(first) }
                    }
                    .onExitCommand { store.endSearch() }
                    .accessibilityLabel("Search screenshots")
                ZStack {
                    if store.pendingTextCount > 0 {
                        ProgressView().controlSize(.small)
                            .help("Reading text in \(store.pendingTextCount) screenshots")
                    } else if store.isFiltering && matchCount > 0 {
                        Text("\(matchCount)").monospacedDigit().foregroundStyle(.secondary)
                            .lineLimit(1).minimumScaleFactor(0.75)
                            .accessibilityLabel("\(matchCount) matches")
                    }
                }
                .frame(width: 32)
                Button {
                    store.endSearch()
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.plain).help("Close search").accessibilityLabel("Close search")
            }
            .font(.system(size: 12))
            .padding(.horizontal, 10)
            .frame(width: width, height: ShelfLayout.searchHeight)
            .background(.regularMaterial, in: Capsule())
        } else if hovering && !store.shots.isEmpty {
            Button(action: actions.search) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11, weight: .semibold))
                    .frame(width: 26, height: 26)
                    .background(.regularMaterial, in: Circle())
            }
            .buttonStyle(.plain)
            .help("Search text in screenshots (⌃⌥F)")
            .accessibilityLabel("Search screenshots")
        }
    }

    private func notice(_ text: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "trash").foregroundStyle(.secondary)
            Text(text).lineLimit(1).truncationMode(.middle)
            Button("Undo") { store.undoTrash() }
                .fixedSize()
                .help("Put back (⌘Z after clicking the line)")
        }
        .font(.system(size: 12))
        .padding(.horizontal, 12).padding(.vertical, 6)
        .background(.regularMaterial, in: Capsule())
        .help(text)
    }

    private func message<Content: View>(alignment: HorizontalAlignment = .leading, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: alignment, spacing: 8, content: content)
            .font(.system(size: 13)).padding(12)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
    }
}

/// Short status text follows the same parabola as the wire, with each letter tangent to it.
private struct WireCaption: View {
    let message: String
    let rail: ShelfRail
    let ink: Color
    let animate: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false

    var body: some View {
        Canvas { context, size in
            let letters = message.map {
                context.resolve(Text(verbatim: String($0)).font(.custom("AvenirNext-Medium", fixedSize: 14)).foregroundColor(ink))
            }
            let widths = letters.map { $0.measure(in: size).width }
            let spacing: CGFloat = 1
            let span = widths.reduce(0, +) + spacing * CGFloat(max(0, letters.count - 1))
            var x = (size.width - span) / 2
            for (letter, width) in zip(letters, widths) {
                let midX = x + width / 2
                let t = midX / max(1, size.width)
                var glyph = context
                glyph.translateBy(x: midX, y: rail.top + rail.drop(at: t) - 4)
                glyph.rotate(by: .radians(atan(4 * rail.sag * (1 - 2 * t) / max(1, size.width))))
                glyph.draw(letter, at: .zero, anchor: .bottom)
                x += width + spacing
            }
        }
        .shadow(color: ink == .white ? .black : .white, radius: 1.2, y: 0.5)
        .opacity(appeared || !animate || reduceMotion ? 1 : 0)
        .animation(animate && !reduceMotion ? .easeOut(duration: 0.22) : nil, value: appeared)
        .onAppear { appeared = true }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(message)
        .allowsHitTesting(false)
    }
}

struct ScreenshotStrip: View {
    let configuration: Configuration
    let shots: [Shot]
    @State private var hasOverflow = false
    var handlers = ShotActionHandlers()
    var emptySearchMessage: String?
    /// Seconds between screenshots hanging up one after another, or nil to show them at rest.
    var entranceStep: Double?
    var body: some View {
        GeometryReader { geometry in
            let viewportWidth = geometry.size.width
            let sag = configuration.wireSag(for: viewportWidth)
            let rail = ShelfRail(sag: sag, hasCaption: emptySearchMessage != nil)
            ScrollViewReader { reader in
                ZStack(alignment: .top) {
                    if configuration.rail != .none {
                        // A thin metal wire: a light body, a brighter top edge, and a soft shadow on the wallpaper.
                        rail
                            .stroke(Color(white: 0.62).opacity(configuration.railOpacity), lineWidth: 1.4)
                            .overlay {
                                rail
                                    .stroke(Color.white.opacity(configuration.railOpacity * 0.8), lineWidth: 0.5)
                                    .offset(y: -0.5)
                            }
                            .shadow(color: .black.opacity(configuration.railOpacity * 0.35), radius: 1.5, y: 1.5)
                            // The wire dissolves toward both display edges instead of ending abruptly.
                            .mask(edgeFade(width: viewportWidth, length: min(220, viewportWidth * 0.2)))
                            .allowsHitTesting(false)
                    }
                    ScrollView(.horizontal) {
                        LazyHStack(alignment: .top, spacing: configuration.spacing) {
                            ForEach(Array(shots.enumerated()), id: \.element.id) { index, shot in
                                card(shot, index: index)
                                    .frame(width: configuration.slotWidth, height: configuration.cardHeight, alignment: .top)
                                    .visualEffect { content, proxy in
                                        // Use the current on-screen position, so pegs stay on the wire while scrolling.
                                        var drop: CGFloat = 0
                                        if sag > 0 {
                                            let x = proxy.frame(in: .named("screenshotStrip")).midX
                                            let t = min(1, max(0, x / max(1, viewportWidth)))
                                            drop = rail.drop(at: t)
                                        }
                                        return content.offset(y: drop)
                                    }
                                    .transition(.lineCard)
                            }
                        }
                        .padding(.horizontal, 28)
                        .frame(minWidth: viewportWidth)
                        .onGeometryChange(for: Bool.self) { $0.size.width > viewportWidth + 1 } action: {
                            hasOverflow = $0
                        }
                        .padding(.top, 12).padding(.bottom, 18)
                    }
                    .scrollIndicators(.never, axes: .horizontal)
                    .mask(edgeFade(width: viewportWidth, length: 28))
                    .coordinateSpace(name: "screenshotStrip")
                    if let emptySearchMessage {
                        WireCaption(message: emptySearchMessage, rail: rail,
                                    ink: configuration.isLight ? .black : .white, animate: configuration.animate)
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    if hasOverflow {
                        Menu {
                            if shots.count <= 25 {
                                destinations(shots.indices, reader: reader)
                            } else {
                                ForEach(Array(stride(from: 0, to: shots.count, by: 25)), id: \.self) { start in
                                    let end = min(start + 25, shots.count)
                                    Menu("Shots \(start + 1)–\(end)") {
                                        destinations(start..<end, reader: reader)
                                    }
                                }
                            }
                        } label: {
                            if viewportWidth < ShelfLayout.compactWidth {
                                Label("Jump to shot", systemImage: "list.bullet").labelStyle(.iconOnly)
                            } else {
                                Text("Jump to shot")
                            }
                        }
                        .help("Jump to shot")
                        .fixedSize()
                        .padding(.trailing, 12)
                    }
                }
            }
        }
    }
    private func card(_ shot: Shot, index: Int) -> ScreenshotCard {
        // A short pause first, so the window is on screen before the first one moves.
        ScreenshotCard(
            shot: shot, configuration: configuration, handlers: handlers,
            entranceDelay: entranceStep.map { 0.25 + Double(index) * $0 })
    }

    private func destinations(_ indices: Range<Int>, reader: ScrollViewProxy) -> some View {
        ForEach(indices, id: \.self) { index in
            let shot = shots[index]
            Button("\(index + 1) · \(shot.url.lastPathComponent)") {
                reader.scrollTo(shot.id, anchor: .center)
            }
        }
    }

}

/// Opaque in the middle, fading to transparent over `length` points at each horizontal end.
private func edgeFade(width: CGFloat, length: CGFloat) -> LinearGradient {
    let fraction = min(0.45, max(0.001, length / max(1, width)))
    return LinearGradient(
        stops: [
            .init(color: .clear, location: 0), .init(color: .black, location: fraction),
            .init(color: .black, location: 1 - fraction), .init(color: .clear, location: 1),
        ], startPoint: .leading, endPoint: .trailing)
}

struct ShelfRail: Shape {
    let sag: CGFloat
    let hasCaption: Bool
    // Give the caption headroom on a straight wire or a narrow display.
    var top: CGFloat { hasCaption ? max(14, 26 - 0.7 * sag) : 14 }
    var centerY: CGFloat { top + sag }
    func drop(at fraction: CGFloat) -> CGFloat { 4 * sag * fraction * (1 - fraction) }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: 0, y: top))
        path.addQuadCurve(
            to: CGPoint(x: rect.width, y: top),
            control: CGPoint(x: rect.midX, y: top + 2 * sag))
        return path
    }
}

struct ScreenshotCard: View {
    let shot: Shot
    let configuration: Configuration
    var handlers = ShotActionHandlers()
    /// When set, the card starts off the line and hangs up after this many seconds.
    var entranceDelay: Double?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.displayScale) private var displayScale
    @State private var thumbnail: DecodedThumbnail?
    @State private var failed = false
    @State private var hovered = false
    @State private var hungUp = false
    /// Pointing at a screenshot lifts it toward you. Reduce Motion keeps only the darker shadow.
    private var lifts: Bool { configuration.animate && !reduceMotion }
    private var lifted: Bool { hovered && lifts }
    /// Extra shadow while pointed at, unless shadows are turned off.
    private var liftShadow: Double { hovered && configuration.shadow > 0 ? 0.12 : 0 }
    private var shadowDrop: Double { liftShadow > 0 ? 9 : 6 }
    private var radius: Double { configuration.frame == .photo ? 0 : configuration.cornerRadius }
    private var pixels: Int {
        let longestEdge = max(configuration.maximumImageWidth, configuration.imageHeight)
        return Int(ceil(longestEdge * displayScale / 64)) * 64
    }

    var body: some View {
        let service = ThumbnailService.shared
        let key = service.cacheKey(for: shot, pixels: pixels)
        let current = thumbnail?.cacheKey == key ? thumbnail : nil
        let ratio = current?.aspectRatio ?? service.knownAspectRatio(for: shot)
        let size = configuration.imageSize(aspectRatio: ratio)
        VStack(spacing: 0) {
            ZStack(alignment: .top) {
                imageButton(image: current?.image, size: size, showsFrame: ratio != nil || failed)
                    .overlay(alignment: .topLeading) {
                        if hovered {
                            Button(role: .destructive) {
                                handlers.trash(shot)
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundStyle(.white)
                                    .frame(width: 22, height: 22)
                                    .background(.ultraThinMaterial, in: Circle())
                                    .background(Circle().fill(Color.black.opacity(0.4)))
                                    .overlay(Circle().strokeBorder(Color.white.opacity(0.3), lineWidth: 0.5))
                                    .shadow(color: .black.opacity(0.35), radius: 3, y: 1)
                                    .frame(width: 32, height: 32)
                                    .contentShape(Circle())
                            }
                            .buttonStyle(.plain)
                            .help("Move to Trash")
                            .accessibilityLabel("Move \(shot.url.lastPathComponent) to Trash")
                            .padding(2)
                            .transition(.opacity.combined(with: .scale(scale: 0.7)))
                        }
                    }
                    .overlay(alignment: .topTrailing) {
                        if handlers.isPinned(shot) {
                            Image(systemName: "pin.fill")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(.white)
                                .rotationEffect(.degrees(45))
                                .frame(width: 20, height: 20)
                                .background(Circle().fill(Color(red: 0.86, green: 0.42, blue: 0.16)))
                                .overlay(Circle().strokeBorder(Color.white.opacity(0.7), lineWidth: 1))
                                .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
                                .padding(5)
                                .help("Pinned: stays on the line")
                                .accessibilityLabel("Pinned")
                                .allowsHitTesting(false)
                        }
                    }
                    .overlay(alignment: .bottomTrailing) {
                        if handlers.isSelected(shot) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 18))
                                .symbolRenderingMode(.palette)
                                .foregroundStyle(.white, Color.accentColor)
                                .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
                                .padding(5)
                                .accessibilityLabel("Selected")
                                .allowsHitTesting(false)
                        }
                    }
                    .animation(lifts ? .snappy(duration: 0.18) : nil) {
                        $0.scaleEffect(lifted ? 1.03 : 1, anchor: .top)
                    }
                    .padding(.top, configuration.attachmentHeight)
                // A new peg style drops onto the line when it is chosen in Settings.
                Attachment(style: configuration.attachment, scale: configuration.clipScale)
                    .id(configuration.attachment)
                    .transition(.pegDrop)
                    .offset(y: -5).allowsHitTesting(false)
            }
            if configuration.showNames {
                Text(shot.url.deletingPathExtension().lastPathComponent)
                    .font(.system(size: 11)).foregroundStyle(configuration.secondaryInk)
                    .lineLimit(1).truncationMode(.middle).frame(width: size.width).padding(.top, 8)
            }
        }
        .frame(width: size.width + 2 * configuration.frameInset)
        .modifier(SwayEffect(active: configuration.sway && !reduceMotion && !hovered, seed: shot.url.path))
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: handlers.copiedID)
        .modifier(HangEffect(progress: entranceDelay == nil || hungUp ? 1 : 0))
        .task(id: entranceDelay == nil) {
            guard let entranceDelay, !hungUp else { return }
            try? await Task.sleep(for: .seconds(entranceDelay))
            guard !Task.isCancelled else { return }
            withAnimation(.lineArrival) { hungUp = true }
        }
        .onHover { inside in
            hovered = inside
            handlers.hover(shot, inside)
        }
        .onAppear {
            if let cached = service.cachedThumbnail(forKey: key) {
                thumbnail = cached
            }
        }
        .task(id: key) {
            guard thumbnail?.cacheKey != key else { return }
            failed = false
            let result = await service.load(shot, pixels: pixels)
            guard !Task.isCancelled else { return }
            thumbnail = result
            failed = result == nil
        }
        .onDisappear {
            thumbnail = nil
        }
    }

    private func imageButton(image: CGImage?, size: CGSize, showsFrame: Bool) -> some View {
        let imageShape = RoundedRectangle(cornerRadius: max(0, radius - configuration.frameInset), style: .continuous)
        let outerShape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return Button {
            if let click = handlers.click {
                click(shot)
            } else {
                handlers.perform(shot, configuration.clickAction.shotAction)
            }
        } label: {
            ZStack(alignment: .top) {
                if let image {
                    // Aspect-fit without an artificial white mat, preserving the complete screenshot.
                    Image(decorative: image, scale: 1).resizable().scaledToFit().frame(
                        maxWidth: .infinity, maxHeight: .infinity, alignment: .top
                    )
                    .clipShape(imageShape)
                    .opacity(configuration.imageOpacity)
                } else {
                    imageShape.fill(configuration.ink.opacity(0.07))
                    Image(systemName: failed ? "photo.badge.exclamationmark" : "photo")
                        .foregroundStyle(configuration.secondaryInk)
                }
            }
            .frame(width: size.width, height: size.height)
            .padding(configuration.frameInset)
            .background(configuration.frame == .photo ? Color.white : .clear)
            .background {
                if configuration.frame == .rim {
                    outerShape.strokeBorder(Color(white: 0.25).opacity(0.48), lineWidth: configuration.frameInset)
                }
            }
            .overlay {
                if configuration.frame != .photo {
                    outerShape.strokeBorder(
                        LinearGradient(
                            colors: [
                                .white.opacity(hovered ? 0.6 : 0.36), .white.opacity(hovered ? 0.2 : 0.08),
                            ],
                            startPoint: .top, endPoint: .bottom),
                        lineWidth: 1)
                }
            }
            .overlay {
                if configuration.frame == .outline {
                    RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(
                        configuration.ink.opacity(0.4), lineWidth: 1)
                }
            }
            // Keep the blur fixed as cards pass under the pointer during a swipe: pointing at a card
            // deepens its shadow by changing only the color and offset, never the radius.
            .shadow(color: .black.opacity(configuration.shadow + liftShadow), radius: 11, y: shadowDrop)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: hovered)
            .overlay {
                if handlers.isSelected(shot) {
                    RoundedRectangle(cornerRadius: radius + 3, style: .continuous)
                        .strokeBorder(Color.accentColor, lineWidth: 3)
                        .padding(-3)
                }
            }
            // A cold thumbnail has no aspect ratio yet. Wait for its real bounds before drawing an edge.
            .opacity(showsFrame ? 1 : 0)
            .overlay(alignment: .top) {
                if !showsFrame {
                    Image(systemName: "photo").foregroundStyle(configuration.secondaryInk)
                        .padding(.top, 6).accessibilityHidden(true)
                }
            }
            .contentShape(Rectangle())
            .overlay {
                if handlers.copiedID == shot.url {
                    Label("Copied", systemImage: "checkmark")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .background(.ultraThinMaterial, in: Capsule())
                        .background(Capsule().fill(Color.black.opacity(0.45)))
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.25), lineWidth: 0.5))
                        .transition(.opacity.combined(with: .scale(scale: 0.85)))
                }
            }
        }
        .buttonStyle(.plain)
        .background {
            if handlers.quickLook != nil { PreviewHitArea(shot: shot) }
        }
        .accessibilityLabel(
            "\(configuration.clickAction.title) \(shot.url.lastPathComponent)"
        )
        .accessibilityAction(named: "Move to Trash") { handlers.trash(shot) }
        .accessibilityAction(named: pinActionName) {
            handlers.setPinned?(shot, !handlers.isPinned(shot))
        }
        .accessibilityAddTraits(handlers.isSelected(shot) ? .isSelected : [])
        .help(shot.url.lastPathComponent)
        .onDrag {
            guard image != nil else { return NSItemProvider() }
            return handlers.drag(shot)
        }
        .contextMenu { menu }
    }

    private var pinActionName: String { handlers.isPinned(shot) ? "Unpin" : "Pin" }

    @ViewBuilder private var menu: some View {
        let count = handlers.targetCount(shot)
        let several = count > 1
        Button("Open") { handlers.perform(shot, .open) }
        if let quickLook = handlers.quickLook {
            Button("Quick Look") { quickLook(shot) }
        }
        Button("Show in Finder") { handlers.perform(shot, .reveal) }
        if several, let copyTargets = handlers.copyTargets {
            Button("Copy \(count) files") { copyTargets(shot) }
        } else {
            Button("Copy image") { handlers.perform(shot, .copyImage) }
            Button("Copy file") { handlers.perform(shot, .copyFile) }
        }
        if let share = handlers.share {
            let shareTitle: String = several ? "Share \(count) screenshots…" : "Share…"
            Button(shareTitle) { share(shot) }
        }
        if handlers.setPinned != nil || handlers.toggleSelection != nil {
            Divider()
        }
        if let setPinned = handlers.setPinned {
            let pinned = handlers.isPinned(shot)
            let verb: String = pinned ? "Unpin" : "Pin"
            let pinTitle: String = several ? "\(verb) \(count) screenshots" : verb
            Button(pinTitle) { setPinned(shot, !pinned) }
        }
        if let toggleSelection = handlers.toggleSelection {
            let selectTitle: String = handlers.isSelected(shot) ? "Deselect" : "Select"
            Button(selectTitle) { toggleSelection(shot) }
        }
        Divider()
        let trashTitle: String = several ? "Move \(count) screenshots to Trash" : "Move to Trash"
        Button(trashTitle, role: .destructive) {
            if let trashTargets = handlers.trashTargets {
                trashTargets(shot)
            } else {
                handlers.trash(shot)
            }
        }
    }

}

struct Attachment: View {
    let style: AttachmentStyle
    let scale: Double
    var body: some View {
        Group {
            switch style {
            case .wood: Clip().offset(y: 6)
            case .tab:
                RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color(white: 0.98), Color(white: 0.80)], startPoint: .leading,
                            endPoint: .trailing)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 5.5, style: .continuous).strokeBorder(
                            Color.black.opacity(0.18), lineWidth: 0.5)
                    )
                    .overlay(alignment: .top) {
                        Capsule().fill(Color(white: 0.45).opacity(0.7)).frame(width: 6, height: 1.6).padding(
                            .top, 9)
                    }
                    .shadow(color: .black.opacity(0.3), radius: 1.5, y: 1)
                    .frame(width: 11, height: 26)
            case .binder:
                VStack(spacing: -3) {
                    RoundedRectangle(cornerRadius: 3)
                        .stroke(Color(white: 0.08), lineWidth: 3.2)
                        .overlay {
                            RoundedRectangle(cornerRadius: 3).stroke(Color(white: 0.85), lineWidth: 1.5)
                        }
                        .frame(width: 12, height: 17)
                    UnevenRoundedRectangle(
                        topLeadingRadius: 2, bottomLeadingRadius: 4, bottomTrailingRadius: 4,
                        topTrailingRadius: 2
                    )
                    .fill(Color(white: 0.16))
                    .overlay {
                        UnevenRoundedRectangle(
                            topLeadingRadius: 2, bottomLeadingRadius: 4, bottomTrailingRadius: 4,
                            topTrailingRadius: 2
                        )
                        .strokeBorder(Color(white: 0.76), lineWidth: 1.1)
                    }
                    .overlay(alignment: .top) {
                        Rectangle().fill(Color.white.opacity(0.65)).frame(height: 1).padding(.horizontal, 3)
                    }
                    .frame(width: 25, height: 16)
                }
                .shadow(color: .black.opacity(0.3), radius: 1, y: 1)
            case .none: Color.clear.frame(width: 1, height: 1)
            }
        }
        .frame(width: 30, height: style.baseHeight, alignment: .top)
        .scaleEffect(scale, anchor: .top)
        .frame(width: 30, height: style.baseHeight * scale, alignment: .top)
    }
}
