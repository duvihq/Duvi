CREATE EXTENSION IF NOT EXISTS vector;
CREATE EXTENSION IF NOT EXISTS pg_trgm;

CREATE TABLE content_versions (
    package text NOT NULL,
    version integer NOT NULL CHECK (version > 0),
    digest text NOT NULL CHECK (digest ~ '^[0-9a-f]{64}$'),
    payload text NOT NULL,
    status text NOT NULL DEFAULT 'draft'
        CHECK (status IN ('draft', 'in_review', 'approved', 'published', 'deprecated')),
    reviewer_id text,
    published_at timestamptz,
    PRIMARY KEY (package, version),
    CHECK ((status IN ('approved', 'published', 'deprecated')) = (reviewer_id IS NOT NULL)),
    CHECK ((status IN ('published', 'deprecated')) = (published_at IS NOT NULL)),
    CHECK (reviewer_id IS NULL OR btrim(reviewer_id) <> '')
);

CREATE FUNCTION guard_content_version() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF TG_OP = 'INSERT' THEN
        IF NEW.status = 'draft' THEN RETURN NEW; END IF;
    ELSIF TG_OP = 'UPDATE' THEN
        IF (NEW.package, NEW.version, NEW.digest, NEW.payload)
            IS NOT DISTINCT FROM (OLD.package, OLD.version, OLD.digest, OLD.payload)
            AND (NEW.status = 'approved' OR NEW.reviewer_id IS NOT DISTINCT FROM OLD.reviewer_id)
            AND (NEW.status = 'published' OR NEW.published_at IS NOT DISTINCT FROM OLD.published_at)
            AND ((OLD.status = 'draft' AND NEW.status = 'in_review')
                OR (OLD.status = 'in_review' AND NEW.status IN ('draft', 'approved'))
                OR (OLD.status = 'approved' AND NEW.status = 'published')
                OR (OLD.status = 'published' AND NEW.status = 'deprecated')) THEN
            RETURN NEW;
        END IF;
    END IF;
    RAISE EXCEPTION 'invalid content version transition' USING ERRCODE = 'check_violation';
END $$;

CREATE TRIGGER content_version_guard BEFORE INSERT OR UPDATE OR DELETE ON content_versions
    FOR EACH ROW EXECUTE FUNCTION guard_content_version();

CREATE TABLE content_review_events (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    package text NOT NULL,
    version integer NOT NULL,
    decision text NOT NULL CHECK (decision IN ('submit', 'approve', 'reject', 'publish', 'deprecate')),
    actor_id text NOT NULL,
    reason text NOT NULL CHECK (decision <> 'reject' OR btrim(reason) <> ''),
    occurred_at timestamptz NOT NULL,
    FOREIGN KEY (package, version) REFERENCES content_versions
);

CREATE TABLE content_reuse_entries (
    package text NOT NULL,
    version integer NOT NULL,
    tier smallint NOT NULL CHECK (tier IN (1, 2)),
    reuse_key text NOT NULL,
    payload text NOT NULL,
    PRIMARY KEY (package, version, tier, reuse_key),
    FOREIGN KEY (package, version) REFERENCES content_versions
);
CREATE INDEX content_reuse_lookup ON content_reuse_entries (tier, reuse_key);
CREATE TABLE node_lesson_reuse_keys (
    reuse_key text PRIMARY KEY,
    payload text NOT NULL
);

CREATE TABLE knowledge_nodes (
    id text PRIMARY KEY CHECK (id ~ '^[a-z0-9_]+(\.[a-z0-9_]+)+$'),
    title text NOT NULL CHECK (btrim(title) <> '')
);
CREATE TABLE knowledge_prerequisites (
    node_id text NOT NULL REFERENCES knowledge_nodes,
    prerequisite_id text NOT NULL REFERENCES knowledge_nodes,
    PRIMARY KEY (node_id, prerequisite_id),
    CHECK (node_id <> prerequisite_id)
);
CREATE TABLE concept_cards (
    node_id text NOT NULL REFERENCES knowledge_nodes,
    package text NOT NULL,
    version integer NOT NULL,
    body text NOT NULL CHECK (btrim(body) <> ''),
    embedding_model text,
    embedding vector,
    PRIMARY KEY (node_id, package, version),
    FOREIGN KEY (package, version) REFERENCES content_versions,
    CHECK ((embedding_model IS NULL) = (embedding IS NULL)),
    CHECK (embedding IS NULL OR vector_norm(embedding) > 0)
);
CREATE INDEX concept_card_trigrams ON concept_cards USING gin (body gin_trgm_ops);

CREATE TABLE asset_references (
    asset_key text NOT NULL CHECK (asset_key ~ '^[a-z0-9_-]+(/[a-z0-9_.-]+)*$'
        AND asset_key !~ '(^|/)\.{1,2}(/|$)' AND length(asset_key) <= 256),
    version integer NOT NULL CHECK (version > 0),
    PRIMARY KEY (asset_key, version)
);
CREATE TABLE question_versions (
    question_id text NOT NULL CHECK (btrim(question_id) <> ''),
    version integer NOT NULL CHECK (version > 0),
    package text NOT NULL,
    package_version integer NOT NULL,
    prompt_latex text NOT NULL CHECK (btrim(prompt_latex) <> ''),
    difficulty double precision NOT NULL CHECK (difficulty BETWEEN 0 AND 1),
    PRIMARY KEY (question_id, version),
    FOREIGN KEY (package, package_version) REFERENCES content_versions
);
CREATE TABLE question_nodes (
    question_id text NOT NULL,
    version integer NOT NULL,
    position integer NOT NULL CHECK (position >= 0),
    node_id text NOT NULL REFERENCES knowledge_nodes,
    PRIMARY KEY (question_id, version, position),
    UNIQUE (question_id, version, node_id),
    FOREIGN KEY (question_id, version) REFERENCES question_versions
);
CREATE INDEX question_node_lookup ON question_nodes (node_id);
CREATE TABLE question_figures (
    question_id text NOT NULL,
    version integer NOT NULL,
    position integer NOT NULL CHECK (position >= 0),
    asset_key text NOT NULL,
    asset_version integer NOT NULL,
    PRIMARY KEY (question_id, version, position),
    FOREIGN KEY (question_id, version) REFERENCES question_versions,
    FOREIGN KEY (asset_key, asset_version) REFERENCES asset_references
);
CREATE TABLE rubric_versions (
    question_id text NOT NULL,
    question_version integer NOT NULL,
    version integer NOT NULL CHECK (version > 0),
    PRIMARY KEY (question_id, question_version, version),
    FOREIGN KEY (question_id, question_version) REFERENCES question_versions
);
CREATE TABLE rubric_criteria (
    question_id text NOT NULL,
    question_version integer NOT NULL,
    rubric_version integer NOT NULL,
    criterion_id text NOT NULL,
    position integer NOT NULL CHECK (position >= 0),
    description text NOT NULL CHECK (btrim(description) <> ''),
    evidence text NOT NULL CHECK (btrim(evidence) <> ''),
    max_score numeric NOT NULL CHECK (max_score > 0 AND max_score < 'Infinity'),
    PRIMARY KEY (question_id, question_version, rubric_version, criterion_id),
    UNIQUE (question_id, question_version, rubric_version, position),
    FOREIGN KEY (question_id, question_version, rubric_version) REFERENCES rubric_versions
);

CREATE TABLE study_plans (
    learner_id text NOT NULL CHECK (btrim(learner_id) <> ''),
    study_date date NOT NULL,
    revision integer NOT NULL CHECK (revision > 0),
    budget_minutes integer NOT NULL CHECK (budget_minutes > 0),
    PRIMARY KEY (learner_id, study_date, revision)
);
CREATE TABLE study_tasks (
    learner_id text NOT NULL,
    study_date date NOT NULL,
    revision integer NOT NULL,
    position integer NOT NULL CHECK (position >= 0),
    task_id text NOT NULL CHECK (btrim(task_id) <> ''),
    kind text NOT NULL CHECK (kind IN ('remediation', 'homework_follow_up', 'preview', 'assessment')),
    estimated_minutes integer NOT NULL CHECK (estimated_minutes > 0),
    reason text NOT NULL CHECK (btrim(reason) <> ''),
    PRIMARY KEY (learner_id, study_date, revision, position),
    UNIQUE (learner_id, study_date, revision, task_id),
    FOREIGN KEY (learner_id, study_date, revision) REFERENCES study_plans
);
CREATE TABLE study_task_nodes (
    learner_id text NOT NULL,
    study_date date NOT NULL,
    revision integer NOT NULL,
    position integer NOT NULL,
    node_position integer NOT NULL CHECK (node_position >= 0),
    node_id text NOT NULL REFERENCES knowledge_nodes,
    PRIMARY KEY (learner_id, study_date, revision, position, node_id),
    UNIQUE (learner_id, study_date, revision, position, node_position),
    FOREIGN KEY (learner_id, study_date, revision, position) REFERENCES study_tasks
);
CREATE TABLE score_records (
    id text PRIMARY KEY CHECK (btrim(id) <> ''),
    learner_id text NOT NULL CHECK (btrim(learner_id) <> ''),
    scored_at timestamptz NOT NULL,
    raw_score numeric NOT NULL CHECK (raw_score >= 0 AND raw_score <= max_score),
    max_score numeric NOT NULL CHECK (max_score > 0 AND max_score < 'Infinity'),
    difficulty_profile text NOT NULL CHECK (btrim(difficulty_profile) <> '')
);
CREATE INDEX score_history ON score_records (learner_id, scored_at DESC, id);
CREATE TABLE score_scope (
    score_id text NOT NULL REFERENCES score_records DEFERRABLE INITIALLY DEFERRED,
    position integer NOT NULL CHECK (position >= 0),
    node_id text NOT NULL REFERENCES knowledge_nodes,
    PRIMARY KEY (score_id, node_id),
    UNIQUE (score_id, position)
);
CREATE TABLE item_step_scores (
    score_id text NOT NULL REFERENCES score_records DEFERRABLE INITIALLY DEFERRED,
    position integer NOT NULL CHECK (position >= 0),
    item_id text NOT NULL CHECK (btrim(item_id) <> ''),
    question_id text NOT NULL,
    question_version integer NOT NULL,
    rubric_version integer NOT NULL,
    criterion_id text NOT NULL,
    awarded numeric NOT NULL CHECK (awarded >= 0 AND awarded < 'Infinity'),
    justification text NOT NULL CHECK (btrim(justification) <> ''),
    PRIMARY KEY (score_id, item_id, criterion_id),
    UNIQUE (score_id, position),
    FOREIGN KEY (question_id, question_version, rubric_version, criterion_id)
        REFERENCES rubric_criteria
);

CREATE FUNCTION reject_score_edit() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    RAISE EXCEPTION 'score records are immutable' USING ERRCODE = 'check_violation';
END $$;
CREATE TRIGGER immutable_score BEFORE UPDATE OR DELETE ON score_records
    FOR EACH ROW EXECUTE FUNCTION reject_score_edit();
CREATE TRIGGER immutable_score_scope BEFORE UPDATE OR DELETE ON score_scope
    FOR EACH ROW EXECUTE FUNCTION reject_score_edit();
CREATE TRIGGER immutable_step_scores BEFORE UPDATE OR DELETE ON item_step_scores
    FOR EACH ROW EXECUTE FUNCTION reject_score_edit();

CREATE FUNCTION guard_score_detail_insert() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF EXISTS (SELECT 1 FROM score_records WHERE id = NEW.score_id) THEN
        RAISE EXCEPTION 'score records are immutable' USING ERRCODE = 'check_violation';
    END IF;
    RETURN NEW;
END $$;
CREATE TRIGGER sealed_score_scope BEFORE INSERT ON score_scope
    FOR EACH ROW EXECUTE FUNCTION guard_score_detail_insert();
CREATE TRIGGER sealed_step_scores BEFORE INSERT ON item_step_scores
    FOR EACH ROW EXECUTE FUNCTION guard_score_detail_insert();
