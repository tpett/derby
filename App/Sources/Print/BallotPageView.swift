import SwiftUI

enum BallotLayout {
    static let numberWidth: CGFloat = 36
    static let racerWidth: CGFloat = 120
    static let carWidth: CGFloat = 100
    static let boxColumnWidth: CGFloat = 52
    static let boxSize: CGFloat = 18
    static let rowHeight: CGFloat = 30
    static let columnSpacing: CGFloat = 6
}

struct BallotPageView: View {
    let page: BallotPage

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(page.title.uppercased())
                .font(CondensedFont.font(size: 24, weight: 800))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            Text("DESIGN AWARD BALLOT")
                .font(Self.label(12, .bold))
                .padding(.bottom, 10)
            Text("Judge: \(page.judge)")
                .font(CondensedFont.font(size: 20, weight: 800))
                .lineLimit(1)
                .truncationMode(.tail)
            Text(groupLine)
                .font(Self.label(12, .regular))
                .lineLimit(1)
                .truncationMode(.tail)
                .padding(.bottom, 10)
            Text("Mark one car for each award.")
                .font(Self.label(10, .regular))
                .padding(.bottom, 6)
            header.frame(height: 40)
            Rectangle().fill(Color.black).frame(height: 1).padding(.bottom, 2)
            ForEach(Array(page.cars.enumerated()), id: \.offset) { _, car in
                row(car).frame(height: BallotLayout.rowHeight)
            }
            Spacer(minLength: 0)
            Text("Page \(page.number) of \(page.count)")
                .font(Self.label(10, .regular))
                .frame(maxWidth: .infinity, alignment: .center)
        }
        .foregroundStyle(Color.black)
        .padding(CheckInSheetLayout.margin)
        .frame(
            width: CheckInSheetLayout.pageSize.width, height: CheckInSheetLayout.pageSize.height,
            alignment: .topLeading
        )
        .background(Color.white)
        .environment(\.colorScheme, .light)
    }

    private var groupLine: String {
        page.parts > 1 ? "\(page.groupLabel) (cars \(page.part) of \(page.parts))" : page.groupLabel
    }

    private static func label(_ size: CGFloat, _ weight: Font.Weight) -> Font {
        .custom(Theme.fontFamily, size: size).weight(weight)
    }

    private var header: some View {
        HStack(alignment: .bottom, spacing: BallotLayout.columnSpacing) {
            cell("NO.", width: BallotLayout.numberWidth, font: Self.label(11, .bold))
            cell("RACER", width: BallotLayout.racerWidth, font: Self.label(11, .bold))
            cell("CAR", width: BallotLayout.carWidth, font: Self.label(11, .bold))
            ForEach(Array(page.awards.enumerated()), id: \.offset) { _, award in
                Text(award)
                    .font(Self.label(9, .bold))
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                    .frame(width: BallotLayout.boxColumnWidth)
            }
        }
    }

    private func row(_ car: BallotCar) -> some View {
        HStack(spacing: BallotLayout.columnSpacing) {
            cell(car.number, width: BallotLayout.numberWidth, font: CondensedFont.font(size: 14, weight: 700))
            cell(car.racerName, width: BallotLayout.racerWidth, font: CondensedFont.font(size: 14, weight: 700))
            cell(car.carName, width: BallotLayout.carWidth, font: Self.label(12, .regular))
            ForEach(Array(page.awards.enumerated()), id: \.offset) { _, _ in
                Rectangle().stroke(Color.black, lineWidth: 1)
                    .frame(width: BallotLayout.boxSize, height: BallotLayout.boxSize)
                    .frame(width: BallotLayout.boxColumnWidth)
            }
        }
    }

    private func cell(_ text: String, width: CGFloat, font: Font) -> some View {
        Text(text)
            .font(font)
            .lineLimit(1)
            .truncationMode(.tail)
            .frame(width: width, alignment: .leading)
    }
}
