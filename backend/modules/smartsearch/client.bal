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

import ballerina/http;

// Smart Search runs as a separate Python service - the AI libraries
// it needs are far more mature there than in Ballerina today.
public configurable SmartSearchServiceConfig? smartSearchServiceConfig = ();

configurable boolean smartSearchEnabled = false;

// How often each indexed content item is checked for changes to its file or page, in days (1 to 365). Anything else
// uses 7.
configurable int sourceRecheckDays = DEFAULT_SOURCE_RECHECK_DAYS;

// How often the backend looks for items that are due a check, in minutes (1 to 1440). Anything else uses 1440, once a day.
configurable int sourceCheckIntervalMinutes = DEFAULT_SOURCE_CHECK_INTERVAL_MINUTES;

// Optional. When the content that was indexed before change checking existed was indexed (or a little before), as a
// time like "2026-10-26T00:00:00+05:30". Such content has no saved version, and its confirmed date keeps moving forward,
// so an edit made after it was indexed could look older than that date. This fixed time stops that.
configurable string? sourceBaselineDate = ();

// Used for search and delete - safe to retry, neither has a side effect
// that duplicates on a second attempt.
final http:Client? smartSearchServiceClient = smartSearchEnabled ? check initSmartSearchClient(true) : ();

// Used only for /ingest-drive-link. No retry - a retried POST after a
// connection failure can land while the first attempt's background
// indexing job is still running, producing two overlapping jobs and
// duplicate vectors for the same document.
final http:Client? smartSearchIngestClient = smartSearchEnabled ? check initSmartSearchClient(false) : ();

isolated function getSearchClient() returns http:Client|error {
    return smartSearchServiceClient ?: error("Smart Search is off");
}

isolated function getIngestClient() returns http:Client|error {
    return smartSearchIngestClient ?: error("Smart Search is off");
}

final http:RetryConfig & readonly smartSearchRetryConfig = {
    count: 2,
    interval: 2,
    backOffFactor: 2.0,
    maxWaitInterval: 10,
    statusCodes: [http:STATUS_INTERNAL_SERVER_ERROR, http:STATUS_BAD_GATEWAY,
        http:STATUS_SERVICE_UNAVAILABLE, http:STATUS_GATEWAY_TIMEOUT]
};

# Builds a client for the Smart Search service. Goes through Choreo's
# gateway when oauthConfig is set, and straight to the service when it isn't.
#
# + withRetry - Whether transient failures on this client retry
# + return - The client, or an error if it could not be initialised
isolated function initSmartSearchClient(boolean withRetry) returns http:Client|error {
    // HTTP/1.1 - the Python server (uvicorn) doesn't support the HTTP/2
    // cleartext upgrade Ballerina otherwise attempts for larger bodies.
    SmartSearchServiceConfig? configured = smartSearchServiceConfig;
    if configured is () {
        return error("Smart Search is on, but its service settings are not configured");
    }

    Oauth2Config? oauthConfig = configured.oauthConfig;
    if oauthConfig is () {
        return withRetry
            ? new (configured.apiEndpoint, {
                httpVersion: http:HTTP_1_1,
                timeout: 300,
                retryConfig: smartSearchRetryConfig
            })
            : new (configured.apiEndpoint, {
                httpVersion: http:HTTP_1_1,
                timeout: 300
            });
    }
    return withRetry
        ? new (configured.apiEndpoint, {
            auth: {...oauthConfig},
            httpVersion: http:HTTP_1_1,
            timeout: 300,
            retryConfig: smartSearchRetryConfig
        })
        : new (configured.apiEndpoint, {
            auth: {...oauthConfig},
            httpVersion: http:HTTP_1_1,
            timeout: 300
        });
}

// Used for writing a message, and for writing an answer again. No retry - a second attempt would pay for the same text
// twice - and a shorter timeout than the others, so a slow service is reported to the user rather than waited on.
final http:Client? smartSearchComposeClient =
    smartSearchEnabled ? check initSmartSearchComposeClient(COMPOSE_TIMEOUT_SECONDS) : ();

// Used only for the search before writing a message: no retry and a short timeout.
final http:Client? smartSearchComposeSearchClient =
    smartSearchEnabled ? check initSmartSearchComposeClient(COMPOSE_SEARCH_TIMEOUT_SECONDS) : ();

// Used for the status checks of the background marker sync: no retry and a short timeout, since each one holds the lock that edits and
// retries share, and a stalled call must not keep them waiting.
final http:Client? smartSearchStatusClient =
    smartSearchEnabled ? check initSmartSearchComposeClient(STATUS_CHECK_TIMEOUT_SECONDS) : ();

isolated function getStatusClient() returns http:Client|error {
    return smartSearchStatusClient ?: error("Smart Search is off");
}

// Used for writing a journey section: no retry, and long enough for the service to read the contents and ask the model.
final http:Client? smartSearchJourneyClient =
    smartSearchEnabled ? check initSmartSearchComposeClient(JOURNEY_TIMEOUT_SECONDS) : ();

isolated function getJourneyClient() returns http:Client|error {
    return smartSearchJourneyClient ?: error("Smart Search is off");
}

isolated function getComposeClient() returns http:Client|error {
    return smartSearchComposeClient ?: error("Smart Search is off");
}

isolated function getComposeSearchClient() returns http:Client|error {
    return smartSearchComposeSearchClient ?: error("Smart Search is off");
}

# Builds a client with no retry that gives up after the given time.
#
# + timeoutSeconds - How long one call may take
# + return - The client, or an error if it could not be initialised
isolated function initSmartSearchComposeClient(decimal timeoutSeconds) returns http:Client|error {
    SmartSearchServiceConfig? configured = smartSearchServiceConfig;
    if configured is () {
        return error("Smart Search is on, but its service settings are not configured");
    }
    Oauth2Config? oauthConfig = configured.oauthConfig;
    if oauthConfig is () {
        return new (configured.apiEndpoint, {httpVersion: http:HTTP_1_1, timeout: timeoutSeconds});
    }
    return new (configured.apiEndpoint, {
        auth: {...oauthConfig},
        httpVersion: http:HTTP_1_1,
        timeout: timeoutSeconds
    });
}
