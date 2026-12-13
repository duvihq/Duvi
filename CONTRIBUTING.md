# Contributing to Duvi

Duvi follows disciplined, low-friction engineering practices designed for a
fast-moving AI product team. Every contributor—human or AI agent—follows the
rules in [AGENTS.md](AGENTS.md) and [docs/engineering.md](docs/engineering.md).

## Core expectations

- **English only** for code, comments, documentation, commit messages, PRs,
  and ASCII file/directory names (except localized user-facing content or
  non-English curriculum data).
- **Small, focused changes.** Follow Google's Small CL philosophy: one logical
  change per commit and per pull request. Split refactors from feature work.
- **No redundant code or prose.** Code should explain *what* it does through
  clear structure and naming; comments explain only non-obvious *why*. Delete
  unused code in the same change.
- **Narrow interfaces & explicit state machines.** Keep cross-layer contracts
  minimal and represent lifecycles as typed state machines rather than ad-hoc
  boolean flags.
- **Test behavior deterministically.** Ship unit tests for new domain logic
  and a failing-before-fix regression test for every bug fix. Tests must be
  hermetic—never hit real LLM APIs, cloud storage, or external networks.

## Workflow

1. Read [AGENTS.md](AGENTS.md) and any relevant document under `docs/` before
   designing a change.
2. Create a branch from an up-to-date `main`:
   `<type>/<short-kebab-description>` (for example, `feat/adaptive-selector`
   or `fix/attempt-transition`).
3. Keep commits atomic and formatted with
   [Conventional Commits](https://www.conventionalcommits.org/):
   - `<type>(<optional scope>): <subject>`
   - Imperative mood, lowercase start, no trailing period, max 72 characters.
   - Explain *what* and *why* in the body (wrapped at 72 characters) when not
     obvious.
4. Run all repository checks before pushing and fix root causes rather than
   weakening checks.
5. Update [docs/adr/](docs/adr/README.md) for significant design choices and
   [docs/agents/pitfalls.md](docs/agents/pitfalls.md) when you hit a real,
   non-obvious trap.
6. Open a pull request against `main`, keep diffs clean and self-reviewed, and
   delete the branch after merge.
