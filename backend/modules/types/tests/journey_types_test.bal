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

import ballerina/test;

@test:Config {}
function testIsValidCodeAcceptsWellFormedCodes() {
    test:assertTrue(isValidCode("apim"));
    test:assertTrue(isValidCode("open-healthcare"));
    test:assertTrue(isValidCode("a1"));
    test:assertTrue(isValidCode("a" + "b".padStart(39, "b")));
}

@test:Config {}
function testIsValidCodeRejectsOtherShapes() {
    test:assertFalse(isValidCode(""), "empty");
    test:assertFalse(isValidCode("a"), "one character");
    test:assertFalse(isValidCode("APIM"), "upper case");
    test:assertFalse(isValidCode("1apim"), "starts with a digit");
    test:assertFalse(isValidCode("-apim"), "starts with a dash");
    test:assertFalse(isValidCode("api manager"), "space");
    test:assertFalse(isValidCode("api_manager"), "underscore");
    test:assertFalse(isValidCode("apim/journey"), "slash");
    test:assertFalse(isValidCode("a" + "b".padStart(40, "b")), "41 characters");
}

@test:Config {}
function testSplitTags() {
    test:assertEquals(splitTags(()), []);
    test:assertEquals(splitTags(""), []);
    test:assertEquals(splitTags("apim"), ["apim"]);
    test:assertEquals(splitTags(" apim , iam,,  ,pricing "), ["apim", "iam", "pricing"]);
}

@test:Config {}
function testParseStageDetailsReturnsTheStoredObject() {
    json details = parseStageDetails("{\"questionsToAsk\":[\"How do you expose APIs today?\"]}");
    test:assertEquals(details, {questionsToAsk: ["How do you expose APIs today?"]});
}

@test:Config {}
function testParseStageDetailsFallsBackToAnEmptyObject() {
    test:assertEquals(parseStageDetails(()), {}, "missing");
    test:assertEquals(parseStageDetails("not json"), {}, "unreadable");
    test:assertEquals(parseStageDetails("[1, 2]"), {}, "a list, not an object");
    test:assertEquals(parseStageDetails("null"), {}, "JSON null");
}

@test:Config {}
function testValidateStageUpdateAcceptsPartialChanges() {
    test:assertEquals(validateStageUpdate({}), ());
    test:assertEquals(validateStageUpdate({title: "Discovery", question: (), markReviewed: true}), ());
    test:assertEquals(validateStageUpdate({ownerEmail: "someone@example.com"}), ());
}

@test:Config {}
function testValidateStageUpdateRefusesBadFields() {
    test:assertTrue(validateStageUpdate({title: " "}) is string, "blank title");
    test:assertTrue(validateStageUpdate({number: "12345678901"}) is string, "long number");
    test:assertTrue(validateStageUpdate({question: "q".padStart(301, "q")}) is string, "long question");
    test:assertTrue(validateStageUpdate({summary: "s".padStart(4001, "s")}) is string, "long summary");
    test:assertTrue(validateStageUpdate({ownerEmail: "not an email"}) is string, "bad email");
}

@test:Config {}
function testValidateStageDetails() {
    test:assertEquals(validateStageDetails({}), ());
    test:assertEquals(validateStageDetails({
        questionsToAsk: ["How do you expose APIs today?"],
        valuePoints: [{title: "Speed", text: "Ship faster"}],
        stories: [{customer: "Acme", outcome: "Cut costs"}]
    }), ());
    test:assertTrue(validateStageDetails({questionsToAsk: "one question"}) is string, "not a list");
    test:assertTrue(validateStageDetails({questionsToAsk: [1]}) is string, "not text");
    test:assertTrue(validateStageDetails({valuePoints: [{text: "no title"}]}) is string, "no title");
    test:assertTrue(validateStageDetails({stories: [{industry: "no customer"}]}) is string, "no customer");
    string[] many = from int i in 0 ..< 21 select "q";
    test:assertTrue(validateStageDetails({questionsToAsk: many}) is string, "too many questions");
}

@test:Config {}
function testValidateStageItems() {
    test:assertEquals(validateStageItems([]), ());
    test:assertEquals(validateStageItems([{contentId: 1}, {contentId: 2, note: "Start here", isSlide: true}]), ());
    test:assertTrue(validateStageItems([{contentId: 1}, {contentId: 1}]) is string, "duplicate");
    test:assertTrue(validateStageItems([{contentId: 1, note: "n".padStart(301, "n")}]) is string, "long note");
    StageItemInput[] tooMany = from int i in 0 ..< 101 select {contentId: i};
    test:assertTrue(validateStageItems(tooMany) is string, "over the limit");
}

@test:Config {}
function testValidateProductCreate() {
    test:assertEquals(validateProductCreate({code: "apim", name: "API Manager"}), ());
    test:assertTrue(validateProductCreate({code: "APIM", name: "x"}) is string, "bad code");
    test:assertTrue(validateProductCreate({code: "apim", name: ""}) is string, "blank name");
    test:assertTrue(validateProductCreate({code: "apim", name: "x", scene: "beach"}) is string, "bad scene");
    test:assertTrue(validateProductCreate({code: "apim", name: "x", status: "LIVE"}) is string, "bad status");
    test:assertTrue(validateProductCreate({code: "apim", name: "x", shortName: "s".padStart(31, "s")}) is string, "long short name");
}

@test:Config {}
function testValidateProductUpdate() {
    test:assertEquals(validateProductUpdate({}), ());
    test:assertEquals(validateProductUpdate({shortName: (), status: "PUBLISHED", scene: "radar"}), ());
    test:assertTrue(validateProductUpdate({name: " "}) is string, "blank name");
    test:assertTrue(validateProductUpdate({status: "draft"}) is string, "status is case sensitive");
}

@test:Config {}
function testValidateCodeOrder() {
    test:assertEquals(validateCodeOrder(["b", "a"], ["a", "b"]), ());
    test:assertTrue(validateCodeOrder(["a"], ["a", "b"]) is string, "missing");
    test:assertTrue(validateCodeOrder(["a", "a"], ["a", "b"]) is string, "duplicate");
    test:assertTrue(validateCodeOrder(["a", "c"], ["a", "b"]) is string, "unknown");
}

@test:Config {}
function testValidateBlockAcceptsEveryKnownBlock() {
    map<json>[] blocks = [
        {"type": "text", "paragraphs": ["a"], "bullets": ["b"]},
        {"type": "cards", "mode": "flip", "cards": [{"title": "t", "body": "b", "back": "x"}]},
        {"type": "tabs", "tabs": [{"label": "l", "paragraphs": ["p"]}]},
        {"type": "steps", "mode": "deck", "steps": [{"title": "t", "body": ""}]},
        {"type": "accordion", "items": [{"label": "l", "detail": "d"}]},
        {"type": "table", "columns": ["a", "b"], "rows": [["1", "2"], ["3"]]},
        {"type": "callout", "kind": "gap", "text": "no pricing"},
        {"type": "quiz", "passMark": 1, "questions": [{"q": "q", "options": ["x", "y"], "answer": 1, "why": "w"}]}
    ];
    foreach map<json> block in blocks {
        test:assertEquals(validateBlock(block), (), block.toJsonString());
    }
}

@test:Config {}
function testValidateBlockRefusesIncompleteBlocks() {
    map<json>[] blocks = [
        {"type": "html", "body": "<b>x</b>"},
        {"paragraphs": ["a"]},
        {"type": "text", "paragraphs": "a"},
        {"type": "cards", "mode": "grid", "cards": [{"title": "t", "body": "b"}]},
        {"type": "tabs", "tabs": []},
        {"type": "steps", "mode": "deck", "steps": [{"title": " ", "body": ""}]},
        {"type": "table", "columns": [], "rows": []},
        {"type": "table", "columns": ["a"], "rows": [[1]]},
        {"type": "callout", "kind": "warning", "text": "x"},
        {"type": "quiz", "passMark": 1, "questions": [{"q": "q", "options": ["x", "y"], "answer": 2, "why": "w"}]},
        {"type": "quiz", "passMark": 1, "questions": [{"q": "q", "options": ["x"], "answer": 0, "why": "w"}]},
        {"type": "text", "heading": {"x": 1}, "paragraphs": ["a"]},
        {"type": "text", "heading": null, "paragraphs": ["a"]},
        {"type": "cards", "mode": "filter", "cards": [{"title": "t", "body": "b", "tag": {"x": 1}}]},
        {"type": "cards", "mode": "flip", "cards": [{"title": "t", "body": "b", "stat": 3}]},
        {"type": "cards", "mode": "flip", "cards": [{"title": "t", "body": "b", "back": []}]},
        {"type": "tabs", "tabs": [{"label": "l", "paragraphs": ["p"], "bullets": "x"}]},
        {"type": "tabs", "tabs": [{"label": "l", "paragraphs": ["p"], "bullets": [{}]}]},
        {"type": "table", "columns": ["Price"], "rows": [["100", "per seat"]]},
        {"type": "quiz", "passMark": 2, "questions": [{"q": "q", "options": ["x", "y"], "answer": 0, "why": "w"}]}
    ];
    foreach map<json> block in blocks {
        test:assertTrue(validateBlock(block) is string, block.toJsonString());
    }
}

@test:Config {}
function testValidateSectionsChecksTitlesAndCount() {
    map<json> ok = {"type": "text", "paragraphs": ["a"]};
    test:assertEquals(validateSections([{title: "Intro", block: ok}]), ());
    test:assertTrue(validateSections([{title: " ", block: ok}]) is string, "blank title");
    test:assertEquals(validateSections([{id: 4, title: "A", block: ok}, {title: "B", block: ok}]), ());
    test:assertTrue(validateSections([{id: 4, title: "A", block: ok}, {id: 4, title: "B", block: ok}]) is string,
            "the same section twice");
    test:assertTrue(validateSections([{title: "x".padStart(101, "x"), block: ok}]) is string, "long title");
    SectionInput[] many = [];
    foreach int i in 0 ..< MAX_STAGE_SECTIONS + 1 {
        many.push({title: "s", block: ok});
    }
    test:assertTrue(validateSections(many) is string, "too many");
}

@test:Config {}
function testValidateStageCreateChecksKeyNumberAndTitle() {
    test:assertEquals(validateStageCreate({'key: "pricing", number: "8", title: "Pricing"}), ());
    test:assertTrue(validateStageCreate({'key: "order", number: "8", title: "Pricing"}) is string, "reserved key");
    test:assertTrue(validateStageCreate({'key: "Pricing", number: "8", title: "Pricing"}) is string, "key shape");
    test:assertTrue(validateStageCreate({'key: "pricing", number: "", title: "Pricing"}) is string, "number");
    test:assertTrue(validateStageCreate({'key: "pricing", number: "8", title: ""}) is string, "title");
}

@test:Config {}
function testValidateBlockAllowsShortTableRowsAndFullPassMark() {
    test:assertEquals(validateBlock({"type": "table", "columns": ["a", "b"], "rows": [["1"], ["1", "2"]]}), ());
    test:assertEquals(validateBlock({"type": "quiz", "passMark": 1, "questions": [{"q": "q", "options": ["x", "y"], "answer": 0, "why": "w"}]}), ());
}

@test:Config {}
function testValidateStageDetailsChecksKnownFields() {
    test:assertEquals(validateStageDetails({}), ());
    test:assertEquals(validateStageDetails({"questionsToAsk": ["q"], "valuePoints": [{"title": "t", "text": "x"}],
        "stories": [{"customer": "c", "contentId": null, "extra": 1}]}), ());
    map<json>[] bad = [
        {"questionsToAsk": null},
        {"valuePoints": null},
        {"stories": null},
        {"valuePoints": [{"title": "Speed", "text": {}}]},
        {"valuePoints": [{"title": 5}]},
        {"stories": [{"customer": "Acme", "outcome": 123}]},
        {"stories": [{"customer": "Acme", "industry": {}}]},
        {"stories": [{"customer": "Acme", "contentId": "x"}]}
    ];
    foreach map<json> details in bad {
        test:assertTrue(validateStageDetails(details) is string, details.toJsonString());
    }
}

@test:Config {}
function testValidateStageUpdateLimitsOwnerEmailLength() {
    test:assertEquals(validateStageUpdate({ownerEmail: "a@b.co"}), ());
    test:assertTrue(validateStageUpdate({ownerEmail: "x".padStart(95, "x") + "@b.com"}) is string, "over 100 characters");
}
