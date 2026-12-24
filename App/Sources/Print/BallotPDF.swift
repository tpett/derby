import AppKit
import SwiftUI

@MainActor
enum BallotPDF {
    static func data(for pages: [BallotPage]) -> Data {
        CheckInSheetPDF.data(pages: pages.map { BallotPageView(page: $0) })
    }

    static func printBallots(_ pages: [BallotPage]) {
        guard !pages.isEmpty else { return }
        CheckInSheetPrinter.printViews(
            pages.map { AnyView(BallotPageView(page: $0)) },
            jobTitle: "\(pages[0].title) ballots")
    }
}
