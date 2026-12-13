# Duvi interface icons

Use [Kubai Icons in Line style](https://icons.kubai.design/icons/?style=line)
with **Color** for product controls and learning content. Keep the approved
[Duvi identity](README.md) for the app icon, mascot, favicon and organization
avatar. System-owned controls retain their native indicators and behavior.

## Selection and color

Use the [Line guide](https://icons.kubai.design/docs/guides/line/) for the
export options. Duvi uses the `line-duo` variant on a 24-unit grid with
2-unit strokes. This is a Duvi preset. Give each meaning a consistent accent
and use the lighter tone for secondary details. Avoid mixing Layered, Two-tone
and Line artwork in a control group.

Start with the [education set](https://icons.kubai.design/icons/sets/education/).
The following accents apply on white and paper surfaces. Keep the label in ink.

| Meaning | Kubai name | Stroke | Use |
| --- | --- | --- | --- |
| Practice | `quiz` | #5747C6 | Start or resume an assessment |
| Lesson | `book-open` | #087B71 | Open a recommended Lesson |
| LM Wiki Card | `book-marked` | #315DA8 | Read the related Knowledge Node explanation |
| Hint | `lightbulb` | #996100 | Request one clue |
| Written response | `notebook-pen` | #6740A7 | Edit a draft |
| Achievement | `award` | #AB4C25 | Recognize a completed milestone |

- Use 24 logical pixels for actions and rows, 20 for inline labels and 32
  for featured learning destinations. Keep a 48 by 48 target for actions.
  Align to the text block and preserve the square view box.
- Keep the same icon and accent across destinations. Indicate selection with
  a visible marker or surface plus selected semantics. Never use accent alone
  to communicate correctness. Preserve a legible silhouette at 3:1 or higher
  against the adjacent surface. Test the actual rendered size.
- For black controls or dark surfaces, export a brighter stroke and recompute
  the secondary tone against that background. Verify contrast again. Avoid
  global tinting that flattens the two colors. Preserve directional behavior
  for Back and Forward in RTL without mirroring books or awards.
- Give icon-only actions a localized accessible name and tooltip. Exclude a
  decorative glyph from semantics when its adjacent label names the action.

## Flutter handoff

1. Select the named icon and record the source version, variant, stroke and
   colors in the consuming asset manifest. Export the static rest pose with
   resolved colors using the browser or Kubai's `lineStill()` tool.
2. Check the standalone SVG for unresolved CSS variables, external references
   and scripts. Compare the Flutter rendering with the export before shipping.
   Bundle only the assets used by the feature. Never fetch icons during a session.
3. Retain the upstream copyright and license text with distributed assets
   and include it in the product's third-party notices. See the
   [Kubai license](https://icons.kubai.design/license/).
4. Verify default, pressed, selected, disabled, keyboard focus and reduced
   motion states on light and dark backgrounds. Follow the
   [icon motion rules](motion.md#interface-icons).
