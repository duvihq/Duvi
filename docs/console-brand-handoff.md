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

## Integration and regression checks

Review #64 as one draft against main. It carries #23 at
`9094dea94b35eedb1b1fd6b784a514e29e4d19fe` and its wheel fix at
`e5b1f938c32b776ec7daa268c74bed2ca2ee2c88`. The integration base is
`593b78791284e090ab765419baad0099a8b15cf3`. Do not apply #23 again.
Keep both shared content tiers behind approval and publication. No
credential, learner record or model call is needed for package testing.

1. From `services/api`, run `uv sync --frozen --dev` and
   `uv run --frozen pytest tests/integration/test_console_wheel.py`.
   This builds a wheel offline with the prepared build cache and exercises
   the ASGI routes from a temporary site-packages directory.
2. For distribution testing, run `uv build --offline`, then install the
   wheel built from the source distribution into a temporary environment
   with the locked dependencies. Start the console outside the checkout.
   Verify all nine allowlisted resources return 200 with the expected bytes.
   Check that an unlisted asset returns 404 and unauthenticated access to
   `/content/packages` returns 401.
3. In an isolated local database use a disposable test operator. Check a
   rejected login, then open the built-in sample, preview its content,
   navigate to the review queue and sign out. Preview must leave the empty
   queue at zero. Counts use tabular numerals and update immediately.
4. Check widths of 320, 360, 390 and 1280 CSS pixels. Keep keyboard order
   aligned with reading order and controls at least 48 pixels high. At 360
   and 390 the five links fit in two rows. Below 840 the import layout
   stacks. With reduced motion enabled, controls change immediately and
   notices do not animate. Default timing still follows the motion guide.
