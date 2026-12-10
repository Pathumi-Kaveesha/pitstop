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

// Products, topics and sales journeys: the shapes in
// resources/openapi/products-and-journeys.yaml.

# A product the Library and the sales journeys are organised by.
public type Product record {|
    # Product ID
    int id;
    # Permanent short name used in addresses, e.g. apim
    string code;
    # Display name
    string name;
    # Name for tight places such as pills
    string? shortName;
    # Description
    string? description;
    # Photo scene shown on its cards and hero
    string scene;
    # Accent colour token
    string? accent;
    # Position in lists
    int displayOrder;
    # DRAFT or PUBLISHED
    string status;
    # Live Library items with this product
    int itemCount;
    # Stages in its journey
    int stageCount;
    # When it was last changed
    string? updatedOn;
|};

# A Library area that is not one product, such as pricing or competition.
public type Topic record {|
    # Topic ID
    int id;
    # Permanent short name used in addresses, e.g. pricing
    string code;
    # Display name
    string name;
    # Description
    string? description;
    # Photo scene shown on its cards and hero
    string scene;
    # Accent colour token
    string? accent;
    # Position in lists
    int displayOrder;
    # DRAFT or PUBLISHED
    string status;
    # Live Library items with this topic
    int itemCount;
    # When it was last changed
    string? updatedOn;
|};

# One Library item, in the shape the Library cards, the item panel and the journey use.
public type LibraryItem record {|
    # Content ID
    int contentId;
    # Item name (content.description)
    string name;
    # Content type
    string contentType;
    # Content subtype
    string? contentSubtype;
    # Link to the item
    string contentLink;
    # Thumbnail image URL
    string? thumbnail;
    # Note shown with the item
    string? note;
    # Tags
    string[] tags;
    # Code of the product page it appears on
    string? productCode;
    # Code of the topic page it appears on
    string? topicCode;
    # Number of likes
    int likesCount;
    # Number of comments
    int commentCount;
    # When it was added
    string createdOn;
    # When it was last changed
    string? updatedOn;
    # When it was last marked reviewed
    string? lastVerifiedOn;
|};

# A Library item placed in a journey stage.
public type StageItem record {|
    # Position within the stage
    int 'order;
    # Why the item is in this stage
    string? note;
    # Whether it is shown in the stage's Back / Next slides
    boolean isSlide;
    # The item
    LibraryItem item;
|};

# One stage of a product's sales journey.
public type Stage record {|
    # Permanent short name used in addresses, e.g. discovery
    string 'key;
    # Number shown on the stage path, e.g. 1.1
    string number;
    # Title
    string title;
    # The question this stage answers
    string? question;
    # Summary
    string? summary;
    # Written guidance: questions to ask, value points, stories
    json details;
    # Position in the journey
    int 'order;
    # Shown with an Internal only badge
    boolean internalOnly;
    # Who keeps this stage up to date
    string? ownerEmail;
    # Who last marked it reviewed
    string? lastReviewedBy;
    # When it was last marked reviewed
    string? lastReviewedOn;
    # Its items, in order
    StageItem[] items;
    # The sections written for it, in order
    JourneySection[] sections;
    # Identifies this list of sections as it is now. A save sends it back as `basedOn`; it changes whenever a section
    # is added, removed, moved or edited
    string sectionsRevision;
|};

# A product's sales journey.
public type Journey record {|
    # The product
    Product product;
    # Its stages, in order
    Stage[] stages;
|};

# A journey stage as read from the database, before its items are attached.
public type StageRow record {|
    # Stage ID
    int stageId;
    # Stage key
    string stageKey;
    # Number shown on the stage path
    string displayNumber;
    # Title
    string title;
    # The question this stage answers
    string? question;
    # Summary
    string? summary;
    # Written guidance, as stored
    string? details;
    # Position in the journey
    int stageOrder;
    # Shown with an Internal only badge
    boolean internalOnly;
    # Who keeps this stage up to date
    string? ownerEmail;
    # Who last marked it reviewed
    string? lastReviewedBy;
    # When it was last marked reviewed
    string? lastReviewedOn;
|};

# A stage item joined with its Library item, as read from the database.
public type StageItemRow record {|
    # Stage the item is placed in
    int stageId;
    # Position within the stage
    int itemOrder;
    # Why the item is in this stage
    string? placementNote;
    # Whether it is shown in the stage's slides
    boolean isSlide;
    # Content ID
    int contentId;
    # Item name
    string? name;
    # Content type
    string contentType;
    # Content subtype
    string? contentSubtype;
    # Link to the item
    string? contentLink;
    # Thumbnail image URL
    string? thumbnail;
    # Note shown with the item
    string? note;
    # Tags, comma separated
    string? tags;
    # Code of the product page it appears on
    string? productCode;
    # Code of the topic page it appears on
    string? topicCode;
    # Number of likes
    int likesCount;
    # Number of comments
    int commentCount;
    # When it was added
    string createdOn;
    # When it was last changed
    string? updatedOn;
    # When it was last marked reviewed
    string? lastVerifiedOn;
|};

# Whether a product, topic or stage code has the allowed shape: a lowercase letter, then
# lowercase letters, digits or dashes, 2 to 40 characters in all. A code of any other shape
# can't exist in the database, so callers can answer Not Found without a query.
#
# + code - Code from the request path
# + return - True if the code is well formed
public isolated function isValidCode(string code) returns boolean => re `[a-z][a-z0-9-]{1,39}`.isFullMatch(code);

# Split the comma-separated tags stored on content into a list.
#
# + tags - Tags as stored, or ()
# + return - Tags without blanks
public isolated function splitTags(string? tags) returns string[] {
    if tags is () {
        return [];
    }
    return from string tag in re `,`.split(tags)
        let string trimmed = tag.trim()
        where trimmed.length() > 0
        select trimmed;
}

# Read a stage's stored guidance. Anything missing, unreadable or not an object becomes an
# empty object, so one bad row never stops a journey from loading.
#
# + details - Guidance as stored, or ()
# + return - Guidance as a JSON object
public isolated function parseStageDetails(string? details) returns json {
    if details is () {
        return {};
    }
    json|error parsed = details.fromJsonString();
    return parsed is map<json> ? parsed : {};
}

# Changes to a stage. A field left out is unchanged; `()` clears a nullable one.
public type StageUpdate record {|
    # Number shown on the stage path
    string number?;
    # Title
    string title?;
    # The question this stage answers
    string? question?;
    # Summary
    string? summary?;
    # Written guidance
    map<json> details?;
    # Shown with an Internal only badge
    boolean internalOnly?;
    # Who keeps this stage up to date
    string? ownerEmail?;
    # Record the caller and the time as the last review
    boolean markReviewed = false;
|};

# One Library item to place in a stage.
public type StageItemInput record {|
    # Library item
    int contentId;
    # Why the item is here
    string? note = ();
    # Whether it is shown in the Back / Next slides
    boolean isSlide = false;
|};

# The whole list of items a stage should have.
public type StageItemsPayload record {|
    # Items, in order
    StageItemInput[] items;
|};

# The most items one stage may hold.
public const int MAX_STAGE_ITEMS = 100;
# The most characters the stored guidance may take.
const int MAX_DETAILS_LENGTH = 20000;

# Check a stage change before it is saved.
#
# + update - Requested change
# + return - Why it is refused, or () if it is acceptable
public isolated function validateStageUpdate(StageUpdate update) returns string? {
    string? number = update?.number;
    if number is string && (number.trim().length() == 0 || number.length() > 10) {
        return "number must be 1 to 10 characters";
    }
    string? title = update?.title;
    if title is string && (title.trim().length() == 0 || title.length() > 100) {
        return "title must be 1 to 100 characters";
    }
    string? question = update?.question;
    if question is string && question.length() > 300 {
        return "question must be at most 300 characters";
    }
    string? summary = update?.summary;
    if summary is string && summary.length() > 4000 {
        return "summary must be at most 4000 characters";
    }
    string? ownerEmail = update?.ownerEmail;
    if ownerEmail is string && (ownerEmail.length() > 100 || !re `[^@\s]+@[^@\s]+\.[^@\s]+`.isFullMatch(ownerEmail)) {
        return "ownerEmail must be an email address of at most 100 characters";
    }
    map<json>? details = update?.details;
    if details is map<json> {
        return validateStageDetails(details);
    }
    return;
}

# A guidance list: empty when left out, otherwise a list within its limit. A present `null` is not a list.
isolated function guidanceList(map<json> details, string name, int max) returns json[]|string {
    if !details.hasKey(name) {
        return [];
    }
    json value = details[name];
    if value !is json[] || value.length() > max {
        return string `${name} must be a list of at most ${max} entries`;
    }
    return value;
}

# Whether an optional text field is left out or text within the limit. A present `null` is not left out.
isolated function optionalLabel(map<json> m, string name, int max) returns boolean {
    if !m.hasKey(name) {
        return true;
    }
    json value = m[name];
    return value is string && value.length() <= max;
}

# Check a stage's guidance: the lists and the known fields of their entries. Fields that are not
# listed here are kept as they are.
#
# + details - Guidance
# + return - Why it is refused, or () if it is acceptable
public isolated function validateStageDetails(map<json> details) returns string? {
    if details.toJsonString().length() > MAX_DETAILS_LENGTH {
        return "details are too long";
    }
    json[]|string questions = guidanceList(details, "questionsToAsk", 20);
    if questions is string {
        return questions;
    }
    foreach json q in questions {
        if q !is string || q.length() > 300 {
            return "each question must be text of at most 300 characters";
        }
    }
    json[]|string valuePoints = guidanceList(details, "valuePoints", 20);
    if valuePoints is string {
        return valuePoints;
    }
    foreach json point in valuePoints {
        if point !is map<json> || !isLabel(point["title"], 120) || !optionalLabel(point, "text", 600) {
            return "each value point needs a title of at most 120 characters and text of at most 600";
        }
    }
    json[]|string stories = guidanceList(details, "stories", 12);
    if stories is string {
        return stories;
    }
    foreach json story in stories {
        if story !is map<json> || !isLabel(story["customer"], 120) || !optionalLabel(story, "industry", 60)
                || !optionalLabel(story, "region", 60) || !optionalLabel(story, "outcome", 300)
                || (story.hasKey("contentId") && story["contentId"] !is int?) {
            return "each story needs a customer of at most 120 characters, and its other fields must be valid";
        }
    }
    return;
}

# Check the items sent for a stage.
#
# + items - Requested items, in order
# + return - Why they are refused, or () if they are acceptable
public isolated function validateStageItems(StageItemInput[] items) returns string? {
    if items.length() > MAX_STAGE_ITEMS {
        return string `a stage holds at most ${MAX_STAGE_ITEMS} items`;
    }
    map<true> seen = {};
    foreach StageItemInput item in items {
        string key = item.contentId.toString();
        if seen.hasKey(key) {
            return "an item can appear only once in a stage";
        }
        seen[key] = true;
        string? note = item.note;
        if note is string && note.length() > 300 {
            return "an item's note must be at most 300 characters";
        }
    }
    return;
}

# The photo scenes a product or topic may use.
public final readonly & string[] SCENES = ["sunset", "formation", "radar", "deck", "hud", "climb", "launch", "break"];

# A product to create.
public type ProductCreate record {|
    # Permanent short name used in addresses
    string code;
    # Display name
    string name;
    # Name for tight places
    string? shortName = ();
    # Description
    string? description = ();
    # Photo scene
    string scene = "formation";
    # Accent colour token
    string? accent = ();
    # DRAFT or PUBLISHED
    string status = "DRAFT";
|};

# Changes to a product. A field left out is unchanged; `()` clears a nullable one.
public type ProductUpdate record {|
    # Display name
    string name?;
    # Name for tight places
    string? shortName?;
    # Description
    string? description?;
    # Photo scene
    string scene?;
    # Accent colour token
    string? accent?;
    # DRAFT or PUBLISHED
    string status?;
|};

# The codes of products or topics in their new order.
public type CodeOrder record {|
    # Every code, each exactly once
    string[] codes;
|};

# Check a new product before it is saved.
#
# + product - Requested product
# + return - Why it is refused, or () if it is acceptable
public isolated function validateProductCreate(ProductCreate product) returns string? {
    if !isValidCode(product.code) {
        return "code must be 2 to 40 lowercase letters, digits or dashes, starting with a letter";
    }
    return validateProductFields(product.name, product.shortName, product.description, product.scene,
            product.accent, product.status);
}

# Check a product change before it is saved.
#
# + update - Requested change
# + return - Why it is refused, or () if it is acceptable
public isolated function validateProductUpdate(ProductUpdate update) returns string? {
    return validateProductFields(update?.name, update?.shortName, update?.description, update?.scene,
            update?.accent, update?.status);
}

isolated function validateProductFields(string? name, string? shortName, string? description, string? scene,
        string? accent, string? status) returns string? {
    if name is string && (name.trim().length() == 0 || name.length() > 100) {
        return "name must be 1 to 100 characters";
    }
    if shortName is string && (shortName.trim().length() == 0 || shortName.length() > 30) {
        return "shortName must be 1 to 30 characters";
    }
    if description is string && description.length() > 2000 {
        return "description must be at most 2000 characters";
    }
    if scene is string && SCENES.indexOf(scene) is () {
        return "scene must be one of " + ", ".join(...SCENES);
    }
    if accent is string && (accent.trim().length() == 0 || accent.length() > 20) {
        return "accent must be 1 to 20 characters";
    }
    if status is string && status != "DRAFT" && status != "PUBLISHED" {
        return "status must be DRAFT or PUBLISHED";
    }
    return;
}

# Check a new order lists the existing codes exactly once each.
#
# + codes - Codes in the requested order
# + existing - Codes that exist now
# + return - Why it is refused, or () if it is acceptable
public isolated function validateCodeOrder(string[] codes, string[] existing) returns string? {
    if codes.length() != existing.length() {
        return "list every code exactly once";
    }
    map<true> seen = {};
    foreach string code in codes {
        if seen.hasKey(code) || existing.indexOf(code) is () {
            return "list every code exactly once";
        }
        seen[code] = true;
    }
    return;
}

# A section written inside a journey stage: one block of content.
public type JourneySection record {|
    # Section ID
    int id;
    # Title
    string title;
    # The block: text, cards, tabs, steps, accordion, table, callout or quiz
    json block;
    # Position within the stage
    int 'order;
|};

# A section as read from the database, before its block is parsed.
public type JourneySectionRow record {|
    # Stage the section belongs to
    int stageId;
    # Section ID
    int sectionId;
    # Title
    string title;
    # The block as stored JSON text
    string block;
    # Position within the stage
    int sectionOrder;
|};

# One section to save.
public type SectionInput record {|
    # The section's ID when it already exists: it is kept, with who wrote it and when. Left out for a new section.
    int id?;
    # Title
    string title;
    # The block
    map<json> block;
|};

# The whole list of sections a stage should have.
public type SectionsPayload record {|
    # Sections, in order
    SectionInput[] sections;
    # The `sectionsRevision` of the stage that the list was built from. When it is no longer the stage's current one,
    # the save is refused with 409 so another editor's change is not overwritten. Left out to save without the check
    string basedOn?;
|};

# The most sections one stage may hold.
public const int MAX_STAGE_SECTIONS = 30;
# The most characters one block may take as JSON.
const int MAX_BLOCK_LENGTH = 30000;
# The most entries a block's list may hold.
const int MAX_BLOCK_ENTRIES = 40;

# Read a stored block. A block that can't be read becomes (), and the front end shows a
# notice for it, so one bad row never stops a journey from loading.
#
# + block - Block as stored
# + return - The block, or () if it is not a JSON object
public isolated function parseBlock(string block) returns json {
    json|error parsed = block.fromJsonString();
    return parsed is map<json> ? parsed : ();
}

isolated function isText(json v) returns boolean => v is string;

isolated function isLabel(json v, int max) returns boolean => v is string && v.trim().length() > 0 && v.length() <= max;

# Whether an optional text field is either left out or text. A present `null` is not left out.
isolated function optionalText(map<json> m, string name) returns boolean => !m.hasKey(name) || m[name] is string;

# Whether an optional list of texts is either left out or a list of texts.
isolated function optionalTextList(map<json> m, string name) returns boolean => !m.hasKey(name) || isTextList(m[name]);

isolated function isTextList(json v) returns boolean {
    if v !is json[] || v.length() > MAX_BLOCK_ENTRIES {
        return false;
    }
    foreach json item in v {
        if !isText(item) {
            return false;
        }
    }
    return true;
}

# Whether v is a non-empty list of objects that each pass `ok`.
isolated function isEntries(json v, isolated function (map<json>) returns boolean ok) returns boolean {
    if v !is json[] || v.length() == 0 || v.length() > MAX_BLOCK_ENTRIES {
        return false;
    }
    foreach json entry in v {
        if entry !is map<json> || !ok(entry) {
            return false;
        }
    }
    return true;
}

# Check one block: its type and the fields that type needs. Mirrors the checks the web
# app makes before drawing a block, so a saved block always renders.
#
# + block - The block
# + return - Why it is refused, or () if it is acceptable
public isolated function validateBlock(map<json> block) returns string? {
    if block.toJsonString().length() > MAX_BLOCK_LENGTH {
        return "a section is too long";
    }
    json kind = block["type"];
    boolean ok = false;
    match kind {
        "text" => {
            ok = optionalText(block, "heading") && isTextList(block["paragraphs"]) && optionalTextList(block, "bullets");
        }
        "cards" => {
            json mode = block["mode"];
            ok = (mode == "static" || mode == "flip" || mode == "filter")
                && isEntries(block["cards"], c => isLabel(c["title"], 200) && isText(c["body"]) && optionalText(c, "tag")
                    && optionalText(c, "stat") && optionalText(c, "back"));
        }
        "tabs" => {
            ok = isEntries(block["tabs"], t => isLabel(t["label"], 60) && isTextList(t["paragraphs"]) && optionalTextList(t, "bullets"));
        }
        "steps" => {
            json mode = block["mode"];
            ok = (mode == "deck" || mode == "stepper")
                && isEntries(block["steps"], s => isLabel(s["title"], 200) && isText(s["body"]));
        }
        "accordion" => {
            ok = isEntries(block["items"], i => isLabel(i["label"], 200) && isText(i["detail"]));
        }
        "table" => {
            json columns = block["columns"];
            json rows = block["rows"];
            ok = columns is json[] && columns.length() > 0 && isTextList(columns) && rows is json[]
                && rows.length() <= MAX_BLOCK_ENTRIES;
            if ok && rows is json[] {
                foreach json row in rows {
                    // A row may be shorter than the header (the rest is blank) but never longer.
                    if !isTextList(row) || (<json[]>row).length() > (<json[]>columns).length() {
                        ok = false;
                    }
                }
            }
        }
        "callout" => {
            json calloutKind = block["kind"];
            ok = (calloutKind == "info" || calloutKind == "internal" || calloutKind == "gap")
                && isLabel(block["text"], 1000);
        }
        "quiz" => {
            json passMark = block["passMark"];
            ok = passMark is int && passMark >= 0 && isEntries(block["questions"], q => isLabel(q["q"], 300)
                && isTextList(q["options"]) && (<json[]>q["options"]).length() >= 2 && q["answer"] is int
                && <int>q["answer"] >= 0 && <int>q["answer"] < (<json[]>q["options"]).length() && isText(q["why"]))
                && passMark <= (<json[]>block["questions"]).length();
        }
    }
    return ok ? () : "the section is not a complete block of a known type";
}

# Check the sections sent for a stage.
#
# + sections - Requested sections, in order
# + return - Why they are refused, or () if they are acceptable
public isolated function validateSections(SectionInput[] sections) returns string? {
    if sections.length() > MAX_STAGE_SECTIONS {
        return string `a stage holds at most ${MAX_STAGE_SECTIONS} sections`;
    }
    map<boolean> seen = {};
    foreach SectionInput section in sections {
        int? id = section?.id;
        if id is int {
            if seen.hasKey(id.toString()) {
                return "a section appears twice in the list";
            }
            seen[id.toString()] = true;
        }
        if section.title.trim().length() == 0 || section.title.length() > 100 {
            return "a section's title must be 1 to 100 characters";
        }
        string? invalid = validateBlock(section.block);
        if invalid is string {
            return invalid;
        }
    }
    return;
}

# A stage to add to a journey.
public type StageCreate record {|
    # Permanent short name used in addresses
    string 'key;
    # Number shown on the stage path
    string number;
    # Title
    string title;
    # The question this stage answers
    string? question = ();
    # Shown with an Internal only badge
    boolean internalOnly = false;
|};

# Every stage key of a journey, in the order wanted.
public type StageOrder record {|
    # Stage keys
    string[] keys;
|};

# Check a stage to add.
#
# + stage - The stage
# + return - Why it is refused, or () if it is acceptable
public isolated function validateStageCreate(StageCreate stage) returns string? {
    // "order" is the address that sets the stages' order, so a stage can't use it as its key.
    if !isValidCode(stage.'key) || stage.'key == "order" {
        return "key must start with a lowercase letter and use 2 to 40 lowercase letters, digits or dashes";
    }
    if stage.number.trim().length() == 0 || stage.number.length() > 10 {
        return "number must be 1 to 10 characters";
    }
    if stage.title.trim().length() == 0 || stage.title.length() > 100 {
        return "title must be 1 to 100 characters";
    }
    string? question = stage.question;
    if question is string && question.length() > 300 {
        return "question must be at most 300 characters";
    }
    return;
}

# One page of a product's Library items.
public type ProductContents record {|
    # The items on this page
    LibraryItem[] items;
    # How many items the product has in all
    int total;
|};

# The most items one page of a product's content may hold.
public const int MAX_PRODUCT_CONTENTS_PAGE = 100;

# A Library item as read from the database for a product's content list.
public type ContentRow record {|
    # Content ID
    int contentId;
    # Item name
    string? name;
    # Content type
    string contentType;
    # Content subtype
    string? contentSubtype;
    # Link to the item
    string? contentLink;
    # Thumbnail image URL
    string? thumbnail;
    # Note shown with the item
    string? note;
    # Tags, comma separated
    string? tags;
    # Code of the product page it appears on
    string? productCode;
    # Code of the topic page it appears on
    string? topicCode;
    # Number of likes
    int likesCount;
    # Number of comments
    int commentCount;
    # When it was added
    string createdOn;
    # When it was last changed
    string? updatedOn;
    # When it was last marked reviewed
    string? lastVerifiedOn;
|};
