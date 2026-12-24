import SwiftUI

struct Row: Identifiable {
    let id: Int
    let number: Int
    let racer: String
    let car: String
}

/// Synthetic roster: no real names.
func makeRows(_ n: Int) -> [Row] {
    (1...n).map { Row(id: $0, number: $0, racer: "Racer \($0)", car: "Car \($0)") }
}

let pageSize = CGSize(width: 612, height: 792) // US Letter, points
let rowsPerPage = 12

/// One printed page: repeated title + column header, a group of rows, a page-number footer.
struct SheetPage: View {
    let title: String
    let pageIndex: Int // 0-based
    let pageCount: Int
    let rows: [Row]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.system(size: 22, weight: .bold))
            Text("Check-in sheet").font(.system(size: 12)).padding(.bottom, 12)
            HStack {
                Text("No.").frame(width: 60, alignment: .leading)
                Text("Racer").frame(width: 200, alignment: .leading)
                Text("Car").frame(width: 200, alignment: .leading)
            }
            .font(.system(size: 12, weight: .semibold))
            Divider().padding(.vertical, 4)
            ForEach(rows) { r in
                HStack {
                    Text("\(r.number)").frame(width: 60, alignment: .leading)
                    Text(r.racer).frame(width: 200, alignment: .leading)
                    Text(r.car).frame(width: 200, alignment: .leading)
                }
                .font(.system(size: 12))
                .frame(height: 32)
            }
            Spacer(minLength: 0)
            Text("Page \(pageIndex + 1) of \(pageCount)")
                .font(.system(size: 10))
                .frame(maxWidth: .infinity, alignment: .center)
        }
        .padding(48)
        .frame(width: pageSize.width, height: pageSize.height, alignment: .topLeading)
        .background(Color.white)
        .environment(\.colorScheme, .light)
    }
}

func pages(rows: [Row], title: String) -> [SheetPage] {
    let groups = stride(from: 0, to: rows.count, by: rowsPerPage).map {
        Array(rows[$0..<min($0 + rowsPerPage, rows.count)])
    }
    return groups.enumerated().map {
        SheetPage(title: title, pageIndex: $0.offset, pageCount: groups.count, rows: $0.element)
    }
}
