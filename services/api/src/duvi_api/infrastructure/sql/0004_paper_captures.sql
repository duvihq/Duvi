ALTER TABLE student_identities
    ADD COLUMN enrollment_id uuid NOT NULL DEFAULT gen_random_uuid();

ALTER TABLE student_identities
    ADD CONSTRAINT student_identities_subject_enrollment_unique
    UNIQUE (student_subject, enrollment_id);

CREATE TABLE paper_captures (
    paper_id text PRIMARY KEY CHECK (char_length(paper_id) BETWEEN 1 AND 64 AND btrim(paper_id) <> ''),
    owner_id text NOT NULL CHECK (char_length(owner_id) BETWEEN 1 AND 128),
    owner_enrollment_id uuid NOT NULL,
    version integer NOT NULL DEFAULT 1 CHECK (version >= 1),
    source text NOT NULL CHECK (source IN ('exam', 'homework', 'practice')),
    marking_status text NOT NULL CHECK (marking_status IN ('marked', 'unmarked', 'partial')),
    device text NOT NULL CHECK (char_length(device) BETWEEN 1 AND 128 AND btrim(device) <> ''),
    captured_at timestamptz NOT NULL,
    status text NOT NULL CHECK (status IN ('capturing', 'needs_confirmation', 'confirmed')),
    confirmed_at timestamptz,
    updated_at timestamptz NOT NULL,
    CHECK ((status = 'confirmed') = (confirmed_at IS NOT NULL)),
    FOREIGN KEY (owner_id, owner_enrollment_id)
        REFERENCES student_identities (student_subject, enrollment_id)
        ON DELETE CASCADE
);

CREATE INDEX paper_captures_by_owner
    ON paper_captures (owner_id, updated_at DESC, paper_id DESC);

CREATE INDEX paper_captures_retention
    ON paper_captures (updated_at);

CREATE FUNCTION guard_paper_capture_write() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF TG_OP = 'INSERT' THEN
        IF NEW.version <> 1 OR NEW.status <> 'capturing' THEN
            RAISE EXCEPTION 'new paper capture must start at version 1 in capturing status'
                USING ERRCODE = 'check_violation';
        END IF;
        RETURN NEW;
    END IF;
    IF NEW.paper_id <> OLD.paper_id
        OR NEW.owner_id <> OLD.owner_id
        OR NEW.owner_enrollment_id <> OLD.owner_enrollment_id THEN
        RAISE EXCEPTION 'paper ownership is immutable' USING ERRCODE = 'check_violation';
    END IF;
    IF OLD.status = 'confirmed' THEN
        RAISE EXCEPTION 'confirmed paper is immutable' USING ERRCODE = 'check_violation';
    END IF;
    IF NEW.version <> OLD.version + 1 THEN
        RAISE EXCEPTION 'paper version must increment by 1' USING ERRCODE = 'check_violation';
    END IF;
    IF (OLD.status = 'capturing' AND NEW.status NOT IN ('capturing', 'needs_confirmation'))
        OR (OLD.status = 'needs_confirmation'
            AND NEW.status NOT IN ('capturing', 'needs_confirmation', 'confirmed')) THEN
        RAISE EXCEPTION 'invalid paper status transition' USING ERRCODE = 'check_violation';
    END IF;
    RETURN NEW;
END $$;

CREATE TRIGGER paper_capture_write_guard
    BEFORE INSERT OR UPDATE ON paper_captures
    FOR EACH ROW EXECUTE FUNCTION guard_paper_capture_write();

CREATE TABLE paper_pages (
    paper_id text NOT NULL REFERENCES paper_captures ON DELETE CASCADE,
    page_number integer NOT NULL CHECK (page_number BETWEEN 1 AND 6),
    asset_key text NOT NULL CHECK (
        asset_key ~ '^[a-z0-9_-]+(/[a-z0-9_.-]+)*$'
        AND asset_key !~ '(^|/)\.{1,2}(/|$)'
        AND length(asset_key) <= 256
    ),
    asset_version integer NOT NULL CHECK (asset_version > 0),
    content_type text NOT NULL CHECK (content_type IN ('image/png', 'image/jpeg', 'image/webp')),
    byte_size integer NOT NULL CHECK (byte_size BETWEEN 1 AND 8388608),
    sha256 text NOT NULL CHECK (sha256 ~ '^[0-9a-f]{64}$'),
    width integer NOT NULL CHECK (width >= 1),
    height integer NOT NULL CHECK (height >= 1),
    origin text NOT NULL CHECK (origin IN ('camera', 'gallery')),
    captured_at timestamptz NOT NULL,
    device text NOT NULL CHECK (char_length(device) BETWEEN 1 AND 128 AND btrim(device) <> ''),
    PRIMARY KEY (paper_id, page_number),
    UNIQUE (asset_key, asset_version)
);

CREATE FUNCTION guard_paper_page_update() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF NEW.asset_version <= OLD.asset_version THEN
        RAISE EXCEPTION 'paper page asset version must strictly increase'
            USING ERRCODE = 'check_violation';
    END IF;
    RETURN NEW;
END $$;

CREATE TRIGGER paper_page_version_guard
    BEFORE UPDATE ON paper_pages
    FOR EACH ROW EXECUTE FUNCTION guard_paper_page_update();

CREATE TABLE paper_recognitions (
    paper_id text PRIMARY KEY REFERENCES paper_captures ON DELETE CASCADE,
    available boolean NOT NULL,
    degraded boolean NOT NULL,
    trace_id text NOT NULL CHECK (btrim(trace_id) <> ''),
    provider text NOT NULL,
    model text NOT NULL,
    prompt_version text NOT NULL,
    confidence_threshold double precision NOT NULL CHECK (confidence_threshold BETWEEN 0 AND 1),
    recognized_at timestamptz NOT NULL,
    failure_kind text,
    warnings text[] NOT NULL DEFAULT '{}'
);

CREATE TABLE paper_candidates (
    paper_id text NOT NULL REFERENCES paper_captures ON DELETE CASCADE,
    candidate_id text NOT NULL CHECK (
        char_length(candidate_id) BETWEEN 1 AND 64 AND btrim(candidate_id) <> ''
    ),
    position integer NOT NULL CHECK (position >= 0),
    question_number text NOT NULL CHECK (
        char_length(question_number) BETWEEN 1 AND 32 AND btrim(question_number) <> ''
    ),
    page_number integer NOT NULL CHECK (page_number BETWEEN 1 AND 6),
    printed_text text NOT NULL CHECK (char_length(printed_text) <= 4000),
    formula_latex text NOT NULL CHECK (char_length(formula_latex) <= 4000),
    student_handwriting_latex text NOT NULL CHECK (char_length(student_handwriting_latex) <= 4000),
    teacher_mark text NOT NULL CHECK (teacher_mark IN ('correct', 'incorrect', 'unmarked')),
    confidence double precision NOT NULL CHECK (confidence BETWEEN 0 AND 1),
    formula_confidence double precision NOT NULL CHECK (formula_confidence BETWEEN 0 AND 1),
    handwriting_confidence double precision NOT NULL CHECK (handwriting_confidence BETWEEN 0 AND 1),
    review_state text NOT NULL CHECK (
        review_state IN ('ready_to_confirm', 'needs_review', 'reviewed')
    ),
    review_reasons text[] NOT NULL DEFAULT '{}',
    original_formula_latex text NOT NULL CHECK (char_length(original_formula_latex) <= 4000),
    original_student_handwriting_latex text NOT NULL CHECK (
        char_length(original_student_handwriting_latex) <= 4000
    ),
    PRIMARY KEY (paper_id, candidate_id),
    UNIQUE (paper_id, position),
    UNIQUE (paper_id, question_number),
    CHECK (btrim(printed_text) <> '' OR btrim(formula_latex) <> '')
);

CREATE TABLE paper_candidate_figures (
    paper_id text NOT NULL,
    candidate_id text NOT NULL,
    position integer NOT NULL CHECK (position >= 0),
    figure_id text NOT NULL CHECK (btrim(figure_id) <> ''),
    page_number integer NOT NULL CHECK (page_number BETWEEN 1 AND 6),
    asset_key text CHECK (
        asset_key IS NULL OR (
            asset_key ~ '^[a-z0-9_-]+(/[a-z0-9_.-]+)*$'
            AND asset_key !~ '(^|/)\.{1,2}(/|$)'
            AND length(asset_key) <= 256
        )
    ),
    asset_version integer CHECK (asset_version IS NULL OR asset_version > 0),
    bbox_x double precision,
    bbox_y double precision,
    bbox_width double precision,
    bbox_height double precision,
    description text NOT NULL CHECK (btrim(description) <> ''),
    status text NOT NULL CHECK (status IN ('ok', 'corrupted', 'missing_crop')),
    confidence double precision NOT NULL CHECK (confidence BETWEEN 0 AND 1),
    PRIMARY KEY (paper_id, candidate_id, position),
    FOREIGN KEY (paper_id, candidate_id)
        REFERENCES paper_candidates (paper_id, candidate_id)
        ON DELETE CASCADE,
    CHECK ((asset_key IS NULL) = (asset_version IS NULL)),
    CHECK (status <> 'corrupted' OR asset_key IS NULL),
    CHECK (
        (bbox_x IS NULL AND bbox_y IS NULL AND bbox_width IS NULL AND bbox_height IS NULL)
        OR (
            bbox_x IS NOT NULL
            AND bbox_y IS NOT NULL
            AND bbox_width IS NOT NULL
            AND bbox_height IS NOT NULL
        )
    )
);

CREATE TABLE paper_assets (
    paper_id text NOT NULL REFERENCES paper_captures ON DELETE CASCADE,
    asset_key text NOT NULL CHECK (
        asset_key ~ '^[a-z0-9_-]+(/[a-z0-9_.-]+)*$'
        AND asset_key !~ '(^|/)\.{1,2}(/|$)'
        AND length(asset_key) <= 256
    ),
    asset_version integer NOT NULL CHECK (asset_version > 0),
    PRIMARY KEY (paper_id, asset_key, asset_version),
    UNIQUE (asset_key, asset_version)
);

CREATE TABLE paper_object_purges (
    asset_key text NOT NULL CHECK (
        asset_key ~ '^[a-z0-9_-]+(/[a-z0-9_.-]+)*$'
        AND asset_key !~ '(^|/)\.{1,2}(/|$)'
        AND length(asset_key) <= 256
    ),
    asset_version integer NOT NULL CHECK (asset_version > 0),
    enqueued_at timestamptz NOT NULL,
    next_attempt_at timestamptz NOT NULL,
    attempts integer NOT NULL DEFAULT 0 CHECK (attempts >= 0),
    last_error text,
    PRIMARY KEY (asset_key, asset_version)
);

CREATE INDEX paper_object_purges_due
    ON paper_object_purges (next_attempt_at, asset_key, asset_version);

CREATE FUNCTION enqueue_paper_asset_purge() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
    effective_now timestamptz := COALESCE(
        NULLIF(current_setting('duvi.purge_now', true), '')::timestamptz,
        now()
    );
BEGIN
    INSERT INTO paper_object_purges (
        asset_key, asset_version, enqueued_at, next_attempt_at
    )
    VALUES (OLD.asset_key, OLD.asset_version, effective_now, effective_now)
    ON CONFLICT (asset_key, asset_version) DO UPDATE
    SET next_attempt_at = LEAST(paper_object_purges.next_attempt_at, EXCLUDED.next_attempt_at);
    RETURN OLD;
END $$;

CREATE TRIGGER paper_asset_purge_on_delete
    BEFORE DELETE ON paper_assets
    FOR EACH ROW EXECUTE FUNCTION enqueue_paper_asset_purge();
