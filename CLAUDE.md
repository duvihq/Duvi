@AGENTS.md

## Keeping agent runs lean

- **Size effort to the risk.** Reserve multi-agent workflows and deep audits
  for risky changes (data integrity, auth, state machines, storage/security,
  grading rubrics). Keep small fixes and doc edits single-pass.
- **Keep tool output small.** Prefer quiet test output (`pytest -q`), inspect
  large files by line range or search first, and never dump lockfiles or
  generated OpenAPI specs in full.
- **Stay anchored to the domain language.** Check [GLOSSARY.md](GLOSSARY.md)
  before introducing new domain terms or renaming existing entities.
- **Prove bug fixes fail without the fix.** Run `scripts/fails-without.sh`
  on backend regression tests before calling a bug fix complete.
