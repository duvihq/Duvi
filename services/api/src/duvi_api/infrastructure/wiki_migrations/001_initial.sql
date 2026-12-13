CREATE EXTENSION IF NOT EXISTS pg_trgm;
CREATE EXTENSION IF NOT EXISTS vector;

CREATE TABLE duvi_wiki_card_versions (
    slug text NOT NULL,
    version integer NOT NULL CHECK (version > 0),
    knowledge_node_id text NOT NULL,
    prerequisites text[] NOT NULL,
    difficulty_band double precision[] NOT NULL,
    title text NOT NULL,
    aliases text[] NOT NULL,
    body text NOT NULL,
    title_search text NOT NULL,
    aliases_search text NOT NULL,
    body_search text NOT NULL,
    PRIMARY KEY (slug, version)
);

CREATE VIEW duvi_wiki_current_cards AS
    SELECT candidate.*
    FROM duvi_wiki_card_versions AS candidate
    WHERE NOT EXISTS (
        SELECT 1
        FROM duvi_wiki_card_versions AS newer
        WHERE newer.slug = candidate.slug AND newer.version > candidate.version
    );

CREATE INDEX duvi_wiki_title_trgm
    ON duvi_wiki_card_versions USING gin (title_search gin_trgm_ops);
CREATE INDEX duvi_wiki_aliases_trgm
    ON duvi_wiki_card_versions USING gin (aliases_search gin_trgm_ops);
CREATE INDEX duvi_wiki_body_trgm
    ON duvi_wiki_card_versions USING gin (body_search gin_trgm_ops);

CREATE TABLE duvi_wiki_embeddings (
    slug text NOT NULL,
    version integer NOT NULL,
    model text NOT NULL,
    embedding vector(1024) NOT NULL,
    PRIMARY KEY (slug, version, model),
    FOREIGN KEY (slug, version) REFERENCES duvi_wiki_card_versions (slug, version)
);
