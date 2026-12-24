import AppKit
import DerbyCore
import XCTest

@testable import DerbyApp

private actor PhotoGate {
    private var isOpen = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func wait() async {
        if isOpen { return }
        await withCheckedContinuation { waiters.append($0) }
    }

    func open() {
        isOpen = true
        for waiter in waiters { waiter.resume() }
        waiters = []
    }
}

private func makePrepared() -> PreparedPhoto { PreparedPhoto(image: NSImage(size: NSSize(width: 4, height: 3))) }

private final class Flag: @unchecked Sendable {
    var value = false
}

private final class LoadLog: @unchecked Sendable {
    private let lock = NSLock()
    private var urls: [URL] = []

    func record(_ url: URL) { lock.withLock { urls.append(url) } }
    var loaded: [URL] { lock.withLock { urls } }
}

@MainActor
final class FilePhotoProviderTests: XCTestCase {
    private let a = URL(fileURLWithPath: "/photos/a.jpg")
    private let b = URL(fileURLWithPath: "/photos/b.jpg")

    func testAPhotoIsUnavailableUntilItsLoadFinishesThenAvailable() async {
        let gate = PhotoGate()
        let log = LoadLog()
        let provider = FilePhotoProvider(urls: [EntryID(1): a]) { url in
            log.record(url)
            await gate.wait()
            return makePrepared()
        }
        XCTAssertFalse(provider.hasPhoto(for: EntryID(1)))
        XCTAssertNil(provider.photoImage(for: EntryID(1)))
        await gate.open()
        await provider.waitUntilIdle()
        XCTAssertTrue(provider.hasPhoto(for: EntryID(1)))
        XCTAssertNotNil(provider.photoImage(for: EntryID(1)))
        XCTAssertFalse(provider.hasPhoto(for: EntryID(2)))
    }

    func testAvailabilityIsPublishedToObservers() async {
        let gate = PhotoGate()
        let provider = FilePhotoProvider(urls: [EntryID(1): a]) { _ in
            await gate.wait()
            return makePrepared()
        }
        let changed = Flag()
        withObservationTracking {
            _ = provider.hasPhoto(for: EntryID(1))
        } onChange: {
            changed.value = true
        }
        await gate.open()
        await provider.waitUntilIdle()
        XCTAssertTrue(changed.value)
    }

    func testAPhotoThatCannotBeLoadedStaysUnavailableAndIsNotRetried() async {
        let log = LoadLog()
        let provider = FilePhotoProvider(urls: [EntryID(1): a]) { url in
            log.record(url)
            return nil
        }
        await provider.waitUntilIdle()
        provider.update(urls: [EntryID(1): a])
        await provider.waitUntilIdle()
        XCTAssertFalse(provider.hasPhoto(for: EntryID(1)))
        XCTAssertEqual(log.loaded, [a])
    }

    func testAnUpdateLoadsOnlyTheFilesItHasNotSeenAndDropsRemovedOnes() async {
        let log = LoadLog()
        let provider = FilePhotoProvider(urls: [EntryID(1): a]) { url in
            log.record(url)
            return makePrepared()
        }
        await provider.waitUntilIdle()
        provider.update(urls: [EntryID(1): a, EntryID(2): b])
        await provider.waitUntilIdle()
        XCTAssertEqual(log.loaded, [a, b])
        provider.update(urls: [EntryID(2): b])
        await provider.waitUntilIdle()
        XCTAssertFalse(provider.hasPhoto(for: EntryID(1)))
        XCTAssertTrue(provider.hasPhoto(for: EntryID(2)))
    }

    func testAChangedCropFileForTheSameCarLoadsFresh() async {
        let provider = FilePhotoProvider(urls: [EntryID(1): a]) { _ in makePrepared() }
        await provider.waitUntilIdle()
        let first = provider.photoImage(for: EntryID(1))
        provider.update(urls: [EntryID(1): b])
        XCTAssertNil(provider.photoImage(for: EntryID(1)))
        await provider.waitUntilIdle()
        XCTAssertNotNil(provider.photoImage(for: EntryID(1)))
        XCTAssertNotIdentical(first, provider.photoImage(for: EntryID(1)))
    }

    func testTheDefaultDecoderScalesALargeCropDownAndRejectsGarbage() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("photos-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let rep = try XCTUnwrap(
            NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: 2400, pixelsHigh: 1800, bitsPerSample: 8,
                samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                bytesPerRow: 0, bitsPerPixel: 0))
        let big = root.appendingPathComponent("big.png")
        try XCTUnwrap(rep.representation(using: .png, properties: [:])).write(to: big)
        let bad = root.appendingPathComponent("bad.jpg")
        try Data([1, 2, 3]).write(to: bad)
        let prepared = try XCTUnwrap(FilePhotoProvider.decode(big))
        XCTAssertEqual(prepared.image.size.width, FilePhotoProvider.maxPixels)
        XCTAssertNil(FilePhotoProvider.decode(bad))
        XCTAssertNil(FilePhotoProvider.decode(root.appendingPathComponent("gone.jpg")))
    }
}
