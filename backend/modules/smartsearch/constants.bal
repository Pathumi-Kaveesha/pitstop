// Copyright (c) 2026 WSO2 LLC. (https://www.wso2.com).
//
// WSO2 LLC. licenses this file to you under the Apache License,
// Version 2.0 (the "License"); you may not use this file except
// in compliance with the License.
// You may obtain a copy of the License at
//
// http://www.apache.org/licenses/LICENSE-2.0
//
// Unless required by applicable law or agreed to in writing,
// software distributed under the License is distributed on an
// "AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF ANY
// KIND, either express or implied.  See the License for the
// specific language governing permissions and limitations
// under the License.

// The user's login token, forwarded so the Smart Search service can check it too. Not x-jwt-assertion: Choreo's gateway sets that one itself.
const string USER_JWT_HEADER = "x-user-jwt";

const int SEARCH_WINDOW_SECONDS = 60;
// One search on the page makes two calls (sources, then the answer), so this allows about 20 searches a minute.
const int MAX_SEARCHES_PER_MINUTE = 40;
const int MAX_TRACKED_SEARCH_USERS = 1000;
const int INGEST_WINDOW_SECONDS = 60;
const int MAX_INGESTS_PER_USER = 20;

const int RETRY_WINDOW_SECONDS = 60;
const int MAX_RETRIES_PER_CONTENT = 2;
const int MAX_RETRIES_PER_USER = 20;
const int MAX_TRACKED_RETRIES = 1000;

const int RECHECK_WINDOW_HOURS = 24;

// Matches MAX_INGESTS_PER_USER - a full batch shouldn't be able to exceed the admin's own save limit in one click.
const int MAX_BACKFILL_BATCH_SIZE = 20;

// Caps one search from turning into an unbounded scan of an already-mostly-indexed corpus.
const int MAX_BACKFILL_SCAN_PAGES = 10;

// Caps the serial Smart Search status checks allowed in one backfill scan.
const int MAX_BACKFILL_STATUS_CHECKS = 100;

// Safety net - bounds how long a crashed/stuck job can block a content item from being retried.
const int BACKFILL_RESERVATION_TTL_SECONDS = 30 * 60;

const decimal RECONCILE_INTERVAL_SECONDS = 6 * 60 * 60;

// How often reserved (in-flight) content gets actively re-checked, so a finished item is
// recognized promptly instead of sitting reserved until its TTL expires.
const decimal RESERVATION_RECONCILE_INTERVAL_SECONDS = 60;

// How long after a single retry or edit to confirm its indexing outcome - long enough for a typical job to finish.
const decimal INDEX_CONFIRMATION_DELAY_SECONDS = 65;

// How often each indexed item is checked for changes to its file or page, in days (the sourceRecheckDays setting).
const int DEFAULT_SOURCE_RECHECK_DAYS = 7;

const int MAX_SOURCE_RECHECK_DAYS = 365;

// How often the backend looks for items that are due a check, in minutes (the sourceCheckIntervalMinutes setting): once a day.
const int DEFAULT_SOURCE_CHECK_INTERVAL_MINUTES = 24 * 60;

const int MAX_SOURCE_CHECK_INTERVAL_MINUTES = 24 * 60;

// A check that couldn't tell is tried again after this long, rather than a full period later.
const int SOURCE_CHECK_RETRY_HOURS = 24;

// An item counts as due this long before its period ends, so a once-a-day run, which comes a little earlier or later each
// day, doesn't miss it by minutes and leave it waiting a whole extra day.
const int SOURCE_DUE_SLACK_HOURS = 2;

// Bounds one run's checks, and how many changed items it sends for indexing, so a week of many edits never floods the
// search service. 300 a day covers about 2,000 items a week.
const int MAX_SOURCE_CHECKS_PER_RUN = 300;

const int MAX_SOURCE_REFRESHES_PER_RUN = 50;

// A brake for when many items look gone at once (most likely a settings problem, not deleted files): at most this many
// are removed from search in one run, and the rest go first in the next run.
const int MAX_SOURCE_REMOVALS_PER_RUN = 10;

// To tell a deleted file from a broken Drive connection, other indexed Drive files are read: at most this many are tried,
// picked from this many indexed items.
const int MAX_DRIVE_CANARIES = 3;

const int DRIVE_CANARY_POOL = 20;

// Shown in the failed list for content removed from search because its file or page is gone.
const string GONE_FILE_REASON = "Pitstop can't open this file any more, so it was removed from Smart Search. "
    + "If it still exists, share it with Pitstop and retry.";

const string GONE_PAGE_REASON = "This page no longer exists, so it was removed from Smart Search. "
    + "If it has moved, update the link.";

// What the web page reader says when it could not open a page, in its exact words. They are written by the search service:
// smart-search-service/sources/web_page.py and, for "Could not read that page.", main.py. If the wording changes there it
// must change here too, or the admin is shown the plain reason instead.
// The address is an internal one, so trying again changes nothing.
final readonly & string[] WEB_PAGE_BLOCKED_REASONS = [
    "This link can't be indexed."
];

// The page could not be fetched (private, needs a login, or a network failure or timeout, which can be passing).
final readonly & string[] WEB_PAGE_UNREADABLE_REASONS = [
    "Could not read that page.",
    "This page took too long to download."
];

// What an admin sees instead: what went wrong, and what to do about it.
const string WEB_PAGE_NO_ACCESS_REASON = "Pitstop doesn't have access to read this website (it may be private, "
    + "internal or need a login). Add a transcript link - a Google Doc with the page's text - to this content and "
    + "save it.";

// The same, for a failure that can be passing: the reader can also fail while it is busy.
const string WEB_PAGE_NO_ACCESS_RETRY_REASON = WEB_PAGE_NO_ACCESS_REASON
    + " If the website should be readable, try Retry first: the reader can also fail while it is busy.";

// What an admin sees when a Google Drive link is saved as a web page (Generic): web pages are read as web pages,
// which Drive refuses. What to change depends on the file, which the link only sometimes shows.
const string GENERIC_DOC_LINK_REASON = "This is a Google Doc link, but this content is set to a web page (Generic). "
    + "Change its kind to Google Doc to index it.";
const string GENERIC_SLIDES_LINK_REASON = "This is a Google Slides link. Add it as Google Slides content, "
    + "not as a link, to index it.";
const string GENERIC_SHEET_LINK_REASON = "This is a Google Sheet link. Add it as Google Sheet content, "
    + "not as a link, to index it.";
const string GENERIC_DRIVE_FILE_LINK_REASON = "This is a Google Drive link, but this content is set to a web page "
    + "(Generic). Change its kind to match the file: Google Doc or PDF for a document, or Video for a video "
    + "(a video also needs a transcript link).";

// The wording used before, still saved on content that failed then. It named Google Doc for every Drive link.
const string OLD_GENERIC_DRIVE_LINK_REASON = "This looks like a Google Drive link, but this content is set to "
    + "\"Generic\" - change its subtype to Google Doc to index it.";

// Added after the reason a changed file can't be indexed any more.
const string CHANGED_UNINDEXABLE_SUFFIX = " It changed after it was indexed, so it was removed from Smart Search.";

// Shown in the search service's logs as who asked for a refresh.
const string SOURCE_REFRESH_REQUESTER = "scheduled change check";

// What the search service answers when asked whether the file or page behind an indexed item has changed.
const string SOURCE_CHANGED = "changed";

const string SOURCE_UNCHANGED = "unchanged";

const string SOURCE_GONE = "gone";

const string SOURCE_UNINDEXABLE = "unindexable";

const string SOURCE_UNAVAILABLE = "unavailable";

// How often the backend looks for indexed chunks whose Pitstop content no longer exists.
const decimal ORPHAN_SWEEP_INTERVAL_SECONDS = 24 * 60 * 60;

// A sweep removes nothing if more than this share of the index looks orphaned - that means the wrong database, not leftovers.
const float MAX_ORPHAN_SHARE = 0.5;

// Bounds how much one sweep removes.
const int MAX_ORPHANS_PER_SWEEP = 200;

// A delete sent to the search service is tried this many times in all, so a brief outage doesn't leave chunks behind.
const int DELETE_INDEX_MAX_ATTEMPTS = 3;

const decimal DELETE_INDEX_RETRY_DELAY_SECONDS = 5;

// Pace between automatic batches in a one-click "index everything" run - roughly one ingest window.
const decimal BULK_INDEX_BATCH_INTERVAL_SECONDS = 65;

// Safety net - bounds how many batches one "index everything" run can submit before giving up.
const int MAX_BULK_INDEX_ITERATIONS = 500;

// A bulk run keeps at most this many items being indexed at once. The search service works on three at a time, so a few
// more waiting is plenty - a longer queue only slows the service down for everyone else.
const int MAX_BULK_IN_FLIGHT = 6;

const decimal BULK_IN_FLIGHT_CHECK_SECONDS = 15;

// A run with a limit above this counts everything matching it as queued, rather than looking up exactly which items.
const int MAX_QUEUED_LOOKUP = 2000;

// How many times a run checks for room before giving up on a service that never catches up - about an hour.
const int MAX_BULK_ROOM_CHECKS = 240;

// Stops a run that keeps scanning without ever finding anything to submit.
const int MAX_EMPTY_INCOMPLETE_SCANS = 3;

const int MAX_STATUS_LIST_COUNT = 100;

// The longest question a search or a written message accepts - the same limit the Library's search box has.
const int MAX_QUERY_LENGTH = 300;

// A written message is made from every result the search found, and a search finds at most 10 excerpts, so this many of
// each is as much as there can be - and the most the Smart Search service accepts.
const int MAX_COMPOSE_DOCUMENTS = 10;

const int MAX_COMPOSE_PASSAGES = 10;

const int MAX_COMPOSE_PASSAGE_LENGTH = 1500;

// The Smart Search service rejects a longer title.
const int MAX_COMPOSE_TITLE_LENGTH = 300;

// The longest "what do you need it for" a user may type.
const int MAX_COMPOSE_PURPOSE_LENGTH = 500;

// How long a message may take to write before the backend gives up on it, so nobody waits on a slow service for minutes.
const decimal COMPOSE_TIMEOUT_SECONDS = 120;

// How long the search before writing may take; with the time above, a place is held at most 135 s.
const decimal COMPOSE_SEARCH_TIMEOUT_SECONDS = 15;

// How many messages may be being written at once. More than that is turned away with "too many", which keeps the
// Smart Search service free for searches and answers.
const int MAX_COMPOSE_IN_FLIGHT = 8;

// The longest subject line an email is given.
const int MAX_COMPOSE_SUBJECT_LENGTH = 120;

// How many answers may be being written again at once (see answerFromAllowedSources). Past that, the answer is left out,
// as it was before, so the Smart Search service stays free for searches. It uses the same 120 s limit as a message.
const int MAX_ANSWER_REWRITES_IN_FLIGHT = 8;

// How long writing a journey section may take before the backend gives up. The Smart Search service reads the linked contents and
// asks the model, which can take a minute or more, so this is longer than for a message.
const decimal JOURNEY_TIMEOUT_SECONDS = 200;

// How many journey sections may be being written at once. The Smart Search service takes the same number.
const int MAX_JOURNEY_WRITES_IN_FLIGHT = 2;

// The most of the Smart Search service's own explanation that is passed on when it can't write a section.
const int MAX_JOURNEY_MESSAGE_LENGTH = 300;

// The most items confirmed in one sync, each by its own call, so a first run over a large backlog stays short
const int MAX_INDEX_MARKS_PER_SYNC = 100;

// How long a sync result is reused, so refreshing the status list never calls the search service every time
const int INDEX_MARK_SYNC_INTERVAL_SECONDS = 30;

// How long one status check of the background marker sync may take before it gives up
const decimal STATUS_CHECK_TIMEOUT_SECONDS = 15;
