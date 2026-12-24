import SwiftUI

enum CheckInSheetLayout {
    static let pageSize = CGSize(width: 612, height: 792)
    static let margin: CGFloat = 48
    static let rowHeight: CGFloat = 30
    static let numberWidth: CGFloat = 36
    static let racerWidth: CGFloat = 124
    static let carWidth: CGFloat = 104
    static let levelWidth: CGFloat = 64
    static let hereWidth: CGFloat = 36
    static let weightWidth: CGFloat = 112
    static let columnSpacing: CGFloat = 6
}

struct CheckInSheetPageView: View {
    let page: CheckInSheetPage

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(page.title.uppercased())
                .font(CondensedFont.font(size: 24, weight: 800))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            Text("CHECK-IN SHEET")
                .font(Self.label(12, .bold))
                .padding(.bottom, 12)
            columns(
                number: "NO.", racer: "RACER", car: "CAR", level: "LEVEL", here: "HERE",
                weight: "WEIGHT", names: Self.label(11, .bold), labels: Self.label(11, .bold)
            )
            .frame(height: 20)
            rule
            if let message = page.emptyMessage {
                Text(message)
                    .font(Theme.font(size: 14))
                    .padding(.top, 24)
            }
            ForEach(Array(page.rows.enumerated()), id: \.offset) { _, row in
                columns(
                    number: row.number, racer: row.racerName, car: row.carName,
                    level: row.level, here: nil, weight: nil
                )
                .frame(height: CheckInSheetLayout.rowHeight)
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

    private static func label(_ size: CGFloat, _ weight: Font.Weight) -> Font {
        .custom(Theme.fontFamily, size: size).weight(weight)
    }

    private var rule: some View {
        Rectangle().fill(Color.black).frame(height: 1).padding(.bottom, 2)
    }

    private func columns(
        number: String, racer: String, car: String, level: String, here: String?,
        weight: String?, names: Font = CondensedFont.font(size: 14, weight: 700),
        labels: Font = Self.label(12, .regular)
    ) -> some View {
        HStack(spacing: CheckInSheetLayout.columnSpacing) {
            cell(number, width: CheckInSheetLayout.numberWidth, font: names)
            cell(racer, width: CheckInSheetLayout.racerWidth, font: names)
            cell(car, width: CheckInSheetLayout.carWidth, font: names)
            cell(level, width: CheckInSheetLayout.levelWidth, font: labels)
            if let here {
                cell(here, width: CheckInSheetLayout.hereWidth, font: labels)
            } else {
                Rectangle().stroke(Color.black, lineWidth: 1)
                    .frame(width: 14, height: 14)
                    .frame(width: CheckInSheetLayout.hereWidth, alignment: .leading)
            }
            if let weight {
                cell(weight, width: CheckInSheetLayout.weightWidth, font: labels)
            } else {
                Rectangle().fill(Color.black).frame(height: 1)
                    .frame(width: CheckInSheetLayout.weightWidth, alignment: .leading)
                    .offset(y: 8)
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
