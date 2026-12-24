import AppKit
import PDFKit

// Headless: no windows, no print panel. NSApplication must exist for AppKit printing.
let app = NSApplication.shared
app.setActivationPolicy(.prohibited)

let outDir = URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true).appendingPathComponent("out", isDirectory: true)
try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

struct Check { let name: String; let ok: Bool; let detail: String }
var failures = 0

func report(_ label: String, url: URL, expectedPages: Int, rowCount: Int, expectRepeat: Bool) {
    guard let doc = PDFDocument(url: url) else {
        print("FAIL \(label): no readable PDF at \(url.path)"); failures += 1; return
    }
    var ok = doc.pageCount == expectedPages
    var notes: [String] = ["pages=\(doc.pageCount) (want \(expectedPages))"]
    var seen = Set<Int>()
    for i in 0..<doc.pageCount {
        let text = doc.page(at: i)?.string ?? ""
        let hasHeader = text.contains("SPIKE DERBY")
        let hasNumber = text.contains("Page \(i + 1) of \(expectedPages)")
        let rowsHere = (1...rowCount).filter { text.contains("Racer \($0)\n") || text.contains("Racer \($0) ") || text.hasSuffix("Racer \($0)") }
        rowsHere.forEach { seen.insert($0) }
        notes.append("p\(i + 1): header=\(hasHeader) pageNo=\(hasNumber) rows=\(rowsHere.count)")
        if expectRepeat && !(hasHeader && hasNumber) { ok = false }
    }
    if expectRepeat && seen.count != rowCount { ok = false; notes.append("distinct rows=\(seen.count) want \(rowCount)") }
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
    report("A  NSPrintOperation + paged NSView", url: a, expectedPages: expected, rowCount: rowCount, expectRepeat: true)

    let b = outDir.appendingPathComponent("B-per-page-render.pdf")
    try? FileManager.default.removeItem(at: b)
    print("B run() =", approachB(pages: pgs, url: b))
    report("B  ImageRenderer per page into PDF context", url: b, expectedPages: expected, rowCount: rowCount, expectRepeat: true)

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
