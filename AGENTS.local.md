# Workspace guidance, December 10, 2026

AGENTS.md is managed; do not edit it. Its historical status and test-count statements are superseded by current source and verification evidence in README.md, ARCHITECTURE.md, RELEASE_PLAYBOOK.md and docs/.

- Public version 3.7 is verified in App Store Connect. Version 3.8 build 1 is the internal candidate. Resolve the archive identity and Apple delivery through RELEASE_PLAYBOOK.md.
- Schema V13 adds optional session evidence. Preserve frozen V12; use migration and backup tests before shipping further schema changes.
- The 3.8 gate discovers 678 unit cases on Xcode 27, 677 on Xcode 26.6, and 85 UI cases per device. Preserve actual result bundles and report device-specific skips. The standalone Watch gate still requires real ocean sessions.
- Production iPad navigation is enabled by default in UI tests; legacy flow tests opt into UITESTS_CLASSIC_NAVIGATION=1. Always run production-navigation coverage for sidebar/split changes.
- Only the Peak app source group is synchronized. Register new PeakTests, PeakUITests and PeakWidgets files in the project.
- Keep one xcodebuild active at a time; coordinate with other agents before running it.
- See docs/SURFER_VALIDATION.md for the prepared pilot and uncompleted physical-device inputs. Apple analytics reporting adds no in-app telemetry SDK.
