# Mascot provenance

Nib is an original plush felt-tip marker made for Fidback.

- **Made with:** OpenAI GPT-6.3 Astra through Codex's built-in image generation tool, 2026-12-16. The tool did not report a separate image model identifier.
- **How:** Klipper's `play.webp`, `snip.webp` and `clapper-idle.webp` were the style references for `nib-idle.png`. The 1024 px idle PNG was the reference for the drawing and done poses. All three used `transparent_background: true` for real alpha. No colour keying or background removal was used.
- **Processing:** resized the generated PNGs with `sips -Z 1024`, then made `@256.png` copies from those files with `sips -Z 256`.

## Prompts

Shared ending for each mascot prompt: "Match reference design, fabric, colors, expression, lighting and camera angle exactly. One whole plush centered at 88% height. Square 1024x1024 PNG, true transparent background, alpha zero outside and through openings. No backdrop, floor, cast shadow, shadow plate, halo or checkerboard."

| File | Prompt (before the shared ending) |
|---|---|
| `nib-idle.png` | Create Nib, an original plush felt-tip marker pen for Fidback. The three reference photos are house style references only. Make a fourth, distinct toy with precisely their raised soft white felt eyeballs touching side by side, glossy black bead pupils looking up-right with tiny white catchlights, small curved black embroidered smile, finely visible perimeter stitching, fuzzy wool felt and soft studio light. Upright chunky short cylindrical warm tomato red #E5533D felt barrel, gently rounded bottom, two short stubby red felt arms slightly open, no feet. A cream felt cap band around the shoulder and a prominent tapered soft rounded marker nib in matching tomato red pointing straight up out of the band. Face large on the red barrel. Simple unmistakable silhouette at 40px. No text, logos or props. |
| `nib-drawing.png` | Repose the exact reference toy Nib in drawing mode. Turn the whole marker tip-down, tilted 20 degrees from vertical so the rounded barrel end is high at upper right and the cream collar and single red tapered nib are BELOW the face pointing down-left. Keep the face readable right-side up on the barrel with focused glossy eyes looking down-left at the tip and a tiny pink felt tongue poking out to one side in concentration. Short arms spread for balance. From the very point of the nib a short continuous thick tomato red yarn strand trails to the right in a loose wavy squiggle, fully inside the frame, part of the toy. Keep identical proportions and seams. Only pose, expression and yarn change from reference. No other objects or text. |
| `nib-done.png` | Repose this exact upright Nib marker plush for a joyous cheer. Both stubby red arms lifted high in a V beside the eyes with tips reaching the cream band. Closed happy eyes, each a thick black embroidered upside-down U arc on the same white felt eye cushions, no pupils. Big wide embroidered smile. Keep all other details, proportions, red nib pointing straight up, cream collar, seams and colors identical. No accessories, confetti, or text. |

## App icon

`icon.png` shows Nib on a deep ink navy felt tile.

- **Made with:** OpenAI GPT-6.3 Astra through Codex's built-in image generation tool, 2026-12-16, with the 1024 px `nib-idle.png` as the reference and `transparent_background: false`.
- **Processing:** scaled the second full-bleed square to 824 px, clipped it to a superellipse (n = 5) and centred it on a transparent 1024 px canvas using Core Graphics. The black drop shadow uses 30% opacity, a 12 px downward offset and 28 px blur.

| File | Full prompt |
|---|---|
| First composition (unused) | Make a macOS app icon artwork of this exact character. Square 1024x1024, FULL-BLEED artwork that fills the whole square edge to edge (no rounded corners, no border, no tile drawn inside, no transparency) because the square is masked to Apple's squircle afterwards. Background is a soft felt fabric surface in deep ink navy #1F2A44 with a gentle top-left studio light and a faint vignette. Nib sits centred, about 72% of the canvas height, front three-quarter view, arms slightly open, happy eyes looking up-right and a small smile, soft contact shadow below. Match the reference's fabric, stitching, colours, face and proportions exactly. No text, no letters, no other objects. Must read clearly at 32px. |
| `icon.png` | Make a macOS app icon artwork of this exact character. Square 1024x1024, FULL-BLEED artwork that fills the whole square edge to edge (no rounded corners, no border, no tile drawn inside, no transparency) because the square is masked to Apple's squircle afterwards. Background is a soft felt fabric surface in deep ink navy #1F2A44 with a gentle top-left studio light and a faint vignette. Nib sits centred, about 72% of the canvas height, front three-quarter view, arms slightly open, happy eyes looking up-right and a small smile, soft contact shadow below. Match the reference's fabric, stitching, colours, face and proportions exactly. No text, no letters, no other objects. Must read clearly at 32px. Zoom out. Leave a generous unbroken strip of empty navy felt across the top 14% and bottom 14% of the frame. The tip starts at y=144 and bottom of the toy ends at y=880 on the 1024 grid. |

## Checks

Core Graphics returned alpha 0 at all four corners of each of the seven exported PNGs. Visual inspection on white and dark backgrounds showed no visible halo or checkerboard. The inspection included 256 px and 40 px mascots and a 32 px icon.
