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

import pitstop.types;

import ballerina/constraint;
import ballerina/sql;

# [Configurable] Database configuration.
type DatabaseConfig record {|
    # Database Host
    string host;
    # Database User
    string user;
    # Database Password
    string password;
    # Database Name
    string database;
    # Maximum open connections
    int maxOpenConnections = 10;
    # Maximum lifetime of a connection
    decimal maxConnectionLifeTime = 180.0;
    # Minimum idle time of a connection  
    int minIdleConnections = 5;
|};

# Route payload.
public type RoutePayload record {|
    # Parent ID
    int parentId;
    # Page title
    string title;
    # Page description
    string? description = ();
    # Page thumbnail
    string? thumbnail = ();
    # Route Path item name
    string label;
    # Navbar menu item
    string menuItem;
    # Page custom theme
    types:CustomTheme? customPageTheme = ();
    # Page visibility
    boolean isVisible;
|};

# Custom button record.
public type CustomButton record {|
    # Button ID
    int id;
    # Content ID
    @sql:Column {name: "content_id"}
    string contentId;
    # Button label
    string label;
    # Button description
    string? description = ();
    # Button icon
    string? icon = ();
    # Button color
    string? color = ();
    # Button action type
    string action;
    # Button action value
    @sql:Column {name: "action_value"}
    string? actionValue = ();
    # Button visibility
    @sql:Column {name: "is_visible"}
    boolean isVisible;
    # Button order
    @sql:Column {name: "button_order"}
    int 'order;
    # Created timestamp
    @sql:Column {name: "created_at"}
    string? createdAt = ();
    # Updated timestamp
    @sql:Column {name: "updated_at"}
    string? updatedAt = ();
|};

# Custom button create payload.
public type CustomButtonCreatePayload record {|
    # Content ID
    string contentId;
    # Button label
    string label;
    # Button description
    string? description = ();
    # Button icon
    string? icon = ();
    # Button color
    string? color = ();
    # Button action type
    string? action = ();
    # Button action value
    string? actionValue = ();
    # Button visibility
    boolean? isVisible;
    # Button order
    int 'order;
|};

# Custom button update payload.
public type CustomButtonUpdatePayload record {|
    # Content ID
    string? contentId = ();
    # Button label
    string? label = ();
    # Button description
    string? description = ();
    # Button icon
    string? icon = ();
    # Button color
    string? color = ();
    # Button action type
    string? action = ();
    # Button action value
    string? actionValue = ();
    # Button visibility
    boolean? isVisible = ();
    # Button order
    int? 'order = ();
|};

# Page response record.
public type PageResponse record {|
    # Route ID
    @sql:Column {name: "route_id"}
    int routeId;
    # Page title
    string title;
    # Page description
    string description?;
    # Page thumbnail
    string thumbnail?;
    # Custom Page theme
    @sql:Column {name: "styling_info"}
    string? customPageTheme;
    # Sub page visibility
    boolean isVisible;
|};

# Content response record.
public type ContentResponse record {|
    # Id of the content
    @sql:Column {name: "content_id"}
    int contentId;
    # Section ID
    @sql:Column {name: "section_id"}
    int? sectionId;
    # Link to redirect to the content
    @sql:Column {name: "content_link"}
    string contentLink;
    # Type of the content
    @sql:Column {name: "content_type"}
    string contentType;
    # Content subtype of the content
    @sql:Column {name: "content_sub_type"}
    string? contentSubtype;
    # Thumbnail image url
    string thumbnail?;
    # Content notes
    string note?;
    # Content description
    string description;
    # Likes count of the content
    @sql:Column {name: "likes_count"}
    int likesCount;
    # likes for the content
    boolean status?;
    # Custom theme for the content
    @sql:Column {name: "styling_info"}
    string? customContentTheme;
    # Content order
    @sql:Column {name: "content_order"}
    int contentOrder;
    # content created date
    @sql:Column {name: "created_on"}
    string createdOn;
    # When the content was last verified
    @sql:Column {name: "last_verified_on"}
    string lastVerifiedOn?;
    # number of comments
    @sql:Column {name: "comment_count"}
    int commentCount;
    # Content tags
    string tags?;
    #route id
    @sql:Column {name: "route_id"}
    int? routeId;
    # Content visibility
    @sql:Column {name: "is_visible"}
    boolean isVisible;
    # Content reuse 
    @sql:Column {name: "is_reused"}
    boolean isReused;
|};

# Indexed content due a check for changes to its file or page.
#
# + contentId - Id of the content
# + contentType - Type of the content
# + contentSubtype - Subtype of the content, when set
# + contentLink - The content's link
# + transcriptLink - The content's transcript or info link, video/LMS/Salesforce content only
# + indexedAt - When it was confirmed indexed, in Unix seconds
public type SourceCheckCandidate record {|
    @sql:Column {name: "content_id"}
    int contentId;
    @sql:Column {name: "content_type"}
    string contentType;
    @sql:Column {name: "content_sub_type"}
    string? contentSubtype;
    @sql:Column {name: "content_link"}
    string contentLink;
    @sql:Column {name: "transcript_link"}
    string? transcriptLink;
    @sql:Column {name: "indexed_at"}
    int? indexedAt;
|};

# Recently added or edited content to check for an indexing failure.
#
# + contentId - Id of the content
# + contentType - Type of the content
# + contentSubtype - Subtype of the content, when set
# + contentLink - The content's link
# + transcriptLink - The content's transcript or info link, video/LMS/Salesforce content only
public type UncheckedIndexCandidate record {|
    @sql:Column {name: "content_id"}
    int contentId;
    @sql:Column {name: "content_type"}
    string contentType;
    @sql:Column {name: "content_sub_type"}
    string? contentSubtype;
    @sql:Column {name: "content_link"}
    string contentLink;
    @sql:Column {name: "transcript_link"}
    string? transcriptLink;
|};

# What Smart Search would index for one content item right now - never returned to the frontend.
#
# + contentId - Id of the content
# + description - The content's title, for indexing
# + contentType - Type of the content
# + contentSubtype - Subtype of the content, when set
# + contentLink - The content's link
# + transcriptLink - The content's transcript or info link, video/LMS/Salesforce content only
public type IndexingInfo record {|
    @sql:Column {name: "content_id"}
    int contentId;
    string description;
    @sql:Column {name: "content_type"}
    string contentType;
    @sql:Column {name: "content_sub_type"}
    string? contentSubtype;
    @sql:Column {name: "content_link"}
    string contentLink;
    @sql:Column {name: "transcript_link"}
    string? transcriptLink;
|};

# The Pitstop page one content item is on.
#
# + contentId - Id of the content
# + routePath - The Pitstop page this content is on, empty when it has none
public type ContentRoutePath record {|
    @sql:Column {name: "content_id"}
    int contentId;
    @sql:Column {name: "route_path"}
    string routePath;
|};

# One row of the hidden lookup as the database gives it: 0 or 1 for each flag.
#
# + contentId - Id of the content
# + contentHidden - 1 when the content itself is switched off
# + pageHidden - 1 when the page it is on, or a page above that, is hidden
type ContentHiddenRow record {|
    @sql:Column {name: "content_id"}
    int contentId;
    @sql:Column {name: "content_hidden"}
    int contentHidden;
    @sql:Column {name: "page_hidden"}
    int pageHidden;
|};

# Whether one content item is hidden, and whether the page it is on is hidden.
#
# + contentId - Id of the content
# + contentHidden - True when the content itself is switched off
# + pageHidden - True when the page it is on, or a page above that, is hidden
public type ContentHiddenState record {|
    int contentId;
    boolean contentHidden;
    boolean pageHidden;
|};

# One content item's raw indexing status, for the admin bulk-index status list.
#
# + contentId - Id of the content
# + description - The content's title, for display
# + contentType - Type of the content
# + contentSubtype - Subtype of the content, when set
# + contentLink - The content's link
# + indexedFlag - Non-nil when confirmed indexed - a flag, not the timestamp itself
# + failureReason - Why it failed, when it has
public type ContentIndexStatus record {|
    @sql:Column {name: "content_id"}
    int contentId;
    string description;
    @sql:Column {name: "content_type"}
    string contentType;
    @sql:Column {name: "content_sub_type"}
    string? contentSubtype;
    @sql:Column {name: "content_link"}
    string contentLink;
    @sql:Column {name: "indexed_flag"}
    string? indexedFlag;
    @sql:Column {name: "failure_reason"}
    string? failureReason;
|};

# One content that failed to index as the database gives it: the two hidden flags are 0 or 1.
#
# + contentId - Id of the content
# + description - The content's title, for display
# + contentLink - The content's link
# + routePath - The Pitstop page this content is on
# + errorMessage - Why indexing failed
# + updatedOn - When this failure was last confirmed
# + contentHidden - 1 when the content itself is switched off
# + pageHidden - 1 when the page it is on, or a page above that, is hidden
type SmartSearchIndexFailureRow record {|
    @sql:Column {name: "content_id"}
    int contentId;
    string description;
    @sql:Column {name: "content_link"}
    string contentLink;
    @sql:Column {name: "route_path"}
    string routePath;
    @sql:Column {name: "error_message"}
    string errorMessage;
    @sql:Column {name: "updated_on"}
    string updatedOn;
    @sql:Column {name: "content_hidden"}
    int contentHidden;
    @sql:Column {name: "page_hidden"}
    int pageHidden;
|};

# Content that failed to index.
#
# + contentId - Id of the content
# + description - The content's title, for display
# + contentLink - The content's link
# + routePath - The Pitstop page this content is on
# + errorMessage - Why indexing failed
# + updatedOn - When this failure was last confirmed
# + contentHidden - True when the content itself is switched off
# + pageHidden - True when the page it is on, or a page above that, is hidden
public type SmartSearchIndexFailure record {|
    @sql:Column {name: "content_id"}
    int contentId;
    string description;
    @sql:Column {name: "content_link"}
    string contentLink;
    @sql:Column {name: "route_path"}
    string routePath;
    @sql:Column {name: "error_message"}
    string errorMessage;
    @sql:Column {name: "updated_on"}
    string updatedOn;
    boolean contentHidden;
    boolean pageHidden;
|};

# Section helper record.
public type Section record {|
    # Section Id
    @sql:Column {name: "section_id"}
    int sectionId;
    # Section title
    string title;
    # Section description
    string description?;
    # Type of the section
    @sql:Column {name: "section_type"}
    string sectionType;
    # Image url
    @sql:Column {name: "image_url"}
    string imageUrl?;
    # Redirect url
    @sql:Column {name: "redirect_url"}
    string redirectUrl?;
    # Section order
    @sql:Column {name: "section_order"}
    int sectionOrder;
    # Custom section theme
    @sql:Column {name: "styling_info"}
    string customSectionTheme?;
    # Tags associated with the section
    @sql:Column {name: "tags"}
    string tags?;
|};

# Pinned content response record.
public type PinnedContentResponse record {|
    # Id of the content
    @sql:Column {name: "content_id"}
    int contentId;
    # Route ID
    @sql:Column {name: "section_id"}
    int? sectionId;
    # Link to redirect to the content
    @sql:Column {name: "content_link"}
    string contentLink;
    # Type of the content
    @sql:Column {name: "content_type"}
    string contentType;
    # Content subtype of the content
    @sql:Column {name: "content_sub_type"}
    string? contentSubtype;
    # Thumbnail image url
    string thumbnail?;
    # Content notes
    string note?;
    # Content description
    string description;
    # Likes count of the content
    @sql:Column {name: "likes_count"}
    int likesCount;
    # likes for the content
    boolean status?;
    # Custom theme for the content
    @sql:Column {name: "styling_info"}
    string customContentTheme;
    # Content order
    @sql:Column {name: "content_order"}
    int contentOrder;
    # content created date
    @sql:Column {name: "created_on"}
    string createdOn;
    # number of comments
    @sql:Column {name: "comment_count"}
    int commentCount;
    # Content tags
    string tags;
    # route id
    @sql:Column {name: "route_id"}
    int? routeId;
    # Content visibility
    @sql:Column {name: "is_visible"}
    boolean isVisible;
    # Pinned timestamp
    @sql:Column {name: "pinned_at"}
    string pinnedAt;
    # Content reuse 
    @sql:Column {name: "is_reused"}
    boolean isReused;
|};

# Count response record.
public type CountResponse record {|
    # Count value
    int count;
|};

# Content ID response record.
public type ContentIdResponse record {|
    # Content ID
    @sql:Column {name: "content_id"}
    int contentId;
|};

# Name of a content that people viewed.
type ViewedContentName record {|
    # Content name
    string description;
|};

# One content as the admin list shows it, with where it lives.
public type AdminContentRow record {|
    # Content ID
    @sql:Column {name: "content_id"}
    int contentId;
    # Title
    string? description;
    # Link to the content
    @sql:Column {name: "content_link"}
    string? contentLink;
    # Type of the content
    @sql:Column {name: "content_type"}
    string? contentType;
    # Subtype of an external link
    @sql:Column {name: "content_sub_type"}
    string? contentSubtype;
    # Comma separated tags
    string? tags;
    # Note shown with the content
    string? note;
    # Thumbnail address
    string? thumbnail;
    # Whether people can see it
    @sql:Column {name: "is_visible"}
    boolean isVisible;
    # Whether it is a second copy of a content that is also somewhere else
    @sql:Column {name: "is_reused"}
    boolean isReused;
    # When it was added
    @sql:Column {name: "created_on"}
    string? createdOn;
    # Who added it
    @sql:Column {name: "created_by"}
    string? createdBy;
    # When it was last verified
    @sql:Column {name: "last_verified_on"}
    string? lastVerifiedOn;
    # Who last verified it
    @sql:Column {name: "last_verified_by"}
    string? lastVerifiedBy;
    # The content's custom styling (its rich-text note), as the JSON text it is stored in
    @sql:Column {name: "styling_info"}
    string? stylingInfo;
    # When an admin marked it as a must-read, nil when it is not one
    @sql:Column {name: "must_read_since"}
    string? mustReadSince;
    # Section it sits in, if it is in one
    @sql:Column {name: "section_id"}
    int? sectionId;
    # That section's title
    @sql:Column {name: "section_title"}
    string? sectionTitle;
    # Page it belongs to
    @sql:Column {name: "page_id"}
    int? pageId;
    # That page's name in the menu
    @sql:Column {name: "page_name"}
    string? pageName;
    # That page's path
    @sql:Column {name: "page_path"}
    string? pagePath;
|};

# Counts for the admin list's filters.
public type AdminContentCounts record {|
    # Contents matching the search and area, whatever their status
    int total;
    # Of those, how many people can see
    int published;
    # Of those, how many are hidden
    int hidden;
    # Of the visible ones, how many were last verified over 30 days ago, or never
    int toReview;
    # Of those, how many are marked as must-reads
    int mustReads;
|};

# One page of the admin list, with the counts.
public type AdminContentPage record {|
    # This page's contents
    AdminContentRow[] items;
    # How many contents match the filters
    int total;
    # Matching contents people can see, ignoring the status filter
    int published;
    # Matching contents that are hidden, ignoring the status filter
    int hidden;
    # Matching visible contents due for review, ignoring the status filter
    int toReview;
    # Matching contents marked as must-reads, ignoring the status filter
    int mustReads;
|};

# What the admin list is filtered by.
public type AdminContentFilter record {|
    # Words to find in a title, a tag or an owner
    string? search = ();
    # "published", "hidden", "review" or "mustread"; all when empty
    string? status = ();
    # A page path, such as /products/api: its contents and those of every page under it
    string? area = ();
    # One content, to read its admin row
    int? contentId = ();
    # Page size
    int 'limit = 15;
    # Items to skip
    int 'offset = 0;
|};

# Who published the Home layout, and when.
public type HomeLayoutInfoRow record {|
    # Who published it
    @sql:Column {name: "published_by"}
    string publishedBy;
    # When
    @sql:Column {name: "published_at"}
    string publishedAt;
|};

# One stored section of the Home page.
public type HomeSectionRow record {|
    # Which section
    string section;
    # Whether it is shown
    @sql:Column {name: "is_visible"}
    boolean isVisible;
|};

# One stored quick-link page.
public type HomeQuickLinkRow record {|
    # Path of the page
    @sql:Column {name: "page_path"}
    string pagePath;
|};

# The banner above the hero text of Home, as it is stored and read.
public type HomeBannerRow record {|
    # Whether it is switched on
    @sql:Column {name: "is_visible"}
    boolean isVisible;
    # A short label
    string? tag;
    # The message
    string text;
    # Words on the link
    @sql:Column {name: "link_label"}
    string? linkLabel;
    # page, material or external
    @sql:Column {name: "link_kind"}
    string linkKind;
    # The page a page link opens, as it is now
    @sql:Column {name: "page_path"}
    string? pagePath;
    # 1 when that page still exists
    @sql:Column {name: "page_available"}
    int? pageAvailable;
    # The content a content link opens
    @sql:Column {name: "material_content_id"}
    int? materialContentId;
    # Its title
    @sql:Column {name: "material_title"}
    string? materialTitle;
    # Its link
    @sql:Column {name: "material_link"}
    string? materialLink;
    # Its type
    @sql:Column {name: "material_type"}
    string? materialType;
    # 1 when it can be opened by everyone
    @sql:Column {name: "material_available"}
    int? materialAvailable;
    # The web address an external link opens
    @sql:Column {name: "external_url"}
    string? externalUrl;
|};

# One stored card of Today's briefing.
public type HomeCardRow record {|
    # Identifies the card within the layout
    @sql:Column {name: "card_id"}
    string cardId;
    # featured, material, recent, mustReads or journey
    @sql:Column {name: "card_type"}
    string cardType;
    # Whether it is switched on
    @sql:Column {name: "is_visible"}
    boolean isVisible;
    # small, wide or tall
    string size;
    # Small heading
    string? eyebrow;
    # Title
    string? title;
    # Text
    string? text;
    # Words on the link
    @sql:Column {name: "link_label"}
    string? linkLabel;
    # Page a featured card opens
    @sql:Column {name: "page_path"}
    string? pagePath;
    # Picture
    string? scene;
    # First day shown, YYYY-MM-DD
    @sql:Column {name: "show_from"}
    string? showFrom;
    # Last day shown, YYYY-MM-DD
    @sql:Column {name: "show_until"}
    string? showUntil;
    # Content a material card opens
    @sql:Column {name: "material_content_id"}
    int? materialContentId;
    # Its title when chosen
    @sql:Column {name: "material_title"}
    string? materialTitle;
    # Its link when chosen
    @sql:Column {name: "material_link"}
    string? materialLink;
    # Its type when chosen
    @sql:Column {name: "material_type"}
    string? materialType;
    # Whether the content is published (not hidden)
    @sql:Column {name: "material_available"}
    int? materialAvailable;
|};

# One line naming a Home quick link or card.
public type HomeUsageRow record {|
    # What it is and what it is called
    string label;
|};

# The id of a content a user viewed.
public type ViewedContentId record {|
    # Content ID
    @sql:Column {name: "content_id"}
    int contentId;
|};

# One thing a user searched for or viewed.
public type RecentActivityRow record {|
    # Event type, SEARCH or VIEW
    @sql:Column {name: "event_type"}
    string eventType;
    # Searched text, set for a search
    @sql:Column {name: "search_text"}
    string? searchText;
    # Name of the viewed content, set for a view
    @sql:Column {name: "content_name"}
    string? contentName;
|};

# Customer testimonial record.
public type CustomerTestimonial record {|
    # Testimonial ID
    int id;
    # Logo URL
    @sql:Column {name: "logo_url"}
    string logoUrl;
    # Customer name
    string name;
    # Subtitle (optional)
    @sql:Column {name: "sub_title"}
    string? subTitle;
    # Website URL
    @sql:Column {name: "website_url"}
    string websiteUrl;
    # Link label
    @sql:Column {name: "link_label"}
    string linkLabel;
    # Created by user email
    @sql:Column {name: "created_by"}
    string? createdBy;
    # Updated by user email
    @sql:Column {name: "updated_by"}
    string? updatedBy;
    # Created timestamp
    @sql:Column {name: "created_at"}
    string? createdAt;
    # Updated timestamp
    @sql:Column {name: "updated_at"}
    string? updatedAt;
    # Shareable status
    @sql:Column {name: "is_shareable"}
    boolean isShareable;
|};

# Customer testimonial create payload.
public type CustomerTestimonialCreatePayload record {|
    # Logo URL
    string logoUrl;
    # Customer name
    string name;
    # Subtitle (optional)
    string? subTitle;
    # Website URL
    string websiteUrl;
    # Link label
    string linkLabel;
    # Shareable status
    boolean? isShareable;
|};

# Customer testimonial update payload.
public type CustomerTestimonialUpdatePayload record {|
    # Logo URL
    string? logoUrl;
    # Customer name
    string? name;
    # Subtitle (optional)
    string? subTitle;
    # Website URL
    string? websiteUrl;
    # Link label
    string? linkLabel;
    # Shareable status
    boolean? isShareable;
|};

# Content query mode enum.
public enum ContentQueryMode {
    TEXT = "text",
    TAGS = "tags",
    TAGS_AND_KEYWORDS = "tagsAndKeywords",
    TRENDING = "trending",
    CONTENT_IDS = "contentIds"
}

# Content query parameters record.
public type ContentFilter record {|
    # Logged-in user email
    string userEmail;
    # Search mode
    ContentQueryMode mode;
    # Text search 
    string? text = ();
    # Array of tags for filtering
    string[] tags = [];
    # Array of keywords 
    string[] keywords = [];
    # Array of trending  content descriptions 
    string[] trendingDescriptions = [];
    # Content ids to return, for the CONTENT_IDS mode
    int[] contentIds = [];
    # Whether the requester is not an admin; admins also see content on hidden pages
    boolean isUser;
    # Pagination limit
    int 'limit = 10;
    # Pagination offset
    int 'offset = 0;
|};

# Quiz record.
public type Quiz record {|
    # Quiz ID
    @sql:Column {name: "quiz_id"}
    int quizId;
    # Title
    @constraint:String {minLength: 1, maxLength: 255}
    @sql:Column {name: "quiz_title"}
    string title;
    # Description
    @sql:Column {name: "quiz_description"}
    string? description;
    # Thumbnail URL
    @sql:Column {name: "thumbnail"}
    string? thumbnail;
    # Passing score %
    @sql:Column {name: "passing_score"}
    int passingScore;
    # Due date
    @sql:Column {name: "due_date"}
    string dueDate;
    # Assigned user IDs
    @sql:Column {name: "assigned_user_ids"}
    json? assignedUserIds;
    # Status
    @sql:Column {name: "status"}
    QuizStatus status;
    # Deleted
    @sql:Column {name: "is_deleted"}
    boolean isDeleted;
    # Created by
    @sql:Column {name: "created_by"}
    string createdBy;
    # Updated by
    @sql:Column {name: "updated_by"}
    string? updatedBy;
    # Created at
    @sql:Column {name: "created_at"}
    string createdAt;
    # Updated at
    @sql:Column {name: "updated_at"}
    string? updatedAt;
    # Total questions
    @sql:Column {name: "total_questions"}
    int totalQuestions;
|};

# Quiz assigned user IDs row.
public type QuizAssignedUserIds record {|
    # Assigned user IDs JSON array.
    @sql:Column {name: "assigned_user_ids"}
    json? assignedUserIds;
|};

# Quiz creation payload.
public type QuizCreatePayload record {
    # Title
    @constraint:String {minLength: 1, maxLength: 255}
    string title;
    # Description
    string? description = ();
    # Thumbnail URL
    string? thumbnail = ();
    # Passing score %
    int passingScore;
    # Due date
    string? dueDate = ();
    # User IDs
    int[] assignedUserIds = [];
    # Status
    QuizStatus status = DRAFTED;
    # Questions
    NestedQuestionPayload[] questions = [];
};

# Quiz update payload.
public type QuizUpdatePayload record {
    # Title
    @constraint:String {minLength: 1, maxLength: 255}
    string? title = ();
    # Description
    string? description = ();
    # Thumbnail URL
    string? thumbnail = ();
    # Passing score %
    int? passingScore = ();
    # Due date
    string? dueDate = ();
    # User IDs
    int[]? assignedUserIds = ();
    # Status
    QuizStatus? status = ();
    # Questions
    NestedQuestionPayload[]? questions = ();
};

# Question payload.
public type NestedQuestionPayload record {|
    # Text
    string text;
    # Type
    string 'type;
    # Reference links
    string[]? refLinks = ();
    # Answers
    NestedAnswerPayload[] answers = [];
|};

# Answer payload.
public type NestedAnswerPayload record {|
    # Text
    string text;
    # Correct
    boolean isCorrect;
|};

# Quiz lifecycle status.
public enum QuizStatus {
    DRAFTED,
    PUBLISHED
}

# Assign users payload.
public type AssignUsersPayload record {|
    # User IDs
    int[] userIds;
    # Time limit (minutes). Used for email notification only
    int timeLimitMinutes;
|};

# Unassign users payload.
public type UnassignUsersPayload record {| 
    # User IDs
    int[] userIds;
|};

# Question record.
public type Question record {|
    # ID
    @sql:Column {name: "question_id"}
    int questionId;
    # Number
    @sql:Column {name: "question_number"}
    int questionNumber;
    # Quiz ID
    @sql:Column {name: "quiz_id"}
    int quizId;
    # Text
    @sql:Column {name: "question_text"}
    string questionText;
    # Type
    @sql:Column {name: "question_type"}
    string questionType;
    # Reference links
    @sql:Column {name: "ref_links"}
    json? refLinks;
    # Deleted
    @sql:Column {name: "is_deleted"}
    boolean isDeleted;
    # Created by
    @sql:Column {name: "created_by"}
    string createdBy;
    # Updated by
    @sql:Column {name: "updated_by"}
    string? updatedBy;
    # Created at
    @sql:Column {name: "created_at"}
    string createdAt;
    # Updated at
    @sql:Column {name: "updated_at"}
    string? updatedAt;
|};

# Question payload.
public type QuestionCreatePayload record {|
    # Number
    int questionNumber;
    # Text
    string questionText;
    # Type
    string questionType;
    # Reference links
    string[]? refLinks = ();
|};

# Update question payload.
public type QuestionUpdatePayload record {|
    # Text
    string? questionText;
    # Type
    string? questionType;
    # Reference links
    string[]? refLinks = ();
|};

# Answer record.
public type Answer record {|
    # ID
    @sql:Column {name: "answer_id"}
    int answerId;
    # Question ID
    @sql:Column {name: "question_id"}
    int questionId;
    # Text
    @sql:Column {name: "answer_text"}
    string answerText;
    # Correct
    @sql:Column {name: "is_correct"}
    boolean isCorrect;
    # Created by
    @sql:Column {name: "created_by"}
    string createdBy;
    # Updated by
    @sql:Column {name: "updated_by"}
    string? updatedBy;
    # Created at
    @sql:Column {name: "created_at"}
    string createdAt;
    # Updated at
    @sql:Column {name: "updated_at"}
    string? updatedAt;
|};

# Public answer record.
public type AnswerPublic record {|
    # ID
    @sql:Column {name: "answer_id"}
    int answerId;
    # Question ID
    @sql:Column {name: "question_id"}
    int questionId;
    # Text
    @sql:Column {name: "answer_text"}
    string answerText;
    # Created at
    @sql:Column {name: "created_at"}
    string createdAt;
    # Updated at
    @sql:Column {name: "updated_at"}
    string? updatedAt;
|};

# Answer creation payload.
public type AnswerPayload record {|
    # Text
    string answerText;
    # Correct
    boolean isCorrect;
|};

# Answer update payload.
public type UpdateAnswerPayload record {|
    # Text
    string? answerText;
    # Correct
    boolean? isCorrect;
|};

# User answer submission.
public type UserAnswerPayload record {
    # Question ID
    int questionId;
    # Question type
    string questionType;
    # Selected answer IDs
    int[] selectedAnswerIds;
    # Feedback
    string? feedbackText = ();
};

# Quiz result.
public type QuizResult record {|
    # Total questions
    int totalQuestions;
    # Correct answers
    int correctAnswers;
    # Score %
    decimal scorePercentage;
    # Marks obtained
    int marksObtained;
    # Passed
    boolean passed;
    # Completed
    boolean completed;
    # Answers
    SubmittedAnswer[] answers;
    # Feedback
    UserFeedback? feedback;
|};

# Raw quiz result (DB mapping).
public type QuizResultRaw record {|
    # Total questions
    @sql:Column {name: "total_questions"}
    int totalQuestions;
    # Correct answers
    @sql:Column {name: "correct_answers"}
    int? correctAnswers;
    # Score %
    @sql:Column {name: "score_percentage"}
    decimal scorePercentage;
    # Marks obtained
    @sql:Column {name: "marks_obtained"}
    int? marksObtained;
    # Passed
    @sql:Column {name: "passed"}
    int passed;
    # Completed
    @sql:Column {name: "completed"}
    int completed;
|};

# User quiz analytics.
public type UserQuizAnalytics record {|
    # User ID
    @sql:Column {name: "user_id"}
    int userId;
    # User email
    @sql:Column {name: "user_email"}
    string userEmail;
    # User name
    @sql:Column {name: "user_name"}
    string userName;
    # Total questions
    @sql:Column {name: "total_questions"}
    int totalQuestions;
    # Answered
    int answered;
    # Correct answers
    @sql:Column {name: "correct_answers"}
    int correctAnswers;
    # Score %
    @sql:Column {name: "score_percentage"}
    decimal scorePercentage;
    # Marks obtained
    @sql:Column {name: "marks_obtained"}
    int marksObtained;
    # Completed
    int completed;
    # Passed
    int passed;
    # Submitted at
    @sql:Column {name: "submitted_at"}
    string? submittedAt;
|};

# Submitted answer.
public type SubmittedAnswer record {|
    # Question ID
    @sql:Column {name: "question_id"}
    int questionId;
    # Question number
    @sql:Column {name: "question_number"}
    int questionNumber;
    # Question text
    @sql:Column {name: "question_text"}
    string questionText;
    # Question type
    @sql:Column {name: "question_type"}
    string questionType;
    # Reference links (JSON string from database)
    @sql:Column {name: "ref_links"}
    string refLinks;
    # Selected answer ID
    @sql:Column {name: "selected_answer_id"}
    int selectedAnswerId;
    # Answer text
    @sql:Column {name: "answer_text"}
    string selectedAnswerText;
    # Correct answer text
    @sql:Column {name: "correct_answer_text"}
    string correctAnswerText;
    # Correct
    @sql:Column {name: "is_correct"}
    boolean isCorrect;
    # Submitted at
    @sql:Column {name: "submitted_at"}
    string submittedAt;
|};

# User answer drill-down.
public type UserAnswerDrillDown record {|
    # Answers
    SubmittedAnswer[] answers;
    # Feedback
    UserFeedback? feedback;
|};

# User feedback.
public type UserFeedback record {|
    # ID
    @sql:Column {name: "feedback_id"}
    int feedbackId;
    # Quiz ID
    @sql:Column {name: "quiz_id"}
    int quizId;
    # User ID
    @sql:Column {name: "user_id"}
    int userId;
    # Feedback text
    @sql:Column {name: "feedback_text"}
    string feedbackText;
    # Created at
    @sql:Column {name: "created_at"}
    string createdAt;
|};

# Quiz feedback (admin view).
public type Feedback record {|
    # ID
    @sql:Column {name: "feedback_id"}
    int feedbackId;
    # Quiz ID
    @sql:Column {name: "quiz_id"}
    int quizId;
    # User ID
    @sql:Column {name: "user_id"}
    int userId;
    # User name
    @sql:Column {name: "user_name"}
    string userName;
    # User email
    @sql:Column {name: "user_email"}
    string userEmail;
    # Feedback text
    @sql:Column {name: "feedback_text"}
    string feedbackText;
    # Created at
    @sql:Column {name: "created_at"}
    string createdAt;
|};

# Internal record used to stream SQL query results for top content performance before mapping to public types.
type DbContentMetric record {|
    # Unique identifier of the content
    int contentId;
    # Title or name of the content
    string title;
    # Number of times preview button was clicked
    int previewClicks;
    # Number of times outlink button was clicked
    int outlinkClicks;
    # Total count of view events
    int totalViews;
    # Count of distinct user views
    int uniqueViews;
    # Raw JSON array of unique visitor details retrieved from database
    json uniqueVisitorDetails;
    # Count of full completions
    int fullCompletions;
|};

# Internal record used to stream SQL query results for regional performance before mapping to public types.
type DbRegionalTimeMetric record {|
    # Region or team name
    string region;
    # Count of distinct visitors in this team
    int uniqueVisits;
    # Total number of visits / sessions in this team
    int totalVisits;
    # Total active engagement actions performed
    int actions;
    # Average time spent per visit in seconds
    int avgTimeSpentSeconds;
    # Raw JSON array of unique visitor details retrieved from database
    json uniqueVisitorDetails;
|};

# Internal record used to stream SQL query results for daily trends before mapping to public types.
type DbDailyTrendMetric record {|
    # Date of the recorded activity trend (YYYY-MM-DD)
    string date;
    # Total page views recorded on this date
    int totalViews;
    # Number of distinct visitors on this date
    int uniqueViews;
    # Total cumulative time spent in seconds on this date
    int timeSpentSeconds;
    # Total user interactions and engagements on this date
    int totalEngagements;
    # Average number of actions performed per visit on this date
    decimal avgActionsPerVisit;
    # Raw JSON array of distinct visitor emails retrieved from database
    json visitorEmails;
    # Raw JSON array of distinct session ids retrieved from database
    json sessionIds;
|};

# Internal record used to stream SQL query results for global analytics totals before mapping to public types.
type DbAnalyticsTotals record {|
    # Total number of content views
    int totalViews;
    # Total number of distinct users who viewed content
    int totalUniqueViews;
    # Raw JSON array of distinct platform visitors retrieved from database
    json totalUniqueVisitorDetails;
    # Total cumulative user active time spent in seconds
    int totalTimeSpentSeconds;
    # Total overall platform interaction events
    int totalEngagements;
    # Average actions performed per visit
    decimal avgActionsPerVisit;
|};

# A move that would put a page beneath itself, or beneath one of its own sub-pages.
public type RouteLoopError distinct error;

# A move under a page that does not exist, is deleted, or has no path.
public type InvalidRouteParentError distinct error;

# A page whose address another live page already has.
public type DuplicateRouteError distinct error;

# A Home layout publish based on a layout that someone else has since replaced.
public type StaleHomeLayoutError distinct error;

# A quick link or card of a Home layout opens a page that does not exist any more.
public type MissingHomePageError distinct error;

# A journey section as stored, with the status the database works out.
public type JourneySectionRow record {|
    # The section
    @sql:Column {name: "section_id"}
    int sectionId;
    # Its stage
    string stage;
    # Its title
    string title;
    # Place within its stage
    @sql:Column {name: "sort_order"}
    int sortOrder;
    # The draft blocks, as JSON text
    @sql:Column {name: "draft_blocks"}
    string? draftBlocks;
    # The draft sources, as JSON text
    @sql:Column {name: "draft_sources"}
    string? draftSources;
    # Who generated the draft
    @sql:Column {name: "draft_generated_by"}
    string? draftGeneratedBy;
    # When the draft was generated
    @sql:Column {name: "draft_generated_at"}
    string? draftGeneratedAt;
    # The published blocks, as JSON text
    @sql:Column {name: "published_blocks"}
    string? publishedBlocks;
    # The published sources, as JSON text
    @sql:Column {name: "published_sources"}
    string? publishedSources;
    # Who published it
    @sql:Column {name: "published_by"}
    string? publishedBy;
    # When it was published
    @sql:Column {name: "published_at"}
    string? publishedAt;
    # empty, draft or published
    string status;
    # 1 when a linked content changed or was deleted after the draft was written
    @sql:Column {name: "out_of_date"}
    int outOfDate;
    # How the section is shown
    string format;
    # The author instruction it was last written with
    string? prompt;
    # 1 when the sources are shown under each part
    @sql:Column {name: "show_sources"}
    int showSources;
    # 1 when the draft before the latest one is kept
    @sql:Column {name: "can_undo"}
    int canUndo;
    # idle, generating or failed (a writing that never finished counts as failed)
    @sql:Column {name: "generation_status"}
    string generationStatus;
    # Why the last writing failed
    @sql:Column {name: "generation_error"}
    string? generationError;
    # The contents the last writing could not use, as JSON text
    @sql:Column {name: "generation_problems"}
    string? generationProblems;
    # When the current writing started
    @sql:Column {name: "generation_started_at"}
    string? generationStartedAt;
    # The published setting for showing sources, 1 or 0, when published
    @sql:Column {name: "published_show_sources"}
    int? publishedShowSources;
|};

# Where a content is now: the page it is on and its section.
public type ContentLocationRow record {|
    # The content
    @sql:Column {name: "content_id"}
    int contentId;
    # The path of its page
    @sql:Column {name: "route_path"}
    string routePath;
    # Its section, when it has one
    @sql:Column {name: "section_id"}
    int? sectionId;
|};

# A content linked to a journey section.
public type JourneyLinkRow record {|
    # The section
    @sql:Column {name: "section_id"}
    int sectionId;
    # The content
    @sql:Column {name: "content_id"}
    int contentId;
    # Its title
    string title;
|};

# A product page.
public type JourneyProductRow record {|
    # The page
    @sql:Column {name: "route_id"}
    int routeId;
    # Its name
    string name;
    # Its address
    string path;
|};

# A published journey section, as sellers get it.
public type JourneyPublishedRow record {|
    # The section
    @sql:Column {name: "section_id"}
    int sectionId;
    # The product page
    @sql:Column {name: "route_id"}
    int routeId;
    # Its stage
    string stage;
    # Its title
    string title;
    # How it is shown: "media" for a contents-only section
    string format;
    # The published blocks, as JSON text
    @sql:Column {name: "published_blocks"}
    string publishedBlocks;
    # The published sources, as JSON text
    @sql:Column {name: "published_sources"}
    string publishedSources;
    # 1 when sellers see the sources under each part
    @sql:Column {name: "published_show_sources"}
    int? publishedShowSources;
|};

# There is no earlier draft to go back to.
public type JourneyNothingToUndoError distinct error;

# A Library content as a "contents only" section shows it.
public type MediaContentRow record {|
    @sql:Column {name: "content_id"}
    int contentId;
    string? description;
    @sql:Column {name: "content_link"}
    string? contentLink;
    @sql:Column {name: "content_type"}
    string? contentType;
    @sql:Column {name: "content_sub_type"}
    string? contentSubType;
    string? thumbnail;
|};

# The AI is writing the section's draft, so its contents can't be summarised now.
public type JourneyGeneratingError distinct error;

# Contents of the section are being summarised already.
public type JourneySummarizingError distinct error;

# A summary of a linked content, as the admin screen shows it.
public type JourneySummaryRow record {|
    @sql:Column {name: "section_id"}
    int sectionId;
    @sql:Column {name: "content_id"}
    int contentId;
    string status;
    @sql:Column {name: "source_chars"}
    int? sourceChars;
    @sql:Column {name: "summary_chars"}
    int? summaryChars;
    @sql:Column {name: "target_chars"}
    int? targetChars;
    @sql:Column {name: "parts_done"}
    int partsDone;
    @sql:Column {name: "parts_total"}
    int partsTotal;
    @sql:Column {name: "error_message"}
    string? errorMessage;
|};

# What the backend holds of a summary that is ready, without its text.
public type JourneySummaryMetaRow record {|
    @sql:Column {name: "content_id"}
    int contentId;
    @sql:Column {name: "source_hash"}
    string sourceHash;
    @sql:Column {name: "summary_chars"}
    int summaryChars;
|};

# A summary that is ready, with its text.
public type JourneySummaryTextRow record {|
    @sql:Column {name: "content_id"}
    int contentId;
    @sql:Column {name: "source_hash"}
    string sourceHash;
    string summary;
|};

# Whether a section is busy: its draft is being written, and how many of its contents are being summarised.
public type JourneyBusyRow record {|
    int generating;
    int summarizing;
|};

# The page is not a live product page.
public type JourneyProductMissingError distinct error;

# The stage already has the most sections.
public type JourneyStageFullError distinct error;

# The journey section does not exist (any more).
public type JourneySectionMissingError distinct error;

# The sections sent for a new order are not exactly the sections of the stage.
public type JourneyOrderMismatchError distinct error;

# A content to link does not exist (any more).
public type JourneyContentMissingError distinct error;

# The section has no draft to publish.
public type JourneyNoDraftError distinct error;

# The draft was generated again since the admin looked at it.
public type JourneyStaleDraftError distinct error;

# The contents linked to the section changed since the writing was asked for.
public type JourneyLinksChangedError distinct error;

# The format of the section changed while it was being written, so what was written does not fit it.
public type JourneyFormatChangedError distinct error;
