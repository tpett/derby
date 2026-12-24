import SwiftUI

enum CheckInSheetLayout {
    static let pageSize = CGSize(width: 612, height: 792)
    static let margin: CGFloat = 48
    static let rowHeight: CGFloat = 30
    static let numberWidth: CGFloat = 44
    static let racerWidth: CGFloat = 140
    static let carWidth: CGFloat = 120
    static let levelWidth: CGFloat = 76
    static let hereWidth: CGFloat = 36
    static let weightWidth: CGFloat = 56
    static let columnSpacing: CGFloat = 8
}

struct CheckInSheetPageView: View {
    let page: CheckInSheetPage

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(page.title.uppercased())
                .font(.system(size: 22, weight: .bold))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            Text("Check-in sheet")
                .font(.system(size: 12))
                .padding(.bottom, 12)
            columns(
                number: "No.", racer: "Racer", car: "Car", level: "Level", here: "Here",
                weight: "Weight"
            )
            .font(.system(size: 12, weight: .semibold))
            .frame(height: 20)
            rule
            if let message = page.emptyMessage {
                Text(message)
                    .font(.system(size: 14))
                    .padding(.top, 24)
            }
            ForEach(Array(page.rows.enumerated()), id: \.offset) { _, row in
                columns(
                    number: row.number, racer: row.racerName, car: row.carName,
                    level: row.level, here: nil, weight: nil
                )
                .font(.system(size: 12))
                .frame(height: CheckInSheetLayout.rowHeight)
            }
            Spacer(minLength: 0)
            Text("Page \(page.number) of \(page.count)")
                .font(.system(size: 10))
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

    private var rule: some View {
        Rectangle().fill(Color.black).frame(height: 1).padding(.bottom, 2)
    }

    private func columns(
        number: String, racer: String, car: String, level: String, here: String?,
        weight: String?
    ) -> some View {
        HStack(spacing: CheckInSheetLayout.columnSpacing) {
            cell(number, width: CheckInSheetLayout.numberWidth)
            cell(racer, width: CheckInSheetLayout.racerWidth)
            cell(car, width: CheckInSheetLayout.carWidth)
            cell(level, width: CheckInSheetLayout.levelWidth)
            if let here {
                cell(here, width: CheckInSheetLayout.hereWidth)
            } else {
                Rectangle().stroke(Color.black, lineWidth: 1)
                    .frame(width: 14, height: 14)
                    .frame(width: CheckInSheetLayout.hereWidth, alignment: .leading)
            }
            if let weight {
                cell(weight, width: CheckInSheetLayout.weightWidth)
            } else {
                Rectangle().fill(Color.black).frame(height: 1)
                    .frame(width: CheckInSheetLayout.weightWidth, alignment: .leading)
                    .offset(y: 8)
            }
        }
    }

    private func cell(_ text: String, width: CGFloat) -> some View {
        Text(text)
            .lineLimit(1)
            .truncationMode(.tail)
            .frame(width: width, alignment: .leading)
    }
}
