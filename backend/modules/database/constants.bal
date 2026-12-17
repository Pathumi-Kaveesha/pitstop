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

public final string ROUTE_CONTENT_TYPE = "route_content";

const DEFAULT_CONTENTS_LIMIT = 50;
const DEFAULT_CONTENTS_OFFSET = 0;
const DEFAULT_TRENDING_CONTENTS_LIMIT = 6;
const DEFAULT_TRENDING_CONTENTS_OFFSET = 0;

const VERIFY_AFTER_DAYS = 30;

// Most content ids asked about in one hidden-state query, so a long list never reaches the database's cap on bound values
const int HIDDEN_LOOKUP_CHUNK_SIZE = 1000;

const int MAX_INDEX_ERROR_LENGTH = 500;
const string INDEX_ERROR_TOO_LONG = "Indexing failed. Please check the file and try again.";

// Timezone offset constants (in minutes)
public const int DEFAULT_TZ_OFFSET_MINUTES = 330;
public const int MIN_TZ_OFFSET_MINUTES = -840;
public const int MAX_TZ_OFFSET_MINUTES = 840;

// A visit ends after this many seconds without any activity (30 minutes)
const int VISIT_GAP_SECONDS = 1800;

// Production launch date cutoff in analytics feature (August 21, 2026)
public const string PROD_LAUNCH_DATE_STR = "2026-08-21";

// Where Flight Deck's Home, and a Flight Deck page (its path follows, with "/" written as "%2F"), are addressed in the One App.
// The time spent on them is saved under those addresses, so a page filter must recognise them as well as the page's own path.
const string FLIGHT_DECK_HOME_ADDRESS = "/sales/flight-deck";
const string FLIGHT_DECK_PAGE_ADDRESS_PREFIX = "/sales/flight-deck/library/page?path=";

// Sales Journey limits
public const int JOURNEY_MAX_SECTIONS_PER_STAGE = 20;
public const int JOURNEY_MAX_LINKED_CONTENTS = 12;
public const int JOURNEY_MAX_TITLE_LENGTH = 120;
public const int JOURNEY_MAX_PROMPT_LENGTH = 1000;

// A "contents only" section: how many contents, and how long the title and address of a link may be.
public const int JOURNEY_MAX_MEDIA_ITEMS = 12;
public const int JOURNEY_MAX_MEDIA_TITLE_LENGTH = 200;
public const int JOURNEY_MAX_MEDIA_LINK_LENGTH = 2000;
// A writing that has not finished by then is shown as failed: the backend may have restarted while it ran.
public const int JOURNEY_GENERATION_STALE_MINUTES = 6;

// Summarising is taken as interrupted when it has made no progress for this long. One part is asked for within 200 seconds and waiting
// for a free place takes at most a minute more, so a longer silence means the work is gone. Contents waiting for their turn are kept
// alive by the progress of the one before them.
public const int JOURNEY_SUMMARY_STALE_MINUTES = 8;
// The most a section's blocks or sources may take when stored, in characters
public const int JOURNEY_MAX_STORED_LENGTH = 500 * 1024;
