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

import { useEffect, useRef, useState } from "react";

import { GOOGLE_DOCS_DOMAIN, GOOGLE_DRIVE_DOMAIN } from "@config/constant";
import { CONTENT_SUBTYPE, FILETYPE } from "@utils/types";
import { GroupedSource, QuestionFormData, SmartSearchResult } from "@/types/types";

const SMART_SEARCH_SNIPPET_MAX_LENGTH = 220;

export const formatSmartSearchSnippet = (content: string): string => {
  const collapsed = content.replace(/\s+/g, " ").trim();
  if (collapsed.length <= SMART_SEARCH_SNIPPET_MAX_LENGTH) {
    return collapsed;
  }
  const truncated = collapsed.slice(0, SMART_SEARCH_SNIPPET_MAX_LENGTH);
  const lastSpace = truncated.lastIndexOf(" ");
  return `${truncated.slice(0, lastSpace > 0 ? lastSpace : SMART_SEARCH_SNIPPET_MAX_LENGTH)}…`;
};

export const groupSmartSearchSourcesByDocument = (sources: SmartSearchResult[]): GroupedSource[] => {
  const groups: GroupedSource[] = [];
  const groupsByKey = new Map<string, GroupedSource>();

  sources.forEach((source, originalIndex) => {
    const key = source.documentId || (source.driveLink ? `driveLink:${source.driveLink}` : `title:${source.title}`);
    let group = groupsByKey.get(key);
    if (!group) {
      group = {
        documentId: source.documentId,
        title: source.title,
        fileExtension: source.fileExtension,
        source: source.source,
        excerpts: [],
      };
      groupsByKey.set(key, group);
      groups.push(group);
    }
    group.excerpts.push({ source, originalIndex });
  });

  return groups;
};

export const getGoogleDocsDownloadUrl = (url: string): string => {
  const fileId = extractFileIdFromURL(url);
  if (!fileId) return url;

  const cleanFileId = fileId.split("/")[0];

  if (url.includes("drive.google.com/file")) {
    return `https://drive.google.com/uc?export=download&id=${cleanFileId}`;
  }
  if (url.includes("docs.google.com/document")) {
    return `https://docs.google.com/document/d/${cleanFileId}/export?format=pdf`;
  }
  if (url.includes("docs.google.com/spreadsheets")) {
    return `https://docs.google.com/spreadsheets/d/${cleanFileId}/export?format=xlsx`;
  }
  if (url.includes("docs.google.com/presentation")) {
    return `https://docs.google.com/presentation/d/${cleanFileId}/export?format=pdf`;
  }
  if (url.includes("drive.google.com")) {
    return `https://drive.google.com/uc?export=download&id=${cleanFileId}`;
  }
  return url;
};

export const extractFileIdFromURL = (link: string | undefined): string | null => {
  if (!link) {
    return null;
  }
  const regex =
    /(?:https?:\/\/)?(?:docs\.google\.com\/(?:document\/d\/|presentation\/d\/|forms\/d\/|spreadsheets\/d\/|file\/d\/|viewer\?srcid=\S*?docid=|viewerng\/viewer?url=|document\/u\/\d\/d\/)|drive\.google\.com\/file\/d\/|drive\.google\.com\/open\?id=|drive\.google\.com\/drive\/folders\/|drive\.google\.com\/drive\/u\/\d\/folders\/)([a-zA-Z0-9_-]+)/;
  const match = link.match(regex);
  if (match && match[1]) {
    return match[1];
  } else {
    return null;
  }
};

// A Google Docs or Drive link: the only kind a transcript link can be read from.
export const isGoogleDriveLink = (value: string): boolean => {
  try {
    const url = new URL(value.trim());
    return (
      url.protocol === "https:" &&
      (url.hostname === "docs.google.com" || url.hostname === GOOGLE_DRIVE_DOMAIN)
    );
  } catch {
    return false;
  }
};

export const isGoogleDriveFolderLink = (url: string): boolean => {
  return (
    url.includes(`${GOOGLE_DRIVE_DOMAIN}/drive/folders/`) ||
    (url.includes(`${GOOGLE_DRIVE_DOMAIN}/drive/u/`) && url.includes("/folders/"))
  );
};

export const extractVideoIdFromURL = (link: string): string | null => {
  const regex =
    /(?:https?:\/\/)?(?:www\.)?(?:youtube\.com\/(?:[^\\/\n\s]+\/\S+\/|(?:v|e(?:mbed)?)\/|\S*?[?&]v=)|youtu\.be\/)([a-zA-Z0-9_-]{11})/;
  const match = link.match(regex);
  if (match && match[1]) {
    return match[1];
  } else {
    return null;
  }
};

export const extractPlaylistIdFromURL = (link: string): string | null => {
  const regex = /[?&]list=([a-zA-Z0-9_-]+)/;
  const match = link.match(regex);
  if (match && match[1]) {
    return match[1];
  } else {
    return null;
  }
};

// A Google Drive file link as the address Drive allows in a frame: /view is the full Drive page, which it won't show there.
const toDriveFilePreviewUrl = (link: string): string | null => {
  let parsed: URL;
  try {
    parsed = new URL(link);
  } catch {
    return null;
  }
  if (parsed.protocol !== "https:" || parsed.hostname !== GOOGLE_DRIVE_DOMAIN) {
    return null;
  }
  const match = parsed.pathname.match(
    /^\/(?:a\/[^/]+\/)?file\/(?:u\/\d+\/)?d\/([a-zA-Z0-9_-]+)(?:\/|$)/,
  );
  // The older shapes: drive.google.com/open?id=<id> and drive.google.com/uc?id=<id>
  const queryId =
    parsed.pathname === "/open" || parsed.pathname === "/uc" ? parsed.searchParams.get("id") : null;
  const fileId = match?.[1] ?? (queryId && /^[a-zA-Z0-9_-]+$/.test(queryId) ? queryId : null);
  if (!fileId) {
    return null;
  }
  const preview = new URL(`https://${GOOGLE_DRIVE_DOMAIN}/file/d/${fileId}/preview`);
  // Older files shared by link need their key to open
  const resourceKey = parsed.searchParams.get("resourcekey");
  if (resourceKey) {
    preview.searchParams.set("resourcekey", resourceKey);
  }
  return preview.toString();
};

export const getEmbedUrl = (
  type: FILETYPE,
  link: string,
  contentSubtype?: CONTENT_SUBTYPE,
): string => {
  let updatedLink = link;
  const fileId = extractFileIdFromURL(link);

  if (type === FILETYPE.Slide) {
    updatedLink = `https://docs.google.com/presentation/d/${fileId}/embed`;
  } else if (type === FILETYPE.GSheet) {
    updatedLink = `https://docs.google.com/spreadsheets/d/${fileId}/htmlview`;
  } else if (type === FILETYPE.Youtube) {
    const playlistId = extractPlaylistIdFromURL(link);
    if (playlistId) {
      updatedLink = `https://www.youtube.com/embed/videoseries?list=${playlistId}`;
    } else {
      const videoId = extractVideoIdFromURL(link);
      updatedLink = `https://www.youtube.com/embed/${videoId}`;
    }
  } else if (type === FILETYPE.External_Link) {
    // Older links have no subtype saved, which the backend also reads as generic
    switch (contentSubtype || CONTENT_SUBTYPE.Generic) {
      case CONTENT_SUBTYPE.GDoc:
        if (fileId) {
          updatedLink = `https://docs.google.com/document/d/${fileId}/preview`;
        }
        break;
      case CONTENT_SUBTYPE.Pdf:
        if (fileId && (link.includes(GOOGLE_DRIVE_DOMAIN) || link.includes(GOOGLE_DOCS_DOMAIN))) {
          updatedLink = `https://drive.google.com/file/d/${fileId}/preview`;
        }
        break;
      case CONTENT_SUBTYPE.Video:
        if (fileId && (link.includes(GOOGLE_DRIVE_DOMAIN) || link.includes(GOOGLE_DOCS_DOMAIN))) {
          updatedLink = `https://drive.google.com/file/d/${fileId}/preview`;
        } else {
          updatedLink = link;
        }
        break;
      case CONTENT_SUBTYPE.Generic:
      default:
        updatedLink = toDriveFilePreviewUrl(link) ?? link;
        break;
    }
  }
  return updatedLink;
};

// Keep the old function for backward compatibility
export const extractFileId = (type: string, link: string) => {
  return getEmbedUrl(type as FILETYPE, link);
};

export function useInViewport<T extends HTMLElement>(options?: IntersectionObserverInit) {
  const ref = useRef<T | null>(null);
  const [isInViewport, setIsInViewport] = useState(false);

  useEffect(() => {
    if (!ref.current) return;

    const observer = new IntersectionObserver(
      ([entry]) => {
        setIsInViewport(entry.isIntersecting);
      },
      {
        threshold: 0.2,
        ...options,
      },
    );

    observer.observe(ref.current);

    return () => observer.disconnect();
  }, [options]);

  return { ref, isInViewport };
}

export const emptyQuestion = (): QuestionFormData => ({
  text: "",
  type: "mcq_single",
  answers: [
    { text: "", isCorrect: true },
    { text: "", isCorrect: false },
  ],
  refLinks: [],
});

export const parseDateAsUtc = (value: string | undefined): Date | null => {
  if (!value) return null;

  if (value.includes("Z") || value.includes("+") || /-\d{2}:\d{2}$/.test(value)) {
    const d = new Date(value);
    return Number.isNaN(d.getTime()) ? null : d;
  }
  
  let formatted = value.trim();
  if (formatted.includes(" ")) {
    formatted = formatted.replace(" ", "T");
  }
  if (!formatted.includes("Z") && !formatted.includes("+")) {
    formatted = formatted + "Z";
  }
  
  const d = new Date(formatted);
  return Number.isNaN(d.getTime()) ? null : d;
};

export const toDateValue = (value: string): string => {
  const date = parseDateAsUtc(value);
  if (!date || Number.isNaN(date.getTime())) {
    return "";
  }

return date.toISOString().split("T")[0];
};

export const calculateDueDateToSave = (formDueDate: string, createdAtStr?: string): string => {
  if (!formDueDate) return "";
  
  const createdAt = parseDateAsUtc(createdAtStr) || new Date();
  
  const parts = formDueDate.split("-");
  if (parts.length !== 3) return "";

  const [dueYear, dueMonth, dueDay] = parts.map(Number);
  if (
    Number.isNaN(dueYear) ||
    Number.isNaN(dueMonth) ||
    Number.isNaN(dueDay) ||
    !Number.isInteger(dueYear) ||
    !Number.isInteger(dueMonth) ||
    !Number.isInteger(dueDay)
  ) {
    return "";
  }

  if (dueYear < 1 || dueYear > 9999 || dueMonth < 1 || dueMonth > 12) {
    return "";
  }

  const maxDays = new Date(Date.UTC(dueYear, dueMonth, 0)).getUTCDate();
  if (dueDay < 1 || dueDay > maxDays) {
    return "";
  }

  const createdYear = createdAt.getUTCFullYear();
  const createdMonth = createdAt.getUTCMonth();
  const createdDay = createdAt.getUTCDate();
  
  const createdDateUTC = Date.UTC(createdYear, createdMonth, createdDay);
  const dueDateUTC = Date.UTC(dueYear, dueMonth - 1, dueDay);
  
  const diffTime = dueDateUTC - createdDateUTC;
  
  const targetDueDateUTC = new Date(createdAt.getTime() + diffTime);
  return targetDueDateUTC.toISOString();
};
