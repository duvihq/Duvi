# Duvi design

The **white page on black with a prismatic edge** is the primary identity.
The dark page is an alternate for large dark surfaces. Both share the same
silhouette, bookmark, and four-point star.

## Client development

- [UI and interaction guidelines](ui-ux.md) cover adaptive layouts, navigation,
  accessibility and the assessment states.
- [Interface icons](icons.md) define the Kubai color preset and semantic mappings.
- [Motion guidelines](motion.md) cover timing, gesture cancellation, reduced
  motion, profiling and the Telegram iOS source references.

## Build and review

From the repository root, use Node.js 22 or newer, npm and ImageMagick 7
(`magick`). For exact board typography use macOS with Avenir Next, PingFang SC
and the Swift command line tools. Other systems use installed fonts for board
text and need a Chinese font for the localized examples. Icons and wordmarks
are drawn as paths.

```sh
cd design
npm ci
npm test
```

Run `npm run build` after edits. Review `dist/previews/overview.png`,
`editions.png` and `expressions.png` in the same directory. Inspect the 16 px
favicon and 64 px icon at actual size. Git ignores the reproducible exports
in `dist/`. Edit the source files below and regenerate before distribution.

| Source | Responsibility |
| --- | --- |
| [Artwork](brand/artwork.cjs) | Shared vector paths, gradients, faces, optical sizes and wordmark |
| [Boards](brand/boards.cjs) | Identity overview, comparison, expressions and repository preview |
| [Chinese catalog](locales/zh-CN.json) | Localized learner-facing copy for the expression examples |
| [UI tokens](tokens/duvi.css) | CSS variables, typography, button and interaction states |
| [Exporter](scripts/export.cjs) | Output names, formats, sizes and rasterization |
| [Checks](scripts/verify.test.cjs) | SVG references, export dimensions and favicon entries |

## Choose an export

All paths below are relative to `design/dist/`.

| Use | File | Guidance |
| --- | --- | --- |
| GitHub organization avatar and app master | `icons/primary-square-1024.png` | Opaque full bleed. Let the platform apply its mask. |
| GitHub repository social preview | `github/social-preview.png` | 1280 by 640. Check the entire wordmark before publishing. |
| Finder, profile or web | `icons/primary.svg` | Rounded PNGs at 64, 128, 256, 512 and 1024 px |
| Dark alternate | `icons/dark.svg`, `icons/dark-square-1024.png` | Use at 64 px or larger. Keep white reflections against indigo. |
| Browser | `icons/favicon.ico`, `icons/favicon.svg` | Simplified face and wider edge for 16, 32 and 48 px |
| Dark surface | `logos/lockup.svg`, `logos/reverse.svg` | Horizontal signature at 144 px or wider, wordmark at 80 px or wider |
| Light surface or print | `logos/wordmark.svg`, `logos/mono.svg` | The single-color face uses transparent cutouts. |

Updating the exports leaves GitHub, Finder and application settings untouched.
The Flutter client can consume approved exports without a runtime Node dependency.

## Character and voice

The D leans nine degrees toward a discovery. Its yellow bookmark holds the
reader's place. The spark doubles as the dot of the wordmark's i. Keep one
i-stem width clear around the wordmark. Preserve the tilt, proportions and
light direction. The rim includes its own glow.

Use the transparent faces in `expressions/` on black at 64 px or larger.
Keep the eyes and mouth expressive while the page stays still.

| Face | Teaching moment | Example |
| --- | --- | --- |
| `curious.svg` | Invite observation | Does the Moon make its own light? |
| `listen.svg` | Give the learner time | What made you think of that? |
| `hint.svg` | Offer one clue | Which side of a ball lights up when you shine a light on it? |
| `happy.svg` | Acknowledge a discovery | You found the bright side! The Moon reflects sunlight too. |

Return to curiosity after a wrong guess. Explain uncertainty. Never use the
listening face to signal microphone activity.

## Interface

Use paper or white for reading, ink for text and a single black primary
action with white type. Pair mint discoveries and yellow hints with ink labels.
Reserve prismatic gradients for artwork. Use Avenir Next for Latin text and
PingFang SC for Chinese with system fallbacks.

Set titles at 32/42, questions at 22/31, body text at 16/26 and supporting
labels at 14/21 px. Use a 4 px grid with 8 px between related items, 16 px
between paragraphs and 24 px card padding and corner radius. The
`duvi-action` class includes a 48 px minimum target, keyboard focus,
hover, pressed, disabled and reduced-motion styles.
