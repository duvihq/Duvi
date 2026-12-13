# Duvi UI and interaction guidelines

Use this guide when building or reviewing Flutter screens. The [brand guide](README.md)
defines the visual language. The [motion guide](motion.md) defines transition
behavior and links to the Telegram iOS implementations that informed these choices.
These are target behaviors. The current app is an assessment prototype.

## Keep the learner oriented

On every screen the learner should be able to tell what they are working on,
what just changed and what they can do next. Keep the Question in place while
its answer changes. Use a new route for a Lesson, a temporary surface for a
hint and an inline update for grading. Do not turn each step into a new page.

| Intent | Surface | Return behavior |
| --- | --- | --- |
| Select or change an answer | One radio group, whole row tappable | Update the check and enable Submit. Stay on the Question. |
| Ask for a hint | Short inline disclosure, sheet for a worked example | Close restores the initiating control and reading position. |
| Review an Attempt | Feedback below the prompt and selected answer | Keep the result until the learner chooses Next. |
| Read an LM Wiki Card | Compact sheet or wide supporting pane | Restore the prior pane and scroll anchor on close. |
| Open a recommended Lesson | Detail route with title and Back | Return to the same feedback, Lesson row and scroll position. |
| Leave without submitting | Normal platform Back | Preserve the draft where supported. Confirm only when work would be lost. |

### Navigation and input

- Use the [existing router](../apps/client/lib/app.dart) for destinations.
  Respect iOS edge back, Android system back, browser history and desktop
  shortcuts. Keep a visible Back or Close control. The topmost surface handles
  dismissal once. Escape closes a transient surface before leaving a route.
- Put the destination name in the header. A large title may collapse as content
  scrolls. Preserve the same accessible title and reserve space for Back.
  Separate the bar from scrolling text with a surface or hairline.
- Only one surface owns a gesture. Horizontal row actions yield to edge back.
  Long press and swipe may reveal shortcuts with a visible menu equivalent.
  Never submit, grade or discard an answer on drag, pointer-down or long press.
- Use a modal focus scope for sheets. Include a title, explicit Close and
  scrollable content. Apply keyboard and safe-area insets once. Keep the
  active field visible, and return focus to the opener on dismissal.
- Use a single activation path for touch, keyboard and assistive input.
  Tab moves between controls, arrows navigate grouped choices and Space
  selects. Enter activates the focused action. Typing in a multiline field
  must not submit an Attempt.

## Layout and components

Measure available width with LayoutBuilder in logical pixels. Match the
[assessment layout](../apps/client/lib/features/assessment/assessment_screen.dart).

| Width | Reading area | Supporting content |
| --- | --- | --- |
| Below 840 | One scrollable column, 20 px side padding | Place recommendations below feedback. Allow a sheet for a detail view. |
| 840 and above | 3:2 split, 24 px pane padding, 1 px divider | Independently scrollable LM Wiki Card or recommended Lessons. |

Preserve Question identity, selected answer, focus and reading anchor when
crossing the breakpoint. Move supporting content once. Avoid duplicate
semantics in two panes. At large text scales, allow one column if the split
cannot fit readable content. A pinned action needs matching bottom scroll
padding. If the keyboard or enlarged text crowds the prompt, let the action
scroll with the content.

- Use the [UI tokens](tokens/duvi.css) as visual reference. Map roles to
  Flutter theme values, keeping CSS out of the runtime. Use paper behind
  white reading surfaces, ink for text and black for the primary action.
  Reserve the prismatic rim for the identity. A dark icon does not establish
  a dark UI palette. Validate each foreground and surface pair independently.
- Prefer aligned rows and section spacing to nested cards. Use 8 px within a
  group, 16 px between prompt and choices and 24 px between sections. Start
  at 22/31 for the prompt, 16/26 for prose and 14/21 for supporting text.
  Let text wrap and respect system scaling. Give long equations their own
  horizontal viewport and an accessible reading equivalent.
- Use [Kubai colored Line icons](icons.md) for product actions. Pair icons
  with labels for unfamiliar learning tasks.
- Make every target at least 48 by 48 logical pixels. Use one semantic control
  per choice with a persistent selected indicator. Keep focus, press,
  selection and correctness visually distinct. Use a visible focus ring on
  both light and dark surfaces. Target contrast of 4.5:1 for text and 3:1
  for essential control boundaries and focus indicators.
- Use one primary action per task. Keep its footprint stable during progress.
  Pair color with text or shape. Mint marks a discovery, yellow identifies a
  hint. Explain a wrong answer calmly. Never shake the Question or flash red.
- Use directional padding and alignment. Mirror navigation in RTL. Preserve
  the orientation of the logo, math notation and media controls.

## Assessment contract

Render the [sealed state](../apps/client/lib/core/domain/assessment_session.dart)
exhaustively. The [controller](../apps/client/lib/features/assessment/assessment_controller.dart)
owns requests. Widgets express intent and render accepted changes.

| Assessment state | Required presentation and interaction |
| --- | --- |
| Idle | Show one Start action and a short description. No automatic submission. |
| LoadingQuestion | Keep the reading region reserved. Expose a loading status immediately. Avoid flashing a spinner for a fast response. |
| Presenting | Show the prompt and choices. Disable Submit until selected. Changing a choice never reveals correctness. |
| Submitting | Keep the same prompt and checked row visible. Lock changes and repeated submission immediately. Label the action “Grading…” once. |
| ReviewingFeedback | Show the chosen answer, outcome, reason and Next. Show available recommendations in both layouts. Omit empty lists. |
| RecoverableError | Explain what failed and name the actual recovery action. Never imply that an unconfirmed submission was saved. |

**Recovery matters.** In the current reducer, the error state holds only a
code and message. Its recovery event requests another Question. Use “Try
loading again” for a fetch failure and “Load next question” after a submission
failure. A true submission retry requires retained answer context and the same
Attempt ID, plus an explicit supported transition. Do not reconstruct the
Attempt from a widget or describe a new Question as a retry.

For a future AI tutor, keep partial text readable and show Stop while
streaming. Follow new content only while pinned at the end. If the learner
scrolls away, keep their reading anchor and provide “Jump to latest”.
Announce completion or failure once. Never announce every token or present
partial feedback as an accepted grade. Follow the [engineering state machines](../docs/engineering.md).

## Review before merge

- Exercise widths of 320, 839, 840 and 1024 with long labels, 200% text,
  keyboard insets and RTL. Verify that the final choice, recommendations
  and action remain reachable without overflow.
- Complete a session with keyboard alone and with a screen reader. Check
  reading order, selected state, disabled controls, feedback announcement
  and focus restoration. Confirm each action fires once.
- Cover fast and slow responses, empty recommendations, both failure paths
  and stale results with fake gateways. Include the [motion checks](motion.md#verification).
  Record device, layout, accessibility settings and remaining gaps in the PR.
