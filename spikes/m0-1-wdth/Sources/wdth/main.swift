// Throwaway spike M0.1: Open Sans at 75% width via Core Text variation attributes.
import AppKit
import CoreText
import Foundation

let wdthTag = 0x7764_7468  // 'wdth'
let wghtTag = 0x7767_6874  // 'wght'

let args = CommandLine.arguments
guard args.count >= 3 else { print("usage: wdth <font.ttf> <out.png>"); exit(2) }
let url = URL(fileURLWithPath: args[1])
let outPath = args[2]

guard let descs = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor],
      let base = descs.first else { print("cannot load font"); exit(1) }

func axes(_ f: CTFont) -> [(String, Double, Double, Double)] {
    guard let arr = CTFontCopyVariationAxes(f) as? [[String: Any]] else { return [] }
    return arr.map {
        let id = ($0[kCTFontVariationAxisIdentifierKey as String] as! NSNumber).intValue
        let tag = String(decoding: [24, 16, 8, 0].map { UInt8((id >> $0) & 0xff) }, as: UTF8.self)
        return (tag, ($0[kCTFontVariationAxisMinimumValueKey as String] as! NSNumber).doubleValue,
                ($0[kCTFontVariationAxisDefaultValueKey as String] as! NSNumber).doubleValue,
                ($0[kCTFontVariationAxisMaximumValueKey as String] as! NSNumber).doubleValue)
    }
}

func make(size: CGFloat, wdth: Double, wght: Double, tabular: Bool = false) -> CTFont {
    var attrs: [CFString: Any] = [
        kCTFontVariationAttribute: [wdthTag: wdth, wghtTag: wght] as [Int: Double],
    ]
    if tabular {
        // Open Sans exposes tnum; use the OpenType feature tag. (AAT number-spacing also tried in report.)
        attrs[kCTFontFeatureSettingsAttribute] = [
            [kCTFontOpenTypeFeatureTag: "tnum", kCTFontOpenTypeFeatureValue: 1] as [CFString: Any],
        ]
    }
    let d = CTFontDescriptorCreateCopyWithAttributes(base, attrs as CFDictionary)
    return CTFontCreateWithFontDescriptor(d, size, nil)
}

func variation(_ f: CTFont) -> [Int: Double] {
    guard let v = CTFontCopyVariation(f) as? [NSNumber: NSNumber] else { return [:] }
    return Dictionary(uniqueKeysWithValues: v.map { ($0.key.intValue, $0.value.doubleValue) })
}

let probe = make(size: 100, wdth: 75, wght: 700)
print("PostScript name:", CTFontCopyPostScriptName(probe))
print("Version string:", (CTFontCopyName(probe, kCTFontVersionNameKey) as String?) ?? "?")
for a in axes(probe) { print("axis \(a.0): min \(a.1) default \(a.2) max \(a.3)") }

var allOK = true
for w in [700.0, 800.0] {
    let f = make(size: 100, wdth: 75, wght: w)
    let v = variation(f)
    let ok = v[wdthTag] == 75 && v[wghtTag] == w
    allOK = allOK && ok
    print("readback wght=\(w): wdth=\(v[wdthTag] ?? -1) wght=\(v[wghtTag] ?? -1) \(ok ? "OK" : "FAIL")")
}

// Width actually changes: measure the same string at wdth 100 vs 75.
func width(_ f: CTFont, _ s: String) -> Double {
    let a = NSAttributedString(string: s, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): f])
    return CTLineGetTypographicBounds(CTLineCreateWithAttributedString(a), nil, nil, nil)
}
let sample = "Alexandria Montgomery"
for w in [700.0, 800.0] {
    let w100 = width(make(size: 100, wdth: 100, wght: w), sample)
    let w75 = width(make(size: 100, wdth: 75, wght: w), sample)
    print(String(format: "name width at 100pt, wght %.0f: wdth100=%.2f wdth75=%.2f ratio=%.3f", w, w100, w75, w75 / w100))
}

// Digit advances through CTLine layout (so GSUB tnum applies), per digit.
func digitAdvances(_ f: CTFont) -> [Double] {
    (0...9).map { width(f, String($0)) }
}
for (label, tab) in [("default figures", false), ("tnum", true)] {
    let adv = digitAdvances(make(size: 100, wdth: 75, wght: 800, tabular: tab))
    let spread = (adv.max()! - adv.min()!)
    print(label, "advances:", adv.map { String(format: "%.3f", $0) }.joined(separator: " "), String(format: "spread=%.4f", spread))
    // Also in-context: "1111" vs "0000"
    let a = width(make(size: 100, wdth: 75, wght: 800, tabular: tab), "1111.111")
    let b = width(make(size: 100, wdth: 75, wght: 800, tabular: tab), "0000.000")
    print("  '1111.111'=\(String(format: "%.3f", a)) '0000.000'=\(String(format: "%.3f", b))")
}

// Render PNG
let W = 1400, H = 520
let cs = CGColorSpaceCreateDeviceRGB()
let ctx = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
ctx.setFillColor(CGColor(red: 0.07, green: 0.10, blue: 0.20, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: W, height: H))
func draw(_ s: String, _ f: CTFont, x: CGFloat, y: CGFloat, color: CGColor) {
    let a = NSAttributedString(string: s, attributes: [
        NSAttributedString.Key(kCTFontAttributeName as String): f,
        NSAttributedString.Key(kCTForegroundColorAttributeName as String): color])
    ctx.textPosition = CGPoint(x: x, y: y)
    CTLineDraw(CTLineCreateWithAttributedString(a), ctx)
}
let white = CGColor(gray: 1, alpha: 1), gold = CGColor(red: 1, green: 0.78, blue: 0.2, alpha: 1)
let dim = CGColor(gray: 0.7, alpha: 1)
draw("Alexandria Montgomery", make(size: 110, wdth: 75, wght: 800), x: 40, y: 390, color: white)
draw("Alexandria Montgomery", make(size: 110, wdth: 100, wght: 800), x: 40, y: 270, color: dim)
draw("3.0449", make(size: 150, wdth: 75, wght: 800, tabular: true), x: 40, y: 110, color: gold)
draw("1.1111", make(size: 150, wdth: 75, wght: 700, tabular: true), x: 560, y: 110, color: gold)
draw("wdth 75 / 800 (top)   wdth 100 / 800 (middle)   tnum 75 / 800 and 700 (bottom)", make(size: 24, wdth: 100, wght: 400), x: 40, y: 30, color: dim)
let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: outPath))
print("wrote", outPath)
print(allOK ? "RESULT: readback OK" : "RESULT: readback FAIL")
