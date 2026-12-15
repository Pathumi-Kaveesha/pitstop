// Copyright (c) // Copyright (c) 2026 WSO2 LLC. (https://www.wso2.com).
//
// This software is the property of WSO2 LLC. and its suppliers, if any.
// Dissemination of any information or reproduction of any material contained
// herein in any form is strictly forbidden, unless permitted by WSO2 expressly.
// You may not alter or remove any copyright or other notice from copies of this content.

public const ROOT_PATH = "/";

const PINNED_CONTENT_SECTION_ID = -2;
const SUGGESTED_CONTENT_SECTION_ID = -3;
const RECENT_CONTENT_SECTION_ID = -1;

const MAX_RECENTLY_VIEWED_LIMIT = 20;
const MAX_MUST_READS_LIMIT = 200;

const MAX_ADMIN_CONTENTS_LIMIT = 50;

const MY_BOARD_TITLE = "My Board";
// Empty string to stop rendering the title from the backend
const SUGGESTED_FOR_YOU_TITLE = "";
const RECENT_CONTENTS_TITLE = "What's New";

const PINNED_CONTENT_ORDER = -1;
const SUGGESTED_CONTENT_ORDER = -2;
const RECENT_CONTENT_ORDER = 0;

const PINNED_CONTENT_SECTION_TYPE = "pinned_content";
const SUGGESTED_CONTENT_SECTION_TYPE = "suggested_content";
const RECENT_CONTENT_SECTION_TYPE = "recent_content";

const DEFAULT_CONTENTS_LIMIT = 50;
const DEFAULT_CONTENTS_OFFSET = 0;

// Analytics events sent by the browser
final string[] & readonly ANALYTICS_EVENT_TYPES = ["VIEW", "SEARCH", "COMPLETION", "SESSION_TIME", "ENGAGEMENT"];
const MAX_ANALYTICS_METADATA_LENGTH = 10000;
const MAX_ANALYTICS_SESSION_ID_LENGTH = 100;
const MAX_ANALYTICS_USER_NAME_LENGTH = 255;
const MAX_ANALYTICS_DEPARTMENT_LENGTH = 100;
const MAX_ANALYTICS_REGION_LENGTH = 100;
// A single page visit can never be longer than a day
const MAX_SESSION_TIME_SECONDS = 86400;

const HOME_LAYOUT_VERSION = 1;
final string[] & readonly HOME_SECTION_IDS = ["quick", "today", "feed", "spotlight"];
final string[] & readonly HOME_CARD_TYPES = ["featured", "material", "recent", "mustReads", "journey"];
final string[] & readonly HOME_CARD_SIZES = ["small", "wide", "tall"];
const int MAX_HOME_CARDS = 20;
const int MAX_HOME_QUICK_EXTRA = 4;
const int MAX_HOME_PATH_LENGTH = 300;
const int MAX_HOME_CARD_ID_LENGTH = 64;
const int MAX_HOME_CARD_EYEBROW_LENGTH = 40;
const int MAX_HOME_CARD_TITLE_LENGTH = 120;
const int MAX_HOME_CARD_TEXT_LENGTH = 300;
const int MAX_HOME_CARD_LINK_LABEL_LENGTH = 40;
const int MAX_HOME_BANNER_TAG_LENGTH = 16;
const int MAX_HOME_BANNER_TEXT_LENGTH = 160;
const int MAX_HOME_BANNER_URL_LENGTH = 500;
const int MAX_HOME_MATERIAL_LINK_LENGTH = 300;
const int MAX_HOME_MATERIAL_TITLE_LENGTH = 300;
const int MAX_HOME_MATERIAL_TYPE_LENGTH = 30;

const int MAX_ADMIN_SEARCH_LENGTH = 100;
const int MAX_ADMIN_AREA_LENGTH = 100;

// Summarising a content for a journey section, part by part: how many times a part is tried when no place for writing is free, and how long
// to wait between tries. Twelve tries five seconds apart is a minute in all.
const int JOURNEY_PART_TRIES = 12;
const decimal JOURNEY_PART_WAIT_SECONDS = 5;
