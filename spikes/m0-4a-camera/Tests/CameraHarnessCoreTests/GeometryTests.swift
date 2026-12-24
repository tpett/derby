import Testing

@testable import CameraHarnessCore

@Suite struct CropTests {
    @Test func sixteenByNineCropsSidesToFourByThree() {
        let r = Crop.centered4x3(in: PixelSize(width: 1920, height: 1080))
        #expect(r == PixelRect(x: 240, y: 0, width: 1440, height: 1080))
    }

    @Test func sevenTwentyPCrop() {
        let r = Crop.centered4x3(in: PixelSize(width: 1280, height: 720))
        #expect(r == PixelRect(x: 160, y: 0, width: 960, height: 720))
    }

    @Test func nativeFourByThreeIsUnchanged() {
        let r = Crop.centered4x3(in: PixelSize(width: 4032, height: 3024))
        #expect(r == PixelRect(x: 0, y: 0, width: 4032, height: 3024))
    }

    @Test func portraitSourceCropsTopAndBottom() {
        let r = Crop.centered4x3(in: PixelSize(width: 3024, height: 4032))
        #expect(r == PixelRect(x: 0, y: 882, width: 3024, height: 2268))
    }

    @Test func oddWidthFloorsAndCentresWithoutOverflow() {
        let r = Crop.centered4x3(in: PixelSize(width: 1921, height: 1080))
        #expect(r.width == 1440)
        #expect(r.x == 240)
        #expect(r.x + r.width <= 1921)
    }
}

@Suite struct PreviewFrameTests {
    @Test func wideContainerLetterboxesSides() {
        let f = PreviewFrame.fit4x3(in: Size(width: 1000, height: 500))
        #expect(abs(f.height - 500) < 1e-9)
        #expect(abs(f.width - 500 * 4 / 3) < 1e-9)
        #expect(abs(f.x - (1000 - 500 * 4 / 3) / 2) < 1e-9)
        #expect(f.y == 0)
    }

    @Test func tallContainerLetterboxesTopAndBottom() {
        let f = PreviewFrame.fit4x3(in: Size(width: 400, height: 600))
        #expect(abs(f.width - 400) < 1e-9)
        #expect(abs(f.height - 300) < 1e-9)
        #expect(f.x == 0)
        #expect(abs(f.y - 150) < 1e-9)
    }

    @Test func exactFitFillsContainer() {
        let f = PreviewFrame.fit4x3(in: Size(width: 800, height: 600))
        #expect(f == Rect(x: 0, y: 0, width: 800, height: 600))
    }

    @Test func emptyContainerGivesEmptyFrame() {
        #expect(PreviewFrame.fit4x3(in: Size(width: 0, height: 0)) == Rect(x: 0, y: 0, width: 0, height: 0))
    }
}
