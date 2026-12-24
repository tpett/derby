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

- `NSPrintOperation` runs headless with `showsPrintPanel = false` and a save disposition. PDF text stays real text (PDFKit `page.string` reads it), so page text is testable.
- In A, `NSHostingView` did not draw SwiftUI's `Divider` (it is missing from the PDF; B draws it). Use a filled `Rectangle` of height 1 for rules.
- In A, content was shifted about 12 pt right and down compared with B, judging from the rendered thumbnails (not measured exactly). Margins were set to 0, so something in the default print info still applies. A has more settings to get wrong; B puts content exactly where the page view says.
- Both approaches make "one page = one SwiftUI view", so the repeated header, the page number and the row grouping are ordinary SwiftUI. The app, not AppKit, decides the page breaks. Never let AppKit split a tall view (A2).
- Console noise in A: `CFURLGetFSRef was passed a URL which has no scheme` appears when the saving URL is relative. An absolute file URL is used now and the warning is gone.

## Which is more reliable

**B (one page view rendered into a PDF context) is the more reliable way to produce the file.** It has no dependency on print-info margins, no `NSView` pagination callbacks, and no AppKit view quirks, and its output is deterministic and easy to test in the project's test target. Its weakness: it only writes a file. It does not talk to a printer.

**A is what the system print panel needs.** To print to a real printer you must hand AppKit a view, so A is the way to reach a physical printer and the "Save as PDF" menu.

## Recommendation for the check-in sheet (3.5) and ballots (8.3)

1. Build a pure function that turns the roster (or a judge's award group) into `[Page]` values: rows already grouped per page, with page number and count. Test it with ordinary unit tests (page count matches the roster; title shown; no logo).
2. Each page is a fixed-size (Letter, 612 × 792) SwiftUI view with the title and column header repeated, as in `Sheet.swift`. For ballots, one page per judge per award group.
3. **Test and export path: B.** Render pages into a PDF `CGContext`, and assert the page count and per-page text with PDFKit as in `main.swift`. This is the headless test for 3.5 and 8.3.
4. **Print button path: A.** The same page views go into a `PagedContainer` for `NSPrintOperation` with the print panel, so one set of views feeds both.
5. Before relying on A for real: do one real-printer run (owner step) and check the margin offset and the missing `Divider` on paper. If A misbehaves, fall back to opening the B-generated PDF in PDFKit's `PDFView` and printing that with `PDFView.print(with:autoRotate:)`. [INFERENCE: not tried here.]

Open item: the real-printer run (optional per the plan; needs the owner and a printer).
