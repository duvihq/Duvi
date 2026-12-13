# Duvi Curriculum Console

Run from `services/api` after `uv sync --dev`:

```sh
DUVI_CONTENT_DB=.local/content.sqlite3 uv run uvicorn duvi_api.interfaces.http.content_app:app --host 127.0.0.1 --port 8091
```

Open <http://127.0.0.1:8091>. Start as Content operator, load the original
sample, import it, and submit it for review. Switch to Curriculum reviewer and
approve it, then publish it. The Content reuse screen compares two demo
learners against the published keys. Role policies shows the permissions for
the selected identity. The Weekly oversight screen accepts trace-linked
disagreements and overrides as a student; Support can mark reports triaged.

The console stores demo data in a local SQLite file. The role picker is
**not authentication**. Bind to loopback and do not use real student data.
Pasted text stands in for OCR, keyword tagging is deterministic, and the
sample rubric is illustrative. The sample's figure is a logical reference,
not a hosted asset. The reuse comparison only does lookups: it reports a miss
instead of generating heavy content or serving an unapproved version. It
never returns a worked solution with a question.

For private paper intake, select a DOCX with separate question, reference
answer, and scoring sections. The preview extracts numbered prompts,
objective answer tables, and step-level scoring tables from WordprocessingML
using the standard library. It does not run OCR, infer missing steps, render
figures, or implement partial-credit rules for objective questions. Unicode
math in the document is kept as supplied, not converted into LaTeX. Review
the editable JSON before import. An unresolved transcription cannot be
approved: verify the scoring reference and replace the placeholder
Knowledge Nodes and validation records before reimporting as a new edition.

## Integration and decisions

- Include `create_content_router(get_store, actor_provider)` and call
  `install_content_errors(app)` from the host FastAPI app. Pass a trusted
  authenticated dependency that supplies the actor ID and role, not the local
  demo header. Configure `BudgetEditors` at the organization boundary.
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
  calendar week, plus that week's student overrides. Triaging an acknowledged
  report is due at the same UTC time on the next weekday. School holidays and
  local calendars are not configured.
- Before production use, implement the same constraints in the designated
  PostgreSQL store, wire private asset delivery, verify canonical Knowledge
  Nodes against the host catalog, and add organization/learner authorization
  and retention. The local policies are workspace-level; the sample does not
  establish an official daily minute budget or praise frequency.
