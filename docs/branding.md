# Branding

## Configurable

Set in Event Settings, saved with the event, applied everywhere at once.

| Setting | Default | Rules |
|---|---|---|
| Main title | Worthy Derby | 1 to 40 characters after trimming. If cleared, it returns to the default. |
| Troop line | Troop TX-2456 | 0 to 40 characters. Hidden when empty. |
| Logo | None | PNG, up to 10 MB and 4096×4096 pixels. The whole file must decode; a truncated or corrupt PNG is refused. |

**Title.** Appears in the public header, Welcome scene, sidebar, window titles, check-in sheet, ballots and CSV. It is shown in capitals but stored as typed. In the header it shrinks to fit, down to half size, then truncates. On Welcome it wraps to at most two lines and shrinks to fit. In the sidebar it wraps to two lines.

**Troop line.** The public header adds " · Race Day". Welcome adds " presents".

**Logo.** Appears in the public header, Welcome and sidebar. Printed sheets show the title only: the logo is for dark backgrounds, and a second logo for light ones is deferred.

- Copy the file into the event folder. Do not reference the original.
- Fit it inside its box: 72 px in the public header, 88 px on Welcome, 44 px in the sidebar. A wide logo may use up to three times that width in the public header and Welcome.
- Never stretch, crop, recolor or add effects.
- With no logo, remove the box and let the title move left. The dashed "Logo" box is a mockup placeholder. Never show it to the audience.

Colors and fonts are not configurable in version 1.

## Trail Life USA rules

From the organization's 2024 Brand Standards & Style Guide, linked at https://info.traillifeusa.com/field-branding:

- On dark backgrounds use the white-type outlined version or the box version.
- Do not redraw, recolor, stretch, crop or separate parts of the logo.
- Keep clear space around it equal to the height of the "T" in "Trail".
- Only the troop number, website or slogan may sit under it. Do not put "Walk Worthy" there.

The logo is a trademark. Do not commit it to this repository or bundle it with the app. The operator supplies the file.

## Color

"Guide" colors are in the Trail Life palette. "Derived" colors were chosen to go with them.

| Token | Value | Use | Source |
|---|---|---|---|
| `navy` | `#003B59` | Public panels, header, sidebar | Guide |
| `navyDeep` | `#00293E` | Public background, text on bright colors | Derived |
| `navyDarkest` | `#001B2B` | Bottom strip | Derived |
| `navyLine` | `#1B5E80` | Lines and borders on navy | Derived |
| `photoA`, `photoB` | `#0B4666`, `#0F4F72` | Photo placeholder stripes, mockup only | Derived |
| `orange` | `#F49322` | Accent, primary buttons, lane 1 | Guide |
| `sky` | `#4FA7C5` | Lane 2 | Guide |
| `tan` | `#D8CCB7` | Lane 3, secondary text on navy | Guide |
| `green` | `#728E38` | Lane 4 | Guide |
| `greenBright` | `#A8C46A` | "Staged" chip on navy, where `green` is too dark to read | Derived |
| `cream` | `#F3EBD8` | Main text on navy | Derived |
| `gold`, `silver`, `bronze` | `#E9B949`, `#C9D0C6`, `#D08F5E` | Places 1, 2, 3 | Derived |
| `fourth` | `#8FA9B8` | Place 4 | Derived |
| `paper` | `#F4EEDF` | Management background | Derived |
| `card` | `#FBF8F0` | Management cards | Derived |
| `cardLine` | `#DDD3BC` | Card borders | Derived |
| `fieldLine` | `#C9BE9F` | Input borders | Derived |
| `ink` | `#0B2A3B` | Management text | Derived |
| `inkMuted` | `#736866` | Labels and notes | Derived |
| `link` | `#A84A08` | Text links | Derived |
| `red` | `#BA262E` | Destructive actions | Guide (within rounding) |

Management status chips, background and text:

| Meaning | Background | Text |
|---|---|---|
| Good (Ready, Done, connected) | `#E3EBD0` | `#34441C` |
| Attention (Needs weigh-in, tie) | `#FBE6CF` | `#7A3505` |
| Failed (Over limit) | `#F6D8D2` | `#BA262E` |
| Neutral (Queued, Not here) | `#E9E1CB` | `#2B4655` |

Minor tints: `#5B7A2C` connected dot, `#E8B27A` banner border, `#E6DDC7` table lines, `#F0E9D6` photo preview stripe, white for inputs.

Lane colors never change between screens. The interface is the same in light and dark mode: the app pins the light appearance at launch (`AppAppearance`), so system dark mode never changes a window, sheet, alert or panel.

## Type

Open Sans, the guide's official typeface. Bundle the variable font with its license.

| Use | Style |
|---|---|
| Titles, names, numbers, times | Open Sans at 75% width (the variable `wdth` axis, set through Core Text), weight 700 or 800 |
| Labels and body | Open Sans at normal width, weight 400 to 700 |
| Times | Tabular figures, so columns line up |

The raw timer log is the one exception and stays monospaced (`Theme.monoFont`), so hex and ASCII dumps keep their columns.

Titles and labels are in capitals. Racer and car names are shown as typed.

Public screens: shrunk racer names stay at or above 56 px and no label is below 24 px.

## App icon

The Dock and Finder icon is original artwork: a pinewood derby car on a lane-striped track, in the colors above. It is not the Trail Life USA logo. `script/app-icon.swift` draws it offline with CoreGraphics and writes the ten macOS sizes into `App/Resources/Assets.xcassets/AppIcon.appiconset`; the generated PNGs are committed. Run `swift script/app-icon.swift` after changing the drawing.
