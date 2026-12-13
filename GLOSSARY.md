# Duvi Glossary

Canonical domain language for **Duvi**. Use these terms consistently across
Flutter/Dart code, Python APIs, database schemas, LM Wiki cards, LLM prompts,
and documentation so concepts never drift across layers.

## Knowledge & Curriculum

**Knowledge Node**:
The canonical atomic concept or skill in Duvi's curriculum graph, identified
by a stable dot-separated `KnowledgeNodeId` (for example,
`math.algebra.linear_equations`). Connects questions, learner mastery, LM Wiki
cards, and course lessons.
_Avoid_: Skill, topic, tag, concept (when referring to the canonical entity)

**Prerequisite**:
A directed edge `A -> B` in the knowledge graph meaning mastery of Knowledge
Node `A` is foundational to learning `B`.
_Avoid_: Parent, dependency (alone)

**LM Wiki Card**:
A versioned Markdown document stored in PostgreSQL and anchored to a single
`KnowledgeNodeId`, structured for RAG retrieval and learner remediation (core
idea, worked example, common misconceptions).
_Avoid_: Note, doc, article, chunk

**Course**:
A curated collection of ordered **Lessons** targeting a coherent learning goal.
_Avoid_: Track, curriculum, syllabus

**Lesson**:
An individual learning unit inside a Course, mapped to a `KnowledgeNodeId`,
difficulty level, and versioned media `AssetKey`.
_Avoid_: Chapter, module, video, unit

## Assessment & Scoring

**Question**:
A structured assessment item linked to a `KnowledgeNodeId`, normalized
difficulty in `[0.0, 1.0]`, and grading specification (deterministic key for
objective items or **Rubric** for subjective items).
_Avoid_: Problem, exercise, quiz item, task

**Assessment Session**:
One active learner practice or diagnostic sequence managed by the client state
machine (`AssessmentState`).
_Avoid_: Quiz, test, exam, session (alone)

**Attempt**:
One learner submission against one **Question**, progressing through the
explicit grading state machine (`Submitted -> Grading -> Graded |
GradingFailed`).
_Avoid_: Submission, answer, response, try

**Rubric**:
A structured, versioned scoring specification used to constrain subjective LLM
grading into auditable criteria and weak `KnowledgeNodeId`s.
_Avoid_: Prompt (alone), grading instructions

**Grading Outcome**:
The normalized result of grading an **Attempt**: `score` in `[0.0, 1.0]`,
`is_correct`, identified `weak_node_ids`, and learner-facing `feedback`.
_Avoid_: Result, mark, grade (as an untyped number)

## Adaptation & Media

**Mastery Snapshot**:
A learner's current per-node proficiency map (`node_scores` in `[0.0, 1.0]`)
and bounded recent question history used by the **Adaptive Selector** and
**Course Recommender**.
_Avoid_: Profile, ability vector, progress

**Adaptive Selector**:
The deterministic component behind the `AdaptiveSelector` port that chooses
the next **Question** from structured candidates and a **Mastery Snapshot**.
_Avoid_: Recommender, picker, AI selector

**Course Recommendation**:
A ranked remedial **Lesson** paired with a signed `media_url`, human-readable
`reason`, and `priority` derived from weak and missing **Prerequisite** nodes.
_Avoid_: Suggestion, next course

**Asset Key**:
A storage-agnostic logical path and integer `version` identifying a media
binary in object storage (for example,
`courses/algebra-foundations/v1/linear-equations.mp4`). Persisted in the
database instead of vendor URLs.
_Avoid_: File URL, S3 URL, blob path
