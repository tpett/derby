import Foundation
import Testing

@testable import CameraHarnessCore

@Suite struct CaptureFileNameTests {
    private let date = Date(timeIntervalSince1970: 1_798_083_027)

    @Test func nativeNameUsesUTCTimestampAndPaddedSequence() {
        #expect(
            CaptureFileName.make(date: date, sequence: 7, variant: .native, fileExtension: "jpg")
                == "capture-20261224T033027Z-007.jpg")
    }

    @Test func croppedNameCarriesVariantSuffix() {
        #expect(
            CaptureFileName.make(date: date, sequence: 12, variant: .crop4x3, fileExtension: "jpg")
                == "capture-20261224T033027Z-012-4x3.jpg")
    }

    @Test func sequenceBeyondThreeDigitsIsNotTruncated() {
        #expect(
            CaptureFileName.make(date: date, sequence: 1234, variant: .native, fileExtension: "heic")
                == "capture-20261224T033027Z-1234.heic")
    }

    @Test func extensionLeadingDotIsNormalised() {
        #expect(
            CaptureFileName.make(date: date, sequence: 1, variant: .native, fileExtension: ".jpg")
                == "capture-20261224T033027Z-001.jpg")
    }
}
