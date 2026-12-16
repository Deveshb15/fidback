# Fidback

Hold **fn** and draw on your live screen. Scroll or switch apps whenever: every view you mark up becomes its own screenshot. Press **⇧⌘2** to copy them all, then paste anywhere.

Only need part of the screen? Pick **Frame** (the dashed box) in the toolbar and drag around it. Every shot keeps just that part until you press **Clear**.

- **Build & install:** `scripts/bundle.sh --install` (needs Xcode 16+, macOS 14+). Put your signing identity in `scripts/.signing-identity` (or set `SIGN_ID`) so Screen Recording permission survives rebuilds; without one it signs ad-hoc.
- **Tests:** `swift test`
- **Look at every UI state without a screen:** `swift run Fidback --render-ui /tmp/fidback-ui`
- **Shots live in** `~/Pictures/Fidback/<session>/`. Sessions older than 30 days are deleted when Fidback launches; other folders there are left alone.
- **Design and decisions:** `docs/plans/2026-12-16-fidback-plan.md`. Art provenance: `Resources/art/PROVENANCE.md`.
