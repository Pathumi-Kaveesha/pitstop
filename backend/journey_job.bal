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

import ballerina/lang.runtime;
import ballerina/log;

# Writes a journey section's draft in the background and records how it went. It is started when an admin asks for a draft, and
# it ends by saving the draft or by recording why there is none, so a section is never left "being written": the admin may have left
# the page by then, and finds the result when they come back.
#
# + sectionId - The section
# + token - Identifies this writing; a result is only kept while this is still the current one
# + title - The section title
# + contentIds - The linked contents
# + titles - The titles of the linked contents, by id
# + format - The format the admin chose
# + prompt - The author instruction, or an empty text
# + current - The current draft block when it is being revised, or nil
# + userJwt - The admin's login token, forwarded so the Smart Search service can check it
# + admin - Email of the admin
# + inputs - The format and instruction of a new writing, saved with the draft, or nil for a revision
# + summaries - Summaries to use for contents that are too long to be read whole
isolated function runJourneyGeneration(int sectionId, string token, string title, int[] & readonly contentIds,
        map<string> & readonly titles, string format, string prompt, json & readonly current, string? userJwt, string admin, string? inputs,
        smartsearch:JourneySummaryText[] & readonly summaries) {
    string failure = "The section could not be written. Try again in a moment.";
    string? problemsText = ();
    smartsearch:JourneyWritten|smartsearch:JourneyWriteRefused|error written =
        trap smartsearch:writeJourneySection(title, contentIds, format, prompt, current is () ? () : current, summaries, userJwt);
    if written is smartsearch:JourneyWritten {
        // The sources must be exactly the linked contents, so what is stored says what the text was written from.
        types:JourneySource[] sources = from smartsearch:JourneyWrittenSource item in written.sources
            select {contentId: item.contentId, title: item.title, truncated: item.truncated, summarized: item.summarized};
        boolean sourcesMatch = sources.length() == contentIds.length();
        map<boolean> named = {};
        foreach types:JourneySource item in sources {
            // Each linked content once: as many sources as contents, all of them linked, and none twice.
            if !titles.hasKey(item.contentId) || named.hasKey(item.contentId) {
                sourcesMatch = false;
            }
            named[item.contentId] = true;
        }
        string blocksText = written.blocks.toJsonString();
        string sourcesText = sources.toJsonString();
        if !sourcesMatch {
            log:printError("Smart Search wrote a journey section from other contents than asked", sectionId = sectionId);
        } else if blocksText.length() > database:JOURNEY_MAX_STORED_LENGTH || sourcesText.length() > database:JOURNEY_MAX_STORED_LENGTH {
            failure = "The written section is too large to save.";
        } else {
            error? saved = database:saveJourneyDraft(sectionId, token, blocksText, sourcesText, admin, inputs, format);
            if saved is () {
                return;
            }
            if saved is database:JourneySectionMissingError {
                // The section was deleted meanwhile, or a newer writing took over: there is nothing to record.
                return;
            }
            if saved is database:JourneyFormatChangedError {
                // Not saved: it would be a block that does not fit the section. The writing ends as failed, with the reason.
                failure = "The format of the section changed while it was being written, so nothing was saved. Write it again.";
            } else {
                log:printError("Error while saving the written journey section", saved, sectionId = sectionId);
            }
        }
    } else if written is smartsearch:JourneyWriteRefused {
        types:JourneyProblem[] problems = from smartsearch:JourneyWriteProblem problem in written.problems
            let int|error id = int:fromString(problem.contentId)
            where id is int
            select {contentId: id, title: titles[id.toString()] ?: string `Content ${id}`, message: problem.message};
        if problems.length() > 0 {
            failure = "Some of the linked contents can't be used. Fix them, or take them out, and try again.";
            problemsText = problems.toJsonString();
        } else {
            log:printError("Smart Search refused a journey section without saying why", sectionId = sectionId);
        }
    } else if written is smartsearch:JourneyTooLongError {
        // The contents changed after the admin was asked what to summarise (or a summary no longer matches), so they are too long now.
        failure = "The linked contents are too long to be read together now. Choose Write again to see which to summarise.";
    } else if written is smartsearch:JourneyBusyError || written is smartsearch:JourneyWriteError {
        log:printError("Smart Search could not write a journey section", written, sectionId = sectionId);
        failure = written.message();
    } else {
        log:printError("Error while writing a journey section", written, sectionId = sectionId);
    }
    error? recorded = database:failJourneyGeneration(sectionId, token, failure, problemsText);
    if recorded is error {
        log:printError("Error while recording that a journey section was not written", recorded, sectionId = sectionId);
    }
}

# The work of summarising one content stopped because it is not the current work any more (the content was unlinked, or it was started again).
type JourneySummaryCancelledError distinct error;

# Summarises the contents an admin chose, one after the other, part by part, and records how each went. It ends every content by saving
# its summary or the reason it has none, so nothing is left "summarising" for ever: the admin may have left the page, and finds the
# result when they come back.
#
# + sectionId - The section
# + token - Identifies this work; progress and results are only kept while it is the current work
# + jobs - The contents to summarise, as planned
# + userJwt - The admin's login token, forwarded so the Smart Search service can check it
isolated function runJourneySummaries(int sectionId, string token, types:JourneySummaryJob[] & readonly jobs, string? userJwt) {
    foreach types:JourneySummaryJob job in jobs {
        string|error summary = trap summarizeJourneyContent(sectionId, token, job, userJwt);
        if summary is string {
            boolean|error saved = database:saveJourneySummary(sectionId, job.contentId, token, summary);
            if saved is error {
                log:printError("Error while saving a journey summary", saved, sectionId = sectionId, contentId = job.contentId);
                recordJourneySummaryFailure(sectionId, job.contentId, token, "The summary could not be saved. Try again.");
            }
        } else if summary is JourneySummaryCancelledError {
            log:printInfo("A journey summary was stopped: it is not the current work any more", sectionId = sectionId, contentId = job.contentId);
        } else if summary is smartsearch:JourneyWriteError {
            recordJourneySummaryFailure(sectionId, job.contentId, token, summary.message());
        } else {
            log:printError("Error while summarising a content for a journey section", summary, sectionId = sectionId, contentId = job.contentId);
            recordJourneySummaryFailure(sectionId, job.contentId, token, "The content could not be summarised. Try again in a moment.");
        }
    }
}

isolated function recordJourneySummaryFailure(int sectionId, int contentId, string token, string message) {
    boolean|error recorded = database:failJourneySummary(sectionId, contentId, token, message);
    if recorded is error {
        log:printError("Error while recording that a journey summary was not made", recorded, sectionId = sectionId, contentId = contentId);
    }
}

# One content, part by part. The summary is never longer than planned.
#
# + sectionId - The section
# + token - Identifies this work
# + job - The content to summarise
# + userJwt - The admin's login token
# + return - The summary, JourneySummaryCancelledError when this is not the current work any more, or an error
isolated function summarizeJourneyContent(int sectionId, string token, types:JourneySummaryJob job, string? userJwt) returns string|error {
    string[] summarized = [];
    foreach int part in 0 ..< job.parts {
        string text = check summarizeJourneyPartWhenFree(sectionId, token, job, part, userJwt);
        summarized.push(text);
        boolean moved = check database:updateJourneySummaryProgress(sectionId, job.contentId, token, part + 1);
        if !moved {
            return error JourneySummaryCancelledError("Not the current work.");
        }
    }
    string joined = string:'join("\n", ...summarized);
    return joined.length() > job.targetChars ? joined.substring(0, job.targetChars) : joined;
}

# One part, waiting for a free place for writing when the others are all taken. Before every attempt, the first and each one after a wait, it
# is checked that this work still owns the content's summary, so no model call is started for work that is not wanted any more.
#
# + sectionId - The section
# + token - Identifies this work
# + job - The content
# + part - Which part, from 0
# + userJwt - The admin's login token
# + return - The summary of the part, JourneySummaryCancelledError when this is not the current work any more, or an error
isolated function summarizeJourneyPartWhenFree(int sectionId, string token, types:JourneySummaryJob job, int part, string? userJwt) returns string|error {
    foreach int attempt in 1 ... JOURNEY_PART_TRIES {
        boolean owned = check database:ownsJourneySummary(sectionId, job.contentId, token);
        if !owned {
            return error JourneySummaryCancelledError("Not the current work.");
        }
        string|error text = smartsearch:summarizeJourneyPart(job.contentId, job.sourceHash, part, job.parts, job.targetChars, userJwt);
        if text is smartsearch:JourneyBusyError && attempt < JOURNEY_PART_TRIES {
            runtime:sleep(JOURNEY_PART_WAIT_SECONDS);
            continue;
        }
        if text is smartsearch:JourneyBusyError {
            return error smartsearch:JourneyWriteError("The AI is busy with other sections. Try again in a few minutes.");
        }
        return text;
    }
    return error smartsearch:JourneyWriteError("The AI is busy with other sections. Try again in a few minutes.");
}
