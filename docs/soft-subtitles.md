# 可切换字幕试点

只给明确标作「软字幕」的独立净版启用。已烧录的规格、原盘归档和字幕包保持原样。按同一剪辑版本和时间轴校准，不能把同名影片的字幕自动套到其他版本。

## 制作和绑定

1. 用项目编码器选择主视频和原声音轨，传入 `--subtitle-stream none`，省略 `--subtitle-file`。先检查源画面没有烧录文字。保留原有编码、色彩和体积检查，抽查开头、中间、结尾，完成严格解码。
2. 使用已校准的 UTF-8 纯文本 SRT。PGS 图形字幕需要另行识别和人工校对。样式字幕须先审核排版及重叠效果。转换命令只做格式转换，不再平移时间轴。
3. 确认该字幕的使用范围允许写入片库和播放。按项目发布流程为净版创建独立规格及 Media Assets 行，Display Label 包含「软字幕」，核对 Source Page ID、Media Block ID、Subtitle Languages 和播放结果中的完整 assetKey。
4. 每个语言在这条 Media Assets 行的正文放一个 plain text 代码块，标题为 `wwp-webvtt:v1 <assetKey> <language>`。这样不需要新增数据库字段、公开链接或附件下载。仅支持前 100 个块内的轨道，每条上限 100 段，每段 950 个 Unicode 码点，UTF-8 总长不超过 240000 字节。播放器按块顺序选第一条有效轨道，可切换简中、繁中、英文、日文和关闭。不要复用已绑定的行替换不同剪辑。
5. 工具默认只读检查。确认目标和授权后才使用 `--apply`。相同内容只校验，不重复追加。同一语言存在不同内容时停止。中断后先重新做只读检查。上传视频和其他附件仍使用项目发布工具及全局传输技能。

在仓库根目录运行以下命令，将示例路径和 ASSET_KEY 换成实际值。Windows 和 macOS 都使用 Node 与仓库依赖，按主机配置 Azure CLI 身份。

```sh
node --import tsx tools/prepare-soft-subtitles.ts aligned.srt track.vtt
node --import tsx tools/notion-soft-subtitles.mjs track.vtt zh-Hans ASSET_KEY
node --import tsx tools/notion-soft-subtitles.mjs track.vtt zh-Hans ASSET_KEY --apply
```

字幕随通过权限与计费检查的播放响应返回。两条播放线路均使用同一读取逻辑。普通版本不发起额外请求。软字幕版本通过现有 Notion SDK 的串行限速器读取一次，超时 8 秒或字幕异常则只播放视频。若没有字幕菜单，先核对标签、完整键和块内容，再检查 Notion 连通性。重新打开播放器加载新内容。

## 《生之欲》本地实验

- 原盘在 NAS 卷 3 的 Ikiru UHD 目录，主文件为 BDMV/STREAM/00004.m2ts。交付目录选择 NAS 卷 2 的 wwp-working/film-workflow/ikiru-1952/1080p/soft-pilot。使用前按 NFS 导出核对实时挂载点。保留既有硬字幕版。
- 本机工作集在 `.local-data/softsub-ikiru/`。使用已有减 20 秒的校准 SRT，生成 Ikiru.zh-Hans.vtt，1591 条。2026-12-22 用户授权将此字幕上传到 WWP Notion。原始 VTT 直传返回 HTTP 400，已将 ZIP 附件存入本片「资料」子页，下载后压缩包及解压内容均与本地一致。验收记录见实验目录 notion-subtitle-acceptance.json。此 ZIP 仅供归档。2026-12-23 用户授权净版上传、字幕绑定和网站部署。播放轨道独立绑定到净版 Media Assets 行。模拟键和测试数据不得作为线上绑定。
- Preview.html 与 clip.mp4 是 30 秒实片预览，Timeline.html 与 diagnostic.mp4 用于全时长模拟跳播。run.zsh 记录本机编码参数和挂载检查，work 下有恢复状态。encode.log、encode.err、full-probe.json 和 decode-pass 分别用于进度、排错、成片探测和严格解码验收。Full.html 依赖本机可读的最终净版路径。移动挂载后用 `node package.mjs VIDEO_PATH` 在实验目录重新生成。不要同时启动第二个编码进程。保留失败中间件和日志，恢复前核对输出锁、进程和挂载。
- `.audit/ikiru-soft/` 保留改动前 eaacee8 的构建、BFF、线上资源及重新构建的副本。原有生产构建独立保留。完成后可评估归档诊断媒体、模拟页面和历史构建。本次不清理。
- 实测环境为 macOS 和 Chrome，窄屏为模拟视口。Windows、手机真机和生产登录态尚未验证。真实 Notion 写入见下方发布记录。

### 2026-12-23 全片本地验收通过

- 重启后由 recover1.zsh 在 work-reboot1 重新制作。NAS 卷 2 的 soft-pilot/Ikiru.1952.Japanese.1080p.HEVC.mp4 实测 4,412,208,597 字节，时长 02:22:48.278。1080p HEVC hvc1、BT.709 SDR、日语 AAC，未内封字幕。NAS 成片严格全程解码通过。
- 在本机 Chrome 打开 .local-data/softsub-ikiru/Full.html，载入 1,591 条简中字幕。关闭、跳播、重新开启和无字幕回退通过。复查 12 张净版采样画面和 131.151、171.725、4393.935、8494.799 秒附近的字幕截图，未见重复烧录或明显错位。证据见实验目录 accept.log、test/acceptance-montage.jpg、test/complete.log 和 work-reboot1/qc-ready。未逐句听校。Notion 已验收的是字幕 ZIP 附件，线上播放绑定和代码块写入未执行。
- 保留 Full.html、字幕原件、NAS 净版、验收记录和恢复脚本。重启前 work/ 内约 1.5 GiB 的中间文件及模拟测试媒体可作为后续归档候选，未移除。

### 2026-12-23 《生之欲》网站试点

- 用户授权净版上传、绑定和部署。代码版本为 main 的 `4c500d9`。Azure API 版本为 `ca-ww-player-api--0000413`。网页 6 个 JS/CSS 文件与隔离构建逐字节一致，BFF 为 `4d7bc80619153120`。保留 `.audit/ikiru-soft/` 的原版、发布构建和线上回读结果。
- 影片规格为 `43f20ac1-2f0a-8141-a08a-c288c176724f`，视频块为 `43f20ac1-2f0a-819e-a5d0-dc9f200e984c`。211 个分片全部确认。媒体记录 `43f20ac1-2f0a-817b-889c-da2285f7522d` 标为简体软字幕。Notion 逐项回读和重复运行检查通过。原归档 ZIP 保留。
- Azure 与本地索引均有 1 个软字幕净版和原有 3 个烧录版。刷新时海报字段读取告警，本地原索引也没有海报。作品链接为 [生之欲](https://gentle-rock-049daed00.7.azurestaticapps.net/works/生之欲-生きる-w_a56020b1d69b4293b04b9728ccc12a99)。
- 用发布代码和 Azure 索引中的版本标识从 Notion 实读字幕，852 毫秒返回 1,591 条，89,774 字节与本地一致。旧口令登录返回 401，没有做生产登录后的播放或计费验收，没有写入登录态验收凭证。
- `.local-data/softsub-ikiru/release/` 保存本次清单、媒体记录回读、字幕绑定、云端索引前后对照和 acceptance.log。保留上传恢复清单和 NAS 净版。测速样本、历史构建和重复诊断文件列为可归档候选，未清理。

### 2026-12-24 两部本地软字幕试验

本地工作集为 `.local-data/softsub-pair/`。USB Taliban2T 的 `wwp-tmp/softsub-pair-20261224/` 存放 Oculus.mp4、Shadows.mp4 和 4K 编码器 work。NAS 卷 4 提供《鬼遮眼》源 MKV，卷 1 提供《被遗忘的祖先的阴影》原盘 00007.m2ts。重启时按 NFS 导出重新核对路径，保留失败产物和锁，确认进程结束后再按插件恢复。

- start.zsh 复制 HEVC 并转 AAC，导出简中、繁中、英语和两种中英双语 SRT。新增双语标记 zh-Hans-x-en、zh-Hant-x-en 供本地试播。
- shadows.zsh 使用项目编码器保留 UHD SDR 分辨率，使用已校准的 subhd-649611-zh-Hans-retimed.srt，428 条。
- 两份 accept.zsh 等待对应小写片名 .ready，完成探测、严格解码、make.mjs 封装本地网页和 browser.cjs 跳播切换测试。以 Oculus 和 Shadows 命名的 .accept、.json、.decode-pass、.playback-pass 及截图用于验收。网页依赖 USB 挂载。尚未上传或发布。

#### 2026-12-24 《鬼遮眼》本地通过，已通知

USB 上 Oculus.mp4 为 3,848,835,918 字节，01:44:03.271，1920×800 HEVC hvc1 10-bit BT.709，AAC 原声。第三轨经 ffprobe 确认为 24 章章节数据，Chrome 作为 metadata 处理。初检误计轨数，复核后独立完成严格解码。Oculus.chapters.json、Oculus.decode-pass、Oculus.browser4.log、Oculus.playback-pass 和 Oculus-*.jpg 保存验收依据。

本机 Chrome 打开 Oculus.html，五轨切换、关闭和前中后跳播通过。双语第二行曾靠近进度条，已调整本地多行位置并复测。两条中文及两条双语各 1002 条，英文 988 条，均在 01:38:20.850 结束。每条双语轨 91,068 字节、79 段，通过单块构造检查。未逐句听校，保留来源字幕片头署名。无真实 Notion 写入、上线或移动端验证。重新构建本地试映页需沿用完整 web 样式，运行 oculus.cjs 时只统计 subtitles 类型。保留初检日志作诊断。

#### 2026-12-24 《被遗忘的祖先的阴影》本地通过

USB 上 Shadows.mp4 共 4,764,830,951 字节，01:36:36.791，3840×2160 HEVC hvc1、BT.709 SDR、AAC 单声道。严格全片解码通过。Chrome 初检将隐藏 metadata 计入字幕，改用 shadows-check.cjs 按 subtitles 类型复验。Shadows.html 加载简中 428 条，末条结束于 01:35:59.080，跳播与关闭均通过。抽查 04:38、43:31、01:29:46 截图，字幕清晰，未见重复烧录。未逐句听校。

两部成片及本地试播页均保留。Shadows.json、Shadows.browser.log、Shadows.decode-pass、Shadows.playback-pass 和截图供复核。初检日志及缩略图可供后续归档，未清理。仅在 macOS Chrome 验收，未上传或部署。

#### 2026-12-24 两部净版已发布

两部影片已按用户授权上传。鬼遮眼确认 184 片，五轨按简中、繁中、英文、简英、繁英排序。被遗忘的祖先的阴影确认 228 片，简中 428 条。已有烧录版保留。Azure 和本地索引各显示两部作品分别有 2 和 3 个版本。按云端实际标识用发布代码从 Notion 读取，分别耗时 1120 和 816 毫秒，六轨逐字一致。

本次使用 main 的 15c02a5 字幕改动，基于线上 4c500d9 隔离构建，未携带其他后端诊断变更。Azure API 版本 0000414，BFF 4d7bc80619153120，六项静态资源逐字节核对通过。健康检查曾返回 504，随后两次为 200。未使用登录态在线点播。原生端 direct-download 路径未接入本次字幕。

保留 .local-data/softsub-pair/release/ 下各片的媒体回读、索引前后记录、accepted.json 和上传恢复清单。发布证据在 .audit/pair-soft/。测速样本及隔离构建可供归档，未清理。传输先测直连，再按本机策略使用 s801，鬼遮眼后段和 4K 全片通过直连完成。共享计数器不能精确区分本次用量。
