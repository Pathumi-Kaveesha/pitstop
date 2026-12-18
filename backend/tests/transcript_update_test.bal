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

import pitstop.smartsearch;

import ballerina/test;

const string OLD_LINK = "https://intranet.example.com/page";
const string NEW_LINK = "https://intranet.example.com/other";
const string OLD_DOC = "https://docs.google.com/document/d/old/edit";
const string NEW_DOC = "https://docs.google.com/document/d/new/edit";

const string ALLOWED = "allowed";
const string CLEARED = "allowed, and the saved transcript link is cleared";

// What an update comes to, in words: why it is refused, or that it is allowed (and whether it clears the saved transcript link).
function outcomeOf(smartsearch:TranscriptUpdateOutcome outcome) returns string {
    string? refusal = outcome.refusal;
    if refusal is string {
        return refusal;
    }
    return outcome.clearTranscript ? CLEARED : ALLOWED;
}

function verdict(string previousType, string? previousSubtype, string previousLink, string? previousTranscript, string newType,
        string? newSubtype, string? newLink, string? transcriptLink) returns string {
    return outcomeOf(smartsearch:checkTranscriptUpdate(previousType, previousSubtype, previousLink, previousTranscript, newType,
            newSubtype, newLink, transcriptLink));
}

// A website that is saved with a transcript link and is edited: [new link, new transcript link].
function websiteEdits() returns map<[string?, string?, string]>|error => {
    "its link changes and its transcript is not mentioned": [NEW_LINK, (), smartsearch:TRANSCRIPT_MUST_FOLLOW_WEB_PAGE_LINK],
    "its link changes and the same transcript is sent again": [NEW_LINK, OLD_DOC, smartsearch:TRANSCRIPT_MUST_FOLLOW_WEB_PAGE_LINK],
    "its link changes and the transcript is removed": [NEW_LINK, "", ALLOWED],
    "its link changes and a new transcript is given": [NEW_LINK, NEW_DOC, ALLOWED],
    "its link stays and the transcript is not mentioned": [(), (), ALLOWED],
    "its link stays and the transcript is removed": [(), "", ALLOWED],
    "its transcript is replaced": [(), NEW_DOC, ALLOWED],
    "its transcript is replaced by a link that is not a Drive one": [(), "https://example.com/notes", smartsearch:TRANSCRIPT_NOT_INDEXABLE]
};

@test:Config {dataProvider: websiteEdits}
function testWebsiteWithTranscriptIsEdited(string? newLink, string? transcriptLink, string expected) {
    test:assertEquals(verdict("external", "generic", OLD_LINK, OLD_DOC, "external", "generic", newLink,
            transcriptLink), expected);
}

@test:Config {}
function testWebsiteWithoutTranscriptChangesItsLink() {
    test:assertEquals(verdict("external", "generic", OLD_LINK, (), "external", "generic", NEW_LINK, ()),
            ALLOWED);
    test:assertEquals(verdict("external", (), OLD_LINK, "", "external", (), NEW_LINK, ()), ALLOWED);
}

@test:Config {}
function testWebsiteGetsATranscriptOrAnInvalidOne() {
    test:assertEquals(verdict("external", "generic", OLD_LINK, (), "external", "generic", (), NEW_DOC),
            ALLOWED);
    test:assertEquals(verdict("external", "generic", OLD_LINK, (), "external", "generic", (), "  "),
            ALLOWED);
    test:assertEquals(verdict("external", "generic", OLD_LINK, (), "external", "generic", (),
            "https://example.com/notes"), smartsearch:TRANSCRIPT_NOT_INDEXABLE);
}

// A video, a course or a record becomes a web page.
function becomesWebPage() returns map<[string, string?, string?, string?, string]>|error => {
    "a video, link changed, transcript not mentioned": ["external", "video", NEW_LINK, (), CLEARED],
    "a video, link unchanged, transcript not mentioned": ["external", "video", (), (), CLEARED],
    "a video, link changed, transcript removed": ["external", "video", NEW_LINK, "", ALLOWED],
    "a video, link changed, a new transcript given": ["external", "video", NEW_LINK, NEW_DOC, ALLOWED],
    "a video, link changed, the same transcript given again": ["external", "video", NEW_LINK, OLD_DOC, ALLOWED],
    "a course, link changed, transcript not mentioned": ["lms", (), NEW_LINK, (), CLEARED],
    "a Salesforce record, link changed, transcript not mentioned": ["salesforce", (), NEW_LINK, (), CLEARED]
};

@test:Config {dataProvider: becomesWebPage}
function testRequiredKindBecomesAWebPage(string previousType, string? previousSubtype, string? newLink, string? transcriptLink,
        string expected) {
    test:assertEquals(verdict(previousType, previousSubtype, OLD_LINK, OLD_DOC, "external", "generic",
            newLink, transcriptLink), expected);
}

@test:Config {}
function testWebPageBecomesAVideo() {
    // Needs a transcript: one is given, or the saved one is kept, or the update is refused.
    test:assertEquals(verdict("external", "generic", OLD_LINK, (), "external", "video", (), NEW_DOC),
            ALLOWED);
    test:assertEquals(verdict("external", "generic", OLD_LINK, (), "external", "video", (), ()),
            smartsearch:TRANSCRIPT_REQUIRED);
    test:assertEquals(verdict("external", "generic", OLD_LINK, OLD_DOC, "external", "video", (), ()),
            ALLOWED);
    // The saved one described the old link, so a new link needs a transcript of its own.
    test:assertEquals(verdict("external", "generic", OLD_LINK, OLD_DOC, "external", "video", NEW_LINK, ()),
            smartsearch:TRANSCRIPT_MUST_FOLLOW_LINK);
    test:assertEquals(verdict("external", "generic", OLD_LINK, OLD_DOC, "external", "video", NEW_LINK,
            NEW_DOC), ALLOWED);
}

// A video that stays a video.
function videoEdits() returns map<[string?, string?, string]>|error => {
    "its link changes and its transcript is not mentioned": [NEW_LINK, (), smartsearch:TRANSCRIPT_MUST_FOLLOW_LINK],
    "its link changes and a new transcript is given": [NEW_LINK, NEW_DOC, ALLOWED],
    "its transcript is removed": [(), "", smartsearch:TRANSCRIPT_NOT_REMOVABLE],
    "its transcript is not a Drive link": [(), "https://example.com/notes", smartsearch:TRANSCRIPT_NOT_INDEXABLE],
    "only its title changes": [(), (), ALLOWED]
};

@test:Config {dataProvider: videoEdits}
function testVideoIsEdited(string? newLink, string? transcriptLink, string expected) {
    test:assertEquals(verdict("external", "video", OLD_LINK, OLD_DOC, "external", "video", newLink,
            transcriptLink), expected);
}

@test:Config {}
function testKindThatNeverHasATranscriptDropsAnySaved() {
    test:assertEquals(verdict("external", "video", OLD_LINK, OLD_DOC, "external", "pdf", (), ()), CLEARED);
    test:assertEquals(verdict("external", "generic", OLD_LINK, OLD_DOC, "slides", (), NEW_LINK, ()), CLEARED);
    test:assertEquals(verdict("external", "generic", OLD_LINK, (), "external", "pdf", NEW_LINK, ()), ALLOWED);
    test:assertEquals(verdict("external", "generic", OLD_LINK, "", "external", "pdf", (), ()), ALLOWED);
}
