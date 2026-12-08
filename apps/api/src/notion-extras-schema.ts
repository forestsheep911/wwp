import type { Client } from "@notionhq/client";

type NotionClient = Pick<Client, "dataSources" | "databases">;

export const EXTRAS_DATABASE_TITLE = "短剧 / Short Dramas";

export const LEGACY_EXTRAS_TITLE_PROPERTY = "片名";
export const LEGACY_EXTRAS_REMOVED_PROPERTIES = ["类型", "标签", "集数说明"] as const;

export function extrasPropertySchema() {
  return {
    剧名: { title: {} },
    "别名 / 原名": { rich_text: {} },
    主演: { rich_text: {} },
    地区: {
      select: {
        options: [
          { name: "大陆", color: "red" as const },
          { name: "泰国", color: "pink" as const },
          { name: "日本", color: "blue" as const },
          { name: "韩国", color: "purple" as const },
          { name: "港台", color: "orange" as const },
          { name: "欧美", color: "green" as const },
          { name: "其他", color: "gray" as const }
        ]
      }
    },
    题材: {
      multi_select: {
        options: [
          { name: "BL", color: "pink" as const },
          { name: "GL", color: "purple" as const },
          { name: "甜宠", color: "red" as const },
          { name: "虐恋", color: "orange" as const },
          { name: "逆袭", color: "yellow" as const },
          { name: "悬疑", color: "blue" as const },
          { name: "搞笑", color: "green" as const },
          { name: "都市", color: "default" as const },
          { name: "古装", color: "brown" as const },
          { name: "校园", color: "blue" as const },
          { name: "职场", color: "gray" as const },
          { name: "治愈", color: "green" as const }
        ]
      }
    },
    画幅: {
      select: {
        options: [
          { name: "竖屏", color: "blue" as const },
          { name: "横屏", color: "green" as const }
        ]
      }
    },
    "字幕 / 语言": {
      multi_select: {
        options: [
          { name: "国语", color: "red" as const },
          { name: "粤语", color: "orange" as const },
          { name: "泰语", color: "pink" as const },
          { name: "日语", color: "blue" as const },
          { name: "韩语", color: "purple" as const },
          { name: "简中", color: "green" as const },
          { name: "繁中", color: "yellow" as const },
          { name: "双语", color: "default" as const },
          { name: "无字", color: "gray" as const }
        ]
      }
    },
    状态: {
      select: {
        options: [
          { name: "已完结", color: "green" as const },
          { name: "连载中", color: "blue" as const },
          { name: "待补全", color: "yellow" as const }
        ]
      }
    },
    总集数: { number: { format: "number" as const } },
    单集时长: {
      select: {
        options: [
          { name: "1-3分钟", color: "blue" as const },
          { name: "3-10分钟", color: "green" as const },
          { name: "10-30分钟", color: "yellow" as const },
          { name: "30分钟以上", color: "purple" as const }
        ]
      }
    },
    封装形态: {
      select: {
        options: [
          { name: "分段合集", color: "green" as const },
          { name: "整部合集", color: "blue" as const },
          { name: "逐集单文件", color: "yellow" as const }
        ]
      }
    },
    版本: {
      multi_select: {
        options: [
          { name: "未删减", color: "green" as const },
          { name: "删减版", color: "gray" as const },
          { name: "含番外", color: "purple" as const },
          { name: "去水印", color: "blue" as const }
        ]
      }
    },
    年份: { number: { format: "number" as const } },
    海报: { files: {} },
    简介: { rich_text: {} },
    可见分组: {
      multi_select: {
        options: [
          { name: "BL", color: "pink" as const },
          { name: "成人向", color: "red" as const }
        ]
      }
    },
    "Hide from Website": { checkbox: {} },
    来源备注: { rich_text: {} }
  };
}

export interface ExtrasSchemaProposal {
  title: string;
  parentPageId: string;
  workDataSourceId: string;
  workDatabaseId?: string;
  workTitle?: string;
  propertyNames: string[];
  writesRequired: number;
}

export async function inspectExtrasSchemaTarget(
  notion: NotionClient,
  workDataSourceId: string
): Promise<ExtrasSchemaProposal> {
  const source = await notion.dataSources.retrieve({ data_source_id: workDataSourceId }) as unknown as {
    id: string;
    title?: Array<{ plain_text?: string }>;
    parent?: { database_id?: string };
    database_parent?: { type?: string; page_id?: string };
  };
  if (source.database_parent?.type !== "page_id" || !source.database_parent.page_id) {
    throw new Error("Work data source is not under a page parent; refusing to guess the Short Dramas database target.");
  }
  return {
    title: EXTRAS_DATABASE_TITLE,
    parentPageId: source.database_parent.page_id,
    workDataSourceId: source.id,
    workDatabaseId: source.parent?.database_id,
    workTitle: source.title?.map((part) => part.plain_text ?? "").join("") || undefined,
    propertyNames: Object.keys(extrasPropertySchema()),
    writesRequired: 1
  };
}

export async function createExtrasDatabase(notion: NotionClient, proposal: ExtrasSchemaProposal) {
  return notion.databases.create({
    parent: { type: "page_id", page_id: proposal.parentPageId },
    title: [{ type: "text", text: { content: proposal.title } }],
    description: [{
      type: "text",
      text: {
        content: "WWP 短剧专库。与主电影库隔离；推荐按 25 集左右无损拼接为分段视频并附带 wwp-chapters 说明文字实现单集精准跳转；「可见分组」留空表示拥有短剧入口权限的成员均可见，填入分组标签后仅授权账号及管理员可见。"
      }
    }],
    is_inline: false,
    initial_data_source: { properties: extrasPropertySchema() },
    icon: { type: "emoji", emoji: "🎞️" }
  });
}

export function compareExtrasSchema(
  actualProperties: Record<string, { type?: string; [key: string]: unknown }>
) {
  const expected = extrasPropertySchema();
  const missing: string[] = [];
  const typeMismatches: Array<{ name: string; expected: string; actual?: string }> = [];
  const missingOptions: Array<{ name: string; missing: string[] }> = [];
  for (const [name, config] of Object.entries(expected)) {
    const expectedType = Object.keys(config)[0];
    const actual = actualProperties[name];
    if (!actual) missing.push(name);
    else if (actual.type !== expectedType) typeMismatches.push({ name, expected: expectedType, actual: actual.type });
    else {
      const expectedOptions = ((config as Record<string, { options?: Array<{ name: string }> }>)[expectedType]?.options ?? []).map((option) => option.name);
      const actualOptions = ((actual[expectedType] as { options?: Array<{ name?: string }> } | undefined)?.options ?? [])
        .map((option) => option.name)
        .filter((option): option is string => Boolean(option));
      const missingForField = expectedOptions.length ? expectedOptions.filter((option) => !actualOptions.includes(option)) : [];
      if (missingForField.length) missingOptions.push({ name, missing: missingForField });
    }
  }
  return { missing, typeMismatches, missingOptions, extra: Object.keys(actualProperties).filter((name) => !(name in expected)) };
}
