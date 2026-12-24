import Foundation
import Testing

@testable import CameraHarnessCore

@Suite struct PhotoSizingTests {
    private let supported = [
        PixelSize(width: 1920, height: 1080),
        PixelSize(width: 4032, height: 3024),
        PixelSize(width: 1280, height: 720),
    ]

    @Test func largestSupportedWithinLimit() {
        let limit = PixelSize(width: 4032, height: 3024)
        #expect(PhotoSizing.largest(supported: supported, within: limit) == PixelSize(width: 4032, height: 3024))
    }

    @Test func skipsSizesExceedingEitherDimension() {
        let limit = PixelSize(width: 2000, height: 1080)
        #expect(PhotoSizing.largest(supported: supported, within: limit) == PixelSize(width: 1920, height: 1080))
    }

    @Test func nilWhenNothingFits() {
        #expect(PhotoSizing.largest(supported: supported, within: PixelSize(width: 640, height: 480)) == nil)
        #expect(PhotoSizing.largest(supported: [], within: PixelSize(width: 640, height: 480)) == nil)
    }

    @Test func overallLargestPicksMaxArea() {
        #expect(PhotoSizing.largest(supported: supported) == PixelSize(width: 4032, height: 3024))
    }
}

@Suite struct OutputDirectoryTests {
    private let app = URL(fileURLWithPath: "/spike/out/CameraHarness.app", isDirectory: true)
    private let exe = URL(fileURLWithPath: "/spike/.build/release/camera-harness")

    @Test func overrideWins() {
        let url = OutputDirectory.resolve(override: "/tmp/shots", bundleURL: app, executableURL: exe)
        #expect(url.path == "/tmp/shots")
    }

    @Test func emptyOverrideIsIgnored() {
        let url = OutputDirectory.resolve(override: "", bundleURL: app, executableURL: exe)
        #expect(url.path == "/spike/out")
    }

    @Test func appBundleUsesItsParentFolder() {
        #expect(OutputDirectory.resolve(override: nil, bundleURL: app, executableURL: exe).path == "/spike/out")
    }

    @Test func bareExecutableUsesSiblingFolder() {
        let bare = URL(fileURLWithPath: "/spike/.build/release", isDirectory: true)
        #expect(
            OutputDirectory.resolve(override: nil, bundleURL: bare, executableURL: exe).path
                == "/spike/.build/release/camera-out")
    }
}
