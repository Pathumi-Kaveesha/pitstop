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

import pitstop.entity;
import pitstop.types;

import ballerina/sql;

# Create a route path.
#
# + route - Route details
# + return - SQL parameterized query
isolated function addRoutePathQuery(RoutePayload route) returns sql:ParameterizedQuery {
    types:CustomTheme? customPageTheme = route.customPageTheme;
    string? stylingInfo = customPageTheme is types:CustomTheme ? customPageTheme.toJsonString() : ();
    return `
    INSERT INTO
        route (parent_id, label, thumbnail, description, title, menu_item, styling_info)
    VALUES (
        ${route.parentId},
        ${route.label},
        ${route.thumbnail},
        ${route.description},
        ${route.title},
        ${route.menuItem},
        ${stylingInfo}
    );
`;
}

# Query to get user by ID.
#
# + userId - User ID
# + return - SQL parameterized query
isolated function getUserByIdQuery(int userId) returns sql:ParameterizedQuery => `
    SELECT
        user_id AS userId,
        email,
        thumbnail,
        first_name AS firstName,
        last_name AS lastName
    FROM user
    WHERE user_id = ${userId}
`;

# Query to get all routes in a flat structure.
#
# + return - SQL parameterized query
isolated function getAllRoutesFlatQuery() returns sql:ParameterizedQuery =>
`
    SELECT 
        route_id, 
        parent_id, 
        route_path, 
        menu_item, 
        route_order, 
        title, 
        thumbnail, 
        description, 
        isVisible,
        isRouteVisible
     FROM 
        route
     WHERE 
        is_deleted = false
     ORDER BY parent_id, route_order
`;

# Query to update child route paths when a route path is updated.
#
# + routeId - Route ID of the updated route
# + newPath - New path of the updated route
# + return - SQL parameterized query
isolated function updateChildRoutePathsQuery(int routeId, string newPath) returns sql:ParameterizedQuery =>
`
    UPDATE
        route
    SET
        route_path = CONCAT(
            (CASE WHEN ${newPath} = '/' THEN '' ELSE ${newPath} END),
            SUBSTRING(
                route_path,
                LENGTH((
                    SELECT old_path FROM (
                        SELECT CASE WHEN route_path = '/' THEN '' ELSE route_path END AS old_path
                        FROM route
                        WHERE route_id = ${routeId}
                          AND is_deleted = false
                    ) AS r
                )) + 1
            )
        )
    WHERE
        route_path LIKE CONCAT(
            (
                SELECT old_path FROM (
                    SELECT CASE WHEN route_path = '/' THEN '' ELSE route_path END AS old_path
                    FROM route
                    WHERE route_id = ${routeId}
                      AND is_deleted = false
                ) AS r2
            ),
            '/%'
        )
        AND is_deleted = false
`;

# Query to update route.
#
# + routeId - Route ID to update
# + payload - Route data to change
# + return - SQL parameterized query
isolated function updateRouteQuery(int? routeId, types:UpdateRoutePayload payload)
    returns sql:ParameterizedQuery[] {

    sql:ParameterizedQuery[] sqlQueries = [];

    //Normal field updates 
    if payload.title is string {
        sqlQueries.push(`title = ${payload.title}`);
    }

    if payload.description is string {
        sqlQueries.push(`description = ${payload.description}`);
    }

    if payload.thumbnail is string {
        sqlQueries.push(`thumbnail = ${payload.thumbnail}`);
    }

    if payload.menuItem is string {
        sqlQueries.push(`menu_item = ${payload.menuItem}`);
    }

    if payload.isVisible is boolean {
        sqlQueries.push(`isVisible = ${payload.isVisible}`);
    }

    if payload.customPageTheme is types:CustomTheme {
        sqlQueries.push(`styling_info = ${payload.customPageTheme.toJsonString()}`);
    }

    if payload.isRouteVisible is boolean {
        sqlQueries.push(`isRouteVisible = ${payload.isRouteVisible}`);
    }

    if payload.label is string {
        sqlQueries.push(`label = ${payload.label}`);
    }

    if payload.routePath is string {
        sqlQueries.push(`route_path = ${payload.routePath}`);
    }

    //Reordering
    sql:ParameterizedQuery? reorderClause = ();
    sql:ParameterizedQuery[] reorderIds = [];
    var reorderRoutes = payload.reorderRoutes;

    if reorderRoutes is types:ReorderRouteItem[] && reorderRoutes.length() > 0 {
        sql:ParameterizedQuery[] caseWhen = [];
        foreach var route in reorderRoutes {
            caseWhen.push(`WHEN route_id = ${route.routeId} THEN ${route.routeOrder} `);
            reorderIds.push(`${route.routeId}`);
        }
        caseWhen.push(` END`);
        reorderClause = sql:queryConcat(`route_order = CASE `, ...caseWhen);
    }

    if sqlQueries.length() == 0 && reorderClause is () {
        sql:ParameterizedQuery[] emptyResult = [];
        emptyResult.push(`SELECT 0 WHERE FALSE`);
        return emptyResult;
    }

    sql:ParameterizedQuery[] queries = [];

    if sqlQueries.length() > 0 && routeId is int {
        sql:ParameterizedQuery fieldQuery = `UPDATE route SET `;
        boolean isFirst = true;

        foreach var clause in sqlQueries {
            if !isFirst {
                fieldQuery = sql:queryConcat(fieldQuery, `, `);
            }
            fieldQuery = sql:queryConcat(fieldQuery, clause);
            isFirst = false;
        }

        if payload.isRouteVisible is boolean {
            fieldQuery = sql:queryConcat(fieldQuery, ` 
        WHERE (route_id = ${routeId} OR parent_id = ${routeId}) AND is_deleted = false`);
        } else {
            fieldQuery = sql:queryConcat(fieldQuery, ` 
        WHERE route_id = ${routeId} AND is_deleted = false`);
        }
        queries.push(fieldQuery);
    }

    if reorderClause is sql:ParameterizedQuery {
        sql:ParameterizedQuery reorderQuery = `UPDATE route SET `;
        reorderQuery = sql:queryConcat(reorderQuery, reorderClause);

        sql:ParameterizedQuery idList = reorderIds[0];
        foreach int i in 1 ..< reorderIds.length() {
            idList = sql:queryConcat(idList, `, `, reorderIds[i]);
        }

        reorderQuery = sql:queryConcat(reorderQuery, ` 
        WHERE route_id IN (`, idList, `) AND is_deleted = false`);
        queries.push(reorderQuery);
    }

    if queries.length() == 0 {
        queries.push(`SELECT 0 WHERE FALSE`);
    }

    return queries;
}

# Query to add a unified content (section or route content).
#
# + content - Content payload (with either sectionId or routeId)
# + createdBy - User email who created the content
# + includeTranscript - Whether to include the transcript_link column
# + return - SQL parameterized query
isolated function addContentQuery(types:ContentPayload content, string createdBy, boolean includeTranscript)
    returns sql:ParameterizedQuery {
    // transcript_link only exists after the Smart Search migration
    sql:ParameterizedQuery transcriptColumn = includeTranscript ? `transcript_link, ` : ``;
    sql:ParameterizedQuery transcriptValue = includeTranscript ? `${content.transcriptLink}, ` : ``;
    return sql:queryConcat(`
        INSERT INTO content(
            section_id, 
            route_id,
            content_link, 
            `, transcriptColumn, `content_type, 
            content_sub_type,
            description, 
            thumbnail, 
            styling_info, 
            is_deleted, 
            created_by, 
            updated_by, 
            last_verified_by,
            note,
            tags,
            is_reused
        ) 
        VALUES (
            ${content.sectionId}, 
            ${content.routeId},
            ${content.contentLink},
            `, transcriptValue, `${content.contentType},
            ${content.contentSubtype},
            ${content.description},
            ${content.thumbnail},
            ${(content.customContentTheme is types:CustomTheme) ? content.customContentTheme.toJsonString() : ()},
            ${content.isDeleted},
            ${createdBy},
            ${createdBy},
            ${createdBy},
            ${content.note},
            ${content.tags},
            ${content.isReused}
        )
    `);
}

# Query to add comment.
#
# + comment - Comment details
# + return - SQL parameterized query
isolated function addCommentQuery(types:Comment comment) returns sql:ParameterizedQuery => `
    INSERT INTO 
        comment(content_id, comment, user_id, is_deleted)
    VALUES(
        ${comment.contentId},
        ${comment.comment},
        ${comment.userId},
        false
    )
`;

# Query to get content ID for given content details.
#
# + contentLink - Link of the content
# + contentType - Type of the content
# + contentId - Content ID of the content
# + sectionId - Section ID of the content
# + routeId - Route ID of the content
# + return - SQL parameterized query
isolated function getContentIdQuery(string? contentLink, string? contentType, int? sectionId, int? contentId,
        int? routeId = ())
    
    returns sql:ParameterizedQuery {

    sql:ParameterizedQuery query = `
        SELECT
            content_id
        FROM
            content
        WHERE
            is_deleted = false
    `;

    if contentId is int {
        return sql:queryConcat(query, ` AND content_id = ${contentId}`);
    } else if contentType is string && contentLink is string && sectionId is int {
        return sql:queryConcat(query, ` AND content_type = ${contentType} 
            AND content_link = ${contentLink} 
            AND section_id = ${sectionId}`
            );
    } else if contentType is string && contentLink is string && routeId is int {
        return sql:queryConcat(query, ` AND content_type = ${contentType} 
            AND content_link = ${contentLink} 
            AND route_id = ${routeId}`
            );
    }
    return query;
}

# Query to insert a user activity log into the user_activity_logs table with normalized email and region.
#
# + event - Analytics event payload
# + return - SQL parameterized query
isolated function logUserActivityQuery(types:AnalyticsEvent event) returns sql:ParameterizedQuery {
    string normalizedEmail = event.userEmail.trim().toLowerAscii();
    string? rawRegion = event.region;
    string? normalizedRegion = rawRegion is string ? rawRegion.trim() : ();

    return `
        INSERT INTO user_activity_logs (
            user_email,
            user_name,
            department,
            region,
            event_type,
            content_id,
            session_id,
            metadata
        ) VALUES (
            ${normalizedEmail},
            ${event.userName},
            ${event.department},
            ${normalizedRegion},
            ${event.eventType},
            ${event.contentId},
            ${event.sessionId},
            ${(event.metadata is ()) ? () : event.metadata.toJsonString()}
        )
    `;
}

# Dynamic query to fetch content metrics with preview vs outlink clicks, total & unique views, and full completions.
#
# + filter - Analytics filter parameters including dates, region, user email, and sortBy
# + return - SQL parameterized query
isolated function getTopContentQuery(types:AnalyticsFilter filter) returns sql:ParameterizedQuery {
    int tzOffset = getValidatedTzOffset(filter.timezoneOffsetMinutes);

    sql:ParameterizedQuery query = `
        WITH RECURSIVE LiveRoutes AS (
            -- A page is live only if it and every page above it is neither deleted nor hidden.
            -- The top-level pages sit under the home page, whose own visibility does not hide them.
            SELECT route_id
            FROM route
            WHERE COALESCE(is_deleted, 0) = 0 AND COALESCE(isRouteVisible, 1) = 1
              AND (parent_id IS NULL OR parent_id IN (SELECT route_id FROM route WHERE parent_id IS NULL))
            UNION
            SELECT child.route_id
            FROM route child
            JOIN LiveRoutes lr ON child.parent_id = lr.route_id
            WHERE COALESCE(child.is_deleted, 0) = 0 AND COALESCE(child.isRouteVisible, 1) = 1
        ),
        BaseContentLogs AS (
            SELECT 
                CAST(l.content_id AS SIGNED) as contentId,
                COALESCE(c.description, CONCAT('Content #', l.content_id)) as title,
                l.user_email,
                l.user_name,
                l.event_type,
                l.metadata
            FROM user_activity_logs l
            JOIN content c ON c.content_id = l.content_id
            LEFT JOIN section s ON s.section_id = c.section_id
            LEFT JOIN route r ON r.route_id = s.route_id
            LEFT JOIN route parent_r ON parent_r.route_id = r.parent_id
            WHERE UPPER(l.event_type) IN ('VIEW', 'PREVIEW', 'CARD_VIEW', 'COMPLETION', 'ENGAGEMENT')
              AND l.content_id IS NOT NULL
              -- Only content that still exists, is not deleted or hidden, and sits on a live section and page
              AND COALESCE(c.is_deleted, 0) = 0
              AND COALESCE(c.is_visible, 1) = 1
              AND (c.section_id IS NOT NULL OR c.route_id IS NOT NULL)
              AND (c.section_id IS NULL OR (s.section_id IS NOT NULL AND COALESCE(s.is_deleted, 0) = 0
                   AND s.route_id IN (SELECT route_id FROM LiveRoutes)))
              AND (c.route_id IS NULL OR c.route_id IN (SELECT route_id FROM LiveRoutes))
    `;

    query = sql:queryConcat(query, buildDateRangePredicates(filter.startDate, filter.endDate, tzOffset));
    query = sql:queryConcat(query, buildNonAdminPredicate());
    query = sql:queryConcat(query, buildRegionPredicate(filter.region), buildTeamPredicate(filter.team));
    query = sql:queryConcat(query, buildUserEmailPredicate(filter.userEmail));
    query = sql:queryConcat(query, buildPageRoutePredicate(filter.pageRoute));
    query = sql:queryConcat(query, buildContentIdPredicate(filter.contentId));

    query = sql:queryConcat(query, `
        ),
        DistinctContentUsers AS (
            SELECT 
                contentId,
                user_email,
                COALESCE(MAX(NULLIF(user_name, '')), user_email) as user_name
            FROM BaseContentLogs
            WHERE UPPER(event_type) IN ('VIEW', 'PREVIEW', 'CARD_VIEW')
              AND user_email IS NOT NULL AND user_email != ''
            GROUP BY contentId, user_email
        ),
        ContentUsersAgg AS (
            SELECT 
                contentId,
                JSON_ARRAYAGG(JSON_OBJECT('email', user_email, 'name', user_name)) as uniqueVisitorDetails
            FROM DistinctContentUsers
            GROUP BY contentId
        )
        SELECT 
            l.contentId as contentId,
            l.title as title,
            CAST(COALESCE(SUM(CASE 
                WHEN LOWER(JSON_UNQUOTE(JSON_EXTRACT(l.metadata, '$.source'))) LIKE '%preview%' 
                     AND (
                         LOWER(JSON_UNQUOTE(JSON_EXTRACT(l.metadata, '$.verifiedView'))) = 'true'
                         OR CAST(COALESCE(JSON_EXTRACT(l.metadata, '$.activeDwellSeconds'), 0) AS SIGNED) >= 10
                     )
                THEN 1 ELSE 0 
            END), 0) AS SIGNED) as previewClicks,
            CAST(COALESCE(SUM(CASE 
                WHEN LOWER(JSON_UNQUOTE(JSON_EXTRACT(l.metadata, '$.source'))) LIKE '%open_in_new%' 
                     OR LOWER(JSON_UNQUOTE(JSON_EXTRACT(l.metadata, '$.source'))) LIKE '%outlink%'
                THEN 1 ELSE 0 
            END), 0) AS SIGNED) as outlinkClicks,
            -- A view is an opening. The record saved when someone clicks Open in New Window after the view was already counted
            -- (source modal_open_in_new_tab) is a new-tab click, counted under outlinks, and not a second view.
            CAST(SUM(CASE WHEN UPPER(l.event_type) IN ('VIEW', 'PREVIEW', 'CARD_VIEW')
                           AND COALESCE(LOWER(JSON_UNQUOTE(JSON_EXTRACT(l.metadata, '$.source'))), '') <> 'modal_open_in_new_tab' THEN 1 ELSE 0 END) AS SIGNED) as totalViews,
            CAST(COUNT(DISTINCT CASE WHEN UPPER(l.event_type) IN ('VIEW', 'PREVIEW', 'CARD_VIEW') THEN l.user_email END) AS SIGNED) as uniqueViews,
            COALESCE(MAX(cua.uniqueVisitorDetails), JSON_ARRAY()) as uniqueVisitorDetails,
            CAST(COUNT(DISTINCT CASE 
                WHEN LOWER(JSON_UNQUOTE(JSON_EXTRACT(l.metadata, '$.completed'))) = 'true' 
                THEN l.user_email 
            END) AS SIGNED) as fullCompletions
        FROM BaseContentLogs l
        LEFT JOIN ContentUsersAgg cua ON cua.contentId = l.contentId
        GROUP BY l.contentId, l.title
    `);

    string rawSort = filter.sortBy ?: "totalViews";
    string sortMetric = rawSort.trim().toLowerAscii();

    if sortMetric == "uniqueviews" {
        query = sql:queryConcat(query, ` ORDER BY uniqueViews DESC, totalViews DESC LIMIT 10`);
    } else {
        query = sql:queryConcat(query, ` ORDER BY totalViews DESC, uniqueViews DESC LIMIT 10`);
    }

    return query;
}

# Dynamic query to fetch top 10 users for the leaderboard ranked by total actions, visits, or average time spent.
# Excludes admin and analytics viewer users dynamically via the isAdmin and isAnalyticsViewer flags stored in JSON metadata.
#
# + filter - Analytics filter parameters including dates, region, user email, page route, and sortBy
# + return - Constructed SQL parameterized query
isolated function getUserLeaderboardQuery(types:AnalyticsFilter filter) returns sql:ParameterizedQuery {
    int tzOffset = getValidatedTzOffset(filter.timezoneOffsetMinutes);

    sql:ParameterizedQuery query = `
        WITH DeduplicatedLogs AS (
            SELECT 
                l.id,
                l.user_email,
                l.user_name,
                l.department,
                l.region,
                l.event_type,
                l.session_id,
                l.content_id,
                l.metadata,
                l.event_timestamp,
                COALESCE(
                    JSON_UNQUOTE(JSON_EXTRACT(l.metadata, '$.eventId')), 
                    CAST(l.id AS CHAR)
                ) as dedupeEventId,
                GREATEST(CAST(COALESCE(JSON_EXTRACT(l.metadata, '$.durationSeconds'), 0) AS SIGNED), 0) as durationSecs,
                IF(COALESCE(JSON_UNQUOTE(JSON_EXTRACT(l.metadata, '$.isRunningTotal')), 'false') = 'true', 1, 0) as isRunningTotal,
                -- isFollowUp: the view record saved by a new-tab click after the view was already counted. The click is also saved as an
                -- engagement record, so this one is left out of the actions to count the click once.
                IF(UPPER(l.event_type) IN ('VIEW', 'PREVIEW', 'CARD_VIEW')
                     AND COALESCE(LOWER(JSON_UNQUOTE(JSON_EXTRACT(l.metadata, '$.source'))), '') = 'modal_open_in_new_tab', 1, 0) as isFollowUp
            FROM user_activity_logs l
            LEFT JOIN content c ON c.content_id = l.content_id
            LEFT JOIN section s ON s.section_id = c.section_id
            LEFT JOIN route r ON r.route_id = s.route_id
            LEFT JOIN route parent_r ON parent_r.route_id = r.parent_id
            WHERE COALESCE(JSON_UNQUOTE(JSON_EXTRACT(l.metadata, '$.isAdmin')), 'false') != 'true'
                AND COALESCE(JSON_UNQUOTE(JSON_EXTRACT(l.metadata, '$.isAnalyticsViewer')), 'false') != 'true'
    `;

    query = sql:queryConcat(query, buildDateRangePredicates(filter.startDate, filter.endDate, tzOffset));
    query = sql:queryConcat(query, buildRegionPredicate(filter.region), buildTeamPredicate(filter.team));
    query = sql:queryConcat(query, buildUserEmailPredicate(filter.userEmail));
    query = sql:queryConcat(query, buildPageRoutePredicate(filter.pageRoute));

    query = sql:queryConcat(query, `
        ),
        LogVisitGaps AS (
            SELECT 
                dl.*,
                CASE WHEN LAG(dl.event_timestamp) OVER (PARTITION BY dl.user_email ORDER BY dl.event_timestamp, dl.id) IS NULL
                          OR TIMESTAMPDIFF(SECOND, LAG(dl.event_timestamp) OVER (PARTITION BY dl.user_email ORDER BY dl.event_timestamp, dl.id), dl.event_timestamp) > ${VISIT_GAP_SECONDS}
                     THEN 1 ELSE 0 END as newVisit
            FROM DeduplicatedLogs dl
        ),
        LogVisits AS (
            SELECT 
                g.*,
                CONCAT(g.user_email, '#', CAST(SUM(g.newVisit) OVER (PARTITION BY g.user_email ORDER BY g.event_timestamp, g.id) AS SIGNED)) as visitKey
            FROM LogVisitGaps g
        ),
        UniqueSessionTimes AS (
            SELECT 
                user_email,
                dedupeEventId,
                CASE WHEN MAX(isRunningTotal) = 1 THEN MAX(durationSecs) ELSE SUM(durationSecs) END as durationSecs
            FROM DeduplicatedLogs
            WHERE UPPER(event_type) = 'SESSION_TIME'
            GROUP BY user_email, dedupeEventId
        ),
        UserTimeSummary AS (
            SELECT 
                user_email,
                SUM(durationSecs) as totalTimeSpent
            FROM UniqueSessionTimes
            GROUP BY user_email
        )
        SELECT 
            d.user_email as userEmail,
            COALESCE(NULLIF(MAX(d.user_name), ''), d.user_email) as userName,
            COALESCE(NULLIF(MAX(d.department), ''), 'N/A') as department,
            COALESCE(NULLIF(MAX(d.region), ''), 'N/A') as region,
            CAST(COUNT(DISTINCT d.visitKey) AS SIGNED) as visits,
            CAST(SUM(CASE WHEN UPPER(d.event_type) != 'SESSION_TIME' AND d.isFollowUp = 0 THEN 1 ELSE 0 END) AS SIGNED) as actions,
            CAST(COALESCE(
                MAX(uts.totalTimeSpent) / NULLIF(COUNT(DISTINCT d.visitKey), 0), 
                0
            ) AS SIGNED) as avgTimeSpentSeconds
        FROM LogVisits d
        LEFT JOIN UserTimeSummary uts ON uts.user_email = d.user_email
        GROUP BY d.user_email
    `);

    string rawSort = filter.sortBy ?: "actions";
    string sortMetric = rawSort.trim().toLowerAscii();

    if sortMetric == "visits" {
        query = sql:queryConcat(query, ` ORDER BY visits DESC, actions DESC, avgTimeSpentSeconds DESC LIMIT 10`);
    } else if sortMetric == "avgtimespentseconds" || sortMetric == "avgtimespent" {
        query = sql:queryConcat(query, ` ORDER BY avgTimeSpentSeconds DESC, actions DESC, visits DESC LIMIT 10`);
    } else {
        query = sql:queryConcat(query, ` ORDER BY actions DESC, visits DESC, avgTimeSpentSeconds DESC LIMIT 10`);
    }

    return query;
}

# Query to fetch global team performance metrics with route filtering, deduplication guard, and dynamic sorting.
#
# + filter - Applied time range, user, regional, route, and sortBy filters
# + return - Constructed SQL parameterized query
isolated function getRegionalTimeSpentQuery(types:AnalyticsFilter filter) returns sql:ParameterizedQuery {
    int tzOffset = getValidatedTzOffset(filter.timezoneOffsetMinutes);

    sql:ParameterizedQuery query = `
        WITH BaseLogs AS (
            SELECT 
                UPPER(l.region) as region,
                l.id,
                l.event_timestamp,
                l.user_email,
                l.user_name,
                l.session_id,
                l.event_type,
                COALESCE(
                    JSON_UNQUOTE(JSON_EXTRACT(l.metadata, '$.eventId')), 
                    CAST(l.id AS CHAR)
                ) as dedupeEventId,
                GREATEST(CAST(COALESCE(JSON_EXTRACT(l.metadata, '$.durationSeconds'), 0) AS SIGNED), 0) as durationSecs,
                IF(COALESCE(JSON_UNQUOTE(JSON_EXTRACT(l.metadata, '$.isRunningTotal')), 'false') = 'true', 1, 0) as isRunningTotal,
                -- isFollowUp: the view record saved by a new-tab click after the view was already counted. The click is also saved as an
                -- engagement record, so this one is left out of the actions to count the click once.
                IF(UPPER(l.event_type) IN ('VIEW', 'PREVIEW', 'CARD_VIEW')
                     AND COALESCE(LOWER(JSON_UNQUOTE(JSON_EXTRACT(l.metadata, '$.source'))), '') = 'modal_open_in_new_tab', 1, 0) as isFollowUp
            FROM user_activity_logs l
            LEFT JOIN content c ON c.content_id = l.content_id
            LEFT JOIN section s ON s.section_id = c.section_id
            LEFT JOIN route r ON r.route_id = s.route_id
            LEFT JOIN route parent_r ON parent_r.route_id = r.parent_id
            WHERE UPPER(l.region) IN ('NA', 'ME', 'APAC', 'AFRICA', 'LATAM', 'LATAM REGION', 'EU', 'UK', 'SALES DEVELOPMENT', 'UK & EU')
    `;

    query = sql:queryConcat(query, buildDateRangePredicates(filter.startDate, filter.endDate, tzOffset));
    query = sql:queryConcat(query, buildNonAdminPredicate());
    query = sql:queryConcat(query, buildRegionPredicate(filter.region), buildTeamPredicate(filter.team));
    query = sql:queryConcat(query, buildUserEmailPredicate(filter.userEmail));
    query = sql:queryConcat(query, buildPageRoutePredicate(filter.pageRoute));

    query = sql:queryConcat(query, `
        ),
        RegionVisitGaps AS (
            SELECT 
                bl.*,
                CASE WHEN LAG(bl.event_timestamp) OVER (PARTITION BY bl.user_email ORDER BY bl.event_timestamp, bl.id) IS NULL
                          OR TIMESTAMPDIFF(SECOND, LAG(bl.event_timestamp) OVER (PARTITION BY bl.user_email ORDER BY bl.event_timestamp, bl.id), bl.event_timestamp) > ${VISIT_GAP_SECONDS}
                     THEN 1 ELSE 0 END as newVisit
            FROM BaseLogs bl
        ),
        RegionVisits AS (
            SELECT 
                g.*,
                CONCAT(g.user_email, '#', CAST(SUM(g.newVisit) OVER (PARTITION BY g.user_email ORDER BY g.event_timestamp, g.id) AS SIGNED)) as visitKey
            FROM RegionVisitGaps g
        ),
        DeduplicatedSessionTimes AS (
            SELECT 
                region,
                user_email,
                dedupeEventId,
                CASE WHEN MAX(isRunningTotal) = 1 THEN MAX(durationSecs) ELSE SUM(durationSecs) END as totalDuration
            FROM BaseLogs
            WHERE UPPER(event_type) = 'SESSION_TIME'
            GROUP BY region, user_email, dedupeEventId
        ),
        RegionalTimeSummary AS (
            SELECT 
                region,
                SUM(totalDuration) as totalTimeSpent
            FROM DeduplicatedSessionTimes
            GROUP BY region
        ),
        DistinctRegionalUsers AS (
            SELECT 
                region,
                user_email,
                COALESCE(MAX(NULLIF(user_name, '')), user_email) as user_name
            FROM BaseLogs
            WHERE user_email IS NOT NULL AND user_email != ''
            GROUP BY region, user_email
        ),
        RegionalUsersAgg AS (
            SELECT 
                region,
                JSON_ARRAYAGG(JSON_OBJECT('email', user_email, 'name', user_name)) as uniqueVisitorDetails
            FROM DistinctRegionalUsers
            GROUP BY region
        )
        SELECT 
            b.region as region,
            CAST(COUNT(DISTINCT b.user_email) AS SIGNED) as uniqueVisits,
            CAST(COUNT(DISTINCT b.visitKey) AS SIGNED) as totalVisits,
            CAST(SUM(CASE WHEN UPPER(b.event_type) != 'SESSION_TIME' AND b.isFollowUp = 0 THEN 1 ELSE 0 END) AS SIGNED) as actions,
            CAST(COALESCE(
                MAX(rts.totalTimeSpent) / NULLIF(COUNT(DISTINCT b.visitKey), 0), 
                0
            ) AS SIGNED) as avgTimeSpentSeconds,
            COALESCE(MAX(rua.uniqueVisitorDetails), JSON_ARRAY()) as uniqueVisitorDetails
        FROM RegionVisits b
        LEFT JOIN RegionalTimeSummary rts ON rts.region = b.region
        LEFT JOIN RegionalUsersAgg rua ON rua.region = b.region
        GROUP BY b.region
    `);

    string rawSort = filter.sortBy ?: "totalVisits";
    string sortMetric = rawSort.trim().toLowerAscii();

    if sortMetric == "uniquevisits" {
        query = sql:queryConcat(query, ` ORDER BY uniqueVisits DESC, totalVisits DESC, actions DESC`);
    } else if sortMetric == "actions" {
        query = sql:queryConcat(query, ` ORDER BY actions DESC, totalVisits DESC, avgTimeSpentSeconds DESC`);
    } else if sortMetric == "avgtimespentseconds" || sortMetric == "avgtimespent" {
        query = sql:queryConcat(query, ` ORDER BY avgTimeSpentSeconds DESC, totalVisits DESC, actions DESC`);
    } else {
        query = sql:queryConcat(query, ` ORDER BY totalVisits DESC, actions DESC, avgTimeSpentSeconds DESC`);
    }

    return query;
}

# Dynamic query to fetch the peak activity hour for each day of the week.
#
# + filter - Analytics filter parameters including dates, region, user email, page route, and timezone offset
# + return - Constructed SQL parameterized query
isolated function getPeakActivityTimesQuery(types:AnalyticsFilter filter) returns sql:ParameterizedQuery {
    int tzOffset = getValidatedTzOffset(filter.timezoneOffsetMinutes);

    sql:ParameterizedQuery query = `
        WITH HourlyStats AS (
            SELECT 
                CASE DAYOFWEEK(DATE_ADD(l.event_timestamp, INTERVAL ${tzOffset} MINUTE))
                    WHEN 1 THEN 'Sunday'
                    WHEN 2 THEN 'Monday'
                    WHEN 3 THEN 'Tuesday'
                    WHEN 4 THEN 'Wednesday'
                    WHEN 5 THEN 'Thursday'
                    WHEN 6 THEN 'Friday'
                    WHEN 7 THEN 'Saturday'
                END as dayOfWeek,
                DAYOFWEEK(DATE_ADD(l.event_timestamp, INTERVAL ${tzOffset} MINUTE)) as dayNum,
                HOUR(DATE_ADD(l.event_timestamp, INTERVAL ${tzOffset} MINUTE)) as peakHour,
                CAST(COUNT(*) AS SIGNED) as visitCount,
                ROW_NUMBER() OVER (
                    PARTITION BY DAYOFWEEK(DATE_ADD(l.event_timestamp, INTERVAL ${tzOffset} MINUTE)) 
                    ORDER BY COUNT(*) DESC, HOUR(DATE_ADD(l.event_timestamp, INTERVAL ${tzOffset} MINUTE)) ASC
                ) as rank_num
            FROM user_activity_logs l
            LEFT JOIN content c ON c.content_id = l.content_id
            LEFT JOIN section s ON s.section_id = c.section_id
            LEFT JOIN route r ON r.route_id = s.route_id
            LEFT JOIN route parent_r ON parent_r.route_id = r.parent_id
            WHERE UPPER(l.event_type) IN ('VIEW', 'PREVIEW', 'CARD_VIEW')
              AND COALESCE(LOWER(JSON_UNQUOTE(JSON_EXTRACT(l.metadata, '$.source'))), '') <> 'modal_open_in_new_tab'
    `;

    query = sql:queryConcat(query, buildDateRangePredicates(filter.startDate, filter.endDate, tzOffset));
    query = sql:queryConcat(query, buildNonAdminPredicate());
    query = sql:queryConcat(query, buildRegionPredicate(filter.region), buildTeamPredicate(filter.team));
    query = sql:queryConcat(query, buildUserEmailPredicate(filter.userEmail));
    query = sql:queryConcat(query, buildPageRoutePredicate(filter.pageRoute));

    return sql:queryConcat(query, `
            GROUP BY dayOfWeek, dayNum, peakHour
        )
        SELECT 
            peakHour,
            dayOfWeek,
            visitCount
        FROM HourlyStats
        WHERE rank_num = 1
        ORDER BY dayNum ASC
    `);
}

# Dynamic query to fetch the content views of every hour of every weekday, for the activity heat map.
#
# + filter - Analytics filter parameters including dates, region, user email, page route, and timezone offset
# + return - Constructed SQL parameterized query
isolated function getActivityHeatmapQuery(types:AnalyticsFilter filter) returns sql:ParameterizedQuery {
    int tzOffset = getValidatedTzOffset(filter.timezoneOffsetMinutes);

    // Grouped by the named columns inside a wrapper, as getPeakActivityTimesQuery does: the time zone is a placeholder, and
    // repeating it in GROUP BY would make the database see the grouped expressions as different from the selected ones.
    sql:ParameterizedQuery query = `
        WITH HourlySlots AS (
            SELECT
                CASE DAYOFWEEK(DATE_ADD(l.event_timestamp, INTERVAL ${tzOffset} MINUTE))
                    WHEN 1 THEN 'Sunday'
                    WHEN 2 THEN 'Monday'
                    WHEN 3 THEN 'Tuesday'
                    WHEN 4 THEN 'Wednesday'
                    WHEN 5 THEN 'Thursday'
                    WHEN 6 THEN 'Friday'
                    WHEN 7 THEN 'Saturday'
                END as dayOfWeek,
                DAYOFWEEK(DATE_ADD(l.event_timestamp, INTERVAL ${tzOffset} MINUTE)) as dayNum,
                HOUR(DATE_ADD(l.event_timestamp, INTERVAL ${tzOffset} MINUTE)) as hourOfDay,
                CAST(COUNT(*) AS SIGNED) as visitCount
            FROM user_activity_logs l
            LEFT JOIN content c ON c.content_id = l.content_id
            LEFT JOIN section s ON s.section_id = c.section_id
            LEFT JOIN route r ON r.route_id = s.route_id
            LEFT JOIN route parent_r ON parent_r.route_id = r.parent_id
            WHERE UPPER(l.event_type) IN ('VIEW', 'PREVIEW', 'CARD_VIEW')
              AND COALESCE(LOWER(JSON_UNQUOTE(JSON_EXTRACT(l.metadata, '$.source'))), '') <> 'modal_open_in_new_tab'
    `;

    query = sql:queryConcat(query, buildDateRangePredicates(filter.startDate, filter.endDate, tzOffset));
    query = sql:queryConcat(query, buildNonAdminPredicate());
    query = sql:queryConcat(query, buildRegionPredicate(filter.region), buildTeamPredicate(filter.team));
    query = sql:queryConcat(query, buildUserEmailPredicate(filter.userEmail));
    query = sql:queryConcat(query, buildPageRoutePredicate(filter.pageRoute));

    return sql:queryConcat(query, `
            GROUP BY dayOfWeek, dayNum, hourOfDay
        )
        SELECT
            dayOfWeek,
            hourOfDay,
            visitCount
        FROM HourlySlots
        ORDER BY dayNum ASC, hourOfDay ASC
    `);
}

# Query to fetch the top searched tags from user activity logs.
# Filters out queries that do not match an existing database tag and normalizes case (e.g. 'ai' -> 'AI').
#
# + filter - Analytics filter parameters including dates, region, user email, and page route
# + return - SQL parameterized query
isolated function getTopSearchesQuery(types:AnalyticsFilter filter) returns sql:ParameterizedQuery {
    int tzOffset = getValidatedTzOffset(filter.timezoneOffsetMinutes);

    sql:ParameterizedQuery query = `
        SELECT 
            t.tag_name as searchTerm,
            CAST(COUNT(*) AS SIGNED) as searchCount,
            CAST(COUNT(DISTINCT l.user_email) AS SIGNED) as uniqueSearchCount
        FROM user_activity_logs l
        INNER JOIN tag t ON (
            t.tag_name = TRIM(JSON_UNQUOTE(JSON_EXTRACT(l.metadata, '$.query')))
            OR t.tag_name = TRIM(JSON_UNQUOTE(JSON_EXTRACT(l.metadata, '$.rawText')))
            OR JSON_CONTAINS(
                COALESCE(JSON_EXTRACT(l.metadata, '$.tagsSelected'), '[]'), 
                JSON_QUOTE(t.tag_name)
            )
        )
        LEFT JOIN content c ON c.content_id = l.content_id
        LEFT JOIN section s ON s.section_id = c.section_id
        LEFT JOIN route r ON r.route_id = s.route_id
        LEFT JOIN route parent_r ON parent_r.route_id = r.parent_id
        WHERE UPPER(l.event_type) = 'SEARCH' 
          AND JSON_EXTRACT(l.metadata, '$.query') IS NOT NULL
          AND COALESCE(t.is_deleted, 0) = 0
    `;

    query = sql:queryConcat(query, buildDateRangePredicates(filter.startDate, filter.endDate, tzOffset));
    query = sql:queryConcat(query, buildNonAdminPredicate());
    query = sql:queryConcat(query, buildRegionPredicate(filter.region), buildTeamPredicate(filter.team));
    query = sql:queryConcat(query, buildUserEmailPredicate(filter.userEmail));
    query = sql:queryConcat(query, buildPageRoutePredicate(filter.pageRoute));

    return sql:queryConcat(query, ` GROUP BY t.tag_name ORDER BY searchCount DESC, uniqueSearchCount DESC LIMIT 10`);
}

# Query to fetch platform-wide summary totals (unbounded by top-10 limits).
#
# + filter - Analytics filter parameters including dates, region, page route, and user email
# + return - Constructed SQL parameterized query
isolated function getAnalyticsTotalsQuery(types:AnalyticsFilter filter) returns sql:ParameterizedQuery {
    int tzOffset = getValidatedTzOffset(filter.timezoneOffsetMinutes);

    sql:ParameterizedQuery datePred = sql:queryConcat(buildDateRangePredicates(filter.startDate, filter.endDate, tzOffset), buildNonAdminPredicate());
    sql:ParameterizedQuery regionPred = sql:queryConcat(buildRegionPredicate(filter.region), buildTeamPredicate(filter.team));
    sql:ParameterizedQuery emailPred = buildUserEmailPredicate(filter.userEmail);
    sql:ParameterizedQuery routePred = buildPageRoutePredicate(filter.pageRoute);

    sql:ParameterizedQuery query = `
        WITH DeduplicatedSessionTimes AS (
            SELECT 
                l.user_email,
                COALESCE(
                    JSON_UNQUOTE(JSON_EXTRACT(l.metadata, '$.eventId')), 
                    CAST(l.id AS CHAR)
                ) as dedupeEventId,
                CASE WHEN MAX(IF(COALESCE(JSON_UNQUOTE(JSON_EXTRACT(l.metadata, '$.isRunningTotal')), 'false') = 'true', 1, 0)) = 1 THEN MAX(GREATEST(CAST(COALESCE(JSON_EXTRACT(l.metadata, '$.durationSeconds'), 0) AS SIGNED), 0)) ELSE SUM(GREATEST(CAST(COALESCE(JSON_EXTRACT(l.metadata, '$.durationSeconds'), 0) AS SIGNED), 0)) END as totalDuration
            FROM user_activity_logs l
            LEFT JOIN content c ON c.content_id = l.content_id
            LEFT JOIN section s ON s.section_id = c.section_id
            LEFT JOIN route r ON r.route_id = s.route_id
            LEFT JOIN route parent_r ON parent_r.route_id = r.parent_id
            WHERE UPPER(l.event_type) = 'SESSION_TIME'
    `;

    query = sql:queryConcat(query, datePred, regionPred, emailPred, routePred);

    sql:ParameterizedQuery part2 = `
            GROUP BY l.user_email, dedupeEventId
        ),
        PlatformEventLogs AS (
            SELECT 
                l.id,
                l.event_timestamp,
                l.event_type,
                l.user_email,
                l.user_name,
                l.session_id,
                -- isFollowUp: the view record saved by a new-tab click after the view was already counted. The click is also saved as an
                -- engagement record, so this one is left out of the actions to count the click once.
                IF(UPPER(l.event_type) IN ('VIEW', 'PREVIEW', 'CARD_VIEW')
                     AND COALESCE(LOWER(JSON_UNQUOTE(JSON_EXTRACT(l.metadata, '$.source'))), '') = 'modal_open_in_new_tab', 1, 0) as isFollowUp,
                JSON_UNQUOTE(JSON_EXTRACT(l.metadata, '$.trackingType')) as trackingType,
                COALESCE(
                    JSON_UNQUOTE(JSON_EXTRACT(l.metadata, '$.eventId')), 
                    CAST(l.id AS CHAR)
                ) as dedupeEventId
            FROM user_activity_logs l
            LEFT JOIN content c ON c.content_id = l.content_id
            LEFT JOIN section s ON s.section_id = c.section_id
            LEFT JOIN route r ON r.route_id = s.route_id
            LEFT JOIN route parent_r ON parent_r.route_id = r.parent_id
            WHERE 1=1
    `;

    query = sql:queryConcat(query, part2, datePred, regionPred, emailPred, routePred);

    sql:ParameterizedQuery part3 = `
        ),
        PlatformVisitGaps AS (
            SELECT 
                pe.*,
                CASE WHEN LAG(pe.event_timestamp) OVER (PARTITION BY pe.user_email ORDER BY pe.event_timestamp, pe.id) IS NULL
                          OR TIMESTAMPDIFF(SECOND, LAG(pe.event_timestamp) OVER (PARTITION BY pe.user_email ORDER BY pe.event_timestamp, pe.id), pe.event_timestamp) > ${VISIT_GAP_SECONDS}
                     THEN 1 ELSE 0 END as newVisit
            FROM PlatformEventLogs pe
        ),
        PlatformVisits AS (
            SELECT 
                g.*,
                CONCAT(g.user_email, '#', CAST(SUM(g.newVisit) OVER (PARTITION BY g.user_email ORDER BY g.event_timestamp, g.id) AS SIGNED)) as visitKey
            FROM PlatformVisitGaps g
        ),
        DistinctTotalUsers AS (
            SELECT 
                user_email,
                COALESCE(MAX(NULLIF(user_name, '')), user_email) as user_name
            FROM PlatformEventLogs
            WHERE UPPER(event_type) = 'SESSION_TIME' 
              AND (trackingType = 'page_view_duration' OR trackingType IS NULL)
              AND user_email IS NOT NULL AND user_email != ''
            GROUP BY user_email
        ),
        TotalUsersAgg AS (
            SELECT 
                COALESCE(
                    JSON_ARRAYAGG(JSON_OBJECT('email', user_email, 'name', user_name)),
                    JSON_ARRAY()
                ) as totalUniqueVisitorDetails
            FROM DistinctTotalUsers
        )
        SELECT 
            CAST(
                COUNT(DISTINCT CASE 
                    WHEN UPPER(p.event_type) = 'SESSION_TIME' 
                         AND (p.trackingType = 'page_view_duration' OR p.trackingType IS NULL)
                    THEN p.dedupeEventId 
                END)
            AS SIGNED) as totalViews,
            
            CAST(
                COUNT(DISTINCT CASE 
                    WHEN UPPER(p.event_type) = 'SESSION_TIME' 
                         AND (p.trackingType = 'page_view_duration' OR p.trackingType IS NULL)
                    THEN p.user_email 
                END)
            AS SIGNED) as totalUniqueViews,

            COALESCE(MAX(tua.totalUniqueVisitorDetails), JSON_ARRAY()) as totalUniqueVisitorDetails,
            
            CAST(COALESCE((SELECT SUM(totalDuration) FROM DeduplicatedSessionTimes), 0) AS SIGNED) as totalTimeSpentSeconds,
            
            CAST(COALESCE(SUM(CASE WHEN UPPER(p.event_type) != 'SESSION_TIME' AND p.isFollowUp = 0 THEN 1 ELSE 0 END), 0) AS SIGNED) as totalEngagements,

            CAST(COALESCE(
                SUM(CASE WHEN UPPER(p.event_type) != 'SESSION_TIME' AND p.isFollowUp = 0 THEN 1 ELSE 0 END) / 
                NULLIF(COUNT(DISTINCT p.visitKey), 0), 
                0.0
            ) AS DECIMAL(10,2)) as avgActionsPerVisit
        FROM PlatformVisits p
        LEFT JOIN TotalUsersAgg tua ON 1=1
    `;

    return sql:queryConcat(query, part3);
}

# Query to fetch daily analytics trend breakdown grouped by date.
# Enforces the production launch cutoff date (2026-08-21) via buildDateRangePredicates.
#
# + filter - Analytics filter parameters including dates, region, page route, user email, and timezone offset
# + return - Constructed SQL parameterized query
isolated function getDailyTrendsQuery(types:AnalyticsFilter filter) returns sql:ParameterizedQuery {
    int tzOffset = getValidatedTzOffset(filter.timezoneOffsetMinutes);

    sql:ParameterizedQuery datePredicate = sql:queryConcat(buildDateRangePredicates(filter.startDate, filter.endDate, tzOffset), buildNonAdminPredicate());
    sql:ParameterizedQuery timeLookbackPredicate = sql:queryConcat(buildDateRangePredicates(filter.startDate, filter.endDate, tzOffset, 1), buildNonAdminPredicate());
    string effectiveStartDate = getEffectiveStartDate(filter.startDate);

    sql:ParameterizedQuery query = `
        WITH DeduplicatedSessionTimes AS (
            SELECT 
                DATE_FORMAT(DATE_ADD(l.event_timestamp, INTERVAL ${tzOffset} MINUTE), '%Y-%m-%d') as eventDate,
                l.user_email,
                COALESCE(
                    JSON_UNQUOTE(JSON_EXTRACT(l.metadata, '$.eventId')), 
                    CAST(l.id AS CHAR)
                ) as dedupeEventId,
                CASE WHEN MAX(IF(COALESCE(JSON_UNQUOTE(JSON_EXTRACT(l.metadata, '$.isRunningTotal')), 'false') = 'true', 1, 0)) = 1 THEN MAX(GREATEST(CAST(COALESCE(JSON_EXTRACT(l.metadata, '$.durationSeconds'), 0) AS SIGNED), 0)) ELSE SUM(GREATEST(CAST(COALESCE(JSON_EXTRACT(l.metadata, '$.durationSeconds'), 0) AS SIGNED), 0)) END as totalDuration,
                MAX(IF(COALESCE(JSON_UNQUOTE(JSON_EXTRACT(l.metadata, '$.isRunningTotal')), 'false') = 'true', 1, 0)) as isRunningTotal
            FROM user_activity_logs l
            LEFT JOIN content c ON c.content_id = l.content_id
            LEFT JOIN section s ON s.section_id = c.section_id
            LEFT JOIN route r ON r.route_id = s.route_id
            LEFT JOIN route parent_r ON parent_r.route_id = r.parent_id
            WHERE UPPER(l.event_type) = 'SESSION_TIME'
    `;

    query = sql:queryConcat(query, timeLookbackPredicate);
    query = sql:queryConcat(query, buildRegionPredicate(filter.region), buildTeamPredicate(filter.team));
    query = sql:queryConcat(query, buildUserEmailPredicate(filter.userEmail));
    query = sql:queryConcat(query, buildPageRoutePredicate(filter.pageRoute));

    query = sql:queryConcat(query, `
            GROUP BY eventDate, l.user_email, dedupeEventId
        ),
        DailyEventTimes AS (
            SELECT 
                eventDate,
                CASE WHEN isRunningTotal = 1
                    THEN GREATEST(totalDuration - COALESCE(LAG(totalDuration) OVER (PARTITION BY user_email, dedupeEventId ORDER BY eventDate), 0), 0)
                    ELSE totalDuration
                END as totalDuration
            FROM DeduplicatedSessionTimes
        ),
        DailySessionDurationSummary AS (
            SELECT 
                eventDate,
                SUM(totalDuration) as dailyTimeSpent
            FROM DailyEventTimes
            WHERE eventDate >= ${effectiveStartDate}
            GROUP BY eventDate
        ),
        PlatformDailyLogs AS (
            SELECT 
                DATE_FORMAT(DATE_ADD(l.event_timestamp, INTERVAL ${tzOffset} MINUTE), '%Y-%m-%d') as eventDate,
                l.id,
                l.event_timestamp,
                l.event_type,
                l.user_email,
                l.session_id,
                -- isFollowUp: the view record saved by a new-tab click after the view was already counted. The click is also saved as an
                -- engagement record, so this one is left out of the actions to count the click once.
                IF(UPPER(l.event_type) IN ('VIEW', 'PREVIEW', 'CARD_VIEW')
                     AND COALESCE(LOWER(JSON_UNQUOTE(JSON_EXTRACT(l.metadata, '$.source'))), '') = 'modal_open_in_new_tab', 1, 0) as isFollowUp,
                JSON_UNQUOTE(JSON_EXTRACT(l.metadata, '$.trackingType')) as trackingType,
                COALESCE(
                    JSON_UNQUOTE(JSON_EXTRACT(l.metadata, '$.eventId')), 
                    CAST(l.id AS CHAR)
                ) as dedupeEventId
            FROM user_activity_logs l
            LEFT JOIN content c ON c.content_id = l.content_id
            LEFT JOIN section s ON s.section_id = c.section_id
            LEFT JOIN route r ON r.route_id = s.route_id
            LEFT JOIN route parent_r ON parent_r.route_id = r.parent_id
            WHERE 1=1
    `);

    query = sql:queryConcat(query, datePredicate);
    query = sql:queryConcat(query, buildRegionPredicate(filter.region), buildTeamPredicate(filter.team));
    query = sql:queryConcat(query, buildUserEmailPredicate(filter.userEmail));
    query = sql:queryConcat(query, buildPageRoutePredicate(filter.pageRoute));

    return sql:queryConcat(query, `
        ),
        DailyVisitGaps AS (
            SELECT 
                pd.*,
                CASE WHEN LAG(pd.event_timestamp) OVER (PARTITION BY pd.user_email ORDER BY pd.event_timestamp, pd.id) IS NULL
                          OR TIMESTAMPDIFF(SECOND, LAG(pd.event_timestamp) OVER (PARTITION BY pd.user_email ORDER BY pd.event_timestamp, pd.id), pd.event_timestamp) > ${VISIT_GAP_SECONDS}
                     THEN 1 ELSE 0 END as newVisit
            FROM PlatformDailyLogs pd
        ),
        DailyVisits AS (
            SELECT 
                g.*,
                CONCAT(g.user_email, '#', CAST(SUM(g.newVisit) OVER (PARTITION BY g.user_email ORDER BY g.event_timestamp, g.id) AS SIGNED)) as visitKey
            FROM DailyVisitGaps g
        ),
        DailyVisitors AS (
            SELECT eventDate, JSON_ARRAYAGG(user_email) as visitorEmails
            FROM (
                SELECT DISTINCT eventDate, user_email
                FROM PlatformDailyLogs
                WHERE UPPER(event_type) = 'SESSION_TIME'
                  AND (trackingType = 'page_view_duration' OR trackingType IS NULL)
                  AND user_email IS NOT NULL AND user_email != ''
            ) v
            GROUP BY eventDate
        ),
        DailySessions AS (
            SELECT eventDate, JSON_ARRAYAGG(visitKey) as sessionIds
            FROM (
                SELECT DISTINCT eventDate, visitKey
                FROM DailyVisits
            ) s
            GROUP BY eventDate
        )
        SELECT 
            p.eventDate as date,
            
            CAST(
                COUNT(DISTINCT CASE 
                    WHEN UPPER(p.event_type) = 'SESSION_TIME' 
                         AND (p.trackingType = 'page_view_duration' OR p.trackingType IS NULL)
                    THEN p.dedupeEventId 
                END)
            AS SIGNED) as totalViews,
            
            CAST(
                COUNT(DISTINCT CASE 
                    WHEN UPPER(p.event_type) = 'SESSION_TIME' 
                         AND (p.trackingType = 'page_view_duration' OR p.trackingType IS NULL)
                    THEN p.user_email 
                END)
            AS SIGNED) as uniqueViews,
            
            CAST(COALESCE(MAX(dss.dailyTimeSpent), 0) AS SIGNED) as timeSpentSeconds,
            
            CAST(COALESCE(SUM(CASE WHEN UPPER(p.event_type) != 'SESSION_TIME' AND p.isFollowUp = 0 THEN 1 ELSE 0 END), 0) AS SIGNED) as totalEngagements,

            CAST(COALESCE(
                SUM(CASE WHEN UPPER(p.event_type) != 'SESSION_TIME' AND p.isFollowUp = 0 THEN 1 ELSE 0 END) / 
                NULLIF(COUNT(DISTINCT p.visitKey), 0), 
                0.0
            ) AS DECIMAL(10,2)) as avgActionsPerVisit,

            COALESCE(MAX(dv.visitorEmails), JSON_ARRAY()) as visitorEmails,
            COALESCE(MAX(ds.sessionIds), JSON_ARRAY()) as sessionIds
        FROM DailyVisits p
        LEFT JOIN DailySessionDurationSummary dss ON dss.eventDate = p.eventDate
        LEFT JOIN DailyVisitors dv ON dv.eventDate = p.eventDate
        LEFT JOIN DailySessions ds ON ds.eventDate = p.eventDate
        GROUP BY p.eventDate
        ORDER BY p.eventDate ASC
    `);
}

# Query to get section ID for given section details.
#
# + title - Title of the section
# + routeId - Route ID of the content
# + sectionId - Route ID of the section
# + return - SQL parameterized query
isolated function getSectionIdQuery(string? title, int? routeId, int? sectionId) returns sql:ParameterizedQuery {
    sql:ParameterizedQuery query = `
        SELECT 
            section_id 
        FROM 
            section 
        WHERE 
            is_deleted = false`;

    if sectionId is int {
        return sql:queryConcat(query, ` AND section_id = ${sectionId}`);
    } else if routeId is int && title is string {
        return sql:queryConcat(query, ` AND title = ${title} AND route_id = ${routeId}`);
    }
    return query;
}

# Query to get route details of a given path.
#
# + routeId - Route ID to find route details
# + return - SQL parameterized query
isolated function getRouteByIdQuery(int routeId) returns sql:ParameterizedQuery => `
    SELECT 
        route_id,
        parent_id,
        title,
        thumbnail,
        menu_item,
        description,
        route_path
    FROM 
        route
    WHERE 
        route_id = ${routeId} AND
        is_deleted = false;
`;

# Query to get top-level main routes (no parent or root parent).
#
# + return - SQL parameterized query
isolated function getMainRoutesQuery() returns sql:ParameterizedQuery =>
`
    SELECT 
        route_id, 
        parent_id, 
        route_path, 
        menu_item, 
        route_order, 
        title, 
        thumbnail, 
        description, 
        isVisible,
        isRouteVisible
    FROM 
        route
    WHERE 
        is_deleted = false 
        AND (parent_id IS NULL OR parent_id = 0 OR parent_id = 1)
    ORDER BY route_order
`;

# Query to get section information.
#
# + sectionId - Section ID
# + return - SQL parameterized query
isolated function getSectionByIdQuery(int sectionId) returns sql:ParameterizedQuery => `
    SELECT 
        section_id,
        route_id,
        title
    FROM 
        section
    WHERE
        section_id =${sectionId} AND
        is_deleted = false;
`;

# Query to delete the content of the given content ID.
#
# + contentId - Content ID
# + return - SQL parameterized query
isolated function deleteContentByIdQuery(int contentId) returns sql:ParameterizedQuery => `
    UPDATE 
        content
    SET 
        is_deleted = true
    WHERE 
        content_id = ${contentId}
`;

# Query to record a Smart Search indexing failure.
#
# + contentId - The content's id
# + errorMessage - Why indexing failed
# + return - SQL parameterized query
isolated function setSmartSearchIndexFailureQuery(int contentId, string errorMessage)
    returns sql:ParameterizedQuery => `
    INSERT INTO smart_search_index_failure (content_id, error_message)
    VALUES (${contentId}, ${errorMessage})
    ON DUPLICATE KEY UPDATE error_message = ${errorMessage}, updated_on = CURRENT_TIMESTAMP
`;

# Query to get recently added or edited content that isn't confirmed indexed yet and isn't recorded as failed. Content
# that is confirmed isn't asked about again: that answer doesn't change, and asking would keep refreshing its updated_on.
#
# + recheckWindowHours - How far back "recently added or edited" reaches
# + return - SQL parameterized query
isolated function getUncheckedIndexCandidatesQuery(int recheckWindowHours) returns sql:ParameterizedQuery => `
    SELECT
        c.content_id,
        c.content_type,
        c.content_sub_type,
        c.content_link,
        c.transcript_link
    FROM
        content c
    LEFT JOIN
        smart_search_index_failure s ON s.content_id = c.content_id
    WHERE
        c.is_deleted = false
        AND s.content_id IS NULL
        AND c.smart_search_indexed_at IS NULL
        AND (
            c.created_on >= DATE_SUB(NOW(), INTERVAL ${recheckWindowHours} HOUR)
            OR c.updated_on >= DATE_SUB(NOW(), INTERVAL ${recheckWindowHours} HOUR)
        )
`;

# Query to get indexed content whose file or page is due a check for changes, least recently checked first.
#
# + recheckHours - How long after a check an item is due again
# + 'limit - The most to return
# + return - SQL parameterized query
isolated function getSourceCheckCandidatesQuery(int recheckHours, int 'limit) returns sql:ParameterizedQuery => `
    SELECT
        c.content_id,
        c.content_type,
        c.content_sub_type,
        c.content_link,
        c.transcript_link,
        CAST(UNIX_TIMESTAMP(c.smart_search_indexed_at) AS SIGNED) AS indexed_at
    FROM
        content c
    LEFT JOIN
        smart_search_index_failure s ON s.content_id = c.content_id
    WHERE
        c.is_deleted = false
        AND s.content_id IS NULL
        AND c.smart_search_indexed_at IS NOT NULL
        AND (
            c.smart_search_checked_at IS NULL
            OR c.smart_search_checked_at < DATE_SUB(NOW(), INTERVAL ${recheckHours} HOUR)
        )
    ORDER BY
        c.smart_search_checked_at,
        c.content_id
    LIMIT ${'limit}
`;

# Query to get indexed content to use as a test that the Drive connection works, most recently checked first. Any kind of
# link comes back; the caller keeps the Google Drive ones.
#
# + 'limit - The most to return
# + return - SQL parameterized query
isolated function getDriveCanariesQuery(int 'limit) returns sql:ParameterizedQuery => `
    SELECT
        c.content_id,
        c.content_type,
        c.content_sub_type,
        c.content_link,
        c.transcript_link,
        CAST(UNIX_TIMESTAMP(c.smart_search_indexed_at) AS SIGNED) AS indexed_at
    FROM
        content c
    LEFT JOIN
        smart_search_index_failure s ON s.content_id = c.content_id
    WHERE
        c.is_deleted = false
        AND s.content_id IS NULL
        AND c.smart_search_indexed_at IS NOT NULL
    ORDER BY
        c.smart_search_checked_at DESC,
        c.content_id
    LIMIT ${'limit}
`;

# Query to claim one content item's change check, so only one copy of the backend checks it each period.
# updated_on is set to itself, since this isn't an edit and must not look like one.
#
# + contentId - The content's id
# + recheckHours - How long after a check an item is due again
# + return - SQL parameterized query
isolated function claimSourceCheckQuery(int contentId, int recheckHours) returns sql:ParameterizedQuery => `
    UPDATE content
    SET smart_search_checked_at = CURRENT_TIMESTAMP, updated_on = updated_on
    WHERE
        content_id = ${contentId}
        AND (
            smart_search_checked_at IS NULL
            OR smart_search_checked_at < DATE_SUB(NOW(), INTERVAL ${recheckHours} HOUR)
        )
`;

# Query to mark a content item's change check as done this many hours ago, so it's due again sooner than a full period.
#
# + contentId - The content's id
# + hoursAgo - How long ago to count the check as done
# + return - SQL parameterized query
isolated function backdateSourceCheckQuery(int contentId, int hoursAgo) returns sql:ParameterizedQuery => `
    UPDATE content
    SET smart_search_checked_at = DATE_SUB(NOW(), INTERVAL ${hoursAgo} HOUR), updated_on = updated_on
    WHERE content_id = ${contentId}
`;

# Query for the id of every content item not deleted - a missing flag counts as live, so a sweep never removes on doubt.
#
# + return - SQL parameterized query
isolated function getLiveContentIdsQuery() returns sql:ParameterizedQuery => `
    SELECT content_id FROM content WHERE is_deleted IS NULL OR is_deleted = false
`;

# Query for the id of every live content item that isn't marked as confirmed indexed.
#
# + return - SQL parameterized query
isolated function getUnmarkedContentIdsQuery() returns sql:ParameterizedQuery => `
    SELECT content_id FROM content WHERE (is_deleted IS NULL OR is_deleted = false) AND smart_search_indexed_at IS NULL
`;

# Query to get one content item's transcript link, for editing - admin only.
#
# + contentId - The content's id
# + return - SQL parameterized query
isolated function getTranscriptLinkQuery(int contentId) returns sql:ParameterizedQuery => `
    SELECT transcript_link FROM content WHERE content_id = ${contentId} AND is_deleted = false
`;

# Query to get what should currently be indexed for one content item.
#
# + contentId - The content's id
# + return - SQL parameterized query
isolated function getIndexingInfoQuery(int contentId) returns sql:ParameterizedQuery => `
    SELECT
        content_id,
        description,
        content_type,
        content_sub_type,
        content_link,
        transcript_link
    FROM
        content
    WHERE
        content_id = ${contentId}
        AND is_deleted = false
`;

# Query for candidate content to backfill into Smart Search - not already flagged as failed.
#
# + contentType - Filter by content type, when set
# + contentSubtype - Filter by content subtype, when set
# + afterContentId - Only rows with a higher id than this - 0 to start from the beginning
# + candidateLimit - How many rows to fetch, wider than what the caller will actually use
# + visibility - Which visibility to narrow down to - see smartSearchVisibilityCondition
# + return - SQL parameterized query
isolated function getSmartSearchBackfillCandidatesQuery(string? contentType, string? contentSubtype,
        int afterContentId, int candidateLimit, string visibility = "") returns sql:ParameterizedQuery {
    sql:ParameterizedQuery query = `
        SELECT
            content_id,
            description,
            content_type,
            content_sub_type,
            content_link,
            transcript_link
        FROM
            content c
        WHERE
            is_deleted = false
            AND content_id > ${afterContentId}
            AND smart_search_indexed_at IS NULL
            AND content_id NOT IN (SELECT content_id FROM smart_search_index_failure)
    `;
    if contentType is string {
        query = sql:queryConcat(query, ` AND content_type = ${contentType}`);
    }
    if contentSubtype is string {
        query = sql:queryConcat(query, ` AND content_sub_type = ${contentSubtype}`);
    }
    return sql:queryConcat(query, smartSearchVisibilityCondition(visibility),
            ` ORDER BY content_id LIMIT ${candidateLimit}`);
}

# The extra WHERE condition for the visibility choice - "hidden" (content switched off, or on a hidden page), "published"
# (neither), or anything else for no filter.
#
# + visibility - Which visibility to narrow down to
# + return - SQL parameterized query fragment
isolated function smartSearchVisibilityCondition(string visibility) returns sql:ParameterizedQuery {
    if visibility == "hidden" {
        return sql:queryConcat(` AND (COALESCE(c.is_visible, 1) = 0 OR `, contentOnHiddenPage(), `)`);
    }
    if visibility == "published" {
        // NOT needs a definite true/false: pageOrAncestorHidden never gives NULL, so pageless content stays in.
        return sql:queryConcat(` AND NOT (COALESCE(c.is_visible, 1) = 0 OR `, contentOnHiddenPage(), `)`);
    }
    return ``;
}

# The extra WHERE condition for one status bucket - "indexed", "failed", "pending" (neither), or anything else for no filter.
#
# + bucket - Which status bucket to narrow down to
# + return - SQL parameterized query fragment
isolated function smartSearchStatusBucketCondition(string bucket) returns sql:ParameterizedQuery {
    if bucket == "indexed" {
        return ` AND c.smart_search_indexed_at IS NOT NULL`;
    }
    if bucket == "failed" {
        return ` AND f.content_id IS NOT NULL`;
    }
    if bucket == "pending" {
        return ` AND c.smart_search_indexed_at IS NULL AND f.content_id IS NULL`;
    }
    return ``;
}

# Query for one page of content with its raw indexing status, for the admin bulk-index status list.
#
# + contentType - Filter by content type, when set
# + contentSubtype - Filter by content subtype, when set
# + bucket - Which status bucket to narrow down to - see smartSearchStatusBucketCondition
# + offsetRows - How many matching rows to skip
# + pageSize - How many rows to fetch
# + visibility - Which visibility to narrow down to - see smartSearchVisibilityCondition
# + newestFirst - Newest content first; otherwise oldest first, which is the order an index run works in
# + return - SQL parameterized query
isolated function getSmartSearchContentStatusQuery(string? contentType, string? contentSubtype, string bucket,
        int offsetRows, int pageSize, string visibility = "", boolean newestFirst = false)
        returns sql:ParameterizedQuery {
    sql:ParameterizedQuery query = `
        SELECT
            c.content_id,
            c.description,
            c.content_type,
            c.content_sub_type,
            c.content_link,
            CASE WHEN c.smart_search_indexed_at IS NOT NULL THEN 'yes' ELSE NULL END AS indexed_flag,
            f.error_message AS failure_reason
        FROM
            content c
        LEFT JOIN
            smart_search_index_failure f ON f.content_id = c.content_id
        WHERE
            c.is_deleted = false
    `;
    if contentType is string {
        query = sql:queryConcat(query, ` AND c.content_type = ${contentType}`);
    }
    if contentSubtype is string {
        query = sql:queryConcat(query, ` AND c.content_sub_type = ${contentSubtype}`);
    }
    query = sql:queryConcat(query, smartSearchStatusBucketCondition(bucket), smartSearchVisibilityCondition(visibility));
    sql:ParameterizedQuery orderClause = newestFirst ? ` ORDER BY c.content_id DESC` : ` ORDER BY c.content_id`;
    return sql:queryConcat(query, orderClause, ` LIMIT ${pageSize} OFFSET ${offsetRows}`);
}

# Query for how many content items fall in one status bucket, for the admin bulk-index status list.
#
# + contentType - Filter by content type, when set
# + contentSubtype - Filter by content subtype, when set
# + bucket - Which status bucket to narrow down to - see smartSearchStatusBucketCondition
# + visibility - Which visibility to narrow down to - see smartSearchVisibilityCondition
# + return - SQL parameterized query
isolated function getSmartSearchContentStatusCountQuery(string? contentType, string? contentSubtype, string bucket,
        string visibility = "") returns sql:ParameterizedQuery {
    sql:ParameterizedQuery query = `
        SELECT COUNT(*)
        FROM content c
        LEFT JOIN smart_search_index_failure f ON f.content_id = c.content_id
        WHERE c.is_deleted = false
    `;
    if contentType is string {
        query = sql:queryConcat(query, ` AND c.content_type = ${contentType}`);
    }
    if contentSubtype is string {
        query = sql:queryConcat(query, ` AND c.content_sub_type = ${contentSubtype}`);
    }
    return sql:queryConcat(query, smartSearchStatusBucketCondition(bucket), smartSearchVisibilityCondition(visibility));
}

# Query to get content that failed to index.
#
# + return - SQL parameterized query
isolated function getSmartSearchIndexFailuresQuery() returns sql:ParameterizedQuery => `
    SELECT
        s.content_id,
        c.description,
        c.content_link,
        COALESCE(sec_route.route_path, direct_route.route_path, '') AS route_path,
        s.error_message,
        s.updated_on
    FROM
        smart_search_index_failure s
    JOIN
        content c ON c.content_id = s.content_id
    LEFT JOIN
        section sec ON sec.section_id = c.section_id
    LEFT JOIN
        route sec_route ON sec_route.route_id = sec.route_id
    LEFT JOIN
        route direct_route ON direct_route.route_id = c.route_id
    WHERE
        c.is_deleted = false
    ORDER BY
        s.updated_on DESC
`;

# Query for the Pitstop page each of the given content items is on.
#
# + contentIds - The content ids to look up, at least one
# + return - SQL parameterized query
isolated function getContentRoutePathsQuery(int[] contentIds) returns sql:ParameterizedQuery {
    sql:ParameterizedQuery idList = `${contentIds[0]}`;
    foreach int i in 1 ..< contentIds.length() {
        idList = sql:queryConcat(idList, `, `, `${contentIds[i]}`);
    }
    return sql:queryConcat(`
        SELECT
            c.content_id,
            COALESCE(sec_route.route_path, direct_route.route_path, '') AS route_path
        FROM
            content c
        LEFT JOIN
            section sec ON sec.section_id = c.section_id
        LEFT JOIN
            route sec_route ON sec_route.route_id = sec.route_id
        LEFT JOIN
            route direct_route ON direct_route.route_id = c.route_id
        WHERE
            c.content_id IN (`, idList, `)
    `);
}

# Query for whether each of the given content items is hidden itself, and whether the page it is on is hidden.
#
# + contentIds - The content ids to look up, at least one
# + return - SQL parameterized query
isolated function getContentHiddenStatesQuery(int[] contentIds) returns sql:ParameterizedQuery {
    sql:ParameterizedQuery idList = `${contentIds[0]}`;
    foreach int i in 1 ..< contentIds.length() {
        idList = sql:queryConcat(idList, `, `, `${contentIds[i]}`);
    }
    return sql:queryConcat(`
        SELECT
            c.content_id,
            CAST(COALESCE(c.is_visible, 1) = 0 AS SIGNED) AS content_hidden,
            CAST(`, contentOnHiddenPage(), ` AS SIGNED) AS page_hidden
        FROM
            content c
        WHERE
            c.content_id IN (`, idList, `)
    `);
}

# Query to clear an indexing failure.
#
# + contentId - The content's id
# + return - SQL parameterized query
isolated function deleteSmartSearchIndexFailureQuery(int contentId) returns sql:ParameterizedQuery => `
    DELETE FROM smart_search_index_failure WHERE content_id = ${contentId}
`;

# Query to record that content is now confirmed indexed. updated_on is set to itself, since this isn't an edit and must not look like one
# (a Sales Journey draft is marked out of date when a linked content's updated_on is later than the draft).
#
# + contentId - The content's id
# + return - SQL parameterized query
isolated function setSmartSearchIndexedAtQuery(int contentId) returns sql:ParameterizedQuery => `
    UPDATE content SET smart_search_indexed_at = CURRENT_TIMESTAMP, updated_on = updated_on WHERE content_id = ${contentId}
`;

# Query to record that a content's file or page changed at its source and was sent to be indexed again. This is on purpose a change
# of updated_on: a Sales Journey draft written from the old text is then marked out of date.
#
# + contentId - The content's id
# + return - SQL parameterized query
isolated function markContentSourceChangedQuery(int contentId) returns sql:ParameterizedQuery => `
    UPDATE content SET updated_on = CURRENT_TIMESTAMP WHERE content_id = ${contentId}
`;

# Query to clear a content's confirmed-indexed marker, so a changed link gets re-checked rather
# than being mistaken for the old link's already-confirmed success.
#
# + contentId - The content's id
# + return - SQL parameterized query
isolated function clearSmartSearchIndexedAtQuery(int contentId) returns sql:ParameterizedQuery => `
    UPDATE content SET smart_search_indexed_at = NULL WHERE content_id = ${contentId}
`;

# Condition that is true when the given page is hidden, or any page above it is, at any depth.
# A hidden page hides everything under it, but only the page and its direct children carry the flag, and a page added later under a
# hidden page carries none: so every page under a hidden one is found by walking down from the hidden pages. The walk does not use
# the outer row, so the database works it out once per query, not once per content.
#
# + routeExpr - SQL expression for the page's route id
# + return - SQL condition
isolated function pageOrAncestorHidden(sql:ParameterizedQuery routeExpr) returns sql:ParameterizedQuery {
    return sql:queryConcat(`(`, routeExpr, ` IS NOT NULL AND `, routeExpr, ` IN (
            WITH RECURSIVE hidden_route AS (
                SELECT hr0.route_id FROM route hr0 WHERE COALESCE(hr0.isRouteVisible, 1) = 0
                UNION ALL
                SELECT hr1.route_id FROM route hr1 JOIN hidden_route hp ON hr1.parent_id = hp.route_id
            )
            SELECT route_id FROM hidden_route
        ))`);
}

# Condition that is true when the content `c` is not on a hidden page (a page with no hidden page above it).
# A content with no page stays visible.
#
# + return - SQL condition
isolated function contentOnVisiblePage() returns sql:ParameterizedQuery {
    return sql:queryConcat(`NOT `, pageOrAncestorHidden(
        `COALESCE(c.route_id, (SELECT hs.route_id FROM section hs WHERE hs.section_id = c.section_id))`));
}

# Condition that is true when the content `c` is on a hidden page (the page, or any page above it, is hidden).
# A content with no page is not on a hidden page.
#
# + return - SQL condition
isolated function contentOnHiddenPage() returns sql:ParameterizedQuery {
    return pageOrAncestorHidden(
            `COALESCE(c.route_id, (SELECT hs.route_id FROM section hs WHERE hs.section_id = c.section_id))`);
}

# Same as contentOnVisiblePage, but only for ordinary users; admins see everything.
#
# + isUser - Whether the requester is not an admin
# + return - SQL condition
isolated function contentOnVisiblePageForUser(boolean isUser) returns sql:ParameterizedQuery {
    return sql:queryConcat(`(NOT ${isUser} OR `, contentOnVisiblePage(), `)`);
}

# Query to get contents by section ID or route ID using a unified query.
#
# + isUser - Boolean indicating if the requester is a user or admin
# + sectionId - Section ID (optional, null if filtering by route)
# + routeId - Route ID (optional, null if filtering by section)
# + userEmail - User email for like status filtering
# + 'limit - Number of records to retrieve
# + 'offset - Number of records to offset
# + return - SQL parameterized query
isolated function getContentsQuery(boolean isUser, int? sectionId, int? routeId, string? userEmail,
        int 'limit, int 'offset) returns sql:ParameterizedQuery {

    return sql:queryConcat(`
    SELECT
        c.content_id,
        c.section_id,
        c.content_link,
        c.content_type,
        c.content_sub_type,
        c.description,
        c.thumbnail,
        c.note,
        c.styling_info,
        c.content_order,
        c.created_on,
        c.tags,
        c.is_visible,
        c.is_reused,
        c.route_id,
        cl.status,
        COUNT(cmt.comment_id) AS comment_count,
        (
            SELECT 
                COUNT(*) 
            FROM 
                content_like cl_total 
            WHERE 
                cl_total.content_id = c.content_id AND cl_total.status = true 
        ) AS likes_count
    FROM
        content c
    LEFT JOIN
        (SELECT 
            content_id, status
        FROM 
            content_like 
        WHERE 
            user_id = (
                SELECT 
                    user_id 
                FROM 
                    user 
                WHERE 
                    email=${userEmail}
            ) AND status = true
        ) AS cl ON c.content_id = cl.content_id
    LEFT JOIN 
        comment cmt ON c.content_id = cmt.content_id
        AND cmt.is_deleted = false
    WHERE
        (${sectionId} IS NULL OR section_id = ${sectionId}) AND
        (${routeId} IS NULL OR route_id = ${routeId}) AND
        c.is_deleted = false AND
        (CASE WHEN ${isUser} THEN c.is_visible = 1 ELSE true END) AND
        `, contentOnVisiblePageForUser(isUser), `
    GROUP BY 
        c.content_id,
        c.section_id,
        c.content_link,
        c.content_type,
        c.content_sub_type,
        c.description,
        c.thumbnail,
        c.note,
        c.styling_info,
        c.content_order,
        c.created_on,
        c.tags,
        c.is_visible,
        c.is_reused,
        c.route_id,
        cl.status  
    ORDER BY c.content_order DESC      
    LIMIT ${'limit} 
    OFFSET ${'offset} 
`);
}

# Query to add like to a content.
#
# + likeContent - Content ID
# + return - SQL parameterized query
isolated function addLikeQuery(types:LikeContent likeContent) returns sql:ParameterizedQuery => `
    INSERT INTO 
        content_like (content_id, user_id, status)
    VALUES (
        ${likeContent.contentId},
        ${likeContent.userId},
        1
        )
    ON 
        DUPLICATE KEY 
    UPDATE 
        status = NOT status;
`;

# Query to get all users who liked a content.
#
# + contentId - Content ID
# + return - SQL parameterized query
isolated function getLikesQuery(int contentId) returns sql:ParameterizedQuery => `
    SELECT 
        u.user_id,
        u.email,
        u.first_name,
        u.last_name,
        u.thumbnail
    FROM 
        user u
    INNER JOIN 
        content_like cl ON u.user_id = cl.user_id
    WHERE 
        cl.content_id = ${contentId}
        AND cl.status = 1
    ORDER BY 
        u.first_name, u.last_name, u.email
`;

# Query to get basic information of a page.
#
# + routePath - Route path to find route details
# + isUser - Whether the requester is not an admin (a hidden page is then not found)
# + return - SQL parameterized query
isolated function getPageDataQuery(string routePath, boolean isUser) returns sql:ParameterizedQuery {
    return sql:queryConcat(`
    SELECT 
        route_id,
        title,
        description,
        thumbnail,
        styling_info,
        isVisible
    FROM 
        route
    WHERE 
        route_path = ${routePath} AND
        is_deleted = false AND
        (NOT ${isUser} OR NOT `, pageOrAncestorHidden(`route.route_id`), `);
`);
}

# Query to delete route by ID and their child routes.
#
# + routeId - Route ID 
# + return - SQL parameterized query
isolated function deleteRoutesQuery(int routeId) returns sql:ParameterizedQuery => `
    WITH RECURSIVE RecursiveRouteIds AS (
        SELECT route_id
        FROM route
        WHERE route_id = ${routeId}

        UNION ALL

        SELECT r.route_id
        FROM route r
        JOIN RecursiveRouteIds rec ON r.parent_id = rec.route_id
    )
    UPDATE route r
    LEFT JOIN content c ON c.route_id = r.route_id
    SET
        r.is_deleted = TRUE,
        c.is_deleted = TRUE
    WHERE r.route_id IN (
        SELECT route_id
        FROM RecursiveRouteIds
    );
`;

# Query to delete sections by route ID.
#
# + routeId - Route ID 
# + return - SQL parameterized query
isolated function deleteSectionsByRouteIdQuery(int routeId) returns sql:ParameterizedQuery => `
    WITH RECURSIVE RecursiveRouteIds AS (
        SELECT route_id
        FROM route
        WHERE route_id = ${routeId}

        UNION

        SELECT r.route_id
        FROM route r
        JOIN RecursiveRouteIds rec ON r.parent_id = rec.route_id
    )
    UPDATE section s
    LEFT JOIN content c ON c.section_id = s.section_id
    SET
        s.is_deleted = TRUE,
        c.is_deleted = TRUE
    WHERE s.route_id IN (
        SELECT route_id
        FROM RecursiveRouteIds
    );
`;

# Query to delete contents by section ID.
#
# + sectionId - Section ID 
# + return - SQL parameterized query
isolated function deleteContentsBySectionIdQuery(int sectionId) returns sql:ParameterizedQuery => `
    UPDATE content
    SET is_deleted = TRUE
    WHERE section_id = ${sectionId}
`;

# Query to update content.
#
# + contentId - Content ID to update
# + payload - Content data to change
# + userEmail - Email of the user for last verified by / updated by
# + return - SQL parameterized query
isolated function updateContentQuery(int? contentId, types:UpdateContentPayload payload, string? userEmail = ())
    returns sql:ParameterizedQuery[] {

    sql:ParameterizedQuery[] sqlQueries = [];

    sqlQueries.push(` updated_by = ${userEmail} `);

    if payload.description is string {
        sqlQueries.push(` description = ${payload.description} `);
    }

    if payload.contentLink is string {
        sqlQueries.push(` content_link = ${payload.contentLink} `);
    }

    if payload.transcriptLink is string {
        sqlQueries.push(` transcript_link = ${payload.transcriptLink} `);
    }

    if payload.contentType is string {
        sqlQueries.push(` content_type = ${payload.contentType} `);
    }
    if payload.contentSubtype is string {
        sqlQueries.push(` content_sub_type = ${payload.contentSubtype} `);
    }

    if payload.thumbnail is string {
        sqlQueries.push(` thumbnail = ${payload.thumbnail} `);
    }

    if payload.note is string {
        sqlQueries.push(` note = ${payload.note} `);
    }

    if payload.customContentTheme is types:CustomTheme {
        sqlQueries.push(` styling_info = ${payload.customContentTheme.toJsonString()} `);
    }

    if payload.verifyContent is boolean {
        sqlQueries.push(`last_verified_on = CURRENT_TIMESTAMP()`);
        if userEmail is string {
            sqlQueries.push(`last_verified_by = ${userEmail}`);
        }
    }

    if payload.tags is string {
        sqlQueries.push(`tags = ${payload.tags}`);
    }
    if payload.isVisible is boolean {
        sqlQueries.push(`is_visible = ${payload.isVisible}`);
    }
    if payload.isReused is boolean {
        sqlQueries.push(`is_reused = ${payload.isReused}`);
    }

    if sqlQueries.length() > 0 && contentId is int {
        sql:ParameterizedQuery fieldQuery = `UPDATE content SET `;
        boolean isFirst = true;

        foreach var clause in sqlQueries {
            if !isFirst {
                fieldQuery = sql:queryConcat(fieldQuery, `, `);
            }
            fieldQuery = sql:queryConcat(fieldQuery, clause);
            isFirst = false;
        }

        fieldQuery = sql:queryConcat(fieldQuery, ` WHERE content_id = ${contentId} AND is_deleted = false`);
        sqlQueries = [];
        sqlQueries.push(fieldQuery);
    }

    //Reordering 
    var reorderContents = payload.reorderContents;

    if reorderContents is types:SwapContentOrders[] && reorderContents.length() > 0 {
        sql:ParameterizedQuery[] caseWhen = [];
        sql:ParameterizedQuery[] contentIds = [];

        foreach var item in reorderContents {
            caseWhen.push(`WHEN content_id = ${item.contentId} THEN ${item.contentOrder} `);
            contentIds.push(`${item.contentId}`);
        }

        caseWhen.push(` END`);
        sql:ParameterizedQuery caseClause = sql:queryConcat(`content_order = CASE `, ...caseWhen);
        // A reorder is not an edit of the content: updated_on is set to itself, so it does not mark journey drafts written from these contents out of date.
        sql:ParameterizedQuery reorderQuery = sql:queryConcat(`UPDATE content SET `, caseClause, `, updated_on = updated_on`);

        sql:ParameterizedQuery idList = contentIds[0];
        foreach int i in 1 ..< contentIds.length() {
            idList = sql:queryConcat(idList, `, `, contentIds[i]);
        }

        reorderQuery = sql:queryConcat(reorderQuery, ` WHERE content_id IN (`, idList, `) AND is_deleted = false`);

        if payload.sectionId is int {
            reorderQuery = sql:queryConcat(reorderQuery, ` AND section_id = ${payload.sectionId}`);
        } else if payload.routeId is int {
            reorderQuery = sql:queryConcat(reorderQuery, ` AND route_id = ${payload.routeId}`);
        }

        sqlQueries.push(reorderQuery);
    }

    if sqlQueries.length() == 0 {
        sqlQueries.push(`SELECT 0 WHERE FALSE`);
    }

    return sqlQueries;
}

# Query to update section fields and reorder sections in one query.
#
# + sectionId - Section ID to update
# + payload - Combined update + reorder payload
# + return - SQL parameterized query
isolated function updateSectionQuery(int sectionId, types:UpdateSectionPayload payload)
    returns sql:ParameterizedQuery[] {

    sql:ParameterizedQuery[] queries = [];
    sql:ParameterizedQuery[] sqlQueries = [];

    //Normal field updates
    if payload.title is string {
        sqlQueries.push(`title = ${payload.title}`);
    }

    if payload.description is string {
        sqlQueries.push(`description = ${payload.description}`);
    }

    if payload.sectionType is string {
        sqlQueries.push(`section_type = ${payload.sectionType}`);
    }

    if payload.imageUrl is string {
        sqlQueries.push(`image_url = ${payload.imageUrl}`);
    }

    if payload.redirectUrl is string {
        sqlQueries.push(`redirect_url = ${payload.redirectUrl}`);
    }

    if payload.tags is string {
        sqlQueries.push(`tags = ${payload.tags}`);
    }

    if payload.customSectionTheme is types:CustomTheme {
        sqlQueries.push(`styling_info = ${payload.customSectionTheme.toJsonString()}`);
    }

    if sqlQueries.length() > 0 {
        sql:ParameterizedQuery fieldQuery = `UPDATE section SET `;
        boolean isFirst = true;

        foreach var clause in sqlQueries {
            if !isFirst {
                fieldQuery = sql:queryConcat(fieldQuery, `, `);
            }
            fieldQuery = sql:queryConcat(fieldQuery, clause);
            isFirst = false;
        }

        fieldQuery = sql:queryConcat(fieldQuery, ` WHERE section_id = ${sectionId} AND is_deleted = false`);
        queries.push(fieldQuery);
    }

    //Reordering
    var reorderSections = payload.reorderSections;

    if reorderSections is types:SwapSectionOrders[] && reorderSections.length() > 0 {
        sql:ParameterizedQuery[] caseWhen = [];
        sql:ParameterizedQuery[] reorderIds = [];

        foreach var item in reorderSections {
            caseWhen.push(`WHEN section_id = ${item.sectionId} THEN ${item.sectionOrder} `);
            reorderIds.push(`${item.sectionId}`);
        }
        caseWhen.push(` END`);

        sql:ParameterizedQuery reorderClause = sql:queryConcat(`section_order = CASE `, ...caseWhen);
        sql:ParameterizedQuery reorderQuery = sql:queryConcat(`UPDATE section SET `, reorderClause);

        sql:ParameterizedQuery idList = reorderIds[0];
        foreach int i in 1 ..< reorderIds.length() {
            idList = sql:queryConcat(idList, `, `, reorderIds[i]);
        }

        reorderQuery = sql:queryConcat(reorderQuery, ` 
        WHERE section_id IN (`, idList, `) AND is_deleted = false`);
        queries.push(reorderQuery);
    }

    if queries.length() == 0 {
        queries.push(`SELECT 0 WHERE FALSE`);
    }

    return queries;
}

# Get section data of a given route path.
#
# + routePath - Route path
# + limit - Number of records to retrieve
# + offset - Number of records to offset
# + isUser - Whether the requester is not an admin (a hidden page then has no sections)
# + return - SQL parameterized query
isolated function getSectionByRoutePathQuery(int 'limit, int 'offset, string? routePath, boolean isUser)
    returns sql:ParameterizedQuery {

    return sql:queryConcat(`
    SELECT 
        section_id,
        title,
        description,
        image_url,
        section_type,
        redirect_url,
        styling_info,
        section_order
    FROM 
        section
    WHERE 
        route_id = (
            SELECT route_id
            FROM route
            WHERE route_path = ${routePath}
            AND is_deleted = false
        )
        AND is_deleted = false
        AND section_type IN ('image', 'section')
        AND (NOT ${isUser} OR NOT `, pageOrAncestorHidden(`section.route_id`), `)
    ORDER BY section_order DESC
    LIMIT ${'limit} OFFSET ${'offset}   
`);
}

# Query to delete section by ID.
#
# + sectionId - Section ID 
# + return - SQL parameterized query
isolated function deleteSectionsQuery(int sectionId) returns sql:ParameterizedQuery => `
    UPDATE section s
    LEFT JOIN content c ON c.section_id = s.section_id
    SET
        s.is_deleted = TRUE,
        c.is_deleted = TRUE
    WHERE s.section_id = ${sectionId}
    AND s.is_deleted = FALSE;
`;

# Query to create a section.
#
# + section - Section details
# + return - SQL parameterized query
isolated function addSectionQuery(types:SectionPayload section) returns sql:ParameterizedQuery {
    types:CustomTheme? customSectionTheme = section.customSectionTheme;
    string? stylingInfo = customSectionTheme is types:CustomTheme ? customSectionTheme.toJsonString() : ();
    return `
    INSERT INTO
        section(route_id, title, description, section_type, image_url, redirect_url, styling_info, tags)
    VALUES(
        ${section.routeId},
        ${section.title},
        ${section.description},
        ${section.sectionType},
        ${section.imageUrl},
        ${section.redirectUrl},
        ${stylingInfo},
        ${section.tags}
    )
`;
}

# Query to get contents by their IDs. Same shape as getContentsQuery, but
# filtered on a set of content IDs rather than a section or route - Smart
# Search matches can come from any page.
#
# + contentIds - Content IDs to fetch
# + isUser - Whether the requester is a normal user
# + userEmail - User email
# + return - SQL parameterized query
isolated function getContentsByIdsQuery(int[] contentIds, boolean isUser, string userEmail)
    returns sql:ParameterizedQuery {

    sql:ParameterizedQuery idList = `${contentIds[0]}`;
    foreach int i in 1 ..< contentIds.length() {
        idList = sql:queryConcat(idList, `, ${contentIds[i]}`);
    }

    sql:ParameterizedQuery query = `
    SELECT
        c.content_id,
        c.section_id,
        c.content_link,
        c.content_type,
        c.content_sub_type,
        c.description,
        c.thumbnail,
        c.note,
        c.styling_info,
        c.content_order,
        c.created_on,
        c.last_verified_on,
        c.tags,
        c.is_visible,
        c.is_reused,
        c.route_id,
        cl.status,
        COUNT(cmt.comment_id) AS comment_count,
        (
            SELECT 
                COUNT(*) 
            FROM 
                content_like cl_total 
            WHERE 
                cl_total.content_id = c.content_id AND cl_total.status = true 
        ) AS likes_count
    FROM
        content c
    LEFT JOIN
        (SELECT 
            content_id, status
        FROM 
            content_like 
        WHERE 
            user_id = (
                SELECT 
                    user_id 
                FROM 
                    user 
                WHERE 
                    email=${userEmail}
            ) AND status = true
        ) AS cl ON c.content_id = cl.content_id
    LEFT JOIN 
        comment cmt ON c.content_id = cmt.content_id
        AND cmt.is_deleted = false
    WHERE
        c.content_id IN (`;

    return sql:queryConcat(query, idList, `) AND
        c.is_deleted = false AND
        (CASE WHEN ${isUser} THEN c.is_visible = 1 ELSE true END) AND
        `, contentOnVisiblePageForUser(isUser), `
    GROUP BY 
        c.content_id,
        c.section_id,
        c.content_link,
        c.content_type,
        c.content_sub_type,
        c.description,
        c.thumbnail,
        c.note,
        c.styling_info,
        c.content_order,
        c.created_on,
        c.last_verified_on,
        c.tags,
        c.is_visible,
        c.is_reused,
        c.route_id,
        cl.status  
    ORDER BY c.content_order DESC      `);
}

# Query to get user ID for a given email.
#
# + userEmail - User email
# + return - SQL parameterized query
isolated function getUserIdQuery(string userEmail) returns sql:ParameterizedQuery => `
    SELECT 
        user_id
    FROM 
        user
    WHERE email = ${userEmail}; 
`;

# Query to create a user.
#
# + employee - User details
# + return - SQL parameterized query
isolated function addUserQuery(entity:Employee employee) returns sql:ParameterizedQuery => `
    INSERT INTO
        user(email, thumbnail, first_name, last_name)
    VALUES(
        ${employee.workEmail},
        ${employee.employeeThumbnail},
        ${employee.firstName},
        ${employee.lastName}
    )
    ON DUPLICATE KEY UPDATE
        thumbnail = ${employee.employeeThumbnail},
        first_name = ${employee.firstName},
        last_name = ${employee.lastName};
`;

# Query to get comments by content ID.
#
# + contentId - Content ID
# + return - SQL parameterized query
isolated function getCommentsByContentIdQuery(int contentId) returns sql:ParameterizedQuery => `
    SELECT
        c.comment_id as commentId,
        c.comment,
        c.created_on as createdOn,
        CONCAT(u.first_name, ' ', u.last_name) as userName,
        u.email as userEmail,
        u.thumbnail as userThumbnail
    FROM 
        comment c
    LEFT JOIN user u 
    ON u.user_id = c.user_id 
    WHERE
        c.content_id = ${contentId} AND c.is_deleted = false;
`;

# Query to get required details of all content for report.
#
# + return - SQL parameterized query
isolated function getContentDetailsQuery() returns sql:ParameterizedQuery => `
    SELECT
        c.description AS contentName,
        c.content_link AS contentLink,
        GROUP_CONCAT(DISTINCT r.label ORDER BY r.label SEPARATOR ', ') AS pageName,
        GROUP_CONCAT(DISTINCT s.title ORDER BY s.title SEPARATOR ', ') AS sectionName,
        SUBSTRING_INDEX(
            GROUP_CONCAT(c.created_by ORDER BY c.created_on ASC, c.content_id ASC),
            ',', 1
        ) AS createdBy,
        DATE_FORMAT(MIN(c.created_on), '%Y-%m-%d %H:%i:%s') AS createdDate,
        SUBSTRING_INDEX(
            GROUP_CONCAT(c.last_verified_by ORDER BY c.last_verified_on DESC, c.content_id DESC),
            ',', 1
        ) AS lastVerifiedBy,
        DATE_FORMAT(MAX(c.last_verified_on), '%Y-%m-%d %H:%i:%s') AS lastVerifiedDate
    FROM 
        content AS c
    JOIN 
        section AS s ON s.section_id = c.section_id
    JOIN
        route AS r ON r.route_id = s.route_id
    WHERE
        c.is_deleted = 0
        AND c.content_type != ${ROUTE_CONTENT_TYPE}
    GROUP BY c.description, c.content_link
    ORDER BY createdDate DESC
`;

# Get content description by content id.
#
# + contentId - content id
# + return - content description, content ID, and section ID
isolated function getContentDetailsByIdQuery(int contentId) returns sql:ParameterizedQuery => `
    SELECT
        c.content_id AS contentId,
        c.section_id AS sectionId,
        c.description AS description,
        COALESCE(r.route_path, '') AS routePath
    FROM
        content c
        INNER JOIN section s ON s.section_id = c.section_id
        LEFT JOIN route r ON r.route_id = s.route_id
    WHERE
        c.content_id = ${contentId}
        AND c.is_deleted = FALSE;
`;

# Query to get all tags.
#
# + return - SQL parameterized query
isolated function getAllTagsQuery() returns sql:ParameterizedQuery => `
    SELECT
        tag_name as tagName,
        color
    FROM tag
    WHERE is_deleted = false`;

# Query to add tag. A tag's name is its key and deleting only hides it, so adding a deleted tag again brings it back.
#
# + tagName - Tag details
# + return - SQL parameterized query
isolated function addTagQuery(types:TagPayload tagName) returns sql:ParameterizedQuery => `
    INSERT INTO 
        tag(tag_name, color, is_deleted)
    VALUES(
        ${tagName.tagName},
        "#FF0000",
        false
    )
    ON DUPLICATE KEY UPDATE is_deleted = false
`;

# Query to delete a Tag.
#
# + tagName - Tag details
# + return - SQL parameterized query
isolated function deleteTagQuery(string tagName) returns sql:ParameterizedQuery => `
    UPDATE tag
    SET is_deleted = TRUE
    WHERE tag_name = ${tagName}
    AND is_deleted = FALSE;
`;

# Query to lock the first page. Every page move and page delete locks it first, so they run one after the other and a
# move cannot slip in while a delete is working out which pages it covers.
#
# + return - SQL parameterized query
isolated function lockRouteTreeQuery() returns sql:ParameterizedQuery => `
    SELECT route_id FROM route ORDER BY route_id LIMIT 1 FOR UPDATE
`;

# Query to count the given content when it exists and is not deleted.
#
# + contentId - The content to look for
# + return - SQL parameterized query
isolated function liveContentQuery(int contentId) returns sql:ParameterizedQuery => `
    SELECT COUNT(*) FROM content WHERE content_id = ${contentId} AND COALESCE(is_deleted, 0) = 0
`;

# Query to count the given route when it exists and is not deleted.
#
# + routeId - The route to look for
# + return - SQL parameterized query
isolated function liveRouteQuery(int routeId) returns sql:ParameterizedQuery => `
    SELECT COUNT(*) FROM route WHERE route_id = ${routeId} AND is_deleted = false
`;

# Query to count the pages that are not deleted and have the given address, found the same way as a saved quick link or card finds its page.
#
# + routePath - The address of the page
# + return - SQL parameterized query
isolated function liveRoutePathQuery(string routePath) returns sql:ParameterizedQuery => `
    SELECT COUNT(*) FROM route WHERE route_path = ${routePath} AND is_deleted = false
`;

# Query to count the given route when it has a path.
#
# + routeId - The route to look for
# + return - SQL parameterized query
isolated function routeHasPathQuery(int routeId) returns sql:ParameterizedQuery => `
    SELECT COUNT(*) FROM route WHERE route_id = ${routeId} AND route_path IS NOT NULL
`;

# Query to count the given route when pages can be moved under it: it exists, is not deleted and has a path. Without a
# path, every page moved under it would get none either.
#
# + routeId - The route to move pages under
# + return - SQL parameterized query
isolated function usableRouteParentQuery(int routeId) returns sql:ParameterizedQuery => `
    SELECT COUNT(*) FROM route WHERE route_id = ${routeId} AND is_deleted = false AND route_path IS NOT NULL
`;

# Query to count how many times a route is the given parent or one of its ancestors, which is more than zero when moving
# the route under that parent would put it beneath itself. UNION, not UNION ALL, so a loop already in the data can't make
# it run for ever.
#
# + newParentId - The route it would be moved under
# + routeId - The route to move
# + return - SQL parameterized query
isolated function wouldCreateRouteLoopQuery(int newParentId, int routeId) returns sql:ParameterizedQuery => `
    WITH RECURSIVE ancestors AS (
        SELECT route_id, parent_id FROM route WHERE route_id = ${newParentId}
        UNION
        SELECT r.route_id, r.parent_id FROM route r JOIN ancestors a ON r.route_id = a.parent_id
    )
    SELECT COUNT(*) FROM ancestors WHERE route_id = ${routeId}
`;

# Query to reparent routes to a new parent.
#
# + newParentId - New parent route ID
# + routeId - Route ID to be reparented
# + return - SQL parameterized query    
isolated function reparentRoutesQuery(int newParentId, int routeId) returns sql:ParameterizedQuery => `
    WITH RECURSIVE new_tree AS (
        SELECT
            r.route_id,
            ${newParentId} AS new_parent_id,
            r.label,
            (SELECT 
                CASE WHEN route_path = '/' THEN '' ELSE route_path END
            FROM route
            WHERE route_id = ${newParentId}
            LIMIT 1
            ) AS base_path,
            CONCAT(
                (SELECT CASE WHEN route_path = '/' THEN '' ELSE route_path END
                FROM route
                WHERE route_id = ${newParentId}
                LIMIT 1
                ),
                '/', r.label
            ) AS new_path
        FROM route AS r
        WHERE r.route_id = ${routeId}

        UNION ALL

        SELECT
            c.route_id,
            p.new_parent_id,
            c.label,
            p.new_path AS base_path,
            CONCAT(p.new_path, '/', c.label) AS new_path
        FROM route AS c
        JOIN new_tree AS p
            ON c.parent_id = p.route_id
    )

    UPDATE route AS tgt
    JOIN new_tree AS src
        ON tgt.route_id = src.route_id
    SET
        tgt.parent_id  = CASE WHEN tgt.route_id = ${routeId} THEN src.new_parent_id ELSE tgt.parent_id END,
        tgt.route_path = src.new_path
`;

# Query to update a comment.
#
# + payload - UpdateCommentPayload containing commentId and updated comment text
# + updatedBy - User who updated the comment
# + return - SQL parameterized query
isolated function updateCommentQuery(types:UpdateCommentPayload payload, string updatedBy)
    returns sql:ParameterizedQuery => `
        UPDATE 
            comment
        SET 
            comment = ${payload.comment},
            updated_by = ${updatedBy}
        WHERE 
            comment_id = ${payload.commentId} AND is_deleted = false;
`;

# Query to delete a comment.
#
# + payload - UpdateCommentPayload containing commentId of the comment to be deleted
# + updatedBy - User who deleted the comment
# + return - SQL parameterized query
isolated function deleteCommentQuery(types:UpdateCommentPayload payload, string updatedBy)
    returns sql:ParameterizedQuery => `
        UPDATE 
            comment
        SET 
            is_deleted = true,
            updated_by = ${updatedBy}
        WHERE 
            comment_id = ${payload.commentId} AND is_deleted = false;
`;

# Query to fetch owner’s email and creation time.
#
# + commentId - ID of the comment to fetch metadata
# + email - Email of the user to verify ownership
# + return - SQL parameterized query 
isolated function getCommentDataQuery(int commentId, string email) returns sql:ParameterizedQuery => `
    SELECT 
        u.user_id AS created_by, 
        c.created_on AS created_on 
    FROM 
        comment c 
        JOIN user u ON c.user_id = u.user_id 
    WHERE 
        c.comment_id = ${commentId} 
        AND c.is_deleted = false 
        AND u.email = ${email};
`;

# Add a new custom button.
#
# + button - Custom button create payload
# + return - SQL parameterized query
isolated function addCustomButtonQuery(CustomButtonCreatePayload button) returns sql:ParameterizedQuery => `
    INSERT INTO custom_buttons (
        content_id, 
        label, 
        description, 
        icon, 
        color, 
        action, 
        action_value, 
        is_visible, 
        button_order, 
        is_deleted
    )
    VALUES (
        ${button.contentId},
        ${button.label},
        ${button.description},
        ${button?.icon},
        ${button.color},
        ${button.action},
        ${button.actionValue},
        ${button.isVisible},
        ${button.'order},
        false
    );`;

# Get all custom buttons for a content.
#
# + contentId - Content ID
# + return - SQL parameterized query
isolated function getCustomButtonsQuery(string contentId) returns sql:ParameterizedQuery => `
    SELECT 
        id, 
        content_id, 
        label, 
        description, 
        icon, 
        color, 
        action, 
        action_value, 
        is_visible, 
        button_order, 
        created_at, 
        updated_at
    FROM 
        custom_buttons
    WHERE 
        content_id = ${contentId}
        AND is_deleted = false
    ORDER BY 
        button_order ASC
`;

# Update a custom button.
#
# + id - Custom button ID
# + button - Custom button update payload
# + return - SQL parameterized query
isolated function updateCustomButtonQuery(int id, CustomButtonUpdatePayload button) returns sql:ParameterizedQuery {
    sql:ParameterizedQuery sqlQuery = `
        UPDATE
            custom_buttons
        SET 
    `;

    sql:ParameterizedQuery[] sqlQueries = [];

    sqlQueries.push(` updated_at = CURRENT_TIMESTAMP `);

    if button.label is string {
        sqlQueries.push(` label = ${button.label} `);
    }
    if button.description is string {
        sqlQueries.push(` description = ${button.description} `);
    }

    if button?.icon is string {
        sqlQueries.push(` icon = ${button.icon} `);
    } else if button?.icon is () {
        sqlQueries.push(` icon = NULL `);
    }
    if button.color is string {
        sqlQueries.push(` color = ${button.color} `);
    }
    if button.action is string {
        sqlQueries.push(` action = ${button.action} `);
    }
    if button.actionValue is string {
        sqlQueries.push(` action_value = ${button.actionValue} `);
    }
    if button.isVisible is boolean {
        sqlQueries.push(` is_visible = ${button.isVisible} `);
    }
    if button.'order is int {
        sqlQueries.push(` button_order = ${button.'order} `);
    }

    sqlQuery = buildSqlUpdateQuery(sqlQuery, sqlQueries);
    return sql:queryConcat(sqlQuery, ` WHERE id = ${id} AND is_deleted = false`);
}

# Delete a custom button (soft delete).
#
# + buttonId - Button ID
# + return - SQL parameterized query
isolated function deleteCustomButtonQuery(int buttonId) returns sql:ParameterizedQuery => ` 
    UPDATE 
        custom_buttons 
    SET 
        is_deleted = true,
        updated_at = CURRENT_TIMESTAMP
    WHERE 
        id = ${buttonId}
        AND is_deleted = false
`;

# Get custom button by ID.
#
# + buttonId - Button ID
# + return - SQL parameterized query
isolated function getCustomButtonByIdQuery(int buttonId) returns sql:ParameterizedQuery => `
    SELECT 
        id, 
        content_id, 
        label, 
        description, 
        icon, 
        color, 
        action, 
        action_value, 
        is_visible, 
        button_order, 
        created_at, 
        updated_at
    FROM 
        custom_buttons
    WHERE 
        id = ${buttonId}
        AND is_deleted = false
`;

# Get recent content created within the last month.
#
# + userEmail - User email for like status
# + limit - Number of contents to retrieve
# + offset - Number of contents to offset
# + isUser - Whether the requester is not an admin; admins also see content on hidden pages
# + return - SQL parameterized query
isolated function getRecentContentsQuery(string userEmail, int 'limit, int 'offset, boolean isUser)
    returns sql:ParameterizedQuery {

    return sql:queryConcat(`
    SELECT
        c.content_id,
        c.section_id,
        c.content_link,
        c.content_type,
        c.content_sub_type,
        c.description,
        c.thumbnail,
        c.note,
        c.styling_info,
        c.content_order,
        c.created_on,
        c.tags,
        c.is_visible,
        c.is_reused,
        cl.status,
        COUNT(cmt.comment_id) AS comment_count,
        (
            SELECT 
                COUNT(cl_total.content_id) 
            FROM 
                content_like cl_total 
            WHERE 
                cl_total.content_id = c.content_id AND cl_total.status = true 
        ) AS likes_count
    FROM
        content c
    LEFT JOIN
        (SELECT 
            content_id, status
        FROM 
            content_like 
        WHERE 
            user_id = (
                SELECT 
                    user_id 
                FROM 
                    user 
                WHERE 
                    email=${userEmail}
            ) AND status = true
    ) AS cl ON c.content_id = cl.content_id
    LEFT JOIN 
        comment cmt ON c.content_id = cmt.content_id
        AND cmt.is_deleted = false
    WHERE
        c.is_deleted = false
        AND c.is_visible = 1
        AND c.is_reused = 0
        AND (c.content_type IS NULL OR c.content_type != ${ROUTE_CONTENT_TYPE})
        AND `, contentOnVisiblePageForUser(isUser), `
    GROUP BY 
        c.content_id,
        c.section_id,
        c.content_link,
        c.content_type,
        c.content_sub_type,
        c.description,
        c.thumbnail,
        c.note,
        c.styling_info,
        c.content_order,
        c.created_on,
        c.tags,
        c.is_visible,
        c.is_reused,
        cl.status,
        c.content_sub_type
    ORDER BY c.created_on DESC      
    LIMIT ${'limit} 
    OFFSET ${'offset} 
`);
}

# Query to add/remove pin to/from a content.
#
# + pinContents - Pin content details
# + return - SQL parameterized query
isolated function pinContentsQuery(types:PinContents pinContents) returns sql:ParameterizedQuery => `
    INSERT IGNORE INTO 
        pinned_content (user_email, content_id, pinned_at)
    VALUES (
        ${pinContents.userEmail},
        ${pinContents.contentId},
        CURRENT_TIMESTAMP
    );
`;

# Query to remove pin from a content.
#
# + pinContents - Pin content details
# + return - SQL parameterized query
isolated function unpinContentsQuery(types:PinContents pinContents) returns sql:ParameterizedQuery => `
    DELETE FROM 
        pinned_content
    WHERE 
        user_email = ${pinContents.userEmail}
        AND content_id = ${pinContents.contentId};
`;

# Query to get pinned content for a user.
#
# + userEmail - User email
# + limit - Number of records to retrieve
# + offset - Number of records to offset
# + isUser - Whether the requester is not an admin; admins also see content on hidden pages
# + return - SQL parameterized query
isolated function getPinnedContentsQuery(string userEmail, int 'limit, int 'offset, boolean isUser)
    returns sql:ParameterizedQuery {

    return sql:queryConcat(`
    SELECT
        c.content_id,
        c.section_id,
        c.content_link,
        c.content_type,
        c.content_sub_type,
        c.description,
        c.thumbnail,
        c.note,
        c.styling_info,
        c.content_order,
        c.created_on,
        c.tags,
        c.is_reused,
        c.is_visible,
        cl.status,
        COUNT(cmt.comment_id) AS comment_count,
        (
            SELECT 
            COUNT(cl_total.content_id)
            FROM 
            content_like cl_total 
            WHERE 
            cl_total.content_id = c.content_id AND cl_total.status = true 
        ) AS likes_count,
        pc.pinned_at
    FROM
        pinned_content pc
    INNER JOIN 
        content c ON pc.content_id = c.content_id
    LEFT JOIN
        (SELECT 
            content_id, status
        FROM 
            content_like 
        WHERE 
            user_id = (
                SELECT 
                    user_id 
                FROM 
                    user 
                WHERE 
                    email = ${userEmail}
            ) AND status = true
        ) AS cl ON c.content_id = cl.content_id
    LEFT JOIN 
        comment cmt 
        ON c.content_id = cmt.content_id
        AND cmt.is_deleted = false
    WHERE 
        pc.user_email = ${userEmail}
        AND c.is_deleted = false
        AND c.is_visible = 1
        AND `, contentOnVisiblePageForUser(isUser), `
    GROUP BY 
        c.content_id,
        c.section_id,
        c.content_link,
        c.content_type,
        c.content_sub_type,
        c.description,
        c.thumbnail,
        c.note,
        c.styling_info,
        c.content_order,
        c.created_on,
        c.tags,
        c.is_reused,
        c.is_visible,
        cl.status,
        pc.pinned_at
    ORDER BY pc.pinned_at DESC      
    LIMIT ${'limit} 
    OFFSET ${'offset} 
`);
}

# Query to check if user has any pinned content.
#
# + userEmail - User email
# + isUser - Whether the requester is not an admin; admins also see content on hidden pages
# + return - SQL parameterized query
isolated function getPinnedContentIdsQuery(string userEmail, boolean isUser) returns sql:ParameterizedQuery {
    return sql:queryConcat(`
    SELECT 
        pc.content_id
    FROM 
        pinned_content pc
    INNER JOIN 
        content c ON pc.content_id = c.content_id
    WHERE 
        pc.user_email = ${userEmail}
        AND c.is_deleted = false
        AND c.is_visible = 1
        AND `, contentOnVisiblePageForUser(isUser), `
`);
}

# Unified search function for all content queries.
#
# + filter - Content query filtersx
# + return - Parameterized query ready to execute
isolated function searchContentsQuery(ContentFilter filter) returns sql:ParameterizedQuery {
    sql:ParameterizedQuery query = sql:queryConcat(`
        SELECT
            c.content_id,
            c.section_id,
            c.content_link,
            c.content_type,
            c.content_sub_type,
            c.description,
            c.thumbnail,
            c.note,
            c.styling_info,
            c.content_order,
            c.created_on,
            c.tags,
            c.is_visible,
            c.is_reused,
            cl.status,
            COUNT(cmt.comment_id) AS comment_count,
            (
                SELECT COUNT(*)
                FROM content_like cl_total
                WHERE cl_total.content_id = c.content_id
                  AND cl_total.status = true
            ) AS likes_count
        FROM content c
        LEFT JOIN (
            SELECT content_id, status
            FROM content_like
                WHERE user_id = (SELECT user_id FROM user WHERE email = ${filter.userEmail})
              AND status = true
        ) AS cl ON c.content_id = cl.content_id
        LEFT JOIN comment cmt
               ON c.content_id = cmt.content_id
              AND cmt.is_deleted = false
        WHERE c.is_deleted = false
          AND c.is_visible = 1
          AND c.is_reused = 0
          AND (c.content_type IS NULL OR c.content_type != ${ROUTE_CONTENT_TYPE})
          AND `, contentOnVisiblePageForUser(filter.isUser), `
    `);

    if filter.mode == TEXT && filter.text is string {
        query = sql:queryConcat(query, `
            AND c.content_id IN (
                -- Match contents by description text
                SELECT content_id FROM content 
                WHERE description LIKE ${filter.text}
            )
        `);
    }

    else if filter.mode == TAGS {
        string[] trimmedTags = trimArray(filter.tags);

        // Add one FIND_IN_SET condition per tag
        foreach string tag in trimmedTags {
            query = sql:queryConcat(query, ` AND FIND_IN_SET(${tag}, c.tags) > 0`);
        }

        // If no tags provided, force empty result
        if trimmedTags.length() == 0 {
            query = sql:queryConcat(query, ` AND 1 = 0`);
        }
    }

    else if filter.mode == TAGS_AND_KEYWORDS {
        string[] trimmedTags = trimArray(filter.tags);
        string[] trimmedKeywords = trimArray(filter.keywords);

        sql:ParameterizedQuery[] conditions = [];

        // Tag filters
        foreach string tag in trimmedTags {
            conditions.push(`FIND_IN_SET(${tag}, c.tags) > 0`);
        }

        // Keyword filters 
        foreach string kw in trimmedKeywords {
            string pattern = "%" + kw + "%";
            conditions.push(`c.tags LIKE ${pattern}`);
        }

        if conditions.length() > 0 {
            // Combine all conditions with OR
            sql:ParameterizedQuery joined = conditions[0];
            foreach int i in 1 ..< conditions.length() {
                joined = sql:queryConcat(joined, ` OR `, conditions[i]);
            }

            query = sql:queryConcat(query, ` AND (`, joined, `)`);
        } else {
            query = sql:queryConcat(query, ` AND 1 = 0`);
        }
    }

    else if filter.mode == TRENDING && filter.trendingDescriptions is string[] {
        string[] trimmed = trimArray(filter.trendingDescriptions);

        if trimmed.length() == 0 {
            query = sql:queryConcat(query, ` AND 1 = 0`);
        } else {
            // Convert to value list for IN clause
            sql:Value[] values = from string d in trimmed
                select d;

            // Subquery to get the latest content by description
            sql:ParameterizedQuery latestSub = sql:queryConcat(`
                SELECT c.description, MAX(c.created_on) AS max_created
                FROM content c
                WHERE c.description IN (`, sql:arrayFlattenQuery(values), `)
                  AND c.is_deleted = false AND c.is_visible = 1 AND c.is_reused = 0
                  AND `, contentOnVisiblePageForUser(filter.isUser), `
                GROUP BY c.description
            `);

            // Only return content items matching the latest-created version
            query = sql:queryConcat(query, `
                AND EXISTS (
                    SELECT 1 FROM (`, latestSub, `) lp
                    WHERE lp.description = c.description
                      AND lp.max_created = c.created_on
                )
            `);
        }
    }

    else if filter.mode == CONTENT_IDS {
        if filter.contentIds.length() == 0 {
            query = sql:queryConcat(query, ` AND 1 = 0`);
        } else {
            sql:Value[] ids = from int id in filter.contentIds
                select id;
            query = sql:queryConcat(query, ` AND c.content_id IN (`, sql:arrayFlattenQuery(ids), `)`);
        }
    }

    // DEFAULT: no valid mode, no results
    else {
        query = sql:queryConcat(query, ` AND 1 = 0`);
    }

    sql:ParameterizedQuery footer = `
        GROUP BY
            c.content_id, 
            c.section_id, 
            c.content_link, 
            c.content_type, 
            c.content_sub_type,
            c.description,
            c.thumbnail, 
            c.note, 
            c.styling_info, 
            c.content_order, 
            c.created_on,
            c.tags, 
            c.is_visible, 
            c.is_reused, 
            cl.status,
            c.content_sub_type
        ORDER BY c.created_on DESC
    `;

    footer = sql:queryConcat(footer, ` LIMIT ${filter.'limit} OFFSET ${filter.'offset}`);

    return sql:queryConcat(query, footer);
}

# Query to get suggested content based on tags from user's pinned content.
#
# + userEmail - User email
# + 'limit - Number of records to retrieve
# + 'offset - Number of records to offset
# + isUser - Whether the requester is not an admin; admins also see content on hidden pages
# + return - SQL parameterized query
isolated function getSuggestedContentsQuery(string userEmail, int 'limit, int 'offset, boolean isUser)
    returns sql:ParameterizedQuery {

    return sql:queryConcat(`
    SELECT
        c.content_id,
        c.section_id,
        c.content_link,
        c.content_type,
        c.content_sub_type,
        c.description,
        c.thumbnail,
        c.note,
        c.styling_info,
        c.content_order,
        c.created_on,
        c.tags,
        c.is_visible,
        cl.status,
        COUNT(cmt.comment_id) AS comment_count,
        (
            SELECT COUNT(cl_total.content_id)
            FROM content_like cl_total
            WHERE cl_total.content_id = c.content_id
              AND cl_total.status = true
        ) AS likes_count
    FROM content c
    LEFT JOIN (
        SELECT content_id, status
        FROM content_like
        WHERE user_id = (
            SELECT user_id
            FROM user
            WHERE email = ${userEmail}
        )
          AND status = true
    ) AS cl ON c.content_id = cl.content_id
    LEFT JOIN comment cmt
           ON c.content_id = cmt.content_id
          AND cmt.is_deleted = false
    WHERE
        c.is_deleted = false
        AND c.is_visible = 1
        AND `, contentOnVisiblePageForUser(isUser), `
        AND c.tags IS NOT NULL
        AND c.tags <> ''
        AND EXISTS (
            SELECT 1
            FROM (
                SELECT DISTINCT TRIM(j.tag) AS tag
                FROM pinned_content pc
                JOIN content c2 ON c2.content_id = pc.content_id
                JOIN JSON_TABLE(
                    CONCAT('[\"', REPLACE(c2.tags, ',', '\",\"'), '\"]'),
                    '$[*]' COLUMNS (tag VARCHAR(255) PATH '$')
                ) AS j
                WHERE pc.user_email = ${userEmail}
                  AND c2.is_deleted = false
                  AND c2.is_visible = 1
                  AND c2.tags IS NOT NULL
                  AND c2.tags <> ''
                  AND TRIM(j.tag) <> ''
            ) user_tags
        )
        AND c.content_id NOT IN (
            SELECT pc2.content_id
            FROM pinned_content pc2
            WHERE pc2.user_email = ${userEmail}
        )
        AND EXISTS (
            SELECT 1
            FROM (
                SELECT DISTINCT TRIM(j.tag) AS tag
                FROM pinned_content pc
                JOIN content c2 ON c2.content_id = pc.content_id
                JOIN JSON_TABLE(
                    CONCAT('[\"', REPLACE(c2.tags, ',', '\",\"'), '\"]'),
                    '$[*]' COLUMNS (tag VARCHAR(255) PATH '$')
                ) AS j
                WHERE pc.user_email = ${userEmail}
                  AND c2.is_deleted = false
                  AND c2.is_visible = 1
                  AND c2.tags IS NOT NULL
                  AND c2.tags <> ''
                  AND TRIM(j.tag) <> ''
            ) user_tags
            WHERE FIND_IN_SET(user_tags.tag, c.tags) > 0
        )
    GROUP BY
        c.content_id,
        c.section_id,
        c.content_link,
        c.content_type,
        c.content_sub_type,
        c.description,
        c.thumbnail,
        c.note,
        c.styling_info,
        c.content_order,
        c.created_on,
        c.tags,
        c.is_visible,
        cl.status,
        c.content_sub_type
    ORDER BY c.created_on DESC
    LIMIT ${'limit}
    OFFSET ${'offset}
`);
}

# Query to get the names of the most viewed contents, ordered by the number of different users who viewed them.
#
# + lookbackDays - Number of past days to look at
# + candidatesCount - Maximum number of content names to return
# + isUser - Whether the requester is not an admin; admins also see content on hidden pages
# + return - SQL parameterized query
isolated function getTrendingContentNamesQuery(int lookbackDays, int candidatesCount, boolean isUser)
    returns sql:ParameterizedQuery {

    return sql:queryConcat(`
    SELECT
        c.description
    FROM
        user_activity_logs l
    INNER JOIN
        content c ON c.content_id = l.content_id
    WHERE
        l.event_type IN ('VIEW', 'PREVIEW', 'CARD_VIEW')
        AND COALESCE(LOWER(JSON_UNQUOTE(JSON_EXTRACT(l.metadata, '$.source'))), '') <> 'modal_open_in_new_tab'
        AND l.event_timestamp >= DATE_SUB(NOW(), INTERVAL ${lookbackDays} DAY)
        AND c.is_deleted = false
        AND c.is_visible = 1
        AND c.is_reused = 0
        AND (c.content_type IS NULL OR c.content_type != ${ROUTE_CONTENT_TYPE})
        AND c.description IS NOT NULL
        AND c.description != ''
        AND `, contentOnVisiblePageForUser(isUser), `
    GROUP BY
        c.description
    ORDER BY
        COUNT(DISTINCT l.user_email) DESC,
        COUNT(*) DESC,
        c.description ASC
    LIMIT ${candidatesCount}
`);
}

# Query to get what a user searched for and viewed recently, newest first. Each different search and each
# different content is returned once, at the time it happened last.
#
# + userEmail - User email
# + lookbackDays - Number of past days to look at
# + rowLimit - Maximum number of different searches and contents to return
# + isUser - Whether the requester is not an admin; admins also see content on hidden pages
# + return - SQL parameterized query
isolated function getRecentActivityQuery(string userEmail, int lookbackDays, int rowLimit, boolean isUser)
    returns sql:ParameterizedQuery {

    return sql:queryConcat(`
    SELECT
        a.kind AS event_type,
        LOWER(TRIM(a.search_text)) AS search_text,
        a.content_name AS content_name
    FROM (
        SELECT
            CASE WHEN l.event_type = 'SEARCH' THEN 'SEARCH' ELSE 'VIEW' END AS kind,
            CASE
                WHEN l.event_type = 'SEARCH' THEN IF(
                    JSON_TYPE(JSON_EXTRACT(l.metadata, '$.query')) = 'STRING',
                    JSON_UNQUOTE(JSON_EXTRACT(l.metadata, '$.query')),
                    NULL
                )
            END AS search_text,
            CASE WHEN l.event_type = 'SEARCH' THEN NULL ELSE c.description END AS content_name,
            l.event_timestamp AS happened_at,
            l.id AS log_id
        FROM
            user_activity_logs l
        LEFT JOIN
            content c ON c.content_id = l.content_id
            AND c.is_deleted = false
            AND c.is_visible = 1
            AND c.is_reused = 0
            AND (c.content_type IS NULL OR c.content_type != ${ROUTE_CONTENT_TYPE})
            AND `, contentOnVisiblePageForUser(isUser), `
        WHERE
            l.user_email = ${userEmail}
            AND l.event_timestamp >= DATE_SUB(NOW(), INTERVAL ${lookbackDays} DAY)
            AND (
                l.event_type = 'SEARCH'
                OR (l.event_type IN ('VIEW', 'PREVIEW', 'CARD_VIEW') AND c.content_id IS NOT NULL)
            )
    ) a
    WHERE
        (a.kind = 'SEARCH' AND a.search_text IS NOT NULL AND TRIM(a.search_text) != '')
        OR (a.kind = 'VIEW' AND a.content_name IS NOT NULL AND a.content_name != '')
    GROUP BY
        a.kind,
        LOWER(TRIM(a.search_text)),
        a.content_name
    ORDER BY
        MAX(a.happened_at) DESC,
        MAX(a.log_id) DESC
    LIMIT ${rowLimit}
`);
}

# Query to get the contents a user last viewed, newest first, each once.
#
# + userEmail - User email, lower case as it is stored in the activity log
# + 'limit - Maximum number of contents to return
# + isUser - Whether the requester is not an admin; admins also see content on hidden pages
# + return - SQL parameterized query
isolated function getRecentVerifiedViewIdsQuery(string userEmail, int 'limit, boolean isUser)
    returns sql:ParameterizedQuery {

    return sql:queryConcat(`
    SELECT
        l.content_id
    FROM
        user_activity_logs l
    INNER JOIN
        content c ON c.content_id = l.content_id
        AND c.is_deleted = false
        AND c.is_visible = 1
        AND c.is_reused = 0
        AND (c.content_type IS NULL OR c.content_type != ${ROUTE_CONTENT_TYPE})
        AND `, contentOnVisiblePageForUser(isUser), `
    WHERE
        l.user_email = ${userEmail}
        AND l.event_type = 'VIEW'
        AND JSON_UNQUOTE(JSON_EXTRACT(l.metadata, '$.verifiedView')) = 'true'
    GROUP BY
        l.content_id
    ORDER BY
        MAX(l.event_timestamp) DESC,
        MAX(l.id) DESC
    LIMIT ${'limit}
`);
}

# What the admin list searches and filters by, as the rest of a WHERE clause (after "c.is_deleted = false AND c.is_reused = 0").
#
# + filter - Search, area (a page and all pages under it) and, when `withStatus`, status
# + withStatus - Whether to apply the status filter (the counts leave it out)
# + return - SQL parameterized query
isolated function adminContentConditions(AdminContentFilter filter, boolean withStatus) returns sql:ParameterizedQuery {
    sql:ParameterizedQuery conditions = ``;
    int? contentId = filter.contentId;
    if contentId is int {
        conditions = sql:queryConcat(conditions, ` AND c.content_id = ${contentId}`);
    }
    string? search = filter.search;
    if search is string && search.trim() != "" {
        // % and _ typed by the admin mean themselves, not "anything"
        string escaped = escapeLikeText(search.trim());
        string pattern = "%" + escaped + "%";
        conditions = sql:queryConcat(conditions, ` AND (c.description LIKE ${pattern} ESCAPE '\\'
            OR c.tags LIKE ${pattern} ESCAPE '\\' OR c.created_by LIKE ${pattern} ESCAPE '\\')`);
    }
    string? area = filter.area;
    if area is string && area.trim() != "" {
        conditions = sql:queryConcat(conditions, ` AND COALESCE(rs.route_id, rc.route_id) IN (
            WITH RECURSIVE area_routes AS (
                SELECT route_id FROM route WHERE route_path = ${area.trim()} AND is_deleted = false
                UNION ALL
                SELECT r.route_id FROM route r JOIN area_routes a ON r.parent_id = a.route_id WHERE r.is_deleted = false
            )
            SELECT route_id FROM area_routes)`);
    }
    string? status = filter.status;
    if withStatus && status == "published" {
        conditions = sql:queryConcat(conditions, ` AND c.is_visible = 1`);
    } else if withStatus && status == "hidden" {
        conditions = sql:queryConcat(conditions, ` AND c.is_visible = 0`);
    } else if withStatus && status == "mustread" {
        conditions = sql:queryConcat(conditions, ` AND m.content_id IS NOT NULL`);
    } else if withStatus && status == "review" {
        conditions = sql:queryConcat(conditions, ` AND c.is_visible = 1
            AND (c.last_verified_on IS NULL OR c.last_verified_on < DATE_SUB(CURRENT_TIMESTAMP(), INTERVAL ${VERIFY_AFTER_DAYS} DAY))`);
    }
    return conditions;
}

# Query to get one page of every content, with where it lives, for the admin list.
#
# + filter - What to find, and which page
# + return - SQL parameterized query
isolated function getAdminContentsQuery(AdminContentFilter filter) returns sql:ParameterizedQuery {
    sql:ParameterizedQuery base = `
        SELECT
            c.content_id,
            c.description,
            c.content_link,
            c.content_type,
            c.content_sub_type,
            c.tags,
            c.note,
            c.thumbnail,
            c.is_visible,
            c.is_reused,
            c.created_on,
            c.created_by,
            c.last_verified_on,
            c.last_verified_by,
            c.styling_info,
            DATE_FORMAT(m.marked_at, '%Y-%m-%d %H:%i:%s') AS must_read_since,
            c.section_id,
            s.title AS section_title,
            COALESCE(rs.route_id, rc.route_id) AS page_id,
            COALESCE(rs.menu_item, rc.menu_item) AS page_name,
            COALESCE(rs.route_path, rc.route_path) AS page_path
        FROM
            content c
        LEFT JOIN section s ON s.section_id = c.section_id AND s.is_deleted = false
        LEFT JOIN route rs ON rs.route_id = s.route_id AND rs.is_deleted = false
        LEFT JOIN route rc ON rc.route_id = c.route_id AND rc.is_deleted = false
        LEFT JOIN must_read_content m ON m.content_id = c.content_id
        WHERE
            c.is_deleted = false`;
    return sql:queryConcat(base, adminCopyCondition(filter), adminContentConditions(filter, true),
            ` ORDER BY c.created_on DESC, c.content_id DESC LIMIT ${filter.'limit} OFFSET ${filter.'offset}`);
}

# Query to count the contents the admin list matches, with and without its status filter.
#
# + filter - What to find
# + return - SQL parameterized query
isolated function getAdminContentCountsQuery(AdminContentFilter filter) returns sql:ParameterizedQuery {
    sql:ParameterizedQuery base = `
        SELECT
            COUNT(*) AS total,
            CAST(COALESCE(SUM(CASE WHEN c.is_visible = 1 THEN 1 ELSE 0 END), 0) AS SIGNED) AS published,
            CAST(COALESCE(SUM(CASE WHEN c.is_visible = 0 THEN 1 ELSE 0 END), 0) AS SIGNED) AS hidden,
            CAST(COALESCE(SUM(CASE WHEN c.is_visible = 1 AND (c.last_verified_on IS NULL
                OR c.last_verified_on < DATE_SUB(CURRENT_TIMESTAMP(), INTERVAL ${VERIFY_AFTER_DAYS} DAY))
                THEN 1 ELSE 0 END), 0) AS SIGNED) AS toReview,
            CAST(COALESCE(SUM(CASE WHEN m.content_id IS NOT NULL THEN 1 ELSE 0 END), 0) AS SIGNED) AS mustReads
        FROM
            content c
        LEFT JOIN section s ON s.section_id = c.section_id AND s.is_deleted = false
        LEFT JOIN route rs ON rs.route_id = s.route_id AND rs.is_deleted = false
        LEFT JOIN route rc ON rc.route_id = c.route_id AND rc.is_deleted = false
        LEFT JOIN must_read_content m ON m.content_id = c.content_id
        WHERE
            c.is_deleted = false`;
    return sql:queryConcat(base, adminCopyCondition(filter), adminContentConditions(filter, false));
}

# Leaves second copies out of the admin list, except when one content is asked for by its ID.
#
# + filter - What to find
# + return - The condition to add
isolated function adminCopyCondition(AdminContentFilter filter) returns sql:ParameterizedQuery =>
    filter.contentId is int ? `` : ` AND c.is_reused = 0`;

# Query to read who published the Home layout, and when. No row means nothing was published.
#
# + return - SQL parameterized query
isolated function getHomeLayoutInfoQuery() returns sql:ParameterizedQuery => `
    SELECT
        published_by,
        DATE_FORMAT(published_at, '%Y-%m-%d %H:%i:%s') AS published_at
    FROM
        home_page_layout
    WHERE
        id = 1
`;

# Query to read when the Home layout was published, and hold the row until the transaction ends. No row means nothing
# was published. It must give the time written exactly as getHomeLayoutInfoQuery does (whole seconds, '%Y-%m-%d %H:%i:%s'): the
# editor sends back what that query gave, and the two are compared as text.
#
# + return - SQL parameterized query
isolated function getHomeLayoutPublishedAtForUpdateQuery() returns sql:ParameterizedQuery => `
    SELECT
        DATE_FORMAT(published_at, '%Y-%m-%d %H:%i:%s') AS published_at
    FROM
        home_page_layout
    WHERE
        id = 1
    FOR UPDATE
`;

# Query to read the Home sections, top to bottom.
#
# + return - SQL parameterized query
isolated function getHomeSectionsQuery() returns sql:ParameterizedQuery => `
    SELECT section, is_visible FROM home_page_section ORDER BY sort_order
`;

# Query to read the quick-link pages, in order.
#
# + return - SQL parameterized query
isolated function getHomeQuickLinksQuery() returns sql:ParameterizedQuery => `
    SELECT
        COALESCE(
            (SELECT r.route_path FROM route r WHERE r.route_id = q.route_id AND r.is_deleted = false),
            q.page_path
        ) AS page_path
    FROM home_page_quick_link q
    ORDER BY q.sort_order
`;

# Query to read the cards of Today's briefing, in order. A material card shows its content's current title, link and
# type; the copy saved when it was chosen is used only when the content can no longer be found.
#
# + return - SQL parameterized query
isolated function getHomeCardsQuery() returns sql:ParameterizedQuery {
    return sql:queryConcat(`
    SELECT
        card_id,
        card_type,
        is_visible,
        size,
        eyebrow,
        title,
        text,
        link_label,
        COALESCE(
            (SELECT r.route_path FROM route r WHERE r.route_id = c.route_id AND r.is_deleted = false),
            c.page_path
        ) AS page_path,
        scene,
        DATE_FORMAT(show_from, '%Y-%m-%d') AS show_from,
        DATE_FORMAT(show_until, '%Y-%m-%d') AS show_until,
        material_content_id,
        COALESCE(
            NULLIF((SELECT ct.description FROM content ct WHERE ct.content_id = c.material_content_id AND COALESCE(ct.is_deleted, 0) = 0), ''),
            c.material_title
        ) AS material_title,
        COALESCE(
            (SELECT ct.content_link FROM content ct WHERE ct.content_id = c.material_content_id AND COALESCE(ct.is_deleted, 0) = 0
                AND BINARY LEFT(ct.content_link, 8) = 'https://'),
            c.material_link
        ) AS material_link,
        COALESCE(
            (SELECT ct.content_type FROM content ct WHERE ct.content_id = c.material_content_id AND COALESCE(ct.is_deleted, 0) = 0),
            c.material_type
        ) AS material_type,
        (SELECT CAST(CASE WHEN `, pageOrAncestorHidden(
            `COALESCE(ct.route_id, (SELECT hs.route_id FROM section hs WHERE hs.section_id = ct.section_id))`), ` THEN 0 ELSE ct.is_visible END AS SIGNED)
            FROM content ct WHERE ct.content_id = c.material_content_id AND COALESCE(ct.is_deleted, 0) = 0) AS material_available
    FROM
        home_page_card c
    ORDER BY
        c.sort_order
`);
}

# Query to insert one Home section.
#
# + sortOrder - Place on the page
# + section - The section
# + return - SQL parameterized query
isolated function insertHomeSectionQuery(int sortOrder, types:HomeLayoutSection section) returns sql:ParameterizedQuery => `
    INSERT INTO home_page_section (sort_order, section, is_visible)
    VALUES (${sortOrder}, ${section.id}, ${section.visible})
`;

# Query to insert one quick-link page.
#
# + sortOrder - Place among the tiles
# + pagePath - Path of the page
# + return - SQL parameterized query
isolated function insertHomeQuickLinkQuery(int sortOrder, string pagePath) returns sql:ParameterizedQuery => `
    INSERT INTO home_page_quick_link (sort_order, page_path, route_id)
    VALUES (
        ${sortOrder}, ${pagePath},
        (SELECT route_id FROM route WHERE route_path = ${pagePath} AND is_deleted = false LIMIT 1)
    )
`;

# Query to insert one card of Today's briefing.
#
# + sortOrder - Place in the briefing
# + card - The card
# + return - SQL parameterized query
isolated function insertHomeCardQuery(int sortOrder, types:HomeLayoutCard card) returns sql:ParameterizedQuery {
    types:HomeLayoutMaterial? material = card.material;
    return `
        INSERT INTO home_page_card (
            sort_order, card_id, card_type, is_visible, size, eyebrow, title, text, link_label, page_path, route_id,
            scene, show_from, show_until, material_content_id, material_title, material_link, material_type
        )
        VALUES (
            ${sortOrder}, ${card.id}, ${card.'type}, ${card.visible}, ${card.size}, ${card.eyebrow}, ${card.title},
            ${card.text}, ${card.linkLabel}, ${card.pagePath},
            (SELECT route_id FROM route WHERE route_path = ${card.pagePath} AND is_deleted = false LIMIT 1),
            ${card.scene}, ${card.showFrom}, ${card.showUntil},
            ${material?.contentId}, ${material?.title}, ${material?.link}, ${material?.'type}
        )`;
}

# Query to get the banner above the hero text of Home, with what it opens read as it is now: a page by its id, a content by its id.
#
# + return - SQL parameterized query
isolated function getHomeBannerQuery() returns sql:ParameterizedQuery {
    return sql:queryConcat(`
    SELECT
        b.is_visible,
        b.tag,
        b.text,
        b.link_label,
        b.link_kind,
        COALESCE(
            (SELECT r.route_path FROM route r WHERE r.route_id = b.route_id AND r.is_deleted = false),
            b.page_path
        ) AS page_path,
        CAST(EXISTS(SELECT 1 FROM route r2 WHERE r2.is_deleted = false
            AND (CASE WHEN b.route_id IS NOT NULL THEN r2.route_id = b.route_id ELSE r2.route_path = b.page_path END)
            AND NOT `, pageOrAncestorHidden(`r2.route_id`), `) AS SIGNED) AS page_available,
        b.material_content_id,
        COALESCE(
            NULLIF((SELECT ct.description FROM content ct WHERE ct.content_id = b.material_content_id AND COALESCE(ct.is_deleted, 0) = 0), ''),
            b.material_title
        ) AS material_title,
        COALESCE(
            (SELECT ct.content_link FROM content ct WHERE ct.content_id = b.material_content_id AND COALESCE(ct.is_deleted, 0) = 0
                AND BINARY LEFT(ct.content_link, 8) = 'https://'),
            b.material_link
        ) AS material_link,
        COALESCE(
            (SELECT ct.content_type FROM content ct WHERE ct.content_id = b.material_content_id AND COALESCE(ct.is_deleted, 0) = 0),
            b.material_type
        ) AS material_type,
        (SELECT CAST(CASE WHEN `, pageOrAncestorHidden(
            `COALESCE(ct.route_id, (SELECT hs.route_id FROM section hs WHERE hs.section_id = ct.section_id))`), ` THEN 0 WHEN BINARY LEFT(ct.content_link, 8) <> 'https://' THEN 0 ELSE ct.is_visible END AS SIGNED)
            FROM content ct WHERE ct.content_id = b.material_content_id AND COALESCE(ct.is_deleted, 0) = 0) AS material_available,
        b.external_url
    FROM
        home_page_banner b
`);
}

# The words without the spaces around them, or nothing when only spaces are left.
#
# + words - The words, if any
# + return - The trimmed words, or nil
isolated function trimmedOrNil(string? words) returns string? {
    if words is () {
        return ();
    }
    string trimmed = words.trim();
    return trimmed == "" ? () : trimmed;
}

# Query to insert the banner above the hero text of Home. Only what its kind of link needs is kept.
#
# + banner - The banner
# + return - SQL parameterized query
isolated function insertHomeBannerQuery(types:HomeLayoutBanner banner) returns sql:ParameterizedQuery {
    string? pagePath = banner.kind == "page" ? banner.pagePath : ();
    types:HomeLayoutMaterial? material = banner.kind == "material" ? banner.material : ();
    string? url = banner.kind == "external" ? banner.url : ();
    string? tag = trimmedOrNil(banner.tag);
    string? linkLabel = trimmedOrNil(banner.linkLabel);
    return `
        INSERT INTO home_page_banner (
            id, is_visible, tag, text, link_label, link_kind, page_path, route_id,
            material_content_id, material_title, material_link, material_type, external_url
        )
        VALUES (
            1, ${banner.visible}, ${tag}, ${banner.text.trim()}, ${linkLabel}, ${banner.kind}, ${pagePath},
            (SELECT route_id FROM route WHERE route_path = ${pagePath} AND is_deleted = false LIMIT 1),
            ${material?.contentId}, ${material?.title}, ${material?.link}, ${material?.'type}, ${url}
        )`;
}

# Query to record who published the Home layout and when, replacing the record before it.
# The time always moves on by at least a second from the one before, so two publishes in the same second still have different times:
# the time is what an editor sends back to say which layout it started from.
#
# + publishedBy - Email of the admin publishing it
# + return - SQL parameterized query
isolated function saveHomeLayoutInfoQuery(string publishedBy) returns sql:ParameterizedQuery => `
    INSERT INTO home_page_layout (id, published_by)
    VALUES (1, ${publishedBy})
    ON DUPLICATE KEY UPDATE
        published_by = VALUES(published_by),
        published_at = GREATEST(CURRENT_TIMESTAMP, DATE_ADD(published_at, INTERVAL 1 SECOND))
`;

# Query to get all customer testimonials (admin view).
#
# + return - SQL parameterized query
isolated function getAllTestimonialsQuery() returns sql:ParameterizedQuery => `
    SELECT 
        id,
        logo_url,
        name,
        sub_title,
        website_url,
        link_label,
        is_shareable,
        created_by,
        updated_by,
        created_at,
        updated_at
    FROM 
        customer_testimonial
    WHERE 
        is_deleted = FALSE
    ORDER BY 
        created_at DESC
`;

# Query to create a new customer testimonial.
#
# + testimonial - Testimonial create payload
# + createdBy - User email who created
# + return - SQL parameterized query
isolated function createTestimonialQuery(CustomerTestimonialCreatePayload testimonial, string createdBy)
    returns sql:ParameterizedQuery => `
    INSERT INTO customer_testimonial (
        logo_url,
        name,
        sub_title,
        website_url,
        link_label,
        is_shareable,
        is_deleted,
        created_by,
        updated_by
    ) VALUES (
        ${testimonial.logoUrl},
        ${testimonial.name},
        ${testimonial.subTitle},
        ${testimonial.websiteUrl},
        ${testimonial.linkLabel},
        ${testimonial.isShareable ?: true},
        FALSE,
        ${createdBy},
        ${createdBy}
    )
`;

# Query to update a customer testimonial.
#
# + id - Testimonial ID
# + testimonial - Testimonial update payload
# + updatedBy - User email who updated
# + return - SQL parameterized query
isolated function updateTestimonialQuery(int id, CustomerTestimonialUpdatePayload testimonial, string updatedBy)
    returns sql:ParameterizedQuery {

    sql:ParameterizedQuery sqlQuery = `
        UPDATE customer_testimonial
        SET 
    `;

    sql:ParameterizedQuery[] sqlQueries = [];

    sqlQueries.push(` updated_by = ${updatedBy} `);
    sqlQueries.push(` updated_at = CURRENT_TIMESTAMP `);

    if testimonial.logoUrl is string {
        sqlQueries.push(` logo_url = ${testimonial.logoUrl} `);
    }

    if testimonial.name is string {
        sqlQueries.push(` name = ${testimonial.name} `);
    }

    if testimonial.subTitle is string {
        sqlQueries.push(` sub_title = ${testimonial.subTitle} `);
    }

    if testimonial.websiteUrl is string {
        sqlQueries.push(` website_url = ${testimonial.websiteUrl} `);
    }

    if testimonial.linkLabel is string {
        sqlQueries.push(` link_label = ${testimonial.linkLabel} `);
    }

    if testimonial.isShareable is boolean {
        sqlQueries.push(` is_shareable = ${testimonial.isShareable} `);
    }

    sqlQuery = buildSqlUpdateQuery(sqlQuery, sqlQueries);
    return sql:queryConcat(sqlQuery, ` WHERE id = ${id} AND is_deleted = FALSE`);
}

# Query to delete a customer testimonial (soft delete).
#
# + id - Testimonial ID
# + return - SQL parameterized query
isolated function deleteTestimonialQuery(int id) returns sql:ParameterizedQuery => `
    UPDATE customer_testimonial
    SET is_deleted = TRUE,
        updated_at = CURRENT_TIMESTAMP
    WHERE id = ${id}
    AND is_deleted = FALSE
`;

# Query to get testimonial by ID.
#
# + id - Testimonial ID
# + return - SQL parameterized query
isolated function getTestimonialByIdQuery(int id) returns sql:ParameterizedQuery => `
    SELECT 
        id,
        logo_url,
        name,
        sub_title,
        website_url,
        link_label,
        is_shareable,
        created_by,
        updated_by,
        created_at,
        updated_at
    FROM 
        customer_testimonial
    WHERE 
        id = ${id}
        AND is_deleted = FALSE
`;

# Create a new quiz.
#
# + quiz - Quiz payload details
# + createdBy - User email who created the quiz
# + return - SQL parameterized query
isolated function createQuizQuery(QuizCreatePayload quiz, string createdBy) returns sql:ParameterizedQuery => `
    INSERT INTO quiz (
        title,
        description,
        thumbnail,
        passing_score,
        due_date,
        assigned_user_ids,
        status,
        created_by,
        updated_by
    ) VALUES (
        ${quiz.title},
        ${quiz.description},
        ${quiz.thumbnail},
        ${quiz.passingScore},
        ${formatDateTime(quiz.dueDate)},
        ${quiz.assignedUserIds.toJsonString()},
        ${quiz.status},
        ${createdBy},
        ${createdBy}
    )
`;

# Delete all answers for a quiz.
#
# + quizId - Quiz ID
# + return - SQL parameterized query
isolated function deleteAnswersByQuizIdQuery(int quizId) returns sql:ParameterizedQuery => `
    DELETE 
    FROM answer 
    WHERE 
        question_id IN (SELECT question_id 
    FROM question 
    WHERE 
        quiz_id = ${quizId})
`;

# Mark questions of a quiz as deleted.
#
# + quizId - Quiz ID
# + return - SQL parameterized query
isolated function deleteQuestionsByQuizIdQuery(int quizId) returns sql:ParameterizedQuery => `
    UPDATE 
        question 
    SET is_deleted = true 
    WHERE 
        quiz_id = ${quizId}
        AND is_deleted = false
`;

# Get quizzes with question count.
#
# + userId - Optional User ID. When provided, returns only the user's published quizzes.
# + return - SQL parameterized query
isolated function getQuizzesQuery(int? userId = ()) returns sql:ParameterizedQuery {
    sql:ParameterizedQuery query = `
        SELECT
            q.quiz_id,
            q.title AS quiz_title,
            q.description AS quiz_description,
            q.thumbnail,
            q.passing_score,
            q.due_date,
            q.assigned_user_ids,
            q.status,
            q.is_deleted,
            q.created_by,
            q.updated_by,
            q.created_at,
            q.updated_at,
            COUNT(qn.question_id) AS total_questions
        FROM quiz q
        LEFT JOIN question qn ON qn.quiz_id = q.quiz_id AND qn.is_deleted = false
        WHERE q.is_deleted = false
    `;

    if userId is int {
        query = sql:queryConcat(query, `
            AND q.status = ${PUBLISHED}
            AND q.assigned_user_ids IS NOT NULL
            AND JSON_CONTAINS(q.assigned_user_ids, JSON_ARRAY(${userId}))
        `);
    }

    query = sql:queryConcat(query, `
        GROUP BY q.quiz_id
        ORDER BY q.created_at DESC
    `);

    return query;
}

# Get the status of a quiz.
#
# + quizId - Quiz ID
# + return - SQL parameterized query
isolated function getQuizStatusQuery(int quizId) returns sql:ParameterizedQuery => `
    SELECT 
        status
    FROM 
        quiz 
    WHERE 
        quiz_id = ${quizId} 
        AND is_deleted = false
`;

# Get the status of a quiz by answer ID.
#
# + answerId - Answer ID
# + return - SQL parameterized query
isolated function getQuizStatusByAnswerIdQuery(int answerId) returns sql:ParameterizedQuery => `
    SELECT
        qz.quiz_id
    FROM
        quiz qz
    JOIN
        question q ON qz.quiz_id = q.quiz_id
    JOIN
        answer a ON q.question_id = a.question_id
    WHERE
        a.answer_id = ${answerId}
        AND qz.is_deleted = false
        AND q.is_deleted = false
`;

# Get quiz details by ID.
#
# + quizId - Quiz ID
# + return - SQL parameterized query
isolated function getQuizByIdQuery(int quizId) returns sql:ParameterizedQuery => `
    SELECT
        quiz_id, 
        title AS quiz_title, 
        description AS quiz_description, 
        thumbnail, 
        passing_score,
        due_date, 
        assigned_user_ids, 
        status,
        is_deleted,
        created_by, 
        updated_by, 
        created_at, 
        updated_at,
        (SELECT COUNT(*) FROM question WHERE quiz_id = ${quizId} AND is_deleted = false) AS total_questions
    FROM quiz
    WHERE 
        quiz_id = ${quizId} 
        AND is_deleted = false
`;

# Update quiz with selective field updates.
#
# + quizId - Quiz ID
# + payload - Update quiz payload
# + updatedBy - User email who updated the quiz
# + return - SQL parameterized query
isolated function updateQuizQuery(int quizId, QuizUpdatePayload payload, string updatedBy)
        returns sql:ParameterizedQuery {

    sql:ParameterizedQuery[] clauses = [`updated_by = ${updatedBy}`];

    if payload.title is string {
        clauses.push(`title = ${payload.title}`);
    }
    if payload.description is string {
        clauses.push(`description = ${payload.description}`);
    }
    if payload.thumbnail is string {
        clauses.push(`thumbnail = ${payload.thumbnail}`);
    }
    if payload.passingScore is int {
        clauses.push(`passing_score = ${payload.passingScore}`);
    }
    if payload.dueDate is string {
        clauses.push(`due_date = ${formatDateTime(payload.dueDate)}`);
    }
    if payload.assignedUserIds is int[] {
        string jsonVal = (<int[]>payload.assignedUserIds).toJsonString();
        clauses.push(`assigned_user_ids = ${jsonVal}`);
    }

    if payload.status is string {
        clauses.push(`status = ${payload.status}`);
    }

    sql:ParameterizedQuery q = `UPDATE quiz SET `;
    boolean isFirst = true;
    foreach var clause in clauses {
        if !isFirst {
            q = sql:queryConcat(q, `, `);
        }
        q = sql:queryConcat(q, clause);
        isFirst = false;
    }
    return sql:queryConcat(q, ` WHERE quiz_id = ${quizId} AND is_deleted = false`);
}

# Update assignees of a quiz.
#
# + quizId - Quiz ID
# + userIds - Array of user IDs to assign
# + updatedBy - User email who made the assignment
# + return - SQL parameterized query
isolated function updateAssigneesQuery(int quizId, int[] userIds, string updatedBy)
        returns sql:ParameterizedQuery => `

    UPDATE 
        quiz
    SET
        assigned_user_ids = ${userIds.toJsonString()}, 
        updated_by = ${updatedBy}
    WHERE 
        quiz_id = ${quizId} 
        AND is_deleted = false
`;

# Mark a quiz as deleted.
#
# + quizId - Quiz ID
# + return - SQL parameterized query
isolated function deleteQuizQuery(int quizId) returns sql:ParameterizedQuery => `
    UPDATE 
        quiz 
    SET 
        is_deleted = true 
    WHERE 
        quiz_id = ${quizId} 
        AND is_deleted = false
`;

# Get all questions for a quiz.
#
# + quizId - Quiz ID
# + return - SQL parameterized query
isolated function getQuestionsByQuizIdQuery(int quizId) returns sql:ParameterizedQuery => `
    SELECT
        question_id, 
        question_number, 
        quiz_id, 
        question_text,
        question_type,
        COALESCE(ref_links, JSON_ARRAY()) AS ref_links, 
        is_deleted, 
        created_by, 
        updated_by, 
        created_at, 
        updated_at
    FROM question
    WHERE quiz_id = ${quizId} AND is_deleted = false
    ORDER BY question_number ASC
`;

# Get question by ID.
#
# + questionId - Question ID
# + return - SQL parameterized query
isolated function getQuestionByIdQuery(int questionId) returns sql:ParameterizedQuery => `
    SELECT
        question_id,
        question_number,
        quiz_id,
        question_text,
        question_type,
        COALESCE(ref_links, JSON_ARRAY()) AS ref_links,
        is_deleted,
        created_by,
        updated_by,
        created_at,
        updated_at
    FROM question
    WHERE question_id = ${questionId}
        AND is_deleted = false
`;

# Create a new question for a quiz.
#
# + quizId - Quiz ID
# + q - Question payload
# + createdBy - User email who created the question
# + return - SQL parameterized query
isolated function createQuestionQuery(int quizId, QuestionCreatePayload q, string createdBy)
        returns sql:ParameterizedQuery => `
    INSERT INTO question (
        question_number,
        quiz_id,
        question_text,
        question_type,
        ref_links,
        created_by,
        updated_by
    ) VALUES (
        ${q.questionNumber},
        ${quizId},
        ${q.questionText},
        ${q.questionType},
        ${(q.refLinks is string[] ? (<string[]>q.refLinks).toJsonString() : null)},
        ${createdBy},
        ${createdBy}
    )
    ON DUPLICATE KEY UPDATE
        question_id = LAST_INSERT_ID(question_id),
        question_text = VALUES(question_text),
        question_type = VALUES(question_type),
        ref_links = VALUES(ref_links),
        updated_by = VALUES(updated_by),
        is_deleted = false
`;

# Update a question with selective field updates.
#
# + questionId - Question ID
# + payload - Update question payload
# + updatedBy - User email who updated the question
# + return - SQL parameterized query
isolated function updateQuestionQuery(int questionId, QuestionUpdatePayload payload, string updatedBy)
        returns sql:ParameterizedQuery {

    sql:ParameterizedQuery[] clauses = [`updated_by = ${updatedBy}`];

    if payload.questionText is string {
        clauses.push(`question_text = ${payload.questionText}`);
    }
    if payload.questionType is string {
        clauses.push(`question_type = ${payload.questionType}`);
    }
    if payload.refLinks is string[] {
        string jsonVal = (<string[]>payload.refLinks).toJsonString();
        clauses.push(`ref_links = ${jsonVal}`);
    }

    sql:ParameterizedQuery q = `UPDATE question SET `;
    boolean isFirst = true;
    foreach var clause in clauses {
        if !isFirst {
            q = sql:queryConcat(q, `, `);
        }
        q = sql:queryConcat(q, clause);
        isFirst = false;
    }
    return sql:queryConcat(q, ` WHERE question_id = ${questionId} AND is_deleted = false`);
}

# Mark a question as deleted.
#
# + questionId - Question ID
# + return - SQL parameterized query
isolated function deleteQuestionQuery(int questionId) returns sql:ParameterizedQuery => `
    UPDATE 
        question 
    SET 
        is_deleted = true 
    WHERE 
        question_id = ${questionId} 
        AND is_deleted = false
`;

# Create a new answer for a question.
#
# + questionId - Question ID
# + a - Answer payload
# + createdBy - User email who created the answer
# + return - SQL parameterized query
isolated function createAnswerQuery(int questionId, AnswerPayload a, string createdBy)
        returns sql:ParameterizedQuery => `
    INSERT INTO answer (
        question_id, 
        answer_text, 
        is_correct, 
        created_by, 
        updated_by
    ) VALUES (
        ${questionId}, 
        ${a.answerText}, 
        ${a.isCorrect}, 
        ${createdBy}, 
        ${createdBy}
    )
`;

# Get answer by ID.
#
# + answerId - Answer ID
# + return - SQL parameterized query
isolated function getAnswerByIdQuery(int answerId) returns sql:ParameterizedQuery => `
    SELECT
        answer_id,
        question_id,
        answer_text,
        is_correct,
        created_by,
        updated_by,
        created_at,
        updated_at
    FROM answer
    WHERE answer_id = ${answerId}
`;

# Update an answer with selective field updates.
#
# + answerId - Answer ID
# + payload - Update answer payload
# + updatedBy - User email who updated the answer
# + return - SQL parameterized query
isolated function updateAnswerQuery(int answerId, UpdateAnswerPayload payload, string updatedBy)
        returns sql:ParameterizedQuery {

    sql:ParameterizedQuery[] clauses = [`updated_by = ${updatedBy}`];

    if payload.answerText is string {
        clauses.push(`answer_text = ${payload.answerText}`);
    }
    if payload.isCorrect is boolean {
        clauses.push(`is_correct = ${payload.isCorrect}`);
    }

    sql:ParameterizedQuery q = `UPDATE answer SET `;
    boolean isFirst = true;
    foreach var clause in clauses {
        if !isFirst {
            q = sql:queryConcat(q, `, `);
        }
        q = sql:queryConcat(q, clause);
        isFirst = false;
    }
    return sql:queryConcat(q, ` WHERE answer_id = ${answerId}`);
}

# Delete an answer.
#
# + answerId - Answer ID
# + return - SQL parameterized query
isolated function deleteAnswerQuery(int answerId) returns sql:ParameterizedQuery => `
    DELETE FROM 
        answer 
    WHERE 
        answer_id = ${answerId}
`;

# Delete user answers for a specific question (for re-attempts).
#
# + quizId - Quiz ID
# + userId - User ID
# + questionId - Question ID
# + return - SQL parameterized query
isolated function deleteUserAnswersForQuestionQuery(int quizId, int userId, int questionId)
        returns sql:ParameterizedQuery => `
    DELETE FROM 
        user_answer
    WHERE 
        quiz_id = ${quizId} 
        AND user_id = ${userId} 
        AND question_id = ${questionId}
`;

# Insert a user answer submission.
#
# + quizId - Quiz ID
# + userId - User ID
# + questionId - Question ID
# + selectedAnswerId - Selected answer ID
# + return - SQL parameterized query
isolated function insertUserAnswerQuery(int quizId, int userId, int questionId, int selectedAnswerId)
        returns sql:ParameterizedQuery => `
    INSERT INTO user_answer (
        quiz_id, 
        user_id, 
        question_id, 
        selected_answer_id
    ) VALUES (
        ${quizId}, 
        ${userId}, 
        ${questionId}, 
        ${selectedAnswerId}
    )
`;

# Insert or update quiz feedback submission.
#
# + quizId - Quiz ID
# + userId - User ID
# + feedbackText - Feedback text
# + return - SQL parameterized query
isolated function insertQuizFeedbackQuery(int quizId, int userId, string feedbackText)
        returns sql:ParameterizedQuery => `
    INSERT INTO quiz_feedback (
        quiz_id, 
        user_id, 
        feedback_text
    ) VALUES (
        ${quizId}, 
        ${userId}, 
        ${feedbackText})
    ON DUPLICATE KEY UPDATE feedback_text = ${feedbackText}
`;

# Get comprehensive quiz result for a user including score, marks, and pass status.
#
# + quizId - Quiz ID
# + userEmail - User email
# + return - SQL parameterized query
isolated function getUserResultQuery(int quizId, string userEmail) returns sql:ParameterizedQuery => `
    SELECT 
        COUNT(*) AS total_questions,
        CAST(SUM(perq.is_correct) AS SIGNED) AS correct_answers,
        ROUND(SUM(perq.is_correct) / NULLIF(COUNT(*), 0) * 100, 2) AS score_percentage,
        CAST(SUM(perq.is_correct) AS SIGNED) AS marks_obtained,
        COUNT(*) = SUM(perq.answered) AS completed,
        ROUND(SUM(perq.is_correct) / NULLIF(COUNT(*), 0) * 100, 2) >= qz.passing_score AS passed

    FROM quiz qz
    JOIN question q ON q.quiz_id = qz.quiz_id
    LEFT JOIN (
        SELECT 
            qn.question_id,
            CASE 
                WHEN qn.question_type IN ('rating', 'feedback') THEN 0
                WHEN (
                    SELECT COUNT(*) FROM answer a 
                    WHERE a.question_id = qn.question_id AND a.is_correct = 1
                ) = (
                    SELECT COUNT(DISTINCT ua.selected_answer_id)
                    FROM user_answer ua 
                    JOIN answer a ON a.answer_id = ua.selected_answer_id
                    WHERE ua.question_id = qn.question_id 
                    AND ua.user_id = (SELECT user_id FROM user WHERE email = ${userEmail})
                    AND a.is_correct = 1
                )
                AND NOT EXISTS (
                    SELECT 1 
                    FROM user_answer ua 
                    JOIN answer a ON a.answer_id = ua.selected_answer_id
                    WHERE ua.question_id = qn.question_id 
                    AND ua.user_id = (SELECT user_id FROM user WHERE email = ${userEmail})
                    AND a.is_correct = 0
                )
                THEN 1 ELSE 0 
            END AS is_correct,

            EXISTS (
                SELECT 1 FROM user_answer ua 
                WHERE ua.question_id = qn.question_id 
                AND ua.user_id = (SELECT user_id FROM user WHERE email = ${userEmail})
            ) AS answered

        FROM question qn
        WHERE qn.quiz_id = ${quizId} AND qn.is_deleted = FALSE
    ) perq ON perq.question_id = q.question_id

    WHERE q.quiz_id = ${quizId} 
    AND q.is_deleted = FALSE 
    AND q.question_type NOT IN ('rating', 'feedback')
    GROUP BY qz.passing_score
`;

# Get analytics for a quiz across all users with score and completion metrics.
#
# + quizId - Quiz ID
# + return - SQL parameterized query
isolated function getQuizAnalyticsQuery(int quizId) returns sql:ParameterizedQuery => `
    WITH quiz_stats AS (
        SELECT
            COUNT(*) AS total_questions,
            COUNT(
                CASE
                    WHEN question_type NOT IN ('rating', 'feedback')
                    THEN 1
                END
            ) AS scorable_questions
        FROM question
        WHERE quiz_id = ${quizId}
            AND is_deleted = false
    ),

    user_question_scores AS (
        SELECT
            ua.user_id,
            qn.question_id,
            qn.question_type,

            CASE
                WHEN qn.question_type IN ('rating', 'feedback') THEN 0

                WHEN (
                    SELECT COUNT(*)
                    FROM answer a2
                    WHERE a2.question_id = qn.question_id
                        AND a2.is_correct = 1
                ) = SUM(
                    CASE
                        WHEN a.is_correct = 1 THEN 1
                        ELSE 0
                    END
                )
                AND SUM(
                    CASE
                        WHEN a.is_correct = 0 THEN 1
                        ELSE 0
                    END
                ) = 0
                THEN 1

                ELSE 0
            END AS is_correct,

            MAX(ua.submitted_at) AS submitted_at

        FROM question qn
        JOIN user_answer ua
            ON ua.question_id = qn.question_id
        LEFT JOIN answer a
            ON a.answer_id = ua.selected_answer_id

        WHERE qn.quiz_id = ${quizId}
            AND qn.is_deleted = false

        GROUP BY
            ua.user_id,
            qn.question_id,
            qn.question_type
    )

    SELECT
        u.user_id,
        u.email AS user_email,
        CONCAT(u.first_name, ' ', u.last_name) AS user_name,

        CAST(qs.total_questions AS SIGNED) AS total_questions,
        CAST(COUNT(uqs.question_id) AS SIGNED) AS answered,

        CAST(SUM(uqs.is_correct) AS SIGNED) AS correct_answers,

        ROUND(
            SUM(uqs.is_correct)
            / NULLIF(qs.scorable_questions, 0) * 100,
            2
        ) AS score_percentage,

        CAST(SUM(uqs.is_correct) AS SIGNED) AS marks_obtained,

        IF(
            COUNT(uqs.question_id) = qs.total_questions,
            1,
            0
        ) AS completed,

        IF(
            ROUND(
                SUM(uqs.is_correct)
                / NULLIF(qs.scorable_questions, 0) * 100,
                2
            ) >= qz.passing_score,
            1,
            0
        ) AS passed,

        MAX(uqs.submitted_at) AS submitted_at

    FROM user u
    JOIN user_question_scores uqs
        ON uqs.user_id = u.user_id
    JOIN quiz qz
        ON qz.quiz_id = ${quizId}
    CROSS JOIN quiz_stats qs

    WHERE qz.is_deleted = false

    GROUP BY
        u.user_id,
        u.email,
        u.first_name,
        u.last_name,
        qs.total_questions,
        qs.scorable_questions,
        qz.passing_score

    ORDER BY score_percentage DESC
`;

# Get user's submitted answers for a quiz.
#
# + quizId - Quiz ID
# + userId - User ID
# + return - SQL parameterized query
isolated function getUserSubmittedAnswersQuery(int quizId, int userId) returns sql:ParameterizedQuery => `
    SELECT
        qn.question_id,
        qn.question_number,
        qn.question_text,
        qn.question_type,
        COALESCE(CAST(qn.ref_links AS CHAR), '') AS ref_links,
        a.answer_id AS selected_answer_id,
        a.answer_text,
        COALESCE((
            SELECT GROUP_CONCAT(a2.answer_text ORDER BY a2.answer_id SEPARATOR ', ')
            FROM answer a2
            WHERE a2.question_id = qn.question_id
                AND a2.is_correct = 1
        ), '') AS correct_answer_text,
        a.is_correct,
        COALESCE(CAST(ua.submitted_at AS CHAR), '') AS submitted_at
    FROM 
        question qn
    JOIN 
        user_answer ua ON ua.question_id = qn.question_id AND ua.user_id = ${userId}
    JOIN 
        answer a ON a.answer_id = ua.selected_answer_id
    WHERE 
        qn.quiz_id = ${quizId} AND qn.is_deleted = false
        ORDER BY qn.question_number ASC
`;

# Get feedback for a user's quiz submission.
#
# + quizId - Quiz ID
# + userId - User ID
# + return - SQL parameterized query
isolated function getUserFeedbackQuery(int quizId, int userId) returns sql:ParameterizedQuery => `
    SELECT 
        feedback_id, 
        quiz_id, 
        user_id, 
        feedback_text, 
        created_at
    FROM 
        quiz_feedback
    WHERE 
        quiz_id = ${quizId} 
        AND user_id = ${userId}
`;

# Get all feedback submissions for a quiz.
#
# + quizId - Quiz ID
# + return - SQL parameterized query
isolated function getAllFeedbackForQuizQuery(int quizId) returns sql:ParameterizedQuery => `
    SELECT
        qf.feedback_id,
        qf.quiz_id,
        qf.user_id,
        CONCAT(u.first_name, ' ', u.last_name) AS user_name,
        u.email                                AS user_email,
        qf.feedback_text,
        qf.created_at
    FROM 
        quiz_feedback qf
    JOIN 
        user u ON u.user_id = qf.user_id
    WHERE 
        qf.quiz_id = ${quizId}
        ORDER BY qf.created_at DESC
`;

# Get quiz title by ID.
#
# + quizId - Quiz ID
# + return - SQL parameterized query
isolated function getQuizTitleQuery(int quizId) returns sql:ParameterizedQuery => `
    SELECT 
        title 
    FROM quiz 
    WHERE quiz_id = ${quizId} AND is_deleted = false
`;

# Get assigned user IDs for a quiz.
#
# + quizId - Quiz ID
# + return - SQL parameterized query
isolated function getAssignedUserIdsQuery(int quizId) returns sql:ParameterizedQuery => `
    SELECT 
        assigned_user_ids
    FROM quiz 
    WHERE quiz_id = ${quizId} AND is_deleted = false
`;

# Get all answers for a quiz (public view - excludes is_correct).
#
# + quizId - Quiz ID
# + return - SQL parameterized query
isolated function getAnswersByQuizIdPublicQuery(int quizId) returns sql:ParameterizedQuery => `
    SELECT
        a.answer_id, 
        a.question_id, 
        a.answer_text,
        a.created_at, 
        a.updated_at
    FROM 
        answer a
    JOIN 
        question q ON a.question_id = q.question_id
    WHERE 
        q.quiz_id = ${quizId}
        AND q.is_deleted = false
`;

# Get all answers for a quiz (includes is_correct).
#
# + quizId - Quiz ID
# + return - SQL parameterized query
isolated function getAnswersByQuizIdQuery(int quizId) returns sql:ParameterizedQuery => `
    SELECT
        a.answer_id, 
        a.question_id, 
        a.answer_text, 
        a.is_correct,
        a.created_by, 
        a.updated_by, 
        a.created_at, 
        a.updated_at
    FROM 
        answer a
    JOIN 
        question q ON a.question_id = q.question_id
    WHERE 
        q.quiz_id = ${quizId}
        AND q.is_deleted = false
`;

# Query to get the ids of the must-read contents people can see, the most recently marked first.
#
# + 'limit - Maximum number of contents to return
# + 'offset - Number of contents to skip
# + isUser - Whether the requester is not an admin; admins also see content on hidden pages
# + return - SQL parameterized query
isolated function getMustReadIdsQuery(int 'limit, int 'offset, boolean isUser) returns sql:ParameterizedQuery {
    return sql:queryConcat(`
    SELECT
        m.content_id
    FROM
        must_read_content m
    INNER JOIN
        content c ON c.content_id = m.content_id
        AND c.is_deleted = false
        AND c.is_visible = 1
        AND c.is_reused = 0
        AND (c.content_type IS NULL OR c.content_type != ${ROUTE_CONTENT_TYPE})
        AND `, contentOnVisiblePageForUser(isUser), `
    ORDER BY
        m.marked_at DESC,
        m.content_id DESC
    LIMIT ${'limit} OFFSET ${'offset}
`);
}

# Query to mark a content as a must-read. Marking one that already is changes nothing.
#
# + contentId - Content ID
# + adminEmail - Email of the admin marking it
# + return - SQL parameterized query
isolated function markMustReadQuery(int contentId, string adminEmail) returns sql:ParameterizedQuery => `
    INSERT IGNORE INTO must_read_content (content_id, marked_by) VALUES (${contentId}, ${adminEmail})
`;

# Query to take a content off the must-reads. Taking off one that isn't marked changes nothing.
#
# + contentId - Content ID
# + return - SQL parameterized query
isolated function unmarkMustReadQuery(int contentId) returns sql:ParameterizedQuery => `
    DELETE FROM must_read_content WHERE content_id = ${contentId}
`;

# Query to count the live pages that already have the address a new page under the given parent would get.
#
# + parentId - The parent page
# + label - The new page's last address part
# + return - SQL parameterized query
isolated function childPathTakenQuery(int parentId, string label) returns sql:ParameterizedQuery => `
    SELECT COUNT(*)
    FROM route parent
    INNER JOIN route r
        ON r.route_path = CONCAT(CASE WHEN parent.route_path = '/' THEN '' ELSE parent.route_path END, '/', ${label})
        AND r.is_deleted = false
    WHERE parent.route_id = ${parentId}
`;

# Query to count the live pages, other than the given one, that have an address.
#
# + path - The address
# + exceptRouteId - The page that is being given the address
# + return - SQL parameterized query
isolated function pathTakenByOtherQuery(string path, int exceptRouteId) returns sql:ParameterizedQuery => `
    SELECT COUNT(*) FROM route WHERE route_path = ${path} AND route_id <> ${exceptRouteId} AND is_deleted = false
`;

# Query to count the live pages, other than the one being moved, that have the address it would get under the new parent.
#
# + newParentId - The page it would be moved under
# + routeId - The page being moved
# + return - SQL parameterized query
isolated function movePathTakenQuery(int newParentId, int routeId) returns sql:ParameterizedQuery => `
    SELECT COUNT(*)
    FROM route parent
    INNER JOIN route moving ON moving.route_id = ${routeId}
    INNER JOIN route other
        ON other.route_path = CONCAT(CASE WHEN parent.route_path = '/' THEN '' ELSE parent.route_path END, '/', moving.label)
        AND other.route_id <> moving.route_id
        AND other.is_deleted = false
    WHERE parent.route_id = ${newParentId}
`;

# Query to take the Home cards that open a content off Home.
#
# + contentId - Content ID
# + return - SQL parameterized query
isolated function removeHomeCardsForContentQuery(int contentId) returns sql:ParameterizedQuery => `
    DELETE FROM home_page_card WHERE material_content_id = ${contentId}
`;

# Query to take the Home cards that open a content of a section off Home.
#
# + sectionId - Section ID
# + return - SQL parameterized query
isolated function removeHomeCardsForSectionQuery(int sectionId) returns sql:ParameterizedQuery => `
    DELETE FROM home_page_card
    WHERE material_content_id IN (SELECT content_id FROM content WHERE section_id = ${sectionId})
`;

# Query to take the Home quick links to a page and its child pages off Home.
#
# + routeId - Route ID
# + return - SQL parameterized query
isolated function removeHomeQuickLinksForRouteQuery(int routeId) returns sql:ParameterizedQuery => `
    WITH RECURSIVE RecursiveRouteIds AS (
        SELECT route_id FROM route WHERE route_id = ${routeId}
        UNION
        SELECT r.route_id FROM route r JOIN RecursiveRouteIds rec ON r.parent_id = rec.route_id
    )
    DELETE FROM home_page_quick_link WHERE route_id IN (SELECT route_id FROM RecursiveRouteIds)
`;

# Query to take the Home cards for a page, its child pages and their contents off Home.
#
# + routeId - Route ID
# + return - SQL parameterized query
isolated function removeHomeCardsForRouteQuery(int routeId) returns sql:ParameterizedQuery => `
    WITH RECURSIVE RecursiveRouteIds AS (
        SELECT route_id FROM route WHERE route_id = ${routeId}
        UNION
        SELECT r.route_id FROM route r JOIN RecursiveRouteIds rec ON r.parent_id = rec.route_id
    )
    DELETE FROM home_page_card
    WHERE route_id IN (SELECT route_id FROM RecursiveRouteIds)
        OR material_content_id IN (
            SELECT content_id FROM content
            WHERE route_id IN (SELECT route_id FROM RecursiveRouteIds)
                OR section_id IN (SELECT section_id FROM section WHERE route_id IN (SELECT route_id FROM RecursiveRouteIds))
        )
`;

# Query to list what Home shows for a page, its child pages and their contents.
#
# + routeId - Route ID
# + return - SQL parameterized query
isolated function getHomeUsageForRouteQuery(int routeId) returns sql:ParameterizedQuery => `
    WITH RECURSIVE RecursiveRouteIds AS (
        SELECT route_id FROM route WHERE route_id = ${routeId}
        UNION
        SELECT r.route_id FROM route r JOIN RecursiveRouteIds rec ON r.parent_id = rec.route_id
    )
    SELECT CONCAT('Quick link: ', r.label) AS label
    FROM home_page_quick_link q JOIN route r ON r.route_id = q.route_id
    WHERE q.route_id IN (SELECT route_id FROM RecursiveRouteIds)
    UNION ALL
    SELECT CONCAT('Card: ', COALESCE(NULLIF(c.title, ''), r.label)) AS label
    FROM home_page_card c JOIN route r ON r.route_id = c.route_id
    WHERE c.route_id IN (SELECT route_id FROM RecursiveRouteIds)
    UNION ALL
    SELECT CONCAT('Card: ', COALESCE(NULLIF(c.title, ''), c.material_title, 'Material')) AS label
    FROM home_page_card c
    WHERE c.material_content_id IN (
        SELECT content_id FROM content
        WHERE route_id IN (SELECT route_id FROM RecursiveRouteIds)
            OR section_id IN (SELECT section_id FROM section WHERE route_id IN (SELECT route_id FROM RecursiveRouteIds))
    )
`;

# Query to list the Home cards that open a content.
#
# + contentId - Content ID
# + return - SQL parameterized query
isolated function getHomeUsageForContentQuery(int contentId) returns sql:ParameterizedQuery => `
    SELECT CONCAT('Card: ', COALESCE(NULLIF(c.title, ''), c.material_title, 'Material')) AS label
    FROM home_page_card c
    WHERE c.material_content_id = ${contentId}
`;

# Query to list the Home cards that open a content of a section.
#
# + sectionId - Section ID
# + return - SQL parameterized query
isolated function getHomeUsageForSectionQuery(int sectionId) returns sql:ParameterizedQuery => `
    SELECT CONCAT('Card: ', COALESCE(NULLIF(c.title, ''), c.material_title, 'Material')) AS label
    FROM home_page_card c
    WHERE c.material_content_id IN (SELECT content_id FROM content WHERE section_id = ${sectionId})
`;

# The id of the Products page: the page with the address /products, or failing that the first page called Products.
#
# + return - SQL expression
isolated function journeyProductsRoute() returns sql:ParameterizedQuery => `COALESCE(
    (SELECT pr1.route_id FROM route pr1 WHERE COALESCE(pr1.is_deleted, 0) = 0 AND pr1.route_path = '/products' ORDER BY pr1.route_id LIMIT 1),
    (SELECT pr2.route_id FROM route pr2 WHERE COALESCE(pr2.is_deleted, 0) = 0 AND LOWER(TRIM(pr2.menu_item)) = 'products' ORDER BY pr2.route_id LIMIT 1))`;

# Query to get the product pages (pages directly under the Products page), the ones a person may see.
#
# + routeId - One product page, or nothing for all of them
# + isUser - Whether the requester is not an admin; a hidden page is then left out
# + return - SQL parameterized query
isolated function getJourneyProductsQuery(int? routeId, boolean isUser) returns sql:ParameterizedQuery {
    return sql:queryConcat(`
    SELECT
        r.route_id,
        COALESCE(NULLIF(TRIM(r.menu_item), ''), r.label) AS name,
        r.route_path AS path
    FROM
        route r
    WHERE
        COALESCE(r.is_deleted, 0) = 0
        AND r.route_path IS NOT NULL
        AND (${routeId} IS NULL OR r.route_id = ${routeId})
        AND r.parent_id = `, journeyProductsRoute(), `
        AND (NOT ${isUser} OR NOT `, pageOrAncestorHidden(`r.route_id`), `)
    ORDER BY
        r.route_order, r.route_id
`);
}

# The columns of a journey section as an admin sees it, with its status worked out. A section is empty with no draft, published when
# the published text came from the latest draft, and a draft otherwise. It is out of date when a linked content was deleted or changed
# after the draft was written.
#
# + return - SQL parameterized query
isolated function journeySectionSelectQuery() returns sql:ParameterizedQuery => `
    SELECT
        js.section_id,
        js.stage,
        js.title,
        js.format,
        js.prompt,
        js.show_sources,
        js.published_show_sources,
        IF(js.draft_previous_blocks IS NULL, 0, 1) AS can_undo,
        CASE
            WHEN js.generation_status = 'generating'
                AND js.generation_started_at < NOW() - INTERVAL ${JOURNEY_GENERATION_STALE_MINUTES} MINUTE THEN 'failed'
            ELSE js.generation_status
        END AS generation_status,
        CASE
            WHEN js.generation_status = 'generating'
                AND js.generation_started_at < NOW() - INTERVAL ${JOURNEY_GENERATION_STALE_MINUTES} MINUTE THEN 'The writing did not finish. Try again.'
            ELSE js.generation_error
        END AS generation_error,
        js.generation_problems,
        DATE_FORMAT(js.generation_started_at, '%Y-%m-%d %H:%i:%s') AS generation_started_at,
        js.sort_order,
        js.draft_blocks,
        js.draft_sources,
        js.draft_generated_by,
        DATE_FORMAT(js.draft_generated_at, '%Y-%m-%d %H:%i:%s') AS draft_generated_at,
        js.published_blocks,
        js.published_sources,
        js.published_by,
        DATE_FORMAT(js.published_at, '%Y-%m-%d %H:%i:%s') AS published_at,
        CASE
            WHEN js.draft_blocks IS NULL THEN 'empty'
            WHEN js.published_blocks IS NOT NULL AND js.published_generated_at = js.draft_generated_at THEN 'published'
            ELSE 'draft'
        END AS status,
        CASE
            WHEN js.draft_blocks IS NULL THEN 0
            WHEN EXISTS (
                SELECT 1
                FROM generated_journey_section_content jc
                LEFT JOIN content c ON c.content_id = jc.content_id
                WHERE jc.section_id = js.section_id
                    AND (c.content_id IS NULL OR COALESCE(c.is_deleted, 0) = 1 OR c.updated_on > COALESCE(js.draft_basis_at, js.draft_generated_at))
            ) THEN 1
            ELSE 0
        END AS out_of_date
    FROM
        generated_journey_section js
    INNER JOIN
        route r ON r.route_id = js.route_id AND COALESCE(r.is_deleted, 0) = 0
`;

# Query to get every section of a product page, by stage and then place.
#
# + routeId - The product page
# + return - SQL parameterized query
isolated function getGeneratedJourneySectionsQuery(int routeId) returns sql:ParameterizedQuery {
    return sql:queryConcat(journeySectionSelectQuery(), `
    WHERE js.route_id = ${routeId}
    ORDER BY js.stage, js.sort_order, js.section_id
`);
}

# Query to get one journey section, when its page is still there.
#
# + sectionId - The section
# + return - SQL parameterized query
isolated function getJourneySectionQuery(int sectionId) returns sql:ParameterizedQuery {
    return sql:queryConcat(journeySectionSelectQuery(), `
    WHERE js.section_id = ${sectionId}
`);
}

# Query to get the page a journey section is on, when that page is still there.
#
# + sectionId - The section
# + return - SQL parameterized query
isolated function getJourneySectionRouteQuery(int sectionId) returns sql:ParameterizedQuery => `
    SELECT js.route_id
    FROM generated_journey_section js
    INNER JOIN route r ON r.route_id = js.route_id AND COALESCE(r.is_deleted, 0) = 0
    WHERE js.section_id = ${sectionId}
`;

# Query to get the live contents linked to the sections of a product page.
#
# + routeId - The product page
# + return - SQL parameterized query
isolated function getJourneyLinksQuery(int routeId) returns sql:ParameterizedQuery => `
    SELECT
        jc.section_id,
        c.content_id,
        COALESCE(NULLIF(TRIM(c.description), ''), CONCAT('Content ', c.content_id)) AS title
    FROM
        generated_journey_section_content jc
    INNER JOIN
        generated_journey_section js ON js.section_id = jc.section_id
    INNER JOIN
        content c ON c.content_id = jc.content_id AND COALESCE(c.is_deleted, 0) = 0
    WHERE
        js.route_id = ${routeId}
    ORDER BY
        jc.section_id, jc.sort_order, c.content_id
`;

# Query to get the live contents linked to one section.
#
# + sectionId - The section
# + return - SQL parameterized query
isolated function getJourneySectionLinksQuery(int sectionId) returns sql:ParameterizedQuery => `
    SELECT
        jc.section_id,
        c.content_id,
        COALESCE(NULLIF(TRIM(c.description), ''), CONCAT('Content ', c.content_id)) AS title
    FROM
        generated_journey_section_content jc
    INNER JOIN
        content c ON c.content_id = jc.content_id AND COALESCE(c.is_deleted, 0) = 0
    WHERE
        jc.section_id = ${sectionId}
    ORDER BY
        jc.sort_order, c.content_id
`;

# Query to count the sections of a stage.
#
# + routeId - The product page
# + stage - The stage
# + return - SQL parameterized query
isolated function countJourneyStageSectionsQuery(int routeId, string stage) returns sql:ParameterizedQuery => `
    SELECT COUNT(*) FROM generated_journey_section WHERE route_id = ${routeId} AND stage = ${stage}
`;

# Query to get the place after the last section of a stage.
#
# + routeId - The product page
# + stage - The stage
# + return - SQL parameterized query
isolated function getJourneyNextOrderQuery(int routeId, string stage) returns sql:ParameterizedQuery => `
    SELECT COALESCE(MAX(sort_order) + 1, 0) FROM generated_journey_section WHERE route_id = ${routeId} AND stage = ${stage}
`;

# Query to add a section at a place of a stage.
#
# + routeId - The product page
# + stage - The stage
# + title - The title
# + format - How the section is shown
# + prompt - The author instruction, if any
# + showSources - Whether the sources show under each part
# + sortOrder - The place in the stage
# + createdBy - Email of the admin
# + return - SQL parameterized query
isolated function insertJourneySectionQuery(int routeId, string stage, string title, string format, string? prompt,
        boolean showSources, int sortOrder, string createdBy) returns sql:ParameterizedQuery => `
    INSERT INTO generated_journey_section (route_id, stage, title, format, prompt, show_sources, sort_order, created_by)
    VALUES (${routeId}, ${stage}, ${title}, ${format}, ${prompt}, ${showSources}, ${sortOrder}, ${createdBy})
`;

# Query to change a section's title, format, instruction and whether sources show. A field that is not given stays as it is, decided in
# this one statement, so a change made by someone else a moment ago is never written back over.
#
# + sectionId - The section
# + title - The new title, or nil to keep it
# + format - The new format, or nil to keep it
# + setPrompt - Whether the instruction is part of this change (it may be cleared with a nil prompt)
# + prompt - The new author instruction, nil to clear it when setPrompt is true
# + showSources - Whether the sources show under each part, or nil to keep it
# + return - SQL parameterized query
isolated function updateJourneySettingsQuery(int sectionId, string? title, string? format, boolean setPrompt, string? prompt, boolean? showSources)
        returns sql:ParameterizedQuery => `
    UPDATE generated_journey_section
    SET title = COALESCE(${title}, title),
        format = COALESCE(${format}, format),
        prompt = CASE WHEN ${setPrompt} THEN ${prompt} ELSE prompt END,
        show_sources = COALESCE(${showSources}, show_sources)
    WHERE section_id = ${sectionId}
`;

# Query to start writing a section's draft, unless it is being written already (a writing older than the limit does not count).
#
# + sectionId - The section
# + token - Identifies this writing
# + prompt - The author instruction to keep for the section, or nothing to keep the one it has
# + linkedIds - The ids of the linked contents the writing was asked for, in their order, joined by commas: nothing starts if the links are other ones by now
# + baseGeneratedAt - When the draft being revised was generated: nothing starts if the draft is another one by now. Nil for a new writing.
# + return - SQL parameterized query
isolated function startJourneyGenerationQuery(int sectionId, string token, string? prompt, string linkedIds, string? baseGeneratedAt) returns sql:ParameterizedQuery => `
    UPDATE generated_journey_section
    SET generation_status = 'generating',
        generation_error = NULL,
        generation_problems = NULL,
        generation_started_at = NOW(),
        generation_token = ${token},
        prompt = COALESCE(${prompt}, prompt)
    WHERE section_id = ${sectionId}
        AND (${baseGeneratedAt} IS NULL OR DATE_FORMAT(draft_generated_at, '%Y-%m-%d %H:%i:%s') = ${baseGeneratedAt})
        AND ${linkedIds} = COALESCE((
            SELECT GROUP_CONCAT(jc.content_id ORDER BY jc.sort_order, jc.content_id SEPARATOR ',')
            FROM generated_journey_section_content jc
            INNER JOIN content c ON c.content_id = jc.content_id AND COALESCE(c.is_deleted, 0) = 0
            WHERE jc.section_id = generated_journey_section.section_id
        ), '')
        AND (generation_status <> 'generating' OR generation_started_at < NOW() - INTERVAL ${JOURNEY_GENERATION_STALE_MINUTES} MINUTE)
        AND NOT EXISTS (
            SELECT 1 FROM generated_journey_summary gs
            WHERE gs.section_id = generated_journey_section.section_id
                AND gs.status = 'summarizing' AND gs.progress_at >= NOW() - INTERVAL ${JOURNEY_SUMMARY_STALE_MINUTES} MINUTE
        )
`;

# Query to get the ids of the live contents linked to a section, in their order, joined by commas.
#
# + sectionId - The section
# + return - SQL parameterized query
isolated function getJourneyLinkedIdsQuery(int sectionId) returns sql:ParameterizedQuery => `
    SELECT COALESCE(GROUP_CONCAT(jc.content_id ORDER BY jc.sort_order, jc.content_id SEPARATOR ','), '') AS linked
    FROM generated_journey_section_content jc
    INNER JOIN content c ON c.content_id = jc.content_id AND COALESCE(c.is_deleted, 0) = 0
    WHERE jc.section_id = ${sectionId}
`;

# Query to count the sections' earlier drafts: one if there is a draft before the latest one to go back to, else none.
#
# + sectionId - The section
# + return - SQL parameterized query
isolated function countJourneyEarlierDraftQuery(int sectionId) returns sql:ParameterizedQuery => `
    SELECT COUNT(*) FROM generated_journey_section WHERE section_id = ${sectionId} AND draft_previous_blocks IS NOT NULL
`;

# Query to count the writings of a section that are going on now (one older than the limit does not count).
#
# + sectionId - The section
# + return - SQL parameterized query
isolated function countJourneyWritingsNowQuery(int sectionId) returns sql:ParameterizedQuery => `
    SELECT COUNT(*) FROM generated_journey_section
    WHERE section_id = ${sectionId} AND generation_status = 'generating'
        AND generation_started_at >= NOW() - INTERVAL ${JOURNEY_GENERATION_STALE_MINUTES} MINUTE
`;

# Query to get when a section's draft was generated.
#
# + sectionId - The section
# + return - SQL parameterized query
isolated function getJourneyDraftTimeQuery(int sectionId) returns sql:ParameterizedQuery => `
    SELECT DATE_FORMAT(draft_generated_at, '%Y-%m-%d %H:%i:%s') AS generatedAt FROM generated_journey_section WHERE section_id = ${sectionId}
`;

# Query to record that a writing did not give a draft.
#
# + sectionId - The section
# + token - Identifies the writing that failed
# + message - Why, for the admin
# + problems - The contents it could not use, as JSON text, if that was why
# + return - SQL parameterized query
isolated function failJourneyGenerationQuery(int sectionId, string token, string message, string? problems)
        returns sql:ParameterizedQuery => `
    UPDATE generated_journey_section
    SET generation_status = 'failed', generation_error = ${message}, generation_problems = ${problems}
    WHERE section_id = ${sectionId} AND generation_token = ${token} AND generation_status = 'generating'
`;

# Query to bring back the draft before the latest one, once.
#
# + sectionId - The section
# + return - SQL parameterized query
isolated function undoJourneyDraftQuery(int sectionId) returns sql:ParameterizedQuery => `
    UPDATE generated_journey_section
    SET generation_token = CASE WHEN generation_status = 'generating' THEN NULL ELSE generation_token END,
        generation_error = CASE WHEN generation_status = 'generating' THEN NULL ELSE generation_error END,
        generation_status = CASE WHEN generation_status = 'generating' THEN 'idle' ELSE generation_status END,
        draft_blocks = draft_previous_blocks,
        draft_sources = draft_previous_sources,
        draft_generated_at = draft_previous_generated_at,
        draft_basis_at = draft_previous_basis_at,
        draft_generated_by = COALESCE(draft_previous_generated_by, draft_generated_by),
        draft_inputs = NULL,
        draft_previous_blocks = NULL,
        draft_previous_sources = NULL,
        draft_previous_generated_at = NULL,
        draft_previous_basis_at = NULL,
        draft_previous_generated_by = NULL
    WHERE section_id = ${sectionId}
        AND draft_previous_blocks IS NOT NULL
        AND (generation_status <> 'generating' OR generation_started_at < NOW() - INTERVAL ${JOURNEY_GENERATION_STALE_MINUTES} MINUTE)
`;

# Query to find where contents are now: the page and the section each is on.
#
# + contentIds - The contents, at least one
# + isUser - Whether the requester is not an admin; retired contents are then left out
# + return - SQL parameterized query
isolated function getContentLocationsQuery(int[] contentIds, boolean isUser) returns sql:ParameterizedQuery {
    return sql:queryConcat(`
    SELECT
        c.content_id,
        r.route_path,
        c.section_id
    FROM
        content c
    LEFT JOIN
        section s ON s.section_id = c.section_id
    INNER JOIN
        route r ON r.route_id = COALESCE(c.route_id, s.route_id)
        AND COALESCE(r.is_deleted, 0) = 0
        AND r.route_path IS NOT NULL
    WHERE
        COALESCE(c.is_deleted, 0) = 0
        AND (NOT ${isUser} OR c.is_visible = 1)
        AND c.content_id IN (`, journeyIdList(contentIds), `)`);
}

# Query to delete a section; its links go with it.
#
# + sectionId - The section
# + return - SQL parameterized query
isolated function deleteJourneySectionQuery(int sectionId) returns sql:ParameterizedQuery => `
    DELETE FROM generated_journey_section WHERE section_id = ${sectionId}
`;

# Query to get the ids of the sections of a stage, holding them until the transaction ends.
#
# + routeId - The product page
# + stage - The stage
# + return - SQL parameterized query
isolated function getJourneyStageSectionIdsQuery(int routeId, string stage) returns sql:ParameterizedQuery => `
    SELECT section_id FROM generated_journey_section WHERE route_id = ${routeId} AND stage = ${stage} FOR UPDATE
`;

# Query to put a section at a place of its stage.
#
# + sectionId - The section
# + sortOrder - The place
# + return - SQL parameterized query
isolated function setJourneySortOrderQuery(int sectionId, int sortOrder) returns sql:ParameterizedQuery => `
    UPDATE generated_journey_section SET sort_order = ${sortOrder} WHERE section_id = ${sectionId}
`;

# Query to list ids as SQL.
#
# + ids - The ids, at least one
# + return - SQL fragment
isolated function journeyIdList(int[] ids) returns sql:ParameterizedQuery {
    sql:ParameterizedQuery idList = `${ids[0]}`;
    foreach int i in 1 ..< ids.length() {
        idList = sql:queryConcat(idList, `, ${ids[i]}`);
    }
    return idList;
}

# Query to count how many of the contents exist and are not deleted.
#
# + contentIds - The contents, at least one
# + return - SQL parameterized query
isolated function countLiveContentsQuery(int[] contentIds) returns sql:ParameterizedQuery {
    return sql:queryConcat(`
    SELECT COUNT(*) FROM content WHERE COALESCE(is_deleted, 0) = 0 AND content_id IN (`, journeyIdList(contentIds), `)
`);
}

# Query to remove every content linked to a section.
#
# + sectionId - The section
# + return - SQL parameterized query
isolated function deleteJourneyLinksQuery(int sectionId) returns sql:ParameterizedQuery => `
    DELETE FROM generated_journey_section_content WHERE section_id = ${sectionId}
`;

# Query to link a content to a section.
#
# + sectionId - The section
# + contentId - The content
# + sortOrder - The place among the linked contents
# + return - SQL parameterized query
isolated function insertJourneyLinkQuery(int sectionId, int contentId, int sortOrder) returns sql:ParameterizedQuery => `
    INSERT INTO generated_journey_section_content (section_id, content_id, sort_order) VALUES (${sectionId}, ${contentId}, ${sortOrder})
`;

// draft_latest_at is set before draft_generated_at, which takes its value: MySQL applies the assignments of one UPDATE in the order written.
# Query to save a new draft. The time it was generated grows with every draft of the section, even within the same second, so the
# time identifies the draft.
#
# + sectionId - The section
# + token - Identifies the writing this draft comes from
# + blocks - The blocks, as JSON text
# + sources - The sources, as JSON text
# + generatedBy - Email of the admin
# + inputs - The format and instruction of a new writing, or nil for a revision
# + format - The format the section was written in: nothing is saved if the section is shown in another by now
# + return - SQL parameterized query
isolated function saveJourneyDraftQuery(int sectionId, string token, string blocks, string sources, string generatedBy, string? inputs, string format)
    returns sql:ParameterizedQuery => `
    UPDATE generated_journey_section
    SET draft_previous_blocks = draft_blocks,
        draft_previous_sources = draft_sources,
        draft_previous_generated_at = draft_generated_at,
        draft_previous_basis_at = draft_basis_at,
        draft_previous_generated_by = draft_generated_by,
        draft_basis_at = COALESCE(generation_started_at, NOW()),
        draft_latest_at = GREATEST(NOW(), COALESCE(draft_latest_at + INTERVAL 1 SECOND, NOW()), COALESCE(draft_generated_at + INTERVAL 1 SECOND, NOW())),
        draft_generated_at = draft_latest_at,
        draft_blocks = ${blocks},
        draft_sources = ${sources},
        draft_generated_by = ${generatedBy},
        draft_inputs = ${inputs},
        generation_status = 'idle',
        generation_error = NULL,
        generation_problems = NULL,
        generation_token = NULL
    WHERE section_id = ${sectionId} AND generation_token = ${token} AND generation_status = 'generating' AND format = ${format}
`;

# Query to count the writings of a section that carry this token and are still going on.
#
# + sectionId - The section
# + token - Identifies the writing
# + return - SQL parameterized query
isolated function countJourneyWritingOfTokenQuery(int sectionId, string token) returns sql:ParameterizedQuery => `
    SELECT COUNT(*) FROM generated_journey_section WHERE section_id = ${sectionId} AND generation_token = ${token} AND generation_status = 'generating'
`;

# Query to get when a section's draft was generated, holding the section until the transaction ends.
#
# + sectionId - The section
# + return - SQL parameterized query
isolated function getJourneyDraftTimeForUpdateQuery(int sectionId) returns sql:ParameterizedQuery => `
    SELECT DATE_FORMAT(draft_generated_at, '%Y-%m-%d %H:%i:%s') AS generatedAt FROM generated_journey_section WHERE section_id = ${sectionId} FOR UPDATE
`;

# Query to publish a section's draft.
#
# + sectionId - The section
# + publishedBy - Email of the admin
# + return - SQL parameterized query
isolated function publishJourneySectionQuery(int sectionId, string publishedBy) returns sql:ParameterizedQuery => `
    UPDATE generated_journey_section
    SET published_blocks = draft_blocks,
        published_sources = draft_sources,
        published_by = ${publishedBy},
        published_generated_at = draft_generated_at,
        published_show_sources = show_sources,
        published_at = NOW()
    WHERE section_id = ${sectionId}
`;

# Query to take a section's text away from sellers; the draft stays.
#
# + sectionId - The section
# + return - SQL parameterized query
isolated function unpublishJourneySectionQuery(int sectionId) returns sql:ParameterizedQuery => `
    UPDATE generated_journey_section
    SET published_blocks = NULL,
        published_sources = NULL,
        published_by = NULL,
        published_generated_at = NULL,
        published_show_sources = NULL,
        published_at = NULL
    WHERE section_id = ${sectionId}
`;

# Query to get the published sections of product pages a person may see.
#
# + routeId - One product page, or nothing for all of them
# + isUser - Whether the requester is not an admin; a hidden page is then left out
# + return - SQL parameterized query
isolated function getJourneyPublishedSectionsQuery(int? routeId, boolean isUser) returns sql:ParameterizedQuery {
    return sql:queryConcat(`
    SELECT
        js.section_id,
        js.route_id,
        js.stage,
        js.title,
        js.format,
        js.published_blocks,
        js.published_sources,
        js.published_show_sources
    FROM
        generated_journey_section js
    INNER JOIN
        route r ON r.route_id = js.route_id
        AND COALESCE(r.is_deleted, 0) = 0
        AND r.route_path IS NOT NULL
        AND r.parent_id = `, journeyProductsRoute(), `
        AND (NOT ${isUser} OR NOT `, pageOrAncestorHidden(`r.route_id`), `)
    WHERE
        js.published_blocks IS NOT NULL
        AND js.published_sources IS NOT NULL
        AND (${routeId} IS NULL OR js.route_id = ${routeId})
    ORDER BY
        js.route_id, js.stage, js.sort_order, js.section_id
`);
}

# Query to get which of the contents a person may open: not deleted, not retired, and not on a hidden page.
#
# + contentIds - The contents, at least one
# + isUser - Whether the requester is not an admin; admins also see retired contents and contents on hidden pages
# + return - SQL parameterized query
isolated function getOpenableContentIdsQuery(int[] contentIds, boolean isUser) returns sql:ParameterizedQuery {
    return sql:queryConcat(`
    SELECT
        c.content_id
    FROM
        content c
    WHERE
        c.content_id IN (`, journeyIdList(contentIds), `)
        AND COALESCE(c.is_deleted, 0) = 0
        AND (CASE WHEN ${isUser} THEN c.is_visible = 1 ELSE true END)
        AND `, contentOnVisiblePageForUser(isUser), `
`);
}

# Query to get what the draft was written with.
#
# + sectionId - The section
# + return - SQL parameterized query
isolated function getJourneyDraftInputsQuery(int sectionId) returns sql:ParameterizedQuery => `
    SELECT draft_inputs AS inputs FROM generated_journey_section WHERE section_id = ${sectionId}
`;

# Query to save an admin's own edit as the new draft. The draft before it is kept for one undo, as with a writing.
#
# + sectionId - The section
# + generatedAt - When the draft the admin edited was generated
# + format - The format the edited block was checked against: nothing is saved if the section is shown in another format by now
# + blocks - The edited blocks, as JSON text
# + editedBy - Email of the admin
# + return - SQL parameterized query
isolated function saveEditedJourneyDraftQuery(int sectionId, string generatedAt, string format, string blocks, string editedBy)
    returns sql:ParameterizedQuery => `
    UPDATE generated_journey_section
    SET generation_token = CASE WHEN generation_status = 'generating' THEN NULL ELSE generation_token END,
        generation_error = CASE WHEN generation_status = 'generating' THEN NULL ELSE generation_error END,
        generation_status = CASE WHEN generation_status = 'generating' THEN 'idle' ELSE generation_status END,
        draft_previous_blocks = draft_blocks,
        draft_previous_sources = draft_sources,
        draft_previous_generated_at = draft_generated_at,
        draft_previous_basis_at = draft_basis_at,
        draft_previous_generated_by = draft_generated_by,
        draft_basis_at = COALESCE(draft_basis_at, draft_generated_at),
        draft_latest_at = GREATEST(NOW(), COALESCE(draft_latest_at + INTERVAL 1 SECOND, NOW()), COALESCE(draft_generated_at + INTERVAL 1 SECOND, NOW())),
        draft_generated_at = draft_latest_at,
        draft_blocks = ${blocks},
        draft_generated_by = ${editedBy},
        draft_inputs = NULL
    WHERE section_id = ${sectionId}
        AND draft_blocks IS NOT NULL
        AND DATE_FORMAT(draft_generated_at, '%Y-%m-%d %H:%i:%s') = ${generatedAt}
        AND format = ${format}
        AND (generation_status <> 'generating' OR generation_started_at < NOW() - INTERVAL ${JOURNEY_GENERATION_STALE_MINUTES} MINUTE)
`;

# Query to get the summaries kept for a section. Work that has made no progress for 8 minutes (JOURNEY_SUMMARY_STALE_MINUTES) is shown as failed.
#
# + sectionId - The section
# + return - SQL parameterized query
isolated function getJourneySummariesQuery(int sectionId) returns sql:ParameterizedQuery => `
    SELECT
        s.section_id,
        s.content_id,
        CASE WHEN s.status = 'summarizing' AND s.progress_at < NOW() - INTERVAL ${JOURNEY_SUMMARY_STALE_MINUTES} MINUTE THEN 'failed' ELSE s.status END AS status,
        s.source_chars,
        s.summary_chars,
        s.target_chars,
        s.parts_done,
        s.parts_total,
        CASE WHEN s.status = 'summarizing' AND s.progress_at < NOW() - INTERVAL ${JOURNEY_SUMMARY_STALE_MINUTES} MINUTE THEN 'The summary was interrupted. Try again.' ELSE s.error END AS error_message
    FROM generated_journey_summary s
    WHERE s.section_id = ${sectionId}
    ORDER BY s.content_id
`;

# Query to get the summaries kept for every section of a product page.
#
# + routeId - The product page
# + return - SQL parameterized query
isolated function getJourneySummariesByRouteQuery(int routeId) returns sql:ParameterizedQuery => `
    SELECT
        s.section_id,
        s.content_id,
        CASE WHEN s.status = 'summarizing' AND s.progress_at < NOW() - INTERVAL ${JOURNEY_SUMMARY_STALE_MINUTES} MINUTE THEN 'failed' ELSE s.status END AS status,
        s.source_chars,
        s.summary_chars,
        s.target_chars,
        s.parts_done,
        s.parts_total,
        CASE WHEN s.status = 'summarizing' AND s.progress_at < NOW() - INTERVAL ${JOURNEY_SUMMARY_STALE_MINUTES} MINUTE THEN 'The summary was interrupted. Try again.' ELSE s.error END AS error_message
    FROM generated_journey_summary s
    INNER JOIN generated_journey_section js ON js.section_id = s.section_id
    WHERE js.route_id = ${routeId}
    ORDER BY s.section_id, s.content_id
`;

# Query to get which texts the summaries that are ready were made from, and how long they are.
#
# + sectionId - The section
# + return - SQL parameterized query
isolated function getJourneySummaryMetasQuery(int sectionId) returns sql:ParameterizedQuery => `
    SELECT content_id, source_hash, summary_chars
    FROM generated_journey_summary
    WHERE section_id = ${sectionId} AND status = 'ready' AND summary IS NOT NULL AND source_hash IS NOT NULL AND summary_chars IS NOT NULL
    ORDER BY content_id
`;

# Query to get the summaries that are ready, with their text.
#
# + sectionId - The section
# + return - SQL parameterized query
isolated function getJourneySummaryTextsQuery(int sectionId) returns sql:ParameterizedQuery => `
    SELECT content_id, source_hash, summary
    FROM generated_journey_summary
    WHERE section_id = ${sectionId} AND status = 'ready' AND summary IS NOT NULL AND source_hash IS NOT NULL
    ORDER BY content_id
`;

# Query to lock a section and say whether its draft is being written and how many of its contents are being summarised.
#
# + sectionId - The section
# + return - SQL parameterized query
isolated function lockJourneySectionForSummaryQuery(int sectionId) returns sql:ParameterizedQuery => `
    SELECT
        COALESCE(g.generation_status = 'generating' AND g.generation_started_at >= NOW() - INTERVAL ${JOURNEY_GENERATION_STALE_MINUTES} MINUTE, 0) AS generating,
        (
            SELECT COUNT(*) FROM generated_journey_summary gs
            WHERE gs.section_id = g.section_id AND gs.status = 'summarizing' AND gs.progress_at >= NOW() - INTERVAL ${JOURNEY_SUMMARY_STALE_MINUTES} MINUTE
        ) AS summarizing
    FROM generated_journey_section g
    WHERE g.section_id = ${sectionId}
    FOR UPDATE
`;

# Query to start summarising a content: a new row, or the old one made over.
#
# + sectionId - The section
# + job - The content, the text it is made from, the size of its summary and the number of parts
# + token - Identifies this work
# + createdBy - Email of the admin
# + return - SQL parameterized query
isolated function startJourneySummaryQuery(int sectionId, types:JourneySummaryJob job, string token, string createdBy)
    returns sql:ParameterizedQuery => `
    INSERT INTO generated_journey_summary
        (section_id, content_id, status, summary, source_hash, source_chars, target_chars, summary_chars, parts_done, parts_total, error, token, progress_at, created_by)
    VALUES
        (${sectionId}, ${job.contentId}, 'summarizing', NULL, ${job.sourceHash}, ${job.sourceChars}, ${job.targetChars}, NULL, 0, ${job.parts}, NULL, ${token}, NOW(), ${createdBy})
    ON DUPLICATE KEY UPDATE
        status = 'summarizing', summary = NULL, source_hash = VALUES(source_hash), source_chars = VALUES(source_chars),
        target_chars = VALUES(target_chars), summary_chars = NULL, parts_done = 0, parts_total = VALUES(parts_total),
        error = NULL, token = VALUES(token), progress_at = NOW(), created_by = VALUES(created_by)
`;

# Query to count the summaries of a content that this work still owns: one while it is the current work, none once the content was unlinked
# or summarised again.
#
# + sectionId - The section
# + contentId - The content
# + token - Identifies this work
# + return - SQL parameterized query
isolated function countOwnedJourneySummaryQuery(int sectionId, int contentId, string token) returns sql:ParameterizedQuery => `
    SELECT COUNT(*) FROM generated_journey_summary
    WHERE section_id = ${sectionId} AND content_id = ${contentId} AND token = ${token} AND status = 'summarizing'
`;

# Query to record how many parts of a content have been summarised, if this work is still the current one.
#
# + sectionId - The section
# + contentId - The content
# + token - Identifies this work
# + partsDone - How many parts are done
# + return - SQL parameterized query
isolated function updateJourneySummaryProgressQuery(int sectionId, int contentId, string token, int partsDone)
    returns sql:ParameterizedQuery => `
    UPDATE generated_journey_summary
    SET parts_done = ${partsDone}, progress_at = NOW()
    WHERE section_id = ${sectionId} AND content_id = ${contentId} AND token = ${token} AND status = 'summarizing'
`;

# Query to say that work on a section's summaries is still going: the contents waiting for their turn are not interrupted, only
# slower contents ahead of them are.
#
# + sectionId - The section
# + token - Identifies this work
# + return - SQL parameterized query
isolated function touchJourneySummariesQuery(int sectionId, string token) returns sql:ParameterizedQuery => `
    UPDATE generated_journey_summary
    SET progress_at = NOW()
    WHERE section_id = ${sectionId} AND token = ${token} AND status = 'summarizing'
`;

# Query to keep a finished summary, if this work is still the current one.
#
# + sectionId - The section
# + contentId - The content
# + token - Identifies this work
# + summary - The summary
# + summaryChars - How long it is
# + return - SQL parameterized query
isolated function saveJourneySummaryQuery(int sectionId, int contentId, string token, string summary, int summaryChars)
    returns sql:ParameterizedQuery => `
    UPDATE generated_journey_summary
    SET status = 'ready', summary = ${summary}, summary_chars = ${summaryChars}, parts_done = parts_total,
        error = NULL, token = NULL, progress_at = NOW()
    WHERE section_id = ${sectionId} AND content_id = ${contentId} AND token = ${token} AND status = 'summarizing'
`;

# Query to record that a summary could not be made, if this work is still the current one.
#
# + sectionId - The section
# + contentId - The content
# + token - Identifies this work
# + message - Why, for the admin
# + return - SQL parameterized query
isolated function failJourneySummaryQuery(int sectionId, int contentId, string token, string message)
    returns sql:ParameterizedQuery => `
    UPDATE generated_journey_summary
    SET status = 'failed', summary = NULL, summary_chars = NULL, error = ${message}, token = NULL, progress_at = NOW()
    WHERE section_id = ${sectionId} AND content_id = ${contentId} AND token = ${token} AND status = 'summarizing'
`;

# Query to remove the summaries of contents that are not linked to the section any more.
#
# + sectionId - The section
# + keep - The contents that are linked now
# + return - SQL parameterized query
isolated function deleteUnlinkedJourneySummariesQuery(int sectionId, int[] keep) returns sql:ParameterizedQuery {
    if keep.length() == 0 {
        return `DELETE FROM generated_journey_summary WHERE section_id = ${sectionId}`;
    }
    return sql:queryConcat(`DELETE FROM generated_journey_summary WHERE section_id = ${sectionId} AND content_id NOT IN (`, journeyIdList(keep), `)`);
}

# Query to forget what the draft was written with, so that writing again is not taken for a repeat.
#
# + sectionId - The section
# + return - SQL parameterized query
isolated function clearJourneyDraftInputsQuery(int sectionId) returns sql:ParameterizedQuery => `
    UPDATE generated_journey_section SET draft_inputs = NULL WHERE section_id = ${sectionId}
`;

# Query to get the Library contents a "contents only" section shows, as they are now.
#
# + contentIds - The contents, at least one
# + return - SQL parameterized query
isolated function getMediaContentsQuery(int[] contentIds) returns sql:ParameterizedQuery {
    return sql:queryConcat(`
    SELECT
        c.content_id,
        c.description,
        c.content_link,
        c.content_type,
        c.content_sub_type,
        c.thumbnail
    FROM
        content c
    WHERE
        COALESCE(c.is_deleted, 0) = 0
        AND c.content_id IN (`, journeyIdList(contentIds), `)`);
}

# Query to save the first draft of a "contents only" section: it has no draft yet, and no earlier one.
#
# + sectionId - The section
# + blocks - The block, as JSON text
# + editedBy - Email of the admin
# + return - SQL parameterized query
isolated function saveFirstMediaDraftQuery(int sectionId, string blocks, string editedBy) returns sql:ParameterizedQuery => `
    UPDATE generated_journey_section
    SET draft_blocks = ${blocks},
        draft_sources = '[]',
        draft_generated_by = ${editedBy},
        draft_latest_at = GREATEST(NOW(), COALESCE(draft_latest_at + INTERVAL 1 SECOND, NOW()), COALESCE(draft_generated_at + INTERVAL 1 SECOND, NOW())),
        draft_generated_at = draft_latest_at,
        draft_basis_at = draft_latest_at,
        draft_inputs = NULL,
        draft_previous_blocks = NULL,
        draft_previous_sources = NULL,
        draft_previous_generated_at = NULL,
        draft_previous_basis_at = NULL,
        draft_previous_generated_by = NULL
    WHERE section_id = ${sectionId} AND format = 'media' AND draft_blocks IS NULL
`;

# Query to get how a section is shown.
#
# + sectionId - The section
# + return - SQL parameterized query
isolated function getJourneySectionFormatQuery(int sectionId) returns sql:ParameterizedQuery => `
    SELECT format FROM generated_journey_section WHERE section_id = ${sectionId}
`;

# Query to lock a section until the transaction ends.
#
# + sectionId - The section
# + return - SQL parameterized query
isolated function lockJourneySectionQuery(int sectionId) returns sql:ParameterizedQuery => `
    SELECT section_id FROM generated_journey_section WHERE section_id = ${sectionId} FOR UPDATE
`;
