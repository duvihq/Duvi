# Curriculum console redesign handoff

The redesign branch implements the Simplified Chinese web console shell and
visual system. It does not change authentication, roles, or content workflows.
The header serves the same primary mark, wordmark, and Kubai Line images as
the Flutter client. It uses the shared Duvi CSS tokens directly; only named
same-origin assets are public. No duplicate images or runtime Node build
are required. Build the API from a full checkout with `uv build` in `services/api`.
The source distribution and wheel include the nine public files, including
the icon license. An installed console needs no checkout or external CDN.

## Run and verify

Follow the [console runbook](../services/api/src/duvi_api/interfaces/http/content_console/README.md)
to start the API with operator-provisioned credentials and open
`/curriculum/`. Run `./scripts/verify.sh` from the root. In Chromium, check
sign-in refusal, import and transcript previews, review, policies and reuse.
At narrower widths, check the one-column reading order, wrapped navigation,
visible keyboard focus and reduced-motion settings.

## Integration

- The branch includes merged PR #14. Review and queue display names remain
  primary and the internal IDs remain smaller and muted.
- The redesign uses static icons, immediate navigation, and reduced-motion
  safe control and notice transitions. Native Flutter gestures, assessment
  animations, sheets and haptics do not apply to this staff web console.
- Before opening the PR, confirm the merge order with the integration lead
  and include updated screenshots. Review after merge at desktop and mobile
  widths. The console remains a staff tool; learner access and scoring
  policy are unchanged.
