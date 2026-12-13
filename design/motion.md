# Duvi motion guidelines

Motion should explain where a surface came from, preserve the reading position
and confirm intentional input. Use these rules with the [interaction guide](ui-ux.md).
The numbers below are Duvi defaults for implementation and device review.
They are not measured Telegram timings or claims about the current Flutter app.

## Choose the transition

Use logical pixels and milliseconds. Enter with deceleration, exit with
acceleration and interpolate two persistent states symmetrically. Use platform
defaults for standard routes and modal surfaces. Apply the custom timings only
when Duvi owns the transition. Never layer a second animation over a native one.

| Role | Trigger | Duration and Flutter curve | Visible change |
| --- | --- | --- | --- |
| Immediate | Initial layout, restored state, pointer tracking | 0 | Paint the current value. No entrance replay. |
| Press | Enabled pointer down, release or cancel | Down immediately, release 120 ms easeOut | Tint the surface. Keep text, bounds and hit area fixed. |
| State | Choice, hover or local status change | 160 ms easeOut | Interpolate fill and indicator. Update semantics immediately. |
| Reveal | Feedback or hint appears | 200 ms easeOutCubic | Fade in and move up at most 8 px. Keep the prompt anchored. |
| Replace | A different Question arrives | 200 ms easeInOut | Fade old text out in the first half, new text in during the second. |
| Sheet | Custom temporary panel | 280 ms easeOutCubic in, 200 ms easeInCubic out | Slide from the lower edge. Drive the scrim on the same clock. |
| Detail | Custom expansion from a Lesson row | 320 ms easeInOutCubic | Interpolate bounds and corner radius. Share one title position. |

The 160 ms state change matches the [web control token](tokens/duvi.css).
Keep durations in the presentation layer. A timer must never decide when an
answer is accepted, when to fetch or whether a route has closed.

## Choreography

### Answer, submit and review

1. On tap-up, send the selection intent once. Render the accepted value in
   the same frame as the enabled Submit action. Keep the Question subtree
   keyed by Question ID across selection and submission.
2. On submission, lock input before awaiting the gateway. Keep the button
   width and selected row stable. Update the accessible status immediately.
   For an indeterminate wait, delay only the visual spinner by 150 ms. Cancel
   that delay on completion or disposal. Never impose a minimum wait.
3. On accepted feedback, anchor the prompt and selected answer. Reveal the
   outcome and explanation together. If outside the viewport, expose a
   “Show feedback” action or bring the heading into view once when the
   learner is not scrolling. Announce the result once per accepted Attempt.
4. Show the happy face only for a confirmed discovery. Use curious or hint
   for an incorrect answer. A 160 ms face crossfade may accompany feedback.
   No bouncing text, repeating celebrations or automatic advance.
5. Only Next starts the next request. Replace content once for the accepted
   Question. If a loading placeholder has already replaced the old content,
   fade in from the placeholder without restoring the previous Question.

For example, selecting another answer 60 ms into the state transition
retargets the visible fill immediately. A response arriving 80 ms after Submit
cancels the pending spinner and begins feedback on that frame. The remaining
press or selection animation cannot delay that result.

### Back gestures, expansion and sheets

- Prefer router-provided back handling. For a custom interactive transition,
  use one normalized progress value for route content, title and scrim.
  While dragging, map signed displacement divided by travel to 0 through 1
  with no easing. Mirror horizontal travel in RTL. Never mirror vertical drag.
- Keep both endpoints available until resolved. During a drag, block taps on
  moving or covered controls. Cancel returns to the same scroll offset, focus
  and selection. Commit pops exactly once. A reversal starts at the current
  visual position. Recompute geometry on resize without resetting progress.
- For a custom sheet, allow its list to scroll first. Begin a downward
  dismissal only at the top edge. Measure displacement from that handoff.
  A non-dismissible sheet never commits a drag dismissal.
- For a dismissible custom sheet, let H be its visible travel to offscreen,
  p the clamped dragged distance divided by H and v downward velocity in
  logical pixels per second. Dismiss at p >= 0.35 or when p >= 0.05 and
  v >= 900. An upward fling at v <= -900 cancels even past the threshold.
  A cancelled pointer always restores. For zero travel, settle immediately
  without division. These thresholds do not override platform Back.
- Settle from the release position. For a spring, convert velocity to the
  controller's progress units per second using the same travel as the
  controller. Prevent overshoot on opacity and clipping. For timed settling
  multiply the corresponding enter or exit duration by the remaining
  fraction. Never restart at the full distance.
- For a Lesson expansion, measure source and destination in the same overlay
  space. Fade labels through one shared center. Hide duplicate semantics.
  If the source row was recycled, use the standard route transition instead
  of flying toward stale coordinates.

### Interface icons

Start [Kubai icons](icons.md) in their static rest pose. For an enabled
standalone action, an optional single 160 ms detail change can clarify the
result, such as the bulb lighting when a hint opens. Trigger it on accepted
activation, including keyboard activation. Keep the outer box fixed.
If the panel is already moving, leave the glyph still. Hover may tint the
surface. Do not autoplay on mount, replay on scroll or loop while waiting.
On cancellation or reduced motion, show the correct static state immediately.

### Lists, media and streaming

Use stable item keys. Before prepending or resizing content, capture the
first visible item's ID and its offset from the viewport edge. After layout,
correct the offset by the measured change, clamped to scroll bounds. If the
anchor disappeared, use its nearest surviving neighbor. Do not fight an
active drag. Reserve media aspect ratios before decoding. Batch streaming
changes to at most one visual update per frame and avoid per-token fades.
Do not replay entrance motion when rows recycle or the keyboard changes size.

## Flutter implementation and accessibility

- Derive transitions from the previous and next accepted states. Compare
  Question and Attempt IDs where available. Ignore unchanged state and stale
  events. Do not dispatch domain events from build or animation completion.
- Use implicit transitions for independent paint changes. For coordinated
  movement, bind an AnimationController to a widget ticker or use the route
  animation directly. Cancel superseded callbacks and dispose owned tickers.
  Do not run a second clock for the header or scrim.
- Key incoming and outgoing content by semantic identity. Remove outgoing
  controls from hit testing, focus traversal and accessibility immediately.
  A zero-opacity widget can still intercept taps. Keep the live region
  outside the outgoing subtree.
- Read MediaQuery.disableAnimationsOf(context) on dependency changes.
  For reduced motion, settle Duvi-owned transitions immediately, including
  active ones. Remove travel, scale, shimmer and spring effects. Keep
  direct drag tracking, explicit Close, static progress text, selection and
  status announcements. Preserve the same action order and final focus.
- Haptics are optional and respect user settings. At most one light pulse on
  a deliberate committed action. Never vibrate for a wrong answer, a
  cancelled gesture, a network response or an incoming tutor message.

## Verification

Use fake gateways and controlled frame advances in widget tests. Inspect
intermediate frames before settling. Continuous progress indicators must
not require waiting for all animations to stop.

| Scenario | Expected evidence |
| --- | --- |
| Tap, drag off, release | Press clears. No selection, navigation or haptic. |
| Change choice at 60 ms, then double-submit | Latest choice wins. One Attempt reaches the gateway. |
| Complete at 80 ms and at 500 ms | Fast path shows no spinner. Slow path shows one. Both announce once. |
| Reverse Back halfway, then resize | No jump, duplicate header or lost answer. Focus returns to the source. |
| Release sheet at 34% and 35% at rest | First restores, second dismisses. Test both velocity overrides and a scrolled list. |
| Prepend items above the viewport | Same anchor within 1 logical pixel after layout when bounds allow. |
| Enable reduced motion mid-reveal | Final state on next frame, no stale callbacks or duplicate semantics. |

Profile representative hardware in profile mode after warm-up. Repeat the
same scroll, sheet and feedback sequence ten times. Inspect UI and raster
times separately. Target p95 for each below one refresh interval (16.67 ms
at 60 Hz or 8.33 ms at 120 Hz). Investigate consecutive missed frames even
when p95 passes. Record device, refresh rate, frame timings and a trace for
regressions. Isolate rebuilds and remove repeated blur, clipping and large
opacity layers before tuning durations.

## Telegram iOS source notes

These links pin the reviewed revision. They document the rationale for the
Duvi rules above. No Telegram source, artwork or runtime dependency is required.

| Source | Behavior to study |
| --- | --- |
| [Navigation timeline](https://github.com/TelegramMessenger/Telegram-iOS/blob/4334a025cfdfcbf10ed5d98d5f07914797e7c19f/submodules/Display/Source/NavigationTransitionTimeline.swift#L4-L31) | Shared progress for both screens and their bars |
| [Navigation tests](https://github.com/TelegramMessenger/Telegram-iOS/blob/4334a025cfdfcbf10ed5d98d5f07914797e7c19f/submodules/Display/Tests/NavigationTransitionSteeringTests.swift#L180-L388) | Tap routing, reversed pushes, keyboard and geometry changes |
| [Sheet release](https://github.com/TelegramMessenger/Telegram-iOS/blob/4334a025cfdfcbf10ed5d98d5f07914797e7c19f/submodules/Components/SheetComponent/Sources/SheetComponent.swift#L274-L314) and [spring velocity](https://github.com/TelegramMessenger/Telegram-iOS/blob/4334a025cfdfcbf10ed5d98d5f07914797e7c19f/submodules/Components/SheetComponent/Sources/SheetComponent.swift#L379-L395) | Scroll handoff and release velocity relative to travel |
| [List transactions](https://github.com/TelegramMessenger/Telegram-iOS/blob/4334a025cfdfcbf10ed5d98d5f07914797e7c19f/submodules/Display/Source/ListView.swift#L2215-L2217) | Retaining the position of visible items across updates |
| [Layout transitions](https://github.com/TelegramMessenger/Telegram-iOS/blob/4334a025cfdfcbf10ed5d98d5f07914797e7c19f/submodules/Display/Source/ContainedViewLayoutTransition.swift#L282-L323) | Retargeting from the displayed position |
| [Button highlight](https://github.com/TelegramMessenger/Telegram-iOS/blob/4334a025cfdfcbf10ed5d98d5f07914797e7c19f/submodules/TelegramUI/Components/ButtonComponent/Sources/ButtonComponent.swift#L591-L607) | Enabled-state gating and distinct press and release feedback |
| [Expansion geometry](https://github.com/TelegramMessenger/Telegram-iOS/blob/4334a025cfdfcbf10ed5d98d5f07914797e7c19f/submodules/TelegramUI/Components/NavigationExpansionTransition/Sources/ExpansionChoreography.swift#L25-L38) | Coordinating two label layouts around a single center |
