# Spike M0.2: multi-page printing

**Verdict: YES.** A SwiftUI-hosted view printed through `NSPrintOperation` to a PDF file gives exactly one page per group of rows, with the header and a "Page i of N" footer on every page. This was checked headless with PDFKit. Printing to a real printer was not tried (owner step).

## Method

Code: `spikes/m0-2-print/` (throwaway; never imported by the app). Run:

```sh
cd spikes/m0-2-print
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift run PrintSpike
```

It prints to `out/*.pdf` (gitignored), exits 0 when all checks pass, and needs no window, print panel or display. It creates `NSApplication.shared` with the `.prohibited` activation policy; AppKit printing needs an application object.

Test data: 50 synthetic rows, 12 per page, so 5 pages (the last holds 2 rows). Each page is one SwiftUI view with a title, a column header, its rows and a "Page i of 5" footer, on US Letter (612 × 792 pt).

Checks, using PDFKit on the written file: `pageCount == 5`; the text of every page contains the title and its own "Page i of 5"; every one of the 50 rows appears on some page, 12/12/12/12/2 per page. Pages were also rendered to PNG and checked by eye: upright, nothing clipped.

| Approach | Result |
|---|---|
| **A.** `NSPrintOperation` over a custom `NSView` that holds one `NSHostingView` per page and overrides `knowsPageRange` and `rectForPage`. `jobDisposition = .save`, `jobSavingURL`, no panel. | PASS. 5 pages, header and page number on each, text extractable. |
| **B.** One `ImageRenderer` per page, drawn into a `CGContext` PDF context (`beginPDFPage` / `endPDFPage`). | PASS. Same result as A. |
| **A2 (control).** One tall `NSHostingView` given to `NSPrintOperation` with automatic pagination. | Gives 3 pages, but the header does not repeat and there is no page number. Rows land wherever the page break falls. **Not usable.** |

## Findings

Results are labelled by how they were obtained. All come from a single run on one Mac, macOS 26.7.3, Swift 6.3.3.

**Measured (PDFKit assertions in `main.swift`, exit code 0):**
- Both A and B give 5 pages. Each page's text contains the title and its own "Page i of 5". Each page lists exactly the expected row ids in order (1-12, 13-24, 25-36, 37-48, 49-50), so no row is duplicated or missing.
- `NSPrintOperation` runs headless with `showsPrintPanel = false` and a save disposition. PDF text stays real text (`page.string` reads it).
- A2 (control) gave 3 pages; page 1 has the title, pages 2 and 3 do not, and no page contains "Page ".
- A relative saving URL produced `CFURLGetFSRef ... no scheme` console warnings; with an absolute file URL they were gone.

**Observed by eye (rendered PNG thumbnails, not measured):**
- Both PDFs are upright and nothing is clipped.
- In A, SwiftUI's `Divider` is missing; B draws it. Use a filled 1 pt `Rectangle` for rules.
- A's content sits about 12 pt right and down compared with B. [INFERENCE] The cause is probably default print-info margins or the imageable area still applying despite margins set to 0; not investigated.

**Inference (not tested):**
- [INFERENCE] B places content exactly where the page view says and is deterministic. Only one run was made, and exact placement was not measured.
- [INFERENCE] A has more settings that can go wrong (margins, pagination, print-info defaults) than B.
- [INFERENCE] Both approaches make "one page = one SwiftUI view", so the repeated header, page number and row grouping are ordinary SwiftUI and the app decides the page breaks. This is consistent with the results above, but only a 50-row layout was tried.

## Which is more reliable

[INFERENCE] **B (one page view rendered into a PDF context)** is the more reliable way to produce the file. The basis is the one run above, where both passed the assertions but A showed a placement offset and a missing `Divider`. B writes a file only; it does not talk to a printer.

A is what the system print panel needs: to print to a real printer you must hand AppKit a view, so A is the way to reach a physical printer and the "Save as PDF" menu. A passed the same page checks.

## Recommendation for the check-in sheet (3.5) and ballots (8.3)

1. Build a pure function that turns the roster (or a judge's award group) into `[Page]` values: rows already grouped per page, with page number and count. Unit-test it (page count matches the roster; title shown; no logo).
2. Each page is a fixed-size (Letter, 612 x 792) SwiftUI view with the title and column header repeated, as in `Sheet.swift`. For ballots, one page per judge per award group.
3. Test and export path: B. Render pages into a PDF `CGContext` and assert page count and per-page text with PDFKit as in `main.swift`.
4. Print button path: A. The same page views go into a `PagedContainer` for `NSPrintOperation` with the print panel, so one set of views feeds both.
5. Do one real-printer run (owner step) to check A's margin offset and missing `Divider` on paper. [INFERENCE] If A misbehaves, a fallback is to open the B PDF in PDFKit's `PDFView` and print it with `PDFView.print(with:autoRotate:)`; not tried.
6. Never let AppKit split a tall view (A2): the header does not repeat.
