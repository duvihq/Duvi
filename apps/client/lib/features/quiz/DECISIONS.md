# Quiz integration decisions

- `QuizScreen(onComplete: ...)` reports an anonymous `ScoreRecord` once after
  the learner accepts the fifth question's grading. The plan uses the same
  node evidence on completion and recall. The overall score is a fallback
  for legacy records without a repair node. Saving retries never charge time.
- Clearing history calls optional `onHistoryCleared` after the delete
  succeeds, so restored plan evidence does not outlive the scores.
- Mount `QuizScreen` on `/quiz`, `QuizHistoryScreen` on `/history`, and
  provide `/plan` and `/`. Result actions push the plan or return to Desk.
- The app shell owns `shared_preferences: ^2.5.3` in its pubspec. No shared
  source/configuration changes are part of this feature patch.
- Five self-authored deterministic template items cover
  `math.geometry.angle_bisector` and `math.vectors.operations`, basic
  difficulty, four points per item, twenty points total. Sequence-derived
  parameters avoid replaying completed item IDs within retained history.
- Questions are explicitly offline demo content, not live LLM generation,
  licensed paper content, or an officially calibrated assessment. The
  supplied marking guide informed independent step credit only.
- Fixed numeric/choice criteria grade locally. The final vector norm
  criterion awards two method points for correctly squaring and summing
  the learner's own intermediate coordinates, even when those are wrong.
- Raw score, maximum, criterion totals, node totals, scope, sequence and
  timestamp persist locally behind `QuizHistoryStore`. Bands are never
  stored: points truncate before applying the PRD rate boundaries.
- Keep at most fifty anonymous records. Never store names, answers or
  reflection text. Corrupt history surfaces recovery rather than silently
  replacing data. Saving is idempotent by score-record ID.
- Mastery is explicitly a demo estimate of node-level earned/max points,
  not a calibrated mastery model. Compare only shared nodes; show scope,
  difficulty, item-count and maximum-score differences before comparison.
  There is no synthetic baseline or celebratory score-drop copy.
- Three reflection prompts cover the previous error, current method and
  next check. Text survives reopening the sheet only while the result
  screen is alive; it is never persisted or uploaded.
- Layout follows Duvi paper/white/ink/black tokens with a 3:2 supporting
  pane at 840 logical pixels, falling back to one column at enlarged text.
  Product actions use text; system navigation retains native icons.
