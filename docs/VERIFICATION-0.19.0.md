# CleanNest 0.19.0 verification

This record describes the local candidate at Build 83. The build remains a local verification artifact until a separate distribution process completes.

## Native storage and stage work

The candidate includes a read-only storage stage snapshot with allocated, reclaimable, protected, risk, destination, and prescription fields. The overview, Pro Workbench, local model, agent workspace, and source-prevention pages consume that snapshot without disk access on the main actor. Model accounting resolves nested links, de-duplicates physical inodes, reports orphaned Hub blobs and retired KV directories, and protects resident models.

## Verification commands

The final command transcript records the exact XCTest totals, the self-test result, the two strict localization audits, the strict UI matrix, and arm64 and x86_64 Release builds. The UI matrix uses isolated demonstration data and exports two-times PNGs outside the repository. Manual keyboard, VoiceOver, thermal hardware, and multi-hour residency review remain separate from these automated checks.

The final automated run executed 1,150 tests with 2 skipped and 0 failures. `CleanNestSelfTest` passed all checks. Both localization audits reported 6,952 catalog entries per language, with 0 static misses and 0 dynamic reviews. The strict UI matrix rendered 300 cases and 2,514 key frames with 168 title contrast checks, 0 HSV-positive renders, 0 render errors, 0 text risks, and 0 static findings. Release builds completed for arm64 and x86_64.

## Motion and low-power behavior

Interactive projection, lift, and rim sweeps use the bounded native motion clock. The static end frame is painted when a window is unfocused, hidden, minimized, occluded, thermally constrained, in low-power mode, or configured for reduced motion. Idle process measurements must be recorded from the isolated Build 83 candidate and include the lifetime maximum physical footprint.

The 60-second isolated measurements recorded 0.1178 percent CPU, 20.9228 MiB maximum and 19.8134 MiB final for the menu bar mode, 0.1550 percent CPU, 302.3291 MiB maximum and 36.0479 MiB final for the desktop three-card mode, and 0.0629 percent CPU, 15.7508 MiB maximum and 15.1102 MiB final for the floating capsule component. The desktop three-card lifetime maximum exceeds the 50 MiB target during initial native rendering even though its steady-state footprint is below that threshold.
