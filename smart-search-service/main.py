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

"""Smart Search service, in Python. Handles chunking, embedding and
vector search; login and admin checks stay in the Ballerina backend."""

import hashlib
import json
import re
import logging
import threading
import time
from concurrent.futures import Future, ThreadPoolExecutor
from contextlib import asynccontextmanager
from datetime import datetime

from typing import Literal, Optional
from urllib.parse import urlparse

from fastapi import Depends, FastAPI, Header, HTTPException, Path, Query
from pydantic import BaseModel, Field, field_validator
from fastapi.concurrency import run_in_threadpool

from auth import verify_caller
from indexing.chunking import Chunk, UNIT_LABELS, chunk_document
from answering.compose import compose_message, split_subject, strip_frame
from answering.journey import FORMATS, MAX_BLOCK_JSON_CHARS, JourneyError, check_edited_block, write_section
from answering.journey_summary import (
    LIMIT as JOURNEY_LIMIT,
    MAX_SUMMARIZE_CHARS,
    full_text,
    min_summary_chars,
    part_targets,
    parts_for,
    pieces_of,
    plan_size,
    plan_summarize,
    summarize_part,
    text_hash,
)
from sources.deep_links import build_native_links, build_video_timestamp_links
from sources.drive_service import DriveServiceError, get_doc_text, get_slides_text
from sources.google_drive import (
    DriveFileInfo,
    FileTrashedError,
    UnindexableDriveFile,
    download_drive_file,
    resolve_drive_file,
)
from indexing.sheets_api import read_sheets_text
from sources.slim_read import SlimReadUnavailable, read_text_parts
from sources.web_page import WebPageGoneError, fetch_web_page_text, is_web_page_link, require_safe_web_link
from config import (
    DEFAULT_SEARCH_RESULT_LIMIT,
    INDEX_ERROR_TTL_SECONDS,
    INDEX_HEARTBEAT_SECONDS,
    INDEX_STALE_AFTER_SECONDS,
    LARGE_FILE_EXCLUSIVE_THRESHOLD_BYTES,
    MAX_CONCURRENT_INDEX_JOBS,
    MAX_DRIVE_FILE_SIZE_BYTES,
    RAW_MATCH_POOL_MULTIPLIER,
    EMBED_REQUEST_SPACING_SECONDS,
    SEARCH_CACHE_MAX_ENTRIES,
    SEARCH_CACHE_TTL_SECONDS,
    SOURCE_FIRST_CHECK_MARGIN_SECONDS,
)
from indexing.embeddings import embed_chunks, embed_text, format_query_text
from answering.generation import generate_answer
from indexing.vectorstore import (
    SearchResult,
    claim_generation,
    clear_index_error,
    delete_document,
    document_exists,
    clear_stale_index_job,
    finish_index_job,
    get_document_passages,
    get_document_source,
    get_index_error,
    is_current_generation,
    is_index_job_stale,
    list_document_ids,
    record_document_source_if_absent,
    save_index_error,
    search,
    start_index_job,
    store_chunks_if_current,
    touch_index_job,
)

logging.basicConfig(level=logging.INFO)
logger = logging.getLogger("smart-search-service")

# Index jobs run in a small pool of their own. Waiting jobs then sit in a queue, and don't each hold a worker thread
# of the pool that search, status and every other request share - a long queue used to starve those.
_index_executor = ThreadPoolExecutor(max_workers=MAX_CONCURRENT_INDEX_JOBS, thread_name_prefix="index-job")


@asynccontextmanager
async def _lifespan(_app: FastAPI):
    yield
    # Jobs still waiting are dropped, so a restart doesn't wait out the whole queue; a running job is left to finish.
    _index_executor.shutdown(wait=False, cancel_futures=True)


# Network visibility is Choreo's "Project" level (only components in this project can reach it, not just the backend), so every
# route also runs verify_caller, which checks the user's token the backend forwards. Who may see which result is still decided in the backend.
app = FastAPI(title="Pitstop Smart Search", dependencies=[Depends(verify_caller)], lifespan=_lifespan)


class ErrorResponse(BaseModel):
    detail: str


# document_id -> (when it failed, reason). A copy of what is saved in the database, for when the database can't be read.
_index_errors: dict[str, tuple[float, str]] = {}
_index_errors_lock = threading.Lock()


# What an admin is told when a Drive file can't be read, by why: plain words, and what to do about it.
_DRIVE_FAILURE_MESSAGES = {
    "unavailable": "Pitstop doesn't have access to read this file.",
    "busy": "Google Drive is busy right now. Please try again in a few minutes.",
    "timeout": "This file is taking too long to open. Please try again in a few minutes.",
    "unreachable": "Pitstop couldn't connect to Google Drive. Please try again in a few minutes.",
    "auth": "Pitstop can't read Google Drive files right now. Please let the team know.",
    "other": "Something went wrong while opening this file. Please try again, and let the team know if it keeps "
             "happening.",
}


def _drive_failure_message(error: Exception) -> str:
    return _DRIVE_FAILURE_MESSAGES.get(getattr(error, "kind", ""), _DRIVE_FAILURE_MESSAGES["other"])


def _friendly_index_error(error: Exception) -> str:
    """Turns a raised error into something a non-technical admin can read."""
    if isinstance(error, ValueError):
        return str(error) or "This content can't be indexed."
    if isinstance(error, DriveServiceError):
        return _drive_failure_message(error)

    message = str(error)
    lowered = message.lower()
    if "429" in message or "too many requests" in lowered or "rate limit" in lowered:
        return ("Hit Google's usage limit while indexing. Use the Retry action to try "
                "this content again once the limit clears.")
    if "timed out" in lowered or "timeout" in lowered:
        return "Indexing timed out partway through. Try again in a moment."
    if "connection" in lowered or "network" in lowered:
        return "A network problem interrupted indexing. Try again in a moment."

    return "Something went wrong while indexing this. Try again, and let the team know if it keeps happening."


def _set_index_error(document_id: str, message: str, generation: Optional[int] = None) -> None:
    """Remembers why indexing a document failed - in the database, so it survives a restart and every copy of the
    service reports it, and here as a fallback. generation is the failing job's own; leave it out for a request turned
    away before any job. Never raises: it is called from the places that handle a failure."""
    message = message.replace("\x00", "")[:300]  # the database refuses a NUL character
    now = time.time()
    with _index_errors_lock:
        _index_errors[document_id] = (now, message)
        expired = [doc_id for doc_id, (at, _) in _index_errors.items()
                   if now - at > INDEX_ERROR_TTL_SECONDS]
        for doc_id in expired:
            del _index_errors[doc_id]
    try:
        save_index_error(document_id, message, generation, INDEX_ERROR_TTL_SECONDS)
    except Exception:  # noqa: BLE001 - the failure being recorded must not be hidden by a failure to record it
        logger.error("Could not save the index error of document %s", _safe_log_value(document_id), exc_info=True)


def _clear_index_error(document_id: str) -> None:
    """Forgets a document's failure reason once a fresh attempt starts. Never raises: the attempt's own generation
    already retires the reason, so a failure here changes nothing."""
    with _index_errors_lock:
        _index_errors.pop(document_id, None)
    try:
        clear_index_error(document_id)
    except Exception:  # noqa: BLE001
        logger.warning("Could not clear the index error of document %s", _safe_log_value(document_id), exc_info=True)


def _current_index_error(document_id: str) -> Optional[str]:
    """Why the document's latest attempt failed, from the database. Only when the database can't be read is this copy's
    own memory of it used."""
    try:
        return get_index_error(document_id, INDEX_ERROR_TTL_SECONDS)
    except Exception:  # noqa: BLE001
        logger.warning("Could not read the index error of document %s", _safe_log_value(document_id), exc_info=True)
    with _index_errors_lock:
        entry = _index_errors.get(document_id)
    return entry[1] if entry and time.time() - entry[0] <= INDEX_ERROR_TTL_SECONDS else None


# (query, limit) -> (when stored, results). Results are the same for every caller -
# who may see them is decided later, in the backend.
_search_cache: dict[tuple[str, int], tuple[float, list[SearchResult]]] = {}
_search_cache_lock = threading.Lock()


def _find_results(user_query: str, limit: int) -> list[SearchResult]:
    """Looks a query up, reusing a very recent identical lookup."""
    key = (user_query, limit)
    now = time.time()
    with _search_cache_lock:
        cached = _search_cache.get(key)
        if cached and now - cached[0] < SEARCH_CACHE_TTL_SECONDS:
            return cached[1]

    results = search(embed_text(format_query_text(user_query)), user_query, limit, RAW_MATCH_POOL_MULTIPLIER)

    with _search_cache_lock:
        _search_cache[key] = (now, results)
        if len(_search_cache) > SEARCH_CACHE_MAX_ENTRIES:
            for stale_key in [k for k, (at, _) in _search_cache.items() if now - at >= SEARCH_CACHE_TTL_SECONDS]:
                del _search_cache[stale_key]
            while len(_search_cache) > SEARCH_CACHE_MAX_ENTRIES:
                del _search_cache[min(_search_cache, key=lambda k: _search_cache[k][0])]
    return results


def _clear_search_cache() -> None:
    """Forgets every remembered lookup - called when the index changes."""
    with _search_cache_lock:
        _search_cache.clear()


def _forget_results(user_query: str, limit: int) -> None:
    """Drops a remembered lookup once its answer has been written."""
    with _search_cache_lock:
        _search_cache.pop((user_query, limit), None)


@app.get("/health")
def health() -> dict:
    return {"status": "ok"}


_index_slots = threading.BoundedSemaphore(MAX_CONCURRENT_INDEX_JOBS)
_exclusive_acquire_lock = threading.Lock()  # stops two exclusive acquires from deadlocking each other


def _run_in_index_slot(job, *args) -> None:
    with _index_slots:
        job(*args)


def _run_in_index_slot_exclusive(job, *args) -> None:
    """Claims every slot, so a large file's memory use is never multiplied by concurrent jobs."""
    with _exclusive_acquire_lock:
        for _ in range(MAX_CONCURRENT_INDEX_JOBS):
            _index_slots.acquire()
    try:
        job(*args)
    finally:
        for _ in range(MAX_CONCURRENT_INDEX_JOBS):
            _index_slots.release()


INTERRUPTED_INDEX_MESSAGE = (
    "Indexing was interrupted before it finished - the service restarted or ran out of memory. "
    "Use Retry, and if it keeps happening the file may be too large."
)


def _best_effort(action, *args, quiet: bool = False) -> None:
    """Runs a bookkeeping step that must never stop an index job - a failure is only logged."""
    try:
        action(*args)
    except Exception:  # noqa: BLE001 - the job itself matters more than this record of it
        if quiet:
            logger.debug("Index job bookkeeping step %s failed", action.__name__, exc_info=True)
        else:
            logger.warning("Index job bookkeeping step %s failed", action.__name__, exc_info=True)


async def _record_ingest_rejection(content_id: Optional[str], message: str) -> None:
    """Remembers why a request was turned away before indexing, and drops any older dead job's mark so it can't override this."""
    if not content_id:
        return
    await run_in_threadpool(_set_index_error, content_id, message)
    try:
        await run_in_threadpool(clear_stale_index_job, content_id, INDEX_STALE_AFTER_SECONDS)
    except Exception:  # noqa: BLE001 - the rejection itself still has to reach the caller
        logger.warning(
            "Could not clear an old index job mark for document %s", _safe_log_value(content_id), exc_info=True
        )


def _keep_job_marked_alive(document_id: str, generation: int, stop: threading.Event) -> None:
    while not stop.wait(INDEX_HEARTBEAT_SECONDS):
        _best_effort(touch_index_job, document_id, generation, quiet=True)


def _run_tracked(runner, job, document_id: str, generation: int, *args) -> None:
    """Runs an index job while it keeps a mark in the database fresh, so a crash can be told from a slow job."""
    stop = threading.Event()
    _best_effort(start_index_job, document_id, generation)
    threading.Thread(target=_keep_job_marked_alive, args=(document_id, generation, stop), daemon=True).start()
    try:
        runner(job, *args)
    finally:
        stop.set()
        _best_effort(finish_index_job, document_id, generation)


def _log_crashed_job(future: Future) -> None:
    if not future.cancelled() and future.exception() is not None:
        logger.error("An index job crashed", exc_info=future.exception())


def _submit_index_job(*job) -> None:
    """Queues an index job. At most MAX_CONCURRENT_INDEX_JOBS run at once, and the rest wait their turn."""
    _index_executor.submit(*job).add_done_callback(_log_crashed_job)


def _index_job_interrupted(document_id: str) -> bool:
    try:
        return is_index_job_stale(document_id, INDEX_STALE_AFTER_SECONDS)
    except Exception:  # noqa: BLE001 - a failed check must not break the status call
        logger.warning(
            "Could not check whether indexing for document %s was interrupted", _safe_log_value(document_id), exc_info=True
        )
        return False


def _native_text_bytes(info: DriveFileInfo) -> tuple[bytes, str]:
    """The words of a native Google Slides, Docs or Sheets file too large to export, as its API gives them, and the kind
    of text that is, for chunking to read."""
    kind = info.text_kind
    try:
        if kind == "slides_text":
            return json.dumps(get_slides_text(info.file_id)).encode("utf-8"), kind
        if kind == "docs_text":
            return json.dumps(get_doc_text(info.file_id)).encode("utf-8"), kind
        return read_sheets_text(info.file_id), kind
    except DriveServiceError as error:
        # A 403 or 404 that isn't about this file means the Drive Service has no such route yet
        if error.kind == "unavailable" and not error.file_missing:
            raise ValueError(
                f"'{info.drive_title}' can't be exported, and reading its text directly isn't possible right now: "
                f"{error}"
            ) from error
        raise


def _read_for_indexing(info: DriveFileInfo) -> tuple[bytes, str]:
    """What chunking reads, and the kind of file it is. A native Google file too large to export is read as its words,
    through its API. A large Word or PowerPoint file is read in parts - a small archive of the same document with only
    its text parts filled in - so its pictures are never held. If that can't be done, a file small enough is downloaded
    whole, as everything else always is."""
    if info.only_readable_as_text:
        return _native_text_bytes(info)
    if info.read_in_parts:
        try:
            return read_text_parts(info.file_id, info.size_bytes), info.extension
        except SlimReadUnavailable as error:
            if info.only_readable_in_parts:
                raise ValueError(
                    f"'{info.drive_title}' is {info.size_bytes / 1_048_576:.0f} MB, over the "
                    f"{MAX_DRIVE_FILE_SIZE_BYTES / 1_048_576:.0f} MB Smart Search can download whole, "
                    f"and reading it in parts isn't possible right now: {error}"
                ) from error
            logger.warning(
                "Could not read '%s' in parts (%s) - downloading it whole", _safe_log_value(info.drive_title), error
            )
    # Unknown size (native Google files) shares the normal slot pool, so cap its download too.
    try:
        downloaded = (
            download_drive_file(info, max_bytes=LARGE_FILE_EXCLUSIVE_THRESHOLD_BYTES)
            if info.size_bytes is None
            else download_drive_file(info)
        )
    except ValueError:
        # Over the limit: a native Google file too large to export is read as words instead; anything else is refused
        if info.text_kind is None:
            raise
        logger.info("'%s' is too large to export - reading its text instead", _safe_log_value(info.drive_title))
        return _native_text_bytes(info)
    except DriveServiceError as error:
        # Google refuses to export some files it can still be read word by word (its export limit is far below a
        # file's size in Drive). A file nobody can read fails again below, with the real reason.
        if info.text_kind is None or error.kind != "unavailable":
            raise
        logger.info("Could not export '%s' (%s) - reading its text instead", _safe_log_value(info.drive_title), error)
        try:
            return _native_text_bytes(info)
        except ValueError as text_error:
            if isinstance(text_error.__cause__, DriveServiceError):
                raise error from None  # the text route is missing: the export's own failure is the better reason
            raise
    return downloaded, info.extension


def _index_drive_file_in_background(
    info: DriveFileInfo, title: str, document_id: str, drive_link: str, generation: int,
    display_link: Optional[str] = None
) -> None:
    """Downloads, chunks, embeds and stores one Drive document, run after
    the response has already gone back. Never raises - failures go to the
    log, since there's no caller left to report them to.

    generation is claimed by the caller at accept time, not in here, so a queued task can't miss a delete that lands before it actually starts.

    display_link is set when drive_link is only a stand-in document, read for its text but never itself shown."""
    logger.info("Started indexing '%s' (id %s, %s) - downloading", _safe_log_value(title), document_id, info.extension)
    _clear_index_error(document_id)  # a fresh attempt - any earlier failure no longer applies

    try:
        file_bytes, read_as = _read_for_indexing(info)
        logger.info("Downloaded '%s' (%.1f MB), chunking", _safe_log_value(title), len(file_bytes) / 1_048_576)

        # A stand-in doc is read for timestamps instead of headings - only docx actually has them
        extraction_extension = (
            {"docx": "transcript", "docs_text": "docs_transcript"}.get(read_as, read_as) if display_link else read_as
        )
        chunks, unit_headings = chunk_document(file_bytes, extraction_extension)
        if not chunks:
            logger.warning(
                "Nothing worth indexing in '%s' (id %s) - too short or unreadable", _safe_log_value(title), document_id
            )
            _set_index_error(document_id, "Nothing worth indexing was found in this file.", generation)
            return

        if not is_current_generation(document_id, generation):
            logger.info("Content %s was deleted or re-indexed before indexing finished - discarding.", document_id)
            return

        if display_link:
            # Also called for LMS/Salesforce transcripts, which just have no timestamps to find
            unit_native_links = build_video_timestamp_links(display_link, unit_headings)
        else:
            unit_native_links = build_native_links(info, unit_headings)
        chunk_native_links = [
            unit_native_links[c.page - 1] if c.page - 1 < len(unit_native_links) else None
            for c in chunks
        ]

        _embed_and_store(
            chunks, title, document_id, generation,
            UNIT_LABELS[extraction_extension], "reference" if display_link else info.extension,
            "drive", display_link or drive_link, chunk_native_links,
            source_link=drive_link, source_version=_drive_source_version(info),
        )
    except Exception as error:  # noqa: BLE001 - nobody is left to return an error to
        logger.exception("Background indexing failed for '%s' (id %s)", _safe_log_value(title), document_id)
        _set_index_error(document_id, _friendly_index_error(error), generation)


def _embed_and_store(
    chunks: list[Chunk], title: str, document_id: str, generation: int,
    unit_label: str, file_extension: str, source: str, link: str, native_links: list[Optional[str]],
    source_link: Optional[str] = None, source_version: Optional[str] = None,
) -> None:
    """Shared tail of every background indexing job: embed, then store - unless the content was
    deleted, or re-indexed again by a newer job, while this was running."""
    # Skip the billed embedding calls entirely if a newer job already superseded this one
    if not is_current_generation(document_id, generation):
        logger.info("Content %s was deleted or re-indexed before this job started embedding - discarding this attempt.", document_id)
        return

    logger.info(
        "Embedding '%s': %d chunks, roughly %d min", _safe_log_value(title), len(chunks), max(1, len(chunks) // 60)
    )
    vectors = embed_chunks([c.text for c in chunks], title, EMBED_REQUEST_SPACING_SECONDS)

    # Embedding is slow - a delete or newer job could easily have landed meanwhile, on any copy of the
    # service. The check and the write happen together in the database, so none can slip in between.
    stored = store_chunks_if_current(
        vectors, [c.text for c in chunks], title, [c.page for c in chunks],
        document_id, generation, unit_label, file_extension, source, link, native_links,
        [c.moments for c in chunks], source_link=source_link, source_version=source_version,
    )
    if not stored:
        logger.info("Content %s was deleted or re-indexed while this job was embedding - discarding this attempt.", document_id)
        return

    _clear_search_cache()
    logger.info("Indexed '%s' (%d chunks, id %s)", _safe_log_value(title), len(chunks), document_id)


def _index_webpage_in_background(title: Optional[str], document_id: str, url: str, generation: int) -> None:
    """Downloads, chunks, embeds and stores one webpage, run after the response has already gone back. Never raises -
    failures go to the log and are saved as the document's failure reason, since there's no caller left to report them
    to. title is the one the admin gave, when they gave one; otherwise the page's own is used.

    generation is claimed by the caller at accept time - see the same note on _index_drive_file_in_background."""
    shown = title or url
    logger.info("Started indexing '%s' (id %s, webpage) - downloading", _safe_log_value(shown), document_id)
    _clear_index_error(document_id)

    try:
        try:
            page = fetch_web_page_text(url)
        except ValueError as error:
            # Too large, not a web page, nothing worth reading - the reason is meant for the admin
            logger.info("Webpage of document %s can't be indexed: %s", document_id, _safe_log_value(error))
            _set_index_error(document_id, str(error), generation)
            return
        except WebPageGoneError as error:
            logger.info("Webpage of document %s no longer exists", document_id)
            _set_index_error(document_id, str(error), generation)
            return
        except RuntimeError:
            # A network failure or timeout
            logger.warning("Could not read the webpage of document %s", document_id, exc_info=True)
            _set_index_error(document_id, "Could not read that page.", generation)
            return

        title = title or page.title
        chunks, _unit_headings = chunk_document(page.text.encode("utf-8"), "webpage")
        if not chunks:
            logger.warning("Nothing worth indexing in '%s' (id %s) - too short", _safe_log_value(title), document_id)
            _set_index_error(document_id, "Nothing worth indexing was found on this page.", generation)
            return

        if not is_current_generation(document_id, generation):
            logger.info("Content %s was deleted or re-indexed before indexing finished - discarding.", document_id)
            return

        _embed_and_store(
            chunks, title, document_id, generation,
            UNIT_LABELS["webpage"], "webpage", "web", url, [None] * len(chunks),
            source_link=url, source_version=_web_page_version(page.text),
        )
    except Exception as error:  # noqa: BLE001 - nobody is left to report an error to
        logger.exception("Background indexing failed for '%s' (id %s)", _safe_log_value(shown), document_id)
        _set_index_error(document_id, _friendly_index_error(error), generation)


def _drive_source_version_of(modified_time: Optional[str]) -> Optional[str]:
    """What a Drive file's version is recorded as - None when the Drive Service doesn't report when it last changed."""
    return f"drive:{modified_time}" if modified_time else None


def _drive_source_version(info: DriveFileInfo) -> Optional[str]:
    return _drive_source_version_of(info.modified_time)


def _web_page_version(text: str) -> str:
    """What a webpage's version is recorded as - a fingerprint of its text, since pages rarely say when they changed."""
    return "web:" + hashlib.sha256(text.encode("utf-8")).hexdigest()


def _unix_seconds(timestamp: Optional[str]) -> Optional[float]:
    """An RFC 3339 time as Unix seconds - None when it is missing or unreadable."""
    if not timestamp:
        return None
    try:
        parsed = datetime.fromisoformat(timestamp.replace("Z", "+00:00"))
    except ValueError:
        return None
    return parsed.timestamp() if parsed.tzinfo is not None else None


def _safe_log_value(value: object) -> str:
    """Strips control characters and caps length, so a caller-supplied value can't forge log lines."""
    text = ("" if value is None else str(value)).replace("\r", "").replace("\n", "")
    cleaned = "".join(ch for ch in text if ch.isprintable())[:254]
    return cleaned or "unknown"


async def _claim_generation(document_id: str) -> int:
    """Claims the document's next generation off the event loop, as a clean 503 the admin can retry if the database is down."""
    try:
        return await run_in_threadpool(claim_generation, document_id)
    except Exception as error:  # noqa: BLE001 - surfaced to the caller as a 503
        logger.exception("Failed to claim a generation for document %s", _safe_log_value(document_id))
        raise HTTPException(status_code=503, detail="Could not start indexing. Please try again.") from error


class IngestDriveLinkRequest(BaseModel):
    driveLink: str
    title: Optional[str] = None
    # Reused as this document's documentId when given, falls back to the
    # Drive file's own id when not. Digits only - rejects garbage outright.
    contentId: Optional[str] = Field(default=None, pattern=r"^[0-9]+$")
    # Set when driveLink is only a stand-in document, read for its text but never itself shown
    displayLink: Optional[str] = None
    # The admin whose action triggered this, for the logs only
    adminEmail: Optional[str] = None


@app.post("/ingest-drive-link")
async def ingest_drive_link(body: IngestDriveLinkRequest) -> dict:
    """Indexes a document from a Google Drive link, or an ordinary public webpage, no local
    copy saved.

    Split either side of the response so document size doesn't affect
    how long this takes to answer: a Drive file's metadata is resolved first
    (fast, catches real errors) and a webpage link is only checked to be a
    public https one, then everything else - downloading a webpage,
    chunk/embed/store - happens in the background. A failure there is saved
    as the document's failure reason (see the document's status), not
    returned to the caller."""
    logger.info(
        "Ingest requested for %s by %s",
        _safe_log_value(body.contentId or body.driveLink), _safe_log_value(body.adminEmail),
    )
    if is_web_page_link(body.driveLink):
        # Only the link is checked here. The page itself is downloaded by the index job, like a file, so it counts
        # against the same limit of jobs, and a page that can't be read is saved as that document's failure reason.
        try:
            await run_in_threadpool(require_safe_web_link, body.driveLink)
        except ValueError as error:
            await _record_ingest_rejection(body.contentId, str(error))
            raise HTTPException(status_code=400, detail=str(error)) from error

        title = body.title.strip() if body.title and body.title.strip() else None
        document_id = body.contentId or hashlib.sha256(body.driveLink.encode()).hexdigest()[:16]

        # Claimed now, not once the task actually starts, or a delete queued behind it would go unnoticed
        generation = await _claim_generation(document_id)
        _submit_index_job(
            _run_tracked, _run_in_index_slot, _index_webpage_in_background, document_id, generation,
            title, document_id, body.driveLink, generation,
        )

        return {
            "status": "indexing", "title": title or urlparse(body.driveLink).hostname or body.driveLink,
            "documentId": document_id, "fileType": "webpage",
        }

    lookup_started = time.monotonic()
    try:
        info = await run_in_threadpool(resolve_drive_file, body.driveLink)
        logger.info(
            "Drive lookup for %s took %.1fs", _safe_log_value(body.contentId or body.driveLink),
            time.monotonic() - lookup_started,
        )
    except ValueError as error:
        # Rejected before indexing started, so record it now
        await _record_ingest_rejection(body.contentId, str(error))
        raise HTTPException(status_code=400, detail=str(error)) from error
    except RuntimeError as error:
        logger.exception("Could not read Drive link for indexing")
        message = _drive_failure_message(error)
        await _record_ingest_rejection(body.contentId, message)
        raise HTTPException(status_code=502, detail=message) from error

    title = body.title.strip() if body.title and body.title.strip() else info.drive_title
    document_id = body.contentId if body.contentId else info.file_id

    await run_in_threadpool(_clear_index_error, document_id)
    # Claimed now, not once the background task actually starts - see the note above.
    generation = await _claim_generation(document_id)
    # A large file runs alone, so its memory use is never multiplied by concurrent jobs.
    # A file too large to download whole is read in parts, which holds almost none of it, so it needs no slot to itself.
    runner = (
        _run_in_index_slot_exclusive
        if info.size_bytes is not None
        and info.size_bytes > LARGE_FILE_EXCLUSIVE_THRESHOLD_BYTES
        and not info.holds_little_memory
        else _run_in_index_slot
    )
    _submit_index_job(
        _run_tracked, runner, _index_drive_file_in_background, document_id, generation,
        info, title, document_id, body.driveLink, generation, body.displayLink,
    )

    return {
        "status": "indexing",
        "title": title,
        "documentId": document_id,
        "fileType": "reference" if body.displayLink else info.extension,
    }


@app.get("/documents")
def list_documents_endpoint() -> dict:
    """The id of every indexed document, so the backend can remove chunks whose Pitstop content is gone."""
    try:
        document_ids = list_document_ids()
    except Exception as error:  # noqa: BLE001 - surfaced to the caller as a 500
        logger.exception("Failed to list indexed documents")
        raise HTTPException(status_code=500, detail="Could not list indexed documents.") from error
    return {"documentIds": sorted(document_ids)}


@app.delete(
    "/documents/{document_id}",
    responses={404: {"model": ErrorResponse, "description": "No indexed chunks found for this document id."}},
)
def delete_document_endpoint(
    document_id: str = Path(..., pattern=r"^[0-9]+$"), x_admin_email: Optional[str] = Header(default=None),
) -> dict:
    """Removes a document's chunks. In the same database transaction it claims a new generation, so a
    background index for the same id - on any copy of the service - discards its work instead of
    recreating what was just deleted. A never-indexed id gets a 404."""
    logger.info("Delete requested for document %s by %s", _safe_log_value(document_id), _safe_log_value(x_admin_email))

    try:
        existed = delete_document(document_id)
    except Exception as error:  # noqa: BLE001 - surfaced to the caller as a 500
        logger.exception("Failed to delete document %s", _safe_log_value(document_id))
        raise HTTPException(status_code=500, detail="Error while deleting document.") from error

    if not existed:
        raise HTTPException(status_code=404, detail=f"No indexed chunks found for document {document_id}.")

    _clear_search_cache()
    logger.info("Removed indexed chunks for document %s", _safe_log_value(document_id))
    return {"status": "deleted", "documentId": document_id}


@app.get("/documents/{document_id}/status")
def get_document_status(document_id: str = Path(..., pattern=r"^[0-9]+$")) -> dict:
    """Whether a document has indexed pieces, and why its latest attempt failed, if it did."""
    try:
        indexed = document_exists(document_id)
    except Exception as error:  # noqa: BLE001 - surfaced to the caller as a 500
        logger.exception("Failed to check indexing status for document %s", _safe_log_value(document_id))
        raise HTTPException(status_code=500, detail="Could not check indexing status.") from error

    error_message = _current_index_error(document_id)
    if not indexed and error_message is None and _index_job_interrupted(document_id):
        error_message = INTERRUPTED_INDEX_MESSAGE

    return {"indexed": indexed, "errorMessage": error_message}


SourceCheckResult = Literal["changed", "unchanged", "gone", "unindexable", "unavailable", "unknown"]


class SourceCheckRequest(BaseModel):
    # The link indexing reads - the driveLink /ingest-drive-link was given
    link: str = Field(min_length=1, max_length=2048)
    # When the backend confirmed this document indexed, in Unix seconds - only used before a version is recorded
    indexedAt: Optional[int] = Field(default=None, ge=0)


def _current_source_version(link: str) -> tuple[Optional[str], Optional[float]]:
    """The version of what a link points at now, and when it last changed in Unix seconds, when known.
    WebPageGoneError, FileTrashedError or a DriveServiceError with file_missing when it's gone, ValueError when it can
    no longer be indexed, another DriveServiceError or RuntimeError when that can't be told right now."""
    if is_web_page_link(link):
        page = fetch_web_page_text(link)
        return _web_page_version(page.text), None
    info = resolve_drive_file(link)
    if info.trashed:
        raise FileTrashedError("The file is in the trash.")
    return _drive_source_version(info), _unix_seconds(info.modified_time)


def _is_unchanged(
    document_id: str, link: str, version: str, modified_at: Optional[float], indexed_at: Optional[int]
) -> bool:
    """Whether the file or page still is what was indexed. A document indexed before versions were kept is trusted only
    if its file clearly hadn't changed since then - and its version is recorded, so the next check compares normally."""
    recorded = get_document_source(document_id)
    if recorded is not None:
        return recorded == (link, version)
    if not document_exists(document_id):
        return False
    if (modified_at is not None and indexed_at is not None
            and modified_at < indexed_at - SOURCE_FIRST_CHECK_MARGIN_SECONDS):
        record_document_source_if_absent(document_id, link, version)
        return True
    return False


def _check_document_source(
    document_id: str, link: str, indexed_at: Optional[int]
) -> tuple[SourceCheckResult, Optional[str]]:
    """The check's answer, and for "unindexable" the reason the file can't be indexed now."""
    try:
        version, modified_at = _current_source_version(link)
    except WebPageGoneError:
        logger.info("Source of document %s no longer exists", _safe_log_value(document_id))
        return "gone", None
    except FileTrashedError:
        logger.info("Source of document %s is in the trash", _safe_log_value(document_id))
        return "gone", None
    except UnindexableDriveFile as error:
        if error.trashed:
            logger.info("Source of document %s is in the trash", _safe_log_value(document_id))
            return "gone", None
        # Still there, so only a file that changed since it was indexed is a problem: the indexed text describes an
        # older version of it. One that hasn't changed keeps its text, whatever the rules say today.
        version = _drive_source_version_of(error.modified_time)
        if version is None:
            return "unavailable", None
        if _is_unchanged(document_id, link, version, _unix_seconds(error.modified_time), indexed_at):
            logger.info("Source of document %s can't be indexed now, but hasn't changed", _safe_log_value(document_id))
            return "unavailable", None
        logger.info(
            "Source of document %s changed and can't be indexed any more: %s",
            _safe_log_value(document_id), _safe_log_value(error),
        )
        return "unindexable", str(error)
    except ValueError as error:
        logger.info(
            "Source of document %s can't be indexed any more: %s", _safe_log_value(document_id), _safe_log_value(error)
        )
        return "unavailable", None
    except DriveServiceError as error:
        if error.file_missing:
            logger.info("Source of document %s is gone or no longer shared with Pitstop", _safe_log_value(document_id))
            return "gone", None
        logger.warning(
            "Could not check the source of document %s: %s", _safe_log_value(document_id), _safe_log_value(error)
        )
        return "unknown", None
    except RuntimeError as error:
        logger.warning(
            "Could not check the source of document %s: %s", _safe_log_value(document_id), _safe_log_value(error)
        )
        return "unknown", None
    if version is None:
        return "unknown", None
    return ("unchanged" if _is_unchanged(document_id, link, version, modified_at, indexed_at) else "changed"), None


@app.post("/documents/{document_id}/source-check")
def check_document_source(body: SourceCheckRequest, document_id: str = Path(..., pattern=r"^[0-9]+$")) -> dict:
    """Whether the file or page behind an indexed document has changed since it was indexed: "changed" (index it
    again), "unchanged", "gone" (deleted, in the trash, or no longer shared with Pitstop), "unindexable" (it changed
    and can't be indexed any more - with the reason), "unavailable" (still there and unchanged, but the rules no
    longer allow indexing it) or "unknown" (couldn't tell - check again later)."""
    try:
        result, reason = _check_document_source(document_id, body.link, body.indexedAt)
    except Exception as error:  # noqa: BLE001 - surfaced to the caller as a 500
        logger.exception("Failed to check the source of document %s", _safe_log_value(document_id))
        raise HTTPException(status_code=500, detail="Could not check this document's source.") from error
    if result == "changed":
        logger.info("Source of document %s has changed since it was indexed", _safe_log_value(document_id))
    return {"result": result, "reason": reason} if reason else {"result": result}


@app.get("/search")
def search_endpoint(
    userQuery: str = Query(..., min_length=1),
    limit: int = Query(DEFAULT_SEARCH_RESULT_LIMIT, ge=1, le=50),
    includeAnswer: bool = Query(True),
) -> dict:
    """Tool 1: embeds the query and finds the closest matches by score.
    Tool 2 (generate_answer) then writes an answer, but only runs when
    Tool 1 actually found something to ground it in. includeAnswer=false
    skips Tool 2, so the sources come back without waiting for the model."""
    try:
        results = _find_results(userQuery, limit)
    except Exception as error:  # noqa: BLE001 - surfaced to the caller as a 500
        logger.exception("Search failed")
        raise HTTPException(status_code=500, detail="Error while searching.") from error

    sources = [
        {
            # A "reference" result's text is a stand-in document's own text - never sent to the browser
            "content": "" if r.file_extension == "reference" else r.content,
            "title": r.title,
            "page": r.page,
            "similarityScore": r.similarity_score,
            "documentId": r.document_id,
            "unitLabel": r.unit_label,
            "fileExtension": r.file_extension,
            "source": r.source,
            "driveLink": r.drive_link,
            "nativeLink": r.native_link or "",
        }
        for r in results
    ]

    if not results or not includeAnswer:
        return {"answer": None, "sources": sources}

    try:
        answer = generate_answer(userQuery, results)
        _forget_results(userQuery, limit)
    except Exception:  # noqa: BLE001 - degrade gracefully rather than fail the search
        logger.exception("Answer generation failed - returning sources without a generated answer")
        answer = None

    return {"answer": answer, "sources": sources}


class AnswerRequest(BaseModel):
    # What was searched for - the same words /search was given
    userQuery: str = Field(min_length=1)
    # The only documents the answer may be written from. They come from the backend, which has already checked the
    # caller may see them
    documentIds: list[str] = Field(min_length=1, max_length=50)


@app.post("/answer")
def answer_endpoint(body: AnswerRequest) -> dict:
    """Writes the answer to a search again, from only the documents the backend names. /search writes its answer from
    every match, so the backend drops it when some of them are not for the caller; this gives them one without those."""
    allowed = set(body.documentIds)
    try:
        results = [r for r in _find_results(body.userQuery, DEFAULT_SEARCH_RESULT_LIMIT) if r.document_id in allowed]
    except Exception as error:  # noqa: BLE001 - surfaced to the caller as a 500
        logger.exception("Search for an answer failed")
        raise HTTPException(status_code=500, detail="Error while searching.") from error
    if not results:
        return {"answer": None}

    try:
        answer = generate_answer(body.userQuery, results)
    except Exception as error:  # noqa: BLE001 - surfaced to the caller as a 502
        logger.exception("Writing the answer again failed")
        raise HTTPException(status_code=502, detail="Could not write the answer.") from error
    _forget_results(body.userQuery, DEFAULT_SEARCH_RESULT_LIMIT)
    return {"answer": answer}


class ComposePassage(BaseModel):
    # The document the text comes from
    title: str = Field(min_length=1, max_length=300)
    # Where in it, such as "Slide 7"
    label: str = Field(max_length=100)
    text: str = Field(max_length=4000)


class ComposeRequest(BaseModel):
    intent: Literal["email", "chat", "plain", "explain", "custom"]
    query: str = Field(min_length=1, max_length=300)
    # What the salesperson typed when none of the ready-made kinds fits; required for "custom", ignored otherwise
    purpose: Optional[str] = Field(default=None, max_length=500)
    # The excerpts of every source the search found (it finds 10 at most), best first. They come from the backend,
    # which has already checked the caller may see all of them
    passages: list[ComposePassage] = Field(min_length=1, max_length=10)


@app.post("/compose")
def compose_endpoint(body: ComposeRequest) -> dict:
    """Writes a short email, chat message, plain summary, explanation or something the salesperson describes
    themselves, from the excerpts of all the sources the backend sends. It never reads the index itself."""
    if body.intent == "custom" and not (body.purpose and body.purpose.strip()):
        raise HTTPException(status_code=400, detail="Say what the message is for.")
    try:
        text = compose_message(
            body.intent, body.query, [(p.title, p.label, p.text) for p in body.passages], body.purpose
        )
    except Exception as error:  # noqa: BLE001 - surfaced to the caller as a 502
        logger.exception("Writing a %s failed", body.intent)
        raise HTTPException(status_code=502, detail="Could not write the message.") from error
    # An email starts with its subject line, which the page shows on its own
    subject, text = split_subject(text) if body.intent == "email" else (None, text)
    if body.intent == "email":
        text = strip_frame(text)
    return {"text": text, "subject": subject}


# Writing a section is a model call that takes a while, so only a few run at once; the rest are turned away to try again.
_MAX_JOURNEY_WRITES = 2
_journey_slots = threading.BoundedSemaphore(_MAX_JOURNEY_WRITES)

NOT_INDEXED_MESSAGE = (
    "Nothing from this content is indexed yet. It may still be indexing, or it was never added to Smart Search."
)


def _bounded_block(value):
    """A block sent in must not be huge or nested so deeply that handling it fails: it is measured as the JSON text it is, in characters. Without
    ensure_ascii=False each Sinhala, Tamil or Chinese character would count as 6 (or, outside the basic plane, 12) escape characters."""
    if value is None:
        return value
    try:
        size = len(json.dumps(value, ensure_ascii=False))
    except (TypeError, ValueError, RecursionError) as error:
        raise ValueError("The section is nested too deeply.") from error
    if size > MAX_BLOCK_JSON_CHARS:
        raise ValueError("The section is too large.")
    return value


class JourneySummaryText(BaseModel):
    """A summary the backend kept for a content, and the hash of the text it was made from."""
    contentId: str = Field(pattern=r"^[0-9]{1,18}$")
    sourceHash: str = Field(pattern=r"^[0-9a-f]{64}$")
    text: str = Field(min_length=1, max_length=JOURNEY_LIMIT)


class JourneySectionRequest(BaseModel):
    # What the admin called the section; the model writes to it
    title: str = Field(min_length=1, max_length=120)
    # The Pitstop contents linked to the section. Their text is read from the index, never fetched again
    contentIds: list[str] = Field(min_length=1, max_length=12)
    # The format the admin chose for the section (one of answering.journey.FORMATS)
    format: str = Field(default="text", max_length=20)
    # The author's own instruction: guidance for the model, never a way to change its rules
    prompt: str = Field(default="", max_length=1000)
    # The current draft block, when the author asks for a revision of it
    current: Optional[dict] = None

    @field_validator("current")
    @classmethod
    def _current_is_bounded(cls, value: Optional[dict]) -> Optional[dict]:
        return _bounded_block(value)

    # Summaries of linked contents that are too long, used instead of their full text while that text is the one they were made from
    summaries: list[JourneySummaryText] = Field(default_factory=list, max_length=12)


class JourneyBlockCheck(BaseModel):
    format: str = Field(max_length=20)
    # The block an admin edited by hand
    block: dict

    @field_validator("block")
    @classmethod
    def _block_is_bounded(cls, value: dict) -> dict:
        return _bounded_block(value)

    # How many contents the section was written from: the source numbers in the block point into them
    sourceCount: int = Field(ge=0, le=12)


@app.post("/journey/check-block")
def journey_check_block_endpoint(body: JourneyBlockCheck) -> dict:
    """Checks a block an admin edited by hand with the same rules as what the model writes, and returns it cleaned. No model is called."""
    if body.format not in FORMATS:
        raise HTTPException(status_code=400, detail="That format is not available.")
    try:
        return {"block": check_edited_block(body.block, body.sourceCount, body.format)}
    except JourneyError as error:
        raise HTTPException(status_code=400, detail=str(error)) from error


def _why_not_indexed(document_id: str) -> str:
    """What an admin is told about a linked content that has no text in the index: the reason its indexing failed, the same
    one its status shows, or that it is not there yet."""
    reason = _current_index_error(document_id)
    if reason is None and _index_job_interrupted(document_id):
        reason = INTERRUPTED_INDEX_MESSAGE
    return reason or NOT_INDEXED_MESSAGE


def _read_contents(content_ids: list[str]) -> tuple[list[dict], dict[str, list[str]], dict[str, str], list[dict]]:
    """The linked contents as the model would read them: their size and hash, their pieces and their text. A content with no text is
    reported with the reason, not skipped."""
    try:
        fetched = [(content_id, get_document_passages(content_id)) for content_id in content_ids]
    except Exception as error:  # noqa: BLE001 - surfaced to the caller as a 500
        logger.exception("Reading the linked contents for a journey section failed")
        raise HTTPException(status_code=500, detail="Could not read the linked contents.") from error
    contents: list[dict] = []
    pieces: dict[str, list[str]] = {}
    texts: dict[str, str] = {}
    problems: list[dict] = []
    for content_id, passages in fetched:
        content_pieces = pieces_of(passages) if passages else []
        if not content_pieces:
            problems.append({"contentId": content_id, "message": _why_not_indexed(content_id) if not passages else "No readable text was found in this content."})
            continue
        text = full_text(content_pieces)
        pieces[content_id], texts[content_id] = content_pieces, text
        contents.append({"contentId": content_id, "title": passages[0][0], "chars": len(text), "hash": text_hash(text)})
    return contents, pieces, texts, problems


_CONTENT_ID = re.compile(r"^[0-9]{1,18}$")


def _valid_ids(content_ids: list[str]) -> list[str]:
    ids = list(dict.fromkeys(content_ids))
    if not ids or any(not _CONTENT_ID.fullmatch(content_id) for content_id in ids):
        raise HTTPException(status_code=400, detail="Link contents by their id.")
    return ids


@app.post("/journey/section")
def journey_section_endpoint(body: JourneySectionRequest) -> dict:
    """Writes one section of a Sales Journey, as blocks, from the indexed text of the contents linked to it. Admin only.

    A linked content with no text in the index is not skipped: the answer says which ones and why (the reason their
    indexing failed), right away, and nothing is written until every one of them is readable. Contents that together are too
    long are not trimmed either: the answer is "toolong", and the admin chooses which to summarise."""
    title = " ".join(body.title.split())
    if not title:
        raise HTTPException(status_code=400, detail="Give the section a title.")
    content_ids = _valid_ids(body.contentIds)
    if body.format not in FORMATS:
        raise HTTPException(status_code=400, detail="That format is not available.")

    # The place is taken first: a busy service answers at once, before it reads the contents from the index.
    if not _journey_slots.acquire(blocking=False):
        raise HTTPException(status_code=429, detail="Other sections are being written or summarised. Try again in a minute.")
    try:
        contents, _pieces, texts, problems = _read_contents(content_ids)
        if problems:
            return {"status": "problems", "problems": problems}

        summary_texts = {summary.contentId: summary.text for summary in body.summaries}
        plan = plan_size(contents, {summary.contentId: (summary.sourceHash, len(summary.text)) for summary in body.summaries})
        if not plan["fits"]:
            return {"status": "toolong", "plan": plan}
        ordered = []
        for content in plan["contents"]:
            use_summary = plan["usesSummaries"] and content["state"] == "summarized"
            ordered.append((content["contentId"], content["title"], summary_texts[content["contentId"]] if use_summary else texts[content["contentId"]], use_summary))

        blocks = write_section(title, [(name, text) for _id, name, text, _summarized in ordered], body.format, body.prompt, body.current)
    except HTTPException:
        raise
    except JourneyError as error:
        logger.warning("Writing a journey section failed: %s", error)
        raise HTTPException(status_code=502, detail=str(error)) from error
    except Exception as error:  # noqa: BLE001 - surfaced to the caller as a 502
        logger.exception("Writing a journey section failed")
        raise HTTPException(status_code=502, detail="Could not write the section.") from error
    finally:
        _journey_slots.release()

    return {
        "status": "ok",
        "blocks": blocks,
        "sources": [{"contentId": content_id, "title": name, "truncated": False, "summarized": summarized} for content_id, name, _text, summarized in ordered],
    }


class JourneySummaryMeta(BaseModel):
    """A summary the backend holds for a content: which text it was made from and how long it is."""
    contentId: str = Field(pattern=r"^[0-9]{1,18}$")
    sourceHash: str = Field(pattern=r"^[0-9a-f]{64}$")
    chars: int = Field(ge=0, le=JOURNEY_LIMIT)


class JourneyPlanRequest(BaseModel):
    contentIds: list[str] = Field(min_length=1, max_length=12)
    summaries: list[JourneySummaryMeta] = Field(default_factory=list, max_length=12)
    # The contents the admin chose to summarise; when given, the answer also says what each is to be shortened to
    summarize: Optional[list[str]] = Field(default=None, max_length=12)


@app.post("/journey/plan")
def journey_plan_endpoint(body: JourneyPlanRequest) -> dict:
    """How big the linked contents are together and whether they fit, and, for the contents the admin chose to summarise, what each
    is to be shortened to. Only reads the index: no model is called. Admin only."""
    content_ids = _valid_ids(body.contentIds)
    chosen = _valid_ids(body.summarize) if body.summarize else []
    contents, pieces, _texts, problems = _read_contents(content_ids)
    if problems:
        return {"status": "problems", "problems": problems}
    plan = plan_size(contents, {summary.contentId: (summary.sourceHash, summary.chars) for summary in body.summaries})
    answer = {"status": "ok", **plan}
    if body.summarize is not None:
        result = plan_summarize(plan, chosen)
        if result["feasible"]:
            result["parts"] = {content_id: len(parts_for(pieces[content_id], target)) for content_id, target in result["targets"].items()}
        answer["summarize"] = result
    return answer


class JourneySummaryPartRequest(BaseModel):
    contentId: str = Field(pattern=r"^[0-9]{1,18}$")
    # The hash of the text the plan was made from: the part is only summarised while the content is still that text
    sourceHash: str = Field(pattern=r"^[0-9a-f]{64}$")
    part: int = Field(ge=0, le=500)
    parts: int = Field(ge=1, le=500)
    targetChars: int = Field(ge=1, le=JOURNEY_LIMIT)


@app.post("/journey/summarize-part")
def journey_summarize_part_endpoint(body: JourneySummaryPartRequest) -> dict:
    """Shortens one part of one content to its share of the target. The backend asks part by part, so no call is long. Admin only."""
    # The place is taken first: a busy service answers at once, before it reads and splits the content (up to 2,000,000 characters).
    if not _journey_slots.acquire(blocking=False):
        raise HTTPException(status_code=429, detail="Other sections are being written or summarised. Try again in a minute.")
    try:
        contents, pieces, texts, problems = _read_contents([body.contentId])
        if problems:
            raise HTTPException(status_code=400, detail=problems[0]["message"])
        content = contents[0]
        if content["hash"] != body.sourceHash:
            raise HTTPException(status_code=409, detail="This content changed while it was being summarised. Start again.")
        if content["chars"] > MAX_SUMMARIZE_CHARS or body.targetChars >= content["chars"] or body.targetChars < min_summary_chars(content["chars"]):
            raise HTTPException(status_code=400, detail="This content can't be summarised to that size.")
        parts = parts_for(pieces[body.contentId], body.targetChars)
        if len(parts) != body.parts or body.part >= len(parts):
            raise HTTPException(status_code=409, detail="This content changed while it was being summarised. Start again.")
        target = part_targets(parts, body.targetChars)[body.part]
        summary = summarize_part(parts[body.part], content["title"], body.part, len(parts), target)
    except HTTPException:
        raise
    except JourneyError as error:
        logger.warning("Summarising a part failed: %s", error)
        raise HTTPException(status_code=502, detail=str(error)) from error
    except Exception as error:  # noqa: BLE001 - surfaced to the caller as a 502
        logger.exception("Summarising a part failed")
        raise HTTPException(status_code=502, detail="Could not summarise this part.") from error
    finally:
        _journey_slots.release()
    return {"part": body.part, "parts": len(parts), "text": summary}
