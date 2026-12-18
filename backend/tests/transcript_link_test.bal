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

const string WEBSITE = "https://intranet.example.com/page";
const string DOC = "https://docs.google.com/document/d/abc/edit";

function transcriptCases() returns map<[string, string?, string?, boolean]>|error => {
    "a website with a transcript link": ["external", "generic", DOC, true],
    "a website with no subtype and a transcript link": ["external", (), DOC, true],
    "a website with an empty transcript link": ["external", "generic", "", false],
    "a website with a blank transcript link": ["external", "generic", "   ", false],
    "a website with no transcript link": ["external", "generic", (), false],
    "a Google Doc never reads a transcript": ["external", "gdoc", DOC, false],
    "a PDF never reads a transcript": ["external", "pdf", DOC, false],
    "a video always does, even without one": ["external", "video", (), true],
    "a course always does": ["lms", (), (), true],
    "a Salesforce record always does": ["salesforce", (), (), true],
    "a slide deck never does": ["slides", (), DOC, false]
};

@test:Config {dataProvider: transcriptCases}
function testUsesTranscript(string contentType, string? contentSubtype, string? transcriptLink, boolean expected) {
    test:assertEquals(smartsearch:usesTranscript(contentType, contentSubtype, transcriptLink), expected);
}

@test:Config {}
function testOnlyAWebsiteMayAddATranscriptOptionally() {
    test:assertTrue(smartsearch:allowsOptionalTranscript("external", "generic"));
    test:assertTrue(smartsearch:allowsOptionalTranscript("external", ()));
    test:assertTrue(smartsearch:allowsOptionalTranscript("external", " "));
    test:assertFalse(smartsearch:allowsOptionalTranscript("external", "gdoc"));
    test:assertFalse(smartsearch:allowsOptionalTranscript("external", "pdf"));
    // The types that need one are not optional about it
    test:assertFalse(smartsearch:allowsOptionalTranscript("external", "video"));
    test:assertFalse(smartsearch:allowsOptionalTranscript("lms", ()));
    test:assertFalse(smartsearch:allowsOptionalTranscript("salesforce", ()));
}

@test:Config {}
function testAWebsiteIsReadFromItsOwnLinkUnlessATranscriptIsAdded() {
    test:assertEquals(smartsearch:indexingLinkFor("external", "generic", WEBSITE, ()), WEBSITE);
    test:assertEquals(smartsearch:indexingLinkFor("external", "generic", WEBSITE, ""), WEBSITE);
    test:assertEquals(smartsearch:indexingLinkFor("external", "generic", WEBSITE, DOC), DOC);
    test:assertEquals(smartsearch:displayLinkFor("external", "generic", WEBSITE, ()), ());
    test:assertEquals(smartsearch:displayLinkFor("external", "generic", WEBSITE, ""), ());
    // The website is what people open; the stand-in document is never shown
    test:assertEquals(smartsearch:displayLinkFor("external", "generic", WEBSITE, DOC), WEBSITE);
}

@test:Config {}
function testTheTypesThatNeedATranscriptKeepTheirRules() {
    test:assertEquals(smartsearch:indexingLinkFor("external", "video", "https://video.example.com/v", DOC), DOC);
    test:assertEquals(smartsearch:indexingLinkFor("external", "video", "https://video.example.com/v", ()), ());
    test:assertEquals(smartsearch:indexingLinkFor("lms", (), "https://lms.example.com/c", DOC), DOC);
    test:assertEquals(smartsearch:displayLinkFor("lms", (), "https://lms.example.com/c", DOC),
        "https://lms.example.com/c");
    // A Google Doc and a PDF are read from their own link, whatever is stored in the transcript column
    test:assertEquals(smartsearch:indexingLinkFor("external", "gdoc", DOC, "https://other.example.com"), DOC);
    test:assertEquals(smartsearch:displayLinkFor("external", "gdoc", DOC, "https://other.example.com"), ());
}

@test:Config {}
function testTheLinkIsJudgedByWhatIsActuallyRead() {
    // A website is read as a web page
    test:assertTrue(smartsearch:isContentLinkIndexable("external", "generic", (), WEBSITE));
    // A Drive link as the website's own link was never fetched, so it still isn't indexable
    test:assertFalse(smartsearch:isContentLinkIndexable("external", "generic", (), DOC));
    // With a transcript added, what is read is that Google Doc
    test:assertTrue(smartsearch:isContentLinkIndexable("external", "generic", DOC, DOC));
    // ... and anything that is not a Google Drive link is not
    test:assertFalse(smartsearch:isContentLinkIndexable("external", "generic", WEBSITE, WEBSITE));
    test:assertFalse(smartsearch:isContentLinkIndexable("external", "generic", "http://docs.google.com/d/1",
        "http://docs.google.com/d/1"));
    // A Google Doc content is unchanged
    test:assertTrue(smartsearch:isContentLinkIndexable("external", "gdoc", (), DOC));
}

// [the reason the search service saved, whether trying again could help]
function unreadableReasons() returns map<[string, boolean]>|error => {
    "the page could not be opened": ["Could not read that page.", true],
    "the address is internal, so trying again changes nothing": ["This link can't be indexed.", false],
    "the page took too long": ["This page took too long to download.", true],
    "with spaces around it": ["  Could not read that page.  ", true]
};

@test:Config {dataProvider: unreadableReasons}
function testAnUnreadableWebsiteTellsTheAdminToAddATranscriptLink(string reason, boolean retryMayHelp) {
    string shown = smartsearch:adminFailureReason(reason);
    test:assertTrue(shown.includes("Pitstop doesn't have access to read this website"), shown);
    test:assertTrue(shown.includes("Add a transcript link"), shown);
    // Retry is only suggested where it can help
    test:assertEquals(shown.includes("try Retry first"), retryMayHelp, shown);
    // Showing it again changes nothing
    test:assertEquals(smartsearch:adminFailureReason(shown), shown);
}

function driveLinkCases() returns map<[string, string]>|error => {
    "a Google Doc": ["https://docs.google.com/document/d/abc/edit", "Change its kind to Google Doc to index it."],
    "a Google Doc in capitals": [
        "HTTPS://DOCS.GOOGLE.COM/DOCUMENT/D/ABC/EDIT",
        "Change its kind to Google Doc to index it."
    ],
    "Google Slides": ["https://docs.google.com/presentation/d/abc/edit", "Add it as Google Slides content"],
    "a Google Sheet": ["https://docs.google.com/spreadsheets/d/abc/edit", "Add it as Google Sheet content"],
    "a file on Drive, which could be a video": ["https://drive.google.com/file/d/abc/view", "Video for a video"],
    "a folder on Drive": ["https://drive.google.com/drive/folders/abc", "Google Doc or PDF for a document"]
};

@test:Config {dataProvider: driveLinkCases}
function testADriveLinkSavedAsAWebPageSaysWhichKindToChooseFromWhatTheLinkShows(string link, string expected) {
    string reason = smartsearch:unindexableLinkReason("external", "generic", (), link);
    test:assertTrue(reason.includes(expected), reason);
    // The same for content with no subtype, which Pitstop shows as Generic
    test:assertEquals(smartsearch:unindexableLinkReason("external", (), (), link), reason);
}

@test:Config {}
function testAVideoOnDriveIsToldToBeAVideoNotAGoogleDoc() {
    string reason = smartsearch:unindexableLinkReason("external", "generic", (),
        "https://drive.google.com/file/d/abc/view");
    test:assertTrue(reason.includes("Video for a video"), reason);
    test:assertTrue(reason.includes("transcript link"), reason);
    test:assertFalse(reason.includes("change its subtype to Google Doc"), reason);
}

@test:Config {}
function testOtherUnindexableLinksKeepTheirOwnReasons() {
    test:assertEquals(smartsearch:unindexableLinkReason("external", "generic", (), "https://example.com/page"),
        "This link can't be indexed. Smart Search couldn't read that page.");
    test:assertEquals(smartsearch:unindexableLinkReason("external", "pdf", (), "https://example.com/a.pdf"),
        "This link can't be indexed. Smart Search only reads Google Drive links.");
    test:assertEquals(smartsearch:unindexableLinkReason("external", "generic", "https://example.com/doc",
        "https://example.com/doc"), "This link can't be indexed. Smart Search only reads Google Drive links.");
}

@test:Config {}
function testContentThatFailedWithTheOldDriveWordingShowsTheNewOne() {
    string old = "This looks like a Google Drive link, but this content is set to \"Generic\" - "
        + "change its subtype to Google Doc to index it.";
    string shown = smartsearch:adminFailureReason(old);
    test:assertTrue(shown.includes("Video for a video"), shown);
    test:assertEquals(smartsearch:adminFailureReason(shown), shown);
}

function otherReasons() returns map<[string]>|error => {
    "a page that is gone": ["The page no longer exists (404)."],
    "a page that is too large": ["This page is too large to index (over 10 MB)."],
    "nothing to read": ["Nothing worth indexing was found on this page."],
    "not a web page": ["This link doesn't point to a readable web page."],
    "a Drive link set to Generic": ["This link can't be indexed. Smart Search couldn't read that page."],
    "a file that can't be opened": ["Pitstop can't open this file any more."]
};

@test:Config {dataProvider: otherReasons}
function testEveryOtherReasonIsLeftAsItIs(string reason) {
    test:assertEquals(smartsearch:adminFailureReason(reason), reason);
}
