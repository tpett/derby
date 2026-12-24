import AppKit
import PDFKit

// Headless: no windows, no print panel. NSApplication must exist for AppKit printing.
let app = NSApplication.shared
app.setActivationPolicy(.prohibited)

let outDir = URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true).appendingPathComponent("out", isDirectory: true)
try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

struct Check { let name: String; let ok: Bool; let detail: String }
var failures = 0

/// Row ids in the order they appear in the page text ("Racer <n>" followed by a non-digit).
func rowIDs(in text: String) -> [Int] {
    let re = try! NSRegularExpression(pattern: "Racer (\\d+)(?!\\d)")
    let ns = text as NSString
    return re.matches(in: text, range: NSRange(location: 0, length: ns.length))
        .compactMap { Int(ns.substring(with: $0.range(at: 1))) }
}

func report(_ label: String, url: URL, expectedPages: Int, rowCount: Int, perPage: Int) {
    guard let doc = PDFDocument(url: url) else {
        print("FAIL \(label): no readable PDF at \(url.path)"); failures += 1; return
    }
    var ok = doc.pageCount == expectedPages
    var notes: [String] = ["pages=\(doc.pageCount) (want \(expectedPages))"]
    for i in 0..<doc.pageCount {
        let text = doc.page(at: i)?.string ?? ""
        let hasHeader = text.contains("SPIKE DERBY")
        let hasNumber = text.contains("Page \(i + 1) of \(expectedPages)")
        let got = rowIDs(in: text)
        // Exact expected ids for this page, in order; this also rules out duplicates across pages.
        let want = Array((i * perPage + 1)...min((i + 1) * perPage, rowCount))
        let rowsOK = got == want
        notes.append("p\(i + 1): header=\(hasHeader) pageNo=\(hasNumber) rows=\(got.count) exact=\(rowsOK)")
        if !rowsOK { notes.append("  got \(got)\n  want \(want)") }
        if !(hasHeader && hasNumber && rowsOK) { ok = false }
    }
    print("\(ok ? "PASS" : "FAIL") \(label)\n  " + notes.joined(separator: "\n  "))
    if !ok { failures += 1 }
}

let rowCount = 50
let rows = makeRows(rowCount)
let pgs = pages(rows: rows, title: "SPIKE DERBY")
let expected = pgs.count // ceil(50/12) = 5

MainActor.assumeIsolated {
    let a = outDir.appendingPathComponent("A-nsprintoperation-paged.pdf")
    try? FileManager.default.removeItem(at: a)
    print("A run() =", approachA(pages: pgs, url: a))
    report("A  NSPrintOperation + paged NSView", url: a, expectedPages: expected, rowCount: rowCount, perPage: rowsPerPage)

    let b = outDir.appendingPathComponent("B-per-page-render.pdf")
    try? FileManager.default.removeItem(at: b)
    print("B run() =", approachB(pages: pgs, url: b))
    report("B  ImageRenderer per page into PDF context", url: b, expectedPages: expected, rowCount: rowCount, perPage: rowsPerPage)

    // Control: informational only, not counted as pass/fail.
    let c = outDir.appendingPathComponent("A2-nsprintoperation-autopaginate.pdf")
    try? FileManager.default.removeItem(at: c)
    print("A2 run() =", approachA2(rows: rows, url: c))
    if let doc = PDFDocument(url: c) {
        print("INFO A2 control (single tall hosted view, auto-paginated): pages=\(doc.pageCount)")
        for i in 0..<doc.pageCount {
            let t = doc.page(at: i)?.string ?? ""
            print("  p\(i + 1): header=\(t.contains("SPIKE DERBY")) pageNo=\(t.contains("Page "))")
        }
    }
}
print(failures == 0 ? "ALL PASS" : "FAILURES: \(failures)")
exit(failures == 0 ? 0 : 1)
