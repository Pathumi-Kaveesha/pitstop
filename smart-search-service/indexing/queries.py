# Copyright (c) 2026 WSO2 LLC. (https://www.wso2.com).
#
# WSO2 LLC. licenses this file to you under the Apache License,
# Version 2.0 (the "License"); you may not use this file except
# in compliance with the License.
# You may obtain a copy of the License at
#
# http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing,
# software distributed under the License is distributed on an
# "AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF ANY
# KIND, either express or implied.  See the License for the
# specific language governing permissions and limitations
# under the License.

"""SQL for the chunks table, kept separate from the code that runs it."""

from config import EMBEDDING_DIMENSION

# One row per chunk. The id is "documentId#index", so re-indexing overwrites in place.
SCHEMA = f"""
CREATE EXTENSION IF NOT EXISTS vector;
CREATE TABLE IF NOT EXISTS chunks (
    id TEXT PRIMARY KEY,
    document_id TEXT NOT NULL,
    embedding vector({EMBEDDING_DIMENSION}) NOT NULL,
    content TEXT NOT NULL,
    title TEXT NOT NULL,
    page INTEGER NOT NULL,
    unit_label TEXT NOT NULL,
    file_extension TEXT NOT NULL,
    source TEXT NOT NULL,
    drive_link TEXT NOT NULL,
    native_link TEXT NOT NULL,
    moments TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS chunks_document_id_idx ON chunks (document_id);
CREATE INDEX IF NOT EXISTS chunks_embedding_idx ON chunks USING hnsw (embedding vector_cosine_ops);

-- One row per document: a counter bumped whenever an index job starts or the document is deleted.
CREATE TABLE IF NOT EXISTS document_state (
    document_id TEXT PRIMARY KEY,
    generation BIGINT NOT NULL
);

-- One row per running index job, refreshed while it works - a stale row means the service died mid-job.
CREATE TABLE IF NOT EXISTS index_jobs (
    document_id TEXT PRIMARY KEY,
    generation BIGINT NOT NULL,
    heartbeat_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Which version of a document's file or page is indexed, so a later check can tell it has changed.
CREATE TABLE IF NOT EXISTS document_sources (
    document_id TEXT PRIMARY KEY,
    link TEXT NOT NULL,
    version TEXT NOT NULL,
    recorded_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
"""

CLAIM_GENERATION = """
INSERT INTO document_state (document_id, generation) VALUES (%s, 1)
ON CONFLICT (document_id) DO UPDATE SET generation = document_state.generation + 1
RETURNING generation
"""

GET_GENERATION = "SELECT generation FROM document_state WHERE document_id = %s"

# Holds the row until the surrounding transaction ends, so a delete or newer index can't slip in mid-write.
LOCK_GENERATION = "SELECT generation FROM document_state WHERE document_id = %s FOR UPDATE"

# The WHERE keeps a slow older job from overwriting the mark of a newer one.
START_INDEX_JOB = """
INSERT INTO index_jobs (document_id, generation, heartbeat_at) VALUES (%s, %s, now())
ON CONFLICT (document_id) DO UPDATE SET generation = EXCLUDED.generation, heartbeat_at = now()
WHERE index_jobs.generation <= EXCLUDED.generation
"""

TOUCH_INDEX_JOB = "UPDATE index_jobs SET heartbeat_at = now() WHERE document_id = %s AND generation = %s"

FINISH_INDEX_JOB = "DELETE FROM index_jobs WHERE document_id = %s AND generation = %s"

CLEAR_INDEX_JOB = "DELETE FROM index_jobs WHERE document_id = %s"

CLEAR_STALE_INDEX_JOB = """
DELETE FROM index_jobs
WHERE document_id = %s AND heartbeat_at < now() - make_interval(secs => %s::double precision)
"""

STALE_INDEX_JOB = """
SELECT 1 FROM index_jobs
WHERE document_id = %s AND heartbeat_at < now() - make_interval(secs => %s::double precision)
"""

UPSERT_CHUNK = """
INSERT INTO chunks (id, document_id, embedding, content, title, page, unit_label,
                    file_extension, source, drive_link, native_link, moments)
VALUES (%s, %s, %s::vector, %s, %s, %s, %s, %s, %s, %s, %s, %s)
ON CONFLICT (id) DO UPDATE SET
    embedding = EXCLUDED.embedding,
    content = EXCLUDED.content,
    title = EXCLUDED.title,
    page = EXCLUDED.page,
    unit_label = EXCLUDED.unit_label,
    file_extension = EXCLUDED.file_extension,
    source = EXCLUDED.source,
    drive_link = EXCLUDED.drive_link,
    native_link = EXCLUDED.native_link,
    moments = EXCLUDED.moments
"""

# Raises how many candidates HNSW checks - "true" scopes it to just this one query.
SET_EF_SEARCH = "SELECT set_config('hnsw.ef_search', %s, true)"

SEARCH = """
SELECT content, title, page, document_id, unit_label, file_extension, source,
       drive_link, native_link, moments,
       1 - (embedding <=> %s::vector) AS similarity
FROM chunks
ORDER BY embedding <=> %s::vector
LIMIT %s
"""

DOCUMENT_EXISTS = "SELECT 1 FROM chunks WHERE document_id = %s LIMIT 1"

LIST_DOCUMENT_IDS = "SELECT DISTINCT document_id FROM chunks"

# A document's own text, in reading order. The id ends in "#index", and the index is read as a number so 10 follows 9.
DOCUMENT_PASSAGES = """
SELECT title, page, unit_label, content
FROM chunks
WHERE document_id = %s
ORDER BY page, CASE WHEN split_part(id, '#', 2) ~ '^[0-9]+$' THEN split_part(id, '#', 2)::int ELSE 0 END, id
"""

DELETE_STALE_CHUNKS = "DELETE FROM chunks WHERE document_id = %s AND id <> ALL(%s::text[])"

DELETE_BY_DOCUMENT_ID = "DELETE FROM chunks WHERE document_id = %s"

UPSERT_DOCUMENT_SOURCE = """
INSERT INTO document_sources (document_id, link, version, recorded_at) VALUES (%s, %s, %s, now())
ON CONFLICT (document_id) DO UPDATE SET link = EXCLUDED.link, version = EXCLUDED.version, recorded_at = now()
"""

# Only fills in a version that isn't known yet, so it never overwrites one an index job just stored.
INSERT_DOCUMENT_SOURCE_IF_ABSENT = """
INSERT INTO document_sources (document_id, link, version, recorded_at) VALUES (%s, %s, %s, now())
ON CONFLICT (document_id) DO NOTHING
"""

GET_DOCUMENT_SOURCE = "SELECT link, version FROM document_sources WHERE document_id = %s"

DELETE_DOCUMENT_SOURCE = "DELETE FROM document_sources WHERE document_id = %s"

# Why the latest attempt to index a document failed. Kept with the generation it belongs to: a newer attempt, or a
# delete, claims a newer generation, which retires the reason without anyone having to clear it. Created apart from
# SCHEMA, because the reasons are a convenience: a problem with this table must never stop the rest from working.
INDEX_ERRORS_SCHEMA = """
CREATE TABLE IF NOT EXISTS index_errors (
    document_id TEXT PRIMARY KEY,
    generation BIGINT NOT NULL,
    message TEXT NOT NULL,
    failed_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
"""

# The generation is the job's own, or - for a request turned away before any job - the document's current one. A late
# failure from an older job never replaces the reason of a newer attempt.
SAVE_INDEX_ERROR = """
INSERT INTO index_errors (document_id, generation, message, failed_at)
VALUES (%s, COALESCE(%s, (SELECT generation FROM document_state WHERE document_id = %s), 0), %s, now())
ON CONFLICT (document_id) DO UPDATE
SET generation = EXCLUDED.generation, message = EXCLUDED.message, failed_at = now()
WHERE index_errors.generation <= EXCLUDED.generation
"""

PRUNE_INDEX_ERRORS = "DELETE FROM index_errors WHERE failed_at < now() - (%s * interval '1 second')"

# Only a reason that is recent enough and belongs to the document's current generation counts.
GET_INDEX_ERROR = """
SELECT e.message FROM index_errors e
LEFT JOIN document_state s ON s.document_id = e.document_id
WHERE e.document_id = %s
  AND e.failed_at > now() - (%s * interval '1 second')
  AND e.generation >= COALESCE(s.generation, 0)
"""

CLEAR_INDEX_ERROR = "DELETE FROM index_errors WHERE document_id = %s"
