# Implementation spec

| Read | For |
|---|---|
| [decisions.md](decisions.md) | What is settled, who settled it, and what is still needed |
| [product.md](product.md) | Users, scope, race-day flow, corrections, non-functional requirements |
| [race-rules.md](race-rules.md) | Classes, check-in, scheduling, scoring, ties, champion race, design awards |
| [data-model.md](data-model.md) | Entities, states, derived values |
| [architecture.md](architecture.md) | SwiftUI app structure, windows, storage, camera |
| [timer-integration.md](timer-integration.md) | Timer adapter, simulator, reverse-engineering the real track |
| [screens.md](screens.md) | All 13 screens: image, behavior, states |
| [branding.md](branding.md) | Configurable title and logo, colors, type |
| [build-plan.md](build-plan.md) | Milestones and acceptance tests |
| [rehearsal.md](rehearsal.md) | The rehearsal event kit and the script of deliberate mistakes |
| [restore-drill.md](restore-drill.md) | Restoring a backup on a second Mac |

## If documents disagree

1. `decisions.md`
2. The topic document (`race-rules.md`, `data-model.md` and so on)
3. `screens.md`
4. The mockup images and HTML

The mockups are the reference for layout and look. They are not the reference for behavior.

## About the mockups

- `screens/*.png` are the pictures. Public screens are 1920×1080. Management screens are 1440 wide and full height.
- `screens/html/*.html` is the same markup, for exact sizes, spacing and colors. It is static: buttons do nothing. It loads Open Sans from Google Fonts; the app must bundle it.
- Where a mockup size breaks a rule in the text (shrunk names under 56 px, labels under 24 px), the text wins.
- Names, cars, times and weights are invented. The heat lineups were written by hand, so they will not match the scheduler's output.
- `[Square brackets]` and dashed "Logo" boxes are placeholders.

## Repository rules

This repository is public. Never commit real event data (names or photos of children), the Trail Life USA logo, or a copy of the national rules document.
