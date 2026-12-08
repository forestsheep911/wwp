export function splitRichText(text, chunkSize = 1900) {
  const value = String(text ?? "").trim();
  if (!value) return [];
  const chunks = [];
  for (let offset = 0; offset < value.length; offset += chunkSize) {
    chunks.push({
      type: "text",
      text: { content: value.slice(offset, offset + chunkSize) }
    });
  }
  return chunks;
}

export function inferEpisodeLengthBucket(manifest) {
  const durations = [];
  for (const segment of manifest?.segments ?? []) {
    for (const chapter of segment.chapters ?? []) {
      const len = Number(chapter.endSeconds) - Number(chapter.startSeconds);
      if (Number.isFinite(len) && len > 0) durations.push(len);
    }
  }
  if (durations.length === 0) return undefined;
  const avgSeconds = durations.reduce((sum, value) => sum + value, 0) / durations.length;
  if (avgSeconds <= 180) return "1-3分钟";
  if (avgSeconds <= 600) return "3-10分钟";
  if (avgSeconds <= 1800) return "10-30分钟";
  return "30分钟以上";
}

export function inferPackagingMode(manifest) {
  const segments = Array.isArray(manifest?.segments) ? manifest.segments : [];
  if (segments.length === 0) return undefined;
  if (segments.length === 1 && (segments[0].episodeCount ?? 0) > 1) return "整部合集";
  if (segments.every((segment) => (segment.episodeCount ?? 0) === 1)) return "逐集单文件";
  return "分段合集";
}

function parseList(input) {
  if (!input) return [];
  const raw = Array.isArray(input) ? input : String(input).split(/[,，、|]+/);
  return [...new Set(raw.map((item) => String(item).trim()).filter(Boolean))];
}

function normalizeOrientationLabel(value) {
  const lower = String(value ?? "").trim().toLowerCase();
  if (!lower) return undefined;
  if (lower === "portrait" || lower === "vertical" || lower === "竖屏") return "竖屏";
  if (lower === "landscape" || lower === "horizontal" || lower === "横屏") return "横屏";
  return undefined;
}

export function buildShortDramaProperties(manifest, metadata = {}, options = {}) {
  const title = String(metadata.title ?? manifest?.name ?? "").trim();
  if (!title) {
    throw new Error("Short drama title is required (pass --title or set manifest.name).");
  }

  const properties = {
    剧名: { title: splitRichText(title) }
  };

  if (metadata.aliases !== undefined) {
    const aliasText = Array.isArray(metadata.aliases) ? metadata.aliases.join(" / ") : String(metadata.aliases).trim();
    if (aliasText) properties["别名 / 原名"] = { rich_text: splitRichText(aliasText) };
  }

  if (metadata.cast !== undefined) {
    const castText = Array.isArray(metadata.cast) ? metadata.cast.join(" / ") : String(metadata.cast).trim();
    if (castText) properties["主演"] = { rich_text: splitRichText(castText) };
  }

  if (metadata.region) {
    properties["地区"] = { select: { name: String(metadata.region).trim() } };
  }

  const genres = parseList(metadata.genres);
  if (genres.length > 0) {
    properties["题材"] = { multi_select: genres.map((name) => ({ name })) };
  }

  const orientation = normalizeOrientationLabel(metadata.orientation ?? manifest?.orientation);
  if (orientation) {
    properties["画幅"] = { select: { name: orientation } };
  }

  const languages = parseList(metadata.languages);
  if (languages.length > 0) {
    properties["字幕 / 语言"] = { multi_select: languages.map((name) => ({ name })) };
  }

  const hasMissing = Array.isArray(manifest?.missingEpisodes) && manifest.missingEpisodes.length > 0;
  const status = metadata.status
    ? String(metadata.status).trim()
    : (options.isCreate ? (hasMissing ? "待补全" : "连载中") : undefined);
  if (status) {
    properties["状态"] = { select: { name: status } };
  }

  const totalEpisodes = Number.isFinite(Number(metadata.totalEpisodes)) && Number(metadata.totalEpisodes) > 0
    ? Math.trunc(Number(metadata.totalEpisodes))
    : (Number(manifest?.totalEpisodesPacked) > 0 ? Math.trunc(Number(manifest.totalEpisodesPacked)) : undefined);
  if (totalEpisodes) {
    properties["总集数"] = { number: totalEpisodes };
  }

  const episodeLength = metadata.episodeLength || inferEpisodeLengthBucket(manifest);
  if (episodeLength) {
    properties["单集时长"] = { select: { name: String(episodeLength).trim() } };
  }

  const packagingMode = metadata.packagingMode || inferPackagingMode(manifest);
  if (packagingMode) {
    properties["封装形态"] = { select: { name: String(packagingMode).trim() } };
  }

  const edition = parseList(metadata.edition);
  if (edition.length > 0) {
    properties["版本"] = { multi_select: edition.map((name) => ({ name })) };
  }

  const year = Number(metadata.year);
  if (Number.isFinite(year) && year >= 1900 && year <= 2100) {
    properties["年份"] = { number: Math.trunc(year) };
  }

  if (metadata.summary) {
    properties["简介"] = { rich_text: splitRichText(metadata.summary) };
  }

  const accessGroups = parseList(metadata.accessGroups);
  if (accessGroups.length > 0) {
    properties["可见分组"] = { multi_select: accessGroups.map((name) => ({ name })) };
  }

  if (typeof metadata.hideFromWebsite === "boolean") {
    properties["Hide from Website"] = { checkbox: metadata.hideFromWebsite };
  }

  if (metadata.sourceNote) {
    properties["来源备注"] = { rich_text: splitRichText(metadata.sourceNote) };
  }

  if (options.posterUploadId && options.posterFilename) {
    properties["海报"] = {
      files: [
        {
          type: "file_upload",
          name: options.posterFilename,
          file_upload: { id: options.posterUploadId }
        }
      ]
    };
  }

  return properties;
}

export function extractVideoBlockCaption(block) {
  if (!block || block.type !== "video") return "";
  const caption = block.video?.caption;
  if (!Array.isArray(caption)) return "";
  return caption.map((part) => part?.plain_text ?? part?.text?.content ?? "").join("").trim();
}

function firstLine(text) {
  return String(text ?? "").split(/\r?\n/, 1)[0]?.trim() ?? "";
}

export function planShortDramaPublish(manifest, existingBlocks = []) {
  const segments = Array.isArray(manifest?.segments) ? manifest.segments : [];
  const videoBlocks = existingBlocks.filter((block) => block && block.type === "video" && !block.archived && !block.in_trash);
  const videoById = new Map(videoBlocks.map((block) => [block.id, block]));
  const videoByCaptionHead = new Map();
  for (const block of videoBlocks) {
    const caption = extractVideoBlockCaption(block);
    const head = firstLine(caption);
    if (head && !videoByCaptionHead.has(head)) {
      videoByCaptionHead.set(head, block);
    }
  }

  const pendingDeletes = Array.isArray(manifest?.pendingBlockDeletes) ? manifest.pendingBlockDeletes : [];
  const pendingDeleteIdSet = new Set(
    pendingDeletes.map((item) => item?.notionBlockId).filter((id) => typeof id === "string" && id.trim())
  );

  const segmentsToSkip = [];
  const segmentsToUpload = [];
  const matchedBlockIds = new Set();

  for (const segment of segments) {
    if (segment.notionBlockId && !pendingDeleteIdSet.has(segment.notionBlockId)) {
      if (existingBlocks.length === 0 || videoById.has(segment.notionBlockId)) {
        matchedBlockIds.add(segment.notionBlockId);
        segmentsToSkip.push({
          segment,
          reason: "already_published",
          notionBlockId: segment.notionBlockId
        });
        continue;
      }
    }

    const head = firstLine(segment.notionCaption || segment.label);
    const existingByLabel = head ? videoByCaptionHead.get(head) : undefined;
    if (
      existingByLabel
      && !pendingDeleteIdSet.has(existingByLabel.id)
      && !matchedBlockIds.has(existingByLabel.id)
      && extractVideoBlockCaption(existingByLabel) === String(segment.notionCaption ?? "").trim()
    ) {
      matchedBlockIds.add(existingByLabel.id);
      segmentsToSkip.push({
        segment,
        reason: "matched_existing_block",
        notionBlockId: existingByLabel.id
      });
      continue;
    }

    segmentsToUpload.push(segment);
  }

  const blocksToDelete = pendingDeletes.filter((item) => {
    const id = item?.notionBlockId;
    if (typeof id !== "string" || !id.trim()) return false;
    if (matchedBlockIds.has(id)) return false;
    if (existingBlocks.length === 0) return true;
    return videoById.has(id);
  });

  return {
    pageAction: manifest?.notionPageId ? "update" : "create",
    notionPageId: manifest?.notionPageId ?? null,
    segmentsToSkip,
    segmentsToUpload,
    blocksToDelete
  };
}
