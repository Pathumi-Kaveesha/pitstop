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

import CategoryIcon from "@mui/icons-material/Category";
import CloseIcon from "@mui/icons-material/Close";
import DeleteIcon from "@mui/icons-material/Delete";
import DescriptionIcon from "@mui/icons-material/Description";
import ImageIcon from "@mui/icons-material/Image";
import LabelIcon from "@mui/icons-material/Label";
import LinkIcon from "@mui/icons-material/Link";
import SubtitlesIcon from "@mui/icons-material/Subtitles";
import TitleIcon from "@mui/icons-material/Title";
import {
  Autocomplete,
  Box,
  Button,
  Checkbox,
  Dialog,
  DialogActions,
  DialogContent,
  DialogTitle,
  FormControl,
  FormControlLabel,
  FormHelperText,
  IconButton,
  MenuItem,
  Select,
  Stack,
  TextField,
  Typography,
  createFilterOptions,
  useTheme,
} from "@mui/material";
import { useFormik } from "formik";

import React, { useEffect, useRef, useState } from "react";

import RichTextEditor from "@components/common/RichTextEditor";
import {
  createNewContent,
  createTag,
  deleteTag,
  getAllTags,
  updateContent,
} from "@slices/pageSlice/page";
import { RootState, useAppDispatch, useAppSelector } from "@slices/store";
import { AppConfig } from "@config/config";
import { IS_SMART_SEARCH_ENABLED } from "@config/constant";
import { ApiService } from "@utils/apiService";
import { CONTENT_SUBTYPE, FILETYPE } from "@utils/types";

import {
  ContentDialogBoxProps,
  CustomStylingInfo,
  TagResponse,
  validationContentSchema,
} from "../../types/types";

// Content that Smart Search indexes via a separate stand-in document instead of its own link
const needsTranscript = (contentType: string, contentSubtype?: string): boolean =>
  IS_SMART_SEARCH_ENABLED &&
  ((contentType === FILETYPE.External_Link && contentSubtype === CONTENT_SUBTYPE.Video) ||
    contentType === FILETYPE.Lms ||
    contentType === FILETYPE.Salesforce);

// A web page Smart Search reads directly. A transcript link is optional there, for a site it can't open (a private or
// internal one).
const allowsOptionalTranscript = (contentType: string, contentSubtype?: string): boolean =>
  IS_SMART_SEARCH_ENABLED &&
  contentType === FILETYPE.External_Link &&
  contentSubtype === CONTENT_SUBTYPE.Generic;

// Whether the form has a transcript field at all: required for some material, optional for a web page.
const hasTranscriptField = (contentType: string, contentSubtype?: string): boolean =>
  needsTranscript(contentType, contentSubtype) ||
  allowsOptionalTranscript(contentType, contentSubtype);

const WEB_PAGE_TRANSCRIPT_FIELD = {
  label: "Transcript Link (Google Doc, optional)",
  helperText:
    "Only if Smart Search can't read this web page, such as a private or internal site. A Google Doc with the page's text - used only for search, never shown to users.",
};

// The same stored link means something different to fill in, depending on content type.
const transcriptFieldInfo = (contentType: string) =>
  contentType === FILETYPE.External_Link
    ? {
        label: "Video Transcript (Google Doc)",
        helperText: "Used only so Smart Search can find this video - never shown to users.",
      }
    : {
        label: "Material Info Link (Google Doc)",
        helperText:
          "A short description of this material, since Smart Search can't read it directly - used only for search, never shown to users.",
      };

const ContentDialogBox = ({
  isOpen,
  handleClose,
  sectionId,
  initialValues,
  type,
}: ContentDialogBoxProps) => {
  const dispatch = useAppDispatch();
  const theme = useTheme();
  // Whether the saved transcript link has been read into the form, so one that failed to load is never replaced by nothing
  const [transcriptLoaded, setTranscriptLoaded] = useState(false);
  const [transcriptFailed, setTranscriptFailed] = useState(false);
  // Whether the admin typed in the transcript box while the saved one was still loading
  const transcriptEdited = useRef(false);
  const tagInfo = useAppSelector((state: RootState) =>
    state.page.tagData.map((tag: TagResponse) => tag.tagName),
  );

  const [noteDefaultStyleConfigs, setNoteDefaultStyleConfigs] = useState<
    CustomStylingInfo | undefined
  >(initialValues?.customContentTheme?.note);
  const [isDropdownOpen, setIsDropdownOpen] = useState(false);
  const autocompleteRef = useRef<HTMLInputElement>(null);
  const dialogContentRef = useRef<HTMLDivElement>(null);

  useEffect(() => {
    if (isOpen) {
      dispatch(getAllTags());
    }
  }, [isOpen, dispatch]);

  const filter = createFilterOptions<string>();

  const dialogBoxTitle = () => {
    if (type === "add") {
      return "Add New Content";
    } else {
      return "Update Content";
    }
  };

  const dialogSubtitle = () => {
    if (type === "add") {
      return "Create new content for your section";
    } else {
      return "Update content details and settings";
    }
  };

  // What to send as the transcript link: always for the material that needs one. For a web page only when there is one to
  // send, and on an edit only once the saved one has been loaded (or something was typed).
  const transcriptToSend = (
    values: typeof formik.values,
    saving: "add" | "update",
  ): string | undefined => {
    if (needsTranscript(values.contentType, values.contentSubtype)) {
      return values.transcriptLink;
    }
    if (!allowsOptionalTranscript(values.contentType, values.contentSubtype)) {
      return undefined;
    }
    const given = values.transcriptLink.trim();
    if (saving === "add") {
      return given === "" ? undefined : given;
    }
    return transcriptLoaded || given !== "" ? given : undefined;
  };

  // Choosing another kind. A transcript typed for a video, course or record is dropped when the item becomes a web page: it described something else.
  const changeKind = (contentType: string, contentSubtype?: string) => {
    const droppingTranscript =
      needsTranscript(formik.values.contentType, formik.values.contentSubtype) &&
      !needsTranscript(contentType, contentSubtype);
    formik.setFieldValue("contentType", contentType);
    formik.setFieldValue("contentSubtype", contentSubtype);
    if (droppingTranscript) {
      formik.setFieldValue("transcriptLink", "");
    }
  };

  const handleAddContent = (values: typeof formik.values, tagsString: string) => {
    const newLink = {
      contentLink: values.contentLink,
      transcriptLink: transcriptToSend(values, "add"),
      contentType: values.contentType,
      contentSubtype:
        values.contentType === FILETYPE.External_Link ? values.contentSubtype : undefined,
      description: values.description,
      thumbnail: values.thumbnail,
      note: values.note,
      sectionId: sectionId ? sectionId : 0,
      customContentTheme: {
        note: noteDefaultStyleConfigs,
      },
      tags: tagsString,
      isReused: values.isReused,
    };
    dispatch(
      createNewContent({
        content: newLink,
        routePath: window.location.pathname,
      }),
    );
  };

  const handleUpdateContent = (values: typeof formik.values, tagsString: string) => {
    const updatedContent = {
      contentLink: values.contentLink,
      transcriptLink: transcriptToSend(values, "update"),
      contentType: values.contentType,
      contentSubtype:
        values.contentType === FILETYPE.External_Link ? values.contentSubtype : undefined,
      description: values.description,
      thumbnail: values.thumbnail,
      note: values.note,
      customContentTheme: {
        note: noteDefaultStyleConfigs,
      },
      verifyContent: values.verifyContent,
      tags: tagsString,
      isReused: values.isReused,
    };
    dispatch(
      updateContent({
        content: updatedContent,
        contentId: values.contentId,
        routePath: window.location.pathname,
      }),
    );
  };

  const formik = useFormik({
    initialValues: {
      contentId: initialValues?.contentId ?? 0,
      sectionId: initialValues?.sectionId ?? 0,
      contentLink: initialValues?.contentLink ?? "",
      transcriptLink: "",
      contentType: initialValues?.contentType ?? "",
      contentSubtype: initialValues?.contentSubtype || CONTENT_SUBTYPE.Generic,
      description: initialValues?.description ?? "",
      thumbnail: initialValues?.thumbnail ?? "",
      note: initialValues?.note ?? "",
      verifyContent: initialValues?.verifyContent ?? false,
      tags: initialValues?.tags ?? [],
      isReused: Boolean(initialValues?.isReused),
    },
    validationSchema: validationContentSchema,
    enableReinitialize: true,
    onSubmit: (values) => {
      const tagsString = values.tags.join(",");

      if (type === "add") {
        handleAddContent(values, tagsString);
      } else if (type === "update") {
        handleUpdateContent(values, tagsString);
      }

      handleClose();
      formik.resetForm();
    },
  });

  // A web page that has a transcript can't have its link changed while that transcript is unknown: the box looks empty, so nothing would
  // be said about it, and the server asks for it to be updated or removed. Typing a transcript link settles it.
  const transcriptUnknown =
    type === "update" &&
    allowsOptionalTranscript(formik.values.contentType, formik.values.contentSubtype) &&
    !needsTranscript(initialValues?.contentType ?? "", initialValues?.contentSubtype) &&
    !transcriptLoaded &&
    formik.values.transcriptLink.trim() === "" &&
    formik.values.contentLink.trim() !== (initialValues?.contentLink ?? "").trim();

  // The transcript link is admin-only, so it's fetched separately, only when it's actually needed
  const contentId = initialValues?.contentId;
  const showsTranscript = hasTranscriptField(
    formik.values.contentType,
    formik.values.contentSubtype,
  );
  const transcriptField = allowsOptionalTranscript(
    formik.values.contentType,
    formik.values.contentSubtype,
  )
    ? WEB_PAGE_TRANSCRIPT_FIELD
    : transcriptFieldInfo(formik.values.contentType);
  useEffect(() => {
    if (!isOpen || type !== "update" || !showsTranscript || !contentId) {
      return;
    }
    setTranscriptLoaded(false);
    setTranscriptFailed(false);
    transcriptEdited.current = false;
    // An answer that arrives after the form moved on (another kind chosen, or the dialog closed) is not used
    let current = true;
    ApiService.getInstance()
      .get<{ transcriptLink: string }>(AppConfig.serviceUrls.getTranscriptLink(contentId))
      .then((response) => {
        if (!current) {
          return;
        }
        // What the admin typed meanwhile is kept; the saved one is not put over it
        if (transcriptEdited.current) {
          setTranscriptLoaded(true);
          return;
        }
        // A transcript that belonged to a video, course or record is not carried over to a web page: it described something else
        const carriedOver =
          needsTranscript(initialValues?.contentType ?? "", initialValues?.contentSubtype) &&
          !needsTranscript(formik.values.contentType, formik.values.contentSubtype);
        formik.setFieldValue(
          "transcriptLink",
          carriedOver ? "" : (response.data?.transcriptLink ?? ""),
        );
        setTranscriptLoaded(true);
      })
      .catch(() => {
        // Left blank - the admin can still type it in
        if (current) {
          setTranscriptFailed(true);
        }
      });
    return () => {
      current = false;
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [
    isOpen,
    type,
    showsTranscript,
    contentId,
    formik.values.contentType,
    formik.values.contentSubtype,
  ]);

  const handleDeleteTag = async (tagName: string) => {
    try {
      await dispatch(deleteTag({ tagName })).unwrap();
      await dispatch(getAllTags()).unwrap();
      const updatedTags = formik.values.tags.filter((tag) => tag !== tagName);
      formik.setFieldValue("tags", updatedTags);
    } catch (error) {
      console.error("Failed to delete tag:", error);
    }
  };

  const handleDialogClose = () => {
    handleClose();
  };

  useEffect(() => {
    if (isOpen && initialValues?.note) {
      setNoteDefaultStyleConfigs((prevConfigs) => {
        if (prevConfigs?.htmlContent) {
          return prevConfigs;
        }
        return {
          ...(prevConfigs || {}),
          richText: true,
          htmlContent: initialValues.note,
        };
      });
    }
  }, [isOpen, initialValues?.note]);

  return (
    <Dialog open={isOpen} onClose={handleDialogClose} maxWidth="sm" fullWidth>
      <DialogTitle
        sx={{
          background: `linear-gradient(135deg, ${theme.palette.primary.main} 0%, ${theme.palette.primary.light} 100%)`,
          color: theme.palette.common.white,
          py: 2.5,
          pb: 3,
          position: "relative",
        }}
      >
        <Typography variant="h4" fontWeight="bold" gutterBottom sx={{ mb: 0.5 }}>
          {dialogBoxTitle()}
        </Typography>
        <Typography variant="body2" sx={{ opacity: 0.95 }}>
          {dialogSubtitle()}
        </Typography>
        <IconButton
          aria-label="close"
          onClick={handleDialogClose}
          sx={{
            position: "absolute",
            right: 16,
            top: 16,
            color: theme.palette.common.white,
          }}
        >
          <CloseIcon />
        </IconButton>
      </DialogTitle>

      <DialogContent sx={{ pt: 4, pb: 2 }} ref={dialogContentRef}>
        <Stack spacing={3}>
          {/* Page Title */}
          <Box>
            <Box sx={{ display: "flex", alignItems: "center", mb: 1.5 }}>
              <TitleIcon
                sx={{
                  color: theme.palette.primary.main,
                  mr: 1,
                  fontSize: 22,
                  mt: 2,
                }}
              />
              <Typography variant="body1" fontWeight="700" mt={2}>
                Component Title
              </Typography>
            </Box>
            <TextField
              fullWidth
              name="description"
              placeholder="Enter page title"
              value={formik.values.description}
              onChange={formik.handleChange}
              onBlur={formik.handleBlur}
              error={formik.touched.description && Boolean(formik.errors.description)}
              helperText={formik.touched.description && formik.errors.description}
            />
          </Box>

          {/* Component Type */}
          <Box>
            <Box sx={{ display: "flex", alignItems: "center", mb: 1.5 }}>
              <CategoryIcon sx={{ color: theme.palette.primary.main, mr: 1, fontSize: 22 }} />
              <Typography
                variant="body1"
                fontWeight="700"
                sx={{ color: theme.palette.text.primary }}
              >
                Component Type
              </Typography>
            </Box>
            <FormControl fullWidth>
              <Select
                fullWidth
                value={formik.values.contentType}
                onBlur={formik.handleBlur}
                onChange={(event) => changeKind(event.target.value, formik.values.contentSubtype)}
                error={formik.touched.contentType && Boolean(formik.errors.contentType)}
                displayEmpty
              >
                <MenuItem value="" disabled>
                  Select component type
                </MenuItem>
                {Object.values(FILETYPE).map((type) => (
                  <MenuItem key={type} value={type}>
                    {type}
                  </MenuItem>
                ))}
              </Select>
              {formik.touched.contentType && formik.errors.contentType && (
                <FormHelperText error>{formik.errors.contentType}</FormHelperText>
              )}
            </FormControl>

            {formik.values.contentType === FILETYPE.External_Link && (
              <FormControl fullWidth sx={{ mt: 2 }}>
                <Typography
                  variant="body2"
                  fontWeight="600"
                  sx={{ mb: 1, color: theme.palette.text.primary }}
                >
                  External Link Type
                </Typography>
                <Select
                  value={formik.values.contentSubtype || CONTENT_SUBTYPE.Generic}
                  onChange={(e) => changeKind(formik.values.contentType, e.target.value)}
                  displayEmpty
                >
                  <MenuItem value={CONTENT_SUBTYPE.Generic}>Generic link</MenuItem>
                  <MenuItem value={CONTENT_SUBTYPE.GDoc}>Google Doc</MenuItem>
                  <MenuItem value={CONTENT_SUBTYPE.Pdf}>PDF</MenuItem>
                  <MenuItem value={CONTENT_SUBTYPE.Video}>Video / MP4</MenuItem>
                </Select>
              </FormControl>
            )}
          </Box>

          {/* Component Link */}
          <Box>
            <Box sx={{ display: "flex", alignItems: "center", mb: 1.5 }}>
              <LinkIcon sx={{ color: theme.palette.primary.main, mr: 1, fontSize: 22 }} />
              <Typography
                variant="body1"
                fontWeight="700"
                sx={{ color: theme.palette.text.primary }}
              >
                Component Link
              </Typography>
            </Box>
            <TextField
              fullWidth
              name="contentLink"
              placeholder="https://example.com/component"
              value={formik.values.contentLink}
              onChange={formik.handleChange}
              onBlur={formik.handleBlur}
              error={formik.touched.contentLink && Boolean(formik.errors.contentLink)}
              helperText={formik.touched.contentLink && formik.errors.contentLink}
            />
          </Box>

          {/* Transcript link, or a material info link (optional for a web page) - used only for Smart Search indexing, never shown to users */}
          {showsTranscript && (
            <Box>
              <Box sx={{ display: "flex", alignItems: "center", mb: 1.5 }}>
                <SubtitlesIcon sx={{ color: theme.palette.primary.main, mr: 1, fontSize: 22 }} />
                <Typography
                  variant="body1"
                  fontWeight="700"
                  sx={{ color: theme.palette.text.primary }}
                >
                  {transcriptField.label}
                </Typography>
              </Box>
              <Typography variant="body2" color="text.secondary" sx={{ mb: 1.5 }}>
                {transcriptField.helperText}
              </Typography>
              <TextField
                fullWidth
                name="transcriptLink"
                placeholder="https://docs.google.com/document/d/..."
                value={formik.values.transcriptLink}
                onChange={(e) => {
                  transcriptEdited.current = true;
                  formik.handleChange(e);
                }}
                onBlur={formik.handleBlur}
                error={formik.touched.transcriptLink && Boolean(formik.errors.transcriptLink)}
                helperText={formik.touched.transcriptLink && formik.errors.transcriptLink}
              />
              {transcriptUnknown && (
                <FormHelperText error={transcriptFailed} sx={{ mt: 1 }}>
                  {transcriptFailed
                    ? "Couldn't load the current transcript link, so the link can't be changed yet. Close this and try again, or type a transcript link here."
                    : "Loading the current transcript link..."}
                </FormHelperText>
              )}
            </Box>
          )}

          {/* Document Thumbnail Link */}
          <Box>
            <Box sx={{ display: "flex", alignItems: "center", mb: 1.5 }}>
              <ImageIcon sx={{ color: theme.palette.primary.main, mr: 1, fontSize: 22 }} />
              <Typography
                variant="body1"
                fontWeight="700"
                sx={{ color: theme.palette.text.primary }}
              >
                Document Thumbnail Link (Optional)
              </Typography>
            </Box>
            <TextField
              fullWidth
              name="thumbnail"
              placeholder="https://example.com/thumbnail.jpg"
              value={formik.values.thumbnail}
              onChange={formik.handleChange}
              onBlur={formik.handleBlur}
              error={formik.touched.thumbnail && Boolean(formik.errors.thumbnail)}
              helperText={formik.touched.thumbnail && formik.errors.thumbnail}
            />
          </Box>

          {/* Additional Notes */}
          <Box>
            <Box sx={{ display: "flex", alignItems: "center", mb: 1.5 }}>
              <DescriptionIcon sx={{ color: theme.palette.primary.main, mr: 1, fontSize: 22 }} />
              <Typography
                variant="body1"
                fontWeight="700"
                sx={{ color: theme.palette.text.primary }}
              >
                Additional Notes
              </Typography>
            </Box>

            <Box sx={{ position: "relative" }}>
              <RichTextEditor
                value={noteDefaultStyleConfigs?.htmlContent || formik.values.note}
                onChange={(html) => {
                  setNoteDefaultStyleConfigs({
                    ...noteDefaultStyleConfigs,
                    richText: true,
                    htmlContent: html,
                  });
                  const tempDiv = document.createElement("div");
                  tempDiv.innerHTML = html;
                  formik.setFieldValue("note", tempDiv.textContent || tempDiv.innerText || "");
                }}
                placeholder="Add notes (select text to format)"
                height="180px"
              />
              {formik.touched.note && formik.errors.note && (
                <FormHelperText error sx={{ mt: 1 }}>
                  {formik.errors.note}
                </FormHelperText>
              )}
            </Box>
          </Box>

          {/* Tags */}
          <Box>
            <Box sx={{ display: "flex", alignItems: "center", mb: 1.5 }}>
              <LabelIcon sx={{ color: theme.palette.primary.main, mr: 1, fontSize: 22 }} />
              <Typography
                variant="body1"
                fontWeight="700"
                sx={{ color: theme.palette.text.primary }}
              >
                Tags
              </Typography>
            </Box>
            <Autocomplete
              multiple
              freeSolo
              options={tagInfo}
              open={isDropdownOpen}
              onOpen={() => setIsDropdownOpen(true)}
              onClose={() => setIsDropdownOpen(false)}
              filterOptions={(options, params) => {
                const filtered = filter(options, params);
                const { inputValue } = params;
                if (inputValue.trim() !== "" && !options.includes(inputValue)) {
                  filtered.push(`Add "${inputValue}"`);
                }
                return filtered;
              }}
            value={formik.values.tags}
            onChange={async (_event, newValue) => {
              const finalValue = new Set<string>();
              const tagsToCreate = new Set<string>();

              for (const value of newValue) {
                if (value.startsWith('Add "')) {
                  const newTag = value.slice(5, -1).trim();
                  if (newTag === "") continue;

                  tagsToCreate.add(newTag);
                } else {
                  const normalizedValue = value.trim();
                  if (normalizedValue === "") continue;

                  if (tagInfo.includes(normalizedValue)) {
                    finalValue.add(normalizedValue);
                  } else {
                    tagsToCreate.add(normalizedValue);
                  }
                }
              }

              let createdTagNames: string[] = [];
              let failedTagNames: string[] = [];

              if (tagsToCreate.size > 0) {
                const tagNamesToCreate = Array.from(tagsToCreate);
                const creationResults = await Promise.allSettled(
                  tagNamesToCreate.map(async (tagName) => {
                    await dispatch(createTag({ tagName })).unwrap();
                    return tagName;
                  }),
                );

                createdTagNames = creationResults
                  .filter((result): result is PromiseFulfilledResult<string> =>
                    result.status === "fulfilled",
                  )
                  .map((result) => result.value);

                failedTagNames = creationResults
                  .map((result, index) =>
                    result.status === "rejected" ? tagNamesToCreate[index] : null,
                  )
                  .filter((tagName): tagName is string => Boolean(tagName));

                createdTagNames.forEach((tagName) => finalValue.add(tagName));

                if (failedTagNames.length > 0) {
                  console.error("Failed to create tags:", failedTagNames);
                }

                if (createdTagNames.length > 0) {
                  try {
                    await dispatch(getAllTags()).unwrap();
                  } catch (error) {
                    console.error("Failed to refresh tags:", error);
                  }
                }
              }

              formik.setFieldValue("tags", Array.from(finalValue));
            }}
              renderOption={(props, option) => {
                const { key, ...rest } = props;
                const isAddOption = option.startsWith('Add "');
                const tagName = isAddOption ? option.slice(5, -1) : option;

                return (
                  <li
                    {...rest}
                    key={key}
                    style={{
                      display: "flex",
                      alignItems: "center",
                      padding: "8px 16px",
                    }}
                  >
                    <span style={{ flex: 1 }}>{option}</span>
                    {!isAddOption && (
                      <IconButton
                        size="small"
                        onClick={(e) => {
                          e.stopPropagation();
                          handleDeleteTag(tagName);
                        }}
                        color="error"
                      >
                        <DeleteIcon />
                      </IconButton>
                    )}
                  </li>
                );
              }}
              renderInput={(params) => (
                <TextField
                  {...params}
                  inputRef={autocompleteRef}
                  placeholder="Select or add tags"
                  variant="outlined"
                  fullWidth
                  onBlur={formik.handleBlur}
                  error={formik.touched.tags && Boolean(formik.errors.tags)}
                  helperText={formik.touched.tags && formik.errors.tags}
                />
              )}
            />
          </Box>

          {/* Checkboxes */}
          <Box
            sx={{
              display: "flex",
              alignItems: "center",
              justifyContent: "space-between",
              p: 2,
              backgroundColor:
                theme.palette.mode === "dark" ? theme.palette.grey[800] : theme.palette.grey[50],
              borderRadius: 2,
            }}
          >
            <FormControl>
              <FormControlLabel
                control={
                  <Checkbox
                    id="verifyContent"
                    name="verifyContent"
                    checked={formik.values.verifyContent}
                    onChange={formik.handleChange}
                    onBlur={formik.handleBlur}
                    sx={{
                      color: theme.palette.primary.main,
                      "&.Mui-checked": {
                        color: theme.palette.primary.main,
                      },
                    }}
                  />
                }
                label={
                  <Typography
                    variant="body2"
                    fontWeight="600"
                    sx={{
                      color: theme.palette.mode === "dark" ? theme.palette.common.white : "inherit",
                    }}
                  >
                    Verify Content
                  </Typography>
                }
              />
            </FormControl>

            <FormControl>
              <FormControlLabel
                control={
                  <Checkbox
                    id="isReused"
                    name="isReused"
                    checked={Boolean(formik.values.isReused)}
                    onChange={(e) => formik.setFieldValue("isReused", e.target.checked)}
                    onBlur={formik.handleBlur}
                    sx={{
                      color: theme.palette.primary.main,
                      "&.Mui-checked": {
                        color: theme.palette.primary.main,
                      },
                    }}
                  />
                }
                label={
                  <Typography
                    variant="body2"
                    fontWeight="600"
                    sx={{
                      color: theme.palette.mode === "dark" ? theme.palette.common.white : "inherit",
                    }}
                  >
                    Reused Content
                  </Typography>
                }
              />
            </FormControl>
          </Box>
        </Stack>
      </DialogContent>

      <DialogActions sx={{ px: 3, py: 2, gap: 1 }}>
        <Button
          variant="outlined"
          onClick={handleClose}
          sx={{
            borderRadius: 2,
            textTransform: "none",
            px: 3,
            color: theme.palette.text.secondary,
            borderColor: theme.palette.divider,
            "&:hover": {
              borderColor: theme.palette.action.hover,
              backgroundColor: theme.palette.action.hover,
            },
          }}
        >
          Cancel
        </Button>

        <Button
          variant="contained"
          onClick={(e: React.MouseEvent<HTMLButtonElement>) => formik.handleSubmit(e as never)}
          disabled={!formik.isValid || transcriptUnknown}
          sx={{
            textTransform: "none",
            px: 3,
            color: theme.palette.common.white,
            background: `linear-gradient(135deg, ${theme.palette.primary.main} 0%, ${theme.palette.primary.light} 100%)`,
            "&:hover": {
              background: `linear-gradient(135deg, ${theme.palette.primary.main} 0%, ${theme.palette.primary.dark} 100%)`,
            },
          }}
        >
          {type === "add" ? "Add Content" : "Update Content"}
        </Button>
      </DialogActions>
    </Dialog>
  );
};

export default ContentDialogBox;
