# Pinned upstream default light colours

The user selected the upstream default scheme after reviewing its actual resolved roles; this supersedes the earlier all-white proposal.

## Provenance and limits

- FlClash: `deba70d80d2af509171f9c6465de9d14719f0399`.
- prism_ui: `cae9a43572bddb9b20b9350ef7fde3f434a758c7`.
- Default seed `#007AFF`, vivid, light, no dynamic wallpaper, non-glass resting surfaces.
- Surface and foreground values were derived from the pinned upstream role/palette formulas using official Google material-color-utilities HCT JS 0.3.0. They were not sampled from a screenshot or measured from a Flutter/Android binary.
- These are not universal constants for every theme. Existing dark/pure-black and user-selected custom accent/style settings are not overwritten or migrated.

| Role / component | sRGB |
|---|---|
| primary | #007AFF |
| page / surfaceContainer | #EFEDF0 |
| card, menu, dock / surfaceBright | #FCF8F9 |
| sheet | #FCF8F9 |
| resting selected lens | #EFEDF0 |
| soft / raised tonal inner fill | #EFEDF0 |
| onSurface | #181C23 |
| onSurfaceVariant | #414755 |
| onPrimary | #FFFFFF |
| surfaceContainerHighest / off switch track | #E4E2E4 |
| outline / off switch thumb | #717786 |

`surface` is also #FCF8F9, but page containers intentionally use `surfaceContainer`, not `surface`. The row divider uses onSurface at 14% opacity rather than an independently hardcoded opaque grey.

## Implementation and safety boundaries

`UpstreamLightPalette` holds exact opaque sRGB values. `ConcordTheme` maps semantic page/card/menu/sheet/lens/text roles to them only for the matching default light scheme. Blue uses 122/255 exactly, not a rounded 0.478 green channel. Cards, shared menus, app foreground and pressed/divider ink reference the semantic roles.

The production dock's existing `.topLeading` full-width frame from b8dd976, geometry, gesture state machine, tab identity, lifecycle and routes are retained. Configuration layout work is separately documented in `profiles-reference-layout.md`; no subscription or profile data is removed by a palette update. Status/error colours, code syntax, brand graphics and intentional white foreground glyphs are not palette backgrounds.

## Verification

- `python3 tools/test_upstream_palette.py`: explicit static role and wiring assertions only.
- Existing production Swift helper regressions run in macOS CI.
- `test_navigation_dock_render.py` now extracts the actual production palette, complete ConcordTheme, Color mixing helper and ThemeAccent/ThemeColorStyle enums. Its tiny iOS app stubs only theme preference storage/localization and core-free hosting dependencies, not palette values.
- XCUITest reads resolved UIKit sRGB values back for ten roles, tests default-theme guards and the pure-black branch, and retains existing 320/390/430pt layout/tap/lens tests and old-centering A/B control. The native screenshots and JSON attachments are evidence for this standalone production extraction, not for a complete app or a physical Android/iPhone.
- Full unsigned arm64 archive remains required. Physical device gestures, original crash reproduction and live VPN networking are separate acceptance work; CI must not be described as proving these.
