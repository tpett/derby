import CoreGraphics
import Testing

@testable import ProjectorCore

private let laptop = ScreenInfo(
    id: DisplayID(uuid: "AAAAAAAA-0000-0000-0000-000000000001"), name: "Built-in",
    frame: CGRect(x: 0, y: 0, width: 1512, height: 982), isMain: true)
private let projector = ScreenInfo(
    id: DisplayID(uuid: "BBBBBBBB-0000-0000-0000-000000000002"), name: "Projector",
    frame: CGRect(x: 1512, y: -98, width: 1920, height: 1080), isMain: false)
private let tv = ScreenInfo(
    id: DisplayID(uuid: "CCCCCCCC-0000-0000-0000-000000000003"), name: "TV",
    frame: CGRect(x: -1920, y: 0, width: 1920, height: 1080), isMain: false)

@Suite struct DisplayIDTests {
    @Test func uuidIsCaseAndWhitespaceInsensitive() {
        #expect(DisplayID(uuid: " bbbbbbbb-0000-0000-0000-000000000002\n") == projector.id)
    }
}

@Suite struct ResolveScreenTests {
    @Test func rememberedScreenWinsEvenWhenOthersExist() {
        let result = resolveScreen(remembered: tv.id, in: [laptop, projector, tv])
        #expect(result == .remembered(tv))
    }

    @Test func rememberedScreenIsFoundAfterReorderingOfTheScreenList() {
        #expect(resolveScreen(remembered: projector.id, in: [tv, projector, laptop]) == .remembered(projector))
        #expect(resolveScreen(remembered: projector.id, in: [laptop, tv, projector]) == .remembered(projector))
    }

    @Test func explicitlyRememberedMainScreenIsHonoured() {
        #expect(resolveScreen(remembered: laptop.id, in: [laptop, projector]) == .remembered(laptop))
    }

    @Test func missingScreenFallsBackToFirstNonMainScreen() {
        let gone = DisplayID(uuid: "DDDDDDDD-0000-0000-0000-000000000004")
        let result = resolveScreen(remembered: gone, in: [laptop, tv, projector])
        #expect(result == .fallback(tv, missing: gone))
    }

    @Test func nothingRememberedFallsBackToFirstNonMainScreen() {
        #expect(resolveScreen(remembered: nil, in: [laptop, projector]) == .fallback(projector, missing: nil))
    }

    @Test func missingScreenWithOnlyTheLaptopIsUnavailableNotTheLaptop() {
        let gone = DisplayID(uuid: "DDDDDDDD-0000-0000-0000-000000000004")
        #expect(resolveScreen(remembered: gone, in: [laptop]) == .unavailable(missing: gone))
        #expect(resolveScreen(remembered: nil, in: [laptop]) == .unavailable(missing: nil))
    }

    @Test func noScreensAtAllIsUnavailable() {
        #expect(resolveScreen(remembered: projector.id, in: []) == .unavailable(missing: projector.id))
    }

    @Test func displayComingBackIsRememberedAgain() {
        let gone = resolveScreen(remembered: projector.id, in: [laptop])
        #expect(gone == .unavailable(missing: projector.id))
        #expect(resolveScreen(remembered: projector.id, in: [laptop, projector]) == .remembered(projector))
    }
}

@Suite struct BorderlessFrameTests {
    @Test func coversTheWholeScreenFrameIncludingNegativeOrigins() {
        #expect(borderlessFrame(for: tv) == CGRect(x: -1920, y: 0, width: 1920, height: 1080))
        #expect(borderlessFrame(for: projector) == CGRect(x: 1512, y: -98, width: 1920, height: 1080))
    }

    @Test func fractionalFramesRoundOutwardSoNoStripIsLeftUncovered() {
        let odd = ScreenInfo(
            id: tv.id, name: "odd", frame: CGRect(x: 10.4, y: 0.5, width: 1000.2, height: 500.2), isMain: false)
        let frame = borderlessFrame(for: odd)
        #expect(frame == CGRect(x: 10, y: 0, width: 1001, height: 501))
        #expect(frame.contains(odd.frame))
    }

    @Test func noRepositionWhenWindowAlreadyMatches() {
        #expect(borderlessRepositioning(windowFrame: projector.frame, on: projector) == nil)
    }

    @Test func repositionWhenWindowDiffersOrIsAbsent() {
        let moved = CGRect(x: 0, y: 0, width: 800, height: 600)
        #expect(borderlessRepositioning(windowFrame: moved, on: projector) == projector.frame)
        #expect(borderlessRepositioning(windowFrame: nil, on: projector) == projector.frame)
    }

    @Test func repositionWhenScreenResolutionChanged() {
        let sameScreenNewMode = ScreenInfo(
            id: projector.id, name: "Projector", frame: CGRect(x: 1512, y: -98, width: 1280, height: 720),
            isMain: false)
        #expect(
            borderlessRepositioning(windowFrame: projector.frame, on: sameScreenNewMode)
                == CGRect(x: 1512, y: -98, width: 1280, height: 720))
    }
}

@Suite struct RememberedScreenStoreTests {
    @Test func startsEmpty() {
        #expect(RememberedScreenStore(storage: MemoryStorage()).remembered == nil)
    }

    @Test func roundTripsThroughStorage() {
        let storage = MemoryStorage()
        RememberedScreenStore(storage: storage).remember(projector.id)
        #expect(RememberedScreenStore(storage: storage).remembered == projector.id)
    }

    @Test func rememberingAgainReplaces() {
        let store = RememberedScreenStore(storage: MemoryStorage())
        store.remember(projector.id)
        store.remember(tv.id)
        #expect(store.remembered == tv.id)
    }

    @Test func forgetClears() {
        let store = RememberedScreenStore(storage: MemoryStorage())
        store.remember(projector.id)
        store.forget()
        #expect(store.remembered == nil)
    }

    @Test func blankStoredValueIsNoMemory() {
        let storage = MemoryStorage()
        storage.set("  ", forKey: RememberedScreenStore.defaultKey)
        #expect(RememberedScreenStore(storage: storage).remembered == nil)
    }

    @Test func storesTheNormalisedUUIDString() {
        let storage = MemoryStorage()
        RememberedScreenStore(storage: storage).remember(DisplayID(uuid: "bbbbbbbb-0000-0000-0000-000000000002"))
        #expect(storage.string(forKey: RememberedScreenStore.defaultKey) == "BBBBBBBB-0000-0000-0000-000000000002")
    }
}

private final class MemoryStorage: ScreenStorage {
    private var values: [String: String] = [:]
    func string(forKey key: String) -> String? { values[key] }
    func set(_ value: String?, forKey key: String) { values[key] = value }
}
