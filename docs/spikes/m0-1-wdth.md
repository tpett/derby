# Spike M0.1: Open Sans at 75% width through Core Text

**Verdict: YES.** Core Text sets the variable font's `wdth` axis to 75 together with `wght` 700 or 800. `CTFontCopyVariation` reads both values back. Digits have equal advance widths.

## Font source

- File: `OpenSans[wdth,wght].ttf`, the Google Fonts variable build.
- URL: <https://github.com/google/fonts/raw/main/ofl/opensans/OpenSans%5Bwdth%2Cwght%5D.ttf>
- Licence: SIL Open Font License 1.1, "Copyright 2020 The Open Sans Project Authors". The text is at `spikes/m0-1-wdth/Fonts/OFL.txt`, from <https://raw.githubusercontent.com/google/fonts/main/ofl/opensans/OFL.txt>.
- Version string read by Core Text: `Version 3.003`. SHA-256 of the file: `36643644f318a812aab2d2ed3bb98f8cf0872527f835fe9398d95fe6b9adb878`.
- Axes read by `CTFontCopyVariationAxes`: `wght` 300 to 800 (default 400), `wdth` 75 to 100 (default 100). So 75% is the narrowest the font offers, and 800 is its heaviest weight.

## Method

The code is in `spikes/m0-1-wdth/`. It is a throwaway Swift package that the app never imports.

1. Load the font with `CTFontManagerCreateFontDescriptorsFromURL`, with no registration and no SwiftUI `Font.width`.
2. Copy the descriptor with `CTFontDescriptorCreateCopyWithAttributes`, passing `kCTFontVariationAttribute` = `[0x77647468 ('wdth'): 75, 0x77676874 ('wght'): 700 or 800]`.
3. Make a `CTFont` with `CTFontCreateWithFontDescriptor`, then read it back with `CTFontCopyVariation`.
4. Measure widths with `CTLineGetTypographicBounds`, so shaping is included.
5. Draw into a `CGContext` with `CTLineDraw` and save a PNG.

Run it: `cd spikes/m0-1-wdth && DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift run wdth "Fonts/OpenSans[wdth,wght].ttf" ../../docs/spikes/m0-1-wdth-sample.png`. The package uses Swift 5 language mode, because it is a script.

## Numbers

| Check | Result |
|---|---|
| `CTFontCopyVariation` at wght 700 | `wdth` = 75.0, `wght` = 700.0 |
| `CTFontCopyVariation` at wght 800 | `wdth` = 75.0, `wght` = 800.0 |
| "Alexandria Montgomery", 100 pt, wght 700 | 1211.43 at wdth 100, 937.79 at wdth 75 (ratio 0.774) |
| "Alexandria Montgomery", 100 pt, wght 800 | 1258.50 at wdth 100, 1000.88 at wdth 75 (ratio 0.795) |
| Digit advance 0 to 9, wdth 75, wght 800, 100 pt | 49.512 for every digit (spread 0.0000) |
| "1111.111" and "0000.000" widths | both 373.877 |

The 75% axis value gives a name about 77% to 80% as wide, not exactly 75%. Use measured widths for any fit calculation, and do not assume 0.75.

The sample is `docs/spikes/m0-1-wdth-sample.png`. It shows a synthetic name at wdth 75 (white) against the same name at wdth 100 (grey), and two synthetic times at wdth 75 and weights 800 and 700.

## Tabular figures

Open Sans' default figures are already tabular: every digit has the same advance with no feature set. Setting the OpenType `tnum` feature through `kCTFontFeatureSettingsAttribute` with `kCTFontOpenTypeFeatureTag` is accepted and the result is the same. The app should still set `tnum` so it holds if the font is ever swapped. It could not be shown to have any effect with this font. [INFERENCE: the `tnum` setting is harmless here, not proven useful.]

## Handoff

- **Public design-system slice (6.3) owns the font factory.** It bundles `OpenSans[wdth,wght].ttf` with `OFL.txt`, and builds one shared, cached Core Text font factory (one `CTFont` per size and weight).
- **Settings:** weights 700 and 800 with `wdth` = 75 for titles, names, numbers and times, and the `tnum` feature on for tabular figures.
- **Fitting:** fit text to its box by measured width, never by a 0.75 factor.
- **App shell and branding (S2):** bundles the font and licence in the app, as branding.md requires.
- **Still to verify:** `Font(ctFont)` in a real SwiftUI view on macOS 14. The spike did not run it.

## SwiftUI integration recipe

[INFERENCE] This part was not run inside a SwiftUI view. The spike covered Core Text only.

```swift
import SwiftUI
import CoreText

enum CondensedFont {
    private static let base: CTFontDescriptor = {
        let url = Bundle.main.url(forResource: "OpenSans[wdth,wght]", withExtension: "ttf")!
        return (CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as! [CTFontDescriptor])[0]
    }()

    static func ctFont(size: CGFloat, weight: Double) -> CTFont {
        let attrs: [CFString: Any] = [
            kCTFontVariationAttribute: [0x7764_7468: 75, 0x7767_6874: weight],
            kCTFontFeatureSettingsAttribute: [[kCTFontOpenTypeFeatureTag: "tnum", kCTFontOpenTypeFeatureValue: 1]],
        ]
        return CTFontCreateWithFontDescriptor(CTFontDescriptorCreateCopyWithAttributes(base, attrs as CFDictionary), size, nil)
    }

    static func font(size: CGFloat, weight: Double = 800) -> Font {
        Font(ctFont(size: size, weight: weight))   // Font(_: CTFont) exists on macOS 12 and later
    }
}
```

Notes:

- Create the descriptor from the bundled URL and do not register the font globally. Registering with `CTFontManagerRegisterFontsForURL` would also work, but variations are set on the descriptor in either case.
- Make one `CTFont` per (size, weight) and cache it. Variation fonts are not cheap to create.
- To size text to a box, build the font at a reference size, measure with `CTLineGetTypographicBounds`, and scale. Widths scale linearly with point size.
- Do not use SwiftUI `Font.width`. It was not used in this spike.
