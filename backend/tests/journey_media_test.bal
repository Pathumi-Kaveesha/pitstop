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

import ballerina/test;

function keptAddresses() returns map<[string, boolean]> => {
    "plain": ["https://example.com", true],
    "with a path": ["https://example.com/a/b", true],
    "a query right after the host": ["https://example.com?q=1", true],
    "a fragment right after the host": ["https://example.com#top", true],
    "a port": ["https://example.com:8443/x?y=1#z", true],
    "the highest port": ["https://example.com:65535", true],
    "a port with leading zeros": ["https://example.com:00080", true],
    "port-like text in the path": ["https://example.com/a:99999", true],
    "http": ["http://example.com", false],
    "no scheme": ["example.com", false],
    "no host": ["https://", false],
    "user name and password": ["https://user:pass@example.com", false],
    "a space": ["https://example.com/a b", false],
    "markup": ["https://example.com/<b>", false],
    "a quote": ["https://example.com/'x'", false],
    "a backslash": ["https://example.com\\x", false],
    "a host that starts with a dash": ["https://-example.com", false],
    "a port above 65535": ["https://example.com:65536", false],
    "a port of five nines": ["https://example.com:99999/x", false],
    "port zero": ["https://example.com:0", false],
    "a trailing new line": ["https://example.com/x\n", false],
    "a hidden direction change": ["https://example.com/a\u{202E}b", false],
    "script": ["javascript:alert(1)", false]
};

@test:Config {dataProvider: keptAddresses}
function addressThatMayBeKept(string address, boolean expected) {
    test:assertEquals(isKeepableAddress(address), expected, msg = address);
}

@test:Config {}
function aLinkAndALibraryContentAreStoredAsTheyWereGiven() {
    types:JourneyMediaItem[] items = [
        {kind: "content", contentId: 12},
        {kind: "link", title: "  Tour  ", link: " https://example.com?q=1 ", picture: "scene:rocket"}
    ];
    MediaBlock|string built = mediaBlockFrom(items);
    if built is string {
        test:assertFail(built);
    }
    test:assertEquals(built.contentIds, [12]);
    json expected = {"type": "media", "items": [{"kind": "content", "contentId": "12"}, {"kind": "link", "title": "Tour", "link": "https://example.com?q=1", "picture": "scene:rocket"}]};
    test:assertEquals(built.block, expected);
}

function refusedMediaItems() returns map<[types:JourneyMediaItem[]]> => {
    "nothing": [[]],
    "a content with no id": [[{kind: "content"}]],
    "a content with an id below one": [[{kind: "content", contentId: 0}]],
    "the same content twice": [[{kind: "content", contentId: 5}, {kind: "content", contentId: 5}]],
    "a link with no title": [[{kind: "link", link: "https://example.com"}]],
    "a link with a blank title": [[{kind: "link", title: "   ", link: "https://example.com"}]],
    "a link with a control character in its title": [[{kind: "link", title: "a\u{7}b", link: "https://example.com"}]],
    "a link that is not https": [[{kind: "link", title: "T", link: "http://example.com"}]],
    "a link with a port that cannot be used": [[{kind: "link", title: "T", link: "https://example.com:65536"}]],
    "a picture that is neither from the library nor https": [[{kind: "link", title: "T", link: "https://example.com", picture: "ftp://x"}]],
    "a picture with a port that cannot be used": [[{kind: "link", title: "T", link: "https://example.com", picture: "https://example.com:70000/p.png"}]]
};

@test:Config {dataProvider: refusedMediaItems}
function mediaItemsThatAreRefused(types:JourneyMediaItem[] items) {
    MediaBlock|string built = mediaBlockFrom(items);
    test:assertTrue(built is string, msg = "the items must be refused");
}

@test:Config {}
function moreThanTheMostItemsAreRefused() {
    types:JourneyMediaItem[] items = [];
    foreach int id in 1 ... 13 {
        items.push({kind: "content", contentId: id});
    }
    MediaBlock|string built = mediaBlockFrom(items);
    test:assertTrue(built is string);
}
