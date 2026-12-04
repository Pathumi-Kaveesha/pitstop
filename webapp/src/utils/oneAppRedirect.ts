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

// Not sent to the One App, because it has no equivalent: /quiz-admin and the /vertical/... pages.

export interface OneAppRedirectInput {
  oneAppUrl: string;
  /** Guards against redirecting to the same site in a loop. */
  currentOrigin: string;
  pathname: string;
  search: string;
  isPage: boolean;
}

const FIXED: Record<string, string> = {
  "/": "/sales/flight-deck",
  "/my-board": "/sales/flight-deck/board",
  "/search": "/sales/flight-deck/library",
  "/smart-search": "/sales/flight-deck/search",
  "/smart-search-poc": "/sales/flight-deck/search",
  "/smart-search-unindexed": "/sales/admin-panel/smart-search-index",
  "/smart-search-backfill": "/sales/admin-panel/smart-search-index",
  "/analytics-dashboard": "/sales/admin-panel/insights",
  "/report": "/sales/admin-panel/flight-deck-editor",
};

const STAYS = ["/quiz-admin"];

const isId = (v: string | null): v is string => v !== null && /^[0-9]{1,9}$/.test(v.trim()) && Number(v) > 0;

function baseOf(oneAppUrl: string, currentOrigin: string): string | null {
  const text = oneAppUrl.trim();
  if (text === "") return null;
  try {
    const url = new URL(text);
    if (url.protocol !== "https:" && url.protocol !== "http:") return null;
    if (url.origin === currentOrigin) return null;
    return `${url.origin}${url.pathname.replace(/\/+$/, "")}`;
  } catch {
    return null;
  }
}

const isPagePath = (p: string) => p.length > 1 && p.length <= 300 && p.startsWith("/") && !p.startsWith("//") && !/[\\\s?#]/.test(p);

export function oneAppAddressFor(input: OneAppRedirectInput): string | null {
  const base = baseOf(input.oneAppUrl, input.currentOrigin);
  if (base === null) return null;
  const path = input.pathname.length > 1 ? input.pathname.replace(/\/+$/, "") : input.pathname;
  const lower = path.toLowerCase();

  if (STAYS.includes(lower) || lower.startsWith("/vertical/")) return null;

  const fixed = FIXED[lower];
  if (fixed) {
    if (fixed === "/sales/flight-deck/search") {
      const q = new URLSearchParams(input.search).get("q")?.trim();
      return q ? `${base}${fixed}?q=${encodeURIComponent(q.slice(0, 300))}` : `${base}${fixed}`;
    }
    return `${base}${fixed}`;
  }

  if (!input.isPage || !isPagePath(path)) return null;
  const params = new URLSearchParams(input.search);
  const out = new URLSearchParams({ path });
  const contentId = params.get("contentId");
  if (isId(contentId)) {
    out.set("contentId", contentId.trim());
    const sectionId = params.get("sectionId");
    if (isId(sectionId)) out.set("sectionId", sectionId.trim());
  }
  return `${base}/sales/flight-deck/library/page?${out.toString()}`;
}

/** True only while Pitstop is still on home on its way to the page saved before sign-in; any other page ends the wait. */
export function isPassingThrough(saved: string | null, pathname: string): boolean {
  if (!saved) return false;
  const wanted = saved.split(/[?#]/)[0] || "/";
  const normal = (p: string) => (p.length > 1 ? p.replace(/\/+$/, "") : p);
  return normal(pathname) === "/" && normal(wanted) !== "/";
}
