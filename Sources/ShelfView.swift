import AppKit
import SwiftUI

@MainActor
final class LineState: ObservableObject {
    @Published var expanded = false
    @Published var transitioning = false
    @Published var fullHeight: CGFloat = 200
    @Published var visibleHeight: CGFloat = 200
}

struct ShelfActions {
    var settings: () -> Void = {}
    var fold: () -> Void = {}
    var chooseFolder: () -> Void = {}
    var interaction: (Bool) -> Void = { _ in }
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
    var body: some View {
        ZStack(alignment: .topLeading) {
            ScreenshotStrip(
                configuration: configuration, shots: store.shots,
                handlers: ShotActionHandlers(
                    copiedID: store.copiedID, perform: { store.perform($0, action: $1) },
                    drag: store.dragProvider, trash: store.trash))
            if let error = store.error {
                message {
                    Text(error).font(.system(size: 12)).lineLimit(3)
                    HStack {
                        Button("Retry") { store.reload() }
                        Button("Choose folder…", action: actions.chooseFolder)
                        Button("Hide", action: actions.fold)
                    }
                }
            } else if store.shots.isEmpty {
                message {
                    if store.loading {
                        Text("Finding screenshots…")
                    } else {
                        Text("Your next screenshot will hang here.")
                        Button("Choose folder…", action: actions.chooseFolder)
                    }
                }
            }
        }
        .contextMenu {
            Button("Settings…", action: actions.settings)
            Button("Open screenshot folder") { NSWorkspace.shared.open(store.folder) }
            Button("Hide clothesline", action: actions.fold)
        }
        .onHover(perform: actions.interaction)
    }
    private func message<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8, content: content)
            .font(.system(size: 13)).padding(12)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
            .frame(maxWidth: 380, alignment: .leading).padding(.leading, 24).padding(.top, 40)
    }
}

struct ScreenshotStrip: View {
    let configuration: Configuration
    let shots: [Shot]
    @State private var hasOverflow = false
    var handlers = ShotActionHandlers()
    var body: some View {
        let curved = configuration.rail == .curved
        GeometryReader { geometry in
            let viewportWidth = geometry.size.width
            ScrollViewReader { reader in
                ZStack(alignment: .top) {
                    if configuration.rail != .none {
                        // A thin metal wire: a light body, a brighter top edge, and a soft shadow on the wallpaper.
                        ShelfRail(curved: configuration.rail == .curved)
                            .stroke(Color(white: 0.62).opacity(configuration.railOpacity), lineWidth: 1.4)
                            .overlay {
                                ShelfRail(curved: configuration.rail == .curved)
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
                            ForEach(shots) { shot in
                                ScreenshotCard(shot: shot, configuration: configuration, handlers: handlers)
                                    .visualEffect { content, proxy in
                                        // Use the current on-screen position, so pegs stay on the wire while scrolling.
                                        var drop: CGFloat = 0
                                        if curved {
                                            let x = proxy.frame(in: .named("screenshotStrip")).midX
                                            let t = min(1, max(0, x / max(1, viewportWidth)))
                                            drop = 4 * Configuration.wireSag * t * (1 - t)
                                        }
                                        return content.offset(y: drop)
                                    }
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
                }
                .overlay(alignment: .bottomTrailing) {
                    if hasOverflow {
                        Menu("Jump to shot") {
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
                        }
                        .fixedSize()
                        .padding(.trailing, 12)
                    }
                }
            }
        }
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
    let curved: Bool
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: 0, y: 14))
        if curved {
            path.addQuadCurve(
                to: CGPoint(x: rect.width, y: 14),
                control: CGPoint(x: rect.midX, y: 14 + 2 * Configuration.wireSag))
        } else {
            path.addLine(to: CGPoint(x: rect.width, y: 14))
        }
        return path
    }
}

enum CardFit {
    /// Wide and tall captures are fitted inside a box limited to 0.5–2.4 times the image height. The result
    /// keeps the picture's own aspect ratio, so nothing (border, shadow, frame) extends past the image.
    /// Without a decoded image, a placeholder box is returned.
    static func size(ratio: Double?, imageHeight: Double) -> (width: Double, height: Double) {
        let ratio = ratio.map { max(0.01, $0) }
        let boxWidth = imageHeight * min(2.4, max(0.5, ratio ?? 1.48))
        guard let ratio else { return (boxWidth, imageHeight) }
        return (min(boxWidth, imageHeight * ratio), min(imageHeight, boxWidth / ratio))
    }
}

struct ScreenshotCard: View {
    let shot: Shot
    let configuration: Configuration
    var handlers = ShotActionHandlers()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.displayScale) private var displayScale
    @State private var thumbnail: DecodedThumbnail?
    @State private var failed = false
    @State private var hovered = false
    @State private var swinging = false
    private var radius: Double { configuration.frame == .photo ? 0 : configuration.cornerRadius }
    private var pixels: Int { Int(ceil(configuration.imageHeight * 2.4 * displayScale / 64)) * 64 }

    var body: some View {
        let service = ThumbnailService.shared
        let key = service.cacheKey(for: shot, pixels: pixels)
        let current = thumbnail?.cacheKey == key ? thumbnail : nil
        let size = CardFit.size(
            ratio: current?.aspectRatio ?? service.knownAspectRatio(for: shot),
            imageHeight: configuration.imageHeight)
        VStack(spacing: 0) {
            ZStack(alignment: .top) {
                imageButton(image: current?.image, size: size)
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
                    .padding(.top, configuration.attachmentHeight)
                Attachment(style: configuration.attachment, scale: configuration.clipScale)
                    .offset(y: -5).allowsHitTesting(false)
            }
            if configuration.showNames {
                Text(shot.url.deletingPathExtension().lastPathComponent)
                    .font(.system(size: 11)).foregroundStyle(configuration.secondaryInk)
                    .lineLimit(1).truncationMode(.middle).frame(width: size.width).padding(.top, 8)
            }
        }
        .frame(width: size.width + (configuration.frame == .photo ? configuration.paperWidth * 2 : 0))
        .scaleEffect(hovered && !reduceMotion ? 1.03 : 1, anchor: .top)
        .rotationEffect(
            .degrees(configuration.sway && !reduceMotion && !hovered ? (swinging ? 1 : -1) : 0), anchor: .top
        )
        .animation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.78), value: hovered)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: handlers.copiedID)
        .onHover { hovered = $0 }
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
            swinging = false
        }
        .task(id: configuration.sway && !reduceMotion) {
            swinging = false
            if configuration.sway && !reduceMotion {
                withAnimation(.easeInOut(duration: 2.6).repeatForever(autoreverses: true)) { swinging = true }
            }
        }
    }

    private func imageButton(image: CGImage?, size: (width: Double, height: Double)) -> some View {
        Button {
            handlers.perform(shot, configuration.clickAction.shotAction)
        } label: {
            ZStack(alignment: .top) {
                if let image {
                    // Aspect-fit without an artificial white mat, preserving the complete screenshot.
                    Image(decorative: image, scale: 1).resizable().scaledToFit().frame(
                        maxWidth: .infinity, maxHeight: .infinity, alignment: .top
                    )
                    .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
                    .opacity(configuration.imageOpacity)
                } else {
                    RoundedRectangle(cornerRadius: radius, style: .continuous).fill(
                        configuration.ink.opacity(0.07))
                    Image(systemName: failed ? "photo.badge.exclamationmark" : "photo")
                        .foregroundStyle(configuration.secondaryInk)
                }
            }
            .frame(width: size.width, height: size.height)
            .padding(configuration.frame == .photo ? configuration.paperWidth : 0)
            .background(configuration.frame == .photo ? Color.white : .clear)
            .overlay {
                // A glass-like rim keeps dark and light screenshots crisp against any wallpaper.
                if configuration.frame != .photo {
                    RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(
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
            // Keep the blur fixed as cards pass under the pointer during a swipe.
            .shadow(color: .black.opacity(configuration.shadow), radius: 11, y: 6)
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
        .accessibilityLabel(
            "\(configuration.clickAction == .open ? "Open" : configuration.clickAction.rawValue) \(shot.url.lastPathComponent)"
        )
        .accessibilityAction(named: "Move to Trash") { handlers.trash(shot) }
        .help(shot.url.lastPathComponent)
        .onDrag {
            guard image != nil else { return NSItemProvider() }
            return handlers.drag(shot)
        }
        .contextMenu {
            Button("Open") { handlers.perform(shot, .open) }
            Button("Show in Finder") { handlers.perform(shot, .reveal) }
            Button("Copy image") { handlers.perform(shot, .copyImage) }
            Button("Copy file") { handlers.perform(shot, .copyFile) }
            Divider()
            Button("Move to Trash", role: .destructive) { handlers.trash(shot) }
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
