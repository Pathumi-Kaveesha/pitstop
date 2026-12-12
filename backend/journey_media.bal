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


import pitstop.database;
import pitstop.types;

import ballerina/lang.regexp;

// A "contents only" section shows contents the admin chose, large, instead of AI text: Library contents (by id) and links that exist
// only in that section. This file checks what an admin sends and builds the block that is stored.

// An address that may be framed or opened: https, a plain host (no user name or password), an optional port, then an optional path, query or
// fragment (which may follow the host at once: "https://example.com?q=1"), no spaces or markup.
final regexp:RegExp MEDIA_LINK = re `^https://[A-Za-z0-9]([A-Za-z0-9.\-]*[A-Za-z0-9])?(:[0-9]{1,5})?([/?#][^\s<>"'\\]*)?$`;

// Characters that change the order text is read in: embedding, override and isolate controls.
final regexp:RegExp MEDIA_DIRECTION_TEXT = re `[\u{202A}-\u{202E}\u{2066}-\u{2069}]`;

# The digits of a port written right after the host.
final regexp:RegExp MEDIA_PORT = re `^https://[^/?#:]+:([0-9]{1,5})`;

# Whether an address has no port, or one a browser can use: 1 to 65535. The pattern allows five digits, which can be up to 99999.
#
# + address - An address that matched MEDIA_LINK
# + return - True when it has no port or a usable one
isolated function hasUsablePort(string address) returns boolean {
    regexp:Groups? parts = MEDIA_PORT.findGroups(address);
    if parts is () {
        return true;
    }
    regexp:Span? digits = parts[1];
    if digits is () {
        return true;
    }
    int|error port = int:fromString(digits.substring());
    return port is int && port >= 1 && port <= 65535;
}

# Whether an address (or a picture address) is one that may be kept: https, a plain host, a usable port, and no control or direction-changing character.
#
# + address - What the admin gave
# + return - True when it may be kept
isolated function isKeepableAddress(string address) returns boolean {
    return address.length() <= database:JOURNEY_MAX_MEDIA_LINK_LENGTH && MEDIA_LINK.isFullMatch(address) && hasUsablePort(address)
        && MEDIA_CONTROL_TEXT.find(address) is () && MEDIA_DIRECTION_TEXT.find(address) is ();
}

// A cover picture: one from the library ("scene:" and a lowercase name; the app uses its default for a name it does not know), or an address.
final regexp:RegExp MEDIA_SCENE = re `^scene:[a-z]{1,20}$`;

final regexp:RegExp MEDIA_CONTROL_TEXT = re `[\u{0}-\u{1F}\u{7F}]`;

// A tab and the line ends, which an instruction may hold.
final regexp:RegExp INSTRUCTION_WHITESPACE = re `[\t\n\r]`;

# Whether a title holds a control character.
#
# + text - A title
# + return - True when it does
isolated function hasControlCharacters(string text) returns boolean => MEDIA_CONTROL_TEXT.find(text) is regexp:Span;

# Whether an instruction holds a control character other than a tab or a line end.
#
# + text - An instruction
# + return - True when it does
isolated function hasInstructionControlCharacters(string text) returns boolean =>
    MEDIA_CONTROL_TEXT.find(INSTRUCTION_WHITESPACE.replaceAll(text, "")) is regexp:Span;

# The block that is stored for a "contents only" section, and the Library contents it lists.
#
# + block - The block
# + contentIds - The Library contents in it
type MediaBlock record {|
    json block;
    int[] contentIds;
|};

# Checks the contents an admin put in a "contents only" section, and builds the block that is stored. Only ids and links are kept: the
# title, address and kind of a Library content are read when it is shown, so they follow the content.
#
# + items - What the admin sent
# + return - The block, or why it can't be used
isolated function mediaBlockFrom(types:JourneyMediaItem[] items) returns MediaBlock|string {
    if items.length() == 0 {
        return "Add at least one content.";
    }
    if items.length() > database:JOURNEY_MAX_MEDIA_ITEMS {
        return string `A section can show at most ${database:JOURNEY_MAX_MEDIA_ITEMS} contents.`;
    }
    json[] stored = [];
    int[] contentIds = [];
    map<boolean> seen = {};
    foreach types:JourneyMediaItem item in items {
        if item.kind == "content" {
            int? contentId = item?.contentId;
            if contentId is () || contentId < 1 {
                return "Pick each content from the Library.";
            }
            if seen.hasKey(contentId.toString()) {
                return "Pick each content once.";
            }
            seen[contentId.toString()] = true;
            contentIds.push(contentId);
            stored.push({kind: "content", contentId: contentId.toString()});
        } else {
            string title = (item?.title ?: "").trim();
            string link = (item?.link ?: "").trim();
            if title == "" || title.length() > database:JOURNEY_MAX_MEDIA_TITLE_LENGTH || MEDIA_CONTROL_TEXT.find(title) is regexp:Span {
                return string `Give each link a title of up to ${database:JOURNEY_MAX_MEDIA_TITLE_LENGTH} characters.`;
            }
            if !isKeepableAddress(link) {
                return "Give each link an address that starts with https://.";
            }
            string picture = (item?.picture ?: "").trim();
            if picture != "" && !(MEDIA_SCENE.isFullMatch(picture) || isKeepableAddress(picture)) {
                return "Choose a picture from the library, or give an address that starts with https://.";
            }
            stored.push(picture == "" ? {kind: "link", title, link} : {kind: "link", title, link, picture});
        }
    }
    return {block: {"type": "media", items: stored}, contentIds};
}
