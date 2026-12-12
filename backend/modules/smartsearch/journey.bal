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

// Writing one section of a Sales Journey from the indexed text of its linked contents. Its types, limits and client are in
// types.bal, constants.bal and client.bal.

// How many sections are being written right now.
isolated int journeyWritesInFlight = 0;

# Takes one of the places for writing a section, when there is one free.
#
# + return - False when too many sections are already being written
isolated function tryStartJourneyWrite() returns boolean {
    lock {
        if journeyWritesInFlight >= MAX_JOURNEY_WRITES_IN_FLIGHT {
            return false;
        }
        journeyWritesInFlight += 1;
        return true;
    }
}

# Gives a place for writing a section back.
isolated function finishJourneyWrite() {
    lock {
        journeyWritesInFlight = int:max(0, journeyWritesInFlight - 1);
    }
}

# What the Smart Search service says when it can't write a section, as one short line for the admin.
#
# + response - Its answer
# + return - The reason it gave, or a general one
isolated function journeyFailureMessage(http:Response response) returns string {
    json|error body = response.getJsonPayload();
    if body is map<json> && response.statusCode is 400|409|502 {
        json detail = body["detail"];
        if detail is string && detail.trim() != "" {
            string line = stripControlCharacters(detail).trim();
            return line.length() > MAX_JOURNEY_MESSAGE_LENGTH ? line.substring(0, MAX_JOURNEY_MESSAGE_LENGTH) : line;
        }
    }
    return "The section could not be written. Try again in a moment.";
}

# Asks the Smart Search service to write a section.
#
# + title - The section title
# + contentIds - The linked contents
# + format - The format the admin chose
# + prompt - The author instruction, or an empty text
# + current - The current draft block, when the author asks for a revision of it
# + userJwt - The caller's login token, forwarded so the service can check it
# + return - The section, the linked contents it could not use, or an error
isolated function askJourneyService(string title, int[] contentIds, string format, string prompt, json? current,
        JourneySummaryText[] summaries, string? userJwt) returns JourneyWritten|JourneyWriteRefused|error {
    // No retry: a second attempt after a slow answer would only pay for the same section twice.
    http:Client journeyClient = check getJourneyClient();
    JourneyPayload payload = {title, contentIds: from int id in contentIds
        select id.toString(), format, prompt, current, summaries};
    http:Response response = check journeyClient->post("/journey/section", payload, userJwtHeaders(userJwt));
    if response.statusCode == http:STATUS_TOO_MANY_REQUESTS {
        return error JourneyBusyError("Other sections are being written. Try again in a minute.");
    }
    if response.statusCode != http:STATUS_OK {
        return error JourneyWriteError(journeyFailureMessage(response));
    }
    JourneyAnswer answer = check (check response.getJsonPayload()).cloneWithType();
    if answer.status == "toolong" {
        return error JourneyTooLongError("The linked contents are too long to be read together.");
    }
    if answer.status == "problems" {
        JourneyWriteProblem[] problems = check (answer.problems ?: []).cloneWithType();
        return {problems};
    }
    json[]? blocks = answer.blocks;
    if answer.status != "ok" || blocks is () || blocks.length() == 0 {
        return error JourneyWriteError("The section could not be written. Try again in a moment.");
    }
    JourneyWrittenSource[] sources = check (answer.sources ?: []).cloneWithType();
    return {blocks, sources};
}

# Writes one section of a Sales Journey from the indexed text of the contents linked to it. Nothing is written unless every
# linked content can be read, and the answer then says which cannot and why.
#
# + title - The section title
# + contentIds - The linked contents
# + format - The format the admin chose
# + prompt - The author instruction, or an empty text
# + current - The current draft block, when the author asks for a revision of it
# + summaries - Summaries to use for contents that are too long to be read whole
# + userJwt - The caller's login token, forwarded so the service can check it
# + return - The section, the linked contents it could not use, JourneyBusyError when too many are being written, JourneyTooLongError when the contents are too long, or another error
public isolated function writeJourneySection(string title, int[] contentIds, string format, string prompt, json? current,
        JourneySummaryText[] summaries, string? userJwt) returns JourneyWritten|JourneyWriteRefused|error {
    if !tryStartJourneyWrite() {
        return error JourneyBusyError("Other sections are being written. Try again in a minute.");
    }
    // Trapped, so that a failure inside can't leave the place taken for good.
    JourneyWritten|JourneyWriteRefused|error result = trap askJourneyService(title, contentIds, format, prompt, current, summaries, userJwt);
    finishJourneyWrite();
    return result;
}

# Asks the Smart Search service to check a block an admin edited by hand. No model is called.
#
# + format - The section's format
# + block - The edited block
# + sourceCount - How many contents the draft was written from
# + userJwt - The caller's login token, forwarded so the service can check it
# + return - The block, cleaned, JourneyWriteError with the reason for the admin when the block was rejected, JourneyCheckUnavailableError when the check could not be made, or another error
public isolated function checkJourneyBlock(string format, json block, int sourceCount, string? userJwt) returns json|error {
    http:Client journeyClient = check getJourneyClient();
    http:Response response = check journeyClient->post("/journey/check-block", {format, block, sourceCount}, userJwtHeaders(userJwt));
    if response.statusCode != http:STATUS_OK {
        // 400, 413 and 422 are the service saying the block is wrong. Anything else (a 503, a refused login, a busy service) means the check
        // could not be made, which says nothing about the edit.
        if response.statusCode == http:STATUS_BAD_REQUEST {
            return error JourneyWriteError(journeyFailureMessage(response));
        }
        if response.statusCode is 413|422 {
            return error JourneyWriteError("The edited section is too large or is not in the right shape.");
        }
        return error JourneyCheckUnavailableError("The edit could not be checked right now. Try again in a moment.");
    }
    json payload = check response.getJsonPayload();
    if payload is map<json> {
        json checked = payload["block"];
        if checked is map<json> {
            return checked;
        }
    }
    return error JourneyWriteError("The section could not be checked. Try again in a moment.");
}

# Asks the Smart Search service how long the linked contents are together, and, for the contents an admin chose to summarise, what each
# is to be shortened to. No model is called.
#
# + contentIds - The linked contents
# + summaries - The summaries kept for them, and the texts those were made from
# + choose - The contents the admin chose to summarise, or nil to only ask about the sizes
# + userJwt - The caller's login token, forwarded so the service can check it
# + return - The plan, the linked contents it could not use, or an error
public isolated function planJourneySize(int[] contentIds, JourneySummaryMeta[] summaries, int[]? choose, string? userJwt)
        returns JourneyPlan|JourneyWriteRefused|error {
    http:Client journeyClient = check getJourneyClient();
    map<json> payload = {contentIds: from int id in contentIds
        select id.toString(), summaries: summaries.toJson()};
    if choose is int[] {
        payload["summarize"] = from int id in choose
            select id.toString();
    }
    http:Response response = check journeyClient->post("/journey/plan", payload, userJwtHeaders(userJwt));
    if response.statusCode != http:STATUS_OK {
        return error JourneyWriteError(journeyFailureMessage(response));
    }
    json body = check response.getJsonPayload();
    if body is map<json> && body["status"] == "problems" {
        JourneyWriteProblem[] problems = check (body["problems"]).cloneWithType();
        return {problems};
    }
    JourneyPlan plan = check body.cloneWithType();
    return plan;
}

# Asks the Smart Search service to shorten one part of one content. It uses one of the places for writing a section while it does.
#
# + contentId - The content
# + sourceHash - The hash of the text the plan was made from: the part is only summarised while the content is still that text
# + part - Which part, from 0
# + parts - How many parts the plan has
# + targetChars - How long the whole summary of the content may be
# + userJwt - The caller's login token, forwarded so the service can check it
# + return - The summary of the part, JourneyBusyError when no place is free, JourneyWriteError with the reason for the admin, or another error
public isolated function summarizeJourneyPart(int contentId, string sourceHash, int part, int parts, int targetChars, string? userJwt)
        returns string|error {
    if !tryStartJourneyWrite() {
        return error JourneyBusyError("Other sections are being written. Try again in a minute.");
    }
    // Trapped, so that a failure inside can't leave the place taken for good.
    string|error result = trap askJourneyPart(contentId, sourceHash, part, parts, targetChars, userJwt);
    finishJourneyWrite();
    return result;
}

isolated function askJourneyPart(int contentId, string sourceHash, int part, int parts, int targetChars, string? userJwt) returns string|error {
    http:Client journeyClient = check getJourneyClient();
    map<json> payload = {contentId: contentId.toString(), sourceHash, part, parts, targetChars};
    http:Response response = check journeyClient->post("/journey/summarize-part", payload, userJwtHeaders(userJwt));
    if response.statusCode == http:STATUS_TOO_MANY_REQUESTS {
        return error JourneyBusyError("Other sections are being written. Try again in a minute.");
    }
    if response.statusCode != http:STATUS_OK {
        return error JourneyWriteError(journeyFailureMessage(response));
    }
    json body = check response.getJsonPayload();
    if body is map<json> {
        json text = body["text"];
        if text is string && text.trim() != "" {
            return text;
        }
    }
    return error JourneyWriteError("The summary could not be made. Try again in a moment.");
}
