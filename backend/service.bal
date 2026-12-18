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

import pitstop.analytics;
import pitstop.authorization;
import pitstop.constants;
import pitstop.database;
import pitstop.email;
import pitstop.entity;
import pitstop.smartsearch;
import pitstop.types;

import ballerina/http;
import ballerina/log;
import ballerina/time;
import ballerina/uuid;

configurable int recentContentsLimit = 6;
configurable int suggestedContentsLimit = 12;
configurable int suggestedContentsThreshold = 4;

configurable string frontendBaseUrl = ?;

// When set, email links to a content go to that content in Flight Deck; while empty they use this app's own address.
configurable string oneAppBaseUrl = "";

configurable string appName = ?;

configurable types:AppInfo appInfo = {
    blockedIframeUrls: []
};

@display {
    label: "Pitstop",
    id: "pitstop"
}

service http:InterceptableService / on new http:Listener(9090) {
    
    public function createInterceptors() returns [authorization:JwtInterceptor, ResponseInterceptor] =>
        [new authorization:JwtInterceptor(), new ResponseInterceptor()];

    # Get application specific information.
    #
    # + return - App information
    resource function get app\-info() returns types:AppInfo|http:InternalServerError => appInfo;

    # Retrieve the App privileges of the logged in user.
    #
    # + ctx - Request object
    # + return - Internal Server Error or Employee Privileges object
    resource function get employee\-privileges(http:RequestContext ctx)
        returns int[]|http:InternalServerError {

        int[] privileges = [authorization:EMPLOYEE_PRIVILEGE];

        string[]|error userGroups = ctx.getWithType(authorization:REQUESTED_BY_USER_ROLES);
        if userGroups is error {
            log:printError(constants:GET_USER_ROLE_ERROR, userGroups);
            return <http:InternalServerError>{
                body: constants:GET_USER_ROLE_ERROR
            };
        }

        if authorization:hasPermission([authorization:authorizedRoles.adminRole], userGroups) {
            privileges.push(authorization:SALES_ADMIN_PRIVILEGE);
        }
        if authorization:hasPermission([authorization:authorizedRoles.analyticsViewerRole], userGroups) {
            privileges.push(authorization:ANALYTICS_VIEWER_PRIVILEGE);
        }
        return privileges;
    }

    # Retrieve basic information of a user from the local database.
    #
    # + userId - User ID
    # + return - User object or error
    resource function get users/[int userId](http:RequestContext ctx)
        returns types:User|http:NotFound|http:Forbidden|http:InternalServerError {

        string|error userEmail = ctx.getWithType(authorization:REQUESTED_BY_USER_EMAIL);
        if userEmail is error {
            log:printError(constants:GET_USER_ID_ERROR, userEmail);
            return <http:InternalServerError>{
                body: constants:GET_USER_ID_ERROR
            };
        }

        string[]|error userGroups = ctx.getWithType(authorization:REQUESTED_BY_USER_ROLES);
        if userGroups is error {
            log:printError(constants:GET_USER_ROLE_ERROR, userGroups);
            return <http:InternalServerError>{
                body: constants:GET_USER_ROLE_ERROR
            };
        }

        if !authorization:hasPermission([authorization:authorizedRoles.adminRole], userGroups) {
            log:printError(constants:UNAUTHORIZED_ACCESS_ERROR);
            return http:FORBIDDEN;
        }
        
        types:User|error? userResult = database:getUserById(userId);

        if userResult is () {
            string customError = "User not found";
            log:printError(customError);
            return <http:NotFound> {
                body: customError
            };
        }

        if userResult is error {
            string customError = "Error while fetching user details";
            log:printError(customError, userResult);
            return <http:InternalServerError> {
                body: customError
            };
        }

        return userResult;
    }

    # Retrieve basic information of a employee.
    #
    # + email - Employee work email
    # + return - Internal Server Error, NotFound, or CombinedEmployeeResponse object
    resource function get employees/[string email](http:RequestContext ctx) 
        returns entity:Employee|http:NotFound|http:Forbidden|http:InternalServerError {
        
        string|error userEmail = ctx.getWithType(authorization:REQUESTED_BY_USER_EMAIL);
        if userEmail is error {
            log:printError(constants:USER_INFO_HEADER_NOT_FOUND, userEmail);
            return <http:InternalServerError> { body: constants:USER_INFO_HEADER_NOT_FOUND };
        }

        string[]|error userGroups = ctx.getWithType(authorization:REQUESTED_BY_USER_ROLES);
        if userGroups is error {
            log:printError(constants:GET_USER_ROLE_ERROR, userGroups);
            return <http:InternalServerError> { body: constants:GET_USER_ROLE_ERROR };
        }

        if !authorization:hasPermission([authorization:authorizedRoles.adminRole], userGroups) {
            log:printError(constants:UNAUTHORIZED_ACCESS_ERROR);
            return http:FORBIDDEN;
        }

        entity:Employee|error? employee = entity:getEmployee(email);
        
        if employee is error {
            string customError = "Error while fetching employee details";
            log:printError(customError, employee);
            return <http:InternalServerError> { body: customError };
        }

        if employee is () {
            return <http:NotFound> { body: "Requested employee is not found" };
        }
        
        error? addResult = database:addUser(employee);
        if addResult is error {
            log:printError("Error occurred while syncing user to local database", addResult);
        }
        
        int|error? userIdResult = database:getUserIdByUserEmail(email);
        if userIdResult is int {
            employee.userId = userIdResult;
        } else if userIdResult is error {
            log:printError("Error occurred while fetching local application database mapping ID", userIdResult);
        }

        return employee;
    }

    # Search for employees by partial name or email for @mention autocomplete.
    #
    # + searchPayload - Search query payload
    # + return - Array of matching employees or error responses
    resource function post employees/search(types:EmployeeSearchPayload searchPayload)
        returns entity:Employee[]|http:BadRequest|http:InternalServerError {

        if searchPayload.searchQuery.length() < 2 {
            string customError = "Search query must be at least 2 characters long";
            return <http:BadRequest>{
                body: customError
            };
        }

        entity:Employee[]|error employees = entity:searchEmployees(searchPayload.searchQuery);
        if employees is error {
            string customError = "Error while searching for employees";
            log:printError(customError, employees);
            return <http:InternalServerError>{
                body: customError
            };
        }
        return employees;
    }

    # Get all routePaths from database.
    #
    # + routePath - Route path
    # + ctx - Request context
    # + return - Route path list or http status code
    resource function get routes(http:RequestContext ctx, string? routePath)
        returns types:RouteResponse[]|types:PageResponse|http:NotFound|http:InternalServerError {

        if routePath is string {
            string[]|error userGroups = ctx.getWithType(authorization:REQUESTED_BY_USER_ROLES);
            if userGroups is error {
                log:printError(constants:GET_USER_ROLE_ERROR, userGroups);
                return <http:InternalServerError>{
                    body: constants:GET_USER_ROLE_ERROR
                };
            }
            boolean isUser = !authorization:hasPermission([authorization:authorizedRoles.adminRole], userGroups);

            types:PageResponse|error? result = database:getPageDetails(routePath, isUser);

            if result is error {
                string customError = "Error while getting page details";
                log:printError(customError, result);
                return <http:InternalServerError>{
                    body: {
                        message: customError
                    }
                };
            }

            if result is () {
                return <http:NotFound>{
                    body: {
                        message: "Page not found"
                    }
                };
            }

            return result;
        }

        types:Route[]|error allRoutes = database:getAllRoutesFlat();

        if allRoutes is error {
            string customError = "Error while getting all routes";
            log:printError(customError, allRoutes);
            return <http:InternalServerError>{
                body: {
                    message: customError
                }
            };
        }

        return buildRouteTree(allRoutes);
    }

    # Add a new route path to the database.
    #
    # + requestPageData - Route path data
    # + return - Internal Server Error 
    resource function post routes(types:RoutePayload requestPageData, http:RequestContext ctx)
        returns http:Created|http:Forbidden|http:BadRequest|http:InternalServerError {

        string[]|error userGroups = ctx.getWithType(authorization:REQUESTED_BY_USER_ROLES);
        if userGroups is error {
            log:printError(constants:GET_USER_ROLE_ERROR, userGroups);
            return <http:InternalServerError>{
                body: constants:GET_USER_ROLE_ERROR
            };
        }
        if !authorization:hasPermission([authorization:authorizedRoles.adminRole], userGroups) {
            log:printError(constants:UNAUTHORIZED_ACCESS_ERROR);
            return http:FORBIDDEN;
        }

        string menuItem = requestPageData.label;
        requestPageData.label = replaceSpacesWithHyphens(requestPageData.label);

        error? result = database:addRoutePath({...requestPageData, menuItem});
        if result is database:InvalidRouteParentError|database:DuplicateRouteError {
            log:printWarn("Refused to create a page", result);
            return <http:BadRequest>{
                body: {
                    message: result.message()
                }
            };
        }
        if result is error {
            string customError = "Error while adding route path";
            log:printError(customError, result);
            return <http:InternalServerError>{
                body: {
                    message: customError
                }
            };
        }

        return http:CREATED;
    }

    # Endpoint to retrieve all flat routes for hierarchical 2-card filter controls.
    #
    # + ctx - Request context
    # + return - Array of Route records, 403 Forbidden, or 500 Internal Server Error
    resource function get analytics/routes(http:RequestContext ctx) 
        returns types:Route[]|http:Forbidden|http:InternalServerError {

        http:Forbidden|http:InternalServerError? authError = authorization:checkAnalyticsAccess(ctx);
        if authError is http:Forbidden|http:InternalServerError {
            return authError;
        }

        types:Route[]|error routes = database:getAllRoutesFlat();
        if routes is error {
            log:printError("Error fetching flat routes for analytics filter", routes);
            return <http:InternalServerError>{ body: "Error retrieving routes" };
        }
        return routes;
    }

    # Add a new content under a particular section or route.
    #
    # + ctx - Request context
    # + contentPayload - ContentPayload data (can contain either sectionId or routeId, but not both)
    # + return - Success or error responses
    resource function post contents(http:RequestContext ctx, types:ContentPayload contentPayload)
        returns http:Created|http:Conflict|http:Forbidden|http:BadRequest|http:TooManyRequests|http:InternalServerError {

        string|error userEmail = ctx.getWithType(authorization:REQUESTED_BY_USER_EMAIL);
        if userEmail is error {
            log:printError(constants:GET_USER_ID_ERROR, userEmail);
            return <http:InternalServerError>{
                body: constants:GET_USER_ID_ERROR
            };
        }
        string createdBy = userEmail;

        string[]|error userGroups = ctx.getWithType(authorization:REQUESTED_BY_USER_ROLES);
        if userGroups is error {
            log:printError(constants:GET_USER_ROLE_ERROR, userGroups);
            return <http:InternalServerError>{
                body: constants:GET_USER_ROLE_ERROR
            };
        }

        if !authorization:hasPermission([authorization:authorizedRoles.adminRole], userGroups) {
            log:printError(constants:UNAUTHORIZED_ACCESS_ERROR);
            return http:FORBIDDEN;
        }

        if contentPayload.sectionId is () && contentPayload.routeId is () {
            string customError = "Either section or route is required to create a content";
            log:printWarn(customError);
            return <http:BadRequest>{
                body: customError
            };
        }

        if contentPayload.sectionId is int && contentPayload.routeId is int {
            string customError = "Both section and route is not allowed to create a content";
            log:printWarn(customError);
            return <http:BadRequest>{
                body: customError
            };
        }

        if contentPayload.routeId is int {
            contentPayload.contentType = database:ROUTE_CONTENT_TYPE;
        }

        boolean|error? isContentExistsResult = database:checkContentExists(
                contentPayload.contentLink,
                contentPayload.contentType,
                contentPayload.sectionId,
                (),
                contentPayload.routeId
        );
        if isContentExistsResult is error {
            string customError = "Error while checking content existence";
            log:printError(customError, isContentExistsResult);
            return <http:InternalServerError>{
                body: customError
            };
        }

        if isContentExistsResult is boolean && isContentExistsResult {
            log:printError(constants:CONTENT_ALREADY_EXISTS_ERROR);
            return <http:Conflict>{
                body: constants:CONTENT_ALREADY_EXISTS_ERROR
            };
        }

        if smartsearch:isSmartSearchEnabled() && smartsearch:requiresTranscript(contentPayload.contentType, contentPayload.contentSubtype) {
            string? newTranscriptLink = contentPayload.transcriptLink;
            if newTranscriptLink is () || newTranscriptLink == "" {
                string customError = "A Google Doc link is required for this content type";
                log:printWarn(customError);
                return <http:BadRequest>{
                    body: customError
                };
            }
            if !smartsearch:isIndexableLink(newTranscriptLink) {
                string customError = "This link can't be indexed. Smart Search only reads Google Drive links.";
                log:printWarn(customError);
                return <http:BadRequest>{
                    body: customError
                };
            }
        }

        // A website's transcript link is optional, but when one is given it has to be a Google Drive or Docs link.
        if smartsearch:isSmartSearchEnabled()
                && smartsearch:allowsOptionalTranscript(contentPayload.contentType, contentPayload.contentSubtype) {
            string? optionalTranscript = contentPayload.transcriptLink;
            if optionalTranscript is string && optionalTranscript.trim() == "" {
                contentPayload.transcriptLink = ();
            } else if optionalTranscript is string && !smartsearch:isIndexableLink(optionalTranscript) {
                string customError = "This link can't be indexed. Smart Search only reads Google Drive links.";
                log:printWarn(customError);
                return <http:BadRequest>{
                    body: customError
                };
            }
        }

        // Content is additionally indexed for Smart Search, from its own link or its transcript link
        string? indexLink = smartsearch:indexingLinkFor(contentPayload.contentType, contentPayload.contentSubtype,
                contentPayload.contentLink, contentPayload.transcriptLink);
        if smartsearch:isSmartSearchEnabled() && indexLink is string
                && smartsearch:isContentLinkIndexable(contentPayload.contentType, contentPayload.contentSubtype,
                        contentPayload.transcriptLink, indexLink) {
            if !smartsearch:isIngestAllowed(ctx) {
                return <http:TooManyRequests>{
                    body: constants:SMART_SEARCH_INGEST_LIMIT
                };
            }
            int|error newContentId = database:addContentAndReturnId(contentPayload, createdBy,
                    smartsearch:isSmartSearchEnabled());
            if newContentId is error {
                string customError = "Error while adding a content";
                log:printError(customError, newContentId);
                return <http:InternalServerError>{
                    body: customError
                };
            }

            // Fire-and-forget - content creation never waits on indexing.
            _ = start smartsearch:indexContentForSmartSearch(newContentId, indexLink, contentPayload.description,
                    smartsearch:displayLinkFor(contentPayload.contentType, contentPayload.contentSubtype,
                            contentPayload.contentLink, contentPayload.transcriptLink), createdBy, false,
                                    smartsearch:userJwtOf(ctx),
                    confirmOutcome = true);
            return http:CREATED;
        }

        if smartsearch:isSmartSearchEnabled() && indexLink is string && indexLink != "" {
            // There's a link, but it isn't something Smart Search can read - record why, so the admin can fix it
            int|error newContentId = database:addContentAndReturnId(contentPayload, createdBy,
                    smartsearch:isSmartSearchEnabled());
            if newContentId is error {
                string customError = "Error while adding a content";
                log:printError(customError, newContentId);
                return <http:InternalServerError>{
                    body: customError
                };
            }
            smartsearch:recordUnindexableLink(newContentId, contentPayload.contentType, contentPayload.contentSubtype,
                    contentPayload.transcriptLink,
                    indexLink);
            return http:CREATED;
        }

        error? result = database:addContent(contentPayload, createdBy, smartsearch:isSmartSearchEnabled());
        if result is error {
            string customError = "Error while adding a content";
            log:printError(customError, result);
            return <http:InternalServerError>{
                body: customError
            };
        }

        return http:CREATED;
    }

    # Add a new comment for a content.
    #
    # + commentPayload - Comment data
    # + return - Success or error responses
    resource function post comments(types:CommentPayload commentPayload, http:RequestContext ctx)
        returns http:Created|http:BadRequest|http:NotFound|http:InternalServerError {

        string|error userEmail = ctx.getWithType(authorization:REQUESTED_BY_USER_EMAIL);
        if userEmail is error {
            log:printError(constants:USER_INFO_HEADER_NOT_FOUND, userEmail);
            return <http:InternalServerError>{
                body: constants:USER_INFO_HEADER_NOT_FOUND
            };
        }

        // OPTIMIZATION: Extracting pre-decoded user profile claims from the context.
        // Replaces the legacy, blocking external GraphQL HR service call (entity:)
        authorization:UserProfile|error userProfile = ctx.getWithType(authorization:REQUESTED_BY_USER_PROFILE);
        if userProfile is error {
            log:printError(constants:GET_USER_PROFILE_ERROR, userProfile);
            return <http:InternalServerError> { 
                body: constants:USER_PROFILE_READ_ERROR
            };
        }

        entity:Employee employeeInfo = {
            workEmail: userEmail,
            firstName: userProfile.firstName,
            lastName: userProfile.lastName,
            department: userProfile.department,
            team: userProfile.team,
            subTeam: userProfile.subTeam,
            employeeThumbnail: userProfile.employeeThumbnail
        };
        
        
        error? user = database:addUser(employeeInfo);
        if user is error {
            string customError = "Error while adding user";
            log:printError(customError, user);
            return <http:InternalServerError>{
                body: customError
            };
        }
        int|error? userId = database:getUserIdByUserEmail(userEmail);
        if userId == () {
            string customError = "User ID not found";
            log:printError(customError);
            return <http:NotFound>{
                body: customError
            };
        }
        if userId is error {
            string customError = "Error occurred while fetching user ID";
            log:printError(customError, userId);
            return <http:InternalServerError>{
                body: customError
            };
        }

        string[] validatedMentions = [];
        string[]? mentionedEmailsList = commentPayload.mentionedEmails;
        if mentionedEmailsList is string[] && mentionedEmailsList.length() > 0 {
            foreach string email in mentionedEmailsList {
                boolean|error exists = validateMentionedEmailExists(email);
                if exists is error {
                    string customError = "Error occurred while validating mentioned emails";
                    return <http:InternalServerError>{
                        body: {
                            message: customError
                        }
                    };
                }
                if !exists {
                    log:printWarn("Mentioned employee not found", email = email);
                }

                validatedMentions.push(email);
            }
        }

        error? comment = database:addComment({contentId: commentPayload.contentId, userId, 
            comment: commentPayload.comment});
        if comment is error {
            string customError = "Error while adding comment";
            log:printError(customError, comment);
            return <http:InternalServerError>{
                body: customError
            };
        }

        types:ContentResponseById|error? contentResponse = database:getContentDetailById(commentPayload.contentId);
        if contentResponse is error {
            string customError = "Error while fetching content";
            log:printError(customError, contentResponse);
            return <http:InternalServerError>{
                body: customError
            };
        }
        if contentResponse is () {
            string notFoundError = "Content not found";
            log:printError(notFoundError);
            return <http:NotFound>{
                body: {
                    message: notFoundError
                }
            };
        }
        
        // Send email notification to the configured email address with the content title about the new comment activity.
        string emailSubject = string `${appName}: ${contentResponse.description} Comment Activity`;

        string renderedTemplate = renderAppName(email:commentNotificationTemplate, appName);

        string|error content = email:bindKeyValues(renderedTemplate,
                {
                    "EMAIL_BODY": string `A new comment has been <b>added</b> to a content on the ${appName} application.`,
                    "COMMENT": commentPayload.comment,
                    "USER_EMAIL": userEmail,
                    "CONTENT_NAME": contentResponse.description,
                    "SHAREABLE_LINK": contentLink(frontendBaseUrl, oneAppBaseUrl, contentResponse.routePath, contentResponse.sectionId, commentPayload.contentId)
                }
        );

        if content is error {
            string customError = "Error with email template!";
            log:printError(customError, content);
            return <http:InternalServerError>{
                body: {
                    "message": content.message()
                }
            };
        }

        error? emailResponse = email:sendEmail(
                {
                    to: email:emailServiceConfig.to,
                    'from: email:emailServiceConfig.'from,
                    subject: emailSubject,
                    template: content
                });
        if emailResponse is error {
            log:printError("Error occurred while sending the email!", emailResponse);
        }

        foreach string mentionedEmail in validatedMentions {
            string mentionEmailSubject = string `${appName}: ${contentResponse.description} Comment Activity`;
            string mentionRenderedTemplate = renderAppName(email:mentionNotificationTemplate, appName);
            string|error mentionContent = email:bindKeyValues(mentionRenderedTemplate,
                    {
                        "COMMENTER_NAME": string `${employeeInfo.firstName} ${employeeInfo.lastName}`,
                        "CONTENT_NAME": contentResponse.description,
                        "COMMENT": commentPayload.comment,
                        "SHAREABLE_LINK": contentLink(frontendBaseUrl, oneAppBaseUrl, contentResponse.routePath, contentResponse.sectionId, commentPayload.contentId)
                    }
            );

            if mentionContent is error {
                log:printError("Error occurred while processing comment mention email template!", mentionContent);
                continue;
            }

            error? response = email:sendEmail(
                    {
                        to: [mentionedEmail],
                        'from: email:emailServiceConfig.'from,
                        subject: mentionEmailSubject,
                        template: mentionContent
                    });
            if response is error {
                log:printError("Error occurred while sending mention email!", response);
            }
        }

        return http:CREATED;
    }

    # Get comments for a particular content.
    #
    # + contentId - Content ID
    # + return - Success or error responses
    resource function get comments(int contentId) returns types:CommentResponse[]|http:InternalServerError {
        types:CommentResponse[]|error comments = database:getCommentsByContentId(contentId);
        if comments is error {
            string customError = "Error while fetching comments for content";
            log:printError(customError, comments);
            return <http:InternalServerError>{
                body: {
                    message: customError
                }
            };
        }
        return comments;
    }

    # Log a user activity event.
    #
    # + ctx - Request context
    # + eventPayload - Analytics event payload details
    # + return - Success or error responses
    resource function post analytics/events(http:RequestContext ctx, types:AnalyticsEvent eventPayload)
        returns http:Created|http:BadRequest|http:Forbidden|http:InternalServerError {

        string|error userEmail = ctx.getWithType(authorization:REQUESTED_BY_USER_EMAIL);
        if userEmail is error {
            log:printError(constants:USER_INFO_HEADER_NOT_FOUND, userEmail);
            return <http:InternalServerError> { body: constants:USER_INFO_HEADER_NOT_FOUND };
        }

        eventPayload.userEmail = userEmail.trim().toLowerAscii();

        // Validate that user email is not empty before processing
        if eventPayload.userEmail == "" {
            string customError = "Authenticated user email cannot be empty";
            log:printError(customError);
            return <http:BadRequest> { body: customError };
        }

        // Refuse unknown event types, impossible time spent values and oversized details
        string? invalidReason = validateAnalyticsEvent(eventPayload);
        if invalidReason is string {
            log:printWarn(string `Refused an analytics event from ${eventPayload.userEmail}: ${invalidReason}`);
            return <http:BadRequest> { body: invalidReason };
        }

        // Retrieve user profile details from request context
        authorization:UserProfile|error userProfile = ctx.getWithType(authorization:REQUESTED_BY_USER_PROFILE);
        if userProfile is error {
            log:printError(constants:GET_USER_PROFILE_ERROR, userProfile);
            return <http:InternalServerError> { body: constants:USER_PROFILE_READ_ERROR };
        }

        // Identity fields always come from the login token, never from what the browser sent
        eventPayload.userName = truncateText(
            string `${userProfile.firstName} ${userProfile.lastName}`.trim(), MAX_ANALYTICS_USER_NAME_LENGTH);
        eventPayload.department = truncateText(userProfile.department, MAX_ANALYTICS_DEPARTMENT_LENGTH);
        eventPayload.region = truncateText(userProfile.team, MAX_ANALYTICS_REGION_LENGTH);

        // Safely extract metadata object or initialize a new map
        map<json> meta = {};
        if eventPayload.metadata is map<json> {
            meta = <map<json>>eventPayload.metadata;
        }

        // Validate admin and analytics viewer roles via JWT context and explicitly overwrite both flags
        string[]|error userRoles = ctx.getWithType(authorization:REQUESTED_BY_USER_ROLES);
        boolean isAdminUser = userRoles is string[] && authorization:hasPermission([authorization:authorizedRoles.adminRole], userRoles);
        boolean isAnalyticsViewerUser = userRoles is string[] &&
            authorization:hasPermission([authorization:authorizedRoles.analyticsViewerRole], userRoles);

        meta["isAdmin"] = isAdminUser;
        meta["isAnalyticsViewer"] = isAnalyticsViewerUser;
        eventPayload.metadata = meta;
        error? result = database:logUserActivity(eventPayload);
        if result is error {
            string customError = "Error while logging user activity";
            log:printError(customError, result);
            return <http:InternalServerError> { body: customError };
        }

        return http:CREATED;
    }

    # Get comprehensive platform analytics summary for overall dashboard view.
    #
    # + ctx - Request context
    # + startDate - Optional start date filter (YYYY-MM-DD)
    # + endDate - Optional end date filter (YYYY-MM-DD)
    # + region - Optional region/team filter
    # + team - Optional team (department) filter, e.g. SALES
    # + userEmail - Optional individual user email filter
    # + pageRoute - Optional parent or sub-page route filter (e.g. /channel-sales)
    # + sortBy - Optional sorting metric for top content ("totalViews" or "uniqueViews")
    # + timezoneOffsetMinutes - Optional timezone offset in minutes from UTC
    # + return - Comprehensive Analytics Summary record or 500 Internal Server Error
    resource function get analytics/summary(
        http:RequestContext ctx, 
        string? startDate, 
        string? endDate, 
        string? region, 
        string? team,
        string? userEmail, 
        string? pageRoute,
        string? sortBy,
        int? timezoneOffsetMinutes
    ) returns types:ComprehensiveAnalyticsSummary|http:Forbidden|http:InternalServerError {

        http:Forbidden|http:InternalServerError? authError = authorization:checkAnalyticsAccess(ctx);
        if authError is http:Forbidden|http:InternalServerError {
            return authError;
        }

        types:AnalyticsFilter filter = {
            startDate: startDate,
            endDate: endDate,
            region: region,
            team: team,
            userEmail: userEmail,
            pageRoute: pageRoute,
            sortBy: sortBy,
            timezoneOffsetMinutes: timezoneOffsetMinutes
        };

        types:ComprehensiveAnalyticsSummary|error summary = database:getComprehensiveAnalytics(filter);
        if summary is error {
            log:printError("Error fetching analytics summary", summary);
            return <http:InternalServerError>{ body: "Error retrieving analytics summary data" };
        }

        return summary;
    }

    # Headline analytics totals only: views, unique visitors, time spent, actions and actions per visit.
    #
    # + ctx - Request context
    # + startDate - Optional start date filter (YYYY-MM-DD)
    # + endDate - Optional end date filter (YYYY-MM-DD)
    # + region - Optional region/team filter
    # + team - Optional team (department) filter, e.g. SALES
    # + userEmail - Optional individual user email filter
    # + pageRoute - Optional parent or sub-page route filter (e.g. /channel-sales)
    # + timezoneOffsetMinutes - Optional timezone offset in minutes from UTC
    # + return - AnalyticsTotals record, 403 Forbidden, or 500 Internal Server Error
    resource function get analytics/summary/totals(
        http:RequestContext ctx,
        string? startDate,
        string? endDate,
        string? region,
        string? team,
        string? userEmail,
        string? pageRoute,
        int? timezoneOffsetMinutes
    ) returns types:AnalyticsTotals|http:Forbidden|http:InternalServerError {

        http:Forbidden|http:InternalServerError? authError = authorization:checkAnalyticsAccess(ctx);
        if authError is http:Forbidden|http:InternalServerError {
            return authError;
        }

        types:AnalyticsFilter filter = {
            startDate: startDate,
            endDate: endDate,
            region: region,
            team: team,
            userEmail: userEmail,
            pageRoute: pageRoute,
            timezoneOffsetMinutes: timezoneOffsetMinutes
        };

        types:AnalyticsTotals|error totals = database:getAnalyticsTotals(filter);
        if totals is error {
            log:printError("Error fetching analytics totals", totals);
            return <http:InternalServerError>{ body: "Error retrieving analytics totals" };
        }

        return totals;
    }

    # Section Filter Resource: Daily Analytics Trends
    #
    # + ctx - Request context
    # + startDate - Optional start date filter
    # + endDate - Optional end date filter
    # + region - Optional region filter
    # + team - Optional team (department) filter, e.g. SALES
    # + userEmail - Optional user email filter
    # + pageRoute - Optional page route filter
    # + timezoneOffsetMinutes - Optional timezone offset in minutes from UTC
    # + return - Array of DailyTrendMetric records or 500 Internal Server Error
    resource function get analytics/summary/trends(
        http:RequestContext ctx, 
        string? startDate, 
        string? endDate, 
        string? region, 
        string? team,
        string? userEmail,
        string? pageRoute,
        int? timezoneOffsetMinutes
    ) returns types:DailyTrendMetric[]|http:Forbidden|http:InternalServerError {

        http:Forbidden|http:InternalServerError? authError = authorization:checkAnalyticsAccess(ctx);
        if authError is http:Forbidden|http:InternalServerError {
            return authError;
        }

        types:AnalyticsFilter filter = { 
            startDate: startDate, 
            endDate: endDate, 
            region: region, 
            team: team,
            userEmail: userEmail,
            pageRoute: pageRoute,
            timezoneOffsetMinutes: timezoneOffsetMinutes
        };
        types:DailyTrendMetric[]|error data = database:getDailyTrendMetrics(filter);
        if data is error {
            log:printError("Error retrieving daily trend metrics", data);
            return <http:InternalServerError>{ body: "Error retrieving daily trend metrics" };
        }
        return data;
    }

    # Section Filter Resource: Top Content Performance
    #
    # + ctx - Request context
    # + startDate - Optional start date filter
    # + endDate - Optional end date filter
    # + region - Optional region filter
    # + team - Optional team (department) filter, e.g. SALES
    # + userEmail - Optional user email filter
    # + pageRoute - Optional page route filter
    # + sortBy - Optional sorting metric ("totalViews" or "uniqueViews")
    # + contentId - Optional single content: only its numbers are returned
    # + timezoneOffsetMinutes - Optional timezone offset in minutes from UTC
    # + return - Array of ContentPerformanceMetric records, 403 Forbidden, or 500 Internal Server Error
    resource function get analytics/summary/top\-content(
        http:RequestContext ctx, 
        string? startDate, 
        string? endDate, 
        string? region, 
        string? team,
        string? userEmail, 
        string? pageRoute,
        string? sortBy,
        int? contentId,
        int? timezoneOffsetMinutes
    ) returns types:ContentPerformanceMetric[]|http:Forbidden|http:InternalServerError {

        http:Forbidden|http:InternalServerError? authError = authorization:checkAnalyticsAccess(ctx);
        if authError is http:Forbidden|http:InternalServerError {
            return authError;
        }

        types:AnalyticsFilter filter = { 
            startDate: startDate, 
            endDate: endDate, 
            region: region, 
            team: team,
            userEmail: userEmail,
            pageRoute: pageRoute,
            sortBy: sortBy,
            contentId: contentId,
            timezoneOffsetMinutes: timezoneOffsetMinutes
        };

        types:ContentPerformanceMetric[]|error data = database:getTopContentMetrics(filter);
        if data is error {
            log:printError("Error retrieving top content metrics", data);
            return <http:InternalServerError>{ body: "Error retrieving top content metrics" };
        }

        return data;
    }

    # Section Filter Resource: User Activity Leaderboard
    #
    # + ctx - Request context
    # + startDate - Optional start date filter
    # + endDate - Optional end date filter
    # + region - Optional region filter
    # + team - Optional team (department) filter, e.g. SALES
    # + userEmail - Optional user email filter
    # + pageRoute - Optional page route filter
    # + sortBy - Optional sorting metric ("actions", "visits", or "avgTimeSpentSeconds")
    # + timezoneOffsetMinutes - Optional timezone offset in minutes from UTC
    # + return - Array of UserLeaderboardEntry records or 500 Internal Server Error
    resource function get analytics/summary/leaderboard(
        http:RequestContext ctx, 
        string? startDate, 
        string? endDate, 
        string? region, 
        string? team,
        string? userEmail,
        string? pageRoute,
        string? sortBy,
        int? timezoneOffsetMinutes
    ) returns types:UserLeaderboardEntry[]|http:Forbidden|http:InternalServerError {

        http:Forbidden|http:InternalServerError? authError = authorization:checkAnalyticsAccess(ctx);
        if authError is http:Forbidden|http:InternalServerError {
            return authError;
        }

        types:AnalyticsFilter filter = { 
            startDate: startDate, 
            endDate: endDate, 
            region: region, 
            team: team,
            userEmail: userEmail,
            pageRoute: pageRoute,
            sortBy: sortBy,
            timezoneOffsetMinutes: timezoneOffsetMinutes
        };
        types:UserLeaderboardEntry[]|error data = database:getUserLeaderboardMetrics(filter);
        if data is error {
            return <http:InternalServerError>{ body: "Error retrieving leaderboard metrics" };
        }
        return data;
    }

    # Section Filter Resource: Regional Time Spent
    #
    # + ctx - Request context
    # + startDate - Optional start date filter
    # + endDate - Optional end date filter
    # + region - Optional region filter
    # + team - Optional team (department) filter, e.g. SALES
    # + userEmail - Optional user email filter
    # + pageRoute - Optional page route filter
    # + sortBy - Optional sorting metric ("totalVisits", "uniqueVisits", "actions", or "avgTimeSpentSeconds")
    # + timezoneOffsetMinutes - Optional timezone offset in minutes from UTC
    # + return - Array of RegionalTimeMetric records or 500 Internal Server Error
    resource function get analytics/summary/regional\-time(
        http:RequestContext ctx, 
        string? startDate, 
        string? endDate, 
        string? region, 
        string? team,
        string? userEmail,
        string? pageRoute,
        string? sortBy,
        int? timezoneOffsetMinutes
    ) returns types:RegionalTimeMetric[]|http:Forbidden|http:InternalServerError {

        http:Forbidden|http:InternalServerError? authError = authorization:checkAnalyticsAccess(ctx);
        if authError is http:Forbidden|http:InternalServerError {
            return authError;
        }

        types:AnalyticsFilter filter = { 
            startDate: startDate, 
            endDate: endDate, 
            region: region, 
            team: team,
            userEmail: userEmail,
            pageRoute: pageRoute,
            sortBy: sortBy,
            timezoneOffsetMinutes: timezoneOffsetMinutes
        };
        types:RegionalTimeMetric[]|error data = database:getRegionalTimeMetrics(filter);
        if data is error {
            return <http:InternalServerError>{ body: "Error retrieving regional time metrics" };
        }
        return data;
    }

    # Section Filter Resource: Peak Activity Windows
    #
    # + ctx - Request context
    # + startDate - Optional start date filter
    # + endDate - Optional end date filter
    # + region - Optional region filter
    # + team - Optional team (department) filter, e.g. SALES
    # + userEmail - Optional user email filter
    # + pageRoute - Optional page route filter
    # + timezoneOffsetMinutes - Optional timezone offset in minutes from UTC
    # + return - Array of TrafficPeakMetric records or 500 Internal Server Error
    resource function get analytics/summary/peak\-activity(
        http:RequestContext ctx, 
        string? startDate, 
        string? endDate, 
        string? region, 
        string? team,
        string? userEmail,
        string? pageRoute,
        int? timezoneOffsetMinutes
    ) returns types:TrafficPeakMetric[]|http:Forbidden|http:InternalServerError {

        http:Forbidden|http:InternalServerError? authError = authorization:checkAnalyticsAccess(ctx);
        if authError is http:Forbidden|http:InternalServerError {
            return authError;
        }

        types:AnalyticsFilter filter = { 
            startDate: startDate, 
            endDate: endDate, 
            region: region, 
            team: team,
            userEmail: userEmail,
            pageRoute: pageRoute,
            timezoneOffsetMinutes: timezoneOffsetMinutes
        };
        types:TrafficPeakMetric[]|error data = database:getPeakActivityMetrics(filter);
        if data is error {
            return <http:InternalServerError>{ body: "Error retrieving peak activity metrics" };
        }
        return data;
    }

    # Section Filter Resource: Activity Heat Map (content views in every hour of every weekday)
    #
    # + ctx - Request context
    # + startDate - Optional start date filter
    # + endDate - Optional end date filter
    # + region - Optional region filter
    # + team - Optional team (department) filter, e.g. SALES
    # + userEmail - Optional user email filter
    # + pageRoute - Optional page route filter
    # + timezoneOffsetMinutes - Optional timezone offset in minutes from UTC
    # + return - Array of ActivityHeatmapCell records or 500 Internal Server Error
    resource function get analytics/summary/activity\-heatmap(
        http:RequestContext ctx,
        string? startDate,
        string? endDate,
        string? region,
        string? team,
        string? userEmail,
        string? pageRoute,
        int? timezoneOffsetMinutes
    ) returns types:ActivityHeatmapCell[]|http:Forbidden|http:InternalServerError {

        http:Forbidden|http:InternalServerError? authError = authorization:checkAnalyticsAccess(ctx);
        if authError is http:Forbidden|http:InternalServerError {
            return authError;
        }

        types:AnalyticsFilter filter = {
            startDate: startDate,
            endDate: endDate,
            region: region,
            team: team,
            userEmail: userEmail,
            pageRoute: pageRoute,
            timezoneOffsetMinutes: timezoneOffsetMinutes
        };
        types:ActivityHeatmapCell[]|error data = database:getActivityHeatmapMetrics(filter);
        if data is error {
            log:printError("Error retrieving activity heat map", data);
            return <http:InternalServerError>{ body: "Error retrieving activity heat map" };
        }
        return data;
    }

    # Section Filter Resource: Top Search Terms
    #
    # + ctx - Request context
    # + startDate - Optional start date filter
    # + endDate - Optional end date filter
    # + region - Optional region filter
    # + team - Optional team (department) filter, e.g. SALES
    # + userEmail - Optional user email filter
    # + pageRoute - Optional page route filter
    # + timezoneOffsetMinutes - Optional timezone offset in minutes from UTC
    # + return - Array of SearchMetric records or 500 Internal Server Error
    resource function get analytics/summary/top\-searches(
        http:RequestContext ctx, 
        string? startDate, 
        string? endDate, 
        string? region, 
        string? team,
        string? userEmail,
        string? pageRoute,
        int? timezoneOffsetMinutes
    ) returns types:SearchMetric[]|http:Forbidden|http:InternalServerError {

        http:Forbidden|http:InternalServerError? authError = authorization:checkAnalyticsAccess(ctx);
        if authError is http:Forbidden|http:InternalServerError {
            return authError;
        }

        types:AnalyticsFilter filter = { 
            startDate: startDate, 
            endDate: endDate, 
            region: region, 
            team: team,
            userEmail: userEmail,
            pageRoute: pageRoute,
            timezoneOffsetMinutes: timezoneOffsetMinutes
        };
        types:SearchMetric[]|error data = database:getTopSearchesMetrics(filter);
        if data is error {
            return <http:InternalServerError>{ body: "Error retrieving search metrics" };
        }
        return data;
    }

    # Retrieve all tags from the database.
    #
    # + return - Tags or error responses
    resource function get tags() returns types:TagResponse[]|http:InternalServerError {
        types:TagResponse[]|error tagResponse = database:getAllTags();
        if tagResponse is error {
            string customError = "Error while fetching tag details";
            log:printError(customError, tagResponse);
            return <http:InternalServerError>{
                body: customError
            };
        }
        return tagResponse;
    }

    # Get sections under a given route ID.
    #
    # + routePath - Route path to get contents
    # + limit - Number of sections to retrieve
    # + offset - Number of sections to offset
    # + return - Sections or error responses
    resource function get routes/sections(int 'limit, int offset, string? routePath, http:RequestContext ctx)
        returns types:SectionResponse[]|http:InternalServerError {

        string|error userEmail = ctx.getWithType(authorization:REQUESTED_BY_USER_EMAIL);
        if userEmail is error {
            log:printError(constants:GET_USER_ID_ERROR, userEmail);
            return <http:InternalServerError>{
                body: {message: constants:GET_USER_ID_ERROR}
            };
        }

        string[]|error userGroups = ctx.getWithType(authorization:REQUESTED_BY_USER_ROLES);
        if userGroups is error {
            log:printError(constants:GET_USER_ROLE_ERROR, userGroups);
            return <http:InternalServerError>{
                body: {message: constants:GET_USER_ROLE_ERROR}
            };
        }
        boolean isUser = !authorization:hasPermission([authorization:authorizedRoles.adminRole], userGroups);

        types:Section[]|error dbSections = database:getSectionByRoutePath('limit, offset, routePath, userEmail, isUser);
        if dbSections is error {
            log:printError("Error while fetching sections for route path.", dbSections);
            return <http:InternalServerError>{
                body: {message: "Error while fetching sections."}
            };
        }

        types:Section[] sections = dbSections.clone();

        if routePath == "/" || routePath == "/home" {
            types:Section[] specialSectionsInOrder = [];

            //  Recent contents section first
            specialSectionsInOrder.push({
                sectionId: RECENT_CONTENT_SECTION_ID,
                title: RECENT_CONTENTS_TITLE,
                description: "",
                sectionType: RECENT_CONTENT_SECTION_TYPE,
                imageUrl: (),
                redirectUrl: (),
                sectionOrder: RECENT_CONTENT_ORDER,
                customSectionTheme: (),
                tags: ()
            });

            if userEmail is string {
                analytics:VisitSummary|error hasSuggested = analytics:processRecentActivityForUser(userEmail, isUser);
                boolean hasSuggestedContent = hasSuggested is analytics:VisitSummary;

                boolean|error hasSuggestedFromPinned = database:hasSuggestedContentFromPinnedContents(
                userEmail, suggestedContentsLimit, suggestedContentsThreshold, isUser);

                if hasSuggested is error {
                    log:printError("Error processing recent activity for suggested content.", hasSuggested);
                }
                if hasSuggestedFromPinned is error {
                    string customError = "Error checking suggested content from pinned contents.";
                    log:printError(customError, hasSuggestedFromPinned);
                    return <http:InternalServerError>{
                        body: {message: customError}
                    };
                }

                //Suggested For You section secondly
                if hasSuggestedContent || hasSuggestedFromPinned {
                    specialSectionsInOrder.push({
                        sectionId: SUGGESTED_CONTENT_SECTION_ID,
                        title: SUGGESTED_FOR_YOU_TITLE,
                        description: "",
                        sectionType: SUGGESTED_CONTENT_SECTION_TYPE,
                        imageUrl: (),
                        redirectUrl: (),
                        sectionOrder: SUGGESTED_CONTENT_ORDER,
                        customSectionTheme: (),
                        tags: ()
                    });
                }

                boolean|error hasPinned = database:hasPinnedContent(userEmail, isUser);
                if hasPinned is error {
                    log:printError("Error checking pinned content.", hasPinned);
                } else if hasPinned == true {
                    specialSectionsInOrder.push({
                        sectionId: PINNED_CONTENT_SECTION_ID,
                        title: MY_BOARD_TITLE,
                        description: "",
                        sectionType: PINNED_CONTENT_SECTION_TYPE,
                        imageUrl: (),
                        redirectUrl: (),
                        sectionOrder: PINNED_CONTENT_ORDER,
                        customSectionTheme: (),
                        tags: ()
                    });
                }
            }
            sections = [...specialSectionsInOrder, ...sections];
        }

        types:SectionResponse[] sectionResponseData = from var section in sections
            select {...section, contentData: []};

        return sectionResponseData;
    }

    # Get contents with optional filtering by section ID or route ID.
    #
    # + ctx - Request context
    # + sectionId - Section ID to get contents
    # + routeId - Route ID
    # + limit - Number of contents to retrieve
    # + offset - Number of contents to offset
    # + return - Contents or error responses
    resource function get contents(http:RequestContext ctx, int? sectionId = (), int? routeId = (), 
        int 'limit = DEFAULT_CONTENTS_LIMIT, int 'offset = DEFAULT_CONTENTS_OFFSET)
        returns types:ContentResponse[]|http:NotFound|http:Forbidden|http:BadRequest|http:InternalServerError {

        string[]|error userGroups = ctx.getWithType(authorization:REQUESTED_BY_USER_ROLES);
        if userGroups is error {
            log:printError(constants:GET_USER_ROLE_ERROR, userGroups);
            return <http:InternalServerError>{
                body: constants:GET_USER_ROLE_ERROR
            };
        }

        boolean isUser = !authorization:hasPermission([authorization:authorizedRoles.adminRole], userGroups);

        string|error userEmail = ctx.getWithType(authorization:REQUESTED_BY_USER_EMAIL);
        if userEmail is error {
            log:printError(constants:GET_USER_ID_ERROR, userEmail);
            return <http:InternalServerError>{
                body: {message: constants:GET_USER_ID_ERROR}
            };
        }

        if sectionId is () && routeId is () {
            string customError = "Either section or route is required to create a content";
            log:printWarn(customError);
            return <http:BadRequest>{
                body: customError
            };
        }

        if sectionId is int && routeId is int {
            string customError = "Both section and route is not allowed to create a content";
            log:printWarn(customError);
            return <http:BadRequest>{
                body: customError
            };
        }

        types:ContentResponse[]|error contents = [];

        if sectionId is int {
            if sectionId == RECENT_CONTENT_SECTION_ID {
                contents = database:getRecentContents(userEmail, recentContentsLimit, 0, isUser);
            } else if sectionId == PINNED_CONTENT_SECTION_ID {
                contents = database:getPinnedContents(userEmail, 'limit, 'offset, isUser);
            } else if sectionId == SUGGESTED_CONTENT_SECTION_ID {
                analytics:VisitSummary|error visitSummary = analytics:processRecentActivityForUser(userEmail, isUser);
                if visitSummary is error {
                    log:printWarn("Analytics unavailable. Using fallback suggestions", userEmail = userEmail);
                    contents = database:getSuggestionsFromPinnedContents(userEmail, suggestedContentsLimit, 0, isUser);
                } else {
                    log:printDebug("Analytics data loaded for suggested section", userEmail = userEmail);
                    contents = database:getSuggestionsFromRecentActivity(userEmail, visitSummary.searchedKeywords,
                        visitSummary.viewedContentNames, suggestedContentsLimit, 0, isUser);
                }
            } else {
                boolean|error? exists = database:checkSectionExists((), (), sectionId);
                if exists is error {
                    string customError = "Error while checking section existence.";
                    log:printError(customError, exists);
                    return <http:InternalServerError>{
                        body: {message: customError}
                    };
                }
                if exists is boolean && !exists {
                    return <http:NotFound>{
                        body: {message: "Section not found."}
                    };
                }
                contents = database:getContents(isUser, 'limit, 'offset, sectionId, (), userEmail);
            }
        } else if routeId is int {
            contents = database:getContents(isUser, 'limit, 'offset, (), routeId, userEmail);
        }

        if contents is error {
            string customError = sectionId is int ? 
                "Error while fetching contents for section ID: " + sectionId.toString() :
                "Error while fetching contents for route ID: " + (routeId is int ? routeId.toString() : "unknown");
            log:printError(customError, contents);
            return <http:InternalServerError>{
                body: {message: customError}
            };
        }

        return contents;
    }

    # Get pinned content for the current user.
    #
    # + limit - Number of contents to retrieve
    # + offset - Number of contents to offset
    # + return - Pinned contents or error responses
    resource function get contents/pinned(int 'limit, int 'offset, http:RequestContext ctx)
        returns types:ContentResponse[]|http:BadRequest|http:InternalServerError {

        string|error userEmail = ctx.getWithType(authorization:REQUESTED_BY_USER_EMAIL);
        if userEmail is error {
            log:printError(constants:GET_USER_ID_ERROR, userEmail);
            return <http:InternalServerError>{
                body: {message: constants:GET_USER_ID_ERROR}
            };
        }

        string[]|error userGroups = ctx.getWithType(authorization:REQUESTED_BY_USER_ROLES);
        if userGroups is error {
            log:printError(constants:GET_USER_ROLE_ERROR, userGroups);
            return <http:InternalServerError>{
                body: {message: constants:GET_USER_ROLE_ERROR}
            };
        }
        boolean isUser = !authorization:hasPermission([authorization:authorizedRoles.adminRole], userGroups);

        types:ContentResponse[]|error contentResponse =
        database:getPinnedContents(userEmail, 'limit, 'offset, isUser);

        if contentResponse is error {
            string customError = "Error while fetching pinned contents.";
            log:printError(customError, contentResponse);
            return <http:InternalServerError>{
                body: {message: customError}
            };
        }

        return contentResponse;
    }

    # Delete a content.
    #
    # + contentId - Content ID
    # + return - Success or error responses
    resource function delete contents/[int contentId](http:RequestContext ctx)
        returns http:Ok|http:Forbidden|http:NotFound|http:InternalServerError {

        string[]|error userGroups = ctx.getWithType(authorization:REQUESTED_BY_USER_ROLES);
        if userGroups is error {
            log:printError(constants:GET_USER_ROLE_ERROR, userGroups);
            return <http:InternalServerError>{
                body: {message: constants:GET_USER_ROLE_ERROR}
            };
        }

        if !authorization:hasPermission([authorization:authorizedRoles.adminRole], userGroups) {
            log:printError(constants:UNAUTHORIZED_ACCESS_ERROR);
            return <http:Forbidden>{
                body: {message: constants:UNAUTHORIZED_ACCESS_ERROR}
            };
        }

        int|error? result = database:deleteContentById(contentId);
        if result is error || result == () {
            string customError = "Error while deleting content!";
            log:printError(customError, result);
            return <http:InternalServerError>{
                body: {message: customError}
            };
        }
        if result == 0 {
            return http:NOT_FOUND;
        }

        string|error deletedBy = ctx.getWithType(authorization:REQUESTED_BY_USER_EMAIL);
        log:printInfo(string `Content ${contentId} deleted`, deletedBy = deletedBy is string ? deletedBy : "unknown");

        // Clears the content's Smart Search entries if it had any
        if smartsearch:isSmartSearchEnabled() {
            _ = start smartsearch:deleteContentFromSmartSearch(contentId, deletedBy is string ? deletedBy : "unknown",
                    smartsearch:userJwtOf(ctx));
        }

        return http:OK;
    }

    # Add like to a component.
    #
    # + contentId - Content ID
    # + return - Success or error responses
    resource function post contents/[int contentId]/likes(http:RequestContext ctx)
        returns http:Created|http:NotFound|http:Conflict|http:InternalServerError {

        string|error userEmail = ctx.getWithType(authorization:REQUESTED_BY_USER_EMAIL);
        if userEmail is error {
            log:printError(constants:USER_INFO_HEADER_NOT_FOUND, userEmail);
            return <http:InternalServerError>{
                body: {message: constants:USER_INFO_HEADER_NOT_FOUND}
            };
        }

        // OPTIMIZATION: Extracting pre-decoded user profile claims from the context.
        // Replaces the legacy, blocking external GraphQL HR service call (entity:getEmployee)
        authorization:UserProfile|error userProfile = ctx.getWithType(authorization:REQUESTED_BY_USER_PROFILE);
        if userProfile is error {
            log:printError(constants:GET_USER_PROFILE_ERROR, userProfile);
            return <http:InternalServerError> { 
                body: constants:USER_PROFILE_READ_ERROR
            };
        }
        
        entity:Employee employee = {
            workEmail: userEmail,
            firstName: userProfile.firstName,
            lastName: userProfile.lastName,
            department: userProfile.department,
            team: userProfile.team,
            subTeam: userProfile.subTeam,
            employeeThumbnail: userProfile.employeeThumbnail
        };

        error? addUserErr = database:addUser(employee);
        if addUserErr is error {
            string customError = "Failed to add user";
            log:printError(customError, addUserErr);
            return <http:InternalServerError>{
                body: customError
            };
        }

        int|error? userId = database:getUserIdByUserEmail(userEmail);
        if userId == () {
            string customError = "User ID not found";
            log:printError(customError);
            return <http:NotFound>{
                body: customError
            };
        }
        if userId is error {
            string customErr = "Error occurred while fetching user ID";
            log:printError(customErr, userId);
            return <http:InternalServerError>{
                body: customErr
            };
        }

        error? result = database:addLike({contentId, userId});
        if result is error {
            string customErr = "Failed to add like";
            log:printError(customErr, result);
            return <http:Conflict>{
                body: customErr
            };
        }

        return http:CREATED;
    }

    # Get all users who liked a content.
    #
    # + contentId - Content ID
    # + ctx - Request context
    # + return - Array of likes or error responses
    resource function get contents/[int contentId]/likes(http:RequestContext ctx)
        returns types:LikeResponse[]|http:NotFound|http:Forbidden|http:InternalServerError {

        string|error userEmail = ctx.getWithType(authorization:REQUESTED_BY_USER_EMAIL);
        if userEmail is error {
            log:printError(constants:GET_USER_ID_ERROR, userEmail);
            return <http:InternalServerError>{
                body: {message: constants:GET_USER_ID_ERROR}
            };
        }

        types:ContentResponseById|error? contentResponse = database:getContentDetailById(contentId);
        if contentResponse is error {
            string customError = "Error while fetching content";
            log:printError(customError, contentResponse);
            return <http:InternalServerError>{
                body: customError
            };
        }

        if contentResponse is () {
            string notFoundError = "Content not found";
            return <http:NotFound>{
                body: notFoundError
            };
        }

        types:LikeResponse[]|error likes = database:getLikes(contentId);
        if likes is error {
            string customErr = "Failed to fetch likes";
            log:printError(customErr, likes);
            return <http:InternalServerError>{
                body: customErr
            };
        }

        return likes;
    }

    # Pin a content item.
    #
    # + pinPayload - Pin content payload containing contentId
    # + return - Success or error responses
    resource function post users/me/pinned\-contents(types:PinContentPayload pinPayload, http:RequestContext ctx)
        returns http:Created|http:NotFound|http:InternalServerError {

        string|error userEmail = ctx.getWithType(authorization:REQUESTED_BY_USER_EMAIL);
        if userEmail is error {
            log:printError(constants:USER_INFO_HEADER_NOT_FOUND, userEmail);
            return <http:InternalServerError>{
                body: constants:USER_INFO_HEADER_NOT_FOUND
            };
        }

        // OPTIMIZATION: Extracting pre-decoded user profile claims from the context.
        // Replaces the legacy, blocking external GraphQL HR service call (entity:getEmployee)

        authorization:UserProfile|error userProfile = ctx.getWithType(authorization:REQUESTED_BY_USER_PROFILE);
        if userProfile is error {
            log:printError(constants:GET_USER_PROFILE_ERROR, userProfile);
            return <http:InternalServerError> { 
                body: constants:USER_PROFILE_READ_ERROR
            };
        }

        entity:Employee employee = {
            workEmail: userEmail,
            firstName: userProfile.firstName,
            lastName: userProfile.lastName,
            department: userProfile.department,
            team: userProfile.team,
            subTeam: userProfile.subTeam,
            employeeThumbnail: userProfile.employeeThumbnail
        };

        error? result = database:addUser(employee);
        if result is error {
            string customErr = "Failed to add user";
            log:printError(customErr, result);
            return <http:InternalServerError>{
                body: customErr
            };
        }

        int|error? pinContentResult = database:pinContents({contentId: pinPayload.contentId, userEmail: userEmail});
        if pinContentResult is error || pinContentResult == () {
            string customPinErr = "Failed to pin content";
            log:printError(customPinErr, pinContentResult);
            return <http:InternalServerError>{
                body: customPinErr
            };
        }
        if pinContentResult == 0 {
            return http:NOT_FOUND;
        }
        return http:CREATED;
    }

    # Unpin a content item.
    #
    # + contentId - Content ID
    # + return - Success or error responses
    resource function delete users/me/pinned\-contents/[int contentId](http:RequestContext ctx)
        returns http:Ok|http:InternalServerError {

        string|error userEmail = ctx.getWithType(authorization:REQUESTED_BY_USER_EMAIL);
        if userEmail is error {
            log:printError(constants:USER_INFO_HEADER_NOT_FOUND, userEmail);
            return <http:InternalServerError>{
                body: constants:USER_INFO_HEADER_NOT_FOUND
            };
        }

        error? unpinResult = database:unpinContents({contentId, userEmail: userEmail});
        if unpinResult is error {
            string customUnpinErr = "Failed to unpin content";
            log:printError(customUnpinErr, unpinResult);
            return <http:InternalServerError>{
                body: customUnpinErr
            };
        }
        return http:OK;
    }

    # Delete a route.
    #
    # + routeId - Route ID
    # + return - Success or error responses
    resource function delete routes/[int routeId](http:RequestContext ctx)
        returns http:Ok|http:NotFound|http:Forbidden|http:InternalServerError {

        string[]|error userGroups = ctx.getWithType(authorization:REQUESTED_BY_USER_ROLES);
        if userGroups is error {
            log:printError(constants:GET_USER_ROLE_ERROR, userGroups);
            return <http:InternalServerError>{
                body: constants:GET_USER_ROLE_ERROR
            };
        }

        // [Start] Custom Resource level authorization.
        if !authorization:hasPermission([authorization:authorizedRoles.adminRole], userGroups) {
            log:printError(constants:UNAUTHORIZED_ACCESS_ERROR);
            return http:FORBIDDEN;
        }

        int|error? route = database:deleteRoute(routeId);
        if route is error || route == () {
            string customError = "Error while deleting route";
            log:printError(customError, route);
            return <http:InternalServerError>{
                body: customError
            };
        }
        if route == 0 {
            return http:NOT_FOUND;
        }
        return http:OK;
    }

    # Update a route.
    #
    # + updateRoutePayload - New route details
    # + return - Success or error responses
    resource function patch routes/[int routeId](http:RequestContext ctx, types:UpdateRoutePayload updateRoutePayload)
        returns http:Ok|http:Forbidden|http:NotFound|http:BadRequest|http:InternalServerError {

        string[]|error userGroups = ctx.getWithType(authorization:REQUESTED_BY_USER_ROLES);
        if userGroups is error {
            log:printError(constants:GET_USER_ROLE_ERROR, userGroups);
            return <http:InternalServerError>{
                body: constants:GET_USER_ROLE_ERROR
            };
        }
        if !authorization:hasPermission([authorization:authorizedRoles.adminRole], userGroups) {
            log:printError(constants:UNAUTHORIZED_ACCESS_ERROR);
            return http:FORBIDDEN;
        }

        string? thumbnail = updateRoutePayload.thumbnail;
        thumbnail = thumbnail == "" ? () : thumbnail;
        if thumbnail is string && !constants:PAGE_PICTURE.isFullMatch(thumbnail) {
            log:printError(constants:INVALID_URL_ERROR, thumbnail = thumbnail);
            return http:BAD_REQUEST;
        }
        string? newLabel = updateRoutePayload.label;
        string? newPath = updateRoutePayload.routePath;
        if (newLabel is string) != (newPath is string) {
            return <http:BadRequest>{body: {message: "Send the page name and its address together."}};
        }
        if newLabel is string && newPath is string && !newPath.endsWith(string `/${newLabel}`) {
            return <http:BadRequest>{body: {message: "The address must end with the page name."}};
        }
        int|error? route = database:updateRoute(routeId, updateRoutePayload);
        if route is database:DuplicateRouteError {
            return <http:BadRequest>{body: {message: route.message()}};
        }
        if route is error || route is () {
            string customError = "Error while updating route";
            log:printError(customError, route);
            return <http:InternalServerError>{
                body: customError
            };
        }
        if route == 0 {
            return http:NOT_FOUND;
        }
        return http:OK;
    }

    # Update a content.
    #
    # + updateContentPayload - New content details
    # + return - Success or error responses
    resource function patch contents/[int contentId](http:RequestContext ctx,
            types:UpdateContentPayload updateContentPayload)
        returns http:Ok|http:Forbidden|http:NotFound|http:BadRequest|http:InternalServerError {

        string|error userEmail = ctx.getWithType(authorization:REQUESTED_BY_USER_EMAIL);
        if userEmail is error {
            log:printError(constants:USER_INFO_HEADER_NOT_FOUND, userEmail);
            return <http:InternalServerError>{
                body: constants:USER_INFO_HEADER_NOT_FOUND
            };
        }
        string[]|error userGroups = ctx.getWithType(authorization:REQUESTED_BY_USER_ROLES);
        if userGroups is error {
            log:printError(constants:GET_USER_ROLE_ERROR, userGroups);
            return <http:InternalServerError>{
                body: constants:GET_USER_ROLE_ERROR
            };
        }

        if !authorization:hasPermission([authorization:authorizedRoles.adminRole], userGroups) {
            log:printError(constants:UNAUTHORIZED_ACCESS_ERROR);
            return http:FORBIDDEN;
        }

        string? contentLink = updateContentPayload.contentLink;
        contentLink = contentLink == "" ? () : contentLink;
        if contentLink is string && !constants:URL.isFullMatch(contentLink) {
            log:printError(constants:INVALID_URL_ERROR, contentLink = contentLink);
            return http:BAD_REQUEST;
        }

        if !smartsearch:isSmartSearchEnabled() {
            updateContentPayload.transcriptLink = ();
        }
        string? transcriptLink = updateContentPayload.transcriptLink;
        if smartsearch:isSmartSearchEnabled() && transcriptLink is string && transcriptLink != "" && !constants:URL.isFullMatch(transcriptLink) {
            log:printError(constants:INVALID_URL_ERROR, transcriptLink = transcriptLink);
            return http:BAD_REQUEST;
        }

        // What was indexed before the edit, so a change can be detected once it's applied
        boolean indexingFieldsChanged = contentLink is string || updateContentPayload.transcriptLink is string
                || updateContentPayload.contentType is string || updateContentPayload.contentSubtype is string
                || updateContentPayload.description is string;
        database:IndexingInfo? previousInfo = ();
        if indexingFieldsChanged && smartsearch:isSmartSearchEnabled() {
            database:IndexingInfo|error? lookup = database:getIndexingInfo(contentId);
            if lookup is database:IndexingInfo {
                previousInfo = lookup;
            }
        }

        if previousInfo is database:IndexingInfo {
            string effectiveContentType = updateContentPayload.contentType ?: previousInfo.contentType;
            string? effectiveContentSubtype = updateContentPayload.contentSubtype ?: previousInfo.contentSubtype;
            if smartsearch:requiresTranscript(effectiveContentType, effectiveContentSubtype) {
                string? effectiveTranscriptLink = transcriptLink ?: previousInfo.transcriptLink;
                if effectiveTranscriptLink is () || effectiveTranscriptLink == "" {
                    string customError = previousInfo.transcriptLink is string && previousInfo.transcriptLink != ""
                        ? "This link can't be removed. Delete the content instead if it shouldn't be searchable."
                        : "A Google Doc link is required for this content type";
                    log:printWarn(customError);
                    return <http:BadRequest>{
                        body: customError
                    };
                }
                if contentLink is string && contentLink != previousInfo.contentLink
                        && (transcriptLink ?: previousInfo.transcriptLink) == previousInfo.transcriptLink {
                    string customError = "Update the transcript link too - it should describe the new content link.";
                    log:printWarn(customError);
                    return <http:BadRequest>{
                        body: customError
                    };
                }
                if transcriptLink is string && !smartsearch:isIndexableLink(transcriptLink) {
                    string customError = "This link can't be indexed. Smart Search only reads Google Drive links.";
                    log:printWarn(customError);
                    return <http:BadRequest>{
                        body: customError
                    };
                }
            } else if smartsearch:allowsOptionalTranscript(effectiveContentType, effectiveContentSubtype) {
                // A website: the transcript link is optional and can be removed; when there, it must be a Drive link.
                string? previousTranscript = previousInfo.transcriptLink;
                boolean hadTranscript = previousTranscript is string && previousTranscript != "";
                if transcriptLink is string && transcriptLink.trim() != ""
                        && !smartsearch:isIndexableLink(transcriptLink) {
                    string customError = "This link can't be indexed. Smart Search only reads Google Drive links.";
                    log:printWarn(customError);
                    return <http:BadRequest>{
                        body: customError
                    };
                }
                // Moved here from a type that needed one: that transcript is cleared below, not asked about again.
                if hadTranscript && !smartsearch:requiresTranscript(previousInfo.contentType, previousInfo.contentSubtype)
                        && contentLink is string && contentLink != previousInfo.contentLink
                        && (transcriptLink ?: previousTranscript) == previousTranscript {
                    string customError = "Update or remove the transcript link too - it should describe the new "
                        + "content link.";
                    log:printWarn(customError);
                    return <http:BadRequest>{
                        body: customError
                    };
                }
                // Moved here from a type that needed one: that transcript described something else.
                if transcriptLink is () && hadTranscript
                        && smartsearch:requiresTranscript(previousInfo.contentType, previousInfo.contentSubtype) {
                    updateContentPayload.transcriptLink = "";
                }
            } else if previousInfo.transcriptLink is string && previousInfo.transcriptLink != "" {
                updateContentPayload.transcriptLink = "";
            }
        }

        int|error? content = database:updateContent(contentId, updateContentPayload, userEmail);
        if content is error || content is () {
            string customError = "Error while updating content";
            log:printError(customError, content);
            return <http:InternalServerError>{
                body: customError
            };
        }
        if content == 0 {
            return http:NOT_FOUND;
        }

        if smartsearch:isSmartSearchEnabled() && indexingFieldsChanged && previousInfo is database:IndexingInfo {
            string? previousLink = smartsearch:indexingLinkFor(previousInfo.contentType, previousInfo.contentSubtype,
                    previousInfo.contentLink, previousInfo.transcriptLink);
            database:IndexingInfo|error? freshInfo = database:getIndexingInfo(contentId);
            if freshInfo is database:IndexingInfo {
                string? newLink = smartsearch:indexingLinkFor(freshInfo.contentType, freshInfo.contentSubtype,
                        freshInfo.contentLink, freshInfo.transcriptLink);
                string? previousDisplayLink = smartsearch:displayLinkFor(previousInfo.contentType,
                        previousInfo.contentSubtype, previousInfo.contentLink, previousInfo.transcriptLink);
                string? newDisplayLink = smartsearch:displayLinkFor(freshInfo.contentType,
                        freshInfo.contentSubtype, freshInfo.contentLink, freshInfo.transcriptLink);
                // Title is part of what gets embedded and stored, so a rename re-indexes too
                boolean titleChanged = freshInfo.description != previousInfo.description && newLink is string
                        && smartsearch:isContentLinkIndexable(freshInfo.contentType, freshInfo.contentSubtype,
                                freshInfo.transcriptLink, newLink);
                boolean newNeedsIndexing = newLink is string
                        && smartsearch:isContentLinkIndexable(freshInfo.contentType, freshInfo.contentSubtype,
                                freshInfo.transcriptLink, newLink);
                // A subtype-only change (e.g. Generic -> Google Doc) can flip this with the link text unchanged
                boolean previousNeedsIndexing = previousLink is string
                        && smartsearch:isContentLinkIndexable(previousInfo.contentType, previousInfo.contentSubtype,
                                previousInfo.transcriptLink,
                                previousLink);
                if newLink != previousLink || newDisplayLink != previousDisplayLink || titleChanged
                        || newNeedsIndexing != previousNeedsIndexing {
                    if !newNeedsIndexing || smartsearch:isIngestAllowed(ctx) {
                        _ = start smartsearch:reindexAfterLinkChange(contentId, newLink, userEmail,
                                smartsearch:userJwtOf(ctx));
                    } else {
                        smartsearch:deferReindex(contentId);
                    }
                } else if !newNeedsIndexing && newLink is string && newLink != "" {
                    smartsearch:recordUnindexableLink(contentId, freshInfo.contentType, freshInfo.contentSubtype,
                            freshInfo.transcriptLink,
                            newLink);
                }
            }
        }
        return http:OK;
    }

    # Get a content's transcript link, for editing - admin only, never shown to a normal user.
    #
    # + ctx - Request context
    # + contentId - The content whose transcript link to fetch
    # + return - The link, empty if there is none, or an error response
    resource function get contents/[int contentId]/transcript\-link(http:RequestContext ctx)
        returns record {|string transcriptLink;|}|http:Forbidden|http:NotFound|http:InternalServerError {

        if !smartsearch:isSmartSearchEnabled() {
            return http:NOT_FOUND;
        }
        http:Forbidden|http:InternalServerError? authError = authorization:checkAdminAccess(ctx);
        if authError is http:Forbidden|http:InternalServerError {
            return authError;
        }

        string?|error link = database:getTranscriptLink(contentId);
        if link is error {
            log:printError("Error while fetching a content's transcript link", link);
            return <http:InternalServerError>{
                body: {message: "Error while fetching a content's transcript link"}
            };
        }
        return {transcriptLink: link ?: ""};
    }

    # Add a new section under a particular router path.
    #
    # + sectionPayload - Section payload data
    # + return - Success or error responses
    resource function post sections(types:SectionPayload sectionPayload, http:RequestContext ctx)
        returns http:Created|http:NotFound|http:Conflict|http:BadRequest|http:Forbidden|http:InternalServerError {

        string[]|error userGroups = ctx.getWithType(authorization:REQUESTED_BY_USER_ROLES);
        if userGroups is error {
            log:printError(constants:GET_USER_ROLE_ERROR, userGroups);
            return <http:InternalServerError>{
                body: constants:GET_USER_ROLE_ERROR
            };
        }

        // [Start] Custom Resource level authorization.
        if !authorization:hasPermission([authorization:authorizedRoles.adminRole], userGroups) {
            return http:FORBIDDEN;
        }
        // [End] Custom Resource level authorization.

        if sectionPayload.sectionType == "image" && sectionPayload.imageUrl == () {
            log:printError(constants:IMAGE_LINK_REQUIRED_ERROR);
            return http:BAD_REQUEST;
        }

        boolean|error? isSectionExists = database:checkSectionExists(sectionPayload.title, sectionPayload.routeId);
        if isSectionExists is error {
            string customError = "Error while checking section existence";
            log:printError(customError, isSectionExists);
            return <http:InternalServerError>{
                body: customError
            };
        }
        if isSectionExists is boolean && isSectionExists {
            log:printError(constants:SECTION_ALREADY_EXISTS_ERROR);
            return <http:Conflict>{
                body: constants:SECTION_ALREADY_EXISTS_ERROR
            };
        }

        error? section = database:addSection(sectionPayload);
        if section is error {
            string customError = "Error while adding section";
            log:printError(customError, section);
            return <http:InternalServerError>{
                body: customError
            };
        }
        return http:CREATED;
    }

    # Update a section.
    #
    # + updatedSectionPayload - New section details
    # + return - Success or error respon
    resource function patch sections/[int sectionId](http:RequestContext ctx, types:UpdateSectionPayload 
        updatedSectionPayload) returns http:Ok|http:Forbidden|http:NotFound|http:BadRequest|http:InternalServerError {

        string[]|error userGroups = ctx.getWithType(authorization:REQUESTED_BY_USER_ROLES);
        if userGroups is error {
            log:printError(constants:GET_USER_ROLE_ERROR, userGroups);
            return <http:InternalServerError>{
                body: constants:GET_USER_ROLE_ERROR
            };
        }
        if !authorization:hasPermission([authorization:authorizedRoles.adminRole], userGroups) {
            log:printError(constants:UNAUTHORIZED_ACCESS_ERROR);
            return http:FORBIDDEN;
        }

        if updatedSectionPayload.sectionType == "image" && updatedSectionPayload.imageUrl == () {
            log:printError(constants:IMAGE_LINK_REQUIRED_ERROR);
            return http:BAD_REQUEST;
        }

        string? imageUrl = updatedSectionPayload.imageUrl;
        imageUrl = imageUrl == "" ? () : imageUrl;
        if imageUrl is string && !constants:URL.isFullMatch(imageUrl) {
            log:printError(constants:INVALID_URL_ERROR, imageUrl = imageUrl);
            return http:BAD_REQUEST;
        }

        string? redirectUrl = updatedSectionPayload.redirectUrl;
        redirectUrl = redirectUrl == "" ? () : redirectUrl;
        if redirectUrl is string && redirectUrl != "" {
            boolean isMatch = constants:URL.isFullMatch(redirectUrl);
            if !isMatch {
                log:printError(constants:INVALID_URL_ERROR, redirectUrl = redirectUrl);
                return http:BAD_REQUEST;
            }
        }

        int|error? section = database:updateSection(sectionId, updatedSectionPayload);
        if section is error || section is () {
            string customError = "Error while updating section";
            log:printError(customError, section);
            return <http:InternalServerError>{
                body: customError
            };
        }
        if section == 0 {
            return http:NOT_FOUND;
        }
        return http:OK;
    }

    # Delete a section.
    #
    # + sectionId - Section ID
    # + return - Success or error responses
    resource function delete sections/[int sectionId](http:RequestContext ctx)
        returns http:Ok|http:BadRequest|http:NotFound|http:Forbidden|http:InternalServerError {

        string[]|error userGroups = ctx.getWithType(authorization:REQUESTED_BY_USER_ROLES);
        if userGroups is error {
            log:printError(constants:GET_USER_ROLE_ERROR, userGroups);
            return <http:InternalServerError>{
                body: constants:GET_USER_ROLE_ERROR
            };
        }

        // [Start] Custom Resource level authorization.
        if !authorization:hasPermission([authorization:authorizedRoles.adminRole], userGroups) {
            log:printError(constants:UNAUTHORIZED_ACCESS_ERROR);
            return http:FORBIDDEN;
        }
        // [End] Custom Resource level authorization.

        int|error? sectionById = database:deleteSectionById(sectionId);
        if sectionById is error || sectionById == () {
            string customError = "Error while deleting section.";
            log:printError(customError, sectionById);
            return <http:InternalServerError>{
                body: customError
            };
        }
        if sectionById == 0 {
            return http:NOT_FOUND;
        }
        return http:OK;
    }

    # Search contents.
    #
    # + userInput - User input
    # + return - Success or error responses
    resource function post search\-content(http:RequestContext ctx, string userInput)
        returns types:ContentResponse[]|http:InternalServerError {

        string|error userEmail = ctx.getWithType(authorization:REQUESTED_BY_USER_EMAIL);
        string customEmailError = "Error while fetching user email.";
        if userEmail is error {
            log:printError(customEmailError, userEmail);
            return <http:InternalServerError>{
                body: customEmailError
            };
        }

        string[]|error userGroups = ctx.getWithType(authorization:REQUESTED_BY_USER_ROLES);
        if userGroups is error {
            log:printError(constants:GET_USER_ROLE_ERROR, userGroups);
            return <http:InternalServerError>{
                body: constants:GET_USER_ROLE_ERROR
            };
        }
        boolean isUser = !authorization:hasPermission([authorization:authorizedRoles.adminRole], userGroups);

        types:ContentResponse[]|error contentResponse = database:getContentsByText(userInput, userEmail, isUser);
        if contentResponse is error {
            log:printError(constants:GET_CONTENTS_BY_TEXT_ERROR, contentResponse);
            return <http:InternalServerError>{
                body: "Error while searching contents."
            };
        }
        return contentResponse;
    }

    # Search indexed documents using a natural language query.
    #
    # + ctx - Request object
    # + userQuery - What the user typed into the search box
    # + includeAnswer - False returns just the sources, without waiting for the generated answer
    # + return - A generated answer plus its sources, or an error
    resource function get smart\-search(http:RequestContext ctx, string userQuery, boolean includeAnswer = true)
        returns smartsearch:SmartSearchResponse|http:NotFound|http:TooManyRequests|http:InternalServerError {

        if !smartsearch:isSmartSearchEnabled() {
            return http:NOT_FOUND;
        }
        if !smartsearch:isSearchAllowed(ctx) {
            return http:TOO_MANY_REQUESTS;
        }
        string|error userJwt = ctx.getWithType(authorization:REQUESTED_BY_USER_JWT);
        smartsearch:SmartSearchResponse|error result =
            smartsearch:searchDocuments(userQuery, includeAnswer, userJwt is string ? userJwt : ());
        if result is error {
            log:printError(constants:SMART_SEARCH_ERROR, result);
            return <http:InternalServerError>{
                body: {message: constants:SMART_SEARCH_ERROR}
            };
        }
        smartsearch:SmartSearchResponse allowed = smartsearch:filterToAuthorizedSources(ctx, result);
        return smartsearch:answerFromAllowedSources(userQuery, result, allowed, userJwt is string ? userJwt : ());
    }

    # Write a short email, chat message, plain summary or explanation about one search result.
    #
    # + ctx - Request context
    # + payload - Which result, what the user searched for, and what kind of message to write
    # + return - The message, or 400, 404, 429 or 500 when it can't be written
    resource function post smart\-search/compose(http:RequestContext ctx, @http:Payload smartsearch:ComposeRequest payload)
        returns smartsearch:ComposeResponse|http:BadRequest|http:NotFound|http:TooManyRequests|http:InternalServerError|
        http:BadGateway|http:ServiceUnavailable|http:GatewayTimeout {

        if !smartsearch:isSmartSearchEnabled() {
            return http:NOT_FOUND;
        }
        if !smartsearch:isSearchAllowed(ctx) {
            return http:TOO_MANY_REQUESTS;
        }
        string|error userJwt = ctx.getWithType(authorization:REQUESTED_BY_USER_JWT);
        smartsearch:ComposeResponse|http:BadRequest|http:NotFound|http:TooManyRequests|error result =
            smartsearch:composeMessage(ctx, payload, userJwt is string ? userJwt : ());
        if result is error {
            log:printError(constants:SMART_SEARCH_COMPOSE_ERROR, result);
            // What the page tells the user depends on which of these it is, so each one has its own status.
            if result is http:IdleTimeoutError {
                return <http:GatewayTimeout>{body: {message: constants:SMART_SEARCH_COMPOSE_ERROR}};
            }
            if result is http:ClientConnectorError {
                return <http:ServiceUnavailable>{body: {message: constants:SMART_SEARCH_COMPOSE_ERROR}};
            }
            if result is http:ClientError {
                return <http:BadGateway>{body: {message: constants:SMART_SEARCH_COMPOSE_ERROR}};
            }
            return <http:InternalServerError>{
                body: {message: constants:SMART_SEARCH_COMPOSE_ERROR}
            };
        }
        return result;
    }

    # Get content that failed to index.
    #
    # + ctx - Request context
    # + return - The list, 403 Forbidden, or 500 Internal Server Error
    resource function get smart\-search/unindexed(http:RequestContext ctx)
        returns smartsearch:UnindexedContentItem[]|http:Forbidden|http:NotFound|http:InternalServerError {

        if !smartsearch:isSmartSearchEnabled() {
            return http:NOT_FOUND;
        }
        http:Forbidden|http:InternalServerError? authError = authorization:checkAdminAccess(ctx);
        if authError is http:Forbidden|http:InternalServerError {
            return authError;
        }

        smartsearch:UnindexedContentItem[]|error result = smartsearch:listUnindexedContent();
        if result is error {
            log:printError(constants:SMART_SEARCH_ERROR, result);
            return <http:InternalServerError>{
                body: {message: constants:SMART_SEARCH_ERROR}
            };
        }
        return result;
    }

    # Retry indexing for a content item.
    #
    # + ctx - Request context
    # + contentId - The content to retry
    # + return - 202 Accepted, 403 Forbidden, 404 Not Found, or 500 Internal Server Error
    resource function post smart\-search/documents/[int contentId]/retry\-index(http:RequestContext ctx)
        returns http:Accepted|http:Forbidden|http:NotFound|http:TooManyRequests|http:InternalServerError {

        if !smartsearch:isSmartSearchEnabled() {
            return http:NOT_FOUND;
        }
        http:Forbidden|http:InternalServerError? authError = authorization:checkAdminAccess(ctx);
        if authError is http:Forbidden|http:InternalServerError {
            return authError;
        }
        if !smartsearch:isRetryAllowed(ctx, contentId) {
            return http:TOO_MANY_REQUESTS;
        }

        string|error retryUser = ctx.getWithType(authorization:REQUESTED_BY_USER_EMAIL);
        http:NotFound|error? result = smartsearch:retryIndexContent(contentId, retryUser is string ? retryUser : (),
                smartsearch:userJwtOf(ctx));
        if result is http:NotFound {
            return result;
        }
        if result is error {
            log:printError(constants:SMART_SEARCH_ERROR, result);
            return <http:InternalServerError>{
                body: {message: constants:SMART_SEARCH_ERROR}
            };
        }
        return http:ACCEPTED;
    }

    # Finds content not yet indexed or flagged as failed, for an admin-run backfill.
    #
    # + ctx - Request context
    # + contentType - Filter by content type, when set
    # + contentSubtype - Filter by content subtype, when set
    # + count - How many pending items to return, capped at 20
    # + return - The pending content, 403 Forbidden, 404 Not Found, or 500 Internal Server Error
    resource function get smart\-search/backfill\-candidates(http:RequestContext ctx, string? contentType = (),
            string? contentSubtype = (), int count = 10)
        returns smartsearch:BackfillCandidatesResult|http:Forbidden|http:NotFound|http:InternalServerError {

        if !smartsearch:isSmartSearchEnabled() {
            return http:NOT_FOUND;
        }
        http:Forbidden|http:InternalServerError? authError = authorization:checkAdminAccess(ctx);
        if authError is http:Forbidden|http:InternalServerError {
            return authError;
        }

        smartsearch:BackfillCandidatesResult|error result =
            smartsearch:findBackfillCandidates(contentType, contentSubtype, count, smartsearch:userJwtOf(ctx));
        if result is error {
            log:printError(constants:SMART_SEARCH_ERROR, result);
            return <http:InternalServerError>{
                body: {message: constants:SMART_SEARCH_ERROR}
            };
        }
        return result;
    }

    # Indexes a chosen batch of content for an admin-run backfill.
    #
    # + ctx - Request context
    # + payload - The content items to index
    # + return - A summary of what happened, 403 Forbidden, 404 Not Found, or 500 Internal Server Error
    resource function post smart\-search/backfill\-index(http:RequestContext ctx,
            smartsearch:BackfillIndexRequest payload)
        returns smartsearch:BackfillResult|http:Forbidden|http:NotFound|http:InternalServerError {

        if !smartsearch:isSmartSearchEnabled() {
            return http:NOT_FOUND;
        }
        http:Forbidden|http:InternalServerError? authError = authorization:checkAdminAccess(ctx);
        if authError is http:Forbidden|http:InternalServerError {
            return authError;
        }

        string|error requestedBy = ctx.getWithType(authorization:REQUESTED_BY_USER_EMAIL);
        return smartsearch:runBackfillBatch(ctx, payload.contentIds, requestedBy is string ? requestedBy : ());
    }

    # Starts indexing everything matching the filters, in automatic batches in the background.
    #
    # + ctx - Request context
    # + contentType - Filter by content type, when set
    # + contentSubtype - Filter by content subtype, when set
    # + maxCount - Stop once this many have been submitted, when set - unlimited otherwise
    # + retryFailed - Retry the content currently marked failed, instead of indexing content never tried
    # + visibility - Only content that is hidden (switched off or on a hidden page) or published, when set
    # + return - Whether a run actually started, 403 Forbidden, 404 Not Found, or 500 Internal Server Error
    resource function post smart\-search/backfill\-index\-all(http:RequestContext ctx,
            string? contentType = (), string? contentSubtype = (), int? maxCount = (), boolean retryFailed = false,
            smartsearch:VisibilityFilter? visibility = ())
        returns smartsearch:BulkIndexStartResult|http:Forbidden|http:NotFound|http:InternalServerError {

        if !smartsearch:isSmartSearchEnabled() {
            return http:NOT_FOUND;
        }
        http:Forbidden|http:InternalServerError? authError = authorization:checkAdminAccess(ctx);
        if authError is http:Forbidden|http:InternalServerError {
            return authError;
        }

        return smartsearch:startBulkIndex(ctx, contentType, contentSubtype, maxCount, retryFailed, visibility);
    }

    # Lists content with its indexing status, for the admin bulk-index status page.
    #
    # + ctx - Request context
    # + contentType - Filter by content type, when set
    # + contentSubtype - Filter by content subtype, when set
    # + status - Only include items in this status, when set
    # + visibility - Only include content that is hidden (switched off or on a hidden page) or published, when set
    # + sort - "newest" for the latest content first; "oldest" (the default) is the order an index run works in
    # + page - Which page to return (1-based)
    # + count - How many items per page, capped at 100
    # + return - A page of results, 403 Forbidden, 404 Not Found, or 500 Internal Server Error
    resource function get smart\-search/backfill\-status(http:RequestContext ctx, string? contentType = (),
            string? contentSubtype = (), smartsearch:BackfillStatus? status = (),
            smartsearch:VisibilityFilter? visibility = (), smartsearch:StatusOrder sort = "oldest", int page = 1,
            int count = 20)
        returns smartsearch:BackfillStatusResult|http:Forbidden|http:NotFound|http:InternalServerError {

        if !smartsearch:isSmartSearchEnabled() {
            return http:NOT_FOUND;
        }
        http:Forbidden|http:InternalServerError? authError = authorization:checkAdminAccess(ctx);
        if authError is http:Forbidden|http:InternalServerError {
            return authError;
        }

        smartsearch:BackfillStatusResult|error result =
            smartsearch:getBackfillStatusList(contentType, contentSubtype, status, page, count,
                    smartsearch:userJwtOf(ctx), visibility, sort);
        if result is error {
            log:printError(constants:SMART_SEARCH_ERROR, result);
            return <http:InternalServerError>{
                body: {message: constants:SMART_SEARCH_ERROR}
            };
        }
        return result;
    }

    # Search contents basic info.
    #
    # + return - Success or error responses
    resource function get search\-content/basic(http:RequestContext ctx)
        returns types:ContentReport[]|http:InternalServerError {

        string[]|error userGroups = ctx.getWithType(authorization:REQUESTED_BY_USER_ROLES);
        if userGroups is error {
            log:printError(constants:GET_USER_ROLE_ERROR, userGroups);
            return <http:InternalServerError>{
                body: constants:GET_USER_ROLE_ERROR
            };
        }

        types:ContentReport[]|error result = database:getContentDetails();
        if result is error {
            string customError = "Error while fetching basic content search info";
            log:printError(customError, result);
            return <http:InternalServerError>{
                body: customError
            };
        }
        return result;
    }

    # Filter contents by tags.
    #
    # + inputTags - Input tags
    # + return - Success or error responses
    resource function post filter\-content(http:RequestContext ctx, string[] inputTags)
        returns types:ContentResponse[]|http:InternalServerError {

        string|error userEmail = ctx.getWithType(authorization:REQUESTED_BY_USER_EMAIL);
        string customEmailError = "Error while fetching user email.";
        if userEmail is error {
            log:printError(customEmailError, userEmail);
            return <http:InternalServerError>{
                body: customEmailError
            };
        }

        string[]|error userGroups = ctx.getWithType(authorization:REQUESTED_BY_USER_ROLES);
        if userGroups is error {
            log:printError(constants:GET_USER_ROLE_ERROR, userGroups);
            return <http:InternalServerError>{
                body: constants:GET_USER_ROLE_ERROR
            };
        }
        boolean isUser = !authorization:hasPermission([authorization:authorizedRoles.adminRole], userGroups);

        types:ContentResponse[]|error contentResponse = database:getContentsByTags(inputTags, userEmail, isUser);
        if contentResponse is error {
            log:printError(constants:GET_CONTENTS_BY_TAGS_ERROR, contentResponse);
            return <http:InternalServerError>{
                body: "Error while filtering content by tags."
            };
        }
        return contentResponse;
    }

    # Add a new tag.
    #
    # + tagPayload - Tag details
    # + return - Success or error responses
    resource function post tags(http:RequestContext ctx, types:TagPayload tagPayload)
        returns http:Created|http:BadRequest|http:Forbidden|http:InternalServerError {

        string[]|error userGroups = ctx.getWithType(authorization:REQUESTED_BY_USER_ROLES);
        if userGroups is error {
            log:printError(constants:GET_USER_ROLE_ERROR, userGroups);
            return <http:InternalServerError>{
                body: constants:GET_USER_ROLE_ERROR
            };
        }

        if !authorization:hasPermission([authorization:authorizedRoles.adminRole], userGroups) {
            log:printError(constants:UNAUTHORIZED_ACCESS_ERROR);
            return http:FORBIDDEN;
        }

        error? result = database:addTag(tagPayload);
        if result is error {
            string customError = "Error while adding tag!";
            log:printError(customError, result);
            return <http:InternalServerError>{
                body: {
                    "message": customError
                }
            };
        }
        return http:CREATED;
    }

    # Delete a tag.
    #
    # + tagName - Tag details
    # + return - Success or error responses
    resource function delete tags/[string tagName](http:RequestContext ctx)
        returns http:Ok|http:NotFound|http:Forbidden|http:InternalServerError {

        string[]|error userGroups = ctx.getWithType(authorization:REQUESTED_BY_USER_ROLES);
        if userGroups is error {
            log:printError(constants:GET_USER_ROLE_ERROR, userGroups);
            return <http:InternalServerError>{
                body: constants:GET_USER_ROLE_ERROR
            };
        }

        if !authorization:hasPermission([authorization:authorizedRoles.adminRole], userGroups) {
            log:printError(constants:UNAUTHORIZED_ACCESS_ERROR);
            return http:FORBIDDEN;
        }

        int|error? result = database:deleteTag(tagName);
        if result is error || result == () {
            string customError = "Error while deleting tag!";
            log:printError(customError, result);
            return <http:InternalServerError>{
                body: {
                    "message": customError
                }
            };
        }
        if result == 0 {
            return http:NOT_FOUND;
        }
        return http:OK;
    }

    # Reparent one or more routes.
    #
    # + payload - Reparenting info
    # + return - Success or error responses
    resource function patch routes/reparent(http:RequestContext ctx, types:ReParentRoutesPayload payload)
        returns http:Ok|http:BadRequest|http:Forbidden|http:InternalServerError {

        string[]|error userGroups = ctx.getWithType(authorization:REQUESTED_BY_USER_ROLES);
        if userGroups is error {
            log:printError(constants:GET_USER_ROLE_ERROR, userGroups);
            return <http:InternalServerError>{
                body: constants:GET_USER_ROLE_ERROR
            };
        }

        if !authorization:hasPermission([authorization:authorizedRoles.adminRole], userGroups) {
            log:printError(constants:UNAUTHORIZED_ACCESS_ERROR);
            return http:FORBIDDEN;
        }

        error? result = database:reparentRoutes(payload);
        if result is database:RouteLoopError|database:InvalidRouteParentError|database:DuplicateRouteError {
            log:printWarn("Refused a page move", result);
            return <http:BadRequest>{
                body: {
                    "message": result.message()
                }
            };
        }
        if result is error {
            string customError = "Error while reparenting routes.";
            log:printError(customError, result);
            return <http:InternalServerError>{
                body: {
                    "message": customError
                }
            };
        }
        return http:OK;
    }

    # Updates the text of an testimonial comment in the database.
    #
    # + commentId - Comment ID
    # + commentPayload - Comment payload data
    # + return - Success or error responses
    resource function patch comments/[int commentId](http:RequestContext ctx, types:UpdateCommentPayload commentPayload)
        returns http:Ok|http:Forbidden|http:NotFound|http:BadRequest|http:InternalServerError {

        if commentPayload.commentId != commentId {
            log:printError(constants:COMMENT_ID_MISMATCH_ERROR, 
                pathCommentId = commentId, payloadCommentId = commentPayload.commentId);
            return http:BAD_REQUEST;
        }

        string[]|error userGroups = ctx.getWithType(authorization:REQUESTED_BY_USER_ROLES);
        if userGroups is error {
            log:printError(constants:GET_USER_ROLE_ERROR, userGroups);
            return <http:InternalServerError>{
                body: constants:GET_USER_ROLE_ERROR
            };
        }

        string|error userEmail = ctx.getWithType(authorization:REQUESTED_BY_USER_EMAIL);
        string customEmailError = "Error while fetching user email.";
        if userEmail is error {
            log:printError(customEmailError, userEmail);
            return <http:InternalServerError>{
                body: customEmailError
            };
        }

        boolean isAdmin = authorization:hasPermission([authorization:authorizedRoles.adminRole], userGroups);

        types:CommentData|error? data = database:getCommentData(commentId, userEmail);
        string customError = "Error while fetching comment data";
        if data is error {
            log:printError(customError, data);
            return <http:NotFound>{
                body: {"message": customError}
            };
        }

        if data is () {
            string notFoundError = "Comment not found or not owned by user.";
            return <http:NotFound>{
                body: {"message": notFoundError}
            };
        }
        types:CommentData commentData = data;

        if !isAdmin {
            time:Utc now = time:utcNow();
            decimal ageSec = time:utcDiffSeconds(now, commentData.createdOn);
            if ageSec > 3600d {
                log:printError("Update window expired (>1h)", commentId = commentId, userEmail = userEmail);
                return http:FORBIDDEN;
            }
        }

        int|error? updateErr = database:updateComment(commentPayload, userEmail);
        if updateErr is error || updateErr is () {
            string customUpdateError = "Error while updating comment";
            log:printError(customUpdateError, updateErr);
            return <http:InternalServerError>{
                body: {"message": customUpdateError}
            };
        }
        if updateErr == 0 {
            return http:NOT_FOUND;
        }

        types:ContentResponseById|error? contentResponse = database:getContentDetailById(commentPayload.contentId);
        if contentResponse is error {
            string customContentResponseError = "Error while fetching content details";
            log:printError(customContentResponseError, contentResponse);
            return <http:InternalServerError>{
                body: {"message": customContentResponseError}
            };
        }
        if contentResponse is () {
            string notFoundError = "Content not found.";
            log:printError(notFoundError);
            return <http:NotFound>{
                body: {
                    message: notFoundError
                }
            };
        }

        string emailSubject = string `[${appName}] ${contentResponse.description} Comment Activity`;

        string renderedTemplate = renderAppName(email:commentNotificationTemplate, appName);

        string|error content = email:bindKeyValues(renderedTemplate,
                {
                    "EMAIL_BODY": string `An <b>update</b> has been made to a comment for a content within the 
                    ${appName} application.`,
                    "COMMENT": commentPayload.comment,
                    "USER_EMAIL": userEmail,
                    "CONTENT_NAME": contentResponse.description,
                    "SHAREABLE_LINK": contentLink(frontendBaseUrl, oneAppBaseUrl, contentResponse.routePath, contentResponse.sectionId, commentPayload.contentId)
                }
        );

        string customContentError = "Error with email template!";
        if content is error {
            log:printError(customContentError, content);
            return <http:InternalServerError>{
                body: {"message": customContentError}
            };
        }

        error? emailResponse = email:sendEmail(
                {
                    to: email:emailServiceConfig.to,
                    'from: email:emailServiceConfig.'from,
                    subject: emailSubject,
                    template: content
                });
        if emailResponse is error {
            log:printError("Error occurred while sending the email!", emailResponse);
        }

        return http:OK;
    }

    # Deletes a comment from the database.
    #
    # + commentId - Comment ID
    # + commentPayload - Comment payload data
    # + return - Success or error responses
    resource function delete comments/[int commentId](http:RequestContext ctx,
            types:UpdateCommentPayload commentPayload)
        returns http:Ok|http:BadRequest|http:NotFound|http:Forbidden|http:InternalServerError {

        if commentPayload.commentId != commentId {
            log:printError(constants:COMMENT_ID_MISMATCH_ERROR, 
                pathCommentId = commentId, payloadCommentId = commentPayload.commentId);
            return http:BAD_REQUEST;
        }

        string[]|error userGroups = ctx.getWithType(authorization:REQUESTED_BY_USER_ROLES);
        if userGroups is error {
            log:printError(constants:GET_USER_ROLE_ERROR, userGroups);
            return <http:InternalServerError>{
                body: constants:GET_USER_ROLE_ERROR
            };
        }

        string|error userEmail = ctx.getWithType(authorization:REQUESTED_BY_USER_EMAIL);
        string customEmailError = "Error while fetching user email.";
        if userEmail is error {
            log:printError(customEmailError, userEmail);
            return <http:InternalServerError>{
                body: customEmailError
            };
        }

        types:CommentData|error? commentDataResult = database:getCommentData(commentId, userEmail);
        string customCommentDataError = "Error while fetching comment data";
        if commentDataResult is error {
            log:printError(customCommentDataError, commentDataResult);
            return <http:InternalServerError>{
                body: {"message": customCommentDataError}
            };
        }

        boolean isAdmin = authorization:hasPermission([authorization:authorizedRoles.adminRole], userGroups);

        if commentDataResult is () {
            if !isAdmin {
                log:printError("Unauthorized: not owner or comment not found", commentId = commentId,
                    userEmail = userEmail);
                return http:FORBIDDEN;
            }
        } else {
            types:CommentData commentData = <types:CommentData>commentDataResult;
            if !isAdmin {
                time:Utc now = time:utcNow();
                decimal ageSeconds = time:utcDiffSeconds(now, commentData.createdOn);
                if ageSeconds > 3600d {
                    log:printError("Delete window expired (over 1h)", commentId = commentId, userEmail = userEmail);
                    return http:FORBIDDEN;
                }
            }
        }

        int|error? result = database:deleteComment(commentPayload, userEmail);

        if result is error || result == () {
            string customDeleteError = "Error while deleting comment";
            log:printError(customDeleteError, result);
            return <http:InternalServerError>{
                body: {"message": customDeleteError}
            };
        }
        if result == 0 {
            return http:NOT_FOUND;
        }

        types:ContentResponseById|error? contentResponse = database:getContentDetailById(commentPayload.contentId);
        string customContentError = "Error while fetching content details";
        if contentResponse is error {
            log:printError(customContentError, contentResponse);
            return <http:InternalServerError>{
                body: {
                    "message": customContentError
                }
            };
        }
        if contentResponse is () {
            string notFoundError = "Content not found.";
            log:printError(notFoundError);
            return <http:NotFound>{
                body: {
                    message: notFoundError
                }
            };
        }

        string emailSubject = string `[${appName}] ${contentResponse.description} Comment Activity`;

        string renderedTemplate = renderAppName(email:commentNotificationTemplate, appName);

        string|error content = email:bindKeyValues(renderedTemplate,
                {
                    "EMAIL_BODY": string `This comment has been <b>deleted</b> from a content in the 
                    ${appName} application.`,
                    "COMMENT": commentPayload.comment,
                    "USER_EMAIL": userEmail,
                    "CONTENT_NAME": contentResponse.description,
                    "SHAREABLE_LINK": contentLink(frontendBaseUrl, oneAppBaseUrl, contentResponse.routePath, contentResponse.sectionId, commentPayload.contentId)
                }
        );

        if content is error {
            string customError = "Error with email template!";
            log:printError(customError, content);
            return <http:InternalServerError>{
                body: {
                    "message": customError
                }
            };
        }
        error? emailResponse = email:sendEmail(
                {
                    to: email:emailServiceConfig.to,
                    'from: email:emailServiceConfig.'from,
                    subject: emailSubject,
                    template: content
                });
        if emailResponse is error {
            log:printError("Error occurred while sending the email !", emailResponse);
        }

        return http:OK;
    }

    # Create a new custom button.
    #
    # + ctx - Request context
    # + button - Custom button payload
    # + return - Success or error responses
    resource function post custom\-buttons(http:RequestContext ctx, database:CustomButtonCreatePayload button)
        returns http:Created|http:BadRequest|http:Forbidden|http:InternalServerError {

        string customerErr = "Failed to get user roles";
        string[]|error userGroups = ctx.getWithType(authorization:REQUESTED_BY_USER_ROLES);
        if userGroups is error {
            log:printError(customerErr, userGroups);
            return <http:InternalServerError>{
                body: customerErr
            };
        }
        if !authorization:hasPermission([authorization:authorizedRoles.adminRole], userGroups) {
            log:printError(constants:UNAUTHORIZED_ACCESS_ERROR);
            return http:FORBIDDEN;
        }

        if button.contentId == "" || button.action == "" || button.actionValue == ()
        || button.actionValue == "" {
            log:printError(constants:EMPTY_FIELDS_ERROR);
            return http:BAD_REQUEST;
        }

        string? actionValue = button.actionValue;
        if actionValue is string && !constants:BUTTON_LINK.isFullMatch(actionValue) {
            log:printError(constants:INVALID_URL_ERROR, actionValue = actionValue);
            return http:BAD_REQUEST;
        }

        int|error result = database:addCustomButton(button);
        if result is error {
            string customError = "Error while adding custom button!";
            log:printError(customError, result);
            return <http:InternalServerError>{
                body: {message: customError}
            };
        }

        return http:CREATED;
    }

    # Get all custom buttons for a content.
    #
    # + ctx - Request context
    # + contentId - Content ID
    # + return - Custom buttons or error responses
    resource function get contents/[string contentId]/custom\-buttons(http:RequestContext ctx)
        returns database:CustomButton[]|http:InternalServerError {

        database:CustomButton[]|error result = database:getCustomButtons(contentId);
        if result is error {
            string customError = "Error while fetching custom buttons!";
            log:printError(customError, result);
            return <http:InternalServerError>{
                body: {message: customError}
            };
        }

        return result;
    }

    # Update a custom button.
    #
    # + ctx - Request context
    # + buttonId - Button ID
    # + return - Success or error responses
    resource function patch contents/[int buttonId]/custom\-buttons(http:RequestContext ctx,
            database:CustomButtonUpdatePayload button)
        returns http:Ok|http:BadRequest|http:NotFound|http:Conflict|http:Forbidden|http:InternalServerError {

        string[]|error userGroups = ctx.getWithType(authorization:REQUESTED_BY_USER_ROLES);
        if userGroups is error {
            string customError = "Failed to get user roles";
            log:printError(customError, userGroups);
            return <http:InternalServerError>{
                body: {message: customError}
            };
        }
        if !authorization:hasPermission([authorization:authorizedRoles.adminRole], userGroups) {
            log:printError(constants:UNAUTHORIZED_ACCESS_ERROR);
            return http:FORBIDDEN;
        }

        database:CustomButton|error? customButton = database:getCustomButton(buttonId);
        if customButton is error {
            string customError = "Error while fetching the custom button!";
            log:printError(customError, customButton);
            return <http:InternalServerError>{
                body: {message: customError}
            };
        }

        if customButton is () {
            string notFoundError = "Custom button not found!";
            log:printError(notFoundError);
            return <http:NotFound>{
                body: {
                    message: notFoundError
                }
            };
        }

        // Only a new or changed link is checked, so older buttons can still be saved
        string? actionValue = button.actionValue;
        if actionValue is string && actionValue.trim() != (customButton.actionValue ?: "").trim()
            && (actionValue.trim() == "" || !constants:BUTTON_LINK.isFullMatch(actionValue)) {
            log:printError(constants:INVALID_URL_ERROR, actionValue = actionValue);
            return http:BAD_REQUEST;
        }

        int|error? updateErr = database:updateCustomButton(buttonId, button);
        if updateErr is error || updateErr is () {
            string updateError = "Error while updating the custom button!";
            log:printError(updateError, updateErr);
            return <http:InternalServerError>{
                body: {message: updateError}
            };
        }
        if updateErr == 0 {
            return http:NOT_FOUND;
        }

        return http:OK;
    }

    # Delete a custom button.
    #
    # + ctx - Request context
    # + buttonId - Button ID
    # + return - Success or error responses
    resource function delete custom\-buttons/[int buttonId](http:RequestContext ctx)
        returns http:Ok|http:Forbidden|http:NotFound|http:BadRequest|http:InternalServerError {

        string[]|error userGroups = ctx.getWithType(authorization:REQUESTED_BY_USER_ROLES);
        if userGroups is error {
            string customError = "Failed to get user roles";
            log:printError(customError, userGroups);
            return <http:InternalServerError>{
                body: {message: customError}
            };
        }
        if !authorization:hasPermission([authorization:authorizedRoles.adminRole], userGroups) {
            log:printError(constants:UNAUTHORIZED_ACCESS_ERROR);
            return http:FORBIDDEN;
        }

        database:CustomButton|error? customButton = database:getCustomButton(buttonId);
        if customButton is error {
            string fetchError = "Error while fetching the custom button!";
            log:printError(fetchError, customButton);
            return <http:InternalServerError>{
                body: {message: fetchError}
            };
        }
        if customButton is () {
            string notFoundError = "Custom button not found!";
            log:printError(notFoundError);
            return <http:NotFound>{
                body: {message: notFoundError}
            };
        }

        int|error? result = database:deleteCustomButton(buttonId);
        if result is error || result == () {
            string customError = "Error while deleting custom button!";
            log:printError(customError, result);
            return <http:InternalServerError>{
                body: {message: customError}
            };
        }
        if result == 0 {
            return http:NOT_FOUND;
        }

        return http:OK;
    }

    # Get trending contents.
    #
    # + ctx - Request context
    # + return - Trending contents or error
    resource function get trending\-contents(http:RequestContext ctx)
        returns types:ContentResponse[]|http:InternalServerError {

        string|error userEmail = ctx.getWithType(authorization:REQUESTED_BY_USER_EMAIL);
        if userEmail is error {
            return <http:InternalServerError>{body: constants:GET_USER_ID_ERROR};
        }
        string[]|error userGroups = ctx.getWithType(authorization:REQUESTED_BY_USER_ROLES);
        if userGroups is error {
            log:printError(constants:GET_USER_ROLE_ERROR, userGroups);
            return <http:InternalServerError>{
                body: {message: constants:GET_USER_ROLE_ERROR}
            };
        }
        boolean isUser = !authorization:hasPermission([authorization:authorizedRoles.adminRole], userGroups);

        string[]|error trendingContentNames = analytics:processTrendingContents(isUser);
        if trendingContentNames is error {
            string customError = "Error while processing trending contents";
            log:printError(customError, trendingContentNames);
            return <http:InternalServerError>{body: {message: customError}};
        }

        if trendingContentNames.length() == 0 {
            return [];
        }

        types:ContentResponse[]|error result = database:getTrendingContents(userEmail, trendingContentNames, isUser);

        if result is error {
            string customError = "Error while fetching trending contents";
            log:printError(customError, result);
            return <http:InternalServerError>{body: {message: customError}};
        }

        return result;
    }

    # Get one page of every content with where it lives, for the admin Content screen.
    #
    # + ctx - Request context
    # + search - Words to find in a title, a tag or an owner
    # + status - "published", "hidden", "review" or "mustread"
    # + area - A page path, such as /products/api: its contents and those under it
    # + contentId - One content, to read its admin row
    # + limit - Page size, 1 to 50
    # + offset - Items to skip
    # + return - The page with counts, or an error
    resource function get admin/contents(http:RequestContext ctx, string? search, string? status, string? area,
            int? contentId, int 'limit = 15, int offset = 0)
        returns database:AdminContentPage|http:Forbidden|http:BadRequest|http:InternalServerError {

        string[]|error userGroups = ctx.getWithType(authorization:REQUESTED_BY_USER_ROLES);
        if userGroups is error {
            log:printError(constants:GET_USER_ROLE_ERROR, userGroups);
            return <http:InternalServerError>{body: {message: constants:GET_USER_ROLE_ERROR}};
        }
        if !authorization:hasPermission([authorization:authorizedRoles.adminRole], userGroups) {
            log:printError(constants:UNAUTHORIZED_ACCESS_ERROR);
            return http:FORBIDDEN;
        }

        if 'limit < 1 || 'limit > MAX_ADMIN_CONTENTS_LIMIT || offset < 0 {
            return <http:BadRequest>{body: {message: "Page size must be 1 to " + MAX_ADMIN_CONTENTS_LIMIT.toString() + " and the offset not below 0."}};
        }
        if status is string && status != "" && status != "published" && status != "hidden" && status != "review" && status != "mustread" {
            return <http:BadRequest>{body: {message: "Status must be published, hidden, review or mustread."}};
        }
        if area is string && area != "" && (!area.startsWith("/") || area.length() > MAX_ADMIN_AREA_LENGTH) {
            return <http:BadRequest>{body: {message: "Area must be a page path, such as /products."}};
        }
        if search is string && search.length() > MAX_ADMIN_SEARCH_LENGTH {
            return <http:BadRequest>{body: {message: "The search is too long."}};
        }

        database:AdminContentPage|error page = database:getAdminContents({search, status, area, contentId, 'limit, offset});
        if page is error {
            string customError = "Error while fetching the contents";
            log:printError(customError, page);
            return <http:InternalServerError>{body: {message: customError}};
        }
        return page;
    }

    # Get the Home layout an admin published. 404 when none has been, so the app uses its default.
    #
    # + ctx - Request context
    # + return - The layout, or an error
    resource function get home\-layout(http:RequestContext ctx)
        returns types:HomeLayoutResponse|http:NotFound|http:InternalServerError {

        types:HomeLayoutResponse|error? found = database:getHomeLayout();
        if found is error {
            string customError = "Error while fetching the Home layout";
            log:printError(customError, found);
            return <http:InternalServerError>{body: {message: customError}};
        }
        if found is () {
            return <http:NotFound>{body: {message: "No Home layout has been published."}};
        }
        return found;
    }

    # Publish the Home layout for everyone, replacing the one before it (admin only).
    #
    # + ctx - Request context
    # + layout - The layout to publish
    # + basedOn - When the layout the admin started from was published ("none" if there was none); it is required, and if a
    # newer layout has been published since, nothing is saved and the answer is 409
    # + return - Success or an error
    resource function put admin/home\-layout(http:RequestContext ctx, types:HomeLayout layout, string? basedOn)
        returns http:Ok|http:Forbidden|http:BadRequest|http:Conflict|http:InternalServerError {

        string|error userEmail = ctx.getWithType(authorization:REQUESTED_BY_USER_EMAIL);
        if userEmail is error {
            log:printError(constants:GET_USER_ID_ERROR, userEmail);
            return <http:InternalServerError>{body: {message: constants:GET_USER_ID_ERROR}};
        }
        string[]|error userGroups = ctx.getWithType(authorization:REQUESTED_BY_USER_ROLES);
        if userGroups is error {
            log:printError(constants:GET_USER_ROLE_ERROR, userGroups);
            return <http:InternalServerError>{body: {message: constants:GET_USER_ROLE_ERROR}};
        }
        if !authorization:hasPermission([authorization:authorizedRoles.adminRole], userGroups) {
            log:printError(constants:UNAUTHORIZED_ACCESS_ERROR);
            return http:FORBIDDEN;
        }

        // The editor says which layout it started from, so a stale editor cannot overwrite a newer layout without being told.
        string? startedFrom = basedOn;
        if startedFrom is () || startedFrom.trim() == "" {
            return <http:BadRequest>{body: {message: "The editor did not say which Home layout it started from. Reload the Home layout, then make your changes again."}};
        }

        string? invalid = validateHomeLayout(layout);
        if invalid is string {
            log:printWarn("Refused a Home layout", reason = invalid);
            return <http:BadRequest>{body: {message: invalid}};
        }

        // A quick link or card must open a page that still exists: an editor opened before a page was deleted would otherwise bring it back.
        string[] pagePaths = [...layout.quick.extra];
        foreach types:HomeLayoutCard card in layout.today {
            string? cardPath = card.pagePath;
            if cardPath is string {
                pagePaths.push(cardPath);
            }
        }
        types:HomeLayoutBanner? banner = layout.banner;
        if banner is types:HomeLayoutBanner && banner.kind == "page" {
            string? bannerPath = banner.pagePath;
            if bannerPath is string {
                pagePaths.push(bannerPath);
            }
        }
        foreach string pagePath in pagePaths {
            boolean|error livePage = database:isLiveRoutePath(pagePath);
            if livePage is error {
                string customError = "Error while checking a page of the Home layout";
                log:printError(customError, livePage);
                return <http:InternalServerError>{body: {message: customError}};
            }
            if !livePage {
                return <http:BadRequest>{body: {message: "A quick link or card opens a page that doesn't exist any more. Remove it, then publish again."}};
            }
        }

        foreach types:HomeLayoutCard card in layout.today {
            types:HomeLayoutMaterial? material = card.material;
            if material is types:HomeLayoutMaterial {
                boolean|error live = database:isLiveContent(material.contentId);
                if live is error {
                    string customError = "Error while checking a card's material";
                    log:printError(customError, live);
                    return <http:InternalServerError>{body: {message: customError}};
                }
                if !live {
                    return <http:BadRequest>{body: {message: "A material card points at a content that doesn't exist."}};
                }
            }
        }
        if banner is types:HomeLayoutBanner && banner.kind == "material" {
            types:HomeLayoutMaterial? bannerMaterial = banner.material;
            if bannerMaterial is types:HomeLayoutMaterial {
                boolean|error live = database:isLiveContent(bannerMaterial.contentId);
                if live is error {
                    string customError = "Error while checking the banner's content";
                    log:printError(customError, live);
                    return <http:InternalServerError>{body: {message: customError}};
                }
                if !live {
                    return <http:BadRequest>{body: {message: "The banner points at a content that doesn't exist."}};
                }
            }
        }

        error? saved = database:saveHomeLayout(layout, userEmail.trim().toLowerAscii(), startedFrom);
        if saved is database:MissingHomePageError {
            return <http:BadRequest>{body: {message: "A quick link or card opens a page that doesn't exist any more. Remove it, then publish again."}};
        }
        if saved is database:StaleHomeLayoutError {
            return <http:Conflict>{body: {message: "Someone else published a newer Home layout. Load it again, then make your changes again."}};
        }
        if saved is error {
            string customError = "Error while publishing the Home layout";
            log:printError(customError, saved);
            return <http:InternalServerError>{body: {message: customError}};
        }
        return http:OK;
    }

    # List what Home shows for a page, section or content, so the admin is warned before it is deleted (admin only).
    # Give exactly one of routeId, sectionId or contentId.
    #
    # + ctx - Request context
    # + routeId - A page, counting its child pages and their contents
    # + sectionId - A section, counting its contents
    # + contentId - A content
    # + return - The quick links and cards that would be removed, or an error
    resource function get admin/home\-usage(http:RequestContext ctx, int? routeId, int? sectionId, int? contentId)
        returns types:HomeUsage|http:Forbidden|http:BadRequest|http:InternalServerError {

        string[]|error userGroups = ctx.getWithType(authorization:REQUESTED_BY_USER_ROLES);
        if userGroups is error {
            log:printError(constants:GET_USER_ROLE_ERROR, userGroups);
            return <http:InternalServerError>{body: {message: constants:GET_USER_ROLE_ERROR}};
        }
        if !authorization:hasPermission([authorization:authorizedRoles.adminRole], userGroups) {
            log:printError(constants:UNAUTHORIZED_ACCESS_ERROR);
            return http:FORBIDDEN;
        }

        int given = (routeId is int ? 1 : 0) + (sectionId is int ? 1 : 0) + (contentId is int ? 1 : 0);
        if given != 1 {
            return <http:BadRequest>{body: {message: "Give exactly one of routeId, sectionId or contentId."}};
        }

        string[]|error items = database:getHomeUsage(routeId, sectionId, contentId);
        if items is error {
            string customError = "Error while checking where Home uses this";
            log:printError(customError, items);
            return <http:InternalServerError>{body: {message: customError}};
        }
        return {items};
    }

    # Get the contents the current user last opened and verified viewing, newest first.
    #
    # + ctx - Request context
    # + 'limit - Number of contents to retrieve
    # + return - Recently viewed contents or error
    resource function get users/me/recently\-viewed(http:RequestContext ctx, int 'limit = 10)
        returns types:ContentResponse[]|http:InternalServerError {

        string|error userEmail = ctx.getWithType(authorization:REQUESTED_BY_USER_EMAIL);
        if userEmail is error {
            log:printError(constants:GET_USER_ID_ERROR, userEmail);
            return <http:InternalServerError>{body: {message: constants:GET_USER_ID_ERROR}};
        }

        string[]|error userGroups = ctx.getWithType(authorization:REQUESTED_BY_USER_ROLES);
        if userGroups is error {
            log:printError(constants:GET_USER_ROLE_ERROR, userGroups);
            return <http:InternalServerError>{
                body: {message: constants:GET_USER_ROLE_ERROR}
            };
        }
        boolean isUser = !authorization:hasPermission([authorization:authorizedRoles.adminRole], userGroups);

        int boundedLimit = 'limit < 1 ? 1 : ('limit > MAX_RECENTLY_VIEWED_LIMIT ? MAX_RECENTLY_VIEWED_LIMIT : 'limit);
        types:ContentResponse[]|error result = database:getRecentlyViewedContents(userEmail, boundedLimit, isUser);
        if result is error {
            string customError = "Error while fetching recently viewed contents";
            log:printError(customError, result);
            return <http:InternalServerError>{body: {message: customError}};
        }

        return result;
    }

    # Get the must-read contents, the most recently marked first.
    #
    # + ctx - Request context
    # + 'limit - Number of contents to retrieve
    # + offset - Number of contents to skip
    # + return - The must-read contents or error
    resource function get must\-reads(http:RequestContext ctx, int 'limit = 10, int offset = 0)
        returns types:ContentResponse[]|http:InternalServerError {

        string|error userEmail = ctx.getWithType(authorization:REQUESTED_BY_USER_EMAIL);
        if userEmail is error {
            log:printError(constants:GET_USER_ID_ERROR, userEmail);
            return <http:InternalServerError>{body: {message: constants:GET_USER_ID_ERROR}};
        }

        string[]|error userGroups = ctx.getWithType(authorization:REQUESTED_BY_USER_ROLES);
        if userGroups is error {
            log:printError(constants:GET_USER_ROLE_ERROR, userGroups);
            return <http:InternalServerError>{
                body: {message: constants:GET_USER_ROLE_ERROR}
            };
        }
        boolean isUser = !authorization:hasPermission([authorization:authorizedRoles.adminRole], userGroups);

        int boundedLimit = 'limit < 1 ? 1 : ('limit > MAX_MUST_READS_LIMIT ? MAX_MUST_READS_LIMIT : 'limit);
        types:ContentResponse[]|error result = database:getMustReadContents(userEmail, boundedLimit, offset < 0 ? 0 : offset, isUser);
        if result is error {
            string customError = "Error while fetching must-read contents";
            log:printError(customError, result);
            return <http:InternalServerError>{body: {message: customError}};
        }

        return result;
    }

    # Mark a content as a must-read (admin only). Marking one that already is changes nothing.
    #
    # + ctx - Request context
    # + contentId - Content ID
    # + return - Success or error responses
    resource function put contents/[int contentId]/must\-read(http:RequestContext ctx)
        returns http:Ok|http:Forbidden|http:NotFound|http:InternalServerError {

        return changeMustRead(ctx, contentId, true);
    }

    # Take a content off the must-reads (admin only). Taking off one that isn't marked changes nothing.
    #
    # + ctx - Request context
    # + contentId - Content ID
    # + return - Success or error responses
    resource function delete contents/[int contentId]/must\-read(http:RequestContext ctx)
        returns http:Ok|http:Forbidden|http:NotFound|http:InternalServerError {

        return changeMustRead(ctx, contentId, false);
    }

    # Get public visible testimonials.
    #
    # + ctx - Request context
    # + return - Visible testimonials or error
    resource function get testimonials(http:RequestContext ctx)
        returns database:CustomerTestimonial[]|http:InternalServerError {

        database:CustomerTestimonial[]|error result = database:getAllTestimonials();
        if result is error {
            string customError = "Error while fetching testimonials";
            log:printError(customError, result);
            return <http:InternalServerError>{body: {message: customError}};
        }

        return result;
    }

    # Create a new customer testimonial (admin only).
    #
    # + ctx - Request context
    # + testimonial - Testimonial create payload
    # + return - Success or error
    resource function post testimonials(http:RequestContext ctx, database:CustomerTestimonialCreatePayload testimonial)
        returns http:Created|http:BadRequest|http:Forbidden|http:InternalServerError {

        string[]|error userGroups = ctx.getWithType(authorization:REQUESTED_BY_USER_ROLES);
        if userGroups is error {
            log:printError(constants:GET_USER_ROLE_ERROR, userGroups);
            return <http:InternalServerError>{body: {message: constants:GET_USER_ROLE_ERROR}};
        }

        if !authorization:hasPermission([authorization:authorizedRoles.adminRole], userGroups) {
            log:printError(constants:UNAUTHORIZED_ACCESS_ERROR);
            return http:FORBIDDEN;
        }

        string|error userEmail = ctx.getWithType(authorization:REQUESTED_BY_USER_EMAIL);
        if userEmail is error {
            log:printError(constants:GET_USER_ID_ERROR, userEmail);
            return <http:InternalServerError>{body: {message: constants:GET_USER_ID_ERROR}};
        }

        int|error result = database:createTestimonial(testimonial, userEmail);
        if result is error {
            string customError = "Error while creating testimonial";
            log:printError(customError, result);
            return <http:InternalServerError>{body: {message: customError}};
        }

        return http:CREATED;
    }

    # Update a customer testimonial (admin only).
    #
    # + ctx - Request context
    # + id - Testimonial ID
    # + testimonial - Testimonial update payload
    # + return - Success or error
    resource function patch testimonials/[int id](http:RequestContext ctx,
            database:CustomerTestimonialUpdatePayload testimonial)
            returns http:Ok|http:NotFound|http:Forbidden|http:InternalServerError {

        string[]|error userGroups = ctx.getWithType(authorization:REQUESTED_BY_USER_ROLES);
        if userGroups is error {
            log:printError(constants:GET_USER_ROLE_ERROR, userGroups);
            return <http:InternalServerError>{body: {message: constants:GET_USER_ROLE_ERROR}};
        }

        if !authorization:hasPermission([authorization:authorizedRoles.adminRole], userGroups) {
            log:printError(constants:UNAUTHORIZED_ACCESS_ERROR);
            return http:FORBIDDEN;
        }

        string|error userEmail = ctx.getWithType(authorization:REQUESTED_BY_USER_EMAIL);
        if userEmail is error {
            log:printError(constants:GET_USER_ID_ERROR, userEmail);
            return <http:InternalServerError>{body: {message: constants:GET_USER_ID_ERROR}};
        }

        database:CustomerTestimonial|error? testimonials = database:getTestimonialById(id);
        if testimonials is error {
            string customError = "Error while checking testimonials existence";
            log:printError(customError, testimonials);
            return <http:InternalServerError>{body: {message: customError}};
        }

        if testimonials is () {
            return http:NOT_FOUND;
        }

        int|error? result = database:updateTestimonial(id, testimonial, userEmail);
        if result is error || result is () {
            string customError = "Error while updating testimonial";
            log:printError(customError, result);
            return <http:InternalServerError>{body: {message: customError}};
        }

        if result == 0 {
            return http:NOT_FOUND;
        }

        return http:OK;
    }

    # Delete a customer testimonial (admin only).
    #
    # + ctx - Request context
    # + id - Testimonial ID
    # + return - Success or error
    resource function delete testimonials/[int id](http:RequestContext ctx)
        returns http:Ok|http:NotFound|http:Forbidden|http:InternalServerError {

        string[]|error userGroups = ctx.getWithType(authorization:REQUESTED_BY_USER_ROLES);
        if userGroups is error {
            log:printError(constants:GET_USER_ROLE_ERROR, userGroups);
            return <http:InternalServerError>{body: {message: constants:GET_USER_ROLE_ERROR}};
        }

        if !authorization:hasPermission([authorization:authorizedRoles.adminRole], userGroups) {
            log:printError(constants:UNAUTHORIZED_ACCESS_ERROR);
            return http:FORBIDDEN;
        }

        database:CustomerTestimonial|error? testimonials = database:getTestimonialById(id);
        if testimonials is error {
            string customError = "Error while checking testimonial existence";
            log:printError(customError, testimonials);
            return <http:InternalServerError>{body: {message: customError}};
        }

        if testimonials is () {
            return http:NOT_FOUND;
        }

        int|error? result = database:deleteTestimonialById(id);
        if result is error || result is () {
            string customError = "Error while deleting testimonial";
            log:printError(customError, result);
            return <http:InternalServerError>{body: {message: customError}};
        }

        if result == 0 {
            return http:NOT_FOUND;
        }

        return http:OK;
    }
    
    # Get quizzes for the logged-in user. 
    #
    # + ctx - Request context
    # + return - Quiz list or error response
    resource function get users/me/quizzes(http:RequestContext ctx)
        returns database:Quiz[]|http:InternalServerError {

        string|error userEmail = ctx.getWithType(authorization:REQUESTED_BY_USER_EMAIL);
        if userEmail is error {
            log:printError(constants:GET_USER_ID_ERROR, userEmail);
            return <http:InternalServerError>{
                body: {message: constants:GET_USER_ID_ERROR}
            };
        }

        int|error? userId = database:getUserIdByUserEmail(userEmail);
        if userId is error {
            log:printError(constants:GET_USER_ID_ERROR, userId);
            return <http:InternalServerError>{
                body: {message: "Error fetching user ID"}
            };
        }

        if userId is () {
            return [];
        }

        string[]|error userGroups = ctx.getWithType(authorization:REQUESTED_BY_USER_ROLES);
        if userGroups is error {
            log:printError(constants:GET_USER_ROLE_ERROR, userGroups);
            return <http:InternalServerError>{
                body: {message: constants:GET_USER_ROLE_ERROR}
            };
        }

        database:Quiz[]|error result = database:getQuizzes(userId);
        if result is error {
            string customError = "Error while fetching quizzes";
            log:printError(customError, result);
            return <http:InternalServerError>{
                body: {message: customError}
            };
        }

        string|error offsetHeaderVal = ctx.getWithType(authorization:REQUESTED_BY_USER_TIMEZONE_OFFSET);
        string? offsetHeader = offsetHeaderVal is string ? offsetHeaderVal : ();

        foreach database:Quiz quiz in result {
            string|error converted = database:formatDueDateWithOffset(quiz.dueDate, offsetHeader);
            if converted is string {
                quiz.dueDate = converted;
            }
        }

        return result;
    }

    # Get all quizzes for admins.
    #
    # + ctx - Request context
    # + req - HTTP request
    # + return - Quiz list or error response
    resource function get quizzes(http:RequestContext ctx, http:Request req)
        returns database:Quiz[]|http:Forbidden|http:InternalServerError {

        string|error userEmail = ctx.getWithType(authorization:REQUESTED_BY_USER_EMAIL);
        if userEmail is error {
            log:printError(constants:GET_USER_ID_ERROR, userEmail);
            return <http:InternalServerError>{
                body: {message: constants:GET_USER_ID_ERROR}
            };
        }

        int|error? userId = database:getUserIdByUserEmail(userEmail);
        if userId is error {
            log:printError(constants:GET_USER_ID_ERROR, userId);
            return <http:InternalServerError>{
                body: {message: "Error fetching user ID"}
            };
        }

        if userId is () {
            return [];
        }

        string[]|error userGroups = ctx.getWithType(authorization:REQUESTED_BY_USER_ROLES);
        if userGroups is error {
            log:printError(constants:GET_USER_ROLE_ERROR, userGroups);
            return <http:InternalServerError>{
                body: {message: constants:GET_USER_ROLE_ERROR}
            };
        }

        if !authorization:hasPermission([authorization:authorizedRoles.adminRole], userGroups) {
            log:printError(constants:UNAUTHORIZED_ACCESS_ERROR);
            return <http:Forbidden>{
                body: {message: constants:UNAUTHORIZED_ACCESS_ERROR}
            };
        }

        database:Quiz[]|error result = database:getQuizzes();
        if result is error {
            string customError = "Error while fetching quizzes";
            log:printError(customError, result);
            return <http:InternalServerError>{
                body: {message: customError}
            };
        }

        string|error offsetHeaderVal = ctx.getWithType(authorization:REQUESTED_BY_USER_TIMEZONE_OFFSET);
        string? offsetHeader = offsetHeaderVal is string ? offsetHeaderVal : ();

        foreach database:Quiz quiz in result {
            string|error converted = database:formatDueDateWithOffset(quiz.dueDate, offsetHeader);
            if converted is string {
                quiz.dueDate = converted;
            }
        }

        return result;
    }

    # Create a quiz (admin only).
    #
    # + ctx - Request context
    # + quiz - Quiz payload
    # + return - Created, forbidden, or error response
    resource function post quizzes(http:RequestContext ctx, database:QuizCreatePayload quiz)
        returns http:Created|http:Forbidden|http:InternalServerError {

        string|error userEmail = ctx.getWithType(authorization:REQUESTED_BY_USER_EMAIL);
        if userEmail is error {
            log:printError(constants:GET_USER_ID_ERROR, userEmail);
            return <http:InternalServerError>{
                body: {message: constants:GET_USER_ID_ERROR}
            };
        }

        string[]|error userGroups = ctx.getWithType(authorization:REQUESTED_BY_USER_ROLES);
        if userGroups is error {
            log:printError(constants:GET_USER_ROLE_ERROR, userGroups);
            return <http:InternalServerError>{
                body: {message: constants:GET_USER_ROLE_ERROR}
            };
        }

        if !authorization:hasPermission([authorization:authorizedRoles.adminRole], userGroups) {
            log:printError(constants:UNAUTHORIZED_ACCESS_ERROR);
            return <http:Forbidden>{
                body: {message: constants:UNAUTHORIZED_ACCESS_ERROR}
            };
        }

        int|error result = database:createQuiz(quiz, userEmail);
        if result is error {
            string customError = "Error while creating quiz";
            log:printError(customError, result);
            return <http:InternalServerError>{
                body: {message: customError}
            };
        }

        return http:CREATED;
    }

    # Update a quiz (admin only).
    #
    # + ctx - Request context
    # + quizId - Quiz ID
    # + payload - Update payload
    # + return - OK, not found, bad request, forbidden, or error response
    resource function patch quizzes/[int quizId](http:RequestContext ctx, database:QuizUpdatePayload payload)
        returns http:InternalServerError|http:BadRequest|http:NotFound|http:Ok|http:Forbidden {

        string|error userEmail = ctx.getWithType(authorization:REQUESTED_BY_USER_EMAIL);
        if userEmail is error {
            log:printError(constants:GET_USER_ID_ERROR, userEmail);
            return <http:InternalServerError>{
                body: {message: constants:GET_USER_ID_ERROR}
            };
        }

        string[]|error userGroups = ctx.getWithType(authorization:REQUESTED_BY_USER_ROLES);
        if userGroups is error {
            log:printError(constants:GET_USER_ROLE_ERROR, userGroups);
            return <http:InternalServerError>{
                body: {message: constants:GET_USER_ROLE_ERROR}
            };
        }

        if !authorization:hasPermission([authorization:authorizedRoles.adminRole], userGroups) {
            log:printError(constants:UNAUTHORIZED_ACCESS_ERROR);
            return <http:Forbidden>{
                body: {message: constants:UNAUTHORIZED_ACCESS_ERROR}
            };
        }

        database:QuizStatus|error currentStatus = database:getQuizStatus(quizId);
        if currentStatus is error {
            string customError = "Error while fetching quiz status";
            log:printError(customError, currentStatus);
            return <http:InternalServerError>{
                body: {message: customError}
            };
        }

        // Block publishing if the target quiz is overdue
        if payload.status != () && payload.status.toString() == database:PUBLISHED.toString() {
            string? targetDueDateStr = ();
            
            if payload.dueDate != () {
                targetDueDateStr = payload.dueDate;
            } else {
                database:Quiz|error completeQuiz = database:getQuizById(quizId);
                if completeQuiz is database:Quiz {
                    targetDueDateStr = completeQuiz.dueDate;
                } else {
                    string dbError = "Error while fetching quiz details for validation";
                    log:printError(dbError, completeQuiz);
                    return <http:InternalServerError>{
                        body: {message: dbError}
                    };
                }
            }

            if targetDueDateStr is string && targetDueDateStr.trim() != "" {
                time:Utc|error dueUtc = time:utcFromString(targetDueDateStr);
                
                if dueUtc is error {
                    string parseError = "Invalid due date format. Please update the due date first.";
                    log:printError(parseError, dueUtc);
                    return <http:BadRequest>{
                        body: {message: parseError}
                    };
                }

                decimal diff = time:utcDiffSeconds(dueUtc, time:utcNow());
                if diff <= 0d {
                    return <http:BadRequest>{
                        body: {message: "Cannot publish an overdue quiz. Please update the due date to a future time first."}
                    };
                }
            }
        }

        // If currently PUBLISHED — only allow status changes in the payload, block everything else
        if currentStatus.toString() == database:PUBLISHED {
            boolean hasOtherFields =
                    payload.title != () ||
                    payload.description != () ||
                    payload.thumbnail != () ||
                    payload.passingScore != () ||
                    payload.dueDate != () ||
                    payload.questions != ();

            if hasOtherFields {
                return <http:BadRequest>{
                    body: {message: "Cannot edit a published quiz."}
                };
            }
        }

        int|error? result = database:updateQuiz(quizId, payload, userEmail);
        if result is error || result is () {
            string customError = "Error while updating quiz";
            log:printError(customError, result);
            return <http:InternalServerError>{body: {message: customError}};
        }

        if result == 0 {
            string notFoundError = "Quiz not found!";
            log:printError(notFoundError);
            return <http:NotFound>{
                body: {message: notFoundError}
            };
        }

        return http:OK;
    }

    # Assign users to a quiz.
    # Newly assigned users are notified by email.
    #
    # + ctx - Request context
    # + quizId - Quiz ID
    # + payload - User assignment payload
    # + return - OK, not found, forbidden, or error response
    resource function post quizzes/[int quizId]/assignees(http:RequestContext ctx,
            database:AssignUsersPayload payload)
        returns http:Ok|http:NotFound|http:Forbidden|http:InternalServerError|http:BadRequest {

        // OPTIMIZATION: Extracting pre-decoded user profile claims from the context.
        // Replaces the legacy, blocking external GraphQL HR service call (entity:getEmployee)
        authorization:UserProfile|error userProfile = ctx.getWithType(authorization:REQUESTED_BY_USER_PROFILE);
        if userProfile is error {
            log:printError(constants:GET_USER_PROFILE_ERROR, userProfile);
            return <http:InternalServerError> { 
                body: constants:USER_PROFILE_READ_ERROR
            };
        }

        string|error userEmail = ctx.getWithType(authorization:REQUESTED_BY_USER_EMAIL);
        if userEmail is error {
            log:printError(constants:GET_USER_ID_ERROR, userEmail);
            return <http:InternalServerError>{
                body: {message: constants:GET_USER_ID_ERROR}
            };
        }

        string[]|error userGroups = ctx.getWithType(authorization:REQUESTED_BY_USER_ROLES);
        if userGroups is error {
            log:printError(constants:GET_USER_ROLE_ERROR, userGroups);
            return <http:InternalServerError>{
                body: {message: constants:GET_USER_ROLE_ERROR}
            };
        }

        if !authorization:hasPermission([authorization:authorizedRoles.adminRole], userGroups) {
            log:printError(constants:UNAUTHORIZED_ACCESS_ERROR);
            return <http:Forbidden>{
                body: {message: constants:UNAUTHORIZED_ACCESS_ERROR}
            };
        }

        int[]|error currentAssignedUserIds = database:getAssignedUserIds(quizId);
        if currentAssignedUserIds is error {
            string customError = "Error fetching current assigned users";
            log:printError(customError, currentAssignedUserIds);
            return <http:InternalServerError>{
                body: {message: customError}
            };
        }

        entity:Employee employeeInfo = {
            workEmail: userEmail,
            firstName: userProfile.firstName,
            lastName: userProfile.lastName,
            department: userProfile.department,
            team: userProfile.team,
            subTeam: userProfile.subTeam,
            employeeThumbnail: userProfile.employeeThumbnail
        };


        int[] assignedUserIds = currentAssignedUserIds;
        int[] newlyAssignedUserIds = payload.userIds.filter(userId => assignedUserIds.indexOf(userId) is ());
        int|error? result = database:assignUsersToQuiz(quizId, payload.userIds, userEmail);
        if result is error || result is () {
            string customError = "Error while assigning users to quiz";
            log:printError(customError, result);
            return <http:InternalServerError>{
                body: {message: customError}
            };
        }

        if result == 0 {
            string notFoundError = "Quiz not found!";
            log:printError(notFoundError);
            return <http:NotFound>{
                body: {message: notFoundError}
            };
        }

        // Notify NEWLY assigned users
        if newlyAssignedUserIds.length() > 0 {
            database:Quiz|error quizDetails = database:getQuizById(quizId);
            if quizDetails is database:Quiz {
                foreach int userId in newlyAssignedUserIds {
                    types:User|error? user = database:getUserById(userId);
                    if user is types:User {
                        string userEmailAddress = user.email;
                        string emailSubject = string `${appName}: New Quiz - ${quizDetails.title}`;
                        string renderedTemplate = renderAppName(email:quizAssignmentTemplate, appName);
                        string timeLimitText = string `${payload.timeLimitMinutes} mins`;
                        string dueDateText = quizDetails.dueDate;
                        if dueDateText.length() >= 10 {
                            dueDateText = dueDateText.substring(0, 10);
                        }

                        string|error content = email:bindKeyValues(renderedTemplate,
                            {
                                "USER_NAME": string `${user.firstName}`,
                                "QUIZ_TITLE": quizDetails.title,
                                "DUE_DATE": dueDateText,
                                "TIME_LIMIT": timeLimitText,
                                "ASSIGNED_BY": employeeInfo.firstName + " " + employeeInfo.lastName,
                                "QUIZ_LINK": string `${frontendBaseUrl}/my-board?quizId=${quizId}`
                            });

                        if content is string {
                            error? emailResponse = email:sendEmail({
                                to: [userEmailAddress],
                                'from: email:emailServiceConfig.'from,
                                subject: emailSubject,
                                template: content
                            });
                            if emailResponse is error {
                                log:printError("Error sending quiz assignment email to " + userEmailAddress, emailResponse);
                            }
                        }
                    }
                }
            } else {
                log:printError("Error fetching quiz details", quizDetails);
            }
        }

        return http:OK;
    }

    # Get all answers for a quiz (admin and user view).
    #
    # + ctx - Request context
    # + quizId - Quiz ID
    # + isAdmin - Whether the user is requesting as an admin
    # + return - Answer list or error response
    resource function get quizzes/[int quizId]/answers(http:RequestContext ctx, boolean isAdmin = false)
            returns database:Answer[]|database:AnswerPublic[]|http:Forbidden|http:InternalServerError {

        string|error userEmail = ctx.getWithType(authorization:REQUESTED_BY_USER_EMAIL);
        if userEmail is error {
            log:printError(constants:GET_USER_ID_ERROR, userEmail);
            return <http:InternalServerError>{
                body: {message: constants:GET_USER_ID_ERROR}
            };
        }

        string[]|error userGroups = ctx.getWithType(authorization:REQUESTED_BY_USER_ROLES);
        if userGroups is error {
            log:printError(constants:GET_USER_ROLE_ERROR, userGroups);
            return <http:InternalServerError>{
                body: {message: constants:GET_USER_ROLE_ERROR}
            };
        }

        if isAdmin {
            if !authorization:hasPermission([authorization:authorizedRoles.adminRole], userGroups) {
                log:printError(constants:UNAUTHORIZED_ACCESS_ERROR);
                return <http:Forbidden>{body: {message: constants:UNAUTHORIZED_ACCESS_ERROR}};
            }

            database:Answer[]|error result = database:getAnswersByQuizId(quizId);
            if result is error {
                string customError = "Error while fetching answers";
                log:printError(customError, result);
                return <http:InternalServerError>{body: {message: customError}};
            }

            return result;

        } else {
            
            database:AnswerPublic[]|error result = database:getAnswersByQuizIdPublic(quizId);
            if result is error {
                string customError = "Error while fetching answers";
                log:printError(customError, result);
                return <http:InternalServerError>{body: {message: customError}};
            }

            return result;
        }
    }

    # Unassign users from a quiz.
    #
    # + ctx - Request context
    # + quizId - Quiz ID
    # + payload - User unassignment payload
    # + return - OK, not found, forbidden, or error response
    resource function delete quizzes/[int quizId]/assignees(http:RequestContext ctx,
            database:UnassignUsersPayload payload)
        returns http:Ok|http:NotFound|http:Forbidden|http:InternalServerError|http:BadRequest {

        string|error userEmail = ctx.getWithType(authorization:REQUESTED_BY_USER_EMAIL);
        if userEmail is error {
            log:printError(constants:GET_USER_ID_ERROR, userEmail);
            return <http:InternalServerError>{
                body: {message: constants:GET_USER_ID_ERROR}
            };
        }

        string[]|error userGroups = ctx.getWithType(authorization:REQUESTED_BY_USER_ROLES);
        if userGroups is error {
            log:printError(constants:GET_USER_ROLE_ERROR, userGroups);
            return <http:InternalServerError>{
                body: {message: constants:GET_USER_ROLE_ERROR}
            };
        }

        if !authorization:hasPermission([authorization:authorizedRoles.adminRole], userGroups) {
            log:printError(constants:UNAUTHORIZED_ACCESS_ERROR);
            return <http:Forbidden>{
                body: {message: constants:UNAUTHORIZED_ACCESS_ERROR}
            };
        }

        int[]|error currentAssignedUserIds = database:getAssignedUserIds(quizId);
        if currentAssignedUserIds is error {
            string customError = "Error fetching current assigned users";
            log:printError(customError, currentAssignedUserIds);
            return <http:InternalServerError>{
                body: {message: customError}
            };
        }

        int[] remainingUserIds = [];
        foreach int assignedUserId in currentAssignedUserIds {
            boolean shouldRemove = false;
            foreach int userId in payload.userIds {
                if userId == assignedUserId {
                    shouldRemove = true;
                    break;
                }
            }

            if !shouldRemove {
                remainingUserIds.push(assignedUserId);
            }
        }

        int|error? result = database:assignUsersToQuiz(quizId, remainingUserIds, userEmail);
        if result is error || result is () {
            string customError = "Error while unassigning users from quiz";
            log:printError(customError, result);
            return <http:InternalServerError>{
                body: {message: customError}
            };
        }

        if result == 0 {
            string notFoundError = "Quiz not found!";
            log:printError(notFoundError);
            return <http:NotFound>{
                body: {message: notFoundError}
            };
        }

        return http:OK;
    }

    # Delete a quiz (admin only).
    #
    # + ctx - Request context
    # + quizId - Quiz ID
    # + return - OK, not found, forbidden, or error response
    resource function delete quizzes/[int quizId](http:RequestContext ctx)
        returns http:Ok|http:NotFound|http:Forbidden|http:InternalServerError {

        string|error userEmail = ctx.getWithType(authorization:REQUESTED_BY_USER_EMAIL);
        if userEmail is error {
            log:printError(constants:GET_USER_ID_ERROR, userEmail);
            return <http:InternalServerError>{
                body: {message: constants:GET_USER_ID_ERROR}
            };
        }

        string[]|error userGroups = ctx.getWithType(authorization:REQUESTED_BY_USER_ROLES);
        if userGroups is error {
            log:printError(constants:GET_USER_ROLE_ERROR, userGroups);
            return <http:InternalServerError>{
                body: {message: constants:GET_USER_ROLE_ERROR}
            };
        }

        if !authorization:hasPermission([authorization:authorizedRoles.adminRole], userGroups) {
            log:printError(constants:UNAUTHORIZED_ACCESS_ERROR);
            return <http:Forbidden>{
                body: {message: constants:UNAUTHORIZED_ACCESS_ERROR}
            };
        }

        int|error? result = database:deleteQuiz(quizId);
        if result is error || result is () {
            string customError = "Error while deleting quiz";
            log:printError(customError, result);
            return <http:InternalServerError>{body: {message: customError}};
        }

        if result == 0 {
            string notFoundError = "Quiz not found!";
            log:printError(notFoundError);
            return <http:NotFound>{
                body: {message: notFoundError}
            };
        }

        return http:OK;
    }

    # Get all questions for a quiz.
    #
    # + ctx - Request context
    # + quizId - Quiz ID
    # + return - Question list or error response
    resource function get quizzes/[int quizId]/questions(http:RequestContext ctx)
        returns database:Question[]|http:InternalServerError {

        string|error userEmail = ctx.getWithType(authorization:REQUESTED_BY_USER_EMAIL);
        if userEmail is error {
            log:printError(constants:GET_USER_ID_ERROR, userEmail);
            return <http:InternalServerError>{
                body: {message: constants:GET_USER_ID_ERROR}
            };
        }

        string[]|error userGroups = ctx.getWithType(authorization:REQUESTED_BY_USER_ROLES);
        if userGroups is error {
            log:printError(constants:GET_USER_ROLE_ERROR, userGroups);
            return <http:InternalServerError>{
                body: {message: constants:GET_USER_ROLE_ERROR}
            };
        }

        database:Question[]|error result = database:getQuestionsByQuizId(quizId);
        if result is error {
            string customError = "Error while fetching questions";
            log:printError(customError, result);
            return <http:InternalServerError>{body: {message: customError}};
        }

        return result;
    }

    # Create a question (admin only).
    #
    # + ctx - Request context
    # + quizId - Quiz ID
    # + payload - Question payload
    # + return - Created, forbidden, or error response
    resource function post quizzes/[int quizId]/questions(http:RequestContext ctx,
            database:QuestionCreatePayload payload)
        returns http:Created|http:Forbidden|http:InternalServerError {

        string|error userEmail = ctx.getWithType(authorization:REQUESTED_BY_USER_EMAIL);
        if userEmail is error {
            log:printError(constants:GET_USER_ID_ERROR, userEmail);
            return <http:InternalServerError>{
                body: {message: constants:GET_USER_ID_ERROR}
            };
        }

        string[]|error userGroups = ctx.getWithType(authorization:REQUESTED_BY_USER_ROLES);
        if userGroups is error {
            log:printError(constants:GET_USER_ROLE_ERROR, userGroups);
            return <http:InternalServerError>{
                body: {message: constants:GET_USER_ROLE_ERROR}
            };
        }

        if !authorization:hasPermission([authorization:authorizedRoles.adminRole], userGroups) {
            log:printError(constants:UNAUTHORIZED_ACCESS_ERROR);
            return <http:Forbidden>{
                body: {message: constants:UNAUTHORIZED_ACCESS_ERROR}
            };
        }

        int|error result = database:createQuestion(quizId, payload, userEmail);
        if result is error {
            string customError = "Error while creating question";
            log:printError(customError, result);
            return <http:InternalServerError>{body: {message: customError}};
        }

        return http:CREATED;
    }

    # Update a question (admin only).
    #
    # + ctx - Request context
    # + quizId - Quiz ID
    # + questionId - Question ID
    # + payload - Update payload
    # + return - OK, not found, forbidden, or error response
    resource function patch quizzes/[int quizId]/questions/[int questionId](http:RequestContext ctx,
            database:QuestionUpdatePayload payload)
        returns http:Ok|http:NotFound|http:Forbidden|http:InternalServerError {

        string|error userEmail = ctx.getWithType(authorization:REQUESTED_BY_USER_EMAIL);
        if userEmail is error {
            log:printError(constants:GET_USER_ID_ERROR, userEmail);
            return <http:InternalServerError>{
                body: {message: constants:GET_USER_ID_ERROR}
            };
        }

        string[]|error userGroups = ctx.getWithType(authorization:REQUESTED_BY_USER_ROLES);
        if userGroups is error {
            log:printError(constants:GET_USER_ROLE_ERROR, userGroups);
            return <http:InternalServerError>{
                body: {message: constants:GET_USER_ROLE_ERROR}
            };
        }

        if !authorization:hasPermission([authorization:authorizedRoles.adminRole], userGroups) {
            log:printError(constants:UNAUTHORIZED_ACCESS_ERROR);
            return <http:Forbidden>{
                body: {message: constants:UNAUTHORIZED_ACCESS_ERROR}
            };
        }

        database:Question|error? question = database:getQuestionById(questionId);
        if question is error {
            string customError = "Error while fetching question";
            log:printError(customError, question);
            return <http:InternalServerError>{body: {message: customError}};
        }

        if question is () || question.quizId != quizId {
            string notFoundError = "Question not found!";
            log:printError(notFoundError);
            return <http:NotFound>{
                body: {message: notFoundError}
            };
        }

        int|error? result = database:updateQuestion(questionId, payload, userEmail);
        if result is error || result is () {
            string customError = "Error while updating question";
            log:printError(customError, result);
            return <http:InternalServerError>{body: {message: customError}};
        }

        if result == 0 {
            string notFoundError = "Question not found!";
            log:printError(notFoundError);
            return <http:NotFound>{
                body: {message: notFoundError}
            };
        }
        return http:OK;
    }

    # Delete a question (admin only).
    #
    # + ctx - Request context
    # + quizId - Quiz ID
    # + questionId - Question ID
    # + return - OK, not found, forbidden, or error response
    resource function delete quizzes/[int quizId]/questions/[int questionId](http:RequestContext ctx)
        returns http:Ok|http:NotFound|http:Forbidden|http:BadRequest|http:InternalServerError {

        string|error userEmail = ctx.getWithType(authorization:REQUESTED_BY_USER_EMAIL);
        if userEmail is error {
            log:printError(constants:GET_USER_ID_ERROR, userEmail);
            return <http:InternalServerError>{
                body: {message: constants:GET_USER_ID_ERROR}
            };
        }

        string[]|error userGroups = ctx.getWithType(authorization:REQUESTED_BY_USER_ROLES);
        if userGroups is error {
            log:printError(constants:GET_USER_ROLE_ERROR, userGroups);
            return <http:InternalServerError>{
                body: {message: constants:GET_USER_ROLE_ERROR}
            };
        }

        if !authorization:hasPermission([authorization:authorizedRoles.adminRole], userGroups) {
            log:printError(constants:UNAUTHORIZED_ACCESS_ERROR);
            return <http:Forbidden>{
                body: {message: constants:UNAUTHORIZED_ACCESS_ERROR}
            };
        }

        database:Question|error? question = database:getQuestionById(questionId);
        if question is error {
            string customError = "Error while fetching question";
            log:printError(customError, question);
            return <http:InternalServerError>{body: {message: customError}};
        }

        if question is () || question.quizId != quizId {
            string notFoundError = "Question not found!";
            log:printError(notFoundError);
            return <http:NotFound>{
                body: {message: notFoundError}
            };
        }

        database:QuizStatus|error currentStatus = database:getQuizStatus(quizId);
        if currentStatus is error {
            string customError = "Error while fetching quiz status";
            log:printError(customError, currentStatus);
            return <http:InternalServerError>{
                body: {message: customError}
            };
        }

        int|error? result = database:deleteQuestion(questionId);
        if result is error || result is () {
            string customError = "Error while deleting question";
            log:printError(customError, result);
            return <http:InternalServerError>{
                body: {message: customError}
            };
        }

        if result == 0 {
            string notFoundError = "Question not found!";
            log:printError(notFoundError);
            return <http:NotFound>{
                body: {message: notFoundError}
            };
        }

        return http:OK;
    }

    # Create an answer option (admin only).
    #
    # + ctx - Request context
    # + questionId - Question ID
    # + payload - Answer payload
    # + return - Created, forbidden, or error response
    resource function post questions/[int questionId]/answers(http:RequestContext ctx, database:AnswerPayload payload)
        returns http:Created|http:Forbidden|http:InternalServerError {

        string|error userEmail = ctx.getWithType(authorization:REQUESTED_BY_USER_EMAIL);
        if userEmail is error {
            log:printError(constants:GET_USER_ID_ERROR, userEmail);
            return <http:InternalServerError>{
                body: {message: constants:GET_USER_ID_ERROR}
            };
        }

        string[]|error userGroups = ctx.getWithType(authorization:REQUESTED_BY_USER_ROLES);
        if userGroups is error {
            log:printError(constants:GET_USER_ROLE_ERROR, userGroups);
            return <http:InternalServerError>{
                body: {message: constants:GET_USER_ROLE_ERROR}
            };
        }

        if !authorization:hasPermission([authorization:authorizedRoles.adminRole], userGroups) {
            log:printError(constants:UNAUTHORIZED_ACCESS_ERROR);
            return <http:Forbidden>{
                body: {message: constants:UNAUTHORIZED_ACCESS_ERROR}
            };
        }

        int|error result = database:createAnswer(questionId, payload, userEmail);
        if result is error {
            string customError = "Error while creating answer";
            log:printError(customError, result);
            return <http:InternalServerError>{
                body: {message: customError}
            };
        }

        return http:CREATED;
    }

    # Update an answer option (admin only).
    #
    # + ctx - Request context
    # + questionId - Question ID
    # + answerId - Answer ID
    # + payload - Update payload
    # + return - OK, not found, forbidden, or error response
    resource function patch questions/[int questionId]/answers/[int answerId](http:RequestContext ctx,
            database:UpdateAnswerPayload payload)
        returns http:Ok|http:NotFound|http:Forbidden|http:InternalServerError {

        string|error userEmail = ctx.getWithType(authorization:REQUESTED_BY_USER_EMAIL);
        if userEmail is error {
            log:printError(constants:GET_USER_ID_ERROR, userEmail);
            return <http:InternalServerError>{
                body: {message: constants:GET_USER_ID_ERROR}
            };
        }

        string[]|error userGroups = ctx.getWithType(authorization:REQUESTED_BY_USER_ROLES);
        if userGroups is error {
            log:printError(constants:GET_USER_ROLE_ERROR, userGroups);
            return <http:InternalServerError>{
                body: {message: constants:GET_USER_ROLE_ERROR}
            };
        }

        if !authorization:hasPermission([authorization:authorizedRoles.adminRole], userGroups) {
            log:printError(constants:UNAUTHORIZED_ACCESS_ERROR);
            return <http:Forbidden>{
                body: {message: constants:UNAUTHORIZED_ACCESS_ERROR}
            };
        }

        database:Answer|error? answer = database:getAnswerById(answerId);
        if answer is error {
            string customError = "Error while fetching answer";
            log:printError(customError, answer);
            return <http:InternalServerError>{body: {message: customError}};
        }

        if answer is () || answer.questionId != questionId {
            string notFoundError = "Answer not found!";
            log:printError(notFoundError);
            return <http:NotFound>{
                body: {message: notFoundError}
            };
        }

        int|error? result = database:updateAnswer(answerId, payload, userEmail);
        if result is error || result is () {
            string customError = "Error while updating answer";
            log:printError(customError, result);
            return <http:InternalServerError>{
                body: {message: customError}
            };
        }

        if result == 0 {
            string notFoundError = "Answer not found!";
            log:printError(notFoundError);
            return <http:NotFound>{
                body: {message: notFoundError}
            };
        }

        return http:OK;
    }

    # Delete an answer option (admin only).
    #
    # + ctx - Request context
    # + questionId - Question ID
    # + answerId - Answer ID
    # + return - OK, not found, forbidden, or error response
    resource function delete questions/[int questionId]/answers/[int answerId](http:RequestContext ctx)
        returns http:Ok|http:NotFound|http:Forbidden|http:BadRequest|http:InternalServerError {

        string|error userEmail = ctx.getWithType(authorization:REQUESTED_BY_USER_EMAIL);
        if userEmail is error {
            log:printError(constants:GET_USER_ID_ERROR, userEmail);
            return <http:InternalServerError>{
                body: {message: constants:GET_USER_ID_ERROR}
            };
        }

        string[]|error userGroups = ctx.getWithType(authorization:REQUESTED_BY_USER_ROLES);
        if userGroups is error {
            log:printError(constants:GET_USER_ROLE_ERROR, userGroups);
            return <http:InternalServerError>{
                body: {message: constants:GET_USER_ROLE_ERROR}
            };
        }

        if !authorization:hasPermission([authorization:authorizedRoles.adminRole], userGroups) {
            log:printError(constants:UNAUTHORIZED_ACCESS_ERROR);
            return <http:Forbidden>{
                body: {message: constants:UNAUTHORIZED_ACCESS_ERROR}
            };
        }

        database:Answer|error? answer = database:getAnswerById(answerId);
        if answer is error {
            string customError = "Error while fetching answer";
            log:printError(customError, answer);
            return <http:InternalServerError>{body: {message: customError}};
        }

        if answer is () || answer.questionId != questionId {
            string notFoundError = "Answer not found!";
            log:printError(notFoundError);
            return <http:NotFound>{
                body: {message: notFoundError}
            };
        }

        database:QuizStatus|error? currentStatus = database:getQuizStatusByAnswerId(answerId);
        if currentStatus is database:PUBLISHED {
            string errorMessage = "Published quizzes cannot be modified!";
            return <http:BadRequest>{
                body: {message: errorMessage}
            };

        } else if currentStatus is error {
            string customError = "Error while fetching quiz status";
            log:printError(customError, currentStatus);
            return <http:InternalServerError>{
                body: {message: customError}
            };
        }

        int|error? result = database:deleteAnswer(answerId);
        if result is error || result is () {
            string customError = "Error while deleting answer";
            log:printError(customError, result);
            return <http:InternalServerError>{
                body: {message: customError}
            };
        }

        if result == 0 {
            string notFoundError = "Answer not found!";
            log:printError(notFoundError);
            return <http:NotFound>{
                body: {message: notFoundError}
            };
        }
        return http:OK;
    }

    # Submit answers for a quiz.
    #
    # + ctx - Request context
    # + quizId - Quiz ID
    # + answers - Submitted answers
    # + return - OK or error response
    resource function post quizzes/[int quizId]/submissions(http:RequestContext ctx,
            database:UserAnswerPayload[] answers) returns http:Ok|http:Forbidden|http:InternalServerError {

        string|error userEmail = ctx.getWithType(authorization:REQUESTED_BY_USER_EMAIL);
        if userEmail is error {
            log:printError(constants:GET_USER_ID_ERROR, userEmail);
            return <http:InternalServerError>{
                body: {message: constants:GET_USER_ID_ERROR}
            };
        }

        string[]|error userGroups = ctx.getWithType(authorization:REQUESTED_BY_USER_ROLES);
        if userGroups is error {
            log:printError(constants:GET_USER_ROLE_ERROR, userGroups);
            return <http:InternalServerError>{
                body: {message: constants:GET_USER_ROLE_ERROR}
            };
        }

        int|error? userId = database:getUserIdByUserEmail(userEmail);
        if userId == () {
            string notFoundError = "User not found";
            log:printError(notFoundError);
            return <http:InternalServerError>{
                body: {message: notFoundError}
            };
        }

        if userId is error {
            string customError = "Error fetching user ID";
            log:printError(customError, userId);
            return <http:InternalServerError>{
                body: {message: customError}
            };
        }

        int[]|error assignedIds = database:getAssignedUserIds(quizId);
        if assignedIds is error || assignedIds.indexOf(userId) is () {
            string forbiddenError = "You are not assigned to this quiz";
            log:printError(forbiddenError);
            return <http:Forbidden>{
                body: {message: forbiddenError}
            };
        }

        int|error result = database:submitQuizAnswers(quizId, userId, answers);
        if result is error {
            string customError = "Error while submitting quiz";
            log:printError(customError, result);
            return <http:InternalServerError>{
                body: {message: customError}
            };
        }

        return http:OK;
    }

    # Get the calling user's result for a quiz.
    # Includes submitted answers with correctness and ref_links only if the user failed.
    #
    # + ctx - Request context
    # + quizId - Quiz ID
    # + return - Quiz result, not found, or error response
    resource function get quizzes/[int quizId]/results/me(http:RequestContext ctx)
        returns database:QuizResult|http:NotFound|http:InternalServerError {

        string|error userEmail = ctx.getWithType(authorization:REQUESTED_BY_USER_EMAIL);
        if userEmail is error {
            log:printError(constants:GET_USER_ID_ERROR, userEmail);
            return <http:InternalServerError>{
                body: {message: constants:GET_USER_ID_ERROR}
            };
        }

        string[]|error userGroups = ctx.getWithType(authorization:REQUESTED_BY_USER_ROLES);
        if userGroups is error {
            log:printError(constants:GET_USER_ROLE_ERROR, userGroups);
            return <http:InternalServerError>{
                body: {message: constants:GET_USER_ROLE_ERROR}
            };
        }

        database:QuizResult|error? result = database:getUserQuizResult(quizId, userEmail);
        if result is () {
            string notFoundError = "No submission found for this user";
            log:printError(notFoundError);
            return <http:NotFound>{
                body: {message: notFoundError}
            };
        }
        if result is error {
            string customError = "Error while fetching quiz result";
            log:printError(customError, result);
            return <http:InternalServerError>{
                body: {message: customError}
            };
        }

        return result;
    }

    # Get per-user summary analytics for a quiz (admin only).
    #
    # + ctx - Request context
    # + quizId - Quiz ID
    # + return - Analytics list, forbidden, or error response
    resource function get quizzes/[int quizId]/analytics(http:RequestContext ctx)
        returns database:UserQuizAnalytics[]|http:Forbidden|http:InternalServerError {

        string|error userEmail = ctx.getWithType(authorization:REQUESTED_BY_USER_EMAIL);
        if userEmail is error {
            log:printError(constants:GET_USER_ID_ERROR, userEmail);
            return <http:InternalServerError>{
                body: {message: constants:GET_USER_ID_ERROR}
            };
        }

        string[]|error userGroups = ctx.getWithType(authorization:REQUESTED_BY_USER_ROLES);
        if userGroups is error {
            log:printError(constants:GET_USER_ROLE_ERROR, userGroups);
            return <http:InternalServerError>{
                body: {message: constants:GET_USER_ROLE_ERROR}
            };
        }

        if !authorization:hasPermission([authorization:authorizedRoles.adminRole], userGroups) {
            log:printError(constants:UNAUTHORIZED_ACCESS_ERROR);
            return <http:Forbidden>{
                body: {message: constants:UNAUTHORIZED_ACCESS_ERROR}
            };
        }

        database:UserQuizAnalytics[]|error result = database:getQuizAnalytics(quizId);
        if result is error {
            string customError = "Error while fetching analytics";
            log:printError(customError, result);
            return <http:InternalServerError>{
                body: {message: customError}
            };
        }

        return result;
    }

    # Get a specific user's submitted answers for a quiz (admin-only).
    #
    # + ctx - Request context
    # + quizId - Quiz ID
    # + userId - User ID
    # + return - Drill-down data, forbidden, or error response
    resource function get quizzes/[int quizId]/submissions/[int userId](http:RequestContext ctx)
        returns database:UserAnswerDrillDown|http:Forbidden|http:InternalServerError {

        string|error userEmail = ctx.getWithType(authorization:REQUESTED_BY_USER_EMAIL);
        if userEmail is error {
            log:printError(constants:GET_USER_ID_ERROR, userEmail);
            return <http:InternalServerError>{
                body: {message: constants:GET_USER_ID_ERROR}
            };
        }

        string[]|error userGroups = ctx.getWithType(authorization:REQUESTED_BY_USER_ROLES);
        if userGroups is error {
            log:printError(constants:GET_USER_ROLE_ERROR, userGroups);
            return <http:InternalServerError>{
                body: {message: constants:GET_USER_ROLE_ERROR}
            };
        }

        if !authorization:hasPermission([authorization:authorizedRoles.adminRole], userGroups) {
            log:printError(constants:UNAUTHORIZED_ACCESS_ERROR);
            return <http:Forbidden>{
                body: {message: constants:UNAUTHORIZED_ACCESS_ERROR}
            };
        }

        database:SubmittedAnswer[]|error answers = database:getUserSubmittedAnswers(quizId, userId);
        if answers is error {
            string customError = "Error while fetching user answers";
            log:printError(customError, answers);
            return <http:InternalServerError>{
                body: {message: customError}
            };
        }

        database:UserFeedback|error? feedback = database:getUserFeedback(quizId, userId);
        if feedback is error {
            string customError = "Error while fetching user feedback";
            log:printError(customError, feedback);
            return <http:InternalServerError>{
                body: {message: customError}
            };
        }

        return {answers: answers, feedback: feedback};
    }

    # Get all feedback submissions for a quiz (admin only).
    #
    # + ctx - Request context
    # + quizId - Quiz ID
    # + return - Feedback list, forbidden, or error response
    resource function get quizzes/[int quizId]/feedback(http:RequestContext ctx)
        returns database:Feedback[]|http:Forbidden|http:InternalServerError {

        string|error userEmail = ctx.getWithType(authorization:REQUESTED_BY_USER_EMAIL);
        if userEmail is error {
            log:printError(constants:GET_USER_ID_ERROR, userEmail);
            return <http:InternalServerError>{
                body: {message: constants:GET_USER_ID_ERROR}
            };
        }

        string[]|error userGroups = ctx.getWithType(authorization:REQUESTED_BY_USER_ROLES);
        if userGroups is error {
            log:printError(constants:GET_USER_ROLE_ERROR, userGroups);
            return <http:InternalServerError>{
                body: {message: constants:GET_USER_ROLE_ERROR}
            };
        }
        
        if !authorization:hasPermission([authorization:authorizedRoles.adminRole], userGroups) {
            log:printError(constants:UNAUTHORIZED_ACCESS_ERROR);
            return <http:Forbidden>{
                body: {message: constants:UNAUTHORIZED_ACCESS_ERROR}
            };
        }

        database:Feedback[]|error result = database:getAllFeedbackForQuiz(quizId);
        if result is error {
            string customError = "Error while fetching feedback";
            log:printError(customError, result);
            return <http:InternalServerError>{
                body: {message: customError}
            };
        }

        return result;
    }

    # Validates an external URL for security, availability, and embed layout safety.
    #
    # + url - The target website link sent as a query parameter from the React frontend
    # + return - Returns a 200 OK containing the link analysis report, or a 400 Bad Request if syntax is invalid
    resource function get verify\-preview(string url) returns types:PreviewStatusResponse|http:BadRequest {

        if (!url.startsWith("http://") && !url.startsWith("https://")) {
            return <http:BadRequest>{
                body: { message: "Invalid scheme layout. URL must start with http:// or https://" }
            };
        }

        // Only public addresses are visited: not this machine, other services, private networks or the cloud machine's own settings.
        if !isSafeToVisit(url) {
            return <types:PreviewStatusResponse>{
                body: { status: "BROKEN", reason: "This address can't be checked." }
            };
        }

        // Redirects stay off on purpose: following one would be a way to reach an internal address after the check above. Do not enable them.
        http:Client|error targetClient = new (url, {
            timeout: 15.0,
            followRedirects: {enabled: false}
        });

        if targetClient is error {
            return <types:PreviewStatusResponse>{
                body: { status: "BROKEN", reason: "Client Initialization Failure (ClientInitializationError)" }
            };
        }

        http:Response|error response = targetClient->head("");

        if response is error {
            response = targetClient->get("");
        } else if (response.statusCode == 405 || response.statusCode == 400) {
            response = targetClient->get("");
        }

        if response is error {
            if response is http:IdleTimeoutError {
                return <types:PreviewStatusResponse>{
                    body: { status: "BROKEN", reason: "InitializationInboundConnectTimeoutError - Remote Host Offline (Timeout)" }
                };
            } else {
                return <types:PreviewStatusResponse>{
                    body: { status: "BROKEN", reason: "The site could not be reached." }
                };
            }
        }

        int statusCode = response.statusCode;
        if (statusCode == 404) {
            return <types:PreviewStatusResponse>{
                body: { status: "BROKEN", reason: "Resource Path Not Found (404)" }
            };
        } 
        else if (statusCode >= 500) {
            return <types:PreviewStatusResponse>{
                body: { status: "BROKEN", reason: "Target Application Code Crashed (500)" }
            };
        } 
        else if (statusCode >= 400) {
            return <types:PreviewStatusResponse>{
                body: { status: "BROKEN", reason: "Unexpected Server Status: " + statusCode.toString() }
            };
        }

        string|error xFrameOptions = response.getHeader("X-Frame-Options");
        if xFrameOptions is string {
            string upperHeader = xFrameOptions.toUpperAscii();
            if (upperHeader == "DENY" || upperHeader == "SAMEORIGIN") {
                return <types:PreviewStatusResponse>{
                    body: { status: "RESTRICTED", reason: "Embedding is blocked by the site (X-Frame-Options)" }
                };
            }
        }

        string|error csp = response.getHeader("Content-Security-Policy");
        if csp is string {
            if (csp.includes("frame-ancestors")) {
                return <types:PreviewStatusResponse>{
                    body: { status: "RESTRICTED", reason: "Embedding restricted via Content-Security-Policy rules" }
                };
            }
        }

        return <types:PreviewStatusResponse>{
            body: { status: "SUCCESS", reason: "URL is healthy and safe to embed" }
        };
    }

    # List products in display order. Sales Admins also get drafts.
    #
    # + ctx - Request context
    # + return - Products, or an Internal Server Error
    resource function get products(http:RequestContext ctx) returns types:Product[]|http:InternalServerError {
        boolean|error isAdmin = authorization:isSalesAdmin(ctx);
        if isAdmin is error {
            log:printError(constants:GET_USER_ROLE_ERROR, isAdmin);
            return <http:InternalServerError>{body: {message: constants:GET_USER_ROLE_ERROR}};
        }

        types:Product[]|error products = database:getProducts(!isAdmin);
        if products is error {
            string customError = "Error while fetching products";
            log:printError(customError, products);
            return <http:InternalServerError>{body: {message: customError}};
        }
        return products;
    }

    # Get one product by its code. A draft is visible only to Sales Admins.
    #
    # + code - Product code
    # + ctx - Request context
    # + return - The product, Not Found, or an Internal Server Error
    resource function get products/[string code](http:RequestContext ctx)
            returns types:Product|http:NotFound|http:InternalServerError {
        if !types:isValidCode(code) {
            return <http:NotFound>{body: {message: "Product not found"}};
        }
        boolean|error isAdmin = authorization:isSalesAdmin(ctx);
        if isAdmin is error {
            log:printError(constants:GET_USER_ROLE_ERROR, isAdmin);
            return <http:InternalServerError>{body: {message: constants:GET_USER_ROLE_ERROR}};
        }

        types:Product|error? product = database:getProductByCode(code, !isAdmin);
        if product is error {
            string customError = "Error while fetching the product";
            log:printError(customError, product, code = code);
            return <http:InternalServerError>{body: {message: customError}};
        }
        if product is () {
            return <http:NotFound>{body: {message: "Product not found"}};
        }
        return product;
    }

    # List topics in display order. Sales Admins also get drafts.
    #
    # + ctx - Request context
    # + return - Topics, or an Internal Server Error
    resource function get topics(http:RequestContext ctx) returns types:Topic[]|http:InternalServerError {
        boolean|error isAdmin = authorization:isSalesAdmin(ctx);
        if isAdmin is error {
            log:printError(constants:GET_USER_ROLE_ERROR, isAdmin);
            return <http:InternalServerError>{body: {message: constants:GET_USER_ROLE_ERROR}};
        }

        types:Topic[]|error topics = database:getTopics(!isAdmin);
        if topics is error {
            string customError = "Error while fetching topics";
            log:printError(customError, topics);
            return <http:InternalServerError>{body: {message: customError}};
        }
        return topics;
    }

    # Get a product's sales journey: every stage in order, each with its items in order.
    # Deleted items are left out, and so are hidden ones unless the caller is a Sales Admin.
    # A draft product's journey is visible only to Sales Admins.
    #
    # + code - Product code
    # + ctx - Request context
    # + return - The journey, Not Found, or an Internal Server Error
    resource function get products/[string code]/journey(http:RequestContext ctx)
            returns types:Journey|http:NotFound|http:InternalServerError {
        if !types:isValidCode(code) {
            return <http:NotFound>{body: {message: "Product not found"}};
        }
        boolean|error isAdmin = authorization:isSalesAdmin(ctx);
        if isAdmin is error {
            log:printError(constants:GET_USER_ROLE_ERROR, isAdmin);
            return <http:InternalServerError>{body: {message: constants:GET_USER_ROLE_ERROR}};
        }

        types:Journey|error? journey = database:getJourney(code, !isAdmin);
        if journey is error {
            string customError = "Error while fetching the journey";
            log:printError(customError, journey, code = code);
            return <http:InternalServerError>{body: {message: customError}};
        }
        if journey is () {
            return <http:NotFound>{body: {message: "Product not found"}};
        }
        return journey;
    }

    # Get a page of a product's Library items: everything in the Library that belongs to the product,
    # newest first. Deleted items are left out, and so are hidden ones unless the caller is a Sales Admin.
    # A draft product's content is visible only to Sales Admins.
    #
    # + code - Product code
    # + 'limit - Items on a page, at most 100
    # + offset - Items to skip
    # + ctx - Request context
    # + return - The page, or an error response
    resource function get products/[string code]/contents(http:RequestContext ctx, int 'limit = 24, int offset = 0)
            returns types:ProductContents|http:BadRequest|http:NotFound|http:InternalServerError {
        if !types:isValidCode(code) {
            return <http:NotFound>{body: {message: "Product not found"}};
        }
        if 'limit < 1 || 'limit > types:MAX_PRODUCT_CONTENTS_PAGE || offset < 0 {
            return <http:BadRequest>{body: {message: string `limit must be 1 to ${types:MAX_PRODUCT_CONTENTS_PAGE} and offset 0 or more`}};
        }
        boolean|error isAdmin = authorization:isSalesAdmin(ctx);
        if isAdmin is error {
            log:printError(constants:GET_USER_ROLE_ERROR, isAdmin);
            return <http:InternalServerError>{body: {message: constants:GET_USER_ROLE_ERROR}};
        }

        types:ProductContents|error? page = database:getProductContents(code, !isAdmin, 'limit, offset);
        if page is error {
            string customError = "Error while fetching the product's content";
            log:printError(customError, page, code = code);
            return <http:InternalServerError>{body: {message: customError}};
        }
        if page is () {
            return <http:NotFound>{body: {message: "Product not found"}};
        }
        return page;
    }

    # Change a stage's text and settings. Sales Admin only. A change is not a review:
    # send `markReviewed` to record the caller and the time as the last review.
    #
    # + code - Product code
    # + stageKey - Stage key
    # + update - Fields to change; fields left out stay as they are
    # + ctx - Request context
    # + return - The stage as saved, or an error response
    resource function patch products/[string code]/journey/stages/[string stageKey](
            types:StageUpdate update, http:RequestContext ctx)
            returns types:Stage|http:BadRequest|http:Forbidden|http:NotFound|http:InternalServerError {
        http:Forbidden|http:InternalServerError? denied = journeyAdminCheck(ctx);
        if denied is http:Forbidden {
            return denied;
        }
        if denied is http:InternalServerError {
            return denied;
        }
        if !types:isValidCode(code) || !types:isValidCode(stageKey) {
            return <http:NotFound>{body: {message: "Stage not found"}};
        }
        string? invalid = types:validateStageUpdate(update);
        if invalid is string {
            return <http:BadRequest>{body: {message: invalid}};
        }
        string|error email = ctx.getWithType(authorization:REQUESTED_BY_USER_EMAIL);
        if email is error {
            log:printError(constants:GET_USER_ROLE_ERROR, email);
            return <http:InternalServerError>{body: {message: constants:GET_USER_ROLE_ERROR}};
        }

        types:Stage|error? stage = database:updateStage(code, stageKey, update, email);
        if stage is error {
            string customError = "Error while changing the stage";
            log:printError(customError, stage, code = code, stageKey = stageKey);
            return <http:InternalServerError>{body: {message: customError}};
        }
        if stage is () {
            return <http:NotFound>{body: {message: "Stage not found"}};
        }
        return stage;
    }

    # Replace a stage's items with the list sent, in that order. Sales Admin only.
    #
    # + code - Product code
    # + stageKey - Stage key
    # + payload - The stage's whole list of items
    # + ctx - Request context
    # + return - The stage as saved, or an error response
    resource function put products/[string code]/journey/stages/[string stageKey]/items(
            types:StageItemsPayload payload, http:RequestContext ctx)
            returns types:Stage|http:BadRequest|http:Forbidden|http:NotFound|http:InternalServerError {
        http:Forbidden|http:InternalServerError? denied = journeyAdminCheck(ctx);
        if denied is http:Forbidden {
            return denied;
        }
        if denied is http:InternalServerError {
            return denied;
        }
        if !types:isValidCode(code) || !types:isValidCode(stageKey) {
            return <http:NotFound>{body: {message: "Stage not found"}};
        }
        string? invalid = types:validateStageItems(payload.items);
        if invalid is string {
            return <http:BadRequest>{body: {message: invalid}};
        }
        string|error email = ctx.getWithType(authorization:REQUESTED_BY_USER_EMAIL);
        if email is error {
            log:printError(constants:GET_USER_ROLE_ERROR, email);
            return <http:InternalServerError>{body: {message: constants:GET_USER_ROLE_ERROR}};
        }

        types:Stage|error? stage = database:setStageItems(code, stageKey, payload.items, email);
        if stage is database:InvalidStageItemError {
            return <http:BadRequest>{body: {message: stage.message()}};
        }
        if stage is error {
            string customError = "Error while saving the stage's items";
            log:printError(customError, stage, code = code, stageKey = stageKey);
            return <http:InternalServerError>{body: {message: customError}};
        }
        if stage is () {
            return <http:NotFound>{body: {message: "Stage not found"}};
        }
        return stage;
    }

    # Replace a stage's written sections with the list sent, in that order. Sales Admin only.
    #
    # + code - Product code
    # + stageKey - Stage key
    # + payload - The stage's whole list of sections
    # + ctx - Request context
    # + return - The stage as saved, or an error response
    resource function put products/[string code]/journey/stages/[string stageKey]/sections(
            types:SectionsPayload payload, http:RequestContext ctx)
            returns types:Stage|http:BadRequest|http:Forbidden|http:NotFound|http:Conflict|http:InternalServerError {
        http:Forbidden|http:InternalServerError? denied = journeyAdminCheck(ctx);
        if denied is http:Forbidden {
            return denied;
        }
        if denied is http:InternalServerError {
            return denied;
        }
        if !types:isValidCode(code) || !types:isValidCode(stageKey) {
            return <http:NotFound>{body: {message: "Stage not found"}};
        }
        string? invalid = types:validateSections(payload.sections);
        if invalid is string {
            return <http:BadRequest>{body: {message: invalid}};
        }
        string|error email = ctx.getWithType(authorization:REQUESTED_BY_USER_EMAIL);
        if email is error {
            log:printError(constants:GET_USER_ROLE_ERROR, email);
            return <http:InternalServerError>{body: {message: constants:GET_USER_ROLE_ERROR}};
        }

        types:Stage|error? stage = database:setStageSections(code, stageKey, payload.sections, email, payload?.basedOn);
        if stage is database:SectionsChangedError {
            return <http:Conflict>{body: {message: stage.message()}};
        }
        if stage is database:SectionGoneError {
            return <http:Conflict>{body: {message: stage.message()}};
        }
        if stage is error {
            string customError = "Error while saving the stage's sections";
            log:printError(customError, stage, code = code, stageKey = stageKey);
            return <http:InternalServerError>{body: {message: customError}};
        }
        if stage is () {
            return <http:NotFound>{body: {message: "Stage not found"}};
        }
        return stage;
    }

    # Add a stage at the end of a product's journey. Sales Admin only.
    #
    # + code - Product code
    # + stage - The stage to add
    # + ctx - Request context
    # + return - The stage as saved, or an error response
    resource function post products/[string code]/journey/stages(types:StageCreate stage, http:RequestContext ctx)
            returns http:Created|http:BadRequest|http:Forbidden|http:NotFound|http:Conflict|http:InternalServerError {
        http:Forbidden|http:InternalServerError? denied = journeyAdminCheck(ctx);
        if denied is http:Forbidden {
            return denied;
        }
        if denied is http:InternalServerError {
            return denied;
        }
        if !types:isValidCode(code) {
            return <http:NotFound>{body: {message: "Product not found"}};
        }
        string? invalid = types:validateStageCreate(stage);
        if invalid is string {
            return <http:BadRequest>{body: {message: invalid}};
        }
        string|error email = ctx.getWithType(authorization:REQUESTED_BY_USER_EMAIL);
        if email is error {
            log:printError(constants:GET_USER_ROLE_ERROR, email);
            return <http:InternalServerError>{body: {message: constants:GET_USER_ROLE_ERROR}};
        }

        types:Stage|error? created = database:createStage(code, stage, email);
        if created is database:StageKeyTakenError {
            return <http:Conflict>{body: {message: created.message()}};
        }
        if created is error {
            string customError = "Error while adding the stage";
            log:printError(customError, created, code = code);
            return <http:InternalServerError>{body: {message: customError}};
        }
        if created is () {
            return <http:NotFound>{body: {message: "Product not found"}};
        }
        return <http:Created>{body: created};
    }

    # Remove a stage from a journey, with its materials and sections. Sales Admin only.
    #
    # + code - Product code
    # + stageKey - Stage key
    # + ctx - Request context
    # + return - No Content, or an error response
    resource function delete products/[string code]/journey/stages/[string stageKey](http:RequestContext ctx)
            returns http:NoContent|http:Forbidden|http:NotFound|http:InternalServerError {
        http:Forbidden|http:InternalServerError? denied = journeyAdminCheck(ctx);
        if denied is http:Forbidden {
            return denied;
        }
        if denied is http:InternalServerError {
            return denied;
        }
        if !types:isValidCode(code) || !types:isValidCode(stageKey) {
            return <http:NotFound>{body: {message: "Stage not found"}};
        }
        boolean|error removed = database:deleteStage(code, stageKey);
        if removed is error {
            string customError = "Error while removing the stage";
            log:printError(customError, removed, code = code, stageKey = stageKey);
            return <http:InternalServerError>{body: {message: customError}};
        }
        if !removed {
            return <http:NotFound>{body: {message: "Stage not found"}};
        }
        return http:NO_CONTENT;
    }

    # Set the order of a product's stages. Sales Admin only.
    #
    # + code - Product code
    # + newOrder - Every stage key of the journey, in the new order
    # + ctx - Request context
    # + return - No Content, or an error response
    resource function put products/[string code]/journey/stages/'order(types:StageOrder newOrder, http:RequestContext ctx)
            returns http:NoContent|http:BadRequest|http:Forbidden|http:NotFound|http:InternalServerError {
        http:Forbidden|http:InternalServerError? denied = journeyAdminCheck(ctx);
        if denied is http:Forbidden {
            return denied;
        }
        if denied is http:InternalServerError {
            return denied;
        }
        if !types:isValidCode(code) {
            return <http:NotFound>{body: {message: "Product not found"}};
        }
        boolean|error done = database:orderStages(code, newOrder.keys);
        if done is database:InvalidOrderError {
            return <http:BadRequest>{body: {message: done.message()}};
        }
        if done is error {
            string customError = "Error while ordering the stages";
            log:printError(customError, done, code = code);
            return <http:InternalServerError>{body: {message: customError}};
        }
        if !done {
            return <http:NotFound>{body: {message: "Product not found"}};
        }
        return http:NO_CONTENT;
    }

    # Create a product, with the journey stages from the template. Sales Admin only.
    # A new product is a draft unless `status` says otherwise.
    #
    # + product - The product to create
    # + ctx - Request context
    # + return - The created product, or an error response
    resource function post products(types:ProductCreate product, http:RequestContext ctx)
            returns http:Created|http:BadRequest|http:Forbidden|http:Conflict|http:InternalServerError {
        http:Forbidden|http:InternalServerError? denied = journeyAdminCheck(ctx);
        if denied is http:Forbidden {
            return denied;
        }
        if denied is http:InternalServerError {
            return denied;
        }
        string? invalid = types:validateProductCreate(product);
        if invalid is string {
            return <http:BadRequest>{body: {message: invalid}};
        }
        string|error email = ctx.getWithType(authorization:REQUESTED_BY_USER_EMAIL);
        if email is error {
            log:printError(constants:GET_USER_ROLE_ERROR, email);
            return <http:InternalServerError>{body: {message: constants:GET_USER_ROLE_ERROR}};
        }

        types:Product|error created = database:createProduct(product, email);
        if created is database:ProductCodeTakenError {
            return <http:Conflict>{body: {message: created.message()}};
        }
        if created is error {
            string customError = "Error while creating the product";
            log:printError(customError, created, code = product.code);
            return <http:InternalServerError>{body: {message: customError}};
        }
        return <http:Created>{body: created};
    }

    # Change a product. Sales Admin only. Its code can't be changed.
    #
    # + code - Product code
    # + update - Fields to change; fields left out stay as they are
    # + ctx - Request context
    # + return - The product as saved, or an error response
    resource function patch products/[string code](types:ProductUpdate update, http:RequestContext ctx)
            returns types:Product|http:BadRequest|http:Forbidden|http:NotFound|http:InternalServerError {
        http:Forbidden|http:InternalServerError? denied = journeyAdminCheck(ctx);
        if denied is http:Forbidden {
            return denied;
        }
        if denied is http:InternalServerError {
            return denied;
        }
        if !types:isValidCode(code) {
            return <http:NotFound>{body: {message: "Product not found"}};
        }
        string? invalid = types:validateProductUpdate(update);
        if invalid is string {
            return <http:BadRequest>{body: {message: invalid}};
        }
        string|error email = ctx.getWithType(authorization:REQUESTED_BY_USER_EMAIL);
        if email is error {
            log:printError(constants:GET_USER_ROLE_ERROR, email);
            return <http:InternalServerError>{body: {message: constants:GET_USER_ROLE_ERROR}};
        }

        types:Product|error? product = database:updateProduct(code, update, email);
        if product is error {
            string customError = "Error while changing the product";
            log:printError(customError, product, code = code);
            return <http:InternalServerError>{body: {message: customError}};
        }
        if product is () {
            return <http:NotFound>{body: {message: "Product not found"}};
        }
        return product;
    }

    # Remove a product. Sales Admin only. Its Library items stay, without the product.
    #
    # + code - Product code
    # + ctx - Request context
    # + return - No Content, or an error response
    resource function delete products/[string code](http:RequestContext ctx)
            returns http:NoContent|http:Forbidden|http:NotFound|http:InternalServerError {
        http:Forbidden|http:InternalServerError? denied = journeyAdminCheck(ctx);
        if denied is http:Forbidden {
            return denied;
        }
        if denied is http:InternalServerError {
            return denied;
        }
        if !types:isValidCode(code) {
            return <http:NotFound>{body: {message: "Product not found"}};
        }
        string|error email = ctx.getWithType(authorization:REQUESTED_BY_USER_EMAIL);
        if email is error {
            log:printError(constants:GET_USER_ROLE_ERROR, email);
            return <http:InternalServerError>{body: {message: constants:GET_USER_ROLE_ERROR}};
        }

        boolean|error removed = database:deleteProduct(code, email);
        if removed is error {
            string customError = "Error while removing the product";
            log:printError(customError, removed, code = code);
            return <http:InternalServerError>{body: {message: customError}};
        }
        if !removed {
            return <http:NotFound>{body: {message: "Product not found"}};
        }
        return http:NO_CONTENT;
    }

    # Set the display order of the products. Sales Admin only.
    #
    # + newOrder - Every product code, in the new order
    # + ctx - Request context
    # + return - No Content, or an error response
    resource function put products/'order(types:CodeOrder newOrder, http:RequestContext ctx)
            returns http:NoContent|http:BadRequest|http:Forbidden|http:InternalServerError {
        http:Forbidden|http:InternalServerError? denied = journeyAdminCheck(ctx);
        if denied is http:Forbidden {
            return denied;
        }
        if denied is http:InternalServerError {
            return denied;
        }

        error? saved = database:orderProducts(newOrder.codes);
        if saved is database:InvalidOrderError {
            return <http:BadRequest>{body: {message: saved.message()}};
        }
        if saved is error {
            string customError = "Error while ordering the products";
            log:printError(customError, saved);
            return <http:InternalServerError>{body: {message: customError}};
        }
        return http:NO_CONTENT;
    }

    # List the product pages that have a Sales Journey, each with how many published sections the caller can read.
    #
    # + ctx - Request context
    # + return - The product pages or error
    resource function get journey/products(http:RequestContext ctx)
        returns types:JourneyProduct[]|http:InternalServerError {

        boolean|http:InternalServerError isUser = journeyCallerIsUser(ctx);
        if isUser is http:InternalServerError {
            return isUser;
        }
        types:JourneyProduct[]|error products = database:getSellerJourneyProducts(isUser);
        if products is error {
            string customError = "Error while fetching the sales journeys";
            log:printError(customError, products);
            return <http:InternalServerError>{body: {message: customError}};
        }
        return products;
    }

    # Get the Sales Journey of a product page: the published sections the caller can open every content of.
    #
    # + ctx - Request context
    # + routeId - The product page
    # + return - The journey, 404 when the page is not a product page the caller may see, or error
    resource function get journey/products/[int routeId](http:RequestContext ctx)
        returns types:SellerJourney|http:NotFound|http:InternalServerError {

        boolean|http:InternalServerError isUser = journeyCallerIsUser(ctx);
        if isUser is http:InternalServerError {
            return isUser;
        }
        types:SellerJourney|error? journey = database:getSellerJourney(routeId, isUser);
        if journey is error {
            string customError = "Error while fetching the sales journey";
            log:printError(customError, journey);
            return <http:InternalServerError>{body: {message: customError}};
        }
        if journey is () {
            return <http:NotFound>{body: {message: "That product has no sales journey."}};
        }
        return journey;
    }

    # Get the Sales Journey of a product page as an admin sees it, with drafts (admin only).
    #
    # + ctx - Request context
    # + routeId - The product page
    # + return - The journey, 404 when the page is not a product page, or error
    resource function get admin/journey/products/[int routeId](http:RequestContext ctx)
        returns types:AdminJourney|http:Forbidden|http:NotFound|http:InternalServerError {

        string|http:Forbidden|http:InternalServerError admin = requireJourneyAdmin(ctx);
        if admin is http:Forbidden|http:InternalServerError {
            return admin;
        }
        types:AdminJourney|error? journey = database:getAdminJourney(routeId);
        if journey is error {
            string customError = "Error while fetching the sales journey";
            log:printError(customError, journey);
            return <http:InternalServerError>{body: {message: customError}};
        }
        if journey is () {
            return <http:NotFound>{body: {message: "That page is not a product page."}};
        }
        return journey;
    }

    # Add a section to a stage of a product page's journey (admin only).
    #
    # + ctx - Request context
    # + routeId - The product page
    # + payload - The stage and the section title
    # + return - The new section, or an error
    resource function post admin/journey/products/[int routeId]/sections(http:RequestContext ctx,
            @http:Payload types:JourneyNewSection payload)
        returns http:Ok|http:Forbidden|http:BadRequest|http:NotFound|http:InternalServerError {

        string|http:Forbidden|http:InternalServerError admin = requireJourneyAdmin(ctx);
        if admin is http:Forbidden|http:InternalServerError {
            return admin;
        }
        string title = payload.title.trim();
        string? invalidTitle = invalidJourneyTitle(title);
        if invalidTitle is string {
            return <http:BadRequest>{body: {message: invalidTitle}};
        }
        string? prompt = cleanedJourneyPrompt(payload.prompt);
        string? invalidPrompt = invalidJourneyPrompt(prompt);
        if invalidPrompt is string {
            return <http:BadRequest>{body: {message: invalidPrompt}};
        }
        // A "contents only" section has no AI text, so no instruction and no sources to show.
        boolean isMedia = payload.format == "media";
        int|error created = database:createJourneySection(routeId, payload.stage, title, payload.format, isMedia ? () : prompt,
            isMedia ? false : payload.showSources, admin);
        if created is database:JourneyProductMissingError {
            return <http:BadRequest>{body: {message: "That page is not a product page."}};
        }
        if created is database:JourneyStageFullError {
            return <http:BadRequest>{body: {message: string `A stage can have at most ${database:JOURNEY_MAX_SECTIONS_PER_STAGE} sections.`}};
        }
        if created is error {
            string customError = "Error while adding the section";
            log:printError(customError, created);
            return <http:InternalServerError>{body: {message: customError}};
        }
        return journeySectionAnswer(created);
    }

    # Put the sections of a stage in a new order (admin only).
    #
    # + ctx - Request context
    # + routeId - The product page
    # + payload - The stage and every section of it, in the new order
    # + return - Success or an error
    resource function put admin/journey/products/[int routeId]/'order(http:RequestContext ctx,
            @http:Payload types:JourneyOrder payload)
        returns http:Ok|http:Forbidden|http:BadRequest|http:Conflict|http:InternalServerError {

        string|http:Forbidden|http:InternalServerError admin = requireJourneyAdmin(ctx);
        if admin is http:Forbidden|http:InternalServerError {
            return admin;
        }
        error? saved = database:reorderJourneySections(routeId, payload.stage, payload.sectionIds);
        if saved is database:JourneyProductMissingError {
            return <http:BadRequest>{body: {message: "That page is not a product page."}};
        }
        if saved is database:JourneyOrderMismatchError {
            return <http:Conflict>{body: {message: "The sections of this stage changed. Reload, then try again."}};
        }
        if saved is error {
            string customError = "Error while changing the order of the sections";
            log:printError(customError, saved);
            return <http:InternalServerError>{body: {message: customError}};
        }
        return http:OK;
    }

    # Rename a journey section (admin only).
    #
    # + ctx - Request context
    # + sectionId - The section
    # + payload - What to change: the title, the format, the author instruction, whether sources show
    # + return - The section, or an error
    resource function put admin/journey/sections/[int sectionId](http:RequestContext ctx,
            @http:Payload types:JourneySettings payload)
        returns types:AdminJourneySection|http:Forbidden|http:BadRequest|http:NotFound|http:InternalServerError {

        string|http:Forbidden|http:InternalServerError admin = requireJourneyAdmin(ctx);
        if admin is http:Forbidden|http:InternalServerError {
            return admin;
        }
        string?|error currentFormat = database:getJourneySectionFormat(sectionId);
        if currentFormat is error {
            string customError = "Error while reading the section";
            log:printError(customError, currentFormat);
            return <http:InternalServerError>{body: {message: customError}};
        }
        if currentFormat is () {
            return <http:NotFound>{body: {message: "That section doesn't exist any more."}};
        }
        boolean isMediaSection = currentFormat == "media";
        types:JourneyFormat? wantedFormat = payload?.format;
        if wantedFormat is types:JourneyFormat && (wantedFormat == "media") != isMediaSection {
            return <http:BadRequest>{body: {message: "A section can't change between AI text and contents only. Add a new section instead."}};
        }
        types:JourneySettings settings = {};
        string? newTitle = payload?.title;
        if newTitle is string {
            string title = newTitle.trim();
            string? invalidTitle = invalidJourneyTitle(title);
            if invalidTitle is string {
                return <http:BadRequest>{body: {message: invalidTitle}};
            }
            settings.title = title;
        }
        if !isMediaSection && payload.hasKey("prompt") {
            string? prompt = cleanedJourneyPrompt(payload?.prompt);
            string? invalidPrompt = invalidJourneyPrompt(prompt);
            if invalidPrompt is string {
                return <http:BadRequest>{body: {message: invalidPrompt}};
            }
            settings.prompt = prompt ?: "";
        }
        types:JourneyFormat? newFormat = payload?.format;
        if newFormat is types:JourneyFormat {
            settings.format = newFormat;
        }
        boolean? newShowSources = payload?.showSources;
        if !isMediaSection && newShowSources is boolean {
            settings.showSources = newShowSources;
        }
        error? saved = database:updateJourneySettings(sectionId, settings);
        if saved is error {
            return journeyChangeFailed(saved, "Error while changing the section");
        }
        return journeySectionOrNotFound(sectionId);
    }

    # Delete a journey section (admin only).
    #
    # + ctx - Request context
    # + sectionId - The section
    # + return - Success or an error
    resource function delete admin/journey/sections/[int sectionId](http:RequestContext ctx)
        returns http:Ok|http:Forbidden|http:NotFound|http:InternalServerError {

        string|http:Forbidden|http:InternalServerError admin = requireJourneyAdmin(ctx);
        if admin is http:Forbidden|http:InternalServerError {
            return admin;
        }
        error? deleted = database:deleteJourneySection(sectionId);
        if deleted is error {
            return journeyChangeFailed(deleted, "Error while deleting the section");
        }
        return http:OK;
    }

    # Set the contents linked to a journey section (admin only).
    #
    # + ctx - Request context
    # + sectionId - The section
    # + payload - The contents, in order; none clears them
    # + return - The section, or an error
    resource function put admin/journey/sections/[int sectionId]/contents(http:RequestContext ctx,
            @http:Payload types:JourneyContentsPayload payload)
        returns types:AdminJourneySection|http:Forbidden|http:BadRequest|http:NotFound|http:InternalServerError {

        string|http:Forbidden|http:InternalServerError admin = requireJourneyAdmin(ctx);
        if admin is http:Forbidden|http:InternalServerError {
            return admin;
        }
        string?|error sectionFormat = database:getJourneySectionFormat(sectionId);
        if sectionFormat is error {
            string customError = "Error while reading the section";
            log:printError(customError, sectionFormat);
            return <http:InternalServerError>{body: {message: customError}};
        }
        if sectionFormat == "media" {
            return <http:BadRequest>{body: {message: "This section shows contents the admin chose: it has no AI text, so there are no sources to choose."}};
        }
        int[] contentIds = payload.contentIds;
        map<boolean> seen = {};
        foreach int contentId in contentIds {
            if contentId < 1 || seen.hasKey(contentId.toString()) {
                return <http:BadRequest>{body: {message: "Pick each content once."}};
            }
            seen[contentId.toString()] = true;
        }
        if contentIds.length() > database:JOURNEY_MAX_LINKED_CONTENTS {
            return <http:BadRequest>{body: {message: string `A section can use at most ${database:JOURNEY_MAX_LINKED_CONTENTS} contents.`}};
        }
        error? saved = database:setJourneySectionContents(sectionId, contentIds);
        if saved is database:JourneyContentMissingError {
            return <http:BadRequest>{body: {message: "A content you picked doesn't exist any more."}};
        }
        if saved is database:JourneyGeneratingError {
            return <http:BadRequest>{body: {message: "The AI is writing this section. Wait for it to finish, then change its contents."}};
        }
        if saved is error {
            return journeyChangeFailed(saved, "Error while linking the contents");
        }
        return journeySectionOrNotFound(sectionId);
    }

    # Start writing a journey section's draft in the background (admin only). The answer comes at once, and the draft is saved when the
    # writing is done, even if the admin has left the page. With `edit`, the current draft is revised as the instruction asks.
    #
    # + ctx - Request context
    # + sectionId - The section
    # + payload - The author instruction, and whether to revise the current draft
    # + return - The section, now being written, or an error
    resource function post admin/journey/sections/[int sectionId]/generate(http:RequestContext ctx,
            @http:Payload types:JourneyGeneratePayload payload)
        returns http:Accepted|http:Forbidden|http:BadRequest|http:NotFound|http:Conflict|http:InternalServerError|
        http:ServiceUnavailable {

        string|http:Forbidden|http:InternalServerError admin = requireJourneyAdmin(ctx);
        if admin is http:Forbidden|http:InternalServerError {
            return admin;
        }
        if !smartsearch:isSmartSearchEnabled() {
            return <http:ServiceUnavailable>{body: {message: "Smart Search is switched off, so sections can't be written."}};
        }
        types:AdminJourneySection|error? section = database:getAdminJourneySection(sectionId);
        if section is error {
            string customError = "Error while reading the section";
            log:printError(customError, section);
            return <http:InternalServerError>{body: {message: customError}};
        }
        if section is () {
            return <http:NotFound>{body: {message: "That section doesn't exist any more."}};
        }
        if section.format == "media" {
            return <http:BadRequest>{body: {message: "This section shows contents the admin chose: it has no AI text."}};
        }
        if section.contents.length() == 0 {
            return <http:BadRequest>{body: {message: "Link at least one content to this section first."}};
        }
        string? prompt = cleanedJourneyPrompt(payload.prompt);
        string? invalidPrompt = invalidJourneyPrompt(prompt);
        if invalidPrompt is string {
            return <http:BadRequest>{body: {message: invalidPrompt}};
        }
        json current = ();
        if payload.edit {
            types:JourneyDraft? draft = section.draft;
            if draft is () || draft.blocks.length() == 0 {
                return <http:BadRequest>{body: {message: "There is no draft to change yet. Write one first."}};
            }
            if prompt is () {
                return <http:BadRequest>{body: {message: "Say what to change."}};
            }
            // The writer can only revise a block of the format the section has now: for another it would write a new section from scratch and
            // call it a revision. Not a 409, which the app words as "being written already".
            if journeyBlockKindOf(draft.blocks[0]) != journeyFormatKind(section.format) {
                return <http:BadRequest>{body: {message: "The section's format changed since this draft was written, so it can't be changed. Write it again."}};
            }
            current = draft.blocks[0];
        }
        map<string> titles = {};
        int[] contentIds = [];
        foreach types:JourneyContentRef content in section.contents {
            titles[content.contentId.toString()] = content.title;
            contentIds.push(content.contentId);
        }
        types:JourneyDraft? draftToChange = section.draft;
        if payload.edit && draftToChange is types:JourneyDraft {
            // The draft's source numbers are places in the order it was written from; the AI numbers the contents as they are linked now.
            string[] writtenOrder = from types:JourneySource written in draftToChange.sources
                select written.contentId;
            current = renumberCitations(draftToChange.blocks[0], writtenOrder, contentIds);
        }
        // A revision's instruction is only for that revision; the section keeps the brief it was written with. A new writing with no
        // instruction of its own uses that brief.
        string? briefToKeep = payload.edit ? () : prompt;
        string? instruction = payload.edit ? prompt : (prompt ?: section.prompt);
        // A new writing with the same format and instruction as the last draft, from the same contents, would give almost the same section: the admin confirms first.
        string? inputs = payload.edit ? () : string `${section.format}:${instruction ?: ""}`;
        if inputs is string && !payload.confirm && section.draft is types:JourneyDraft && !section.outOfDate && !section.linksChanged {
            string?|error lastInputs = database:getJourneyDraftInputs(sectionId);
            if lastInputs is error {
                log:printError("Error while reading what the draft was written with", lastInputs);
            } else if lastInputs == inputs {
                return <http:Conflict>{body: {code: "unchanged", message: "Nothing has changed since the last draft, so writing again would give almost the same section."}};
            }
        }
        // Contents that together are too long are never cut: the admin is asked which to summarise, and nothing is written (or paid for) until then.
        smartsearch:JourneySummaryText[]|http:Conflict|http:ServiceUnavailable|http:InternalServerError summaries =
            checkJourneySize(sectionId, contentIds, smartsearch:userJwtOf(ctx));
        if summaries is http:Conflict|http:ServiceUnavailable|http:InternalServerError {
            return summaries;
        }
        string token = uuid:createType4AsString();
        // A revision is of the draft read above: if another admin saved a new one meanwhile, nothing starts.
        string? baseGeneratedAt = payload.edit && draftToChange is types:JourneyDraft ? draftToChange.generatedAt : ();
        boolean|error started = database:startJourneyGeneration(sectionId, token, briefToKeep, contentIds, baseGeneratedAt);
        if started is database:JourneySectionMissingError {
            return <http:NotFound>{body: {message: "That section doesn't exist any more."}};
        }
        if started is database:JourneyStaleDraftError {
            return <http:BadRequest>{body: {message: "The draft changed while this was starting. Look at the new draft, then change it again."}};
        }
        if started is database:JourneyLinksChangedError {
            return <http:BadRequest>{body: {message: "The linked contents changed while this was starting. Check them, then try again."}};
        }
        if started is error {
            string customError = "Error while starting to write the section";
            log:printError(customError, started);
            return <http:InternalServerError>{body: {message: customError}};
        }
        if !started {
            types:JourneySummaryInfo[]|error working = database:getJourneySummaries(sectionId);
            if working is types:JourneySummaryInfo[] {
                foreach types:JourneySummaryInfo info in working {
                    if info.status == "summarizing" {
                        return <http:Conflict>{body: {code: "summarizing", message: "Contents of this section are being summarised. Wait for that to finish."}};
                    }
                }
            }
            return <http:Conflict>{body: {message: "This section is being written already. Wait for it to finish."}};
        }
        // The writing goes on without the request: the draft is saved when it is done, even if the admin has left.
        _ = start runJourneyGeneration(sectionId, token, section.title, contentIds.cloneReadOnly(), titles.cloneReadOnly(),
            section.format, instruction ?: "", current.cloneReadOnly(), smartsearch:userJwtOf(ctx), admin, inputs, summaries.cloneReadOnly());
        types:AdminJourneySection|error? updated = database:getAdminJourneySection(sectionId);
        if updated is types:AdminJourneySection {
            return <http:Accepted>{body: updated};
        }
        return <http:Accepted>{body: section};
    }

    # How long the contents linked to a journey section are together, and whether the AI can be given them (admin only). No AI is used.
    #
    # + ctx - Request context
    # + sectionId - The section
    # + return - The sizes, largest content first is for the app to sort, or an error
    resource function get admin/journey/sections/[int sectionId]/size(http:RequestContext ctx)
        returns types:JourneySizePlan|http:Forbidden|http:BadRequest|http:NotFound|http:ServiceUnavailable|http:InternalServerError {

        string|http:Forbidden|http:InternalServerError admin = requireJourneyAdmin(ctx);
        if admin is http:Forbidden|http:InternalServerError {
            return admin;
        }
        if !smartsearch:isSmartSearchEnabled() {
            return <http:ServiceUnavailable>{body: {message: "Smart Search is switched off, so the contents can't be checked."}};
        }
        types:AdminJourneySection|error? section = database:getAdminJourneySection(sectionId);
        if section is error {
            string customError = "Error while reading the section";
            log:printError(customError, section);
            return <http:InternalServerError>{body: {message: customError}};
        }
        if section is () {
            return <http:NotFound>{body: {message: "That section doesn't exist any more."}};
        }
        if section.format == "media" {
            return <http:BadRequest>{body: {message: "This section shows contents the admin chose: it has no AI text."}};
        }
        if section.contents.length() == 0 {
            return <http:BadRequest>{body: {message: "Link at least one content to this section first."}};
        }
        int[] contentIds = from types:JourneyContentRef content in section.contents
            select content.contentId;
        smartsearch:JourneyPlan|smartsearch:JourneyWriteRefused|http:ServiceUnavailable|http:InternalServerError plan =
            loadJourneyPlan(sectionId, contentIds, (), smartsearch:userJwtOf(ctx));
        if plan is http:ServiceUnavailable|http:InternalServerError {
            return plan;
        }
        if plan is smartsearch:JourneyWriteRefused {
            return <http:BadRequest>{body: {message: "Some linked contents have no text to read yet, so their length isn't known. Fix them, or take them out, first."}};
        }
        types:JourneySizePlan|error answer = journeySizePlanFrom(plan);
        if answer is error {
            string customError = "Error while reading the size of the contents";
            log:printError(customError, answer);
            return <http:InternalServerError>{body: {message: customError}};
        }
        return answer;
    }

    # Summarise some of the contents linked to a journey section, because together they are too long (admin only). The AI does it in the
    # background, part by part, and the summaries are used in place of the full text when the section is written.
    #
    # + ctx - Request context
    # + sectionId - The section
    # + payload - The contents to summarise
    # + return - The section, which now shows the summaries being made, or an error
    resource function post admin/journey/sections/[int sectionId]/summarize(http:RequestContext ctx,
            @http:Payload types:JourneySummarizePayload payload)
        returns http:Accepted|http:Forbidden|http:BadRequest|http:NotFound|http:Conflict|http:ServiceUnavailable|
        http:InternalServerError {

        string|http:Forbidden|http:InternalServerError admin = requireJourneyAdmin(ctx);
        if admin is http:Forbidden|http:InternalServerError {
            return admin;
        }
        if !smartsearch:isSmartSearchEnabled() {
            return <http:ServiceUnavailable>{body: {message: "Smart Search is switched off, so contents can't be summarised."}};
        }
        types:AdminJourneySection|error? section = database:getAdminJourneySection(sectionId);
        if section is error {
            string customError = "Error while reading the section";
            log:printError(customError, section);
            return <http:InternalServerError>{body: {message: customError}};
        }
        if section is () {
            return <http:NotFound>{body: {message: "That section doesn't exist any more."}};
        }
        if section.format == "media" {
            return <http:BadRequest>{body: {message: "This section shows contents the admin chose: it has no AI text."}};
        }
        map<boolean> linked = {};
        int[] contentIds = [];
        foreach types:JourneyContentRef content in section.contents {
            linked[content.contentId.toString()] = true;
            contentIds.push(content.contentId);
        }
        int[] chosen = [];
        map<boolean> seen = {};
        foreach int id in payload.contentIds {
            if !linked.hasKey(id.toString()) {
                return <http:BadRequest>{body: {message: "Choose contents that are linked to this section."}};
            }
            if !seen.hasKey(id.toString()) {
                seen[id.toString()] = true;
                chosen.push(id);
            }
        }
        if chosen.length() == 0 {
            return <http:BadRequest>{body: {message: "Choose at least one content to summarise."}};
        }
        smartsearch:JourneyPlan|smartsearch:JourneyWriteRefused|http:ServiceUnavailable|http:InternalServerError plan =
            loadJourneyPlan(sectionId, contentIds, chosen, smartsearch:userJwtOf(ctx));
        if plan is http:ServiceUnavailable|http:InternalServerError {
            return plan;
        }
        if plan is smartsearch:JourneyWriteRefused {
            return <http:BadRequest>{body: {message: "Some linked contents have no text to read yet. Fix them, or take them out, first."}};
        }
        smartsearch:JourneyPlanSummarize? choice = plan.summarize;
        if choice is () || !choice.feasible {
            string? reason = choice is () ? () : choice.reason;
            return <http:BadRequest>{body: {message: reason ?: "These contents can't be summarised to fit. Choose others."}};
        }
        map<smartsearch:JourneyPlanContent> byId = {};
        foreach smartsearch:JourneyPlanContent content in plan.contents {
            byId[content.contentId] = content;
        }
        types:JourneySummaryJob[] jobs = [];
        foreach [string, int] [contentId, target] in choice.targets.entries() {
            smartsearch:JourneyPlanContent? content = byId[contentId];
            int? parts = choice.parts[contentId];
            int|error id = int:fromString(contentId);
            if content is () || parts is () || id is error || !linked.hasKey(contentId) {
                string customError = "Error while planning the summaries";
                log:printError(customError, contentId = contentId);
                return <http:InternalServerError>{body: {message: customError}};
            }
            jobs.push({contentId: id, sourceHash: content.hash, sourceChars: content.chars, targetChars: target, parts});
        }
        string token = uuid:createType4AsString();
        error? started = database:startJourneySummaries(sectionId, token, admin, jobs, contentIds);
        if started is database:JourneySectionMissingError {
            return <http:NotFound>{body: {message: "That section doesn't exist any more."}};
        }
        if started is database:JourneyLinksChangedError {
            return <http:Conflict>{body: {message: "The linked contents changed while this was starting. Check them, then try again."}};
        }
        if started is database:JourneyGeneratingError|database:JourneySummarizingError {
            return <http:Conflict>{body: {message: started.message()}};
        }
        if started is error {
            string customError = "Error while starting to summarise";
            log:printError(customError, started);
            return <http:InternalServerError>{body: {message: customError}};
        }
        // The summarising goes on without the request: the summaries are kept when they are done, even if the admin has left.
        _ = start runJourneySummaries(sectionId, token, jobs.cloneReadOnly(), smartsearch:userJwtOf(ctx));
        types:AdminJourneySection|error? updated = database:getAdminJourneySection(sectionId);
        if updated is types:AdminJourneySection {
            return <http:Accepted>{body: updated};
        }
        return <http:Accepted>{body: section};
    }

    # Save the contents of a "contents only" section as its new draft (admin only). The contents are Library contents and links that exist
    # only in this section. No AI is used.
    #
    # + ctx - Request context
    # + sectionId - The section
    # + payload - The contents in order, and when the draft the admin looked at was generated (nothing when there was none)
    # + return - The section, or an error; 409 when the draft changed since
    resource function put admin/journey/sections/[int sectionId]/media(http:RequestContext ctx,
            @http:Payload types:JourneyMediaPayload payload)
        returns http:Ok|http:Forbidden|http:BadRequest|http:NotFound|http:Conflict|http:InternalServerError {

        string|http:Forbidden|http:InternalServerError admin = requireJourneyAdmin(ctx);
        if admin is http:Forbidden|http:InternalServerError {
            return admin;
        }
        string?|error format = database:getJourneySectionFormat(sectionId);
        if format is error {
            string customError = "Error while reading the section";
            log:printError(customError, format);
            return <http:InternalServerError>{body: {message: customError}};
        }
        if format is () {
            return <http:NotFound>{body: {message: "That section doesn't exist any more."}};
        }
        if format != "media" {
            return <http:BadRequest>{body: {message: "This section is written by the AI. Only a contents-only section takes contents."}};
        }
        MediaBlock|string built = mediaBlockFrom(payload.items);
        if built is string {
            return <http:BadRequest>{body: {message: built}};
        }
        boolean|error exist = database:allContentsExist(built.contentIds);
        if exist is error {
            string customError = "Error while checking the contents";
            log:printError(customError, exist);
            return <http:InternalServerError>{body: {message: customError}};
        }
        if !exist {
            return <http:BadRequest>{body: {message: "A content you picked doesn't exist any more."}};
        }
        error? saved = database:saveMediaDraft(sectionId, payload.generatedAt, [built.block].toJsonString(), admin);
        if saved is database:JourneySectionMissingError {
            return <http:NotFound>{body: {message: "That section doesn't exist any more."}};
        }
        if saved is database:JourneyStaleDraftError {
            return <http:Conflict>{body: {message: "The contents changed since you opened them. Close this and open the new ones."}};
        }
        if saved is error {
            return journeyChangeFailed(saved, "Error while saving the contents");
        }
        return journeySectionAnswer(sectionId);
    }

    # Bring back the draft before the latest one, once (admin only).
    #
    # + ctx - Request context
    # + sectionId - The section
    # + return - The section, or an error
    resource function post admin/journey/sections/[int sectionId]/undo(http:RequestContext ctx)
        returns http:Ok|http:Forbidden|http:BadRequest|http:NotFound|http:Conflict|http:InternalServerError {

        string|http:Forbidden|http:InternalServerError admin = requireJourneyAdmin(ctx);
        if admin is http:Forbidden|http:InternalServerError {
            return admin;
        }
        error? undone = database:undoJourneyDraft(sectionId);
        if undone is database:JourneyGeneratingError {
            // Not a 409: the app words a 409 here as "no earlier draft", which is not what is wrong.
            return <http:BadRequest>{body: {message: undone.message()}};
        }
        if undone is database:JourneyNothingToUndoError {
            return <http:Conflict>{body: {message: undone.message()}};
        }
        if undone is error {
            return journeyChangeFailed(undone, "Error while going back to the earlier draft");
        }
        return journeySectionAnswer(sectionId);
    }

    # Save an admin's own edit of a draft, checked by the same rules as what the AI writes (admin only). No AI is used.
    #
    # + ctx - Request context
    # + sectionId - The section
    # + payload - The edited block, and when the draft it was made from was generated
    # + return - The section, or an error; 409 when the draft changed or is being written since
    resource function put admin/journey/sections/[int sectionId]/draft(http:RequestContext ctx,
            @http:Payload types:JourneyDraftEdit payload)
        returns http:Ok|http:Forbidden|http:BadRequest|http:NotFound|http:Conflict|http:ServiceUnavailable|http:InternalServerError {

        string|http:Forbidden|http:InternalServerError admin = requireJourneyAdmin(ctx);
        if admin is http:Forbidden|http:InternalServerError {
            return admin;
        }
        types:AdminJourneySection|error? section = database:getAdminJourneySection(sectionId);
        if section is error {
            string customError = "Error while reading the section";
            log:printError(customError, section);
            return <http:InternalServerError>{body: {message: customError}};
        }
        if section is () {
            return <http:NotFound>{body: {message: "That section doesn't exist any more."}};
        }
        if section.format == "media" {
            return <http:BadRequest>{body: {message: "This section shows contents the admin chose: it has no AI text."}};
        }
        types:JourneyDraft? draft = section.draft;
        if draft is () {
            return <http:BadRequest>{body: {message: "There is no draft to edit yet. Write one first."}};
        }
        json|error checked = trap smartsearch:checkJourneyBlock(section.format, payload.block, draft.sources.length(), smartsearch:userJwtOf(ctx));
        if checked is smartsearch:JourneyWriteError {
            return <http:BadRequest>{body: {message: checked.message()}};
        }
        if checked is smartsearch:JourneyCheckUnavailableError {
            // Not the admin's mistake: the check could not be made, so the edit is neither accepted nor called wrong.
            log:printWarn("The Smart Search service could not check an edited journey block", checked, sectionId = sectionId);
            return <http:ServiceUnavailable>{body: {message: checked.message()}};
        }
        if checked is error {
            string customError = "Error while checking the edited section";
            log:printError(customError, checked);
            return <http:InternalServerError>{body: {message: customError}};
        }
        string blocksText = [checked].toJsonString();
        if blocksText.length() > database:JOURNEY_MAX_STORED_LENGTH {
            return <http:BadRequest>{body: {message: "The section is too large to save."}};
        }
        // The block was checked against this format: if the section is shown in another by the time it is saved, nothing is saved.
        error? saved = database:saveEditedJourneyDraft(sectionId, payload.generatedAt, section.format, blocksText, admin);
        if saved is database:JourneySectionMissingError {
            return <http:NotFound>{body: {message: "That section doesn't exist any more."}};
        }
        if saved is database:JourneyStaleDraftError {
            return <http:Conflict>{body: {message: "The draft changed, or is being written, since you opened it. Close this and open the new draft."}};
        }
        if saved is error {
            return journeyChangeFailed(saved, "Error while saving the edited section");
        }
        return journeySectionAnswer(sectionId);
    }

    # Publish the draft of a journey section for sellers (admin only).
    #
    # + ctx - Request context
    # + sectionId - The section
    # + payload - When the draft the admin looked at was generated
    # + return - The section, or an error; 409 when the draft changed since
    resource function post admin/journey/sections/[int sectionId]/publish(http:RequestContext ctx,
            @http:Payload types:JourneyPublishPayload payload)
        returns http:Ok|http:Forbidden|http:BadRequest|http:NotFound|http:Conflict|http:InternalServerError {

        string|http:Forbidden|http:InternalServerError admin = requireJourneyAdmin(ctx);
        if admin is http:Forbidden|http:InternalServerError {
            return admin;
        }
        error? published = database:publishJourneySection(sectionId, payload.generatedAt, admin);
        if published is database:JourneyNoDraftError {
            return <http:BadRequest>{body: {message: "There is no draft to publish."}};
        }
        if published is database:JourneyStaleDraftError {
            return <http:Conflict>{body: {message: "The draft changed since you looked at it. Look at the new draft, then publish it."}};
        }
        if published is error {
            return journeyChangeFailed(published, "Error while publishing the section");
        }
        return journeySectionAnswer(sectionId);
    }

    # Take a journey section away from sellers; its draft stays (admin only).
    #
    # + ctx - Request context
    # + sectionId - The section
    # + return - The section, or an error
    resource function post admin/journey/sections/[int sectionId]/unpublish(http:RequestContext ctx)
        returns http:Ok|http:Forbidden|http:NotFound|http:InternalServerError {

        string|http:Forbidden|http:InternalServerError admin = requireJourneyAdmin(ctx);
        if admin is http:Forbidden|http:InternalServerError {
            return admin;
        }
        error? unpublished = database:unpublishJourneySection(sectionId);
        if unpublished is error {
            return journeyChangeFailed(unpublished, "Error while taking the section away from sellers");
        }
        return journeySectionAnswer(sectionId);
    }
}

# Mark a content as a must-read, or take it off, for an admin.
#
# + ctx - Request context
# + contentId - Content ID
# + mark - True to mark, false to take off
# + return - Success or error responses
isolated function changeMustRead(http:RequestContext ctx, int contentId, boolean mark)
    returns http:Ok|http:Forbidden|http:NotFound|http:InternalServerError {

    http:Forbidden|http:InternalServerError? authError = authorization:checkAdminAccess(ctx);
    if authError is http:Forbidden|http:InternalServerError {
        return authError;
    }
    string|error adminEmail = ctx.getWithType(authorization:REQUESTED_BY_USER_EMAIL);
    if adminEmail is error {
        log:printError(constants:GET_USER_ID_ERROR, adminEmail);
        return <http:InternalServerError>{body: {message: constants:GET_USER_ID_ERROR}};
    }

    boolean|error? exists = database:checkContentExists(contentId = contentId);
    if exists is error {
        string customError = "Error while checking the content";
        log:printError(customError, exists);
        return <http:InternalServerError>{body: {message: customError}};
    }
    if exists is () {
        return <http:NotFound>{body: {message: "Content not found"}};
    }

    error? saved = database:setMustRead(contentId, mark, adminEmail);
    if saved is error {
        string customError = mark ? "Error while marking the content as a must-read" : "Error while taking the content off the must-reads";
        log:printError(customError, saved);
        return <http:InternalServerError>{body: {message: customError}};
    }
    return http:OK;
}

# Check the caller is a Sales Admin for a journey write. Same as the shared check, except that a failure to read the
# caller's roles is answered with the JSON error object these endpoints document, not plain text.
#
# + ctx - Request context
# + return - () for a Sales Admin, or the error response
isolated function journeyAdminCheck(http:RequestContext ctx) returns http:Forbidden|http:InternalServerError? {
    http:Forbidden|http:InternalServerError? denied = authorization:checkAdminAccess(ctx);
    if denied is http:InternalServerError {
        return <http:InternalServerError>{body: {message: constants:GET_USER_ROLE_ERROR}};
    }
    return denied;
}

# Whether the caller is an ordinary user rather than an admin.
#
# + ctx - Request context
# + return - True for a user, or an error answer
isolated function journeyCallerIsUser(http:RequestContext ctx) returns boolean|http:InternalServerError {
    string[]|error userGroups = ctx.getWithType(authorization:REQUESTED_BY_USER_ROLES);
    if userGroups is error {
        log:printError(constants:GET_USER_ROLE_ERROR, userGroups);
        return <http:InternalServerError>{body: {message: constants:GET_USER_ROLE_ERROR}};
    }
    return !authorization:hasPermission([authorization:authorizedRoles.adminRole], userGroups);
}

# The email of the admin making a journey request.
#
# + ctx - Request context
# + return - The admin's email, or the answer to send when the caller is not an admin
isolated function requireJourneyAdmin(http:RequestContext ctx) returns string|http:Forbidden|http:InternalServerError {
    http:Forbidden|http:InternalServerError? authError = authorization:checkAdminAccess(ctx);
    if authError is http:Forbidden|http:InternalServerError {
        return authError;
    }
    string|error adminEmail = ctx.getWithType(authorization:REQUESTED_BY_USER_EMAIL);
    if adminEmail is error {
        log:printError(constants:GET_USER_ID_ERROR, adminEmail);
        return <http:InternalServerError>{body: {message: constants:GET_USER_ID_ERROR}};
    }
    return adminEmail.trim().toLowerAscii();
}

# Why a journey section title can't be used, if it can't.
#
# + title - The trimmed title
# + return - The reason, or nothing when it can be used
isolated function invalidJourneyTitle(string title) returns string? {
    if title == "" || title.length() > database:JOURNEY_MAX_TITLE_LENGTH || hasControlCharacters(title) {
        return string `Give the section a title of up to ${database:JOURNEY_MAX_TITLE_LENGTH} characters.`;
    }
    return ();
}

# The author instruction as it is kept: trimmed, and nothing when it is empty.
#
# + prompt - What the admin wrote
# + return - The instruction, or nothing
isolated function cleanedJourneyPrompt(string? prompt) returns string? {
    if prompt is () {
        return ();
    }
    string trimmed = prompt.trim();
    return trimmed == "" ? () : trimmed;
}

# Whether an author instruction is too long.
#
# + prompt - The instruction
# + return - Why it is not allowed, or nothing
isolated function invalidJourneyPrompt(string? prompt) returns string? {
    if prompt is string && prompt.length() > database:JOURNEY_MAX_PROMPT_LENGTH {
        return string `Keep the instruction under ${database:JOURNEY_MAX_PROMPT_LENGTH} characters.`;
    }
    if prompt is string && hasInstructionControlCharacters(prompt) {
        return "The instruction holds a character that can't be used.";
    }
    return ();
}

# The kind of block a section format is written as: the three card formats are all "cards", the two step formats "steps", and every other
# format is its own kind. The same table as FORMATS in the Python service.
#
# + format - The section's format
# + return - The block type
isolated function journeyFormatKind(string format) returns string {
    if format.startsWith("cards-") {
        return "cards";
    }
    if format.startsWith("steps-") {
        return "steps";
    }
    return format;
}

# The type of a stored block.
#
# + block - The block
# + return - Its type, or an empty text when it has none
isolated function journeyBlockKindOf(json block) returns string {
    if block is map<json> {
        json kind = block["type"];
        if kind is string {
            return kind;
        }
    }
    return "";
}

# A journey section as the answer to a change.
#
# + sectionId - The section
# + return - The section as an answer, or an error answer
isolated function journeySectionAnswer(int sectionId) returns http:Ok|http:NotFound|http:InternalServerError {
    types:AdminJourneySection|http:NotFound|http:InternalServerError section = journeySectionOrNotFound(sectionId);
    if section is types:AdminJourneySection {
        return <http:Ok>{body: section};
    }
    return section;
}

# Read a journey section after a change.
#
# + sectionId - The section
# + return - The section, or an error answer
isolated function journeySectionOrNotFound(int sectionId) returns types:AdminJourneySection|http:NotFound|http:InternalServerError {
    types:AdminJourneySection|error? section = database:getAdminJourneySection(sectionId);
    if section is error {
        string customError = "Error while reading the section";
        log:printError(customError, section);
        return <http:InternalServerError>{body: {message: customError}};
    }
    if section is () {
        return <http:NotFound>{body: {message: "That section doesn't exist any more."}};
    }
    return section;
}

# The answer to a change to a journey section that failed.
#
# + failure - What went wrong
# + customError - The message for an unexpected failure
# + return - 404 when the section is gone, otherwise 500
isolated function journeyChangeFailed(error failure, string customError) returns http:NotFound|http:InternalServerError {
    if failure is database:JourneySectionMissingError {
        return <http:NotFound>{body: {message: "That section doesn't exist any more."}};
    }
    log:printError(customError, failure);
    return <http:InternalServerError>{body: {message: customError}};
}
