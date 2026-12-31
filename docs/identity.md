# Student identity and data rights

The [OpenAPI contract](../packages/contracts/openapi.json) documents the
`/v1/identity` routes. The API never receives Keycloak passwords and does not
use SMS.

## Self-hosted Keycloak

1. Run Keycloak in the same country as the learner data. Set
   `DUVI_KEYCLOAK_ISSUER` to the exact realm issuer URL from the discovery
   document (for example, `https://auth.example.org/realms/duvi`). Plain HTTP
   is supported only for a loopback issuer in local development.
2. Create an API audience, set `DUVI_KEYCLOAK_AUDIENCE` to its identifier,
   and configure the client audience mapper to emit it in **access** tokens.
   The settings client uses a public client with the OAuth 2.0 Device
   Authorization Grant enabled; do not distribute a client secret. For web,
   allow only the trusted client origins in Keycloak.
3. Assign the Keycloak realm roles `student` and `guardian` through
   administrator-controlled enrollment. Map roles into
   `realm_access.roles` in access tokens. For students, map the
   administrator-managed birth date to the `birthdate` access-token claim
   (ISO date, `YYYY-MM-DD`). Do not make that attribute editable by users.
   The API uses Keycloak's RS256 signing keys and will not accept ID tokens.
4. Leaving both Keycloak settings unset keeps the routes in OpenAPI but
   denies requests. A partial configuration is a startup error. Set
   `DATABASE_URL` to the Duvi PostgreSQL deployment and apply the
   [phase-one migrations](api-persistence.md#local-setup) before enabling
   identity. Use one Keycloak realm for each Duvi identity database.

Configure the Flutter build with `--dart-define=DUVI_KEYCLOAK_ISSUER=...`,
`--dart-define=DUVI_KEYCLOAK_CLIENT_ID=...`, and (for native builds)
`--dart-define=DUVI_API_ORIGIN=...`. On web the API origin defaults to the
app's origin: route `/v1/identity` to the API with your reverse proxy.
`scripts/build-release.sh` forwards those same three settings when the
environment, or the release workflow's repository variables, sets all of
them. A partial set is an error. Leaving them unset preserves the offline
defaults. Values must be https, or http only for a loopback host, with no
credentials, query, or fragment. The client id is a public identifier, not
a secret.
The app requests only an access token and keeps it in memory while settings
is open. The Keycloak login code is separate from the guardian invitation.

## Guardian links and consent

A student creates a short-lived code and shares it privately with a separately
authenticated guardian. Creating a new code invalidates the previous one. A
code can be redeemed only once; binding does not grant consent. Each party
can unlink, and an unlinked guardian's consent no longer authorizes processing.

Consent records are versioned and specific to paper processing. Below the
configured age threshold a linked guardian must grant it; at or above the
threshold the student must grant it. A new policy version needs fresh consent.
The defaults (`DUVI_GUARDIAN_CONSENT_AGE=14`, `DUVI_CONSENT_VERSION=1`,
`DUVI_GUARDIAN_INVITE_MINUTES=30`) are configurable, not legal guidance.

## Retention, export, and deletion

The identity store automatically expires a student profile, associated links,
consent history, and linked paper captures after `DUVI_IDENTITY_RETENTION_DAYS`
without a change (default: 365). Paper captures also expire independently after
`DUVI_PAPER_RETENTION_DAYS` without a change (default: 365). Reads, including
export, do not move either expiry date. A download from `/v1/identity/me/export`
contains the student's profile, link metadata, consent history, and non-expired
paper capture metadata (with logical asset references only); it omits invite
codes, raw private binaries, signed URLs, and guardian Keycloak identifiers.

Deletion immediately clears the student profile, outstanding invitations, and
owned paper captures via atomic PostgreSQL cascade, and durably enqueues all
owned private page and figure objects into `paper_object_purges` for immediate
deletion with exponential-backoff retries if object storage is temporarily
unavailable. Deletion does not delete the account in Keycloak; when the same
subject re-enrolls, PostgreSQL assigns a new `enrollment_id` so prior records
cannot resurface. Paper capture routes fail closed (`503`) unless durable
database and private object storage are configured.

Profiles, invite digests, bindings, consent history, paper captures, and object
purge records are stored in PostgreSQL. Invite redemption, paper updates, and
deletion are transactional across API workers. The in-memory adapters are used
only by hermetic tests.
