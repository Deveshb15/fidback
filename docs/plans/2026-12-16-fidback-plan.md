# Fidback: annotate the screen, get screenshots on the clipboard

Status: **built (phases 1–6). Waiting on the owner's hands-on check (section 7).**

## 1. The job

Today: screenshot → open it → mark it up → explain → repeat for every screen.

Wanted:

1. Press one shortcut to start a session.
2. Hold Fn and draw or write directly on the live screen.
3. Scroll, click, switch apps or Spaces, and draw again on the new view.
4. Press the same shortcut. Every annotated view lands on the clipboard as its own screenshot.
5. Paste into Slack, Linear, GitHub, ChatGPT/Claude, wherever.

**Done means (the check we run at the end):** in Chrome, press the shortcut, hold Fn and circle something, scroll down, hold Fn and draw an arrow on something else, press the shortcut, paste into Slack → two images arrive, each showing the page at its own scroll position with its ink on it. Same paste works in Linear and one AI chat.

## 2. What exists today

From app store listings found on 2026-12-16 (not installed or tested):

| App | Live drawing | Click-through while ink stays | Built-in capture | Multi-shot session → clipboard |
|---|---|---|---|---|
| [Presentify](https://apps.apple.com/app/presentify-screen-annotation/id1507246666) | yes | hold Fn ("interactive mode") | its FAQ says use ⌘⇧3 / ⌘⇧4 | no |
| [ScreenBrush](https://apps.apple.com/us/app/screenbrush/id1233965871) | yes | hold Fn | "snapshots" | not listed |
| [SketchMouse](https://apps.apple.com/app/id6757370342) | yes | "Ghost mode" | screenshot tool + snapshot manager | not listed |
| [Annotify](https://apps.apple.com/us/app/annotify/id6749555723) | yes | not listed | built-in screenshot | not listed |

The drawing overlay is a known pattern. Ours is the session: each annotated view becomes its own shot, and one shortcut hands all of them over.

## 3. How it works

### Ink belongs to one view

Ink on the live screen is pinned to screen pixels, not content. Once the screen changes, old ink points at the wrong thing. So when the screen is about to change, the ink is saved as a shot and cleared.

### When a shot is taken

Saving a shot when Fn is released would give you one shot per stroke. And snapping *when* you scroll is too late: the app is already scrolling. So the work is split in two:

1. **Fn released → capture now, keep it as the pending shot.** The screen is exactly what you drew on. Draw more (Fn again, no screen change) → recapture and replace the pending shot.
2. **Screen changes → commit the pending shot, clear the ink.** "Screen changes" = scroll, click, app switch, Space switch.
3. **Shortcut → commit the pending shot, copy all shots, end the session.**

```
 shortcut   hold Fn, draw   release Fn        scroll / click / ⌘Tab     hold Fn, draw   release   shortcut
 ───────►   ─────────────►  capture → pending ─────────────────────►    ─────────────►  pending   ───────►
 session on                 (ink stays)       commit shot 1, clear ink                  shot 2    commit, copy 1..2, end
```

### Pieces (native Swift + AppKit, macOS 14+)

| Piece | Built with | Why |
|---|---|---|
| Menu bar app, no Dock icon | `LSUIElement` | Out of the way |
| Start/finish shortcut (⇧⌘2, changeable later) | Carbon `RegisterEventHotKey` | No Accessibility permission |
| Fn held? | poll `NSEvent.modifierFlags` (`.function`) while a session is on | Watching key events system-wide needs Accessibility; reading the current modifier state should not (**not tested yet**, Phase 1 checks it) |
| Screen changed? | global `NSEvent` monitors for scroll and mouse-down, `NSWorkspace` notifications for app and Space switches | Apple's docs say only *key* events need Accessibility for global monitors |
| Overlay | one borderless transparent non-activating `NSPanel` per display, level `.screenSaver`, `canJoinAllSpaces` + `fullScreenAuxiliary` | Over everything, including full-screen apps, without stealing focus |
| Draw vs pass-through | overlay `ignoresMouseEvents = !fnHeld` | Fn down: overlay catches the mouse. Fn up: clicks go to the app |
| Ink | a plain `NSView` drawing strokes, arrows, text | Small, no framework |
| Tool pick | HUD buttons, plus hold ⇧ while drawing for an arrow | Watching number keys system-wide would need Accessibility |
| Capture | ScreenCaptureKit `SCScreenshotManager`, whole display, overlay included | Ink baked in at Retina resolution. Screen Recording permission once |
| Shots on disk | PNGs in `~/Pictures/Fidback/<session>/` | Paste needs files, and nothing is lost if the clipboard gets overwritten |
| Clipboard | one `NSPasteboardItem` per shot with `public.file-url` | Spike-proven, see the decision log |
| HUD | small floating pill: tool + shot count ("Pen · 2 shots") | Always shows the session is on |

### Every state

| State | What you see | Way out |
|---|---|---|
| Idle | menu bar icon only. Fn works as normal | shortcut → Session |
| First run | asks for Screen Recording, with a button to System Settings. Tip to set "Press 🌐 key to: Do Nothing" | granted → Session |
| Session, Fn up, no ink | HUD "Pen · 0 shots", everything clickable | hold Fn |
| Fn held | overlay catches the mouse, cursor becomes a pen | draw. Fn+1/2/3 switches tool |
| Text tool | Fn + click places a text box that takes the keyboard until Enter or Esc | Enter keeps it, Esc drops it |
| Fn released, ink on screen | ink stays, pending shot captured silently | draw more, or change the screen |
| Screen changes | quick flash, shot count goes up, ink clears | keep going |
| ⌘Z (while Fn held) | removes the last stroke, recaptures pending shot | |
| Finish, N ≥ 1 | toast "3 shots copied" + thumbnails, click to open folder | Idle |
| Finish, nothing drawn | overlay closes, clipboard untouched | Idle |
| Capture failed (permission revoked) | ink stays on screen, error toast with fix | ink is never dropped on failure |
| Esc (Fn up, outside text box) | asks "discard N shots?" if N ≥ 1 | Idle |

### Known limits

- **Keyboard-only screen changes aren't seen.** Switching browser tabs with ⌃Tab or ⌘1 doesn't clear the ink, because seeing keystrokes needs Input Monitoring permission. Clicking a tab works fine. Upgrade path: an optional Input Monitoring toggle in settings.
- **The 🌐/Fn key has its own system action.** If System Settings → Keyboard → "Press 🌐 key to" is set to emoji, dictation, or input source, releasing Fn may trigger it. Presentify and ScreenBrush have the same issue (assumed, not checked). First run tells you to set it to "Do Nothing". Upgrade path: a different hold key if this annoys you.

## 4. Decisions

| # | Decision | Picked |
|---|---|---|
| D1 | Draw/Interact switch | **Hold Fn to draw** (you) |
| D2 | Shot area | **Whole display you drew on** (you) |
| D3 | Multiple shots on clipboard | **Finder-style file items** (spike) |
| D4 | v1 tools | **Pen, arrow, text, undo, 3 colors** (you) |

## 5. Phases (riskiest unknown first, each ends in a check)

| # | Phase | Check that ends it |
|---|---|---|
| 0 | ~~Clipboard spike~~ **done** | Multi-image paste works in every app tried |
| 1 | **Skeleton + Fn.** Menu bar app, ⇧⌘2 session, overlay on every display and Space, Fn polling flips click-through, HUD | With no permission granted: hold Fn → overlay catches clicks; release → scroll Chrome under it. Works over a full-screen app. If Fn polling needs a permission, stop and decide |
| 2 | **Ink.** Pen, undo, colors | Smooth strokes on Retina, ⌘Z removes the last one |
| 3 | **Capture + session.** Permission flow, pending shot on Fn release, commit on scroll/click/app/Space change, PNGs on disk | Two draw-scroll-draw rounds leave two PNGs, each with the right ink on the right content, none showing mid-scroll frames |
| 4 | **Clipboard.** File-item writer, "N shots copied" toast | **The section 1 check** in Slack, Linear, one AI chat |
| 5 | **Tools.** Arrow, text, Fn+1/2/3, HUD buttons | Each tool draws, undoes, shows in the shot |
| 6 | **Polish.** Custom shortcut, Esc/discard, first-run 🌐 tip, launch at login | Every row of the states table reproduced by hand |

Phases 1–4 are the usable app. 5–6 make it nice.

## 6. Decision log

| Date | Decision | Why |
|---|---|---|
| 2026-12-16 | Ink is saved and cleared when the screen changes, not kept pinned | Screen-pinned ink points at the wrong content after any scroll |
| 2026-12-16 | Native Swift/AppKit, macOS 14+ | Overlay, Spaces and capture are native features. ScreenCaptureKit's screenshot API needs macOS 14 |
| 2026-12-16 | Shots are always saved to disk too | File paste needs files, and an overwritten clipboard shouldn't lose feedback |
| 2026-12-16 | Rigor: medium. No architect/arena run | Personal tool, reversible, no one-way doors. The real unknown (clipboard) was answered by a spike |
| 2026-12-16 | **D3: Finder-style file items (`public.file-url` per shot).** Stitched image stays a menu fallback | Spike: one paste gave 2 images in T3 Code (seen), and you reported the same in all the apps you tried (Slack, Linear, GitHub, AI chats, iMessage, Notion) |
| 2026-12-16 | Spike note: `writeObjects([NSURL])` wrote 0 items, a hand-built `NSPasteboardItem` with `.fileURL` worked | Cause unknown, possibly the agent's command sandbox. Recheck inside the real app |
| 2026-12-16 | **D1: hold Fn.** Capture on Fn release as a pending shot, commit on screen change | Committing on release = one shot per stroke. Capturing on scroll = too late, the app is already moving |
| 2026-12-16 | D2 whole display, D4 pen/arrow/text | Your picks |
| 2026-12-16 | Shortcut is **⇧⌘2**, not ⌥⌘F | ⌥⌘F is Find & Replace in VS Code, Cursor and Xcode, and a Carbon hotkey would steal it everywhere. ⇧⌘2 sits next to the system screenshot keys (⇧⌘3/4/5) |
| 2026-12-16 | Tool shortcuts are HUD buttons + ⇧-drag for arrows; undo is ⌥⌘Z only during a session | Plain keys while fn is held would need a system-wide key monitor (Accessibility permission) |
| 2026-12-16 | Capture at the *first fn press* of a view, ink composited by Fidback | Our windows are excluded from the capture, so the HUD never appears in shots and ink is drawn at full pixel resolution. Composite is testable without screen access |
| 2026-12-16 | Mascot "Nib" (plush felt marker) + app icon, GPT-6.3 Astra via Codex | Same house style and method as Klipper's crew; provenance in `Resources/art/PROVENANCE.md` |

## 7. Build log

Design references (2026-12-16): Mobbin web search for floating annotation toolbars ([Fabric](https://mobbin.com/screens/b8e97bec-1c2d-4d78-b880-a32a51b32113), [Magnific](https://mobbin.com/screens/5ab4049c-6f3a-4e9c-aff7-26d76dd6637d), [Runway](https://mobbin.com/screens/250491a7-2a11-43ec-bfa9-c046731b6c00)): compact bottom-centred pill, icon-only tools, one solid primary action on the right. Dribbble search found no matching shot. Klipper's design system (true-grey chrome, white pill primary, plush mascots, two motion curves) is the house style.

Delight beats: Nib pops up behind the HUD while fn is held; each shot shrinks from full screen into the HUD stack (iOS-screenshot style); the stack fans and bumps; the toast deals the shots like photos while Nib cheers; Reduce Motion turns all of it into fades.

| Step | Check | Result |
|---|---|---|
| Core | `swift test`: ink lands at the right pixels at 2x, text sticker, arrow head, PNG round-trip, one pasteboard item per shot, fn-key setting, thumbnail size | 8/8 pass |
| UI | `Fidback --render-ui <dir>` renders HUD (empty, drawing, shots, discard), toast (copied, error), welcome (setup, ready) and a composited shot to PNG; reviewed by eye | Fixed: arrow-head shadow seam, toast subtitle wrap, welcome title truncation, missing setup icons, window height, disabled button contrast |
| Bundle | `scripts/bundle.sh`: release build, `.app`, `.icns`, signed with the Apple Development identity, `codesign --verify --strict` | Pass |
| Review | Fresh-eyes reviewer (Opus, code only): 12 findings | Fixed 10: session restart during cleanup (high), overlay stealing keyboard focus, × discarding a saving shot unasked, stale background (now recaptured on every fn press), lost ink on save/capture failure, one bad display failing all, finish while fn held, stale fn state, editors left open on other displays, ink lingering during PNG encode. Smaller HUD shadow for #12. Not fixed: displays added mid-session (#9) |
| Install | `scripts/bundle.sh --install` | `/Applications/Fidback.app` built, signed (`fun.devesh.fidback`), launched |
| Live | Real fn, real mouse, Screen Recording, paste into Slack | **Not tested by the agent**: its shell has no Screen Recording and can't press keys. Owner check below |

Owner check (the section 1 predicate): open Fidback, allow Screen Recording, reopen, ⇧⌘2, hold fn and circle something in Chrome, scroll, hold fn and draw an arrow, ⇧⌘2, paste into Slack → two images.

| Date | Decision | Why |
|---|---|---|
| 2026-12-16 | **Picking Text arms it:** the next click places a note without fn; Return/Esc goes back to the pen. Focus returning to the app you were marking up is not a screen change | Owner report: scribbling, then switching to Text took a shot. Clicking without fn to place the note passed through to the app and counted as a screen change, and ending a note handed focus back to the app, which looked like an app switch |
| 2026-12-16 | **Audit fixes (ponytail-audit #2–#8):** old sessions pruned at launch (30 days, Fidback-named folders only); on-screen ink moved into a tested `Sheet` type in FidbackCore; a display change mid-session saves the current view and rebuilds overlays for the new layout; mascot art cached; clipboard spike removed (results are recorded above); relaunch passes the app path as a shell argument | Shots folder grew forever, session logic had no tests, ink landed on the wrong display after plugging in or unplugging a monitor (reviewer #9) |

| Step | Check | Result |
|---|---|---|
| Audit fixes | `swift build`; `swift test` (adds `Sheet` undo/take/restore and prune tests) | Build clean; 13/13 pass. Display hot-plug mid-session **not tested** (needs a real monitor plugged in during a session) |

| Date | Decision | Why |
|---|---|---|
| 2026-12-16 | **Frame tool:** a fourth toolbar button. Picking it arms it (no fn), you drag a rectangle, the outside dims, and shots of that display keep only the frame. The frame stays across views until **Clear** (a pill above the HUD). Drag a corner to resize, inside to move, outside for a new one. A display change clears it | Owner: "if I had to screenshot a particular part that should be possible". Owner picked the Frame tool and "stays until cleared" over auto-crop-to-ink and pick-area-at-start. Pattern from macOS ⇧⌘5 and CleanShot X (dimmed outside, handles, size label) |

| Step | Check | Result |
|---|---|---|
| Frame tool | `swift test` (crop keeps the right pixels at 2x, drag rect ignores clicks and stays on the display, move stops at edges); `--render-ui` HUD frame-armed, framed, discard and `shot-framed.png`, by eye | 15/15 pass. HUD panel widened 640 → 720 because the Discard confirm wrapped "2 shots". The on-screen dim, handles and size label are AppKit layers, **not rendered or tested** without a real screen |
