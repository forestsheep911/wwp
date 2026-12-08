// Substitute only styles used for CJK text whose requested font cannot supply
// CJK glyphs. Keep timing, colors, position, sizing and dialogue text intact.
export function repairAssFonts(text, cjkFamilies, fallback = "STHeiti") {
  const substitutions = [];
  const families = new Set([...cjkFamilies, fallback].map(name => name.toLowerCase()));
  const lines = text.split(/\r?\n/u);
  const cjkStyles = new Set();
  const hasCjk = value => /[\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}]/u.test(value);
  const substitutionKeys = new Set();
  for (const line of lines) {
    if (/^Dialogue:/iu.test(line) && /[\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}]/u.test(line)) {
      cjkStyles.add(line.slice(line.indexOf(":") + 1).split(",")[3]?.trim());
    }
  }
  let fontIndex = 1, nameIndex = 0;
  const replaceFont = family => {
    if (families.has(family.trim().toLowerCase())) return family;
    const key = `${family}\u0000${fallback}`;
    if (!substitutionKeys.has(key)) {
      substitutions.push({ from: family, to: fallback });
      substitutionKeys.add(key);
    }
    return fallback;
  };
  const repairInlineFonts = dialogue => {
    let commaCount = 0, textStart = -1;
    for (let index = 0; index < dialogue.length; index += 1) {
      if (dialogue[index] === "," && ++commaCount === 9) {
        textStart = index + 1;
        break;
      }
    }
    if (textStart < 0) return dialogue;

    const body = dialogue.slice(textStart);
    const tags = [...body.matchAll(/\\fn([^\\}]+)/gu)];
    const replacements = [];
    for (const tag of tags) {
      const afterTag = tag.index + tag[0].length;
      const reset = /\\(?:fn[^\\}]*|r[^\\}]*)/gu;
      reset.lastIndex = afterTag;
      const nextChange = reset.exec(body);
      const activeText = body.slice(afterTag, nextChange?.index ?? body.length)
        .replace(/\{[^}]*\}/gu, "")
        .replace(/\\[Nn]/gu, " ");
      if (hasCjk(activeText)) {
        const family = tag[1];
        const replacement = replaceFont(family);
        if (replacement !== family) replacements.push({ start: tag.index, end: tag.index + tag[0].length, value: `\\fn${replacement}` });
      }
    }
    let repairedBody = body;
    for (const replacement of replacements.reverse()) {
      repairedBody = `${repairedBody.slice(0, replacement.start)}${replacement.value}${repairedBody.slice(replacement.end)}`;
    }
    return `${dialogue.slice(0, textStart)}${repairedBody}`;
  };
  let inStyles = false;
  const repaired = lines.map(line => {
    if (/^\[/u.test(line)) inStyles = /^\[V4\+? Styles\]/iu.test(line);
    if (inStyles && /^Format:/iu.test(line)) {
      const fields = line.slice(line.indexOf(":") + 1).split(",").map(field => field.trim().toLowerCase());
      fontIndex = fields.indexOf("fontname"); nameIndex = fields.indexOf("name");
    }
    if (inStyles && /^Style:/iu.test(line)) {
      const prefix = line.slice(0, line.indexOf(":") + 1);
      const fields = line.slice(prefix.length).split(",");
      if (fontIndex >= 0 && cjkStyles.has(fields[nameIndex]?.trim())) fields[fontIndex] = replaceFont(fields[fontIndex]);
      return prefix + fields.join(",");
    }
    if (/^Dialogue:/iu.test(line) && hasCjk(line)) {
      return repairInlineFonts(line);
    }
    return line;
  }).join("\n");
  return { text: repaired, substitutions };
}
