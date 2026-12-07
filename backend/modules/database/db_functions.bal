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

import ballerina/log;
import ballerina/sql;

# Get a user by their user ID.
#
# + userId - User ID
# + return - User or error if not found
public isolated function getUserById(int userId) returns types:User|error? {
    types:User|error result = dbClient->queryRow(getUserByIdQuery(userId));
    return result is sql:NoRowsError ? () : result;
}

# Create a route path.
#
# + route - Route details
# + return - Sql error if any
public isolated function addRoutePath(RoutePayload route) returns error? {
    transaction {
        check lockRouteTree();
        error? refusal = ();
        if !check isLiveRoute(route.parentId) {
            refusal = error InvalidRouteParentError("That page can't be used as a parent.");
        } else if check isChildPathTaken(route.parentId, route.label) {
            refusal = error DuplicateRouteError("A page with that name already exists here.");
        } else {
            sql:ExecutionResult created = check dbClient->execute(addRoutePathQuery(route));
            int|string? newId = created.lastInsertId;
            // The path is built from the parent's, so a parent cut off from the top of the tree gives none
            if newId is int && !check routeHasPath(newId) {
                refusal = error InvalidRouteParentError("That page can't be used as a parent.");
            }
        }
        if refusal is error {
            rollback;
            return refusal;
        } else {
            check commit;
        }
    }
}

# Whether a new page named `label` under the parent would get an address a live page already has.
#
# + parentId - The parent page
# + label - The new page's last address part
# + return - True if it is taken, or an error
isolated function isChildPathTaken(int parentId, string label) returns boolean|error {
    int matches = check dbClient->queryRow(childPathTakenQuery(parentId, label));
    return matches > 0;
}

# Whether a live page other than the given one already has the address.
#
# + path - The address
# + exceptRouteId - The page being given the address
# + return - True if it is taken, or an error
public isolated function isPathTakenByOther(string path, int exceptRouteId) returns boolean|error {
    int matches = check dbClient->queryRow(pathTakenByOtherQuery(path, exceptRouteId));
    return matches > 0;
}

# Whether a content exists and is not deleted.
#
# + contentId - The content to look for
# + return - True if it does, or an error
public isolated function isLiveContent(int contentId) returns boolean|error {
    int matches = check dbClient->queryRow(liveContentQuery(contentId));
    return matches > 0;
}

# Whether a page with this address exists and is not deleted.
#
# + routePath - The address of the page
# + return - True if it does, or an error
public isolated function isLiveRoutePath(string routePath) returns boolean|error {
    int matches = check dbClient->queryRow(liveRoutePathQuery(routePath));
    return matches > 0;
}

# Whether a route exists and is not deleted.
#
# + routeId - The route to look for
# + return - True if it does, or an error
isolated function isLiveRoute(int routeId) returns boolean|error {
    int matches = check dbClient->queryRow(liveRouteQuery(routeId));
    return matches > 0;
}

# Whether a route has a path.
#
# + routeId - The route to look for
# + return - True if it does, or an error
isolated function routeHasPath(int routeId) returns boolean|error {
    int matches = check dbClient->queryRow(routeHasPathQuery(routeId));
    return matches > 0;
}

# Get all routes.
#
# + return - Route list or errorreturn results;
public isolated function getAllRoutesFlat() returns types:Route[]|error {
    stream<types:Route, sql:Error?> resultStream = dbClient->query(getAllRoutesFlatQuery());
    return from types:Route result in resultStream
        select result;
}

# Add a new content that can be either section content or route content.
#
# + createdBy - Created by user email
# + content - Content details
# + includeTranscript - Whether to save transcript_link
# + return - Error or nil
public isolated function addContent(types:ContentPayload content, string createdBy, boolean includeTranscript)
    returns error? {
    _ = check dbClient->execute(addContentQuery(content, createdBy, includeTranscript));
}

# Add new content and return its id. Used by Smart Search to tag its
# matching Pinecone entry with the same id.
#
# + createdBy - Created by user email
# + content - Content details
# + includeTranscript - Whether to save transcript_link
# + return - The new content's id, or an error
public isolated function addContentAndReturnId(types:ContentPayload content, string createdBy, boolean includeTranscript)
    returns int|error {
    sql:ExecutionResult result = check dbClient->execute(addContentQuery(content, createdBy, includeTranscript));
    return result.lastInsertId.ensureType(int);
}

# Get the id of every content item that hasn't been deleted.
#
# + return - The ids, or an error
public isolated function getLiveContentIds() returns int[]|error {
    stream<record {|int content_id;|}, sql:Error?> resultStream = dbClient->query(getLiveContentIdsQuery());
    return from record {|int content_id;|} row in resultStream
        select row.content_id;
}

# Verify the presence of content.
#
# + contentLink - Link to navigate to the content
# + contentType - Type of the content
# + sectionId - Section ID of the content
# + contentId - Content ID of the content
# + routeId - Route ID of the content
# + return - Whether content exists or error
public isolated function checkContentExists(string? contentLink = (), string? contentType = (), int? sectionId = (),
        int? contentId = (), int? routeId = ()) returns boolean|error? {

    int|error result = dbClient->queryRow(getContentIdQuery(contentLink, contentType, sectionId, contentId, routeId));

    if result is error {
        if result is sql:NoRowsError {
            // This function handles a POST request. Error logging is intentionally omitted for this operation.
            return;
        }
        return result;
    }
    return true;
}

# Verify the presence of section.
#
# + title - Section title
# + routeId - Route ID of the section
# + sectionId - Section ID of the section 
# + return - Whether section exists or error
public isolated function checkSectionExists(string? title = (), int? routeId = (), int? sectionId = ())
    returns boolean|error? {
    int|error result = dbClient->queryRow(getSectionIdQuery(title, routeId, sectionId));

    if result is error {
        if result is sql:NoRowsError {
            // This function handles a POST request. Error logging is intentionally omitted for this operation.
            return;
        }
        return result;
    }
    return true;
}

# Add a new comment.
#
# + comment - Comment details
# + return - Error or nil
public isolated function addComment(types:Comment comment) returns error? {
    _ = check dbClient->execute(addCommentQuery(comment));
}

# Get contents by section ID or route ID using a unified query.
#
# + isUser - Whether the requester is from a normal user
# + 'limit - Number of records to retrieve
# + 'offset - Number of records to offset
# + sectionId - Section ID
# + routeId - Route ID
# + userEmail - User email
# + return - Contents or error
public isolated function getContents(boolean isUser, int 'limit, int 'offset, int? sectionId = (), int? routeId = (),
        string? userEmail = ()) returns types:ContentResponse[]|error {

    types:ContentResponse[] contents = [];
    stream<ContentResponse, sql:Error?> resultStream = dbClient->query(
        getContentsQuery(isUser, sectionId, routeId, userEmail, 'limit, 'offset));

    check from ContentResponse {customContentTheme, tags, ...contentRest} in resultStream
        do {
            types:ContentResponse convertedContent = check transformContentResponse(customContentTheme, tags,
                    {...contentRest});
            contents.push(convertedContent);
        };

    return contents;
}

# Delete content under a given ID.
#
# + contentId - Content ID
# + return - Error or nil
public isolated function deleteContentById(int contentId) returns int|error? {
    int? rowCount = ();
    transaction {
        sql:ExecutionResult result = check dbClient->execute(deleteContentByIdQuery(contentId));
        rowCount = result.affectedRowCount;

        if rowCount is int && rowCount > 0 {
            _ = check dbClient->execute(removeHomeCardsForContentQuery(contentId));
            check commit;
        } else {
            rollback;
        }
    }
    return rowCount;
}

# Record a Smart Search indexing failure.
#
# + contentId - The content's id
# + errorMessage - Why indexing failed
# + return - Error, if any
public isolated function setSmartSearchIndexFailure(int contentId, string errorMessage) returns error? {
    string message = errorMessage.length() > MAX_INDEX_ERROR_LENGTH ? INDEX_ERROR_TOO_LONG : errorMessage;
    _ = check dbClient->execute(setSmartSearchIndexFailureQuery(contentId, message));
}

# Get recently added or edited content not yet recorded as failed.
#
# + recheckWindowHours - How far back "recently added" reaches
# + return - The candidates, or an error
public isolated function getUncheckedIndexCandidates(int recheckWindowHours)
        returns UncheckedIndexCandidate[]|error {
    stream<UncheckedIndexCandidate, sql:Error?> resultStream =
        dbClient->query(getUncheckedIndexCandidatesQuery(recheckWindowHours));
    return from UncheckedIndexCandidate result in resultStream
        select result;
}

# Get indexed content whose file or page is due a check for changes, least recently checked first.
#
# + recheckHours - How long after a check an item is due again
# + 'limit - The most to return
# + return - The content, or an error
public isolated function getSourceCheckCandidates(int recheckHours, int 'limit) returns SourceCheckCandidate[]|error {
    stream<SourceCheckCandidate, sql:Error?> resultStream =
        dbClient->query(getSourceCheckCandidatesQuery(recheckHours, 'limit));
    return from SourceCheckCandidate result in resultStream
        select result;
}

# Get indexed content to use as a test that the Drive connection works, most recently checked first.
#
# + 'limit - The most to return
# + return - The content, or an error
public isolated function getDriveCanaries(int 'limit) returns SourceCheckCandidate[]|error {
    stream<SourceCheckCandidate, sql:Error?> resultStream = dbClient->query(getDriveCanariesQuery('limit));
    return from SourceCheckCandidate result in resultStream
        select result;
}

# Claim one content item's change check for this period, so only one copy of the backend checks it.
#
# + contentId - The content's id
# + recheckHours - How long after a check an item is due again
# + return - True if this call claimed it, false if it was already checked this period, or an error
public isolated function claimSourceCheck(int contentId, int recheckHours) returns boolean|error {
    sql:ExecutionResult result = check dbClient->execute(claimSourceCheckQuery(contentId, recheckHours));
    return result.affectedRowCount == 1;
}

# Count a content item's change check as done this many hours ago, so it's due again sooner than a full period.
#
# + contentId - The content's id
# + hoursAgo - How long ago to count the check as done
# + return - Error, if any
public isolated function backdateSourceCheck(int contentId, int hoursAgo) returns error? {
    _ = check dbClient->execute(backdateSourceCheckQuery(contentId, hoursAgo));
}

# Get one content item's transcript link, for editing - admin only.
#
# + contentId - The content's id
# + return - The link, () if there is none or the content doesn't exist, or an error
public isolated function getTranscriptLink(int contentId) returns string?|error {
    string?|error result = dbClient->queryRow(getTranscriptLinkQuery(contentId));
    return result is sql:NoRowsError ? () : result;
}

# Get what should currently be indexed for one content item.
#
# + contentId - The content's id
# + return - The indexing info, () if the content doesn't exist, or an error
public isolated function getIndexingInfo(int contentId) returns IndexingInfo?|error {
    IndexingInfo|error result = dbClient->queryRow(getIndexingInfoQuery(contentId));
    return result is sql:NoRowsError ? () : result;
}

# Candidate content for a Smart Search backfill batch - not already flagged as failed.
#
# + contentType - Filter by content type, when set
# + contentSubtype - Filter by content subtype, when set
# + afterContentId - Only rows with a higher id than this - 0 to start from the beginning
# + candidateLimit - How many rows to fetch
# + return - Matching content, or an error
public isolated function getSmartSearchBackfillCandidates(string? contentType, string? contentSubtype,
        int afterContentId, int candidateLimit) returns IndexingInfo[]|error {
    stream<IndexingInfo, sql:Error?> resultStream = dbClient->query(
            getSmartSearchBackfillCandidatesQuery(contentType, contentSubtype, afterContentId, candidateLimit));
    return from IndexingInfo result in resultStream
        select result;
}

# Get one page of content with its raw indexing status, for the admin bulk-index status list.
#
# + contentType - Filter by content type, when set
# + contentSubtype - Filter by content subtype, when set
# + bucket - Which status bucket to narrow down to - see smartSearchStatusBucketCondition
# + offsetRows - How many matching rows to skip
# + pageSize - How many rows to fetch
# + return - Matching content, or an error
public isolated function getSmartSearchContentStatus(string? contentType, string? contentSubtype, string bucket,
        int offsetRows, int pageSize) returns ContentIndexStatus[]|error {
    stream<ContentIndexStatus, sql:Error?> resultStream = dbClient->query(
            getSmartSearchContentStatusQuery(contentType, contentSubtype, bucket, offsetRows, pageSize));
    return from ContentIndexStatus result in resultStream
        select result;
}

# Get how many content items fall in one status bucket, for the admin bulk-index status list.
#
# + contentType - Filter by content type, when set
# + contentSubtype - Filter by content subtype, when set
# + bucket - Which status bucket to narrow down to - see smartSearchStatusBucketCondition
# + return - The count, or an error
public isolated function getSmartSearchContentStatusCount(string? contentType, string? contentSubtype, string bucket)
        returns int|error {
    return dbClient->queryRow(getSmartSearchContentStatusCountQuery(contentType, contentSubtype, bucket));
}

# Get content that failed to index.
#
# + return - The list, or an error
public isolated function getSmartSearchIndexFailures() returns SmartSearchIndexFailure[]|error {
    stream<SmartSearchIndexFailure, sql:Error?> resultStream = dbClient->query(getSmartSearchIndexFailuresQuery());
    return from SmartSearchIndexFailure result in resultStream
        select result;
}

# Get the Pitstop page each of the given content items is on.
#
# + contentIds - The content ids to look up
# + return - Each content id's route path, as a map keyed by the id, or an error
public isolated function getContentRoutePaths(int[] contentIds) returns map<string>|error {
    map<string> routePaths = {};
    if contentIds.length() == 0 {
        return routePaths;
    }
    stream<ContentRoutePath, sql:Error?> resultStream = dbClient->query(getContentRoutePathsQuery(contentIds));
    check from ContentRoutePath result in resultStream
        do {
            routePaths[result.contentId.toString()] = result.routePath;
        };
    return routePaths;
}

# Clear an indexing failure.
#
# + contentId - The content's id
# + return - Error, if any
public isolated function clearSmartSearchIndexFailure(int contentId) returns error? {
    _ = check dbClient->execute(deleteSmartSearchIndexFailureQuery(contentId));
}

# Record that content is now confirmed indexed.
#
# + contentId - The content's id
# + return - Error, if any
public isolated function setSmartSearchIndexedAt(int contentId) returns error? {
    _ = check dbClient->execute(setSmartSearchIndexedAtQuery(contentId));
}

# Clear a content's confirmed-indexed marker, so a changed link gets re-checked.
#
# + contentId - The content's id
# + return - Error, if any
public isolated function clearSmartSearchIndexedAt(int contentId) returns error? {
    _ = check dbClient->execute(clearSmartSearchIndexedAtQuery(contentId));
}

# Log a user activity event.
#
# + event - Analytics event payload details
# + return - Error or nil
public isolated function logUserActivity(types:AnalyticsEvent event) returns error? {
    if event.userEmail.trim() == "" {
        return error("User email cannot be empty for activity logging");
    }
    _ = check dbClient->execute(logUserActivityQuery(event));
}

# Fetch Top Content Performance metrics directly from the database and safely parse visitor JSON arrays.
#
# + filter - Applied time range, region, user email, and page route filters
# + return - Array of ContentPerformanceMetric records or database error
public isolated function getTopContentMetrics(types:AnalyticsFilter filter) returns types:ContentPerformanceMetric[]|error {
    stream<DbContentMetric, sql:Error?> contentStream = dbClient->query(getTopContentQuery(filter));
    types:ContentPerformanceMetric[] metrics = [];
    
    check from DbContentMetric row in contentStream
        do {
            metrics.push({
                contentId: row.contentId,
                title: row.title,
                previewClicks: row.previewClicks,
                outlinkClicks: row.outlinkClicks,
                totalViews: row.totalViews,
                uniqueViews: row.uniqueViews,
                uniqueVisitorDetails: parseVisitorDetails(row.uniqueVisitorDetails),
                fullCompletions: row.fullCompletions
            });
        };

    error? closeErr = contentStream.close();
    if closeErr is error {
        return closeErr;
    }
    return metrics;
}

# Fetch User Leaderboard activity metrics directly from the database.
#
# + filter - Applied time range, region, user email, and page route filters
# + return - Array of UserLeaderboardEntry records or database error
public isolated function getUserLeaderboardMetrics(types:AnalyticsFilter filter) returns types:UserLeaderboardEntry[]|error {
    stream<types:UserLeaderboardEntry, sql:Error?> leaderboardStream = dbClient->query(getUserLeaderboardQuery(filter));
    types:UserLeaderboardEntry[]|error entries = from var item in leaderboardStream select item;
    error? closeErr = leaderboardStream.close();
    if entries is error {
        return entries;
    }
    if closeErr is error {
        return closeErr;
    }
    return entries;
}

# Fetch Regional Time Spent metrics directly from the database and safely parse visitor JSON arrays.
#
# + filter - Applied time range, region, and user email filters
# + return - Array of RegionalTimeMetric records or database error
public isolated function getRegionalTimeMetrics(types:AnalyticsFilter filter) returns types:RegionalTimeMetric[]|error {
    stream<DbRegionalTimeMetric, sql:Error?> regionalStream = dbClient->query(getRegionalTimeSpentQuery(filter));
    types:RegionalTimeMetric[] metrics = [];

    check from DbRegionalTimeMetric row in regionalStream
        do {
            metrics.push({
                region: row.region,
                uniqueVisits: row.uniqueVisits,
                totalVisits: row.totalVisits,
                actions: row.actions,
                avgTimeSpentSeconds: row.avgTimeSpentSeconds,
                uniqueVisitorDetails: parseVisitorDetails(row.uniqueVisitorDetails)
            });
        };

    error? closeErr = regionalStream.close();
    if closeErr is error {
        return closeErr;
    }
    return metrics;
}

# Fetch Peak Traffic Activity Windows directly from the database.
#
# + filter - Applied time range, region, and user email filters
# + return - Array of TrafficPeakMetric records or database error
public isolated function getPeakActivityMetrics(types:AnalyticsFilter filter) returns types:TrafficPeakMetric[]|error {
    stream<types:TrafficPeakMetric, sql:Error?> peakStream = dbClient->query(getPeakActivityTimesQuery(filter));
    types:TrafficPeakMetric[]|error metrics = from var item in peakStream select item;
    error? closeErr = peakStream.close();
    if metrics is error {
        return metrics;
    }
    if closeErr is error {
        return closeErr;
    }
    
    return metrics;
}

# Fetch the content views of every hour of every weekday directly from the database, for the activity heat map.
#
# + filter - Applied time range, region, user email, page route and timezone filters
# + return - Array of ActivityHeatmapCell records or database error
public isolated function getActivityHeatmapMetrics(types:AnalyticsFilter filter) returns types:ActivityHeatmapCell[]|error {
    stream<types:ActivityHeatmapCell, sql:Error?> cellStream = dbClient->query(getActivityHeatmapQuery(filter));
    types:ActivityHeatmapCell[]|error cells = from var item in cellStream select item;
    error? closeErr = cellStream.close();
    if cells is error {
        return cells;
    }
    if closeErr is error {
        return closeErr;
    }

    return cells;
}

# Fetch Top Search Terms directly from the database.
#
# + filter - Applied time range, region, and user email filters
# + return - Array of SearchMetric records or database error
public isolated function getTopSearchesMetrics(types:AnalyticsFilter filter) returns types:SearchMetric[]|error {
    stream<types:SearchMetric, sql:Error?> searchStream = dbClient->query(getTopSearchesQuery(filter));
    types:SearchMetric[]|error metrics = from var item in searchStream select item;
    error? closeErr = searchStream.close();
    if metrics is error {
        return metrics;
    }
    if closeErr is error {
        return closeErr;
    }
    
    return metrics;
}

# Retrieves only the headline totals of the analytics summary.
#
# + filter - Analytics filter parameters
# + return - Platform-wide totals or database error
public isolated function getAnalyticsTotals(types:AnalyticsFilter filter) returns types:AnalyticsTotals|error {
    stream<DbAnalyticsTotals, sql:Error?> totalsStream = dbClient->query(getAnalyticsTotalsQuery(filter));
    DbAnalyticsTotals[] totalsList = [];

    check from DbAnalyticsTotals row in totalsStream
        do {
            totalsList.push(row);
        };

    error? closeErr = totalsStream.close();
    if closeErr is error {
        return closeErr;
    }

    if totalsList.length() == 0 {
        return {
            totalViews: 0,
            totalUniqueViews: 0,
            totalUniqueVisitorDetails: [],
            totalTimeSpentSeconds: 0,
            totalEngagements: 0,
            avgActionsPerVisit: 0.0d
        };
    }
    DbAnalyticsTotals totals = totalsList[0];
    return {
        totalViews: totals.totalViews,
        totalUniqueViews: totals.totalUniqueViews,
        totalUniqueVisitorDetails: parseVisitorDetails(totals.totalUniqueVisitorDetails),
        totalTimeSpentSeconds: totals.totalTimeSpentSeconds,
        totalEngagements: totals.totalEngagements,
        avgActionsPerVisit: totals.avgActionsPerVisit
    };
}

# Retrieves comprehensive platform analytics summary by aggregating overall metrics.
#
# + filter - Applied time range, region, and user email filters
# + return - Comprehensive Analytics Summary record or database error
public isolated function getComprehensiveAnalytics(types:AnalyticsFilter filter) 
    returns types:ComprehensiveAnalyticsSummary|error {
    
    types:ContentPerformanceMetric[] topContent = check getTopContentMetrics(filter);
    types:UserLeaderboardEntry[] leaderboard = check getUserLeaderboardMetrics(filter);
    types:RegionalTimeMetric[] regionalTimeSpent = check getRegionalTimeMetrics(filter);
    types:SearchMetric[] topSearches = check getTopSearchesMetrics(filter);
    types:TrafficPeakMetric[] peakActivityTimes = check getPeakActivityMetrics(filter);
    types:DailyTrendMetric[] trends = check getDailyTrendMetrics(filter);

    stream<DbAnalyticsTotals, sql:Error?> totalsStream = dbClient->query(getAnalyticsTotalsQuery(filter));
    DbAnalyticsTotals[] totalsList = [];

    check from DbAnalyticsTotals row in totalsStream
        do {
            totalsList.push(row);
        };

    error? closeErr = totalsStream.close();
    if closeErr is error {
        return closeErr;
    }

    DbAnalyticsTotals totals = totalsList.length() > 0 ? totalsList[0] : {
        totalViews: 0,
        totalUniqueViews: 0,
        totalUniqueVisitorDetails: [],
        totalTimeSpentSeconds: 0,
        totalEngagements: 0,
        avgActionsPerVisit: 0.0d
    };

    return {
        totalViews: totals.totalViews,
        totalUniqueViews: totals.totalUniqueViews,
        totalUniqueVisitorDetails: parseVisitorDetails(totals.totalUniqueVisitorDetails),
        totalTimeSpentSeconds: totals.totalTimeSpentSeconds,
        totalEngagements: totals.totalEngagements,
        avgActionsPerVisit: totals.avgActionsPerVisit,
        trends: trends,
        topContent: topContent,
        leaderboard: leaderboard,
        regionalTimeSpent: regionalTimeSpent,
        topSearches: topSearches,
        peakActivityTimes: peakActivityTimes
    };
}

# Fetch Daily Analytics Trends directly from the database.
#
# + filter - Applied time range, region, user email, page route, and timezone offset filters
# + return - Array of DailyTrendMetric records or database error
public isolated function getDailyTrendMetrics(types:AnalyticsFilter filter) returns types:DailyTrendMetric[]|error {
    stream<DbDailyTrendMetric, sql:Error?> trendStream = dbClient->query(getDailyTrendsQuery(filter));
    types:DailyTrendMetric[] metrics = [];

    check from DbDailyTrendMetric row in trendStream
        do {
            metrics.push({
                date: row.date,
                totalViews: row.totalViews,
                uniqueViews: row.uniqueViews,
                timeSpentSeconds: row.timeSpentSeconds,
                totalEngagements: row.totalEngagements,
                avgActionsPerVisit: row.avgActionsPerVisit,
                visitorEmails: parseStringArray(row.visitorEmails),
                sessionIds: parseStringArray(row.sessionIds)
            });
        };

    error? closeErr = trendStream.close();
    if closeErr is error {
        return closeErr;
    }
    return metrics;
}

# Delete section under a given ID.
#
# + sectionId - Section ID
# + return - Error or nil
public isolated function deleteSectionById(int sectionId) returns int|error? {
    int? rowCount = ();
    transaction {
        sql:ExecutionResult result = check dbClient->execute(deleteSectionsQuery(sectionId));
        rowCount = result.affectedRowCount;

        if rowCount is int && rowCount > 0 {
            _ = check dbClient->execute(deleteContentsBySectionIdQuery(sectionId));
            _ = check dbClient->execute(removeHomeCardsForSectionQuery(sectionId));
            check commit;
        } else {
            rollback;
        }
    }
    return rowCount;
}

# Add like to a content.
#
# + likeContent - Like details
# + return - Error or nil
public isolated function addLike(types:LikeContent likeContent) returns error? {
    _ = check dbClient->execute(addLikeQuery(likeContent));
}

# Get all users who liked a content.
#
# + contentId - Content ID
# + return - Array of LikeResponse or error
public isolated function getLikes(int contentId) returns types:LikeResponse[]|error {
    stream<types:LikeResponse, sql:Error?> resultStream = dbClient->query(getLikesQuery(contentId));
    return from types:LikeResponse liker in resultStream
        select liker;
}

# Delete route path and corresponding sections of a given route ID.
#
# + routeId - Route ID
# + return - Error or nil
public isolated function deleteRoute(int routeId) returns int|error? {
    int? rowCount = ();
    transaction {
        check lockRouteTree();
        sql:ExecutionResult res = check dbClient->execute(deleteRoutesQuery(routeId));
        rowCount = res.affectedRowCount;

        if rowCount is int && rowCount > 0 {
            _ = check dbClient->execute(deleteSectionsByRouteIdQuery(routeId));
            _ = check dbClient->execute(removeHomeQuickLinksForRouteQuery(routeId));
            _ = check dbClient->execute(removeHomeCardsForRouteQuery(routeId));
            check commit;
        } else {
            rollback;
        }
    }
    return rowCount;
}

# Update route.
#
# + routeId - Route ID
# + updateRoutePayload - New route details
# + return - Error or nil
public isolated function updateRoute(int routeId, types:UpdateRoutePayload updateRoutePayload) returns int|error? {
    sql:ParameterizedQuery[] queries = updateRouteQuery(routeId, updateRoutePayload);
    int totalAffectedRows = 0;

    transaction {
        error? refusal = ();
        string? newPath = updateRoutePayload.routePath;
        if newPath is string {
            check lockRouteTree();
            if check isPathTakenByOther(newPath, routeId) {
                refusal = error DuplicateRouteError("A page with that name already exists here.");
            } else {
                sql:ExecutionResult childResult = check dbClient->execute(updateChildRoutePathsQuery(routeId, newPath));
                int? childRows = childResult.affectedRowCount;
                if childRows is int {
                    totalAffectedRows += childRows;
                }
            }
        }

        if refusal is () {
            foreach sql:ParameterizedQuery query in queries {
                sql:ExecutionResult result = check dbClient->execute(query);
                int? rowCount = result.affectedRowCount;

                if rowCount is int {
                    totalAffectedRows += rowCount;
                }
            }
        }
        if refusal is error {
            rollback;
            return refusal;
        } else {
            check commit;
        }
    }

    return totalAffectedRows;
}

# Get route details of a given path.
#
# + routeId - Route ID
# + return - Route details or error
public isolated function getRouteById(int routeId) returns types:Route|error? {
    types:Route|error result = dbClient->queryRow(getRouteByIdQuery(routeId));

    if result is error {
        if result is sql:NoRowsError {
            log:printError("No route found", routeId = routeId);
            return;
        }
    }
    return result;
}

# Get basic information of a page.
#
# + routePath - Route path
# + isUser - Whether the requester is not an admin (a hidden page is then not found)
# + return - Page details or error
public isolated function getPageDetails(string routePath, boolean isUser) returns types:PageResponse|error? {
    PageResponse|error result = dbClient->queryRow(getPageDataQuery(routePath, isUser));

    if result is error {
        if result is sql:NoRowsError {
            log:printError("Page not found", routePath = routePath);
            return;
        }
        return result;
    }

    PageResponse {customPageTheme, routeId, ...pageRest} = result;
    types:CustomTheme? convertedTheme = ();

    if hasStoredTheme(customPageTheme) {
        types:CustomTheme convertedCustomPageTheme = check (<string>customPageTheme).fromJsonStringWithType();
        convertedTheme = convertedCustomPageTheme;
    }

    // Link tiles are filtered like every other content: ordinary people are not sent a retired one, admins are.
    types:ContentResponse[]|error routeContents = getContents(isUser, DEFAULT_CONTENTS_LIMIT,
            DEFAULT_CONTENTS_OFFSET, (), routeId, "");
    if routeContents is error {
        log:printWarn("Could not fetch route contents", routeId = routeId);
        return {...pageRest, routeId: routeId, customPageTheme: convertedTheme, routeContents: []};
    }

    return {...pageRest, routeId: routeId, customPageTheme: convertedTheme, routeContents: routeContents};
}

# Get top-level main routes.
#
# + return - Route list or error
public isolated function getMainRoutes() returns types:Route[]|error {
    stream<types:Route, sql:Error?> resultStream = dbClient->query(getMainRoutesQuery());
    types:Route[]|error routes = from var result in resultStream select result;
    error? closeErr = resultStream.close();
    if routes is error {
        return routes;
    }
    if closeErr is error {
        return closeErr;
    }
    return routes;
}

# Update content.
#
# + contentId - Content ID 
# + updateContentPayload - New content details
# + userEmail - Email of the user for last verified by / updated by
# + return - Error or nil
public isolated function updateContent(int contentId, types:UpdateContentPayload updateContentPayload, string userEmail)
    returns int?|error {

    sql:ParameterizedQuery[] queries = updateContentQuery(contentId, updateContentPayload, userEmail);
    int totalAffectedRows = 0;

    transaction {
        foreach sql:ParameterizedQuery query in queries {
            sql:ExecutionResult result = check dbClient->execute(query);
            int? rowCount = result.affectedRowCount;

            if rowCount is int {
                totalAffectedRows += rowCount;
            }
        }
        check commit;
    }

    return totalAffectedRows;
}

# Get section data using section ID.
#
# + sectionId - Section ID
# + return - Section data or error
public isolated function getSectionById(int sectionId) returns types:SectionPayload|error? {
    types:SectionPayload|error result = dbClient->queryRow(getSectionByIdQuery(sectionId));

    if result is error {
        if result is sql:NoRowsError {
            log:printError("No section found", sectionId = sectionId);
            return;
        }
    }
    return result;
}

# Update section.
#
# + sectionId - Section ID
# + updateSectionPayload - New section details
# + return - Error or nil
public isolated function updateSection(int sectionId, types:UpdateSectionPayload updateSectionPayload)
    returns int|error? {

    sql:ParameterizedQuery[] queries = updateSectionQuery(sectionId, updateSectionPayload);
    int totalAffectedRows = 0;

    transaction {
        foreach sql:ParameterizedQuery query in queries {
            sql:ExecutionResult result = check dbClient->execute(query);
            int? rowCount = result.affectedRowCount;

            if rowCount is int {
                totalAffectedRows += rowCount;
            }
        }
        check commit;
    }

    return totalAffectedRows;
}

# Get section data of a given route path.
#
# + routePath - Route path
# + 'limit - Number of records to retrieve
# + 'offset - Number of records to offset
# + userEmail - User email to show pinned content section
# + isUser - Whether the requester is not an admin (a hidden page then has no sections)
# + return - Section id list or error
public isolated function getSectionByRoutePath(int 'limit, int 'offset, string? routePath, string? userEmail = (),
        boolean isUser = true) returns types:Section[]|error {

    types:Section[] sections = [];

    stream<Section, sql:Error?> resultStream = dbClient->query(getSectionByRoutePathQuery('limit, 'offset, routePath, isUser));

    check from Section {customSectionTheme, ...sectionRest} in resultStream
        do {
            types:Section convertedSection = check transformSectionResponse(customSectionTheme, {...sectionRest});
            sections.push(convertedSection);
        };

    return sections;

}

# Add a new section.
#
# + section - Section details
# + return - Error or nil
public isolated function addSection(types:SectionPayload section) returns error? {
    _ = check dbClient->execute(addSectionQuery(section));
}

# Get contents by their IDs, from any section or page.
#
# + contentIds - Content IDs to fetch
# + isUser - Whether the requester is from a normal user
# + userEmail - User email
# + return - Contents or error
public isolated function getContentsByIds(int[] contentIds, boolean isUser, string userEmail)
    returns types:ContentResponse[]|error {

    if contentIds.length() == 0 {
        return [];
    }

    types:ContentResponse[] contents = [];
    stream<ContentResponse, sql:Error?> resultStream = dbClient->query(
        getContentsByIdsQuery(contentIds, isUser, userEmail));

    check from ContentResponse {customContentTheme, tags, ...contentRest} in resultStream
        do {
            types:ContentResponse convertedContent = check transformContentResponse(customContentTheme, tags,
                    {...contentRest});
            contents.push(convertedContent);
        };
    return contents;
}

# Get user ID using user email.
#
# + userEmail - User_email
# + return - User ID or error 
public isolated function getUserIdByUserEmail(string userEmail) returns int|error? {
    int|error result = dbClient->queryRow(getUserIdQuery(userEmail));

    if result is error {
        if result is sql:NoRowsError {
            log:printError("User not found");
            return;
        }
        return result;
    }
    return result;
}

# Add a new user.
#
# + user - User details
# + return - Error or nil
public isolated function addUser(entity:Employee user) returns error? {
    _ = check dbClient->execute(addUserQuery(user));
}

# Get comments by content ID.
#
# + contentId - Content ID
# + return - Comments or error
public isolated function getCommentsByContentId(int contentId) returns types:CommentResponse[]|error {
    stream<types:CommentResponse, sql:Error?> resultStream = dbClient->query(
        getCommentsByContentIdQuery(contentId));
    return from types:CommentResponse result in resultStream
        select result;
}

# Get all the contents that contains a particular text.
#
# + userInput - User input
# + userEmail - User email
# + isUser - Whether the requester is not an admin; admins also see content on hidden pages
# + return - Contents or error
public isolated function getContentsByText(string userInput, string userEmail, boolean isUser)
    returns types:ContentResponse[]|error {

    types:ContentResponse[] contents = [];
    string text = "%" + userInput + "%";

    ContentFilter filter = {
        userEmail,
        isUser,
        mode: TEXT,
        text,
        'limit: DEFAULT_CONTENTS_LIMIT,
        'offset: DEFAULT_CONTENTS_OFFSET
    };

    stream<ContentResponse, sql:Error?> resultStream = dbClient->query(searchContentsQuery(filter));

    check from ContentResponse {customContentTheme, tags, ...contentRest} in resultStream
        do {
            types:ContentResponse convertedContent = check transformContentResponse(customContentTheme, tags,
                    {...contentRest});
            contents.push(convertedContent);
        };
    return contents;
}

# Get all content that contains a particular tag/s.
#
# + inputTags - Input tags
# + userEmail - User email
# + isUser - Whether the requester is not an admin; admins also see content on hidden pages
# + return - Contents or error
public isolated function getContentsByTags(string[] inputTags, string userEmail, boolean isUser)
    returns types:ContentResponse[]|error {

    types:ContentResponse[] contents = [];

    ContentFilter filter = {
        userEmail,
        isUser,
        mode: TAGS,
        tags: inputTags,
        'limit: DEFAULT_CONTENTS_LIMIT,
        'offset: DEFAULT_CONTENTS_OFFSET
    };

    stream<ContentResponse, sql:Error?> resultStream = dbClient->query(searchContentsQuery(filter));

    check from ContentResponse {customContentTheme, tags, ...contentRest} in resultStream
        do {
            types:ContentResponse convertedContent = check transformContentResponse(customContentTheme, tags,
                    {...contentRest});
            contents.push(convertedContent);
        };
    return contents;
}

# Get content details for content report.
#
# + return - Content or error
public isolated function getContentDetails() returns types:ContentReport[]|error {
    stream<types:ContentReport, sql:Error?> resultStream = dbClient->query(getContentDetailsQuery());
    return from types:ContentReport result in resultStream
        select result;
}

# Get content title by content id.
#
# + contentId - content id
# + return - content description
public isolated function getContentDetailById(int contentId) returns types:ContentResponseById|error? {
    types:ContentResponseById|error result = dbClient->queryRow(getContentDetailsByIdQuery(contentId));

    if result is error {
        if result is sql:NoRowsError {
            log:printError("No content found", contentId = contentId);
            return;
        }
    }
    return result;
}

# Get all tags.
#
# + return - Tags or error
public isolated function getAllTags() returns types:TagResponse[]|error {
    stream<types:TagResponse, error?> resultStream = dbClient->query(getAllTagsQuery());
    return from types:TagResponse result in resultStream
        select result;
}

# Add a new tag.
#
# + tag - Tag details
# + return - Error or nil
public isolated function addTag(types:TagPayload tag) returns error? {
    _ = check dbClient->execute(addTagQuery(tag));
}

# Delete a Tag.
# + tagName - Tag details
# + return - Error or nil
public isolated function deleteTag(string tagName) returns int|error? {
    sql:ExecutionResult result = check dbClient->execute(deleteTagQuery(tagName));
    return result.affectedRowCount;
}

# Reparent routes to a new parent route.
#
# + payload - Route reparenting payload
# + return - Error or nil
public isolated function reparentRoutes(types:ReParentRoutesPayload payload) returns error? {
    transaction {
        check lockRouteTree();
        error? refusal = ();
        if !check isUsableRouteParent(payload.newParentId) {
            refusal = error InvalidRouteParentError("That page can't be used as a parent.");
        } else {
            foreach int routeId in payload.routeIds {
                // One page at a time, so a page moved earlier in the same request counts
                if check wouldCreateRouteLoop(payload.newParentId, routeId) {
                    refusal = error RouteLoopError("A page can't be moved under itself or one of its own sub-pages.");
                    break;
                }
                if check isMoveTargetTaken(payload.newParentId, routeId) {
                    refusal = error DuplicateRouteError("A page with that name already exists there.");
                    break;
                }
                _ = check dbClient->execute(reparentRoutesQuery(payload.newParentId, routeId));
            }
        }
        if refusal is error {
            rollback;
            return refusal;
        } else {
            check commit;
        }
    }
}

# Whether moving a page under the given parent would give it an address another live page already has.
#
# + newParentId - The page it would be moved under
# + routeId - The page being moved
# + return - True if it is taken, or an error
isolated function isMoveTargetTaken(int newParentId, int routeId) returns boolean|error {
    int matches = check dbClient->queryRow(movePathTakenQuery(newParentId, routeId));
    return matches > 0;
}

# Makes this transaction the only page move or page delete running, until it ends.
#
# + return - Error or nil
isolated function lockRouteTree() returns error? {
    int|error locked = dbClient->queryRow(lockRouteTreeQuery());
    // No pages at all, so nothing to move or delete
    if locked is error && locked !is sql:NoRowsError {
        return locked;
    }
}

# Whether pages can be moved under the given route.
#
# + routeId - The route to move pages under
# + return - True if they can, or an error
isolated function isUsableRouteParent(int routeId) returns boolean|error {
    int matches = check dbClient->queryRow(usableRouteParentQuery(routeId));
    return matches > 0;
}

# Whether moving a route under the given parent would put it beneath itself.
#
# + newParentId - The route it would be moved under
# + routeId - The route to move
# + return - True if it would, or an error
isolated function wouldCreateRouteLoop(int newParentId, int routeId) returns boolean|error {
    int matches = check dbClient->queryRow(wouldCreateRouteLoopQuery(newParentId, routeId));
    return matches > 0;
}

# Updates the text of an existing comment in the database.
#
# + payload - Update comment details
# + updatedBy - Email of the user who updated the comment
# + return - Error or nil
public isolated function updateComment(types:UpdateCommentPayload payload, string updatedBy) returns int|error? {
    sql:ExecutionResult result = check dbClient->execute(updateCommentQuery(payload, updatedBy));
    return result.affectedRowCount;
}

# Deletes a comment from the database.
#
# + payload - Update comment details
# + updatedBy - Email of the user who deleted the comment
# + return - Error or nil
public isolated function deleteComment(types:UpdateCommentPayload payload, string updatedBy) returns int|error? {
    sql:ExecutionResult result = check dbClient->execute(deleteCommentQuery(payload, updatedBy));
    return result.affectedRowCount;
}

# Get comment data for a given comment ID and email.
#
# + commentId - parameter description  
# + email - parameter description
# + return - return value description
public isolated function getCommentData(int commentId, string email) returns types:CommentData|error? {
    types:CommentData|error result = dbClient->queryRow(getCommentDataQuery(commentId, email));

    if result is error {
        if result is sql:NoRowsError {
            log:printError("Comment data not found", commentId = commentId, email = email);
            return;
        }
    }
    return result;
}

# Add a new custom button.
#
# + button - Custom button create payload
# + return - Error 
public isolated function addCustomButton(CustomButtonCreatePayload button) returns int|error {
    sql:ExecutionResult result = check dbClient->execute(addCustomButtonQuery(button));
    return result.lastInsertId.ensureType(int);
}

# Get all custom buttons for a content.
#
# + contentId - Content ID
# + return - Custom button list or error
public isolated function getCustomButtons(string contentId) returns CustomButton[]|error {
    stream<CustomButton, sql:Error?> resultStream = dbClient->query(getCustomButtonsQuery(contentId));
    return from CustomButton result in resultStream
        select result;
}

# Update a custom button.
#
# + id - Custom button ID
# + button - Custom button update payload
# + return - Error or nil
public isolated function updateCustomButton(int id, CustomButtonUpdatePayload button) returns int|error? {
    sql:ExecutionResult result = check dbClient->execute(updateCustomButtonQuery(id, button));
    return result.affectedRowCount;
}

# Delete a custom button.
#
# + buttonId - Button ID
# + return - Error or nil
public isolated function deleteCustomButton(int buttonId) returns int|error? {
    sql:ExecutionResult result = check dbClient->execute(deleteCustomButtonQuery(buttonId));
    return result.affectedRowCount;
}

# Check if a custom button exists.
#
# + buttonId - Button ID
# + return - Whether button exists or error
public isolated function getCustomButton(int buttonId) returns CustomButton|error? {
    CustomButton|error result = dbClient->queryRow(getCustomButtonByIdQuery(buttonId));

    if result is error {
        if result is sql:NoRowsError {
            log:printError("Custom button not found", buttonId = buttonId);
            return;
        }
    }
    return result;
}

# Get recent content created within the last month.
#
# + userEmail - User email
# + 'limit - Number of records to retrieve
# + 'offset - Number of records to offset
# + isUser - Whether the requester is not an admin; admins also see content on hidden pages
# + return - Recent contents or error
public isolated function getRecentContents(string userEmail, int 'limit, int 'offset, boolean isUser)
    returns types:ContentResponse[]|error {

    types:ContentResponse[] contents = [];
    stream<ContentResponse, sql:Error?> resultStream = dbClient->query(
        getRecentContentsQuery(userEmail, 'limit, 'offset, isUser));

    check from ContentResponse {customContentTheme, tags, ...contentRest} in resultStream
        do {
            types:ContentResponse convertedContent = check transformContentResponse(customContentTheme, tags,
                    {...contentRest});
            contents.push(convertedContent);
        };

    return contents;
}

# Pin or update pin timestamp for a content.
#
# + pinContents - Pin details
# + return - Error or nil
public isolated function pinContents(types:PinContents pinContents) returns int|error? {
    sql:ExecutionResult result = check dbClient->execute(pinContentsQuery(pinContents));
    return result.affectedRowCount;
}

# Unpin a content.
#
# + pinContents - Pin details
# + return - Error or nil
public isolated function unpinContents(types:PinContents pinContents) returns error? {
    _ = check dbClient->execute(unpinContentsQuery(pinContents));
}

# Get pinned content for a user.
#
# + userEmail - User email
# + 'limit - Number of records to retrieve
# + 'offset - Number of records to offset
# + isUser - Whether the requester is not an admin; admins also see content on hidden pages
# + return - Pinned contents or error
public isolated function getPinnedContents(string userEmail, int 'limit, int 'offset, boolean isUser)
    returns types:ContentResponse[]|error {

    types:ContentResponse[] contents = [];
    stream<PinnedContentResponse, sql:Error?> resultStream = dbClient->query(
        getPinnedContentsQuery(userEmail, 'limit, 'offset, isUser));

    check from PinnedContentResponse row in resultStream
        do {
            types:ContentResponse|error converted = toContentResponseFromPinned(row);
            if converted is error {
                return converted;
            }
            contents.push(converted);
        };

    return contents;
}

# Check if user has any pinned content.
#
# + userEmail - User email
# + isUser - Whether the requester is not an admin; admins also see content on hidden pages
# + return - Boolean indicating if user has pinned content or error
public isolated function hasPinnedContent(string userEmail, boolean isUser) returns boolean|error {
    stream<ContentIdResponse, sql:Error?> resultStream = dbClient->query(getPinnedContentIdsQuery(userEmail, isUser));

    ContentIdResponse[] ids = check from ContentIdResponse id in resultStream
        select id;
    return ids.length() > 0;
}

# Get trending contents from the database.
#
# + userEmail - User email 
# + names - Names of trending contents
# + isUser - Whether the requester is not an admin; admins also see content on hidden pages
# + return - Array of ContentResponse or error
public isolated function getTrendingContents(string userEmail, string[] names, boolean isUser)
    returns types:ContentResponse[]|error {

    if names.length() == 0 {
        log:printDebug("No trending content names provided, returning empty result", userEmail = userEmail);
        return [];
    }

    types:ContentResponse[] contents = [];

    ContentFilter filter = {
        userEmail,
        isUser,
        mode: TRENDING,
        trendingDescriptions: names,
        'limit: DEFAULT_TRENDING_CONTENTS_LIMIT,
        'offset: DEFAULT_TRENDING_CONTENTS_OFFSET
    };

    stream<ContentResponse, sql:Error?> resultStream = dbClient->query(searchContentsQuery(filter));

    check from ContentResponse {customContentTheme, tags, ...rest} in resultStream
        do {
            types:ContentResponse item = check transformContentResponse(customContentTheme, tags, {...rest});
            contents.push(item);
        };

    return contents;
}

# Get content based on tags from user's pinned content.
#
# + userEmail - User email
# + 'limit - Number of records to retrieve
# + 'offset - Number of records to offset
# + isUser - Whether the requester is not an admin; admins also see content on hidden pages
# + return - Suggested contents or error
public isolated function getSuggestionsFromPinnedContents(string userEmail, int 'limit, int 'offset, boolean isUser)
    returns types:ContentResponse[]|error {

    types:ContentResponse[] contents = [];
    stream<ContentResponse, sql:Error?> resultStream = dbClient->query(
        getSuggestedContentsQuery(userEmail, 'limit, 'offset, isUser));

    check from ContentResponse {customContentTheme, tags, ...contentRest} in resultStream
        do {
            types:ContentResponse convertedContent = check transformContentResponse(customContentTheme, tags,
                    {...contentRest});
            contents.push(convertedContent);
        };
    return contents;
}

# Get contents by tags and keywords. 
#
# + userEmail - User email
# + tags - Tags to search for
# + searchedKeywords - Keywords to search in description/note
# + 'limit - Number of records to retrieve
# + 'offset - Number of records to offset
# + isUser - Whether the requester is not an admin; admins also see content on hidden pages
# + return - Contents or error
public isolated function getContentsByTagsAndKeywords(string userEmail, string[] tags, string[] searchedKeywords,
        int 'limit, int 'offset, boolean isUser) returns types:ContentResponse[]|error {

    types:ContentResponse[] contents = [];

    ContentFilter filter = {
        userEmail,
        isUser,
        mode: TAGS_AND_KEYWORDS,
        tags,
        keywords: searchedKeywords
    };

    stream<ContentResponse, sql:Error?> resultStream = dbClient->query(searchContentsQuery(filter));

    check from ContentResponse {customContentTheme, tags: contentTags, ...contentRest} in resultStream
        do {
            types:ContentResponse convertedContent = check transformContentResponse(customContentTheme, contentTags,
                    {...contentRest});
            contents.push(convertedContent);
        };

    return contents;
}

# Get suggested contents for a user based on their recent activity.
#
# + userEmail - User email
# + searchedKeywords - Keywords searched by the user
# + viewedContentNames - Names of contents recently viewed by the user
# + 'limit - Number of records to retrieve
# + 'offset - Number of records to offset
# + isUser - Whether the requester is not an admin; admins also see content on hidden pages
# + return - Suggested contents or error
public isolated function getSuggestionsFromRecentActivity(string userEmail, string[] searchedKeywords,
        string[] viewedContentNames, int 'limit, int 'offset, boolean isUser) returns types:ContentResponse[]|error {

    log:printDebug("Fetched analytics data", searchedKeywords = searchedKeywords,
            viewedContentNames = viewedContentNames);

    if searchedKeywords.length() == 0 && viewedContentNames.length() == 0 {
        log:printDebug("No recent activity from analytics");
        return getSuggestionsFromPinnedContents(userEmail, 'limit, 'offset, isUser);
    }

    types:ContentResponse[] viewedBasedContents = check getViewedContents(userEmail, viewedContentNames, isUser);
    string[] uniqueTags = extractUniqueTags(viewedBasedContents);
    types:ContentResponse[] relatedContents = check getRelatedContents(userEmail, uniqueTags, searchedKeywords, 'limit, isUser);

    return mergeAndDeduplicateContents(viewedBasedContents, relatedContents, userEmail, 'limit, isUser);
}

# Get contents based on viewed content names.
#
# + userEmail - User email
# + viewedContentNames - Names of viewed contents
# + isUser - Whether the requester is not an admin; admins also see content on hidden pages
# + return - Viewed based contents or error
isolated function getViewedContents(string userEmail, string[] viewedContentNames, boolean isUser)
    returns types:ContentResponse[]|error {

    if viewedContentNames.length() == 0 {
        log:printDebug("No viewed content names provided, returning empty result", userEmail = userEmail);
        return [];
    }

    types:ContentResponse[] contents = [];

    ContentFilter filter = {
        userEmail,
        isUser,
        mode: TRENDING,
        trendingDescriptions: viewedContentNames
    };

    stream<ContentResponse, sql:Error?> resultStream = dbClient->query(searchContentsQuery(filter));

    check from ContentResponse {customContentTheme, tags, ...rest} in resultStream
        do {
            types:ContentResponse item = check transformContentResponse(customContentTheme, tags, {...rest});
            contents.push(item);
        };

    log:printDebug("Viewed based contents fetched", count = contents.length());
    return contents;
}

# Get the names of the most viewed contents.
#
# + lookbackDays - Number of past days to look at
# + candidatesCount - Maximum number of content names to return
# + isUser - Whether the requester is not an admin; admins also see content on hidden pages
# + return - Content names, most viewed first, or error
public isolated function getTrendingContentNames(int lookbackDays, int candidatesCount, boolean isUser) returns string[]|error {
    stream<ViewedContentName, sql:Error?> resultStream =
        dbClient->query(getTrendingContentNamesQuery(lookbackDays, candidatesCount, isUser));

    return from ViewedContentName row in resultStream
        select row.description;
}

# Get what a user searched for and viewed recently. Each different search and content is returned once.
#
# + userEmail - User email
# + lookbackDays - Number of past days to look at
# + rowLimit - Maximum number of different searches and contents to return
# + isUser - Whether the requester is not an admin; admins also see content on hidden pages
# + return - Recent activity rows, newest first, or error
public isolated function getRecentActivity(string userEmail, int lookbackDays, int rowLimit, boolean isUser)
    returns RecentActivityRow[]|error {

    stream<RecentActivityRow, sql:Error?> resultStream =
        dbClient->query(getRecentActivityQuery(userEmail.trim().toLowerAscii(), lookbackDays, rowLimit, isUser));

    return from RecentActivityRow row in resultStream
        select row;
}

# Get the contents a user last opened and verified viewing, newest first, each once.
#
# + userEmail - User email
# + 'limit - Maximum number of contents to return
# + isUser - Whether the requester is not an admin; admins also see content on hidden pages
# + return - Recently viewed contents or error
public isolated function getRecentlyViewedContents(string userEmail, int 'limit, boolean isUser)
    returns types:ContentResponse[]|error {

    stream<ViewedContentId, sql:Error?> idStream =
        dbClient->query(getRecentVerifiedViewIdsQuery(userEmail.trim().toLowerAscii(), 'limit, isUser));
    int[] ids = check from ViewedContentId row in idStream
        select row.contentId;
    if ids.length() == 0 {
        return [];
    }

    return contentsInOrder(userEmail, ids, isUser);
}

# Load the given contents with their likes and comments, in the order of the given ids. Ids with no visible content are skipped.
#
# + userEmail - User email, for the user's own likes
# + ids - Content ids, in the order wanted
# + isUser - Whether the requester is not an admin; admins also see content on hidden pages
# + return - The contents in that order, or error
isolated function contentsInOrder(string userEmail, int[] ids, boolean isUser) returns types:ContentResponse[]|error {
    ContentFilter filter = {userEmail, isUser, mode: CONTENT_IDS, contentIds: ids, 'limit: ids.length(), 'offset: 0};
    map<types:ContentResponse> byId = {};
    stream<ContentResponse, sql:Error?> resultStream = dbClient->query(searchContentsQuery(filter));
    check from ContentResponse {customContentTheme, tags, ...rest} in resultStream
        do {
            types:ContentResponse item = check transformContentResponse(customContentTheme, tags, {...rest});
            byId[item.contentId.toString()] = item;
        };

    // The contents come back in the order they were added; the caller's order is what matters.
    types:ContentResponse[] ordered = [];
    foreach int id in ids {
        types:ContentResponse? item = byId[id.toString()];
        if item is types:ContentResponse {
            ordered.push(item);
        }
    }
    return ordered;
}

# Get the must-read contents, the most recently marked first.
#
# + userEmail - User email, for the user's own likes
# + 'limit - Maximum number of contents to return
# + 'offset - Number of contents to skip
# + isUser - Whether the requester is not an admin; admins also see content on hidden pages
# + return - The must-read contents or error
public isolated function getMustReadContents(string userEmail, int 'limit, int 'offset, boolean isUser)
    returns types:ContentResponse[]|error {

    stream<ViewedContentId, sql:Error?> idStream = dbClient->query(getMustReadIdsQuery('limit, 'offset, isUser));
    int[] ids = check from ViewedContentId row in idStream
        select row.contentId;
    if ids.length() == 0 {
        return [];
    }
    return contentsInOrder(userEmail, ids, isUser);
}

# Mark a content as a must-read, or take it off.
#
# + contentId - Content ID
# + mark - True to mark, false to take off
# + adminEmail - Email of the admin
# + return - Error if it could not be saved
public isolated function setMustRead(int contentId, boolean mark, string adminEmail) returns error? {
    _ = check dbClient->execute(mark ? markMustReadQuery(contentId, adminEmail) : unmarkMustReadQuery(contentId));
}

# Get one page of every content for the admin list, with the counts its filters need.
#
# + filter - What to find, and which page
# + return - The page and counts, or error
public isolated function getAdminContents(AdminContentFilter filter) returns AdminContentPage|error {
    AdminContentCounts counts = check dbClient->queryRow(getAdminContentCountsQuery(filter));
    stream<AdminContentRow, sql:Error?> rows = dbClient->query(getAdminContentsQuery(filter));
    AdminContentRow[] items = check from AdminContentRow row in rows
        select row;
    string? status = filter.status;
    int total = status == "published" ? counts.published : status == "hidden" ? counts.hidden : status == "review" ? counts.toReview : status == "mustread" ? counts.mustReads : counts.total;
    return {items, total, published: counts.published, hidden: counts.hidden, toReview: counts.toReview, mustReads: counts.mustReads};
}

# Get the published Home layout, put together from its tables in one consistent read.
#
# + return - The layout, nil when none was published yet, or error
public isolated function getHomeLayout() returns types:HomeLayoutResponse|error? {
    types:HomeLayoutResponse? found = ();
    transaction {
        HomeLayoutInfoRow|error info = dbClient->queryRow(getHomeLayoutInfoQuery());
        if info is sql:NoRowsError {
            check commit;
        } else {
            HomeLayoutInfoRow published = check info;
            stream<HomeSectionRow, sql:Error?> sectionStream = dbClient->query(getHomeSectionsQuery());
            types:HomeLayoutSection[] sections = check from HomeSectionRow row in sectionStream
                select {id: row.section, visible: row.isVisible};
            stream<HomeQuickLinkRow, sql:Error?> quickStream = dbClient->query(getHomeQuickLinksQuery());
            string[] extra = check from HomeQuickLinkRow row in quickStream
                select row.pagePath;
            stream<HomeCardRow, sql:Error?> cardStream = dbClient->query(getHomeCardsQuery());
            types:HomeLayoutCard[] cards = check from HomeCardRow row in cardStream
                select homeCardFromRow(row);
            found = {
                layout: {'version: 1, sections, quick: {extra}, today: cards},
                publishedBy: published.publishedBy,
                publishedAt: published.publishedAt
            };
            check commit;
        }
    }
    return found;
}

# Turn a stored card into the shape the app uses: a field with nothing in it is left out.
#
# + row - The stored card
# + return - The card
isolated function homeCardFromRow(HomeCardRow row) returns types:HomeLayoutCard {
    types:HomeLayoutCard card = {id: row.cardId, 'type: row.cardType, visible: row.isVisible, size: row.size};
    string? eyebrow = row.eyebrow;
    if eyebrow is string {
        card.eyebrow = eyebrow;
    }
    string? title = row.title;
    if title is string {
        card.title = title;
    }
    string? text = row.text;
    if text is string {
        card.text = text;
    }
    string? linkLabel = row.linkLabel;
    if linkLabel is string {
        card.linkLabel = linkLabel;
    }
    string? pagePath = row.pagePath;
    if pagePath is string {
        card.pagePath = pagePath;
    }
    string? scene = row.scene;
    if scene is string {
        card.scene = scene;
    }
    string? showFrom = row.showFrom;
    if showFrom is string {
        card.showFrom = showFrom;
    }
    string? showUntil = row.showUntil;
    if showUntil is string {
        card.showUntil = showUntil;
    }
    int? contentId = row.materialContentId;
    string? materialTitle = row.materialTitle;
    string? materialLink = row.materialLink;
    if contentId is int && materialTitle is string && materialLink is string {
        card.material = {contentId, title: materialTitle, link: materialLink, 'type: row.materialType ?: "",
            available: row.materialAvailable == 1};
    }
    return card;
}

# Publish the Home layout: every stored section, quick link and card is replaced by the new ones, together or not at all.
#
# + layout - The layout to publish
# + publishedBy - Email of the admin publishing it
# + basedOn - When the layout the admin started from was published, or "none" if there was none; nil skips the check
# + return - Error or nil; StaleHomeLayoutError when someone else published after that
public isolated function saveHomeLayout(types:HomeLayout layout, string publishedBy, string? basedOn = ())
        returns error? {
    transaction {
        // The page tree is locked first, like a page delete or move does, so a page cannot be deleted between the check of the pages
        // below and the save: its Home links would otherwise be put back after the delete had removed them.
        error? refusal = lockRouteTree();
        if refusal is () && basedOn is string {
            string|error current = dbClient->queryRow(getHomeLayoutPublishedAtForUpdateQuery());
            if current is error && current !is sql:NoRowsError {
                refusal = current;
            } else if (current is string ? current : "none") != basedOn {
                refusal = error StaleHomeLayoutError("Someone else published a newer Home layout.");
            }
        }
        if refusal is () {
            string[] pagePaths = [...layout.quick.extra];
            foreach types:HomeLayoutCard card in layout.today {
                string? cardPath = card.pagePath;
                if cardPath is string {
                    pagePaths.push(cardPath);
                }
            }
            foreach string pagePath in pagePaths {
                int matches = check dbClient->queryRow(liveRoutePathQuery(pagePath));
                if matches == 0 {
                    refusal = error MissingHomePageError("A quick link or card opens a page that doesn't exist any more.");
                    break;
                }
            }
        }
        if refusal is () {
            _ = check dbClient->execute(`DELETE FROM home_page_section`);
            _ = check dbClient->execute(`DELETE FROM home_page_quick_link`);
            _ = check dbClient->execute(`DELETE FROM home_page_card`);
            foreach int i in 0 ..< layout.sections.length() {
                _ = check dbClient->execute(insertHomeSectionQuery(i, layout.sections[i]));
            }
            foreach int i in 0 ..< layout.quick.extra.length() {
                _ = check dbClient->execute(insertHomeQuickLinkQuery(i, layout.quick.extra[i]));
            }
            foreach int i in 0 ..< layout.today.length() {
                _ = check dbClient->execute(insertHomeCardQuery(i, layout.today[i]));
            }
            _ = check dbClient->execute(saveHomeLayoutInfoQuery(publishedBy));
            check commit;
        } else {
            rollback;
            return refusal;
        }
    }
}

# Get all customer testimonials (admin view).
#
# + return - Array of testimonials or error
public isolated function getAllTestimonials() returns CustomerTestimonial[]|error {
    stream<CustomerTestimonial, sql:Error?> resultStream = dbClient->query(getAllTestimonialsQuery());
    return from CustomerTestimonial result in resultStream
        select result;
}

# Create a new customer testimonial.
#
# + testimonial - Testimonial create payload
# + createdBy - User email who created
# + return - Inserted testimonial ID or error
public isolated function createTestimonial(CustomerTestimonialCreatePayload testimonial, string createdBy)
    returns int|error {

    sql:ExecutionResult result = check dbClient->execute(createTestimonialQuery(testimonial, createdBy));
    return result.lastInsertId.ensureType(int);
}

# Update a customer testimonial.
#
# + id - Testimonial ID
# + testimonial - Testimonial update payload
# + updatedBy - User email who updated
# + return - Affected row count or error
public isolated function updateTestimonial(int id, CustomerTestimonialUpdatePayload testimonial, string updatedBy)
    returns int|error? {

    sql:ExecutionResult result = check dbClient->execute(updateTestimonialQuery(id, testimonial, updatedBy));
    return result.affectedRowCount;
}

# Delete a customer testimonial.
#
# + id - Testimonial ID
# + return - Affected row count or error
public isolated function deleteTestimonialById(int id) returns int|error? {
    sql:ExecutionResult result = check dbClient->execute(deleteTestimonialQuery(id));
    return result.affectedRowCount;
}

# Get testimonial by ID.
#
# + id - Testimonial ID
# + return - Testimonial or error
public isolated function getTestimonialById(int id) returns CustomerTestimonial|error? {
    CustomerTestimonial|error result = dbClient->queryRow(getTestimonialByIdQuery(id));

    if result is error {
        if result is sql:NoRowsError {
            log:printError("Testimonial not found", id = id);
            return;
        }
    }
    return result;
}

# Get quizzes for admin or a specific user.
#
# + userId - Optional User ID. When provided, returns only that user's quizzes.
# + return - Array of quizzes or error
public isolated function getQuizzes(int? userId = ()) returns Quiz[]|error {
    stream<Quiz, sql:Error?> resultStream = dbClient->query(getQuizzesQuery(userId));
    return from Quiz result in resultStream
        select result;
}

# Create a new quiz with questions and answers.
# 
# + quiz - Quiz create payload
# + createdBy - User email who created
# + return - Inserted quiz ID or error
public isolated function createQuiz(QuizCreatePayload quiz, string createdBy) returns int|error {
    return createQuizWithQuestionsAndAnswers(quiz, createdBy);
}

# Update an existing quiz with questions and answers.
# 
# + quizId - Quiz ID
# + payload - Quiz update payload
# + updatedBy - User email who updated
# + return - Affected row count or error
public isolated function updateQuiz(int quizId, QuizUpdatePayload payload, string updatedBy) returns int|error? {
    return updateQuizWithQuestionsAndAnswers(quizId, payload, updatedBy);
}

# Assign users to a quiz.
# 
# + quizId - Quiz ID
# + userIds - Array of user IDs to assign
# + updatedBy - User email who updated
# + return - Affected row count or error
public isolated function assignUsersToQuiz(int quizId, int[] userIds, string updatedBy) returns int|error? {
    sql:ExecutionResult result = check dbClient->execute(updateAssigneesQuery(quizId, userIds, updatedBy));
    return result.affectedRowCount;
}

# Delete a quiz along with its questions, answers, and user assignments.
# 
# + quizId - Quiz ID
# + return - Affected row count or error
public isolated function deleteQuiz(int quizId) returns int|error? {
    sql:ExecutionResult result = check dbClient->execute(deleteQuizQuery(quizId));
    return result.affectedRowCount;
}

# Get a quiz by its ID.
# + quizId - Quiz ID
# + return - Quiz record or error
public isolated function getQuizById(int quizId) returns Quiz|error {
    Quiz result = check dbClient->queryRow(getQuizByIdQuery(quizId));
    return result;
}

# Get assigned user IDs for a quiz.
# + quizId - Quiz ID
# + return - Array of assigned user IDs or error
public isolated function getAssignedUserIds(int quizId) returns int[]|error {
    QuizAssignedUserIds|error result = dbClient->queryRow(getAssignedUserIdsQuery(quizId));
    if result is error {
        return result;
    }
    json? assigned = result.assignedUserIds;
    if assigned is json[] {
        return from var item in assigned
            select check item.ensureType(int);
    }
    return [];
}

# Get questions and answers for a quiz.
# + quizId - Quiz ID
# + return - Array of questions with answers or error
public isolated function getQuestionsByQuizId(int quizId) returns Question[]|error {
    stream<Question, sql:Error?> resultStream = dbClient->query(getQuestionsByQuizIdQuery(quizId));
    return from Question result in resultStream
        select result;
}

# Get a question by its ID.
#
# + questionId - Question ID
# + return - Question or error if not found
public isolated function getQuestionById(int questionId) returns Question|error? {
    Question|error result = dbClient->queryRow(getQuestionByIdQuery(questionId));
    return result is sql:NoRowsError ? () : result;
}

# Create a new question for a quiz.
# + quizId - Quiz ID
# + payload - Additional payload if needed for fetching public questions
# + createdBy - User email who is fetching the questions
# + return - Array of public questions or error
public isolated function createQuestion(int quizId, QuestionCreatePayload payload, string createdBy) returns int|error {
    sql:ExecutionResult result = check dbClient->execute(createQuestionQuery(quizId, payload, createdBy));
    return result.lastInsertId.ensureType(int);
}

# Update a question.
# + questionId - Question ID
# + payload - Question update payload
# + updatedBy - User email who updated the question
# + return - Affected row count or error
public isolated function updateQuestion(int questionId, QuestionUpdatePayload payload, string updatedBy) 
    returns int|error? {

    sql:ExecutionResult result = check dbClient->execute(updateQuestionQuery(questionId, payload, updatedBy));
    return result.affectedRowCount;
}

# Delete a question along with its answers.
# + questionId - Question ID
# + return - Affected row count or error
public isolated function deleteQuestion(int questionId) returns int|error? {
    sql:ExecutionResult result = check dbClient->execute(deleteQuestionQuery(questionId));
    return result.affectedRowCount;
}

# Get answers for a quiz.
# + quizId - Quiz ID
# + return - Array of answers or error
public isolated function getAnswersByQuizId(int quizId) returns Answer[]|error {
    stream<Answer, sql:Error?> resultStream = dbClient->query(getAnswersByQuizIdQuery(quizId));
    return from Answer result in resultStream
        select result;
}

# Get public answers (without correct answer) for a quiz.
# + quizId - Quiz ID
# + return - Array of public answers or error
public isolated function getAnswersByQuizIdPublic(int quizId) returns AnswerPublic[]|error {
    stream<AnswerPublic, sql:Error?> resultStream = dbClient->query(getAnswersByQuizIdPublicQuery(quizId));
    return from AnswerPublic result in resultStream
        select result;
}

# Get an answer by its ID.
#
# + answerId - Answer ID
# + return - Answer or error if not found
public isolated function getAnswerById(int answerId) returns Answer|error? {
    Answer|error result = dbClient->queryRow(getAnswerByIdQuery(answerId));
    return result is sql:NoRowsError ? () : result;
}


# Create a new answer for a question.
# + questionId - Question ID
# + payload - Answer create payload
# + createdBy - User email who created the answer
# + return - Inserted answer ID or error
public isolated function createAnswer(int questionId, AnswerPayload payload, string createdBy) returns int|error {
    sql:ExecutionResult result = check dbClient->execute(createAnswerQuery(questionId, payload, createdBy));
    return result.lastInsertId.ensureType(int);
}

# Update an answer.
# + answerId - Answer ID
# + payload - Answer update payload
# + updatedBy - User email who updated the answer
# + return - Affected row count or error
public isolated function updateAnswer(int answerId, UpdateAnswerPayload payload, string updatedBy) returns int|error? {
    sql:ExecutionResult result = check dbClient->execute(updateAnswerQuery(answerId, payload, updatedBy));
    return result.affectedRowCount;
}

# Delete an answer.
# + answerId - Answer ID
# + return - Affected row count or error
public isolated function deleteAnswer(int answerId) returns int|error? {
    sql:ExecutionResult result = check dbClient->execute(deleteAnswerQuery(answerId));
    return result.affectedRowCount;
}

# Submit quiz answers for a user.
# + quizId - Quiz ID
# + userId - User ID
# + answers - Array of user answers to submit
# + return - Quiz result or error
public isolated function submitQuizAnswers(int quizId, int userId, UserAnswerPayload[] answers) returns int|error {
    return submitUserAnswersWithFeedback(quizId, userId, answers);
}

# Get quiz result for a user.
# + quizId - Quiz ID
# + userEmail - User email
# + return - Quiz result or error
public isolated function getUserQuizResult(int quizId, string userEmail) returns QuizResult|error? {
    return buildQuizResultWithTransformations(quizId, userEmail);
}

# Get quiz analytics for a quiz.
# + quizId - Quiz ID
# + return - Array of user quiz analytics or error
public isolated function getQuizAnalytics(int quizId) returns UserQuizAnalytics[]|error {
    stream<UserQuizAnalytics, sql:Error?> resultStream = dbClient->query(getQuizAnalyticsQuery(quizId));
    return from UserQuizAnalytics result in resultStream
        select result;
}

#  Get submitted answers for a user in a quiz.
# + quizId - Quiz ID
# + userId - User ID
# + return - Array of submitted answers or error
public isolated function getUserSubmittedAnswers(int quizId, int userId) returns SubmittedAnswer[]|error {
    stream<SubmittedAnswer, sql:Error?> resultStream = dbClient->query(getUserSubmittedAnswersQuery(quizId, userId));
    return transformRawAnswersToSubmittedAnswers(resultStream);
}

# Get user feedback for a quiz.
# + quizId - Quiz ID
# + userId - User ID
# + return - User feedback or error
public isolated function getUserFeedback(int quizId, int userId) returns UserFeedback|error? {
    UserFeedback|error result = dbClient->queryRow(getUserFeedbackQuery(quizId, userId));
    return result is sql:NoRowsError ? () : result;
}

# Get all feedback for a quiz (admin view).
# + quizId - Quiz ID
# + return - Array of quiz feedback or error
public isolated function getAllFeedbackForQuiz(int quizId) returns Feedback[]|error {
    stream<Feedback, sql:Error?> resultStream = dbClient->query(getAllFeedbackForQuizQuery(quizId));
    return from Feedback result in resultStream
        select result;
}

# Get quiz status for a quiz.
# + quizId - Quiz ID
# + return - Quiz status or error
public isolated function getQuizStatus(int quizId) returns QuizStatus|error {
    Quiz result = check dbClient->queryRow(getQuizByIdQuery(quizId));
    return result.status;
}

# Get quiz status for an answer ID.
# + answerId - Answer ID
# + return - Quiz status, no rows, or error
public isolated function getQuizStatusByAnswerId(int answerId) returns QuizStatus|error? {
    types:QuizIdRow|sql:Error quizIdResult = dbClient->queryRow(getQuizStatusByAnswerIdQuery(answerId));
    if quizIdResult is error {
        if quizIdResult is sql:NoRowsError {
            return ();
        }
        return quizIdResult;
    }

    types:QuizIdRow quizIdRow = quizIdResult;
    int quizId = quizIdRow.quizId;
    Quiz quiz = check dbClient->queryRow(getQuizByIdQuery(quizId));
    return quiz.status;
}

# List the Home quick links and cards that go when a page, section or content is deleted.
#
# + routeId - A page, with its child pages and their contents
# + sectionId - A section and its contents
# + contentId - A content
# + return - One line for each, or error
public isolated function getHomeUsage(int? routeId, int? sectionId, int? contentId) returns string[]|error {
    sql:ParameterizedQuery query = routeId is int ? getHomeUsageForRouteQuery(routeId)
        : sectionId is int ? getHomeUsageForSectionQuery(sectionId)
        : getHomeUsageForContentQuery(contentId ?: 0);
    stream<HomeUsageRow, sql:Error?> rows = dbClient->query(query);
    return from HomeUsageRow row in rows
        select row.label;
}
