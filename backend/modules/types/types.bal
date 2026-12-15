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

import pitstop.constants;

import ballerina/constraint;
import ballerina/sql;
import ballerina/time;
import ballerina/http;

# Route payload.
public type RoutePayload record {|
    # Parent ID
    int parentId;
    # Page title
    string title;
    # Page description
    string? description = ();
    # Page picture: a web address, or `scene:` and the name of one of the app's flight pictures
    @constraint:String {pattern: constants:PAGE_PICTURE}
    string? thumbnail = ();
    # Navbar item name
    string label;
    # Page custom theme
    CustomTheme customPageTheme?;
    # Page visibility
    boolean isVisible;
|};

# Section payload.
public type SectionPayload record {|
    # Route ID
    @sql:Column {name: "route_id"}
    int routeId;
    # Type of the section
    @sql:Column {name: "section_type"}
    string sectionType;
    # Image url
    @constraint:String {pattern: constants:URL}
    @sql:Column {name: "image_url"}
    string? imageUrl = ();
    # Redirect url
    @constraint:String {pattern: constants:URL}
    @sql:Column {name: "redirect_url"}
    string? redirectUrl = ();
    # Title
    @sql:Column {name: "title"}
    string title;
    # Description
    @sql:Column {name: "description"}
    string description?;
    # Section custom theme
    CustomTheme customSectionTheme?;
    # Tags associated with the section
    @sql:Column {name: "tags"}
    string tags?;
|};

# Content payload. Can be used for both regular content (with sectionId) and route content (with routeId).
public type ContentPayload record {|
    # Section ID
    int? sectionId = ();
    # Route ID
    int? routeId = ();
    # Link to redirect to the content
    @constraint:String {pattern: constants:URL}
    string contentLink;
    # Google Doc transcript or info link, read only for indexing, never returned to a normal user
    @constraint:String {pattern: constants:URL}
    string? transcriptLink = ();
    # Type of the content
    string contentType;
    # Content subtype of the content
    string? contentSubtype = ();
    # Thumbnail image url
    string? thumbnail = ();
    # Content notes
    string? note = ();
    # Content description
    string description;
    # Content custom theme 
    CustomTheme? customContentTheme = ();
    # Boolean value to check the deletion of the content
    boolean isDeleted = false;
    # Content tags
    string? tags = ();
    # Content reuse 
    boolean isReused = false;
|};

# Analytics event payload sent from the React frontend
public type AnalyticsEvent record {|
    # User email
    string userEmail = "";
    # User name
    string? userName = ();
    # User department
    string? department = ();
    # User region
    string? region = ();
    # Type of interaction
    string eventType;      // "VIEW", "SEARCH", "COMPLETION", "ENGAGEMENT", "SESSION_TIME"
    # Id of target content 
    int? contentId = ();
    # Unique session identifier
    string? sessionId = ();
    # Additional dynamic attributes
    json? metadata = ();   // Dynamic JSON for extra details (e.g. watch %, scroll depth)
|};


# Standard HTTP response for analytics ingestion
public type AnalyticsResponse record {|
    # Result message
    string message;
    # Success status flag
    boolean success;
|};

# Filter parameters for analytics queries.
public type AnalyticsFilter record {|
    # Optional start date (ISO string YYYY-MM-DD)
    string? startDate = ();
    # Optional end date (ISO string YYYY-MM-DD)
    string? endDate = ();
    # Optional region filter
    string? region = ();
    # Optional team (department) filter, e.g. SALES, Sales Engineering
    string? team = ();
    # Optional individual user email filter
    string? userEmail = ();
    # Optional page route filter
    string? pageRoute = ();
    # Optional single content: only the top content query uses it, to give the numbers of that one content
    int? contentId = ();
    # Optional sorting field for top content queries
    string? sortBy = "totalViews";
    # Viewer timezone offset in minutes (e.g. 330 for +05:30)
    int? timezoneOffsetMinutes = ();
|};

# Holds platform-wide aggregate totals for analytics summary metrics.
public type AnalyticsTotals record {|
    # Total number of content views
    int totalViews;
    # Total number of distinct users who viewed content
    int totalUniqueViews;
    # List of distinct platform visitors
    VisitorUser[] totalUniqueVisitorDetails = [];
    # Total cumulative user active time spent in seconds
    int totalTimeSpentSeconds;
    # Total overall platform interaction events
    int totalEngagements;
    # Average actions performed per visit
    decimal avgActionsPerVisit;
|};

# Visitor identity summary.
public type VisitorUser record {|
    # User email
    string email;
    # User name
    string? name = ();
|};

# Content performance metrics.
public type ContentPerformanceMetric record {|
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
    # List of unique visitor details
    VisitorUser[] uniqueVisitorDetails = [];
    # Count of full completions
    int fullCompletions;
|};

# User activity leaderboard entry.
public type UserLeaderboardEntry record {|
    # Email address of the user
    string userEmail;
    # Full name of the user
    string userName;
    # Department of the user
    string department;
    # Region or sub-team of the user
    string region;
    # Total session visits by the user
    int visits;
    # Total active actions performed by the user
    int actions;
    # Average time spent per visit in seconds
    int avgTimeSpentSeconds;
|};

# Global team / regional performance metric.
public type RegionalTimeMetric record {|
    # Region or team name
    string region;
    # Count of distinct visitors (unique users) in this team
    int uniqueVisits;
    # Total number of visits / sessions in this team
    int totalVisits;
    # Total active engagement actions performed
    int actions;
    # Average time spent per visit in seconds
    int avgTimeSpentSeconds;
    # List of unique visitor details in this region
    VisitorUser[] uniqueVisitorDetails = [];
|};

# Most searched query metric.
public type SearchMetric record {|
    # Term or query typed in the search bar
    string searchTerm;
    # Number of times the term was searched
    int searchCount;
    # Number of distinct users who searched for this term
    int uniqueSearchCount;
|};

# Traffic and peak time distribution metric.
public type TrafficPeakMetric record {|
    # Hour of the day when activity peaked (0-23)
    int peakHour;
    # Day of the week (Monday - Sunday)
    string dayOfWeek;
    # Number of visits during the peak time
    int visitCount;
|};

# Content views in one hour slot of one weekday, for the activity heat map. Slots with no views are not sent.
public type ActivityHeatmapCell record {|
    # Day of the week (Monday - Sunday)
    string dayOfWeek;
    # Hour of the day (0-23), in the viewer's time zone
    int hourOfDay;
    # Number of content views in that hour, added up over every such weekday in the period
    int visitCount;
|};

# Daily trend metric breakdown.
public type DailyTrendMetric record {|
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
    # Emails of the distinct visitors on this date, so weekly and monthly views can count each person once
    string[] visitorEmails = [];
    # Ids of the distinct sessions on this date, so weekly and monthly views can count each session once
    string[] sessionIds = [];
|};

# Comprehensive Admin Analytics Summary.
public type ComprehensiveAnalyticsSummary record {|
    # Total views across all content
    int totalViews;
    # Total unique views across all content
    int totalUniqueViews;
    # List of distinct platform visitors
    VisitorUser[] totalUniqueVisitorDetails = [];
    # Total cumulative time spent by users in seconds
    int totalTimeSpentSeconds;
    # Total platform engagement interactions
    int totalEngagements;
    # Average actions performed per visit session
    decimal avgActionsPerVisit;
    # Daily trend breakdown of performance metrics over time
    DailyTrendMetric[] trends = [];
    # List of top performing content items
    ContentPerformanceMetric[] topContent = [];
    # Ranked list of active users
    UserLeaderboardEntry[] leaderboard = [];
    # Regional breakdown of time spent
    RegionalTimeMetric[] regionalTimeSpent = [];
    # List of most searched queries
    SearchMetric[] topSearches = [];
    # Peak activity times breakdown
    TrafficPeakMetric[] peakActivityTimes = [];
|};


# Comment payload.
public type CommentPayload record {|
    # Id of the content
    int contentId;
    # Provided comment for the post
    string comment;
    # List of mentioned user emails
    string[]? mentionedEmails = ();
|};

# Update route payload.
public type UpdateRoutePayload record {|
    # Page title
    string title?;
    # Page description
    string description?;
    # Page thumbnail
    string thumbnail?;
    # Page label
    string label?;  
    # Route path
    string routePath?;
    # Navbar item name
    string menuItem?;
    # Page custom theme
    CustomTheme customPageTheme?;
    # Sub page visibility
    boolean isVisible?;
    # Route visibility status
    boolean isRouteVisible?;
    # Parent ID
    int parentId?;
    # Array of routes items to reorder
    ReorderRouteItem[] reorderRoutes?;
|};

public type SwapSectionOrders record {|
    # Section ID
    int sectionId;
    # Section Order
    int sectionOrder;
|};

# Simple mapping record for quiz id lookups
public type QuizIdRow record {|
    # Quiz ID
    int quizId;
|};

# Update section payload.
public type UpdateSectionPayload record {|
    # Type of the section
    string sectionType?;
    # Image url
    string imageUrl?;
    # Redirect url
    string redirectUrl?;
    # Title
    string title?;
    # Description
    string description?;
    # Section custom theme
    CustomTheme customSectionTheme?;
    # Vertical tags
    string tags?;
    # Array of section items to reorder
    SwapSectionOrders[] reorderSections?;
|};

# Update content payload.
public type UpdateContentPayload record {|
    # Link to redirect to the content
    string? contentLink = ();
    # Google Doc transcript or info link, read only for indexing, never returned to a normal user
    string? transcriptLink = ();
    # Thumbnail image url
    string thumbnail?;
    # Content notes
    string note?;
    # Type of the content
    string contentType?;
    # Content subtype of the content
    string contentSubtype?;
    # Content description
    string description?;
    # Content custom theme
    CustomTheme customContentTheme?;
    # Boolean value if verified content
    boolean verifyContent?;
    # Content tags
    string tags?;
    # Content visibility
    boolean isVisible?;
    # Content reuse
    boolean isReused?;
    # Array of content items to reorder
    SwapContentOrders[] reorderContents?;
    # Section ID for reorder operations
    int? sectionId = ();
    # Route ID for reorder operations
    int? routeId = ();
|};

# Route response.
public type RouteResponse record {|
    # Route ID
    int routeId;
    # Route path
    string path;
    # Navbar item name
    string menuItem;
    # Route order
    int routeOrder;
    # Children route paths
    RouteResponse[] children;
    # Route visibility status
    boolean isRouteVisible?;
    # Page picture
    string thumbnail?;
|};

# Page response.
public type PageResponse record {|
    # Route ID
    int routeId?;
    # Page title
    string title;
    # Page description
    string description?;
    # Page thumbnail
    string thumbnail?;
    # Page custom theme
    CustomTheme customPageTheme?;
    # Route contents
    ContentResponse[] routeContents?;
    # Sub page visibility
    boolean isVisible;
|};

# Section response.
public type SectionResponse record {|
    # Section id
    int sectionId;
    # Section title
    string title;
    # Section description
    string description?;
    # Type of the section
    string sectionType;
    # Image url
    string imageUrl?;
    # Redirect url
    string redirectUrl?;
    # Section order
    int sectionOrder;
    # Section content
    ContentResponse[] contentData;
    # Section custom theme
    CustomTheme customSectionTheme?;
    # Vertical tags
    string tags?;
|};

# Content response.
public type ContentResponse record {|
    # Content ID
    int contentId;
    # Route ID
    int? sectionId;
    # Link to redirect to the content
    string contentLink;
    # Type of the content
    string contentType;
    # Content subtype of the content
    string? contentSubtype;
    # Thumbnail image url
    string thumbnail?;
    # Content notes
    string note?;
    # Content description
    string description;
    # Likes count of the content
    int likesCount;
    # likes for the content
    boolean status?;
    # Content order
    int contentOrder;
    # Custom theme for the content
    CustomTheme customContentTheme?;
    # content creaeted date
    string createdOn;
    # When the content was last verified
    string lastVerifiedOn?;
    # number of comments
    int commentCount;
    # Content tags
    string[] tags?;
    #route id
    int? routeId;
    # Content visibility
    boolean isVisible;
    # Content reuse
    boolean isReused;
|};

# Comment response.
public type CommentResponse record {|
    # Id of the comment
    int commentId;
    # Provided comment for the post
    string comment;
    # Created on date
    string createdOn;
    # User name 
    string userName;
    # User email 
    string userEmail;
    # User thumbnail
    string? userThumbnail;
|};

# Tag response.
public type TagResponse record {|
    # Tag name
    string tagName;
    # Tag color
    string color;
|};

# Like response.
public type LikeResponse record {|
    # User ID
    @sql:Column {name: "user_id"}
    int userId;
    # User email
    string email;
    # User first name
    @sql:Column {name: "first_name"}
    string? firstName;
    # User last name
    @sql:Column {name: "last_name"}
    string? lastName;
    # User thumbnail
    string? thumbnail;
|};

# Application User
public type User record {|
    # User ID
    int userId;
    # User email
    string email;
    # User thumbnail
    string? thumbnail;
    # User first name
    string firstName;
    # User last name
    string lastName;
|};
# Route helper.
public type Route record {|
    # Route ID
    @sql:Column {name: "route_id"}
    int routeId;
    # Parent Route ID
    @sql:Column {name: "parent_id"}
    int parentId?;
    # Route path
    @sql:Column {name: "route_path"}
    string path;
    # Route Menu Item
    @sql:Column {name: "menu_item"}
    string menuItem;
    # Route order
    @sql:Column {name: "route_order"}
    int routeOrder;
    # Page title
    string title;
    # Page description
    string description?;
    # Page thumbnail
    string thumbnail?;
    # Sub page visibility
    boolean isVisible;
    # Route visibility status
    boolean isRouteVisible?;
|};

# Section helper record.
public type Section record {|
    # Section Id
    int sectionId;
    # Section title
    string title;
    # Section description
    string description?;
    # Type of the section
    string sectionType;
    # Image url
    string imageUrl?;
    # Redirect url
    string redirectUrl?;
    # Section order
    int sectionOrder;
    # Custom section theme
    CustomTheme customSectionTheme?;
    # Tags associated with the section
    string tags?;
|};

# Comment helper record.
public type Comment record {|
    # Id of the content
    int contentId;
    # Id of the user 
    int userId;
    # Provided comment for the post
    string comment;
|};

# Like helper record.
public type LikeContent record {|
    # Content id
    int contentId;
    # User id
    int userId;
    # Boolean value for check whether user liked content or not
    boolean status = false;
|};

# Pin helper record.
public type PinContents record {|
    # Content id
    int contentId;
    # User email
    string userEmail;
|};

public enum SectionType {
    IMAGE = "image",
    SECTION = "section",
    RECENT_CONTENT = "recent_content",
    PINNED_CONTENT = "pinned_content"
}

# Custom theme record.
public type CustomTheme record {|
    # Custom title theme
    CustomStylingInfo title?;
    # Custom description theme
    CustomStylingInfo description?;
    # Custom note theme
    CustomStylingInfo note?;
    # Custom cropped image
    CroppedImageSizing cropSizing?;
|};

# Cropped image sizing information record.
public type CroppedImageSizing record {|
    # Cropped image width
    int width;
    # Cropped image height
    int height;
    # Cropped image x coordinate
    int x;
    # Cropped image y coordinate
    int y;
|};

# Styling information record.
public type CustomStylingInfo record {|
    # Background color
    string background?;
    # Font size
    int fontSize?;
    # Font family
    string fontFamily?;
    # Font weight
    string fontWeight?;
    # Font style
    string fontStyle?;
    # Text underline
    boolean underline?;
    # Text color
    string color?;
    # Flag to indicate if using rich text
    boolean richText?;
    # HTML content
    string htmlContent?;
|};

# Update content order record.
public type SwapContentOrders record {|
    # Content ID
    int contentId;
    # Content Order
    int contentOrder;
|};

# Update route order record.
public type ReorderRouteItem record {|
    # Route ID
    int routeId;
    # Route Order
    int routeOrder;
    # Route visibility status
    int isRouteVisible?;
|};

# Get all available content record.
public type ContentReport record {|
    # Content description
    string contentName;
    # Link to redirect to the content
    string contentLink;
    # Page name
    string pageName;
    # Section name
    string sectionName;
    # Created by user
    string? createdBy;
    # Created on date
    string createdDate;
    # Last verified by user
    string? lastVerifiedBy;
    # Last verified on date
    string lastVerifiedDate;
|};

# Content response record.
public type ContentResponseById record {|
    # Content ID
    int contentId;
    # Section ID
    int sectionId;
    # Content description
    string description;
    # Route path
    string routePath;
|};

# Tag payload record.
public type TagPayload record {|
    # Tag Name
    string tagName;
|};

# Individual route content item.
public type RouteContentItem record {|
    # Content ID
    int contentId;
    # Route ID
    int routeId;
    # Content link
    string contentLink;
    # Content description
    string description;
    # Type of the content
    string contentType;
    # Content order
    int contentOrder;
|};

# Payload for reparenting routes.
public type ReParentRoutesPayload record {|
    # Parent ID
    int newParentId;
    # Array of route IDs to reparent
    int[] routeIds;
|};

# Update comment payload record.
public type UpdateCommentPayload record {|
    # Id of the comment
    int commentId;
    # Id of the content
    int contentId;
    # Provided comment for the post
    string comment;
|};

# Comment data record.
public type CommentData record {|
    # The ID of the user who created the comment
    @sql:Column {name: "created_by"}
    int createdBy;
    # The timestamp when the comment was created
    @sql:Column {name: "created_on"}
    time:Utc createdOn;
|};

# Pin content payload.
public type PinContentPayload record {|
    # Content ID to pin
    int contentId;
|};

# Application information record.
public type AppInfo record {|
    # List of URLs that cannot be embedded in iframes
    string[] blockedIframeUrls;
|};

# Payload for employee search.
public type EmployeeSearchPayload record {|
   # Search query for employee search
   string searchQuery;
|};

# Previewtatus states.
public type PreviewStatusType "SUCCESS"|"BROKEN"|"RESTRICTED";

# Preview status details.
public type PreviewStatus record {|
    # Status classification.
    PreviewStatusType status;
    # Detailed explanation reason.
    string reason;
|};

# HTTP 200 OK wrapper for preview status.
public type PreviewStatusResponse record {|
    *http:Ok;
    # The payload body.
    PreviewStatus body;
|};
# One section of the Home page, shown or hidden.
public type HomeLayoutSection record {|
    # Which section: quick, today, feed or spotlight
    string id;
    # Whether it is shown
    boolean visible;
|};

# A material (a content) a Home card opens.
public type HomeLayoutMaterial record {|
    # The content's id
    int contentId;
    # Its title when it was chosen
    string title;
    # Its link when it was chosen
    string link;
    # Its type when it was chosen
    string 'type;
    # False when the content is hidden, so Home leaves the card out; only read, ignored when publishing
    boolean available?;
|};

# One card of Today's briefing.
public type HomeLayoutCard record {|
    # Unique within the layout
    string id;
    # featured, material, recent, mustReads or journey
    string 'type;
    # Whether it is shown
    boolean visible;
    # small, wide or tall
    string size;
    # Small heading above the title
    string eyebrow?;
    # Title
    string title?;
    # A line or two of text
    string text?;
    # The page a featured card opens
    string pagePath?;
    # Words on the card's link
    string linkLabel?;
    # The material a material card opens
    HomeLayoutMaterial material?;
    # The picture on the card, one of the named scenes; chosen automatically when missing
    string scene?;
    # First day the card is shown, as YYYY-MM-DD; shown from the start when missing
    string showFrom?;
    # Last day the card is shown, as YYYY-MM-DD; shown with no end when missing
    string showUntil?;
|};

# The banner above the hero text of Home: a message with a link that opens in a new tab.
public type HomeLayoutBanner record {|
    # Whether it is shown
    boolean visible;
    # A short label before the message
    string tag?;
    # The message
    string text;
    # Words on the link; a standard one when missing
    string linkLabel?;
    # What the link opens: page, material (a content) or external (a web address)
    string kind;
    # The page a page link opens
    string pagePath?;
    # The content a content link opens
    HomeLayoutMaterial material?;
    # The web address an external link opens (https)
    string url?;
    # False when what it opens is gone or hidden, so Home leaves it out; only read, ignored when publishing
    boolean available?;
|};

# Which navigation pages get a quick-link tile on Home, besides the two that are always there.
public type HomeLayoutQuick record {|
    # Page paths, at most four
    string[] extra;
|};

# What the Home page shows.
public type HomeLayout record {|
    # Layout format; 1 today
    int 'version;
    # Home's sections, in order
    HomeLayoutSection[] sections;
    # Quick links
    HomeLayoutQuick quick;
    # Today's briefing, in order
    HomeLayoutCard[] today;
    # The banner above the hero text, when there is one
    HomeLayoutBanner banner?;
|};

# The published Home layout, with who published it and when.
public type HomeLayoutResponse record {|
    # The layout
    HomeLayout layout;
    # Email of the admin who published it
    string publishedBy;
    # When it was published
    string publishedAt;
|};

# Where a page, section or content is used on Home, so an admin can be warned before deleting it.
public type HomeUsage record {|
    # One line for each quick link or card that would be removed
    string[] items;
|};

# One of the ten fixed stages of a Sales Journey.
public type JourneyStage "product"|"problems"|"icp"|"positioning"|"discovery"|"stories"|"plays"|"battlecards"|"pricing"|"certify";

# How a journey section is shown: one of the eleven fixed AI formats, or "media" (no AI text: the contents, Library contents or links, the
# admin chose, shown large).
public type JourneyFormat "text"|"cards-static"|"cards-flip"|"cards-filter"|"tabs"|"steps-deck"|"steps-stepper"|"accordion"|"table"|"callout"|"quiz"|"media";

# A content linked to a journey section.
public type JourneyContentRef record {|
    # The content
    int contentId;
    # Its title
    string title;
|};

# A content a section's text was written from.
public type JourneySource record {|
    # The content id, as the Smart Search service gives it
    string contentId;
    # Its title when the text was written
    string title;
    # Whether only the first part of a long content was used
    boolean truncated;
    # The path of the page the content is on now, when the reader can open it there
    string path?;
    # The section of that page the content is in
    int sectionId?;
    # Whether the text was written from a summary of the content, because the contents were too long together
    boolean summarized?;
|};

# The latest AI text of a section, not yet shown to sellers unless it is also published.
public type JourneyDraft record {|
    # The blocks, exactly as the Smart Search service wrote them
    json[] blocks;
    # The contents the blocks were written from; source 1 is the first
    JourneySource[] sources;
    # Email of the admin who generated it
    string generatedBy;
    # When it was generated
    string generatedAt;
|};

# The text of a section that sellers see.
public type JourneyPublished record {|
    # The blocks
    json[] blocks;
    # The contents the blocks were written from
    JourneySource[] sources;
    # Email of the admin who published it
    string publishedBy;
    # When it was published
    string publishedAt;
    # Whether sellers see the sources under each part
    boolean showSources;
|};

# A journey section as an admin sees it.
public type AdminJourneySection record {|
    # The section
    int sectionId;
    # Its stage
    string stage;
    # Its title
    string title;
    # Place within its stage, from 0
    int sortOrder;
    # The live contents linked to it
    JourneyContentRef[] contents;
    # empty: nothing written; draft: a draft that is not the published text; published: the published text is the latest draft
    "empty"|"draft"|"published" status;
    # A linked content changed or was deleted after the draft was written
    boolean outOfDate;
    # The linked contents are not the ones the draft was written from
    boolean linksChanged;
    # How the section is shown
    JourneyFormat format;
    # The author instruction it was last written with
    string? prompt;
    # Whether the sources are shown under each part
    boolean showSources;
    # The draft before the latest one is kept, so the latest can be undone
    boolean canUndo;
    # Whether the AI is writing the draft now, and how the last writing went
    JourneyGeneration generation;
    # The summaries of linked contents that were too long to be read whole
    JourneySummaryInfo[] summaries;
    # The latest draft, if any
    JourneyDraft? draft;
    # What sellers see, if published
    JourneyPublished? published;
|};

# A summary of a linked content that is too long, as an admin sees it.
public type JourneySummaryInfo record {|
    # The content
    int contentId;
    # summarizing: being made now; ready: it can be used; failed: it could not be made
    "summarizing"|"ready"|"failed" status;
    # How long the content is, in characters
    int? sourceChars;
    # How long the summary is, in characters
    int? summaryChars;
    # How long the summary was allowed to be
    int? targetChars;
    # How many parts have been summarised, of how many
    int partsDone;
    int partsTotal;
    # Why it could not be made
    string? errorMessage;
|};

# One linked content in the size check of a section.
public type JourneySizeContent record {|
    int contentId;
    string title;
    # How long its text is, in characters
    int chars;
    # full: no summary; summarized: a summary made from the text as it is now; stale: a summary of an older text, not used
    "full"|"summarized"|"stale" state;
    # How much of the limit it takes now
    int effectiveChars;
    # The least a summary of it may be
    int minChars;
    # Whether it is short enough to be summarised
    boolean canSummarize;
|};

# How long the linked contents of a section are together, and whether the model can be given them.
public type JourneySizePlan record {|
    # The most characters the model is given for a section
    int 'limit;
    # All the contents, in full
    int fullTotal;
    # What the model would be given now: summaries stand in for the contents that have one, when the contents do not fit whole
    int effectiveTotal;
    # Whether summaries are used because the contents do not fit whole
    boolean usesSummaries;
    # Whether the model can be given them now
    boolean fits;
    # Each content
    JourneySizeContent[] contents;
|};

# The contents an admin chose to summarise.
public type JourneySummarizePayload record {|
    int[] contentIds;
|};

# One content to be summarised, as planned.
public type JourneySummaryJob record {|
    int contentId;
    # The hash of the text the plan was made from
    string sourceHash;
    int sourceChars;
    # How long the summary may be
    int targetChars;
    # In how many parts it is summarised
    int parts;
|};

# How the writing of a section's draft stands.
public type JourneyGeneration record {|
    # idle: nothing is being written; generating: the AI is writing now; failed: the last writing did not give a draft
    "idle"|"generating"|"failed" status;
    # Why it failed
    string? errorMessage;
    # The linked contents it could not use, with the reasons
    JourneyProblem[]? problems;
    # When the current writing started
    string? startedAt;
|};

# The journey of a product page as an admin sees it.
public type AdminJourney record {|
    # The product page
    int routeId;
    # Its name
    string productName;
    # Every section, by stage and then place
    AdminJourneySection[] sections;
|};

# What an admin sends to add a section.
public type JourneyNewSection record {|
    # The stage to add it to
    JourneyStage stage;
    # Its title
    string title;
    # How it is shown
    JourneyFormat format = "text";
    # The author instruction to write it with
    string? prompt = ();
    # Whether the sources are shown under each part
    boolean showSources = true;
|};

# What an admin sends to change a section's settings; what is left out stays as it is.
public type JourneySettings record {|
    # The new title
    string title?;
    # How it is shown
    JourneyFormat format?;
    # The author instruction; an empty one clears it
    string? prompt?;
    # Whether the sources are shown under each part
    boolean showSources?;
|};

# What an admin sends to have a section written.
public type JourneyGeneratePayload record {|
    # The author instruction for this writing
    string? prompt = ();
    # Revise the current draft as the instruction asks, instead of writing a new one
    boolean edit = false;
    # The admin confirmed writing again although nothing changed since the last draft
    boolean confirm = false;
|};

# What an admin sends to save their own edit of a draft.
public type JourneyDraftEdit record {|
    # The edited block
    json block;
    # When the draft the admin edited was generated: the server refuses if the draft has changed since
    string generatedAt;
|};

# One content an admin puts in a "contents only" section: a Library content, or a link that exists only in that section.
public type JourneyMediaItem record {|
    # content: a Library content (by id); link: an address with a title
    "content"|"link" kind;
    # The Library content, for kind content
    int contentId?;
    # What the link is called, for kind link
    string title?;
    # The address (https), for kind link
    string link?;
    # The cover picture shown when the link can't be framed: a library picture ("scene:" and its name) or an https address; nothing is the default
    string picture?;
|};

# What an admin sends to save the contents of a "contents only" section as its new draft.
public type JourneyMediaPayload record {|
    # The contents, in the order they are shown
    JourneyMediaItem[] items;
    # When the draft the admin looked at was generated; nil when there is no draft yet. The server refuses if the draft changed since.
    string? generatedAt = ();
|};

# What an admin sends to put the sections of a stage in a new order.
public type JourneyOrder record {|
    # The stage
    JourneyStage stage;
    # Every section of the stage, in the new order
    int[] sectionIds;
|};

# What an admin sends to set the contents linked to a section.
public type JourneyContentsPayload record {|
    # The contents, in order
    int[] contentIds;
|};

# What an admin sends to publish the draft they looked at.
public type JourneyPublishPayload record {|
    # The generatedAt of that draft
    string generatedAt;
|};

# A linked content the section could not be written from.
public type JourneyProblem record {|
    # The content
    int contentId;
    # Its title
    string title;
    # Why, in the words of the Smart Search index
    string message;
|};

# One section a seller can read.
public type SellerJourneySection record {|
    # The section
    int sectionId;
    # Its title
    string title;
    # The published blocks
    json[] blocks;
    # The contents the blocks were written from
    JourneySource[] sources;
    # Whether the sources are shown under each part
    boolean showSources;
|};

# The sections of one stage that a seller can read.
public type SellerJourneyStage record {|
    # The stage
    string stage;
    # Its sections, in order
    SellerJourneySection[] sections;
|};

# The journey of a product page as a seller sees it.
public type SellerJourney record {|
    # The product page
    int routeId;
    # Its name
    string name;
    # The stages that have a section to read, in order
    SellerJourneyStage[] stages;
|};

# A product page in the list of journeys.
public type JourneyProduct record {|
    # The product page
    int routeId;
    # Its name
    string name;
    # Its address
    string path;
    # How many published sections the person may read
    int publishedSections;
|};
