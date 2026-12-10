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

import ballerina/sql;

// Queries for products, topics and sales journeys. Tables:
// resources/database/migrations/001_products_topics_journeys.sql.
//
// `isUser` is true for everyone but Sales Admins. It hides drafts and, as everywhere
// else, items an admin has hidden (content.is_visible = 0).

# Query to list products, or the one with the given code.
#
# + isUser - Whether the caller is not a Sales Admin
# + code - Only the product with this code, when given
# + return - Product query
isolated function getProductsQuery(boolean isUser, string? code = ()) returns sql:ParameterizedQuery => `
    SELECT
        p.product_id AS id,
        p.code,
        p.name,
        p.short_name AS shortName,
        p.description,
        p.scene,
        p.accent,
        p.display_order AS displayOrder,
        p.status,
        (
            SELECT COUNT(*)
            FROM content c
            WHERE c.product_id = p.product_id
                AND c.is_deleted = false
                AND (CASE WHEN ${isUser} THEN c.is_visible = 1 ELSE true END)
        ) AS itemCount,
        (SELECT COUNT(*) FROM journey_stage s WHERE s.product_id = p.product_id) AS stageCount,
        p.updated_on AS updatedOn
    FROM product p
    WHERE p.is_deleted = false
        AND (CASE WHEN ${isUser} THEN p.status = 'PUBLISHED' ELSE true END)
        AND (${code} IS NULL OR p.code = ${code})
    ORDER BY p.display_order, p.name`;

# Query to list topics.
#
# + isUser - Whether the caller is not a Sales Admin
# + return - Topic query
isolated function getTopicsQuery(boolean isUser) returns sql:ParameterizedQuery => `
    SELECT
        t.topic_id AS id,
        t.code,
        t.name,
        t.description,
        t.scene,
        t.accent,
        t.display_order AS displayOrder,
        t.status,
        (
            SELECT COUNT(*)
            FROM content c
            WHERE c.topic_id = t.topic_id
                AND c.is_deleted = false
                AND (CASE WHEN ${isUser} THEN c.is_visible = 1 ELSE true END)
        ) AS itemCount,
        t.updated_on AS updatedOn
    FROM topic t
    WHERE t.is_deleted = false
        AND (CASE WHEN ${isUser} THEN t.status = 'PUBLISHED' ELSE true END)
    ORDER BY t.display_order, t.name`;

# Query to list a product's journey stages, in order.
#
# + productId - Product ID
# + return - Stage query
isolated function getJourneyStagesQuery(int productId) returns sql:ParameterizedQuery => `
    SELECT
        stage_id AS stageId,
        stage_key AS stageKey,
        display_number AS displayNumber,
        title,
        question,
        summary,
        CAST(details AS CHAR) AS details,
        stage_order AS stageOrder,
        internal_only AS internalOnly,
        owner_email AS ownerEmail,
        last_reviewed_by AS lastReviewedBy,
        last_reviewed_on AS lastReviewedOn
    FROM journey_stage
    WHERE product_id = ${productId}
    ORDER BY stage_order, stage_id`;

# Query to list the items placed in a product's journey, with their Library details.
# Deleted items are left out, and so are hidden ones unless the caller is a Sales Admin.
#
# + productId - Product ID
# + isUser - Whether the caller is not a Sales Admin
# + return - Stage item query
isolated function getJourneyItemsQuery(int productId, boolean isUser) returns sql:ParameterizedQuery => `
    SELECT
        si.stage_id AS stageId,
        si.item_order AS itemOrder,
        si.note AS placementNote,
        si.is_slide AS isSlide,
        c.content_id AS contentId,
        c.description AS name,
        COALESCE(c.content_type, '') AS contentType,
        c.content_sub_type AS contentSubtype,
        c.content_link AS contentLink,
        c.thumbnail,
        c.note,
        c.tags,
        p.code AS productCode,
        CASE WHEN ${isUser} AND t.status <> 'PUBLISHED' THEN NULL ELSE t.code END AS topicCode,
        (
            SELECT COUNT(*)
            FROM content_like cl
            WHERE cl.content_id = c.content_id AND cl.status = true
        ) AS likesCount,
        (
            SELECT COUNT(*)
            FROM comment cmt
            WHERE cmt.content_id = c.content_id AND cmt.is_deleted = false
        ) AS commentCount,
        COALESCE(c.created_on, c.updated_on, TIMESTAMP('1970-01-01')) AS createdOn,
        c.updated_on AS updatedOn,
        c.last_verified_on AS lastVerifiedOn
    FROM journey_stage_item si
    JOIN journey_stage s ON s.stage_id = si.stage_id
    JOIN content c ON c.content_id = si.content_id
    LEFT JOIN product p ON p.product_id = c.product_id AND p.is_deleted = false
    LEFT JOIN topic t ON t.topic_id = c.topic_id AND t.is_deleted = false
    WHERE s.product_id = ${productId}
        AND COALESCE(c.is_deleted, 0) = 0
        AND (CASE WHEN ${isUser} THEN c.is_visible = 1 ELSE true END)
        AND (NOT ${isUser} OR p.product_id IS NULL OR p.status = 'PUBLISHED')
    ORDER BY s.stage_order, si.item_order, si.stage_item_id`;

# Query to find a stage of a live product, whatever the product's status.
#
# + code - Product code
# + stageKey - Stage key
# + return - Stage lookup query
isolated function getStageForUpdateQuery(string code, string stageKey) returns sql:ParameterizedQuery => `
    SELECT
        s.stage_id AS stageId,
        s.display_number AS displayNumber,
        s.title,
        s.question,
        s.summary,
        CAST(s.details AS CHAR) AS details,
        s.internal_only AS internalOnly,
        s.owner_email AS ownerEmail
    FROM journey_stage s
    JOIN product p ON p.product_id = s.product_id
    WHERE p.code = ${code} AND p.is_deleted = false AND s.stage_key = ${stageKey}
    FOR UPDATE`;

# Query to save a stage's text and settings.
#
# + stageId - Stage ID
# + stage - Values to store
# + email - Who made the change
# + markReviewed - Whether this also counts as a review
# + return - Update query
isolated function updateStageQuery(int stageId, StageValues stage, string email, boolean markReviewed)
        returns sql:ParameterizedQuery => `
    UPDATE journey_stage SET
        display_number = ${stage.number},
        title = ${stage.title},
        question = ${stage.question},
        summary = ${stage.summary},
        details = ${stage.details},
        internal_only = ${stage.internalOnly},
        owner_email = ${stage.ownerEmail},
        last_reviewed_by = IF(${markReviewed}, ${email}, last_reviewed_by),
        last_reviewed_on = IF(${markReviewed}, CURRENT_TIMESTAMP, last_reviewed_on),
        updated_by = ${email}
    WHERE stage_id = ${stageId}`;

# Query to remove all items from a stage.
#
# + stageId - Stage ID
# + return - Delete query
isolated function clearStageItemsQuery(int stageId) returns sql:ParameterizedQuery =>
    `DELETE FROM journey_stage_item WHERE stage_id = ${stageId}`;

# Query to place an item in a stage.
#
# + stageId - Stage ID
# + position - Position within the stage
# + item - Item to place
# + email - Who placed it
# + return - Insert query
isolated function addStageItemQuery(int stageId, int position, types:StageItemInput item, string email)
        returns sql:ParameterizedQuery => `
    INSERT INTO journey_stage_item (stage_id, content_id, item_order, note, is_slide, added_by)
    VALUES (${stageId}, ${item.contentId}, ${position}, ${item.note}, ${item.isSlide}, ${email})`;

# Query to find a product's ID by code, deleted or not (codes are never reused).
#
# + code - Product code
# + return - Query
isolated function productCodeExistsQuery(string code) returns sql:ParameterizedQuery =>
    `SELECT product_id FROM product WHERE code = ${code} FOR UPDATE`;

# Query to add a product at the end of the list.
#
# + product - Product to add
# + email - Who added it
# + return - Insert query
isolated function addProductQuery(types:ProductCreate product, string email) returns sql:ParameterizedQuery => `
    INSERT INTO product (code, name, short_name, description, scene, accent, display_order, status, created_by)
    SELECT ${product.code}, ${product.name}, ${product.shortName}, ${product.description}, ${product.scene},
        ${product.accent}, COALESCE(MAX(display_order), 0) + 1, ${product.status}, ${email}
    FROM product WHERE is_deleted = false`;

# Query to give a new product the template's stages.
#
# + productId - Product ID
# + email - Who added the product
# + return - Insert query
isolated function copyTemplateStagesQuery(int productId, string email) returns sql:ParameterizedQuery => `
    INSERT INTO journey_stage (product_id, stage_key, display_number, title, stage_order, internal_only, created_by)
    SELECT ${productId}, stage_key, display_number, title, stage_order, internal_only, ${email}
    FROM journey_stage_template
    ORDER BY stage_order`;

# Query to save a product's details.
#
# + productId - Product ID
# + product - Values to store
# + email - Who made the change
# + return - Update query
isolated function updateProductQuery(int productId, ProductValues product, string email)
        returns sql:ParameterizedQuery => `
    UPDATE product SET
        name = ${product.name},
        short_name = ${product.shortName},
        description = ${product.description},
        scene = ${product.scene},
        accent = ${product.accent},
        status = ${product.status},
        updated_by = ${email}
    WHERE product_id = ${productId}`;

# Query to remove a product. Its items keep existing but lose the product.
#
# + productId - Product ID
# + email - Who removed it
# + return - Update query
isolated function deleteProductQuery(int productId, string email) returns sql:ParameterizedQuery =>
    `UPDATE product SET is_deleted = true, updated_by = ${email} WHERE product_id = ${productId}`;

# Query to clear the product from its Library items.
#
# + productId - Product ID
# + return - Update query
isolated function clearContentProductQuery(int productId) returns sql:ParameterizedQuery =>
    `UPDATE content SET product_id = NULL, updated_on = updated_on WHERE product_id = ${productId}`;

# Query to count a live Library item, holding a shared lock on it so it cannot be deleted before the transaction ends.
#
# + contentId - Content ID
# + return - Query
isolated function liveContentLockedQuery(int contentId) returns sql:ParameterizedQuery => `
    SELECT COUNT(*) FROM content WHERE content_id = ${contentId} AND COALESCE(is_deleted, 0) = 0 FOR SHARE`;

# Query to list live product codes in display order.
#
# + return - Query
isolated function liveProductCodesQuery() returns sql:ParameterizedQuery =>
    `SELECT code FROM product WHERE is_deleted = false ORDER BY display_order, name FOR UPDATE`;

# Query to set a product's position.
#
# + code - Product code
# + position - Position
# + return - Update query
isolated function setProductOrderQuery(string code, int position) returns sql:ParameterizedQuery =>
    `UPDATE product SET display_order = ${position} WHERE code = ${code} AND is_deleted = false`;

# Query to list the sections written for a product's journey.
#
# + productId - Product ID
# + return - Section query
isolated function getJourneySectionsQuery(int productId) returns sql:ParameterizedQuery => `
    SELECT
        sec.stage_id AS stageId,
        sec.section_id AS sectionId,
        sec.title,
        CAST(sec.block AS CHAR) AS block,
        sec.section_order AS sectionOrder
    FROM journey_section sec
    JOIN journey_stage s ON s.stage_id = sec.stage_id
    WHERE s.product_id = ${productId}
    ORDER BY s.stage_order, sec.section_order, sec.section_id`;

# Query to remove all written sections from a stage.
#
# + stageId - Stage ID
# + return - Delete query
isolated function clearStageSectionsQuery(int stageId) returns sql:ParameterizedQuery =>
    `DELETE FROM journey_section WHERE stage_id = ${stageId}`;

# Query to list the IDs of a stage's written sections.
#
# + stageId - Stage ID
# + return - Query
isolated function stageSectionIdsQuery(int stageId) returns sql:ParameterizedQuery =>
    `SELECT section_id FROM journey_section WHERE stage_id = ${stageId} FOR UPDATE`;

# Query to remove one written section of a stage.
#
# + stageId - Stage ID
# + sectionId - Section ID
# + return - Query
isolated function removeJourneySectionQuery(int stageId, int sectionId) returns sql:ParameterizedQuery =>
    `DELETE FROM journey_section WHERE stage_id = ${stageId} AND section_id = ${sectionId}`;

# Query to change a written section in place, keeping who wrote it and when.
#
# + stageId - Stage ID
# + sectionId - Section ID
# + position - Position within the stage
# + title - Section title
# + block - The block as JSON text
# + email - Who changed it
# + return - Query
isolated function updateJourneySectionQuery(int stageId, int sectionId, int position, string title, string block,
        string email) returns sql:ParameterizedQuery => `
    UPDATE journey_section
    SET section_order = ${position}, title = ${title}, block = ${block}, updated_by = ${email}
    WHERE stage_id = ${stageId} AND section_id = ${sectionId}`;

# Query to list the content IDs in a stage's materials.
#
# + stageId - Stage ID
# + return - Query
isolated function stageItemContentIdsQuery(int stageId) returns sql:ParameterizedQuery =>
    `SELECT content_id FROM journey_stage_item WHERE stage_id = ${stageId} FOR UPDATE`;

# Query to remove one item from a stage.
#
# + stageId - Stage ID
# + contentId - Content ID
# + return - Query
isolated function removeStageItemQuery(int stageId, int contentId) returns sql:ParameterizedQuery =>
    `DELETE FROM journey_stage_item WHERE stage_id = ${stageId} AND content_id = ${contentId}`;

# Query to change an item's place and note in a stage, keeping who added it and when.
#
# + stageId - Stage ID
# + position - Position within the stage
# + item - The item
# + return - Query
isolated function updateStageItemQuery(int stageId, int position, types:StageItemInput item)
        returns sql:ParameterizedQuery => `
    UPDATE journey_stage_item SET item_order = ${position}, note = ${item.note}, is_slide = ${item.isSlide}
    WHERE stage_id = ${stageId} AND content_id = ${item.contentId}`;

# Query to add a written section to a stage.
#
# + stageId - Stage ID
# + position - Position within the stage
# + title - Section title
# + block - The block as JSON text
# + email - Who wrote it
# + return - Insert query
isolated function addJourneySectionQuery(int stageId, int position, string title, string block, string email)
        returns sql:ParameterizedQuery => `
    INSERT INTO journey_section (stage_id, section_order, title, block, created_by, updated_by)
    VALUES (${stageId}, ${position}, ${title}, ${block}, ${email}, ${email})`;

# Query to find a product's ID by code, whatever its status.
#
# + code - Product code
# + return - Query
isolated function liveProductIdQuery(string code) returns sql:ParameterizedQuery =>
    `SELECT product_id FROM product WHERE code = ${code} AND is_deleted = false FOR UPDATE`;

# Query to list a product's stage keys in order, locking them.
#
# + productId - Product ID
# + return - Query
isolated function stageKeysQuery(int productId) returns sql:ParameterizedQuery =>
    `SELECT stage_key FROM journey_stage WHERE product_id = ${productId} ORDER BY stage_order, stage_id FOR UPDATE`;

# Query to add a stage at a position of a journey.
#
# + productId - Product ID
# + stage - The stage
# + position - Position in the journey
# + email - Who added it
# + return - Insert query
isolated function addStageQuery(int productId, types:StageCreate stage, int position, string email)
        returns sql:ParameterizedQuery => `
    INSERT INTO journey_stage (product_id, stage_key, display_number, title, question, internal_only, stage_order, created_by, updated_by)
    VALUES (${productId}, ${stage.'key}, ${stage.number}, ${stage.title}, ${stage.question}, ${stage.internalOnly}, ${position}, ${email}, ${email})`;

# Query to remove a stage, with its items and sections.
#
# + productId - Product ID
# + stageKey - Stage key
# + return - Delete query
isolated function deleteStageQuery(int productId, string stageKey) returns sql:ParameterizedQuery =>
    `DELETE FROM journey_stage WHERE product_id = ${productId} AND stage_key = ${stageKey}`;

# Query to set a stage's position.
#
# + productId - Product ID
# + stageKey - Stage key
# + position - Position
# + return - Update query
isolated function setStageOrderQuery(int productId, string stageKey, int position) returns sql:ParameterizedQuery =>
    `UPDATE journey_stage SET stage_order = ${position} WHERE product_id = ${productId} AND stage_key = ${stageKey}`;

# Query to list the Library items of a product, newest first, with their Library details.
# Deleted items are left out, and so are hidden ones unless the caller is a Sales Admin.
#
# + productId - Product ID
# + isUser - Whether the caller is not a Sales Admin
# + 'limit - Items on a page
# + offset - Items to skip
# + return - Item query
isolated function getProductContentsQuery(int productId, boolean isUser, int 'limit, int offset)
        returns sql:ParameterizedQuery => `
    SELECT
        c.content_id AS contentId,
        c.description AS name,
        COALESCE(c.content_type, '') AS contentType,
        c.content_sub_type AS contentSubtype,
        c.content_link AS contentLink,
        c.thumbnail,
        c.note,
        c.tags,
        p.code AS productCode,
        CASE WHEN ${isUser} AND t.status <> 'PUBLISHED' THEN NULL ELSE t.code END AS topicCode,
        (
            SELECT COUNT(*)
            FROM content_like cl
            WHERE cl.content_id = c.content_id AND cl.status = true
        ) AS likesCount,
        (
            SELECT COUNT(*)
            FROM comment cmt
            WHERE cmt.content_id = c.content_id AND cmt.is_deleted = false
        ) AS commentCount,
        COALESCE(c.created_on, c.updated_on, TIMESTAMP('1970-01-01')) AS createdOn,
        c.updated_on AS updatedOn,
        c.last_verified_on AS lastVerifiedOn
    FROM content c
    JOIN product p ON p.product_id = c.product_id AND p.is_deleted = false
    LEFT JOIN topic t ON t.topic_id = c.topic_id AND t.is_deleted = false
    WHERE c.product_id = ${productId}
        AND COALESCE(c.is_deleted, 0) = 0
        AND (CASE WHEN ${isUser} THEN c.is_visible = 1 ELSE true END)
    ORDER BY COALESCE(c.created_on, c.updated_on, TIMESTAMP('1970-01-01')) DESC, c.content_id DESC
    LIMIT ${'limit} OFFSET ${offset}`;

# Query to count the Library items of a product that the caller may see.
#
# + productId - Product ID
# + isUser - Whether the caller is not a Sales Admin
# + return - Count query
isolated function countProductContentsQuery(int productId, boolean isUser) returns sql:ParameterizedQuery => `
    SELECT COUNT(*)
    FROM content c
    WHERE c.product_id = ${productId}
        AND COALESCE(c.is_deleted, 0) = 0
        AND (CASE WHEN ${isUser} THEN c.is_visible = 1 ELSE true END)`;
