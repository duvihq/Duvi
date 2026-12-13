# Duvi Curriculum Console

Run from `services/api` after `uv sync --dev`. Provision a high-entropy
token per actor with a password manager and give it to that actor privately.
Create a git-ignored `.local/content-credentials.json` with mode 0600.
It holds only token digests, not plaintext tokens. Each entry has
`actor_id`, `role` (`operator`, `curriculum`, `support`, `student` or
`guardian`), and the lowercase SHA-256 hex string `token_sha256`. To obtain
the digest without putting the token in shell history:

```sh
uv run python -c 'from getpass import getpass; from hashlib import sha256; print(sha256(getpass("Token: ").encode()).hexdigest())'
```

```sh
DUVI_CONTENT_CREDENTIALS_FILE=.local/content-credentials.json \
  uv run uvicorn duvi_api.interfaces.http.app:app --host 127.0.0.1 --port 8091
```

Open <http://127.0.0.1:8091/curriculum/> for the Simplified Chinese console.
The standalone `duvi_api.interfaces.http.content_app:app` entry also serves
the console at `/`. Log in with an authorized Content operator token, load the
original sample, import it, and submit it for review. Sign out and log in
with an authorized Curriculum reviewer token to approve and publish.
With an authorized student token, the Content reuse screen checks the same
published keys twice. Role policies shows permissions for the authenticated
identity. Weekly oversight accepts trace-linked
disagreements and overrides as a student; Support can mark reports triaged.

The console keeps the access token only in page memory until sign-out or
reload. The API requires `Authorization: Bearer <token>`; the server derives
the role from the credentials file. Unconfigured, malformed or incorrect
credentials fail closed. Delete a digest to revoke that token. The console
stores content data in local SQLite; bind to loopback and do not use real
student data. Use TLS and a managed identity provider for a shared deployment.
Pasted text stands in for OCR, keyword tagging is deterministic, and the
sample rubric is illustrative. The sample's figure is a logical reference,
not a hosted asset. The reuse comparison only does lookups: it reports a miss
instead of generating heavy content or serving an unapproved version. It
never returns a worked solution with a question.

For private paper intake, select a DOCX with separate question, reference
answer, and scoring sections. The preview extracts numbered prompts,
objective answer tables, and step-level scoring tables from WordprocessingML
using the standard library. Paragraph-level decimal Word numbering is
supported; use literal question numbers for other list styles.
It does not run OCR, infer missing steps, render
figures, or implement partial-credit rules for objective questions. Unicode
math in the document is kept as supplied, not converted into LaTeX. Review
the editable JSON before import. An unresolved transcription cannot be
approved: verify the scoring reference and replace the placeholder
Knowledge Nodes and validation records before reimporting as a new edition.

The console renders math locally as native MathML for intake, review, and
published reuse previews. For prose, enclose inline LaTeX in `$...$` or
`\(...\)`, and display LaTeX in `$$...$$` or `\[...\]`. A standalone
line containing LaTeX commands can also be rendered without delimiters.
Unsupported or malformed formulas are shown as plain text with a warning.

## Integration and decisions

- The main FastAPI app already exposes the content router and console. For
  an alternate host with managed identity, use
  `create_content_router(get_store, actor_provider)` and
  `install_content_errors(app)`. The provider must verify identity and derive
  the actor ID and role server-side. Configure `BudgetEditors` at the
  organization boundary.
- `POST /content/packages` is the one versioned JSON import path in all local
  environments. Import identical bytes after schema normalization to retry
  safely; changed content requires a new version. Reviews apply to an
  immutable package edition, so each artifact inherits that edition's state.
  Rejection returns the unchanged edition to draft and records the reason;
  substantive revisions use a new version.
- Curriculum approves or rejects; Curriculum and Content operator submit,
  publish, and deprecate. Both shared tiers require approval before learner
  access; sampling does not bypass publication. The API stores versioned
  logical references, not files or signed URLs.
- Weekly review is the latest 20 disagreements and rejections each per UTC
  calendar week, plus that week's student overrides and any still-open report.
  Triaging an acknowledged
  report is due at the same UTC time on the next weekday. School holidays and
  local calendars are not configured.
- Before production use, implement the same constraints in the designated
  PostgreSQL store, wire private asset delivery, verify canonical Knowledge
  Nodes against the host catalog, and add organization/learner authorization
  and retention. The local policies are workspace-level; the sample does not
  establish an official daily minute budget or praise frequency.
