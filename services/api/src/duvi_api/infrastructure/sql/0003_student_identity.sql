CREATE TABLE student_identities (
    student_subject text PRIMARY KEY CHECK (char_length(student_subject) BETWEEN 1 AND 128),
    display_name text NOT NULL CHECK (char_length(display_name) BETWEEN 1 AND 80),
    birthdate date NOT NULL,
    updated_at timestamptz NOT NULL
);

CREATE INDEX student_identities_retention ON student_identities (updated_at);

CREATE TABLE student_guardian_invites (
    student_subject text PRIMARY KEY REFERENCES student_identities ON DELETE CASCADE,
    digest text UNIQUE NOT NULL CHECK (digest ~ '^[0-9a-f]{64}$'),
    expires_at timestamptz NOT NULL
);

CREATE INDEX student_guardian_invites_expiry ON student_guardian_invites (expires_at);

CREATE TABLE student_guardian_bindings (
    binding_id uuid PRIMARY KEY,
    student_subject text NOT NULL REFERENCES student_identities ON DELETE CASCADE,
    guardian_subject text NOT NULL CHECK (char_length(guardian_subject) BETWEEN 1 AND 128),
    bound_at timestamptz NOT NULL,
    UNIQUE (student_subject, guardian_subject),
    CHECK (student_subject <> guardian_subject)
);

CREATE INDEX student_guardian_bindings_by_guardian ON student_guardian_bindings (guardian_subject);

CREATE TABLE student_consents (
    student_subject text NOT NULL REFERENCES student_identities ON DELETE CASCADE,
    position bigint NOT NULL CHECK (position >= 0),
    version text NOT NULL CHECK (char_length(version) BETWEEN 1 AND 32),
    decision text NOT NULL CHECK (decision IN ('granted', 'withdrawn')),
    actor_role text NOT NULL CHECK (actor_role IN ('guardian', 'student')),
    recorded_at timestamptz NOT NULL,
    binding_id uuid,
    PRIMARY KEY (student_subject, position),
    CHECK ((actor_role = 'guardian') = (binding_id IS NOT NULL))
);
