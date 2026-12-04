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
