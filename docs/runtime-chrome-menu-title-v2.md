# Menu measurement and native leading title: runtime follow-up

## Why this is a new production candidate

The exact `034cc944ca143fd91c08570b604fe6ce3b5e8f19` package built successfully but did not resolve the long provider menu. Native diagnostics run 47654946106 executed nine component tests: five passed and four failed, with only 13 of the required 41 PNG attachments. The real capped-menu recording still showed roughly the 110pt fallback viewport and clipped content; the positive-height callback did not arrive. The exact hidden/preference-tree mechanism was not isolated and is not asserted here.

Full-App run 47654886730 built the real Go/Rust/FFI libraries, complete production App and actual UI-test target, and passed the real AppGroup/Core prelaunch gate. It then really pushed Tools → General, where the title's AX width was zero and the failure screenshot also lacked the title. No successful navigation checkpoints or dark run were obtained. This was not the earlier Tools-query issue.

The next candidate therefore changes production; it must get a new source identity and rebuild. Do not describe it as a facility-only revision of the 034cc94 IPA, or mark that old IPA repaired.

## Narrow production changes

Only two files change relative to 034cc94:

- `ProfilesView.swift`: the same-width, vertically natural measuring copy submits real GeometryReader height on appearance and height changes. One finite/positive/ceil/deduplicated update path updates local height and the existing parent callback. The copy is transparent, non-interactive and AX-hidden. It no longer depends on preference propagation through the hidden subtree. Actual menu rows, actions, labels, widths, fonts, limits, scroll view and overlay implementation stay unchanged; no row-height estimate replaces measurement.
- `DesignSystem.swift`: `UpstreamNavBarModifier.leadingContent` requests its horizontal ideal size using `fixedSize(horizontal: true, vertical: false)`, so the native leading item need not negotiate only the 44pt back button plus 12pt gap and compress its title away. Original title/font/line limit/scale factor/header trait, rounded back action, iOS26 hidden shared background and older-system fallbacks remain. Very long titles, narrow layouts and extreme Dynamic Type still require actual runtime review; this is not an exhaustive layout guarantee.

The new precise inverse layer reconstructs all 118 production Swift files to the real 034cc94 bytes before applying the existing rounded → bc37b30 → earlier business guards. Previous manifests and business hash literals are not re-recorded. UI extraction and SDK builds always read the actual new production source, never inverse text.

## Faithful component host, unchanged assertions

The native-back component fixture previously constructed a ToolbarItem without the production shared-background policy. Its corner pixel assertion failed. The host now extracts the production toolbar block with its compiler/availability branches and replaces only the original leading-content slots with the actual extracted back control and existing probes. It does not draw a substitute background or relax the pixel tolerance. This fixture correction is not evidence of a successful rerun.

All original four and added five component tests, the required 41 screenshots, actual AX taps, capped-menu swipe, complete labels, geometry and pixel limits remain. Complete-App tests continue to require real visible titles and actual navigation; they are not changed to accept the missing title.

## Legacy acceptance is still blocked

The separate legacy OLD_A run stopped in its first natural scene's live-theme phase at callback 79 because the 8-frame queue was full. All 78 admitted frames were written, but the missing admission is a hard failure. Original cadence diagnostics on the real timestamps yielded 59.087ms upper median, above the unchanged 50ms limit. FIXED and OLD_B did not run. No queue expansion, discarded PNG, quality reduction, changed pixel threshold or false ABA result is part of this follow-up.

## Required verification

Local Python contracts, exact byte reconstruction, source generation and scoped syntax checks are not SDK/UI/visual PASS. Build the new exact commit, run all nine component tests and collect 41 fresh required screenshots, and execute the complete real-App light/dark route, return and gesture inventory without sample-mode shortcuts or starting VPN. Preserve explicit blockers and `REVIEW_REQUIRED`; component success alone cannot accept all pages, black-line disappearance, interactive-pop semantics, device VPN or external networking.

Build/signing artifacts must name the actual production commit. `main` stays untouched. Do not overwrite a previously delivered IPA or rename it as the new production fix.
