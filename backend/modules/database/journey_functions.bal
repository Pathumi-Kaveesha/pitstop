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

import pitstop.types;

import ballerina/crypto;
import ballerina/sql;

# List products in display order.
#
# + isUser - Whether the caller is not a Sales Admin (drafts are left out)
# + return - Products, or an error
public isolated function getProducts(boolean isUser) returns types:Product[]|error {
    stream<types:Product, error?> resultStream = dbClient->query(getProductsQuery(isUser));
    return from types:Product product in resultStream
        select product;
}

# Get one product by its code.
#
# + code - Product code
# + isUser - Whether the caller is not a Sales Admin (a draft is treated as missing)
# + return - The product, () if there is none the caller may see, or an error
public isolated function getProductByCode(string code, boolean isUser) returns types:Product|error? {
    stream<types:Product, error?> resultStream = dbClient->query(getProductsQuery(isUser, code));
    types:Product[] products = check from types:Product product in resultStream
        select product;
    return products.length() > 0 ? products[0] : ();
}

# List topics in display order.
#
# + isUser - Whether the caller is not a Sales Admin (drafts are left out)
# + return - Topics, or an error
public isolated function getTopics(boolean isUser) returns types:Topic[]|error {
    stream<types:Topic, error?> resultStream = dbClient->query(getTopicsQuery(isUser));
    return from types:Topic topic in resultStream
        select topic;
}

# Get a product's journey: its stages in order, each with its items in order.
#
# + code - Product code
# + isUser - Whether the caller is not a Sales Admin
# + return - The journey, () if there is no product the caller may see, or an error
public isolated function getJourney(string code, boolean isUser) returns types:Journey|error? {
    types:Product? product = check getProductByCode(code, isUser);
    if product is () {
        return;
    }

    stream<types:StageRow, error?> stageStream = dbClient->query(getJourneyStagesQuery(product.id));
    types:StageRow[] stageRows = check from types:StageRow row in stageStream
        select row;

    stream<types:StageItemRow, error?> itemStream = dbClient->query(getJourneyItemsQuery(product.id, isUser));
    types:StageItemRow[] itemRows = check from types:StageItemRow row in itemStream
        select row;

    stream<types:JourneySectionRow, error?> sectionStream = dbClient->query(getJourneySectionsQuery(product.id));
    types:JourneySectionRow[] sectionRows = check from types:JourneySectionRow row in sectionStream
        select row;
    map<types:JourneySection[]> sectionsByStage = {};
    foreach types:JourneySectionRow row in sectionRows {
        string stageId = row.stageId.toString();
        types:JourneySection[] sections = sectionsByStage[stageId] ?: [];
        sections.push({id: row.sectionId, title: row.title, block: types:parseBlock(row.block), 'order: row.sectionOrder});
        sectionsByStage[stageId] = sections;
    }

    map<types:StageItem[]> itemsByStage = {};
    foreach types:StageItemRow row in itemRows {
        string stageId = row.stageId.toString();
        types:StageItem[] items = itemsByStage[stageId] ?: [];
        items.push({
            'order: row.itemOrder,
            note: row.placementNote,
            isSlide: row.isSlide,
            item: toLibraryItem(row)
        });
        itemsByStage[stageId] = items;
    }

    types:Stage[] stages = [];
    foreach types:StageRow row in stageRows {
        stages.push({
            'key: row.stageKey,
            number: row.displayNumber,
            title: row.title,
            question: row.question,
            summary: row.summary,
            details: types:parseStageDetails(row.details),
            'order: row.stageOrder,
            internalOnly: row.internalOnly,
            ownerEmail: row.ownerEmail,
            lastReviewedBy: row.lastReviewedBy,
            lastReviewedOn: row.lastReviewedOn,
            items: itemsByStage[row.stageId.toString()] ?: [],
            sections: sectionsByStage[row.stageId.toString()] ?: [],
            sectionsRevision: sectionsRevision(sectionsByStage[row.stageId.toString()] ?: [])
        });
    }
    return {product, stages};
}

# Turn a stage item row into the Library item shape the API returns.
#
# + row - Stage item row
# + return - Library item
isolated function toLibraryItem(types:StageItemRow row) returns types:LibraryItem => {
    contentId: row.contentId,
    name: row.name ?: "",
    contentType: row.contentType,
    contentSubtype: row.contentSubtype,
    contentLink: row.contentLink ?: "",
    thumbnail: row.thumbnail,
    note: row.note,
    tags: types:splitTags(row.tags),
    productCode: row.productCode,
    topicCode: row.topicCode,
    likesCount: row.likesCount,
    commentCount: row.commentCount,
    createdOn: row.createdOn,
    updatedOn: row.updatedOn,
    lastVerifiedOn: row.lastVerifiedOn
};

# The values a stage is saved with once a change has been merged into what was stored.
type StageValues record {|
    # Number shown on the stage path
    string number;
    # Title
    string title;
    # The question this stage answers
    string? question;
    # Summary
    string? summary;
    # Guidance as JSON text, left as stored unless the request sends new guidance
    string? details;
    # Shown with an Internal only badge
    boolean internalOnly;
    # Who keeps this stage up to date
    string? ownerEmail;
|};

# A stage as stored, before a change is merged in.
type StoredStage record {|
    # Stage ID
    int stageId;
    # Number shown on the stage path
    string displayNumber;
    # Title
    string title;
    # The question this stage answers
    string? question;
    # Summary
    string? summary;
    # Guidance as JSON text
    string? details;
    # Shown with an Internal only badge
    boolean internalOnly;
    # Who keeps this stage up to date
    string? ownerEmail;
|};

# Raised when the items sent for a stage can't all be placed.
public type InvalidStageItemError distinct error;

# Identify a list of sections as it is now: it changes when a section is added, removed, moved or edited.
#
# + sections - The stage's sections, in order
# + return - A short fingerprint of the list
isolated function sectionsRevision(types:JourneySection[] sections) returns string {
    string[] parts = from types:JourneySection section in sections
        select string `${section.id}|${section.'order}|${section.title}|${section.block.toJsonString()}`;
    return crypto:hashMd5(string:'join("\n", ...parts).toBytes()).toBase16();
}

# Raised when a stage's sections were changed by someone else after the list being saved was read.
public type SectionsChangedError distinct error;

# Change a stage's text and settings.
#
# + code - Product code
# + stageKey - Stage key
# + update - Changes; fields left out stay as they are
# + email - Who made the change
# + return - The stage as saved, () if there is no such stage, or an error
public isolated function updateStage(string code, string stageKey, types:StageUpdate update, string email)
        returns types:Stage|error? {
    types:Stage? saved = ();
    transaction {
        error? failure = ();
        StoredStage|error? stored = lockStage(code, stageKey);
        if stored is StoredStage {
            failure = saveStageUpdate(stored, update, email);
            if failure is () {
                // Read inside the transaction, so the answer is what this request saved and not a later change.
                types:Stage|error? reread = getStage(code, stageKey);
                if reread is error {
                    failure = reread;
                } else {
                    saved = reread;
                }
            }
        } else if stored is error {
            failure = stored;
        }
        if failure is error {
            rollback;
            return failure;
        } else {
            check commit;
        }
    }
    return saved;
}

# Merge a change into a locked stage and save it.
#
# + stored - The stage as stored
# + update - Changes
# + email - Who made the change
# + return - An error if it could not be saved
isolated function saveStageUpdate(StoredStage stored, types:StageUpdate update, string email) returns error? {
    map<json>? sent = update?.details;
    StageValues merged = {
        number: update?.number ?: stored.displayNumber,
        title: update?.title ?: stored.title,
        question: update.hasKey("question") ? update?.question : stored.question,
        summary: update.hasKey("summary") ? update?.summary : stored.summary,
        details: sent is map<json> ? sent.toJsonString() : stored.details,
        internalOnly: update?.internalOnly ?: stored.internalOnly,
        ownerEmail: update.hasKey("ownerEmail") ? update?.ownerEmail : stored.ownerEmail
    };
    _ = check dbClient->execute(updateStageQuery(stored.stageId, merged, email, update.markReviewed));
}

# Replace a stage's items with the list given, in that order.
#
# + code - Product code
# + stageKey - Stage key
# + items - Items, in order
# + email - Who made the change
# + return - The stage as saved, () if there is no such stage, or an error. An
# InvalidStageItemError means an item is not a live Library item.
public isolated function setStageItems(string code, string stageKey, types:StageItemInput[] items, string email)
        returns types:Stage|error? {
    types:Stage? saved = ();
    transaction {
        error? failure = ();
        StoredStage|error? stored = lockStage(code, stageKey);
        if stored is StoredStage {
            failure = replaceStageItems(stored.stageId, items, email);
            if failure is () {
                types:Stage|error? reread = getStage(code, stageKey);
                if reread is error {
                    failure = reread;
                } else {
                    saved = reread;
                }
            }
        } else if stored is error {
            failure = stored;
        }
        if failure is error {
            rollback;
            return failure;
        } else {
            check commit;
        }
    }
    return saved;
}

# Whether a Library item is live, holding a shared lock on it until the transaction ends so a delete cannot slip in
# between this check and the placement.
#
# + contentId - Content ID
# + return - True if the item is live, or an error
isolated function isLiveContentLocked(int contentId) returns boolean|error {
    int live = check dbClient->queryRow(liveContentLockedQuery(contentId));
    return live > 0;
}

# Check every item is a live Library item, then replace the stage's items.
#
# + stageId - Stage ID
# + items - Items, in order
# + email - Who made the change
# + return - An InvalidStageItemError if an item isn't live, or another error
isolated function replaceStageItems(int stageId, types:StageItemInput[] items, string email) returns error? {
    foreach types:StageItemInput item in items {
        if !check isLiveContentLocked(item.contentId) {
            return error InvalidStageItemError(string `Item ${item.contentId} is not in the Library`);
        }
    }
    // Items that stay keep their row, so who added them and when is not rewritten by every save.
    stream<record {|int content_id;|}, error?> current = dbClient->query(stageItemContentIdsQuery(stageId));
    int[] existing = check from record {|int content_id;|} row in current
        select row.content_id;
    int[] wanted = from types:StageItemInput item in items
        select item.contentId;
    foreach int contentId in existing {
        if wanted.indexOf(contentId) is () {
            _ = check dbClient->execute(removeStageItemQuery(stageId, contentId));
        }
    }
    int position = 0;
    foreach types:StageItemInput item in items {
        position += 1;
        if existing.indexOf(item.contentId) is () {
            _ = check dbClient->execute(addStageItemQuery(stageId, position, item, email));
        } else {
            _ = check dbClient->execute(updateStageItemQuery(stageId, position, item));
        }
    }
}

# Read and lock one stage for a change.
#
# + code - Product code
# + stageKey - Stage key
# + return - The stored stage, () if there is none, or an error
isolated function lockStage(string code, string stageKey) returns StoredStage|error? {
    stream<StoredStage, error?> result = dbClient->query(getStageForUpdateQuery(code, stageKey));
    StoredStage[] stages = check from StoredStage row in result
        select row;
    return stages.length() > 0 ? stages[0] : ();
}

# Read one stage with its items, as a Sales Admin sees it.
#
# + code - Product code
# + stageKey - Stage key
# + return - The stage, () if there is none, or an error
isolated function getStage(string code, string stageKey) returns types:Stage|error? {
    types:Journey? journey = check getJourney(code, false);
    if journey is () {
        return;
    }
    foreach types:Stage stage in journey.stages {
        if stage.'key == stageKey {
            return stage;
        }
    }
    return;
}

# The values a product is saved with once a change has been merged in.
type ProductValues record {|
    # Display name
    string name;
    # Name for tight places
    string? shortName;
    # Description
    string? description;
    # Photo scene
    string scene;
    # Accent colour token
    string? accent;
    # DRAFT or PUBLISHED
    string status;
|};

# MySQL's error code for a duplicate key.
const int MYSQL_DUPLICATE_KEY = 1062;
# MySQL's error code for a deadlock that ended one of two requests.
const int MYSQL_DEADLOCK = 1213;

# Raised when a product code is taken, even by a product that was removed.
public type ProductCodeTakenError distinct error;

# Raised when a new order doesn't list every code exactly once.
public type InvalidOrderError distinct error;

# Create a product at the end of the list, with the template's journey stages.
#
# + product - Product to create
# + email - Who created it
# + return - The product, or an error. ProductCodeTakenError means the code is used.
public isolated function createProduct(types:ProductCreate product, string email) returns types:Product|error {
    types:Product|error created = insertProduct(product, email);
    if created is error && isDeadlock(created) {
        // MySQL ended one of two admins' simultaneous creates: the code may be free, so try once more.
        created = insertProduct(product, email);
    }
    return created;
}

isolated function insertProduct(types:ProductCreate product, string email) returns types:Product|error {
    types:Product? created = ();
    transaction {
        error? failure = addProduct(product, email);
        if failure is () {
            // Read inside the transaction: if this fails, nothing is saved and a retry can still create it.
            types:Product|error? reread = getProductByCode(product.code, false);
            if reread is error {
                failure = reread;
            } else {
                created = reread;
            }
        }
        if failure is error {
            rollback;
            return failure;
        } else {
            check commit;
        }
    }
    return created ?: error("The product was not found after it was created");
}

isolated function isDeadlock(error failure) returns boolean =>
    failure is sql:DatabaseError && failure.detail().errorCode == MYSQL_DEADLOCK;

isolated function addProduct(types:ProductCreate product, string email) returns error? {
    stream<record {|int product_id;|}, error?> taken = dbClient->query(productCodeExistsQuery(product.code));
    record {|record {|int product_id;|} value;|}? row = check taken.next();
    check taken.close();
    if row !is () {
        return error ProductCodeTakenError("That code is already used");
    }
    sql:ExecutionResult|error inserted = dbClient->execute(addProductQuery(product, email));
    if inserted is sql:DatabaseError && inserted.detail().errorCode == MYSQL_DUPLICATE_KEY {
        // Two admins chose the same code at once: the unique key refused the second.
        return error ProductCodeTakenError("That code is already used");
    }
    sql:ExecutionResult added = check inserted;
    int|string? productId = added.lastInsertId;
    if productId !is int {
        return error("No product ID after the insert");
    }
    _ = check dbClient->execute(copyTemplateStagesQuery(productId, email));
}

# Change a product's details.
#
# + code - Product code
# + update - Changes; fields left out stay as they are
# + email - Who made the change
# + return - The product as saved, () if there is none, or an error
public isolated function updateProduct(string code, types:ProductUpdate update, string email)
        returns types:Product|error? {
    types:Product? saved = ();
    transaction {
        error? failure = ();
        // Lock the product first, so a change made by someone else meanwhile is merged with, not overwritten.
        int|error? productId = lockProductId(code);
        if productId is int {
            types:Product|error? stored = getProductByCode(code, false);
            if stored is types:Product {
                ProductValues merged = {
                    name: update?.name ?: stored.name,
                    shortName: update.hasKey("shortName") ? update?.shortName : stored.shortName,
                    description: update.hasKey("description") ? update?.description : stored.description,
                    scene: update?.scene ?: stored.scene,
                    accent: update.hasKey("accent") ? update?.accent : stored.accent,
                    status: update?.status ?: stored.status
                };
                sql:ExecutionResult|error written = dbClient->execute(updateProductQuery(stored.id, merged, email));
                if written is error {
                    failure = written;
                } else {
                    types:Product|error? reread = getProductByCode(code, false);
                    if reread is error {
                        failure = reread;
                    } else {
                        saved = reread;
                    }
                }
            } else if stored is error {
                failure = stored;
            }
        } else if productId is error {
            failure = productId;
        }
        if failure is error {
            rollback;
            return failure;
        } else {
            check commit;
        }
    }
    return saved;
}

# Remove a product. Its Library items stay, without the product.
#
# + code - Product code
# + email - Who removed it
# + return - True if it was removed, false if there is no such product, or an error
public isolated function deleteProduct(string code, string email) returns boolean|error {
    boolean removed = false;
    transaction {
        error? failure = ();
        // The lock only finds a product that is still live, so a second delete changes nothing.
        int|error? productId = lockProductId(code);
        if productId is int {
            removed = true;
            failure = removeProduct(productId, email);
        } else if productId is error {
            failure = productId;
        }
        if failure is error {
            rollback;
            return failure;
        } else {
            check commit;
        }
    }
    return removed;
}

isolated function removeProduct(int productId, string email) returns error? {
    _ = check dbClient->execute(deleteProductQuery(productId, email));
    _ = check dbClient->execute(clearContentProductQuery(productId));
}

# Set the display order of the products.
#
# + codes - Every live product code, in the new order
# + return - An InvalidOrderError if the list isn't every code once, or another error
public isolated function orderProducts(string[] codes) returns error? {
    transaction {
        error? failure = saveProductOrder(codes);
        if failure is error {
            rollback;
            return failure;
        } else {
            check commit;
        }
    }
}

isolated function saveProductOrder(string[] codes) returns error? {
    stream<record {|string code;|}, error?> current = dbClient->query(liveProductCodesQuery());
    string[] existing = check from record {|string code;|} row in current
        select row.code;
    if types:validateCodeOrder(codes, existing) is string {
        return error InvalidOrderError("List every product code exactly once");
    }
    int position = 0;
    foreach string code in codes {
        position += 1;
        _ = check dbClient->execute(setProductOrderQuery(code, position));
    }
}

# Replace a stage's written sections with the list given, in that order.
#
# + code - Product code
# + stageKey - Stage key
# + sections - Sections, in order
# + email - Who made the change
# + basedOn - The sectionsRevision the list was built from, or () to save without the check
# + return - The stage as saved, () if there is no such stage, or an error. SectionsChangedError means someone else
# changed the sections since basedOn.
public isolated function setStageSections(string code, string stageKey, types:SectionInput[] sections, string email,
        string? basedOn = ()) returns types:Stage|error? {
    types:Stage? saved = ();
    transaction {
        error? failure = ();
        StoredStage|error? stored = lockStage(code, stageKey);
        if stored is StoredStage {
            if basedOn is string {
                // The stage is locked, so nobody can change its sections between this check and the save below.
                types:Stage|error? current = getStage(code, stageKey);
                if current is error {
                    failure = current;
                } else if current is types:Stage && current.sectionsRevision != basedOn {
                    failure = error SectionsChangedError("Someone else changed this stage's sections. Reload to see the current list, then save again");
                }
            }
            if failure is () {
                failure = replaceStageSections(stored.stageId, sections, email);
            }
            if failure is () {
                // Read inside the transaction, so the answer is the list this request saved and not a later one.
                types:Stage|error? reread = getStage(code, stageKey);
                if reread is error {
                    failure = reread;
                } else {
                    saved = reread;
                }
            }
        } else if stored is error {
            failure = stored;
        }
        if failure is error {
            rollback;
            return failure;
        } else {
            check commit;
        }
    }
    return saved;
}

# Raised when a save names a section the stage no longer has, because someone else removed it.
public type SectionGoneError distinct error;

# Make a stage's sections the list given. A section that already exists is changed in place, so its ID and who wrote
# it and when stay; one without an ID is added; one left out of the list is removed.
#
# + stageId - Stage ID
# + sections - Sections, in order
# + email - Who made the change
# + return - A SectionGoneError if a section named in the list is no longer in the stage, or another error
isolated function replaceStageSections(int stageId, types:SectionInput[] sections, string email) returns error? {
    stream<record {|int section_id;|}, error?> current = dbClient->query(stageSectionIdsQuery(stageId));
    int[] existing = check from record {|int section_id;|} row in current
        select row.section_id;
    int[] kept = [];
    foreach types:SectionInput section in sections {
        int? id = section?.id;
        if id is int {
            if existing.indexOf(id) is () {
                return error SectionGoneError("A section in this list was removed by someone else");
            }
            kept.push(id);
        }
    }
    foreach int sectionId in existing {
        if kept.indexOf(sectionId) is () {
            _ = check dbClient->execute(removeJourneySectionQuery(stageId, sectionId));
        }
    }
    int position = 0;
    foreach types:SectionInput section in sections {
        position += 1;
        string block = section.block.toJsonString();
        int? id = section?.id;
        if id is int {
            _ = check dbClient->execute(updateJourneySectionQuery(stageId, id, position, section.title, block, email));
        } else {
            _ = check dbClient->execute(addJourneySectionQuery(stageId, position, section.title, block, email));
        }
    }
}

# Raised when a product already has a stage with this key.
public type StageKeyTakenError distinct error;

# Add a stage at the end of a product's journey.
#
# + code - Product code
# + stage - The stage
# + email - Who added it
# + return - The stage, () if there is no such product, or an error. StageKeyTakenError means the key is used.
public isolated function createStage(string code, types:StageCreate stage, string email) returns types:Stage|error? {
    types:Stage? saved = ();
    transaction {
        error? failure = ();
        int|error? productId = lockProductId(code);
        if productId is int {
            failure = addStage(productId, stage, email);
            if failure is () {
                types:Stage|error? reread = getStage(code, stage.'key);
                if reread is error {
                    failure = reread;
                } else {
                    saved = reread;
                }
            }
        } else if productId is error {
            failure = productId;
        }
        if failure is error {
            rollback;
            return failure;
        } else {
            check commit;
        }
    }
    return saved;
}

isolated function lockProductId(string code) returns int|error? {
    stream<record {|int product_id;|}, error?> result = dbClient->query(liveProductIdQuery(code));
    int[] ids = check from record {|int product_id;|} row in result
        select row.product_id;
    return ids.length() > 0 ? ids[0] : ();
}

isolated function lockStageKeys(int productId) returns string[]|error {
    stream<record {|string stage_key;|}, error?> result = dbClient->query(stageKeysQuery(productId));
    return from record {|string stage_key;|} row in result
        select row.stage_key;
}

isolated function addStage(int productId, types:StageCreate stage, string email) returns error? {
    string[] keys = check lockStageKeys(productId);
    if keys.indexOf(stage.'key) is int {
        return error StageKeyTakenError("A stage with this key already exists");
    }
    _ = check dbClient->execute(addStageQuery(productId, stage, keys.length() + 1, email));
    // Deleted stages leave gaps in the numbering; close them so positions are 1 to n again.
    string[] all = [...keys, stage.'key];
    int position = 0;
    foreach string key in all {
        position += 1;
        _ = check dbClient->execute(setStageOrderQuery(productId, key, position));
    }
}

# Remove a stage from a journey, with its items and sections.
#
# + code - Product code
# + stageKey - Stage key
# + return - True if it was removed, false if there was no such stage, or an error
public isolated function deleteStage(string code, string stageKey) returns boolean|error {
    boolean removed = false;
    transaction {
        error? failure = ();
        int|error? productId = lockProductId(code);
        if productId is int {
            string[]|error keys = lockStageKeys(productId);
            if keys is string[] && keys.indexOf(stageKey) is int {
                sql:ExecutionResult|error result = dbClient->execute(deleteStageQuery(productId, stageKey));
                if result is error {
                    failure = result;
                } else {
                    removed = true;
                }
            } else if keys is error {
                failure = keys;
            }
        } else if productId is error {
            failure = productId;
        }
        if failure is error {
            rollback;
            return failure;
        } else {
            check commit;
        }
    }
    return removed;
}

# Set the order of a product's stages.
#
# + code - Product code
# + keys - Every stage key of the journey, in the new order
# + return - True if done, false if there is no such product, or an error. InvalidOrderError means
# the list isn't every key once.
public isolated function orderStages(string code, string[] keys) returns boolean|error {
    boolean found = false;
    transaction {
        error? failure = ();
        int|error? productId = lockProductId(code);
        if productId is int {
            found = true;
            failure = saveStageOrder(productId, keys);
        } else if productId is error {
            failure = productId;
        }
        if failure is error {
            rollback;
            return failure;
        } else {
            check commit;
        }
    }
    return found;
}

isolated function saveStageOrder(int productId, string[] keys) returns error? {
    string[] existing = check lockStageKeys(productId);
    if types:validateCodeOrder(keys, existing) is string {
        return error InvalidOrderError("List every stage key exactly once");
    }
    int position = 0;
    foreach string key in keys {
        position += 1;
        _ = check dbClient->execute(setStageOrderQuery(productId, key, position));
    }
}

# One page of a product's Library items.
#
# + code - Product code
# + isUser - Whether the caller is not a Sales Admin (a draft product is treated as missing)
# + 'limit - Items on a page
# + offset - Items to skip
# + return - The page, () if there is no product the caller may see, or an error
public isolated function getProductContents(string code, boolean isUser, int 'limit, int offset)
        returns types:ProductContents|error? {
    types:Product? product = check getProductByCode(code, isUser);
    if product is () {
        return;
    }
    types:ProductContents page = {items: [], total: 0};
    // One transaction, so the page and the count are read from the same snapshot.
    transaction {
        types:ProductContents|error read = readProductContents(product.id, isUser, 'limit, offset);
        if read is error {
            rollback;
            return read;
        } else {
            page = read;
            check commit;
        }
    }
    return page;
}

isolated function readProductContents(int productId, boolean isUser, int 'limit, int offset)
        returns types:ProductContents|error {
    stream<types:ContentRow, error?> rows = dbClient->query(getProductContentsQuery(productId, isUser, 'limit, offset));
    types:LibraryItem[] items = check from types:ContentRow row in rows
        select {
            contentId: row.contentId,
            name: row.name ?: "",
            contentType: row.contentType,
            contentSubtype: row.contentSubtype,
            contentLink: row.contentLink ?: "",
            thumbnail: row.thumbnail,
            note: row.note,
            tags: types:splitTags(row.tags),
            productCode: row.productCode,
            topicCode: row.topicCode,
            likesCount: row.likesCount,
            commentCount: row.commentCount,
            createdOn: row.createdOn,
            updatedOn: row.updatedOn,
            lastVerifiedOn: row.lastVerifiedOn
        };
    int total = check dbClient->queryRow(countProductContentsQuery(productId, isUser));
    return {items, total};
}
