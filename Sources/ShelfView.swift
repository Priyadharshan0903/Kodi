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
                    perform: { store.perform($0, action: $1) }, drag: store.dragProvider, trash: store.trash))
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
    var centersShortCollection = false
    var handlers = ShotActionHandlers()
    var body: some View {
        let curved = configuration.rail == .curved
        GeometryReader { geometry in
            let viewportWidth = geometry.size.width
            ZStack(alignment: .top) {
                if configuration.rail != .none {
                    ShelfRail(curved: configuration.rail == .curved)
                        .stroke(Color.white.opacity(configuration.railOpacity * 0.6), lineWidth: 2.8)
                        .offset(y: 0.8)
                        .overlay {
                            ShelfRail(curved: configuration.rail == .curved)
                                .stroke(Color(white: 0.18).opacity(configuration.railOpacity), lineWidth: 1.5)
                        }
                        .allowsHitTesting(false)
                }
                ScrollView(.horizontal) {
                    LazyHStack(alignment: .top, spacing: configuration.spacing) {
                        ForEach(shots) { shot in
                            ScreenshotCard(shot: shot, configuration: configuration, handlers: handlers)
                                .visualEffect { content, proxy in
                                    // Use the current on-screen position, so pegs stay on the wire while scrolling.
                                    let x = proxy.frame(in: .named("screenshotStrip")).midX
                                    let t = min(1, max(0, x / max(1, viewportWidth)))
                                    return content.offset(y: curved ? 88 * t * (1 - t) : 0)
                                }
                        }
                    }
                    .frame(minWidth: viewportWidth, alignment: centersShortCollection ? .center : .leading)
                    .padding(.top, 12).padding(.bottom, 18)
                }
                .scrollIndicators(.hidden)
                .coordinateSpace(name: "screenshotStrip")
            }
        }
    }
}

struct ShelfRail: Shape {
    let curved: Bool
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: 0, y: 14))
        if curved {
            path.addQuadCurve(to: CGPoint(x: rect.width, y: 14), control: CGPoint(x: rect.midX, y: 58))
        } else {
            path.addLine(to: CGPoint(x: rect.width, y: 14))
        }
        return path
    }
}

struct ScreenshotCard: View {
    let shot: Shot
    let configuration: Configuration
    var handlers = ShotActionHandlers()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.displayScale) private var displayScale
    @State private var thumbnail: NSImage?
    @State private var failed = false
    @State private var hovered = false
    @State private var swinging = false
    private var width: Double {
        let ratio = thumbnail.map { $0.size.width / max(1, $0.size.height) } ?? 1.48
        return configuration.imageHeight * min(2.4, max(0.5, ratio))
    }
    private var radius: Double { configuration.frame == .photo ? 0 : configuration.cornerRadius }
    private var pixels: Int { Int(ceil(configuration.imageHeight * 2.4 * displayScale / 64)) * 64 }

    var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .top) {
                imageButton
                    .overlay(alignment: .topTrailing) {
                        if hovered {
                            Button(role: .destructive) {
                                handlers.trash(shot)
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 22))
                                    .symbolRenderingMode(.palette)
                                    .foregroundStyle(.white, .red)
                                    .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
                                    .frame(width: 28, height: 28)
                                    .contentShape(Circle())
                            }
                            .buttonStyle(.plain)
                            .help("Move to Trash")
                            .accessibilityLabel("Move \(shot.url.lastPathComponent) to Trash")
                            .padding(3)
                        }
                    }
                    .padding(.top, configuration.attachmentHeight)
                Attachment(style: configuration.attachment, scale: configuration.clipScale)
                    .offset(y: -5).allowsHitTesting(false)
            }
            if configuration.showNames {
                Text(shot.url.deletingPathExtension().lastPathComponent)
                    .font(.system(size: 11)).foregroundStyle(configuration.secondaryInk)
                    .lineLimit(1).truncationMode(.middle).frame(width: width).padding(.top, 8)
            }
        }
        .frame(width: width + (configuration.frame == .photo ? configuration.paperWidth * 2 : 0))
        .rotationEffect(
            .degrees(configuration.sway && !reduceMotion && !hovered ? (swinging ? 1 : -1) : 0), anchor: .top
        )
        .onHover { hovered = $0 }
        .task(id: "\(shot.revision)|\(pixels)") {
            failed = false
            let result = await ThumbnailService.shared.load(shot, pixels: pixels)
            guard !Task.isCancelled else { return }
            thumbnail = result.map {
                NSImage(cgImage: $0.image, size: NSSize(width: $0.image.width, height: $0.image.height))
            }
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

    private var imageButton: some View {
        Button {
            handlers.perform(shot, .open)
        } label: {
            ZStack(alignment: .top) {
                if let thumbnail {
                    // Aspect-fit without an artificial white mat, preserving the complete screenshot.
                    Image(nsImage: thumbnail).resizable().scaledToFit().frame(
                        maxWidth: .infinity, maxHeight: .infinity, alignment: .top
                    )
                    .clipShape(RoundedRectangle(cornerRadius: radius))
                    .opacity(configuration.imageOpacity)
                } else {
                    RoundedRectangle(cornerRadius: radius).fill(configuration.ink.opacity(0.07))
                    Image(systemName: failed ? "photo.badge.exclamationmark" : "photo")
                        .foregroundStyle(configuration.secondaryInk)
                }
            }
            .frame(width: width, height: configuration.imageHeight)
            .padding(configuration.frame == .photo ? configuration.paperWidth : 0)
            .background(configuration.frame == .photo ? Color.white : .clear)
            .overlay {
                if configuration.frame == .outline {
                    RoundedRectangle(cornerRadius: radius).strokeBorder(
                        configuration.ink.opacity(0.4), lineWidth: 1)
                }
            }
            .overlay {
                if hovered {
                    RoundedRectangle(cornerRadius: radius).strokeBorder(
                        configuration.ink.opacity(0.5), lineWidth: 1)
                }
            }
            .shadow(color: .black.opacity(configuration.shadow), radius: 4, y: 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Open \(shot.url.lastPathComponent)")
        .accessibilityAction(named: "Move to Trash") { handlers.trash(shot) }
        .help(shot.url.lastPathComponent)
        .onDrag {
            guard thumbnail != nil, !failed else { return NSItemProvider() }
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
                RoundedRectangle(cornerRadius: 2).fill(Color(white: 0.66))
                    .overlay(alignment: .leading) {
                        Rectangle().fill(Color.white.opacity(0.3)).frame(width: 1).padding(.vertical, 3)
                    }
                    .frame(width: 10, height: 26)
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
