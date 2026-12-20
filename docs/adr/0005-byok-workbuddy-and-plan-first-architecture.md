# ADR-0005: Plan-First Navigation, Adaptive Video Studio, Instant Paper Analysis, and BYOK (WorkBuddy)

- **Status:** Accepted
- **Date:** 2026-12-19

## Context

User feedback highlighted four product gaps in the `0.1.1-beta` preview:

1. Students need **learning planning** to be the primary home experience, with
   multi-tier curriculum progression (textbook through Olympiad/CMO),
   dynamic cross-grade annual pacing (for example, an accelerated fifth-grade
   student starting junior-high polynomials and rational expressions),
   hierarchical monthly/daily tasks paired with explicit study methods,
   gamified checkpoints/XP, and interactive concept animations.
2. Students want a dedicated **instructional video** screen as the secondary
   destination where AI-generated lessons adapt in place after the learner
   gives difficulty feedback and answers a short AI diagnostic probe, paired
   with chapter study techniques and in-screen chapter exercises.
3. Paper diagnosis should serve as the tertiary destination and produce an
   exam analysis directly from paper photos without forcing manual question
   or answer transcription up front.
4. Duvi does not currently supply hosted LLM API keys in standalone builds.
   Users need an ADE-style **Bring Your Own Key (BYOK)** workflow—similar to
   T3 Code and Orca—including direct support for importing Tencent WorkBuddy
   `models.json` profiles and connecting OpenAI-compatible, Anthropic, or
   local Ollama endpoints directly from the client.

## Decision

1. **Three-tab product hierarchy:** Reorder the client's primary navigation to
   **Learning Plan (`/`) -> Instructional Videos (`/videos`) -> Paper
   Diagnosis (`/capture`)**, while preserving Growth History (`/history`),
   Quiz (`/quiz`), Classroom Sync (`/school`), Reference (`/reference`), and
   Privacy Settings (`/settings`) as reachable secondary routes.
2. **Client-side BYOK & WorkBuddy gateway (`features/byok`):**
   - Model BYOK configuration with explicit multi-profile routing (default
     reasoning/planning model + optional dedicated vision model for paper
     analysis) and a sealed `ByokConnectionState` state machine.
   - Support direct import of WorkBuddy `~/.workbuddy/models.json` entries
     alongside presets for WorkBuddy, OpenAI, Alibaba Bailian, DeepSeek,
     Anthropic Claude, Google Gemini, local Ollama, and custom gateways.
   - Enforce transport hygiene: allow only `https://` endpoints or loopback
     `http://` hosts (`localhost`, `127.0.0.1`, `::1`), store keys strictly on
     the local device with masked UI display and `autofillHints: null`, and
     validate every model response against a strict JSON schema with bounded
     timeouts and token limits.
3. **Deterministic core with BYOK AI enhancement:** Keep annual pace
   recalibration, checkpoint XP progression, chapter exercise grading, and
   offline fallback lesson adaptation pure and deterministic so the app works
   reliably before a key is configured and upgrades seamlessly to live
   multimodal AI once a BYOK profile is active.
4. **Zero-manual-entry paper analysis:** Make one-tap photo-to-analysis (via
   the configured BYOK vision model or one-tap sample analysis) the primary
   surface on `/capture`, moving optional manual transcription into a
   collapsed secondary section.

## Consequences

- Standalone builds (Android, Web, macOS, Windows, Linux, iOS) can run live
  AI planning, adaptive video generation, and multimodal paper diagnosis
  immediately with zero hosted Duvi key cost.
- Users control their own provider selection, privacy boundary, and API spend.
- Future server-backed deployments remain compatible: when `DUVI_API_ORIGIN`
  and Keycloak settings are present, the live authenticated capture flow
  continues to work alongside BYOK.
