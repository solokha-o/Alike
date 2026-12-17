# Dynamic Type for the app fonts

Before and after captures for the change that made `Font.app*` text styles.

- `*-before.png`: develop at 30410181, default text size (Large).
- `*-after.png`: this change, default text size.
- `*-xxxl.png`: this change, XXXL text size.

Device: iPhone 18 Pro simulator, iOS 27.3, light. Data: the DEBUG fake library.
Images are scaled to half size. Regenerate with `FakeLibraryScreenCaptureTests`
and `TEST_RUNNER_ALIKE_SCREENSHOT_TEXT_SIZE` (see `../ipad/baseline/README.md`).

`details-status-xxxl-before.png` and `details-status-xxxl-after.png`: the review
status icon at XXXL before and after its frame scales with the caption text.
