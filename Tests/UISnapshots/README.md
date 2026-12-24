# CleanNest offscreen UI tests

Run from the repository root, in a macOS GUI login session. The reference run used
arm64 macOS 27.3, Xcode 27.3 and Swift Build's Debug testable objects. No Accessibility
or Screen Recording permission is required. The test executable uses an unshown
AppKit window and the in-process accessibility tree.

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
Tools/check-ui.py
# Optional evidence in a new directory
Tools/check-ui.py --artifacts /private/tmp/cleannest-review --png
# Include known findings in the failure count
Tools/check-ui.py --strict
```

The runner rejects zero or incomplete XCTest and render runs. It also fails on
compiler, parser, sandbox, localization, accessibility-tree and PNG export errors.
With `--png`, it checks each expected filename, PNG signature and 2× pixel dimensions.
SwiftPM builds the application for testing. The standalone probe links those same
objects. The script uses Xcode's SwiftSyntax libraries and requires the Swift Build
`ExecutableModules` layout. Update the linker step when changing build systems.

## Scope

* All 13 canonical destinations through `RootView`, plus a separate Ports segment,
  three HUD modes (`hud-idle`, `hud-escort`, `hud-critical`), and the standalone
  update prompt (`update-prompt`) — 18 cases × 3 locales × 4 theme/width variants =
  216 strict renders (`3,246` key frames in `v0.20.0` Build `86`). Each runs in
  zh-Hans, en and zh-Hant, Aqua and Dark Aqua, at 900×668 and 1440×900 points.
  The HUD retains its production 444×64 placement inside each viewport. Both chart
  data and the demo store use synthetic readings. The private HUD view declaration
  is copied verbatim into a temporary compilation unit so the panel controller never runs.
* Each language gets a fresh process, temporary home and actual localized bundle.
  The probe denies filesystem reads and writes under /Users and /Volumes, and
  outbound networking. It skips page auto-scans. Expensive builds and snapshots
  are separate from the three catalog XCTest cases.
* Geometry uses AX frames in bottom-left window coordinates and AppKit canvas
  bounds. Each row records its leftmost and rightmost measured edges. No
  horizontal overshoot is allowed. Title contrast uses the 1st and 99th percentile relative luminances
  in the translated heading's rectangle, with a 4.5 floor. Single-line text wider
  than its AX box even at 10 pt plus a 10% margin is flagged for review.
  This heuristic does not prove clipping. The runtime name check includes
  associated title elements for native popups. The Pro page must expose the
  custom HUD switch with its native role and localized label. Static findings cover syntax and
  selected known text equivalents. Actual VoiceOver navigation still needs a
  human check.
* PNGs are 2×. The HSV check samples the entire downsampled 1× sRGB image, starting
  at the top left. Hue endpoints 240° and 315° are inclusive, saturation must
  exceed 0.25 and value must be at least 0.16 (peak channel ≥ 41 of 255).
  Each language probe also draws a 2× purple block on a near-black field. The
  checker verifies its 16 hits at 1× and passes them through the strict comparator
  as one of 12 negative controls. The renderer forces group
  compositing for MotionHost to prevent its clear operation erasing sibling layers
  in the shared bitmap. It rejects transparent samples and blank charts.

## Baseline review

`AccessibilityBaseline.txt` lists unresolved sites. `RenderBaseline.json` stores
literal geometry findings and text risks by case. Each purple row has four
`[pixel count, peak channel value]` pairs ordered light 900, light 1440, dark 900,
dark 1440. Both numbers are upper bounds per case. A reduction is allowed. Each
nonzero result is printed with its first coordinate and RGB, even when accepted.
Inspect changes and remove fixed entries manually. Font, appearance, OS and
rendering changes can affect the measurements. Never regenerate bounds on failure
without inspecting the corresponding case.
