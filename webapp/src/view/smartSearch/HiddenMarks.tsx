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

import VisibilityOffRoundedIcon from "@mui/icons-material/VisibilityOffRounded";
import Chip from "@mui/material/Chip";
import Tooltip from "@mui/material/Tooltip";

interface HiddenMarksProps {
  contentHidden?: boolean;
  pageHidden?: boolean;
  height?: number;
}

// Tells admins that sellers cannot see this content: it is switched off itself, or the page it is on (or a page above) is hidden
export default function HiddenMarks({ contentHidden, pageHidden, height = 21 }: HiddenMarksProps) {
  const chip = (label: string, hint: string) => (
    <Tooltip title={hint}>
      <Chip
        icon={<VisibilityOffRoundedIcon sx={{ fontSize: "0.85rem !important" }} />}
        label={label}
        size="small"
        color="warning"
        variant="outlined"
        sx={{ height, fontSize: "0.72rem", flexShrink: 0 }}
      />
    </Tooltip>
  );
  return (
    <>
      {contentHidden && chip("Hidden", "This content is hidden, so sellers do not see it")}
      {pageHidden &&
        chip(
          "Page hidden",
          "The page this content is on (or a page above it) is hidden, so sellers do not see it",
        )}
    </>
  );
}
