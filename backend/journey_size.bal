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
import pitstop.smartsearch;
import pitstop.types;

import ballerina/http;
import ballerina/log;

// Contents that together are longer than the model can be given are never cut: the admin chooses which to summarise. This file asks the
// Smart Search service how long they are, and turns its answers into what the app is sent.

# Asks how long the linked contents of a section are together, with the summaries kept for them taken into account.
#
# + sectionId - The section
# + contentIds - The linked contents
# + choose - The contents the admin chose to summarise, or nil to only ask about the sizes
# + userJwt - The admin's login token, forwarded so the Smart Search service can check it
# + return - The plan, the linked contents it could not use, or an error answer
isolated function loadJourneyPlan(int sectionId, int[] contentIds, int[]? choose, string? userJwt)
        returns smartsearch:JourneyPlan|smartsearch:JourneyWriteRefused|http:ServiceUnavailable|http:InternalServerError {
    database:JourneySummaryMetaRow[]|error rows = database:getJourneySummaryMetas(sectionId);
    if rows is error {
        string customError = "Error while reading the summaries of the section";
        log:printError(customError, rows);
        return <http:InternalServerError>{body: {message: customError}};
    }
    // Only the contents linked now: a summary left behind by an unlink race must not push the list over the service's limit.
    smartsearch:JourneySummaryMeta[] metas = from database:JourneySummaryMetaRow row in rows
        where contentIds.indexOf(row.contentId) !is ()
        select {contentId: row.contentId.toString(), sourceHash: row.sourceHash, chars: row.summaryChars};
    smartsearch:JourneyPlan|smartsearch:JourneyWriteRefused|error plan = trap smartsearch:planJourneySize(contentIds, metas, choose, userJwt);
    if plan is smartsearch:JourneyWriteError {
        // The service says why in words for the admin (a content id it can't read, say).
        return <http:ServiceUnavailable>{body: {message: plan.message()}};
    }
    if plan is error {
        log:printError("Error while checking how long the linked contents are", plan, sectionId = sectionId);
        return <http:ServiceUnavailable>{body: {message: "Couldn't check how long the contents are. Try again in a moment."}};
    }
    return plan;
}

# The size check as the app is sent it.
#
# + plan - What the Smart Search service said
# + return - The size check, or an error when an id in it can't be read
isolated function journeySizePlanFrom(smartsearch:JourneyPlan plan) returns types:JourneySizePlan|error {
    types:JourneySizeContent[] contents = [];
    foreach smartsearch:JourneyPlanContent content in plan.contents {
        contents.push({
            contentId: check int:fromString(content.contentId),
            title: content.title,
            chars: content.chars,
            state: content.state == "summarized" ? "summarized" : (content.state == "stale" ? "stale" : "full"),
            effectiveChars: content.effectiveChars,
            minChars: content.minChars,
            canSummarize: content.canSummarize
        });
    }
    return {
        'limit: plan.'limit,
        fullTotal: plan.fullTotal,
        effectiveTotal: plan.effectiveTotal,
        usesSummaries: plan.usesSummaries,
        fits: plan.fits,
        contents
    };
}

# Checks, before a section is written, that the model can be given its linked contents, and gets the summaries to use in place of the
# contents that are too long. Nothing is written when they do not fit: the admin is asked which to summarise.
#
# + sectionId - The section
# + contentIds - The linked contents
# + userJwt - The admin's login token
# + return - The summaries to use (none when the contents fit whole), or an answer that stops the writing
isolated function checkJourneySize(int sectionId, int[] contentIds, string? userJwt)
        returns smartsearch:JourneySummaryText[]|http:Conflict|http:ServiceUnavailable|http:InternalServerError {
    types:JourneySummaryInfo[]|error infos = database:getJourneySummaries(sectionId);
    if infos is error {
        string customError = "Error while reading the summaries of the section";
        log:printError(customError, infos);
        return <http:InternalServerError>{body: {message: customError}};
    }
    foreach types:JourneySummaryInfo info in infos {
        if info.status == "summarizing" {
            return <http:Conflict>{body: {code: "summarizing", message: "Contents of this section are being summarised. Wait for that to finish."}};
        }
    }
    smartsearch:JourneyPlan|smartsearch:JourneyWriteRefused|http:ServiceUnavailable|http:InternalServerError plan =
        loadJourneyPlan(sectionId, contentIds, (), userJwt);
    if plan is http:ServiceUnavailable|http:InternalServerError {
        return plan;
    }
    if plan is smartsearch:JourneyWriteRefused {
        // Some contents have no text: the writing says which, and why, with the reasons the index gives.
        return [];
    }
    if !plan.fits {
        return <http:Conflict>{body: {code: "toolong", message: "The linked contents are too long to be read together. Summarise some of them first."}};
    }
    if !plan.usesSummaries {
        return [];
    }
    map<boolean> used = {};
    foreach smartsearch:JourneyPlanContent content in plan.contents {
        if content.state == "summarized" {
            used[content.contentId] = true;
        }
    }
    database:JourneySummaryTextRow[]|error texts = database:getJourneySummaryTexts(sectionId);
    if texts is error {
        string customError = "Error while reading the summaries of the section";
        log:printError(customError, texts);
        return <http:InternalServerError>{body: {message: customError}};
    }
    // The summaries were read after the plan was made: if another run replaced one meanwhile, the plan's "fits" is no longer true of what would
    // be sent, so the admin is sent back to the sizes instead of a writing being accepted that would then fail.
    if !summariesMatchPlan(plan, texts) {
        return <http:Conflict>{body: {code: "toolong", message: "The summaries of this section changed while this was starting. Check the sizes, then try again."}};
    }
    return from database:JourneySummaryTextRow text in texts
        where used.hasKey(text.contentId.toString())
        select {contentId: text.contentId.toString(), sourceHash: text.sourceHash, text: text.summary};
}

# Whether the summaries read are the very ones the plan counted: each content the plan counted by its summary has a ready summary made from
# the same text, with the length the plan used.
#
# + plan - What the Smart Search service said about the sizes
# + texts - The ready summaries, with their text
# + return - True when every summary the plan counted is there as counted
isolated function summariesMatchPlan(smartsearch:JourneyPlan plan, database:JourneySummaryTextRow[] texts) returns boolean {
    map<database:JourneySummaryTextRow> byContent = {};
    foreach database:JourneySummaryTextRow text in texts {
        byContent[text.contentId.toString()] = text;
    }
    foreach smartsearch:JourneyPlanContent content in plan.contents {
        if content.state != "summarized" {
            continue;
        }
        database:JourneySummaryTextRow? text = byContent[content.contentId];
        if text is () || text.sourceHash != content.hash || text.summary.length() != content.effectiveChars {
            return false;
        }
    }
    return true;
}
