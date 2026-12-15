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

const types:HomeLayoutMaterial BANNER_MATERIAL = {contentId: 7, title: "Price list", link: "https://example.com/p", 'type: "pdf"};

function bannerCases() returns map<[types:HomeLayoutBanner, boolean]> => {
    "a page": [{visible: true, text: "Read this", kind: "page", pagePath: "/products"}, true],
    "a content": [{visible: true, text: "Read this", kind: "material", material: BANNER_MATERIAL}, true],
    "a web address": [{visible: true, text: "Read this", kind: "external", url: "https://example.com/news?x=1"}, true],
    "a tag and link words": [{visible: true, tag: "New", text: "Read this", linkLabel: "See how", kind: "external", url: "https://example.com"}, true],
    "switched off": [{visible: false, text: "Read this", kind: "page", pagePath: "/products"}, true],
    "the longest message": [{visible: true, text: string:'join("", ...from int _ in 0 ..< 160 select "a"), kind: "page", pagePath: "/p"}, true],
    "a message that is too long": [{visible: true, text: string:'join("", ...from int _ in 0 ..< 161 select "a"), kind: "page", pagePath: "/p"}, false],
    "no message": [{visible: true, text: "   ", kind: "page", pagePath: "/p"}, false],
    "a tag that is too long": [{visible: true, tag: "12345678901234567", text: "Hi", kind: "page", pagePath: "/p"}, false],
    "link words that are too long": [{visible: true, linkLabel: string:'join("", ...from int _ in 0 ..< 41 select "a"), text: "Hi", kind: "page", pagePath: "/p"}, false],
    "a line break in the message": [{visible: true, text: "one\ntwo", kind: "page", pagePath: "/p"}, false],
    "a control character in the tag": [{visible: true, tag: "a\u{7}b", text: "Hi", kind: "page", pagePath: "/p"}, false],
    "a direction change in the link words": [{visible: true, linkLabel: "a\u{202E}b", text: "Hi", kind: "page", pagePath: "/p"}, false],
    "a next-line character in the message": [{visible: true, text: "one\u{85}two", kind: "page", pagePath: "/p"}, false],
    "a line separator in the tag": [{visible: true, tag: "a\u{2028}b", text: "Hi", kind: "page", pagePath: "/p"}, false],
    "a paragraph separator in the link words": [{visible: true, linkLabel: "a\u{2029}b", text: "Hi", kind: "page", pagePath: "/p"}, false],
    "a right-to-left mark in the message": [{visible: true, text: "New\u{200F}release", kind: "page", pagePath: "/p"}, false],
    "an Arabic letter mark in the tag": [{visible: true, tag: "a\u{61C}b", text: "Hi", kind: "page", pagePath: "/p"}, false],
    "an unknown kind": [{visible: true, text: "Hi", kind: "script", url: "https://example.com"}, false],
    "a page with no path": [{visible: true, text: "Hi", kind: "page"}, false],
    "a page path with a query": [{visible: true, text: "Hi", kind: "page", pagePath: "/p?x=1"}, false],
    "a page path from another site": [{visible: true, text: "Hi", kind: "page", pagePath: "//evil.com"}, false],
    "a content with no content": [{visible: true, text: "Hi", kind: "material"}, false],
    "a content whose link is not https": [{visible: true, text: "Hi", kind: "material", material: {contentId: 7, title: "T", link: "http://example.com", 'type: "pdf"}}, false],
    "a web address with no address": [{visible: true, text: "Hi", kind: "external"}, false],
    "a web address that is not https": [{visible: true, text: "Hi", kind: "external", url: "http://example.com"}, false],
    "a web address that runs a script": [{visible: true, text: "Hi", kind: "external", url: "javascript:alert(1)"}, false],
    "a web address with a user name": [{visible: true, text: "Hi", kind: "external", url: "https://user:pass@example.com"}, false],
    "a web address with a space": [{visible: true, text: "Hi", kind: "external", url: "https://example.com/a b"}, false],
    "a web address that is too long": [{visible: true, text: "Hi", kind: "external", url: string `https://example.com/${string:'join("", ...from int _ in 0 ..< 500 select "a")}`}, false]
};

@test:Config {dataProvider: bannerCases}
function bannerThatMayBePublished(types:HomeLayoutBanner banner, boolean allowed) {
    test:assertEquals(validateHomeBanner(banner) is (), allowed, msg = banner.text);
}

@test:Config {}
function noBannerIsFine() {
    test:assertTrue(validateHomeBanner(()) is ());
}
