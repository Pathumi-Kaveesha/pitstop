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

public const string TRANSCRIPT_NOT_REMOVABLE = "This link can't be removed. Delete the content instead if it shouldn't be searchable.";
public const string TRANSCRIPT_REQUIRED = "A Google Doc link is required for this content type";
public const string TRANSCRIPT_MUST_FOLLOW_LINK = "Update the transcript link too - it should describe the new content link.";
public const string TRANSCRIPT_MUST_FOLLOW_WEB_PAGE_LINK = "Update or remove the transcript link too - it should describe the new "
    + "content link.";
public const string TRANSCRIPT_NOT_INDEXABLE = "This link can't be indexed. Smart Search only reads Google Drive links.";

# What an update does to a content's transcript link.
public type TranscriptUpdateOutcome record {|
    # Why the update is refused, when it is
    string? refusal = ();
    # Whether the saved transcript link is to be cleared along with the update
    boolean clearTranscript = false;
|};

# Decides what an update does to a content's transcript link, from what was saved and what is being saved: kept, cleared or
# refused. The transcript describes the content link beside it, so a changed link needs its transcript looked at too.
#
# + previousType - Type of the content as saved
# + previousSubtype - Subtype of the content as saved
# + previousLink - The content's link as saved
# + previousTranscript - The transcript link as saved
# + newType - Type of the content once updated
# + newSubtype - Subtype of the content once updated
# + newLink - The new content link, when the update sets one
# + transcriptLink - The new transcript link, when the update sets one (empty removes it)
# + return - What to do with the transcript link
public isolated function checkTranscriptUpdate(string previousType, string? previousSubtype, string previousLink,
        string? previousTranscript, string newType, string? newSubtype, string? newLink, string? transcriptLink)
        returns TranscriptUpdateOutcome {
    boolean hadTranscript = previousTranscript is string && previousTranscript != "";
    if requiresTranscript(newType, newSubtype) {
        string? effectiveTranscript = transcriptLink ?: previousTranscript;
        if effectiveTranscript is () || effectiveTranscript == "" {
            return {refusal: hadTranscript ? TRANSCRIPT_NOT_REMOVABLE : TRANSCRIPT_REQUIRED};
        }
        if newLink is string && newLink != previousLink && effectiveTranscript == previousTranscript {
            return {refusal: TRANSCRIPT_MUST_FOLLOW_LINK};
        }
        if transcriptLink is string && !isIndexableLink(transcriptLink) {
            return {refusal: TRANSCRIPT_NOT_INDEXABLE};
        }
        return {};
    }
    if allowsOptionalTranscript(newType, newSubtype) {
        // A website: the transcript link is optional and can be removed; when there, it must be a Drive link.
        if transcriptLink is string && transcriptLink.trim() != "" && !isIndexableLink(transcriptLink) {
            return {refusal: TRANSCRIPT_NOT_INDEXABLE};
        }
        boolean movedFromRequiring = requiresTranscript(previousType, previousSubtype);
        // A transcript that came from a type that needed one is cleared below instead of being asked about again.
        if hadTranscript && !movedFromRequiring && newLink is string && newLink != previousLink
                && (transcriptLink ?: previousTranscript) == previousTranscript {
            return {refusal: TRANSCRIPT_MUST_FOLLOW_WEB_PAGE_LINK};
        }
        // Moved here from a type that needed one: that transcript described something else.
        return {clearTranscript: transcriptLink is () && hadTranscript && movedFromRequiring};
    }
    // Any other content has no transcript link at all.
    return {clearTranscript: hadTranscript};
}
