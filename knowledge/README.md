# LM Wiki & Seed Knowledge Corpus

Versioned concept cards for Duvi's LM Wiki / RAG layer. Every card anchors to
a canonical `knowledge_node_id` matching the question bank and course catalog.

## Conventions

- One Markdown file per concept card under `knowledge/wiki/`.
- YAML frontmatter declares `slug`, `knowledge_node_id`, `prerequisites`, and
  `difficulty_band`.
- Cards are concise, structured for both RAG chunk retrieval and learner
  remediation (core idea, worked example, common misconceptions).
