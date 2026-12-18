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

"""Builds the client for the model API. The key goes in the header named by ANTHROPIC_API_KEY_HEADER (X-Api-Key by
default, as the SDK sends it), not the SDK's X-Api-Key."""

import anthropic

from config import ANTHROPIC_API_KEY, ANTHROPIC_API_KEY_HEADER, ANTHROPIC_BASE_URL


class _Client(anthropic.Anthropic):
    @property
    def auth_headers(self) -> dict[str, str]:
        # The SDK would otherwise add X-Api-Key from the ANTHROPIC_API_KEY environment variable.
        return {}

    def _validate_headers(self, headers, custom_headers) -> None:
        # The SDK insists on its own X-Api-Key or Authorization header, which this client deliberately does not send.
        return None


def build_client(timeout: anthropic.Timeout | float) -> anthropic.Anthropic:
    """A client that sends the key in the configured header and no X-Api-Key. Retries are off, the callers retry."""
    return _Client(
        base_url=ANTHROPIC_BASE_URL,
        default_headers={ANTHROPIC_API_KEY_HEADER: ANTHROPIC_API_KEY},
        timeout=timeout,
        max_retries=0,
    )
