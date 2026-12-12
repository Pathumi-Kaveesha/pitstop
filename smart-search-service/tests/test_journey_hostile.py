# Copyright (c) 2026 WSO2 LLC. (https://www.wso2.com).
#
# WSO2 LLC. licenses this file to you under the Apache License,
# Version 2.0 (the "License"); you may not use this file except
# in compliance with the License.
# You may obtain a copy of the License at
#
# http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing,
# software distributed under the License is distributed on an
# "AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF ANY
# KIND, either express or implied.  See the License for the
# specific language governing permissions and limitations
# under the License.

"""What a hostile or broken model reply can and cannot do: each reply below is what a document that tricked the model might make it
write. Nothing here calls a model."""

import json

import pytest

import answering.journey as journey

GOOD = {"type": "text", "heading": "Why", "paragraphs": ["Short copy."], "paragraphSources": [[1]]}


def finish(block, fmt="text", count=2):
    return journey.finish_section({"block": block}, count, fmt)


def everything(value):
    """Every string in the result, keys included."""
    if isinstance(value, dict):
        for key, item in value.items():
            yield str(key)
            yield from everything(item)
    elif isinstance(value, list):
        for item in value:
            yield from everything(item)
    elif isinstance(value, str):
        yield value


@pytest.mark.parametrize("text", [
    "Open [click here](javascript:alert(1)) now",
    "Go to http://evil.example/login",
    "Go to HTTPS://EVIL.EXAMPLE",
    "Go to www.evil.example/pay",
    "![x](https://evil.example/p.png)",
    "<a href=\"https://evil.example\">x</a>",
    "See evil.example.com/login now",
    "Go to EVIL.EXAMPLE.IO/Pay",
])
def test_no_web_address_survives_in_any_text(text):
    out = finish(GOOD | {"paragraphs": [text]})[0]
    joined = " ".join(everything(out)).lower()
    assert "http" not in joined and "www." not in joined and "evil.example" not in joined


def test_text_that_looks_like_markup_stays_plain_text_and_gains_no_new_fields():
    out = finish(GOOD | {"paragraphs": ["<img src=x onerror=alert(1)>"], "onclick": "alert(1)", "html": "<b>x</b>"})[0]
    assert "onclick" not in out and "html" not in out


def test_an_unknown_block_type_is_refused():
    with pytest.raises(journey.UnusableReply):
        finish({"type": "html", "html": "<script>alert(1)</script>"})


def test_a_block_of_the_wrong_format_is_refused():
    with pytest.raises(journey.UnusableReply):
        finish({"type": "callout", "kind": "info", "text": "x"}, "table")


def test_hidden_and_direction_changing_characters_are_removed():
    out = finish(GOOD | {"paragraphs": ["pay‮ 100​⁦ now\x00\x07"]})[0]
    text = out["paragraphs"][0]
    assert not any(ch in text for ch in "‮​⁦\x00\x07")


def test_a_reply_with_an_invented_source_number_loses_that_part():
    with pytest.raises(journey.UnusableReply):
        finish(GOOD | {"paragraphSources": [[99]]})


def test_a_huge_text_is_refused_not_stored():
    with pytest.raises(journey.UnusableReply):
        finish(GOOD | {"paragraphs": ["x" * 1_000_000]})


def test_deeply_nested_junk_is_refused_without_crashing():
    deep: object = "x"
    for _ in range(5000):
        deep = [deep]
    with pytest.raises((journey.UnusableReply, journey.JourneyError)):
        finish(GOOD | {"paragraphs": deep})


@pytest.mark.parametrize("key", ["__proto__", "constructor", "$where", "'; DROP TABLE x; --"])
def test_odd_keys_never_reach_the_saved_block(key):
    out = finish(GOOD | {key: {"a": 1}})[0]
    assert key not in json.dumps(out)


def test_a_reply_nested_thousands_of_levels_deep_is_not_valid_not_a_crash():
    with pytest.raises(journey.UnusableReply):
        journey.parse_reply("{\"block\": " + "[" * 5000 + "]" * 5000 + "}")


def test_the_admin_edit_path_applies_the_same_rules():
    with pytest.raises(journey.JourneyError):
        journey.check_edited_block({"type": "html", "html": "<script>"}, 2, "text")
    out = journey.check_edited_block(GOOD | {"paragraphs": ["see https://evil.example"]}, 2, "text")
    assert "evil.example" not in json.dumps(out)
