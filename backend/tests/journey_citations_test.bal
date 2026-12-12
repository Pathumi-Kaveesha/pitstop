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

// A draft written from contents 10, 20 and 30 (its citations 1, 2 and 3) when the contents are now linked as 30, 10 and 99: content 30 is
// citation 1, content 10 is citation 2, and content 20 is no longer linked.
final string[] WRITTEN = ["10", "20", "30"];
final int[] LINKED_NOW = [30, 10, 99];

@test:Config {}
function citationsOfATextBlockAreRenumbered() {
    json block = {"type": "text", "paragraphs": ["a", "b"], "paragraphSources": [[1], [2, 3]], "bullets": ["c"], "bulletSources": [[3]], "sources": [1, 2, 3]};
    json expected = {"type": "text", "paragraphs": ["a", "b"], "paragraphSources": [[2], [1]], "bullets": ["c"], "bulletSources": [[1]], "sources": [1, 2]};
    test:assertEquals(renumberCitations(block, WRITTEN, LINKED_NOW), expected);
}

@test:Config {}
function citationsOfCardsStepsAndCalloutsAreRenumbered() {
    json cards = {"type": "cards", "mode": "static", "items": [{"title": "T", "body": "b", "sources": [1]}, {"title": "U", "body": "b", "sources": [2]}]};
    json cardsExpected = {"type": "cards", "mode": "static", "items": [{"title": "T", "body": "b", "sources": [2]}, {"title": "U", "body": "b", "sources": []}]};
    test:assertEquals(renumberCitations(cards, WRITTEN, LINKED_NOW), cardsExpected);
    json callout = {"type": "callout", "kind": "info", "text": "t", "sources": [3, 1]};
    json calloutExpected = {"type": "callout", "kind": "info", "text": "t", "sources": [1, 2]};
    test:assertEquals(renumberCitations(callout, WRITTEN, LINKED_NOW), calloutExpected);
}

@test:Config {}
function citationsOfATableAndAQuizAreRenumbered() {
    json tableBlock = {"type": "table", "columns": ["a", "b"], "rows": [["x", "y"], ["z", "w"]], "rowSources": [[1], [2]], "sources": [1, 2]};
    json tableExpected = {"type": "table", "columns": ["a", "b"], "rows": [["x", "y"], ["z", "w"]], "rowSources": [[2], []], "sources": [2]};
    test:assertEquals(renumberCitations(tableBlock, WRITTEN, LINKED_NOW), tableExpected);
    json quiz = {"type": "quiz", "passMark": 1, "questions": [{"q": "q", "options": ["1", "2"], "answer": 0, "why": "w", "sources": [3]}], "sources": [3]};
    json quizExpected = {"type": "quiz", "passMark": 1, "questions": [{"q": "q", "options": ["1", "2"], "answer": 0, "why": "w", "sources": [1]}], "sources": [1]};
    test:assertEquals(renumberCitations(quiz, WRITTEN, LINKED_NOW), quizExpected);
}

@test:Config {}
function citationsStayWhenTheOrderIsTheSame() {
    json block = {"type": "text", "paragraphs": ["a"], "paragraphSources": [[1, 3]], "sources": [1, 3]};
    test:assertEquals(renumberCitations(block, WRITTEN, [10, 20, 30]), block);
}

@test:Config {}
function aNumberThatIsNotACitationOfTheDraftIsDroppedAndTextIsNotTouched() {
    // 9 is outside the three contents the draft was written from, and the strings that look like numbers are text, not citations.
    json block = {"type": "text", "paragraphs": ["1", "2"], "paragraphSources": [[9, 1], [0, -1]], "sources": [9, 1]};
    json expected = {"type": "text", "paragraphs": ["1", "2"], "paragraphSources": [[2], []], "sources": [2]};
    test:assertEquals(renumberCitations(block, WRITTEN, LINKED_NOW), expected);
}

@test:Config {}
function aNumberIsOnlyKeptOnceAndInOrder() {
    json block = {"type": "callout", "kind": "info", "text": "t", "sources": [3, 3, 1, 1]};
    json expected = {"type": "callout", "kind": "info", "text": "t", "sources": [1, 2]};
    test:assertEquals(renumberCitations(block, WRITTEN, LINKED_NOW), expected);
}
