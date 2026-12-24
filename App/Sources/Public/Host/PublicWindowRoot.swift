import SwiftUI

struct PublicWindowRoot: View {
    let host: ProjectorHost
    let session: EventSession

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            let fit = PublicCanvas.fit(in: proxy.size)
            content
                .frame(width: PublicCanvas.size.width, height: PublicCanvas.size.height)
                .clipped()
                .scaleEffect(fit.scale)
                .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .background(Theme.color(.navyDeep))
        .ignoresSafeArea()
    }

    @ViewBuilder
    private var content: some View {
        if host.showsTestPattern, let screen = host.shownScreen {
            TestPatternView(laneCount: session.engine?.snapshot.settings.laneCount ?? 4, screen: screen)
        } else if let display = session.display {
            PublicSceneStack(display: display, reduceMotion: reduceMotion)
        } else {
            NoEventScene()
        }
    }
}

private struct PublicSceneStack: View {
    let display: PublicDisplayController
    let reduceMotion: Bool

    var body: some View {
        let identity = display.sceneIdentity
        ZStack {
            PublicSceneFactory(snapshot: display.snapshot, photos: display.photos, logo: display.logoImage())
                .scene(for: display)
                .id(identity)
                .transition(.opacity)
        }
        .animation(SceneFade.animation(reduceMotion: reduceMotion), value: identity)
        .focusable()
        .focusEffectDisabled()
        .onKeyPress(keys: [.space, .return, .leftArrow, .rightArrow, .upArrow, .downArrow]) { press in
            guard let key = Self.key(for: press.key) else { return .ignored }
            return display.handle(key) ? .handled : .ignored
        }
    }

    private static func key(for key: KeyEquivalent) -> DesignAwardsPager.Key? {
        switch key {
        case .space, .return: .space
        case .leftArrow: .leftArrow
        case .rightArrow: .rightArrow
        case .upArrow: .upArrow
        case .downArrow: .downArrow
        default: nil
        }
    }
}

private struct NoEventScene: View {
    var body: some View {
        Text("Worthy Derby")
            .font(CondensedFont.font(size: 108))
            .foregroundStyle(Theme.color(.cream))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.color(.navyDeep))
    }
}
