# 短剧库（Short Dramas）制作、分段上架与权限指南

短剧使用独立 Notion 数据库 **`短剧 / Short Dramas`**（与主电影库 `7th Art` 并列且物理隔离），在网站端作为独立「短剧」Tab 展示，支持按账号授权入口和按分组（如 `BL`、`成人向`）精细隔离可见范围。

## 1. 环境与配置

Cloud Config（Azure App Configuration）中维护以下配置键：

- `NOTION_EXTRAS_DATABASE_ID`：短剧 Notion 数据库 ID
- `NOTION_EXTRAS_DATA_SOURCE_ID`：短剧 Notion Data Source ID

校验或初始化数据库字段（默认只读回检，不写入）：

```bash
pnpm run extras:notion-schema
```

## 2. 本地分段打包（支持分批入库与增量补齐）

短剧单集通常为 2–3 分钟、总计 60–100+ 集。为兼顾 Notion 单页块数量与播放起播体验，推荐按 **25 集/段** 无损封装为分段 MP4，同时写入 MP4 原生章节与 Notion `wwp-chapters:v1` 章节说明，网页端自动展开单集网格并支持同段内零缓冲跳转。

### 第一批打包（例如手里已有 1–66 集）

**Windows (PowerShell):**
```powershell
pnpm run short-drama:pack -- --input "D:\shorts\某部短剧" --output "D:\shorts_out\某部短剧" --segment-size 25
```

**macOS (zsh):**
```bash
pnpm run short-drama:pack -- --input "/Volumes/Media/shorts/某部短剧" --output "/Volumes/Media/shorts_out/某部短剧" --segment-size 25
```

默认尾段策略 `--tail-policy append-if-large`（`--min-tail-keep 10`）：
- 1–25、26–50 集打包为满段（`full`）封箱；
- 51–66 集共 16 集（≥ 10 集），保留为尾段（`tail`）；
- 生成 `short-drama-pack.json`（记录分段清单、画幅方向 `portrait`/`landscape`、章节起止秒数与 Notion caption）。

### 后续补齐（例如补入 67–80 集）

直接把新集数放入同一输入目录后重复执行同一命令即可：
- 满段（1–25、26–50）原样保留，**不重打、不重传**；
- 若上次尾段 ≥ `--min-tail-keep`（如 51–66 共 16 集），也原样保留，仅新增 `第67-80集.mp4`；
- 若上次尾段较小（如 51–54 仅 4 集），则自动仅重打该尾段为 `第51-75集.mp4` + `第76-80集.mp4`，并把旧尾段的 `notionBlockId` 记入 `pendingBlockDeletes`，供上架脚本在上传成功后自动清理。

如需先演练计划而不写视频文件，可加 `--dry-run`。依赖工具为 `ffmpeg` / `ffprobe`（可通过环境变量 `FFMPEG_BIN` / `FFPROBE_BIN` 指定路径）。

## 3. 上架与增量同步到 Notion

上架工具通过全局 `notion-attachment-transfer` 共享传输层上传视频与海报，默认 **dry-run**，确认计划无误后加 `--apply` 执行：

```bash
# 先预览计划（dry-run）
pnpm run short-drama:publish -- \
  --manifest "./shorts_out/某部短剧/short-drama-pack.json" \
  --region "大陆" \
  --genres "甜宠,逆袭" \
  --languages "国语,简中" \
  --status "连载中" \
  --access-groups "BL" \
  --poster "./shorts_out/某部短剧/cover.jpg"

# 确认后正式写入 Notion 并上传新增分段
pnpm run short-drama:publish -- \
  --manifest "./shorts_out/某部短剧/short-drama-pack.json" \
  --region "大陆" \
  --genres "甜宠,逆袭" \
  --languages "国语,简中" \
  --status "连载中" \
  --access-groups "BL" \
  --poster "./shorts_out/某部短剧/cover.jpg" \
  --apply
```

增量补齐后再次运行同一 `--apply` 命令（可把 `--status` 改为 `已完结`）：
- 已上传的分段自动跳过；
- 仅上传新增或重打的分段，并附带 `wwp-chapters:v1 ...` 章节说明；
- 替换成功的旧小尾段块在上传完成后自动删除。

## 4. 刷新网站元数据索引

上架或修改 Notion 字段后，仅同步短剧库即可快速生效（不触碰主电影库删除逻辑）：

```bash
pnpm --filter @wwpdw/api run sync:meta -- --section=extras
```

全量同步（电影库 + 短剧库）：

```bash
pnpm run sync:meta
```

## 5. 账号内容可见性管理

管理员在网站「管理面板 → 成员管理」中可为每个成员独立配置「内容权限分组」：
- **`短剧入口`（`extras`）**：控制是否显示顶栏「短剧」Tab 以及搜索中的「包含短剧」开关；未勾选时服务端会拒绝所有短剧列表、详情、缓存与播放请求。
- **作品分组（如 `BL`、`成人向` 或自定义标签）**：对应 Notion 中的 `可见分组` 多选字段。作品的 `可见分组` 为空时，所有具备 `短剧入口` 的成员可见；填入一个或多个分组时，仅同时拥有相应分组的成员或管理员可见。

## 6. 本机工作文件与恢复

短剧源文件保留在 NAS `volume4/4/短剧`。打包视频、临时归一化文件、日志和续传状态放在 NAS `volume2/2/wwp-working/short-drama-trials`，不占用内部磁盘或 OneDrive。每次运行前以 `mount` 核对导出与挂载目录，并检查剩余空间；挂载目录后缀不代表卷号。

2026-12-08《沈辞》5 集试传的工作目录是该根目录下的 `20261208-沈辞`。其中 `short-drama-pack.json`、同名 `.transport` 目录、最终 MP4、封面截图和日志共同构成交付、验证和恢复记录；续传时复用原清单，勿重新打包覆盖已接受的上传状态。内部磁盘仅保留项目代码及 `.local-data/reviews/short-drama-trial-20261208` 下的小型操作记录。完成后保留这批交付和恢复材料，历史输出是否归档另行评估，不按名称或日期自动删除。
