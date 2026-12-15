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

import pitstop.constants;
import pitstop.entity;
import pitstop.types;

import ballerina/cache;
import ballerina/lang.regexp;
import ballerina/log;
import ballerina/url;
import ballerina/time;

final cache:Cache emailValidationCache = new ({
    capacity: 500,
    defaultMaxAge: 1800.0,
    cleanupInterval: 86400.0
});

# Checks an analytics event sent by the browser and tidies it before it is saved.
# The event type is changed to upper case, and a time spent above one day is lowered to one day.
#
# + event - Analytics event from the browser
# + return - The reason the event is refused, or () when it can be saved
isolated function validateAnalyticsEvent(types:AnalyticsEvent event) returns string? {
    string eventType = event.eventType.trim().toUpperAscii();
    if ANALYTICS_EVENT_TYPES.indexOf(eventType) is () {
        return "Unknown event type";
    }
    event.eventType = eventType;

    string? sessionId = event.sessionId;
    if sessionId is string && sessionId.length() > MAX_ANALYTICS_SESSION_ID_LENGTH {
        return "Session id is too long";
    }

    json metadata = event.metadata;
    if metadata.toJsonString().length() > MAX_ANALYTICS_METADATA_LENGTH {
        return "Event details are too large";
    }

    if eventType == "SESSION_TIME" {
        if metadata !is map<json> {
            return "Time spent details are missing";
        }
        json duration = metadata["durationSeconds"];
        decimal seconds;
        if duration is int {
            seconds = <decimal>duration;
        } else if duration is float {
            seconds = <decimal>duration;
        } else if duration is decimal {
            seconds = duration;
        } else {
            return "Time spent must be a number";
        }
        if seconds < 0d {
            return "Time spent cannot be negative";
        }
        if seconds > <decimal>MAX_SESSION_TIME_SECONDS {
            metadata["durationSeconds"] = MAX_SESSION_TIME_SECONDS;
        }
    }
    return ();
}

# Cuts a text down to the given length so it fits its database column.
#
# + value - Text to shorten
# + maxLength - Longest allowed length
# + return - The text, shortened when it was too long
isolated function truncateText(string value, int maxLength) returns string =>
    value.length() > maxLength ? value.substring(0, maxLength) : value;

# Replace hyphens with spaces, trim the string, and make it lowercase..
#
# + input - string to replace with hyphens
# + return - updated string 
isolated function replaceSpacesWithHyphens(string input) returns string =>
    re `\s+(?:-\s+)*`.replaceAll(input.trim().toLowerAscii(), "-");

# Replace the {{appName}} placeholder in the email template with the actual app name.
#
# + template - email template containing the {{appName}} placeholder
# + appName - actual application name to replace the placeholder with
# + return - email template with the {{appName}} placeholder replaced by the actual app name
isolated function renderAppName(string template, string appName) returns string =>
    re `\{\{appName\}\}`.replaceAll(template, appName);

# Creating a route tree from a flat list.
#
# + allRoutes - Flat list of routes
# + return - Root routes with nested children
public isolated function buildRouteTree(types:Route[] allRoutes) returns types:RouteResponse[] {
    map<types:RouteResponse> routeMap =
        map from types:Route route in allRoutes
    let string key = route.routeId.toString()
    let types:RouteResponse value = {
        routeId: route.routeId,
        path: route.path,
        menuItem: route.menuItem,
        routeOrder: route.routeOrder,
        children: [],
        isRouteVisible: route.isRouteVisible,
        thumbnail: route.thumbnail
    }
    select [key, value];

    types:RouteResponse[] rootNodes = [];

    foreach types:Route route in allRoutes {
        string parentKey = route.parentId.toString();
        string childKey = route.routeId.toString();

        if route.parentId == 1 && routeMap.hasKey(childKey) {
            rootNodes.push(<types:RouteResponse>routeMap.get(childKey));
        } else if routeMap.hasKey(parentKey) && routeMap.hasKey(childKey) {
            types:RouteResponse parentRoute = routeMap.get(parentKey);
            types:RouteResponse childRoute = routeMap.get(childKey);
            parentRoute.children.push(childRoute);
        }
    }

    return rootNodes;
}

# Validate mentioned email against employee directory using Ballerina cache.
#
# + email - Email to validate
# + return - true if employee exists, false if not found, error on unexpected failure
public function validateMentionedEmailExists(string email) returns boolean|error {
    if emailValidationCache.hasKey(email) {
        boolean|error cachedValue = emailValidationCache.get(email).ensureType();
        if cachedValue is boolean {
            return cachedValue;
        }
        log:printWarn("Error occurred while reading the cache", cachedValue);
    }

    entity:Employee? employee = check entity:getEmployee(email);
    boolean exists = employee != ();

    error? cacheErr = emailValidationCache.put(email, exists, 1800.0);

    if cacheErr is error {
        log:printWarn("Error occurred while updating the cache", cacheErr);
    }
    return exists;
}


# Whether a text is empty or no longer than a limit.
#
# + text - The text, when there is one
# + max - The longest it may be
# + return - True when it is fine
isolated function textFits(string? text, int max) returns boolean => text is () || text.length() <= max;

# Whether a page path is one a layout may point to: a plain path from the root, with no spaces, query or fragment.
#
# + path - The path
# + return - True when it is a plain page path
isolated function isPagePath(string path) returns boolean {
    if !path.startsWith("/") || path.startsWith("//") || path.length() > MAX_HOME_PATH_LENGTH {
        return false;
    }
    foreach string:Char c in path {
        if c == "\\" || c == "?" || c == "#" || c == " " || c == "\t" || c == "\n" || c == "\r" {
            return false;
        }
    }
    return true;
}

# Whether a text is a real calendar day written as YYYY-MM-DD.
#
# + day - The text
# + return - True when it is a valid date
isolated function isCalendarDay(string day) returns boolean {
    if day.length() != 10 || day[4] != "-" || day[7] != "-" {
        return false;
    }
    string[] parts = [day.substring(0, 4), day.substring(5, 7), day.substring(8, 10)];
    foreach string part in parts {
        // int:fromString also accepts a leading sign, which is not a day written YYYY-MM-DD.
        foreach string:Char c in part {
            if c < "0" || c > "9" {
                return false;
            }
        }
    }
    int|error year = int:fromString(parts[0]);
    int|error month = int:fromString(parts[1]);
    int|error dayOfMonth = int:fromString(parts[2]);
    if year is error || month is error || dayOfMonth is error {
        return false;
    }
    return time:dateValidate({year, month, day: dayOfMonth}) is ();
}

# Check a Home layout before it is published.
#
# + layout - The layout an admin sent
# + return - What is wrong with it, or nil when it can be saved
public isolated function validateHomeLayout(types:HomeLayout layout) returns string? {
    if layout.'version != HOME_LAYOUT_VERSION {
        return "This layout format isn't supported.";
    }
    string[] seenSections = [];
    foreach types:HomeLayoutSection section in layout.sections {
        if HOME_SECTION_IDS.indexOf(section.id) is () || seenSections.indexOf(section.id) !is () {
            return "A Home section is unknown or listed twice.";
        }
        seenSections.push(section.id);
    }
    if layout.quick.extra.length() > MAX_HOME_QUICK_EXTRA {
        return "At most four quick links can be added.";
    }
    string[] seenPaths = [];
    foreach string path in layout.quick.extra {
        if !isPagePath(path) || seenPaths.indexOf(path.toLowerAscii()) !is () {
            return "A quick link isn't a page, or is listed twice.";
        }
        seenPaths.push(path.toLowerAscii());
    }
    if layout.today.length() > MAX_HOME_CARDS {
        return string `Today's briefing can have at most ${MAX_HOME_CARDS} cards.`;
    }
    string[] seenCards = [];
    foreach types:HomeLayoutCard card in layout.today {
        if card.id.trim() == "" || card.id.length() > MAX_HOME_CARD_ID_LENGTH || seenCards.indexOf(card.id.trim().toLowerAscii()) !is () {
            return "A card has no id, or two cards share one.";
        }
        seenCards.push(card.id.trim().toLowerAscii());
        if HOME_CARD_TYPES.indexOf(card.'type) is () || HOME_CARD_SIZES.indexOf(card.size) is () {
            return "A card has an unknown type or size.";
        }
        if !textFits(card.eyebrow, MAX_HOME_CARD_EYEBROW_LENGTH) || !textFits(card.title, MAX_HOME_CARD_TITLE_LENGTH) || !textFits(card.text, MAX_HOME_CARD_TEXT_LENGTH) || !textFits(card.linkLabel, MAX_HOME_CARD_LINK_LABEL_LENGTH) {
            return "A card's text is too long.";
        }
        string? pagePath = card.pagePath;
        if pagePath is string && !isPagePath(pagePath) {
            return "A card points at something that isn't a page.";
        }
        if card.'type == "featured" && pagePath is () {
            return "A page card needs a page to open.";
        }
        if card.'type == "material" && card.material is () {
            return "A material card needs a material to open.";
        }
        string? scene = card.scene;
        if scene is string && constants:PICTURE_SCENES.indexOf(scene) is () {
            return "A card has an unknown picture.";
        }
        string? showFrom = card.showFrom;
        string? showUntil = card.showUntil;
        if (showFrom is string && !isCalendarDay(showFrom)) || (showUntil is string && !isCalendarDay(showUntil)) {
            return "A card's dates must be real days, written like 2026-11-30.";
        }
        // Dates written YYYY-MM-DD sort in date order, so comparing the text compares the days.
        if showFrom is string && showUntil is string && showUntil < showFrom {
            return "A card can't stop showing before it starts.";
        }
        types:HomeLayoutMaterial? material = card.material;
        if material is types:HomeLayoutMaterial {
            if material.link.length() > MAX_HOME_MATERIAL_LINK_LENGTH || !material.link.startsWith("https://") || material.title.length() > MAX_HOME_MATERIAL_TITLE_LENGTH || material.'type.length() > MAX_HOME_MATERIAL_TYPE_LENGTH {
                return "A card's material is not valid.";
            }
        }
    }
    return validateHomeBanner(layout.banner);
}

// What a banner's words may not hold besides what hasControlCharacters and MEDIA_DIRECTION_TEXT already catch: the other control
// characters (U+0080 to U+009F, such as the next-line mark), the line and paragraph separators, and the left-to-right, right-to-left
// and Arabic letter marks, which the app also removes.
final regexp:RegExp BANNER_HIDDEN_TEXT = re `[\u{80}-\u{9F}\u{2028}\u{2029}\u{200E}\u{200F}\u{61C}]`;

# Checks the banner above the hero text of Home: its words, and that it opens exactly one thing, which is valid.
#
# + banner - The banner, if there is one
# + return - Why it can't be used, or nil
isolated function validateHomeBanner(types:HomeLayoutBanner? banner) returns string? {
    if banner is () {
        return ();
    }
    if banner.text.trim() == "" || banner.text.length() > MAX_HOME_BANNER_TEXT_LENGTH {
        return string `The banner needs a message of up to ${MAX_HOME_BANNER_TEXT_LENGTH} characters.`;
    }
    if !textFits(banner.tag, MAX_HOME_BANNER_TAG_LENGTH) || !textFits(banner.linkLabel, MAX_HOME_CARD_LINK_LABEL_LENGTH) {
        return "The banner's label or link words are too long.";
    }
    // One line of plain words: no line break or other control character, and no character that flips the reading direction.
    foreach string? words in [banner.text, banner.tag, banner.linkLabel] {
        if words is string && (hasControlCharacters(words) || MEDIA_DIRECTION_TEXT.find(words) !is () || BANNER_HIDDEN_TEXT.find(words) !is ()) {
            return "The banner's words can't hold a line break or a hidden character.";
        }
    }
    match banner.kind {
        "page" => {
            string? pagePath = banner.pagePath;
            if pagePath is () || !isPagePath(pagePath) {
                return "The banner needs a page to open.";
            }
        }
        "material" => {
            types:HomeLayoutMaterial? material = banner.material;
            if material is () || material.link.length() > MAX_HOME_MATERIAL_LINK_LENGTH || !material.link.startsWith("https://")
                    || material.title.length() > MAX_HOME_MATERIAL_TITLE_LENGTH || material.'type.length() > MAX_HOME_MATERIAL_TYPE_LENGTH {
                return "The banner needs a content to open.";
            }
        }
        "external" => {
            string? url = banner.url;
            if url is () || url.length() > MAX_HOME_BANNER_URL_LENGTH || !isKeepableAddress(url) {
                return "The banner needs a web address that starts with https://.";
            }
        }
        _ => {
            return "The banner has an unknown kind of link.";
        }
    }
    return ();
}

# The link to one content in the notification emails: this app's page, or the content's page in Flight Deck when the One App's address is set.
#
# + baseUrl - This app's own address
# + oneAppUrl - The One App's address, or empty
# + routePath - The page the content is on, such as /products
# + sectionId - The section it is in
# + contentId - The content
# + return - The address to put in the email
isolated function contentLink(string baseUrl, string oneAppUrl, string routePath, int sectionId, int contentId) returns string {
    string trimmed = oneAppUrl.trim();
    if trimmed == "" {
        return string `${baseUrl}${routePath}?sectionId=${sectionId}&contentId=${contentId}`;
    }
    string base = trimmed;
    while base.endsWith("/") {
        base = base.substring(0, base.length() - 1);
    }
    string|error encoded = url:encode(routePath, "UTF-8");
    if encoded is error {
        // A path that can't be written into an address can't be linked to in the new app: this app's own link still works.
        return string `${baseUrl}${routePath}?sectionId=${sectionId}&contentId=${contentId}`;
    }
    return string `${base}/sales/flight-deck/library/page?path=${encoded}&sectionId=${sectionId}&contentId=${contentId}`;
}
