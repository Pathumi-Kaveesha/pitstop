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

"""The model API key goes out in the configured header, X-Api-Key by default, and in no other."""

import httpx

from answering import llm_client


def test_key_is_sent_as_x_api_key_when_that_is_the_header(monkeypatch):
    seen = {}

    def handler(request: httpx.Request) -> httpx.Response:
        seen.update(request.headers)
        return httpx.Response(200, json={
            "id": "msg_1", "type": "message", "role": "assistant", "model": "m",
            "content": [{"type": "text", "text": "hi"}], "stop_reason": "end_turn",
            "usage": {"input_tokens": 1, "output_tokens": 1},
        })

    monkeypatch.setattr(llm_client, "ANTHROPIC_API_KEY", "secret-key")
    monkeypatch.setattr(llm_client, "ANTHROPIC_API_KEY_HEADER", "X-Api-Key")
    real = llm_client._Client
    monkeypatch.setattr(
        llm_client, "_Client", lambda **kw: real(**kw, http_client=httpx.Client(transport=httpx.MockTransport(handler)))
    )
    client = llm_client.build_client(10.0)
    client.messages.create(model="m", max_tokens=5, messages=[{"role": "user", "content": "x"}])

    assert seen["x-api-key"] == "secret-key"
    assert "api-key" not in seen
    assert "authorization" not in seen


def test_header_name_can_be_api_key(monkeypatch):
    seen = {}

    def handler(request: httpx.Request) -> httpx.Response:
        seen.update(request.headers)
        return httpx.Response(200, json={
            "id": "msg_1", "type": "message", "role": "assistant", "model": "m",
            "content": [{"type": "text", "text": "hi"}], "stop_reason": "end_turn",
            "usage": {"input_tokens": 1, "output_tokens": 1},
        })

    monkeypatch.setattr(llm_client, "ANTHROPIC_API_KEY", "secret-key")
    monkeypatch.setattr(llm_client, "ANTHROPIC_API_KEY_HEADER", "API-Key")
    real = llm_client._Client
    monkeypatch.setattr(
        llm_client, "_Client", lambda **kw: real(**kw, http_client=httpx.Client(transport=httpx.MockTransport(handler)))
    )
    llm_client.build_client(10.0).messages.create(
        model="m", max_tokens=5, messages=[{"role": "user", "content": "x"}]
    )

    assert seen["api-key"] == "secret-key"
    assert "x-api-key" not in seen


def test_header_name_is_configurable(monkeypatch):
    seen = {}

    def handler(request: httpx.Request) -> httpx.Response:
        seen.update(request.headers)
        return httpx.Response(200, json={
            "id": "msg_1", "type": "message", "role": "assistant", "model": "m",
            "content": [{"type": "text", "text": "hi"}], "stop_reason": "end_turn",
            "usage": {"input_tokens": 1, "output_tokens": 1},
        })

    monkeypatch.setattr(llm_client, "ANTHROPIC_API_KEY", "secret-key")
    monkeypatch.setattr(llm_client, "ANTHROPIC_API_KEY_HEADER", "X-Custom-Key")
    real = llm_client._Client
    monkeypatch.setattr(
        llm_client, "_Client", lambda **kw: real(**kw, http_client=httpx.Client(transport=httpx.MockTransport(handler)))
    )
    llm_client.build_client(10.0).messages.create(
        model="m", max_tokens=5, messages=[{"role": "user", "content": "x"}]
    )

    assert seen["x-custom-key"] == "secret-key"
    assert "api-key" not in seen
