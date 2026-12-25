# WWP 原生客户端开发与验收

## 2026-12-15 会员直接播放（当前版本）

macOS 0.118、iOS 0.104.3（604，四台实机上次核实为 511）、Android 0.100（测试 APK）、Windows 0.98（安装包在 NAS 卷 2）。会员点播放或续播时，客户端向已登录站点的 `POST /api/direct-download` 提交 `assetKey`。Apple 客户端另外提交播放会话 ID 和尝试次数。服务端校验权限并刷新 Notion 片源地址。媒体请求不携带站点登录信息，地址不写入播放历史。媒体请求被拒绝时，每次播放最多自动重新取址一次。iOS 304 在恢复后允许新发起的跳转单独重试一次。遇到临时故障时可按上次位置重试。iOS、macOS、Android 与 Windows 只连接云端影库，仅支持邮箱密码登录，登录页不显示站点。旧进度的 line 字段仅为兼容同步协议保留。

#### 0.99.1 重连中途退出

testCancelReconnect 在本地样片第 12 秒制造缓冲，并延迟第二次播放地址响应。iPhone 与 iPad mini 模拟器均在出现等待提示后关闭播放器，服务端确认请求取消一次，详情页仍显示第 12 秒。再次点击播放后创建新会话并推进至第 15 秒。测试校验三次请求的尝试序号为 1、2、1，只有两次发放地址，退出后无残留登录会话。iPad 额外检查缓冲时锁定隐藏重连和退出按钮、解锁恢复操作。记录见 .local-data/apple/cancel101phone.log 和 cancel101pad.log。仅更新回归测试及文档，未重新打包。

#### 锁定播放控制时自动重连失败

本地样片在第 12 秒断流，缓冲时锁定控制，自动重连返回 503。两台模拟器均验证失败页面恢复可操作状态，能使用重试、返回详情及退出按钮。iPhone testLockedBufferFailure 从 12.32 秒手动重试，同一会话三次地址请求，恢复到第 16 秒。iPad mini testLockedBufferReturn 返回详情后从第 12 秒继续，重开使用新会话，恢复到第 15 秒。检查日志 .local-data/apple/lock101phone.log 和 leave101pad.log。仅更新本地测试与文档，沿用 0.99.1（101）。

### 2026-12-20 iOS 304 登录超时恢复

iPhone 18 Pro 模拟器执行 `TEST_RUNNER_WWP_LOGIN_TIMEOUT=1 node --import tsx apps/apple/test-online.mjs -destination 'platform=iOS Simulator,name=iPhone 18 Pro' -only-testing:WWPUITests/OnlineTests/testLoginRecovery`。回环服务接收首次提交后保持无响应，客户端在 90.22 秒断开。等待提示、取消按钮消失，邮箱仍在，登录按钮可直接重试。后续逐次比对测试邮箱和密码，覆盖连接中断、格式和凭据错误、限流、确认失败、切换片库、提交及确认期间取消。最后延迟登录成功，退出后表单清空、服务端活动会话为零。保留 .local-data/apple/cold304.log。仅增加测试，无生产站点请求或签名包变化。

### 2026-12-20 iOS 会员接口联调

304 使用 main 工作区 27bc3a3 及既有修改运行 `WWP_API_ROOT=<主线工作区> node --import tsx apps/native-tests/member-api.mjs --ios 'platform=iOS Simulator,name=iPhone 18 Pro' --repeat-swipe`，另以 iPad Air 11 M2 模拟器 UDID 复测。临时账号从仅浏览切换为电影会员，主线 mock 搜索源在两次 403 后提供新地址。两端各验证同一播放会话内 1、2、3 次取址，实际顺序读取 sample、renewed、final 三个本地路径。暂停截图解码为 10:02、20:05，均与时钟一致。每端 11 次分段读取、12 次诊断、一次登出，无意外接口调用。未连接线上或真实 Notion，未修改主线服务。保留 .local-data/apple/{main304b,mainAir304}.log，首次只更新索引未触发源刷新的 main304.log 可归档。仅更新测试。

301 在 main 工作区 27bc3a3（含既有 server.ts、notion-source.ts 修改）通过本地 BL 联调。member-api.mjs 为另一部短剧分配独立片源，并按授权顺序验证每次播放的首个 Range 请求。iPhone 18 Pro 模拟器使用 --bl --bl-isolation，手动切集再返回，依次读取合并视频、合并视频、第三集、合并视频、另一部短剧、换账号后的合并视频。iPad Air 11 M2 模拟器另加 --bl-autoplay，自动连播，无手动返回，共五次授权。两端均验证频道、搜索、两次登出和零异常接口请求。保留 `.local-data/apple/{blIso301distinct,blAirIso301}.log`，旧检查 blIso301.log 可归档。仅测试工具变动，未更新签名包或生产服务。

在 macOS 设置 WWP_API_ROOT 为待测 API 工作区的绝对路径，运行 `node --import tsx apps/native-tests/member-api.mjs --ios 'platform=iOS Simulator,name=iPhone 18 Pro' --bl`。去掉 --bl 可测试普通电影会员。测试使用临时账号和回环地址，测试后移除临时服务数据。真实 Notion 取址、外网播放和真机仍待验。

本次使用 main 工作区（27bc3a3 加现有未提交修改，含 server.ts 和 notion-source.ts），未改动该工作区。iPhone 18 Pro、iPad mini 模拟器验证 BL 短剧频道、限定搜索、详情和播放，普通电影取址 403。iPhone 另测普通电影会员激活和权限刷新，BL 短剧取址 403。三次均一次成功取址、两次本地媒体范围读取、两次诊断上报、一次退出。仅 POST /api/playback-diagnostic 且返回 202 视为有效诊断。日志见 `.local-data/apple/{bl175c,bl175pad,cin175b}.log`。本轮只改测试，应用源码与 175 快照一致。

### 2026-12-21 Windows 0.82 取址响应中断

取址遇到无 HTTP 状态码的 ResponseEnded 时等一秒，复核账号和取消状态后重试一次。媒体代理自动换址不叠加重试。macOS 上 CatalogChecks --grant-retry 验证一次中断、连续中断、取消、限流、拒绝、换址和注销。test-online.mjs --direct-check --grant-disconnect 搭配 CatalogChecks --direct 实际截断第二次响应，1112 毫秒后再次取址，分段字节与本地样片吻合。

交叉发布 .local-data/windows/v82/WWP，保留 v82-build.log、grant82*.log、.local-data/delivery/WWP-Windows-x64-0.82.zip 和 SHA256SUMS。核对 x64、版本、运行时、549 个文件字节和摘要。保留 0.81 回退，旧构建待归档，Windows 桌面与线上片源待验证。

### 2026-12-20 Windows 0.81 登录确认

登录提交成功后，首次确认 GET 在 10 秒内断线或收到未指定 Retry-After 的 502、503、504 时等待 1 秒重试一次。Mac 上 CatalogChecks --confirmation 用模拟 HTTP 处理器验证断线、503、连续中断、429、指定等待时间、取消和提交失败，均仅提交一次。交叉构建 .local-data/windows/v81/WWP，.local-data/delivery/WWP-Windows-x64-0.81.zip 通过 unzip 校验，摘要见 SHA256SUMS。保留 0.80 回退，Windows 桌面实测待做。

### 2026-12-21 Android 0.89 续播取址中断

读取成功取址响应时遇到提前结束或套接字中断，首次取址和手动重试可延迟一秒补试一次。取消播放会撤销延迟操作，过期地址自动刷新不叠加重试。未改变服务错误、超时和登录策略。

macOS 离线编译 fixture 和 debug，Android API 37 模拟器本地样片验证 test-online.mjs --direct-check 与 android_stream.py --direct，两端均加 --grant-disconnect。续播 00:03 时截断响应，1115 毫秒后重试，播放到 00:07。两端再加 --repeat-disconnect，第二次中断停在手动重试，三秒后点按从 00:03 继续到 00:08。两次均无意外请求。未测实机、线上片源和响应头到达前断线。

保留 .local-data/delivery/WWP-Android-0.89-debug.apk、SHA256SUMS 和 .local-data/android/grant89*.log，APK 版本、签名和摘要通过，保留 0.88 恢复包，历史模拟器日志待归档。

### 2026-12-20 Android 0.88 短剧选集搜索

详情和播放器共用选集搜索，按实际集号精确匹配，支持全角数字、中文集号和多词标题组合。普通列表的 #序号 逻辑保持不变。

macOS 上用 Kotlin 编译 ShortSearch.kt 和 apps/native-tests/ShortSearchChecks.kt，18 项 JVM 用例通过。离线 fixture 和 debug 构建通过，.local-data/delivery/WWP-Android-0.88-debug.apk 已验签并核对版本及 SHA256SUMS。保留 0.87 回退包，.local-data/android/search88.jar 和 search88-build.log 可在验收后归档。

Android API 37 模拟器 fixture 0.88 使用本地样片通过 android_stream.py --direct --bl --switch-shorts --resume-short --next-short --detail-short。输入 7 显示无匹配，删除后恢复四集，#027 精确命中第三行第 27 集，11 秒起播后读到 14 秒。播放器切集、14 秒退出再续播至 17 秒、末集返回上一集、账号切换与频道权限均通过。服务端共六次预期取址，意外请求和活动连接均为零。验收日志 .local-data/android/search88-{ui,server,emu}.log 可归档。中文和全角输入仅做 JVM 验证，Android 实机及线上片源待测。

### 2026-12-20 Android 0.87 音频断开

播放期间监听 ACTION_AUDIO_BECOMING_NOISY，关闭面板、选集或导入字幕时取消待恢复播放，释放引擎时注销。软件解码回退沿用播放意图。macOS 离线构建 fixture 和 debug，API 37 只读模拟器 android_disconnect.py 通过。系统保护广播不允许 shell 发送，fixture 通过限 DUMP 权限的测试广播调用同一接收器。跳转面板内断开后停在 8 秒，主动继续后正常开关面板，再断开停在 12 秒。退出后接收器已注销。实体音频路由和软件解码回退仍待验证。测试动作未出现在 debug APK 的 DEX 中。模拟器和专用 ADB 已停止。

补测 android_caption_disconnect.py，在 API 37 只读模拟器 Downloads 放置覆盖 24 秒样片的 WWPCaptionProbe67.vtt，确认系统 DocumentsUI 位于前台后模拟断开。普通取消继续至 6 秒，断开后取消和选中 WebVTT 均停在 3 秒，字幕文本显示，手动播放后进度继续。保留 .local-data/android/{WWPCaptionProbe67.vtt,caption87b-test.log,caption87-emu.log}，初测 caption87-test.log 可归档。沿用 0.87 fixture，未更改 APK。

保留 .local-data/delivery/WWP-Android-0.87-debug.apk、SHA256SUMS、apps/android/app/build、.local-data/android/disconnect87*.log 和 0.86 回退包。APK 签名及 SHA256 已验证，初次测试超时日志可评估归档。

### 2026-12-20 Android 0.86 登录确认

提交登录成功后，仅首次身份确认 GET 在 10 秒内出现连接中断或无 Retry-After 的 502、503、504 时延迟一秒再试一次。连续失败尝试注销临时会话。API 37 只读模拟器，test-online.mjs --direct-check --confirmation-transport 配合 android_catalog.py --confirmation-transport，截断响应验证两次手动提交、各两次确认、两次注销、无残留会话，第二次无需重输。--login-recovery 回归输入错误、限流、登录过期和 24 秒冷启动通过。0.85 覆盖到 0.86 签名相同、启动成功。实体 Android 和线上登录未测。

保留 .local-data/delivery/WWP-Android-0.86-debug.apk、SHA256SUMS、apps/android/app/build、.local-data/android/login86*.log 和 0.85 回退包。专用模拟器与 ADB 已停止。

### 2026-12-20 Android 0.85 系统媒体音量

共用播放器的右侧滑动和音量键均控制 STREAM_MUSIC，显示实际档位百分比，退出播放器恢复按键流选择，系统媒体音量沿用用户设置。新增 MODIFY_AUDIO_SETTINGS。固定音量设备提示不可调。API 37 只读模拟器 android_volume.py、android_gestures.py 通过。核对系统 15/15、11/15、0、按键与滑动衔接、静音切集恢复、锁定后滑动无效、横屏和亮度回退。测试结束恢复模拟器原音量 5/15。0.84 覆盖安装与冷启动、签名校验通过。无实际音频输出，实体按键、蓝牙和固定音量设备未验。

保留 .local-data/delivery/WWP-Android-0.85-debug.apk、SHA256SUMS、apps/android/app/build、.local-data/android/volume85c* 和 volume85-upgrade.log，0.84 APK 供回退。早期 volume85、volume85b 诊断可评估归档。专用模拟器和 ADB 已停止。

### 2026-12-20 Android 0.84 横滑上限

倍速菜单可设置单次横滑上限 10、20、36 分钟，默认 36，存放在设备本地 playbackGestures 偏好中。API 37 只读模拟器运行 android_stream.py --direct --long-swipe --edge --limits，默认横滑 3→2163 秒，半屏后退 661 秒，切换 10、20 分钟分别从 1502 到 2102、2702 秒，反向回到原位。重开影片仍跳 1200 秒，测试结束改回 36 分钟。两次本地取址，无异常请求。Debug APK 覆盖安装 0.83 并冷启动通过，未测 Android 真机。

保留 .local-data/delivery/WWP-Android-0.84-debug.apk、SHA256SUMS、apps/android/app/build 和 .local-data/android/swipe84*。0.83 供回退，首次重复启动 ADB 的诊断日志可评估归档。模拟器和专用 ADB 已停止。

### 2026-12-20 Android 0.83、Windows 0.80 播放常亮

Android 0.82 模拟器播放期间 mHoldScreenWindow 为空，0.83 根据 Media3 的实际播放状态切换 SurfaceView.keepScreenOn，释放播放器时清除。API 37 只读模拟器 android_display.py 核对片库、播放、暂停、继续、退出、重开、自然结束七个阶段，只有播放阶段持有常亮。0.82 覆盖升级、签名、版本和冷启动通过。Windows 在可见、未最小化、未缓冲且播放进度前进时，最多每五秒调用一次 SetThreadExecutionState(ES_DISPLAY_REQUIRED)，不设置持续请求。macOS 上 .NET 10.0.405 的 CatalogChecks --waiting 及 win-x64 自包含交叉编译、ZIP 检查通过。待 Windows 实机核对系统电源行为，Android 实机未测。

保留 .local-data/delivery/{WWP-Android-0.83-debug.apk,WWP-Windows-x64-0.80.zip} 及 SHA256SUMS，apps/android/app/build、.local-data/android/sleep83*、.local-data/windows/{v80,display80.log,publish-v80.log}。0.82 APK 与 0.79 Windows 包供回退。早期模拟器与编译诊断可评估归档，测试模拟器已停止。

### 2026-12-21 macOS 0.90（91，未覆盖安装）

Mac 与 iOS 共用取址连接中断后等待一秒重试一次的逻辑。Apple Silicon 本机用 MacStream90 执行 test-online.mjs --mac-stream --grant-disconnect，首次播放退出后在续播时中断响应，同一续播会话第二次取址恢复，播完清除进度。--access 验证七种服务错误不加载媒体。iPhone 模拟器 testChapterConnectionLost 回归通过。未测 Intel 真机、真实站点，未变更 iOS 376 交付快照。

保留 .local-data/delivery/WWP-Mac-0.90.zip、SHA256SUMS、.local-data/apple/ 下 mac90-build、mac90-verify、MacStream90 和 mac90*.log。解压验证本地签名、版本、双架构、可执行文件字节及压缩包摘要。未公证，保留 0.89 恢复包，旧构建待归档评估。

### 2026-12-21 iOS 447 与 macOS 0.97（98）登录恢复

将钥匙串暂时无法访问与已过期或缺失分开处理。暂时不可读时保留恢复入口，过期后移除本机失效记录，避免反复提示。iPhone 模拟器 testLockedLoginRetry 仅在 Debug 模拟器本地服务注入一次不可读状态，重试恢复且退出重启无记录。iPad Air 模拟器 testLocalLoginExpiry 使用 10 秒有效期，过期两次重开只在第一次提示。iPhone testRenewedLogin 验证续期后原有效期不再生效。MacStreamChecks97 在 Apple Silicon 上验证跨进程恢复、503 重试、退出后钥匙串项目不存在和默认不保存。未实测物理锁屏、Intel 或正式账号。

.local-data/apple/ 保留 key447.log、localExpiry447.log、renewSession447.log、snapshot447.log、mixed447.log、renewal447.log、WWP-iOS-0.102.46-447、snapshot447-three/max、MacStreamChecks97、mac97*.log、mac97-build 和 mac97-verify。交付目录两组 IPA、源码包与 WWP-Mac-0.97.zip 已校验。Mac 双架构临时签名，未公证。iOS 仅 mini 在线，未覆盖安装，12 月 24 日 21:40、21:44 两组签名到期。保留 446、Mac 0.96 恢复包，历史重复构建待归档评估。

### 2026-12-21 macOS 0.96（97，未安装）

登录页默认关闭「在此 Mac 上保持登录」。选择开启后在本机钥匙串保存带有效期的 HTTPOnly 会话，偏好设置仅记录站点。服务端确认会话后才展示会员内容，网络异常可重试，退出或会话失效时清除。未保存密码或通行码。临时签名版本更换后系统可能再次询问钥匙串访问，跨版本恢复尚未验证。

Apple Silicon 使用本地 HTTP 测试账号和独立偏好域执行 MacStreamChecks96。设置 WWP_MAC_STREAM_RUNNER 指向该程序后运行 node --import tsx apps/apple/test-online.mjs --mac-stream --search-scopes --keep-login，子进程登录退出，父进程读取会话遇到 503 后重试，搜索成功并退出，检查钥匙串记录已移除。去掉 --keep-login 验证默认行为。单独 --mac-stream 验证关闭保存、续播和自然完播清除。iPhone 模拟器 testRestoreDraft 通过。未在 Intel、真实会员服务或安装后的 Mac 图形界面验证。

.local-data/apple/ 保留 mac96-build、mac96-verify、MacStreamChecks96 和 mac96*.log、iosMac96.log。交付 .local-data/delivery/WWP-Mac-0.96.zip 和 SHA256SUMS，解压后主程序字节、临时签名和双架构验证通过，未公证。0.95 保留回退，历史重复测试构建和日志待归档评估。

### 2026-12-21 iOS 446 覆盖升级验证

仅使用专用模拟器、本地 HTTP 样片和测试账号，三次各签发一次登录。实机未安装。升级脚本在启动前严格校验输入签名，临时修改 Assets.car 的负例被拒绝。日常 build 目录的模拟器应用曾因该资源变化导致签名校验失败，使用 446 冻结源码独立重建并核对签名。交付 IPA 两组签名和校验值已复核。打包后仅修改测试和文档。

- iPhone 18 Pro 从 421 升级，首次会话校验模拟 503，重试恢复，正在播放保留 00:10。收起暂停后由我的返回，播放器、关闭后详情和立即终止重开均为 00:16。主动登出后重启回登录页。
- iPad Air 从 421、iPad mini 从 426 升级，普通片库和正在播放不显示专区记录。原 PIN 解锁后从原进度续播。mini 连续输错后的冷却从 29 秒延续到 19 秒。

.local-data/apple/ 中保留 upgrade438-from421.app、upgrade438-from426.app、upgrade446-current.app、共用增量构建目录 upgrade438-build、baseline446.log、loginB421to446.log、pin421to446.log 和 pin426to446.log。初次测试误在我的页查找详情按钮，已改为先断言我的页再切回首页，login421to446.log 作为诊断归档候选。

### 2026-12-21 iOS 446 收起播放时显示进度

普通播放条顶部增加 2 点进度线，供浏览时查看，不拦截点击。辅助功能值提供百分比。有效分集数据使用当前集的时间与长度，普通电影使用文件时长。切文件解绑旧播放器，时长未知或播放中断时隐藏进度。iPad Air 模拟器 testDockAuto 验证第一集从 7% 到 15%，下一集 2%。testMergedBoundary 验证同文件跨到第 5 集后为 00:00、4%。iPhone 模拟器 testDockBufferFailure 验证断流隐藏与重连恢复，两次重试定位 12.331 秒。macOS 通过类型检查。

本地保留 .local-data/apple/ 下的 auto446.log、merged446.log、buffer446.log、dock446.log、dock446/、mac446.log、snapshot446.log、mixed446.log、WWP-iOS-0.102.45-446、snapshot446-three 和 snapshot446-max。两组 IPA 与源码包按 .local-data/delivery/SHA256SUMS 校验通过。签名覆盖四台设备，预检仅 iPad mini 在线，仍为 426。445 保留恢复用，更早的重复构建与诊断日志待归档评估。

### 2026-12-21 iOS 445 进入专区前确认停止播放

普通播放条存在时点击专区先提示会停止播放。取消后可从正在播放返回同一播放器，确认后停止并进入 PIN 页，此时取消 PIN 仍返回普通片库，播放条已关闭。没有播放条时沿用直接验证 PIN 的流程。iPhone 和 iPad Air 模拟器 testDockZone 均通过，取消后进度推进，全程各取址一次，确认后未显示专区分类。macOS 通过类型检查。

本地保留 .local-data/apple/ 下的 zone445.log、zonePad445.log、priv445.log、mac445.log、snapshot445.log、mixed445.log、WWP-iOS-0.102.44-445、snapshot445-three 和 snapshot445-max。两组 IPA 及源码包按 .local-data/delivery/SHA256SUMS 校验通过。签名覆盖四台设备，预检仅 iPad mini 在线，仍为 426。444 保留恢复用，zoneBase444 旧版诊断为归档候选。

### 2026-12-21 iOS 444 辅助字号优先显示播放入口

iOS 辅助字号且可用宽度不足 600 点时，片名独占一行区域并允许换行，海报缩至 80 点宽。辅助字号下先显示播放入口，再显示章节和片单操作。片单标记按实际宽度横排或纵排。iPhone 最大字号 testLargeDock 测试长片名的播放按钮在首屏可点，并检查退出播放后片单标记纵排。iPad Air 模拟器验证片单和同步选集，macOS 通过类型检查。

本地工作集包括 .local-data/apple/ 下的 detailB444.log、detailB444/、shelf444.log、chapter444.log、picker444.log、macB444.log、snapshot444.log、mixed444.log、WWP-iOS-0.102.43-444、snapshot444-three 和 snapshot444-max。两组 IPA 与源码包通过 .local-data/delivery/SHA256SUMS 校验。四台设备签名覆盖，预检仅 iPad mini 在线，仍为 426。保留 443 恢复包，初版 detail444 截图和诊断日志待归档评估。

### 2026-12-21 iOS 443 收起播放时保留集数

播放条在片名和集数放不下一行时，单列集数，时间或传输状态放在下方。图标固定大小，暂停与关闭保留 44 点触控范围，辅助功能标签包含完整片名、集数和状态。iPhone 模拟器最大辅助字号 testLargeDock 复现并验证长片名，iPad Air 模拟器 testDockAuto 验证收起后更新第二集。测试在大字号展开连接设置后滚动查看地址。

本地工作集为 .local-data/apple/ 下的 long443.log、long443/、auto443.log、dock443.log、snapshot443.log、mixed443.log、WWP-iOS-0.102.42-443、snapshot443-three 和 snapshot443-max。两组 IPA 与源码包通过 .local-data/delivery/SHA256SUMS 校验，覆盖四台设备。预检仅 iPad mini 在线，仍为 426。保留 442 恢复包，longDock442、longB442、longC442、longD442 等诊断文件待归档评估。

### 2026-12-21 iOS 442 普通区域共用最近搜索

iPad Air 模拟器 testPlaybackDock 增加收起后在我的页转竖屏、暂停后在搜索页转横屏。五个标签和播放条按钮均可点击，返回时时间从 00:02 推进至 00:13，暂停位置和搜索结果保持，全程取址一次。截图与日志在 .local-data/apple/rotateDock442/ 和 rotateDock442.log。仅测试变更，实机待验。

首页、搜索和发现共享本次普通浏览期间的最近搜索。清空会同步到三个入口，已打开的结果可继续浏览，收起旧结果不会把已清除的词写回来。退出账号后清除，专区记录独立保存在内存中。

iPhone 模拟器验证跨页复用、清除、换账号和单独撤销短剧权限。iPad Air 模拟器验证专区切换、取消 PIN 后的隔离和会员类型变化。macOS 通过类型检查。打包后仅修正权限测试数据与断言，分别使用旧短剧和普通电影两个标识，验证旧短剧仍被过滤。签名快照中的应用源码与工作区一致，测试修订以工作区为准。

本地保留 .local-data/apple/ 下的 WWP-iOS-0.102.41-442、snapshot442-three、snapshot442-max 及 dock442.log、quick442.log、searchC442.log、priv442.log、mixedSearchB442.log、scope442.log、mac442.log、snapshot442.log、mixed442.log。两组签名 IPA 和源码包按 .local-data/delivery/SHA256SUMS 校验。441 保留作恢复版本，历史重复构建和诊断日志待归档评估。

### 2026-12-21 iOS 441 发现换片保留原列表

随机推荐的换一批使用现有下拉刷新逻辑，新结果到达后才替换原列表。请求中禁用重复点击，失败时沿用刷新重试和服务端等待期限。testDiscoverRefresh 在 iPhone 18 Pro、iPad Air 模拟器使用本地接口验证 503 等待 6 秒、旧推荐保留、重试成功、跨标签保持以及 2.5 秒慢响应时旧卡片仍可点击。每轮四次请求的随机种子均不同，返回结果里的 BL、成人条目均未显示。未验证线上推荐的实际重合率。

.local-data/apple 保留 discoverC441.log、discoverPad441.log、mac441.log、snapshot441.log、mixed441.log、WWP-iOS-0.102.40-441 和 snapshot441-three/max。安装包及源码校验值位于 .local-data/delivery/SHA256SUMS。保留 440 回退包，初测 discover441.log、discoverB441.log 为归档候选。

### 2026-12-21 iOS 440 收起后的音频中断

播放条在播放器因音频设备断开、系统中断、定时停止或本集结束而暂停时显示原因和时间。iPhone 18 Pro 模拟器 testDockDisconnect 和 iPad Air 模拟器 testDockInterruption 在收起后通过调试代码发送系统通知，分别显示音频设备已断开和音频中断，已暂停，时间均为 00:04。切换标签后仍暂停，点击播放条的播放按钮后进度推进，提示消失。每轮一次取址。实际耳机、来电和声音输出路径待实机验证。

.local-data/apple 保留 audio440.log、audioPad440.log、mac440.log、snapshot440.log、mixed440.log、WWP-iOS-0.102.39-440 和 snapshot440-three/max。交付包和源码校验值位于 .local-data/delivery/SHA256SUMS。保留 439 回退包，重复构建列为归档候选。

### 2026-12-21 iOS 439 收起播放后的后台切换

testDockBackground 使用本地长样片，未开启画中画。收起并进入「我的」，播放中按 Home，等待 5 秒后恢复应用并点「正在播放」。iPhone 18 Pro 的播放条采样为 00:06，返回后停在 00:08。iPad Air 为 00:05 和 00:07。采样包含系统切换动画，允许 2 秒差值。再次收起、手动暂停后重复上述操作，两端分别保持 00:11 和 00:10。手动继续后进度推进。两台模拟器每轮各取址一次，退出后无残留测试会话。未覆盖实机、画中画或电话中断。

保留 .local-data/apple/bgB439.log、bgPad439.log、preflight439.log，初测 bg439.log 列为归档候选。变更仅涉及测试和文档，使用 439 交付包。

### 2026-12-21 iOS 439 收起播放帮助和辅助功能

「我的」→「播放设置与帮助」→「播放操作」增加收起播放器说明，区分向下箭头、返回箭头和播放条关闭按钮。卡顿说明补充设备速度的含义。「正在播放」的辅助功能值随空状态、播放、播放中断及最近记录变化。播放器退出及收起按钮附操作提示。

iPhone 18 Pro 和 iPad Air 模拟器 testDockResume 验证标签值、进度保存、续播及帮助入口。XCUITest 检查辅助功能属性，真机旁白朗读仍待验证。.local-data/apple 保留 help439.log、helpPad439.log、helpFail439.log、mac439.log、snapshot439.log、mixed439.log、WWP-iOS-0.102.38-439 和 snapshot439-three/max。交付包及源码校验值在 .local-data/delivery/SHA256SUMS。保留 438 升级验证基线，历史重复构建可评估归档。

### 2026-12-21 iOS 438 覆盖升级验证

使用 macOS 上的 Xcode 从已保存的 421、426、438 源码分别构建 Debug 模拟器应用，校验签名和版本。仅使用本地 HTTP 样片、测试账号和模拟器。两组开发签名包覆盖四台实机，preflight438.log 仅确认 iPad mini 实机仍为 426，其余三台离线。未执行实机安装。

- iPhone 18 Pro 421 → 438，test-upgrade-resume.py --restore-unavailable。首次检查返回 503，等待后点重试恢复原登录。升级前保存 00:10，升级后播放至 00:13，退出立即终止再启动恢复 00:14。服务端仅签发一次登录。
- iPad mini 426 → 438，--parent-lock --parent-cooldown。旧 PIN 和剩余等待时间保留，解锁后续播，重新锁定后仍要求 PIN。
- iPad Air 421 → 438，--parent-lock。新增检查确认普通区域「正在播放」显示空状态，无专区观看记录、快捷按钮或播放条。使用原 PIN 解锁后可续播。
- iPad mini 426 → 438，--background-before-upgrade --background-seconds 3。旧版退到后台后覆盖安装。「正在播放」显示原进度 00:10，快捷按钮可见，无残留播放条。续播后立即终止再启动仍保存 00:14。日志 login426to438.log。

.local-data/apple 中 upgrade438-build 用于重建模拟器基线，upgrade438-from421.app、upgrade438-from426.app、upgrade438-from438.app 为签名已核对的测试输入。保留 baseline*-for438.log、login421to438.log、pin426to438.log、pin421to438.log。不要用共享构建目录里的临时副本 upgrade438-current.app 做基线，其 Assets.car 未通过签名校验，列入诊断归档候选。发布包和回退材料不变。

### 2026-12-21 iOS 438 窄屏播放标题

工具栏不足一行时把片名与章节放在第二行。375 点宽 iPhone 13 mini 显示完整四字样片名，1133 点宽 iPad mini 保持单行。两台模拟器通过 testPlaybackDock。收起或打开倍速面板时不注册播放器的空格和方向快捷键。iPhone 18 Pro 模拟器 testRepeatToAutoplay 拖动片尾正常连播。该模拟器 testTapEndAuto、testPlaybackKeys 曾无响应方向键，替代输入实现未改善，已撤回。最终实现 testPlaybackKeys 在重启的 iPhone 13 mini 和 iPad Air 模拟器通过。iPhone 18 Pro 方向键偶发问题和实机键盘待验证。

.local-data/apple 保留 small437Player、small438Player、small438.log、mini438.log、touch438.log、smallKeys438.log、padKeysFinal438.log、auto438.log、keys438.log、mac438.log、snapshot438.log、mixed438.log、WWP-iOS-0.102.37-438 和 snapshot438-three/max。验证专用临时 iPhone 13 mini 已释放，旧诊断录像 auto438Shots 和重复试验日志列为归档候选。保留 437 回退包。交付 IPA、源码及 SHA256SUMS 位于 .local-data/delivery。

### 2026-12-21 iOS 437 收起播放器时恢复片库方向

iPhone 通过播放按钮旋转画面后，收起时恢复片库方向，再展开时恢复视频方向。仅处理播放器主动发起的旋转，iPad 仍在视频内部旋转。testDockOrientation 在 iPhone 模拟器复现收起后窗口保持 874 × 402 的问题。修复后 iPhone 和 iPad Air 模拟器都验证了旋转、收起、跨标签返回及退出，播放时间持续推进，分别取址一次。实机和物理重力感应待验证。

.local-data/apple 保留 rot437.log、rotB437.log、rotPadB437.log、mac437.log、snapshot437.log、mixed437.log、WWP-iOS-0.102.36-437、snapshot437-three 和 snapshot437-max。两份 IPA、源码及 SHA256SUMS 在 .local-data/delivery。保留 436 回退材料。构建数据库锁冲突日志 rotPad437.log 可归档。

### 2026-12-21 iOS 436 从继续观看返回播放器

首页和观看记录的快捷按钮匹配当前影片和当前文件时，显示展开图标并直接返回原播放器。保留暂停状态。关闭后再次点快捷按钮才按保存的时间重新取址。iPhone 和 iPad Air 模拟器 testDockResume 从空记录开始，播放后收起、退出详情并切到我的，暂停在 00:10。通过首页快捷入口返回时仍暂停在 00:10。关闭后从正在播放页核对记录并续播，两个设备分别只取址两次。实机待验证。

.local-data/apple 保留 resumeB436.log、resumePad436.log、mac436.log、snapshot436.log、mixed436.log、WWP-iOS-0.102.35-436、snapshot436-three 和 snapshot436-max。交付包、源码及 SHA256SUMS 位于 .local-data/delivery。保留 435 回退材料，初版诊断记录 resume436.log 列为归档候选。

### 2026-12-21 iOS 435 标签间保留浏览位置

普通区域使用系统 TabView 保留各自的导航栈，底部仍显示自定义五个入口。当前播放器由标签容器外的会话持有。进入 PIN 流程后移除普通区域容器。iPhone、iPad Air 模拟器 testPlaybackDock 检查搜索词和搜索结果跨标签保留、切回原详情、暂停保持和持续播放，两个设备各取址一次。使用本地样片，实机待验证。

.local-data/apple 保留 tabsB435.log、tabsPadB435.log、tabsPadB435Home、tabsPadB435Dock、histPhone435.log、gatePad435.log、mac435b.log、snapshot435.log、mixed435.log、WWP-iOS-0.102.34-435 和 snapshot435-three/max。两份 IPA、源码和 SHA256SUMS 位于 .local-data/delivery。434 保留供回退，早期重复的标签测试日志列为归档候选。

### 2026-12-21 iOS 434 收起播放后的断流恢复

播放条与播放器共用速率读数，缓冲时显示胶片和速度。自动重连失败显示播放中断，可点开播放器重试。iPhone 模拟器 testDockBufferFailure 注入断流和 503，自动和手动重试都从 12.336 秒发起，恢复后再次收起时提示已清除。iPad Air 模拟器 testManualReconnect 验证横屏立即重连、复制排查码和退出，相关按钮明确指定辅助功能区域。实机待验证。

.local-data/apple 保留 failB434.log、padE434.log、mac434c.log、snapshot434.log、mixed434.log、WWP-iOS-0.102.33-434、snapshot434-three 与 snapshot434-max。交付包、源码和 SHA256SUMS 在 .local-data/delivery。保留 433 回退材料，重复的断流诊断记录待归档评估。

### 2026-12-21 iOS 433 从详情返回当前集

收起播放器后，当前影片同一文件的主按钮显示「返回播放」。选章节或重播仍使用指定起点。播放条根据当前文件和短剧时间点显示集名。iPhone 模拟器 testPlaybackDock 验证从详情返回保持暂停和时间点，全程取址一次。iPad Air 模拟器 testDockAuto 验证收起后自动连播，播放条更新为第二集，从详情返回后仍为第二集。两集分别取址一次，均读取到媒体。实机待验证。

.local-data/apple 保留 dock433.log、nextDock433.log、mac433.log、snapshot433.log、mixed433.log、WWP-iOS-0.102.32-433、snapshot433-three 和 snapshot433-max。.local-data/delivery 保留两组 IPA、源码与 SHA256SUMS。432 可用于回退对照，旧诊断日志待归档评估。

### 2026-12-21 iOS 432 收起播放与横屏详情

普通影片点向下箭头收起，底部播放条可暂停、继续、关闭。点播放条或「正在播放」返回同一个播放器。返回箭头结束播放。没有活动影片时中间入口显示最近播放。专区影片不允许收起到普通界面。Home、搜索、正在播放、发现、我的替代原导航，本地片库入口隐藏。iPad 宽窗口采用海报和内容双栏，分屏窄窗口回退到单栏。

模拟器 testPlaybackDock 在 iPhone 和 iPad Air 上检查布局、切换标签后的时间推进及暂停保持，服务端只收到一次取址。testDockReplacement 在 iPad Air 上退出详情再返回，改播另一部影片后从播放条关闭，两次取址对应不同影片。验证使用本地样片。iPhone 模拟器 testParentGate 通过，记录见 histPhone432.log。实机待验证。

.local-data/apple 保留 dockC432.log、dockPadC432.log、swap432.log、dockB432Dock、dockPadB432Detail、mac432b.log、snapshot432.log、mixed432.log、WWP-iOS-0.102.31-432 与 snapshot432-three/max 两组签名目录。交付包及源码快照在 .local-data/delivery，校验值见 SHA256SUMS。保留 421、426 实机基线及 350 签名恢复材料。历史构建和重复诊断日志列为归档候选，未清理。

### 2026-12-21 iOS 431 传输速率

延迟到达的播放日志按采样时段计算速率，设备流量标为「设备 ↓」。ProgressChecks 校验 3 秒 6 MB 的样例，并修正工作条目测试数据的解码。.local-data/apple 保留 progressB431.log、ProgressChecksB431、speedC431.log、snapshot431.log、mixed431.log、snapshot431-three/max 与 WWP-iOS-0.102.30-431。交付材料保存在 .local-data/delivery。

### 2026-12-21 iOS 430 定位中手动重连

手动重连与定位超时共用跳转诊断，保留起点、最新目标、播放器时钟、目标是否有数据、操作方式、播放状态和等待秒数。iPhone 18 Pro 模拟器 testPausedScrubReconnect 连续拖动后重连停在 43:35，iPad Air 模拟器 testPausedSwipeReconnect 横滑重连停在 36:03。均记录等待 9 秒、未缓冲。iPhone testPausedReplacementTimeout 自动超时记录 15 秒，恢复至 36:03。三项均核对画面编码秒数。macOS arm64 类型检查通过。

.local-data/apple 保留 drag430.log、swipe430.log、auto430.log、mac430.log、snapshot430.log、mixed430.log、snapshot430-three、snapshot430-max 和 WWP-iOS-0.102.29-430，.local-data/delivery 保留签名 IPA、源码 ZIP 和 SHA256SUMS。四台签名覆盖通过，只有 mini 实机在线读回 426。未安装，旧诊断与构建可归档，未删除。

### 2026-12-21 iOS 429 手动重连排查码

用户点击立即重连或重新获取地址时，在取消旧任务前写入本机排查码，保留最近三次中断。manualReconnect 记录原尝试序号、触发该次尝试的方式、文件位置、适用时的集内位置、等待阶段和秒数，不添加片名、地址或系统错误原文。服务端沿用原有重试事件。iPhone 18 Pro 模拟器 testManualReconnect 验证 12 秒断流后播放器和详情页复制内容一致，iPad Air 模拟器 testSlowGrant 验证重新取址记录。macOS arm64 类型检查通过。

.local-data/apple 保存 manual429.log、grantAir429.log、mac429.log、snapshot429.log、mixed429.log、snapshot429-three、snapshot429-max 和 WWP-iOS-0.102.28-429。.local-data/delivery 保存两份签名 IPA、源码 ZIP 和 SHA256SUMS。签名覆盖四台，421 和 426 归档校验通过，仅 mini 在线读回 426。未安装，旧构建及诊断列为归档候选，未删除。

### 2026-12-21 混合版本升级核验

428 冻结后，工作树 verify-ios-delivery.py 的 --check-before-upgrade 和 renew-ios.py 的 --rehearse 可在 --upgrade-from 0.102.20 421 后追加 --model-baseline iPad19,1 0.102.25 426。机型须唯一选中且不能重复指定。各组检查对应旧包的签名身份、钥匙串组和设备覆盖，再统一核对当前安装版本。离线或无法核实仍返回 2。仅适用于 macOS 与 Xcode。

Mac 上 test_ios_delivery.py 19 项通过。使用当前描述文件的本地临时重签覆盖四台，无新交付。两组旧包签名核对通过，三台离线，mini 初次读回 426 后复查不可用，完整在线核验未通过。没有更新的本地描述文件。记录见 .local-data/apple/mixed428.log、mixedB428.log、rehearseMixed428.log、rehearsePackages428.log。旧诊断可归档，未删除。

### 2026-12-21 iOS 428 专区历史列表切换应用

扩展 testParentGate，混合会员实际播放本地专区短剧并重启应用，普通片库和其他专区没有该续播卡片，解锁原专区后可打开全部观看记录。停留在记录列表时进入切换器，截图中 WWP 卡片遮黑。返回 PIN 页和取消解锁后的普通片库均无该记录、快捷续播及全部记录入口。重新解锁原专区后，续播卡片和历史列表项均恢复。

iPhone 18 Pro 模拟器从播放页进入后台，iPad Air 模拟器使用 TEST_RUNNER_WWP_LOCK_FROM_PLAYER=1 从播放器退出专区。两端均通过，日志和截图见 .local-data/apple/histPhone428.log、histAir428.log、histPhone428Private、histAir428Private。只扩充测试和文档，未重新打包。

### 2026-12-21 iOS 428 专区搜索时切换应用

testPrivateSearchSwitcher 在混合会员专区先确认搜索，清空并验证已生成最近搜索，再输入相同词保持输入焦点和匹配结果，实际打开系统切换器后返回。iPhone 18 Pro、iPad Air 模拟器截图中 WWP 卡片遮黑。返回先要求 PIN，未显示区域选项、搜索框或匹配项。取消后普通界面无专区搜索词和最近搜索，再次进入仍要求 PIN。未发起视频取址，无剩余登录会话。本例未创建播放历史。

.local-data/apple/searchC428.log 和 searchAirC428.log 为通过记录。switchSearch428、switchSearchB428、searchAir428 初测日志及导出截图可归档，未删除。仅改测试与文档。

### 2026-12-21 iOS 428 重连上限验证

testBufferRetryLimit 用 144 秒本地样片分三次阻断传输。iPhone 18 Pro 和 iPad Air 模拟器在第 19 秒、69 秒缓冲超时后自动重连。第三次停在 01:58，重试按钮保留该时间，手动点击后分别推进至 02:03、02:02。同一会话取址四次，诊断顺序为自动、自动、手动，未出现第五次取址。记录见 .local-data/apple/third428.log、thirdPad428.log。仅更新测试与文档，未打包安装。

### 2026-12-21 iOS 428 第二次断流

iOS 每次取址后重新累计播放进度向前且无待定位目标的一秒轮询次数。自动恢复后累计达到 30 次，再发生 bufferTimeout 时本轮允许额外自动取址一次。手动重试开始新一轮。未放宽加载超时、地址拒绝和定位失败限制。

本地 96 秒样片限流测试，iPhone 18 Pro 模拟器 testSecondBufferTimeout 在 12.32 和 61.77 秒两次自动恢复，推进至 01:05。iPad mini 模拟器 testBriefBufferRecovery 在 12.32 秒自动恢复，29.52 秒再次停顿后保留手动重试入口，点击后推进至 00:32。均为同一会话三次取址。macOS arm64 类型检查通过。未验证真机真实网络。

.local-data/apple 保留 twice428.log、shortBuf428.log、mac428.log、snapshot428*.log、snapshot428-three、snapshot428-max、WWP-iOS-0.102.27-428。.local-data/delivery 保留两份签名 IPA、源码 ZIP 和 SHA256SUMS。签名覆盖四台，iPad mini 读回 426，其余三台离线，未安装。旧构建与诊断可归档，未删除。

### 2026-12-21 iOS 427 断流暂停后退出续播

testExitPausedBuffer 在 iPhone 18 Pro 和 iPad mini 模拟器用本地样片模拟断流。出现立即重连后双击暂停并退出，详情显示继续观看 00:12。再次点播前旧媒体挂起请求数为零，播放器从已保存位置继续至 00:15。服务端观察到两个独立会话，各取址一次，无重试。日志见 .local-data/apple/exitBuf427.log、exitPad427.log。仅修改测试和文档，未重新打包。

### 2026-12-21 iOS 427 断流期间手动暂停

testPauseMidstreamBuffer 在 iPhone 18 Pro、iPad mini 模拟器播放本机 96 秒样片，服务端停传 29 秒。出现立即重连后双击暂停，提示消失，服务端恢复传输后仍保持暂停；再次双击才继续。两端均收到 loadstart、playing、stalled、recovered，仅取址一次，无 retry。最终日志 .local-data/apple/pauseBufB427.log 和 pausePadB427.log。首轮 pauseBuf427.log、pausePad427.log 的服务端未收集该用例的取址事件，留作诊断，可归档。只改测试，无重新打包或安装，未访问真实片源。

### 2026-12-21 iOS 427 亮度和音量恢复按钮

最大辅助字号下，426 竖屏音量百分比和亮度按钮被截断。427 复用撤销按钮的自适应文字布局，窄屏静音时保留独立的恢复声音图标。iPhone 18 Pro、iPad mini 模拟器 testLargePlaybackLevels 通过，检查恢复后再次滑动的数值、静音与亮度按钮独立可点，并核对两组截图。模拟音量未覆盖真机音频路由。macOS arm64 类型检查通过。

.local-data/apple 保存 levels426、levelsB426、levels427、levelsMini427 日志与测试附件、mac427.log、snapshot427*.log、snapshot427-three、snapshot427-max 和 WWP-iOS-0.102.26-427 构建目录。.local-data/delivery 保存两份 IPA、源码 ZIP、SHA256SUMS。四台设备按各自已安装版本预检通过，未安装 427。旧诊断和构建列入归档候选，未删除。

iPad mini（iPad19,1）按用户新要求从 177 覆盖安装 426，签名身份和钥匙串组匹配，设备读回见 .local-data/apple/snapshot426-mini-installed.log。未启动或检查登录。

### 2026-12-21 iOS 426 大字号撤销时间

425 在 iPhone 最大辅助字号竖屏显示“撤销 · 0…”。426 按可用宽度选择带图标、纯文字、缩放文字，保留完整朗读标签和最小 44 点点击区域。testLargeTextScrubber 在 iPhone 模拟器暂停后点按、按住拖动并松开。竖屏从 30:12 回拖至 12:03，横屏从 15:07 拖至 45:19，手动核对预览截图，自动解码松手后的画面并比对时间和滑块。macOS arm64 类型检查通过。

本机 .local-data/apple 保留 drag425/426 日志与横竖屏截图、mac426.log、snapshot426*.log、snapshot426-three、snapshot426-max 和 WWP-iOS-0.102.25-426 构建目录。.local-data/delivery 保留两份签名 IPA、源码 ZIP 和 SHA256SUMS。签名及升级预检通过，三台实机仍为 421。旧构建与诊断可归档，未删除。

### 2026-12-21 iOS 425 横屏登录提示

紧凑高度下，导航栏下方显示登录状态、错误说明和唯一的倒计时，提示字号上限为 xxxLarge。iPhone 18 Pro 模拟器最大辅助字号 testLandscapeRelogin 复现 424 错误被底栏遮住，425 取消慢请求、重试遇到 429、等待 8 秒后无须重输即可登录。iPad Air 与 iPhone 的 testRestoreCooldown 验证恢复登录的 429 和 503 等待跨重启保留，工作树追加手机横屏倒计时唯一性检查通过。使用本地 HTTP，macOS 仅类型检查。三台实机预检仍为 421，未安装。

.local-data/apple 保留 wideHold424Hold、wideHold425Hold 对比截图、wideHold425final.log、holdAir425.log、holdPhone425.log、mac425.log、snapshot425*.log、snapshot425-{three,max} 和 WWP-iOS-0.102.24-425。交付目录 .local-data/delivery 保留源码、两个签名 IPA、SHA256SUMS 及 421 回退包。早期诊断、旧构建为归档候选，未删除。

425 补测：iPhone 模拟器最大辅助字号 testLargeTextScrubber 使用独立的一小时带时间码样片，暂停后竖屏点击进度条中点，再横屏点击四分之一处。核对合并时间标签、滑块值和全屏截图解码的秒数，旋转截图先校正方向。最终记录 .local-data/apple/scrubD425.log，之前三轮诊断和截图列为归档候选，未删除。本轮仅更新测试，未重新打包或安装。

### 2026-12-21 iOS 424 横屏登录操作

iPhone 18 Pro 模拟器最大辅助字号下，423 横屏退出账号后首屏看不到登录按钮。424 在紧凑高度下把登录与取消登录放到导航栏左侧，保持等待期限与输入校验。testLandscapeRelogin 验证退出后再次输入通行码，取消慢请求并直接重试，两次登录均正常退出。testLargeSlowGrant 验证从横屏重新取址、续播至退出登录，无需转回竖屏。iPad Air 模拟器 testLoginRecovery 覆盖失败保留输入、等待及取消。均为本机 HTTP 测试，macOS 仅类型检查。三台实机仍为 421，仅升级预检。

.local-data/apple 保留 wideLogin423Login、wideLogin424Login 截图、wideLoginCancel424.log、grantLarge424.log、loginAir424.log、mac424.log、snapshot424*.log、snapshot424-{three,max} 与 WWP-iOS-0.102.23-424。交付目录 .local-data/delivery 保留签名 IPA、源码、SHA256SUMS 及 421 回退包。早期登录诊断与旧构建为归档候选，未删除。

### 2026-12-21 iOS 423 等待片源时的速度读数

422 在最大辅助字号横屏时速度读数被截为“设备 ↓ 1…”。423 使用同字体预留宽度并允许窄屏缩放，iOS 速度字号上限为辅助字号第二档。iPhone 18 Pro 模拟器 testLargeSlowGrant 截图完整显示“设备 ↓ 17.1 KB/s”，该值为设备接收速度。iPad Air 常规字号 testSlowGrant 通过。本地 HTTP 取址延迟 24 秒，分别取消退出与重取前的旧请求，从约 3.8 秒续播。macOS 仅类型检查。三台实机升级预检仍为 421，未安装。

.local-data/apple 保留 grantLarge422Transfer 和 grantLarge423bTransfer 截图、grantLarge423b.log、grantAir423.log、mac423.log、snapshot423*.log、snapshot423-{three,max} 与 WWP-iOS-0.102.22-423。交付目录 .local-data/delivery 保留源码、两个签名 IPA、SHA256SUMS 及 421 回退包。grantLarge422End 录像与早期诊断为归档候选，未删除。首次横屏退出测试未找到登录按钮，复测先转回竖屏完成退出。

### 2026-12-21 iOS 422 大字号播放失败页

421 最大辅助字号下横屏说明截断，竖屏与标题重叠、返回按钮逐字折行。422 为顶部工具栏留出空间，失败页上限为辅助字号第二档，底部按钮按宽度换行，内容超高可以滚动。iPhone 18 Pro 模拟器 testLargeFailureLandscape 对比旋转稳定后的横竖屏截图，四个按钮均可点且在窗口内，36:03 回退到 00:03，画面与时钟同步。iPad Air 模拟器 testPausedReturnBeforeFailedSwipe 通过。均使用本地 HTTP 样片。macOS 仅类型检查通过。三台实机升级预检仍为 421，未安装。

.local-data/apple 保留 failureLayout421c* 和 failureLayout422* 的对比截图与日志、pausedOriginAir422.log、mac422.log、snapshot422*.log、snapshot422-{three,max} 和 WWP-iOS-0.102.21-422。交付目录 .local-data/delivery 保留源码、签名 IPA、SHA256SUMS 和 421 回退包。早期 failureLayout421 和 failureLayout421b 诊断为归档候选，未删除。

### 2026-12-21 iOS 421 首次 PIN 设置超时与实机更新

首次设置 PIN 的授权到期后主动清空两轮输入，收起键盘并提示重新验证。testInitialPINExpiry 在 iPhone 模拟器 420 复现等待后未自动返回验证入口，421 在 iPad Air 模拟器使用真实两分钟期限通过。macOS 14 目标通过类型检查，未运行 Mac 应用。

iPhone 15 Pro、iPhone 18 Pro Max、iPad Air 从 350 覆盖安装，devicectl 逐台读回 0.102.20（421）。跳过 iPad mini。未打开实机账号或影片。开发签名于北京时间 12 月 24 日晚到期。

.local-data/apple 保留 expiryAir421.log、mac421.log、snapshot421*.log（含 installed）、snapshot421-{three,max} 与 WWP-iOS-0.102.20-421。交付目录 .local-data/delivery 保留源码、签名 IPA、SHA256SUMS 及 350 回退包。历史构建与 expiry420.log 为归档候选，未删除。

#### 421 同版本续签演练

macOS 上执行 `python3 apps/apple/renew-ios.py 0.102.20 421 --model iPhone16,1 --model iPhone19,7 --model iPad14,8 --check-installed --rehearse`。工作树新增 --check-installed，与 --upgrade-from 互斥，在输出目录发布前验证重签包、源码和每台实机的版本。421 临时重签两包且三台匹配。改用 420 反向测试时两台版本不符、一台查询失败，复测三台均版本不符，两次都阻止通过。17 项工具测试通过。保留 .local-data/apple/renew421*.log。演练使用现有签名，不安装或延长有效期。本机尚无覆盖这三台设备且到期更晚的描述文件。

### 2026-12-21 iOS 420 首次设置 PIN 时撤销临时授权

首次手动登录后可直接设置 PIN 的两分钟授权在应用失去活跃状态时立即失效。登录请求跨越失焦时仍可完成登录，但不能再直接设置 PIN。此时需先验证当前账号。已设置 PIN 的用户仍可使用账号密码重置。

本地 HTTP 测试。iPhone 18 Pro 模拟器 419 在首次设置页打开多任务切换器直接点回，未出现账号验证入口。420 的 testSetupSwitcher 在 iPhone 18 Pro 和 iPad Air 均通过，关闭后再次进入仍要求验证。iPhone testLoginSetupSwitcher 在登录延迟 10 秒期间切换后也要求验证。iPad Air testParentRecovery 验证错误密码、等待后重试、重置及重启。三台实机仍为 350，仅升级预检，未安装。

.local-data/apple 保留 setup420.log、setupAir420.log、slowSetup420.log、resetAir420.log、snapshot420*.log、snapshot420-{three,max} 和 WWP-iOS-0.102.19-420。交付目录 .local-data/delivery 保留源码、两个签名 IPA、SHA256SUMS 与 350 回退包。旧构建与 setup419.log 为归档候选，未删除。

### 2026-12-21 iOS 419 多任务切换时重新锁定专区

iPhone 18 Pro 和 iPad Air 模拟器 iOS 27 上，testPrivateSwitcher 从已锁定控件的专区播放器上滑停住，直接点回 WWP 卡片。418 的卡片均已遮黑，但应用仍属于前台，点回后影片可见。419 在失去活跃状态时停止专区播放，已解锁的专区选择页与内容页重新要求 PIN。普通片库不变。控制中心等短暂失焦也可能要求重新验证。

两端本地 HTTP 样片验证卡片仍为黑色，点回要求 PIN，取消后无专区续播入口。测试使用这两台竖屏模拟器对应的卡片坐标，其他布局需重新核对。iPhone testBackgroundResume 和 Air testPrivateLockedBackground 也通过。尚未验证实体锁屏及控制中心。三台实机仅升级预检，仍为 350。

.local-data/apple 保留 card419、cardAir419 的截图与同名日志、regular419.log、privateLockedAir419.log、snapshot419*.log、snapshot419-{three,max} 和 WWP-iOS-0.102.18-419。交付目录 .local-data/delivery 保留两个签名 IPA、源码快照、SHA256SUMS 及 350 回退包。switch*418 和 card*418 的模拟器截图、录像与诊断记录为归档候选，未删除。

### 2026-12-21 iOS 418 统一撤销与失败回退位置

横滑和进度条拖动传递手势起始时间。撤销、失败后回到跳转前与故障记录共用该位置，避免播放中手指移动时经过的时间导致偏差。未完成定位的连续跳转仍保留最初起点。暂停回退测试在未按播放前退出，验证没有恢复播放事件。

本地 HTTP 时间码样片。iPhone 18 Pro 模拟器 testReturnBeforeFailedSwipe 验证 36:04 对应撤销与回退均为 00:04，1.5 倍速播放到 00:11。iPad Air 模拟器 testPausedReturnBeforeFailedSwipe 从 36:03 回到 00:03，暂停画面和重启后的续播点一致。testUndoPausedSwipe 与 testUndoPlayingScrub 各仅取址一次。实机两台 iPhone 与 iPad Air 仍为 350，未安装，未验证真实片源。

.local-data/apple 保留 origin418.log、pausedOriginAir418.log、undoSwipe418.log、undoScrub418.log、snapshot418*.log、snapshot418-{three,max} 和 WWP-iOS-0.102.17-418。交付目录 .local-data/delivery 保留两个 IPA、源码快照、SHA256SUMS 与 350 回退包。旧版本和 pausedOrigin*417.log 为归档候选，未删除。

#### 专区失败页面重新上锁

工作树 testPrivateBackgroundFailure 在 iPhone 18 Pro 和 iPad Air 模拟器使用本地 HTTP 服务中断两次取址。重试页面切后台再回来要求 PIN，取消后回到普通片库。两处均检查播放器按钮、故障记录入口、专区选项、继续观看入口等未残留。补充片名检查后在 Air 的后台失败及主动退出测试和 iPhone 的媒体挂起测试通过。后者确认重新上锁时未完成的媒体连接归零。尚未验证实体设备锁屏及多任务快照。保留 .local-data/apple/privateFailure418.log、privateFailureAir418.log、privateExit418.log、privateMedia418.log。仅扩展测试，未变更 418 交付包。

工作树 testPrivateLockedBackground 使用本地 HTTP 样片在 418 的 iPhone 18 Pro 和 iPad Air 模拟器通过。取址恢复播放、主动退出专区、重新验证 PIN 并续播，两次均确认控制栏可见且无内置截图、分享截图、画中画与视频投放入口。锁定播放控件后按 Home，返回前台先要求 PIN，取消后无专区续播卡或上次故障入口。两次播放会话分离，未增加取址。保留 .local-data/apple/privateLocked418.log 和 privateLockedAir418.log。未测试系统录屏、截屏、投屏镜像、锁屏播放卡片或多任务缩略图。仅修改测试。

### 2026-12-21 iOS 417 跳转失败后回到原位置

连续定位尚未完成时保留第一次跳转前的播放位置。替换片源失败且允许重试、无需从头播放、位置差至少一秒时，倒计时结束后可选原目标或“回到跳转前”。手动选择才发起新请求，沿用暂停意图，播放器重新就绪后清除备用位置。

本机 HTTP 时间码样片 testReturnBeforeFailedSwipe 在 iPhone 18 Pro 和 iPad Air 模拟器验证横滑至 36:04 后连续超时。分别选回 00:04 和 00:06，保留 1.5 倍速，暂停画面时间码与时钟分别为 11 和 12 秒。iPad Air 的 testPausedManualRecovery 仍能在原目标 36:03 暂停恢复。每轮三次取址后手动发起第四次，零挂起请求。未验证生产网络。两台 iPhone 与 iPad Air 预检仍为 350，未安装，签名于 12 月 24 日晚到期。

.local-data/apple 保留 origin417.log、originAir417.log、paused417air.log、snapshot417*.log、snapshot417-{three,max} 与 WWP-iOS-0.102.16-417。交付目录 .local-data/delivery 保留源码、两份签名 IPA、SHA256SUMS 和 350 回退包。旧构建和诊断日志列为归档候选，未删除。

### 2026-12-21 iOS 416 恢复登录时保留手动输入

手动填写邮箱和密码后再重试恢复，收起表单曾触发系统保存未提交密码的提示。现在先暂存到内存并清空输入框，失败或取消后还原，成功后丢弃。

iPhone 18 Pro 和 iPad Air 模拟器 testRestoreDraft 使用本地 HTTP 验证两次 503、等待 4 秒、取消、重试成功与退出清空。各签发一次登录，检查五次，取消一次，无意外请求。三台实机升级预检仍为 350，未安装。

.local-data/apple 保留 draft416*.log、snapshot416*.log、snapshot416-{three,max} 和 WWP-iOS-0.102.15-416，.local-data/delivery 保留源码、两个签名 IPA 和 SHA256SUMS。早期构建、复现截图和日志为归档候选，未删除。

#### 350 覆盖到 416 的模拟器回归

使用快照 Debug 包与本地 HTTP 样片。iPhone 18 Pro 的 test-upgrade-resume.py 使用 --restart --restore-unavailable --background-before-upgrade --background-seconds 5 --hidden-swipe-after-upgrade --settings-during-playback。首次恢复 503 后重试，只签发一次登录。隐藏控制栏快进、双击暂停、横滑 20 分钟后保存 20:20，重启实播 20:22 到 20:24，反向横滑到 10:24，恢复 36 分钟后示例一致。初次缺键盘提示，重启模拟器后一次未读到 36 分钟选中状态，原因未定。测试增加失败截图和示例断言后全程通过，未改签名包。兼容旧版的示例断言条件另经 Swift 语法检查。

iPad Air 使用 --parent-lock --parent-cooldown，PIN 等待从 29 秒续至 22 秒，旧 PIN 解锁前未显示专区卡片，保留 00:09。两项成功测试均无额外登录、意外请求或遗留会话。保留 .local-data/apple/up416{build,air,limit}.log 与 upgrade350 回退构建，up416.log、up416restart.log 和 fail416 为归档候选，未删除。未在实体设备上执行升级。

#### 自动重连耗尽后重启续播

工作树 testSwipeReplacementLimit 扩展至重启应用后重新播放。416 模拟器 Debug、本机 HTTP 时间码样片。首次横滑定位超时，两个替换片源均无响应，停在第三次取址。返回详情、切后台、终止应用，重开时核对目标位置、旧故障信息清除、新播放会话从第一次取址开始、时钟推进及暂停画面时间码。iPhone 18 Pro 目标 36:03，重开 36:04 至 36:06。iPad Air 目标 36:04，重开 36:05 至 36:07。各登录一次，认证检查两次，取址合计四次，无意外请求或待处理媒体连接。此测试没有确认线上中断原因。

.local-data/apple/limitReopenPersist416.log 和 limitReopenAir416.log 为通过记录。初次使用进程期 Cookie 导致重启停在登录页，limitReopen416.log 为归档候选。仅更新测试与文档，未改 416 交付包。

工作树 testTerminateReplacementLimit 另测失败界面直接终止。416 的 iPhone 18 Pro 与 iPad Air 模拟器在读取重试目标后约 0.02 秒发出 XCUIApplication.terminate()，省略返回详情和主动切后台。两端均从 36:03 的目标重开，首次观察 36:04，推进到 36:06，暂停画面时间码验证通过。各一次登录、两次身份检查、旧会话三次取址、新会话一次取址，无意外请求或挂起媒体连接。使用本地 HTTP 样片，未模拟进程崩溃或断电。保留 .local-data/apple/limitDirect416.log 和 limitDirectAir416.log，未生成新交付包。

工作树 testTerminatePendingSwipe 覆盖定位未结束时再次横滑后直接终止应用。416 的 iPhone 18 Pro 和 iPad Air 模拟器使用本地 HTTP 时间码样片，第一次定位 1:00:10，未收到目标片段时回滑到 1:00:04。重启后详情续播点均为 1:00:04，恢复默认 1 倍速，播放后暂停画面与时钟均为 3612 秒。每端一次登录，两次认证检查，两次独立播放会话各一次取址，重新取址时旧媒体连接为零。保留 .local-data/apple/pendingFrame416.log 和 pendingFrameAir416.log。初次测试误用同进程的 1.25 倍速预期，pendingCold416.log 和 pendingColdAir416.log 为归档候选。未更改客户端或安装包。

### 2026-12-21 iOS 415 恢复登录入口

取消恢复或暂时无法确认上次登录时，先显示恢复说明与重试按钮，等待期间原位显示倒计时。下方保留手动登录。重试时若本机登录信息已无法读取，退出重试状态并提示重新登录。未改变登录保存策略。

iPhone 18 Pro 模拟器 testCancelRestore 验证按钮位置、点击区域及取消后重试。350 到 415 覆盖升级模拟首次恢复 503，等候 8 秒后重试，播放从 00:10 续至 00:13，立即重启保留，服务端只签发一次登录。iPad Air 模拟器 testRestoreCooldown 验证 429 和 503 倒计时跨重启，testRestoreExpiry 验证失效后不再反复恢复。使用本机 HTTP 样片。三台实机仍为 350，仅验证签名和升级条件，未安装。

.local-data/apple 保留 cancel415.log、cool415.log、expire415.log、up415cold.log、restore415.png、snapshot415*.log、snapshot415-{three,max} 和 WWP-iOS-0.102.14-415。交付目录保留源码、两个签名 IPA 和校验清单。旧诊断和调整文案前的 cool415 截图为归档候选，未删除。

### 2026-12-21 iOS 350 覆盖升级到 414

macOS 两台专用模拟器用 350 和 414 的 Debug 应用覆盖安装，均为本机 HTTP 测试账号。未安装实机。运行 python3 apps/apple/test-upgrade-resume.py UDID OLD_APP NEW_APP，旧版路径为 .local-data/apple/upgrade350/build/Build/Products/Debug-iphonesimulator/WWP.app，新版为 .local-data/apple/build/Build/Products/Debug-iphonesimulator/WWP.app（可变，复跑前确认版本）。每次只用以下一组选项。

- iPhone 18 Pro 加 --parent-lock --parent-cooldown，错误 PIN 冷却从 29 秒延续到 22 秒，原 PIN 到期后可解锁，专区从 00:09 续播到 00:16，退出后入口重新锁定。
- iPad Air 加 --restart --hidden-swipe-after-upgrade --settings-during-playback --background-before-upgrade --background-seconds 2。初次未收到键盘提示，重启测试模拟器后通过。保留 20 分钟横滑设置和 00:12 的进度，跳至 20:20 暂停、退出立即重启仍为 20:20。三次像素时间码与时钟一致。
- iPhone 18 Pro 加 --restore-unavailable，升级后首次会话检查返回 503，等待 Retry-After 8 秒后点重试恢复登录。登录一次、检查四次、无提前重试，旧进度 00:10，播放至 00:13 后立即重启保持 00:13。倒计时结束允许手动登录，未输入凭据时普通登录按钮禁用。帮助页版本号最多滚动八次查找。

保留 .local-data/apple/up414pin.log、up414airRetry.log、up414coldFinal.log 和 upgrade414-tests.patch。补丁相对于 414 源码包，含 partial414-timecode.patch 的测试修正，二者不重复应用。初次失败日志、帮助页截图和中间测试补丁为归档候选，未清理。此轮仅更改验证工具和测试。

### 2026-12-21 iOS 414 在线跳转期间截图保护

跳转未确认时保留截图按钮位置，降低亮度并禁用，执行截图前再次检查。iPhone 18 Pro、iPad Air 模拟器 testExitPartialJump 在 HTTP 样片目标处只模拟 1/30 秒缓冲，系统时钟已走到 36:08，进度条、退出续播点和重开请求都在 36:04。重开后截图重新可用，两台从画面读出的秒数与预览时间均为 2170（36:10）。生产片源和实机未测。

414 冻结后发现该测试原样片未编码时间条，像素断言失败。已修复测试脚本，复跑时在 414 源码包根目录应用 .local-data/apple/partial414-timecode.patch。App 和测试 Swift 与快照相同。保留 partial414coded{Phone,Air}.log、snapshot414*.log、snapshot414-{three,max}、WWP-iOS-0.102.13-414 和交付目录源码、双 IPA 与校验清单，旧构建和初次测试日志待归档，未删除。三台实机 350 只读升级预检通过，未安装。

### 2026-12-21 iOS 413 跳转超时排查码

交互跳转超时行增加 via（操作来源）、state（AVPlayer 当时状态）和 age（距最后一次跳转的整秒数）。来源只用固定标签，保留原来的进度和缓冲标志，不复制片名、账户或播放地址。仅更新主动复制的本地文本和帮助，服务端上报未变。playing 不保证画面已更新，age 不等同于网络请求耗时。

本机 HTTP 样片在 iPhone 18 Pro 模拟器验证横滑后播放时超时、断线重取与恢复，iPad Air 模拟器验证暂停横滑超时和恢复，均记录 15 秒且 buffered=no。iPhone 专区恢复后可复制当次排查码，关闭或锁定后无历史入口。未实测生产会员影片。三台 350 只读升级预检通过，未安装，描述文件仍于 12 月 24 日晚到期。

.local-data/apple 保留 diag413.log、diagAir413.log、private413.log、snapshot413*.log、snapshot413-{three,max} 与 WWP-iOS-0.102.12-413。交付目录保留两份 IPA、源码与校验清单，旧构建和诊断为归档候选，未删除。

### 2026-12-21 iOS 412 续期核查

350 与 412 的签名身份及钥匙串组一致，两组有效期分别到北京时间 12 月 24 日 21:40:29 和 21:44:01。macOS 上以手动签名模式请求 Xcode 检查描述文件，两组均因由 Xcode 管理而拒绝手动签名。复查没有更晚本地候选。未启用自动签名更新、注册或安装。三台 350 的重签演练通过，未延长有效期。

412 冻结后仅调整交付检查工具和测试。本地扫描跳过无法解码或结构无效的缓存条目，仅报告数量。包内描述文件与最终设备覆盖仍严格验证。16 项测试通过。可在 412 源码包根目录应用 .local-data/apple/renew412-scan.patch，保留同目录 renew412-{read,check,rehearse}.log。profile-check 构建缓存及旧诊断为归档候选，未删除。脚本测试在 Mac 运行，签名需要 macOS 和 Xcode。

### 2026-12-21 iOS 412 本地片尾暂停

本地与在线共用 AVPlayer.atPlaybackEnd，切换本地文件时清除上一个文件的暂停意图。模拟器 Debug 在暂停后点击队列按钮注入片尾通知，仅在指定测试参数下启用。修复前本地连播切到了第二部，循环自行恢复。修复后 iPhone 18 Pro 与 iPad Air 模拟器均保持暂停、首部影片和 00:23，恢复播放后正常换片或循环。iPhone 在线 HTTP 样片重复快进、后退、恢复播放和自然结束通过，仅请求一次。未测试真实会员片源。

.local-data/apple 保留 local412phone.log、local412air.log、tail412phone.log、snapshot412*.log、snapshot412-{three,max}、WWP-iOS-0.102.11-412，.local-data/delivery 保留源码、两份签名 IPA 和校验清单。local412before.log 与历史构建为归档候选，未删除。两台 iPhone 和 iPad Air 通过 350 只读升级预检，未安装。

### 2026-12-21 iOS 411 主动暂停时的片尾通知

在线播放主动暂停且播放器确实停止时，时钟和待跳位置均须到达片尾（容差 1/600 秒）才接受结束通知。避免自然结束的 250 ms 容差覆盖暂停预留的 100 ms。仅 Debug 模拟器在跳转完成后注入延迟通知。410 未通过，411 的 iPhone 18 Pro 与 iPad Air 均忽略通知，重复快进后仍暂停并可后退。iPhone 再次快进后主动播放，真实结束回到立即播放。Air 在 8 倍速前后跳转后立即暂停，三次滑块与时钟均一致。均用本机 HTTP 样片，未测生产会员影片。

.local-data/apple 保留 tail411phone.log、tail411air.log、tail411resume.log、fast411air.log、snapshot411*.log、snapshot411-{three,max} 和 WWP-iOS-0.102.10-411，.local-data/delivery 保留源码、两份签名 IPA 及校验清单。tail411before.log 和旧构建列为归档候选，未删除。三台实机通过 350 只读升级预检，未安装。

### 2026-12-21 iOS 410 暂停快进到片尾

409 在 24 秒 HTTP 样片暂停、从第 20 秒快进十秒后等待 17 秒，同一集请求两次且时间按钮消失。缓冲区间不含结束点，暂停跳转无法确认落点。410 仅在 iOS 暂停跳到终点时预留 0.1 秒，通知与实际 seek 使用同一位置。iPhone 18 Pro、iPad Air 模拟器 testPausedStepEnd 均停在 00:23，后退至 00:13 仍暂停，每台只请求一次且退出无活动会话。不能据此判定 350 实机中断原因。

iPad Air testLockedNextEpisode 自然换集保持防误触锁。iPhone testSwipeEndAuto 首轮已切第二集，⌘→ 后未按期退出，重启模拟器原样复测通过，外接键盘实机待测。三台 350 只读预检通过，未安装。签名有效期至 12 月 24 日北京时间 21:40 或 21:44。

.local-data/apple 保留 edge410*.log、natural410air.log、playing410retry.log、snapshot410*.log、snapshot410-{three,max}、WWP-iOS-0.102.9-410，.local-data/delivery 保留双 IPA、源码及校验清单。edge409.log、playing410.log、reboot410.log 与旧构建列为归档候选，未删除。

### 2026-12-21 iOS 409 时间按钮轻点与长按

原生菜单在关闭列表后长按时误开时间输入。改为优先识别 0.45 秒长按，弹出两个 44 点的十秒跳转按钮，轻点仍可指定时间或定时。增加辅助功能操作。iPhone 18 Pro 和 iPad Air 模拟器本地样片均通过 testJumpMenu 和 testTimeJump，覆盖关闭列表、前后跳转、再轻点、横屏输入与退出后进度。未实测 VoiceOver 或生产片源。

409 冻结后补充测试，应用代码不变。iPhone 18 Pro、iPad Air 模拟器通过 testPausedStepMenu，本机 HTTP 样片暂停后跳到 0、10、20、10 秒，滑块和时钟一致，取消时间输入后保持暂停，退出重进从 10 至 15 秒之间恢复，两次播放结束后无残留会话。testAutoHideStepMenu 验证本地样片播放时弹窗保留 6 秒，选择后控制栏恢复自动隐藏。源码包根目录可应用 .local-data/apple/step409-tests.patch 恢复新增测试，验证日志为 menu409phone2.log、menu409air.log、idle409phone.log、idle409air.log。

.local-data/apple 保留 jump409final.log、jump409air.log、snapshot409*.log、snapshot409-{three,max}、WWP-iOS-0.102.8-409，.local-data/delivery 保留源码和两个签名 IPA 及校验清单。jump409before、phone、both、pop 日志和旧构建为归档候选，未删除。三台实机仅做 350 升级预检，未安装。

### 2026-12-21 iOS 408 本地回拖后忽略过期片尾通知

已知正时长的本地文件仅在最后 250 ms 内响应同一播放项的结束通知，避免误删进度、循环或换集。未知时长仍由 AVFoundation 判断。模拟器 Debug 用例开启单片循环，播放超过 10 秒后暂停并回退到第 6 秒，再注入同一项的片尾通知。修复前未留在第 6 秒，修复后 iPhone 18 Pro 通过，正常循环也通过。此用例不证明 350 在线中断的原因。

iPad Air 模拟器同样通过回退测试。锁定连播改为自然结束后检查第二集，iPhone 与 iPad Air 模拟器均通过。原用例长按 0.7 秒两次未找到快进菜单，需单独复查。冻结后只改此测试，恢复时可在源码包根目录应用 .local-data/apple/local408-test.patch。保留同目录 local408*.log、snapshot408*.log、snapshot408-{three,max}、WWP-iOS-0.102.7-408 及 .local-data/delivery 的源码、两份签名 IPA 和校验清单。旧诊断与构建列为归档候选，未删除。三台 350 实机通过只读升级预检，未安装。

### 2026-12-21 macOS 0.95（96，未安装）

Mac 在线和本地播放收到结束通知时，已知片长的项目仅在播放到最后 0.25 秒时处理完播。Apple Silicon 上 MacStreamChecks 注入同一播放项回退后的结束通知，旧版未通过，修复后保留当前影片和进度。MacChecks 本地队列暂停在第 6 秒，收到延迟通知后未切集，进度保留。另验正常片尾自动切集、1.5 倍循环、清除完播记录及取址中断重试。使用本地样片和 HTTP 服务，未在 Intel 或真实线上片源验证。

.local-data/apple 保留 mac95-build、mac95-verify、MacChecks95、MacStreamChecks95、mac95-*.log，mac95before* 等历史诊断待归档。.local-data/delivery/WWP-Mac-0.95.zip 和 SHA256SUMS 已验证，解压后临时签名、主程序字节、版本、arm64 与 x86_64 架构通过，未公证。保留 0.94 回退。

### 2026-12-21 iOS 407 回退完成后的延迟片尾通知

时长已知且为正时，即使跳转已确认，收到结束通知也需核对播放时钟已到尾段。保留明确跳至终点的行为。iPhone 模拟器 testLateEndAfterRewind 注入延迟通知，旧版退出，407 明确验证忽略通知并从保存的 00:05 续播。iPad Air 模拟器 testDelayedEndDuringSeek 验证等待目标片段时忽略通知并保留 1:00:10。iPhone testLockedNextEpisode 验证锁定控件、双倍速自然播完后自动进入第二集。仅用本地 HTTP 样片。

.local-data/apple 保留 late407.log、pending407.log、natural407.log、snapshot407*.log、snapshot407-{three,max}、WWP-iOS-0.102.6-407。late407before.log 与历史诊断待归档。.local-data/delivery/WWP-iOS-0.102.6-407-* 两个 IPA 和源码包通过摘要、签名和三台实机从 350 升级预检。签名北京时间 12 月 24 日 21:40、21:44 到期，保留 406 和 350，未安装。

### 2026-12-21 iOS 406 定位期间收到延迟片尾通知

非终点跳转待确认且片长已知时，收到同一播放项的结束通知也需验证时钟已到片尾且缓冲覆盖跳转目标至尾段。iPhone 模拟器 testDelayedEndDuringSeek 本地样片阻塞时注入结束通知，旧逻辑关闭播放器，修复后手动退出并重开恢复到 1:00:10。testRepeatCurrentFile 通过。iPad Air 模拟器 testSwipeEndAuto 初次运行快捷键未结束第二集，底层详情页仍可读。重启专用模拟器后确认第二集退出，详情显示立即播放。工作树 OnlineTests.swift 比 406 源码包多了最后一集退出和详情页断言，其余快照文件比对一致。

.local-data/apple 保留 stale406.log、repeat406.log、end406fresh.log、snapshot406-{three,max}、snapshot406-preflight.log、WWP-iOS-0.102.5-406。snapshot406.log 为重复生成时拒绝覆盖记录。stale406before.log 和其余 end406 诊断待归档。.local-data/delivery/WWP-iOS-0.102.5-406-* 两个 IPA 和源码包已核对摘要、签名、从 350 升级预检。签名北京时间 12 月 24 日 21:40、21:44 到期，保留 405 和 350，未安装。

### 2026-12-21 iOS 405 横滑后缓冲不连续

播放中确认跳转成功与保存进度共用同一判断。时钟推进幅度必须合理，且与目标处于同一缓冲区间。手势控制也在缓冲有缺口时保留原目标。testExitPartialJump 使用本地 HTTP 阻塞片段，在 Debug 模拟器的缓冲判断中补入目标处 1/30 秒区间，时钟由 AVPlayer 驱动。iPhone 18 Pro 卡住时钟 2168.213 秒，退出再开从 2164.313 秒续播。iPad Air 为 2168.133 和 2163.841 秒。首次输入时间用例未触发时钟偏差，改用横滑。未据此推定实机 350 故障原因。

.local-data/apple 保留 partial405.log、airpartial405.log、snapshot405*.log、snapshot405-{three,max}、WWP-iOS-0.102.4-405。partial405before.log 和更早诊断待归档。.local-data/delivery/WWP-iOS-0.102.4-405-* 两个 IPA 和源码包已验证摘要、解压签名及三台实机升级预检。签名北京时间 12 月 24 日 21:40、21:44 到期。保留 404 和 350，未安装。

### 2026-12-21 续签交付目录与原安装基线

renew-ios.py 加 --upgrade-from VERSION BUILD 时，在临时目录完成签名后、交付前，调用 verify-ios-delivery.py 只读检查设备安装版本和旧包身份。两个工具均支持 --baseline-delivery 指定旧版包、源码和 SHA256SUMS 所在目录，省略时使用命令的 --delivery。显式指定后不会回退到其他目录。--upgrade-from 仅适用于旧构建号小于目标的升级。

```sh
python3 apps/apple/renew-ios.py 0.102.3 404 --model iPhone16,1 --model iPhone19,7 --model iPad14,8 --upgrade-from 0.101.49 350 --rehearse
```

macOS 实测临时重签两包，分别与 350 的签名身份和钥匙串组对照，读取三台设备安装版本通过。指定空基线目录时拒绝继续。15 项交付测试通过，包括模拟签名身份不符。保留 .local-data/apple/rehearse404-upgrade.log。演练完成后释放临时包，未安装或延长有效期。Windows 未实测，签名与设备读取依赖 macOS 和 Xcode。

### 2026-12-21 404 开发签名续期演练

仅在装有 Xcode 和可用开发签名身份的 Mac 上，从可信交付目录运行。Windows 需在构建 Mac 执行。工具不注册、不安装设备，不申请新描述文件。演练使用已验证 IPA 内的描述文件，在临时目录重新签名并验证，结束后自动释放临时副本。

```sh
python3 apps/apple/renew-ios.py 0.102.3 404 --model iPhone16,1 --model iPhone19,7 --model iPad14,8 --rehearse
```

Xcode 本地已有更晚描述文件时，用下列命令生成独立目录。每台设备都必须延长有效期，且至少剩 24 小时。按证书和描述文件中较早的到期时间计算。按设备选择最长可用期，沿用旧包和完整签名权限，核对源码摘要、钥匙串访问组和设备覆盖，全部成功后才生成交付目录。输出目录必须不存在。后续再次续签时用 --delivery 指向最近一次交付。安装前另行使用 verify-ios-delivery.py 核对目标设备和安装基线。

```sh
python3 apps/apple/renew-ios.py 0.102.3 404 --model iPhone16,1 --model iPhone19,7 --model iPad14,8 --output .local-data/delivery/renewed-404
```

macOS 实测两个包演练通过，13 项交付检查测试通过。当前三台都无更晚候选，正式路径拒绝生成交付目录，未验证真正延长有效期后的设备安装。保留 .local-data/apple/rehearse404.log、renewal404-checked.log、renewal404-candidate.log、原始 404 与 350，旧检查日志待归档。工作树新增续签工具由后续源码快照收录。

### 2026-12-21 iOS 404 连续手动重连保留暂停

新播放器取址或等待目标片段期间再次重连，沿用本次加载前的暂停意图。testPausedDoubleReconnect 通过 AVPlayer.pause() 模拟外部暂停，跳至 1:00:10，前两个地址均挂起目标片段，连续两次手动重连。403 在 iPhone 模拟器自行播到 1:00:16。404 在 iPhone 18 Pro、iPad Air 模拟器均保持 1:00:10 和 1.25 倍速，点击播放后继续。同会话共三次取址，两次手动重试均为 3610 秒，退出无挂起请求。未用实体遥控器和线上片源。

.local-data/apple 保留 twice404.log、airtwice404.log、snapshot404*.log、snapshot404-{three,max}、WWP-iOS-0.102.3-404，twice404before.log 与更早诊断待归档。.local-data/delivery/WWP-iOS-0.102.3-404-* 两个 IPA 和源码包已核对 SHA256SUMS、解压签名及三台实机从 350 升级预检。签名北京时间 12 月 24 日 21:40、21:44 到期，保留 403 和 350，未安装。

### 2026-12-21 iOS 403 缩短续播片段阻塞等待

首次从非零时间播放与手动、自动重连共用目标片段缓冲检查。定位最多等待 15 秒，媒体加载和定位合计上限 30 秒。本地 HTTP 样片在 1:00:10 续播时挂起该段，iPhone 18 Pro 模拟器 testResumeBlockedRange 从点击到进度推进，402 约 32 秒，403 为 16.9 秒。服务端确认新播放会话自动重试一次且保留目标。iPad Air 模拟器 testExitResumeBlockedRange 退出后无挂起请求，续播点未变。iPhone testSegmentedRateRestore 通过。耗时是单次模拟器测试，线上待验证。

.local-data/apple 保留 resume403.log、airexit403.log、seg403.log、snapshot403*.log、snapshot403-{three,max} 和 WWP-iOS-0.102.2-403，resume403before.log 和历史诊断待归档。.local-data/delivery/WWP-iOS-0.102.2-403-* 两个 IPA 和源码包已核对 SHA256SUMS、解压签名及三台实机从 350 升级预检。签名北京时间 12 月 24 日 21:40、21:44 到期。保留 402 和 350，未安装。

### 2026-12-21 iOS 402 手动重连时等待目标片段

非零位置手动重连也在定位 15 秒、总加载 30 秒范围内等待目标缓冲。iPhone 18 Pro 模拟器 testManualReplacementRange 复现旧版手动重连后控件出现但进度未推进，修复后第二次取址为手动，目标范围超时，第三次自动取址沿用 36:04，恢复 1.5 倍速。iPad Air 模拟器 testExitManualRange 在第二次取址期间退出，详情显示继续观看 36:03，服务端共两次取址，未遗留媒体请求。测试使用本地 HTTP 样片。

.local-data/apple 保留 manual402.log、airexit402.log、snapshot402*.log、snapshot402-{three,max} 和 WWP-iOS-0.102.1-402，manual402before.log 及更早诊断待归档。.local-data/delivery/WWP-iOS-0.102.1-402-* 两个 IPA 和源码包已核对 SHA256SUMS、解压签名和三台实机从 350 升级预检。签名北京时间 12 月 24 日 21:40、21:44 到期，保留 401 和 350，未安装。

### 2026-12-21 iOS 401 换址后目标片段持续阻塞

自动重试定位非零进度时，在定位开始 15 秒、媒体加载开始 30 秒两个期限内等目标位置有实际缓冲。交互定位超时后的新地址若只能读取片头，定位超时也可使用最后一次自动重试。保留原目标、暂停状态和三次取址上限。

iPhone 18 Pro 模拟器 testSwipeReplacementRange 中，旧版换址后控件已可用但时钟 4 秒无推进。修复后服务端验证前两次定位超时，两次自动重试均指向 2164.290 秒，仅第三次恢复。测试同时识别独立尾段请求和单次读取中途阻塞。iPad Air 模拟器 testPausedReplacementTimeout 验证暂停、恢复画面和继续播放。均用本地 HTTP 样片，尚未验证线上片源。

.local-data/apple 保留 range401repeat.log、airpause401.log、snapshot401*.log、snapshot401-{three,max} 和 WWP-iOS-0.102.0-401。range401before.log 和 range401.log 为修复前及测试计数修正前记录，待归档。.local-data/delivery/WWP-iOS-0.102.0-401-* 两个 IPA 和源码包通过 SHA256SUMS、解压签名和三台实机从 350 升级预检。签名北京时间 12 月 24 日 21:40、21:44 到期，未安装。保留 400、350 回退。

### 2026-12-21 iOS 400 交互定位超时记录

复制播放编号时，seekTimeout 行的 @ 表示目标，from 表示本轮第一次跳转前的应用进度采样，clock 是超时报告时 AVPlayer 时钟，buffered 指目标是否在已缓冲区间内。时钟不能证明已显示对应帧。新增字段只在本地复制的记录中出现，沿用三条上限和本机剪贴板十分钟有效期，服务端接口不变。

iPhone 18 Pro 模拟器 testSwipeReplacementTimeout 目标 36:04，时钟 36:27，目标未缓冲，第三次取址恢复。iPad Air 模拟器 testSwipeReplacementLimit 同目标时钟 36:28，连续失败后停在三次取址，手动重试保留 36:04。均为本地 HTTP 样片，不能据此认定 350 线上中断原因。

.local-data/apple 保留 diag400.log、airlimit400.log、snapshot400*.log、snapshot400-{three,max} 和 WWP-iOS-0.101.99-400。交付 .local-data/delivery/WWP-iOS-0.101.99-400-* 两个 IPA 和源码包，SHA256SUMS、解压签名与三台实机从 350 升级预检通过。签名北京时间 12 月 24 日 21:40、21:44 到期，尚未安装。保留 399、350，旧构建和日志待归档。

### 2026-12-21 iOS 模拟器 350 → 399 覆盖升级

iPhone 18 Pro 和 iPad Air 运行 test-upgrade-resume.py --parent-lock，均只登录一次，升级前短剧续播标签 00:09，升级后旧 PIN 可用，播放时钟到 00:15（本集起点为文件第 3 秒）。iPhone 增加 --parent-cooldown 验证错误五次的冷却从 29 秒延续至 22 秒。工作树 testParentUpgrade 新增 391 起的播放器上锁检查，iPad Air 完整验证退出专区后无敏感内容和续播入口，再次进入要求 PIN，取消返回普通片库仍隐藏，最后注销且无意外请求。

本地 .local-data/apple/upgrade350 和 upgrade399/current.app 保留模拟器基线，overlayCool-399.log、overlayAirRelock-399.log 为通过记录。首次 overlayAirLock-399.log 的测试误用编辑 PIN 页取消按钮，待归档。此次只改测试和文档，未替换 399 签名交付物，未操作实体设备。

### 2026-12-21 iOS 399 手动重试保留外部暂停

定位超时前播放器已暂停时，连续换址失败后的手动重试沿用暂停状态。播放恢复后再故障时重新判断。testExternalPauseManualRetry 在模拟器以 AVPlayer.pause() 模拟外部暂停，跳过应用内通知，模拟零秒定位超时并在本地服务器挂起两次换址后的媒体请求。修复前 iPhone 自动起播，修复后 iPhone 18 Pro、iPad Air 均验证第四次取址为手动、同会话、零秒、1.25 倍速、保持暂停及点击播放后恢复。未使用实体遥控器或线上片源。

.local-data/apple 保留 manual399before.log、manual399.log、airmanual399.log、snapshot399*.log、snapshot399-{three,max} 和 WWP-iOS-0.101.98-399。交付 .local-data/delivery/WWP-iOS-0.101.98-399-* 两个 IPA 和源码包，SHA256SUMS、解压签名与从 350 升级预检通过。签名北京时间 12 月 24 日 21:40、21:44 到期。未安装，保留 398 和 350，旧构建与诊断待归档。

### 2026-12-21 iOS 398 暂停回到零秒后的换址超时

暂停换址在零秒也等待媒体就绪，15 秒后超时。主动定位超时后的第一次替换加载超时，允许最后一次取址，零秒与非零位置共用同一上限。testPausedZeroReplacement 在 iPhone 18 Pro、iPad Air 模拟器注入零秒定位超时，HTTP 样片挂起第二次媒体请求，检查取消、两次自动重试位置为零、第三次恢复、暂停和 1.25 倍速保留，点击播放后时钟前进。未验证真实片源或复现 350 的网络环境。

.local-data/apple 下保留 zero398.log、airzero398.log、snapshot398*.log、snapshot398-{three,max}、WWP-iOS-0.101.97-398。交付 .local-data/delivery/WWP-iOS-0.101.97-398-* 两个 IPA 和源码包，SHA256SUMS、解压签名及三台设备从 350 升级预检通过。签名北京时间 12 月 24 日 21:40、21:44 到期。未安装，保留 397 和 350，旧诊断和构建待归档。

### 2026-12-21 macOS 0.94（95，未安装）

在线播放器主动回到首秒内清除旧续播点。系统定位只在活动会话、播放器就绪且未等待或失败时判断回退。Apple Silicon 本地 HTTP 样片验证 AVPlayer 定位零秒、手动定位 0.5 秒、恢复写入、自然结束、断开取址重试和 1.5 倍循环。本地队列和循环通过。复测先回退后循环时发现控制栏隐藏后仍能读到按钮坐标。MacStreamChecks 现在检查可见性，隐藏时通过测试通知调用同一个悬停处理函数，再用窗口鼠标事件切换循环。原顺序通过，保留 1.5 倍速并正常结束。未验证物理鼠标进入，未更换交付包。测试程序 MacStreamChecks94reveal、mac94reveal-build 和 mac94reveal-*.log 留在 .local-data/apple，probe、hover、render 的诊断产物待归档。

.local-data/apple 保留 mac94-build、mac94-verify、MacChecks94、MacStreamChecks94 和 mac94-*.log。交付 .local-data/delivery/WWP-Mac-0.94.zip 与 SHA256SUMS。解压比对主程序、双架构及临时签名通过，未公证。保留 0.93 回退，旧构建待归档。Intel 和线上片源未实测。

### 2026-12-21 Windows 0.83 回到片头后退出

在线影片主动定位到首秒内时清除本集本地续播点。普通采样为零保留旧记录。书签使用统一定位逻辑。macOS 上 CatalogChecks 的 episodes、waiting、bookmarks、grant-retry 通过。Windows 桌面操作和线上播放待实测。

本地保留 .local-data/windows/v83/WWP、v83-*.log、.local-data/delivery/WWP-Windows-x64-0.83.zip 与 SHA256SUMS。交叉发布后核对 x64、版本、549 个文件内容及摘要。保留 0.82 回退，更早产物待归档。

### 2026-12-21 Android 0.90 回到片头后退出

在线影片实际播放后，用户主动定位到首秒内再退出会清除旧续播点。启动时的零位置仍不覆盖历史。macOS 离线构建 fixture 与 debug，在 API 37 手机模拟器使用本地测试服务 --direct-check 和 android_stream.py --direct --rewind-zero，0.89 从 00:03 续播到 00:05 后回到 00:00 仍保留旧入口，0.90 返回立即播放。双端 --grant-disconnect --repeat-disconnect 回归连续两次取址中断后停在 00:03，手动重试推进至 00:08。未测 Android 实机和线上片源。

保留 .local-data/delivery/WWP-Android-0.90-debug.apk、SHA256SUMS 和 .local-data/android/rewind90-*.log。核对包名、版本、签名与归档摘要，签名证书与 0.89 相同。保留 0.89 回退包，旧构建日志及本次 before 日志待归档评估。

### 2026-12-21 iOS 397 重启后同步本集时间

缺少当前登录的章节表时，使用已存的文件位置和本集位置反推起点。仅对相同文件、作品、时长和非空集名生效，旧采样必须位于集内且新位置不能越界。未改存储格式、播放地址和站点进度。iPhone 18 Pro 模拟器 testRestartSyncedIntro 在重启时由本地服务将进度从文件第 9 秒更新至第 15 秒，396 显示 00:15，397 正确显示 00:12 / 00:21。iPad Air 模拟器 testRelabeledIntro 改为第 2 集后保留文件时间 00:15 / 00:24。两项各登录一次，重启自动恢复会话，重新输入专区 PIN，仅一次详情请求，无播放授权请求或进度上传。

保留 .local-data/delivery/WWP-iOS-0.101.96-397-*、SHA256SUMS、.local-data/apple/ 下 WWP-iOS-0.101.96-397、snapshot397*、restartIntro397.log、relabel397.log 和 350 回退包。已签名且三台实机预检通过，未安装。restartIntro396.log 与较早构建待归档评估。

### 2026-12-21 iOS 396 同步单集片头偏移

本次登录已加载过详情的短剧，即使文件只有一集也保留章节边界。iPhone 18 Pro 模拟器 testSyncedIntro 由本地服务模拟另一设备从第 9 秒更新到第 15 秒，片头 3 秒，修复前卡片错误显示 00:15，修复后显示 00:12，完整记录显示 00:12 / 00:21。仅一次详情读取，无进度回写及取址。iPad Air 模拟器 testSyncedChapter 验证多集文件第 16 秒仍定位到第 27 集第 4 秒，站点旧标题保留。该测试出现多次自动化等待动画结束超时，最终通过，实机响应待验证。

保留 .local-data/delivery/WWP-iOS-0.101.95-396-*、SHA256SUMS、.local-data/apple/ 下 WWP-iOS-0.101.95-396、snapshot396*、syncIntro396.log、multi396.log、multi396-screen.png 和 350 回退包。签名及三台实机升级预检通过，未安装。syncIntroBefore.log、syncIntroRed.log、multi396-thumb.png 及旧构建待归档评估。

### 2026-12-21 iOS 395 暂停后退出的续播位置

修复退出时清理播放器导致时间变化后覆盖暂停位置的问题。模拟样片退出前 6.51 秒，清理中读数跳到 12.50 秒，现于清理前保存。单集文件有片头偏移时集数旁显示单集时间。iPhone 18 Pro 和 iPad Air 模拟器 testPrivateQuickResume 在取址中断恢复后暂停，文件第 6 秒对应单集第 3 秒，重新解锁后卡片显示 00:03。新会话首次采样为文件第 8 秒，随后推进至 11 秒。普通片库无专区卡片或故障提示。Mac 共用逻辑回归播放中退出、等待时取消取址通过，未重新发布 Mac。

打包后补充普通影片重启回归，仅修改测试和本地服务。iPhone 18 Pro 模拟器 testPausedMovieRelaunch 在 00:05 暂停退出，重启卡片仍为 00:05，续播读数 00:07 到 00:09。iPad Air 模拟器 testSwipeMovieRelaunch 从暂停位置 00:05 横滑到 36:05 后立即退出，重启卡片仍为 36:05，续播读数 36:07 到 36:09。两次测试各登录一次、检查两次会话、同片取址两次并退出登录。保留 .local-data/apple/resumeMovie395b.log 和 resumeMovieSwipe395.log。缺少持久登录配置时的 resumeMovie395.log 留作诊断。

保留 .local-data/delivery/WWP-iOS-0.101.94-395-*、SHA256SUMS、.local-data/apple/ 下 WWP-iOS-0.101.94-395、snapshot395*、resumePrivate395fixed.log、resumePrivate395air.log、MacStreamChecks395、mac395-*.log 与 350 回退包。签名与升级预检通过，三台实机仍为 350。较早 resumePrivate 测试日志及历史构建待归档评估。

### 2026-12-21 macOS 0.93（94，未安装）

Mac 专区播放工具栏增加退出并上锁。Apple Silicon 本地测试 --mac-stream --short-autoplay --exit-private 由测试账号模拟解锁，向播放器窗口发送鼠标点击，确认窗口关闭、恢复普通权限、保留进度且普通历史不可见。加 --slow-grant 时唯一一次取址取消且无媒体访问。测试在等待视图消失前释放窗口引用。普通在线循环、本地播放队列及 iOS 模拟器 testPrivateExitGrant 通过。未测试 Intel 实机和线上片源。

保留 .local-data/delivery/WWP-Mac-0.93.zip、SHA256SUMS、.local-data/apple/ 下 mac93-build、mac93-verify、MacChecks93、MacStreamChecks93 与 mac93-*.log。解压核对本地签名、双架构、版本、可执行文件与归档摘要，未公证。0.92 作回退，初次回调诊断日志及旧构建待归档评估。

### 2026-12-21 iOS 394 片单内详情上锁回归

区分首页 lockLibrary、片单 lockShelf 和详情 lockDetail 自动化标识，未改动上锁逻辑。iPhone 18 Pro 与 iPad Air 模拟器 testZoneShelfDetail 从专区片单进入加载中的详情，点击详情锁后返回普通片库。各发起一次详情请求，测试服务在登出前各记录一次取消，未取址。普通页面未显示受限卡片、片单或详情等待提示。

保留 .local-data/delivery/WWP-iOS-0.101.93-394-*、SHA256SUMS、.local-data/apple/ 下 WWP-iOS-0.101.93-394、snapshot394*、nested394.log、phoneNested394.log 与 350 回退包。签名和三台实机升级预检通过，未安装。nested393.log 与较早构建待归档评估。

### 2026-12-21 iOS 393 详情和片单退出专区

专区详情、片单与首页共用锁形退出按钮。切换区域时关闭片单。iPhone 18 Pro 模拟器 testPrivateRecoveryReference 从详情直接退出，并核对普通片库无专区故障记录。iPad Air 和 iPhone 18 Pro 模拟器 testZoneShelf 从专区片单直接退出，确认片单关闭且普通片库不显示受限卡片。

保留 .local-data/delivery/WWP-iOS-0.101.92-393-*、SHA256SUMS、.local-data/apple/ 下 WWP-iOS-0.101.92-393、snapshot393*、detail393.log、shelf393b.log、phoneShelf393.log 与 350 回退包。签名及三台设备升级预检通过，未安装。首次片单测试日志 shelf393.log 和较早构建待归档评估。

### 2026-12-21 iOS 392 专区等待与失败时退出

等待取址和失败页右上角也提供「退出专区并上锁」，与视频工具栏共用按钮。iPhone 18 Pro 模拟器 testPrivateExitGrant 取消一次挂起的取址且未发起媒体请求，testPrivateExitMedia 在缓冲退出后挂起的媒体请求归零。iPad Air 模拟器 testPrivateExitFailure 连续两次断线后从重试页退出。三项均回到普通片库，再进专区要求 PIN。

保留 .local-data/delivery/WWP-iOS-0.101.91-392-*、SHA256SUMS、.local-data/apple/ 下 WWP-iOS-0.101.91-392、snapshot392*、Grant392.log、Failure392.log、Media392.log 和 350 回退包。签名及升级预检通过，三台实机未更新。旧版构建及测试日志待归档评估。

### 2026-12-21 iOS 391 从播放器退出专区

专区在普通影片的投屏位置显示「退出专区并上锁」。点击后停止播放、保存进度并返回普通片库。原返回键仍回详情。TEST_RUNNER_WWP_LOCK_FROM_PLAYER=1 运行 testParentGate，iPhone 18 Pro 和 iPad Air 模拟器通过普通列表与搜索过滤、从播放器退出、再次进入要求 PIN、重启后不同专区续播隔离。iPad Air 竖屏、横屏、非全屏均检查入口，非全屏点击退出。不设此变量仍覆盖后台上锁。

保留 .local-data/delivery/WWP-iOS-0.101.90-391-*、SHA256SUMS、.local-data/apple/ 下 WWP-iOS-0.101.90-391、snapshot391*、lock391b.log、air391.log 和 350 回退包。签名与三台设备升级预检通过，未覆盖安装。初次编译日志 lock391.log 及较早构建待归档评估。

### 2026-12-21 iOS 390 等待速度读数

胶片盘下方的读数与辅助功能区域保持同宽，按字体大小缩放至最多 180 点。只显示当前播放项在活跃状态的采样结果。整机下行仍标记「设备 ↓」。iPhone 18 Pro 模拟器 testSlowStart 两次显示 7.7 和 0.0 KB/s，亮度及音量滑动期间区域宽度稳定。iPad Air 模拟器 testBackgroundInterruptedGrant 前后台切换前后分别显示 14.8 与 0.0 KB/s，后台无额外取址。Mac 共用代码仅验证 Release 编译，保留已归档的 0.92 交付包和解压验证副本，mac92-build 已用于增量编译。

保留 .local-data/delivery/WWP-iOS-0.101.89-390-*、SHA256SUMS、.local-data/apple/ 下 WWP-iOS-0.101.89-390、snapshot390*、slow390b.log、bg390.log、mac92-transfer390.log 与 350 回退包。三台设备预检仍为 350，未安装。slow390.log 和旧构建待归档评估。

### 2026-12-21 iOS 389 跳转超时后取址断线

跳转超时后，若换址响应中途断开，使用与替换媒体加载超时共用的最后一次机会。iOS 模拟器 testSwipeGrantDisconnect 在 36:04 模拟第二次取址断线，第三次沿用原目标，恢复后仍为 1.5 倍速。核对同一会话三次请求、两条有效地址及复制的故障记录。testSwipeReplacementLimit 连续超时后第三次停止并提供手动重试。未在线上片源或实机复现。

打包后补充暂停回归，仅变更测试。iPhone 18 Pro 模拟器 testPausedGrantLimit 在第 2、3 次取址断线后等待用户手动发起第 4 次。iPad Air 模拟器 testPausedGrantDisconnect 在第 2 次断线后自动完成第 3 次。两者均核对请求次序、恢复目标、暂停画面与截图编码时间 2163 秒，点击播放后进度从 36:03 前进到 36:04。保留 .local-data/apple/repeatGrant389.log 和 pausedGrant389.log。未采集扬声器音频。

保留 .local-data/delivery/WWP-iOS-0.101.88-389-*、SHA256SUMS、.local-data/apple/ 下 WWP-iOS-0.101.88-389、snapshot389*、grant389b.log、limit389.log 及 350 回退包。三台设备预检仍在 350，未安装。diagnostic389、grant389.log 为修正测试断言前的归档候选。

### 2026-12-21 macOS 0.92（93，未覆盖安装）

会员在线播放支持单片循环，短剧、合并分集及自动连播时隐藏。Apple Silicon 本地服务样片测试 --mac-stream --grant-disconnect --repeat-file 验证取址中断重试、续播、点击循环后同一播放项回到开头且保持 1.5 倍速，关闭后正常结束并清除进度。--mac 本地队列和循环、iOS 模拟器 testRepeatToAutoplay 通过。Intel 实机和线上片源未测。

保留 .local-data/delivery/WWP-Mac-0.92.zip、SHA256SUMS、.local-data/apple/ 下 mac92-build、mac92-verify、MacChecks92、MacStreamChecks92 与 mac92-*.log。已解压核对本地签名、双架构、版本、可执行文件及归档摘要，未公证。0.91 作回退，较旧构建待归档评估。

### 2026-12-21 macOS 0.91（92，未覆盖安装）

本地片库增加单片循环按钮，开启队列连播或换片时关闭循环。Apple Silicon 本机使用 WWP_MAC_CHECKS_RUNNER 指定 MacChecks91 执行 test-online.mjs --mac，真实 AVPlayer 样片片尾重播保留 1.5 倍速及书签，连播互斥、自动前进和末集停止通过。WWP_MAC_STREAM_RUNNER 指定 MacStreamChecks91 执行 --mac-stream --grant-disconnect，本地模拟会员续播取址中断后第 2 次恢复，完成后清除进度。未测 Intel 实机及生产站点。

保留 .local-data/delivery/WWP-Mac-0.91.zip、SHA256SUMS、.local-data/apple/ 下 mac91-build、mac91-verify、MacChecks91、MacStreamChecks91 与 mac91-*.log。已解压核对本地签名、双架构、版本、可执行文件及归档摘要，未公证。0.90 作回退，较旧构建待归档评估。

### 2026-12-21 iOS 388 专区故障记录隔离

签名后新增本地模拟用例 testPrivateRecoveryReference。iPhone 18 Pro 和 iPad Air 模拟器均在解锁专区后中断第一次取址，第二次沿用原会话恢复。播放器内可主动复制失败类型，退出后详情页不提供上次排查码。再次播放使用新会话，从第一次尝试开始，无旧排查码及截图入口。重新锁定专区后普通片库无排查码。每次测试一次登录，无异常请求，退出后会话清零。保留 .local-data/apple/gate388.log、gatePad388.log。未变更已签名的 388 包。

### 2026-12-21 iOS 0.101.87（388，已签名，未覆盖实机）

普通影片发生失败后，退出播放器可在当前详情页复制上次播放排查码。入口最多保留十分钟，重新播放、切换版本或进入后台清除，不写磁盘，不向专区提供。剪贴板期限从用户复制时单独计算。iPhone 18 Pro 模拟器 testSwipeReplacementTimeout 验证两次失败后恢复，返回详情复制内容一致，离开详情重开无旧入口。iPad Air 模拟器 testSwipeReplacementLimit 验证三次失败、复制内容一致和后台返回清除。三台实机预检为 350。保留 .local-data/delivery/WWP-iOS-0.101.87-388-*、SHA256SUMS、.local-data/apple/ 下 WWP-iOS-0.101.87-388、snapshot388*、detail388.log、limit388.log 和 350 恢复包。历史构建待归档评估。

### 2026-12-21 iOS 387 换源后截图验证

工作树回归增加测试视频时间编码条，预览从图片自身中心读取编码，避免竖屏顶栏造成采样偏移。iPhone 18 Pro 模拟器 testSwipeReplacementTimeout 两次超时后恢复 1.5 倍速，截图读到 2177 秒，与预览 36:17 一致。iPad Air 模拟器 testPausedReplacementTimeout 暂停恢复后核对播放器及预览，关闭后仍暂停，手动继续成功。均为三次取址，无悬挂媒体连接。保留 .local-data/apple/frameAfter387.log、pausedAfter387.log。早期 pixels387、marked387 和诊断日志待归档评估。未修改签名包。

### 2026-12-21 iOS 0.101.86（387，已签名，未覆盖实机）

截图预览顶栏显示视频输出实际帧时间，分享图片保持原始画面。iPhone 18 Pro 和 iPad Air 模拟器 testFramePreview 暂停后连续预览两次均显示 00:03，拖动后显示 00:16。iPhone 模拟器 testStreamFrame 在线预览固定 00:03，关闭后播放至 00:08，只取址一次。三台实机升级预检仍为 350。保留 .local-data/delivery/WWP-iOS-0.101.86-387-*、SHA256SUMS、.local-data/apple/ 下 WWP-iOS-0.101.86-387、snapshot387*、frame387*、stream387.log 及 350 恢复包。历史构建待归档评估。

### 2026-12-21 iOS 0.101.85（386，已签名，未覆盖实机）

iPhone 13 mini 横屏按可用高度缩小侧栏间距，按钮保留 44 点。截图预览使用独立顶栏，关闭移到右侧，避免与播放器返回键重合。iPhone 13 mini、18 Pro 和 iPad Air 模拟器横竖屏验证截图预览、关闭、暂停位置、锁定隐藏及按钮无重叠。仅移除本轮创建的临时 WWP-Compact-386 模拟器。三台实机升级预检为 350。保留 .local-data/delivery/WWP-iOS-0.101.85-386-*、SHA256SUMS 和 .local-data/apple/ 下 WWP-iOS-0.101.85-386、snapshot386*、regular386*、finalCompact386* 及 350 恢复包。旧构建和 baseline386、compact386 日志待归档评估。

### 2026-12-21 iOS 0.101.84（385，已签名，未覆盖实机）

iPhone 18 Pro 模拟器 384 第 27 集点选集未打开，按钮识别范围约 20 × 20 点。385 将选集和章节图标的整块布局设为可点，选集 44 × 44 点。testBLShorts 完整通过，三次选集、跨文件连播、会员权限变更、PIN 保护、截图隐藏及续播验证通过。签名后仅调整测试，使用更多菜单退出登录，普通会员使用独立影片，检查专区入口与前一账号两条续播记录隐藏。登录两次，身份检查六次，无意外请求和残留会话。三台升级预检为 350。保留 .local-data/delivery/WWP-iOS-0.101.84-385-*、SHA256SUMS 及 .local-data/apple/ 下 WWP-iOS-0.101.84-385、snapshot385*、complete385b.log 和 350 恢复包。shots385、diag385*、area385.log 及旧构建待归档评估。

### 2026-12-21 iOS 0.101.83（384，已签名，未覆盖实机）

iOS 左侧相机读取 AVPlayerItemVideoOutput 已解码的视频帧，在播放器内预览并由用户主动打开系统分享。无自动保存，不含外挂字幕。锁屏、画中画、可用高度不足或专区受限时隐藏。iPhone、iPad Air 模拟器 testFramePreview 验证暂停进度、预览、关闭和锁屏，testStreamFrame 验证播放中预览和单次取址。iPad Air 350 → 384 testParentUpgrade 通过，签名快照后增加截图入口隐藏断言。iPhone testBLShorts 首次未进入 PIN，重跑通过第 27 集相机隐藏检查，后续打开选集未找到当前行，整项未通过，待排查。未外发图片。三台预检仍为 350。保留 .local-data/delivery/WWP-iOS-0.101.83-384-*、SHA256SUMS、.local-data/apple/ 下 WWP-iOS-0.101.83-384、snapshot384*、frame384c*、stream384.log、protected384.log、bl384*.log 和 350 恢复包。旧构建、预览失败诊断待归档评估。

### 2026-12-21 iOS 383 签名期限检查

工作树 verify-ios-delivery.py 使用 macOS 的 openssl x509 读取签名证书到期日，与描述文件取较早时间用于安装包、最低剩余时长和续签基线。候选有多个可用签名身份时采用证书到期最晚者，再受描述文件期限限制。12 项单元测试通过。350 和 383 的四份包均通过 90 小时预检，iPhone 15 Pro、iPad Air 北京时间 12 月 24 日 21:40:29 到期，iPhone 18 Pro Max 21:44:01 到期。三台均运行 350，无更晚的本地候选。保留 .local-data/apple/snapshot383-expiry.log、renew383-expiry.log。未更改签名或设备。

### 2026-12-21 iOS 0.101.82（383，已签名，未覆盖实机）

播放帮助增加单片循环、连播和本集结束时暂停的关系，更正 iPad 全屏入口。帮助与旁白共用排查码说明，明确最近三次失败类型与进度及本机剪贴板十分钟期限。iPhone 18 Pro 与 iPad Air 模拟器 testPlaybackHelp 验证登录页、本地片库、时间面板入口、新增循环条目及返回后保留时间输入。三台升级预检仍为 350。保留 .local-data/delivery/WWP-iOS-0.101.82-383-*、SHA256SUMS、.local-data/apple/ 下 WWP-iOS-0.101.82-383、snapshot383*、help383*.log 及 350 恢复包。旧构建待归档评估。

### 2026-12-21 iPad Air 模拟器 350 → 382 键盘与双击

工作树 apps/apple/test-upgrade-resume.py 可选 --restart，在校验模拟器和构建号后重启指定的已启动 iOS 测试模拟器，等待启动完成。仅用于 macOS/Xcode 专用模拟器，默认不重启。四组模拟输入验证错误平台、关机、编号不符、版本未递增均在重启前退出。--restart --hidden-jump-after-upgrade 实测 iPad Air 模拟器 350 保存 00:10，382 隐藏控制栏时 Command-Right 快进、双击暂停，保存 00:18 后立即终止并重开，恢复 00:18。保留 .local-data/apple/overlayRestart382.log 和 upgrade350 基线。未修改已签名的 382 包。

### 2026-12-21 iPhone 模拟器 350 → 382 设置迁移

test-upgrade-resume.py --hidden-swipe-after-upgrade --settings-during-playback --background-before-upgrade 首次未出现 Command-Right 提示，重启专用模拟器后原用例通过。350 保存 00:12，382 登录保持，控制栏隐藏时双击暂停、横滑快进 20 分钟及帮助示例符合旧设置。保存 20:20 立即终止后恢复 20:20，再次播放并回退 10 分钟通过。测试脚本帮助已按实际快捷键修订。保留 .local-data/apple/overlaySettings382.log、overlayFresh382.log、snapshot382-live*.log。第二次只读预检三台均为 350，未覆盖实机。两版描述文件北京时间 12 月 24 日 21:40 至 21:44 到期。

### 2026-12-21 iOS 0.101.81（382，已签名，未覆盖实机）

381 在本地片尾暂停后双击仍停留在 00:24。382 对已到达有效时长的本地文件先回到开头再播放。iPhone 18 Pro 模拟器双击、iPad Air 模拟器底栏播放验证重播及 2 倍速保留，手动切片清除片尾暂停，普通双击暂停恢复回归通过。三台升级预检为 350。保留 .local-data/delivery/WWP-iOS-0.101.81-382-*、SHA256SUMS 及 .local-data/apple/ 下 WWP-iOS-0.101.81-382、snapshot382*、replay382*.log 和 350 恢复包。旧构建与诊断记录待归档评估。

### 2026-12-21 iOS 0.101.80（381，已签名，未覆盖实机）

本地队列有下一部或已开启单片循环时，可从时间面板的定时停止菜单选择本集结束时暂停。设置后清除单片循环，片尾优先暂停，切换影片时清除本片的结束标记。iPhone 18 Pro 和 iPad Air 模拟器 testLocalEpisodeStop 均验证开启循环、设置片尾暂停、开启连播后以 2 倍速播放至 00:24，仍停在原片且定时标记已清除。三台升级预检为 350。保留 .local-data/delivery/WWP-iOS-0.101.80-381-*、SHA256SUMS 及 .local-data/apple/ 下 WWP-iOS-0.101.80-381、snapshot381*、localStop381b*.log 和 350 恢复包。旧构建与编译失败日志待归档评估。

### 2026-12-21 iPad Air 模拟器 350 → 380 覆盖升级

test-upgrade-resume.py --parent-lock --parent-cooldown 通过。一次登录，升级前短剧进度 00:09，五次输错后的冷却剩余 29 秒，升级后剩余 22 秒。冷却期间专区与续播卡不可见，旧 PIN 在倒计时结束后正常解锁，续播推进到 00:15。保留 .local-data/apple/overlayCool380.log 及 upgrade350 作为升级验证基线。未安装到实体设备。

### 2026-12-21 iOS 380 中断回归

签名后只调整工作树 test-online.mjs 的测试判定，保留 380 源码快照原样。慢片源用例分别记录 passed 和 recovered，按尝试编号校验加载与重试次数，避免依赖诊断请求到达顺序。iPhone 18 Pro 模拟器 testSwipeReplacementTimeout 从 36:04 自动恢复，保留 1.5 倍速。iPad Air 模拟器 testSwipeReplacementLimit 三次失败后停止自动取址，重试按钮与详情均保留 36:04，复制信息列出三次错误。两项均无残留媒体请求。验证日志在 .local-data/apple/ 下的 recover380.log、recover380checked.log、limit380.log。未验证实际网络故障原因。

### 2026-12-21 iOS 0.101.79（380，已签名，未覆盖实机）

播放区域宽度小于 460 点时，底栏控件间距从 8 点缩至 2 点。iPhone 18 Pro 模拟器 testHourScrubber 在 379、380 均通过，长片进度条宽度由 145.33 增至 175.33 点，高度保持 44 点，跨小时位置稳定，暂停拖动及上移验证通过。两台 iPhone 与 iPad Air 升级预检为 350。保留 .local-data/delivery/WWP-iOS-0.101.79-380-*、SHA256SUMS 及 .local-data/apple/ 下 WWP-iOS-0.101.79-380、snapshot380*、hour379.log、hour380.log 和 350 恢复包。历史快照待归档评估。

### 2026-12-21 iOS 0.101.78（379，已签名，未覆盖实机）

本地片库复用在线播放底栏的单片循环按钮。换片、开启队列连播或本集结束暂停时清除循环。iPhone 和 iPad Air 模拟器 testLocalRepeat 均通过，验证 2 倍速下同片归零后进度继续推进，连播开关往返后循环保持关闭。三台升级预检仍为 350。保留 .local-data/delivery/WWP-iOS-0.101.78-379-*、SHA256SUMS 及 .local-data/apple/ 下 WWP-iOS-0.101.78-379、snapshot379*、localLoop379*.log 和 350 恢复包，旧构建及诊断日志列为归档候选。

### 2026-12-21 iOS 378 外接键盘测试隔离

同一 iPhone 18 Pro 模拟器重启后 testTapEndAuto 通过，连续下一轮未响应 ⌘→。临时日志在失败时未观察到方向键动作，空格正常。已撤销诊断代码和替代输入实现，WWP 目录与 378 快照一致。未确认实机键盘表现或模拟器失效根因。

在 macOS 执行 `python3 apps/apple/test-playback-keys.py <模拟器UUID> --restart --case testRepeatKeyboard --case testTapEndAuto`，仅对专用测试模拟器允许 --restart。每例独立启动，不抹除数据、不自动重试，任一失败即停止。两例均通过，第一集循环未增加取址，关闭后手动进入第二集，连播测试也正常切集。保留 .local-data/apple/ 下 freshAuto378.log、warmAuto378.log、keysBoot378.log、trace*log、raw379.log 和 bridge379.log，临时诊断日志待归档。379 仅为诊断文件编号，未发布新版本。

### 2026-12-21 iOS 0.101.77（378，已签名，未覆盖实机）

在线播放底栏增加循环当前文件。本次播放有效，合并剧集及短剧不显示，自动下一集和本集结束暂停优先。iPhone 模拟器 testRepeatCurrentFile 拖至片尾、iPad Air 窗口自然播完均回到 00:00 并推进，关闭后正常返回详情。iPhone testRepeatToAutoplay 触屏切换自动下一集后按预期播放第二集。两集各取址一次。独立 testPlaybackKeys 在 iPad 及重启后的 iPhone 模拟器通过，但 testTapEndAuto 的横屏 ⌘→ 未进入第二集，未解决。未实测硬件键盘。

保留 .local-data/delivery/WWP-iOS-0.101.77-378-*、SHA256SUMS 及 .local-data/apple/ 下 WWP-iOS-0.101.77-378、snapshot378*、*378.log。快照后调整的测试在工作树，WWP 应用目录比对一致。两份 IPA 和源码包校验通过，三台升级预检仍为 350，保留 350 恢复产物，旧构建待归档评估。

### 2026-12-21 iOS 0.101.76（377，已签名，未覆盖实机）

胶片等待界面在 iOS 非活动时停止采样，返回活动状态后重新计算传输速度。iPhone 模拟器 WWP_LIMITED_TRANSFER=1 testManualReconnect 观察媒体读数 7.7 和 8.1 KB/s，重连恢复。iPad Air 模拟器 testBackgroundInterruptedGrant 取址时设备读数从后台前 1.0 到返回后 0.0 KB/s，后台未追加请求，恢复前保持暂停。设备读数包含其他流量。

保留 .local-data/delivery/WWP-iOS-0.101.76-377-*、SHA256SUMS 及 .local-data/apple/ 下 WWP-iOS-0.101.76-377、snapshot377*、speed377.log、fg377.log。两份 IPA 和源码包校验通过，三台实机升级预检仍为 350，保留其恢复包。旧构建待归档评估。

### 2026-12-21 iOS 描述文件与钥匙串授权检查

verify-ios-delivery.py 对安装包、历史包和续签候选共用 iOS 平台、开发权限、应用身份、团队与钥匙串组授权检查。未显式声明钥匙串组时核对默认应用组。历史包仍允许以过期描述文件做身份比对，目标包按 --min-hours 核对有效期。

11 项单元测试通过。350 与 376 的四份 IPA 及三台实机升级只读预检通过，未发现更晚到期的本地描述文件。保留 .local-data/apple/profile376-tests.log、snapshot376-profile-groups.log、snapshot376-renew-groups.log。未更改签名包或设备。

### 2026-12-21 iOS 350 至 376 的 PIN 冷却迁移

iPhone 18 Pro 模拟器 test-upgrade-resume.py --parent-lock --parent-cooldown 验证旧版连续五次错误后倒计时 29 秒，覆盖升级后读到 22 秒，经过约 9 秒，未重置或跳过冷却。等待期间输入和修改 PIN 不可用，忘记 PIN 入口可用。到期后旧 PIN 解锁并恢复短剧进度，只登录一次，无意外请求。保留 .local-data/apple/overlayCool376.log 及 snapshot376-recheck21.log。三台设备预检仍为 350，350 和 376 的开发配置均在北京时间 12 月 24 日 21:40 至 21:44 到期。未覆盖实机。

### 2026-12-21 iOS 350 覆盖升级至 376

从保留的两份源码快照构建 Debug 模拟器包。test-upgrade-resume.py 配合 --background-before-upgrade --background-seconds 5 在 iPhone 18 Pro 模拟器验证 00:09 续播，00:13 立即退出重启恢复。--parent-lock 增加 350 起已有 PIN 的路径，iPad Air 模拟器验证升级后普通片库不显示专区和私有卡片，错误 PIN 不解锁，正确旧 PIN 才允许专区请求，短剧不在首页时仍恢复 00:09 和续播。两次均只登录一次，意外请求为零。测试用本地服务，不含实机安装或生产会话验证。

保留 .local-data/apple/ 下 upgrade350/current.app、upgrade376/current.app、两目录的 compile.log 及 overlay376.log、overlayPin376.log，两个独立 build 目录可在验收后归档。沿用 376 签名包，保留 350 恢复产物。

### 2026-12-21 iOS 376 后台取址中断回归

新增 testBackgroundInterruptedGrant，iPhone 和 iPad Air 模拟器均通过。测试服务器在按 Home 后中断取址响应，四秒后请求计数仍为 1，返回前台后为 2，沿用同一播放会话。确认进度停在 00:00，主动恢复后继续。保留 .local-data/apple/bgLost376.log、padLost376.log，沿用 376 签名包。

本地 .local-data/apple 约 48 GiB，.local-data/delivery 约 5.4 GiB。保留当前共享 build、376 交付与 350 恢复产物，volumeAir247、lock92-build 系列及旧版独立构建列为归档候选。未迁移或删除文件。

### 2026-12-21 iOS 0.101.75（376，已签名，未覆盖实机）

初次或手动取址发生 networkConnectionLost 时等待一秒，确认前台、账号和权限后再自动取址一次。第二次仍断线则保留手动重试。iPhone 模拟器 testChapterConnectionLost 验证第 97 集 00:05 断线后自动恢复到 00:06。iPad Air 模拟器 testChapterRepeatedDisconnect 验证连续两次断线后停止自动请求，保留两条失败记录，手动重试恢复同集进度。

本地保留 .local-data/delivery/WWP-iOS-0.101.75-376-*、SHA256SUMS 及 .local-data/apple/ 下 WWP-iOS-0.101.75-376、snapshot376*、auto376.log、twice376.log。两份 IPA 和源码包校验通过，三台升级预检均为 350。保留 350 恢复产物，历史构建待归档评估。

### 2026-12-21 iPad Air 375 播放模式回归

iPad Air 模拟器 testParentGate 和 testTabletWindowGestures 对照通过。全屏、手动横屏、窗口模式下，专区控制栏可见且无投屏和画中画，普通影片保留投屏。专区窗口按 Home 后返回 PIN。普通影片按窗口宽度滑动 50% 和 88% 分别快进 660 秒和 2160 秒。仅扩展本地测试，沿用 375 签名包。保留 .local-data/apple/padGate375.log、padRoutes375.log，实体投屏待验。

### 2026-12-21 iOS 0.101.74（375，已签名，未覆盖实机）

专区新建或重连的 AVPlayer 禁用外部视频播放，按播放器设置隐藏投屏入口。iPhone 模拟器 testNativeScrubber 验证普通影片仍显示入口，testParentGate 验证专区无画中画和投屏按钮，后台返回 PIN，普通目录不显示专区续播。未连接实体 AirPlay 接收器验证，系统屏幕镜像不在此项控制范围内。

本地保留 .local-data/delivery/WWP-iOS-0.101.74-375-*、SHA256SUMS 及 .local-data/apple/ 下 WWP-iOS-0.101.74-375、snapshot375*、norm375.log、gate375.log。两份 IPA 和源码校验通过，三台预检仍为 350。保留 350 恢复产物，旧版构建待归档评估。

### 2026-12-21 iOS 374 专区后台保护回归

iPhone 模拟器 testPrivateBackgroundGrant 验证取址请求发起一次、取消一次。新增 testPrivateBackgroundMedia，单独用 -only-testing:WWPUITests/OnlineTests/testPrivateBackgroundMedia 运行。iPhone 和 iPad Air 模拟器均在媒体请求尚未返回数据时按 Home，回前台重新显示 PIN，测试服务器未完成请求从 1 降至 0，重试和恢复按钮不可见，取消后普通目录无该续播项。日志保留在 .local-data/apple/ 下 priv374.log、media374.log、padMedia374.log。仅新增本地测试，沿用 374 签名包。

### 2026-12-21 iOS 0.101.73（374，已签名，未覆盖实机）

定位超时后重连加载再次超时时，后台等待前台恢复，避免重复上报同一次错误并丢失最后一次取址。iPhone 模拟器 testBackgroundReplacementTimeout 在重连时按 Home，等待 19 秒，返回时暂停于 36:04，主动恢复后按 1.5 倍速推进。第二次仅一条错误，第三次取址恢复。首轮等待取址标记失败，改为等待媒体加载标记后通过。

保留 .local-data/delivery/WWP-iOS-0.101.73-374-*、SHA256SUMS 及 .local-data/apple/ 下 WWP-iOS-0.101.73-374、snapshot374*、bg374.log、bgRetry374.log。两份 IPA 和源码校验通过，三台升级预检仍为 350。保留 350 恢复产物，旧诊断日志待归档评估。

### 2026-12-21 iOS 373 暂停后手动重试回归

新增 testPausedManualRecovery，运行时单独传入 -only-testing:WWPUITests/OnlineTests/testPausedManualRecovery 以启用对应故障模拟。iPhone 和 iPad Air 模拟器均从 00:03 暂停横滑至 36:03，定位超时后两次自动取址均加载超时，手动重试沿用目标并保持暂停。测试从视频帧解码时间，与播放器对照，主动播放后检查进度递增。同一会话四次取址，无残留媒体请求。日志保留在 .local-data/apple/pausedManualBefore.log 和 pausedManualPad373.log。仅更新测试，沿用 373 已签名包，新增测试在工作树中。

### 2026-12-20 iOS 0.101.72（373，已签名，未覆盖实机）

合并短剧排查码同时记录文件时间和重试按钮上的集数与集内进度。iPhone 模拟器 testChapterConnectionLost 在第 97 集 00:05 续播取址时模拟断线，手动重试恢复到同集且偏差不超过三秒。恢复前后排查码会话和失败记录一致，尝试次数从 1 变为 2。

本地保留 .local-data/delivery/WWP-iOS-0.101.72-373-*、SHA256SUMS 及 .local-data/apple/ 下 WWP-iOS-0.101.72-373、snapshot373*、lost372.log、lost373.log。两份 IPA 与源码包校验通过，升级预检三台仍为 350。保留 350 恢复产物，历史测试日志列为归档候选。

### 2026-12-20 iOS 0.101.71（372，已签名，未覆盖实机）

本次播放有过失败且已恢复时，控制栏提供排查码复制按钮。iPhone 模拟器 testSwipeReplacementTimeout 在 36:04 定位超时、首次重连加载超时后恢复，1.5 倍速从 36:07 走到 36:16，复制按钮回显两次失败，复制后仍在播放。

本地交付 .local-data/delivery/WWP-iOS-0.101.71-372-* 和 SHA256SUMS，验证文件 .local-data/apple/ 下 WWP-iOS-0.101.71-372、snapshot372* 和 recover372.log。两份 IPA 及源码包校验通过。两台 iPhone 和 iPad Air 升级预检均为 350，继续保留其恢复产物。历史构建待归档评估。

### 2026-12-20 iOS 0.101.70（371，已签名，未覆盖实机）

复制播放排查码时保留原首行，附最近三次失败的尝试类型、原因、目标进度及可用的 HTTP 状态码。iPhone 模拟器 testChapterRetry 验证 503 后重试，iPad Air 模拟器 testSwipeReplacementLimit 验证一次定位超时及两次重连加载超时均指向 36:04。模拟故障无法确认线上中断的根因。

两份开发签名 IPA 与源码包校验通过，升级预检两台 iPhone 和 iPad Air 均为 350。保留 .local-data/delivery/WWP-iOS-0.101.70-371-*、SHA256SUMS 以及 .local-data/apple/ 下 WWP-iOS-0.101.70-371、snapshot371*、limit371.log、ref371.log、refRetry371.log。350 签名产物用于恢复，旧版诊断日志待归档评估。

### 2026-12-20 iOS 0.101.69（370，已签名，未覆盖实机）

交互定位超时后，若自动重连的播放器尚未就绪就载入超时，保留非零定位目标与暂停意图，等待 1 秒后在前台再自动尝试一次。同一目标连续超时不再自动重试。尚未定位时的载入超时诊断优先记录目标时间，避免记录播放器初始零值。

iPhone 模拟器 testSwipeReplacementTimeout 横滑至 36:04，定位超时且第二个媒体请求无响应，第三次沿用目标，恢复后保持 1.5 倍速并继续推进。iPad Air 模拟器 testSwipeReplacementLimit 连续阻断第二和第三个片源，确认停在从 36:03 重试，返回详情保留进度。两项本地回归均验证同会话三次取址、无悬挂媒体连接。该测试模拟 350 版故障序列，未确定真实网络中断原因。保留 .local-data/delivery/WWP-iOS-0.101.69-370-*、SHA256SUMS 及 .local-data/apple/ 下 WWP-iOS-0.101.69-370、snapshot370*、recover370.log、limit370.log。签名校验及升级预检通过，三台实机仍为 350。历史构建和诊断日志为后续归档候选，未清理。

追加 testPausedReplacementTimeout。iPhone 和 iPad Air 模拟器在暂停时横滑至 36:03，定位超时和替换片源加载超时后，第三次取址成功，停留三秒后核对画面编码时间与进度条，手动播放后确认时间推进。每台同一会话三次取址，无悬挂媒体请求。未采集实机音频。归档后的测试差异保留在 .local-data/apple/370-paused-test.patch，应用源码与归档一致，日志为 paused370.log 和 pausedPad370.log。

### 2026-12-20 iOS 0.101.68（369，已签名，未覆盖实机）

普通片库切频道仅替换待复查列表，当前请求由账号管理并继续完成。进入专区或退出登录时取消。混合会员切到后台上锁时取消，返回前台重新检查仍待确认的片目。

368 的 iPad Air 模拟器 testChannelDuringRecheck 复现 9 秒慢请求切频道后取消重发。369 的 iPad Air 切频道测试通过，随后增加前台恢复逻辑，iPhone 单独复测切频道通过，iPad Air testBackgroundDuringRecheck 记录后台取消、前台重新检查及公开片目恢复。iPhone 首测与签名预检并行时服务端在切频道前已收到重复请求，原因未确定。保留 .local-data/delivery/WWP-iOS-0.101.68-369-*、SHA256SUMS 及 .local-data/apple/ 下 WWP-iOS-0.101.68-369、snapshot369*、switch368.log、switch369.log、switchPhone369.log、retryPhone369.log、bg369.log。两个安装包和源代码校验通过，三台实机仍为 350。

### 2026-12-20 iOS 0.101.67（368，已签名，未覆盖实机）

将公开分区复查从加载列表的请求中分离。普通影片先显示，之前有受限标记的影片确认公开后才显示。未确认的行不计入推荐、搜索记录或可见分页条数。模拟器 testDelayedSiteCatalog 在重启后的复查中延迟 5 秒，确认普通电影先出现、允许公开的卡片随后出现、受限影片始终隐藏。

iPhone 首测通过。iPad Air 首次界面通过但服务端意外计数为 1，未能从首次日志确定原因。归档后仅在本地测试服务增加请求顺序日志，复测三次读取进度、两次复查各一次、意外计数为 0。保留 .local-data/delivery/WWP-iOS-0.101.67-368-*、SHA256SUMS 及 .local-data/apple/ 下 WWP-iOS-0.101.67-368、snapshot368*、late368.log、latePad368.log、retryPad368.log。两份 IPA 和源码校验通过，三台实机仍为 350。

### 2026-12-20 iOS 0.101.66（367，已签名，未覆盖实机）

按站点保存受限影片标识摘要，跨账号与重启仅用于拒绝普通区显示，不用于授权。重新登录后列表返回普通分类时，最多串行复查三部有过限制的影片，详情须明确提供普通分组才可恢复。缺少分组、复查失败或超出本次名额的影片继续隐藏。

iPhone 与 iPad Air 模拟器 testDelayedSiteCatalog 验证重启后旧列表无法重新展示受限记录，明确恢复公开的影片可回到片库与站点续播。初测会话凭据无法持久化，已调整测试服务。保留 .local-data/delivery/WWP-iOS-0.101.66-367-*、SHA256SUMS 及 .local-data/apple/ 下 WWP-iOS-0.101.66-367、snapshot367*、late367.log、retry367.log、latePad367.log。三份归档校验通过，三台实机仍为 350。

### 2026-12-20 iOS 0.101.65（366，已签名，未覆盖实机）

站点续播核对详情时，如果同一影片由普通分区改为受限分区，重新分类并拒绝采用该记录。写入进度前再次核对当前专区和权限。iPhone 和 iPad Air 模拟器 testDelayedSiteCatalog 均通过，测试服务返回同一份旧站点记录两次，受限详情被拒后刷新仅剩普通电影，序号重新从 1 开始，搜索 #2 无匹配，返回片库也没有旧卡片。未申请播放地址或写入站点进度。

保留 .local-data/delivery/WWP-iOS-0.101.65-366-*、SHA256SUMS 与 .local-data/apple/ 下 WWP-iOS-0.101.65-366、snapshot366*、late366.log、latePad366.log。两份 IPA 与源码校验通过，首次查询一台 iPhone 未响应，复查三台设备均匹配 350。

### 2026-12-20 iOS 0.101.64（365，已签名，未覆盖实机）

站点续播在页面打开期间按当前分区和权限重新筛选已读取的记录，片库分类晚到时无需手动刷新。若选中的记录失去可见性，撤下采用进度的确认。空列表仅说明当前片库暂无可续播影片。

iPhone 18 Pro 和 iPad Air 模拟器 testDelayedSiteCatalog 均通过。测试让片库在进度请求后延迟 3.5 秒返回，核对分类前两条均隐藏，分类后普通电影自动显示为第 1 条，受限记录仍隐藏。每台只读一次站点进度。保留 .local-data/delivery/WWP-iOS-0.101.64-365-*、SHA256SUMS 与 .local-data/apple/ 下 WWP-iOS-0.101.64-365、snapshot365*、late365.log、latePad365.log。两份 IPA 与源码校验通过，三台实机仍为 350。

### 2026-12-20 iOS 0.101.63（364，已签名，未覆盖实机）

混合会员及曾开通过专区的账号在普通区显示续播记录前，同时检查影片分区和当前短剧权限。片库返回的短剧标记、本机章节记录和站点附带的短剧标记用于过滤，原有进度保留。iPhone 18 Pro 模拟器 testScopeOnlyChange 播放普通短剧第 1 集后确认续播卡片出现，保留会员类型、移除短剧权限后确认续播卡、快捷播放和全部续播入口消失，普通搜索仍可用。追加站点续播界面验证，撤权前后站点返回相同的本机短剧、仅站点标记的短剧和普通电影。撤权后两部短剧均不可见，搜索短剧关键词无匹配，清空搜索后普通电影显示为第 1 条。测试服务确认两次读取且没有进度写入。

保留 .local-data/delivery/WWP-iOS-0.101.63-364-*、SHA256SUMS 与 .local-data/apple/ 下 WWP-iOS-0.101.63-364、snapshot364*、scope364.log、site364.log。还原追加的界面测试时在 364 源码根目录应用 .local-data/apple/364-site-test.patch。两份 IPA 与源码校验通过，三台设备仍为 350。

### 2026-12-20 iOS 0.101.62（363，已签名，未覆盖实机）

胶片转轮首次速度采样提前到约 250 毫秒，随后按秒刷新。切换定位目标或重新申请地址时重新采样。影片本身的字节计数无增量时标注设备下行，设备上的其他网络活动也会计入。

iPhone 模拟器 testSlowStart 两次显示设备下行 24.3 和 0.0 KB/s。iPad Air 横屏 testManualReconnect 在缓冲期间显示设备下行 16.1 和 1.0 KB/s，第 12.32 秒手动重连恢复。两份 IPA 与源码通过校验，三台实机预检为 350。保留 .local-data/delivery/WWP-iOS-0.101.62-363-*、SHA256SUMS 与 .local-data/apple/ 下的 WWP-iOS-0.101.62-363、snapshot363*、slow363.log、retrySlow363.log、buffer363.log。归档后仅修正测试读取短暂速度标签的时序，恢复验收测试需在源码根目录应用 .local-data/apple/363-ui-test.patch。

### 2026-12-20 iOS 0.101.61（362，已签名，未覆盖实机）

家长 PIN 的等待时间按包含休眠的单调时钟计算。钥匙串保留原日期字段，读取旧记录或发现开机计时回退时按原日期恢复，最长不超过本轮等待时间。macOS 执行 apps/apple/test_parent_delay.py 验证时间前调、回拨、旧记录和开机计时回退的计算。未修改设备时间或重启实体设备。

iPhone 18 Pro 模拟器 testParentCooldown 验证换账号后第 5 次输错触发等待，首次读到 29 秒，终止应用前 26 秒，重启应用后 19 秒。等待结束后可以解锁，下一次错误重新计数。保留 .local-data/delivery/WWP-iOS-0.101.61-362-*、SHA256SUMS 及 .local-data/apple/ 下的 WWP-iOS-0.101.61-362、snapshot362*、cool362.log。两份 IPA 与源码校验通过，三台设备预检仍为 350。签名描述文件于 12 月 24 日晚到期。

### 2026-12-20 iOS 0.101.60（361，已签名，未覆盖实机）

短剧详情出现完播标记时可以清除。确认后只移除本机当前会员该作品匹配的完播记录，保留未看完的分集、章节修正和站点记录。没有未看完的分集时选中首集，等待用户点击播放。

iPhone 18 Pro 模拟器 testClearFinishedShort 验证第 120 集完成、重启解锁、取消清除、确认清除、再次重启解锁并播放第 1 集。iPad Air 模拟器 testClearWithOlderProgress 验证看完第 96 集后清除标记，重开详情仍能从第 94 集原时间继续观看。本地测试服务分别收到 120、1 和 94、96、94，退出后均无残留会话。未实测生产站点和实体设备。

保留 .local-data/delivery/WWP-iOS-0.101.60-361-*、SHA256SUMS 与 .local-data/apple/ 下 WWP-iOS-0.101.60-361、snapshot361*、clear361.log、older361.log。两份 IPA 通过预检，三台实机仍为 350。保留恢复材料，历史诊断与中间产物待授权归档。

### 2026-12-20 iOS 0.101.59（360，已签名，未覆盖实机）

本地进度文件中的完播和章节修正数组逐条解码，忽略类型错误的条目，分别保留最多 50 条有效记录。保持原数组写入格式。仅处理可解析 JSON 中这两类可选记录，不处理整个文件截断或损坏。服务端同步格式未变。

模拟器在重启时给本地测试文件的内存副本插入空值与错误字段。iPhone 18 Pro 旧版丢失第 97 集提示，新版 testRestartFinishedShort 通过第 96 至 97 集续播。iPad Air testReopenTruncatedShort 通过第 96 至 98 集、缺失章节过滤和片源更新测试。Release 可执行文件不含测试参数。未实测生产站点或实体设备。

保留 .local-data/delivery/WWP-iOS-0.101.59-360-*、SHA256SUMS、.local-data/apple/ 下 WWP-iOS-0.101.59-360、snapshot360*、damaged360before.log、damaged360.log 和 damagedAir360.log。两份安装包通过预检，三台实机读回仍为 350，保留恢复包。旧诊断和构建产物待授权归档。

### 2026-12-20 iOS 0.101.58（359，已签名，未覆盖实机）

当合辑的某章起点超出实测时长时，本机按会员和站点保留最多 50 条文件修正，使用作品和文件标识摘要匹配。完播记录和选集依据同一份可播放章节列表，重启后核对声明时长、大小、集号和起点。数据变更时忽略不匹配的修正。文件若原地替换且这些信息全部保持不变，需要重新播放该文件才能重新测量。

iPhone 18 Pro 模拟器 testReopenTruncatedShort 在旧版复现重启后恢复错误的 120 集。修复后重启解锁显示 119 集，跳到第 98 集，上一集为 96，元数据更新后恢复 120 集和第 97 集。iPad Air 模拟器 testReopenMergedShort 验证完整合辑重启显示 120 集，第 98 集的上一集仍为第 97 集。两次均用本地模拟服务，零意外请求，退出后无残留会话。Mac 共享代码通过类型检查。

保留 .local-data/delivery/WWP-iOS-0.101.58-359-*、SHA256SUMS 及 .local-data/apple/ 下 WWP-iOS-0.101.58-359、snapshot359*、trunc359before.log、trunc359.log、merged359.log、mac359-type.log。两份 IPA 通过预检，三台实机仍为 350，保留恢复材料。旧诊断和中间产物待授权归档。

### 2026-12-20 iOS 0.101.57（358，已签名，未覆盖实机）

短剧文件自然播完后在会员和站点独立的本机进度文件内保留最近 50 部完播标记。作品和文件标识以摘要保存，另存末章集号、起点、声明时长及字节数用于核对。再次播放产生进度后清除该作品标记。标记不写入站点同步记录，不单独生成首页续播卡片。重新打开作品详情前仍需通过对应专区的权限和 PIN。

本地服务配合 iPhone 18 Pro 模拟器 testRestartFinishedShort，验证第 96 集自然结束、重启、解锁、提示并播放第 97 集、再打开详情续播。iPad Air 模拟器 testReopenFinalShort 验证第 120 集结束后重启仍定位结局，不显示下一集，第二个会员重新从第 1 集开始。两组退出后无残留会话。未实测生产站点或实机。

保留 .local-data/delivery/WWP-iOS-0.101.57-358-*、SHA256SUMS 及 .local-data/apple/ 下 WWP-iOS-0.101.57-358、snapshot358*、restart358final.log 和 final358.log。两份 IPA 通过升级预检，保留 350 恢复材料。早期脚本未找到跳转和退出按钮的 restart358before.log 与 restart358.log 待归档。

### 2026-12-20 macOS 0.89（90，未覆盖安装）

Mac 普通片库新增「全部」「仅影视」「仅短剧」分段选择器、限定搜索无匹配时扩搜、按词恢复最近范围及单条删除。专区沿用独立搜索和权限过滤。包含 iOS 350 与 352 的分类保护及过滤分页处理。

Apple Silicon 本地服务 MacStreamChecks --search-scopes 通过三种请求与结果筛选、空结果、同词更新和移除短剧记录。--short-migration 通过专区进度隔离。iPhone 18 Pro 模拟器 testMixedChannels 通过。未实测 Mac 选择器点击、Intel、生产站点或 iOS 实机。iOS 357 签名包保留原快照。

保留 .local-data/delivery/WWP-Mac-0.89.zip、SHA256SUMS 及 .local-data/apple/ 下的 mac89-build、mac89-verify、mac89*.log、MacStream89Search。解压核对代码签名、双架构、版本、可执行文件字节与归档摘要。本地签名未公证，保留 0.88 和历史诊断材料待归档。

### 2026-12-20 iOS 0.101.56（357，已签名，未覆盖实机）

触碰进度条圆点但未跳转时，保留上次跳转的撤销按钮及原五秒时限。拖动实际生效后更新撤销位置，锁定控制仍清除撤销。

iPhone 18 Pro 模拟器 testPausedNativeScrubber 复现误碰后撤销消失。修复后 iPhone 和 iPad Air 模拟器验证点击圆点后可撤销到原位置且保持暂停，再次拖动两秒后轻触圆点保留按钮且四秒内自动消失。锁定和退出后的进度检查通过。

保留 .local-data/delivery/WWP-iOS-0.101.56-357-*、SHA256SUMS 以及 .local-data/apple/ 下的 WWP-iOS-0.101.56-357、snapshot357*、paused357before.log、paused357.log、air357.log。两份 IPA 预检通过，三台实机仍为 350，恢复材料与历史诊断保留。

### 2026-12-20 iOS 0.101.55（356，已签名，未覆盖实机）

按住进度条圆点向上微调时允许最多 3 点横向偏移，靠近两端时按剩余距离缩小容差。超过容差后连续过渡到普通拖动。轻微偏移后松手不会跳回按下时的位置。

iPhone 18 Pro 模拟器 testHourScrubber 复现向上拖动时仅偏移 2 点导致 30:11 回退至 29:57。修复后暂停位置不变，播放中上移并按住四秒，松手后读到 30:17。iPad Air 模拟器通过同一组用例，包括片尾、正常横拖、双向微调及自动隐藏。未在实机验证手感。

保留 .local-data/delivery/WWP-iOS-0.101.55-356-*、SHA256SUMS 与 .local-data/apple/ 下的 WWP-iOS-0.101.55-356、snapshot356*、hour356before.log、hour356.log、air356.log。两份 IPA 已通过预检，三台实机仍为 350，保留恢复材料。旧诊断和中间产物待授权归档。

### 2026-12-20 iOS 0.101.54（355，已签名，未覆盖实机）

按住进度条圆点时先保留当前时间，横向移动最多 24 点后恢复按触点绝对位置定位。按住圆点垂直上移后直接松开不再发起原地跳转。画面横滑的默认上限仍为 36 分钟。

iPhone 18 Pro 模拟器 testHourScrubber 先复现片尾垂直上移导致 1:00:05 退到 57:57。修复后 iPhone 及 iPad Air 模拟器通过片尾和中段上移不变、跨小时布局、暂停保持、双向微调及工具栏自动隐藏测试。未覆盖安装，三台实机仍为 350。

保留 .local-data/delivery/WWP-iOS-0.101.54-355-*、SHA256SUMS 及 .local-data/apple/ 下的 WWP-iOS-0.101.54-355、snapshot355*、hour355before.log、hour355.log、air355.log。两份 IPA 已通过校验，保留 350 恢复材料和未归档的旧诊断记录。

### 2026-12-20 iOS 0.101.53（354，已签名，未覆盖实机）

普通短剧频道和「仅短剧」搜索只接收标记为 extras 的内容。已标为 library 或未注明分类的作品保留在影视范围。有切换权限的用户在限定范围无匹配时可点「搜索全部」，保留关键词。专区独立按权限分组，不显示跨范围入口。

本地服务与 iPhone 18 Pro 模拟器 testMixedChannels 通过，覆盖混入普通电影和缺少分类、保留关键词扩搜、切换范围、恢复记录、短剧播放、权限刷新。iPad Air 模拟器 testParentGate 验证专区无匹配时不显示普通片名和扩搜按钮、重新上锁、解锁续播。macOS 仅共享文件类型检查。未验证生产数据和实机界面。

保留 .local-data/delivery/WWP-iOS-0.101.53-354-*、SHA256SUMS 与 .local-data/apple/ 下的 WWP-iOS-0.101.53-354、snapshot354*、mixed354before.log、mixed354.log、private354.log、mac354-type.log。两份 IPA 已校验，三台实机仍为 350。保留 350 恢复材料，历史中间产物待授权归档。

### 2026-12-20 iOS 0.101.52（353，已签名，未覆盖实机）

有普通短剧入口的用户搜索时可选「全部」「仅影视」「仅短剧」。仅影视使用站点默认搜索范围并过滤标为 extras 的结果。相同关键词保留最后一次成功搜索的范围。专区固定在本区，重新上锁后清除专区搜索记录。

本地服务通过 iPhone 18 Pro 模拟器 testMixedChannels（三种范围、错误归类过滤、最近搜索、播放、权限刷新）、iPad Air 模拟器 testParentGate（普通与专区搜索隔离、重新上锁、续播）。MacSearch353 --searches 验证共享搜索记录模型，未改 Mac 界面。未在生产片库或实机验证搜索。

保留 .local-data/delivery/WWP-iOS-0.101.52-353-*、SHA256SUMS 和 .local-data/apple/ 下的 WWP-iOS-0.101.52-353、snapshot353*、mixed353.log、private353.log、MacSearch353 与 mac353search.log。两份 IPA 已签名、解压和核对源码，三台实机读回仍为 350。保留 350 恢复材料，旧中间产物待授权归档。

### 2026-12-20 iOS 0.101.51（352，已签名，未覆盖实机）

片单更新分类后，当前页最后一部普通影片被隐藏时仍可加载更多。分页返回的所有作品都被过滤或已经存在时自动向后查找，每次最多额外三页。用尽次数后保留手动入口。搜索接口未修改。

本地服务和 iPhone 18 Pro 模拟器 testZoneShelf 先复现原翻页入口消失，再验证偏移量 0 至 9 各一次、传递片库版本、重复与受限内容过滤、自动停止及手动继续。iPad Air 模拟器 testPageRetryAfterSearch 验证翻页受限后搜索、清空、等待并重试，偏移量 0、1、1，无意外请求。Mac 共享源码通过类型检查，未重新发包。

保留 .local-data/delivery/WWP-iOS-0.101.51-352-*、SHA256SUMS 与 .local-data/apple/ 下的 WWP-iOS-0.101.51-352、snapshot352*、zone352before.log、zone352.log、retry352.log 和 mac352-type.log。两份 IPA 通过签名与源码校验，三台实机读回均为 350。保留 350 恢复材料，旧诊断和构建产物待授权归档。

### 2026-12-20 iOS 0.101.50（351，已签名，未覆盖实机）

专区 AVPlayer 明确指定进入后台暂停。原有 SwiftUI 后台处理仍负责保存进度、取消取址、移除播放项并重新上锁。普通影片的画中画和后台策略保持原样。

本地服务与 iPhone 18 Pro 模拟器 testPrivateBackgroundGrant 验证取址时按 Home，唯一请求被取消，未读取媒体，返回要求 PIN，退出后无续播卡。iPad Air 模拟器 testParentGate 验证专区播放中按 Home、返回上锁、重启恢复登录、跨区隐藏及重新解锁恢复进度。未验证实体设备的控制中心、锁屏信息或外接播放。

保留 .local-data/delivery/WWP-iOS-0.101.50-351-*、SHA256SUMS、.local-data/apple/ 下 WWP-iOS-0.101.50-351、snapshot351*、private351.log 及 active351.log。两份 IPA 的签名和钥匙串组与已安装的 350 一致，保留 350 回退材料。历史诊断和构建产物留待授权归档。

### 2026-12-20 iOS 0.101.49（350）

片库、片单和详情缺少统一的版本顺序。同一次登录中，已标记为专区或未知分类的作品不会被迟到的普通列表重新公开。两个专区的标签冲突时先隐藏，退出登录后重新判断。已在 iPhone 18 Pro 模拟器 testZoneShelf 复现旧首页重新显示 home。修复后退出专区时普通作品 safe 仍可见，home、private、adult、unknown 均不可见。四次片单读取，零意外请求。Mac 共用过滤逻辑，MacStream350Zones --short-migration 通过，0.88 已打包版本不含本次修改。

iPad Air 模拟器 testParentGate 通过。两台 iPhone 和 iPad Air 从 321 覆盖安装后用 devicectl 分别读回 0.101.49（350）。未安装 iPad mini，未打开实机账号或播放生产影片。现用两个开发描述文件分别于北京时间 2026-12-24 21:40 和 21:44 到期。

保留 .local-data/delivery/WWP-iOS-0.101.49-350-*、SHA256SUMS、.local-data/apple/ 下 WWP-iOS-0.101.49-350、snapshot350*、zone350before.log、zone350.log、private350.log 及 MacStream350Zones 和 mac350Zones-short-migration.log。签名和钥匙串访问组与 321 相同。保留原 321 恢复材料和 349 包，历史构建及诊断记录待授权归档。

### 2026-12-20 macOS 0.88（89，未覆盖安装）

Mac 共用 iOS 家长锁。普通短剧、片单、搜索、继续观看均按当前区域过滤，混合权限的未分类历史先隐藏。进入「专区」后先验证本机六位 PIN，再按会员权限选择分区。可用设置 PIN 的账号密码重置。切出应用、切换侧栏、最小化、切换系统会话或屏幕休眠会重新上锁。成人专区仅预留权限入口。

Apple Silicon 本地模拟服务通过 MacStreamChecks --short-migration（含模拟验证成功、取消后拒绝迟到结果、跨区拒绝和历史隔离）、--short-autoplay（第 1、26、29 集）、--buffer。iPad Air 模拟器 testParentGate 通过。未实测 Mac 钥匙串交互和窗口切换、Intel、生产影片或 iOS 实机。

本机保留 .local-data/apple/mac88-build、mac88-verify、MacStream88、MacStream88Zones 与 mac88 开头的日志。交付文件 .local-data/delivery/WWP-Mac-0.88.zip 解压后校验签名、二进制一致性、双架构与版本，摘要已复核并记入 SHA256SUMS。仅本地签名，未公证。上一版本构建和诊断日志可后续归档，本轮保留。

### 2026-12-20 macOS 0.87（88，未覆盖安装）

Mac 在线播放器共用 iOS 的胶片转盘和传输速度。取址与缓冲时优先从 AVPlayer 日志估计媒体接收速度，缺少增量时改看设备网络接口并标注「设备 ↓」，尚无有效样本显示 — KB/s。失败后仍提供出错原因和重试入口。此项移植不包括 iOS 的专区家长锁，Mac 仍按原有分组显示。tvOS 未调整。

Apple Silicon 上用 MacStreamChecks --buffer 和本地服务模拟断流，最终一次在 12.32 秒停住，界面速度读到设备 0.0 KB/s，暂停后隐藏且进度不动，恢复后读回 14.53 秒，取址一次。测试进程仅采样回环接口。iPhone 模拟器和横屏 iPad Air 模拟器（reelMac87air.log）分别运行 testManualReconnect，限速测试均读到 8.2 KB/s 并手动恢复。Release 解压后校验本地签名、可执行文件字节、arm64 和 x86_64 架构以及归档摘要。未在 Intel、生产站点或 iOS 实机测试。未公证。

保留 .local-data/delivery/WWP-Mac-0.87.zip、SHA256SUMS 以及 .local-data/apple/ 的 mac87-build、mac87-verify、mac87-final.log、MacReel87、mac87-reel.log 和 reelMac87phone.log。保留 0.86 回退包，首轮 MacStream87、mac87-buffer.log 和 mac87-release.log 可待授权归档。iOS 已签名的 349 包仍对应原冻结源码。

### 2026-12-20 iOS 0.101.48（349，已签名，尚未实机安装）

读取家长锁时直接返回钥匙串内的重试截止时间。连续五次错误后显示实时秒数，禁用输入、提交和修改 PIN，到期自动恢复。等待期间仍可返回普通库、退出登录或使用家长账号找回 PIN。修改 PIN 时旧码验证触发等待，也会退回同一倒计时。沿用设备共享的尝试记录。

iPhone 18 Pro 模拟器 testParentCooldown 使用本地测试服务。混合会员连续输错四次，换成人会员再输错一次。第一次读到 29 秒，重启前 26 秒，重启后 19 秒。验证按钮禁用、进入找回并取消、到期恢复、正确 PIN 解锁、再次上锁后单次错误不会立即再触发倒计时。无播放请求或残留会话。macOS 共享源码仅类型检查。两套包的签名与钥匙串组匹配 321，未执行实机覆盖。

保留 .local-data/delivery/WWP-iOS-0.101.48-349-*、SHA256SUMS 与 .local-data/apple/ 下的 WWP-iOS-0.101.48-349、snapshot349*、fit349mactype.log 和 cool349.log。保留 321 恢复包与 348 待选安装包，旧测试产物留待授权归档。

### 2026-12-20 iOS 0.101.47（348，已签名，尚未实机安装）

家长锁和选择专区页面在可用高度不足时可以滚动。横屏紧凑布局收起装饰图标并降低间距。PIN 输入满 6 位后收起键盘，保留明确的确认按钮。家长验证邮箱键盘的下一步移到密码框，密码框完成键收键盘，不直接发起验证。取消时清空家长表单。

iPhone 18 Pro 模拟器 testParentLandscape 在 347 复现邮箱回车后密码框无焦点。348 首轮遇到取消时系统密码保存提示，补上取消清除和系统提示处理后复测通过。横屏输错 PIN 并进入找回，输入邮箱回车后不点击密码框直接输入，再按完成，验证下一步按钮可点击，取消后能返回普通片库，未发起密码校验和播放请求。macOS 共享代码仅类型检查。

iPad Air 模拟器本地 testParentRecovery 通过，验证修改 PIN、两次输入不一致、错误密码及非原账号拒绝、503 等待后保留输入重试、重启后只接受新 PIN。三次登录、四次身份核对，无播放请求或残留会话。

iPhone 18 Pro 模拟器 testParentUpgrade 覆盖安装 321 → 348 通过。普通首页恢复登录且不显示旧专区记录，拒绝错误密码与另一账号，验证原账号、设置 PIN 并选择专区后，从续播卡打开不在首页的短剧，升级前后章节进度均为 9 秒。章节从文件第 3 秒开始，续播后推进到第 15 秒。两次播放使用同一原始会话，服务端记录无意外请求及残留会话。保留 .local-data/apple/upgradeLock348/current.app、upgrade321/current.app 和 upgradeLock4-348.log。实际设备验收步骤见下方「321 升级到 348 的真机验收」。

保留 .local-data/delivery/WWP-iOS-0.101.47-348-*、SHA256SUMS 和 .local-data/apple/ 下的 WWP-iOS-0.101.47-348、snapshot348*、fit348mactype.log、land347.log、land348*、retryAir348.log。321 恢复包和 347 对照包继续保留。旧诊断日志和截图可待授权归档，本次未清理。

### 2026-12-20 iOS 0.101.46（347，已签名，尚未实机安装）

家长锁保护的在线播放器不提供画中画入口，画中画控制器在创建前检查许可。该调整避免用户在切换到其他应用时发现专区播放器已上锁退出。普通在线和本地播放器继续使用系统能力判断。播放帮助修正画中画位置为画面左侧。

同一台 iPad Air 模拟器 testParentGate 确认 BL 播放时时间轴与锁定按钮可见，画中画入口不存在，切后台再返回要求 PIN，未保留播放器界面。iPad Air 模拟器 testFloatingPlayback 使用本地服务，普通影片进入画中画，回到主屏再返回，时间由 3 秒推进至 10 秒。关闭画中画并再次切后台后保持暂停。iPhone 18 Pro 模拟器未出现普通画中画按钮，testFloatingPlayback 在检查按钮时失败，与 217 的模拟器观察一致，未验证真实 iPhone。macOS 共享代码仅检查类型。保留 .local-data/delivery/WWP-iOS-0.101.46-347-*、SHA256SUMS 及 .local-data/apple/ 的 WWP-iOS-0.101.46-347、snapshot347*、fit347mactype.log、pip347.log、pip347shots、pipAir347.log 和 private347.log。321 实机恢复包与 346 对照包保留，旧测试输出留待后续授权归档。

### 2026-12-20 iOS 0.101.45（346，已签名，尚未实机安装）

每次打开 iOS 在线片单或手动刷新时，等待本次请求成功后再显示条目。失败时可点右上角刷新。过滤资产编号不一致、无元数据、分组未知和不属于当前区域的条目。新的受限分组同步用于检查旧片库卡片、详情页及播放入口。信息不一致时暂时隐藏，仍依赖站点正确标注作品。

iPhone 18 Pro 模拟器 testShelf 验证标记、跨设备冲突、筛选和删除。iPad Air 模拟器 testZoneShelf 以本地测试账号连续读取四次片单，验证普通区不显示 BL、成人或未知分组，第二次读取延迟 2.2 秒再返回 503 时隐藏缓存。手动刷新后新标 BL 的旧作品从普通片单和首页移除，在 BL 专区可见，想看、在看和看过按分区筛选，测试结束无残留会话。macOS 共享代码通过类型检查，未验证真实站点或实机。

保留 .local-data/delivery/WWP-iOS-0.101.45-346-*、SHA256SUMS，以及 .local-data/apple/ 的 WWP-iOS-0.101.45-346、snapshot346*、fit346mactype.log、shelf346.log 和 zoneShelf346.log。保留 321 实机恢复包和 345 对照包，历史测试构建和日志待后续授权归档。

### 2026-12-20 iOS 0.101.44（345，已签名，尚未实机安装）

对旧版只有短剧标记、无普通短剧确认记录的本机进度，在家长通过 PIN 并选择专区、专区列表加载后核实详情。各专区合计最多自动核实 5 部，普通库另计 5 部。只显示匹配当前专区的续播卡。切换区域、退出或后台上锁使未完成的旧请求失效。超出数量、无法核实或缺失原播放版本的条目不会通过这个步骤自动补入。旧记录没有细分专区，因此选择一个专区后也可能向站点查询另一专区作品的分组，不会因此发放播放地址。

iPhone 18 Pro 模拟器 testParentUpgrade 从 321 直接覆盖到 345，本地服务刻意从专区首页移除原作品。升级前章节进度 9 秒，升级后普通库没有对应卡片。服务端检查专区首页请求之前未读取该作品详情。开启专区后从续播卡进入，标签、详情进度一致，播放至文件第 15 秒，最终无残留会话。macOS 共享源码仅做类型检查。

iPad Air 模拟器 testParentGate 以本地混合会员播放 BL 短剧，退后台、重启，先进入成人专区，退出后再次解锁选择 BL。普通库与成人专区均未出现该续播卡，BL 专区首页没有旧作品但显示其续播卡。重启后服务端仅收到一次旧作品详情核实请求，发生在专区列表请求之后。

保留 .local-data/delivery/WWP-iOS-0.101.44-345-*、SHA256SUMS 与 .local-data/apple/ 下的 WWP-iOS-0.101.44-345、snapshot345*、fit345mactype.log、build345.log、upgradeLock345、upgradeLock4-345.log 和 areaAir345.log。321 恢复包与 344 对照包继续保留。既有模拟器构建和诊断日志留待授权归档。

### 2026-12-20 iOS 0.101.43（344，已签名，尚未实机安装）

混合会员的普通片库加载后，对当前列表尚未确认的本机最近进度发起有限的详情核实。单次登录最多尝试 5 个不同作品，串行、间隔至少一秒，遇到网络或限流错误结束当前轮。无章节标记的普通影片可参与核实。有短剧标记的记录仅在本机曾明确按普通短剧保存时才可参与。旧版未标明是否普通的短剧仍须等目录返回该作品。新字段 publicShortKeys 与本地进度一起原子写入，不上传，并且只用于选取请求，无法单独让卡片显示。详情必须匹配作品和原播放版本，仍由最新返回的分组决定可见性。已识别为专区的记录不会触发普通首页的自动详情请求。其他作品随用户浏览或搜索逐步恢复。

iPhone 18 Pro 模拟器 testOffPageResume 使用本地混合会员和普通短剧。首次重启首页不再包含该作品，核对后从续播卡打开，详情进度与重启前相同。第二次重启详情改成 BL，确认没有普通续播卡或全部记录入口。服务端验证三次启动均有详情读取、两次播放、无残留会话。macOS 共享代码仅做类型检查。保留 .local-data/delivery/WWP-iOS-0.101.43-344-*、SHA256SUMS 和 .local-data/apple/ 下的 WWP-iOS-0.101.43-344、snapshot344*、fit344mactype.log、off344.log、upgradeLock344 和 upgradeLock4-344.log。321 恢复包与 343 对照包保留，未删除历史诊断。

iPad Air 模拟器 testParentUpgrade 从 321 覆盖到 344。升级后普通首页未显示 BL 卡片，恢复会话至首次账号验证前没有详情请求。原账号验证并设置 PIN 后进入 BL 专区，原章节进度 9 秒加起点 3 秒，续播至文件第 15 秒。服务端确认两次播放沿用同一登录会话，最终无残留会话。

### 2026-12-20 iOS 0.101.42（343，已签名，尚未实机安装）

从旧版本自动恢复邮箱会员登录，或手动登录后超过两分钟，未设 PIN 的设备可在「专区」选择「验证账号密码」。使用独立临时会话验证当前站点和会员身份，完成后尝试注销临时会话。验证成功后须在 90 秒内完成两次 PIN 输入。离开验证页、切换片库或应用失活后不保留本次验证。已有 PIN 仍须使用 PIN 解锁，忘记 PIN 仍需验证当初设码的账号。旧通行码账号初设继续使用手动重新登录流程。

iPhone 18 Pro 模拟器在本地测试服务分别从 321 覆盖升级到 342 和 343。两次都先确认普通库已加载，BL 片名卡和续播卡不可见。343 拒绝错误密码、另一账号的有效凭据，验证原账号后设置 PIN，选择 BL 短剧。旧版章节相对进度 9 秒，章节起点 3 秒，升级后详情显示相同相对位置，播放推进到文件第 15 秒。测试服务要求两次播放都使用原会话，原会话未提前退出，三次成功登录、四次身份核对、最终无残留会话。只验证了模拟器和本地服务。macOS 共享源码完成类型检查。

iPad Air 模拟器 testParentRecovery 通过，验证修改 PIN、错误密码和非原账号拒绝、503 等待 8 秒后原输入重试、重启后旧 PIN 失效且新 PIN 能进入专区。无播放请求，无残留会话。保留 .local-data/apple/retryAir343.log。

保留 .local-data/delivery/WWP-iOS-0.101.42-343-*、SHA256SUMS 和 .local-data/apple/ 的 WWP-iOS-0.101.42-343、snapshot343*、build343.log、fit343mactype.log、upgrade321、upgradeLock342、upgradeLock343、upgradeLock4-342.log、upgradeLock4-343.log。保留 321 实机恢复包和 342 对照包。签名和钥匙串组与 321 匹配，两套描述文件分别于 2026-12-24 21:40 和 21:44（上海时间）到期。历史模拟器构建与测试日志列为后续归档候选，未做清理。

### 2026-12-20 iOS 0.101.41（342，已签名，尚未实机安装）

342 将 338 的整库锁改成专区锁。普通影视库和普通短剧无需 PIN。拥有相关权限时只出现「专区」，先验证设备共用的 6 位 PIN，再按会员权限展示可选区域。首次设置需要家长手动登录后在两分钟内完成，自动登录、切换到本地片库或退后台均不能继续初设。家长应在交给儿童前完成设置。修改和找回沿用 339–340 的流程。退出专区、切到本地、进入后台或重启都会撤销解锁。

普通浏览、搜索、片单、详情和播放按作品 accessGroups 检查，成人标记优先于 BL，未知独立分组不进入普通列表。extras 表示短剧，不单独触发家长锁。切区重建导航和搜索状态。曾有专区权限的账号仅显示本次服务端返回已确认归属的续播卡，未加载的作品保留进度。依赖服务端准确标注，客户端分区不改变网站、其他平台或服务端的授权。成人分类只用本地模拟数据验证，未接入实际成人片库。

本地验证用 testParentGate，覆盖普通短剧跨页、搜索、取消、错误 PIN、分区选择、分区播放、切换片库、后台和重启。macOS 仅做 Swift 类型检查。当前交付及恢复保留 .local-data/delivery/WWP-iOS-0.101.41-342-*、SHA256SUMS、.local-data/apple/WWP-iOS-0.101.41-342、snapshot342*、fit342mactype.log 和 area*342*。保留 321 实机恢复包。旧的 zone342* 调试输出可在后续获准归档时处理，本次未清理。

### 2026-12-20 iOS 0.101.40（341，已签名）

画面左中右双击统一暂停或继续，保留横滑 seek、左亮度右音量、长按倍速。原双击间隔只供外接键盘 ⌘ 方向键使用。时间按钮长按提供十秒跳转菜单。顶部片名和常用操作，左侧画中画（可用时）、锁定、旋转，底部播放、时间轴、音轨（多音轨时）和 iPad 全屏。iPhone、iPad Air 模拟器 testPictureTaps 通过横竖屏、隐藏控件双击及横滑。未完整复跑历史手势和本地播放套件。

在线视频载入和缓冲使用五孔胶片盘。每 2.4 秒转一圈，减弱动态效果下静止。每秒按播放器访问日志字节增量采样，日志未增长时标注“设备 ↓”显示设备接收速度（含其他流量）。无有效样本显示 — KB/s，保留错误信息和手动重连。iPhone 慢启动、断流及两端限速重连通过。WWP_LIMITED_TRANSFER=1 配合 testManualReconnect，每个挂起响应每 250ms 写入 1024 字节，允许播放器并发请求。模拟器使用回环接口，未测实机 Wi-Fi、蜂窝或生产源。

保留 .local-data/delivery/WWP-iOS-0.101.40-341-*、SHA256SUMS、WWP-341-player.mp4 和 WWP-341-spinner.gif，以及 .local-data/apple/ 下 WWP-iOS-0.101.40-341、snapshot341*、fit341mactype.log、last341.log、faceAir341.log、reel341.log、buffer341.log、meter341.log、finalReel341.mov 和 finalReel341.log。早期录制 airReel341、试验截图及中间测试日志可归档。两份 IPA 签名、源码及 321 升级签名和钥匙串组检查通过。保留 340 回退，实机仍为 321。

补充验证 test-upgrade-resume.py --parent-lock 在 iPhone 模拟器从 321 覆盖升级 340，恢复旧登录后无片库或播放请求，重新登录并设 PIN 后恢复 BL 卡片和 9 秒集内进度，继续播放通过。保留 .local-data/apple/upgrade321/current.app、upgradeLock340/current.app、upgradeLock4-340.log。

### 2026-12-20 iOS 0.101.39（340，已签名）

家长账号恢复 PIN 遇到网络错误、临时服务故障或限流时，当前表单保留邮箱与密码以便手动重试。站点指定 Retry-After 时显示倒计时，禁止提前提交。密码错误、账号不匹配或验证成功后清空密码，退出恢复流程即丢弃表单。新 PIN 验证时限到期会清空未完成的输入并要求重新验证。

testParentRecovery 使用本地服务返回 503 并要求等待 8 秒。检查按钮禁用、邮箱保持、到期手动提交原凭据、服务端未提前收到请求、新 PIN 重启后可用、无残留会话。未验证生产账号或实体设备。保留 .local-data/delivery/WWP-iOS-0.101.39-340-*、SHA256SUMS 和 .local-data/apple/ 下的 WWP-iOS-0.101.39-340、snapshot340*、fit340mactype.log、retryPhone340.log、retryAir340.log。两份 IPA 签名、源码摘要及 321 升级签名和钥匙串组检查通过。保留 339 可回退，实机仍为 321。

签名后补测 testParentExpiry，应用代码与 340 快照相同。iPhone 18 Pro 模拟器使用本地服务，家长验证通过并填写第一遍新 PIN 后分别切后台、等待实际 90 秒有效期结束。前者返回锁屏，后者要求重新验证，未确认的新 PIN 无效，原 PIN 可解锁。三次登录、三次身份核对、无播放请求和残留会话。保留 .local-data/apple/expireParent340.log。复测用下面的命令。

```sh
node --import tsx apps/apple/test-online.mjs -destination "platform=iOS Simulator,id=$SIMULATOR" -only-testing:WWPUITests/OnlineTests/testParentExpiry
```

### 2026-12-20 iOS 0.101.38（339，已签名）

锁屏可选「修改 PIN」验证原 PIN，或「忘记 PIN？」通过独立会话重新验证设置家长锁的账号邮箱和密码。创建时把站点和会员 ID 的摘要与 PIN 校验记录一起写入设备钥匙串，管理员使用站点管理员身份。临时登录验证后请求注销，不替换原会员登录。其他会员不能重置。仅通行码账号和 338 已建立且无归属的记录只能使用原 PIN 修改。当前 321 实机没有旧 PIN 记录。

验证有效 90 秒，切到后台取消流程。两次输入一致后使用新盐更新整条记录，保持锁定，需重新输入新 PIN。取消或确认不一致保留旧记录。testParentRecovery 使用本地服务，覆盖原 PIN 错误、取消、修改成功、旧 PIN 失效、家长密码错误、其他会员验证被拒、家长账号重置、重启后新 PIN 解锁及原账号退出。未验证生产账号或实机。

保留 .local-data/delivery/WWP-iOS-0.101.38-339-*、SHA256SUMS 和 .local-data/apple/ 下的 WWP-iOS-0.101.38-339、snapshot339*、fit339mactype.log、lockAir339.log、resetPhone339.log、resetAir339.log。两份 IPA 签名、源码摘要及 321 升级签名和钥匙串组检查通过。保留 338 供回退，未覆盖安装。

### 2026-12-20 iOS 0.101.37（338，已签名）

家长锁按账号权限保护整个在线库，覆盖 extras、BL、成人权限及管理员，混合会员也需解锁。独立 6 位 PIN 由家长在本机首次手动登录后设置两次。自动恢复登录且未设置时须退出再登录。设备共用钥匙串校验记录，随机盐、PBKDF2-HMAC-SHA256、600000 轮，使用 WhenUnlockedThisDeviceOnly。连续错误 5 次起等待 30 秒，后续翻倍至 960 秒。没有默认 PIN、重置或找回入口。交给孩子前请完成设置并主动上锁。在同一次已解锁的在线库会话中切换频道不重复验证。

切换片库、返回后台、重启后需重新验证。失活时加窗口遮罩，进入后台停止播放，播放地址申请前后检查锁状态。iPhone 18 Pro、iPad Air 模拟器 testParentGate 使用本地 BL 会员，验证确认不一致、错误 PIN、切换片库、播放退后台、重启恢复、退出登录，两个测试各一次播放授权，退出无残留会话。iPad Air 普通会员 testMergedSite 通过，未出现家长锁。未验证成人频道、实机后台预览及生产站点。既有 321 实机没有此功能。

签名后新增 testParentCooldown，应用代码与 338 快照一致。iPhone 18 Pro 模拟器混合会员连续错 4 次，退出并切换到模拟成人权限账号，第 5 次错误触发 30 秒限制。重启后正确 PIN 仍受限，到期解锁成功，下一次错误重新计数。两次登录、三次身份校验、无播放授权、无残留会话。保留 .local-data/apple/{cool338,plain338}.log。未测试连续加倍至上限。复测命令如下。

```sh
node --import tsx apps/apple/test-online.mjs -destination "platform=iOS Simulator,id=$SIMULATOR" -only-testing:WWPUITests/OnlineTests/testParentCooldown
```

保留 .local-data/delivery/WWP-iOS-0.101.37-338-*、SHA256SUMS 以及 .local-data/apple/ 下的 WWP-iOS-0.101.37-338、snapshot338*、fit338mactype.log、lockPhone338.log、lockAir338.log。两份 IPA 验签、源码摘要和 321 升级签名及钥匙串组通过，签名配置有效期至 12 月 24 日晚。保留 337 可回退，pin*338 早期诊断列为归档候选。

### 2026-12-20 iOS 0.101.36（337，已签名）

站点续播使用当前登录期间已核对的普通合并剧集章节表，按影片、文件、时长及标签匹配后显示集内和整段时间。章节表不落盘，退出登录清除。正常列表及空列表可刷新，保留搜索词。服务端仍使用文件时间。

iPhone 18 Pro、iPad Air 模拟器 testMergedSite 使用本地服务，站点标题冲突或时长变化时只展示文件进度，匹配后显示第 4 集 2 秒、整段 6 秒。与本机第 5 集对比并采用后从第 4 集播放。四次读取进度，无上传，iPad 复核刷新后保留查询。线上与实机未测。

337 签名后补充双端回归，应用源码与签名快照一致。iPhone 18 Pro 和 iPad Air 模拟器分别作为发送端，使用同一本地服务中的同一会员、独立登录。发送端开启同步并在第 5 集保存整段 12 秒，接收端先播放第 4 集获取章节表，再从站点记录采用第 5 集 3 秒并播放。两轮均无接收端回写、无残留会话。补测 testFreshSeries 双向首次登录，未打开剧集时先显示文件时间，采用后按章节续播第 5 集 3 秒，两次授权且无残留会话，保留同目录 fresh337.log、freshReverse337.log。保留 .local-data/apple/{paired337,reverse337}.log。复测时交换两个已启动模拟器的 UUID 运行两遍。

```sh
WWP_SECOND_SIMULATOR="$RECEIVER" node --import tsx apps/apple/test-online.mjs -destination "platform=iOS Simulator,id=$SENDER" -only-testing:WWPUITests/OnlineTests/testPairedSeries
```

保留 .local-data/delivery/{WWP-iOS-0.101.36-337-*,SHA256SUMS}、.local-data/apple/{WWP-iOS-0.101.36-337,snapshot337*,fit337mactype.log,refresh337.log,refreshAir337.log}。两份 IPA 验签、源摘要及 321 升级签名和钥匙串组核对通过。实机保留 321，336 可回退，site337.py、site337.log 和 mismatch337.log 可归档。

### 2026-12-20 iOS 0.101.35（336，已签名）

普通合并剧集的首页卡片、快捷续播和历史列表显示集号及集内进度。账号进度快照新增可选 series 字段，单独保存普通剧集显示时间，保留短剧权限标记和站点同步文件时间。旧快照可在查看详情后补齐。

iPhone 18 Pro 与 iPad Air 模拟器 testMergedPicker 使用本地样片，退出后重启应用，打开详情前卡片恢复第 5 集 00:07，历史显示 00:07 / 00:15。历史重进详情后续播、重播本集、片头播放通过。iPhone testRestrictedConflict 验证失去短剧权限后隐藏受限记录及冲突片名。macOS 类型检查通过，线上与实机未测。

保留 .local-data/delivery/{WWP-iOS-0.101.35-336-*,SHA256SUMS}、.local-data/apple/{WWP-iOS-0.101.35-336,snapshot336*,fit336mactype.log,reopen336.log,reopenAir336.log,restricted336.log}。两份 IPA 验签、源摘要及 321 升级签名和钥匙串组核对通过。实机保留 321，335 可回退，home336.py、home336.log、restore336.log 和 restore336shots 可归档。

### 2026-12-20 iOS 0.101.34（335，已签名）

普通合并剧集有完整章节时，播放器和详情同时显示集内与整段进度。详情显示上次集号，可继续观看、重播本集或从片头播放。仍用文件时间保存进度。片头引入段和不完整章节回退到文件进度。

iPhone 18 Pro、iPad Air 模拟器 testMergedPicker 从第 4 集滑至第 5 集，核对暂停时集内时间、文件时间与退出后详情一致，再依次验证续播、重播本集、从片头播放。各五次预期取址，无意外请求或残留会话。macOS 共享逻辑验证章节边界和缺失时间表。使用本地样片，线上与实机未测。

保留 .local-data/delivery/{WWP-iOS-0.101.34-335-*,SHA256SUMS}、.local-data/apple/{WWP-iOS-0.101.34-335,snapshot335*,fit335mactype.log,progress335.log,progressAir335.log,macProgress335*}。两份 IPA 验签、源摘要及 321 升级签名和钥匙串组核对通过。实机保留 321，334 可回退，progress335.py 和 MacProgress335 可归档。

### 2026-12-20 iOS 0.101.33（334，已签名）

普通合并剧集在明确集号范围、章节完整连续且起点在实测时长内时，将章节提供给横滑预览、进度条和时间跳转面板。缺失或冲突时保留整段时间。定时暂停跳过第一集起点，避免在片头引入段结束时误停。

iPhone 18 Pro 和 iPad Air 模拟器 testMergedPicker 暂停状态横滑往返第 4、5 集，整段 16 秒对应第 5 集第 7 秒，落点集号一致且保持暂停。iPhone testChapterStop 短剧定时暂停回归通过。macOS 共享逻辑验证完整、截短、无时长及缺失章节。使用本地样片，线上与实机未测。

保留 .local-data/delivery/{WWP-iOS-0.101.33-334-*,SHA256SUMS}、.local-data/apple/{WWP-iOS-0.101.33-334,snapshot334*,fit334mactype.log,swipe334.log,swipeAir334.log,stop334.log,macTimeline334*}。两份 IPA 验签、源摘要及 321 升级签名和钥匙串组核对通过。实机保留 321，333 可回退，MacTimeline334 可归档。

### 2026-12-20 iOS 0.101.32（333，已签名）

普通剧集详情与选集标题按季合并集号区间，显示已收录的不同集数。相邻同季、同集号范围的文件显示版本序号。无法确定集号或季号信息不完整时按文件数显示。保留列表文件序号和筛选计数。

iPhone 18 Pro 和 iPad Air 模拟器 testSeriesVersions 验证两集四文件显示已收录 2 集，保持 1080p 往返切集，版本位置从 1/2 到 2/2，列表显示 4 / 4 项。macOS 共享逻辑测试覆盖重叠区间、缺集、重复、未知和合并文件。仅本地样片，线上与实机未测。

保留 .local-data/delivery/{WWP-iOS-0.101.32-333-*,SHA256SUMS}、.local-data/apple/{WWP-iOS-0.101.32-333,snapshot333*,fit333mactype.log,count333.log,countAir333.log,macCount333*}。两份 IPA 验签、源摘要及 321 升级签名和钥匙串组核对通过。实机保留 321，332 可回退，count333.py 和 MacCount333 可归档。

### 2026-12-20 iOS 0.101.31（332，已签名）

普通剧集相邻且集号范围和季号相同的版本在切集时视为一组。下一组优先匹配当前剪辑版本、音轨语言列表、分辨率，匹配度相同则按切换方向就近选择。保留全部手动选项，不重排片单，不合并相隔的同集条目。

iPhone 18 Pro、iPad Air 模拟器 testSeriesVersions 使用本地两集四文件样片，详情往返和自动连播保持 1080p，选集列表保留四个文件。两次取址与读取，无意外请求或残留会话。macOS 共享逻辑测试覆盖剪辑版本优先、反向切集、重复末集和缺集。线上与真机未测。

保留 .local-data/delivery/{WWP-iOS-0.101.31-332-*,SHA256SUMS}、.local-data/apple/{WWP-iOS-0.101.31-332,snapshot332*,fit332mactype.log,versions332.log,air332.log,macVersions332*}。两份 IPA 验签、源摘要及 321 升级签名和钥匙串组核对通过。实机保留 321，331 可回退，versions332.py 和 MacVersions332 可归档。

### 2026-12-20 iOS 0.101.30（331，已签名）

普通剧集缺少独立集号时，解码时从完整标签识别第三集、第 ３ 話、S01E03、1x03、Ep.03 等。结构化集号优先，两端均有季号时不跨季自动切换。年份、分辨率或混合多集的标题不推断集号。已核对主线 apps/api/src/notion-source.ts 和 apps/web/src/cinema/format.ts，未改线上接口。

iPhone 18 Pro、iPad Air 模拟器 testLegacySeriesGap 验证第三集到 S01E05 不跳集且允许手动进入。iPhone testTapEndAuto 验证第一集到第二集正常连播。macOS 共享逻辑测试覆盖季号、全角、字段优先和搜索。使用本地样片，线上与实机未测。

保留 .local-data/delivery/{WWP-iOS-0.101.30-331-*,SHA256SUMS}、.local-data/apple/{WWP-iOS-0.101.30-331,snapshot331*,fit331mactype.log,legacy331.log,legacyAir331.log,oldAuto331.log,macLegacy331*}。两份 IPA 验签、源摘要及 321 升级签名和钥匙串组核对通过。实机保留 321，330 可回退，legacy331.py 和 MacLegacy331 可归档。

### 2026-12-20 iOS 0.101.29（330，已签名）

普通剧集相邻文件有明确集号但不连续时，详情页提示、禁用跨缺口的方向按钮，并停止自动连播。保留直接选集。没有明确编号的文件仍沿用原列表顺序。

本地样片 testSeriesGap 在 iPhone 18 Pro 和 iPad Air 模拟器验证第 3 集播完不自动跳到第 5 集，手动选第 5 集可播放。iPhone testMergedAuto 复核连续集号正常进入第 4 集。macOS 共享逻辑测试覆盖连续单集和缺集。线上与实机待测。

保留 .local-data/delivery/{WWP-iOS-0.101.29-330-*,SHA256SUMS}、.local-data/apple/{WWP-iOS-0.101.29-330,snapshot330*,fit330mactype.log,gap330.log,gapAir330.log,contiguous330.log,macGap330*}。两份 IPA 验签、源摘要及 321 升级签名和钥匙串组核对通过。实机保留 321，329 可回退，MacGap330 测试程序可归档。

### 2026-12-20 iOS 0.101.28（329，已签名）

普通剧集单集文件新增上一集按钮。限相邻且编号连续的文件。前一文件包含多集时按末集章节时间起播，无法核对末集时隐藏按钮。单集返回单集从片头播放。

iPhone 18 Pro 与 iPad Air 模拟器 testPreviousMerged 播放第 2 集后切到单独的第 4 集，上一集返回前一文件中从 19 秒开始的第 3 集。各三次预期取址，无异常请求或残留会话。macOS 共享逻辑验证连续单集、合并文件、缺集、时间越界。仅本地样片，线上与真机未测。

保留 .local-data/delivery/{WWP-iOS-0.101.28-329-*,SHA256SUMS}、.local-data/apple/{WWP-iOS-0.101.28-329,snapshot329*,fit329mactype.log,back329.log,backAir329.log,macBack329*}。两份 IPA 验签、源摘要及 321 升级签名和钥匙串组核对通过。实机保留 321，328 可回退，MacBack329 测试程序可归档。

### 2026-12-20 iOS 0.101.27（328，已签名）

播放器手动下一集从普通单集文件进入合并文件时，复用自动连播的目标集进度检查。直接选择整个文件仍保留原文件续播行为。

testSingleIntoMerged 在 iPhone 18 Pro 模拟器用 327 源码复现，第 5 集进度保存为 12 秒，从第 3 集点下一集后首次读到 14 秒。328 版 iPhone 和 iPad Air 模拟器均进入从文件 4 秒开始的第 4 集，各三次预期取址，无额外请求及残留会话。使用本地样片，线上与实机未测。

保留 .local-data/delivery/{WWP-iOS-0.101.27-328-*,SHA256SUMS}、.local-data/apple/{WWP-iOS-0.101.27-328,snapshot328*,fit328mactype.log,beforeSkip328.log,skip328.log,skipAir328.log}。两份 IPA 验签、源摘要及 321 升级签名和钥匙串组核对通过。实机保留 321，327 可回退，较早的模拟器诊断记录可归档。

### 2026-12-20 iOS 0.101.26（327，已签名）

普通剧集跨文件自动连播与片尾“播放下一集”进入合并文件时，仅在下一集时间范围内续播。后续集的旧进度不会跳过首集，缺少章节时间的合并文件从头播。已知集号不衔接或已有章节但无法确认起始集时不自动进入该合并文件。

本地样片先播放第 5 集到文件 12 秒，退出、选择第 3 集播完，iPhone 18 Pro 模拟器 testMergedAuto 与 iPad Air 模拟器 testMergedReview 均进入从文件 4 秒开始的第 4 集，各三次预期取址。macOS 共享逻辑测试通过，覆盖同集续播、边界和无章节回退。真机与线上片源待测。

保留 .local-data/delivery/{WWP-iOS-0.101.26-327-*,SHA256SUMS}、.local-data/apple/{WWP-iOS-0.101.26-327,snapshot327*,fit327mactype.log,history327.log,finalReview327.log,macHistory327*}。两份 IPA 验签、源摘要及 321 升级签名和钥匙串组核对通过。实机保留 321，326 可回退，auto327.py、auto327.log、review327.log 和早期 MacAuto327 可归档。

### 2026-12-20 iOS 0.101.25（326，已签名）

普通剧集合并文件有明确集号范围和章节时，播放工具栏显示当前集，手动上下集按相邻集号跳转。文件边界要求相邻文件编号衔接。缺失或冲突的目标不显示跳转按钮。未改自动连播和详情页文件切换。

iPhone 18 Pro 模拟器 testMergedPicker 覆盖同文件 2→1→2、5→4→5 及重复集号保护。iPad Air 模拟器 testMergedBoundary 验证第 3 集进入下一文件第 4 集（4 秒起点），上一集指向 3、下一集指向 5。各自只取两次地址，无异常请求与残留会话。macOS 共享逻辑测试覆盖实测时长截断和跨文件边界。使用本地样片，线上片源及实机未验证。

保留 .local-data/delivery/{WWP-iOS-0.101.25-326-*,SHA256SUMS}、.local-data/apple/{WWP-iOS-0.101.25-326,snapshot326*,fit326mactype.log,step326.log,cross326.log,macStep326*}。两份 IPA 验签、源摘要及 321 升级签名和钥匙串组核对通过。实机保留 321，325 可回退，steps326.py 和 MacStep326 可归档。

### 2026-12-20 iOS 0.101.24（325，已签名）

普通多文件剧集的版本选择器支持展开“分集播放”。需要明确起止集号、时长及有效章节时间。重复集号、同起点和越界章节不提供独立跳转。点击文件沿用原逻辑，点击分集直接起播。单文件仍沿用章节菜单。

iPhone 18 Pro 和 iPad Air 模拟器 testMergedPicker 本地样片通过，详情选第 2 集（11.5 秒），播放中切回第 1 集（0 秒），跨文件选第 5 集（9 秒）。均两次取址和读取，未显示歧义第 3 集或越界第 4 集，无意外请求或残留会话。macOS 类型检查通过。线上元数据覆盖和真机播放待测。

保留 .local-data/delivery/{WWP-iOS-0.101.24-325-*,SHA256SUMS}、.local-data/apple/{WWP-iOS-0.101.24-325,snapshot325*,fit325mactype.log,phone325.log,air325.log}。验签、源摘要、321 升级签名及钥匙串组通过。实机保留 321，324 为回退，merged325.py 和 merged325.log 为归档候选。

### 2026-12-20 iOS 0.101.23（324，已签名）

普通剧集搜索以“第 12 集”开头时匹配元数据中的单集或覆盖该集的区间，无集号时识别标题中的第12集、 第十二集。支持全角数字和规格组合，#002 仍表示列表第二项。只筛选文件，不改变文件内起播点。macOS 共享逻辑 11 条普通剧集、12 条短剧用例和旧进度迁移通过，Mac 安装包仍为 0.86。iPhone 18 Pro 模拟器 testSpecs 验证 #002 hdr 2160 和完成键。中文集号输入待真机复核。

保留 .local-data/delivery/{WWP-iOS-0.101.23-324-*,SHA256SUMS} 和 .local-data/apple/{WWP-iOS-0.101.23-324,snapshot324*,spec324.log,fit324mactype.log,macRangeWords324*}。两份 IPA 验签、源包摘要及从 321 升级的签名和钥匙串组校验通过。实机保留 321。323 可回退，macRange324*、MacRange324 和 range324.py 可归档。

### 2026-12-20 iOS 0.101.22（323，已签名）

版本与剧集和短剧搜索框聚焦时可一键收起键盘，保留当前查询，支持键盘完成键。iPhone 13 mini 模拟器 testLongShortPicker 通过，横屏第 96 集搜 12 后收键盘，唯一匹配可点，搜 999 后收键盘仍无匹配，两次清空均恢复 120 集并定位到第 96 集。追加普通剧集验证，应用代码与 323 快照一致。iPhone 18 Pro 模拟器 testSpecs 通过，输入 #2 hdr 2160 发送回车后焦点移除，保留查询和可点击的结果，选中后规格正确，无播放请求。iPad Air 模拟器 testRotatedEpisodePicker 通过，手动旋转后筛选 #2，聚焦再收键盘，结果保留 1 / 2 项，选择后第二集起播且保留旋转状态。服务端确认两集均已读取，无额外请求和残留连接。保留 .local-data/apple/{spec323,rotate323}.log。真机软键盘与输入法仍待验证。macOS 类型检查通过。

保留 .local-data/delivery/{WWP-iOS-0.101.22-323-*,SHA256SUMS} 和 .local-data/apple/{WWP-iOS-0.101.22-323,snapshot323*,compact323.log,fit323mactype.log}。两份 IPA 验签、源包摘要、321 升级签名和钥匙串组核对通过，描述文件于 12 月 24 日北京时间 21:40、21:44 到期。实机保留 321，322 可回退，small323.log 属早期编译诊断可归档。

### 2026-12-20 iOS 0.101.21（322）及 macOS 0.86（87）

短剧选集支持中文集号、全角数字、#27 及集号与标题组合查询，显示匹配数量并可清空。iPhone 18 Pro 和 iPad Air 11 M2 模拟器 testSyncedChapter 验证唯一匹配、无匹配和清空；iPad 复核当前集仍选中。Apple Silicon 上 MacStreamChecks --short-migration 通过 12 组搜索及旧记录迁移测试。Mac 双架构包解压验签通过，未测 Intel 和 Mac 界面。iOS 两组包签名、源码及相对 321 的升级身份核对通过，实机保留 321。描述文件有效期未延长。

追加 testLongShortPicker 验证。iPhone 18 Pro 和 iPad Air 模拟器使用 120 集本地样片，播放中搜 12，详情搜 999，清空后均恢复 120 项且第 96 集可点、选中，续播位置和 1.5 倍速通过。iPad 首轮退出登录按钮折叠到更多菜单，测试改用 logoutFromCatalog 后整轮通过。两端均四次预期取址。应用源码与 322 快照一致，仅更新测试。验收日志 .local-data/apple/{return96,returnAir96menu}.log，首轮 returnAir96.log 可归档。

保留 .local-data/delivery/{WWP-iOS-0.101.21-322-*,WWP-Mac-0.86.zip,SHA256SUMS} 和 .local-data/apple/{WWP-iOS-0.101.21-322,snapshot322*,fit322mactype.log,search322.log,searchAir322.log,mac86-build,mac86-verify,mac86-release.log,MacSearch322,macSearch322*}。保留 321 和 Mac 0.85 回退包，较早重复构建可评估归档。

### 2026-12-20 macOS 0.85（86）

Mac 与 iOS 共用短剧分集时间计算、站点与本机标签区分、采用进度及本机章节缓存。详情页、首页和历史列表使用本集进度，播放定位及同步保留整段时间。Apple Silicon 本机 MacStreamChecks85 配合 test-online.mjs --mac-stream --short-autoplay 验证第 27 集「湖心」显示位置 4.5 秒、时长 11 秒，底层位置 16 秒，另验证三文件自动连播完成、清除已看完记录和注销。iOS 模拟器构建通过。Intel 仅构建，实际站点待验证。

旧记录补测：以 WWP_LOCAL_TESTS 编译 MacStreamChecks.swift，指定 WWP_MAC_STREAM_RUNNER 后执行 node --import tsx apps/apple/test-online.mjs --mac-stream --short-migration。在隔离的 UserDefaults 中写入不含分集缓存的旧格式记录。旧会话回包不生效，当前会话核对详情后整段 16 秒映射到第 27 集 4.5 秒，站点旧标题仍按整段显示。换账号记录不可见，新建 Account 重新登录后分集进度保留，删除时清除对应缓存。四次登录和确认、零播放授权、零残留会话。保留 .local-data/apple/{MacMigration85,macMigration85-build.log,macMigration85.log}。未在用户实际数据库上操作。

保留 .local-data/delivery/WWP-Mac-0.85.zip、SHA256SUMS 和 .local-data/apple/{mac85-build,mac85-verify,mac85-release.log,mac85-ios.log,MacStreamChecks85,macStream85*}。arm64 与 x86_64 通用包，本机临时签名，解压签名、可执行文件及校验和核对通过。0.84 供回退，更早构建可评估归档。

### 2026-12-20 macOS 0.84（85）

与 iOS 305 共用登录确认快速断线重试。Apple Silicon 上用 MacStreamChecks84 配合 test-online.mjs --mac-stream --confirmation-transport 校验两次提交、四次确认、两次注销，无残留会话。--short-autoplay 验证三个本地片源连播及屏幕常亮。主线会员服务本地 member-api.mjs --member-api 从仅浏览激活到会员，确认一次取址、四次分段请求和 AVPlayer 解码。未测真实 Notion、Intel 实机。通用 Release 解压后核对架构、签名和二进制，ad hoc 签名，未公证。

保留 .local-data/delivery/WWP-Mac-0.84.zip、SHA256SUMS、.local-data/apple/{mac84-build,mac84-verify,mac84-release.log,MacStreamChecks84,macStream84*,macLogin84.log,macMember84.log}。0.83 供回退，更早构建可评估归档。

### 2026-12-20 macOS 0.83（84）播放时保持屏幕常亮

Mac 的 CinemaVideo 首次接入及替换播放器时启用 AVPlayer.preventsDisplaySleepDuringVideoPlayback。Apple Silicon 本机用 MacDisplayChecks.swift 播放 scene1.mp4，两次各播放 4 秒并暂停 14 秒，pmset -g assertions 仅在播放期间及暂停后短暂时间看到测试进程的 PreventUserIdleDisplaySleep。MacStreamChecks 补齐 measuredDurations，使用 WWP_MAC_STREAM_RUNNER 指向本次独立编译的检查程序，WWP_FIRST_SHORT=1，test-online.mjs --mac-stream --short-autoplay 在回环服务下第 1、26、29 集均有常亮设置，退出无残留会话。未进行 Intel 硬件验证。

本机保留 .local-data/apple/{mac83-build,mac83-verify,mac83-release.log,MacDisplayChecks83b,macDisplay83b*,MacStreamChecks83,macStream83*}。交付 .local-data/delivery/WWP-Mac-0.83.zip，arm64 与 x86_64 通用包，解压签名、二进制比对和 SHA256SUMS 通过。仅本地 ad hoc 签名，未公证。0.82 供回退，短时间观察的 macDisplay83 日志可评估归档。

### 2026-12-20 iOS 0.101.20（321，已签名）

播放中的短剧选集面板显示进入面板前的播放状态、本集进度及可确认的时长。iPad Air 11 M2 模拟器 testChapterSwipe 在整段 00:18 显示第 97 集已暂停 00:06 / 00:12，点回后保持暂停。iPhone 18 Pro 模拟器 testLongShortPicker 在第 96 集显示正在播放 00:07 / 00:24，点回、重播本集和 1.5 倍速续播通过。macOS 类型检查、iOS Release 构建、签名、源码和升级身份核对通过。签名后仅调整长列表测试的定位步骤和断言，应用源码与快照相同。

2026-12-20 按用户确认，iPhone 15 Pro、iPhone 18 Pro Max、iPad Air 11 英寸 M2 从 187 覆盖升级到 321，未卸载应用，未操作其他设备。各自安装后回读与独立 --check-installed 复核均匹配，见 .local-data/apple/snapshot321-installed.log。未在实机启动应用或读取账号数据。两组开发描述文件分别于 2026-12-24 21:40 和 21:44（北京时间）到期，后续需重新签名。

另用 iPhone 18 Pro 和 iPad Air 11 M2 模拟器实跑 187 → 321 Debug 覆盖升级，test-upgrade-resume.py --hidden-swipe-after-upgrade --background-before-upgrade --background-seconds 5，均只登录一次，保留进度、隐藏工具栏横滑 36 分钟、重启续播和自定义 10 分钟回退均通过。保留 .local-data/apple/upgrade321/{current.app,phonelimit.log,airlimit.log} 和 upgrade187to200 的 187 基准包。

保留 .local-data/delivery/WWP-iOS-0.101.20-321-*、SHA256SUMS 和 .local-data/apple/{WWP-iOS-0.101.20-321,snapshot321*,fit321mactype.log,pickAir321.log,long321b.log}。320 供回退，187 供升级验证，初测 pick321.log、long321.log 和 long321shots 可评估归档。

### 2026-12-20 iOS 0.101.19（320，已签名）

采用站点续播记录时，利用已核实的短剧详情，把本集进度和整段位置一起保存。testRestartAfterAdoption 在模拟器 Debug 跳过详情导航，结束并重启应用。319 重现第 97 集误显示整段 00:19。320 在 iPhone 18 Pro 和 iPad Air 11 M2 模拟器上首页均显示 00:07，续播至 00:08，站点保持整段 19 秒，零进度写入。macOS 类型检查、iOS Release 构建、签名、源码及升级身份核对通过。

保留 .local-data/delivery/WWP-iOS-0.101.19-320-*、SHA256SUMS 和 .local-data/apple/{WWP-iOS-0.101.19-320,snapshot320*,fit320mactype.log,adopt319b.log,adopt320.log,adoptAir320.log}。319 供回退，187 用于升级验证，首次使用临时会话的 adopt319.log 和 adopt319shots 可评估归档。

### 2026-12-20 iOS 0.101.18（319，已签名）

修复短剧站点记录与本机记录文件时间相同、集名不一致时，站点被本机分集标签覆盖的问题。站点列表、搜索、重试、采用确认和冲突比较均按来源取显示值。318 的 testSyncedChapter 复现两边都显示第 27 集。319 在 iPhone 18 Pro 和 iPad Air 11 M2 模拟器通过，站点保留第 26 集及整段 00:16，本机显示第 27 集及本集 00:04。iPhone testSiteChapterTime 复核同名时仍能按本集时间搜索和续播。macOS 类型检查、iOS Release 构建、签名、源码和升级身份核对通过。签名后仅测试退出步骤改用支持 iPad 更多菜单的助手，应用目录与快照相同。

保留 .local-data/delivery/WWP-iOS-0.101.18-319-*、SHA256SUMS 和 .local-data/apple/{WWP-iOS-0.101.18-319,snapshot319*,fit319mactype.log,syn318.log,syn319.log,synAir319b.log,match319.log}。318 供回退，187 供升级验证，退出按钮定位失败的 synAir319.log 可评估归档。

### 2026-12-20 iOS 0.101.17（318，已签名）

切换音频输出后，若旧恢复按钮仍在，点击会提示未恢复音量。修复前一次手势计时器提前清除提示。iPhone 18 Pro 和 iPad Air 11 M2 模拟器 testRouteBeforeRestore 模拟两个输出均静音且切换通知尚未到达，确认保留新输出静音，小幅上滑后读数分别为 17% 和 16%，可撤销回静音。iPhone 模拟器另通过 testExternalVolumeBeforeRestore、testVolumeRouteChange、testVolumeUnavailable。macOS 类型检查、iOS Release 构建、签名及源码核对通过。三台目标离线，实体输出待验。

补测 testDisconnectDuringReconnect。在 iOS Debug 模拟器手动重连、重新申请播放地址前发出耳机断开通知。iPhone 18 Pro、iPad Air 11 M2 均取消旧加载，重连后停在保存位置 00:11，显示断开提示并保持暂停，手动继续后到 00:14。iPhone 另通过 testResumeReconnect 的音频占用重试路径。保留 .local-data/apple/{audio318,audioAir318,busy318}.log。仅测试代码与模拟器 Debug 注入变化，未更新 318 签名包，未验证实体耳机输出。

318 补测 BL 会员路径。iPhone 18 Pro 模拟器运行 member-api.mjs --bl --bl-isolation，WWP_API_ROOT 指向 main 工作区（27bc3a3，server.ts SHA256 前缀 7a30faa8cc57）。本地会员服务和测试影片验证短剧浏览搜索、第二集退出续播、跨文件选集、不同剧集作品和账号的设置隔离，以及普通影片权限提示。六次授权、十八次视频分段请求、两次退出、零越权请求。保留 .local-data/apple/blIso318.log。未连接生产片源。

318 BL 权限与连播补测。iPad Air 11 M2 模拟器 member-api.mjs --bl --activate-bl --bl-autoplay，旧电影搜索在权限刷新后清空，直接进入短剧，第二集退出续播、暂停 12 秒保持位置、继续后自动切至独立文件第三集，三次授权和十次分段请求。增加 BL 请求标识检查后，iPhone 18 Pro 模拟器 --bl --bl-isolation 验证跨剧及跨账号共六次授权均为独立会话的首次请求。两轮均使用 main 工作区本地服务和样片。保留 .local-data/apple/{activateAir318,blSessions318}.log。

保留 .local-data/delivery/WWP-iOS-0.101.17-318-*、SHA256SUMS 和 .local-data/apple/{WWP-iOS-0.101.17-318,snapshot318*,fit318mactype.log,route318b.log,routeAir318.log,volume318.log}。317 供回退，187 供升级验证，首次失败日志 route318.log 可评估归档。

### 2026-12-20 iOS 0.101.16（317，已签名）

左侧滑动后即使五秒快捷按钮已消失，仍可通过时间面板 → 播放帮助 → 恢复原亮度。执行前再次核对系统读数，避免覆盖外部调整。test-brightness.py 模拟显示器十项通过，iPhone 18 Pro、iPad Air 11 M2 模拟器 testRestoreBrightness 验证延时恢复、再次打开入口消失和重复滑动结果。macOS 类型检查及 iOS Release 构建、签名、源码核对通过。三台目标离线，实际屏幕输出待测。

保留 .local-data/delivery/WWP-iOS-0.101.16-317-*、SHA256SUMS 和 .local-data/apple/{WWP-iOS-0.101.16-317,snapshot317*,fit317mactype.log,light317.log,lightAir317.log}。316 供回退，187 用于升级验证，早期重复构建可评估归档。

### 2026-12-20 iOS 0.101.15（316，已签名）

iOS 读取站点续播记录和采用前重新核对进度时，按 GET member/progress 返回的 429 或 503 Retry-After 倒计时。等待期间保留选择，写入逻辑不变。iPhone 18 Pro 和 iPad Air 11 M2 模拟器 testSiteProgressHold 通过。首次读取模拟 503，采用前模拟 429，各等待六秒，记录变更后拒绝旧选择，刷新后从第 97 集 00:07 续播。每轮共六次读取请求，零提前重试，零进度写入。macOS 类型检查、iOS Release 构建、签名和源码核对通过，三台目标离线。

187 → 316 覆盖升级验证通过。iPhone 18 Pro 和 iPad Air 11 M2 模拟器运行 test-upgrade-resume.py --hidden-swipe-after-upgrade --background-before-upgrade --background-seconds 5，使用本地服务和模拟器 Debug 包。两端各登录一次，升级后保留旧记录 00:10。控制栏隐藏时大幅横滑快进 36 分钟，保存 36:18，重启后恢复 36:18，实播 36:19 → 36:21。自定义上限重启后仍生效，反向横滑从 36:21 退到 26:21。退出账号重启后回到登录页。保留 .local-data/apple/upgrade187to200/build/Build/Products/Debug-iphonesimulator/WWP.app 和 .local-data/apple/upgrade316/{current.app,phonelimit.log,airlimit.log} 供复验。真机签名覆盖升级待验。

补充 testChapterSwipe（仅修改测试）。iPhone 18 Pro、iPad Air 11 M2 模拟器上，暂停于整段 00:18，滑至片尾显示整段 00:23 / 00:24 和第 97 集 00:12 / 00:12，预览与落点一致。撤销后回到 00:18 并保持暂停。第 96 集微调从 00:01 到 00:04，预览与实际时间一致。日志见 .local-data/apple/{boundary316,boundaryAir316}.log。

补充 testTabletWindowGestures（仅修改测试）。iPad Air 11 M2 模拟器手动旋转并退出全屏后，在宽 820 点的屏幕中按 754 点视频窗口计算距离。一小时样片、36 分钟上限，滑过窗口 50% 和 88% 分别前进 660 和 2160 秒，两次撤销均恢复原暂停位置。窗口外起手未误触。日志见 .local-data/apple/win316.log。亮度与系统音量仅验证手势提示，真机输出待测。

保留 .local-data/delivery/WWP-iOS-0.101.15-316-*、SHA256SUMS 和 .local-data/apple/{WWP-iOS-0.101.15-316,snapshot316*,fit316mactype.log,hold316.log,holdAir316.log}。315 供回退，187 用于升级验证，较早的重复构建可评估归档。

### 2026-12-20 iOS 0.101.14（315，已签名）

站点续播采用时遇到临时网络故障可直接重试或返回搜索结果，重试仍核对站点和本机记录。导航同时携带已核实的影片和进度，避免进入详情后再次请求。iPhone 18 Pro、iPad Air 11 M2 模拟器 testSiteAdoptionRetry 本地服务返回 503 等待六秒，期间进度变更后拒绝旧记录，刷新并再选后截断响应，返回保留搜索词 97 00:07 和本机第 96 集。重新确认后播放第 97 集。每轮五次详情、四次进度读取、零写入，站点保持整段 19 秒。macOS 类型检查、iOS Release 编译、签名、源码及升级描述文件核对通过，三台目标离线。

补测 testCancelSiteAdoption（仅修改测试）。iPhone 18 Pro 和 iPad Air 11 M2 模拟器在站点第二次读取延迟时关闭页面，服务端各确认一次取消、四次读取、零写入。重开后本机仍为第 96 集，站点显示第 97 集 00:07，确认后成功续播。应用源码与 315 快照一致，验证日志见 .local-data/apple/{cancel315,cancelAir315}.log。

保留 .local-data/delivery/WWP-iOS-0.101.14-315-*、SHA256SUMS 和 .local-data/apple/{WWP-iOS-0.101.14-315,snapshot315*,fit315mactype.log,site315b.log,siteAir315.log}。314 供回退，首次重复请求的 site315.log、site315trace.log 可评估归档。

### 2026-12-20 iOS 0.101.13（314，已签名）

313 站点续播卡片只显示整段时间。314 有可用分集信息时显示本集和整段时间，进度条按本集，搜索可匹配两种时间。iPhone 18 Pro、iPad Air 11 M2 模拟器 testSiteChapterTime 用本地服务，第 97 集 00:04 对应整段 00:16，采用时站点已变化，拒绝旧记录并提示刷新。刷新后以 97 和 00:07 搜到记录，确认并进入详情，播放后本集显示 00:08，服务端保持整段 19 秒。每轮读四次、零回写、无意外请求和残留会话。macOS 类型检查、iOS Release 构建、签名、源码和升级目标描述文件检查通过，三台目标离线。

保留 .local-data/delivery/WWP-iOS-0.101.13-314-*、SHA256SUMS 和 .local-data/apple/{WWP-iOS-0.101.13-314,snapshot314*,fit314mactype.log,site314.log,siteAir314.log}。313 供回退，siteTime313.log 为旧版复现记录可评估归档。

### 2026-12-20 iOS 0.101.12（313，已签名）

本次登录内已知章节表按影片、文件和时长核对，站点进度对照可显示本集和整段时间，集名不一致或无可靠章节时退回整段。采用站点进度后保存已核实的本集位置，站点协议仍用整段时间。iPhone 18 Pro 模拟器 testKeepSiteProgress 和 iPad Air 11 M2 模拟器 testKeepLocalProgress 使用本地服务，站点第 97 集从 16 秒变为 19 秒，两次对照本集显示 4 秒、7 秒。使用站点后首页显示第 97 集 7 秒，无回写。保留本机只写一次。iPad Air testRestrictedConflict 验证失权后隐藏片名、集名。macOS 类型检查、Release 编译、签名、源码和升级目标描述文件检查通过。三台目标离线。

保留 .local-data/delivery/WWP-iOS-0.101.12-313-*、SHA256SUMS 和 .local-data/apple/{WWP-iOS-0.101.12-313,snapshot313*,fit313mactype.log,site313b.log,local313b.log,restricted313.log}。312 可回退，初测 site313.log、local313.log 可评估归档。

### 2026-12-20 iOS 0.101.11（312，已签名）

311 合并短剧第 97 集快捷续播，首页 00:05、详情出错时 00:16。312 加载和错误提示沿用首页 displayProgress，实际定位和同步仍用整段时间。iPhone 18 Pro 与 iPad Air 11 M2 模拟器 testQuickResumeDelay 使用本地样片，从 96 集横滑到 97 集，详情 429 等待八秒后重试。首页、报错提示和手动播放按钮均为 00:05，重试成功后未自动播放，点播放后本集时间 00:06。各三次详情、两次取址，无意外请求和残留会话。macOS 类型检查、iOS Release 构建、签名、源码及升级目标描述文件校验通过，三台目标均离线。

保留 .local-data/delivery/WWP-iOS-0.101.11-312-*、SHA256SUMS 和 .local-data/apple/{WWP-iOS-0.101.11-312,snapshot312*,fit312mactype.log,quick312.log,quickAir312.log}。311 供回退，quick311.log 为复现记录可评估归档。

### 2026-12-20 iOS 0.101.10（311，已签名）

影片详情按请求路径遵守 429、503 的 Retry-After。testDetailDelay 在 iPhone 18 Pro、iPad Air 11 M2 模拟器以本地服务返回 503 等待 20 秒，保留片名，返回列表能正常查看另一部，再次打开首部仍需等待，手动重试成功。首部共两次请求，另一部一次。iPhone testResumeAccess 第 96 集权限不足、下架、慢加载返回、重新加载与续播通过。三项均无意外请求或残留会话。macOS 类型检查、iOS Release 构建、签名、源码、升级目标描述文件校验通过，三台目标离线。

保留 .local-data/delivery/WWP-iOS-0.101.10-311-*、SHA256SUMS 和 .local-data/apple/{WWP-iOS-0.101.10-311,snapshot311*,fit311mactype.log,detail311.log,detailAir311.log,resume311.log}。310 供回退，历史诊断可评估归档。

### 2026-12-20 iOS 0.101.9（310，已签名）

309 复现第二页 503 后搜索再清空导致重试提示消失。310 浏览快照保留翻页失败信息，重试按原下一页位置请求。testPageRetryAfterSearch 在 iPhone 18 Pro、iPad Air 11 M2 模拟器运行，16 秒等待期间能搜索 a+b，清空后倒计时继续，截止后重试，浏览请求偏移 0、1、1，第二页两次均带 r1，首页未重复，无意外请求或残留会话。macOS 类型检查、iOS Release 编译、签名、源码和升级目标描述文件检查通过，未运行 macOS 界面测试。三台目标离线。

保留 .local-data/delivery/WWP-iOS-0.101.9-310-*、SHA256SUMS 和 .local-data/apple/{WWP-iOS-0.101.9-310,snapshot310*,fit310mactype.log,page310.log,pageAir310.log}。309 可回退，page309.log 为旧版复现记录可评估归档。

### 2026-12-20 iOS 0.101.8（309，已签名）

搜索和浏览分别处理 429、503 的 Retry-After，支持秒数和 HTTP 日期。同一会话同一接口在截止前拦截请求并显示重试倒计时。iPhone 18 Pro 模拟器 testSearchDelay 使用 429 和 12 秒等待，期间编辑，手动重试只发最新词，清空后恢复已加载列表并继续分页（0、1）。iPad Air 11 M2 模拟器 testRefreshDelay 使用 503 与 HTTP 日期，保留旧列表，期间下拉无提前请求，截止后按钮重试和再次下拉成功。两项本地接口测试均无异常请求。macOS 类型检查、Release 构建、两份签名、源码和升级目标描述文件检查通过。目标均离线。

保留 .local-data/delivery/WWP-iOS-0.101.8-309-*、SHA256SUMS 和 .local-data/apple/{WWP-iOS-0.101.8-309,snapshot309*,fit309mactype.log,catalog309.log,pull309.log}。308 供回退，旧测试日志可评估归档。

### 2026-12-20 iOS 0.101.7（308，已签名）

307 在会员类型不变、仅移除 extras 时刷新后还显示 BL 短剧搜索结果。308 片库同时观察会员类型、短剧可见权限及起始频道。iPhone 18 Pro 模拟器 testScopeOnlyChange 与 iPad Air 11 M2 模拟器 testMixedChannels 通过。从短剧搜索进入第一集，返回保留范围，刷新失去短剧权限后恢复推荐页，清除仅短剧记录，普通电影搜索仍可恢复，退出换号后无残留。两次本地服务均无意外请求和活动会话。未验证生产账号。macOS 类型检查、Release 编译、签名、源码和三台升级目标描述文件检查通过，目标均离线。

保留 .local-data/delivery/WWP-iOS-0.101.7-308-*、SHA256SUMS 和 .local-data/apple/{WWP-iOS-0.101.7-308,snapshot308*,fit308mactype.log,scope308.log,mixed308.log}。307 供回退，scope307.log 和 scope307shots 为复现证据可评估归档。

### 2026-12-20 iOS 0.101.6（307，已签名）

播放帮助改为直接点选 10、20、36 分钟，沿用原偏好。复核 303 录像发现此前“关闭后仍暂停”判断有误，点击坐标为 (-1,-1)，读取底层时间时帮助和菜单仍在屏幕上。306 未更新选项的录像也显示菜单尚未收起。现在检查选项可点、选中状态、两层面板消失和时间按钮可点。iPad Air 模拟器 testSettingsResume 在关闭后从 3 秒走到 11 秒，保存 11 秒，重启后画面和时钟 13 秒。303→307 测试在旧版播放期间设置 20 分钟，退出时 12 秒，覆盖后隐藏控件横滑 20 分钟到 20:20，改为 10 分钟重启后退到 10:24，解码画面与时钟一致。两次均只登录一次、确认三次、服务无残留。iPhone 18 Pro 模拟器 testPausedSwipeBounds 三档选中、预估、双向落点和暂停保持通过，日志 .local-data/apple/bounds307.log。macOS 类型检查、Release 编译、签名、源码及描述文件校验通过，三台目标离线。

保留 .local-data/delivery/WWP-iOS-0.101.6-307-*、SHA256SUMS 和 .local-data/apple/{WWP-iOS-0.101.6-307,snapshot307*,fit307mactype.log,setting307air.log,upgrade307/current.app,upgrade307/from303b.log}。306 供回退。upgrade307/first-unsigned 保存首次构建与对应源码，旧版菜单值为空导致的 from303.log、from303shots 和 upgrade306/settings303shots、settings306shots 供排查，可评估归档。

### 2026-12-20 iPad Air 设置面板与续播

303 外部启动在播放 1 秒时改横滑上限，返回后按钮显示“播放”，再等 7 秒仍为 00:01，保存与真实位置相同。306 外部启动另一次快速点选 20 分钟后提示仍为 36 分钟。尚不能确认两者原因相同。新增 testSettingsResume 和 test-upgrade-resume.py --settings-relaunch UDID APP，等待选项出现、点击并收起后关闭帮助，检查时间推进、退出、两次重启与续播画面。303 和 306 均在 iPad Air 模拟器通过，1→2→10 秒，保存 10 秒，重开画面和时钟均 11 秒，各提交一次、确认三次、注销无残留。常规 306 UI 测试也通过。双版本升级可用 --settings-during-playback 配合 --hidden-swipe-after-upgrade 在旧版播放时改上限。未修改播放器，快速操作下偶发暂停原因仍待定位。

.local-data/apple/upgrade306/{settings303.log,settings306.log} 为中断诊断，settings303same.log、settings306b.log 为外部启动通过记录。.local-data/apple/setting306air.log 首轮缺少第二次重启，setting306airb.log 补齐后通过。保留供排查，非真机或生产环境证据。

### 2026-12-20 iOS 306 模拟器覆盖升级

本地服务与带时间码样片，test-upgrade-resume.py --hidden-swipe-after-upgrade --background-before-upgrade --background-seconds 5。iPhone 18 Pro 从 187 的 00:06 续播，默认 36 分钟，重启恢复 36:14。iPad Air 11 M2 从 303 的 00:10 续播，旧版登录前设置 20 分钟，306 隐藏控件时大幅横滑和播放帮助均为 20 分钟，重启恢复 20:18。两台改为 10 分钟后重启后退 600 秒，解码帧分别为 1577 和 621 秒。各一次登录、三次会话确认、三次播放、无意外请求、结束无残留会话。未连接真实片源。应用源码与 306 快照相同。

.local-data/apple/upgrade306/ 保留 current.app、phonelimit.log、airlimitc.log。airlimit.log 旧版播放中打开设置后只保存 1 秒，原因未确认。airlimitb.log 旧版工具栏隐藏，关闭失败。这两份诊断供回查。最终脚本在播放前设置上限，关闭前按需唤出工具栏，iPad 使用该流程，iPhone 187 在加入唤出步骤前已通过。

### 2026-12-20 iOS 0.101.5（306，已签名）

播放时间面板进入播放帮助，单次横滑上限下显示当前片长下半屏和 85% 的预估距离。与手势共用 travelSeconds 曲线。testPlayingSwipeEpisode 在 iPhone 18 Pro 模拟器的 20 分钟样片显示 4 分 11 秒和 12 分钟，testPlayingSwipeMovie 在 iPad Air 11 M2 模拟器的两小时样片显示 11 分 1 秒和 36 分钟，大幅滑动往返后继续推进。testPausedSwipeBounds 在 iPhone 更换 10、20、36 分钟，验证示例随即更新、正向落点、后退到片头和保持暂停。macOS 类型检查、Release 构建、两份签名及源码校验通过。三台目标离线。

保留 .local-data/delivery/WWP-iOS-0.101.5-306-*、SHA256SUMS 和 .local-data/apple/{WWP-iOS-0.101.5-306,snapshot306*,fit306mactype.log,playing306*.log,bounds306.log}。187 用于升级，305 供回退，旧诊断可评估归档。

### 2026-12-20 iOS 305 片尾撤销和连播

24 秒双集本地样片。testSwipeEndAuto 在 iPhone 18 Pro 模拟器横屏铺满，暂停 00:10→00:23，撤销回 00:10 保持暂停。继续播放后再次滑到片尾，自动进入第二集且保留横屏铺满。testSwipeEndManual 在 iPad Air 11 M2 模拟器窗口模式，暂停 00:09→00:23 后撤销，恢复播放并再次滑到片尾，需点下一集才播放。两次均只请求各集一次，注销后无活动会话。测试日志在 .local-data/apple/end305Auto.log 和 end305Manual.log。应用源码与签名快照相同。

### 2026-12-20 iOS 305 播放中横滑复验

WWP 应用源码与 305 快照一致，新增测试单独运行。iPhone 18 Pro 模拟器 testPlayingSwipeEpisode 使用 1200 秒样片，滑过 88% 屏宽，正向 1→722→725 秒，反向 725→7→10 秒。iPad Air 11 M2 模拟器 testPlayingSwipeMovie 使用 7200 秒样片，正向 1→2162→2165 秒，反向 2166→7→10 秒。末两次读数间隔 3 秒，验证时间继续推进。两次本地服务均无意外请求且会话清零。日志位于 .local-data/apple/playing305{Episode,Movie}.log，样片按需生成。未验证真机或线上片源。

### 2026-12-20 iOS 0.101.4（305，已签名）

Apple 共享登录代码对提交成功后的 auth/check 在十秒内遇到 networkConnectionLost 时等待一秒，使用相同临时会话再确认一次。与快速 502、503、504 共用一次机会，不重发凭据，不重试超时。304 复现确认响应截断即失败。305 的 testConfirmationTransport 在 iPhone 18 Pro 模拟器验证连续两次断开保留输入，手动重试后一次断开可自动恢复，提交两次、确认四次。iPad Air 模拟器开启 TEST_RUNNER_WWP_CONFIRM_TIMEOUT=1，首次确认 90.95 秒超时，三次提交分别确认 1、2、2 次，退出后活动会话为零。iPhone 通行码 testPasscodeConfirmation 通过，429 和带 Retry-After 的 503 未自动重试。macOS 仅类型检查，iOS Release 构建、签名、源码与升级身份校验通过。三台实机离线未安装。

保留 .local-data/delivery/WWP-iOS-0.101.4-305-* 和 .local-data/apple/{WWP-iOS-0.101.4-305,snapshot305*,fit305mactype.log,confirm305.log,confirmAir305.log,pass305.log}，187 与 304 供升级回归，confirm304.log 可评估归档。

### 2026-12-20 iOS 0.101.3（304，已签名）

303 在第二次暂停横滑时复现等待不结束。304 允许已就绪的播放器在新跳转时重新取址，停止旧播放器时清除跳转目标，避免同一跳转重复刷新。testPausedSwipeReconnect 设置 TEST_RUNNER_WWP_SWIPE_EXPIRED=1 和 TEST_RUNNER_WWP_REPEAT_SWIPE=1，在本地连续使两个地址失效。iPhone 18 Pro 和 iPad Air 模拟器均在同一会话内共取址三次，截图时间分别为 10:02、10:03，第二次均为 20:06，仍暂停，点播放才到 20:07。iPhone 将第二个变量换为 TEST_RUNNER_WWP_DENY_REPLACEMENT=1，替换地址也被拒时仅两次取址并保留从 10:02 重试。macOS 类型检查、iOS Release 构建、签名、源码和升级身份校验通过。三台实机离线未安装。

保留 .local-data/delivery/WWP-iOS-0.101.3-304-* 和 .local-data/apple/{WWP-iOS-0.101.3-304,snapshot304*,fit304mactype.log,double304*,doubleAir304*,deny304.log}。187 和 303 供回归，double303.log 可评估归档。

### 2026-12-20 iOS 0.101.2（303，已签名）

暂停跳转连续等待 15 秒后，首次播放尝试可自动重新取址一次，保留暂停和提前手动重连。302 诊断发现目标处有 1/3000 秒的占位缓存，旧画面未更新。303 播放与暂停均忽略短于定位时间刻度 1/600 秒的区间。使用 TEST_RUNNER_WWP_SWIPE_EXPIRED=1 和本地 403 样片，testPausedSwipeReconnect 在 iPhone 18 Pro、iPad Air 模拟器均恢复到 10:02，手动播放后至 10:04。iPhone 默认手动重连恢复到 36:03。testPlayingSwipeReconnect 保留 1.5×，10:10 至 10:18 用时 5.52 秒。四次均同会话两次取址，无遗留媒体请求。macOS 类型检查、iOS Release 构建、签名、源码和升级身份校验通过。三台实机离线。

保留 `.local-data/delivery/WWP-iOS-0.101.2-303-*` 和 `.local-data/apple/{WWP-iOS-0.101.2-303,snapshot303*,fit303mactype.log,man303.log,pexp303.log,pexpAir303.log,play303.log}`，187 与 301 供回归。未签发的 302 构建、man302*、pexp302* 和 pexpAir302* 可评估归档。

### 2026-12-20 iOS 0.101.0（301，已签名）

播放帮助新增单次横滑上限，默认 36 分钟，可选 10 和 20 分钟。仅改变长距离加速范围，短片按片长缩小，轻滑不变。iPhone 18 Pro 和 iPad Air 11 M2 模拟器 testPausedSwipeBounds 使用本地一小时样片，通过播放中的时间面板进入播放帮助，依次选择 10、20、36 分钟，关闭面板后立即验证双向落点、暂停和重复触边。macOS 类型检查、iOS Release 构建、签名、源码和升级身份校验通过。三台目标设备离线，未安装。

保留 `.local-data/delivery/WWP-iOS-0.101.0-301-*` 和 `.local-data/apple/{WWP-iOS-0.101.0-301,snapshot301*,fit301mactype.log,bound301.log,airbound301.log}`。187 和 300 供升级与回归，旧诊断可评估归档。

### 2026-12-20 iOS 0.100.99（300，已签名）

双击中间后马上按底部播放键，清除相反的旧提示。298 的 testStartupToggle 去掉等待后复现继续播放提示残留，299 误清新提示未签发。300 区分操作是否自带提示，iPhone 18 Pro 与 iPad Air 模拟器均通过七次连续点按、双击恢复后点击暂停、双击暂停后点击恢复。macOS 类型检查、iOS Release 构建、签名和源码校验通过。三台目标实机离线未安装。

保留 `.local-data/delivery/WWP-iOS-0.100.99-300-*` 和 `.local-data/apple/{WWP-iOS-0.100.99-300,snapshot300*,fit300mactype.log,airMixedQuick299.log,airToggle299.log,airToggle300.log,phoneToggle300.log}`。187 和 298 供升级与回归，未签发 299 构建和诊断可评估归档。

### 2026-12-20 iOS 0.100.97（298，已签名）

播放键按下后立即读取实际速率，并监听 AVPlayer.rate 更新图标和辅助功能标签。297 的 testStartupToggle 在 iPad 第二次点击后显示旧标签。298 在 iPhone 18 Pro、iPad Air 模拟器各连续七次点击均立即显示预期标签，暂停两秒保持 00:02。iPad testPausedEpisodeSwitch 去除额外等待后通过，跨文件仍暂停。macOS 类型检查、iOS Release 构建、签名和源码校验通过，三台目标实机离线未安装。

保留 `.local-data/delivery/WWP-iOS-0.100.97-298-*` 和 `.local-data/apple/{WWP-iOS-0.100.97-298,snapshot298*,fit298mactype.log,airToggleBase298.log,airToggle298.log,phoneToggle298.log,airDisplay298.log}`。187 和 297 供升级及回归，旧版测试日志可评估归档。

### 2026-12-20 iOS 0.100.96（297，已签名）

横屏黑边双击和横滑共用边缘保护，排除可见侧边按钮。296 双击右侧黑边无反馈，297 在 iPhone 18 Pro、iPhone 13 mini 模拟器 testLandscapeLongSwipe 通过。测试指定双击 10 秒，控制栏显示及隐藏时双击 96% 与 4% 位置均为 00:01 → 00:11 → 00:01，保持暂停。边缘横滑往返 36 分钟，锁定有效。macOS 类型检查、iOS Release 构建、签名和源码校验通过。三台实机离线未安装。

签名后扩展 testTabletWindowGestures 与 testRotatedTabletGestures，iPad Air 11 M2 模拟器通过。754×424 点窗口和手动顺时针旋转 90 度的全屏画面中，隐藏控件后从画面宽度 4% 和 96% 位置起滑均可往返 36 分钟，双击按测试设置往返 5 秒。重新显示控件后仍暂停在 00:01。保留 .local-data/apple/{airWindow297,airButtons297}.log，测试改动待下次打包。

testPausedEpisodeSwitch 在 iPad Air 与 iPhone 18 Pro 模拟器验证同文件及跨文件换集保持铺满、暂停和 1.5×。iPad 窗口 754×424 点，退出重选后全屏 820×1180 点。iPhone 铺满 402×874 点，退出重选后 402×778 点。重选均恢复原始比例，按 1.5× 起播。首轮未等播放状态稳定，初始暂停断言失败；复测等待可暂停后才点击，未覆盖起播瞬间点击。保留 .local-data/apple/{airDisplay297,airDisplay297b,phoneDisplay297b}.log。

保留 `.local-data/delivery/WWP-iOS-0.100.96-297-*` 和 `.local-data/apple/{WWP-iOS-0.100.96-297,snapshot297*,fit297mactype.log,marginBase297.log,margin297*.log,compactMargin297.log}`。187 和 296 供升级及回归，早期模拟器日志可评估归档。

### 2026-12-20 iOS 0.100.95（296，已签名）

长按加速等待触点位置，排除可见的两侧控件。295 在 iPad Air 上仍误加速，未签发。296 的 testHoldDrift 在 iPhone 18 Pro 和 iPad Air 模拟器通过，分别按住倍速、时间跳转、锁定和旋转四秒无加速，正常画面长按移动仍加速，松手恢复，横滑有效。macOS 类型检查、iOS Release 构建、两包签名和源码校验通过。三台目标实机离线未安装。

签名后加强 testHoldDisconnect 和 testPausedHoldSeek，iPhone 18 Pro 与 iPad Air 模拟器四项均通过。1.5× 播放中长按临时 2×，注入音频设备断开通知后松手和横滑均保持暂停，手动继续后 6 秒推进 9 秒。主动暂停后按住 0.8 秒再横滑，00:01 → 04:57 → 00:01，两秒后仍暂停。保留 `.local-data/apple/{HoldDisconnect,PausedHoldSeek}{Air,Phone}296.log`。未测试实体耳机，测试改动待下次打包。

iPhone 13 mini 模拟器小屏补测。testLandscapeLongSwipe 半屏竖向布局 662 秒、横向布局 661 秒，横屏 80% 快进 1890 秒，边缘双向滑动 00:01 → 36:01 → 00:01。扩展 testLargeTextScrubber 验证最大辅助字号下两种方向的锁定、旋转、倍速、跳转按钮均可点且不与播放键及进度条重叠。进度条触控区域分别为 235×44 和 572×44 点，已核对截图。保留 .local-data/apple/{compact296boot.log,compactSwipe296.log,compactLarge296.log,compactLarge296shots}。测试后已关闭该模拟器。

保留 `.local-data/delivery/WWP-iOS-0.100.95-296-*` 和 `.local-data/apple/{WWP-iOS-0.100.95-296,snapshot296*,fit296mactype.log,holdPhone296b.log,holdAir296b.log}`。187 和 294 供升级及回归，295 未签名构建和早期 hold 测试日志可评估归档。

### 2026-12-20 iOS 0.100.93（294，已签名）

第二次横滑取消后保留上次撤销和原五秒期限。testChapterSwipe 在 293 复现撤销消失，294 在 iPhone 18 Pro 和 iPad Air 模拟器通过，暂停轻滑至 00:04，取消下一次 18 点滑动后撤销回到第 96 集 00:01，仍暂停。macOS 类型检查、iOS Release 构建、签名和源码校验通过。三台实机离线未安装。

保留 `.local-data/delivery/WWP-iOS-0.100.93-294-*` 和 `.local-data/apple/{WWP-iOS-0.100.93-294,snapshot294*,fit294mactype.log,cancelBase294.log,cancelPhone294.log,cancelAir294.log}`。187 和 293 供升级及回归，旧版测试日志可评估归档。

### 2026-12-20 iOS 0.100.92（293，已签名）

横滑按完整触控区域宽度计算。iPhone 18 Pro 模拟器 testLandscapeLongSwipe 在一小时影片上从 25% 滑到 75%，修复前竖屏 661 秒、横屏 936 秒，修复后均为 661 秒。横屏 80% 快进 31 分 33 秒，92% 快进 36 分钟，反向回到 00:01。iPad Air 模拟器 testLongSwipe 验证轻滑 6 秒、半屏双向 661 秒、大幅 36 分钟。macOS 类型检查、iOS Release 构建、签名和源码校验通过，三台目标实机离线未安装。

签名后新增 testPlayingSwipeReconnect。iPhone 18 Pro 和 iPad Air 模拟器用本地媒体服务阻塞后半段，1.5× 播放中横滑至 36:04，等待自动重试，无手动重连。两端恢复后均在约 5.5 秒内从 36:08 播至 36:16，同会话两次授权且无未完成媒体请求。保留 `.local-data/apple/{autoSwipePhone293b,autoSwipeAir293b}.log`。早期脚本未处理控制栏隐藏，诊断 autoSwipePhone293.log 可评估归档。生产播放器与 293 快照一致。

签名后新增 testPausedSwipeReconnect。本地媒体服务阻塞后半段读取，iPhone 18 Pro 与 iPad Air 模拟器在 00:03 暂停后横滑至 36:03，手动重连后 3 秒仍停在 36:03，主动播放后至 36:04。两端同一播放会话内第二次授权恢复，未遗留媒体请求。保留 `.local-data/apple/{reconnectPhone293,reconnectAir293}.log`。播放器源码与 293 快照一致，测试用例与本地服务改动待下次打包。

签名后扩展 testChapterSwipe。iPhone 18 Pro 与 iPad Air 模拟器均通过，24 秒合并样片在 11.5 秒分集。第 96 集暂停时从屏宽 40% 滑到 50%，00:01 到 00:04，撤销回到原位并保持暂停。播放时横滑至整段 00:15 显示第 97 集 00:04，反向回到第 96 集 00:02。保留 `.local-data/apple/{chapter293,finePhone293,fineAir293}.log`。新增测试在工作树内，293 已签名快照未重打包。

保留 `.local-data/delivery/WWP-iOS-0.100.92-293-*` 和 `.local-data/apple/{WWP-iOS-0.100.92-293,snapshot293*,fit293mactype.log,halfBase293.log,half293.log,airSwipe293.log}`。187 和 292 供升级及回归，旧版测试日志可评估归档。

### 2026-12-20 iOS 0.100.91（292，已签名）

iPhone 横屏手势覆盖左右安全区，仍保留边缘 12 点起滑保护。iPhone 18 Pro 模拟器 testLandscapeLongSwipe 修复前从 4% 拖至 96% 停在 00:01，修复后到 36:01，隐藏控件反向滑回 00:01。iPad Air 模拟器 testTabletWindowSpeed 和 testRotatedTabletGestures 均通过。macOS 类型检查、iOS Release 构建、两包签名和源码校验通过。三台实机离线未装。

保留 `.local-data/delivery/WWP-iOS-0.100.91-292-*` 和 `.local-data/apple/{WWP-iOS-0.100.91-292,snapshot292*,fit292mactype.log,edgeBase292.log,edge292a.log,airWindow292.log,airButtons292.log}`。187、291 用于升级与回归，早期诊断输出可评估归档。

### 2026-12-20 iOS 0.100.90（291，已签名）

主动暂停状态随本次观看跨文件保留，退出播放时清除。iPhone 18 Pro 和 iPad Air 模拟器 testPausedEpisodeSwitch 验证 96 → 97（同一文件）→ 98（独立文件）保持暂停及 1.5×。修复前切到第 98 集时自动播放，修复后停在 00:00，退出重新选第 98 集后 2 秒前进 3 秒。macOS 类型检查通过，三台目标实机离线未安装。

保留 `.local-data/delivery/WWP-iOS-0.100.90-291-*` 和 `.local-data/apple/{WWP-iOS-0.100.90-291,snapshot291*,fit291mactype.log,phoneSwitch291.log,airSwitch291.log,baseSwitch291b.log}`。187 和 290 供升级及回归，早期样片诊断可评估归档。

### 2026-12-20 iOS 0.100.89（290，已签名）

iPhone 18 Pro 模拟器 testLandscapeLongSwipe 从右侧倍速及时间键向左横滑，36:01 回到 00:01，撤销恢复，轻点正常打开面板。左侧按钮起滑和锁定防误触回归通过。289 中间构建从窗口切回全屏时触发隐藏控件，290 已修复。iPad Air 模拟器 testTabletWindowSpeed、testRotatedTabletGestures 验证窗口切换、倍速、旋转后手势。macOS 类型检查通过，三台目标实机离线未安装。

保留 `.local-data/delivery/WWP-iOS-0.100.89-290-*` 和 `.local-data/apple/{WWP-iOS-0.100.89-290,snapshot290*,fit290mactype.log,right290.log,airWindow290.log,airButtons290.log}`。187 和 288 保留用于升级及回归，289 未签名快照及诊断录像可评估归档。

### 2026-12-20 iOS 0.100.87（288，已签名）

未锁定时左侧锁定和旋转按钮轻点生效，横滑可从按钮内起手。iPhone 18 Pro 模拟器 testLandscapeLongSwipe 使用 287 失败坐标及两按钮中心，横滑从 00:01 到 36:01，撤销回到原处。锁定后相同横滑未改变进度。iPad Air 模拟器 testRotatedTabletGestures 覆盖手动旋转、亮度和音量提示、横滑、双击及进度条。macOS 类型检查通过，真实音量及触感待验，目标实机离线未安装。

保留 `.local-data/delivery/WWP-iOS-0.100.87-288-*` 和 `.local-data/apple/{WWP-iOS-0.100.87-288,snapshot288*,fit288mactype.log,buttons288.log,airButtons288.log}`。187 和 287 供升级及回归，早期 land288.log 可评估归档。

### 2026-12-20 iOS 0.100.86（287，已签名）

iOS 左右滑沿用 20 点取消区和短距离微调。超过画面宽度十分之一后逐渐加速，长片在 85% 达 36 分钟上限，中等时长按 60% 缩放并保留短片原有范围。提示改为分秒。iPhone 18 Pro 和 iPad Air 模拟器 testLongSwipe 验证一小时测试片轻滑 6 秒，半屏 11 分 1 秒，大幅滑动 36 分钟。iPhone 横屏从 10% 到 90% 快进 36 分钟，隐藏控件后反向回到 00:01。起滑要避开可见按钮，快照中横屏测试的原起点碰到锁定键，复测用工作树更新后的坐标。弱网回退和撤销通过。五种宽度与 22 种时长检查双向对称、单调性和边界。macOS 类型检查通过，目标实机离线未安装。

保留 `.local-data/delivery/WWP-iOS-0.100.86-287-*` 和 `.local-data/apple/{WWP-iOS-0.100.86-287,snapshot287*,fit287mactype.log,*Swipe287.log,land287b.log,mix287.log,curve287.log}`。187 和 286 保留用于升级和回归，初次横屏诊断录像可评估归档。

### 2026-12-20 iOS 0.100.85（286，已签名）

播放器记住用户主动暂停，自动刷新视频地址后保持暂停。iPhone 18 Pro 和 iPad Air 模拟器 testPausedSeekExpiry 在本地阻塞跳转后模拟地址失效。修复前自动播放到 1:00:15，修复后两端仍停在 1:00:10，保留 1.25×，手动继续播放通过。iPhone testChapterStopRetry 验证正常播放时自动恢复并在下一集边界暂停。macOS 类型检查通过，实机离线，真实网络待验。

保留 `.local-data/delivery/WWP-iOS-0.100.85-286-*` 和 `.local-data/apple/{WWP-iOS-0.100.85-286,snapshot286*,fit286mactype.log,*Paused286.log,phonePlaying286.log}`。保留 187 和 285 供升级与回归，旧诊断输出可评估归档。

### 2026-12-20 iOS 0.100.84（285，已签名）

同一合并短剧刷新播放地址时，拆除旧播放器的章节观察器，定位成功后在新播放器恢复尚未经过的暂停点。iPhone 18 Pro、iPad Air 模拟器 testChapterStopRetry 在播放中注入地址失效，验证同一会话的第 1、2 次取址，暂停在第 96 集结束处，两秒不前进，手动继续第 97 集。未模拟真实断网。macOS 类型检查通过。三台目标实机离线未安装。

保留 `.local-data/delivery/WWP-iOS-0.100.84-285-*` 和 `.local-data/apple/{WWP-iOS-0.100.84-285,snapshot285*,fit285mactype.log,phoneRetry285b.log,airRetry285.log}`。187、284 保留用于升级和回归，早期测试日志可评估归档。

### 2026-12-20 iOS 0.100.83（284，已签名）

分集视频有下一文件时，时钟 → 定时停止 → 本集结束时暂停。播完返回详情页，跳过一次自动连播，保留连播偏好和手动下一集。合并视频内优先使用下一章边界。iPhone 18 Pro、iPad Air 模拟器 testStopBeforeNext 验证 2× 锁屏播放结束、手动下一集、定时清除和偏好保留。iPhone testCancelEpisodeStop 验证取消定时后自动进入第二集。macOS 类型检查通过。三台目标实机离线，未安装。

保留 `.local-data/delivery/WWP-iOS-0.100.83-284-*` 和 `.local-data/apple/{WWP-iOS-0.100.83-284,snapshot284*,fit284mactype.log,phoneFile284.log,airFile284.log,cancel284.log}`。187、283 保留用于升级和回归，旧中间构建可评估归档。

### 2026-12-20 iOS 0.100.82（283，已签名）

合并短剧同文件内有下一集时，点时钟 → 定时停止 → 本集结束时暂停。一次性按下一集起点暂停，与分钟定时互斥。手动跳过目标、退出或重建播放器会取消本次章节暂停。跨文件连播保持原设置。iPhone 18 Pro 和 iPad Air 模拟器 testChapterStop 验证第 96 集自然结束暂停、等待两秒、手动恢复到第 97 集。iPhone testSleepTimer 用调试六秒定时验证传统定时路径。macOS 类型检查通过，目标实机离线未安装。

保留 `.local-data/delivery/WWP-iOS-0.100.82-283-*` 和 `.local-data/apple/{WWP-iOS-0.100.82-283,snapshot283*,fit283mactype.log,phoneStop283.log,airStop283.log,minute283.log}`。保留 187 和 282 升级及回归材料，旧中间构建可评估归档。

### 2026-12-20 iOS 0.100.81（282，已签名）

iOS 短剧顶部集号、单集时间、整段时间和上下集按钮共用同一个播放位置，等待定位时使用跳转目标。历史写入频率不变。iPhone 18 Pro 和 iPad Air 11 M2 模拟器通过本地 testChapterSwipe，暂停拖至整段 00:18 后立即读取第 97 集 00:06，反向拖回第 96 集，验证滑动、取消、时间输入及重新进入。macOS 类型检查通过。三台目标实机离线，未安装。

保留 `.local-data/delivery/WWP-iOS-0.100.81-282-*` 和 `.local-data/apple/{WWP-iOS-0.100.81-282,snapshot282*,fit282mactype.log,phoneChapter282.log,airChapter282.log}`。187 和 281 保留用于升级及回归，早期中间构建可评估归档。

### 2026-12-20 iOS 0.100.80（281，已签名）

竖屏 iPhone 底部面板直接选择播放及长按速度。280 中间构建在 iPhone 13 mini 模拟器验证常规字号全部 14 项可点，7 秒后仍可选择，关闭后恢复自动隐藏。一次 4× 松手回 3× 在五秒读到 19 秒，单独复测为 15 秒，无法确认当时瞬时速率。281 将顶部时间与底部进度条刷新间隔统一为 0.25 秒，保留待定位目标和原有存档频率。iPhone 18 Pro 模拟器 testCustomHoldSpeed 测得五秒前进 15 秒，testFastJumpPause、testFastJumpProgress 通过。macOS 类型检查通过。

签名后在工作树增加 `testExitMixedScrub`，应用源码与 281 快照一致。iPhone 18 Pro 和 iPad Air 模拟器运行本地阻塞视频测试，1.5× 下拖动、横滑、撤销、前后跳转再双击快进。顶部计时、底栏和退出后的续播记录均为 51:25。重新打开时旧请求数为零，读到 51:29，两秒后为 51:32。两次播放会话均只申请一次播放地址。保留 `.local-data/apple/{airMixed281,phoneMixed281}.log`。生产网络及设备待验。

保留 `.local-data/delivery/WWP-iOS-0.100.80-281-*` 和 `.local-data/apple/{WWP-iOS-0.100.80-281,snapshot281*,fit281mactype.log,CustomHoldSpeed281.log,FastJump*281.log,compactPortrait280b*,phonePortrait280*.log}`。保留 187 和 279，未签名 280 快照和早期截图可评估归档。

### 2026-12-20 iOS 0.100.78（279，已签名）

横屏 iPhone 和全屏 iPad 打开倍速面板时收起底层工具栏，增加辅助功能模态标记和退出动作。iPhone 18 Pro 模拟器 testRotateStream 和 Air 模拟器 testPlaybackKeys 通过，打开期间无法查到播放、退出、旋转、锁定及倍速入口，关闭后恢复。快捷键未改变暂停位置 00:15。真机 VoiceOver 焦点及双指擦除手势待验证。macOS 类型检查通过。

签名后补充的自动连播回归用例 `testSpeedPanelNextEpisode` 位于工作树测试代码。iPhone 18 Pro 横屏和 iPad Air 手动旋转模拟器均验证第一集打开面板后自然结束、面板关闭、第二集保留方向及 2×（两秒前进四秒）、重开面板切回 1×。本地服务验证两集依次请求并实际读取，注销后无活动会话。保留 `.local-data/apple/{airEpisode279,phoneEpisode279}.log`。应用源码与 279 快照一致，测试使用本地视频，未访问生产账号。

保留 `.local-data/delivery/WWP-iOS-0.100.78-279-*` 和 `.local-data/apple/{WWP-iOS-0.100.78-279,snapshot279*,fit279mactype.log,phonePanel279d.log,phonePanel279dshots,airPanel279d.log}`。187 和 278 保留用于回归，早期面板诊断日志可评估归档。

### 2026-12-20 iOS 0.100.77（278，已签名）

iPhone 横屏共用全屏倍速面板，分开选择常规速度和长按速度。iPhone 13 mini 和 18 Pro 模拟器 testRotateStream 验证切换、重开、保留选择、关闭及点按底层播放键坐标后保持暂停。面板打开时自动化仍能查询播放键，VoiceOver 真机焦点隔离待验。iPad Air 模拟器 testTabletSpeedDismissal 验证两种方向。macOS 类型检查通过。

保留 `.local-data/delivery/WWP-iOS-0.100.77-278-*` 和 `.local-data/apple/{WWP-iOS-0.100.77-278,snapshot278*,fit278mactype.log,*Panel278b.log}`。187 和 277 保留用于回归，rotate278shots 及早期诊断可评估归档。

### 2026-12-20 iOS 0.100.76（277，已签名）

修复音频中断后在恢复按钮内横滑意外播放的问题。提示随画面接收手势，轻点或辅助功能激活可恢复。iPhone 18 Pro、iPad Air 11 M2 模拟器 testHoldDisconnect 验证拖动后维持暂停、手动恢复 1×。Air 的 testSpeedPanelTimer 验证定时暂停、倍速面板遮挡和恢复。两项合跑超过本地脚本的单次影片请求预期，分别运行均通过。macOS 类型检查通过。真机待验收，特别是断开蓝牙耳机后横滑时应保持静音暂停。

保留 `.local-data/delivery/WWP-iOS-0.100.76-277-*` 和 `.local-data/apple/{WWP-iOS-0.100.76-277,snapshot277*,fit277mactype.log,discBaseline277.log,disc277b.log,discAir277.log,timerAir277.log}`。保留 187 和 276 升级与恢复材料，旧诊断及合跑日志可评估归档。

### 2026-12-20 iOS 0.100.75（276，已签名）

275 定时到点时 iPad 倍速面板与恢复提示重叠。276 到点或音频中断收起面板；暂停期间再打开面板暂时隐藏恢复按钮。Air 模拟器 testSpeedPanelTimer 六秒测试定时到点后面板消失，改为 1.5× 后保持 00:09，点继续才到 00:13。testDisconnectCaptionPicker 模拟断开后取消文件选择保持 00:04。未验证物理耳机。macOS 类型检查通过，三台实机仍为 187。

保留 `.local-data/delivery/WWP-iOS-0.100.75-276-*` 和 `.local-data/apple/{WWP-iOS-0.100.75-276,snapshot276*,fit276mactype.log,speedTimer275.log,speedTimer276.log,disconnectAir276.log}`。187、265 为升级基线，旧面板重叠录像可评估归档。

### 2026-12-20 iOS 0.100.74（275，已签名）

274 打开倍速面板后 ⌘J 仍可打开时间输入。275 禁用底层播放器快捷键，⌘ 加英文句号关闭面板。Esc 在模拟器未生效，未采用。Air testPlaybackKeys 验证面板内 ⌘→、空格和 ⌘J 不改变暂停和位置，关闭后 ⌘J、文本编辑、取消和空格恢复正常，00:15 推进到 00:18。首次受键盘动画等待影响，重启模拟器后通过。签名后测试改验播放状态及推进，应用源码匹配快照。testTabletSpeedDismissal 八处触屏回归通过。macOS 类型检查通过，实机预检仍为 187。

签名后工作树新增 testIdleSpeedMenu。iPhone 18 Pro 和 Air 模拟器明确开启自动隐藏，在倍速菜单打开七秒后选择 1.5×，两秒后仍可操作，随后确认工具栏自动隐藏，轻点显示后倍速保持。应用源码匹配签名快照。保留 `.local-data/apple/{idlePhone275,idleAir275}.log`。

保留 `.local-data/delivery/WWP-iOS-0.100.74-275-*` 和 `.local-data/apple/{WWP-iOS-0.100.74-275,snapshot275*,fit275mactype.log,keys274.log,keys275e.log,shield275.log}`。187、265 为升级基线，早期 Esc 测试录像及键盘焦点截图可后续归档。

### 2026-12-20 iOS 0.100.73（274，已签名）

273 的 iPad 倍速面板外点击能触发锁屏。274 将面板移到播放控件外层，打开期间屏蔽底下的控件。Air 模拟器 testTabletSpeedDismissal 在竖屏及手动旋转后分别点击锁定、旋转、快进和退出位置，均只关闭面板，进度保持 00:01。testTabletWindowSpeed 验证小窗全屏切换后保持 2×，每三秒推进六秒。macOS 类型检查通过，三台实机仍为 187。

保留 `.local-data/delivery/WWP-iOS-0.100.73-274-*` 和 `.local-data/apple/{WWP-iOS-0.100.73-274,snapshot274*,fit274mactype.log,shield273.log,shield274.log,windowAir274.log}`。187、265 为升级基线，旧误触录像可评估归档。

### 2026-12-20 iOS 0.100.72（273，已签名）

iPad 全屏横竖屏和手动旋转统一显示普通倍速和长按倍速面板，小窗与 iPhone 仍使用系统菜单。Air 模拟器 testMixedPlaybackRates 选择 1.5×，长按四秒临时 4×，进度从 5 秒到 21 秒，松手后和暂停恢复后分别八秒推进十二秒。testCustomHoldSpeed 验证独立长按设置。testTabletWindowSpeed 验证全屏小窗互切各三秒推进六秒，关闭面板保留暂停。macOS 类型检查通过。三台实机只读核验仍为 187。

保留 `.local-data/delivery/WWP-iOS-0.100.72-273-*` 和 `.local-data/apple/{WWP-iOS-0.100.72-273,snapshot273*,fit273mactype.log,mixRateAir273.log,holdAir273.log,windowAir273*}`。187、265 为升级基线，早期倍速截图可评估归档。

### 2026-12-20 iOS 0.100.71（272，已签名）

文件选择期间断开音频设备或发生中断时，取消待恢复的字幕导入播放速度。iPhone 模拟器在旧逻辑下注入断开通知并取消选择，未保持暂停。272 testDisconnectCaptionPicker 在 iPhone 和旋转 Air 取消后分别停在 00:03 和 00:04，点击继续才推进。Air testCancelCaptionPicker 普通取消后暂停仍停在 00:03，播放从 00:08 推进至 00:10。未选取文件，未验证物理耳机。macOS 类型检查通过，三台实机仍为 187。

签名后工作树新增 testMixedPlaybackRates，应用源码与 272 快照一致。横屏选 1.5×，长按四秒临时 4×，松手等待 0.4 秒读取时钟。iPhone、Air 模拟器均从 00:07 到 00:24，松手后八秒到 00:36。暂停再继续八秒从 00:38 到 00:51、00:50，菜单保持 1.5×。Air 首轮立即点击后菜单未关闭，等待选项出现并核对可点击后通过，未确认实际触屏是否受影响。保留 `.local-data/apple/mixRate{Phone,Air}272b.log`，首轮录像可后续归档。

保留 `.local-data/delivery/WWP-iOS-0.100.71-272-*` 和 `.local-data/apple/{WWP-iOS-0.100.71-272,snapshot272*,fit272mactype.log,disconnectPhone27[12].log,disconnectAir272.log,cancelAir27[12].log,cancelPhone271.log}`。187、265 为升级基线，271 失败录像可评估归档。

### 2026-12-20 iOS 0.100.70（271，已签名）

iPad 手动旋转时字幕面板与视频同向，普通方向使用系统菜单。Air 模拟器 testEmbeddedPlayback 验证面板关闭、中英文字幕切换、重开恢复英文、关闭后重开仍无字幕。iPhone 首轮点击中文后菜单仍打开，原因未定，同一代码连续两次复测通过。样片使用本地内嵌字幕，系统文件选择器未验证。macOS 类型检查通过。三台实机预检仍为 187。

保留 `.local-data/delivery/WWP-iOS-0.100.70-271-*` 和 `.local-data/apple/{WWP-iOS-0.100.70-271,snapshot271*,fit271mactype.log,subsAir271*,subsPhone271*}`。187、265 为升级基线，历史手势录像可评估归档。

### 2026-12-20 iOS 0.100.69（270，已签名）

269 的铺满提示背景拦截了中央双击。270 仅保留按钮接收点击，双击、长按加速或滑动时清除旧提示。iPhone 18 Pro 及 Air 模拟器 testCaptionGestures 复现旧版失败并验证新版双击暂停、单击隐藏控件、双指恢复和铺满、暂停状态保持。iPhone testLiveCaptionFit 验证快捷按钮及字幕菜单仍能切换。macOS 类型检查通过。三台实机预检为 187。

保留 `.local-data/delivery/WWP-iOS-0.100.69-270-*` 和 `.local-data/apple/{WWP-iOS-0.100.69-270,snapshot270*,fit270mactype.log,gest270.log,gestAir270.log,quick270.log}`。187、265 为升级基线，gest269、gestAir269 的失败测试录像可后续归档。

### 2026-12-20 iOS 0.100.68（269，已签名）

工具栏显示时切到居中铺满，提示中提供四秒“保留底部”按钮，写入与字幕菜单相同的设置。隐藏时保留文字提示。WWP Compact 和 iPad Air 模拟器 testLiveCaptionFit 使用 dual220.mp4 验证快捷按钮、菜单恢复居中及重新保留底部，截图中两行烧录字幕完整，进度条可点击。保留底部可能裁掉顶部或左右内容。macOS 类型检查通过。三台实机仍为 187。

保留 `.local-data/delivery/WWP-iOS-0.100.68-269-*` 和 `.local-data/apple/{WWP-iOS-0.100.68-269,snapshot269*,fit269mactype.log,compactDual268*,compactDual269c*,airDual269c*,dual220.mp4}`。187、265 为升级基线，初次测试启动参数覆盖与开关误点的录像可后续归档。

### 2026-12-20 iOS 0.100.67（268，已签名）

清除观看进度时按当前账号的同步状态与该集上次同步记录说明删除范围。iPhone 模拟器连接 main 本地服务（--passcode --local-only），GET 404 后只提示清除本机，取消后可续播。Air 模拟器使用开发分支本地服务（--sync），关闭同步后只清除本机，再开启后恢复原进度，开启同步再删除后服务端回读为空。两轮均只提交一次客户端登录。未部署同步服务。macOS 类型检查通过，三台实机仍为 187。

保留 `.local-data/delivery/WWP-iOS-0.100.67-268-*` 和 `.local-data/apple/{WWP-iOS-0.100.67-268,snapshot268*,fit268mactype.log,pass268.log,syncAir268.log}`。保留 187 和 265 升级验收基线，267 旧诊断输出可评估归档。

### 2026-12-20 iOS 0.100.66（267，已签名）

开启定时后时钟按钮显示月亮和剩余分秒。iPhone 模拟器截图确认倒计时完整，按钮尺寸不变。退出再打开后显示未开启定时，从 00:04 播到 00:11，未受旧计时影响。Air 模拟器切集后按时暂停，按钮恢复未开启状态，可继续播放。使用 Debug 专用六秒时长，完整十五分钟与画中画待真机验证。macOS 类型检查通过，三台实机只读核验仍为 187。

签名后补测（测试代码在工作树，应用源码与签名快照一致）。iPhone 模拟器 testLockedSleepTimer 在锁定画面时到期，解除锁定，停在 00:09，手动继续到 00:11。Air 模拟器 testPanelSleepTimer 在时间面板输入 12，等待到期再取消，停在 00:06，点继续到 00:09。两项均检查暂停两秒进度不变、定时状态清除和控件可用。日志保留在 `.local-data/apple/{lock267,panel267}.log`。

267 BL 会员回归使用 main 工作目录本地服务（HEAD 27bc3a3，server.ts 含本地修改，SHA256 前缀 7a30faa8cc57），仅用临时会员库和本机样片。iPhone 运行 --bl --bl-isolation，手动切集和返回续播；Air 追加 --bl-autoplay，暂停 12 秒不切集，继续后从合并文件进入独立第三集。两端均验证 BL 登录默认短剧、搜索、分集续播、同片 1.25×、另一部及第二账号恢复默认播放设置、无普通影片权限时不可播放。iPhone --bl --activate-bl 验证登录后开通权限，刷新清除原电影搜索并切到短剧。三次分别授权 6、5、4 次，禁止请求均为零。未验证生产账号及真实片源。保留 `.local-data/apple/{blIso267.log,blAirIso267.log,activate267.log,bl267check.png}`，缩略图可归档。member-api.mjs 后续会记录服务入口文件摘要、授权次数与首次读取的固定样片路径。

267 普通会员回归使用同一 main 工作目录服务（server.ts SHA256 前缀 7a30faa8cc57）。iPhone --passcode --local-only 零积分账号直接播放及续播，余额为零且无消费记录。Air --local-only 邮箱账号从仅浏览刷新到有播放权限。两端各一次客户端登录、两次播放授权，主动开启同步后仅一次 GET 404，无上传。确认本机删除前先取消，继续观看能从旧位置推进，再清除进度。测试脚本对 iOS 续播也核对登录次数及登录方式。保留 `.local-data/apple/{pass267,localAir267}.log`。

保留 `.local-data/delivery/WWP-iOS-0.100.66-267-*` 和 `.local-data/apple/{WWP-iOS-0.100.66-267,snapshot267*,fit267mactype.log,reopen267.log,reopen267shots,episode267.log}`。保留 187、265 升级基线，266 历史产物可评估归档。

### 2026-12-20 iOS 0.100.65（266，已签名）

播放画面点时钟 → 定时停止，选择 15、30、45 或 60 分钟。再次进入可查看倒计时或取消。暂停时仍计时，在线切集保留，退出播放器清除。到点暂停并显示继续播放按钮。模拟器先设 15 分钟再取消，使用仅 Debug 模拟器测试开启的 6 秒选项验证到期。iPhone 停在 00:09，恢复后 00:12。Air 中途选第二集，停在片头，恢复后 00:03。真机需验证完整 15 分钟及画中画表现，三台预检仍为 187。macOS 类型检查通过。

保留 `.local-data/delivery/WWP-iOS-0.100.65-266-*` 和 `.local-data/apple/{WWP-iOS-0.100.65-266,snapshot266*,fit266mactype.log,timer266.log,timerAir266.log}`。保留 187 和 265 升级基线，历史测试日志按存储计划归档。

### 2026-12-20 iOS 0.100.64（265，已签名）

双击、横滑、十秒按钮和指定时间面板共用底栏的位置计算。1.5× 播放拖至断流处 51:20，等待两秒双击快进五秒。264 错跳到 51:30，265 在 iPhone 和 iPad Air 模拟器上均到 51:25，滑块值同步，旧撤销入口消失。补测 testSwipeDuringPlayingScrub 在两种模拟器均从 51:20 横滑到 52:50，撤销后指定时间面板显示 51:20，关闭后十秒按钮前进到 51:30 再退回 51:20。补测用例在签名后加入工作树，应用源码与 265 快照一致。macOS 类型检查通过，三台实机仍为 187。

保留 `.local-data/delivery/WWP-iOS-0.100.64-265-*` 和 `.local-data/apple/{WWP-iOS-0.100.64-265,snapshot265*,fit265mactype.log,shift265b.log,airShift265.log,mix265b.log,mixAir265.log}`。187、264 为恢复基线，shift265.log 与失败录像可后续归档。

### 2026-12-20 iOS 0.100.63（264，已签名）

播放中拖到尚未加载的位置时，底栏和续播记录保留目标时间，等待媒体到达。iPhone 和 iPad Air 模拟器使用本地断流样片，1.5× 拖到 51:20 后撤销，回到 00:07，三秒后分别到 00:12、00:13。iPhone 暂停撤销、跳转断流自动重连、正常播放拖动均通过。断流时从 1:00:00 连续双击快进三次、后退一次，落点为 1:00:10，重连后继续播放。macOS 类型检查通过。三台实机只读核验为 187，签名和钥匙串组匹配，真实会员片源待测。

保留 `.local-data/delivery/WWP-iOS-0.100.63-264-*` 和 `.local-data/apple/{WWP-iOS-0.100.63-264,snapshot264*,fit264mactype.log,live264d.log,liveAir264.log,paused264.log,auto264.log,scrub264.log,double264.log}`。187、263 为恢复基线，live263、live264c 等历史录像可后续归档。

### 2026-12-20 iOS 0.100.62（263，已签名）

手动播放或中央双击时，当前位置在连续已加载区间且按所选速度可播放至少三秒，直接从缓冲区播放。262 从断流的 51:20 撤销回开头后点播放仍卡住 8 秒。263 本地断流测试中，iPhone 点播放和 Air 中央双击均从 00:03 走到 00:04，各仅申请一次地址，退出后无挂起请求。iPhone 连续拖动重连停在第二次落点 43:27，点播放后推进至 43:28。macOS 类型检查通过，三台实机仍为 187，真实片源待验证。

保留 `.local-data/delivery/WWP-iOS-0.100.62-263-*` 和 `.local-data/apple/{WWP-iOS-0.100.62-263,snapshot263*,fit263mactype.log,cancel262*,cancel263.log,airCancel263.log,drag263.log}`。187、262 为恢复基线，旧失败录像可后续归档。

### 2026-12-20 iOS 0.100.61（262，已签名）

底部进度条跳转至少一秒后可在五秒内撤销，起点取按下时的播放位置。iPhone 和 Air 模拟器暂停时先横滑到 00:12，再拖到中段，撤销后回到 00:12 并保持暂停。再次拖动并锁定后撤销入口消失。iPhone 播放中按住四秒后松手，撤销位置仍在开头，按钮超时消失后继续播放。macOS 类型检查通过，实机预检仍为 187。

保留 `.local-data/delivery/WWP-iOS-0.100.61-262-*` 和 `.local-data/apple/{WWP-iOS-0.100.61-262,snapshot262*,fit262mactype.log,undo262.log,airUndo262.log,playUndo262.log}`。187、261 为恢复基线，旧拖动测试录像可后续归档。

### 2026-12-20 iOS 0.100.60（261，已签名）

进度条以浅灰显示 AVPlayerItem 已加载范围，薄荷绿覆盖已播放部分，深灰保留未加载空档。iPhone 和 Air 模拟器 testHiddenReconnect 在 96 秒限速样片中均显示前约 13% 已加载，00:12 断流并成功重连。macOS Swift 独立检查绘制路径 141 个坐标及空输入，覆盖越界、重叠、空档及无效区间。macOS 类型检查通过，三台实机预检仍为 187。

保留 `.local-data/delivery/WWP-iOS-0.100.60-261-*` 和 `.local-data/apple/{WWP-iOS-0.100.60-261,snapshot261*,fit261mactype.log,buf261*,airBuf261*,track261.swift}`。187、260 为恢复基线，旧的断流测试录像可后续归档。

### 2026-12-20 iOS 0.100.59（260，已签名）

暂停时跳转未载入的位置也显示定位提示，等待满 8 秒可手动重连，重连后保持暂停。259 本地断流用例未显示重连按钮。260 的 iPhone 和 Air 模拟器均以时间面板跳至 1:00:10，重连后停留 3 秒并保持 1.25×，手动播放才继续。Air 额外等待至 16 秒，未触发自动重连。iPhone 播放中跳转断流仍自动重连成功。真实片源网络波动待实测。macOS 类型检查通过，三台设备仍为 187。

保留 `.local-data/delivery/WWP-iOS-0.100.59-260-*` 和 `.local-data/apple/{WWP-iOS-0.100.59-260,snapshot260*,fit260mactype.log,pseek259.log,pseek260.log,pAir260.log,autoseek260.log}`。187、259 为恢复基线，旧失败录像可后续归档。

260 签名后补充 testPausedScrubReconnect，应用源码未改。默认工具栏设置下暂停播放，拖至 85%，等重连按钮出现再拖回 72%，旧按钮消失，等待提示改为最新位置。手动重连后 iPhone 18 Pro 模拟器 51:20 → 43:27，Air 模拟器 51:20 → 43:29，进度条与最新落点相同，等待 3 秒保持暂停，点击播放后前进。两次测试均校验重连请求、会话关联及挂起请求释放。保留 `.local-data/apple/{drag260.log,drag260b.log,airDrag260.log,drag260-check.patch}`。首次读取暂停按钮过早，已改为等待标签更新。

### 2026-12-20 iOS 0.100.58（259，已签名）

未锁定时，出现缓冲提示即唤回控制栏，并在等待期间停止闲置计时。缓冲满 8 秒显示立即重连。iPhone 和 Air 模拟器 testHiddenReconnect 使用本地断流样片，均确认默认隐藏后在 00:12 缓冲时可退出，手动重连一次后进度推进到 00:15，再次隐藏后可轻点唤回。macOS 类型检查通过，三台实机预检仍为 187。真实片源网络波动待验证。

保留 `.local-data/delivery/WWP-iOS-0.100.58-259-*` 和 `.local-data/apple/{WWP-iOS-0.100.58-259,snapshot259*,fit259mactype.log,buffer259*,airBuf259.log}`。187、258 为恢复基线，历史失败录像可后续归档。

### 2026-12-20 iOS 0.100.57（258，已签名）

播放 5 秒无操作自动隐藏工具栏默认开启，保留已保存偏好。轻点唤回，音频中断时显示工具栏。iPhone 和 Air 在线样片默认隐藏、手动唤回、暂停 6 秒可见通过。iPhone 显式关闭后仍可手动隐藏与双击。Air 本地播放暂停、时间面板、倍速菜单停留与重新隐藏通过。其他在线测试默认显式关闭自动隐藏，外部启动的升级测试不覆盖偏好。macOS 类型检查通过，实机仍为 187。

保留 `.local-data/delivery/WWP-iOS-0.100.57-258-*` 和 `.local-data/apple/{WWP-iOS-0.100.57-258,snapshot258*,fit258mactype.log,idle258*,airIdle258.log,manual258.log,local258*,menu258-test.patch}`。快照后仅 LibraryTests.swift 的倍速断言改为等待值更新，应用源码一致。187、257 为恢复基线，首轮菜单录像可后续归档。

187 → 258 模拟器覆盖升级通过。退出播放后在主屏等 5 秒，iPhone 18 Pro 从 00:06 续播，Air 从 00:07 续播。默认自动隐藏后双击右侧快进、中央暂停、单击唤回，确认进度条与退出记录相同。立即终止重启分别保留 00:15、00:16。两个本地会员测试各签发一次登录，主动退出后再启动均回到登录页。生产账号和实机尚未验证。

复测用 `python3 apps/apple/test-upgrade-resume.py --hidden-jump-after-upgrade --background-before-upgrade --background-seconds 5 <已启动的测试模拟器UDID> .local-data/apple/upgrade187to200/build/Build/Products/Debug-iphonesimulator/WWP.app .local-data/apple/upgrade258/current.app`。保留两个模拟器包及 `.local-data/apple/upgrade258/{phonewait5.log,airwait5.log,upgrade-check.patch}`。新增测试脚本和用例晚于 258 源码快照，应用源码一致。旧 upgrade253 模拟器副本可后续归档。

### 2026-12-20 iOS 0.100.56（257，已签名）

在线播放会话持续监听音频中断，切集时两次播放器展示之间也能收到断开事件，退出会话时释放订阅。256 在交接瞬间模拟断开后第二集从 00:00 自动走到 00:03。257 的 iPhone 和 Air 模拟器均停在 00:00，手动继续后进度前进。iPhone 回归时间面板中断、正常锁定 2× 连播通过。macOS 类型检查通过。三台实机预检仍为 187，蓝牙耳机待实测。

保留 `.local-data/delivery/WWP-iOS-0.100.56-257-*` 和 `.local-data/apple/{WWP-iOS-0.100.56-257,snapshot257*,fit257mactype.log,gap256.log,gap257.log,gapAir257.log,lost257.log,lock257.log}`。187、256 为恢复基线，旧版测试录像可后续归档。

### 2026-12-20 iOS 0.100.55（256，已签名）

在线播放的音频中断状态跨集保留，恢复播放或退出本次播放时清除。255 模拟断开后切集从 00:00 自动走到 00:02，256 在 iPhone 取消时间输入、Air 旋转后提交 00:05 两条路径都保持暂停，切入第二集等待两秒仍为 00:00，点继续播放后进度前进。无中断时 iPhone 仍能锁定控件并以 2× 自动连播。macOS 类型检查通过，三台设备预检仍为 187，真实耳机断连待验证。

保留 `.local-data/delivery/WWP-iOS-0.100.55-256-*` 及 `.local-data/apple/{WWP-iOS-0.100.55-256,snapshot256*,fit256mactype.log,lost255.log,lost256.log,lostAir256.log,lock256.log}`。187、255 为恢复基线，旧测试录像可后续归档。

### 2026-12-20 iOS 0.100.54（255，已签名）

暂停按住 0.8 秒再横滑现在可以前进或后退，松手保持暂停。253 复现原问题，254 在 iPhone、Air 模拟器通过，iPhone 长按加速移动未触发跳转。254 首次模拟断开未暂停，复跑通过，根因未确定。255 固定音频通知发布者，增加模拟器日志。iPhone 再测暂停按住横滑通过，iPhone 和 Air 都收到模拟断开通知并保持暂停，手动恢复后 4 秒前进 4 秒。真实耳机断开仍待验证。macOS 类型检查通过，三台实机仍为 187，未安装。

保留 `.local-data/delivery/WWP-iOS-0.100.54-255-*` 和 `.local-data/apple/{WWP-iOS-0.100.54-255,snapshot255*,fit255mactype.log,paused253.log,PausedHoldSeek25*,airPaused254.log,HoldDrift254.log,HoldDisconnect*,boostTrace255.log}`。187、253 为恢复基线，未签名的 254 中间构建与诊断录像可后续归档。

### 2026-12-20 iOS 0.100.52（253，已签名）

iPad 手动旋转后选集增加数字键和退格，普通剧集匹配列表序号，短剧匹配集号。Air 模拟器通过空结果退格、选第二集和第 97 集续播，均确认无系统键盘。文字搜索仍用系统键盘，方向未验证。macOS 类型检查通过。三台实机预检仍为 187，未安装。

187 → 253 覆盖升级已在 iOS 27 的 iPhone 18 Pro 和 iPad Air 模拟器分别通过。使用本地测试会员及长视频样片，退出播放后退到后台 5 秒，覆盖升级仅登录一次，原记录 00:07，续播至 00:10，双击快进暂停至 00:13，关闭播放后立即终止并重启仍显示 00:13。主动退出登录后重启回到登录页。两次独立测试各签发一次登录、检查三次，退出后活动会话为零。未验证生产账号及实机钥匙串。

复测使用 `python3 apps/apple/test-upgrade-resume.py --jump-after-upgrade --background-before-upgrade --background-seconds 5 <已启动的测试模拟器UDID> .local-data/apple/upgrade187to200/build/Build/Products/Debug-iphonesimulator/WWP.app .local-data/apple/upgrade253/current.app`。保留上述两个模拟器包和 `.local-data/apple/upgrade253/{phonewait5,airwait5}.log`，旧版 upgrade240 的测试副本可后续归档。

保留 `.local-data/delivery/WWP-iOS-0.100.52-253-*` 和 `.local-data/apple/{WWP-iOS-0.100.52-253,snapshot253*,fit253mactype.log,ep253*,short253*}`。187、252 为恢复基线，首轮编译失败日志可后续归档。

### 2026-12-20 iOS 0.100.51（252，已签名）

iPad 手动旋转时，普通选集、短剧选集、音轨和时间跳转共用旋转布局。Air 模拟器本地样片验证第一集切第二集、短剧 97→96→97 续播。Air 和 iPhone 模拟器验证 96→99 集音轨语言记忆、缺少日语时回退、恢复自动选择。选集搜索系统键盘方向待实测。macOS 类型检查通过，三台实机预检仍为 187，未安装。

保留 `.local-data/delivery/WWP-iOS-0.100.51-252-*` 和 `.local-data/apple/{WWP-iOS-0.100.51-252,snapshot252*,fit252mactype.log,ep252*,short252*,audio252.log,audioPhone252.log}`。187 和 251 为恢复基线，早期编译日志及退出登录失败录像可后续归档。

### 2026-12-20 iOS 0.100.50（251，已签名）

iPad 手动旋转后时间跳转使用同向数字键盘，支持退格、清空、时间预览和双击步长。Air 模拟器验证暂停跳到 01:30 和播放时取消恢复，iPhone 模拟器验证键盘编辑和播放快捷键。选集仍用系统弹窗，方向待处理。macOS 类型检查通过。三台实机预检为 187，未安装。

保留 `.local-data/delivery/WWP-iOS-0.100.50-251-*` 和 `.local-data/apple/{WWP-iOS-0.100.50-251,snapshot251*,fit251mactype.log,turnJump251*,keys251.log}`。187、250 为恢复基线，更早的模拟器诊断可后续归档。

### 2026-12-20 iOS 0.100.49（250，已签名）

iPad 手动旋转后用画面内倍速面板，普通和长按倍速分别高亮。面板展开时暂停自动隐藏。其他系统弹窗仍可能沿用设备方向。Air 模拟器验证旋转后的手势、进度条、选项方向和暂停时选 1.5×，iPhone 模拟器横屏回归通过。macOS 类型检查通过。三台设备仍为 187，签名及钥匙串组一致，未安装。

保留 `.local-data/delivery/WWP-iOS-0.100.49-250-*` 和 `.local-data/apple/{WWP-iOS-0.100.49-250,snapshot250*,fit250mactype.log,turnMenu250*,phoneMenu250.log}`。187 和 249 为恢复基线，turnMenu249 对照截图与旧日志可后续归档。

### 2026-12-20 iOS 0.100.48（249，已签名）

签名后增加 testRotatedTabletGestures。iPad Air 模拟器竖屏下手动旋转播放器，按画面坐标验证左亮度、右模拟系统音量、横滑前后跳转、左右双击 5 秒往返；60:24 样片进度条拖到 50% 和 25% 后分别为 30:12 和 15:07，保持暂停。保留 `.local-data/apple/rotatedGestures249{,b}.log`。

iPad 全屏锁键下方增加旋转按钮。初版请求系统转向在 Air 模拟器被拒，改为旋转播放器及控件，系统弹层仍跟随设备方向。窗口横竖变化或切到小窗会清除手动旋转。Air 模拟器 testTabletRotation、testTabletWindowGestures 通过，截图验证横向画面。iPhone 模拟器 testPhoneRotation 和 macOS 类型检查通过，目标设备仍为 187，预检通过。

保留 `.local-data/delivery/WWP-iOS-0.100.48-249-*` 和 `.local-data/apple/{WWP-iOS-0.100.48-249,snapshot249*,fit249mactype.log,rotate*249*,tabletTurn249.log}`。187 和 248 为恢复基线，历史诊断日志和首轮失败录像可后续归档。

### 2026-12-20 iOS 0.100.47（248，已签名）

签名后新增 testTapThenHold、testVolumeThenHold。iPhone 18 Pro 和 iPad Air 模拟器各两例通过。双击快进或滑动音量后立即长按，四张长按中截图中央均仅见 2× 加速播放。长按 3 秒推进 5 至 6 秒，松手后 3 秒推进 3 至 4 秒。保留 `.local-data/apple/holdHud{,Air}248*` 日志、截图及中心裁片，后续可归档。

双击或长按加速会清除上一条中央提示。testVolumeThenDoubleTap 在 247 复现音量与双击提示重叠，在 248 的 iPhone 18 Pro 与 iPad Air 模拟器通过，Air 另验证恢复声音按钮仍可见。两端均通过模拟外部调音和切换音频输出回归。实体按键待验证。macOS 类型检查通过，三台实机预检通过，仍为 187。

保留 `.local-data/delivery/WWP-iOS-0.100.47-248-*` 和 `.local-data/apple/{WWP-iOS-0.100.47-248,snapshot248*,fit248mactype.log,hud247.log,hud248*.log}`。187 和 247 为恢复基线，历史诊断日志可后续归档。

### 2026-12-20 iOS 0.100.46（247，已签名）

外部音量变化复用滑动音量提示，约 1.5 秒自动隐藏。iPhone 18 Pro 和 iPad Air 模拟器通过 testExternalVolumeBeforeRestore、testVolumeRouteChange，验证模拟外部音量 50% 提示、消失和下一次滑动起点。首轮读取提示过迟，调整测试顺序后通过。实际按键及蓝牙待真机验证。macOS 类型检查和三台设备升级预检通过，实机仍为 187。

保留 `.local-data/delivery/WWP-iOS-0.100.46-247-*` 和 `.local-data/apple/{WWP-iOS-0.100.46-247,snapshot247*,fit247mactype.log,volumeRoutes247*.log,volumeAir247}`。187 和 246 为恢复基线，独立模拟器构建目录和旧诊断日志可后续归档。

### 2026-12-20 iOS 0.100.45（246，已签名）

收到音量通知时重读当前值，忽略确认完成后的重复通知。调试模拟器主动延迟 700 毫秒发送通知，245 复现撤销提前消失，246 的 iPhone 18 Pro 和 iPad Air 均通过 testUndoVolume。iPhone 模拟器另通过 testExternalVolumeBeforeRestore 和 testVolumeRouteChange。真实按键和蓝牙切换待验证。macOS 类型检查、三台设备升级预检通过，仍为 187。

保留 `.local-data/delivery/WWP-iOS-0.100.45-246-*` 和 `.local-data/apple/{WWP-iOS-0.100.45-246,snapshot246*,fit246mactype.log,echoVolume245*.log,echoVolume246.log,echoVolumeAir246.log,volumeRoutes246.log}`。187 和 245 为恢复基线，历史诊断日志可后续归档。

### 2026-12-20 iOS 0.100.44（245，已签名）

签名后新增 testSegmentedRateRestore。使用 prepare_hls.py 对应的本地七段样片，不注入能力限制。iPhone 18 Pro 和 iPad Air 模拟器均先在 MP4 选择 4×，第二次取址返回 HLS 后以 2× 从 00:04 播到 00:08，第三次取址回到 MP4 后以 4× 从 00:13 播到 00:21。各测量 2 秒，检查推进量与显示速度匹配。保留 `.local-data/apple/segmentedRate{245,245b,Air245b}.log`。未接入生产 HLS 或变更应用。

iOS 在线播放器在菜单选速时记录偏好。恢复超过 2× 的速度前等待媒体就绪并检查快放能力，不支持时本次以 2× 播放。退出时不再用临时速度覆盖偏好。testLimitedRateRestore 在 iPhone 18 Pro 和 iPad Air 模拟器均通过手选 4×、模拟限制降到 2×、再开恢复 4× 的测试。限制注入仅用于调试模拟器。macOS 类型检查通过，三台目标设备升级预检通过，仍为 187。

保留 `.local-data/delivery/WWP-iOS-0.100.44-245-*` 和 `.local-data/apple/{WWP-iOS-0.100.44-245,snapshot245*,fit245mactype.log,limitRate245.log,limitRateAir245.log}`。187 和 244 为恢复基线，历史诊断日志可后续归档。

### 2026-12-20 iOS 0.100.43（244，已签名）

签名后扩展主线接口本地测试 --bl --bl-isolation。第二集暂停时选择 1.25×，续播和切第三集后倍速按钮均显示 1.25×。iPhone 18 Pro 模拟器手动切集并返回第二集，iPad Air 模拟器叠加 --bl-autoplay 自然切集。两端换作品或换账号播放原剧都显示 1×，无前一用户续播提示。各两次注销，取址分别 6、5 次。保留 `.local-data/apple/{blIso244,blAirIso244}.log`。

iOS 在线播放按作品在账号会话内存中保存手选倍速。使用 AVPlayer.defaultRate，长按临时加速不覆盖选择，恢复正常速度移除记录。退出账号或彻底关闭应用后清空。testReopenPlaybackRate 在 243 复现重进丢失 1.5×。244 的 iPhone 18 Pro 和 iPad Air 模拟器均按 1×、1.5×、1× 三次重进验证。macOS 类型检查通过，三台目标设备升级预检通过，仍为 187。

保留 `.local-data/delivery/WWP-iOS-0.100.43-244-*` 和 `.local-data/apple/{WWP-iOS-0.100.43-244,snapshot244*,fit244mactype.log,rateReopen243.log,rateReopen244.log,rateReopenAir244.log}`。187 和 243 为恢复基线，历史诊断日志可后续归档。

### 2026-12-20 iOS 0.100.42（243，已签名）

签名后新增 --bl --bl-isolation，本地创建两个短剧会员和两部多集短剧。iPhone 18 Pro 和 iPad Air 模拟器均验证第一部开启连播时第二部仍关闭，换账号后第一部关闭且无原用户的 restricted-video 续播入口。两端各 2 次登录和注销、4 次取址，未检测到越权请求。保留 `.local-data/apple/{blIso243,blIso243b,blAirIso243}.log`，首轮对照剧只有一集未显示开关，补足第二集后通过。

iOS 按作品在账号会话内存中保存自动连播开关，退出账号或结束进程时清空。主线本地会员接口 --bl --bl-autoplay 在 iPhone 18 Pro、iPad Air 模拟器上均通过暂停、跨文件连播、返回片库重进仍开启、手动关闭重进仍关闭。macOS 类型检查通过，三台目标实机仍为 187，升级预检通过。

保留 `.local-data/delivery/WWP-iOS-0.100.42-243-*` 和 `.local-data/apple/{WWP-iOS-0.100.42-243,snapshot243*,fit243mactype.log,blAuto243.log,blAirAuto243.log}`。187 和 242 为恢复基线，历史诊断日志可后续归档。

### 2026-12-20 iOS 0.100.41（242，已签名）

随后将 --bl 场景扩为跨文件切集。第三集使用独立资源键和本地地址，复用同一 24 秒样片字节。主线本地接口下 iPhone 18 Pro 与 iPad Air 模拟器均通过第二集续播、下一集从头播放、选集列表返回第二集继续。各取址 4 次，两条媒体路径均有范围请求，未出现越权访问。保留 `.local-data/apple/{blCross242,blAirCross242}.log`。

后续 --bl 使用不同媒体验证切集。该 iOS 测试要求 PATH 可运行 ffmpeg，测试时在临时目录从 scene2.mp4 截取约 16 秒，结束后由测试进程清理。第三集目录仍标为 24 秒。iPhone 18 Pro 与 iPad Air 模拟器均验证时间面板按实际媒体显示 16 秒，返回第二集后显示 24 秒并保留进度。各 4 次取址、14 次范围读取。保留 `.local-data/apple/{blMedia242,blAirMedia242}.log`。

新增 --bl --bl-autoplay 测试分支。在主线本地接口上，iPhone 18 Pro 和 iPad Air 模拟器均通过第二集暂停后开启自动连播、等待 12 秒保持集数和进度、恢复后自然播完切至第三集、核对实际媒体时长 16 秒。两端各取址 3 次、范围读取 8 次，无越权请求。保留 `.local-data/apple/{blAuto242,blAirAuto242}.log`。

签名后扩展 member-api.mjs --bl 及 testMemberAPI。主线工作目录（HEAD 27bc3a3）本地接口与 24 秒样片，在第 10 秒划分第二集。iPhone 18 Pro、iPad Air 模拟器均通过 BL 默认频道、搜索、播放中选第二集、退出后按集内时间续播、普通片权限隔离和注销。各取址 2 次，媒体范围请求分别为 8、6 次。首次测试把集内时间与文件时间直接比较，修正断言后通过。保留 `.local-data/apple/{bl242,bl242b,blAir242}.log`。未使用线上账号和正式片源。

241 小屏横屏键盘遮挡双击步长，242 在紧凑高度将设置放到导航栏。812×375 和 874×402 模拟器键盘显示时均能点选，切回竖屏和 iPad Air 均验证帮助同步及 15 秒、1 秒跳转。签名后仅调整 UI 测试，限定帮助列表避免 iPad 同名控件冲突。macOS 类型检查通过，187 签名和钥匙串组匹配，真机待更新。

保留 `.local-data/delivery/WWP-iOS-0.100.41-242-*` 和 `.local-data/apple/{WWP-iOS-0.100.41-242,snapshot242*,fit242mactype.log,intervalCompact241.log,interval*242.log,helpInterval*242.log}`。187 和 241 为恢复基线，历史诊断日志可后续归档。

### 2026-12-20 iOS 0.100.40（241，已签名）

“跳到指定时间”直接提供双击跳转步长，复用播放帮助的设置，默认 1 秒。调整后关闭时间面板立即生效。testInPlayerInterval 在 iPhone 18 Pro 和 iPad Air 模拟器上暂停后改为 15 秒，双击快进到第 16 秒，再改为 1 秒，快进到第 17 秒。macOS 类型检查通过，签名和钥匙串组与 187 匹配，真机待安装。

保留 `.local-data/delivery/WWP-iOS-0.100.40-241-*` 和 `.local-data/apple/{WWP-iOS-0.100.40-241,snapshot241*,fit241mactype.log,interval241.log,intervalAir241.log}`。187 和 240 保留作恢复基线，早期诊断日志可后续归档。

### 2026-12-20 iOS 0.100.39（240，已签名）

签名后扩展测试脚本 `test-upgrade-resume.py --jump-after-upgrade --background-before-upgrade --background-seconds 5`。iPhone 18 Pro 和 iPad Air 模拟器使用本地测试会员，均验证运行版本从 187 到 240，仅登录一次，续播从 7 秒到 10 秒，双击快进后暂停在 13 秒，退出播放并立即终止后重启保持 13 秒，主动退出账户后重启进入登录页。保留 `.local-data/apple/upgrade240/{current.app,phonewait5.log,airwait5.log}` 以供回归。

testFastJumpPause 在 239 复现 8× 跳转后立即暂停，进度条显示 39 秒而续播计时停在 37 秒。现保存前检查目标与暂停位置在同一缓冲区间，且前进量符合播放速率。iPhone 18 Pro、iPad Air 模拟器分别通过三次跳转暂停和最后退出保存核对。iPhone 缓冲中连续反向跳转后退出保留 1:00:03，重开续播通过。macOS 类型检查、三台目标设备的签名和钥匙串升级检查通过，真机待安装。

保留 `.local-data/delivery/WWP-iOS-0.100.39-240-*` 和 `.local-data/apple/{WWP-iOS-0.100.39-240,snapshot240*,fit240mactype.log,pauseFast239.log,pauseFast240.log,pauseFastAir240.log,reverseSeek240.log}`。187 和 239 保留作恢复基线，早期诊断日志可后续归档。

### 2026-12-20 iOS 0.100.38（239，已签名）

修正高倍速跳转后进度停留在目标点的问题。旧版按最高 2 倍速判断进度，现按实际速率和选定速率放宽上限，保留对回退前旧时间的过滤。testFastJumpProgress 在 iPhone 18 Pro 模拟器复现 238 版 8× 跳转后 36 秒停滞。239 版同一测试在 iPhone 和 iPad Air 上从第 39 秒播放 3 秒分别到第 64、63 秒，退出均保存到 01:13。macOS 类型检查通过。签名与 187 的钥匙串组匹配，真机待更新。

保留 `.local-data/delivery/WWP-iOS-0.100.38-239-*` 和 `.local-data/apple/{WWP-iOS-0.100.38-239,snapshot239*,fit239mactype.log,fastJump238.log,fastJump239.log,fastJumpAir239.log}`。187 和 238 保留作恢复基线，早期诊断日志可后续归档。

### 2026-12-20 iOS 0.100.37（238，已签名）

扩展 testTapAfterPendingSwipe。iPhone 18 Pro 和 iPad Air 模拟器在本地样片缓冲时横滑到 1:00:04，双击右、左、左后目标依次为 1:00:05、1:00:04、1:00:03，方向切换后提示重新计数，旧撤销入口消失。退出后从 1:00:03 续播，保持 1.25 倍速。两端均通过，保留诊断日志 `.local-data/apple/reverseSeek{,Air}238.log`。

187 → 238 覆盖升级测试使用本地模拟会员。iPhone 18 Pro 模拟器旧版显示 7 秒，按 Home 后立即结束进程，覆盖前后的偏好文件均只有 4.874 秒。新增测试选项 `test-upgrade-resume.py --background-before-upgrade --background-seconds 5`，默认仍不等待。等待 5 秒的这轮 iPhone 和 iPad Air 均只登录一次，升级后从 7 秒续播，新版保存到 10 秒后立即结束进程，重开仍为 10 秒，退出账户后重开显示登录页。等待只能降低旧版丢失末尾进度的风险。保留 `.local-data/apple/upgrade238/{current.app,phonebg.log,phonewait5.log,airwait5.log}` 作为回归依据。测试代码在签名后更新，应用代码未改。

iOS 最近搜索有多条记录时，可点“删除单条记录”再选关键词。iPhone 18 Pro 和 iPad Air M2 模拟器 testMixedChannels 均通过，删除 river 后保留 ocean 和 lake，后续短剧播放、权限变更、普通搜索恢复及换账号隔离正常。macOS 类型检查、iOS Release、签名、源码与 187 签名身份比对通过，未安装。

保留 `.local-data/delivery/WWP-iOS-0.100.37-238-*`、`.local-data/apple/{WWP-iOS-0.100.37-238,snapshot238*,fit238mactype.log,single238.log,singleAir238.log}` 和 187、237 恢复基线。

### 2026-12-20 iOS 0.100.36（237，已签名）

失去短剧权限时清除“仅短剧”查询和对应最近搜索，防止自动将短剧关键词提交给普通搜索。iPhone 18 Pro 和 iPad Air M2 模拟器 testMixedChannels 通过，模拟双会员刷新为电影会员，随后换账号验证普通搜索。iPad 工具栏折叠时可从“更多”中点昵称刷新。应用源码与交付快照一致，iPad 菜单定位的测试调整在快照后完成。macOS 类型检查、iOS Release、签名和与 187 的身份比对通过，未安装。

保留 `.local-data/delivery/WWP-iOS-0.100.36-237-*`、`.local-data/apple/{WWP-iOS-0.100.36-237,snapshot237*,fit237mactype.log,scope237.log,scopeAir237c.log}` 和 187、236 基线。scope236.log、scopeAir237.log、scopeAir237b.log 可归档。

237 签名后扩展 testMixedChannels。在同次登录中分别保存 ocean（全部，电影结果）和 lake（仅短剧）。失去短剧权限后，最近搜索仅保留可重新查询的 ocean，测试服务核对请求没有短剧范围、没有重发 lake。换账号后不显示原搜索记录。iPhone 18 Pro 和 iPad Air M2 模拟器均通过，保留 `.local-data/apple/{keepMovie237,keepMovieAir237}.log`。应用源码与签名快照一致。

### 2026-12-20 iOS 0.100.35（236，已签名）

236 签名后在 iPhone 18 Pro 与 iPad Air M2 模拟器运行本地会员接口联调 `--bl --activate-bl`。先验证从推荐页刷新，再扩展 testMemberAPI 验证已有电影搜索结果时开通 BL 单会员。点击左上角账号菜单的“刷新观看权限”后，无需重登，旧搜索与电影结果清除，短剧频道自动选中，限定搜索、播放及退出成功。两轮各端各一次成功取址。保留 `.local-data/apple/{activeSearch236,activeSearchAir236}.log`，初测 activateBL236.log 与 activateBLAir236.log 可归档。仅扩展测试，应用源码与签名快照一致。

236 使用 main 工作区 27bc3a3 的本地 API 与临时账号联调，iPhone 18 Pro 和 iPad Air M2 模拟器通过 BL 会员浏览、短剧搜索、详情与播放，iPhone 另通过电影会员激活、权限刷新与播放。未授权内容取址按预期返回 403。每轮一次成功取址、两次媒体范围读取、两次诊断上报、一次退出。保留 `.local-data/apple/{bl236,blAir236,cin236}.log`。未使用真实会员和线上影片地址。三台目标设备只读核对仍为 187。

紧凑高度横屏倍速菜单直接显示正常速度、1.25×、1.5×、2×、更多倍速和长按倍速。iPhone 13 mini 和 18 Pro 模拟器 testRotateStream 通过，验证六项可点击、选择 2× 再切到更多倍速下的 0.75×。macOS 类型检查、iOS Release、签名、源码及与 187 签名身份比对通过。未安装。

保留 `.local-data/delivery/WWP-iOS-0.100.35-236-*`、`.local-data/apple/{WWP-iOS-0.100.35-236,snapshot236*,fit236mactype.log,land236b.log,landPro236.log,land236shots}` 与 187、235 基线。land235.log、land235shots 和 land236.log 可归档。

### 2026-12-20 iOS 0.100.34（235，已签名）

播放器倍速菜单可直接设置长按倍速，与播放帮助共用偏好。iPhone 18 Pro 和 iPad Air M2 模拟器 testCustomHoldSpeed 从菜单选择 2× 再改 4×，验证松手恢复 1× 或 3×，暂停时长按保持暂停。macOS 类型检查、iOS Release、签名、源码及与 187 签名身份比对通过，未安装。

保留 `.local-data/delivery/WWP-iOS-0.100.34-235-*`、`.local-data/apple/{WWP-iOS-0.100.34-235,snapshot235*,fit235mactype.log,holdMenu235b.log,holdMenuAir235b.log}` 与 187、234 基线。首次菜单切换等待不足的 holdMenu235.log 可归档。

### 2026-12-20 iOS 0.100.33（234，已签名）

iPad 窗口外的背景接收空白处轻点，避免点击下缘外 8 点误恢复播放。iPad Air M2 模拟器 testTabletWindowGestures 和 testTabletWindowSpeed 通过，覆盖窗口外轻点、双击与拖动，窗口内手势、旋转、暂停、全屏与 2× 播放。macOS 类型检查、iOS Release、签名与源码校验通过。未安装。

保留 `.local-data/delivery/WWP-iOS-0.100.33-234-*`、`.local-data/apple/{WWP-iOS-0.100.33-234,snapshot234*,fit234mactype.log,outside234.log,window234.log}` 与 187、233 基线。复现日志 outside233.log 和 outside233b.log 可归档。

升级前可运行 `python3 apps/apple/verify-ios-delivery.py 0.100.33 234 --upgrade-from 0.99.87 187 --require-source --expect 4 --min-hours 96`。新旧两组各两个 IPA 的签名团队、应用身份和钥匙串访问组一致，历史包仅用于比对，不要求历史描述文件仍有安装有效期。两版 Service.swift 的登录服务名和账号键均一致。7 项交付工具单元测试通过。只读查得两台 iPhone 和 iPad Air 均为 187，另一台 iPad 为 177。未安装或读取登录凭据，真实会话可用性待实机确认。

187 → 234 覆盖升级回归通过。iPhone 18 Pro 和 iPad Air M2 模拟器使用本地服务，旧版退出播放并切后台，升级后无需重登，从第 7 秒续播到第 10 秒，立即终止后重开仍为第 10 秒。主动退出后重启显示登录页。保留 `.local-data/apple/upgrade234/{current.app,phonebg.log,airbg.log}` 和原 187 基线。新增 --model 定向检查后 8 项单测通过，三台指定真机只读核对均为 187，234 覆盖这三台且签名身份一致。未覆盖安装。

### 2026-12-20 iOS 0.100.32（233，已签名）

修复 iPad 窗口下缘外 8 点向上滑动误触进度条（00:01 → 04:20）。限制窗口触控形状和进度条起点，允许在条内按下后上移精调。iPad Air M2 模拟器 testTabletWindowGestures 验证上下边缘外横滑和纵滑、窗口内亮度、音量、横滑及撤销。iPhone 18 Pro 和 iPad Air M2 模拟器 testHourScrubber 均通过。macOS 类型检查、iOS Release、签名及源码校验通过。未安装。

保留 `.local-data/delivery/WWP-iOS-0.100.32-233-*`、`.local-data/apple/{WWP-iOS-0.100.32-233,snapshot233*,fit233mactype.log,edge233b.log,backPhone233.log,backAir233.log}` 与 187、232 基线。bounds232.log、edge232.log、edge233.log 可归档。

### 2026-12-20 iOS 0.100.31（232，已签名）

连续观看时按输出设备保留静音前的音量，仅当仍为相同输出且仍静音时允许手动恢复。退出播放清除记录。iPhone 18 Pro 和 iPad Air M2 模拟器通过短剧切集、撤销按钮清除与静音恢复。iPhone 另通过大字横屏选集、音量手势恢复、外部音量变化、模拟输出切换及锁定连播 2×。macOS 类型检查、iOS Release 和签名源码核验通过。未安装，实际耳机及系统音量待真机验证。

保留 `.local-data/delivery/WWP-iOS-0.100.31-232-*`、`.local-data/apple/{WWP-iOS-0.100.31-232,snapshot232*,fit232mactype.log,SwipeUndoEpisodeSwitch232.log,SwipeUndoEpisodeSwitchAir232b.log,MutedEpisodeSwitch232.log,vol232.log,LockedNextEpisode232.log}` 和 187、231 基线。复现日志 SwipeUndoEpisodeSwitch231.log 和退出菜单适配前的 SwipeUndoEpisodeSwitchAir232.log 可归档。

232 签名后新增 testReopenMutedStream，同一进程内静音、关闭播放器并重开同一部影片。iPhone 18 Pro 与 iPad Air M2 模拟器均未显示旧恢复或撤销按钮。右侧上滑后模拟音量分别为 35% 和 31%，新撤销按钮均显示“恢复静音”。各请求同一测试影片两次，退出后无活动会话。保留 `.local-data/apple/{endMute232,endMuteAir232}.log`。应用源码与签名快照一致，新增测试仅在工作树内。

232 签名后新增 iPad Air M2 模拟器 testTabletWindowSpeed。按顶部全屏按钮与进度条的垂直距离确认竖屏退出全屏后窗口缩小、横屏进入全屏后扩大。暂停后旋转、选择铺满并进入全屏，暂停位置与铺满选项保持。窗口与全屏各播放 3 秒，进度均增加 6 秒，测试服务仅收到一次影片地址请求。保留 `.local-data/apple/window232.log`，应用源码与签名快照一致。

### 2026-12-20 iOS 0.100.30（231，已签名）

按跳转来源清除旧横滑撤销按钮。iPhone 18 Pro 和 iPad Air M2 模拟器 testDoubleTapVideo 均验证横滑后双击 01:14 → 01:15，旧撤销消失。iPhone 另通过 testDoubleTapInterval。macOS 类型检查、iOS Release 编译和签名源码校验通过，未安装。

保留 `.local-data/delivery/WWP-iOS-0.100.30-231-*`、`.local-data/apple/{WWP-iOS-0.100.30-231,snapshot231*,fit231mactype.log,undo231b.log,undoAir231b.log,mixed231.log}` 及 187、230 恢复基线。复现日志 undo231.log 可归档。

231 签名后补充卡顿回归。iPhone 18 Pro 和 iPad Air M2 模拟器各通过 testUndoPendingSwipe 与新增 testTapAfterPendingSwipe。本地服务阻塞视频读取，横滑 1:00:10 → 1:00:04 后撤销，退出保存 1:00:10。另一次横滑后双击快进 1 秒，旧撤销消失，退出保存 1:00:05。两种情况重新打开时旧请求均已释放，续播保留 1.25×。保留 `.local-data/apple/{pending,pendingAir,tapPending,tapPendingAir}231.log`。应用源码与签名快照一致，新增用例在当前工作树中。

### 2026-12-20 iOS 0.100.29（230，已签名）

进度条开始拖动及其他手动跳转清除旧双击提示，下一次双击重新计数。iPhone 18 Pro 和 iPad Air M2 模拟器 testDoubleTapInterval 均通过，包括片头、连续双击、切换方向、超时及点击进度条后重新双击。macOS 类型检查、iOS Release 编译、签名和源码核验通过。未安装。

保留 `.local-data/delivery/WWP-iOS-0.100.29-230-*` 与 `.local-data/apple/{WWP-iOS-0.100.29-230,snapshot230*,fit230mactype.log,mixed230c.log,mixedAir230c.log}`，保留 187 和 229 基线。复现和首次修改日志 mixed230.log、mixed230b.log 可归档。

### 2026-12-20 iOS 0.100.28（229，已签名）

同方向连续双击时累计跳转秒数，并显示目标时间。提示消失、切换方向、双击中央或到达边界后重置。iPhone 18 Pro 和 iPad Air M2 模拟器 testDoubleTapInterval 通过，验证 15 秒步长连续四次、三次、反向及超时重置。macOS 类型检查、iOS Release 编译和签名源码核验通过，未安装。

保留 `.local-data/delivery/WWP-iOS-0.100.28-229-*` 及 `.local-data/apple/{WWP-iOS-0.100.28-229,snapshot229*,fit229mactype.log,burst229b.log,burstAir229b.log}`，保留 187 和 228 恢复基线。首次用例等待超过累计窗口的 burst229.log 可归档。

### 2026-12-20 iOS 0.100.27（228，已签名）

长按加速期间收到音频中断或输出设备断开通知时立即丢弃临时倍速状态。iPhone 18 Pro 和 iPad Air M2 模拟器 testHoldDisconnect 均通过。加速中模拟设备断开，松手后仍暂停，手动恢复后 4 秒内均推进 4 秒。实际耳机与蓝牙切换待真机验证。macOS 类型检查、iOS Release 编译、签名与源码校验通过，未安装。

保留 `.local-data/delivery/WWP-iOS-0.100.27-228-*` 与 `.local-data/apple/{WWP-iOS-0.100.27-228,snapshot228*,disconnect228*,fit228mactype.log}`，保留 187 和 227 恢复基线。disconnectBefore* 诊断文件可归档。

228 签名后新增本地样片长按切后台回归，运行 `WWP_CAPTURE_HOLD=1 python3 apps/apple/test-interrupted-swipes.py <模拟器UUID> --hold-only`。iPhone 18 Pro 与 iPad Air M2 切换前截图均显示 2× 加速播放，返回后提示消失，恢复播放后 4 秒分别从 7 秒到 11 秒、6 秒到 10 秒。保留 `.local-data/apple/{holdcap228-*.log,hold-*.png}`，holdbg228 日志可归档。应用源码与签名快照一致。该用例不覆盖在线重连或重启恢复。

### 2026-12-20 iOS 0.100.26（227，已签名）

普通拖动时在时间上方提示“上移后左右微调”，进入精调后显示“精细定位”，同次手势回到常规速度后不重复引导。iPhone 18 Pro 和 iPad Air M2 模拟器 testHourScrubber 均通过，已查看两端普通和精调截图。macOS 类型检查、iOS Release 编译、两包签名和源文件校验通过。未覆盖实机。

当前交付保留 `.local-data/delivery/WWP-iOS-0.100.26-227-*`、`.local-data/apple/{WWP-iOS-0.100.26-227,snapshot227*,hint227*,fit227mactype.log}`。保留 187、226 恢复和升级基线，缩略图可归档。

### 2026-12-20 iOS 0.100.25（226，已签名）

进度条上移 48 点进入精细定位，退回到 32 点以内恢复普通速度。按位置增量微调，精调每点最多 0.1 秒，松手提交，取消时清除预览。testHourScrubber 通过普通拖动、暂停保持、跨小时布局和斜向精调，iPhone 18 Pro 模拟器落点 36:18，iPad Air 36:35。macOS 仅类型检查，未更新实机。

.local-data/apple/ 保留 fine226b.log、fineair226.log、WWP-iOS-0.100.25-226 和 snapshot226*。首次预览重置诊断 fine226.log 可归档。交付 .local-data/delivery/WWP-iOS-0.100.25-226-* 两个 IPA 和 Apple 源码已校验，保留 187 和 225 回退记录。

签名后扩展 `testHourScrubber`。开启自动隐藏，暂停时向前精调，恢复播放后反向精调并按住 6 秒。松手时进度条仍可见，预览消失，播放时间继续增加，闲置后控制栏隐藏并可点按唤回。iPhone 18 Pro 模拟器记录 36:18 → 24:05，iPad Air M2 模拟器记录 36:35 → 23:48。保留 `.local-data/apple/{backPhone226,backAir226}.log`，初次同向测试 idleFine226.log 可归档。

187 → 226 覆盖升级回归通过。iOS 27 的 iPhone 18 Pro 和 iPad Air M2 模拟器运行 `test-upgrade-resume.py --background-before-upgrade`，旧版退出播放并回主屏后覆盖安装。两端均从 00:07 免重新登录续播到 00:10，关闭播放器立即终止应用再启动仍为 00:10。主动退出账号重启后停在登录页。各签发一次测试登录、校验三次，无异常请求。保留 `.local-data/apple/upgrade226/{current.app,phonebg.log,airbg.log}` 和原 187 模拟器基线。使用本地测试服务，真实会员会话与实机覆盖尚待验证。

226 签名后补充了 iPhone 模拟器中断回归。进度条精调、画面横滑、亮度、音量四项中断和正常滑动共五项通过。精调被打断后保留原播放位置，下一次操作有效。同次播放可恢复静音前音量，重启后以当前模拟系统音量为准。应用源码与签名快照一致，仅更新测试。保留 `.local-data/apple/ints226b.log`，含旧音量断言的 `ints226.log` 可归档。系统媒体音量联动仍待真机验证。

### 2026-12-20 iOS 0.100.24（225，已签名）

失去短剧频道权限后，已标记的短剧冲突行显示通用标题和两端时间或移除状态，仍可选择保留哪一端。iPhone 18 Pro 模拟器 testRestrictedConflict 验证权限切换后片名、集名隐藏，采用站点进度后普通影片可见。testKeepLocalProgress 验证有权限时保留本机进度。macOS 仅类型检查。未更新真机，未部署接口。

.local-data/apple/ 保留 conf225b.log、keep225.log、WWP-iOS-0.100.24-225 和 snapshot225*。首轮同名样片诊断 conf225.log 可归档。交付 .local-data/delivery/WWP-iOS-0.100.24-225-* 两个 IPA 和 Apple 源码已校验，保留 187 和 224 回退记录。

### 2026-12-20 iOS 0.100.23（224，已签名）

进度快照增加可选 extraAssetKeys，随进度变更提交。接口只接受快照内的作品标记，旧客户端回写时保留仍在列表内的标记。仅用于显示筛选，不能授予播放权限。iOS 对站点列表及同步后首页和历史应用筛选。未标记的旧记录可能仍显示，进入短剧详情后可更新本地分集信息。未部署接口，线上站点尚不能依赖此字段。

iPhone 18 Pro 模拟器和本地服务分别验证上传标记、读入混合记录和兼容旧记录。旧记录打开详情后修正到第 27 集 4 秒。API 四项测试、TypeScript 检查和 macOS Swift 类型检查通过。未安装实机。保留 .local-data/apple/ 下 sync224.log、upload224.log、legacy224.log、progress224.log、WWP-iOS-0.100.23-224 和 snapshot224*。交付 .local-data/delivery/WWP-iOS-0.100.23-224-* 两个 IPA 和 Apple 源码已校验，接口源文件另在 apps/api/src/member-progress.ts。保留 187 和 223 回退记录，重复诊断可归档。

224 签名后扩展 testPairedHistory。以 WWP_SECOND_SIMULATOR 指向已启动的 Air 模拟器，主目标为 iPhone 18 Pro 模拟器。共用本地进度接口和同一个模拟会员 ID。iPhone 上传第 97 集，Air 以普通权限同步，不显示短剧卡片且不发起取址请求，重启恢复短剧权限后可见第 97 集。Air 改看第 96 集，iPhone 首页保留最新一张卡片，全部历史两集均在，续播第 96 集读到 5 秒。三次登录、四次检查，最终会话归零。保留 .local-data/apple/pair224b.log，未处理 iPad 更多菜单的首次诊断 pair224.log 可归档。应用源码与签名快照一致。

### 2026-12-20 iOS 0.100.22（223，已签名）

iOS 首页和历史列表在缺少 extras 浏览权限时隐藏已由本机分集记录标记的短剧，保留完整同步历史。单集文件也记录本机频道信息。旧版和异机同步中没有本地标记的条目仍可能显示，服务端继续负责授权。iPhone 18 Pro 模拟器 testBLShorts 使用本地会员与样片，第一集单文件和第 27 集合并文件各撤销和恢复一次权限。四次重启后核对频道、续播和集内位置，无权限时未请求播放地址。两个账号登录两次，检查六次，无异常请求。macOS 仅类型检查，无真机安装。

.local-data/apple/ 保留 bl223b.log、WWP-iOS-0.100.22-223、snapshot223*，首次只覆盖合并文件的 bl223.log 可归档。交付 .local-data/delivery/WWP-iOS-0.100.22-223-* 两个 IPA 和源码已校验，保留 187 和 222 回退记录。

### 2026-12-20 iOS 0.100.21（222，已签名）

播放器以屏幕实际回读值判断亮度是否已被外部调整，取消原来 1 个百分点的容差。系统自动调整同样会使原来的恢复操作失效。macOS 运行 python3 apps/apple/test-brightness.py，在模拟屏幕上复现 3 项失败，修复后 6 项通过。iPhone 18 Pro 模拟器 testRestoreBrightness 通过。真机控制中心与自动亮度待验证。macOS 应用仅类型检查，未更新实机。

.local-data/apple/ 保留 brightness222.log、light222.log、WWP-iOS-0.100.21-222、snapshot222*，测试构建诊断可归档。交付 .local-data/delivery/WWP-iOS-0.100.21-222-* 两个 IPA 和源码已校验，保留 187 和 221 回退记录。

222 签名后扩展 testBLShorts 的模拟会员登录和重启续播检查。iPhone 18 Pro 模拟器上第 27 集“湖心”退出后终止应用，重开自动恢复短剧频道、会员会话和续播条目。整段保存 16 秒，恢复播放后读到 20 秒。继续验证选集、跨文件连播和普通会员无短剧入口。两个账号共登录两次，会话检查三次，取片顺序匹配，无意外请求，退出后会话归零。保留 .local-data/apple/blrestart222.log，旧流程 bl222.log 可归档。应用源码与签名快照一致，未连接线上会员服务。

### 2026-12-20 iOS 0.100.20（221，已签名）

恢复或撤销音量前重读当前输出音量，若与上次确认值不符则清除旧操作。等待系统确认时保留 4 个百分点的容差，静音状态必须一致。非音量滑动时仍处理系统音量变化。iPhone 18 Pro 模拟器注入通知前的外部音量变化，旧版把 50% 写回 100%，修复后下次手势以 50% 起步。音量恢复、路由切换、撤销顺序等五项测试通过。真机音量键和耳机仍待验证，未覆盖安装。macOS 仅类型检查。

.local-data/apple/ 保留 vol221.log、WWP-iOS-0.100.20-221、snapshot221*，basevol221.log 为旧版失败对照，可归档。交付 .local-data/delivery/WWP-iOS-0.100.20-221-* 两个 IPA 和源码已校验，保留 187 和 220 回退记录。

### 2026-12-20 iOS 0.100.19（220，已签名）

铺满并保留画面底部时为双行字幕上移控制栏，窄横屏 22%，其他 20%，上限 220 点。iPhone 18 Pro 与 iPad Air 模拟器 testLiveCaptionFit 使用 dual220.mp4，横屏截图确认中英文两行可见，进度条可操作。固定留白不识别字幕内容。macOS 仅类型检查，未更新实机。

.local-data/apple/ 保留 dual219.srt、dual220.mp4、liveDual220.log、airliveDual220.log、liveDual220shots/bottom.png、airliveDual220shots/bottom.png、WWP-iOS-0.100.19-220 和 snapshot220*。首轮字体异常的 dual219.mp4 与对应日志截图可归档。交付 .local-data/delivery/WWP-iOS-0.100.19-220-* 两个 IPA 和源码已校验，保留 187 和 219 回退记录。

### 2026-12-20 iOS 0.100.18（219，已签名）

铺满且保留画面底部时，控制栏上移画面高度的 13.5%（最多 140 点），窄横屏避开侧栏。返回居中或原始比例恢复常规布局。iPhone 18 Pro 和 iPad Air 模拟器 testLiveCaptionFit 确认进度条可点击、切换前后高度变化和复位，横屏截图中单行硬字幕完整可见。多行和其他位置的硬字幕仍可能遮挡。macOS 仅类型检查，未更新实机。

.local-data/apple/ 保留 live219.log、airlive219.log、live219shots/bottom.png、airlive219shots/bottom.png、WWP-iOS-0.100.18-219 和 snapshot219*，重复缩略图可归档。交付 .local-data/delivery/WWP-iOS-0.100.18-219-* 两个 IPA 和源码已校验，保留 187 和 218 回退记录。

### 2026-12-20 iOS 0.100.17（218，已签名）

铺满时可在播放中的字幕菜单切换「保留画面底部」和「恢复居中铺满」，与播放帮助共用设置。testLiveCaptionFit 在 iPhone 18 Pro 和 iPad Air 模拟器使用 burn191.mp4，暂停后两次切换保持铺满。iPhone 横屏截图显示字幕移回屏内，iPad 该比例只裁左右，两种位置相同。底部进度条仍可能遮挡硬字幕，轻点隐藏。macOS 仅类型检查，实机未更新。

.local-data/apple/ 保留 live218.log、airlive218.log、live218shots、airlive218shots、WWP-iOS-0.100.17-218、snapshot218*。交付 .local-data/delivery/WWP-iOS-0.100.17-218-* 两个 IPA 和源码已校验，保留 187 和 217 回退记录，重复的缩略图可归档。

### 2026-12-20 iOS 0.100.16（217，已签名）

播放帮助新增「铺满时保留画面底部」，默认关闭。开启后将上下溢出的部分全部裁自顶部，不改变左右裁切或原始比例。iPhone 18 Pro 模拟器用 burn191.mp4 对比居中和底部对齐截图，后者完整保留样片底部硬字幕。iPad Air 模拟器捏合、窗口和画中画通过，iPhone 模拟器未提供画中画入口。macOS 仅类型检查。未覆盖实机。

.local-data/apple/ 保留 center217shots/fill.png、aligned217shots/fill.png、center217.log、aligned217.log、pin217.log、airpip217.log、WWP-iOS-0.100.16-217 和 snapshot217*。bottom217shots、bottom217.log、pip217.log 可归档。交付 .local-data/delivery/WWP-iOS-0.100.16-217-* 两个 IPA 和源码已校验，保留 187 和 216 回退记录。

### 2026-12-20 iOS 0.100.15（216，已签名）

隐藏工具栏时捏开放大仍提醒硬字幕可能被裁掉，捏合恢复后短暂显示原始比例提示，切换工具栏或锁定时清除。iPad Air 模拟器 testTabletPinch 覆盖窗口、全屏、锁定和隐藏工具栏。iPhone 18 Pro 模拟器 testBurnedCaptionFit 使用 burn191.mp4，横屏截图确认铺满裁掉底部硬字幕，恢复原始比例后整行可见。macOS 仅类型检查。未更新实机。

.local-data/apple/ 保留 pin216.log、burn216.log、burn216shots、WWP-iOS-0.100.15-216 和 snapshot216*。交付 .local-data/delivery/WWP-iOS-0.100.15-216-* 两个 IPA 和源码已校验。保留 187 和 215 回退记录，历史测试截图可归档。

### 2026-12-20 iOS 0.100.14（215，已签名）

本地和在线播放共用键盘与双击操作。空格暂停或继续，⌘← 和 ⌘→ 使用双击跳转秒数。iPad Air 模拟器 testPlaybackKeys 验证在线播放暂停、片头、15 秒快进、输入框方向键及 ⌘← 光标移动、取消后位置和继续播放。iPhone 18 Pro 模拟器 testDoubleTapInterval 回归触屏连击。macOS 仅类型检查，未安装真机。

.local-data/apple/ 保留 keys215c.log、touch215.log、WWP-iOS-0.100.14-215 和 snapshot215*。keys215.log 与 keys215b.log 可归档。交付 .local-data/delivery/WWP-iOS-0.100.14-215-* 两个 IPA 和源码已校验，保留 187、214 回退记录。

215 签名后在 iPad Air 模拟器追加 testLocalPlaybackKeys 和 testPlaybackKeys 锁定检查。两条用例均从暂停的 15 秒位置锁定，发送 ⌘← 和空格后解锁，位置保持不变。隐藏工具栏后 ⌘← 到片头、⌘→ 回到 15 秒，工具栏保持隐藏。保留 .local-data/apple/lockkeys215.log，应用源码与签名快照一致。

### 2026-12-20 iOS 0.100.13（214，已签名）

登录恢复收到 429 或 503 时按站点保存 Retry-After 截止时间。重启后继续倒计时，到期可手动恢复原会话。iPhone 与 Air 模拟器重启验证通过，iPhone 另测会话过期和双击暂停、快进、后退与恢复。首次双击测试未捕获短暂提示，签名后仅调整测试读取时机，应用源码与快照相同。

.local-data/apple/ 保留 hold219b.log、air219.log、expire219.log、tap219b.log、WWP-iOS-0.100.13-214、snapshot214*，hold219.log、tap219.log 可归档。交付 .local-data/delivery/WWP-iOS-0.100.13-214-* 两个 IPA 和源码已校验。保留 187 和 213 供回退比对。未覆盖实机。

187 → 214 模拟器升级复测。默认立即结束旧版时，两台显示 7 秒，安装前 iPhone 偏好只写到 3.902 秒，Air 无该记录，升级后分别显示 3 秒和立即播放。旧版未写入的数据无法补回。test-upgrade-resume.py 增加可选 --background-before-upgrade，先按 Home 再结束旧版，原有断言不变。该路径两台均核对运行版本，单次登录、7 秒续播、214 保存 10 秒后立即结束重开保持 10 秒、退出登录重开均通过。Air 重开前偏好为 8.008 秒，独立进度文件为 10.675 秒。建议旧版结束播放后先回主屏幕再更新。模拟器结果不保证旧版每次都写完。

.local-data/apple/upgrade214/ 保留 current.app、phonebg.log、airbg.log、physical.log，phone.log 和 air.log 为旧版失败对照，可随本轮记录归档。旧包沿用 upgrade187to200/build。只读核查三台实机仍为 187。新增测试选项在签名之后，应用源码未变。

214 签名后追加 iPhone 18 Pro 模拟器连续双击回归，应用源码未变。testDoubleTapInterval 暂停后连续三次后退至片头，再三次快进和一次后退停在 30 秒。testStalledDoubleTap 在 1:00:00 断流时连续三次快进、一次后退，每次 5 秒，验证提示和时钟均为 1:00:10，重新取址一次后恢复 1.25× 播放。blockedCount=4，pendingMedia=0。单独指定 testStalledDoubleTap 或 testStalledJump 时 test-online.mjs 自动启用断流及重定向校验。保留 .local-data/apple/burst215.log（214 构建）与 stallburst214b.log，未开启断流的首次诊断 stallburst214.log 可归档。

214 签名后增加 LibraryTests/testLocalDoubleTapRate 与 OnlineTests/testDoubleTapRate。iPhone 18 Pro、iPad Air 模拟器本地和 HTTP 测试片均验证双击暂停时进度保持，恢复后显示 2×，约 3.03 秒推进 6 秒。Air 使用改进的系统运行时间计时和完整时分秒解析。验证日志保留 .local-data/apple/rate214.log 和 rateair214.log。未改动播放器。

### 2026-12-20 iOS 0.100.12（213，已签名）

iOS 自动恢复登录超过 5 秒显示等待时长，保留取消按钮的布局位置。iPhone 18 Pro 和 iPad Air 模拟器 testCancelRestore 验证提示递增、取消按钮高度至少 44 点且位置不变、取消中断原请求、重试重置计时并恢复同一账号。两次均只提交一次凭据。macOS 类型检查通过。真实站点和真机未验证。

.local-data/apple/ 保留 cold218c.log、air218.log、WWP-iOS-0.100.12-213、snapshot213*，cold218.log、cold218b.log 及其截图可归档。交付 .local-data/delivery/WWP-iOS-0.100.12-213-* 两个 IPA 和源码已校验。保留 187、212 供恢复。未安装。

### 2026-12-20 iOS 0.100.11（212，已签名）

iOS 登录与恢复登录在收到 429 或 503 的有效 Retry-After 后共享站点等待期限，限当前进程。倒计时结束后可手动重试恢复。两个模拟器 testRestoreCooldown 验证连续两次等待（秒数和 HTTP 日期）、一次凭据提交、四次状态确认，未提前重试。iPhone testPasscodeConfirmation 验证 503 等待 30 秒后保留通行码，随后 24 秒延迟确认成功。macOS 类型检查通过。未安装到真机。

.local-data/apple/ 保留 restore217b.log、air217.log、pass217b.log、WWP-iOS-0.100.11-212、snapshot212*，复现日志 restore217.log 和旧测试预期 pass217.log 可归档。交付 .local-data/delivery/WWP-iOS-0.100.11-212-* 两个 IPA、源码及测试补丁已校验。解压源码后执行 `patch -p1 < /path/to/WWP-iOS-0.100.11-212-test.patch` 更新通行码测试的等待断言和服务时限检查。应用源码一致。保留 187、211 供恢复。

### 2026-12-20 iOS 0.100.10（211，已签名）

本地播放列表与时间书签在辅助字号下放宽面板并限制到 accessibility1，窄竖屏隐藏封面，片名最多两行，横屏保留封面并收紧边距。iPhone 13 mini 模拟器最大辅助字号 testAccessibleLocalControls 验证书签添加和横屏换片，截图核对片名、时长、书签。常规字号 testBookmarks、testLocalQueue 通过。macOS 类型检查通过。未在实体设备验证。

使用 test-upgrade-resume.py 对 iPhone 18 Pro 和 iPad Air 模拟器执行 187 → 211 覆盖安装，核对两个实际运行版本。模拟会员均只登录一次，旧版保存的 7 秒进度在升级后仍为 7 秒。续播至 10 秒后立即结束应用，重开均恢复 10 秒。iPad Air 的偏好文件当时仅 7.997 秒，进度文件为 10.642 秒。主动退出再重启仍在登录页。保留 .local-data/apple/upgrade187to200/build 下 187 模拟器应用及 upgrade211/ 下 current.app、phone.log、air.log、devices.log。只读检查实机为两台 iPhone 与 iPad Air 187，iPad mini 177，并未升级。

.local-data/apple/ 保留 local215c*、localReg215.log、WWP-iOS-0.100.10-211、snapshot211*，local215.log、local215shots、local215b* 可归档。交付 .local-data/delivery/WWP-iOS-0.100.10-211-* 两个 IPA 和源码已校验。保留 187、210 供恢复。未安装。

### 2026-12-20 iOS 0.100.9（210，已签名）

辅助字号下，播放时间与总时长移至滑轨上方，固定尺寸工具栏限制字号以避免按钮重叠。iOS 27 的 iPhone 13 mini 模拟器 testLargeTextScrubber 使用最大辅助字号，竖屏滑轨从 81 点增至 235 点，横屏 572 点。核对截图、中点和四分之一处跳转。常规字号 testHourScrubber 跨小时仍为 126.3 点，保持暂停。macOS 类型检查通过。未实测真机和本地片库。

本机 CoreSimulator 新增 WWP Compact（约 2.2 GiB，已关机，保留供小屏回归）。.local-data/apple/ 保留 compact214b*、compact214normal.log、WWP-iOS-0.100.9-210、snapshot210*，compact214.log 和 compact214shots 可归档。交付 .local-data/delivery/WWP-iOS-0.100.9-210-* 两个 IPA 和源码均已校验。保留 187、209 供恢复。未安装。

### 2026-12-20 iOS 0.100.8（209，已签名）

合并短剧进度条新增分集刻度，距两端或前一刻度不足 7 点时省略，保持连续拖动。辅助功能值包含集数、集内和整段时间。iPhone 18 Pro 和 iPad Air 模拟器 testChapterSwipe 通过，截图显示 11.5 秒处分界，系统辅助功能值均为“第 97 集 · 00:06，整段 00:18”。验证反向拖动、撤销、历史续播。macOS 类型检查通过。未在真机验证 VoiceOver 语音和真实站点。

.local-data/apple/ 保留 mark213* 日志和截图、WWP-iOS-0.100.8-209、snapshot209*，chapter212air.log 可归档。交付 .local-data/delivery/WWP-iOS-0.100.8-209-* 两个 IPA 和源码已校验。保留 187、208 供恢复。未安装。

### 2026-12-20 iOS 0.100.7（208，已签名）

底栏按总时长预留当前时间宽度。手指拖动进度条时在上方放大显示目标时间，有短剧章节时附集内位置。testHourScrubber 模拟暂停后跳至 1:00:05，拖至中间停留六秒后松手。207 的 iPhone 进度条起点移动约 11.3 点，208 的 iPhone 18 Pro 和 iPad Air 模拟器跨小时前后起点和宽度均一致，截图确认预览和进度条分离，松手后保持暂停。macOS 类型检查通过。真机待验。

208 签名后扩展 testChapterSwipe。本地模拟 BL 会员在 iPhone 18 Pro 与 iPad Air 模拟器暂停合并短剧，拖动期间截图均显示第 97 集 00:06、整段 00:18，松手后一致。拖回第 96 集后继续验证横滑、撤销、历史续播。两次完整测试均只取址两次，分别用于首次播放和历史续播。iPadOS 的退出登录可在更多菜单中。保留 .local-data/apple/ 下 chapter212.log、chapter212retry.log、chapter212*.png，初次退出测试失败的 chapter212air.log 可归档。

.local-data/apple/ 保留 clock211c*、clock211air* 日志和截图、WWP-iOS-0.100.7-208、snapshot208*，clock211.log、clock211b* 可归档。交付 .local-data/delivery/WWP-iOS-0.100.7-208-* 两个 IPA 和源码已校验，保留 187、207 供恢复。未安装。

### 2026-12-20 iOS 0.100.6（207，已签名）

时间输入框提交回调只弱引用 AVPlayerItem，防止界面退出后旧影片仍占用网络请求。运行 test-online.mjs 指定 -only-testing:WWPUITests/OnlineTests/testExitPendingSeek 自动开启本地断流和重定向测试。输入 1:00:00，在等待数据时连续双击到 1:00:10，关闭后立即点续播。206 在 iPhone 和 iPad Air 模拟器重新取址时各有两条旧请求。修复后两者均为零，详情页保留 1:00:10，新会话从该处继续且保持 1.25×，无旧会话重试。iPad Air 额外验证不再访问旧地址。macOS 类型检查通过，线上站点与真机未验证。

207 签名后补测断流横滑，使用工作树 test-online.mjs 和 OnlineTests.swift。iPhone 18 Pro 与 iPad Air 模拟器分别通过 testExitPendingSwipe 和 testUndoPendingSwipe。从 1:00:10 左滑至 1:00:04，撤销仍可用时退出保存 1:00:04，先撤销再退出保存 1:00:10。四次重新取址均无旧请求挂起，新会话保留 1.25×，未访问旧地址。日志在 .local-data/apple/ 的 swipe210.log、undo210.log、undo210phone.log、swipe210air.log。应用源码与 207 签名快照一致。

.local-data/apple/ 保留 weak209.log、release209.log、WWP-iOS-0.100.6-207、snapshot207*，exit209*、probe209*、trace209*、tree209* 为诊断归档候选。交付 .local-data/delivery/WWP-iOS-0.100.6-207-* 两个 IPA 和源码已校验，保留 187、206 供恢复。未安装。

### 2026-12-20 iOS 0.100.5（206，已签名）

iOS 时间输入期间暂时暂停，播放时钟到达目标时若数据尚未载入，保留重试位置。时间跳转事件和后续定时检查均确认加载范围。使用 WWP_STALLED_JUMP=1 WWP_REDIRECT_CHECK=1 模拟断流，iPhone testStalledDoubleTap 从 1:00:00 连续双击 +5、+5、−5、+5，iPad Air testStalledJump 直接跳至 1:00:10。两个模拟器均自动重新取址一次，从 1:00:10 继续，保留 1.25×，无挂起请求。iPhone testPausedNativeScrubber 与 macOS 类型检查通过。真实站点与实机未测。

.local-data/apple/ 保留 stall208c.log、air208.log、paused208.log、WWP-iOS-0.100.5-206、snapshot206*，复现及中间验证 stall208.log、stall208b.log 可归档。交付 .local-data/delivery/WWP-iOS-0.100.5-206-* 两个 IPA 和源码已校验。保留 187 和 205 供恢复。未安装。

### 2026-12-20 iOS 0.100.4（205，已签名）

iOS 横滑保留 20 点取消范围，在 20 至 32 点之间从零连续增加跳转量，32 点以上沿用原曲线。iPhone 18 Pro 和 iPad Air 模拟器 testLongSwipe 使用一小时测试片，双向 23 点预览均小于一秒，十分之一屏约 6 秒、半屏约 90 秒，取消、跳转输入、短片续播越界处理通过。macOS 类型检查通过。真机未安装。

.local-data/apple/ 保留 fine207b.log、fine207air.log、WWP-iOS-0.100.4-205、snapshot205*，帮助页首次查找失败的 fine207.log 可归档。.local-data/delivery/WWP-iOS-0.100.4-205-* 包含两个 IPA、源码及测试补丁，均已校验。从源码包复测前在解压目录执行 `patch -p1 < /path/to/WWP-iOS-0.100.4-205-test.patch`，仅补上滚动查找帮助条目，应用源码无差异。保留 187 和 204 供恢复。

### 2026-12-20 iOS 0.100.3（204，已签名）

iOS 在线连续播放约每三秒保存一次进度，保留每秒更新时间、切章检查和关闭、后台保存。异常中止可能损失最近几秒。iPhone 模拟器 testProgressCadence 播放同一测试片段，排除启动时的旧文件后，203 和 204 的进度文件修改次数分别为 13 和 5，204 关闭及重启均为 00:13。iPad Air 模拟器 testImmediateResume 两次重启分别保留 00:04 和 00:09。macOS 类型检查通过。未安装到真机。

204 签名后补充 testBackgroundResume，应用源码与签名快照一致。模拟站点下 iPhone 18 Pro 和 iPad Air 按 Home 前显示 12 秒，确认后台后由 XCTest 终止并重启，均自动恢复登录、显示 14 秒。iPhone 进度文件最后两次为 13.845、14.514 秒。正常关闭路径 testProgressCadence 复测为 13 秒。日志在 .local-data/apple/ 的 bg205.log、cadence205phone.log、cadence/bench205phone.txt、normal205.log。205 为测试批次，未生成新版安装包。未覆盖进程在进入后台前崩溃的情形。

204 补测倍速（模拟站点）。iPhone testCustomHoldSpeed 从 3× 长按到 4×，松手后 5 秒推进 15 秒。暂停时长按保持暂停，双击继续后 4 秒推进 12 秒。iPad Air testLockedNextEpisode 锁定控制后自动进入第二集，解锁后显示 2×，4 秒推进 8 秒。保留 .local-data/apple/hold206.log、lock206b.log，首轮 lock206.log 取样过晚已到片尾，可归档。仅更新 UI 测试，应用源码与 204 快照一致。

.local-data/apple/ 保留 cadence/、cadence203b.log、cadence204.log、rapid204.log、WWP-iOS-0.100.3-204、snapshot204*。首次监测的 cadence203.log 可归档。.local-data/delivery/WWP-iOS-0.100.3-204-* 两个 IPA 和源码已校验，保留 187 和 203 供恢复。

### 2026-12-20 iOS 0.100.2（203，已签名）

iOS 进度文件同时保存同步开关、上次确认的站点记录和待删项。旧文件没有这些字段时继续使用原偏好设置。模拟站点将 5 秒更新为 9 秒，同时本机清除。重启后仍可选择。iPhone 模拟器 testSyncedRemoval 选择保留本机，站点一次写入后为空。iPad Air 模拟器 testKeepRemoteRemoval 选择使用站点，恢复 9 秒且零写入。两者均验证关闭同步后立即重启仍关闭，无额外同步请求。macOS 完成类型检查。生产账号与真机未测。

.local-data/apple/ 下保留 localoff203.log、remoteoff203.log、WWP-iOS-0.100.2-203、snapshot203*，早期 sync203.log、syncremote203.log 可归档。交付 .local-data/delivery/WWP-iOS-0.100.2-203-* 两个 IPA 和源码已校验。保留 187 和 202 供恢复。未安装。

### 2026-12-20 iOS 0.100.1（202，已签名）

删除本机续播记录时等待进度队列写完。iPhone 18 Pro 和 iPad Air 模拟器 testProgressRemoval 通过。同站点用两个测试会员按 A、B、A 登录，B 不显示 A 的续播卡片，详情页显示立即播放。切回 A 后可见原记录，手动清除和双击到片尾后分别立即重启，均无续播记录。未启用站点进度同步。生产账号与真机待验。

.local-data/apple/ 下保留 remove202.log、remove202air.log、WWP-iOS-0.100.1-202 和 snapshot202*。交付 .local-data/delivery/WWP-iOS-0.100.1-202-* 两个 IPA 及源码校验通过。保留 187、201 供恢复。未安装。

### 2026-12-20 iOS 0.100.0（201，已签名）

旧版退出时的续播回退已复现。iPad Air 模拟器 187 显示 7 秒，结束进程后、覆盖 200 后启动前的偏好文件均为 2.899 秒，恢复时显示 2 秒。另一轮 200 显示 6 秒后立即终止，偏好文件没有新样片进度，升级 201 后无续播入口。旧版尚未写入的部分无法追回。测试服务已调整为升级前后使用相同长样片。

201 在 iOS Application Support/PlaybackProgress 按站点和会员分别保存最近 50 项及分集位置，串行队列原子替换，退出播放或离开活跃状态时等待队列写完。兼容旧偏好数据。iPad Air 模拟器另一次 187 → 201 验证在两版应用内读到版本号，7 秒续播、10 秒立即重启后进度保留。iPhone 模拟器 201 两次立即重启分别保持 4 秒、9 秒。均使用 HTTP 测试账号，真机和生产片源待验。

.local-data/apple/ 保留 upgrade187to200/sameMediaAir.log、upgrade201/{air.log,from187air.log,current.app}、immediate201.log、WWP-iOS-0.100.0-201、snapshot201*。probeAir.log 为异长样片诊断，可归档。.local-data/delivery/WWP-iOS-0.100.0-201-* 两个签名包和源码校验通过，保留 187 和 200 恢复资料。未安装。

### 2026-12-20 iOS 187 覆盖至 200

在 macOS 上用专用、已启动的 iOS 测试模拟器，从仓库根目录执行 `python3 apps/apple/test-upgrade-resume.py <模拟器UDID> <旧版模拟器.app> <新版模拟器.app>`。使用独立于常规测试构建目录的两个 Debug 应用，脚本会覆盖该模拟器的 WWP，使用本机 HTTP 测试会员，前后两次读取安装版本。仅限测试模拟器。打包前跨版本验证可复用此命令，后续源码快照包含该脚本。

原流程由 XCUIApplication.launch() 启动，安装后回读 187 但应用内显示 200，phone.log 和 air.log 不能证明跨版升级。versionPhone.log 记录该误判。改用 simctl launch 外部启动，测试在登录前及升级退出重启后均从应用内核实构建号。

.local-data/apple/upgrade187to200/ 保留 compile.log、两个模拟器应用及 realPhone.log、realAir.log、repeatAir.log。187 来自旧版源码快照，200 来自对应模拟器构建。iPhone 18 Pro 和 iPad Air 复测应用内确认 187 → 200，各一次登录、两次确认，续播入口保持 7 秒，分别推进至 10 秒与 9 秒，退出后重启未恢复登录。iPad Air 首轮在 187 显示 7 秒后立即终止，覆盖后读到 4 秒，严格断言失败，原样重测通过，原因未明，不保证强制结束进程后逐秒一致。保留 airCheck.png、airThumb.png、airSample.txt 供调查，早期构建缓存可归档。未覆盖真机，生产账号过期和真实媒体未测。

### 2026-12-20 iOS 0.99.100（200，已签名）

iOS 未锁定时缓冲达到 8 秒唤回工具栏，失败时显示返回入口。缓冲秒数与提示分行，立即重连居中。HTTP 样片断流测试中，iPhone 模拟器 testHiddenReconnect 从 12 秒手动重连后推进至 15 秒，iPad Air 模拟器 testLockedBufferFailure 验证锁定后失败解锁、从 12 秒重试推进至 16 秒。macOS 共享提示通过类型检查，界面和真实会员片源待验。

保留 .local-data/apple/ 下 hide200b.log、hide200bshots、lockfail200.log、WWP-iOS-0.99.100-200、snapshot200*，hide200.log 与 hide200shots 可归档。.local-data/delivery/WWP-iOS-0.99.100-200-* 两个签名包及源码已校验。保留 187 和 199 恢复资料。未安装。

### 2026-12-20 iOS 0.99.99（199，已签名）

连播在旧影片结束时记录防误触锁，下一集准备好后恢复。退出、失败或中断清除待恢复状态。iPhone 18 Pro 模拟器 testLockedNextEpisode 和 testLockedQueue 验证在线与本地自然结束后继续锁定，解锁后能正常操作。iPad Air 模拟器 testLockedBufferFailure 在调整结束通知处理之前通过，锁定缓冲失败后可从 12 秒重试。真实会员片源、真机待验。

.local-data/apple/ 下保留 lock199c.log、local199b.log、lockfail199.log、WWP-iOS-0.99.99-199 和 snapshot199*，初测 lock199.log、lock199b.log、local199.log 可归档。交付 .local-data/delivery/WWP-iOS-0.99.99-199-* 两个 IPA 和源码校验通过，保留 187 与 198 恢复资料。未安装。

### 2026-12-20 iOS 0.99.98（198，已签名）

同一次在线播放切集保留铺满和 iPad 小窗，退出后恢复默认全屏和原始比例。切换本地影片恢复原始比例。裁切提示仅在手动进入铺满时出现。iPhone 18 Pro 与 iPad Air 模拟器用 HTTP 样片通过 testTapEndAuto，iPad Air 通过 testTapEndManual 验证返回详情再开第二集重置显示，iPhone 通过本地 testPhoneFit。真机及会员片源待验。

.local-data/apple/ 下保留 display198.log、display198air.log、reset198air.log、fit198.log、WWP-iOS-0.99.98-198、snapshot198*。交付 .local-data/delivery/WWP-iOS-0.99.98-198-* 两个 IPA 和源码已校验，保留 187 与 197 恢复资料，未安装。

### 2026-12-20 iOS 0.99.97（197，已签名）

修复 iPhone 用按钮切到横屏、自动连播时第二集回竖屏。方向由整段播放管理。iPhone 18 Pro 模拟器用 HTTP 样片复现后通过 testTapEndAuto、testTapEndManual 和本地 testPhoneRotation。连播时第二集保持横屏，最后退出恢复竖屏。关闭连播时第一集结束回详情就恢复。真机方向锁与真实片源待验。

保留 .local-data/apple/ 下 chain197.log（复现）、chain197b.log、manual197.log、local197.log、WWP-iOS-0.99.97-197、snapshot197*，.local-data/delivery/WWP-iOS-0.99.97-197-* 两个签名包及源码校验通过。保留 187 和 196 恢复资料。未安装。

### 2026-12-20 iOS 0.99.96（196，已签名）

播放帮助可设置左右双击跳转 1、5、10、15、30 秒，默认 1 秒。中间双击仍暂停或继续。到达边界时提示片头或片尾。在线时钟立即显示跳转目标。iPhone 模拟器验证重启保留 10 秒选项、15 秒模式下重复回片头、四次快进至 01:00 再退至 00:45。iPad Air 模拟器验证默认 1 秒。HTTP 样片每轮取片一次。随后补测播放中双击右侧 30 秒越过 24 秒样片片尾。iPhone 18 Pro 模拟器 testTapEndAuto 开启连播后自动进入第二集，iPad Air 模拟器 testTapEndManual 关闭连播后返回详情，手动点下一集继续。末集结束均无下一集或重新开始按钮。两轮各按顺序授权并读取两集，均无重复取片或残留会话。应用源码与 196 快照一致。保留 .local-data/apple/end197c.log 和 end197air.log，最初的浏览权限测试日志 end197.log、end197b.log 可归档。实际会员片源及真机待验。

保留 .local-data/apple/ 下 pref196.log、skip196d.log、skip196air.log、WWP-iOS-0.99.96-196 和 snapshot196*。早期 skip196 至 skip196c 日志可归档。交付 .local-data/delivery/WWP-iOS-0.99.96-196-* 两个签名包和源码校验通过。保留 187 和 195 恢复资料。未安装。

### 2026-12-20 长按移动回归

应用源码与 195 快照一致。新增 testHoldDrift 覆盖按住两秒后横移、左侧下移、右侧下移，再保持两秒。iPhone 18 Pro 和 iPad Air 模拟器上 HTTP 样片分别推进 9/8/9 和 9/7/9 秒，松手未见滑动提示，恢复常速，下一次独立横滑成功快进。每轮取片一次，登出无残余会话。系统实际音量和亮度需真机验证。保留 .local-data/apple/drift196phone.log、drift196air.log，初测 drift196.log 可归档。196 为测试批次。

### 2026-12-20 iOS 0.99.95（195，已签名）

播放帮助可设置长按倍速为 1.5、2、3、4，默认 2。按住 0.4 秒后临时提速，松手恢复，当前更快时不降速，不支持高速的媒体最高 2 倍。iPhone 18 Pro 模拟器 testCustomHoldSpeed 和 testHoldRatePreference 验证 4 倍及重启保留选项，iPad Air 模拟器 testHoldSpeed 验证 2 倍。两次 HTTP 样片各取片一次。真实会员片源和设备待验。

.local-data/apple/hold195.log、hold195air.log、pref195b.log 记录验证。保留 WWP-iOS-0.99.95-195 和 snapshot195*、.local-data/delivery/WWP-iOS-0.99.95-195-* 两个签名包及源码，pref195.log 为归档候选。保留 187 和 194 恢复资料。未安装。

### 2026-12-20 iOS 0.99.94（194，已签名）

iPhone 播放器锁键下方增加旋转按钮，通过所在 UIWindowScene 请求横竖屏切换。使用按钮后退出播放请求恢复首次点击前的横竖方向。iPad 保持原有小窗和全屏。iPhone 18 Pro 模拟器通过 testPhoneRotation 和 testRotateStream，包含锁定隐藏、辅助标签、退出恢复、HTTP 样片进度继续和单次取片。系统竖排方向锁定及实际会员播放待真机验证。

.local-data/apple/rotate194f.log、rotstream194.log 及同名 shots 目录保留测试证据。保留 WWP-iOS-0.99.94-194 和 snapshot194*、.local-data/delivery/WWP-iOS-0.99.94-194-* 的两个签名包及源码。早期 rotate194 至 rotate194e 日志与截图列为归档候选。保留 187 和 193 恢复资料。未安装。

### 2026-12-20 iOS 0.99.93（193，已签名）

播放帮助可开启播放期间 5 秒无操作隐藏工具栏，默认关闭。轻点唤回。锁定、暂停、缓冲、VoiceOver 或弹出菜单时暂停计时。在线与本地共用。192 的本地模拟器测试覆盖 iPhone 暂停、时间跳转、轻点唤回和倍速菜单，iPad Air 暂停、跳转、唤回及帮助页三个入口。帮助测试改为分段滚动后通过。193 收入测试修订，播放器源码未变。后续新增 testIdleVideo，使用与 193 快照一致的应用源码在 iPhone 18 Pro 和 iPad Air 模拟器通过本机 HTTP 视频测试。自动隐藏后双击暂停、前后跳一秒、恢复播放和轻点唤回均通过，每次测试请求一次影片授权，发生媒体分段读取，退出登录后会话清零。证据为 .local-data/apple/online194{phone,air}.log 和同名 shots 目录，194 为测试批次。真实会员片源与真机交互待验。

.local-data/apple/ 下保留 auto192.log、menu192.log、air192.log、help192.log 和 WWP-iOS-0.99.93-193、snapshot193*。交付在 .local-data/delivery/WWP-iOS-0.99.93-193-*，两个 IPA 与源码已校验。192 未签名构建列为归档候选，保留 187 与 191 恢复资料。未安装。

### 2026-12-20 iOS 0.99.91（191，已签名）

iPhone 新增右上角铺满按钮和双指缩放。默认原始比例，铺满时短暂提示硬字幕可能被裁。iPhone 模拟器横屏截图验证铺满可覆盖屏幕宽度，恢复后硬字幕完整可见。iPad Air 复测小窗缩放和锁定防误触。未覆盖实机。

.local-data/apple/fit191phone.log、burnhint191phone.log 和 pinchair191.log 记录测试。以 scene1.mp4 加底部文字生成 burn191.mp4，用 WWP_FIT_SAMPLE 指定绝对路径运行 testBurnedCaptionFit。fit191phoneshots 和 burn191phoneshots 为截图。snapshot191*、WWP-iOS-0.99.91-191/ 为构建与验证材料。交付见 .local-data/delivery/WWP-iOS-0.99.91-191-* 和 SHA256SUMS。保留 190 和实机版本 187 供回退。

### 2026-12-20 iOS 0.99.90（190，已签名）

iOS 使用 AVPlayerLayer，系统支持时可在底栏主动启动画中画。退出立即释放控制器，普通切后台暂停。MobileInfo.plist 引入 audio 后台模式并纳入源码快照。iPad Air 模拟器在线样片两次验证，最终测试按 Home 后进度从 3 秒到 9 秒，仅取址一次，退出画中画再按 Home 无浮窗，回到应用保持暂停。iPhone 模拟器报告系统不支持，已验证不显示入口及滑动回归。真实设备、AirPlay 和实际片源待验证。自绘软字幕不在系统浮窗中。

验收见 .local-data/apple/pipfinal190air.log、pipfinal190shots/、pipfallback190phone.log。其余 pip*190* 诊断截图及日志供归档。snapshot190* 和 WWP-iOS-0.99.90-190/ 为构建和签名记录，交付见 .local-data/delivery/WWP-iOS-0.99.90-190-* 及 SHA256SUMS。保留实机 187 和 189 供回退。

### 2026-12-20 iOS 0.99.89（189，已签名）

iPhone、iPad 本地和在线播放器改用统一底栏，包含播放、时间、拖动定位和 AirPlay 入口。轻点收起和显示整套控件，双击和长按仍可用。系统画中画仍关闭。iPhone 模拟器 testDoubleTapVideo、testHoldSpeed 通过，iPad Air 在线 testNativeScrubber、横屏、进度条边缘测试通过。iPad 本地 testVideoSwipes 首次快速切回全屏时按钮文本未及时改变，单独重跑通过，待实机观察。真实 AirPlay 未测。

.local-data/apple/final189phone.log、unified189air.log、hold189phone.log、regair189.log、aircheck189.log 为验收记录。其余 189 试验日志、截图和附件可归档。snapshot189*、WWP-iOS-0.99.89-189/ 为构建和签名材料，交付见 .local-data/delivery/WWP-iOS-0.99.89-189-* 和 SHA256SUMS。保留 187 实机基线和 188 供回退。

### 2026-12-20 iOS 0.99.88（188，已签名）

iOS 在线和本地视频支持中间双击暂停和继续、左右双击后退和快进一秒。长按 0.4 秒后临时以 2 倍播放，松手恢复，原速达到 2 倍时不降速。片源支持快速播放时提供 3、4、8 倍。iPhone 模拟器按住五秒推进九秒、选择三倍后三秒推进九秒。iPhone 与 iPad Air 双击暂停、逐秒调整和恢复通过。iPad Air 复测缩放、滑动、锁定和倍速。高速音频和不同真实片源待实机验证。

.local-data/apple/holdfix188phone.log、tap188phone.log、tap188air.log、swipes188.log 为验收记录。hold188shots 和 hold188phone.log 为诊断材料。snapshot188*、WWP-iOS-0.99.88-188/ 为构建和签名验证材料，交付见 .local-data/delivery/WWP-iOS-0.99.88-188-* 和 SHA256SUMS。保留实机 187 供回退。

### 2026-12-20 iOS 0.99.87（187，三台真机已安装）

自动恢复期间隐藏登录表单，支持取消和重试。iPhone、iPad Air 模拟器回归通过。iPhone 15 Pro、iPhone 18 Pro Max 和 iPad Air M2 覆盖安装并回读 187。首次升级仍需登录。记录见 .local-data/apple/cancel187air.log、login187phone.log、install187-*.log、snapshot187*、WWP-iOS-0.99.87-187/。交付见 .local-data/delivery/WWP-iOS-0.99.87-187-* 和 SHA256SUMS。保留 182 供实机回退。

### 2026-12-20 iOS 0.99.86（186，已签名）

刷新观看权限后核对身份，保存服务端续期的登录会话。iPhone 模拟器 testRenewedLogin 使用初始 15 秒、刷新后 3600 秒的本地会话。刷新后结束进程，等待 16 秒再启动，185 未能恢复，186 自动进入片库。一次登录、三次身份确认，退出后无残留会话。

验证见 .local-data/apple/renew186phone.log 和 renewfix186phone.log。snapshot186*、WWP-iOS-0.99.86-186/ 为构建和签名记录，交付见 .local-data/delivery/WWP-iOS-0.99.86-186-* 和 SHA256SUMS。保留 185 供回退，未覆盖实机。

### 2026-12-20 iOS 0.99.85（185，已签名）

iPad 播放时双指张开铺满，捏合恢复原始比例，锁定时禁用。iPad Air 模拟器本地 testTabletPinch、testVideoSwipes 和在线样片 testNativeScrubber 通过。缩放和切换小窗时进度从 30:56 走到 31:01，服务端确认仅一次取址。未更新实机。

.local-data/apple/swipes185.log、online185air.log 记录验收，pinch185.log 和 small185.log 为调试记录。snapshot185*、WWP-iOS-0.99.85-185/ 为构建和签名验证材料，交付见 .local-data/delivery/WWP-iOS-0.99.85-185-* 和 SHA256SUMS。保留 184 供回退。

### 2026-12-20 iOS 0.99.84（184，已签名）

iPhone 模拟器在 183 登录后结束进程，使用 simctl install 覆盖为 184。testPersistentLogin 的 TEST_RUNNER_WWP_UPGRADE_VERSION 设为 0.99.84，出现 WWP ready for simulator upgrade 后十秒内安装。安装前后读取应用 Info.plist 分别为 183 和 184，恢复片库后退出并核对应用内版本，再启动仍为退出状态。测试站点仅一次登录、两次确认。iPad Air 模拟器 testCancelRestore 验证延迟十五秒时可取消、重试并恢复会话。实机仍停留在 182，首次升级仍需登录。

.local-data/apple/upgrade184phone.log、cancel184air.log 为验证记录，upgrade184/ 为模拟器升级测试构建，可供归档。snapshot184*、WWP-iOS-0.99.84-184/ 为签名构建和验证记录。交付见 .local-data/delivery/WWP-iOS-0.99.84-184-* 和 SHA256SUMS。保留 183 作为升级基线，182 供实机回退。

### 2026-12-20 iOS 0.99.83（183，已签名）

本机钥匙串按站点保存带到期时间的会话，不保存密码、通行码。启动时重新确认会员身份，暂时失败可重试。退出、显式切站或确认过期时清除本机登录。182 的内存会话无法迁移，第一次进入 183 仍要登录。未覆盖实机，真实更新保留登录待后续版本实测。

.local-data/apple/login183phone.log 记录 iPhone 模拟器登录、重启恢复、退出后重启无登录，一次登录两次确认。expiry183air.log 记录 iPad Air 模拟器 503 重试成功及 401 后再启动不使用旧会话，一次登录四次确认。构建及校验记录 snapshot183*、WWP-iOS-0.99.83-183/。交付包及源码见 .local-data/delivery/WWP-iOS-0.99.83-183-* 和 SHA256SUMS。保留 182 供回退。

### 2026-12-20 iOS 0.99.82（182，三台真机安装）

等待取址时进入后台，回来后须点击播放。iPhone 模拟器 testBackgroundGrant 在延迟 7.5 秒的本地服务上验证，回到前台等待两秒进度仍为零，点击后推进，只取址一次。修复前后日志见 .local-data/apple/bg182phone.log 和 bgfix182phone.log。构建记录 snapshot182*、WWP-iOS-0.99.82-182/，安装回读 install182-*.log。交付见 .local-data/delivery/WWP-iOS-0.99.82-182-* 和 SHA256SUMS。iPhone 15 Pro、iPhone 18 Pro Max 和 iPad Air 11 英寸 M2 均已回读 182，未自动启动。系统音量、耳机切换及实际片源待实机试用。保留 181 和上次实机版本 177 供回退。

### 2026-12-20 iOS 0.99.81（181，已签名）

音量滑动开始时记录当前输出，继续写入、结束和恢复音量时核对，输出改变即作废。iPhone 模拟器 testVolumeRouteChange 模拟滑动途中耳机切换到 50% 的扬声器，未发送通知，新滑动可撤销到 50%。testAudioDisconnect 验证暂停和手动恢复。iPad Air 在线样片 testUndoVolume 通过。真实耳机和系统音量仍待设备验证。

本地验证见 .local-data/apple/route181phone.log、undo181air.log、snapshot181*、WWP-iOS-0.99.81-181/。交付见 .local-data/delivery/WWP-iOS-0.99.81-181-* 及 SHA256SUMS。两个 IPA 和源码校验通过，覆盖四台设备。保留 180 供回退。

### 2026-12-20 iOS 0.99.80（180，已签名）

右侧滑动通过 MPVolumeView 内部 UISlider 请求调节媒体音量，读取 AVAudioSession.outputVolume，不再加载 WWP 独立音量。切换输出时清除旧恢复值。内部视图结构可能改变，找不到滑杆或回读不符时提示用音量键。模拟器 Debug UI 测试使用进程内测试滑杆，不能证明真实设备写入成功。待实机低音量验证扬声器、耳机切换、实体键和控制中心同步，确认启动不写音量。

.local-data/apple/volume180phone.log 记录手势、静音恢复及重启，volume180air.log 包含恢复通过及首次提示超时，修复后见 fallback180air.log。undo180phone.log 记录在线撤销与重播。snapshot180*、WWP-iOS-0.99.80-180/ 为构建与校验材料，.local-data/delivery/WWP-iOS-0.99.80-180-* 和 SHA256SUMS 为源码和两个签名包，覆盖四台设备，未安装。保留 179 供回退。

### 2026-12-20 iPad 0.99.79（179，已签名）

WWP Air（iPad Air 11 M2 模拟器）共用本地和在线播放视图。退出全屏后在原页面上方显示应用内小窗，保留同一个播放器，底层页面不接收触摸。铺满屏幕会等比裁切边缘，默认保留完整画面。为避免按 Home 自动进入画中画，iPad 此版关闭系统画中画。testVideoSwipes 验证窗口切换、铺满与恢复、三种手势及 Home 后返回。记录见 .local-data/apple/fit179.log 和 build/Logs/Test 中对应的 Window、Fill 附件。win179shots 保留调试截图，air179.log、win179.log、window179.log 为前期诊断，后续可归档。真机仍为 177。

iPad Air 和 iPhone 模拟器 testNativeScrubber 通过，本地服务各仅发放一次播放地址。iPad 铺满后进入小窗再恢复全屏，进度从 30:56 到 30:59。记录见 .local-data/apple/online179*.log、snapshot179* 和 WWP-iOS-0.99.79-179/。交付见 .local-data/delivery/WWP-iOS-0.99.79-179-* 及 SHA256SUMS。两个 IPA 覆盖四台设备，源码校验通过。保留 178 供回退。

### 2026-12-20 iOS 0.99.78（178）播放排查码

在线播放失败时可点“复制排查码”。写入本机剪贴板的是 WWP 版本、播放会话 UUID 和尝试次数。剪贴板项目设置十分钟后过期，仅限本机。排查码用于匹配站点请求记录，复制操作不发送数据。限流后返回详情再进入，如尚未发起取址，不显示复制按钮。

iPhone 18 Pro 模拟器测试 testChapterConnectionLost 对照失败取址请求核验按钮回显内容，复制后第 97 集可重试。testChapterRateLimit 覆盖限流重进，testPlaybackHelp 核验版本显示。未读取用户剪贴板，未等待系统过期。macOS 仅类型检查。真机维持 177，不安装到 iPad mini。

构建及验证见 `.local-data/apple/ref178*`、`snapshot178*`、`WWP-iOS-0.99.78-178/`。交付材料为 `.local-data/delivery/WWP-iOS-0.99.78-178-*` 两个 IPA、源码快照及 SHA256SUMS。保留 177 供回退。

### 2026-12-20 iOS 0.99.77（177）在影视库刷新会员权限

iOS 邮箱会员点击影视库左上角账号名，选择“刷新观看权限”。会员类型改变时清理旧列表和分页状态，重新加载。新获得 BL 单会员权限时清空搜索、切到短剧并按最近更新排序。已启用的进度同步不会因刷新重复启动。详情页仍可单独刷新影片权限。

在下文“iOS 会员接口联调”的 --bl 命令后追加 --activate-bl，模拟已经登录时由本地站点开通会员。iPhone 和 iPad mini 模拟器从推荐页刷新到短剧，搜索、取址、播放，随后进入普通电影详情验证权限。iPhone 另测普通电影会员开通后从详情页刷新并播放。macOS 仅类型检查。未使用真实账号或 Notion 片源。

两台 iPhone（15 Pro、18 Pro Max）、iPad19,1、iPad Air 11 英寸 M2 已从 0.72（73）覆盖安装并读回 0.99.77（177）。核对见 `.local-data/apple/installed177-final.log`。iPad mini 仅用于模拟器，后续不安装 iPad mini 真机。iPadOS 可能将退出登录放在工具栏更多菜单，模拟器验证见 activate177padE.log。真机播放待验。

构建及验证见 `.local-data/apple/activate177*`、`snapshot177*`、`WWP-iOS-0.99.77-177/`。交付材料为 `.local-data/delivery/WWP-iOS-0.99.77-177-*` 两个 IPA、源码快照及 SHA256SUMS。四台设备签名覆盖和源码校验通过。保留 176 供回退。

### 2026-12-20 iOS 0.99.76（176）按影片显示播放权限

详情和快捷续播按邮箱会员的当前 VIP 类型与片目分组决定是否展示播放器。只有 BL 权限时，普通电影可以查看详情，显示刷新权限入口。刷新后重新判断当前影片，最终取址仍由服务端授权。无 VIP 类型字段的通行码沿用服务端检查。

main 工作区的本地 API 配合临时账号与本地样片。修复前 iPhone testMemberAPI 未找到普通电影的刷新入口。修复后 iPhone、iPad mini 测试 BL 单会员默认进入短剧、搜索、播放、浏览普通电影时不显示播放按钮，刷新后权限提示仍正确。iPhone 另测普通电影会员激活、刷新与播放。macOS ProgressChecks 覆盖会员组合、分组优先级和同步。未覆盖安装，生产站点和真实 Notion 片源待验。

构建及验证见 `.local-data/apple/scope176*`、`progress176*`、`snapshot176*`、`WWP-iOS-0.99.76-176/`。交付材料为 `.local-data/delivery/WWP-iOS-0.99.76-176-*` 两个 IPA、源码快照及 SHA256SUMS。四台设备签名覆盖和源码校验通过。保留 175 供回退。

### 2026-12-20 iOS 0.99.75（175）登录重试倒计时

iOS 登录和登录确认收到 429 且 Retry-After 指定未来时间时，在当前站点临时禁用提交，保留表单并显示倒计时。等待期间键盘提交也被拦截，到期后手动登录。无有效等待时间时沿用错误提示。期限只在本次运行的账号对象中保存。

本地模拟服务下 iPhone testLoginRecovery 测试邮箱登录返回秒数，iPad mini testPasscodeConfirmation 测试通行码登录确认返回 GMT 日期。服务端检查无提前重试或额外登录。macOS 仅类型检查，真机和实际站点未验。

构建及验证见 `.local-data/apple/net175*`、`snapshot175*`、`WWP-iOS-0.99.75-175/`。交付材料为 `.local-data/delivery/WWP-iOS-0.99.75-175-*` 两个 IPA、源码快照及 SHA256SUMS。四台设备签名覆盖和源码校验通过。保留 174 供回退。

### 2026-12-20 iOS 0.99.74（174）恢复进度时保留明确清除操作

开启同步后，清除已同步的记录会按站点和账号保存待删除的片源标识。再次观看、采用同一集的站点进度或同步成功后移除相应标识。本机进度损坏时只保留可读条目和明确清除条目的同步基线。其他设备已修改同一条目时仍需处理冲突。旧版未记录的清除操作无法追溯。仅本机清除不向站点发送删除。

macOS ProgressChecks 使用两个隔离客户端测试损坏恢复、重看、清除和远端并发编辑。iPhone 模拟器 testMixedProgressChoices 验证逐集选择进度。真机及实际站点未验。

构建及验证见 `.local-data/apple/progress174*`、`conflict174*`、`mixed174phone.log`、`snapshot174*`、`WWP-iOS-0.99.74-174/`。交付材料为 `.local-data/delivery/WWP-iOS-0.99.74-174-*` 两个 IPA、源码快照及 SHA256SUMS。四台设备签名覆盖和源码校验通过。保留 173 供回退。

### 2026-12-20 iOS 0.99.73（173）本机观看记录恢复

本机进度逐条解码，保留有效记录，同一片源只保留首条有效记录。仅在本机数据存在且解码不完整或过滤掉记录时，重置该账号该站点的同步基线，下次按首次同步处理，避免把缺失记录直接当作删除发送。此前尚未同步的删除可能重新出现。未启用同步不会自动访问站点进度。没有其他副本时无法找回损坏的数据。

macOS ProgressChecks 用隔离账号验证局部异常、重复和截断的数据，恢复后站点版本未改变。iPhone 和 iPad mini 模拟器 testPairedHistory 验证跨设备同步和重新登录续播。没有在真机上执行 0.72 升级。只读核对见 `.local-data/apple/installed172.log`，两台 iPhone 和 iPad19,1 为 0.72（73），iPad14,8 需要解锁。设备检查工具现在单独提示这种情况，六项 Python 测试通过。

构建及验证见 `.local-data/apple/progress173*`、`paired173.log`、`snapshot173*`、`WWP-iOS-0.99.73-173/`。交付材料为 `.local-data/delivery/WWP-iOS-0.99.73-173-*` 两个 IPA、源码快照及 SHA256SUMS。四台设备签名覆盖和源码校验通过。保留 172 供回退。

### 2026-12-20 iOS 0.99.72（172）登录和播放取址中断提示

登录响应中断时提示恢复网络后重试。播放器区分离线或数据受限、响应中断、站点不可达、超时等情况，继续按所选集数和集内时间提供手动重试。

iPhone 和 iPad mini 模拟器 testChapterConnectionLost 在本地服务发出部分取址响应后断开连接，验证第 97 集的进度和重试次数。iPhone testLoginRecovery 在首次登录中断后不重新输入凭据，继续测试错误、取消和冷启动。未关闭设备网络，离线和 DNS 提示未实测。macOS 仅类型检查，真机和真实站点待验。

构建及验证见 `.local-data/apple/net172*`、`snapshot172*`、`WWP-iOS-0.99.72-172/`。交付材料为 `.local-data/delivery/WWP-iOS-0.99.72-172-*` 两个 IPA、源码快照及 SHA256SUMS。四台设备签名覆盖和源码校验通过。保留 171 供回退。

### 2026-12-20 iOS 0.99.71（171）控制快捷续播等待

点快捷播放后，详情加载期间可选“只看详情”。首次等待达到 8 秒也会转为手动播放，继续获取详情，进度保留。与页面显示“重新加载”的时间一致。该计时仅针对影片详情请求。

iPhone 18 Pro 和 iPad mini 模拟器 testQuickResume 使用本地模拟服务。先验证正常续播第 97 集，再模拟等待 4.5 秒期间取消自动播放、等待 11 秒后手动播放提示和点片名查看详情。服务端检查后面三次均不请求播放地址。macOS 仅类型检查，真机和真实站点待验。

构建及验证见 `.local-data/apple/slow171*`、`snapshot171*`、`WWP-iOS-0.99.71-171/`。交付材料为 `.local-data/delivery/WWP-iOS-0.99.71-171-*` 两个 IPA、源码快照及 SHA256SUMS。四台设备签名覆盖和源码校验通过。保留 170 供回退。

### 2026-12-20 iOS 0.99.70（170）从搜索结果续播

“继续观看”全部记录的播放图标和首页共用按钮，点图标检查最新详情和播放权限后按所选集数和进度续播。点片名进入详情，左滑可清除单集记录。

本地模拟服务下 iPhone 18 Pro 和 iPad mini 的 testResumeList 验证先后播放第 96、97 集，再按片名和集数搜索第 96 集续播。仅请求 96、97、96 三次。另验片名不触发播放、取消清除和确认清除。iPhone testQuickResume 复测首页跨章节续播。macOS 仅类型检查，真机和真实站点待验。

构建及验证见 `.local-data/apple/list170*`、`snapshot170*`、`WWP-iOS-0.99.70-170/`。交付材料为 `.local-data/delivery/WWP-iOS-0.99.70-170-*` 两个 IPA、源码快照及 SHA256SUMS。四台设备签名覆盖和源码校验通过。保留 169 供回退。

### 2026-12-20 iOS 拖动中断回归

在 macOS 上运行 `python3 apps/apple/test-interrupted-swipes.py <已启动的测试模拟器UUID>`。脚本会重置模拟器内的 WWP 测试数据，在亮度、进度和音量拖动过程中各打开一次系统设置，不修改系统设置。最后重新验证正常手势。

iPhone 18 Pro 和 iPad mini 模拟器各通过四项。亮度向上拖到上限时切后台，返回后旧提示消失，再下滑 16% 屏高，分别显示 72% 和 75%，可恢复原亮度。横滑中断未提交预览，静音中断后重启仍可恢复声音。日志见 `.local-data/apple/interruption169{phone,pad}.log`。本轮只改测试，仍使用 169 版。模拟器无法证明真机屏幕实际亮度或来电行为。

### 2026-12-20 iOS 切集手势回归

扩展 testMutedEpisodeSwitch，使用辅助功能最大字号和本地模拟服务，从第 96 集调亮度、静音、转横屏选第 98 集，再恢复声音和竖屏。两次等距上滑从 3% 起算，iPhone 的亮度提示为 31%、58%，iPad mini 为 28%、53%。两端均通过，实机屏幕亮度待验。日志保留在 .local-data/apple/quick170b.log 和 quick170pad.log。仅测试变化，交付包仍为 169。

### 2026-12-20 iOS 0.99.69（169）从首页继续播放

iOS 继续观看卡片左侧播放按钮会重新加载详情，核对当前账号、版本和进度后续播。点片名仍进入详情。首次取详情失败或应用进入后台后不自动启动。

退出时 AVPlayer 回报零秒不再误删进度。主动拖回片头仍清除进度，iPhone testNativeRewind 验证通过。

本地模拟服务下 iPhone 和 iPad mini 的 testQuickResume 验证横滑至第 97 集、退出并快捷续播，再点片名检查详情。iPhone 另测 testResumeAccess 和 testVideoSwipes，覆盖权限异常、亮度、播放器音量和双向进度。macOS 仅类型检查，真机和真实站点待验。

构建及验证见 `.local-data/apple/quick16[789]*`、`snapshot169*`、`WWP-iOS-0.99.69-169/`。交付材料为 `.local-data/delivery/WWP-iOS-0.99.69-169-*` 两个 IPA、源码快照及 SHA256SUMS。四台设备签名覆盖和源码校验通过。167 为修复前测试包，168 元数据检查未通过，均不分发。保留 166 供回退。

### 2026-12-20 iOS 0.99.66（166）播放取址限流倒计时

iOS 取址收到 429 或 503 且 Retry-After 指定未来时间时，当前登录会话的取址请求共用等待期。支持整秒和 GMT 时间。等待中仍可退出播放器，重新打开会显示剩余时间，不发起新取址。到期后手动重试，沿用原集数和进度。未给时间时沿用既有错误处理。

本地模拟服务下 iPhone testChapterRateLimit 测试 429 秒数，iPad mini testChapterServiceDelay 测试 503 日期。两者都返回详情再进入并手动重试，服务端检查请求时间和次数，均回到第 97 集 00:05。iPhone testPlaybackAccess 回归无等待时间的状态码处理。macOS 仅类型检查，真机和真实站点待验。

构建及验证见 `.local-data/apple/limit166*`、`snapshot166*`、`WWP-iOS-0.99.66-166/`。交付材料为 `.local-data/delivery/WWP-iOS-0.99.66-166-*` 两个 IPA、源码快照及 SHA256SUMS。四台设备签名覆盖和源码校验通过。保留 165 供回退。

### 2026-12-20 iOS 0.99.65（165）短剧重试显示集内时间

iOS 短剧重新获取地址、载入定位、缓冲和失败重试提示共用集数与集内时间。文件内定位仍用绝对秒数。普通影片保持原时间格式。

本地模拟服务 testChapterRetry 用第 96、97 集共用的片源，在续播取址时返回一次 503。iPhone 显示第 97 集 00:04，iPad mini 显示第 97 集 00:05。手动重试回到对应集和保存位置，服务端检查播放会话及尝试编号。macOS 仅类型检查，真机及真实站点待验。

构建及验证见 `.local-data/apple/retry165*`、`snapshot165*`、`WWP-iOS-0.99.65-165/`。交付材料为 `.local-data/delivery/WWP-iOS-0.99.65-165-*` 两个 IPA、源码快照及 SHA256SUMS。四台设备签名覆盖和源码校验通过。保留 164 供回退。

### 2026-12-19 iOS 0.99.64（164）登录确认短暂失败恢复

Apple 端登录成功后，若仅查询登录状态的 GET 在十秒内收到 502、503 或 504 且没有 Retry-After，等待一秒后使用相同会话再确认一次。取消会中止等待或请求。凭据提交、限流、授权失败和其他场景不自动重试。

iPhone 模拟器 testPasscodeConfirmation 验证 401、重复 503、429、带 Retry-After 的 503 和 502 后延迟确认成功。iPad mini testLoginRecovery 验证邮箱登录失败后保留输入，分别取消提交和 504 后的确认请求，24 秒慢启动与 503 后恢复，服务端会话归零。均为本地模拟，macOS 仅类型检查，真实站点和真机待验。

构建、测试及签名记录见 `.local-data/apple/confirm164*`、`snapshot164*` 和 `WWP-iOS-0.99.64-164/`。交付与恢复材料为 `.local-data/delivery/WWP-iOS-0.99.64-164-*` 两个 IPA、源码快照及 SHA256SUMS。四台设备签名覆盖和源码校验通过。保留 163 供回退。

### 2026-12-19 iOS 0.99.63（163）从源码快照构建

本版沿用 162 的播放功能。对新版本运行 `python3 apps/apple/snapshot-ios.py VERSION BUILD --compile`，版本号与工程一致。它只创建新文件，已有同名快照时停止。源码归档采用固定路径顺序、时间与权限，包含 Apple 工程、资源和测试，未打包签名材料、依赖环境或整个仓库。只有 macOS + Xcode 可编译签名。Windows 上可运行纯 Python 快照与校验单测，本轮未实测 Windows。

在本机工作树 `.local-data/apple/WWP-iOS-0.99.63-163/` 从快照解压的工程构建 Release，含构建目录约 118 MB。签名前从 `build/Build/Products/Release-iphoneos/WWP.app` 复制完整应用，保留 `WWPSource.sha256`，依设备分组嵌入描述文件并签名。签名后的应用仅包含快照摘要，源码包留在本地。当前恢复材料为 `.local-data/delivery/WWP-iOS-0.99.63-163-source.zip`、两个同版 IPA 和 SHA256SUMS。验证后可解压到空目录，从 apps/apple/WWP.xcodeproj 恢复工程。恢复自动化测试需原仓库的依赖和工具链。签名过期后重新签名，保留 162 供回退。

`python3 apps/apple/test_ios_delivery.py` 五项测试通过。重复归档摘要一致，两个签名包通过 `--require-source --expect 4 --min-hours 96`。替换为错误快照和要求剩余 144 小时都如期被拒绝。两个描述文件于北京时间 2026-12-24 21:40、21:44 到期。构建日志、校验和签名工作目录见 `.local-data/apple/snapshot163*`。未安装或验证真机。本地历史目录保留，旧构建中间产物及诊断日志可在后续清理时评估归档。

### 2026-12-19 iOS 0.99.62（162）撤销播放器音量调整

iOS 播放画面右侧滑动改变音量后，五秒内可恢复滑动前的音量，按钮标出原百分比。从静音上滑后支持恢复静音。滑到静音仍使用常驻的“恢复声音”。撤销结果沿用播放器本地音量偏好，不改变系统音量。新手势、锁定或离开播放时清除临时按钮。

iPhone 和 iPad mini 模拟器使用本地样片运行 testUndoVolume，检查两次下滑、恢复、关闭重开后重复下滑的音量读数，以及静音、恢复原音量和五秒超时。iPhone testRestoreBrightness 回归亮度与静音按钮同时操作。模拟器未验证真机听感，真实站点待验，macOS 仅类型检查。

构建及验证见 `.local-data/apple/vol162*`。交付包 `.local-data/delivery/WWP-iOS-0.99.62-162-{iPhone15Pro-iPads,iPhone18ProMax}.ipa` 已校验签名和 SHA256SUMS，覆盖四台设备。保留 0.99.61（161）供回退。

### 2026-12-19 iOS 0.99.61（161）播放时恢复原亮度

左半屏滑动调节亮度，松手后五秒内可恢复本次播放调节前的亮度。沿用退出播放时的保护逻辑，避免覆盖外部调整。新手势、转屏、锁定、进入后台或播放器切换时清除按钮。窄屏静音时将恢复声音按钮收为图标。

iPhone 与 iPad mini 模拟器使用本地样片运行 testRestoreBrightness，检查竖屏静音、两按钮可点且不重叠、恢复后相同滑动读数、按钮超时、横屏及锁定。iPhone testMutedEpisodeSwitch 检查大字号切集与音量保持。模拟器无法验证物理屏幕亮度，真机和真实站点待验。macOS 仅类型检查。

构建和验证见 `.local-data/apple/light161*`。交付包 `.local-data/delivery/WWP-iOS-0.99.61-161-{iPhone15Pro-iPads,iPhone18ProMax}.ipa` 已校验签名和 SHA256SUMS，覆盖四台设备。保留 0.99.60（160）供回退。

### 2026-12-19 iOS 0.99.60（160）慢刷新取消

iOS 在线片库刷新由页面持有请求。下拉动画最多等待约 1.5 秒，超过两秒时显示“停止刷新”。主动停止保留旧列表，切换频道时自动取消旧请求，取消不显示失败提示。

iPhone 和 iPad mini 模拟器使用本地服务运行 testStopRefresh，推荐频道两次模拟 20 秒延迟，依次手动停止、切换短剧频道，服务端核对两次取消，无滞留会话。iPhone testPullCatalog 验证 503 后连续下拉恢复。macOS 仅类型检查，真实站点、真机待验。

构建及验证见 `.local-data/apple/stop160*`。phone 为初次长等待复现，bphone、pad、recovery 为回归记录，final 为交付构建。交付包 `.local-data/delivery/WWP-iOS-0.99.60-160-{iPhone15Pro-iPads,iPhone18ProMax}.ipa` 已校验签名和 SHA256SUMS，覆盖四台设备。保留 0.99.59（159）供回退。

### 2026-12-19 iOS 0.99.59（159）片库下拉刷新

iOS 在线片库下拉时按当前频道、排序或搜索范围重新取第一页，不携带旧目录版本。成功后更新片单、去重并重置下一页。请求失败仍可浏览旧片单或点“重试”。切换频道或搜索时丢弃已失效的刷新结果。

iPhone 模拟器 testBrowse 使用本地模拟服务验证评分排序、翻页时目录重置、搜索后返回、503 后点按重试、以新目录版本翻页并去重。iPhone 与 iPad mini testPullCatalog 验证下拉遇到 503 后再次下拉成功，随后再次更新。连同首次加载各四次请求。macOS 仅类型检查，真实站点和真机待验。

构建与验证见 `.local-data/apple/refreshTask159*`，其中 browse、phone、pad 为通过的回归记录。保留 `refresh159*` 和 `pull*159*` 供初次刷新失败与任务生命周期修复对照。交付包 `.local-data/delivery/WWP-iOS-0.99.59-159-{iPhone15Pro-iPads,iPhone18ProMax}.ipa` 已校验签名和 SHA256SUMS，覆盖四台设备。保留 0.99.58（158）供回退。

### 2026-12-19 iOS 0.99.58（158）最近搜索记住范围

有短剧权限的 iOS 会员从最近搜索打开关键词时，同时恢复上次成功确认或清空时的搜索范围。忽略大小写去重，同一词保留最新记录，最多八条。无短剧权限时只显示关键词。记录不跨登录。

iPhone 和 iPad mini 模拟器 testMixedChannels 在推荐页恢复“lake · 仅短剧”，在短剧页恢复“lake · 全部”，并检查换号后历史菜单消失。macOS 使用 test-online.mjs --mac 本地回环测试通过，包含搜索记录、样片播放与账号隔离。真实站点和真机待验。

构建及验证见 `.local-data/apple/history158*`，mac.log 含未启动模拟服务时的断言，完整运行见 history158-loopback.log。保留上个检查程序 history158-MacChecks.previous。交付包 `.local-data/delivery/WWP-iOS-0.99.58-158-{iPhone15Pro-iPads,iPhone18ProMax}.ipa` 已校验签名和 SHA256SUMS，覆盖四台设备。保留 0.99.57（157）供回退。

### 2026-12-19 iOS 0.99.57（157）搜索范围

有短剧权限的 iOS 会员输入关键词后可直接在“全部”和“仅短剧”之间切换，沿用综合搜索 includeExtras=true 和短剧搜索 section=extras。默认跟随浏览频道，搜索范围独立于频道和排序。返回搜索结果保留关键词与范围，清空后恢复浏览页并重置范围。普通会员不显示选择器。

iPhone 与 iPad mini 模拟器使用本地服务运行 testMixedChannels，验证综合和短剧结果相互切换、进入详情播放首集、返回结果与清空关键词后恢复原频道，以及登出改用普通会员后搜索不携带短剧参数。macOS 仅类型检查，真实站点和真机待验。

构建及验证见 `.local-data/apple/scope157*`，pad、phoneFinal 为包含普通会员搜索的完整回归。交付包 `.local-data/delivery/WWP-iOS-0.99.57-157-{iPhone15Pro-iPads,iPhone18ProMax}.ipa` 已校验签名和 SHA256SUMS，覆盖四台设备。保留 0.99.56（156）供回退。

### 2026-12-19 iOS 0.99.56（156）详情页一键重播

iOS 有保存进度时，普通影片和剧集可直接点“从头播放”，主按钮继续显示续播位置。合并短剧保留“重播本集”，从当前集的起点开始。辅助字号使用纵向排列，避免时间与按钮抢占空间。

iPhone 和 iPad mini 模拟器使用本地一小时样片运行 testRestartStream，检查两个按钮的点击区域、从头播放及退出后的新进度。iPad mini testBLShorts 回归短剧选集与第 27 集重播。macOS 仅类型检查，真实站点和真机待验。

构建和验证见 `.local-data/apple/replay156*`。交付包 `.local-data/delivery/WWP-iOS-0.99.56-156-{iPhone15Pro-iPads,iPhone18ProMax}.ipa` 已校验签名和 SHA256SUMS，覆盖四台设备。保留 0.99.55（155）供回退。

### 2026-12-19 iOS 0.99.55（155）系统进度条回到片头

暂停后通过 AVKit 进度条将长片拖回 00:00，旧版详情仍显示拖动途中保存的 28:25。iOS 在线播放保存时检测已播放位置从一秒以上回到第一秒内，清除当前账号该视频的旧进度。仅对已就绪、无待处理跳转且未失败的当前会话生效。

iPhone 和 iPad mini 模拟器通过 testNativeRewind，验证从中间拖回片头、详情显示立即播放、再次取址从头播放。iPad mini testLongSwipe 覆盖长片横滑、精确定位、源文件变短后的重试与进度保留。macOS 仅类型检查，真实站点和真机待验。

构建及验证见 `.local-data/apple/zero155*`，base 为复现记录，phone、pad、long 为回归日志。交付包 `.local-data/delivery/WWP-iOS-0.99.55-155-{iPhone15Pro-iPads,iPhone18ProMax}.ipa` 已校验签名和 SHA256SUMS，覆盖四台设备。保留 0.99.54（154）供回退。

### 2026-12-19 iOS 0.99.54（154）暂停时切换进度控制

iPad mini 模拟器复现暂停后横滑再拖系统进度条，旧撤销已消失，应用进度仍停在 00:13。在线播放器收到当前视频跳转通知，确认处于暂停且已到达横滑目标后解除临时目标，后续使用播放器实际时间。保留缓冲时跳转目标和超时恢复逻辑。

本地模拟服务，iPhone、iPad mini 运行 testPausedNativeScrubber。检查撤销消失、系统拖动生效、锁定后进度条不可操作、拖动原位置与画面不改变暂停位置、详情续播时间匹配。暂停状态下系统控件可残留在辅助功能树，验证不可点击及实际拖动结果。iPad mini 另跑 testNativeScrubber 验证播放中拖动。macOS 仅类型检查，真实站点与真机待验。

构建及验证见 `.local-data/apple/chain154*`，其中 base 和 pad 日志保留初始复现和控件存在性诊断，pad2、phone、playing 为回归记录。交付包 `.local-data/delivery/WWP-iOS-0.99.54-154-{iPhone15Pro-iPads,iPhone18ProMax}.ipa` 已校验签名和 SHA256SUMS，覆盖四台设备。保留 0.99.53（153）供回退。

### 2026-12-19 iOS 0.99.53（153）合并视频横滑撤销
补充回归 `testNativeScrubber`。本地模拟服务提供 1:00:24 视频，直接拖动 AVKit 的 Current position 滑块至中间，iPhone 模拟器显示 30:36，iPad mini 模拟器显示 29:06，均未触发自定义横滑提示。锁定后分别拖动滑块原位置和画面中央，解锁检查无撤销按钮、时间仅在自然播放范围内变化。每台仅取址一次，退出后会话为零。日志见 `.local-data/apple/edge154phone.log` 和 `edge154padFinal.log`，诊断对照为 `edge154probe.log`、`edge154pad.log`。仅新增测试，交付仍为 153，真机待验。


iPad mini 模拟器使用同时识别手势时，连续两次在长距离回滑后停住，诊断确认速率从 1 变为 0。改用高优先级拖动手势，保留原有边缘、方向和距离判断，不主动调用播放。iPad mini testStartupReconnect 模拟音频设备断开后横滑、撤销与手动恢复，确认暂停未被解除。

iOS 合并短剧的撤销按钮显示手势起点的集数与集内时间，使用文件内原始时间跳转。无分集信息时保留整段时间。有效期仍为五秒。

iPhone、iPad mini 模拟器使用本地 BL 会员和合并视频运行 testChapterSwipe，覆盖双向横滑、取消、时间跳转、历史续播，以及从第 97 集横滑至第 96 集后撤销。检查返回集数、集内时间（允许播放推进两秒）和撤销按钮消失。macOS 仅类型检查，真机和真实站点待验。

构建及验证见 `.local-data/apple/undo153final*`、`paused153pad.log`。`undo153pad*` 与 `undo153probe*` 保留供复现和对照。交付包 `.local-data/delivery/WWP-iOS-0.99.53-153-{iPhone15Pro-iPads,iPhone18ProMax}.ipa` 已校验签名和 SHA256SUMS，覆盖四台设备。保留 0.99.52（152）供回退。

### 2026-12-19 iOS 0.99.52（152）短剧选集续播

iOS 详情与播放器的选集列表里，其他集有至少 1 秒有效进度时显示独立的“继续”按钮，点集名仍从片头播放。合并文件按实际章节显示相对时间，跳转时使用文件内绝对位置。每个文件只保留一条记录。

本地模拟 BL 会员，iPhone testStreamPickerResume 从 97 集返回 96 集后，通过播放器选集续播 97 集，离开前 00:12，回来后 00:15。iPad mini testChapterPickerResume 从 96 集横滑到同文件的 97 集，播放 95 集后从详情选集验证仅 97 集提供继续入口并续播。macOS 仅类型检查，真实站点和真机待验。

构建及验证见 `.local-data/apple/picker152*`。交付包 `.local-data/delivery/WWP-iOS-0.99.52-152-{iPhone15Pro-iPads,iPhone18ProMax}.ipa` 已校验签名和 SHA256SUMS，覆盖四台设备。保留 0.99.51（151）供回退。

### 2026-12-19 iOS 0.99.51（151）短剧下一集续播

iOS 详情页下一集、播完后的下一集按钮、播放器跨文件下一集和自动连播采用同一规则。只有保存位置属于当前作品、目标文件和目标章节并在有效时间内时才续播，否则从该集开头进入。明确在全部剧集选集仍从该集开头播放。合并片段仍按文件保存单个位置。

本地模拟 BL 会员，iPhone testShortNextResume 与 iPad mini testAutoShortNextResume 分别覆盖手动与自动续播。第 97 集离开前读数 00:12，返回后读数 00:15。iPhone testKeepNextChapter 覆盖第 96 与 97 集共用文件时，从 95 集点下一集进入第 96 集片头。macOS 仅类型检查，真实站点和真机待验。

构建及验证见 `.local-data/apple/short151*`、`manual151phone.log`、`auto151pad.log`、`keep151phone.log`。交付包 `.local-data/delivery/WWP-iOS-0.99.51-151-{iPhone15Pro-iPads,iPhone18ProMax}.ipa` 已校验签名和 SHA256SUMS，覆盖四台设备。保留 0.99.50（150）供回退。

### 2026-12-19 iOS 0.99.50（150）保留旧集续播与后续剧集入口

本次登录期间，较早的集数有未看完的记录时，重新进入短剧详情保留原续播位置，另显示刚看完的后续集数和下一集按钮。根据当前可用剧集列表确定下一集，已有进度时按对应位置播放。无下一集时不显示该入口。

本地模拟 BL 会员。iPhone 模拟器 testOlderResumeAndNextShort 查看 94 集、跳到 96 集并看完、重进后直接播放第 97 集。全部记录中两集进度均在，回到 94 集验证从原位置继续。站点记录取址顺序 94、96、97、94。iPad mini 模拟器 testReopenMergedShort 复测合并短剧看完后继续下一集。macOS 仅类型检查。真机和真实站点待验。

构建及验证见 `.local-data/apple/mixed150*`。交付包 `.local-data/delivery/WWP-iOS-0.99.50-150-{iPhone15Pro-iPads,iPhone18ProMax}.ipa` 已校验签名和 SHA256SUMS，覆盖四台设备。保留 0.99.49（149）供回退。

### 2026-12-19 iOS 0.99.49（149）重新进入合并短剧时过滤越界章节

iOS 在当前登录会话中保留导致章节越界的实测时长，按作品和片段分开。详情页重新载入时，只在标注时长、精确字节数和章节起点一致时使用记录。播放器测到新的有效时长会更新或解除过滤，退出账号时清除。未记录文件版本的同键同元数据替换需重新播放该片段或重新登录后识别。

本地 BL 模拟站点下，148 版在第 97 集标注起点 26 秒、影片实际仅 24 秒时重新进入错误显示 120 集。149 版 iPhone 模拟器 testReopenTruncatedShort 保留 119 集并定位第 98 集，播放后上集指向 96。模拟站点更改标注时长后恢复 120 集和第 97 集入口，未对替换片源做实际播放验证。iPad mini 模拟器 testReopenMergedShort 在第 97 集起点 11.5 秒时保留 120 集，播完后接第 98 集，上集指向第 97 集。macOS 仅类型检查。真实站点和真机待验。

构建及验证见 `.local-data/apple/short149*`、`truncated149*`、`merged149pad.log`。交付包 `.local-data/delivery/WWP-iOS-0.99.49-149-{iPhone15Pro-iPads,iPhone18ProMax}.ipa` 已校验签名和 SHA256SUMS，覆盖四台设备。保留 0.99.48（148）供回退。

### 2026-12-19 iOS 0.99.48（148）看完短剧后重新进入详情页

在当前登录会话内按作品记住刚播完的短剧片段。重新打开详情时若没有续播记录且片段仍在列表内，按当前列表显示播放下一集，全部剧集定位到下一集或末集。只在内存保存，不写入续播与同步数据。有效的新播放位置会替代完成标记，退出账号或会话重置时清空。

本地模拟服务 120 集 BL 短剧。iPhone 模拟器 testReopenFinishedShort 看完第 96 集、退出详情重进、检查第 97 集位置并播放，退出再进入显示第 97 集续播。iPad mini 模拟器 testReopenFinalShort 看完第 120 集后重新进入，末集可见、无下一集，重新登录后回到第一集。macOS 仅类型检查，真实站点、真机和合并多集片段完成后的重新进入待验。

构建及验证见 `.local-data/apple/next148*`、`final148pad.log`。交付包 `.local-data/delivery/WWP-iOS-0.99.48-148-{iPhone15Pro-iPads,iPhone18ProMax}.ipa` 已校验签名和 SHA256SUMS，覆盖四台设备。保留 0.99.47（147）供回退。

### 2026-12-19 iOS 0.99.47（147）音轨信息晚于画面

本地模拟服务下运行 testLateAudioLanguage。仅模拟器 Debug 版且带测试服务端口和 -delayAudioLookup 参数时，将自动匹配结果延迟 12 秒，正常返回视频和手选菜单数据。iPhone 与 iPad mini 模拟器均通过。第 96 集手选日语，第 97 集先以默认英语播放，在延迟结束前改选法语。13 秒后进度已前进，仍选中法语。两集各取址一次。此检查验证播放没有等待整个延迟期，未测量精确的 500 毫秒边界。三条 AAC 轨均为静音，真实听感与真机待验。

通过日志为 `.local-data/apple/late147three.log`、`.local-data/apple/late147pad.log`。初测 late147phone.log 可留作诊断。FFprobe 确认英、日、法三条音轨与原双音轨双字幕样片结构。Release 复编译日志 late147-device.log，沿用已签名 147 包。

### 2026-12-19 iOS 0.99.47（147）切集时限制音轨匹配等待

有手选语言时，若媒体和音轨信息都未准备好，音轨加载沿用从播放器载入起 15 秒的超时预算，超出后走既有自动取址重试。媒体可播放后只为音轨额外等待约半秒。异步查询本身不执行切换，调用方退出后迟到的结果无法改变音轨。

iPhone 模拟器 testEpisodeAudioTimeout 在第 98 集第一条模拟地址挂起响应，显示等待时间，从首个媒体请求起 15013 毫秒后重新取址一次，旧请求关闭，恢复后选中第一轨日语。恢复自动选择后本集切回英语，第 99 集默认英语。iPad mini 模拟器 testEpisodeAudioLanguage 正常路径四集各请求一次。macOS 仅类型检查。未单独模拟视频可播而仅音轨查询挂起的分支。真实站点、真机和实际有声输出待验。

构建及验证见 `.local-data/apple/audioWait147*`。交付包 `.local-data/delivery/WWP-iOS-0.99.47-147-{iPhone15Pro-iPads,iPhone18ProMax}.ipa` 已校验签名和 SHA256SUMS，覆盖四台设备。保留 0.99.46（146）供回退。

### 2026-12-19 iOS 0.99.46（146）同一详情页切集沿用音轨语言

iOS 在线播放器在当前作品详情页内记住手选音轨的语言标签，切集和重新取址时在播放前应用。只有来源和目标均能唯一匹配标签时才沿用。遇到缺失或重复标签时保留系统选择，后续可匹配时仍会尝试。点恢复自动选择清除偏好。离开详情页后不持久保存。

本地模拟服务 testEpisodeAudioLanguage 在 iPhone 和 iPad mini 模拟器测试第 96 集从英语选日语，第 97 集缺少日语时默认英语，第 98 集日语换到第一轨后仍选日语，恢复自动选择切回第二轨英语，第 99 集继续按系统选英语。iPhone 另测播放帮助。双 AAC 静音样片只验证选择状态。macOS 仅类型检查。实际有声输出、真实站点和真机未验。

构建及验证见 `.local-data/apple/language146*`。交付包 `.local-data/delivery/WWP-iOS-0.99.46-146-{iPhone15Pro-iPads,iPhone18ProMax}.ipa` 已校验签名和 SHA256SUMS，覆盖四台设备。保留 0.99.45（145）供回退。

### 2026-12-19 iOS 0.99.45（145）双音轨回归

在 macOS 使用 Xcode、FFmpeg 和本地模拟服务，运行 `node --import tsx apps/apple/test-online.mjs -destination 'platform=iOS Simulator,id=<UUID>' -only-testing:WWPUITests/OnlineTests/testDualAudioSwipe`。iPhone 和 iPad mini 模拟器均通过。BL 模拟会员播放第 96 集，画面右侧下滑静音，竖屏英语切日语，横屏保持日语后切回英语。核对音轨菜单与工具栏区域、静音按钮、切换前后时间前进、恢复声音操作和单次取址。只读播放器选择状态，双 AAC 轨道使用静音数据，不证明实际音色或声道输出。真实站点与真机听感待验。

日志位于 `.local-data/apple/dual145verified.log` 和 `.local-data/apple/dual145pad.log`，初测 dual145phone.log 留作诊断。只更新测试，沿用 145 签名包。

### 2026-12-19 iOS 0.99.45（145）最大辅助字号下的播放按钮布局

144 版在 iPhone 模拟器最大辅助字号下复现竖屏快进、后退与字幕按钮重叠。在线工具栏改为先预留右侧菜单空间，再选择单行或双行布局。402 点宽竖屏的快进按钮右沿从 397 点移至约 330 点，字幕按钮左沿 340 点。

iPhone 与 iPad mini 模拟器 testMutedEpisodeSwitch 使用本地模拟服务、最大辅助字号，分别检查竖屏和横屏下字幕、倍速、时间跳转与工具栏的区域，静音切换至第 98 集，恢复声音并返回竖屏。iPad 最大字号下通过更多菜单退出测试账号，见 max145padmenu.log。样片未显示多音轨按钮，真机与真实站点待验。macOS 仅类型检查。layout144phone、large144* 和 max144portrait 日志作为诊断记录保留。

构建及验证见 `.local-data/apple/max145*`。交付包 `.local-data/delivery/WWP-iOS-0.99.45-145-{iPhone15Pro-iPads,iPhone18ProMax}.ipa` 已校验签名和 SHA256SUMS，覆盖四台设备。保留 0.99.44（144）供回退。

### 2026-12-19 iOS 0.99.44（144）竖屏选集栏避让

在线短剧的选集栏在窄屏换行。143 版 iPhone 模拟器复现静音横滑后点撤销触发重新取址，几何检查发现与上一集按钮相交。144 版根据工具栏含边距的实际高度放置撤销和恢复声音，iPhone 模拟器测得第二行下沿 166 点，撤销按钮上沿从 126 移至 182 点。

iPhone 与 iPad mini 模拟器通过 testSwipeUndoEpisodeSwitch。模拟 BL 会员静音横滑，检查两按钮与选集、上一集、下一集和连播的区域，撤销后保持静音，再次横滑后切集并恢复声音。仅请求第 96 和 98 集。macOS 仅类型检查。真实站点、真机播放待验。诊断日志 actions143onlinephone、actions143debug、actions143frames 可供后续归档。

构建及验证见 `.local-data/apple/toolbar144*`。交付包 `.local-data/delivery/WWP-iOS-0.99.44-144-{iPhone15Pro-iPads,iPhone18ProMax}.ipa` 已校验签名和 SHA256SUMS，覆盖四台设备。保留 0.99.43（143）供回退。

### 2026-12-19 iOS 0.99.43（143）静音时同时提供撤销和恢复声音

静音横滑后两个操作并排显示。播放器宽度不足 520 点时，双按钮中的恢复声音以图标显示，保留辅助功能标签。恢复声音不清除撤销，撤销也不改变音量。

iPhone 18 Pro 和 iPad mini 模拟器使用本地样片运行 testRestoreThenUndo 与 testUndoThenRestore，检查两个顺序、按钮可点且不重叠、恢复声音标签与续播记录。通过日志为 actions143checked.log 和 actions143pad.log。早期诊断记录了图标标签缺失及 44 点宽度的浮点误差，已分别修正按钮标签和测试容差。真机与本版本在线播放待验。

构建及验证见 `.local-data/apple/actions143*`。交付包 `.local-data/delivery/WWP-iOS-0.99.43-143-{iPhone15Pro-iPads,iPhone18ProMax}.ipa` 已校验签名和 SHA256SUMS，覆盖四台设备。保留 0.99.42（142）供回退。

### 2026-12-19 iOS 0.99.42（142）横滑跳转后撤销

横滑跳转至少 1 秒时，在播放器上方显示 5 秒撤销按钮，标明手势开始时的位置。新手势、转屏、锁定、后台、播放结束或播放器切换会清除撤销。静音时该位置优先显示撤销，期限结束后恢复声音按钮重新显示。

iPhone 和 iPad mini 模拟器 testUndoSwipe 检查撤销后的本地续播记录及按钮超时。iPhone testVideoSwipes 复测滑动，iPad mini testSwipeUndoEpisodeSwitch 使用本地模拟服务验证在线撤销、第 96 集切换到第 98 集时清除旧按钮。真机与真实站点待验。

构建及验证见 `.local-data/apple/undo142*`。交付包 `.local-data/delivery/WWP-iOS-0.99.42-142-{iPhone15Pro-iPads,iPhone18ProMax}.ipa` 已校验签名和 SHA256SUMS，覆盖四台设备。保留 0.99.41（141）供回退。

### 2026-12-19 iOS 0.99.41（141）手势被系统中断

SwiftUI 重置拖动状态但未调用松手回调时也走取消处理，保存已生效的播放器音量，清除未确认的跳转预览。正常松手仍保留短暂提示。

在 macOS 上为测试专用且已启动的 iOS 模拟器运行 `python3 apps/apple/test-interrupted-swipes.py <模拟器UUID>`，依赖 Xcode 和 Python 3。当时的测试会重置模拟器 WWP 测试数据并在两次拖动期间打开系统设置，不修改设置。iPhone、iPad mini 各通过横滑中断、音量中断后重启、正常手势三项。模拟器切后台无法单独证明 SwiftUI 回调的先后顺序或真机音量。原 140 版的 iPhone 静音切后台测试也通过，记录见 `.local-data/apple/interrupt140baseline.log`。

构建及验证见 `.local-data/apple/interrupt141*`。交付包 `.local-data/delivery/WWP-iOS-0.99.41-141-{iPhone15Pro-iPads,iPhone18ProMax}.ipa` 已校验签名和 SHA256SUMS，覆盖四台设备。保留 0.99.40（140）供回退。

### 2026-12-19 iOS 0.99.40（140）播放器音量记忆

右侧调节结束或点击恢复声音后，播放器音量和静音前的音量保存在设备本地，所有账号和本地片库共用。下次创建播放器时在播放前应用，不改变系统音量。亮度继续随播放会话恢复。

iPhone、iPad mini 模拟器 testRestorePlaybackVolume 分别在静音和恢复声音后终止并重启客户端，检查静音按钮及再次等距离调节的读数。iPhone testVideoSwipes 复测亮度、音量、横滑和取消。iPad mini testMutedEpisodeSwitch 用本地模拟服务复测横屏切集及恢复声音。首次在转屏期间点击未找到第 98 集，等待横屏选集按钮可点后复测通过，见 vol140switch.log。真机听感和真实站点待验。

构建及验证见 `.local-data/apple/vol140*`。交付包 `.local-data/delivery/WWP-iOS-0.99.40-140-{iPhone15Pro-iPads,iPhone18ProMax}.ipa` 已校验签名和 SHA256SUMS，覆盖四台设备。保留 0.99.39（139）供回退。

### 2026-12-19 iOS 0.99.39（139）原生进度条与横滑

iPhone 和 iPad mini 模拟器各运行 testNativeScrubber、testNativeScrubberEdge、testLandscapeScrubber。使用 24 秒本地样片，从原生进度条的 15% 拖到 65%，分别覆盖竖屏中心线、竖屏中心线上方 12 点和横屏中心线。六次松手后均未见画面横滑提示或预览，返回片库续播位置为 15 或 16 秒。日志在 `.local-data/apple/scrub139{,pad}combo.log`，早期探查记录 `scrub139*.log` 可供后续归档。只增加测试，沿用 139 签名包。真机待验。

### 2026-12-19 iOS 0.99.39（139）横滑回归

iPhone 模拟器 testChapterSwipe 在本地模拟站点验证合并短剧。横滑至第 97 集预览整段 14 秒，3.38 秒后读取 17 秒。反向滑回第 96 集预览 1 秒，3.44 秒后读取 4 秒。测试以单调时钟扣除继续播放的时间，允许 1.5 秒显示及采样误差。中间向左短滑 18 点取消，预览消失且保留第 97 集。

iPad mini 模拟器 testSwipeToEnd 连续快进到本地样片末尾，显示片尾和 00:23 / 00:24，播放结束返回片库显示立即播放。日志在 `.local-data/apple/{chapter139phone,chapter139timed,end139pad}.log`。只更新测试，沿用 139 签名包，未更新真机。

### 2026-12-19 iOS 0.99.39（139）进度写入确认丢失

同一次登录中，若提交未收到确认，再次应用会先核对本机和站点。仅当本机未变且站点完整记录与提交一致时，直接采用已保存结果。待核对记录只保存在内存，关闭同步或退出时清除。

本地模拟服务下，iPhone 模拟器 testLostProgressAck 在服务端成功写入后返回 503，重试后共读取六次、提交一次，第 96 集 2.84 秒，第 97 集 19 秒。iPad mini 模拟器 testRetryProgressChoices 验证写入前失败再提交，testVideoSwipes 复测亮度、播放器音量和横滑进度。macOS 仅类型检查，真实站点和真机待验。

构建及验证见 `.local-data/apple/ack139*`。交付包 `.local-data/delivery/WWP-iOS-0.99.39-139-{iPhone15Pro-iPads,iPhone18ProMax}.ipa` 已校验签名和 SHA256SUMS，覆盖四台设备。保留 0.99.38（138）供回退。

### 2026-12-19 iOS 0.99.38（138）进度提交失败后重试

进度提交遇到暂时故障时保留当前选择。用户再次应用前先读取站点数据，核对版本、条目和本机进度。收到明确的写入冲突或发现本机位置已改变时清除旧选择。

本地模拟服务下，iPhone 模拟器 testRetryProgressChoices 首次提交返回 503，保留两条选择，再次应用前完成读取。累计读取六次、提交两次、写入成功一次。第 96 集最终 3.87 秒，第 97 集 19 秒。iPad mini 模拟器 testMixedProgressChoices 验证正常路径仅提交一次。macOS 仅类型检查，真实站点及真机待验。

构建及验证见 `.local-data/apple/retry138*`。交付包 `.local-data/delivery/WWP-iOS-0.99.38-138-{iPhone15Pro-iPads,iPhone18ProMax}.ipa` 已校验签名和 SHA256SUMS，覆盖四台设备。保留 0.99.37（137）供回退。

### 2026-12-19 iOS 0.99.37（137）搜索后保留进度冲突选择

未提交的选择仅保存在当前账号的冲突对象中。搜索影片再清空搜索、刷新后两端数据和站点版本都不变时保留选择。冲突重新生成、关闭同步或退出账号时清除，不写入磁盘。

iPhone 与 iPad mini 模拟器 testMixedProgressChoices 在本地模拟服务下验证搜索及刷新后保留 1/2，站点由 16 秒变为 19 秒后重置为 0/2。重新选择提交后再同步，累计五次读取、一次写入。macOS 仅类型检查，真实站点及真机待验。

构建及验证见 `.local-data/apple/draft137*`。交付包 `.local-data/delivery/WWP-iOS-0.99.37-137-{iPhone15Pro-iPads,iPhone18ProMax}.ipa` 已校验签名和 SHA256SUMS，覆盖四台设备。保留 0.99.36（136）供回退。

### 2026-12-19 iOS 0.99.36（136）收起多条进度冲突

多条冲突默认收起，显示已选数和总数。当前列表中收起再展开保留选择。同步重新生成冲突列表时清空选择。单条冲突仍直接显示。

iPhone 模拟器 testMixedProgressChoices 在本地模拟服务下验证默认收起、继续观看入口可点击、展开后保留部分选择、站点更新后重选和一次提交。竖屏截图见 `.local-data/apple/fold136-layout.png`。iPad mini 模拟器 testKeepLocalProgress 验证单条冲突。macOS 仅类型检查，真实站点及真机待验。

构建及验证见 `.local-data/apple/fold136*`。交付包 `.local-data/delivery/WWP-iOS-0.99.36-136-{iPhone15Pro-iPads,iPhone18ProMax}.ipa` 已校验签名和 SHA256SUMS，覆盖四台设备。保留 0.99.35（135）供回退。

### 2026-12-19 iOS 0.99.35（135）分别处理多条进度冲突

多条冲突按视频选择本机或站点，全部选完后一次提交。提交前检查本机数据及站点版本，变化时重新计算并清空旧选择。单条冲突保留原来的两个按钮。

本地模拟服务下，iPhone 模拟器 testMixedProgressChoices 验证部分选择时不可提交、站点从 16 秒变为 19 秒后重选、四次读取和一次写入。第 96 集保留本机 2.83 秒，第 97 集采用站点 19 秒。再次同步无冲突。iPad mini 模拟器 testKeepSiteProgress 回归单条冲突。macOS 共用该界面和逻辑，本次仅类型检查。真实站点与真机待验。

构建及验证见 `.local-data/apple/mix135*`。交付包 `.local-data/delivery/WWP-iOS-0.99.35-135-{iPhone15Pro-iPads,iPhone18ProMax}.ipa` 已校验签名和 SHA256SUMS，覆盖四台设备。保留 0.99.34（134）供回退。

### 2026-12-19 iOS 0.99.34（134）对照站点和本机续播位置

采用站点进度确认框和同步冲突列表按来源分别显示集名、整段时间及总时长。本机已有分集时间时同时标明本集位置。站点一行显示同步记录中的原始集名。没有修改合并逻辑。

本地模拟服务下 iPhone 模拟器 testSyncedChapter 对照站点第 26 集旧标题和本机第 27 集湖心，整段位置均为 16 秒，本集 4 秒。取消后卡片保持原样，未取址或提交进度。iPad mini 模拟器 testSiteResume 回归采用站点进度、并发更新、下架和账号切换。冲突列表另见下方专项测试。macOS 仅类型检查，真实站点和真机待验。

专项测试使用本地模拟服务和临时进度库。站点第 97 集从 16 秒变为 19 秒时，两端首次选择均未提交旧决策，冲突列表更新后再次选择。iPhone 模拟器 testKeepLocalProgress 读四次、写一次，保留第 96 集 3.85 秒。iPad mini 模拟器 testKeepSiteProgress 读四次、零写入，采用第 97 集 19 秒。再次同步后均无冲突。日志见 `.local-data/apple/conflict134bphone.log` 与 `.local-data/apple/conflict134pad.log`，初次测试服务未传版本标识的日志保留为 conflict134phone.log。仅新增测试，不改变安装包。

构建及验证见 `.local-data/apple/cmp134*`。交付包 `.local-data/delivery/WWP-iOS-0.99.34-134-{iPhone15Pro-iPads,iPhone18ProMax}.ipa` 已校验签名和 SHA256SUMS，覆盖四台设备。保留 0.99.33（133）供回退。

### 2026-12-19 iOS 0.99.33（133）按最新详情显示短剧集号

本机分集显示信息增加可选的集号和标题。打开详情时按视频位置重新确定分集，用于首页、历史、搜索及清除确认。没有本机分集信息时保留原始显示。同步记录不变。

iPhone 和 iPad mini 模拟器 testSyncedChapter 使用本地模拟服务，原记录为第 26 集旧标题、整段 16 秒。一次详情请求后显示第 27 集湖心、集内 4 秒。搜索 26 隐藏记录，搜索 27 命中。没有取址或进度提交。macOS 仅类型检查，真实站点及真机待验。

构建与验证见 `.local-data/apple/title133*`，首次测试收起搜索后未返回首页，修正测试导航后见 title133bphone 和 title133pad。交付包 `.local-data/delivery/WWP-iOS-0.99.33-133-{iPhone15Pro-iPads,iPhone18ProMax}.ipa` 已校验签名和 SHA256SUMS，覆盖四台设备。保留 0.99.32（132）供回退。

### 2026-12-19 iOS 0.99.32（132）打开详情补齐本机集内进度

打开短剧详情时，使用已返回的章节和本机记录的片长，换算同一作品下匹配视频的集内进度。只更新本机显示数据，保留同步使用的绝对播放位置。尚未打开详情且没有本机分集信息的记录仍显示整段进度。

iPhone 模拟器 testSyncedChapter 通过本地模拟服务同步第 27 集的 16 秒记录，打开详情后首页显示 00:04，历史列表显示 00:04 / 00:11。详情请求一次，未取址、未提交进度。iPad mini 模拟器 testChapterSwipe 回归横滑、跳转、本机历史及再开播定位。macOS 仅类型检查，真实站点与真机待验。

构建及验证见 `.local-data/apple/sync132*`。交付包 `.local-data/delivery/WWP-iOS-0.99.32-132-{iPhone15Pro-iPads,iPhone18ProMax}.ipa` 已校验签名和 SHA256SUMS，覆盖四台设备。保留 0.99.31（131）供回退。

### 2026-12-19 iOS 0.99.31（131）本机短剧续播卡片显示集内进度

本机播放时将分集进度按站点和会员隔离保存在 UserDefaults 的历史键 .chapters 后缀下。首页卡片、历史列表、清除确认和封面进度使用集内时间。续播定位和同步继续用整段时间。只有视频、作品、位置和时长匹配时才使用本机显示信息。旧记录及仅从其他设备同步来的记录缺少分集数据时仍显示整段进度。

iPhone 模拟器 testChapterSwipe 使用本地模拟服务验证跨集后首页显示第 97 集 00:02，历史列表显示该集时长 00:12，再次打开定位到第 97 集。iPad mini 模拟器 testResumeList 验证单集历史、搜索、续播和清除。macOS 仅类型检查，真实站点与真机待验。

构建及验证见 `.local-data/apple/card131*`。交付包 `.local-data/delivery/WWP-iOS-0.99.31-131-{iPhone15Pro-iPads,iPhone18ProMax}.ipa` 已校验签名和 SHA256SUMS，覆盖四台设备。保留 0.99.30（130）供回退。

### 2026-12-19 iOS 0.99.30（130）播放时显示本集进度

合并短剧的控制栏在集号旁显示本集已播时间和本集时长，下方保留整段时间。单集视频和普通电影仍用单行。集内进度与详情页使用相同计算方法。

本地模拟服务下，iPhone 模拟器 testChapterSwipe 验证跨集前滑、后滑和输入时间跳转后，集号与本集进度同步更新。已检查竖屏截图。iPad mini 模拟器 testMutedEpisodeSwitch 验证横屏选集及静音恢复。macOS 仅类型检查，真实站点和真机待验。

构建、竖屏截图和验证见 `.local-data/apple/live130*`。交付包 `.local-data/delivery/WWP-iOS-0.99.30-130-{iPhone15Pro-iPads,iPhone18ProMax}.ipa` 已校验签名和 SHA256SUMS，覆盖四台设备。保留 0.99.29（129）供回退。

### 2026-12-19 iOS 0.99.29（129）时间跳转显示分集位置

合并短剧使用整段视频的时间输入。跳转面板显示当前和目标集数及集内时间，计算方式与横滑预览相同。清空输入后移除目标预览。

iPhone 模拟器 testChapterSwipe 使用本地模拟服务，验证前后横滑、11 秒对应第 96 集 00:11、12 秒对应第 97 集 00:00、清空输入及跳转后实际集数。两集分界为 11.5 秒，集内时间只显示整秒。iPad mini 模拟器 testTimeJump 回归本地影片片尾限制和横屏跳转。macOS 仅类型检查，真实站点与真机待验。

构建与验证见 `.local-data/apple/j129*`。交付包 `.local-data/delivery/WWP-iOS-0.99.29-129-{iPhone15Pro-iPads,iPhone18ProMax}.ipa` 已校验签名和 SHA256SUMS，覆盖四台设备。保留 0.99.28（128）供回退。

### 2026-12-19 iOS 0.99.28（128）合并短剧横滑预览

同一视频内有多个有效分集时，横滑预览增加目标集数和从该集开始算的时间。保留整段视频时间轴。横滑范围限于当前视频。

iPhone 模拟器 testChapterSwipe 使用模拟服务提供的 24 秒合并短剧，分界在 11.5 秒。前滑显示第 97 集 00:02、整段 00:14，反向滑动显示第 96 集 00:00。两次松手后的实际集数一致，仅取址一次。iPad mini 模拟器 testVideoSwipes 验证本地影片显示普通时间轴且不显示集数，并复测亮度、音量及横滑取消。macOS 仅类型检查，真实站点和真机待验。

构建与验证见 `.local-data/apple/sw128*`。交付包 `.local-data/delivery/WWP-iOS-0.99.28-128-{iPhone15Pro-iPads,iPhone18ProMax}.ipa` 已校验签名和 SHA256SUMS，覆盖四台设备。保留 0.99.27（127）供回退。

### 2026-12-19 iOS 0.99.27（127）缺集时直接重新选集

检测到缺集且还有可选剧集时，提供「重新选集」和「返回详情」。列表定位到缺失集附近，不标记正在播放。关闭列表仍停留在提示页，选择其他集后才重新取址。

本地模拟服务下，目录第 97 集从第 26 秒开始，实际视频只有 24 秒。iPhone 模拟器 testMissingShort 验证关闭再打开、选播另一视频的第 98 集。iPad mini 模拟器 testMissingShortSameFile 验证改选同一视频的第 96 集。两者均核对取址顺序及返回详情后的 119 集计数。macOS 仅类型检查，真实站点及真机待验。

构建与验证见 `.local-data/apple/pick127*`。交付包 `.local-data/delivery/WWP-iOS-0.99.27-127-{iPhone15Pro-iPads,iPhone18ProMax}.ipa` 已校验签名和 SHA256SUMS，覆盖四台设备。保留 0.99.26（126）供回退。

### 2026-12-19 iOS 0.99.26（126）首次选到缺失分集

首次选集定位时也记录实际片长。若该集起点已超出实际片源，提示缺失的集数并允许返回详情，避免从同一文件的前一集开始播放。同一详情页排除已确认无效的分集。普通影片的续播位置越界仍可选择从头播放。

iPhone 模拟器 testMissingShort 通过本地模拟服务直接选择第 97 集，该集目录起点 26 秒，实际片长 24 秒。验证提示、无重播按钮、返回后计数从 120 变为 119，随后选播第 98 集成功。iPad mini 模拟器 testLongSwipe 回归长片跳转、缩短片源后保留原进度和主动从头播放。macOS 仅类型检查，真实站点与真机待验。

构建与验证见 `.local-data/apple/miss126*`。交付包 `.local-data/delivery/WWP-iOS-0.99.26-126-{iPhone15Pro-iPads,iPhone18ProMax}.ipa` 已校验签名和 SHA256SUMS，覆盖四台设备。保留 0.99.25（125）供回退。

### 2026-12-19 iOS 0.99.25（125）切集后保留已核实的分集范围

同一详情页按视频记录播放器读到的实际时长。选集、上下集和详情页计数使用同一组时长。重连后重新测量当前视频。关闭详情页后不持久化，未播放过的片源仍以目录为准。

本地模拟服务下，iPhone 模拟器 testMutedEpisodeSwitch 从第 96 集切至第 98 集后，播放器与详情页的上一集均为第 96 集。第 97 集超出片尾，详情计数由 120 变为 119，仅取址 96、98。iPad mini 模拟器 testLongShortPicker 回归完整 120 集目录的横屏切集与续播。macOS 仅类型检查，真实站点及真机待验。

构建与验证见 `.local-data/apple/chap125*`。交付包 `.local-data/delivery/WWP-iOS-0.99.25-125-{iPhone15Pro-iPads,iPhone18ProMax}.ipa` 已校验签名和 SHA256SUMS，覆盖四台设备。保留 0.99.24（124）供回退。

### 2026-12-19 iOS 0.99.24（124）按片源实际时长过滤短剧分集

每次在线播放器就绪时，用当前视频的实际时长过滤片尾及以后的分集起点。播放器选集和上下集共用过滤结果。其他视频以及播放前的详情页仍依据目录信息，未提前请求其他片源。

本地模拟服务下，iPhone 模拟器 testMutedEpisodeSwitch 验证目录标记 48 秒、实际 24 秒的第 96 至 97 集视频。播放器不显示从 26 秒开始的第 97 集，可静音切至独立的第 98 集并恢复声音。iPad mini 模拟器 testBLShorts 回归正常合并分集、切集和续播。macOS 仅类型检查，真实站点及真机待验。

构建与验证见 `.local-data/apple/chap124*`。交付包 `.local-data/delivery/WWP-iOS-0.99.24-124-{iPhone15Pro-iPads,iPhone18ProMax}.ipa` 已校验签名和 SHA256SUMS，覆盖四台设备。保留 0.99.23（123）供回退。

### 2026-12-19 iOS 0.99.23（123）片源变短时保留续播进度

在线开播和重连时，如果原位置达到或超过新片源时长，先提示用户选择「返回详情」保留进度或「从头播放」重新取址。仅 iOS 更改此行为。

本地模拟服务下，iPhone 模拟器 testLongSwipe 先播放一小时样片到 02:10 之后，再为同一集返回 24 秒样片。验证返回时原续播文案不变，第二次确认从头播放后从前 10 秒内起播。四次取址均为同一集。iPad mini 模拟器 testResumeReconnect 验证普通续播重连位置一致。macOS 仅类型检查，真实站点和真机待验。

构建与验证见 `.local-data/apple/short123*`。交付包 `.local-data/delivery/WWP-iOS-0.99.23-123-{iPhone15Pro-iPads,iPhone18ProMax}.ipa` 已校验签名和 SHA256SUMS，覆盖四台设备。保留 0.99.22（122）供回退。

### 2026-12-19 iOS 0.99.22（122）跳转目标预览

跳转面板允许一键清空并继续输入。格式有误时提示输入方式，超出影片范围时提示片尾时间，合法输入实时显示目标时间。

iPhone 模拟器 testLongSwipe 通过本地模拟服务验证 1:65 格式错误、1:10:00 超时长、两次清空、130 秒预览及跳转到 02:10、续播记录更新。iPad mini 模拟器 testTimeJump 验证片尾限制与横屏跳转。抽取 Swift 解析函数验证 13 种输入。macOS 仅类型检查，真实站点与真机待验。

构建与验证见 `.local-data/apple/preview122*`。交付包 `.local-data/delivery/WWP-iOS-0.99.22-122-{iPhone15Pro-iPads,iPhone18ProMax}.ipa` 已校验签名和 SHA256SUMS，覆盖四台设备。保留 0.99.21（121）供回退。

### 2026-12-19 iOS 0.99.21（121）跳转时对照当前进度

跳转面板显示暂停位置和总时长。使用打开时的时间数据创建面板，修复第一次显示零时长的问题。

iPhone 模拟器 testLongSwipe 用模拟服务播放长片，首次打开显示 01:37 / 1:00:24，查看帮助并取消后仍在 01:37。再次输入 130 秒，查看帮助后提交，验证从 02:10 继续播放并更新续播记录。iPad mini 模拟器 testTimeJump 验证本地片尾限制及横屏跳转。macOS 仅类型检查。真实站点、真机待验。

构建与验证见 `.local-data/apple/jump121*`，首次失败日志 jump121phone 保留，修复后见 jump121bphone 和 jump121pad。交付包 `.local-data/delivery/WWP-iOS-0.99.21-121-{iPhone15Pro-iPads,iPhone18ProMax}.ipa` 已校验签名和 SHA256SUMS，覆盖四台设备。保留 0.99.20（120）供回退。

### 2026-12-19 iOS 0.99.20（120）播放中查看手势帮助

在「跳到指定时间」面板点影片时长旁的问号即可查看播放帮助。关闭后保留输入值。帮助说明了等待地址和载入缓冲两种状态下的不同重试操作。

iPhone 和 iPad mini 模拟器 testPlaybackHelp 覆盖登录页、本地片库及本地播放中打开帮助、保留输入的 9 秒和取消返回。在线共用面板，真实站点与真机待验。macOS 仅类型检查。

构建及验证见 `.local-data/apple/help120*`。首次测试按钮标识重复，保留失败日志供查阅，修复后以 help120bphone、help120pad 为准。交付包 `.local-data/delivery/WWP-iOS-0.99.20-120-{iPhone15Pro-iPads,iPhone18ProMax}.ipa` 已校验签名和 SHA256SUMS，覆盖四台设备。保留 0.99.19（119）供回退。

### 2026-12-19 iOS 0.99.19（119）开播前恢复音量

本地与在线播放器在交给界面前应用当前进程的播放器音量，避免静音切集时等到手势层出现才调低声音。系统音量不变。

iPhone 模拟器 testMutedEpisodeSwitch 使用模拟服务，静音横屏切换短剧第 96 至 97 集，恢复后重复同幅下滑，读数 60% → 21%。iPad mini 模拟器 testRestorePlaybackVolume 验证本地重开、锁定和恢复，重复下滑读数 64% → 28%。macOS 仅类型检查。真实站点和真机首帧听感待验。

构建和验证记录见 `.local-data/apple/mute119*`。交付包 `.local-data/delivery/WWP-iOS-0.99.19-119-{iPhone15Pro-iPads,iPhone18ProMax}.ipa` 已校验签名和 SHA256SUMS，覆盖四台设备。保留 0.99.18（118）供回退。

### 2026-12-19 iOS 0.99.18（118）横滑到片头和片尾

横滑超过影片范围时提示片头或片尾。进度已在边界时不重复跳转，修正最后 0.1 秒向右滑可能倒退的问题。

本地模拟服务下 iPhone 模拟器 testLongSwipe 验证轻滑双向各 6 秒、取消期间继续播放、后退 15 秒到片头和快进 90 秒。iPad mini 模拟器 testVideoSwipes 检查六向手势、取消和切后台再返回。片尾边界通过抽取 Swift 计算逻辑验证，真实站点、真机亮度和听感仍待验。macOS 仅 Swift 类型检查。

保留构建和验证记录 `.local-data/apple/edge118*`。交付包 `.local-data/delivery/WWP-iOS-0.99.18-118-{iPhone15Pro-iPads,iPhone18ProMax}.ipa` 已校验签名和 SHA256SUMS，覆盖四台设备。保留 0.99.17（117）供回退。

### 2026-12-19 iOS 0.99.17（117）等待影片地址时重试

等待 8 秒后可点「重新获取地址」。续播时按钮显示已保存的时间。点击后取消旧请求，等清理完成再从原位置重试。

本地模拟服务下 iPhone 模拟器 testSlowGrant 验证退出取消、等待 24 秒正常开播、续播手动重试。四次请求取消两次，成功取址两次。iPad mini 模拟器 testManualReconnect 回归通过。macOS 仅 Swift 类型检查。真实站点及真机待验。

构建、签名和验证记录保留在 `.local-data/apple/grant117*`。交付包 `.local-data/delivery/WWP-iOS-0.99.17-117-{iPhone15Pro-iPads,iPhone18ProMax}.ipa` 已校验签名和 SHA256SUMS，覆盖四台设备。保留 0.99.16（116）供回退。

### 2026-12-19 iOS 0.99.16（116）续播详情加载

详情请求超时设为 90 秒，加载期间显示片名，续播入口保留集数和上次位置，8 秒后可手动重载。成功和失败响应均核对任务取消状态、重试次数及当前会话。

iPhone 模拟器 testResumeAccess 依次验证第 96 集权限不足、片目不可用、慢加载返回、再次打开并重新加载、24 秒后恢复续播。六次详情请求取消两次，仅两次播放取址。iPad mini 模拟器 testSlowShortCatalog 回归通过。macOS 仅 Swift 类型检查。真实站点与真机待验。构建及诊断见 .local-data/apple/detail116*。交付 .local-data/delivery/WWP-iOS-0.99.16-116-{iPhone15Pro-iPads,iPhone18ProMax}.ipa 已核对签名、SHA256SUMS 与四台设备覆盖。保留 0.99.15（115）供回退。

### 2026-12-19 iOS 0.99.15（115）频道首屏慢加载

分页片单首屏请求超时设为 90 秒，其他分页、随机推荐和搜索保留原超时。片单加载 2 秒后显示频道或搜索提示，8 秒后允许重新加载。重试通过 SwiftUI 任务切换取消旧请求，保留频道和筛选条件。

iPhone 模拟器 testSlowShortCatalog 模拟 BL 短剧 503、慢请求手动重载、等待 24 秒后成功，确认三次请求、一次取消和退出后零会话。iPad mini 模拟器 testBLShorts 验证搜索、选集、续播、切集和退出。macOS 仅 Swift 类型检查。真实站点与真机待验。构建及诊断见 .local-data/apple/cold115*。交付 .local-data/delivery/WWP-iOS-0.99.15-115-{iPhone15Pro-iPads,iPhone18ProMax}.ipa 已核对签名、SHA256SUMS 与四台设备覆盖。保留 0.99.14（114）供回退。

### 2026-12-19 iOS 0.99.14（114）登录阶段提示

登录请求和账号确认分别显示进度，沿用原有 90 秒请求超时与累计等待计时。iPhone 模拟器 testPasscodeConfirmation 单次输入，依次模拟 401、确认 503 和确认延迟 24 秒后成功，退出后服务端无残留会话。iPad mini 模拟器 testLoginRecovery 验证邮箱失败、切换片库、两阶段提示及取消、慢启动和退出清空。macOS 仅 Swift 类型检查，真机和实际站点待验。

本机 .local-data/apple/confirm114* 保存构建、测试和签名记录。交付 .local-data/delivery/WWP-iOS-0.99.14-114-{iPhone15Pro-iPads,iPhone18ProMax}.ipa 已核对签名、SHA256SUMS 和四台设备覆盖。保留 0.99.13（113）供回退。

### 2026-12-20 Android 0.82（82）边缘横滑

Android API 29 起，播放画面中央高度 192 dp 内申请手势排除区，左右各保留至少 12 dp 给系统返回。API 37 只读手机模拟器使用 0.81 的长片验证流程，客户端额外传 `--edge`。画面高度 44% 处从屏宽 6% 到 94% 快进 36 分钟，反向滑回 00:03；再次快进后退半屏至 25:02，重开续播到 25:06。高度 24% 和 76% 处左边缘系统返回均有效。测试使用本地服务，未验证实体机或其他 Android 系统版本。

交付 `.local-data/delivery/WWP-Android-0.82-debug.apk`，签名与 0.81 一致，SHA256SUMS、模拟器覆盖安装和冷启动通过。保留 0.81 供回退、apps/android/app/build 与 .local-data/android/{edge82*,swipe82-adbe.log} 供验证，旧版模拟器诊断日志可评估归档。已关闭本次服务和模拟器。

### 2026-12-20 Android 0.81（81）横滑进度

Android 按完整屏宽和 dp 计算滑动距离，20 dp 内取消，长片滑过 85% 达 36 分钟，分钟和秒分开显示。保留播放器内部音量。macOS 上将 iOS 296 的 PlaybackSwipe 和本次 Gradle Debug 编译的 SwipeSeek 在 5 种宽度、10 种片长上逐点双向比对，61,990 项偏差均在 1 毫秒内。API 37 只读模拟器运行 android_gestures.py 验证 24 秒本地片横滑到 9 秒、后退、亮度恢复、音量、锁定、单双击、横屏播放。未在 Android 实体机上测试。ADB 使用独立 5077 端口和 ADB_MDNS=0，已结束测试服务及模拟器。

2026-12-20 在线长片补测。在 API 37 只读模拟器安装 fixture 包，服务端运行 `node --import tsx apps/apple/test-online.mjs --direct-check --long-swipe`，客户端运行 `python3 -Bu apps/native-tests/android_stream.py --direct --long-swipe`，由客户端负责 adb reverse。时长 1:00:24，本地 HTTP 按范围读取。1080 像素宽，两侧系统返回区各 78 像素，6% 起滑触发返回，7.4% 滑到 92.6% 从 00:03 到 36:03，反向半屏到 25:02，重新打开续播到 25:06。两次取址，退出后无会话，未访问生产服务。保留 .local-data/android/online81c-{client,server}.log，早期端口冲突及边缘误触诊断日志可评估归档。

交付 `.local-data/delivery/WWP-Android-0.81-debug.apk`，签名与 0.80 一致，校验和、模拟器安装版本和冷启动在线影视库入口通过。保留 0.80 供回退、apps/android/app/build 和 .local-data/android/{swipe81*,Compare81.java} 供验证。早期 ADB 失败日志可评估归档。

### 2026-12-19 Android 0.80（80）播放音量记忆

播放器音量仅保留在当前应用进程。创建新播放器时先设置音量，静音时可点恢复声音返回该次下滑前的音量，锁定期间隐藏按钮。系统音量不变。

macOS 上 API 37 只读手机模拟器 android_volume.py 验证静音、锁定、跨影片恢复及反向滑动，调节值 73% → 静音 → 恢复后上滑至 80% → 上一部反向滑回 73%。模拟服务 --direct-check 与 android_stream.py --direct --swipe 验证第 10 秒静音退出，续播至第 14 秒仍静音，可手动恢复。会话归零，测试服务、模拟器和专用 adb 已关闭。未验证真机扬声器、真实网络或 Windows 构建。

交付 .local-data/delivery/WWP-Android-0.80-debug.apk 已核对签名、校验和、安装版本与冷启动首页，保留 0.79 供回退。本机 apps/android/app/build 与 .local-data/android/volume80* 保存当前构建和验证记录。

### 2026-12-19 Android 0.79（79）播放滑动手势

MoviePlayer 的本地和在线播放共用 PlaybackSwipes。左侧上下滑调整当前窗口亮度，进入后台或退出恢复。右侧上下滑调整播放器音量。左右滑动预览、松手跳转，20 dp 内取消跳转，采用 iOS 长片滑动曲线。保留双击和锁定。当前播放器音量不跨播放器实例保存。

macOS 本机 Android API 37 只读手机模拟器运行 android_gestures.py，验证暂停横滑、亮度恢复、音量、锁定、单双击和横屏播放。模拟服务 --direct-check 配合 android_stream.py --direct --swipe 验证进度 4 → 10 秒，返回续播显示 00:10，重开到达 14 秒，退出后会话归零。专用 adb 首次运行因 mDNS 崩溃，重跑仅对测试进程设置 ADB_MDNS=0。模拟器、专用 adb 和模拟服务均已停止。未验证 Android 真机与 Windows 主机构建。

交付 .local-data/delivery/WWP-Android-0.79-debug.apk 已验签、核对 SHA256SUMS、独立安装、版本和冷启动首页。保留 0.77 安装包供回退。本机 apps/android/app/build 保存当前构建，.local-data/android/swipe79* 保存验证与诊断，首次调试服务失败日志可随历史诊断归档。iOS 0.99.13（113）两包再次核对覆盖四台设备，未覆盖安装。

### 2026-12-19 iOS 0.99.13（113）滑回起点取消跳转

横滑时回到起点左右 20 点以内，清除预览目标并显示松手取消。松手不提交跳转，继续向另一侧拖出取消区仍可反向跳转。播放帮助已更新。

iPhone 模拟器 testVideoSwipes 验证六向手势、18 点横滑取消提示和预览清除。iPad mini 模拟器 testLongSwipe 在取消区停留 4 秒，前后进度从 7 秒到 13 秒，轻滑和半屏跳转仍为 6 秒和 90 秒。抽取 Swift 逻辑另验双向滑回和反向拖出。实际折返手势待真机验证。构建与诊断见 .local-data/apple/cancel113*。交付 .local-data/delivery/WWP-iOS-0.99.13-113-{iPhone15Pro-iPads,iPhone18ProMax}.ipa 已核对签名、SHA256SUMS 及四台设备覆盖，保留 0.99.12（112）供回退。

### 2026-12-19 iOS 0.99.12（112）长片横滑微调

长片小幅横滑降低灵敏度，达到半屏后恢复原有比例。45 秒以内的视频保留原手势比例。播放帮助已更新。

iPhone 和 iPad mini 模拟器 testLongSwipe 使用一小时模拟片源，横滑 10% 宽度分别快进和后退 6 秒，半屏快进 90 秒。最终请求和播放记录通过，首次脚本变量错误已修正。iPhone 另验 testLocalSwipeResume 和 testPlaybackHelp。独立 Swift 检查 7007 组距离及片长组合。真机手感待验。本机 .local-data/apple/fine112* 保存构建、测试和签名记录。交付 .local-data/delivery/WWP-iOS-0.99.12-112-{iPhone15Pro-iPads,iPhone18ProMax}.ipa 已验证签名、SHA256SUMS 和四台设备覆盖。保留 0.99.11（111）供回退。

### 2026-12-19 iOS 0.99.11（111）中断后重试

手动继续后观察播放器状态，进入播放才清除中断记录。缓冲时隐藏按钮，仍暂停时可原位重试。调试模拟器可忽略第一次播放请求来验证失败路径。Release 已检查不包含音频模拟参数。

iPhone 模拟器 testAudioDisconnect、testAudioInterruption 通过。iPad mini 模拟器 testResumeReconnect 验证首次恢复失败后时间保持 00:15，重试后到达 00:18。真实通话和耳机断开仍待真机验证。本机 .local-data/apple/retry111* 保存构建、测试与签名记录。交付 .local-data/delivery/WWP-iOS-0.99.11-111-{iPhone15Pro-iPads,iPhone18ProMax}.ipa 已验证签名、SHA256SUMS 及四台设备覆盖，保留 0.99.10（110）供回退。

### 2026-12-19 iOS 0.99.10（110）系统音频中断

本地和在线播放收到 AVAudioSession 中断开始通知时暂停、保存进度、解除触控锁并取消面板自动恢复。中断结束通知不触发自动播放。提示区分系统中断和音频设备断开。

iPhone 模拟器 testAudioDisconnect 和 testAudioInterruption 通过。iPad mini 模拟器 testResumeReconnect 验证在线续播重连后锁定画面，调试代码连续注入中断开始和结束通知，进度在 00:15 保持三秒，点继续后到达 00:18。未模拟真实通话占用期间的系统行为，真机来电待验。macOS 仅 Swift 类型检查。本机 .local-data/apple/call110* 保存构建与验证。交付 .local-data/delivery/WWP-iOS-0.99.10-110-{iPhone15Pro-iPads,iPhone18ProMax}.ipa 已验证签名、SHA256SUMS 和四台设备覆盖，保留 0.99.9（109）供回退。

### 2026-12-19 iOS 0.99.9（109）音频输出设备断开

本地和在线播放收到 oldDeviceUnavailable 后暂停、记录进度并解除触控锁。取消选集、书签或时间面板的自动恢复，显示继续播放按钮。调试模拟器可在打开时间面板时注入断开通知，真机 Release 不含该注入逻辑。

iPhone 和 iPad mini 模拟器 testAudioDisconnect 通过，iPad mini 另验 testTouchLock。iPhone 模拟器 testStartupReconnect 验证重连后模拟断开，取消时间面板后进度保持 00:03 三秒，手动恢复后到达 00:06。未验证真实有线耳机或蓝牙设备切换。macOS 仅 Swift 类型检查。构建和诊断见 .local-data/apple/audio109*。交付 .local-data/delivery/WWP-iOS-0.99.9-109-{iPhone15Pro-iPads,iPhone18ProMax}.ipa 已核对签名、SHA256SUMS 和四台设备覆盖。保留 0.99.8（108）供回退。

### 2026-12-19 iOS 0.99.8（108）播放帮助和版本核对

登录页、在线片库和本地片库的问号打开播放帮助，底部从应用包读取可选择的版本号和构建号。新增缓冲重连说明。iPhone 和 iPad mini 模拟器 testPlaybackHelp 验证登录页、本地片库和进入播放。iPhone 模拟器 testSwipeResume 验证 BL 短剧手势续播、登录后帮助入口，三处均读到 WWP 0.99.8 (108)。

构建和验证见 .local-data/apple/help108*。交付 .local-data/delivery/WWP-iOS-0.99.8-108-{iPhone15Pro-iPads,iPhone18ProMax}.ipa 已核对签名、SHA256SUMS 和四台设备覆盖。保留 0.99.7（107）供回退。真机待验。

### 2026-12-19 iOS 0.99.7（107）按片名和集数组合查找续播记录

继续观看的全部记录支持用空格分隔多个关键词，顺序不限，也支持连写完整片名和集名。搜索仅在当前账号的本机记录内进行。

iPhone 和 iPad mini 模拟器 testResumeList 使用 BL 测试会员，核对组合搜索、无匹配后恢复、96 → 97 → 96 集的播放和单集清除。抽取搜索逻辑另验九组中英文输入。真机待验。本机 .local-data/apple/history107* 保留验证、构建和签名记录。交付 .local-data/delivery/WWP-iOS-0.99.7-107-{iPhone15Pro-iPads,iPhone18ProMax}.ipa 已核对签名、SHA256SUMS 及四台设备覆盖。保留 0.99.6（106）供回退。

### 2026-12-19 iOS 0.99.6（106）续播首帧重连

Apple 播放诊断 loadstart 记录请求起播时间，避免初始定位前读到播放器的零值。其他事件保持原有时钟逻辑。模拟服务 testResumeReconnect 先滑动、关闭并续播，再阻塞媒体请求，检查手动重连取消旧请求、同一播放会话内重新取址、播放恢复并保存进度。iPhone 和 iPad mini 模拟器均从第 11 秒续播并推进至第 14 秒。续播、重试、重新加载三处时间在每台设备上完全一致。macOS 仅 Swift 类型检查，真实网络和真机待验。

本机 .local-data/apple/resume106* 保留首次诊断偏差、修复后测试、构建和签名检查。交付 .local-data/delivery/WWP-iOS-0.99.6-106-{iPhone15Pro-iPads,iPhone18ProMax}.ipa 已验证签名、SHA256SUMS 和四台设备覆盖，保留 0.99.5（105）供回退。

### 2026-12-19 iOS 0.99.5（105）首帧载入时重连

取得播放地址后等待媒体满 8 秒，未锁定时可点立即重连。播放器准备期间使用本次请求的起播位置，取消旧请求后再取址。获取地址本身的等待仍由登录站点的超时策略处理。

本地模拟服务 testStartupReconnect 延迟首个媒体请求，验证旧请求取消、同一集两次取址、恢复播放和退出后显示继续观看。iPhone 邮箱登录通过，iPad mini 邮箱测试遇到系统动画等待后停止，改用测试通行码通过。iPhone testManualReconnect 在 12.33 秒恢复。非零续播首帧、真实网络和真机待验。macOS 仅 Swift 类型检查。构建、测试和诊断见 .local-data/apple/start105*。交付 .local-data/delivery/WWP-iOS-0.99.5-105-{iPhone15Pro-iPads,iPhone18ProMax}.ipa 已核对签名、SHA256SUMS 及四台设备覆盖，保留 0.99.4（104）供回退。

### 2026-12-19 iOS 0.99.4（104）中断滑动

切后台、切换播放器、禁用手势或改变画面尺寸时，清除预览并忽略同次拖动的后续事件。进度拖动期间失去跳转能力也取消此次跳转。已应用的亮度与音量沿用原有恢复规则。

iPhone 和 iPad mini 模拟器 testVideoSwipes 覆盖六向滑动、松手后切后台再返回和再次快进。iPhone 另测 testTouchLock、testLocalSwipeResume，iPad mini 另测 testRestorePlaybackVolume。抽取取消和松手判断的本地 Swift 检查覆盖拖动中重复中断及尺寸变化。真机来电和手指未抬起时的系统中断待验。构建与诊断见 .local-data/apple/interrupt104*。交付 .local-data/delivery/WWP-iOS-0.99.4-104-{iPhone15Pro-iPads,iPhone18ProMax}.ipa 已核对签名、SHA256SUMS 及四台设备覆盖。保留 0.99.3（103）供回退。

### 2026-12-19 iOS 0.99.3（103）登录失败后切换片库

登录失败后临时查看本地片库，返回在线影视库时保留当前表单输入。离开表单只收起键盘，登录成功时在同步进度前清空表单。应用不把密码写入本地存储。iOS 可能弹出保存密码提示，由用户决定是否保存。测试使用模拟账号并选择“以后”。

iPhone 和 iPad mini 模拟器 testLoginRecovery 覆盖四种失败、切换片库、两阶段取消、慢启动成功和退出清空。macOS 仅完成 Swift 类型检查。构建、验证和诊断保留在 .local-data/apple/tabs103*。iPhone 模拟器 testPlaybackAccess（WWP_EXPIRE_ONLY=1）通过播放授权 401 验证。交付 .local-data/delivery/WWP-iOS-0.99.3-103-{iPhone15Pro-iPads,iPhone18ProMax}.ipa 已验证签名、SHA256SUMS 和四台设备覆盖。保留 0.99.2（102）签名包供回退。真机待验。

### 2026-12-19 iOS 0.99.2（102）会话过期时回填邮箱

成功登录的邮箱仅留在当前运行内存，服务端返回登录过期后由登录页一次性取回。过期时不回填密码或通行码，主动退出、切换站点和登录方式清空。常规登录失败及取消仍保留表单输入。

iPhone 模拟器 testPlaybackAccess（WWP_EXPIRE_ONLY=1）和 testLoginRecovery 验证播放授权 401、切换方式、失败重试及两阶段取消。iPad mini 模拟器 testMixedChannels 验证主动退出后邮箱和密码清空。macOS 仅 Swift 类型检查。真机待验。构建和验证见 .local-data/apple/expiry102*、fail102phone.log、logout102pad.log。交付 .local-data/delivery/WWP-iOS-0.99.2-102-{iPhone15Pro-iPads,iPhone18ProMax}.ipa 已核对签名、SHA256SUMS 及四台设备覆盖，保留 0.99.1（101）供回退。

### 2026-12-19 iOS 0.99（100）续播访问提示

从继续观看打开详情失败时保留片名、集数和上次位置。详情接口 403 提示当前账号无法访问，可再次请求详情核对权限。404 提示片目已下架或不可访问，允许重试。返回成功后沿用会员播放授权流程。

iPhone 和 iPad mini 模拟器 testResumeAccess 通过。模拟第 96 集播放、详情 403、404、成功恢复，核对期间无额外播放地址请求，续播时间不早于保存位置。macOS 完成 Swift 类型检查。真实账号和真机待验。本机 .local-data/apple/access100* 为测试、签名和构建记录，.local-data/delivery/WWP-iOS-0.99-100-{iPhone15Pro-iPads,iPhone18ProMax}.ipa 已回检签名与 SHA256SUMS，保留 0.98（99）供回退。

#### 303 暂停横滑遇阻后撤销

testUndoPausedSwipe 在 iPhone 18 Pro 和 iPad Air 11 M2 模拟器通过。两端从 00:03 暂停横滑至 36:03，本地服务实际阻塞三次后半段字节请求。出现等待提示后点撤销，等待 17 秒跨过自动重连期限。截图编码与时钟均为 00:03，仍暂停，无等待或重连按钮。手动播放后到 00:04，每端仅一次取址，无未结束媒体请求。测试与画面保留在本机 .local-data/apple/ 的 undoFrame303、undoAir303 日志及各自 shots 目录。仅扩展测试，未改签名包。

#### 303 暂停横滑重连后的画面核验

在 testPausedSwipeReconnect 使用 160×90 本地样片，中央十二条黑白色块按低位在左编码整秒。恢复后保持暂停三秒，再从应用截图独立解码时间，与播放时钟比对，允许一秒取整误差。在 TEST_RUNNER_WWP_SWIPE_EXPIRED=1 模式下开放前 1/8 字节，确认起播后暂停，横滑再拒绝新范围。iPhone 18 Pro 和 iPad Air 模拟器均解码到第 602 秒，播放时钟 10:02。iPhone 默认阻塞后半段并手动重连，画面 2163 秒，时钟 36:03。三个案例均在恢复播放后确认推进。

保留本机 .local-data/apple/ 下 frames303b、frameAir303、frameManual303 的 .log 和对应 shots 目录，初次起播不足的 frames303.log 可评估归档。仅扩展测试，未改动 303 签名包。

#### 301 播放中横滑遇到 403

2026-12-20，使用 `TEST_RUNNER_WWP_SWIPE_EXPIRED=1` 运行 test-online.mjs 的 testPlayingSwipeReconnect。仅在此模式下将横滑上限设为 10 分钟，首个地址提供一小时样片前 10% 字节，后续越界请求返回 403 并令旧地址持续失效。确认起播后在 1.5× 下横滑，iPhone 18 Pro 和 iPad Air 模拟器目标均为 10:05。同一会话各两次 403、一次自动重试，重试位置分别为 605.149、605.336 秒。恢复后约 5.5 秒内从 10:10 播到 10:18 和 10:19，未完成请求均为零。未连接生产片源。

保留 `.local-data/apple/{exp301c,expAir301c}.log`。实验日志 exp301、expAir301、expAir301b 可评估归档，分别对应早期拒绝策略、未取新地址及尚未起播即跳转。仅更新测试，签名包不变。

#### 300 合并短剧跨集撤销

2026-12-20，扩展 testChapterSwipe，iPhone 18 Pro 和 iPad Air 11 M2 模拟器通过。使用本地 BL 会员样片，暂停在整段 00:18（第 97 集 00:06），从横向 94% 滑到 6%，预览和落点均为第 96 集 00:00。撤销按钮标明第 97 集 00:06，点击恢复整段 00:18，保持暂停。保留 `.local-data/apple/chapterUndo300.log` 和 `.local-data/apple/chapterUndo300Air.log`。未改发布包。

#### 300 暂停横滑边界

2026-12-20，iPhone 18 Pro 模拟器用本地服务运行 `test-online.mjs` 的 `-only-testing:WWPUITests/OnlineTests/testPausedSwipeBounds`，默认 1:00:24 样片和设置 `TEST_RUNNER_WWP_SHORT_BOUNDS=1` 的 00:24 样片均通过。暂停后从横向 6% 滑到 94%，分别从片头到 36:00 和 00:21。再次滑至片尾，保留末尾 0.1 秒，显示 1:00:23 和 00:23。重复触边及反向滑回片头时，七次手势的预览与实际读数均一致且保持暂停。记录在 `.local-data/apple/{bound300b,shortbound300}.log`，首次未配置测试账号权限的 bound300.log 可归档。仅更新测试，未重新打包。

#### 187 升级到 303 的模拟器验收

2026-12-20，iPhone 18 Pro 和 iPad Air 11 M2 模拟器以本地样片运行 test-upgrade-resume.py --hidden-swipe-after-upgrade --background-before-upgrade --background-seconds 5。187 在 00:06 保存，后台五秒后升级至 303，续播至 00:09。隐藏控制栏双击快进、暂停、横滑 36 分钟后画面 36:14。改为 10 分钟档，退出立即终止应用，重开恢复 36:14，实际播放由 36:15 到 36:17，暂停后左滑至 26:17。两端三次截图解码时间均与播放器时钟一致。每端仅签发一次登录，校验三次，登出后会话归零。未测实体设备及生产片源。

保留 187 基线及 .local-data/apple/upgrade303/ 的 current.app、phonelimit.log、airlimit.log 和对应 shots 目录，升级到 301 的旧诊断可评估归档。仅扩展测试，303 签名包不变。

#### 187 升级到 301 的模拟器验收

2026-12-20，iPhone 18 Pro 和 iPad Air 11 M2 模拟器分别用本地服务执行 `apps/apple/test-upgrade-resume.py --hidden-swipe-after-upgrade --background-before-upgrade --background-seconds 5`。187 保存 00:07 后退到后台，五秒后升级至 301，继续播放到 00:10。隐藏控件后双击、暂停、大幅滑动 36 分钟，改上限为 10 分钟，退出播放立即终止应用。重新启动恢复 36:15，实际播放从 36:16 到 36:18。暂停后大幅左滑准确回到 26:18，仍暂停。测试结束恢复 36 分钟设置。每端签发一次登录、校验三次、取片三次，登出后无活动会话。未测实体设备或生产会员。

保留 187 基线和本机 `.local-data/apple/upgrade301/{current.app,phonelimit.log,airlimit.log}`。300 的模拟器日志可评估归档。本次仅扩展测试，301 签名包未变。

#### 187 升级到 300 的模拟器验收

2026-12-20，iPhone 18 Pro 和 iPad Air 11 M2 模拟器以本地服务运行 `apps/apple/test-upgrade-resume.py --hidden-swipe-after-upgrade --background-before-upgrade --background-seconds 5`。187 保存 00:07，后台五秒后升级到 300，播放至 00:10。隐藏控件后双击快进、暂停并横滑 36 分钟，保存 36:15。立即终止并重启后点击续播，两端均读到 36:16，两秒后 36:18。每端登录一次、校验三次、取片三次，登出后活动会话归零。未测真机与生产会员。

保留本机 `.local-data/apple/upgrade187to200/build/Build/Products/Debug-iphonesimulator/WWP.app` 和 `.local-data/apple/upgrade300/{current.app,phonewait5b.log,airwait5b.log}`。首次读取短暂暂停提示超时的 phonewait5.log 可归档。

#### 187 升级到 296 的模拟器验收

2026-12-20，iPhone 18 Pro 和 iPad Air 11 M2 模拟器使用本地测试服务运行 `apps/apple/test-upgrade-resume.py --hidden-swipe-after-upgrade --background-before-upgrade --background-seconds 5`。旧版在 00:07 退出播放，退到后台五秒后覆盖安装 296，保留登录和 00:07，续播到 00:10。隐藏控制栏双击快进、暂停后横滑快进 36 分钟，退出播放立即终止应用，重启恢复 36:16。每端签发一次会话、校验三次，退出账号后活动会话为零。未验证实体设备和生产会员。

保留 `.local-data/apple/upgrade296/{current.app,phonewait5.log,airwait5.log}` 及 upgrade187to200 的 187 基线。新增测试选项在工作树中，未修改 296 播放器。早期模拟器诊断日志可评估归档。

#### 187 升级到 291 的模拟器验收

2026-12-20，iOS 27 的 iPhone 18 Pro 和 iPad Air 11 M2 模拟器均通过 `apps/apple/test-upgrade-resume.py --hidden-jump-after-upgrade --background-before-upgrade --background-seconds 5`。187 退出播放并在后台等待 5 秒，覆盖安装 291 后无需重复登录，详情仍显示 00:07，续播至 00:10。控件隐藏时双击快进、中央双击暂停、单击显示控件，退出播放器后立即终止应用，重启均恢复至 00:16。每端本地测试服务仅签发一次登录，校验三次，退出账号后活动会话为零。尚未验证生产账号及实体设备升级。

本机保留 `.local-data/apple/upgrade291/{current.app,phonewait5.log,airwait5.log}` 和 `upgrade187to200` 下的 187 模拟器基线。旧版模拟器升级日志可评估归档。

#### 187 升级到 276 的模拟器验收

2026-12-20，iOS 27 iPhone 18 Pro 和 iPad Air 11 M2 模拟器运行 `apps/apple/test-upgrade-resume.py --hidden-jump-after-upgrade --background-before-upgrade --background-seconds 5`。两端旧版退出播放时显示 00:07，后台等待五秒后覆盖安装，进入片库无需再登录，详情页保留 00:07，续播到 00:10。工具栏隐藏后双击快进、中央双击暂停、单击显示控件，退出播放立即终止应用，再次启动恢复 00:16。主动退出账号重启后均停在登录页。每次测试仅签发一次本地测试会话，结束时无活动会话。未使用生产账号。

保留 `.local-data/apple/upgrade276/{current.app,phonewait5.log,airwait5.log}` 和 `.local-data/apple/upgrade187to200/build/Build/Products/Debug-iphonesimulator/WWP.app` 用于复测。upgrade258 和 upgrade265 的历史记录可评估归档，本次保留原件。

#### 187 升级到 265 的模拟器验收

2026-12-20，iOS 27 iPhone 18 Pro 和 iPad Air 11 M2 模拟器运行 `apps/apple/test-upgrade-resume.py --hidden-jump-after-upgrade --background-before-upgrade --background-seconds 5`。两端旧版退出播放时显示 00:07，后台等待五秒后覆盖安装，进入片库无需再登录，详情页保留 00:07，续播到 00:10。工具栏隐藏后双击快进、中央双击暂停、单击显示控件，退出播放立即终止应用，再次启动恢复 00:16。主动退出账号重启后均停在登录页。每次测试仅签发一次本地测试会话，结束时无活动会话。未使用生产账号。

保留 `.local-data/apple/upgrade265/{current.app,phonewait5.log,airwait5.log}` 和 `.local-data/apple/upgrade187to200/build/Build/Products/Debug-iphonesimulator/WWP.app` 用于复测。之前的 upgrade258 模拟器记录可评估归档。

#### 321 真机续签检查

在 macOS 上运行以下只读命令，以已交付的 321 包为基准，查找两台 iPhone 和 iPad Air 的续签候选。不会请求新描述文件、写入钥匙串或操作设备上的应用。

```sh
python3 apps/apple/verify-ios-delivery.py 0.101.20 321 --check-renewal --model iPhone16,1 --model iPhone19,7 --model iPad14,8 --expect 3 --require-source --min-hours 96
```

检查 Xcode 和 MobileDevice 本地配置目录。候选必须匹配应用、团队、钥匙串访问组、开发调试权限、可用签名身份和目标设备。到期日须晚于该设备现有包的最晚到期日，并超过从现在起的最低剩余小时数。此模式允许已过期的历史包参与比较。返回 0 表示每台都有候选，2 表示覆盖不足，1 表示校验失败。实际续签仍需验证新包签名和设备安装结果。2026-12-20 首次检查三台均无延长有效期的候选，记录在 .local-data/apple/renewal321.log。python3 apps/apple/test_ios_delivery.py 共十项通过。

#### 321 升级到 348 的真机验收

2026-12-20 21:23 在构建 Mac 上回读 iPhone 15 Pro、iPhone 18 Pro Max 和 iPad Air 11 英寸 M2，三台均安装 0.101.20（321）。两套 348 包的签名、钥匙串组与 321 一致。iPad mini 不参与。当前两套开发描述文件分别于上海时间 2026-12-24 21:40 和 21:44 到期。只读检查未找到更晚到期的本地候选。此记录只证明升级前的设备和签名状态。

在原生应用工作树根目录运行。第一条供安装前核对，第二条供安装后核对。仅在收到安装指令后覆盖对应型号，避免卸载导致本地数据丢失。

```sh
python3 apps/apple/verify-ios-delivery.py 0.101.47 348 --upgrade-from 0.101.20 321 --check-before-upgrade --model iPhone16,1 --model iPhone19,7 --model iPad14,8 --expect 3 --require-source
python3 apps/apple/verify-ios-delivery.py 0.101.47 348 --check-installed --model iPhone16,1 --model iPhone19,7 --model iPad14,8 --expect 3 --require-source
```

1. 升级前记下普通影片的观看位置并退出播放，回到主屏等五秒。升级后确认播放帮助显示 0.101.47（348），有效会话能恢复。普通片库、短剧、搜索、片单和续播均不应出现受保护片名。片单刷新失败时旧缓存不应闪现。
2. 有专区权限的家长从「专区」进入。自动登录后首次设置用当前邮箱账号密码验证，再输入两次 6 位 PIN。未解锁时检查没有具体区域名称。忘记 PIN 只能由最初设置家长锁的账号重置。每台设备独立设置，完成后再交给儿童。
3. 选择有权观看的区域，核对升级前进度和实际续播位置。切到后台或本地片库再返回，应看到解锁页。返回普通片库后，专区记录及专区搜索词不可见。普通影片在系统支持时可使用画中画，专区不显示画中画入口。
4. 普通影片分别双击画面左、中、右，均应切换播放和暂停。左右横滑检查进度，左侧上下滑检查亮度，右侧上下滑与系统音量键交叉核对。缓冲期间观察胶片转盘和传输速度。带「设备」的数值为设备总流量。
5. iPhone 横屏验证 PIN 表单焦点和取消操作。iPad Air 检查窗口、全屏和铺满，确认保留底部时硬字幕完整。记录设备型号、系统版本和复现步骤，避免在日志中记录密码、PIN、个人观看记录和临时片源地址。

#### 187 升级到 321 的真机验收

音量专项验证：低音量下滑到静音，切换耳机和扬声器后确认旧恢复按钮消失或拒绝恢复，实体键改音量后确认撤销不会覆盖新值。

亮度专项验证：左侧滑动后等待五秒，从时间面板打开播放帮助，恢复原亮度并核对屏幕。再次滑动后从控制中心改亮度，回到播放并退出，确认系统新值保留。

升级前运行以下只读检查。2026-12-20 在 Mac 上核对两台 iPhone 和 iPad Air，277 验收时三台均为 0.99.87（187）。278 复查时 iPhone 18 Pro Max 两次查询失败，另两台仍为 187。279 复查时 iPhone 15 Pro 查询失败，另两台离线。281 至 294、296 至 298、300 至 301、303 至 318 首次检查时三台均离线。318 再查和 319 检查时 iPad Air 为 187，两台 iPhone 离线。320 检查时 iPhone 15 Pro 和 iPad Air 为 187，iPhone 18 Pro Max 离线。321 安装前三台均为 187。新旧描述文件均覆盖目标，签名身份和钥匙串组一致。旧包仅用于身份和覆盖范围比对，不要求其描述文件仍有效。安装后改用 `--check-installed` 核对新版，两项检查互斥。

```sh
python3 apps/apple/verify-ios-delivery.py 0.101.20 321 --upgrade-from 0.99.87 187 --check-before-upgrade --model iPhone16,1 --model iPhone19,7 --model iPad14,8 --expect 3 --require-source
```

目标为两台 iPhone 和 iPad Air。升级前退出播放，记下当前影片和进度，回到主屏后等 5 秒再安装。采用覆盖安装，保留原有数据。安装后按以下顺序检查。

1. 从播放帮助核对版本 0.101.20（321）。有效会话应直接进入片库，原来的影片应能从记录位置继续播放。若需要重登，记录提示内容，不记录密码或令牌。
2. 使用有权访问的影片测试真实播放。BL 会员检查短剧频道、搜索、详情、选集与连播。确认退出重开保留进度。记录首帧耗时和卡顿发生的位置。
3. 在较低音量下，右侧上下滑并与系统控制中心和实体音量键交叉检查。耳机断开应暂停，选集后仍应暂停，点继续播放才恢复。左侧调亮度后退出应恢复，切后台手动调整后的亮度应保留。
4. 画面横滑并撤销，双击两侧累计跳转，拖进度条时上移精调。倍速菜单选长按 4×，松手应回到原速。影片不支持高速时长按最高 2×。
5. iPad Air 分别验证窗口、全屏与铺满。检查硬字幕底行是否完整，窗口外轻点或滑动应不改变播放状态。iPhone 横屏检查常用倍速和更多倍速。

记录设备型号、系统版本、影片与集数、操作和实际结果。只读版本核对与模拟器结果均不能代替真机验收。

#### 真机安装包预检

在装有 Xcode 的 Mac 上从仓库根目录运行以下命令。Windows 无法本地运行 Apple 签名与设备工具，可在构建 Mac 上执行本检查。默认读取 .local-data/delivery，可用 --delivery 指定可信的本地交付目录。

```sh
python3 apps/apple/verify-ios-delivery.py 0.101.20 321 --expect 4 --require-source
python3 apps/apple/verify-ios-delivery.py 0.101.20 321 --model iPhone16,1 --model iPhone19,7 --model iPad14,8 --expect 3 --require-source --check-installed
```

逐包校验 SHA256SUMS、应用签名、版本、签名证书与描述文件匹配、描述文件有效期及已配对 iOS 真机覆盖。第一条检查全部配对设备的签名覆盖。第二条只读核对两台 iPhone 和 iPad Air 的已安装版本。每个 --model 必须唯一匹配一台配对设备，重复、缺失或匹配多台时停止。--expect 指筛选后的预期设备数。可用 --min-hours 设定期望的剩余有效小时数。仅报告设备型号，不打印设备标识。临时解包与设备清单在执行结束时自动清理。配对清单含离线设备，预检不安装应用，不证明设备可启动。

2026-12-19 实机只读核对记录见 `.local-data/apple/pick127-installed-check.log`。两台 iPad 均为 0.72（73），两台 iPhone 离线。0.99.27（127）的两个包覆盖四台配对设备，描述文件于 12 月 24 日晚到期。未执行安装。

版本查询首次给 devicectl 10 秒，工具报告 timed out 或进程超时才重试一次，第二次给 20 秒。每次进程另留 5 秒退出时间。离线直接跳过。连续超时列为 unverified，不输出原始设备诊断。运行 `python3 apps/apple/test_ios_delivery.py` 可在 macOS 和 Windows 离线测试判断逻辑，实际设备查询需要 macOS 和 Xcode。

加 --check-installed 后，包校验通过才按配对设备逐台只读查询 WWP 的版本号和构建号。matched 为两项都匹配，different 为版本或构建不同，missing 为查询成功但没有 WWP，offline 为设备离线，unverified 为超时或无法确认。全部匹配返回 0，包校验失败返回 1，设备未全部确认匹配返回 2。只读检查不会安装、启动或结束应用，也不验证播放。运行 python3 apps/apple/test_ios_delivery.py 可在无设备的环境验证报告逻辑。

2026-12-19 本机 .local-data/apple/installed113.log 和 installed73.log 记录交叉检查。两台 iPad 实际为 0.72（73），两台 iPhone 离线。0.72 和 0.99.13 两组本地 IPA 的描述文件均于北京时间 2026-12-24 21:40:29 和 21:44:01 到期。设备实际签名期限未单独读回。

0.99（100）两包覆盖四台设备，描述文件于北京时间 2026-12-24 21:40:29 和 21:44:01 到期。验证日志 .local-data/apple/access100-preflight.log，缺包、缺设备覆盖、有效期不足和校验不符的临时副本测试记录 .local-data/apple/access100-negative.log。交付包保持原样。

### 2026-12-19 iOS 0.98（99）剧集进度兼容

移除播放界面的线路状态和旧线路显示名称。每集独立读取历史中的兼容字段，未记录的集使用既有同步格式默认值。播放请求仍只发送影片标识与播放会话元数据。登录页的连接设置仍用于切换服务站点。

iPhone 模拟器 testResumeList 通过，验证第 96、97、96 集的直接播放、续播及单集清除。macOS Swift 类型检查和双客户端 ProgressChecks 通过。首次旧断言把停用同步后的本机清除视为同步删除。现在分别检查重新启用同步时服务端版本不变及启用同步后只删除选中记录，38 次读取、14 次写入，剩余会话为零。未复测本版 iPad、Windows 或真机。

本机 .local-data/apple/compat99* 保存测试、诊断、构建及签名验证记录，最终同步结果见 compat99bsync.log。交付 .local-data/delivery/WWP-iOS-0.98-99-{iPhone15Pro-iPads,iPhone18ProMax}.ipa 已核对签名和 SHA256SUMS，保留 0.97（98）供回退。

#### 0.98 会员短剧入口与搜索

iPad mini 模拟器 testBLShorts 通过。纯 BL 测试会员登录后默认选中短剧频道，验证搜索、跨段选集、续播、重播及 1.5 倍自动连播，换普通测试账号后入口隐藏。iPhone 模拟器新增 testMixedChannels 通过。影视和 BL 双权限测试账号默认显示推荐，综合搜索包含短剧，进入短剧频道后搜索只在本频道内进行，搜索结果可播放第 1 集。退出并切换无短剧权限账号后，入口及短剧标记均消失。

两个用例分别通过 apps/apple/test-online.mjs 单独运行。日志见 .local-data/apple/bl99pad.log 和 mixed99phone.log。均使用本地样片和模拟会员，未验证生产权限配置或真机。本次仅更新测试及文档，沿用 0.98（99）安装包。

### 2026-12-19 iOS 0.97（98）每部作品一张续播卡片

在线影视库横栏按 assetKey 取最近一条记录，全部列表仍展示各集，支持左滑清除单集并确认。沿用此前清除范围和同步规则。计数显示全部记录条数。

iPhone 和 iPad mini 模拟器 testResumeList 通过。播放 96、97、96 集，核对首页切换、全部记录、取消和确认清除第 97 集以及第 96 集保留。iPad 自动化等待动画通知耗时较长，原进程自行恢复。macOS 仅完成 Swift 类型检查。真机待验。构建、签名、日志与诊断见 .local-data/apple/card98*，其中截图和采样为归档候选。交付 .local-data/delivery/WWP-iOS-0.97-98-{iPhone15Pro-iPads,iPhone18ProMax}.ipa 已核对签名及 SHA256SUMS，保留 0.96（97）供回退。

#### 双模拟器跨集续播

沿用下文双模拟器同步回归命令，将测试名换为 testPairedHistory。0.97（98）在 iPhone 模拟器播放第 97 集到第 4 秒，iPad mini 模拟器同步后回看第 96 集到第 5 秒。原 iPhone 再登录时首页只有第 96 集卡片，全部列表保留两集。点卡片进入详情后续播第 96 集，读到第 6 秒。本地测试服务核对写入顺序和三次媒体请求，退出后无残留会话。日志 .local-data/apple/history98.log。未接触生产账号，签名包不变。

### 2026-12-19 iOS 0.96（97）查找续播记录

在线影视库“继续观看”旁新增“全部”，按原有进度顺序显示片名、集数、播放时间和总时长。可按片名或集数过滤，忽略空白。选择后结束搜索并打开对应详情，沿用会员权限检查和续播流程。

iPhone 与 iPad mini 模拟器 testResumeList 通过。模拟 BL 账号依次播放第 96、97 集，搜索 96 后第 97 集隐藏，选择第 96 集并续播成功，再返回影视库退出登录。首次 iPhone 搜索未退出导致多一次返回，已修复。日志和构建记录在 .local-data/apple/list97*，成功记录为 list97phone2.log 和 list97pad.log。交付 .local-data/delivery/WWP-iOS-0.96-97-{iPhone15Pro-iPads,iPhone18ProMax}.ipa 已核对签名和 SHA256SUMS，保留 0.95（96）供回退。未覆盖真机。

### 2026-12-19 iOS 0.95（96）播放手势说明

登录后的在线影视库与本地片库顶部均可点问号查看播放手势、音量限制和防误触操作。仅由用户主动打开。

iPad mini 模拟器通过 testPlaybackHelp、testVideoSwipes，验证四项说明、关闭后播放和各方向滑动。iPhone 模拟器通过 testSwipeResume，覆盖 BL 短剧续播、从在线影视库打开说明以及关闭后退出登录。本机 .local-data/apple/help96* 保存构建、测试及签名回检记录，.local-data/delivery/WWP-iOS-0.95-96-{iPhone15Pro-iPads,iPhone18ProMax}.ipa 已回检签名及 SHA256SUMS，保留 0.94（95）供回退。真机待验。

#### 0.95 本地播放跨重启续播

iPhone 和 iPad mini 模拟器通过 testLocalSwipeResume。24 秒内置样片横滑预览第 11 秒，关闭后保存第 12 秒，终止并重新启动应用后仍为第 12 秒。再次播放后向左滑动画面宽度的四分之一，预览第 7 秒，关闭保存第 8 秒。再开后滑回片头立即关闭，按钮恢复“立即播放”。使用独立测试历史，未涉及真实用户文件。初测记录在 .local-data/apple/localSwipe96*.log，含部分回退的最终结果在 .local-data/apple/partial96*.log。本轮只增加测试与文档，沿用 0.95（96）安装包。

### 2026-12-19 iOS 0.94（95）滑回片头后的续播

在线播放器收到手动跳转至第 1 秒之前的请求时，立即移除当前视频的旧进度。此后播放满 1 秒仍按原规则记录。普通加载没有手动跳转事件，不触发该清除逻辑。

testSwipeResume 在模拟 BL 会员第 96 集验证快进、关闭、重开、滑回片头、关闭和再次重开。iPhone 和 iPad mini 模拟器预览、保存、重开读数分别为 10/10/11 秒和 11/11/12 秒。退回片头后旧时间消失，再开均在前 5 秒。跨模拟器同步见下节，真机待验。日志和构建见 .local-data/apple/resume95*，交付 .local-data/delivery/WWP-iOS-0.94-95-{iPhone15Pro-iPads,iPhone18ProMax}.ipa 已回检签名及 SHA256SUMS，保留 0.93（94）供回退。

#### 双模拟器同步回归

在 macOS 用 xcrun simctl list devices available 选择两台不同的 iOS 模拟器，将 UUID 分别赋给 PHONE_ID 和 PAD_ID。测试服务只监听回环地址，使用临时会员和独立进度存储。请单独运行此用例，避免多个构建同时使用 .local-data/apple/build。

```sh
WWP_SECOND_SIMULATOR="$PAD_ID" node --import tsx apps/apple/test-online.mjs \
  -destination "platform=iOS Simulator,id=$PHONE_ID" \
  -only-testing:WWPUITests/OnlineTests/testPairedSwipe
```

0.94（95）本机 .local-data/apple/pair95round2.log 记录三次第 96 集播放。iPhone 快进后写入 10.31 秒，iPad 读到第 11 秒并滑回片头，服务端记录清空。原 iPhone 再登录时从第 1 秒播放，退出时写入 1.93 秒。无异常请求或残留会话。pair95.log 是首次单向验证，pair95round.log 为编译诊断，均保留。未访问生产服务，未更改签名包。

### 2026-12-19 iOS 0.93（94）旋转期间取消滑动

播放器宽高变化至少 1 点时取消当前拖动，清除预览，不提交旧的跳转目标。已经调节的亮度和音量保持，松手后可重新滑动。

本机 .local-data/apple/rotate94.swift 抽取尺寸变化和松手判断，模拟旋转、窗口缩放、亚点变化和后续手势。iPhone 模拟器 testTouchLock、testVideoSwipes 与 iPad mini 模拟器 testLongShortPicker 通过。按住屏幕同时旋转仍需真机验证。构建、测试与签名记录在 .local-data/apple/rotate94*，.local-data/delivery/WWP-iOS-0.93-94-{iPhone15Pro-iPads,iPhone18ProMax}.ipa 已核对签名及 SHA256SUMS，保留 0.92（93）供回退。

### 2026-12-19 iOS 0.92（93）恢复声音

右侧滑至播放器音量为零后显示“恢复声音”，轻点恢复静音这次滑动之前的播放器音量，系统音量不变。触控锁定期间隐藏按钮。同一次应用运行中重新打开影片仍可恢复。

iPhone 和 iPad mini 模拟器 testRestorePlaybackVolume 通过。首次固定比例断言未适配播放器高度，改为比较等距离滑动。静音前和恢复后再次等距离下滑分别为 60% 与 21%、64% 与 28%。iPhone testVideoSwipes 与 iPad testTouchLock 通过。真机待验。本机 .local-data/apple/mute93* 保存构建和测试记录，最终结果见 mute93retry*.log。交付 .local-data/delivery/WWP-iOS-0.92-93-{iPhone15Pro-iPads,iPhone18ProMax}.ipa 已回检签名和 SHA256SUMS，保留 0.91（92）供回退。

#### 0.92 BL 短剧跨集静音回归

用 node --import tsx apps/apple/test-online.mjs 加模拟器 -destination 和 -only-testing:WWPUITests/OnlineTests/testMutedEpisodeSwitch 单独运行。模拟 BL 会员从 120 集列表打开第 96 集，竖屏静音，横屏选第 97 集，确认恢复按钮可点，恢复后转竖屏重复等距离下滑。服务端仅收到 96、97 两集请求，退出后会话归零。

iPad mini 记录 64% 和 28%，iPhone 记录 60% 和 21%。iPhone 首次转回竖屏立即拖动时未读到短时提示，改为确认竖屏和播放就绪后等一秒再拖动通过。真机仍需检查旋转过程中即时滑动和实际声音。本机 .local-data/apple/episodeMute93* 保留首次失败及复测，成功记录为 episodeMute93pad2.log、episodeMute93phone2.log。本轮仅修改测试与文档，沿用 0.92（93）签名包。

### 2026-12-19 iOS 0.91（92）横滑距离

横滑预览第一行显示方向和跳转秒数，第二行显示目标与总时长。距离按片头片尾限制后的目标计算，不足一秒单独提示。

iPhone 模拟器 testVideoSwipes、testTouchLock 与 iPad mini 模拟器 testLongShortPicker 通过，横屏样片双向提示各 10 秒并核对落点。片头片尾、长片和不足一秒的计算单独验证。真机待验。本机 .local-data/apple/delta92* 保存验证和构建记录，.local-data/delivery/WWP-iOS-0.91-92-{iPhone15Pro-iPads,iPhone18ProMax}.ipa 已回检签名与 SHA256SUMS，保留 0.90（91）供回退。

#### 0.91 触控锁回归

iPhone 和 iPad mini 模拟器 testTouchLock 通过。锁定时分别向下滑动左右区域，旋转解锁后再从两侧下滑约 16% 屏高，检查提示落在 70% 至 80%。模拟器屏幕可能始终读回固定亮度，模拟器改用上一次请求值作为下一次滑动的起点，真机继续读取屏幕亮度。初次失败记录保留，测试改为从画面中部连续上滑两次建立亮度基准。

iPad mini 在线样片 testSlowStart 中锁定后横滑，实际经过 4.17 秒，进度由 3 秒到 7 秒。最终记录在 .local-data/apple/lock92phone3.log、lock92pad3.log 和 lock92online.log。lock92-build* 为模拟器构建和诊断缓存，后续归档候选。未重新签发或安装真机包。

#### 0.91 真机验收清单

安装前通过 devicectl 读回两台 iPad 均为 0.72（73），两台 iPhone 当时离线。0.72 和 0.91 两组 IPA 均通过 SHA256 校验。0.91 的两个签名分别覆盖两台 iPad 与 iPhone 15 Pro、单独的 iPhone 18 Pro Max，描述文件均于北京时间 12 月 24 日 21 时起陆续到期。

- 使用 BL 会员打开短剧，确认能选择剧集并播放。横竖屏各试一次以下手势。
- 左侧上下滑，观察实际屏幕亮度。切集检查亮度保持，退出检查亮度恢复。切后台后手调系统亮度，返回时检查手动值保留。
- 在系统音量适中时右侧下滑至静音，再上滑恢复，确认扬声器听感和百分比变化一致。
- 横滑检查预览和松手后的播放位置，分别试片头后退和临近片尾快进。锁定播放控制后再滑动，确认无变化，解锁后再试。
- 退出并重新打开同一集，确认从刚才的进度续播。安装和启动成功不能替代上述验收。

### 2026-12-19 iOS 0.90（91）加载期间的手势

播放器出现后可上下滑调节亮度和播放器音量。横滑仍需影片就绪，播放器替换时清空旧手势状态。触控锁继续禁用全部滑动操作。

iPad mini 模拟器 testSlowStart 验证延迟首帧时两侧滑动提示、取消加载及重新播放。iPhone 模拟器 testVideoSwipes、testTouchLock 通过。真机待验。本机 .local-data/apple/loading91* 保存构建、测试和签名回检记录，.local-data/delivery/WWP-iOS-0.90-91-{iPhone15Pro-iPads,iPhone18ProMax}.ipa 已核对 SHA256SUMS，保留 0.89（90）供回退。

### 2026-12-19 iOS 0.89（90）播放亮度

本次播放期间切集和重试共享亮度设置。退出或进入后台恢复原亮度，返回时若亮度已由用户调整则保留新值。

iPhone 模拟器通过 testVideoSwipes 和 testTouchLock，iPad mini 模拟器通过在线样片 testLongShortPicker。模拟屏幕测试覆盖前后台切换、外部调整和更换屏幕。真机亮度与音量待验。

本机 .local-data/apple/light90* 保留测试、构建与签名验证记录，.local-data/delivery/WWP-iOS-0.89-90-{iPhone15Pro-iPads,iPhone18ProMax}.ipa 已回检签名和 SHA256SUMS。保留 0.88（89）供回退。当前开发描述文件 12 月 24 日到期。

### 2026-12-19 iOS 0.88（89）画面滑动手势

本地和在线播放共用 CinemaVideo。画面左半上下滑调整屏幕亮度，离开播放或切到后台恢复手势前的亮度。右半上下滑调节播放器相对音量，在当前应用进程内保留，最大值受设备音量限制。左右滑预览目标，松手调用现有跳转流程，向右快进、向左后退，满屏跨度取片长与 180 秒的较小值。上下控制区与侧边缘留给系统操作，锁定时不响应。

iPhone 18 Pro 模拟器通过 testVideoSwipes、testTouchLock，验证亮度和音量双向提示及锁定。iPhone 和 iPad mini 模拟器通过在线样片 testLongShortPicker，横屏核对预览目标与跳转后的实际播放进度，含 1.5× 倍速、切集和续播。首次 iPad 立即读取未达到预期，回归改为在第 95 集比对预览并等待播放器时间更新。屏幕实际亮度、音量听感和真机播放待验。

本机 .local-data/apple/swipe89* 保存构建、签名回检及测试日志，最终结果见 swipe89local.log、swipe89online.log、swipe89pad2.log。 .local-data/delivery/WWP-iOS-0.88-89-iPhone15Pro-iPads.ipa 与 WWP-iOS-0.88-89-iPhone18ProMax.ipa 已检查版本、签名和 SHA256SUMS。描述文件 2026-12-24 到期，未覆盖真机，保留 0.87 供回退。

### 2026-12-19 iOS 0.86（87）从全部剧集续播

短剧详情页的「全部剧集」在「上次看到」下方显示视频保存时间。点选该集从保存处播放，其他集仍从集首播放。按视频和集号共同匹配，保留独立重播按钮。

iPhone 18 Pro 模拟器 testLongShortPicker 验证第 96 集续播并保留 1.5×。iPad mini 模拟器 testBLShorts 验证共用视频的第 26 集未选中，第 27 集显示 17 秒，续播后进度达到 20 秒。两轮均使用本地样片，无额外取址。真实会员片源和真机待验。

本机 .local-data/apple/detail87* 保留测试与构建日志、解包签名回检。 .local-data/delivery/WWP-iOS-0.86-87-iPhone15Pro-iPads.ipa 和 WWP-iOS-0.86-87-iPhone18ProMax.ipa 已核对版本、签名和 SHA256SUMS。描述文件 2026-12-24 到期，未覆盖安装，保留 0.85 供回退。

### 2026-12-19 iOS 0.85（86）播放器选集与重播

从短剧播放器打开选集时，点正在播放的一集会收起面板并保留位置。未搜索时可单独点「重播本集」回到集首。详情页的选集行为不变。

iPhone 18 Pro 和 iPad mini 模拟器通过 testLongShortPicker。120 集本地样片在横屏切换 96 → 95 → 96 后转回竖屏，点当前集验证位置未倒退且继续前进，主动重播验证回到集首、保留 1.5×。每轮取址三次。未验证真实会员片源和真机。

本机 .local-data/apple/resume86* 保留测试、发布构建日志和签名回检。 .local-data/delivery/WWP-iOS-0.85-86-iPhone15Pro-iPads.ipa 与 WWP-iOS-0.85-86-iPhone18ProMax.ipa 已检查签名、版本和 SHA256SUMS。开发描述文件 2026-12-24 到期，未覆盖安装，保留 0.84 供回退。

### 2026-12-19 iOS 0.84（85）在线播放倍速

播放页释放播放器时保留 defaultRate，新播放器起播前应用到同一作品。倍速只在当前详情页保留，离开作品后恢复默认，不写入账户和观看记录。

本地样片通过 iPhone 18 Pro 模拟器 testBLShorts（1.5× 自然连播）和 iPad mini 模拟器 testLongShortPicker（1.5× 横屏 96 → 95 → 96）、testStalledJump（1.25× 跳到 1:00:10 后断流重试）。测试核验播放器默认速率与恢复后的进度。真实会员源和真机待验。

本机 .local-data/apple/speed85* 保存测试日志、发布构建日志及签名回检。 .local-data/delivery/WWP-iOS-0.84-85-iPhone15Pro-iPads.ipa 和 WWP-iOS-0.84-85-iPhone18ProMax.ipa 已检查签名、版本及 SHA256SUMS。描述文件 2026-12-24 到期，未覆盖真机，保留 0.83 供回退。

### 2026-12-19 iOS 0.83（84）播放器上一集

短剧播放器增加上一集，首集隐藏，同视频内直接定位，跨视频从目标集开头播放。iPhone 18 Pro 模拟器 testBLShorts 验证首集隐藏及 26 → 27 → 26 → 27 同段跳转，没有新增取址。iPad mini 模拟器 testLongShortPicker 在横屏完成 96 → 95 → 96，转回竖屏验证选集定位，三次取址均符合预期。使用本地样片，真实会员片源和真机待验。

本机 .local-data/apple/previous84* 保留构建、测试日志及解包回检。 .local-data/delivery/WWP-iOS-0.83-84-iPhone15Pro-iPads.ipa 和 WWP-iOS-0.83-84-iPhone18ProMax.ipa 已验证版本、代码签名和 SHA256SUMS。开发描述文件 2026-12-24 到期，未覆盖安装，保留 0.82 供回退。

### 2026-12-19 iOS 0.82（83）短剧选集定位

后续优先在 iOS 开发和验证，其他平台延后移植。短剧播放器打开选集时定位并标示「正在播放」，详情页按保存进度标示「上次看到」。搜索后返回完整列表会重新定位。此包也包含前一轮片头集号修正及 12 月 18 日的 Apple 播放诊断代码。

iPhone 18 Pro 模拟器通过 testBLShorts。iPhone 18 Pro 与 iPad mini 模拟器通过 testLongShortPicker，120 集中搜索并播放第 96 集，两处列表均能直接点击选中集，取址各一次。使用本地样片，本版未验证真实会员片源及真机。日志保留在 .local-data/apple/picker83*.log 和 long83*.log，签名及解包回检保留在 picker83-three 和 picker83-max。

本机 .local-data/delivery/ 下 WWP-iOS-0.82-83-iPhone15Pro-iPads.ipa 和 WWP-iOS-0.82-83-iPhone18ProMax.ipa 已检查版本、签名、证书、应用标识和 SHA256SUMS。描述文件覆盖四台设备，2026-12-24 到期。保留 0.81（82）供回退，本轮未覆盖安装。

### 2026-12-18 Apple 播放诊断

一次打开播放器生成一个播放会话 ID，自动和手动重试沿用该 ID 并递增尝试次数。取址请求 ID 同时携带会话 ID 和尝试次数，方便串联站点代理与 API 请求日志。播放器在开始、卡顿、失败、重试和恢复时记录位置、缓冲终点、源站主机和可用的状态码及传输指标。地址、登录凭据和底层错误文本排除在诊断字段之外。API 每 30 秒记录堆内存和容器版本。

iPhone 18 Pro 模拟器的断流回归验证同一会话先失败、再取址并恢复到跳转位置。两条真实片源在本机 API 验证了开播以及跳到 3:00 后缓冲并恢复。《歪小子斯科特：火力全开》第 1 集使用从 Notion 刷新的地址。本机 `.local-data/apple` 保留 `playback-session-*.log`，增量模拟器构建沿用 `build/`，未签名 iOS Release 构建位于 `playback-diagnostic-device/`。正式服和真机发布待验。

### 2026-12-17 短剧首次播放

无观看记录时选择最早有效集号所在视频。已有进度优先续播，普通影片保持原有顺序。测试片源按第 29 集、第 1 集、第 26–27 集排列。Mac 桌面通过 WWP_FIRST_SHORT=1 配合 --mac-stream --short-autoplay 验证首次播放及三段连播。iPhone 18 Pro 和 Android API 37 模拟器分别通过首次播放及完整短剧回归，各十次取址，第一条均为 demo/first。Windows 交叉编译和 CatalogChecks 验证无进度、已有进度及普通影片。iPad 本轮未复测，Windows 界面、移动真机和真实会员片源待验。

本机 .local-data 下保留 apple/first81*、apple/macFirst81*、android/first77*、windows/v78、windows/publish-v78.log、windows/first78-server.log。delivery/ 下 WWP-Mac-0.81.zip、WWP-iOS-0.80-81-iPhone15Pro-iPads.ipa、WWP-iOS-0.80-81-iPhone18ProMax.ipa、WWP-Android-0.77-debug.apk、WWP-Windows-x64-0.78.zip 均检查 SHA256SUMS，Apple、Android 签名回检通过，Windows 逐字节核对 549 个文件。未覆盖安装，保留上一版供回退。

### 2026-12-17 Apple 与 Android 短剧跨视频连播

短剧自然播完后，按集号选取该视频所含最后一集之后的下一集，使用目标集起点。手动继续观看仍使用保存进度。Android 在重播测试上增加 WWP_BL_AUTO=1 和 --auto-short，Apple 运行 testBLShorts。样片文件顺序为第 1 集、第 29 集、第 26–27 集。iPhone 18 Pro 与 Android API 37 模拟器均在第 27 集已有观看记录时自然播完第 1 集并从第 26 集开头接播，各九次取址，无意外请求。iPad mini 模拟器复测通过。真实会员片源和移动真机仍待验。

Mac 桌面使用 WWP_LOCAL_TESTS 编译 MacStreamChecks 后，在仓库根目录运行 node --import tsx apps/apple/test-online.mjs --mac-stream --short-autoplay。测试使用独立偏好设置与本机服务，点击连播和播放按钮，从第一段 19 秒续播。第二段预存 13 秒，实际在第 26 集 1.08 秒观测到播放，再自动接到第 29 集 2.00 秒。三次取址顺序正确，末集结束后播放窗口关闭、观看进度清空，退出无残留会话。日志保留在 .local-data/apple/macBL80b.log、macBL80-build.log 和 auto80-ipad.log。

本机 .local-data/apple/auto80* 和 .local-data/android/auto76* 保存构建、签名回检及测试记录。delivery/ 的 WWP-Mac-0.80.zip、WWP-iOS-0.79-80-iPhone15Pro-iPads.ipa、WWP-iOS-0.79-80-iPhone18ProMax.ipa 与 WWP-Android-0.76-debug.apk 已检查签名及 SHA256SUMS。未覆盖真机，保留上一版供回退。

### 2026-12-17 Windows 0.77 短剧跨视频连播

短剧视频结束后，自动连播与手动播放提示共用按集号排序的下一段目标，从目标集开头播放。详情页继续观看仍使用保存进度。普通剧集沿用原有顺序和续播规则。

macOS 交叉发布 win-x64 通过。CatalogChecks 验证乱序片源按 1 → 26、27 → 29 切换，第 29 集后停止，已移除的视频没有目标。目标视频已有 14 秒进度时，新一集从 0 秒开始，计算起点不覆盖原进度。沿用 0.76 的 BL 样片回归，七次取址符合预期。Windows WPF 自然播完后的窗口切换和真实会员片源待验。

本机 .local-data/windows/v77/WWP、publish-v77.log 和 auto77-server.log 保存发布与验证记录。.local-data/delivery/WWP-Windows-x64-0.77.zip 已逐字节比对 549 个文件并检查 SHA256SUMS，保留 0.76 供回退。

### 2026-12-17 短剧重播本集

短剧详情页根据已保存的位置选择该集起点，点「重播本集」直接播放。「继续观看」仍使用保存进度，普通影片保留从头播放。第 27 集样片起点为 11.5 秒。

iPhone 18 Pro、iPad mini 和 Android API 37 模拟器通过本地 BL 样片测试。Android 进度由 17 秒回到 12 秒。Windows 在 macOS 上交叉发布，CatalogChecks 验证已保存 14 秒时重播目标为 11.5 秒，FFmpeg 解码帧与分集起点一致。四轮测试各七次取址，均无意外请求。Android 和 Windows 测试在上一版参数上增加 WWP_BL_REPLAY=1，Android 另加 --replay-short。Mac Release 编译通过。Mac、Windows 桌面界面以及真机和真实会员片源待验。

本机 .local-data 下保留 apple/replay79*、android/replay75*、windows/v76、windows/publish-v76.log、windows/replay76-server.log。delivery/ 中 WWP-Mac-0.79.zip、WWP-iOS-0.78-79-iPhone15Pro-iPads.ipa、WWP-iOS-0.78-79-iPhone18ProMax.ipa、WWP-Android-0.75-debug.apk、WWP-Windows-x64-0.76.zip 均已检查 SHA256SUMS。Apple 和 Android 已验证签名，Windows 压缩包逐一比对 549 个文件。iOS 使用原开发描述文件，12 月 24 日到期，未覆盖安装。各平台上一版保留供回退。

### 2026-12-17 Android 0.74 短剧详情页

多集短剧详情页使用上一集、全部剧集、下一集。按当前视频的观看进度定位相邻集，和播放器共用同一逻辑。普通剧集保留版本选择。

API 37 模拟器 fixture 版通过 android_stream.py --direct --bl --switch-shorts --resume-short --next-short --detail-short，测试服务启用 WWP_BL_CHECK、WWP_BL_SWITCH、WWP_BL_RESUME、WWP_BL_NEXT、WWP_BL_DETAIL。首末按钮禁用正确，第 27 集两侧为 26 和 29，末集返回第 27 集播放三秒后进度为 14 秒。六次取址符合预期。使用本地样片，Android 真机及真实会员播放待验。

本机 .local-data/android/detail74-*.log 保存构建和服务端记录。.local-data/delivery/WWP-Android-0.74-debug.apk 已检查版本、签名及 SHA256SUMS，保留 0.73 供回退。

### 2026-12-17 Windows 0.75 短剧详情页

有播放权限时，多集短剧详情页使用上一集、全部剧集、下一集，按本视频观看进度定位相邻集并直接播放，首尾禁用对应按钮。播放器共用相邻集计算。普通剧集保留版本选择。

macOS 交叉发布 win-x64 成功。沿用 0.74 的 BL 测试并增加 WWP_BL_DETAIL=1，验证首尾边界、第 27 集前后为 26 和 29、第 29 集返回第 27 集。媒体桥和 FFmpeg 实测 11.5 秒画面与文件开头不同，取址六次，退出无残留连接。Windows WPF 界面与真实会员播放待验。

本机 .local-data/windows/v75/WWP 保存发布目录，publish-v75.log、detail75-server.log 保存验证记录。.local-data/delivery/WWP-Windows-x64-0.75.zip 已逐字节核对 549 个文件并检查 SHA256SUMS。保留 0.74 供回退。

### 2026-12-17 Apple 短剧详情页（Mac 0.78、iOS 0.77）

多集短剧详情页在「全部剧集」两侧显示前后播放按钮，按当前视频的上次观看位置定位，点击直接从目标集开头播放。隐藏重复的文件选择栏，普通剧集保留原版本选择。自动连播逻辑未变。

iPhone 18 Pro 和 iPad mini 模拟器 testBLShorts 均通过。第 27 集对应前后集为 26 和 29，从第 29 集返回第 27 集播放本地样片成功，各六次取址均符合预期。macOS 通用 Release 和 iOS 真机 Release 编译通过。日志与签名回检文件在 .local-data/apple/detail78*。Mac 界面、真机和真实会员片源待验。

本机 .local-data/delivery/ 保存 WWP-Mac-0.78.zip、WWP-iOS-0.77-78-iPhone15Pro-iPads.ipa 和 WWP-iOS-0.77-78-iPhone18ProMax.ipa。解压回检签名和 SHA256SUMS 通过。两份 iOS 描述文件匹配签名证书及应用标识，共覆盖四台设备，2026-12-24 到期。未覆盖安装，保留 Mac 0.77 和 iOS 0.76 供回退。

### 2026-12-17 Android 0.73 短剧下一集

Android API 37 模拟器运行 fixture 版，android_stream.py --direct --bl --switch-shorts --resume-short --next-short 通过。暂停时第 26 集跳到第 27 集仍保持暂停，未重复取址。续播至 17 秒后切到第 29 集，末集隐藏下一集。共五次预期取址，无额外请求，退出无残留连接。测试使用本地样片，Gradle 单元测试无用例，真实会员播放与 Android 真机待验。

本机 .local-data/android/next73-*.log 留存构建和验证记录，.local-data/delivery/WWP-Android-0.73-debug.apk 已核对签名、版本和 SHA256SUMS。保留 0.72 供回退。

### 2026-12-17 Windows 0.74 短剧下一集

手动下一集按当前视频和播放秒数定位，同视频内跳转，跨视频复用选集流程，末集隐藏。macOS 交叉发布 win-x64 通过。CatalogChecks --bl 配合 WWP_BL_CHECK、WWP_BL_SWITCH、WWP_BL_RESUME、WWP_BL_NEXT 均设为 1，验证 11.49 秒下一集为第 27 集、14 秒续播下一集为第 29 集，FFmpeg 通过本地媒体桥读取末集画面。Windows WPF 界面和真实会员播放待实测。

本机 .local-data/windows/v74/WWP 保存发布目录，publish-v74.log 和 next74-server.log 保存验证记录。.local-data/delivery/WWP-Windows-x64-0.74.zip 全部 549 个文件已逐字节检查并校验 SHA256SUMS。保留 0.73 供回退。

### 2026-12-17 Apple 短剧播放器下一集

播放器手动点「下一集」按有效集号跳转，同一视频内直接定位，跨视频重新取址，末集隐藏按钮。自动连播和详情页切换逻辑保持原样。

iPhone 18 Pro 和 iPad mini 模拟器通过本地 BL 样片测试。第 26 集跳到第 27 集未重新取址，续播后跳过时间超出片长的第 28 集，切换至第 29 集。两次测试各 5 次取址，无意外请求。日志保留在 .local-data/apple/next77*.log。真实会员片源和新版真机播放待验。

本机 .local-data/delivery/ 保留 WWP-Mac-0.77.zip、WWP-iOS-0.76-77-iPhone15Pro-iPads.ipa 和 WWP-iOS-0.76-77-iPhone18ProMax.ipa，签名和 SHA256SUMS 已检查。保留 Mac 0.76 和 iOS 0.75 供回退。四台设备仍为已更到短剧频道的 0.72。

### 2026-12-17 Android 与 Windows 短剧续播集号

按片内时间识别当前章节，播放器显示集号，详情和新同步的进度记录使用实际集号与标题。保留原有视频标识和时间。普通影片沿用原标签。

本地 --direct-check 服务设置 WWP_BL_CHECK=1、WWP_BL_SWITCH=1、WWP_BL_RESUME=1。Android API 37 模拟器运行 android_stream.py --direct --bl --switch-shorts --resume-short，在第 27 集暂停时显示 14 秒，退出后详情显示“上次看到 · 第 27 集 · 湖心”，续播后读到 17 秒。Mac 上运行 Windows CatalogChecks --bl，核对 11.49 秒和 11.5 秒的集号边界，在独立临时目录保存并读回 14 秒进度，验证对应第 27 集并用 FFmpeg 解码。两轮均无残留会话。Windows x64 交叉构建通过，WPF 界面、两平台真机和线上同步仍待实测。

保留本机 `.local-data/android/resume72*.log`、`.local-data/windows/v73/`、publish-v73.log 和 resume73-server.log。交付目录 `.local-data/delivery/` 内 WWP-Android-0.72-debug.apk 和 WWP-Windows-x64-0.73.zip 已校验 SHA256SUMS，保留 Android 0.71 和 Windows 0.72 回退。

### 2026-12-17 Apple 短剧续播集号

按视频标识和片内时间定位最近已开始的章节。iOS 播放控件显示当前集号，Mac 播放栏使用集号和标题。“继续观看”及详情页显示上次看到的集数。沿用原有视频标识、片内时间和同步格式，旧卡片在下一次保存进度时更新。同步标签移除控制字符，超过 512 个 UTF-16 单元时只保留集号。

iPhone 18 Pro 和 iPad mini 模拟器通过 testBLShorts，验证切换至第 26、1、27 集时的集号、从“继续观看”回到第 27 集及重新播放。iPad 日志记录保存时 12 秒，续播后读数 15 秒。两轮仅使用本地样片，退出后服务端零会话。Mac 通用发布构建已通过，Mac 窗口、线上与真机播放待测。

保留本机 `.local-data/apple/resume76*` 供复查。交付目录 `.local-data/delivery/` 下 WWP-Mac-0.76.zip、WWP-iOS-0.75-76-iPhone15Pro-iPads.ipa、WWP-iOS-0.75-76-iPhone18ProMax.ipa 已解包验签并核对 SHA256SUMS。沿用 12 月 24 日到期的开发签名，未覆盖真机。保留 Mac 0.75 和 iOS 0.74 回退。

### 2026-12-17 Android 与 Windows 播放中选择短剧集数

短剧播放器的“选集”沿用详情页的全部剧集。选择同段章节直接跳转并保留暂停状态，跨段选择走原播放器退出与进度保存流程，显式集起点优先于该段续播位置。

本地 --direct-check 服务同时设置 WWP_BL_CHECK=1 和 WWP_BL_SWITCH=1。Android API 37 模拟器运行 android_stream.py --direct --bl --switch-shorts，连续选择第 27、26、1、27 集，暂停读数为 14、0、3、14 秒。仅取址第二段、第一段、第二段。另运行普通剧集选集回归，跳过特别篇后原集保留 10 秒，进度同步记录数依次为 2、2、1。Windows 在 Mac 上运行 CatalogChecks --bl，验证分段判断和起点，FFmpeg 通过同一媒体代理分别解码 11.5 秒和 0 秒，帧哈希不同。Windows x64 交叉编译通过，WPF 操作与两平台真机线上播放待测。

保留本机 `.local-data/android/switch71*.log`、`.local-data/windows/v72/`、publish-v72.log 和 switch72-server.log。交付目录 `.local-data/delivery/` 中 WWP-Android-0.71-debug.apk 和 WWP-Windows-x64-0.72.zip 已核对 SHA256SUMS，保留 Android 0.70 和 Windows 0.71 回退。

### 2026-12-17 Apple 播放中选择短剧集数

播放中打开选集，短剧可直接按集号或标题选集。同一段内跳转复用播放器，跨段选择保存旧段进度，按指定集的片内起点打开目标段。普通剧集仍使用原有选集与续播流程。

iPhone 18 Pro 和 iPad mini 模拟器 testBLShorts 均通过本地样片第 27、26、1、27 集的连续切换，依次取址第二段、第一段、第二段，登出无残留会话。iPad 另核对了退出后两个分段各自的续播时间。iPhone testCatalog 设置 TEST_RUNNER_WWP_SKIP_NEXT=1 和 TEST_RUNNER_WWP_PICK_EPISODE=1，普通剧集跳过特别篇和续播通过。Mac 通用构建已验证，Mac 窗口、线上片源和真机交互待测。

保留本机 `.local-data/apple/switch75*` 构建、验签与测试记录。交付目录 `.local-data/delivery/` 内 WWP-Mac-0.75.zip、WWP-iOS-0.74-75-iPhone15Pro-iPads.ipa 和 WWP-iOS-0.74-75-iPhone18ProMax.ipa 已解包验签并核对 SHA256SUMS。沿用 12 月 24 日到期的开发签名，未覆盖真机。保留 Mac 0.74 和 iOS 0.73 回退。

### 2026-12-17 Android 与 Windows 短剧跨视频选集

短剧详情提供“全部剧集”，按集号合并多段视频内的章节及独立视频。支持按实际集号精确查找、按标题搜索，点选后从对应视频的片内时间播放。普通影视保留原有选集方式。

Mac 上以 WWP_BL_CHECK=1 和 --direct-check 启动本地服务，分别运行 Android API 37 模拟器 android_stream.py --direct --bl 和 Windows CatalogChecks --bl。三段样片覆盖第 1、26、27、29 集，滤除超过时长及异常章节。Android 输入 27 后在第二段播放到 14 秒，Windows 验证 27 与“湖心”匹配相同位置，并通过媒体代理在 11.5 秒解码。两端均完成三种账号切换，零意外请求、零残留会话。Android Gradle 单元测试任务无测试源，实际验证来自模拟器。Windows x64 交叉编译通过，WPF 交互和两平台线上实机待测。

本机保留 `.local-data/android/short70*.log`（完整通过记录为 short70c-server.log）、`.local-data/windows/v71/`、publish-v71.log 和 short71-server.log。交付目录 `.local-data/delivery/` 中 WWP-Android-0.70-debug.apk 和 WWP-Windows-x64-0.71.zip 已校验 SHA256SUMS，保留 Android 0.69 和 Windows 0.70 回退。

### 2026-12-17 Apple 短剧跨视频选集

短剧详情将各视频的有效章节与单集视频按集号合并。超过一项时显示“全部剧集”，支持按集号精确定位或按标题搜索。点选后使用对应视频的 assetKey 和片内时间播放。保留原视频选择、章节和续播入口。

iPhone 18 Pro 和 iPad mini 模拟器 testBLShorts 使用本地样片，三段视频显示四集。搜索第 27 集后请求第二段，起点为 11.5 秒，播放三秒后检查进度在 12 至 20 秒之间。越界章节未显示。两轮各取址一次，登出后无残留会话。Mac 通用发布构建通过，窗口、真机及线上片源待测。

本机保留 `.local-data/apple/short74*`，最终日志为 short74b.log 与 short74-ipad2.log，short74-ipad.log 记录系统保存密码弹窗干扰。short74-initial 保存增加章节时间上限前的构建供排查。交付目录 `.local-data/delivery/` 内 WWP-Mac-0.74.zip、WWP-iOS-0.73-74-iPhone15Pro-iPads.ipa 和 WWP-iOS-0.73-74-iPhone18ProMax.ipa 已解包验签并核对 SHA256SUMS。沿用 12 月 24 日到期的开发签名，未覆盖设备。保留 Mac 0.73 和 iOS 0.72 回退。

### 2026-12-17 Android 与 Windows 短剧频道

管理员和 contentScopes 包含 extras 的账号可以进入短剧。仅有 bl VIP 时从短剧最近更新开始，同时有普通影视与 BL 权限时从推荐开始。短剧内搜索限定 section=extras，普通搜索仅对有短剧权限的账号附加 includeExtras=true。影片信息显示 BL 短剧标记，内容及播放资格由站点决定。

在 Mac 上用 WWP_BL_CHECK=1 和 --direct-check 启动本地服务，每轮独立运行。Android API 37 模拟器 android_stream.py --direct --bl 以及 Windows CatalogChecks --bl 验证三类账号切换、短剧列表和搜索、详情取址、媒体区间请求及登出。Android 验证播放进度和无权限账号隐藏入口，Windows 通过 FFmpeg 解码检查及 x64 交叉编译，WPF 界面待测。两轮均零异常请求、零残留会话。未使用线上会员数据，两平台真机待测。

本机保留 `.local-data/android/extras69*.log`、`.local-data/windows/v70/`、publish-v70.log 和 extras70*.log。交付目录 `.local-data/delivery/` 下 WWP-Android-0.69-debug.apk 和 WWP-Windows-x64-0.70.zip 已核对 SHA256SUMS，保留 Android 0.68 与 Windows 0.69 回退。

### 2026-12-17 Apple 短剧频道及登录确认取消

与 main 网页版和共享权限逻辑对照，管理员及 contentScopes 含 extras 的账号在推荐旁显示短剧。仅有 bl VIP 时默认打开短剧。使用 channel=extras、view=recent 分页，短剧内搜索使用 section=extras，普通搜索对有权限的账号附加 includeExtras=true。带 bl 分组的卡片标记 BL 短剧。播放沿用会员直接取址，权限由站点裁定。

iPhone 18 Pro 模拟器 testBLShorts 使用本地服务验证默认频道、BL 标记、短剧搜索、详情、播放进度和换到无短剧权限账号后隐藏入口。一次取址，有媒体区间请求，登出后零会话。testLoginRecovery 另验证提交凭据和确认账号两个阶段分别取消，已签发的会话使用独立连接尝试登出，两次登出后零会话。未使用线上会员数据。Mac 构建通过，窗口交互待测。

在 iPhone 15 Pro、iPhone 18 Pro Max、iPad Air 11 英寸 M2 和 iPad19,1 覆盖安装并读回 0.72（73），四台启动成功，iPad19,1 首次锁定后重试成功。保留本机 `.local-data/apple/` 下 extras73*、*-extras73-*.log、check-cancel73*、device、mac 供核验。交付目录 `.local-data/delivery/` 下 WWP-Mac-0.73.zip、WWP-iOS-0.72-73-iPhone15Pro-iPads.ipa 和 WWP-iOS-0.72-73-iPhone18ProMax.ipa 已解包验签并校验 SHA256SUMS。沿用原开发签名，12 月 24 日到期。保留 iOS 0.69 和 Mac 0.72 回退。

### 2026-12-17 Android 与 Windows 取消登录

等待登录和会话确认时提供取消按钮，取消后保留本页输入。关闭窗口或销毁 Activity 时取消正在等待的登录请求。

在 Mac 上设置 `WWP_LOGIN_RECOVERY=1 WWP_CANCEL_LOGIN=1`，分别用本地 --direct-check 服务运行 android_catalog.py --login-recovery 与 CatalogChecks --login-recovery。Android API 37 模拟器只输入一次，四次失败后取消第五次登录，第六次延迟 24 秒登录成功，退出后输入清空。Windows 客户端请求逻辑完成同样的六次请求。两轮服务端均确认一次取消、零异常请求、登出后零会话。取消发生在认证响应前，会话确认阶段的取消仍待单独验证。Windows x64 交叉构建通过，WPF 表单与两平台真机待测。

保留 `.local-data/android/cancel68*.log`、`.local-data/windows/v69/`、publish-v69.log 和 cancel69-server.log。交付目录 `.local-data/delivery/` 中 WWP-Android-0.68-debug.apk 和 WWP-Windows-x64-0.69.zip 已核对 SHA256SUMS，保留 Android 0.67 和 Windows 0.68 回退。

### 2026-12-17 Apple 取消登录

登录期间锁定输入和站点选择，保留取消登录按钮。取消时中断网络任务，丢弃原 HTTP 会话，原表单可直接重试。登录成功后退出会清空输入。

iPhone 18 Pro 模拟器运行 testLoginRecovery，仅输入一次邮箱和密码，依次验证格式、密码、限流、会话确认失败，再取消等待中的第五次请求，第六次延迟 24 秒后进入片库并登出。测试服务确认一次断开、零异常请求、零残留会话。Mac 窗口和 iOS 真机交互待测。

本机保留 `.local-data/apple/login-cancel72.log`、cancel72-*-release.log、cancel72-check/ 和 device/ 下未签名 iOS 构建。交付 `.local-data/delivery/WWP-Mac-0.72.zip`，解压核对双架构可执行文件、签名和 SHA256SUMS，保留 0.71 回退。

### 2026-12-17 Android 与 Windows 等待影片地址

取址请求等待响应时间从 18 秒延长到 90 秒。等待 5 秒后显示计时，取消时中断请求。普通片库请求保持 18 秒。

在 Mac 上以 `WWP_SLOW_GRANT=1` 和 `--direct-check` 启动本地服务，每轮单独启动。Android 模拟器运行 `android_stream.py --direct --slow-grant`，Windows 逻辑运行 `CatalogChecks --slow-grant`。首次等待约 6 秒后取消，立即重试，第二次延迟 24 秒返回。模拟器确认播放进度，Windows 媒体代理通过 FFmpeg 解码检查。各轮服务端观察到两次取址、一次取消、一次发放、媒体分段读取和登出，无残留会话。Windows x64 交叉构建通过，WPF 交互和两平台真机播放待测。

本机保留 `.local-data/android/grant67*.log`、`.local-data/windows/v68/`、publish-v68.log 和 grant68-server.log。交付目录 `.local-data/delivery/` 内 WWP-Android-0.67-debug.apk 和 WWP-Windows-x64-0.68.zip 已核对 SHA256SUMS，保留 Android 0.66、Windows 0.67 供回退。

### 2026-12-17 Apple 等待影片地址

登录后长时间浏览再播放，站点可能需要重新启动。仅把获取影片地址的请求超时从 20 秒延长到 90 秒，等待 5 秒后显示计时。用户退出时取消原请求。播放器载入和缓冲超时保持原值。

使用本地延迟服务测试 MacStreamChecks --mac-stream --slow-grant 和 iPhone 17e 模拟器 testSlowGrant。第一次取址时退出，第二次等待 24 秒后播放并保存进度。两端分别记录一次取消、一次发放、零残留会话。保留 `.local-data/apple/` 中 grant71b.log、mac-grant71.log、grant71-*-release.log 及 mac、device 构建，grant71.log 为首次系统密码弹窗干扰记录。交付 `.local-data/delivery/WWP-Mac-0.71.zip` 已核对 SHA256SUMS，保留 0.70 供回退。iOS 仅构建未签名设备包，未覆盖真机。

### 2026-12-17 Android 与 Windows 登录重试

登录和会话确认允许等待响应 90 秒，普通片库请求仍为 18 秒。登录超过 5 秒显示等待时长，同一页面失败后保留输入。切换站点、登录方式或登录成功后清空。

本地服务以 WWP_LOGIN_RECOVERY=1 和 --direct-check 分别启动。Android API 37 模拟器 android_catalog.py --login-recovery 验证只输入一次，四次错误后直接重试，延迟 24 秒后成功，登出后输入清空。Mac 上 CatalogChecks --login-recovery 验证 Windows 客户端请求、会话确认和登出，WPF 窗口交互待 Windows 实机验证。两轮均无残留会话。

保留 `.local-data/android/login66*.log`、`.local-data/windows/v67/`、publish-v67.log 和 login67-server.log。交付目录 `.local-data/delivery/` 中 WWP-Android-0.66-debug.apk、WWP-Windows-x64-0.67.zip 已核对 SHA256SUMS，保留前版回退。

### 2026-12-17 Apple 登录冷启动与重试

登录与确认会话的请求超时从 20 秒调整为 90 秒，等待 5 秒后显示计时。同一站点、同一方式登录失败时，输入框在本页保留邮箱与密码，用户可主动重试。切换方式、切换站点或离开登录页时清空。应用不把密码写入本地存储，系统密码管理器由用户自行选择。

iPhone 17e 模拟器 testLoginRecovery 仅输入一次，连续模拟格式、凭据、限流及会话确认错误，第五次请求延迟 24 秒后成功，退出后无残留会话。切换站点清空和播放时 401 退出测试通过。曾被系统保存密码弹窗遮挡，自动化已对样例账号选择「以后」。四台实机均已读回 0.69（70）并启动，未使用真实账号测试正式站冷启动或 Notion 影片。

本地交付目录 `.local-data/delivery/` 保留 WWP-iOS-0.69-70-iPhone15Pro-iPads.ipa、WWP-iOS-0.69-70-iPhone18ProMax.ipa 和 WWP-Mac-0.70.zip，均验证 SHA256SUMS。开发包设备和到期时间与上一版一致。构建与复查材料为 `.local-data/apple/` 下 phone70-three-signed、phone70、mac、cold70*.log、*verify70*.log 和 *launch70*.log。保留 0.68 真机包及 0.69 Mac 包供回退，phone70-three 为未完成签名的构建目录。

### 2026-12-17 iOS 首次真机交付

iOS 打开即进入在线影视库。默认云端站，连接设置可切换家庭站。Mac 发起匿名登录状态检查时云端返回 401，家庭站两次超时。真实会员和正式 Notion 影片仍须实机验收。模拟器验证首次登录入口、切换站点清空凭据和本地片库跳转。

iOS 17 及以上使用 com.boccaro.wwp。独立构建目录避免 Xcode 不同设备增量签名冲突。开发签名和安装记录只保留在本机，不公开分发。四台均读回 0.68（69），其中 iPhone 15 Pro、两台 iPad 实机启动成功。iPhone 18 Pro Max 使用独立签名，首次启动被系统安全策略拒绝，复核签名后重试启动成功。

- `.local-data/delivery/WWP-iOS-0.68-69-development.ipa` 覆盖 iPhone 15 Pro 和两台 iPad，签名至北京时间 12 月 24 日 21:40。校验解包在 `.local-data/apple/verified69/`。
- `.local-data/delivery/WWP-iOS-0.68-69-iPhone18ProMax.ipa` 仅覆盖 18 Pro Max，签名至 12 月 24 日 21:44。对应 `.local-data/apple/phone69-18/`。两包都已校验签名、授权和 SHA256SUMS。保留 `.local-data/apple/phone69/` 作签名问题复查，不可用于再次安装。设备安装、版本回读、启动日志和 site69.log 留在同目录的上级 apple 下。

### 2026-12-17 Apple 手动跳转恢复

应用内时间跳转、章节和快进后退会保留目标位置。跳转后等候约 15 秒未推进，尝试自动刷新一次。Mac 及 iPhone 17e 模拟器使用 WWP_STALLED_JUMP=1 WWP_REDIRECT_CHECK=1，分别执行 --mac-stream --stalled-jump 和 testStalledJump，验证 1:00:10 断流、取新址和继续播放，均无挂起请求。日志见 `.local-data/apple/*jump69*.log`，末尾 d 为通过记录，前轮留作复查。Mac 通用包 `.local-data/delivery/WWP-Mac-0.69.zip`，保留 0.68.1 供回退。

### 2026-12-17 手动跳转后断流

Android 通过 Media3 的跳转事件记录目标，重新计时，播放开始后清除待定位状态。使用 WWP_STALLED_JUMP=1 WWP_REDIRECT_CHECK=1 和 --direct-check 启动本地样片服务，API 37 模拟器执行 android_stream.py --direct --stalled-jump，验证从片头跳转到 1:00:10，目标片段超时后从该处重试并继续播放。退出后无挂起请求。

Windows 跳转后忽略缓冲期间的旧进度。CatalogChecks --waiting 覆盖前跳和后跳，--hour --retry-player --stalled 模拟从 12 秒跳转到 1:00:02.5，解码器回报旧位置后仍能按目标重试，参考帧一致。Mac 交叉构建通过，Windows 实机待验。Apple 本轮未验证手动跳转断流。

保留 `.local-data/windows/v66/`、publish-v66.log、jump66-server.log 和 `.local-data/android/jump65*.log`，其中 jump65-server.log 为首次界面检查失败记录，jump65b-server.log 为复测。交付目录 `.local-data/delivery/` 中 WWP-Android-0.65-debug.apk 与 WWP-Windows-x64-0.66.zip 已核对 SHA256SUMS，保留上一版本供回退。

### 2026-12-17 Android 和 Windows 超时重试

Android 将首次载入、续播定位、播放中缓冲的超时分别提示。Windows 也区分这三种情况，用户主动跳转后在进度继续前按定位处理。模拟服务使用 TEST_RUNNER_WWP_HOUR=1、WWP_RENEW_CHECK=1、WWP_REDIRECT_CHECK=1、TEST_RUNNER_WWP_SLOW_RESUME=seek 和 --direct-check，每轮单独启动。

Android API 37 模拟器执行 android_stream.py --direct --hour --retry-player --stalled，定位超时后从 1:00:03 重试，播放到 1:00:09 后继续至片尾，续播同步记录由 1 变 0。Mac 上 CatalogChecks --waiting 和 --hour --retry-player --stalled 通过，Windows 使用模拟时钟与真实本地阻塞响应，恢复后 1:00:02.5 参考帧一致。两轮均无挂起媒体请求。Windows 界面待实机验证。

保留 `.local-data/android/seek64-*.log`、`.local-data/windows/v65/`、seek65-server.log 和 publish-v65.log。交付目录 `.local-data/delivery/` 中 WWP-Android-0.64-debug.apk 和 WWP-Windows-x64-0.65.zip 已验证 SHA256SUMS，保留 0.63 和 0.64 旧版供回退。

### 2026-12-17 Apple 播放超时

区分载入、续播定位和播放中的缓冲超时。AVPlayer 完成定位后可能仍在等目标片段，续播首次起播前的等待仍归入定位阶段。保留一次自动重连，若服务返回 503 则同时提示超时原因和服务状态，允许从原位置重试。

本地长样片在 iPhone 17e 模拟器阻断续播片段，30.313 秒后自动重连收到模拟 503。手动重试、跨小时进度、片尾和同步通过，挂起媒体请求归零。Mac 测试覆盖七种服务错误、三种提示和中途断流暂停恢复，退出读回 14.57 秒。iOS 设备包未签名。

保留 `.local-data/apple/` 内 seek68c*.log、mac-buffer68c*.log、access68*.log 和 mac、device 构建。seek68.log、seek68b.log、seek68-failure/ 与 0.68 初版包为故障复查材料。交付 `.local-data/delivery/WWP-Mac-0.68.1.zip`，校验见 SHA256SUMS，保留 0.67 供回退。

### 2026-12-17 长时间缓冲提示

连续缓冲约 8 秒后显示已等待的秒数，恢复播放后清除。使用本地样片测试，iPhone 17e 模拟器验证了计时更新、播放进度保持和恢复。Android API 37 模拟器在第 6 秒停住，显示已等 9 秒，恢复后播放至第 14 秒。两次各取址一次。Windows 计时、暂停和恢复逻辑通过测试。Mac 通用包、未签名 iOS 设备包及 Windows x64 交叉构建通过，Windows 断流界面仍待实机验证。

Mac 使用 WWP_LOCAL_TESTS 编译 MacStreamChecks 后，在 apps/apple 运行 `node --import tsx test-online.mjs --mac-stream --buffer`。本地样片在约 12.33 秒处停住，SwiftUI 计时从 8 秒更新到 9 秒。暂停后计时隐藏，进度未变。恢复播放并关闭窗口后，从独立 UserDefaults 读回同集 14.61 秒进度。一次取址，无额外请求异常。测试观察代码仅在 Mac 本地测试构建启用。保留 `.local-data/apple/mac-buffer67*.log`（自动恢复）和 `.local-data/apple/mac-pause67*.log`（暂停再恢复）。

保留 `.local-data/apple/buffer67*.log`、`.local-data/android/buffer63-*.log`、`.local-data/windows/v64/` 和 publish-v64.log。交付目录 `.local-data/delivery/` 的 WWP-Mac-0.67.zip、WWP-Android-0.63-debug.apk、WWP-Windows-x64-0.64.zip 已验证 SHA256SUMS。上一版保留供回退。

### 2026-12-17 Android 和 Windows 选集定位

在详情或播放选集框内点击「定位当前」可清除搜索并滚回当前项，选集框保持打开。Android API 37 模拟器使用本地样片验证了无结果恢复、跳到第三项续播以及原集保留 9 秒进度。Windows 在 Mac 上交叉发布 win-x64，通过播放、分集进度及同步逻辑检查，WPF 界面待 Windows 实机验证。

本地保留 `.local-data/android/locate62-*.log`、`.local-data/windows/v63/` 和 publish-v63.log。交付目录 `.local-data/delivery/` 包含 WWP-Android-0.62-debug.apk 和 WWP-Windows-x64-0.63.zip，已核对 SHA256SUMS。保留 Android 0.61、Windows 0.62 供回退。

### 2026-12-17 Apple 选集定位

选集时点「定位当前」清除筛选并滚回当前集。使用本地样片验证了 Mac 跨集续播和 iPhone 17e 模拟器 83 项首尾定位、空结果恢复及进度保留。iOS 仅构建未签名设备包，未测真机。

本地保留 `.local-data/apple/` 下的 mac、device 构建和 locate66.log、ios66.log、locate66-*-release.log 验收记录。交付包 `.local-data/delivery/WWP-Mac-0.66.zip` 已通过完整性与 SHA256SUMS 校验，保留 0.65 供回退。

### 2026-12-17 Android 0.61、Windows 0.62 播放器内选集

在线剧集可在播放器内打开「选集」，查看各集进度、按集名或 #序号搜索。打开时暂停，关闭或重选本集时沿用打开前的播放状态，末集保留选集入口。

本地样片在手动换集测试基础上增加 TEST_RUNNER_WWP_PICK_EPISODE=1，客户端增加 --pick-episode。Android API 37 模拟器验证取消后仍暂停、搜索 #3、跳过特别篇、原集保留 10 秒和末集入口。Windows 在 Mac 上交叉构建，CatalogChecks 验证按序号和标题定位第三项、从 13 秒解码和保留原集记录。两端同步记录数均为 2 → 2 → 1。Windows WPF 交互待实机验证。

.local-data/android/pick61-{build,server}.log、.local-data/windows/pick62-server.log 和 publish-v62.log 记录验证与构建。Windows 发布目录为 .local-data/windows/v62/WWP。交付目录 .local-data/delivery 中 WWP-Android-0.61-debug.apk、WWP-Windows-x64-0.62.zip 已校验，保留 Android 0.60、Windows 0.61 回退包。

### 2026-12-17 Mac 0.65 和 iOS 0.64 播放器内选集

在线剧集播放器顶部的叠放卡片按钮打开选集面板，支持按集名和 #序号搜索。打开时暂停，重选当前集不重新取址，换集时保存进度并按目标集已有记录起播。末集仍可选集。

本地样片设置 TEST_RUNNER_WWP_PICK_EPISODE=1，在第一集和第二集之间插入特别篇。MacStreamChecks 配合 WWP_SKIP_NEXT=1 实测点击第三项，保留第一集约 20 秒并从第二集 13 秒记录续播。iPhone 18 Pro 模拟器 TEST_RUNNER_WWP_SKIP_NEXT=1 运行 testCatalog，验证重选当前集、搜索 #3、跳过特别篇和返回原集可续播。

.local-data/apple 下保留 mac、device、build 和 pick65.log、skip65.log、ios65.log。iOS 设备构建未签名。通用 Mac 包 .local-data/delivery/WWP-Mac-0.65.zip 已核对 SHA256SUMS，保留 0.64 回退包。

### 2026-12-17 Android 0.60、Windows 0.61 在线播放器手动换集

播放剧集时可直接点「下一集」，保留当前集进度并沿用下一集的起点。末集隐藏按钮，手动换集不修改自动连播。

本地样片服务设置 TEST_RUNNER_WWP_NEXT_RESUME=1、TEST_RUNNER_WWP_SKIP_NEXT=1，使用 --direct-check --review-next。Android API 37 模拟器运行 android_stream.py --direct --review-next --skip-next --auto --next-resume，验证第一集保留 10 秒、第二集恢复播放、自动连播仍关闭。Windows 在 Mac 交叉构建，CatalogChecks --automatic-next --skip-next 验证保留 10 秒和第二集从 13 秒解码。两端同步记录数为 2 → 2 → 1。Windows WPF 按钮交互仍待真机验证。

.local-data/android/skip60-{build,server}.log、.local-data/windows/skip61-server.log 和 publish-v61.log 记录验证与构建。Windows 发布目录为 .local-data/windows/v61/WWP。交付目录 .local-data/delivery 中 WWP-Android-0.60-debug.apk、WWP-Windows-x64-0.61.zip 已校验，保留 Android 0.59、Windows 0.60 回退包。

### 2026-12-17 Mac 0.64 和 iOS 0.63 在线播放器手动换集

在线剧集播放器的「播放下一集」保留当前集进度，下一集按已有记录起播。操作不改变自动连播偏好，末集隐藏入口。

MacStreamChecks 使用 WWP_SKIP_NEXT=1 运行 --mac-stream --review-next，验证第一集保留约 20 秒、第二集从 13 秒记录恢复。WWP_AUTO_NEXT=1 回归片尾暂停和自动连播。iPhone 18 Pro 模拟器 TEST_RUNNER_WWP_SKIP_NEXT=1 运行 testCatalog，确认手动换集、末集隐藏和返回第一集可续播。使用本地样片。

.local-data/apple 保留 mac、device、build、skip64.log、auto64.log、ios64.log。iOS 设备构建未签名。通用 Mac 包 .local-data/delivery/WWP-Mac-0.64.zip 已核对 SHA256SUMS，保留 0.63 回退包。

### 2026-12-17 Android 0.59 和 Windows 0.60 播放中调整连播

在线剧集有下一集时播放器显示「连播」，与详情页共用设置。Android API 37 模拟器运行 android_stream.py --direct --review-next --automatic-next --player-toggle，验证播放中开启、返回详情仍勾选、续播后自动换集、末集隐藏开关并停止。Windows 在 Mac 上通过交叉编译、CatalogChecks --automatic-next 选集与同步解码测试。WPF 控件交互待 Windows 真机验证。

.local-data/android/player59-{build,server}.log、.local-data/windows/player60-server.log 和 publish-v60.log 记录验证与构建。Windows 发布目录为 .local-data/windows/v60/WWP。交付目录 .local-data/delivery 的 WWP-Android-0.59-debug.apk、WWP-Windows-x64-0.60.zip 已校验，保留 Android 0.58、Windows 0.59 回退包。

### 2026-12-17 Mac 0.63 和 iOS 0.62 播放中调整连播

在线剧集有下一集时，播放器顶部提供叠放的播放图标。薄荷色实心代表开启，白色轮廓代表关闭。与当前详情页共用开关。普通影片和末集不显示。

MacStreamChecks 点击播放器内开关，分别验证开启后自动续播第二集与关闭后保留手动入口。iPhone 18 Pro 模拟器 testCatalog 验证关闭后返回详情状态、重新播放并开启、换集和末集隐藏。使用本地样片。

.local-data/apple 保留 mac、device、build 和 player63.log、manual63.log、ios63.log。iOS 设备构建未签名。通用 Mac 包 .local-data/delivery/WWP-Mac-0.63.zip 已核对 SHA256SUMS，保留 0.62 供回退。

### 2026-12-17 Android 0.58 和 Windows 0.59 片尾暂停

暂停时进度条与快进最多定位到片尾前 100 毫秒。在线进度仅在播放器确认结束后自动清除，最后半秒保留最近可续播点。

Android API 37 模拟器运行 android_stream.py --direct --review-next --automatic-next --paused-end。24 秒样片暂停快进到末端未跳集，退出保留 14 秒，恢复后自然播完进入第二集，末集停止。Mac 上 Windows CatalogChecks 通过 --episodes、--clear 和 --automatic-next，含暂停位置 23.5、23.9、24、25 秒保护和真实解码，WPF 拖动操作待真机验证。

.local-data/android/edge58-{build,server}.log、.local-data/windows/edge59-server.log 和 publish-v59.log 记录测试与构建。Windows 发布目录 .local-data/windows/v59/WWP。交付目录 .local-data/delivery 的 WWP-Android-0.58-debug.apk、WWP-Windows-x64-0.59.zip 已校验，保留 Android 0.57、Windows 0.58 回退包。

### 2026-12-17 Mac 0.62 和 iOS 0.61 在线片尾判断

当前 AVPlayerItem 发出结束通知后才清除进度并处理下一集。最后半秒内暂停或离开时，保留上一次有效续播点。

MacStreamChecks 在片尾前 80 毫秒暂停 1.8 秒并模拟其他播放项的结束通知。修复前已请求第二集，修复后仍暂停且保有记录，继续播放后才换集。自动与手动两种方式都从第二集 13 秒记录恢复。iPhone 模拟器 testCatalog 验证中断、恢复、连播与末集停止。片尾暂停边界只在 Mac 实测。

.local-data/apple 保留 mac、device、build 以及 edge62.log（复现）、fixed62.log、manual62.log、ios62.log。iOS 真机构建未签名。交付包 .local-data/delivery/WWP-Mac-0.62.zip 已校验，保留 0.61 回退包。

### 2026-12-17 连播与已有站点进度

本地测试服务设置 TEST_RUNNER_WWP_NEXT_RESUME=1 和 TEST_RUNNER_WWP_AUTO_NEXT=1，分别运行 test-online.mjs --direct-check --review-next。两次测试独占同一端口，依次执行。服务预置第一集 2 秒、第二集 13 秒。两端均验证中断后重播第一集、自动选择第二集、同步记录数 2 → 1 → 0 和退出后无残留会话。

- Android API 37 模拟器运行 android_stream.py --direct --review-next --automatic-next --auto --next-resume，第二集起播后暂停时读到 16 秒。服务日志为 .local-data/android/seed57-server.log。
- Mac 上运行 Windows CatalogChecks --automatic-next，校验续播值 2、7、13 秒，各起点实际解码并与首帧比较。完播由测试驱动，未运行 WPF。服务日志为 .local-data/windows/seed58-server.log。

本轮只改测试及文档，沿用现有交付包。

### 2026-12-17 Android 0.57 和 Windows 0.58 在线剧集自动连播

每次打开剧集详情默认关闭「自动播放下一集」。开启后完播才进入下一集，沿用该集保存的起点。窗口失去焦点时保留手动入口。

Android API 37 模拟器运行 android_stream.py --direct --review-next --automatic-next，配合 test-online.mjs --direct-check --review-next。第一集中断后续播，自动切到第二集，在第 4 秒暂停验证集名，末集结束返回详情并退出。Windows 在 macOS 交叉构建，CatalogChecks --steps 验证中断、末集、重复地址和非剧集保护，成功解码第二集第 13 秒样片。WPF 实际窗口切换待 Windows 实机验证。

.local-data/android/auto57-build.log、auto57-retest.log 与 .local-data/windows/publish-v58.log 记录构建及样片请求。Windows 发布目录为 .local-data/windows/v58/WWP。交付目录 .local-data/delivery 下 WWP-Android-0.57-debug.apk、WWP-Windows-x64-0.58.zip 已校验，保留 Android 0.56 和 Windows 0.57 回退包。

### 2026-12-17 Mac 0.61 和 iOS 0.60 在线剧集自动连播

多集剧集详情可开启「自动播放下一集」，默认关闭，随当前详情保存。播放器判定完成并关闭后按顺序播放，沿用下一集进度和会员取址流程。中途退出不跳集，iOS 仅在前台触发。关闭开关保留片尾手动入口。

MacStreamChecks 用 WWP_AUTO_NEXT=1 和默认环境分别运行 test-online.mjs --mac-stream --review-next，验证第二集从 13 秒进度恢复。iPhone 18 Pro 模拟器用 TEST_RUNNER_WWP_AUTO_NEXT=1 运行 testCatalog，验证中断、续播、进入第二集、末集停止和退出。使用本地样片，未访问线上 Notion。iOS 设备构建未签名。

.local-data/apple 保留 mac、device、build 和 auto61.log、manual61.log、ios61.log。通用 Mac 包 .local-data/delivery/WWP-Mac-0.61.zip 已核对 SHA256SUMS，保留 0.60 回退。

### 2026-12-17 Android 0.56 和 Windows 0.57 键盘登录

邮箱回车跳到密码，密码和通行码回车提交。Android API 37 模拟器在 android_member_api.py --keyboard 模式下长按回车，两种方式各一次客户端登录，均完成本地 main API 样片播放和退出。邮箱测试另有一次管理员初始化登录。Windows 已在 Mac 交叉构建并通过两种 API 登录请求次数检查，WPF 键盘操作待实机测试。

.local-data/android/key56-{build,email,passcode}.log 和 .local-data/windows/publish-v57.log 记录测试与构建。Windows 发布目录为 .local-data/windows/v57/WWP。交付目录 .local-data/delivery 的 WWP-Android-0.56-debug.apk 与 WWP-Windows-x64-0.57.zip 已核对 SHA256SUMS。保留前版 Android 0.55 和 Windows 0.56 供回退。

### 2026-12-17 Mac 0.60 和 iOS 0.59 键盘登录

邮箱回车进入密码框，密码或通行码回车与登录按钮共用校验逻辑。全空白凭据无法提交。切换登录方式时清空邮箱和密钥。

iPhone 18 Pro 模拟器通过 testDelayedLogout 和 testSiteSwitchClearsCredentials，覆盖回车登录、延迟退出期间换号、切换方式清空邮箱和站点切换。MacChecks 本地样片通过 AVPlayer、续播及账号隔离验证。Mac 登录键盘交互和 iOS 真机待测。

.local-data/apple 保留 mac、device、build 及 keyboard60.log、key60-*-release.log 和 mac60-tests.log。iOS 设备构建未签名。通用 Mac 包 .local-data/delivery/WWP-Mac-0.60.zip 已核对 SHA256SUMS，保留 0.59 供回退。

### 2026-12-17 Android 0.55 和 Windows 0.56 登录方式

默认邮箱登录，选择通行码时隐藏邮箱，切换方式清空输入。邮箱为空时提示补填，避免把密码当通行码提交。Windows 小窗口可滚动查看连接设置。

Android API 37 模拟器和 macOS 上运行的 Windows CatalogChecks 分别通过本地 main API 邮箱与零余额通行码样片播放、退出测试。Android 首次邮箱登录返回 401，增加输入内容和掩码长度检查后复测通过。Windows WPF 真机交互待测。

.local-data/android/mode55-{build,email,passcode}.log 和 .local-data/windows/publish-v56.log 记录验证和构建结果。Windows 发布目录为 .local-data/windows/v56/WWP。交付目录 .local-data/delivery 保留 WWP-Android-0.55-debug.apk 和 WWP-Windows-x64-0.56.zip，校验见 SHA256SUMS。前版 Android 0.54、Windows 0.55 可回退。

### 2026-12-17 Android 0.54 和 Windows 0.55 登录页

登录按钮下方提供折叠的「连接设置」，默认家庭站。Android API 37 只读模拟器使用 Debug 包验证默认隐藏、展开保留输入、切换云端站清空邮箱与密码、折叠保留站点提示。未发送登录请求。Windows 在 macOS 交叉编译通过，播放等待测试通过，WPF 界面待真机验证。

.local-data/delivery 下 WWP-Android-0.54-debug.apk 和 WWP-Windows-x64-0.55.zip 已核对 SHA256SUMS。保留 Android 0.53、Windows 0.54 供回退。构建记录在 .local-data/android/site54-build.log 和 .local-data/windows/publish-v55.log，Windows 发布目录为 .local-data/windows/v55/WWP。

### 2026-12-17 Mac 0.59 和 iOS 0.58 登录页

默认沿用家庭站，站点和地址放在登录按钮下方的「连接设置」。切换时清空邮箱和密码或通行码，保持设置展开。收起后仍提示已选择的云端站。站点只决定登录服务。

iPhone 18 Pro 模拟器通过 testSiteSwitchClearsCredentials，覆盖通行码清除、展开、切换及折叠提示。MacChecks 本地样片通过播放、续播、账户隔离和退出测试。Mac 登录界面人工验收及 iOS 真机待测。

.local-data/apple 下保留 mac 和 device 的 Release 产物、build 模拟器测试及 site59-new.log、site59-*-release.log、mac59-tests.log。iOS 设备构建未签名。Mac 通用包在 .local-data/delivery/WWP-Mac-0.59.zip，校验见 SHA256SUMS，保留 0.58 回退包。

### 2026-12-17 Windows 0.54 退出和切换账号

退出即清空本机登录界面和目录，后台用旧客户端注销并释放资源。切换站点或再次尝试登录后，旧请求不能覆盖新提示。服务器未确认退出时，原登录页会显示提醒。

macOS 上运行 CatalogChecks --logout-delay，配合 WWP_WINDOWS_LOGOUT=1 和 WWP_REDIRECT_CHECK=1 的本地 --direct-check 服务。旧账号注销延迟 10 秒返回 503，期间新账号完成登录，进度隔离，旧响应到达后新账号可取址并解码。另通过权限、续播、清除记录及本地 main API 零余额通行码播放和退出测试。Windows WPF 真机交互待测。

工作目录保留 .local-data/windows/v54/WWP 和 publish-v54.log、logout54-*.log。交付物位于 .local-data/delivery/WWP-Windows-x64-0.54.zip，按 SHA256SUMS 校验后完整解压，运行 WWP/WWP.exe。保留 0.53 包供回退。

### 2026-12-17 Android 0.53 退出和切换账号

退出时清空片单、搜索和目录状态，切换到登录页。旧会话在自己的队列中注销并关闭队列。下一次登录使用新客户端和队列。退出结果只更新原登录页的提示文字，不重置新会话。

在 API 37 模拟器安装 fixture。运行 `WWP_ANDROID_LOGOUT=1 WWP_REDIRECT_CHECK=1 node --import tsx apps/apple/test-online.mjs --direct-check` 和 `python3 apps/native-tests/android_stream.py --direct --logout-delay`，结束时向服务发送 SIGTERM。第一次退出响应延迟 15 秒，1.93 秒内检测到登录页，两个不同邮箱会员登录与旧退出请求有重叠。验证新账号无旧搜索及续播，第二次退出显示未确认提示，最终无残留测试会话。使用 main 工作区隔离 API 复测通行码零积分播放和正常注销也通过。

交付 .local-data/delivery/WWP-Android-0.53-debug.apk 已验签并校验 SHA256SUMS，保留 0.52 回退。日志位于 .local-data/android/logout53-*，其中 second-direct 和 main 为通过记录，首次使用浏览账号的记录待归档。

### 2026-12-17 Mac 0.58 与 iOS 0.57 退出与换号

点击退出后立即清除界面会话、最近观看和片单状态。旧会话独立请求服务器注销，延迟结果不覆盖新账号。仍停留在原登录页时，服务器未确认退出会显示提示。本机按账号保存的观看进度继续保留。

apps/apple 下运行 node --import tsx test-online.mjs，指定模拟器并使用 -only-testing:WWPUITests/OnlineTests/testDelayedLogout。iPhone 18 Pro 和 iPad Pro 11 英寸 M5 模拟器创建搜索和观看记录后，首次注销延迟 10 秒返回 503，2 秒内可见登录页，下一位会员在旧请求结束前完成登录，未继承记录。再次退出验证失败提示。MacChecks 验证账号隔离、清除会话和媒体播放。测试使用隔离的本地服务。

交付 .local-data/delivery/WWP-Mac-0.58.zip 已核对双架构、签名和校验和，保留 0.57 回退。iOS Release 为未签名 arm64。验证日志在 .local-data/apple/ 下 {ios,ipad}57-history.log、mac58-* 和 apple58-*。早期 ipad57-logout.log 为停止的 iPad mini 测试，待归档。

### 2026-12-17 主线会员接口联调

在下方四端 member-api.mjs 基础命令末尾单独追加 `--passcode`，指定 WWP_API_ROOT 为待测工作区。临时本地访问库创建零积分邀请和通行码会员。客户端通过 auth/login 和 auth/check 登录后，搜索、读取详情、申请一次影片地址、读取视频片段并退出。服务端检查余额仍为零、消费记录为空，未调用报价和旧播放接口，媒体请求未带站点 Cookie 或 CSRF 令牌。移除该参数可复测邮箱账号仅可浏览、开通会员后刷新权限、受限片源拒绝及正常播放。

本次在 Mac 使用 main 工作区（HEAD 840dc51，包含原有未提交改动）启动隔离 API，使用本地索引及样片，未连接生产站点或 Notion。Mac AVPlayer、iPhone 18 Pro 模拟器、Android API 37 模拟器和 Windows .NET 核心配合 FFmpeg，两种登录方式均通过。Windows 窗口和移动真机待验。记录位于 .local-data/apple/{passcode,email}-{desktop,main}.log、.local-data/android/{passcode,email}-main.log。仅更新测试，没有替换客户端交付包。

### 2026-12-17 iOS 0.56 指定时间跳转

在播放器右侧点时钟图标，输入秒数、分:秒或时:分:秒。与 Mac 共用解析逻辑，支持中文冒号。输入期间暂停，关闭面板时仅对同一播放项且应用在前台时恢复此前播放状态。

iPhone 18 Pro 和 iPad mini (A17 Pro) 模拟器分别运行 LibraryTests/testTimeJump，验证片尾越界、取消、横屏输入和本地跳转后继续播放。以 TEST_RUNNER_WWP_TIME_JUMP=1、TEST_RUNNER_WWP_RETRY_PLAYER=1、TEST_RUNNER_WWP_HOUR=1、WWP_RENEW_CHECK=1、WWP_REDIRECT_CHECK=1 运行 test-online.mjs 的 OnlineTests/testLongPlayback，验证本地媒体服务 1:00:10 跳转、退出后续播位置、旧链接失效后手动重试及播完同步。MacTrackChecks --jump 回归通过。

未签名 arm64 构建在 .local-data/apple/device/Build/Products/Release-iphoneos/WWP.app。测试记录位于 .local-data/apple/ 下 ios56-*、ipad56-* 和 jump56-mac*，较早诊断待归档。真机与真实 Notion 片源尚待验证。

### 2026-12-17 Android 0.52 跳到指定时间

本地和在线播放时点「跳转」或按 Ctrl+J。输入秒数、分:秒或时:分:秒，支持中文冒号。输入期间暂停，确认或关闭时恢复原播放状态。禁止跳到片尾或越界位置。

macOS 上构建 debug 和 fixture，在 API 37 模拟器串行运行 android_time.py --capture 和 android_stream.py --direct --auto --hour --retry-player --jump --capture。后者使用长片重试服务。验证越界关闭、横屏回车定位到第 12 秒保持暂停、键盘播放中定位后继续播放。模拟在线长片跳到 1:00:10，退出后显示同一续播位置，重试后达到 1:00:15，播完清除同步进度。

交付 .local-data/delivery/WWP-Android-0.52-debug.apk 已验签和核对 SHA256SUMS。保留 0.51 回退，日志和截图在 .local-data/android/jump52-*，早期诊断资料待归档。

### 2026-12-17 Windows 0.53 跳到指定时间

本地或在线播放时，点击进度条右侧时间或按 Ctrl+J，输入秒数、分:秒或时:分:秒。支持中文冒号，回车跳转，Esc 取消。输入面板打开时暂停处理播放器快捷键，释放播放项时关闭面板。

在 macOS 运行 CatalogChecks --episodes、--waiting、--clear、--hour --retry-player 和 --access。通过本机媒体服务用 FFmpeg 解码，输入 1：00：02 的帧摘要匹配第 3602 秒。Windows 窗口焦点、键盘和实际播放状态待实机复测。

交付 .local-data/delivery/WWP-Windows-x64-0.53.zip 已逐文件比对并核验 SHA256SUMS。保留 0.52 回退。交叉构建与验证记录在 .local-data/windows/ 下 v53/WWP、publish-v53.log 和 time53-*.log，早期诊断资料待归档。

### 2026-12-17 Mac 0.57 跳到指定时间

在本地或在线播放窗口点击时钟按钮或按 ⌘J。支持秒数、分:秒和时:分:秒，兼容中文冒号。回车跳转，保留原播放状态。切换影片后旧输入失效，禁止跳到片尾或越界位置。

MacChecks 验证本地与回环在线样片、暂停与播放、越界和旧播放项。MacTrackChecks 传入 scene1.mp4 路径和 --jump，在独立 AppKit 窗口用模拟按键验证工具栏隐藏时打开面板、聚焦、输入 00:09、回车和暂停定位。交付 .local-data/delivery/WWP-Mac-0.57.zip 已核对架构、签名与 SHA256SUMS。保留 0.56 供回退。诊断在 .local-data/apple/mac57-*、gui57*，ready 为等待媒体就绪后的通过记录，早期测试输出待归档。

### 2026-12-17 Mac 0.56 逐帧与书签快捷键

本地播放器暂停时用 Shift 加逗号、句号逐帧后退或前进，直接按逗号、句号继续跳转书签。在线播放器仍直接按逗号、句号逐帧。帮助面板按播放场景显示对应按键。

MacChecks 使用模拟键盘事件和真实 AVPlayer、AVPlayerLayer 对 20 fps 样片连续两轮验证 5.00 → 5.05 → 5.00 秒，保持暂停和两个原有书签。未接视频图层的早期测试不能观察到逐帧推进。交付 .local-data/delivery/WWP-Mac-0.56.zip 已检查双架构、签名与校验和，保留 0.55 回退。诊断位于 .local-data/apple/mac56-*.log，layer 和 repeat 为通过记录，早期输出待归档。

### 2026-12-17 Android 0.51 缓冲期间暂停

缓冲期间按钮显示「暂停」。用户暂停后立即隐藏等待提示并停止应用的 30 秒缓冲计时，再按播放重新计时。底层网络请求仍可能失败。

在 macOS 上构建 debug 和 fixture。API 37 模拟器安装 fixture 后运行 `WWP_ANDROID_BUFFER=pause WWP_REDIRECT_CHECK=1 node --import tsx apps/apple/test-online.mjs --direct-check`，另开终端执行 `python3 apps/native-tests/android_stream.py --direct --buffer --pause-buffer --capture`，最后向服务发送 SIGTERM 核对请求。测试服务间歇发送少量数据保持连接。实测第 6 秒缓冲，暂停 32 秒后位置不变，继续播放后再次显示两级缓冲提示，恢复到第 19 秒，全程一次取址。

交付 .local-data/delivery/WWP-Android-0.51-debug.apk 已验签并校验 SHA256SUMS，保留 0.50 回退。日志和截图在 .local-data/android/pause51-*，早期诊断资料待归档。

### 2026-12-17 Windows 0.52 播放超时与续播

在线窗口载入和首次定位共享等待时间。播放未推进达 30 秒后退出窗口，由详情页询问是否重试。暂停不计时，主动跳转重新计时。解码器短暂报告零时保留重试位置，主动回到片头仍然生效。

macOS 上运行 CatalogChecks --waiting、--clear、--access 和 --hour --retry-player。另以 `TEST_RUNNER_WWP_HOUR=1 WWP_RENEW_CHECK=1 WWP_REDIRECT_CHECK=1 TEST_RUNNER_WWP_SLOW_RESUME=seek node --import tsx apps/apple/test-online.mjs --direct-check` 配合 `CatalogChecks --hour --retry-player --stalled`，模拟时钟触发超时，实际阻塞本机媒体响应。确认重试前旧监听关闭、下载中止，重新取址后 1:00:02.5 的帧摘要一致，测试结束无挂起请求。Windows WPF 窗口、实际计时与真实片源待验。

交付 .local-data/delivery/WWP-Windows-x64-0.52.zip 已逐文件比对并校验 SHA256SUMS。保留 0.51 回退，较早构建待归档。构建 .local-data/windows/v52/WWP，诊断 .local-data/windows/ 下 publish-v52.log、timeout52-* 与 hang52-*。

### 2026-12-17 Apple 0.55 续播定位与首次缓冲

在线续播定位超过 8 秒提示目标时间。取得地址后，定位与首次缓冲共用约 30 秒，避免两次等待叠加。定位超时无需等待系统回调即可退出。自动取址失败后，手动重试保留目标位置。

在 apps/apple 运行 `TEST_RUNNER_WWP_SLOW_RESUME=seek TEST_RUNNER_WWP_RETRY_PLAYER=1 TEST_RUNNER_WWP_HOUR=1 WWP_RENEW_CHECK=1 WWP_REDIRECT_CHECK=1 node --import tsx test-online.mjs -destination 'platform=iOS Simulator,name=iPhone 18 Pro' -only-testing:WWPUITests/OnlineTests/testLongPlayback`。本地服务只返回第二次播放的影片前段，阻塞尾部请求。刷新请求从 39.41 秒提前到 30.36 秒，模拟刷新 503 后按原位置重试、播放结束和进度同步均通过，测试结束无挂起媒体请求。将 seek 改为 1 可模拟延迟 11 秒后返回 403。

交付 .local-data/delivery/WWP-Mac-0.55.zip 已校验签名、双架构及校验和。保留 0.54 回退。iOS Release 未签名。诊断在 .local-data/apple/，ios55-resume.log 为慢响应测试，ios55-{seek,deadline,trace}.log 为定位排查，ios55-combined.log 与 ios55-combined-{ios,mac}-release.log 为最终验证。较早诊断留待归档。

### 2026-12-16 Windows 0.51 在线播放等待提示

播放器每半秒检查缓冲状态和播放位置。等待约 1 秒提示载入或缓冲，8 秒后提示等待较慢。暂停时隐藏提示，恢复播放或向后跳转时重新计时。等待提示不拦截鼠标操作，不改变取址和进度保存策略。

macOS 上运行 CatalogChecks 的 `--waiting`、`--clear`、`--hour --retry-player` 与 `--access`，后面三项使用本机测试服务。Windows WPF 实机待验，重点检查慢速起播、暂停、拖动和中断恢复。自包含交叉构建输出在 .local-data/windows/v51/WWP，日志为 publish-v51.log、buffer51-direct.log 和 buffer51-access.log。交付 .local-data/delivery/WWP-Windows-x64-0.51.zip 已逐文件比对并核验 SHA256SUMS，保留 0.50 回退，早期构建待归档。

### 2026-12-16 Android 0.50 播放等待提示

在线播放首次载入约一秒后显示提示，续播显示目标时间。播放中等待数据时显示缓冲提示，超过 8 秒说明等待较慢，恢复时移除提示。保留原有 30 秒超时处理。

在 macOS 上构建 fixture 和 debug。API 37 模拟器安装 fixture 后，在仓库根目录启动 `WWP_ANDROID_BUFFER=1 WWP_REDIRECT_CHECK=1 node --import tsx apps/apple/test-online.mjs --direct-check`，另开终端运行 `python3 apps/native-tests/android_stream.py --direct --buffer --capture`，结束时向服务发送 SIGTERM 核对统计。使用本地样片，观察到进度停在 6 秒，恢复后到 14 秒，仅一次取址，退出后无活跃会话。

交付 `.local-data/delivery/WWP-Android-0.50-debug.apk` 已验签，保留 0.49 供回退。构建、服务、模拟器日志和两张截图在 `.local-data/android/buffer50-*`，早期诊断资料待归档。

### 2026-12-16 Apple 0.54 在线加载与退出

媒体载入超过 0.8 秒显示等待提示，续播时带目标时间。播放过程中等待数据时提示缓冲，超过 8 秒提示等待较慢。退出时取消定位和资源加载。iPhone 模拟器在 apps/apple 运行 WWP_REDIRECT_CHECK=1 node --import tsx test-online.mjs -destination 'platform=iOS Simulator,name=iPhone 18 Pro' -only-testing:WWPUITests/OnlineTests/testSlowStart，首次请求延迟 15 秒，在等待期间退出，再以 4 秒延迟打开并验证正常续播记录。服务端观察到首次连接在第二次授权前已关闭。Mac --handoff 复测通过。长时间中途缓冲文案未单独触发验证。

同一命令改用 `-only-testing:WWPUITests/OnlineTests/testMidstreamBuffer` 可复测播放中断。使用本机 96 秒样片，分批发送前六分之一后暂停传输 29 秒。iPhone 18 Pro 模拟器验证两级缓冲提示、等待时进度保持、关闭按钮可用、恢复后进度继续、退出后可续播，全程只取址一次。未访问真实 Notion。诊断保留在 `.local-data/apple/`，ios55-buffer{,2,3}.log 记录未起播的测试配置，ios55-buffer4.log 和 ios55-repeat.log 记录通过结果。没有变更交付版本。

交付 .local-data/delivery/WWP-Mac-0.54.zip，保留 0.53 供回退。诊断目录 .local-data/apple/ 下 ios54-slow.log 为修复前失败记录，ios54-cancel.log 与 ios54-repeat.log 为复测记录，ios54-{mac,ios}-release.log 为构建记录。iOS Release 未签名。

### 2026-12-16 在线播放重试

Windows 0.50 播放中断后关闭旧播放器和本机媒体连接，在影片详情窗口询问是否重试，保留剧集和最近位置。权限不足、下架、取址限流时不重复请求。拒绝重试或取消取址时，如果进度已变化，按原同步设置尝试上传。

在 macOS 交叉构建 Windows x64 包。使用长片服务并设置 TEST_RUNNER_WWP_RETRY_PLAYER=1，运行 CatalogChecks --hour --retry-player。验证刷新返回 503 后旧连接已释放，重试后 1:00:02.5 的 12 帧摘要一致，已取消的请求不再取址。--access-check 服务配合 --access 检查七种响应。WPF 弹窗、用户拒绝后的同步和系统解码器仍需 Windows 实机验收。交付目录 .local-data/delivery/WWP-Windows-x64-0.50.zip，保留 0.49 供回退。工作目录 .local-data/windows/v50/WWP，记录 .local-data/windows/{publish-v50,retry50-direct,retry50-access}.log。

Android 0.49 支持在错误页按最近保存位置重新取址，系统返回键回到原详情页。媒体播放期间约每三秒保存进度，突发中断可能回退数秒。Android API 37 模拟器安装 fixture APK 后，使用下方长片服务环境并增加 TEST_RUNNER_WWP_RETRY_PLAYER=1。运行 python3 apps/native-tests/android_stream.py --direct --auto --hour --retry-player。另启动 --access-check 服务并运行 android_stream.py --access 验证错误按钮。测试包 .local-data/delivery/WWP-Android-0.49-debug.apk，保留 0.48 供回退。诊断记录 .local-data/android/retry49-{build,emulator,direct,access}.log。

Apple 0.53 在网络中断、临时服务错误或播放地址刷新失败后提供播放器内重试。按钮显示最近有效的播放位置，用户主动点击才发起新一轮取址。每轮媒体失败最多自动刷新一次。权限不足、影片下架和限流时返回详情，登录过期回到登录页。

在 apps/apple 目录用 TEST_RUNNER_WWP_RETRY_PLAYER=1 TEST_RUNNER_WWP_HOUR=1 WWP_RENEW_CHECK=1 WWP_REDIRECT_CHECK=1 运行 node --import tsx test-online.mjs -destination 'platform=iOS Simulator,name=iPhone 18 Pro' -only-testing:WWPUITests/OnlineTests/testLongPlayback。第二次播放地址过期，自动取址返回 503，在播放器内手动重试并播至片尾。另用 testPlaybackAccess 检查错误操作入口。测试均使用本地样片。记录位于 .local-data/apple/ios53-{retry,access,ios-release,mac-release}.log。Mac 通用包 .local-data/delivery/WWP-Mac-0.53.zip，保留 0.52 供回退。

### 2026-12-16 跨客户端续播与旧站点兼容

Android 0.48 和 Windows 0.49 在在线详情页提供「清除本集进度」。按片源键清除，启用同步时先核对站点记录，若其他设备有不同的新进度则保留双方记录。只清除本机时同时移除同步基线，重新开启后可以从站点恢复。测试包为 .local-data/delivery/WWP-Android-0.48-debug.apk、WWP-Windows-x64-0.49.zip，保留前一版本供回退。工作目录和诊断记录为 .local-data/windows/v49/WWP、.local-data/windows/publish-v49.log 和 .local-data/android/clear48-{build,emulator}.log。

Android 模拟器在下方 --sync 或 --local-only 命令末尾追加 --clear，检查取消、确认和返回立即播放。同步测试预置另一集 7.5 秒记录，清除后通过独立会话验证该记录完整保留。Windows 核心在 macOS 运行 node --import tsx apps/native-tests/progress-server.mjs dotnet apps/native-tests/bin/Debug/net10.0/CatalogChecks.dll --clear，覆盖站点冲突、单集清除和重新开启同步。Windows WPF 界面待实机验证。

Apple 0.52 修复在关闭同步后手动清除本机进度、再开启同步时误删站点记录的问题。仅移除该集的本机记录和同步基线，保留其他集的基线。重新开启同步时，站点仍有的记录可恢复。已在 Mac --handoff 和 iPhone 模拟器 --sync 中验证，后者核对恢复时只有 GET，随后明确要求同步清除时才有 POST。旧版已经清除的站点记录无法通过本修复找回。交付包 .local-data/delivery/WWP-Mac-0.52.zip，构建记录 .local-data/apple/ios52-{ios,mac}-release.log，iOS Release 未签名。

Apple 0.51 清除「继续观看」卡片前确认片名、剧集、时间和同步范围。同步期间禁用清除，确认时再次检查账号会话和记录是否变化。iPhone 18 Pro 模拟器使用下方 --ios 命令，指定缺少进度接口的主线工作树并追加 --local-only，或使用原生工作树并追加 --sync。两项均验证取消后原位置可续播、确认后卡片移除。本机模式仅一次进度 GET 返回 404，开启同步时验证三轮读写和独立会话读取空记录。Mac 与 Windows 续播回归通过。Mac 通用包为 .local-data/delivery/WWP-Mac-0.51.zip，构建日志为 .local-data/apple/ios51-{ios,mac}-release.log。iOS Release 未签名。

Android 0.47 在首次读取有效站点进度后才保存同步设置。若返回 404，详情页显示「该站点暂不支持进度同步」，保留本机续播和关闭状态。测试包为 .local-data/delivery/WWP-Android-0.47-debug.apk，保留 0.46 供回退。构建和模拟器记录为 .local-data/android/sync47-build.log、sync47-emulator.log。

下方 Android 会员 API 命令支持两种附加参数。指定 WWP_API_ROOT 为缺少进度接口的主线工作树并追加 --local-only，检查只发一次进度 GET、无上传且仍能续播。使用原生工作树并追加 --sync，检查开启时上传本机进度，接着播放后再次上传并由独立会话读取。两项使用独立临时账号，依次运行。

Windows 0.48 首次开启自动同步时先读取站点快照，站点返回 404 时提示暂不支持同步，保留本机进度并维持关闭状态。交付包为 .local-data/delivery/WWP-Windows-x64-0.48.zip，构建在 .local-data/windows/v48/WWP，日志为 .local-data/windows/publish-v48.log。保留 0.47 作为回退，历史构建待归档。

修正 member-api.mjs 子进程遗漏 WWP_API_ROOT 的问题。12 月 15 日原有测试只能证明原生工作树的兼容性。12 月 16 日重新指定 main 工作树（HEAD 840dc51，含已有未提交改动）并打印实际加载路径。脚本增加工作目录与源码根目录一致性检查。此版本 main 缺少 /api/member/progress，Mac 和 Windows 首次开启同步均验证返回 404 后本机记录不变。下方 --handoff 仅用于具备进度接口的原生工作树。

在 macOS 重新编译 MacStreamChecks 与 CatalogChecks，确认 dotnet 和 FFmpeg 在 PATH 后运行以下命令。

```sh
node --import tsx apps/native-tests/member-api.mjs "$PWD/.local-data/apple/MacStreamChecks" --member-api --handoff
```

Mac AVPlayer 播放到约 3 秒并上传，Windows 核心在独立会话读取进度，验证位置误差小于 1 毫秒，使用 FFmpeg 解码该位置与 12.5 秒的画面并写回 12.5 秒。Mac 读取新进度后跳转并播放至片尾，第三个会话确认进度已清除。主线兼容性检查使用下方两条桌面端命令，在 --member-api 后加 --local-only 并指定 WWP_API_ROOT 为缺少进度接口的站点源码路径。Android 测试模拟器诊断见 .local-data/android/main-api48-emulator.log。

### 本地会员 API 联调

在原生工作树根目录运行。需要 Node、tsx、已构建的客户端检查程序和 FFmpeg。可将环境变量 WWP_API_ROOT 设为另一个已安装依赖的工作树绝对路径，默认使用当前工作树。API 在所选工作树内启动，客户端从原生工作树根目录启动。

```sh
dotnet build apps/native-tests/CatalogChecks.csproj
node --import tsx apps/native-tests/member-api.mjs dotnet "$PWD/apps/native-tests/bin/Debug/net10.0/CatalogChecks.dll" --member-api
node --import tsx apps/native-tests/member-api.mjs "$PWD/.local-data/apple/MacStreamChecks" --member-api
node --import tsx apps/native-tests/member-api.mjs --ios 'platform=iOS Simulator,name=iPhone 18 Pro'
node --import tsx apps/native-tests/member-api.mjs python3 -Bu apps/native-tests/android_member_api.py
```

iOS 使用 Xcode 和已安装的模拟器，按本机设备调整 destination。测试在确认「仅可浏览」后通过临时回环端点触发另一个会话兑换测试会员。检查当前详情页刷新、播放计时、关闭后显示「继续观看」及退出登录。Xcode 测试结果保存在 .local-data/apple/build/Logs/Test，历史结果可评估归档。

Android 使用专用模拟器和 fixture APK，设置 ANDROID_SERIAL，确保 adb 在 PATH，Windows 可用 python 替代 python3。脚本独占 18567 端口，自动添加和移除 adb reverse，已有映射时停止。专用模拟器日志位于 .local-data/android/member-api-emulator.log。测试检查搜索、权限刷新、播放进度、返回详情及退出登录。仅使用临时生成的测试凭据，禁止传入真实会员密码。

Windows PowerShell 可将第一条 node 命令的 DLL 路径写为 (Resolve-Path apps/native-tests/bin/Debug/net10.0/CatalogChecks.dll).Path。MacStreamChecks 需在 macOS 以 WWP_LOCAL_TESTS 编译。

在 macOS 分别加载 main 工作树和原生工作树的 server.ts，Mac AVPlayer、Windows 客户端核心、iPhone 18 Pro 模拟器和 Android API 37 模拟器各通过两组测试。临时账号未开通时取址返回 403，另一会话开通影院会员后，原会话刷新并使用先前浏览到的剧集键取址。额外分区仍返回 403。检查成功取址一次、本地 MP4 Range 读取、禁止媒体请求携带站点凭据、无报价和席位请求、退出成功。专用子进程将 API 限制在回环地址，使用临时目录存储账户和索引，退出后清理。未访问生产服务和真实 Notion 文件，未验证 Windows WPF。

当前验收以直接播放为准。下文涉及线路、报价、扣费、重播期限、席位及对应自动化用例的说明仅作历史记录。Mac 本地样片用 `apps/apple/test-online.mjs --mac-stream` 配合 MacStreamChecks 检查两次独立取址、Range、续播、完播清除及零报价和席位请求。iPhone 18 Pro 模拟器与 Android API 37 模拟器均已通过本地样片直播、退出续播、完播清除和登出检查。iOS 同时检查只读账号和查看下一集。Windows 的 .NET 客户端在 macOS 上验证了只读拒绝、两次独立取址和播放器桥接的分段字节。尚未验证真实 Notion 影片、移动真机或 Windows 桌面播放。

- iOS 在 `apps/apple` 运行 `node --import tsx test-online.mjs -destination 'platform=iOS Simulator,name=iPhone 18 Pro' -only-testing:WWPUITests/OnlineTests/testCatalog`，按已安装的模拟器调整名称。
- Android 与 Windows 分别启动一次 `node apps/apple/test-online.mjs --direct-check`，使用本地端口 18567。Android 使用安装 fixture 版的专用模拟器及 `python3 apps/native-tests/android_stream.py --direct`。Windows 客户端用 `dotnet run --project apps/native-tests/CatalogChecks.csproj -- --direct`。每次测试后给对应服务发送 SIGTERM，检查退出码为 0、direct 为 2 且 unexpected 为 0。
- 验收记录在 `.local-data/apple/ios42-direct.log`、`.local-data/android/direct40-server.log` 和 `.local-data/windows/direct40-server.log`。Android 截图保存在相同目录的 direct40-detail.png 和 direct40-resume.png。

### 单片观看权限

四个平台将媒体取址的 403、404、409/410、429 和服务端故障分别提示为无观看权限、已下架或不可访问、地址暂不可用、请求频繁和服务不可用。仅 401 清除会话。用 `node apps/apple/test-online.mjs --access-check` 启动本地服务，再用 `dotnet run --project apps/native-tests/CatalogChecks.csproj -- --access` 验证。对样片服务发 SIGTERM 后应观察到 7 个预期状态码、零媒体请求、零残留会话及退出码 0。日志在 `.local-data/windows/access45-server.log`，签名跳转与并发刷新回归记录在 redirect45-server.log。

Apple 在 apps/apple 运行 `node test-online.mjs --mac-stream --access` 检查取址错误分类，iOS 用 testPlaybackAccess 检查界面。Android 启动独立的 --access-check 服务后运行 `python3 apps/native-tests/android_stream.py --access`。两端的移动界面测试要求单片无权限后可退回片库，登录过期则回到登录页。服务端样例按 403、404、409、410、503、429、401 的顺序响应独立点击，检查未触发媒体读取、报价或自动重试。日志在 .local-data 下的 apple/mac-access46.log、apple/ios47-access.log、android/access45-server.log 和 windows/access45-repeat-server.log。

Android 0.46 和 Windows 0.47 在仅可浏览的详情页增加「刷新观看权限」。沿用当前会员会话，授权后恢复剧集选择及已开启的进度同步。交付目录 .local-data/delivery 下的 WWP-Android-0.46-debug.apk 与 WWP-Windows-x64-0.47.zip 已校验。保留 0.45 APK 和 0.46 Windows 包用于回退。Windows 当前构建位于 .local-data/windows/v47/WWP，历史构建待归档。

沿用下方 Windows 长片服务命令，额外设置 TEST_RUNNER_WWP_REFRESH=1。每项单独启动服务。Android 专用模拟器安装 fixture 后运行 python3 apps/native-tests/android_stream.py --direct --auto --hour --refresh，Windows 核心在 macOS 运行 CatalogChecks --hour --refresh。覆盖刷新返回 503、仍无权限、授权后令牌轮换、跨小时续播和完播清除。记录在 .local-data/android/refresh46-{build,server}.log 和 .local-data/windows/{publish-v47,refresh47-server}.log。Android 真机、Windows 桌面与真实会员服务待验。

Windows 0.46 统一播放器、书签和续播时间格式，超过 24 小时保留累计小时。交付包为 .local-data/delivery/WWP-Windows-x64-0.46.zip，构建目录为 .local-data/windows/v46/WWP，0.45 保留供回退。macOS 上交叉发布 win-x64，Windows WPF 和系统解码器待实机验证。

在仓库根目录用环境变量 TEST_RUNNER_WWP_HOUR=1、WWP_REDIRECT_CHECK=1、WWP_RENEW_CHECK=1 启动单独的 node --import tsx apps/apple/test-online.mjs --direct-check，等待 fixture ready 后运行 dotnet run --project apps/native-tests/CatalogChecks.csproj -- --hour，结束后向该服务发送 SIGTERM 并检查退出码。使用 .NET 10 和 FFmpeg，验证从 59:58 续播、1:00:02.5 重新打开后解码帧一致、完播双端清除。服务验证日志为 .local-data/windows/hour46-server.log。

Mac 交付包使用 .local-data/delivery/WWP-Mac-0.58.zip。0.57 保留供回退，较早构建和日志待归档。

Apple 0.50 为仅可浏览的会员提供详情页「刷新观看权限」。GET /api/auth/check 必须确认原账号、有效 CSRF 和明确的 canPlay 才更新权限。授权后按该账号既有偏好同步。播放仍由 /api/direct-download 逐片校验。MacStreamChecks 使用 TEST_RUNNER_WWP_REFRESH=1、WWP_REDIRECT_CHECK=1 和 WWP_RENEW_CHECK=1，iOS testLongPlayback 另加 TEST_RUNNER_WWP_HOUR=1。模拟 503、仍不可播、已开通并更换令牌。日志在 .local-data/apple/{mac-refresh50,ios50-refresh,ios50-ios-release,ios50-mac-release}.log。仅本地模拟服务，未访问实际会员或 Notion 附件。

Apple 0.49 在 StreamPlayer 消失时停止播放并保存最终位置，随后按用户设置同步。登录失效时跳过同步。MacStreamChecks 等待实际退出和同步完成，长片测试开启同步后由播放器自动上传，第二个独立配置读取并比对精确位置，完播后再次读取确认已清除。短片用例覆盖首次手动开启同步。验证记录在 .local-data/apple/ 下的 mac-hour49.log、mac-short49.log、ios49-hour.log 和 ios49-expiry.log，构建日志为 ios49-{ios,mac}-release.log。

0.48 等待播放器就绪后再定位，跨小时显示时分秒。用本地生成的 1:00:24 样片从 59:58 开始，验证跨小时续播、地址过期重取及完播清除。Mac 和 iPhone 模拟器用 TEST_RUNNER_WWP_HOUR=1 WWP_RENEW_CHECK=1 WWP_REDIRECT_CHECK=1 运行 test-online.mjs，Mac 另设 TEST_RUNNER_WWP_SYNC_CHECK=1，iOS 选择 testLongPlayback。日志在 .local-data/apple/{mac-hour48,ios48-hour}.log 和 .local-data/android/hour45-server.log。未使用真实 Notion 片源。

Apple 在播放器退出后再清理过期会话和导航栈。iOS 显式保留当前标签页，避免返回本地片库。0.46 两个构建仅用于排查。可为 testPlaybackAccess 设置 WWP_EXPIRE_ONLY=1 单独复现会话过期。

### 播放下一集

剧集自然播完后可以直接点播下一集。下一集已看过一部分时显示起播时间。选集箭头只切换详情，普通影片版本、播到最后一集或中途退出不提供连续播放入口。

Mac 用 WWP_LOCAL_TESTS 编译 MacStreamChecks 后在 apps/apple 运行 `node test-online.mjs --mac-stream --review-next`。测试仅向自己的窗口发送鼠标事件，分别点击第一集的续播按钮和片尾的播放下一集，验证恢复到第二集第 13 秒及播完清除。日志在 `.local-data/apple/mac-next45-click.log`。该定位辅助只编入本地测试。

iOS 的 testCatalog 同时设置 `TEST_RUNNER_WWP_SYNC_CHECK=1` 和 `TEST_RUNNER_WWP_NEXT_RESUME=1` 验证恢复第二集第 13 秒。Android 样片服务用 `TEST_RUNNER_WWP_NEXT_RESUME=1 node --import tsx apps/apple/test-online.mjs --direct-check --review-next`，运行 `android_stream.py --direct --auto --review-next --next-resume`。Windows 样片服务使用 --steps-check，客户端验证用 --steps。日志位于各平台工作目录下的 ios45-next-resume.log、next-resume44-server.log 和 next44-server.log。

### 会员续播与跨设备合并

同步合并比较观看时间、时长和片源，不再将旧线路差异视为进度冲突。Windows 和 Android 读取旧同步基准时去掉线路后缀，服务端仍沿用原协议。站点续播会重新核对记录与片源，用户点击播放才请求所选集的地址。

- 在本地启动 `node --import tsx apps/apple/test-online.mjs --resume-check`，分别运行 Android 的 `android_resume.py` 和 Windows 组件的 `--resume`，每次重启样片服务。iOS 选用 `testSiteResume`。检查第二集 13 秒、并发更新、下架、账号隔离和关闭自动同步时零写入。日志在各平台目录下的 ios44-resume.log、resume43-server.log。
- 启用自动同步时，Mac 的 --mac-stream 和 iOS 的 testCatalog 设置 `TEST_RUNNER_WWP_SYNC_CHECK=1`。Android 服务用 `TEST_RUNNER_WWP_SYNC_CHECK=auto` 和 --direct-check，测试用 android_stream.py --direct --auto。测试观察到进度写入后完播清除。Mac 首次双配置运行未收到同步记录，增加请求状态和同步状态诊断后连续两次通过，初次原因未确认。日志为 mac-sync44.log、mac-sync44-repeat.log、ios44-sync-final.log 和 sync43-server.log。
- Swift 和 Windows 组件通过 progress-server.mjs 交换进度，覆盖仅线路不同、真实冲突、过期写入和 503 重试。55 读、21 写、无残留会话。记录位于 `.local-data/sync/cross44.log`，验证程序为同目录的 ProgressChecks44。

### 失效地址恢复验证

为上述样片服务设置环境变量 `WWP_RENEW_CHECK=1`，使续播返回的第二个地址在媒体读取时收到 HTTP 403。首次播放、续播、刷新应合计获取三次地址，且 unexpected 为零。Apple 在媒体播放失败、卡住超过 30 秒或发现已过期的时间戳时可重新取址，恢复时使用上次有效播放位置。Android 对媒体 HTTP 401、403、410 重新取址并沿用最近保存的位置。Windows 在本地桥接层重发相同字节范围，用 `WWP_RENEW_CHECK=concurrent` 验证读完首段后两个并发请求共享一次刷新。会员接口的权限拒绝不触发媒体刷新。这些测试仅使用本地短片，不证明真实签名长片全程可用。

当前验证记录在 `.local-data/apple/mac-renew43.log`、`.local-data/apple/ios43-renew.log`、`.local-data/android/renew41-server.log` 和 `.local-data/windows/concurrent41-server.log`。

### 签名地址跳转

在失效测试基础上为样片服务增加环境变量 `WWP_REDIRECT_CHECK=1`。本地服务用 /signed/ 地址、302 相对路径、307 绝对地址及含编码特殊字符的模拟签名验证媒体请求。检查 redirected 和 direct 均为 3、unexpected 为 0，且含 Range 响应。Windows 用 concurrent 模式。Android 和 Windows 的无凭据媒体请求最多跟随四次跳转，目标限于原主机和已列出的 Notion 及存储域名，正式包只接受默认端口 HTTPS。Apple 仍由 AVPlayer 处理跳转。真实跨域签名链尚待实测。

日志见 `.local-data/apple/mac-redirect44.log`（使用 0.43 播放器）、`.local-data/apple/ios43-redirect.log`、`.local-data/android/redirect42-server.log` 和 `.local-data/windows/redirect42-server.log`。

本机工作集包括 `.local-data/apple` 下的 device、mac、ios47 构建日志，`.local-data/android/access45-build.log` 和 `.local-data/windows/v45`。交付包和 SHA256SUMS 位于 `.local-data/delivery`。旧包和诊断日志作为回退与归档候选保留。

## 历史开发记录

2026-12-14 · 基于 main 的 109ba57 · 独立开发分支 feat/native-app

建议先做一个能看完一部电影的客户端。打开 App 后，用户能找到上次观看的电影，点一下从离开的位置继续播放。网页版继续承担管理、运营和完整的资料浏览。

当前优先推进 macOS、iPhone、iPad、Android 和 Windows。用户和目标人群目前没有 Apple TV 设备，暂缓 tvOS 开发和验收。

## Apple 0.41、Android 和 Windows 0.39 · 详情页重播到期

停留在详情页时，已知截止时间的免费重播报价到期即失效。手动检查后才加载新报价。播放前仍复核服务端报价，详情页计时不影响已开始的播放。

- iPhone 模拟器使用 testIdleReplay，Android API 37 模拟器用 test-online.mjs --replay-check --idle-replay 配合 android_stream.py --replay --idle-replay --capture。首次报价和手动复查各一次，未开播、无席位残留。
- iPad 模拟器使用 testReplayExpiry 验证排队后变价。Windows CatalogChecks --replay 在 Mac 验证过期前一毫秒、截止时刻、过期后和收费报价豁免。Mac --mac-stream 正常续播和片尾回归通过。Mac 桌面计时见下文。Windows 桌面计时、真实会员及移动真机仍待验。

本机保留 .local-data/apple/{ios41*,idle41.png,mac-stream41.log}、android/{idle39*,replay39*}、windows/{v39,*39*.log} 及现有增量构建。交付目录保留 WWP-Mac-0.41.zip（本地签名）、WWP-Windows-x64-0.39.zip（未签名）、WWP-Android-0.39-debug.apk 和 SHA256SUMS。iOS 未签名 Release 已构建。上一版保留回退，旧截图及构建日志可后续归档。

### Mac 详情页免费重播到期回归

按下文方式重新编译 MacStreamChecks，在 apps/apple 下运行 `node test-online.mjs --mac-idle`。测试窗口挂载正式 PlaybackOptions，使用临时偏好域和回环服务。先保存国际线路 12 秒进度，分别在免费期内与到期后截取测试窗口内容，再由 Vision 在后台识别简体中文。定位并点击“重新检查”后，核对收费确认按钮与保留的 12 秒位置。服务端要求恰好两次报价、零席位申请、零开播和零媒体请求，并核对退出登录。仅在 Apple Silicon Mac 测试。

本机 .local-data/apple 保留 mac-idle41*.log、mac-replay-{free,expired,paid}.png 和 MacStreamChecks。初次诊断的 idle41-sample.txt 和缩略图可后续归档。此次仅更新测试，无需替换 0.41 安装包。

## Apple 0.40、Android 和 Windows 0.38 · 免费重播

当服务端报价为免费且原因是 playback_replay 时，按设备本地时间显示该线路的免费重播截止时间。缺少有效时间则仅标注本次免费重播。开播前重新报价，若免费变收费则停止，需重新确认。

测试服务模拟首次报价免费、排队后恢复收费。iPhone 18 Pro 和 iPad mini 模拟器运行 testReplayExpiry。Android API 37 模拟器运行 android_stream.py --replay --capture，Windows 客户端逻辑在 Mac 运行 CatalogChecks --replay，两者分别配合 node apps/apple/test-online.mjs --replay-check，退出用 SIGTERM。每轮三次报价、一次席位释放、无开播或媒体请求。Mac --mac-stream 正常播放回归通过，未单独测试 Mac 到期界面。未使用生产账号。

保留 .local-data/apple/ios40*、mac-stream40.log、android/replay38*、windows/{v38,publish-v38.log,replay38-server.log} 及增量构建。交付目录 WWP-Mac-0.40.zip 本地签名未公证，WWP-Android-0.38-debug.apk 已验签和模拟器冷启动，WWP-Windows-x64-0.38.zip 未签名，均核对 SHA256SUMS。iOS 未签名 Release 通过，真机和 Windows 桌面仍待验。保留上一版供回退，旧日志和诊断截图可后续归档。

## Apple 0.39、Android 和 Windows 0.37 · 播放余额预览

收费报价下方显示服务端返回的当前余额及预计剩余。缺少余额字段时不推算，余额不足时不展示扣费后余额。仍按开播前复核的线路、片源、价格、单位及支付能力判断能否开播。只改变余额且仍足额不会触发价格变动提示。未增加请求或改动生产服务。

本地报价样例为余额 19.75、扣除 2、预计剩余 17.75。入场后模拟余额变化，另有变价拒播场景。iPhone、iPad 模拟器 testInterruptedGrant 检查报价、断线和账单。Mac --mac-stream 检查余额不足、正常开播、续播和片尾。Windows --steps、--stream --decode 在 Mac 运行，覆盖余额不足、缺少余额、变价、取消和续期。Android API 37 模拟器运行 --lost-grant --usage 及 --stream-check --review-next。真实交易、移动真机和 Windows WPF 实机待验。

本地增量构建沿用 .local-data/apple/{build,mac,device}、apps/android/app/build 和 .local-data/windows/v37。保留 apple/ios39*、apple/{balance39.png,mac-stream39.log}、android/{balance37*,next37*}、windows/*37*.log。交付目录保留 WWP-Mac-0.39.zip、WWP-Android-0.37-debug.apk、WWP-Windows-x64-0.37.zip 及 SHA256SUMS。Mac 本地签名未公证，iOS Release 未签名，Windows 自包含包未签名。上一版保留回退，旧日志和中间构建可后续归档。

## Android 与 Windows 0.36 · 会员扣费记录

Android 在片库会员名下方及付费开播失败页提供入口。Windows 在在线片库顶部提供“扣费记录”，播放器退出后仍可使用。按需查询最近 50 笔，核对会员 ID 后显示余额、标题、类型、金额、本地时间和线路。查询失败时清空旧数据显示错误，空列表不能证明未扣费。

在仓库根目录为每轮测试启动 `node apps/apple/test-online.mjs --lost-grant --usage`。Android API 37 只读模拟器运行 `python3 -B apps/native-tests/android_stream.py --lost-grant --usage --capture`。Windows 客户端逻辑在 Apple Silicon Mac 上执行 `dotnet run --project apps/native-tests/CatalogChecks.csproj -- --lost-grant --usage`。向对应服务发 SIGTERM 验证退出码。每端验证正常记录、拒绝其他会员、空列表和重新查询。每轮四次查询，一次开播、一次释放，零媒体请求及残留会话。未接入生产服务。Windows WPF、移动真机待验。

本机保留 apps/android/app/build、.local-data/android/usage36*、.local-data/windows/{v36,usage36-server.log,publish-v36.log}。交付目录 WWP-Android-0.36-debug.apk 已验签、安装及冷启动。WWP-Windows-x64-0.36.zip 为未签名自包含包，已逐文件比对。两包均验证 SHA256SUMS。0.35 留作回退，旧日志与诊断截图可后续归档。

## Apple 0.38 · 会员扣费记录

在线影视库点会员名称，或在付费播放失败时点“查看扣费记录”。按需读取当前会话的 GET /api/member/credit-usage?limit=50，核对会员标识后显示余额、片名、时间、线路、播放或缓存类型和金额。查询结果只用于当前弹窗。空列表和查询失败都不能判定未扣费。

沿用下述 testInterruptedGrant。iPhone 18 Pro 和 iPad mini A17 Pro 模拟器验证两个入口和两次刷新，各四次查询，包括异账号响应拒绝、隐藏旧余额、空记录和重新打开。Mac 的 --mac-interrupted 及追加 --resume 检查三次服务查询和异常页返回，未点击 Mac 记录弹窗。全部使用回环样例，无真实交易。真实站点、移动真机和 Intel Mac 待验。

本机保留 .local-data/apple/ios38-*、ios38b-*、mac-interrupted38*、usage-demo.png、build、mac、device。交付目录 WWP-Mac-0.38.zip 已验本地签名、双架构、压缩包和 SHA256SUMS，未公证。iOS 未签名 Release 通过。保留 0.37 回退，早期测试失败日志和截图可后续归档。

## Apple 0.37 · 2026-12-15

在线播放失败时，信息下方提供“返回详情”。iPhone 18 Pro 和 iPad mini (A17 Pro) 模拟器测试付费开播响应中断，确认扣费提示可见、返回后仍需确认、无续播开关。回环服务记录每轮一次开播、一次释放、零媒体请求、零残留席位和会话。未接入真实支付。

在 apps/apple 执行 `node --import tsx test-online.mjs -destination 'platform=iOS Simulator,name=iPhone 18 Pro' -only-testing:WWPUITests/OnlineTests/testInterruptedGrant`，替换设备名复测平板。Mac --mac-stream 正常续播和自动关闭通过，Mac 异常返回路径也已在独立窗口通过下述模拟点击测试。iOS 未签名 Release 和 Mac 通用版通过构建。

本机保留 .local-data/apple/ios37-*、mac-stream37.log、build、mac、device 和 .local-data/delivery/WWP-Mac-0.37.zip。Mac 本地签名、压缩包及 SHA256SUMS 已验证，未公证。保留 0.36 供回退，早期诊断截图及测试构建可后续归档。

### Mac 开播断线与进度保护

按下文方式编译 MacStreamChecks，在 apps/apple 下分别运行 `node test-online.mjs --mac-interrupted` 和 `node test-online.mjs --mac-interrupted --resume`。测试只读取进程内的 SwiftUI 弹窗图像，按薄荷色按钮定位并发送鼠标按下、松开事件。若配色或布局调整需同步检查定位方式。首次观看和已有 12 秒进度两种场景均验证弹窗关闭一次、未标记完成、内存进度未改、磁盘进度字节不变。每轮开播与释放各一次，无媒体请求、后续剧集入场或残留会话。使用本地服务及隔离的偏好域，未发生真实扣费。

验证记录保留在 .local-data/apple/mac-interrupted37*.log。调试窗口截图 interrupt-probe.png 可后续归档。

## Apple 0.36、Android 和 Windows 0.35 · 2026-12-15

收费开播请求发出后，若返回数据中断，提示先核对扣费记录。该提示不判定服务端是否扣费。回环测试只模拟发出响应头及部分 JSON 后断线，不包含真实交易，也不证明所有网络状况下服务端都能去重。

每端单独启动 `node apps/apple/test-online.mjs --lost-grant`，监听 127.0.0.1:18567。每轮结束向对应服务发送 SIGTERM 并核对退出码。实测每端一次开播请求、释放一次、零媒体范围请求，最终会话和席位归零。

- Apple Silicon Mac 编译下文 MacStreamChecks，在仓库根运行 `WWP_FIXTURE_PORT=18567 .local-data/apple/MacStreamChecks --lost-grant`。测共享请求错误映射，测试程序显式释放席位。正常播放使用 --mac-stream 复测 SwiftUI 窗口。iOS 未签名 Release 构建通过，未验证移动端断线界面。
- Android API 37 模拟器使用 fixture 包，运行 `python3 -B apps/native-tests/android_stream.py --lost-grant --capture`，核对提示及返回详情后无旧扣费按钮。
- Windows 使用 `dotnet run --project apps/native-tests/CatalogChecks.csproj -- --lost-grant` 测客户端和席位释放，Mac 上交叉构建 win-x64，未验证 WPF 实机界面。

保留 .local-data/{apple,android,windows}/lost-grant.log、apple/mac-stream36.log、android/lost35*、windows/v35 及本机增量构建。交付目录保留 WWP-Mac-0.36.zip、WWP-Windows-x64-0.35.zip、WWP-Android-0.35-debug.apk 和 SHA256SUMS。保留上一版供回退，早期测试日志及中间构建可后续归档。

## Android 0.34 · 2026-12-15

剧集自然播放结束后，详情页提供“查看下一集费用”。点击后切换剧集并查询费用，需另行确认播放。手动退出不显示此入口，切回上一集或更换线路时清除报价。

API 37 只读模拟器安装 fixture，运行 `node apps/apple/test-online.mjs --stream-check --review-next` 和 `python3 -B apps/native-tests/android_stream.py --review-next --capture`。退出服务用 SIGTERM 检查统计。回环测试覆盖排队取消、变价拒播、快进、中断续播、片尾清除和下一集报价。两次开播，下一集预览一次、入场零次，最终无会话和席位。独立 debug APK 已验签、安装、冷启动并校验 SHA256SUMS，真机与生产服务待验。

本机保留 apps/android/app/build、.local-data/android/next34* 日志和截图及 .local-data/delivery/WWP-Android-0.34-debug.apk。0.33 保留回退，旧诊断截图与构建日志可后续归档。

## Windows 0.34 · 2026-12-15

解压 .local-data/delivery/WWP-Windows-x64-0.34.zip 后打开 WWP/WWP.exe。剧集自然播完且后面还有一集时可点“查看下一集费用”。切换到下一集后重新报价，仍需确认播放。手动退出、最后一集、电影多版本及播放失败不提供此入口。

Apple Silicon Mac 上以 .NET 10 交叉发布 win-x64 自包含版本，警告视为错误。CatalogChecks 的 --episodes、--steps 和 --stream --decode 通过。后两项分别使用 apps/apple/test-online.mjs --steps-check 和 --stream-check 回环服务。下一集报价一次、入场零次。另测两次开播、四次席位释放、续期、变价、取消和 11.5 秒及 12 秒解码，退出后会话和席位归零。Windows WPF 实机验收待做，重点检查自然结束按钮、切换线路后失效及关闭窗口后续播。

保留 .local-data/windows/v34/WWP、publish-v34.log、steps34-*.log、stream34-*.log 以及交付目录 SHA256SUMS。未签名 ZIP 已逐文件核对 549 项。0.33 保留回退，旧版构建和测试日志可后续归档。

## iOS 0.35 与 Mac 0.35 播放修订 · 2026-12-15

iPhone 和 iPad 在线播放器增加十秒快退。Apple 在线播放器自然结束时以总时长清除续播，阻止退出阶段再次保存。中途退出仍保留位置。iPhone 18 Pro、iPad mini A17 Pro 模拟器首次回归均出现片尾残留续播，修正后在 apps/apple 执行
`node --import tsx test-online.mjs -destination 'platform=iOS Simulator,name=iPhone 18 Pro' -only-testing:WWPUITests/OnlineTests/testCatalog`
及替换设备名后的 iPad 测试均通过。每轮回环测试三次开播，下一集仅预览，最终席位和会话归零。

本机保留 .local-data/apple/{build,device,mac}、ios35-*.log 与 .local-data/delivery/WWP-Mac-0.35-playback.zip（本地签名，未公证），原 0.35 ZIP 保留回退。早期失败日志及测试结果可后续归档。iOS 未签名 Release 和 Mac 通用构建通过，Mac 片尾行为已在下述回环测试中验收，移动真机与生产服务仍待验。

### Mac 在线片尾回归

在 Apple Silicon Mac 的独立 AppKit 窗口中使用正式 SwiftUI 播放弹窗、AVPlayer、临时偏好域及回环服务。首次中途关闭后检查持久化进度，第二次从该位置播放至自然结束，验证弹窗退出、已完成的剧集标识和进度清除。服务端要求两次开播、两次释放、至少一次续期、无下一集入场、无残留会话或席位。此场景第二次入场维持原价，其他测试仍保留变价拒播场景。

从仓库根目录复测，保留 .local-data/apple/MacStreamChecks、mac-stream35.log 和 mac-stream35-regression.log 供本机回归。

```sh
cd apps/apple
xcrun swiftc -DWWP_LOCAL_TESTS -parse-as-library WWP/{Library,MacFiles,MacPlayback,MacQueue,MacSubtitles,SubtitleTrack,MemberShelf,OnlineLibrary,PlaybackAPI,ProgressSync,Player,Service,Streaming}.swift MacStreamChecks.swift -o ../../.local-data/apple/MacStreamChecks
node test-online.mjs --mac-stream
```

## Mac 0.35 · 2026-12-15

暂停时按英文逗号退一帧，句号进一帧。逐帧能力由 AVPlayerItem 决定，方向不可用时显示提示。Apple Silicon Mac 上从 apps/apple 运行 MacTrackChecks，使用 20 fps 双语样片，验证窗口、系统全屏、AVKit 全屏及返回后的时间差与暂停状态，字幕音轨切换和监听清理也通过。Intel 和在线片源待验。

本机保留 .local-data/apple/mac、mac-v35-*.log 和 .local-data/delivery/WWP-Mac-0.35.zip。通用构建通过本地签名、ZIP 和 SHA256SUMS 检查，未公证。保留 0.34 回退，旧构建日志可后续归档。

## Android 0.33 · 2026-12-15

双击画面左、右各 40% 区域可退、进 10 秒，中间区域切换控件。Android API 37 模拟器运行 `apps/native-tests/android_gestures.py` 通过暂停、回退到开头、中间双击、单击、锁定和横屏播放测试。真机待验。

本机保留 `apps/android/app/build` 增量构建、`.local-data/android/gesture33*` 验证记录及 `.local-data/delivery/WWP-Android-0.33-debug.apk`。已验证签名、SHA256SUMS、安装及冷启动。保留 0.32 供回退，旧诊断记录可后续归档。

## 2026-12-15 · Windows 0.33 字幕快捷键

解压 .local-data/delivery/WWP-Windows-x64-0.33.zip 后启动 WWP/WWP.exe。用 WWP-Subtitle-Demo.mp4 播放到 12 秒暂停，按 S 依次切换片内轨道、已载入的外挂和关闭。首次按需查找 MP4 文本轨，查找期间重复按键不重复请求。若当前正显示外挂，先关闭再循环。可从字幕菜单直接切回已加载的外挂。Z 提前、X 延后，每次 0.5 秒，适用于片内文本和外挂。切换轨道重置偏移，字幕菜单也可恢复原时间。F1 查看说明，F 或 F11 切换全屏。

在 Apple Silicon Mac 用 .NET 10 交叉构建 win-x64 自包含包。CatalogChecks 使用本地及回环授权样片验证循环、关闭、偏移、两次不同播放地址间的英语恢复及 11.5 秒和 12 秒解码帧。两次开播，席位和会话均归零。书签、队列、片库、剧集和外挂检查通过。WPF 按键分发、全屏界面及快速换片期间的异步取消仍待 Windows 实机验收。未在生产站点测试。

本机保留 .local-data/windows/v33/WWP、*v33.log、keys33-{test,server}.log 和交付目录的 SHA256SUMS。未签名 ZIP 与发布目录逐文件核对通过。保留 0.32 及 12 月 14 日体验目录供回退，历史构建与诊断日志可后续归档。

## 2026-12-14 阶段体验 · Mac 0.34

本机打开 .local-data/delivery/WWP-2026-12-14/先看这里.txt。该目录有本地签名的 Mac 通用应用、静音双语样片、外挂双语示例、移动端截图、Android 0.32 调试 APK 和 Windows 0.32 x64 自包含包。未覆盖 ~/Applications/WWP.app。Mac 共用本机片库，先退出旧版。本机 .local-data/delivery 保留 WWP-Mac-0.34.zip、SHA256SUMS 和上一版 0.33。应用签名、架构、压缩包及交付文件校验通过。未公证或发布。

- A 循环音轨，S 切换完整字幕、已载入的外挂与关闭，只有强制轨时允许切换强制轨。Z、X 让外挂提前或延后 0.5 秒。所有操作只作用于当前播放器，字幕选择沿用菜单的本地或会员偏好记录。长按、组合键与切换影片期间的过期选轨回调均有防护。
- Apple Silicon Mac 独立窗口和 AVKit 自带全屏窗口实测暂停选轨、外挂偏移、回到窗口、过期回调和监听清理。按下文 MacChecks 编译方式将入口及输出名换为 MacTrackChecks.swift 和 MacTrackChecks，传入双语 MP4 路径，追加 --avkit 切换到 AVKit 全屏测试。测试使用独立 AppKit 窗口，不向已安装的应用发键盘事件。
- 当前工作区为 .local-data/apple/{mac,device}，验证见 mac-v34-{window,avkit,final,final-checks}.log 和 ios-mac34-compat.log。MacChecks 通过双语选轨恢复、队列、进度及回环授权播放与退出，iOS 0.34 未签名 Release 构建通过。Intel Mac、真实会员站点、移动真机和 Windows 桌面仍待验证。旧版中间构建、诊断截图和窗口探测工具可后续归档，本次未清理。

## iPhone 与 iPad 0.34 · 本地影片的片内字幕记忆

从「文件」添加 WWP-Subtitle-Demo.mp4，播放时点 WWP 字幕气泡选英语。回片库后重新启动 App，选择继续观看。再点「关闭片内字幕」，退出播放后重新打开。每个导入条目单独记录选择，移除影片会同时删除偏好，保留原文件。

- 在 LocalMovies/movies.json 的影片条目增加可选字段 subtitleChoice，旧记录无需迁移。重复导入同一位置和刷新失效文件书签时保留原选择。使用与在线播放相同的语言、强制属性和同组序号匹配逻辑。第一次定位前连接字幕输出，换片时解除旧播放器监听。只记住 WWP 菜单中的片内选轨和关闭，手选外挂字幕、偏移和系统菜单操作不写入此记录。不上传本地影片信息。
- 在专用 iPhone 和 iPad 模拟器「文件」的本机根目录保留 WWP-Subtitle-Demo.mp4 和原来的 WWPMovieProbe23.mp4。设置 TEST_RUNNER_WWP_MOVIE_PICKER=1，在 WWP scheme 执行 WWPUITests/LibraryTests/testLocalSubtitleMemory。测试使用独立 TestMovies 片库，核对重启续播的实际英文对白、关闭后重开、移除后再次导入以及手动重选。
- 实测日志保留在本机 .local-data/apple。首轮 ios-v34-memory.log 中 iPhone 菜单仍在展开，调整为等待菜单关闭并在选项仍可点时重试。ios-v34-paired.log 中两台模拟器的本地字幕恢复和关闭截图见 ios34-paired，后续重选对白断言失败。为避免 24 秒短片在多轮操作时走到片尾，测试在重选前回退十秒。最终两台设备的 testLocalSubtitleMemory 完整通过，包括重新选择、移除和重新导入，见 ios-v34-seek.log 和 ios34-verified。两台设备在线播放通过，合计开播及释放各 6 次，剩余会话、席位均为 0。mac-ios34-compat.log 和 mac-ios34-compat-checks.log 记录了 Mac 通用构建、回环在线播放、本地队列及字幕回归。iOS 0.34 未签名 Release 构建见 ios-v34-release.log。构建工作区仍为 .local-data/apple/{device,build,mac}，保留 Mac 0.33 交付包和之前的字幕样片供恢复。早期截图与诊断包可后续归档。未验证 iOS 真机、第三方文件提供商或实际会员站点。

## 网页软字幕兼容性试验与后续建议

仅限本机样片验证。尚未更改网页播放器、生产接口、制片规则或已有资产。当前 main 的 apps/web/src/cinema/components/Player.tsx 使用 Artplayer，并按条件走浏览器原生 HLS 或 hls.js。尚未提供 WWP 的独立字幕选择入口。

用 `node apps/native-tests/web-captions.mjs .local-data/delivery/WWP-Subtitle-Demo.mp4` 复测。需 Node.js 22 以上、FFmpeg、Chrome 和网页版的 artplayer 依赖，第三个参数可指定 artplayer.js 路径，CHROME_BIN 可指定浏览器。测试只在回环地址提供测试资源，使用临时浏览器配置。macOS Chrome 159.0.8154.58 与 Artplayer 5.4.0 对该 24 秒 H.264 MP4 只列出一个空 metadata 轨，未暴露两条 mov_text 字幕。分别导出 WebVTT 后，在 12 秒和 18 秒检查了字幕层中的中英文以及关闭后的隐藏状态。日志与样片的两份 VTT 留在 .local-data/apple/web-captions34.log 和 WWP-Subtitle-Demo.{zh,en}.vtt。尚未验证生产鉴权、跨域、HLS、其他浏览器、全屏或画中画。

建议把“画面里已经有什么字”和“用户能选择哪些字幕轨”分开记录。一部片可以只有烧录字幕、只有可选字幕、二者兼有或无字幕。优先保留干净画面和校对后的原始字幕，按同一时间轴为原生端封装文本轨，为网页提供独立 WebVTT。不同剪辑和帧率要重新核对同步。网页字幕沿用视频的播放授权。普通对白用软字幕试点，先核对简中默认开启、切换、关闭、跳转、续播及字幕请求失败提示。复杂特效、画面内标注及播放端无法可靠显示的内容按需保留烧录版。片源自带硬字幕单独标注，避免默认重复叠字。存量成片不批量重做。

## Android 和 Windows 0.32 · 记住本地和在线影片的片内字幕

添加 WWP-Subtitle-Demo.mp4，选择英语，退出后重新播放。Windows 第一次需点「字幕」里的「查找片内字幕…」。之后关闭字幕再打开同一部影片，检查画面没有残留。在线按站点、会员和剧集区分，换播放线路沿用相同记录。记录只保存在本机，不上传字幕文件，不保存手选外挂的路径或偏移。移除本地影片时清除对应选择，保留视频原件。

- Android 以本地文档 URI 或现有的在线进度哈希关联选择。Media3 发现轨道时按语言、强制标志、角色、标签及同组序号和数量匹配。关闭或成功加载外挂时清除片内选择，默认关闭。若同一组内的轨道换序，可能需要手动重选。Android API 37 只读手机模拟器使用独立 fixture 包，运行 `TEST_RUNNER_WWP_EMBEDDED_CHECK=1 TEST_RUNNER_WWP_CAPTION_MEMORY=1 node --import tsx apps/apple/test-online.mjs --stream-check` 和 `python3 -B apps/native-tests/android_stream.py --embedded --memory --capture`。实测中文切换英语、续播显示英语、关闭后重开无字幕、完播，3 次开播，5 次释放，包含取消排队及报价变化，剩余会话和席位均为 0。将样片放入模拟器 Download 后另跑 `python3 -B apps/native-tests/android_caption_memory.py --capture`，通过系统文件选择器导入、重启进程后恢复英语、移除后重新导入字幕关闭。截图和日志保留在 .local-data/android/memory*32*。交付 APK 单独验证 v2 签名、版本、安装和冷启动。专用模拟器、ADB 和回环服务已退出。
- Windows 本地选择写入片库，重新定位文件时迁移，在线选择用会员进度文件旁的 .subtitle 文件。只有记住片内轨时自动扫描索引；关闭后不自动显示同名外挂。手动载入外挂或换片会取消未完成的恢复。匹配依据为语言和同组序号、数量，当前支持普通非分片 MP4 的 tx3g 文本轨。在 Apple Silicon Mac 运行 .NET 10 的 CatalogChecks，传 `--embedded .local-data/delivery/WWP-Subtitle-Demo.mp4` 验证偏好读写、账号和站点隔离、损坏记录及字幕边界。另以 TEST_RUNNER_WWP_EMBEDDED_CHECK=1 单独启动回环服务，追加 `--stream --decode`，两次不同的授权播放地址间恢复 12 秒英语对白并记住关闭，11.5 秒和 12 秒解码帧一致，释放后无残留。书签、迁移、队列、搜索、剧集与外挂回归通过。日志和中间构建在 .local-data/windows/{memory*32*,*v32.log,v32/WWP}。
- 本机 .local-data/delivery/WWP-Android-0.32-debug.apk 和 WWP-Windows-x64-0.32.zip 通过 SHA256SUMS 校验。Windows 压缩包内 549 个文件与发布目录逐字节一致。保留两端 0.31 包及样片用于回退和验证，历史构建和中间截图可后续归档。Android 为调试包，Windows 为未签名自包含 x64 包。未实测 Android 真机、Windows 桌面界面和生产会员站点。

## Mac、iPhone、iPad 0.33 · 在线影片的字幕选择

使用有稳定会员 ID 的账号，在 WWP 字幕菜单中选片内语言或关闭。下次打开同一版本或同一集时恢复，包括更换播放线路。每台设备独立保存，按站点和会员区分，最近 100 个有明确选择的版本使用哈希标识。关闭与完整字幕、仅强制字幕分开处理。同语言同类型的多条字幕按组内序号选择，数量改变时沿用播放器默认选择。同组顺序改变时可能需要重选。外挂文件、系统菜单操作和匿名播放不写入这份偏好。未更改服务端、扣费流程或网页。

- 用 MacChecks 配合上一节的双语回环服务参数验证站点、会员、剧集隔离、失效会话拦截、线路切换、关闭和本地字幕回归。用 `node --import tsx apps/apple/test-online.mjs -destination 'platform=iOS Simulator,name=iPhone 18 Pro' -destination 'platform=iOS Simulator,name=iPad Pro 11-inch (M5)' -only-testing:WWPUITests/OnlineTests/testEmbeddedPlayback` 验证两台模拟器。该专用场景每台需要三次开播，模拟服务维持同一报价，原有费用变更场景仍单独运行。
- 首次验证发现恢复过早，进入播放界面后英语完整字幕被系统切成仅强制字幕。第二轮在定位后恢复，菜单正确但没有收到长对白。改为开始定位前接入字幕输出，等待播放器准备好再选轨并定位。恢复时检查当前播放项、账号和最新选择，准备超时则沿用默认选轨。失败现场保留在本机 .local-data/apple/ios33-first、ios33-second、ios-v33-memory.log 和 ios-v33-ready.log。历史诊断截图和中间构建可后续归档。

- Apple Silicon Mac 的 MacChecks 和通用 Release 构建通过，见 .local-data/apple/mac-v33-sink{,-checks}.log。iPhone 18 Pro 与 iPad Pro 11 英寸 M5 模拟器均在续播 12 秒时显示英文对白，关闭后再次进入 21 秒位置无字幕，实查截图见 ios33-verified。回环服务开播 6 次，释放 6 次，剩余会话和席位为 0，见 ios-v33-sink.log。iOS 真机目标仅通过未签名 Release 构建，见 ios-v33-release.log。未在真实会员站点、Intel Mac 或移动真机验收，也未实测 Mac 窗口菜单重开。
- 当前构建使用本机 .local-data/apple/{mac,device,build}，交付为 .local-data/delivery/WWP-Mac-0.33.app 及同名 ZIP。本地签名、双架构、压缩包完整性和 SHA256SUMS 核验通过，未公证。保留 0.32 交付包供回退，未替换 ~/Applications/WWP.app。

## Mac 0.32 · 记住每部本地影片的字幕选择

打开 .local-data/delivery/WWP-Mac-0.32.app，添加 WWP-Subtitle-Demo.mp4。通过 WWP 的字幕气泡选英语，关闭播放器，重新播放同一部影片。再选「关闭片内字幕」并重新打开，确认不再显示。可在临时片库给样片配一个同名 SRT，检查切换到片内字幕后重开不会被外挂抢占。点「显示外挂字幕」可恢复同名外挂。

- 按本地影片 ID 保存 AVFoundation 的选轨信息或关闭标记，恢复前核对语言和强制字幕属性。找不到原轨时回到默认选择。选择新外挂后清除原选轨记录。重新定位文件会迁移记录，从片库移除会清除记录。仅记录 WWP 菜单中的明确选择。手选其他路径的外挂文件及字幕偏移不会跨次恢复。在线影片和系统原生菜单选择不写入此记录。
- 在 apps/apple 目录按下文命令编译 MacChecks，运行 `TEST_RUNNER_WWP_EMBEDDED_CHECK=1 TEST_RUNNER_WWP_AUDIO_CHECK=1 node test-online.mjs --mac`。测试程序通过标准输入获得动态封装的双语样片，在临时片库连续创建四个播放器，验证同名外挂、英语、关闭、重新启用外挂及迁移、删除。无须预先下载样片。
- 在线测试原先跳到 11.5 秒后以超过 11 秒判定已开播，出现切换音轨后续播超时。改为实际前进 0.1 秒后再暂停，切换后重新播放并验证时间再次前进。两次完整回归均通过，剩余会话为 0。未覆盖刚发起播放便立即暂停的情况。iOS 共用菜单通过未签名 Release 编译。
- 当前本地构建和日志位于 .local-data/apple/mac、mac-v32.log、mac-v32-checks.log、mac-v32-repeat.log 和 ios-mac32-compat.log。交付目录保留 WWP-Mac-0.32.app、同名 ZIP、SHA256SUMS 和上一版 0.31-final。通用二进制含 arm64 和 x86_64，本地签名，未公证。保留用户安装版。历史诊断日志和中间构建可后续归档。本轮在 Apple Silicon Mac 测试，未实测 Intel Mac、线上会员站点、其他平台及完整窗口交互。

## Windows 0.31 · MP4 片内软字幕

解压 .local-data/delivery/WWP-Windows-x64-0.31.zip，打开 WWP/WWP.exe，添加同目录交付的 WWP-Subtitle-Demo.mp4。播放后在字幕菜单点「查找片内字幕…」，选择中文或英语。验收时暂停切换语言、关闭、改用外挂、拖动进度和切换影片，检查旧字幕是否清除。

- WPF 按需解析普通非分片 MP4 的 tx3g 文本轨。本地文件直接读取，在线播放通过现有授权回环服务按范围读取索引和对白。仅缓存少量对白，换轨或关闭时取消读取。应用无需安装 FFmpeg。未覆盖 MKV、图形字幕或复杂排版。
- 在 macOS 用 .NET 10 运行 CatalogChecks 的 `--embedded .local-data/delivery/WWP-Subtitle-Demo.mp4`。测试通过 FFmpeg 临时生成文件尾索引的三句样片，验证间隔、相邻对白和反向跳转，另测双语、损坏索引、无字幕和取消。以 TEST_RUNNER_WWP_EMBEDDED_CHECK=1 启动 `node --import tsx apps/apple/test-online.mjs --stream-check` 并在上述参数追加 `--stream --decode`，两次播放中文字幕和英文字幕均匹配，11.5 秒及 12 秒解码帧一致，会话和席位归零。外挂字幕、书签、队列、影片库、剧集回归通过。
- 本机保留 .local-data/windows/v31/WWP 和 .local-data/windows/{embedded-local31,embedded31-test,embedded31-server,checks-v31,publish-v31}.log。win-x64 自包含包未签名，549 个文件逐字节核对，SHA256SUMS 已验证。保留 0.30 交付包供回退，历史构建与诊断日志可后续归档。Windows 实机界面、真实会员站点待验收。

## MP4 片内软字幕 · Mac 与 Android 0.31，iPhone 与 iPad 0.32

Mac 打开 .local-data/delivery/WWP-Mac-0.31-final.app，在「我的影片」点「添加影片」，选择同目录的 WWP-Subtitle-Demo.mp4。播放时点字幕气泡，选择中文、英语或「关闭片内字幕」。样片长 24 秒，使用项目风景画面和静音音轨。两条 mov_text 字幕在视频文件内，ffprobe 核对为 zho 和 eng。显示语言来自实际片源轨道，与详情页的语言标注分开。没有单独下载字幕，也未调整影视库制作流程。

- Apple 端按 AVFoundation 提供的可播放字幕分组，完整字幕排在强制字幕前。片内和外挂互斥，时间偏移只用于外挂。首次测试发现 AVKit 可能在取消选择后自动恢复偏好语言，已在当前播放项抑制字幕渲染，重新选轨时移除抑制，保留音轨自动选择。Mac 独立窗口验证中文、英文、切换到外挂 SRT、切回英语、关闭，画面见 .local-data/apple/embedded31/frame-{0,1,side,off}.png。MacChecks 通过回环授权播放、暂停时切换、重复关闭、重新启用、音轨、跳转和释放检查，日志 mac-v31-verified-checks.log。
- 用 TEST_RUNNER_WWP_EMBEDDED_CHECK=1 启动 apps/apple/test-online.mjs 时，apps/native-tests/audio-fixture.mjs 用 FFmpeg 在临时目录内封两条测试字幕，保留原始样片。Apple 在线回归同时设置 TEST_RUNNER_WWP_AUDIO_CHECK=1。Mac 运行 --mac，iOS 模拟器使用 TEST_RUNNER_WWP_SYNC_CHECK=1 和 -only-testing:WWPUITests/OnlineTests/testCatalog -only-testing:WWPUITests/LibraryTests/testSubtitles。
- iPhone 18 Pro 和 iPad Pro 11 英寸模拟器的专门测试命令为 `node --import tsx apps/apple/test-online.mjs -destination 'platform=iOS Simulator,name=iPhone 18 Pro' -only-testing:WWPUITests/OnlineTests/testEmbeddedPlayback`，可替换为对应设备。初测菜单选中了语言但画面没有文字。改用 AVPlayerItemLegibleOutput 将对白交给字幕层，防止同一播放项重复挂载。切换时按当前位置重新读取长字幕，解决画面仍是上一种语言的问题。测试明确核对中英文实际对白和关闭后文字消失，2 次播放、2 次释放，剩余会话和席位为 0。截图见 embedded31/verified，日志见 ios-v32-onlyc.log。完整 testCatalog 在两台模拟器均通过，6 次开播，10 次释放，进度均为 1 → 1 → 0。该轮另有外挂字幕测试失败，见 ios-v32-final-embedded.log。复查时发现部分菜单点击后仍未关闭，改为等待菜单开关，在选项仍可点时重试，并以半速播放短样片。最终用 testEmbeddedPlayback 搭配 -only-testing:WWPUITests/LibraryTests/testSubtitles 联跑，两台设备共 4 项均通过，见 ios-v32-paired.log。iOS 真机目标仅做未签名 Release 编译。
- Android 0.31 在字幕菜单列出 Media3 支持的文本字幕轨，沿用外挂字幕的显示区域。测试用 TEST_RUNNER_WWP_EMBEDDED_CHECK=1 node --import tsx apps/apple/test-online.mjs --stream-check 和 python3 -B apps/native-tests/android_stream.py --embedded --capture。API 37 手机模拟器在 12 秒暂停，切换中文与英语并核对实际对白，关闭后无残留，续播和完播通过。回环服务开播 2 次、释放 4 次，无残留席位和会话。另用 android_captions.py 实测外挂 SRT、时间偏移、系统选择器取消和导入 WebVTT。测试 APK 与交付 APK 分离。调试包验签、冷启动和版本核对通过，已退出只读模拟器和专用 adb。
- 当前构建与验证数据保留在本机 .local-data/apple/{mac,device,build,embedded31}、.local-data/android/embedded*31* 和 apps/android/app/build。Mac 0.31 的通用应用和压缩包为本地签名，未公证，未替换用户安装版。Android 交付为 WWP-Android-0.31-debug.apk。压缩包、APK 和样片已核对 SHA256SUMS。保留上一版 0.30 交付物及 iOS 0.31 验证记录。历史测试结果包、诊断截图及临时封装样片可后续归档。Windows 0.30 仍用外挂字幕。尚未验证真实会员站点、移动真机、Intel Mac、Windows 实机、图形字幕或全部容器格式。

## 搜索站点续播 · Mac、Android、Windows 0.30 与 iPhone、iPad 0.31

打开「站点续播」，输入片名、集名、时间、线路或原始序号。空格分隔的条件须同时满足，例如「极夜 国际 #3」。序号精确匹配，筛选保留原列表顺序和编号。搜索仅使用已读取的显示内容，不上传搜索词。刷新后按新列表重新编号，采用前仍核对片源与进度。

- 沿用下节的本机测试服务与 testSiteResume。iPhone 和 iPad 模拟器验证无结果、清空、组合筛选和选中原第三项，合计读取 14 次。Mac 独立窗口用中文组合搜索，实测进度变化后刷新、搜索并采用第二集、重新报价和切换账号，读取 5 次。iOS 真机目标仅完成未签名 Release 编译。记录在 .local-data/apple/{mac/Search30,search31,mac-v30.log,ios-v31*.log}。
- Android API 37 专用手机模拟器用 android_resume.py --capture 和 android_specs.py 分别接入 --resume-check 和 --specs-check，验证筛选、版本选择及报价。首次 adb 断连后复测通过。Windows 在 Mac 上用 .NET 10 运行 CatalogChecks --resume，另测 --captions 等回归。Android 和 Windows 各读取 7 次。所有续播测试均无上传、自动开播或残留会话。Windows 窗口、移动真机和实际站点待验。
- 本地工作集沿用 Apple 构建目录、apps/android/app/build、.local-data/android/{search*30*,picker30*,resume-*30*.png}、.local-data/windows/{v30/WWP,*30*.log}。交付在 .local-data/delivery/。WWP-Mac-0.30.app 为本地签名的双架构包，未经公证，已核对同名 ZIP，未替换安装版。WWP-Android-0.30-debug.apk 验签、安装及冷启动通过。WWP-Windows-x64-0.30.zip 未签名，549 个文件逐一比对通过。三份分发文件均已校验 SHA256SUMS。保留 0.29 交付及 iOS 0.30 验证记录，旧展开目录和历史诊断可后续归档。

## 站点续播 · Mac 0.29 与 iPhone、iPad 0.30

在线影视库的「站点续播」可单独读取当前站点和账号的未看完记录，无需开启自动同步。选择一集，比较站点与本机位置和线路，再点「采用并查看详情」。客户端核对片源和最新进度，遇到片源失效、重复标识或本机及站点记录变化时提示刷新。只更新所选记录和对应的同步基准，本机列表继续保留最近 50 条。播放前重新报价，等待用户确认。

- Mac 使用独立测试窗口，iPhone 18 Pro 与 iPad Pro 11 英寸使用模拟器。均接入本机测试服务，验证第一集从 4 秒变为 8 秒后拒绝旧进度、失效片源、第二集 13 秒与国际线路、7 积分报价、退出与另一账号空列表。Mac 读取 6 次，两台模拟器共读取 14 次，每台仅请求一次新报价，未上传、未开播、无残留会话。单机复测可从仓库根目录运行 `node --import tsx apps/apple/test-online.mjs -destination 'platform=iOS Simulator,name=iPhone 18 Pro' -only-testing:WWPUITests/OnlineTests/testSiteResume`。
- 两台模拟器另跑 testCatalog 全流程，均通过。自动同步记录数均为 1 → 1 → 0，共开播 6 次，释放 10 次，取消 2 次，剩余席位和会话均为 0。日志见 .local-data/apple/ios-v30-catalog.log。
- MacChecks 覆盖 AVPlayer 播放、跳转、票据释放、收藏和进度隔离。Swift 与 Windows 逻辑客户端在 Mac 上验证进度互通、本机并发修改、保留其他集待上传修改和待删除记录、冲突及重试。读取 51 次、写入 19 次，剩余会话 0。验证程序和日志位于 .local-data/sync/{ProgressChecks30,cross30b.log}。
- 当前工作集在 .local-data/apple/{mac,build,device}。截图和验证记录见 mac/Resume29、resume30、mac-v29*.log、ios-v30*.log。交付目录 .local-data/delivery/ 下的 WWP-Mac-0.29.app 和同名 ZIP 支持 arm64 与 x86_64，已验证本地签名、压缩包完整性、主程序字节及 SHA256SUMS。未经公证，未替换已安装版本。iOS 真机目标仅完成未签名 Release 构建。保留 Mac 0.28 交付物和 iOS 0.29 验证记录供回退和对照，历史构建和诊断文件可后续归档。Android 和 Windows 仍为 0.29。移动真机、Windows 实机和真实会员服务待验。

## 站点续播 · Android 和 Windows 0.29

可播放会员登录后，点在线影视库的「站点续播」读取本站当前账号最近 50 条未看完记录。列表按站点顺序显示作品名、集名、时间、时长、线路与进度条。选择后先比较本机位置，确认采用时按作品和片源标识核对详情，再读取最新站点记录。片源已下架、标识不唯一或进度发生变化时保留本机记录并提示重新选择。采用只更新本机该片源及同步基准，自动同步开关保持原样。返回详情后检查线路和费用，确认后才播放。Windows 新增已看时长和进度条。

- 复测用独立的 `node --import tsx apps/apple/test-online.mjs --resume-check` 服务，使用临时存储和真实的 member/progress 处理逻辑。每轮仅运行一个客户端，退出后用 SIGTERM 关闭服务并核对统计。Android API 37 专用手机模拟器运行 `python3 -B apps/native-tests/android_resume.py --capture`。Windows 用 .NET 10 在 Mac 运行 CatalogChecks --resume。首次请求详情时模拟另一台设备将第一集 4 秒改成 8 秒，旧值不可采用。另测不可用片源、第二集 13 秒、国际线路、7 积分报价与不同会员空列表。Android 和 Windows 各读取 7 次，客户端上传、开播和残留会话均为 0。Android 的取消与刷新入口已实测，Windows 窗口仍待实机验证。
- 恢复 ProgressChecks.swift 中缺失的版本元数据参数，重编译后用 progress-server.mjs 测试 Swift 与 Windows 双向同步。发现 Windows 续播列表展示字段被写入请求，现已用 JsonIgnore 排除并断言序列化字段。复测跨端进度交换、关闭同步、冲突、HTTP 503 重试、完播与账号隔离，读取 39 次、写入 15 次、剩余会话 0。接口三项测试通过。日志和验证程序在 .local-data/sync/{api29.log,cross29-final.log,ProgressChecks29}。
- Android 自动同步回归使用 --stream-check 与 android_stream.py --auto，进度条数由 1 变为 0，完播退出无残留。Windows --stream --decode 在 11.5 和 12 秒解码帧一致。交付目录 .local-data/delivery/ 的 WWP-Android-0.29-debug.apk 已验签并安装、冷启动及核对版本，专用模拟器和 adb 已关闭。WWP-Windows-x64-0.29.zip 是未签名的自包含包，549 个文件逐字节验证。两份交付物已核对 SHA256SUMS。
- 当前工作集在 apps/android/app/build、.local-data/android/resume*29*.log、resume-site29.png、resume-quote29.png、.local-data/windows/v29/WWP 及 *v29*.log。保留 0.28 的交付包供回退，旧版展开目录、历史诊断可后续归档。Mac 保持 0.28，iPhone 与 iPad 保持 0.29。移动真机、Android 平板、Windows 实机和真实会员服务尚未验证。

## 在线版本与选集搜索 · Mac、Android、Windows 0.28，iPhone 和 iPad 0.29

可播放的作品有多个版本或剧集时，Apple 端打开选集面板，Android 可点当前版本或搜索入口，Windows 可点「搜索选集」或「搜索版本」。空格分隔的关键词需要全部命中，支持当前显示的标题、原始标签和规格。输入 `2160 hdr` 可找相应版本，`#2` 精确匹配原列表第 2 项，序号不代表剧集编号，筛选后不会重排。搜索只在已加载的版本列表内完成。关闭面板保留原选择。选择其他片源后 Apple 端重新预览费用，Android 和 Windows 清空旧报价，需再次检查线路与费用。选集本身不启动播放。

- 使用本机回环模拟账号。Mac 独立验证窗口输入 `#2 hdr 2160 b` 仅保留导演剪辑版，选中后预计扣费从 2 变为 7，退出后 opened、activeSessions、outstanding 均为 0。MacChecks 另测原名、组合搜索、空格、序号越界、内部标识不参与搜索及 AVPlayer 回归。记录在 .local-data/apple/mac/Versions28、mac-v28.log 和 mac-v28-checks.log。iPhone 18 Pro、iPad Pro 11 英寸模拟器通过 OnlineTests.testSpecs，覆盖无结果、重新输入、选中、重新报价及无规格回退，两端共 2 次新版本报价、0 次开播。未签名 iOS Release 构建成功。记录在 .local-data/apple/versions29/、ios-v29-*.log 和 device/。
- Android API 37 手机模拟器使用 --specs-check 配合 android_specs.py --capture。首轮无匹配时 ListView 仍请求第一行导致越界，已修复并复测取消后保留原价、组合筛选、切换与重新报价。--steps-check 配合 android_catalog.py --steps 覆盖相邻剧集、分页、登录过期及退出，nextPreviews 为 1，nextAdmissions 为 0。记录在 .local-data/android/versions*28*.log 及 versions-{menu,filtered,selected}28.png。构建在 apps/android/app/build。
- Windows 保留原下拉框和上下一项按钮。搜索窗口按原始位置提交选择。Mac 上使用 .NET 10 运行 CatalogChecks --specs 配合 --specs-check，验证匹配、排除无关片源、按选中片源核价及退出，另通过队列、书签、片库、剧集和字幕回归。--stream --decode 在 11.5 和 12 秒匹配解码帧，退出后 activeSessions、outstanding 均为 0。win-x64 自包含交叉发布记录在 .local-data/windows/v28/WWP 和 *v28.log。Windows 实机窗口、Intel Mac、移动真机和 Android 平板仍待验收。
- .local-data/delivery/ 的 WWP-Mac-0.28.app 和同名 ZIP 为双架构本地签名版，未公证。WWP-Windows-x64-0.28.zip 未签名，549 个文件逐字节验证。WWP-Android-0.28-debug.apk 已验签并单独安装、冷启动和核对首页，模拟器及专用 adb 已关闭。三份归档与安装包的校验值均已核对 SHA256SUMS。保留 0.27 桌面和 Android 包、iOS 0.28 记录供回退。旧版 Windows 展开目录、历史压缩包与早期诊断是后续归档候选，本次未迁移或删除。

## 移动端从头播放 · iPhone 和 iPad 0.28、Android 0.27

本地影片有进度时，点主图续播按钮旁的回转箭头可从头播放，iPhone 和 iPad 的详情页还有文字入口。只对本次选中的影片生效。切换影片读取对应影片自己的记录。文件打不开时保留上次进度，清除进度单独确认，保留收藏和时间书签。Android 本地播放器开始播放后才写入新进度，避免缓冲时提前覆盖。

- iPhone 18 Pro 与 iPad Pro 11 英寸模拟器各通过 LibraryTests 全部 10 项，包含主图和详情页重播、书签、文件导入与移除、换片等。另各通过 UnavailableMovieTests.testFailedRestart，失效的文件访问凭据触发错误，返回和冷启动都保留 13 秒。模拟器的专用测试偏好已恢复。未签名 iOS 设备版 Release 构建成功。工作集在 .local-data/apple/build、device、ios-v28-*.log、restart28/ 和 missing28/。
- 复测异常路径时，先在已关机的专用模拟器备份 WWP 数据容器里的 Library/Application Support/TestMovies/movies.json 和 Library/Preferences/wwp.uiTests.plist。测试索引使用单条记录 `[{"id":"movie-missing28","name":"WWPMissing28","format":"MP4","duration":24,"bookmark":"dW5yZXNvbHZlZA=="}]`，测试偏好 local.samples.progress 字典中 movie-missing28 为浮点值 13。设置 TEST_RUNNER_WWP_MISSING_MOVIE=1，单独运行 WWPUITests/UnavailableMovieTests。常规片库用例会重置测试数据，分开运行，结束后关机并恢复测试文件。不要更改 LocalMovies 或普通用户偏好。
- Android API 37 专用只读手机模拟器以 320dp 宽运行干净的 fixture 包和 `python3 -B apps/native-tests/android_library_marks.py --capture --missing`。取消清除后保留 10 秒，重播后暂停在 2 秒，切回另一部时续播至 14 秒。失效路径重启后保留 13 秒。测试结束恢复独立测试包偏好及模拟器尺寸。截图、日志在 .local-data/android/restart27.png、restart-test27-narrow.log 和 restart-build27-final.log，构建在 apps/android/app/build。
- 在线回归首轮固定坐标未能验证暂停，测试改用空格键，在本机模拟服务重跑 android_stream.py --lock --chapter-start 通过，退出时 activeSessions 和 outstanding 均为 0。记录在 .local-data/android/restart-{online,server}27-final.log。随后只调整了本地片库按钮尺寸，重新构建并通过上述窄屏测试。
- .local-data/delivery/WWP-Android-0.27-debug.apk 已通过签名、SHA256SUMS、安装、版本和冷启动首页检查。模拟器和端口 5052 的专用 adb 服务已关闭。保留 Android 0.26 和 iOS 0.27 记录供回退，首轮截图和历史诊断可后续归档。移动真机、Android 平板及云文件服务仍待实测。Mac 和 Windows 均维持 0.27。

## 桌面观看进度 · Mac 和 Windows 0.27

有本机续播记录时，Mac 主图提供「从头播放」及清除进度按钮，Windows 在「进度」菜单提供这两项操作。从头播放只影响本次起播，换片后仍用下一部自己的进度。确认清除会移除当前影片的本机进度和最近播放时间，保留收藏、时间书签与原文件。从片库移除另行确认，会同时移除收藏和书签，保留原文件。

- Apple Silicon Mac 上用独立偏好设置实测取消清除、从头播放、暂停和确认清除。13 秒记录重新起播后暂停在 1 秒，确认清除后显示「立即播放」，收藏、三个书签及另一部的 7 秒进度均保留。AVPlayer 测试覆盖持久化和原文件字节校验。构建及验证材料在 .local-data/apple/mac/Build、mac-v27.log、mac-v27-checks.log 和 mac/Progress27/，界面截图为 w9054.png。
- Mac 上执行 .NET 测试和 win-x64 自包含交叉发布。覆盖首次从头播放、换片、同名文件隔离、清除后重载及队列、字幕、选集和本地导入。模拟服务播放在 11.5 和 12 秒解码帧匹配，退出后 activeSessions 和 outstanding 均为 0。工作集在 .local-data/windows/v27/WWP 和 .local-data/windows/*v27.log。Windows 实机窗口操作、系统播放器和 Intel Mac 仍待验证。
- 本机 .local-data/delivery/WWP-Mac-0.27.app 和同名 ZIP 为双架构本地签名版，未公证。WWP-Windows-x64-0.27.zip 未签名，549 个文件逐字节核对通过。两份 ZIP 已核对 SHA256SUMS。保留两端 0.26 供回退，历史构建、测试副本及诊断记录可后续归档。iPhone 和 iPad 维持 0.27，Android 维持 0.26。

## 移动片库书签 · iPhone 和 iPad 0.27、Android 0.26

本地片库新增「时间书签」分区。点主图下方「从书签播放」旁的时间即可从对应位置开始，左右滚动可查看更多。iPhone 和 iPad 也可从搜索结果进入详情选时间。Android 点影片行更换主图。普通播放按钮沿用上次进度，清除进度后从头播放。书签时间只用于本次选中的影片，换片时读取下一部自己的进度。遇到超出时长的书签，Apple 移动端提示后可按原进度播放，Android 提示并自动回到原进度。

修复 Android 0.25 清除观看进度时误删同一影片书签的问题。已由旧版删除的书签无法从这份本地记录恢复。主动从片库移除影片仍会清除其书签、进度和收藏并保留原文件。

- iPhone 18 Pro 和 iPad Pro 11 英寸模拟器各通过 LibraryTests 9 项。testLibraryBookmarks 覆盖空分区、加书签、清除进度、重启后过滤与从指定秒播放、下一部独立起播、搜索结果详情起播。设备版 0.27 仅作未签名 Release 编译。工作集在 .local-data/apple/build、device、ios-v27-library.log、ios-v27-release.log 和 library27-final/。
- Android API 37 手机模拟器运行 android_library_marks.py --capture，验证清除进度后重启保留 10 秒书签，普通起播与书签起播分别在 2 秒、11 秒暂停，切到下一部后在 2 秒暂停，删除最后一条后回到空分区。android_stream.py --lock --chapter-start 复测本地模拟服务的在线选章、跳转、锁定、心跳、续播、结束及退出，最终 activeSessions 和 outstanding 均为 0。验收材料在 .local-data/android/library-marks*26.log、library-marks26.png，构建在 apps/android/app/build。专用模拟器与 adb 已结束。
- .local-data/delivery/WWP-Android-0.26-debug.apk 通过签名校验、安装、冷启动和版本检查，SHA-256 在同目录 SHA256SUMS。保留 Android 0.25 包与 iOS 0.26 验收证据，历史构建和诊断可后续归档。移动真机、Android 平板和替换文件造成的失效书签仍待实测。Mac 与 Windows 维持 0.26，tvOS 暂缓。

## 从片库书签直接播放 · Mac 和 Windows 0.26

在侧栏选择「时间书签」查看有本地书签的影片，包括已播完的影片。可按片名、文件夹和格式筛选。选中影片后，在主图下方点时间，从该秒开始播放。其他本地分区也显示这排时间按钮。普通播放按钮依旧按原进度续播。指定时间仅用于本次打开的第一部影片，后续按实际播放位置保存进度。目标书签失效时保留原进度，可点「按原进度播放」。样片与导入影片仍分开连播。

- Apple Silicon Mac 运行独立测试标识的 Release 副本。三部样片中两部有书签，侧栏筛选后只显示这两部。第一部原进度为 3 秒，点 12 秒后暂停读数为 13.7 秒，按 N 切换后另一部由自己的 7 秒续播至 8.8 秒。MacChecks 另验证已看完影片、组合搜索、AVPlayer 起播位置、失效书签、字幕与本机模拟服务。验收材料在 .local-data/apple/mac/Bookmark26/、mac-v26.log、mac-v26-checks.log。已退出测试副本，未替换 ~/Applications/WWP.app。
- 在 Mac 上用 .NET 10 运行 CatalogChecks --bookmarks、--queue、--local-library、--episodes、--captions 和本地服务 --stream --decode，验证筛选、重试、边界、独立续播、两处解码画面及会话释放。Windows x64 自包含交叉编译通过。工作集在 .local-data/windows/v26/WWP 和 windows/*v26.log。尚未验证 Windows WPF 界面、键盘焦点、系统解码器及 Intel Mac 实机。
- 本机 .local-data/delivery/WWP-Mac-0.26.app 和同名 ZIP 包含 arm64 及 x86_64，已验证本地签名和 ZIP，未公证。WWP-Windows-x64-0.26.zip 未签名，549 个文件已逐字节核对。校验值在同目录 SHA256SUMS。保留两端 0.25 包作为恢复版本，旧构建和测试副本可后续归档。iPhone 与 iPad 维持 0.26，Android 维持 0.25，tvOS 暂缓。

## 移动端时间书签 · iPhone 和 iPad 0.26、Android 0.25

播放本地影片时，iPhone 和 iPad 点左上角的书签图标，Android 点进度条旁的「书签」。打开面板时暂停，点「添加当前位置」按秒记录，重复添加同一秒只保留一条。点时间跳转，关闭面板后恢复之前的播放或暂停状态。点垃圾桶或「删除」移除单条书签。Android 还支持外接键盘的 B、逗号和句号。锁定期间隐藏书签入口。书签按影片存放在本机，清除续播进度和播放结束都会保留书签，从片库移除影片会同时清除对应的书签。在线播放没有书签入口，不向账号同步。

- 在 iPhone 18 Pro 和 iPad Pro 11 英寸模拟器上各通过 LibraryTests 8 项，包含竖屏添加与去重、横屏跳转、重启读取、单条删除、换片隔离、锁定隐藏、播放列表、筛选、文件导入、字幕和倍速。两份文件选择器测试原片仍与源样片字节一致。iOS 设备版仅作未签名 Release 编译。MacChecks 复测共享存储代码、文件重新定位、AVPlayer 书签跳转和在线播放。日志与截图在 .local-data/apple/ios-v26-library.log、ios-v26-device.log、mac-ios26-regression.log、marks26-final/，当前构建在 apple/build 和 apple/device。
- Android API 37 手机模拟器使用独立测试包。android_queue.py 复测播放列表、横屏换片、自动连播与末尾退出。android_bookmarks.py --capture 验证锁定不添加、同秒去重、横屏点选、键盘前后跳转、重启读取、删除和换片隔离。首次测试在弹窗关闭动画期间发出快进键，已改为确认回到播放器并校验实际时间。证据在 .local-data/android/queue-test25.log、bookmarks-final25.log、bookmarks25.png、bookmarks-landscape25.png 和 bookmarks-v25.log。当前 Android 构建在 apps/android/app/build。
- Android 用本机模拟服务运行 android_stream.py --lock，验证在线无书签、费用变化拦截、解锁、续播和完成。结束时 activeSessions 与 outstanding 均为 0，日志在 .local-data/android/bookmarks-online25.log 和 bookmarks-server25.log。交付 .local-data/delivery/WWP-Android-0.25-debug.apk 通过验签、安装、冷启动及版本核对，校验值在同目录 SHA256SUMS。已退出专用模拟器及其 adb 服务。
- 移动真机、Android 平板和云文件提供方待验。保留 iOS 0.25 验收记录与 Android 0.24 安装包供回退，首轮诊断及历史构建可后续归档。Mac 与 Windows 维持 0.25，tvOS 暂缓。

## Windows 0.25 本地时间书签

解压 WWP-Windows-x64-0.25.zip，保留整个 WWP 文件夹，运行其中的 WWP.exe。播放本地影片时按 B 添加当前位置，按逗号或句号跳到前后书签。同一部影片的同一秒只保留一个书签。点左上角「书签」打开列表，点时间跳转，点「删除」移除相应书签。面板打开时暂停，按 Esc 关闭或点选时间后恢复之前的播放或暂停状态。在线播放器没有书签入口。

书签按影片键写入本机应用数据目录下的 WWP/library.json。0.24 片库无需手动迁移。播放结束保留书签，重新定位时检查目标时长并转移书签，移除影片时同时清除该影片的本机记录。书签与位置变更均在文件保存成功后更新内存。旧版本写回片库时可能丢失它无法识别的新字段，回退前应保留新版片库副本。

- Apple Silicon Mac 上使用 .NET SDK 10.0.405 执行 CatalogChecks 的 --bookmarks、--queue、--local-library、--episodes、--captions。覆盖旧记录、损坏字段、未提交更改隔离、按秒去重、前后跳转边界、同名影片、播完保留、重新定位与移除。使用本机 --stream-check 服务执行 --stream --decode，11.5 秒与 12 秒解码画面匹配，最终无活跃会话和未释放票据。Windows x64 自包含交叉编译通过，警告视为错误。尚未在 Windows 实机验证面板、焦点、快捷键、文件保存失败提示或系统解码器。
- 本机工作集为 .local-data/windows/v25/WWP、windows/*v25.log，交付为 .local-data/delivery/WWP-Windows-x64-0.25.zip，未签名，549 个文件逐一比对，SHA-256 见同目录 SHA256SUMS。保留 0.24 测试包供恢复，旧构建和诊断日志可后续归档。Mac、iPhone 和 iPad 维持 0.25，Android 维持 0.24，tvOS 暂缓。

## Mac 0.25 本地时间书签

播放本地影片时按 B 保存当前秒，也可以点击顶部书签图标，选择「添加当前位置」。同一秒只保存一次。按逗号跳到上一个书签，按句号跳到下一个。打开书签面板时暂停，点击时间跳转，关闭后恢复之前的播放或暂停状态。点击单条旁的垃圾桶删除该书签。书签按影片保存在本机，播放结束和从头播放均保留。重新定位文件时迁移书签，如果新文件不够长则保留原记录。将影片从片库移除会同时移除书签，原文件不变。在线影片没有此入口。

「本机收藏」和「继续观看」仍可同时显示样片与导入影片，起播后列表仅保留同类影片，避免连播误入样片。

- Apple Silicon Mac 使用独立测试标识运行 Release 副本。先前输入源下逗号和句号没有触发跳转，已兼容中文标点及键位。实测 B 键添加、面板删除与重新添加、重启保留、暂停时在第 2 秒和第 12 秒之间双向跳转，以及播放中打开面板暂停、选中后恢复。独立 MacChecks 通过去重、修饰键与长按、无效位置、实际 AVPlayer 跳转、混合片单、播完保留、重新定位和移除测试。在线模拟服务测试包括音轨切换、范围请求、进度和退出，结束时无活跃会话。未实测 Intel Mac 和生产片源。
- 当前工作集在 .local-data/apple/mac、mac-v25-final.log、mac-v25-recheck.log 和 mac/Bookmark25Final/。首轮诊断在 mac/Bookmark25/，可与历史构建后续归档。本机交付 .local-data/delivery/WWP-Mac-0.25.app 和同名 ZIP，签名与 ZIP 完整性通过，包含 arm64 和 x86_64，SHA-256 见同目录 SHA256SUMS。仅本地签名，未公证。保留 0.24 作为恢复版本，未替换 ~/Applications/WWP.app。iOS 维持 0.25，Android 和 Windows 维持 0.24，tvOS 暂缓。

## iPhone 和 iPad 0.25 本地播放列表

从主图或详情页开始播放，点左上角的列表序号选片。打开时暂停，点关闭或当前影片恢复之前的播放或暂停状态。列表按进入时的筛选和搜索顺序排列，「继续观看」的进度更新不会改变本次顺序。导入影片和内置样片各自成组，组内只有一部时隐藏入口。锁定期间隐藏列表，在线播放仍逐部确认。

切换时保存上一部进度、卸载播放项并释放文件访问权限，只为正在播放的文件解析书签。换片保留倍速，换片后重置字幕选择。打开「播完自动播放下一部」后，最后一部结束会退出播放器，下一次打开播放器默认关闭连播。

- 在 Apple Silicon Mac 上，iPhone 18 Pro 和 iPad Pro 11 英寸模拟器各通过 LibraryTests 7 项。testLocalQueue 验证横屏选片、保留 1.5 倍速、上一部进度、自动推进、末尾退出及重新播放后开关复位。其他用例覆盖筛选、单部搜索、文件导入与样片隔离、字幕和防误触。移除记录后两份导入测试原片仍与 scene1.mp4 逐字节一致。设备版仅作未签名 Release 编译，真机、跨文件提供方的多文件连播待验。
- 本机工作集为 .local-data/apple/build、device、ios-v25-final.log、ios-v25-release.log 和 queue25-final/。首轮开关点击及第二轮退出等待问题的诊断留在 queue25-a/、queue25-b/ 和 ios-v25-test.log、ios-v25-b.log，保留 0.24 记录供对照。历史截图、日志和构建可后续归档。Mac、Windows、Android 维持 0.24，tvOS 暂缓。

## Android 0.24 本地播放列表

从「全部」「继续观看」「收藏」或片名搜索结果开始播放时，按进入时的顺序生成列表。样片与导入影片分开。只剩一部、主图影片不在搜索结果内或正在播放在线影片时，隐藏列表入口。点播放器顶部「列表 1/3」或按 L 暂停并选片，关闭列表恢复原来的播放或暂停状态。外接键盘 P、N 可切换上一部、下一部。锁定期间禁用手动换片。每部影片单独记录进度，换片保留倍速。

「播完自动播放下一部」默认关闭。勾选后按当前顺序连播，最后一部结束后回到片库。退出后重置该开关。在线影片仍逐部确认线路和费用。

- 在 Mac 上离线构建 Debug 和 Fixture。Android API 37 手机模拟器使用空白测试包运行 apps/native-tests/android_queue.py --capture。验证横竖屏选片、锁定防误切、1.25 倍速、从第二部切回第一部继续播放、自动播到第三部、末尾返回、下一次默认关闭连播，以及「继续观看」只剩一部时无换片入口。此次使用内置样片，外部文件权限变化、Android 平板及真机待验。
- 使用本地模拟服务和 android_stream.py --lock 复测取消排队、费用变化拦截、在线解锁、快进、心跳、续播、播完及退出。结束时 activeSessions 与 outstanding 均为 0，记录见 .local-data/android/queue-online24.log、queue-server24.log。独立调试包 .local-data/delivery/WWP-Android-0.24-debug.apk 已验签、安装、冷启动并核对版本，SHA-256 见同目录 SHA256SUMS。
- 本机工作集包括 apps/android/app/build、.local-data/android/queue-v24.log、queue-test24.log、queue24.png、queue-player24.png 和 queue-landscape24.png。保留 .local-data/delivery/WWP-Android-0.23-debug.apk 用于恢复。历史构建、截图和诊断日志可后续归档。Mac、Windows、iOS 维持 0.24，tvOS 暂缓。

## Windows 0.24 本地播放列表

从本机片库、收藏、继续观看或片名搜索结果启动播放时，按当前列表顺序生成队列。导入影片与内置样片分开，只有一部时不显示队列入口。点顶部序号或按 L 展开列表，按 P、N 切换上一部与下一部。勾选「播完自动播放下一部」仅在当前播放期间有效。最后一部播放完回到片库。未看完的影片分别保存进度，换片会清空字幕状态并查找下一部的同名字幕。遇到无法打开的文件可重试、切换影片或返回片库重新定位。在线影片仍逐部确认。

- 在 Apple Silicon Mac 上用 .NET 10 执行 CatalogChecks --queue、--local-library、--episodes 和 --captions，验证队列顺序、样片隔离、边界、同名影片独立进度、自动推进、末尾停止及相关片库和字幕逻辑。另用本地模拟服务运行 --stream --decode，11.5 秒和 12 秒的解码画面均匹配，结束时无残留席位或登录会话。Windows x64 自包含编译通过，警告视为错误。Windows WPF 界面、系统解码器、全屏换片和字幕在切换时的实际表现仍需 Windows 实机验证。
- 当前工作集位于本机 .local-data/windows/v24/WWP 和 windows/*v24.log。delivery/WWP-Windows-x64-0.24.zip 未签名，549 个文件逐一核对，SHA-256 在 delivery/SHA256SUMS。保留 0.23 作为恢复版本，旧发布目录与验收日志可后续归档。Mac 和 iOS 维持 0.24，Android 维持 0.23，tvOS 暂缓。

## 本地片库筛选 · iPhone 和 iPad 0.24、Android 0.23

移动端本地片库支持「全部」「继续观看」「收藏」。搜索只筛选当前分组的影片列表。「继续观看」按最近播放时间列出还没看完的影片。Apple 设备点封面或详情页的爱心，Android 点星标。收藏和进度保存在本机，独立于账号的在线片单。清除进度需确认，保留收藏及影片。移除导入影片则同时清除收藏和观看记录，原文件仍在系统文件管理器里。

- iPhone 18 Pro 和 iPad Pro 11 英寸模拟器在首次测试中发现清除进度后详情页返回不稳定，已改为确认后关闭详情并增加关闭按钮。最终两机各通过 LibraryTests 六项，覆盖分组搜索、收藏重启、进度清除、导入和移除、倍速、字幕及防误触。记录在 .local-data/apple/ios-v24-recheck.log、ios-v24-final.log 与 favorites-v24/。
- Android API 37 手机模拟器在空白 fixture 环境运行 android_filters.py --capture，验证收藏、快进、重启、进度清除取消与确认、取消收藏及空列表。android_lock.py 复测防误触和横屏返回。独立调试 APK 验签、安装、冷启动和版本检查通过，已结束专用模拟器与 adb。验收记录为 .local-data/android/filters-test23.log、lock-test23.log、favorites23.png 和 filters-v23.log。
- 本机 .local-data/delivery/WWP-Android-0.23-debug.apk 和 SHA256SUMS 用于试装与校验。Apple 设备版仅作未签名编译。移动真机和 Android 平板待测。Mac 0.24、Windows 0.23 维持上版，tvOS 暂缓。保留上版安装包和首次测试诊断，历史构建与截图可后续归档。

## 从「文件」添加影片 · iPhone 和 iPad 0.23

「本地片库」右上角点文件夹加号，每次选择一部系统可播放的视频。应用读取时长并生成封面，本机保存访问书签和播放进度，不主动复制整部视频。选择云端项目时文件提供方可能下载原片，请预留空间。首页优先显示最近观看且尚未播完的影片。重复选择同一路径会更新片库记录，保留续播时间。影片详情点「从片库移除」并确认，可移除本机记录、封面和进度，原视频仍由「文件」管理。更换文件位置或撤销访问后可能需要重新添加，新路径视为新影片。

- 复测时将 apps/apple/WWP/scene1.mp4 的副本命名为 WWPMovieProbe23.mp4，放入专用模拟器「我的 iPhone」或「我的 iPad」根目录，设置 TEST_RUNNER_WWP_MOVIE_PICKER=1 后运行 WWPUITests/LibraryTests。testMovieImport 通过系统选择器添加、快进、重复选择、重启续播、确认移除并再次重启。测试索引放在独立 TestMovies 目录，普通测试未设置该变量时跳过文件选择步骤。
- 本机工作集为专用模拟器中的两份小型样片、.local-data/apple/build、apple/device、apple/ios-v23*.log 和 apple/movies-v23-final/。iPhone 18 Pro 与 iPad Pro 11 英寸模拟器分别通过导入、倍速、搜索续播、字幕和触控锁五项测试。两份原片移除记录后均与源样片逐字节相同。iOS 设备版仅作未签名编译，未上架，真机、第三方云盘授权与大文件下载待验。Mac 0.24、Windows 0.23 和 Android 0.22 保持上一版。保留旧版交付和验收证据，历史日志、截图和构建目录可后续归档。

## 重新定位本机影片 · Mac 0.24 与 Windows 0.23

影片改名或移动后，在 Mac 影片卡片右键菜单、主图的文件夹按钮或播放失败页选择「重新定位文件」。Windows 在本机影片操作区点击「重新定位」。磁盘临时离线时也可直接重新连接。请手动选中同一部影片，客户端检查可播放性、重复路径和有效续播范围，无法鉴别两份内容不同但时长相近的影片。成功后更新路径和标题，保留列表位置、收藏、续播秒数与最后播放时间，不移动或删除文件。目标已在片库、解码失败或时长不足时保留原记录。Mac 的「从头播放」也不再在打开影片前清除原进度。

- Apple Silicon Mac 上的 MacChecks 用临时副本改名，检查拒绝重复和损坏目标、失败重播、重载收藏和时间戳、AVPlayer 从第 8 秒续播及原始字节一致。独立应用标识的 Mac 窗口中测试缺失文件、错误页打开系统选择器与取消返回。Windows 在 Mac 上通过 CatalogChecks --local-library、--episodes 和 win-x64 编译，验证冲突、无效时长、记录迁移、原状态隔离和序列化重载。WPF 文件选择器、系统解码检查和实际续播待 Windows 验收，Intel Mac 与断开真实网络盘的场景待测。
- 本机 .local-data/ 下保留 apple/mac-v24*.log、apple/LocateCheck24b/、windows/*v23.log 和 windows/v23/WWP。delivery/ 保存 WWP-Mac-0.24.app、同名 ZIP（通用、临时签名、未公证）、WWP-Windows-x64-0.23.zip（未签名）及 SHA256SUMS。两份 ZIP 与构建文件逐一核对。保留上版交付件和已安装应用，历史构建、预览及首次诊断可后续归档。移动端维持 0.22，tvOS 暂缓。

## 本机文件夹和组合搜索 · Mac 0.23 与 Windows 0.22

Windows 支持多选文件夹和混合拖入文件、文件夹。后台扫描包含子目录，按名称自然排序，跳过隐藏、系统、点号开头及重解析点（包括目录联接、符号链接和部分云盘占位文件）。识别 MP4、M4V、MOV、WMV、MKV 和 AVI 扩展名，解码能力取决于系统。只记录路径，原文件不动。无法访问的项目计入提示，可悬停查看示例。取消或关闭窗口不提交部分扫描结果，网络盘正在进行的系统读取可能需要等到返回。重复导入原路径保留收藏与进度，新增集数时整批按扫描顺序排列，播放过的影片仍优先按最近播放时间显示。

Mac 和 Windows 的本机影片卡片增加所在文件夹，支持按空格组合搜索片名、所在目录、上一级目录和格式。例如「极夜 第1季 mp4」能筛选「极夜/第1季/第2集.mp4」。Mac 在一次选择父子目录时跳过已遍历的文件夹。

- MacChecks 在 Apple Silicon Mac 上验证文件夹、重复导入、收藏、续播、取消、组合搜索及播放器回归。用不同应用标识的签名副本和独立测试记录打开 Mac 窗口，核对三部样片的同名集数标签与搜索后的两部结果。未改已安装版本或用户片库。Windows 通过 Mac 上的 CatalogChecks --local-library、--episodes 和 win-x64 自包含编译，测试涉及自然排序、重叠目录、链接循环、缺失文件、首部影片后取消、追加新集和状态重载。Windows 文件选择器、拖放、NTFS 目录联接、网络盘和 Intel Mac 仍待实机验收。
- 本机 .local-data/delivery/ 保存 WWP-Mac-0.23.app、同名 ZIP（通用、临时签名、未公证）、WWP-Windows-x64-0.22.zip（未签名）和 SHA256SUMS。验收文件为 apple/FolderCheck23/、apple/mac-v23*.log、windows/*v22.log 和 windows/v22/WWP。两个 ZIP 逐文件核对。保留上一版包作恢复对照，旧测试副本、截图、日志和历史构建列为归档候选，未清理。移动端维持 0.22，tvOS 暂缓。

## 移动端播放防误触 · iPhone、iPad 和 Android 0.22

本地和在线播放共用防误触功能。iPhone 和 iPad 点画面左侧的锁，Android 点倍速旁的「锁定」。锁定后隐藏应用内控制区，点左侧的锁或「解锁」恢复，Android 第一次系统返回只解锁。控件锁定不暂停影片，不限制系统手势或硬件媒体键，也不改变播放席位的申请与释放流程。新播放器默认解锁。

- iPhone 18 Pro、iPad Pro 11 英寸模拟器通过 LibraryTests.testTouchLock 和 OnlineTests.testCatalog。首次测试发现透明按钮仍能被辅助功能找到，已改为移除控件。最终测试覆盖原返回按钮位置误触、旋转、解锁、在线音轨切换、播放完成及同步进度清除，模拟服务确认无残留席位或会话。横屏截图见 .local-data/apple/touch-v22/，最终日志为 ios-v22-online.log 和 ios-v22-final.log。
- Android API 37 手机模拟器用 android_lock.py 检查暂停后误点退出、快进和播放、横屏旋转、系统返回、触屏解锁与时间不变。android_stream.py --lock 通过本地测试服务验证排队取消、费用变化拦截、解锁、跳转、续播与播完，测试结束无残留会话和席位。调试 APK 单独验签、安装、冷启动并核对版本。模拟器与专用 adb 已停止。
- 本机 .local-data/delivery/WWP-Android-0.22-debug.apk 及 SHA256SUMS 是当前 Android 交付。验证记录在 .local-data/android/lock*.log、android/*landscape22*.png、apple/ios-v22*.log。iOS 设备版仅作未签名编译，Android 平板与移动真机均待测。Mac 保持 0.22，Windows 保持 0.21。保留上一版安装包和首次测试诊断以便回溯，旧日志、截图和历史构建列为归档候选，未清理。

## 桌面播放器快捷键 · Mac 0.22 和 Windows 0.21

播放时按 1 到 9 跳到全片的 10% 到 90%，Home 回到开头（紧凑型 Mac 键盘可用 Fn + ←）。左右键仍跳十秒，按住 Shift 再按左右键微调一秒。0 恢复正常速度。Mac 点击顶部键盘图标查看说明，多部影片排队时另列出上一部和下一部。Windows 点「快捷键」或按 F1，面板打开时 Esc 先关闭面板。Windows 按住空格、全屏键和 Esc 不会反复触发开关。

- Apple Silicon Mac 上运行 MacChecks，使用本地测试服务和 24 秒视频，检查暂停状态下的实际播放位置、组合键隔离、倍速、音轨和席位释放。独立静音预览中打开面板，核对辅助功能树和窗口截图。Windows 在 Mac 上执行 CatalogChecks --episodes 验证进度计算、边界和未知时长，交叉编译 win-x64。未在 Windows 或 Intel Mac 上运行。移动版保持 0.21，tvOS 暂缓。
- 本机 .local-data/ 下保留 apple/mac-v22*.log、apple/keys*22.log、apple/keys22-8981.png、windows/*v21.log 与 windows/v21/WWP。delivery/ 保存 WWP-Mac-0.22.app 和同名 ZIP（双架构、临时签名、未公证）、WWP-Windows-x64-0.21.zip（自包含、未签名）及 SHA256SUMS。两份压缩包均与构建文件逐一核对。上版包和已安装的应用保留作恢复对照，旧预览、日志与构建目录可后续归档，本次未清理。

## 搜索后返回原片单 · Mac、iPhone、iPad、Android 0.21 和 Windows 0.20

优先支持 Mac、iPhone、iPad、Android 手机和平板、Windows。用户和当前受众均没有 Apple TV 设备，tvOS 暂缓开发与验收。

在在线影视库里翻页，或在「随便看看」里换一批，再搜索其他影片。清空搜索或返回分区后，应保留原来的影片顺序、分页版本和下一页入口。搜索无结果时也能返回。列表仅在本次登录的内存中保存，退出后释放。返回时不会主动拉取最新榜单，继续加载时沿用服务端的版本重置规则。Android 同时保留列表滚动位置，其他平台只保证内容和分页状态。

- Mac 上通过 MacChecks，并在独立 SwiftUI 预览中点击「加载更多」、输入 a+b、清空、核对第二页的「日落之前」和末页状态、退出。记录在 .local-data/apple/recent-mac21b.log、during21b.log、restored21b.log 和 recent-mac-server21b.log。iPhone 18 Pro 和 iPad Pro 11 英寸模拟器运行 OnlineTests.testBrowse，覆盖随机批次、历史搜索、榜单重置、翻页、空搜索结果和重新登录。
- Android API 37 手机模拟器用独立测试 APK 运行 android_browse.py，验证换批后搜索返回、榜单重置后搜索返回并接着加载、末页返回和重新登录。调试 APK 另行验签、安装并冷启动。Windows 在 Mac 上通过 CatalogChecks --browse、--episodes 与 win-x64 自包含编译，验证列表复制、版本和页码恢复。在线测试仅使用本地模拟服务。
- 当前工作文件留在本机 .local-data/ 下，apple/*v21*.log、android/*21.log、android/*21.png、windows/*v20.log 和 windows/v20/WWP 用于验收。delivery/ 保存 WWP-Mac-0.21.app、同名 ZIP（通用、临时签名、未公证）、WWP-Android-0.21-debug.apk、WWP-Windows-x64-0.20.zip（未签名）及 SHA256SUMS。两个 ZIP 与各自构建逐文件核对。iOS 设备版仅作未签名编译。Intel Mac、Windows 桌面、Android 平板和移动真机待验。保留已安装应用及上版交付包用于恢复，旧版构建、预览和模拟器日志列为归档候选，未执行清理。

## 按来源排序和随便看看 · Mac、iPhone、iPad、Android 0.20 和 Windows 0.19

在线片库的排序菜单增加豆瓣评分、IMDb 评分和烂番茄评分，沿用站点按分区生成的排序和分页，未评分影片仍可能出现。「随便看看」在所选分区请求最多 24 部影片，「换一批」使用新随机种子替换列表，不携带普通分页的偏移量和版本号。服务端权限和片库规模可能导致实际显示数量较少，换批可能再次遇到同一部电影。全局搜索仍独立于分区和排序，浏览与刷新不会申请播放席位。

- 在 Mac 上运行 MacChecks 和 iPhone、iPad 模拟器的 OnlineTests.testBrowse。Windows 在 Mac 上通过 CatalogChecks --browse 与 --episodes，另做 win-x64 自包含编译。Mac 和 Windows 客户端请求测试用非零偏移量和过期版本号调用随机浏览，模拟服务会拒绝残留参数、缺失种子和重复种子。iOS 模拟器逐一选择三个来源，切换随机模式、刷新、返回评价最高并验证搜索、分页重置和退出。使用本地模拟账号与测试片名，未在生产站点校验实际榜单。
- Android API 37 手机模拟器冷启动期间系统桌面无响应，待桌面恢复后用独立 --browse-check 服务和 python3 -B apps/native-tests/android_browse.py --capture 完成排序、换批、恢复分页、搜索及重新登录回归。服务确认 0 次开播、0 个残留会话与席位。交付调试 APK 另行验签、安装并冷启动。截图在 .local-data/android/rankings20.png 和 random20.png。
- 本机 .local-data/ 下保留 apple/discovery-v20/、apple/*v20*.log、windows/v19/WWP、windows/*v19.log 和 android/*20.log。delivery/ 保存 WWP-Mac-0.20.app、同名 ZIP（通用、临时签名、未公证）、WWP-Android-0.20-debug.apk、WWP-Windows-x64-0.19.zip（未签名）和 SHA256SUMS。Windows 压缩包 549 个文件与发布目录逐一核对。iOS 设备版仅作未签名编译，Intel Mac、Windows 桌面、Android 平板和移动真机待测。保留已安装的应用和上版交付包作为恢复对照，历史预览、构建和模拟器启动诊断列为归档候选，未清理。

## 在线片库最近搜索 · Mac、iPhone、iPad、Android 0.19 和 Windows 0.18

清空搜索或返回浏览后，点击 Apple 搜索框右侧的时钟图标，或 Android、Windows 的「最近搜索」，即可重新检索或清空列表。只记住本次登录期间有匹配结果的词，最多 8 条，忽略首尾空白、空词和超过 120 个 UTF-16 代码单元的词，不区分大小写去重，最近使用的排在最前。Apple 边输入边检索，只有提交或点击清空时才记入，避免把中间输入存成多个词。Android 和 Windows 显式搜索成功后记入。历史保存在客户端内存，退出登录后清除。复用关键词会按普通搜索向当前站点发起请求，清空列表仅清除客户端记录。

- Apple 从 apps/apple 运行 node test-online.mjs，指定 iPhone 和 iPad 模拟器并限定 -only-testing:WWPUITests/OnlineTests/testBrowse。MacChecks 与 Windows CatalogChecks --episodes 覆盖空词、超长词、重复词、顺序与容量。Android 安装 fixture APK，仓库根目录启动 node apps/apple/test-online.mjs --browse-check 后执行 python3 -B apps/native-tests/android_browse.py --capture。Windows CatalogChecks --browse 使用独立的同类本地服务。每轮服务完成后发 SIGTERM 核对统计。只使用本地模拟账号。
- 在 Mac 独立预览窗口向搜索框发送键盘输入 a+b 并清空，确认出现历史入口。iPhone、iPad、Android 手机模拟器均通过重新检索、清空、保留分区和排序、退出后重新登录不显示旧词的检查。iOS 还验证无匹配词不留记录。Android 交付包已另行验签安装并冷启动。验收资料在 .local-data/ 下的 apple/recent-mac19.log、apple/recent-v19/、apple/*v19*.log、android/*19.log、android/recent-searches19.png 和 windows/*v18.log。Windows 逻辑测试和回环服务的检索、分区、分页、退出检查均通过。
- 工作树 .local-data/delivery/ 保存 WWP-Mac-0.19.app、同名 ZIP（通用、临时签名、未公证）、WWP-Android-0.19-debug.apk、WWP-Windows-x64-0.18.zip（未签名）和 SHA256SUMS。iOS 设备版仅未签名编译。Windows x64 自包含包与 windows/v18/WWP 的 549 个文件逐一比对。Intel Mac、Windows 桌面、Android 平板和移动真机仍待测。保留原安装与上一版交付作恢复对照，历史预览与诊断输出列为归档候选，未清理。

## 播放速度 · Mac、iPhone、iPad、Android 0.18 和 Windows 0.17

播放器可直接选择 0.5×、0.75×、1×、1.25×、1.5×、1.75×、2×，暂停时选速不会主动播放。Mac 在顶部控制栏显示当前速度，iPhone 与 iPad 在字幕按钮下方，Android 在进度条上方，Windows 在音量旁。Mac、Windows 和带实体键盘的 Android 可以用 [ 和 ] 逐档调速，0 恢复正常。速度只保存在本次播放中，Mac 同一播放列表切片时沿用，重新打开播放器恢复 1×。进度和字幕仍以影片时间为准。

- Mac mini 运行 MacChecks，设置 1.5× 后按实际媒体时间与系统运行时间的比值测得约 1.50，并验证暂停设速、恢复、播放中调至 0.75×、定位和复位。独立窗口用快捷键处理逻辑调到 1.5×，切片两次后检查工具栏。证据在 .local-data/apple/mac-v18-checks.log、SpeedPreview.swift、rate*18.log 和 rate18-8957.png。
- iPhone 18 Pro 与 iPad Pro 11 英寸模拟器分别执行 WWPUITests/LibraryTests，验证菜单、回退后保留倍速、复位、搜索、续播及横竖屏字幕。日志与截图见 .local-data/apple/ios-v18-speed.log 和 speed-v18/。iOS 设备 Release 仅作未签名编译。
- Android API 37 手机模拟器运行 fixture 包和 TEST_RUNNER_WWP_AUDIO_CHECK=1 node apps/apple/test-online.mjs --stream-check，执行 python3 -B apps/native-tests/android_stream.py --capture --speed。首轮主机计时混入 adb 延迟，改用模拟器自身运行时间后，2× 在 3.01 秒内推进 6 秒，暂停、回退、键盘调速、复位、续播与完播通过。回环服务记录 2 次打开、4 次释放，无残留会话与席位。交付 APK 另行验签、安装、冷启动并核对版本。证据见 .local-data/android/speed-clock-*18.log、speed-v18.log 和 speed-menu18.png。
- Windows 在 Mac 用 CatalogChecks --episodes 验证档位、步进、边界、复位及音量，完成自包含 x64 交叉编译。ZIP 中的 549 个文件已逐一对照 .local-data/windows/v17/WWP，验收日志为 episodes-v17.log 和 publish-v17.log。WPF 播放交互、真实倍速和解码兼容性仍需 Windows 实机验证。
- .local-data/delivery/ 保存 WWP-Mac-0.18.app、同名 ZIP（通用、临时签名、未公证）、WWP-Android-0.18-debug.apk、WWP-Windows-x64-0.17.zip（未签名）和 SHA256SUMS。保留上版交付包、已安装的 Mac 应用和测试日志用于恢复对照。旧构建和诊断截图列为归档候选，未清理。Intel Mac、Android 平板和移动真机待测。

## 播放声音控制 · Mac、iPhone、iPad、Android 0.17 和 Windows 0.16

Apple 客户端和 Android 从当前播放引擎读取可用音轨，至少两条可播放音轨时提供菜单，标明轨道序号和可读取的语言。Mac 播放栏和 iPhone、iPad 字幕按钮下方的波形图标、Android 顶部「音轨」可选其他轨道，也可恢复自动选择。仅切换当前播放器的音轨，不重新打开影片或申请新席位。Mac 换片时重新读取，选项不跨片保留。Windows WPF 这版提供播放器独立音量、静音和应用会话内记忆，尚无手动切换音轨功能。点击右上角音量可选 10% 至 100% 或静音，上下键每次调节 10 个百分点，M 切换静音，应用退出后恢复默认 50%。

### 音轨测试和本地工作集

- 开启 TEST_RUNNER_WWP_AUDIO_CHECK=1 时，apps/apple/test-online.mjs 调用 apps/native-tests/audio-fixture.mjs，以本机 FFmpeg 为 scene1.mp4 的视频流搭配英语、日语标签的两条静音 AAC 轨道。测试临时目录结束后释放，原始样片保持不变。该测试覆盖轨道识别、选择和状态恢复，不验证真实配音、音质、环绕声或所有流格式。
- Mac mini 在 apps/apple 下分别带与不带上述环境变量运行 node test-online.mjs --mac。MacChecks 实测暂停时切换、保持位置、拒绝旧播放器选择以及恢复自动选择。额外在独立 Mac 队列窗口验证双轨、无音轨、双轨三次切换，保留 .local-data/apple/dual17.mp4、TrackPreview.swift、track*17*.log、track17-8949.png 和 mac-v17*.log。
- iPhone 18 Pro 和 iPad Pro 11 英寸模拟器同时设置 TEST_RUNNER_WWP_AUDIO_CHECK=1 与 TEST_RUNNER_WWP_SYNC_CHECK=1，通过 node --import tsx test-online.mjs 运行 OnlineTests.testCatalog。首轮 iPhone 恢复按钮点击后菜单仍在，补充等待菜单出现、选中项和关闭检查，复测两端均通过，进度记录数各为 1、1、0，6 次打开播放、无残留席位或会话。日志和截图在 .local-data/apple/ios-v17-selection.log 与 audio-v17/。
- Android API 37 手机模拟器安装 fixture 包，在仓库根目录设置 TEST_RUNNER_WWP_AUDIO_CHECK=1并运行 node apps/apple/test-online.mjs --stream-check。服务就绪后运行 python3 -B apps/native-tests/android_stream.py --audio --capture，结束时向服务发 SIGTERM 并核对退出码。暂停时切换和恢复均保持在 12 秒，测试续播、正常完播，2 次开播、4 次释放，无残留席位。交付 APK 验签并另行安装、冷启动。证据在 .local-data/android/audio-*17.log 和 audio-menu17.png。
- Windows 在 Mac 使用 .NET 10 的 CatalogChecks --episodes 测试静音恢复、边界和进度，交叉构建 win-x64 自包含应用，核对 549 个 ZIP 文件。保留 .local-data/windows/v16/WWP 和 *v16.log。Windows 桌面交互和声音输出、Intel Mac、Android 平板及移动真机仍待测。
- .local-data/delivery/ 保留 WWP-Mac-0.17.app、同名 ZIP（通用、临时签名、未公证）、WWP-Android-0.17-debug.apk、WWP-Windows-x64-0.16.zip（未签名）和 SHA256SUMS。iOS 设备版只做未签名编译。历史应用、前版交付保留用于恢复。早期构建、旧截图和首轮失败诊断目录 apple/audio17-debug/ 列为归档候选，本轮未清理。

## 详情页选章 · Android 0.16 和 Windows 0.15

在详情页检查线路与费用后，可以指定章节起播。Android 点击「从章节开始」，Windows 使用起播位置下拉框。列表第一项恢复原来的续播或从头播放方式，关闭弹窗保留现有选择。只有确认按钮才会请求播放席位。重新报价、切换片源或线路都会清空临时选择。使用已保存的实际片长或版本的 durationSeconds 排除越界章节。两者都缺失时，章节入口只在播放器获得片长后出现。

- Android API 37 手机模拟器安装 fixture 包，在工作树根目录运行 node apps/apple/test-online.mjs --stream-check，服务就绪后执行 python3 -B apps/native-tests/android_stream.py --capture --chapters --chapter-start。实测指定 11.5 秒开播、暂停后跳回片头再选章、离开后重选续播并播完。交付 APK 另行验证签名、安装、冷启动及版本。真机和平板待测。
- Windows 在 Mac 上运行 dotnet run --project apps/native-tests/CatalogChecks.csproj -- --episodes。使用新的 --stream-check 服务执行同一项目的 --stream --decode，FFmpeg 分别从指定章节 11.5 秒、续播位置 12 秒解码，两个位置各 12 帧与原始样片一致。每轮服务结束时发送 SIGTERM 并检查退出码，均为 2 次打开、4 次释放、无残留席位或会话。未使用真实付费账号。Windows x64 自包含发布已交叉编译，仍需 Windows 实机验证 WPF 界面和系统解码器。
- 工作树 .local-data/delivery/ 保存 WWP-Android-0.16-debug.apk、WWP-Windows-x64-0.15.zip（未签名）及 SHA256SUMS。ZIP 与 windows/v15/WWP 的 549 个文件逐一核对。验收记录保存在 .local-data/ 下的 android/start-*16.log、android/chapter-*16.png 和 windows/*v15.log。保留上轮交付作恢复对照，历史构建和诊断截图列为归档候选，未清理。

## 详情页选章 · Mac、iPhone、iPad 0.16

在影片详情页选择线路后，已知片长的版本可通过横向章节列表指定起播位置。优先使用该片源上次实播的时长，其次读取 metadata.durationSeconds。缺少有效时长时保留播放器内的章节菜单。选择章节会取消「从头播放」，取消选择恢复续播。更换版本、线路或退出播放会清除临时选择。只有点击播放确认按钮才申请席位。若实际媒体短于选定起点，播放器回到开头。Mac 详情页使用海报配色背景，简介为空时省略该段。

- Mac mini 在独立本地测试窗口检查选章、取消、从头播放和退出登录，服务记录 1 次海报请求、0 次打开播放、0 个残留会话。MacChecks 另测 AVPlayer 定位、进度保存、字幕、队列和席位释放。验收材料在 .local-data/apple/chapter-mac16.png、chapter-ax16.log、chapter-server16.log 及 *v16*.log。
- iPhone 18 Pro 与 iPad Pro 11 英寸模拟器通过 OnlineTests.testCatalog，覆盖指定章节起播、回到序幕、快进、续播、取消选章、从头播放、进度同步和下一集报价。两端合计按预期开播 6 次，无残留会话和席位。截图见 .local-data/apple/start-v16/。测试只连接本地模拟服务。
- .local-data/delivery/ 保存 WWP-Mac-0.16.app、同名 ZIP 和 SHA256SUMS。通用构建已验证临时签名、架构和 ZIP 内容，未公证。iOS 设备版仅编译未签名。原安装、0.15 恢复包和旧截图均保留，往期预览和构建列为归档候选。Android 0.15、Windows 0.14 仍在播放器内选章。

## 在线播放章节 · Mac、iPhone、iPad、Android 0.15 和 Windows 0.14

优先支持 Mac、iPhone、iPad、Android 手机和平板、Windows 桌面。当前没有 Apple TV 设备和用户需求，暂停 tvOS 功能开发与验收。

当所选片源的 metadata.chapters 有有效起点且播放器已取得时长时，顶部出现章节菜单。按起点排列，集号重复时保留第一条有效记录，忽略负数、缺失或超出片长的起点。菜单显示起始时间和标题，没有名称时显示集号。勾选项按最近的起点判断，容差 0.35 秒。点击章节在当前播放器内定位，沿用原来的线路、席位和整片时间轴，沿用原有续播保存门槛。这里只读取片库提供的章节，不从本地视频容器提取章节。

- 本机测试使用 apps/apple/test-online.mjs 和 24 秒样片，包含乱序、重复、无标题、越界和损坏的章节记录。MacChecks 流程由 node test-online.mjs --mac 启动，在 Apple Silicon 实测 AVPlayer 定位、进度和释放。iOS 设备 Release 仅作未签名编译。Android API 37 手机模拟器使用 fixture 包、--stream-check 服务与 python3 -B apps/native-tests/android_stream.py --capture --chapters。Windows 在 Mac 上执行 CatalogChecks 的 --episodes 和 win-x64 自包含发布，尚未验证 Windows 界面、系统解码或实机播放。Intel Mac、Android 平板和移动真机也待测。
- iPhone 18 Pro 与 iPad Pro 11 英寸模拟器通过 OnlineTests.testCatalog（TEST_RUNNER_WWP_SYNC_CHECK=1），菜单截图在 apple/chapters-v15/。合计按预期打开 6 次播放。Android 暂停后从第 2 秒跳至 11.5 秒，重开续播至结束，按预期打开 2 次播放。两组本地服务均无残留席位或会话。Android 交付包另行安装、冷启动并核对版本。未接入真实付费账号。
- 活跃构建与验收资料留在工作树 .local-data/ 下。delivery/ 保留 WWP-Mac-0.15.app 和同名 ZIP（通用、临时签名、未公证）、WWP-Android-0.15-debug.apk、WWP-Windows-x64-0.14.zip（未签名）及 SHA256SUMS。Windows 包已和 windows/v14/WWP 逐一比对 549 个文件。验收记录见 apple/*v15*.log、android/chapters-*、windows/*v14.log。已安装的应用和上轮交付保留作恢复对照，历史发布目录、日志、截图列为归档候选，未清理。

## 版本规格与本机索引验证 · Mac、iPhone、iPad、Android 0.14 和 Windows 0.13

详情页切换版本时显示片库提供的版本名、集号或集号范围、分辨率、动态范围、视频编码、音轨语言、字幕语言和文件大小。明确无字幕时忽略旧字幕列表，近似大小标注「约」。没有结构化资料时保留原始标签。Mac、iPhone、iPad 的版本弹窗还可按原名和规格搜索。选择、报价和进度按片源标识区分。音轨和字幕显示的是片库资料，实际可用轨道取决于播放源。Android 和 Windows 现在遵守明确清空的海报列表，避免重新显示已删除的旧海报。

### 复现与工作集

- Mac mini 使用 MacChecks --index 从标准输入读取本机 search-index.json，Windows 客户端逻辑在 Mac 用 dotnet run --project apps/native-tests/CatalogChecks.csproj -- --index 读取同一输入。两者均仅在本机解析，结果日志只输出汇总。Android 安装专用 fixture APK，选择测试模拟器，执行 python3 -B apps/native-tests/android_index.py <索引路径>。该工具仅传递匿名化版本技术字段、测试标题、替代标识和海报存在状态，使用测试包中的 IndexChecks 离线解析。三端均得到 5 条记录、9 个有规格的版本和 3 条有海报的记录。没有访问索引中保存的源地址，也没有验证线上播放。
- Mac 独立窗口实测切换版本、重新报价、返回和退出。iPhone、iPad 模拟器通过 OnlineTests.testSpecs，覆盖按 2160 搜索、切换版本、明确无字幕、缺少规格及不自动播放。MacChecks 播放与队列回归通过。Android API 37 手机模拟器实测版本弹窗，已修正下拉项文字被截断的问题。Android 和 Windows 测试每轮单独启动 node apps/apple/test-online.mjs --specs-check，确认 127.0.0.1 的 18567 端口就绪，运行 python3 -B apps/native-tests/android_specs.py --capture 或 CatalogChecks 的 --specs。结束后向服务发 SIGTERM 并核对退出码。此轮均为本地模拟账号。
- worktree 的 .local-data/delivery/ 保存 WWP-Mac-0.14.app、同名 ZIP（通用构建，临时签名未公证）、WWP-Android-0.14-debug.apk、WWP-Windows-x64-0.13.zip（自带运行库未签名）及 SHA256SUMS。Android 交付包另行安装并冷启动，Windows ZIP 的 549 个文件已与 windows/v13/WWP 逐一比对。Intel Mac、Windows 桌面、Android 平板和移动真机待测。iOS 设备构建未签名。
- 在 .local-data/ 下保留 apple/specs-v14/、apple/specs-mac-detail.png、apple/*v14*.log、android/specs-*.png、android/*14.log 和 windows/*13.log 供验收，保留已安装的旧应用与上版交付作恢复对照。早期构建、旧截图和预览程序列为归档候选，未清理。

## 推荐首页与综合评分 · Mac、iPhone、iPad、Android 0.13 和 Windows 0.12

Mac、iPhone 和 iPad 在推荐分区的「近期佳片」第一页至少有四部时，将首部作为精选展示。它沿用站点顺序，打开详情需要点击，进入首页不会申请播放或扣费。苹果端和 Android 海报支持两行片名及综合分，Windows 在列表中显示综合分。无评分时隐藏分数，缺图时仍可点击。详情展示综合分和各来源分数。

综合分对照 apps/web/src/cinema/composite-rating.ts。按网页顺序从 metadata.ratings、OMDb 评分数组、IMDb 与 Metascore 单值中取各来源首个有效候选。豆瓣、IMDb、烂番茄、Metacritic 权重分别为 13、27、25、35。只有 work.ratings 时详情仍展示来源，综合分沿用网页的输入范围。

### 离线对照与界面验收

- 在仓库根目录运行 node --import tsx apps/native-tests/rating-cases.mjs，输出 14 个对照用例。可追加本机 search-index.json 路径，仅提取评分用于本地测试。结果通过标准输入传给 .local-data/apple/MacChecks --ratings 或 dotnet run --project apps/native-tests/CatalogChecks.csproj -- --ratings。Android 使用生成器的 --jvm 格式，JDK 21 以本次 Gradle 的 compileDebugKotlin/classes 和 Kotlin stdlib 为类路径运行 apps/native-tests/RatingChecks.java。Windows 类路径使用分号，macOS 使用冒号。本次加入本机索引中的 5 条记录，各端 19 个结果均与网页版一致。未访问真实账号或线上片源。
- 测试片库使用 apps/native-tests/showcase.mjs 和内置样片。Mac mini 独立预览窗口验证首页和详情，MacChecks 另行回归播放、字幕和队列。iPhone 和 iPad 模拟器通过 OnlineTests.testShowcase，验证完整卡片点击、无评分和缺图详情。Android API 37 手机模拟器使用 fixture APK，单独启动 node apps/apple/test-online.mjs --showcase-check 后运行 python3 -B apps/native-tests/android_showcase.py --capture，退出时向服务发 SIGTERM 并核对会话清零。另行安装调试 APK 并冷启动。Windows 自带运行库的 x64 包交叉编译并逐一核对 549 个文件，Windows 界面和播放待实机验证。Intel Mac、Android 平板和移动真机待测。
- worktree 本机 .local-data/delivery/ 保存 WWP-Mac-0.13.app 和同名 ZIP（通用构建，本机临时签名，未公证）、WWP-Android-0.13-debug.apk、WWP-Windows-x64-0.12.zip（未签名）和 SHA256SUMS。iOS 设备构建未签名。当前验收文件位于 .local-data/ 下的 apple/spotlight-mac*.png、apple/showcase-v13/、apple/*v13*.log、android/showcase*、android/*13.log、windows/*12.log，Windows 发布目录为 windows/v12/WWP。保留原安装和上版交付作恢复对照，早期失败截图、旧预览程序和过往发布目录列为归档候选，未清理。

## 片库分区、排序与影片资料 · Mac、iPhone、iPad、Android 0.12 和 Windows 0.11

在线影视库提供推荐、电影、剧集、动画、少儿五个分区，以及近期佳片、最近更新、热门佳片、评价最高四种排序。使用已有的 /api/browse-assets 接口，换分区或排序从第一页开始。搜索始终查询全库，清空搜索返回原分区与排序。详情按资料可用性展示评分、地区、导演和主演。片库版本发生变化时替换旧列表，按新版本返回的偏移量继续加载。

### 回环验证与本机工作集

- Mac mini 上用 MacChecks 核对分区和排序参数、全库搜索、版本更新及后续分页，并通过原有播放和进度回归。另用独立 SwiftUI 预览窗口核对分区切换、打开详情、返回、退出及无遗留会话。截图在 apple/browse-mac.png 和 apple/browse-rich-detail.png，均为模拟资料。Mac 通用应用的 x86_64 架构未做 Intel 实机验证。
- iPhone 18 Pro 和 iPad Pro 11 英寸模拟器通过 OnlineTests.testBrowse。清除搜索后收起键盘。截图和日志在 apple/browse-final-v12/ 和 apple/ios-v12-browse.log。iOS 已生成未签名设备构建，真机待测。
- Android API 37 手机模拟器通过 android_browse.py，核对五个入口布局、电影分区、评分排序、包含加号的搜索、返回原分区、详情字段、重置后再次翻页及退出。另行安装调试 APK 并冷启动。截图在 android/browse-movies.png、android/browse-credits.png。平板和真机待测。
- Windows 的 .NET 10 CatalogChecks 在 Mac 验证浏览和选集逻辑。WPF 已交叉编译，发布目录 windows/v11/WWP 与 ZIP 中 549 个文件逐一对比通过。尚未在 Windows 实机操作界面或播放。
- 重跑 Android 或 Windows 浏览测试时，单独启动 node apps/apple/test-online.mjs --browse-check，监听 127.0.0.1 的 18567 端口。每轮运行一个客户端，结束后向服务发 SIGTERM 并检查退出码。Android 选择测试模拟器、安装 fixture APK，运行 python3 -B apps/native-tests/android_browse.py --capture。Windows 客户端逻辑运行 dotnet run --project apps/native-tests/CatalogChecks.csproj -- --browse。
- 本轮继续使用 worktree 内 .local-data/ 做增量编译与验证。delivery/ 内保存 WWP-Mac-0.12.app 和同名 ZIP（临时签名，未公证）、WWP-Android-0.12-debug.apk、WWP-Windows-x64-0.11.zip（自带运行库，未签名）及 SHA256SUMS。其余日志见 apple/*v12*.log、android/browse*.log 和 windows/*11.log。保留原安装和上一版交付用于恢复，旧版发布目录、早期截图和预览程序列为归档候选，未移动或删除。

## 前后选集和播放结束提示 · Apple 移动端、Mac、Android 0.11 和 Windows 0.10

详情页按站点返回的版本顺序切换，显示当前位置和总数，到达首尾后禁用对应方向。切换后保留所选线路，取消上一集的费用确认。Apple 端重新预估，Android 与 Windows 需点击「检查线路与费用」。版本列表可能包含特别篇，顺序以片库为准。

Mac、iPhone 和 iPad 播到片尾后，剧集有后续条目时显示「查看下一集」及名称。点击只切换选中项，仍须确认本集费用才会申请席位。中途退出不会显示该提示。Mac 播放栏增加当前集名。Android 和 Windows 本轮提供手动切换。

### 验证和本机文件

- Mac mini 的 MacChecks 覆盖乱序、首尾、已失效条目和单片，AVPlayer、字幕、队列、续播、片单回归通过。Mac 通用构建检查 arm64 和 x86_64 架构及临时签名，Intel 和 Mac 的片尾提示界面待实机操作验证。
- iPhone 18 Pro 和 iPad Pro 11 英寸模拟器通过 OnlineTests.testCatalog。检查手动切换、首尾禁用、续播、从头播放、片尾清除进度、查看下一集和重新报价。两台合计下一集报价 2 次、申请席位 0 次，测试结束时无会话和占用席位。iOS 设备构建未签名，真机待测。
- 在本机单独运行 node apps/apple/test-online.mjs --steps-check，监听 127.0.0.1 的 18567 端口。每轮运行一个客户端，结束时向测试服务发 SIGTERM 并核对退出码。Android API 37 模拟器安装 fixture APK 后，运行 python3 -B apps/native-tests/android_catalog.py --steps，验证两次换集均撤掉旧报价。另行安装调试 APK 并冷启动通过，平板和真机待测。
- Windows 在 Mac 上运行 dotnet run --project apps/native-tests/CatalogChecks.csproj -- --steps，核对选择相邻集和返回时的测试报价依次为 2、7、2。--episodes 回归和 WPF x64 交叉编译通过。尚未在 Windows 上操作界面或播放。
- 开发工作集继续保留在 worktree 的 .local-data/。delivery/ 下有 WWP-Mac-0.11.app 和同名 ZIP（未公证）、WWP-Android-0.11-debug.apk、WWP-Windows-x64-0.10.zip（自带运行库、未签名）和 SHA256SUMS。验证文件在 apple/*v11*.log、apple/steps-v11/、android/steps* 和 windows/*10.log，Windows 发布目录为 windows/v10/WWP。保留上版交付和现有安装用于恢复，历史构建和诊断文件列为归档候选，未清理。

## 在线海报与返回位置 · Mac、iPhone、iPad、Android 0.10 和 Windows 0.9

优先支持 Mac、iPhone、iPad、Android 手机和平板与 Windows 桌面端。保留已有 Apple TV 工程，等有设备和用户需求再安排专项开发与验收。

- Apple 端在片库海报左下角显示最近一次观看的进度。剧集取最近播放的那一集。每次登录独立复用缩略图，列表、片单和详情可共用请求。ImageIO 在后台生成最长边 840 像素的缩略图，NSCache 的成本上限设为 16 MiB，最多 64 项。Azure 备用图片请求仍不携带登录 Cookie。
- Android 片库与在线片单按可用宽度排列海报，复用屏幕内的行，缺图时显示片名开头。点进详情再返回时保留原位置。切换列表容器时重置页头布局参数，修复从底部返回时的闪退。后台缩小图片，按解码后的内存占用缓存最多 16 MiB。
- Windows 片库和片单显示海报，离屏或换行时取消旧请求。详情复用原图字节，缓存最多 64 张、16 MiB。Android 和 Windows 仅加载同站海报，退出后清除缓存。

### 回环验证与交付

- Mac mini 上运行 MacChecks，并发读取同一张海报再打开详情只请求一次。AVPlayer、字幕、队列、续播及片单回归通过。Release 同时包含 arm64 和 x86_64，Intel 待实机验证。iPhone 18 Pro 和 iPad Pro 11 英寸模拟器均通过 OnlineTests.testCatalog，覆盖进度同步、播放和退出。截图 apple/posters-v10/iPhone.png 和 iPad.png 可见海报进度角标。结束时无残留会话或播放席位。iOS 已生成未签名的设备构建，真机待测。
- Android API 37 手机模拟器通过 android_posters.py、android_catalog.py 和 android_shelf.py。海报测试分页显示 16 部影片，滚到最后一排进入详情再返回，核对原位置和退出。三张有效图片各请求一次，404 允许重试。调试 APK 已另行安装并冷启动。平板和真机待测。
- Windows 在 Mac 上用 .NET 10 运行 CatalogChecks 的 --posters、--episodes，验证并发复用、缺图、退出后重新获取和选集。WPF 已交叉编译，自带运行库的 x64 ZIP 共 549 个文件，与发布目录逐一比对。Windows 界面和播放仍需实机验证。
- 新的海报用例需单独启动 node apps/apple/test-online.mjs --poster-check，确认监听 127.0.0.1 的 18567 端口。每轮只运行一个客户端用例，结束后向服务发 SIGTERM 并检查请求统计和退出码。Android 选择测试模拟器与 fixture APK，运行 python3 -B apps/native-tests/android_posters.py --capture。Windows 客户端逻辑用 dotnet run --project apps/native-tests/CatalogChecks.csproj -- --posters。以上测试均使用本机样片及模拟账号。

本轮继续在 worktree 的 .local-data/ 保留增量构建、验证和恢复所需文件。delivery/ 下为 WWP-Mac-0.10.app 和同名 ZIP（本机临时签名，未公证）、WWP-Android-0.10-debug.apk、WWP-Windows-x64-0.9.zip（未签名）及 SHA256SUMS。保留原安装与上一版交付。apple/mac-v10*.log、apple/ios-v10*.log、android/*10.log、android/poster-grid.png、android/poster-bottom.png 和 windows/*9.log 供验收，windows/v9/WWP 为当前 Windows 发布目录。更早的发布目录、测试截图和日志列为归档候选，未移动或删除。

## Android 0.9 和 Windows 0.8 自动同步

在在线影片详情中选择「开启自动同步」，确认后对当前站点的当前会员账号生效，默认关闭。打开详情时，客户端读取一次站点快照，合并当前作品的剧集。退出播放后同步刚保存的进度，播完后清除对应记录。每次合并最多写入一次，包含片名、剧集、片源标识、线路、时长和已看秒数。其他作品保留原有顺序，整个站点账号保留最近 50 条。未启用时仍可手动比较、采用或上传本集进度。本地片库不参与。

两端分别在本机保存上次成功同步的时间、时长和线路。双方都改过同一集时，不覆盖任一方，进入「比较本集进度」选择。旧进度缺少时长时需重新播放后才能上传。上传失败保留本机变更，下次打开这部影片时重试。站点尚未部署新接口时可关闭自动同步，继续使用本机进度。Windows 在释放媒体和播放席位后同步。Android 详情页将海报和片名并排，切换剧集时更新进度条，简介放在播放操作下方。

### 复测与交付

沿用下节的 API、Swift 和 .NET 复测命令。Windows 与 Swift 之间双向读取进度，Windows 验证开关、账号隔离、双方修改同一集、片尾删除、HTTP 503 保留本机进度及重试。Windows 使用 .NET 10 在 Mac 交叉构建，未在 Windows 上运行 WPF 界面。

Android 手机模拟器先安装 fixture APK。正常测试用 `TEST_RUNNER_WWP_SYNC_CHECK=auto node --import tsx apps/apple/test-online.mjs --stream-check` 启动独立服务，另一个终端执行 `python3 -B apps/native-tests/android_stream.py --auto`。故障测试用新的服务，把环境值换为 retry，脚本选项改为 `--retry --capture`。该模式向客户端提供 2 秒的国际线路记录，让第一次上传返回 HTTP 503，验证站点与本机仍保留各自记录。再次打开影片，核对重试后两端一致。服务退出时检查中途上传和片尾清除两次写入，记录数须依次为 1 和 0。测试仅使用回环服务，无真实扣费。

当前交付与验证均在 worktree 的 .local-data/。delivery/ 保存 WWP-Android-0.9-debug.apk、WWP-Windows-x64-0.8.zip 和 SHA256SUMS。Android 是调试签名，Windows 是自带运行库、未签名的 x64 预览包。windows/v8/WWP 为当前发布目录，ZIP 中 549 个文件与该目录逐一比对。sync/auto-cross.log、sync/auto-api.log、windows/episodes-v8.log、windows/publish-v8.log 保留跨端检查、接口和构建结果。android/ 保留 detail-v9.log、auto-test9.log、auto-server9.log、final-test9.log 和 final-server9.log。故障模拟时，sync-interrupted.png 显示本机 14 秒、站点 2 秒。再次打开详情后，sync-restored.png 显示两端均为 14 秒，sync-detail.png 展示选集与进度。Android 0.8、Windows 0.7 保留作回退版本，旧诊断日志和 retry-shot 系列截图为归档候选，本轮未清理。

## 会员跨设备进度 · Mac 0.9、iOS、Android 0.8、Windows 0.7

本轮在 feat/native-app 实现客户端和 API，尚未合并、发布或连接真实站点。需要同一站点、同一可播放会员和支持 `/api/member/progress` 的后端。旧站点仍可使用本机记录。片单、播放席位、扣费和观看进度分开处理。同步不会申请播放授权，本地文件和样片不上传。

- Mac、iPhone、iPad 在在线影视库搜索框下开启同步。默认关闭。首次确认后合并本机与站点最近 50 条，登录、退出在线播放和清除记录时同步，也可点「立即同步」拉取其他设备的更改。不同片源按共同基线合并。同一集两端都变更时，列出冲突项，可统一保留本机或使用站点，选择后再核对版本。关闭同步会停止交换，已存在站点的记录仍保留。同步失败保留本机进度，下一次同步再尝试。没有后台轮询。
- Windows 和 Android 在详情中选集后点「比较本集进度」，按需采用站点进度或上传当前集，操作仅针对该集。旧版本未记录时长，需要播放后才能上传。新版本仍能读取旧进度。采用站点进度会使先前的费用确认失效。两端目前不自动上传，也不自动删除站点记录。
- 后端复用会员文档存储和站点登录、Origin、CSRF 检查，记录使用独立命名空间。GET 返回 revision、entries，POST 仅接受当前版本的完整快照，存储层再次用 ETag 校验，冲突返回 409。记录只含片源与作品标识、片名、集名、线路、秒数和时长。每份最多 50 条，请求体上限 512 KiB。此接口不负责发放媒体访问权限。

### 本地复测

在仓库根目录准备 API 工作区依赖后运行以下检查。Apple 测试需要 Xcode，Windows 客户端逻辑可用 .NET 10 SDK 在 Mac 上运行。

```sh
pnpm --filter @wwpdw/api typecheck
node --import tsx --test apps/api/src/member-progress.test.ts apps/api/src/member-collection*.test.ts
dotnet build apps/native-tests/CatalogChecks.csproj
mkdir -p .local-data/sync
(cd apps/apple && xcrun swiftc -DWWP_LOCAL_TESTS -parse-as-library WWP/{Library,MacFiles,MacPlayback,MacQueue,MacSubtitles,SubtitleTrack,MemberShelf,OnlineLibrary,PlaybackAPI,ProgressSync,Player,Service,Streaming}.swift ProgressChecks.swift -o ../../.local-data/sync/ProgressChecks)
node --import tsx apps/native-tests/progress-server.mjs .local-data/sync/ProgressChecks --windows
```

省略 --windows 可单独验证两个 Swift 会话。在 apps/apple 下用 `TEST_RUNNER_WWP_SYNC_CHECK=1 node --import tsx test-online.mjs -destination 'platform=iOS Simulator,name=iPhone 18 Pro' -only-testing:WWPUITests/OnlineTests/testCatalog` 复测 Apple 播放和同步。Android 依照下文准备 fixture APK 和 adb，仓库根目录执行 `TEST_RUNNER_WWP_SYNC_CHECK=1 node --import tsx apps/apple/test-online.mjs --stream-check`，另一终端运行 `python3 -B apps/native-tests/android_stream.py --sync`。Windows PowerShell 可先设置 `$env:TEST_RUNNER_WWP_SYNC_CHECK='1'`，使用 py -3 替代 python3。测试用临时目录和回环服务，完成时关闭服务核对统计。

### 交付与验收

本机 .local-data/delivery/ 保存 WWP-Mac-0.9.app、同名 ZIP、WWP-Android-0.8-debug.apk、WWP-Windows-x64-0.7.zip 和 SHA256SUMS。沿用本机临时签名、Android 调试签名、Windows 自带运行库未签名预览包。原安装与上一版保留。以下路径相对 .local-data/。

- sync/ 存放 API 类型与测试日志、双客户端检查程序、cross.log 和 ui/ 截图。14 个 API 与片单用例通过。使用真实进度处理器与本机文档存储，登录由回环服务模拟。Swift 发送 12.25 秒国际线路，C# 读取后改成 14.5 秒国内线路，Swift 两个会话均读回。另测拒绝旧版本、并发修改、冲突选择过期、删除、退出和账号隔离。未验证生产登录链路与 Azure Blob。
- apple/ 保留 mac-v9.log、mac-v9-checks.log、ios-v9-release.log 与 ios-v9-sync.log。Mac 通用构建及 Apple Silicon 本机逻辑检查通过。iOS 未签名构建通过。iPhone、iPad 模拟器分别验证开启、播放、退出同步、恢复、重播、片尾清除和关闭同步，站点记录数均为 1、1、0。
- windows/v7/WWP 为交叉构建目录。episodes-v7.log 与 publish-v7.log 记录兼容性测试与构建。ZIP 内 549 个文件逐一核对。未在 Windows 桌面实测 WPF。
- android/ 保存 sync-v8.log、sync-test8.log 和 sync-server8.log。API 37 手机模拟器验证上传、续播至片尾、本机记录清空后采用站点进度并重新检查费用。2 次授权、4 次释放、0 残留。交付 APK 验签和冷启动通过。测试结束后关闭模拟器、临时服务和专用 ADB。未验证实体移动设备或 Intel Mac。旧构建日志和诊断截图列为归档候选，未移动或清理。

## 在线选集与续播 · Mac 0.8、iPhone 和 iPad、Android 0.7、Windows 0.6

从片库或片单打开详情时，按本机未看完的片源恢复最近的剧集和线路。剧集按片源标识匹配，支持顺序变化。费用仍需逐次核对并确认。选择从头播放本身不会删除进度，实际播放后才更新。各站点、账号分别记录，暂未跨设备同步。

Mac、iPhone、iPad 支持搜索剧集名、查看各集已看时间和切换「从头播放」。iOS 将片名与封面并排，剧情放到播放操作下方。Android 在检查费用后提供续播与从头播放两个按钮，旧记录没有时间与线路时优先第一条有进度的剧集和国内线路。Windows 读取旧版单行秒数，以文件修改时间排序。新写入的 .position 在第二行记录线路，退回旧版时旧程序无法读取双行进度。

交付物在本机 `.local-data/delivery/`，均已核对 SHA256SUMS。Mac 为 WWP-Mac-0.8.app 和同名 ZIP，含 arm64、x86_64，临时签名未公证。Android 为 WWP-Android-0.7-debug.apk，Windows 为自带运行库的 WWP-Windows-x64-0.6.zip，解压运行 WWP/WWP.exe。保留各平台上一版作恢复对照。Mac 已安装的版本未替换。

- Apple Silicon Mac 上用独立的本机服务和 SwiftUI 测试程序检查 11 集列表、重排、续播、从头播放按钮和切换至不可用线路。MacChecks 验证实际 AVPlayer 与本机服务的交互。iPhone 18 Pro 与 iPad Pro 11 英寸模拟器执行 OnlineTests，调整布局后复跑 testCatalog，覆盖查找、改选、恢复、从头起播、片尾清除、续期和退出。最终两台共 6 次授权、10 次释放、0 残留。iOS 未签名 Release 构建通过。本地材料在 .local-data/apple/ 的 episodes-v8/、mac-v8.log、episode-checks.log、ios-v8-tests.log、ios-v8-final.log、ios-v8-release.log，最终截图在 episodes-v8/screens/。
- Android API 37 手机模拟器用 fixture APK 与 --stream-check 服务执行 `python3 -B apps/native-tests/android_stream.py --restart`，从列表重进恢复 12 秒、第一集和国际线路，确认扣费并从头播放至结束。2 次授权、4 次释放、0 残留。交付 APK 另验签并冷启动。材料在 .local-data/android/ 的 episodes-v7.log、episodes-v7.png、episodes-test7.log 和 episodes-server7.log。
- Windows 在 Mac 上用 .NET 10 交叉构建，ZIP 的 549 个文件逐一对比一致。在仓库根目录运行 `dotnet run --project apps/native-tests/CatalogChecks.csproj -- --episodes` 验证旧记录、重排、线路、隔离、重播和片尾清除。另启动 --stream-check 服务运行 --stream 用例，验证票据和媒体范围读取。材料在 .local-data/windows/ 的 v6/WWP、episodes-v6.log、publish-v6.log、stream-v6.log 和 stream-server-v6.log。
- 测试使用回环服务，无真实站点或扣费。未在实体移动设备、Intel Mac 或 Windows 桌面验收。测试模拟器与专用 ADB 已关闭。旧版诊断日志和截图留作归档候选，未移动或清理。

## Mac 0.7 本地播放列表

在「我的影片」、本机收藏、继续观看或本地样片里开始播放时，播放器会记住当时的筛选结果和顺序。多部影片时，点顶部的序号打开播放列表，按 P 或 N 切换。每部影片单独续播，切换时重置字幕偏移并重新寻找同名字幕。样片可从字幕菜单手动开启双语字幕。自动连播默认关闭，只在当前播放窗口有效，播完最后一部即停止。在线影片仍需逐部确认。

本机交付位于 `.local-data/delivery/WWP-Mac-0.7.app` 和同名 ZIP，SHA256SUMS 记录压缩包校验值。通用二进制含 arm64 和 x86_64，使用本机临时签名，未公证。保留 0.6 和原安装版本。构建与验证复用本机 `.local-data/apple/` 的 mac、device 和 MacChecks，日志为 mac-v7.log、ios-v7.log 和 queue-checks.log。queue-v7/ 保存独立样片、启动脚本及截图，final.png 为最终界面。旧版测试截图与日志可待归档，本轮未清理。

Apple Silicon Mac 实测三部影片之间切换、续播、自动进入下一部、不同字幕切换和无字幕时清屏。MacChecks 另测默认不连播、列表边界、末尾停止、过期通知、损坏文件恢复及取消加载。回环服务验证结束后活动会话为零。ZIP 逐文件与应用比对一致。iOS 通过未签名 Release 构建，本轮未在 iOS 设备或 Intel Mac 运行。

## Android 0.6 与 Windows x64 0.5 外挂字幕

交付目录为 `.local-data/delivery/`，使用 `WWP-Android-0.6-debug.apk` 和 `WWP-Windows-x64-0.5.zip`，校验值保存在 SHA256SUMS。Android 是调试签名，Windows 为自带运行库的未签名预览包，解压后启动 WWP.exe。保留 Android 0.5 和 Windows 0.4 用于对照。

两个客户端的本地和在线播放都增加「字幕」菜单。三部样片共用 apps/apple/WWP 下的双语 SRT，可点「样片双语字幕」开启。支持外部 SRT 和 WebVTT 纯文本、多行、重叠对白、开关、提前或延后半秒及复位。建议使用 UTF-8 或带 BOM 的 UTF-16。为了限制误选大型影片时的内存用量，字幕上限为 8 MiB。仅在当前播放器保留字幕和偏移，不上传文件。Windows 会先找本机影片旁同名 .srt，再找 .vtt。

Android 通过系统文档选择器取得临时读取权限。选文件时暂停，返回时恢复先前的播放状态。普通切到后台仍退出在线播放，因选择器暂离时最多保留 90 秒，再回到详情页重新核对费用。复测时将 `apps/native-tests/WWPCaptionProbe67.vtt` 放入专用手机模拟器的 Download 并确保在系统文件选择器最近项目中可见。选择 API 37 竖屏模拟器并安装 fixture 包，执行 `python3 -B apps/native-tests/android_captions.py`，Windows 可用 py -3 替代 python3。另按下文启动 --hls-check 或 --stream-check 服务，运行 `python3 -B apps/native-tests/android_stream.py --captions`。追加 `--picker-timeout` 可覆盖长时间停留文件选择器、释放后从进度恢复的情形。每轮需独立启动服务。

Windows 字幕解析测试在仓库根目录执行 `dotnet run --project apps/native-tests/CatalogChecks.csproj -- --captions`。在 Mac 上用 .NET 10 SDK 交叉构建 Windows x64，实际 C# 解析器已验证 SRT、WebVTT、UTF-16、重叠、回退、时间偏移、同名文件和错误时间轴。ZIP 内 549 个文件与构建目录逐一比对，10 份媒体和字幕与源文件一致。尚未在 Windows 实测 WPF 字幕显示、选择器或系统解码。当前本地构建在 `.local-data/windows/v5/WWP`，发布日志为 `.local-data/windows/publish-v5.log`。

Android API 37 手机模拟器验证交付 APK 冷启动、双语字幕和横竖屏跳转。独立 fixture 包验证字幕偏移、关开、取消选择及系统 DocumentsUI 导入。HLS 回环测试导入 WebVTT 后保持原来的暂停位置，7 段媒体、2 次授权、4 次释放。MP4 回环另测超过 90 秒自动退出并重新确认费用后续播。两轮均无残留席位或会话。未使用真实站点、实体手机或平板。模拟器和专用 ADB 已关闭。

Android 的解析器检查可在编译 debug 之后用 JDK 21 执行 `java --class-path "<编译后的 Kotlin classes 目录><分隔符><Kotlin 标准库 jar>" apps/native-tests/SubtitleChecks.java`，macOS 使用冒号分隔，Windows 使用分号。检查 UTF-16、时间边界、重叠、回退、无效输入及文件大小限制。构建与验证日志位于 `.local-data/android/` 的 captions-final.log 和 captions-timeout.log，交付版截图为 v6-delivery.png、v6-delivery-landscape.png，测试版 HLS 截图为 sub-v6-hls.png。Windows 回环与 FFmpeg 解码回归日志为 `.local-data/windows/stream-v5.log`。旧预览包、过程截图与诊断日志保留为后续归档候选。

## Android 0.5 在线片单

交付包为 `.local-data/delivery/WWP-Android-0.5-debug.apk`。已核对版本、调试签名、SHA256SUMS、明文 HTTP 限制与测试地址隔离。0.4 保留供回退对照。交付 APK 冷启动后播放本地样片，见 `.local-data/android/local-v5.png`。独立 fixture APK 通过 HLS 回归，读取 7 段、2 次播放授权、1 次排队取消、1 次续期、4 次票据释放，无残留会话或席位。

会员和管理员登录后，可从「在线片单」按片名搜索或切换全部、想看、在看、看过。每次从影视库进入片单都会重新读取，也可手动刷新。首次打开影片详情，点「标记观看状态」获取片单，随后可选择状态。剧集支持「在看」。再点带勾的状态可移除条目。返回时保留片单筛选和影视库已加载的分页。片单仅缓存在当前会话，主动退出或登录过期时清除。遇到版本冲突会拉取新状态，等待用户重新选择。浏览账号也可管理片单，操作片单不会申请播放席位。

复测使用下文的独立 fixture APK 与专用 Android 模拟器。在仓库根目录执行 `node apps/apple/test-online.mjs --shelf-check`，另一个终端运行 `python3 -B apps/native-tests/android_shelf.py`，Windows 可用 `py -3 -B apps/native-tests/android_shelf.py`。脚本结束后按 Ctrl+C 停止服务。检查冲突次数为 1、最终版本为 4、剩余会话和播放席位为零。每轮重启本机测试服务。

在 Mac 上使用 Android API 37 手机模拟器验证了标记、其他设备改为在看后的冲突刷新、筛选、搜索、改标、移除、分页保留和重新登录隔离。截图见 `.local-data/android/shelf-v5-list.png` 和 `.local-data/android/shelf-v5-update.png`。构建记录在 `.local-data/android/shelf-build.log`，模拟器记录在 `.local-data/android/emulator-v5.log`。历史测试截图与诊断日志保留为归档候选。未在实体手机、平板或生产账号验证。

## Android 0.4 分段播放

交付包为 .local-data/delivery/WWP-Android-0.4-debug.apk。0.3 仍保留供对照。已核对版本、APK 调试签名、清单的 HTTPS 限制和测试地址隔离。依赖 Media3 的 media3-exoplayer-hls 1.11.1，首次构建可能需从 Google Maven 下载。播放流程同 0.3，增加对 WWP 本站 /api/hls/ 下 index.m3u8、init.mp4 及 segment-00000.m4s 命名的 fMP4 点播切片支持。客户端使用授权时的同站路径和签名查询参数获取片段，交给播放器的是不含签名的内部地址。不支持任意第三方播放列表、直播或加密密钥引用。

从仓库根目录执行 `python3 apps/native-tests/prepare_hls.py`，Windows 可使用 py -3。需要带 libx264 的 FFmpeg。该工具在 .local-data/android/hls-vod/ 创建或验证本地七段测试素材。启动 `node apps/apple/test-online.mjs --hls-check` 后，用 0.4 的独立 fixture 包执行下文 android_stream.py。检查服务结束统计中有七段、两次播放授权、四次票据释放、一次排队取消和至少一次续期，且无剩余会话和席位。Android API 37 手机模拟器已通过 HLS 和普通 MP4 两轮完整回归，已安装交付包实测本地播放。空目录重新生成的七段测试素材与验收文件逐字节一致。跳转后截图见 .local-data/android/hls-seek.png。早期 hls/ 目录和界面检查截图留作归档候选。尚未在实体 Android 设备或生产站点验证。

## Windows x64 0.4 在线片单与从头播放

解压 `.local-data/delivery/WWP-Windows-x64-0.4.zip`，在 WWP 文件夹中运行 WWP.exe。包内含 .NET 运行库，未做发行签名。0.3 压缩包和原构建目录保留用于回退。0.4 的构建目录为 `.local-data/windows/v4/WWP`，可用下文 Windows 构建命令将输出路径改为此目录重建。校验文件为交付目录中的 SHA256SUMS。

会员和管理员可从在线影视库进入「在线片单」，输入片名即时筛选，也可以选择想看、在看、看过或手动刷新。影视库的分页与搜索单独保留。在详情页点「标记观看状态」读取片单，再点对应按钮进行标记。剧集支持「在看」。再点选中项会移除该条。遇到版本冲突时先刷新，等待用户核对。保存请求中断时先重新读取再操作。详情返回 404 时保留片单中的信息和标记操作，隐藏播放选项。退出和登录过期清除片单缓存。

在线检查费用后，有进度的片源可选择续播或从头播放，两种操作都需明确确认费用。排队、取消或打开媒体失败时不会因选择从头播放而预先清除旧进度。若片源已缩短至原进度之前，播放器从头开始。

片单复测需单独启动 `node apps/apple/test-online.mjs --shelf-check`，另一终端运行 `dotnet run --project apps/native-tests/CatalogChecks.csproj -- --shelf`，结束后按 Ctrl+C 关闭测试服务。播放复测使用下节的独立服务。两者均使用本机模拟账号。

在 Apple Silicon Mac 上交叉构建 x64 版，通过 C# 客户端的片单、404、跨设备冲突、过期与退出、从头播放起点、续播位置和短片源检查。两轮均无剩余会话或席位。FFmpeg 在 0 秒和 12 秒的解码结果与原片一致。ZIP 的 546 个文件与构建结果一致，7 份素材与源文件一致。构建和验收日志位于 `.local-data/windows/` 下的 publish-v4.log、shelf-v4.log 和 play-v4.log。历史日志及旧版 ZIP 为以后归档候选。尚未在 Windows 实测 WPF 交互和系统播放器，未使用生产账号。

## Windows x64 0.3 在线播放

解压 .local-data/delivery/WWP-Windows-x64-0.3.zip 后运行 WWP.exe。选择在线影视库，登录后点选影片、版本与线路，再检查费用。只有明确确认后才申请播放席位。排队时可取消，获得席位后再次核对费用及余额，变化时停止。已经提交播放请求后如果连接中断，先核对账号记录。客户端不会自动重试申请。仅可浏览的账号不显示播放控件。

播放使用系统 MediaElement。窗口支持空格播放暂停、左右跳转十秒、F 或 F11 全屏、Esc 返回。进度保存在 %LOCALAPPDATA%/WWP/Online 下，文件名按站点、会员和片源标识计算摘要，内容仅为秒数。无稳定会员标识时不持久化。窗口关闭后释放席位，观看过程中每 20 秒续期。仅支持系统可以直接解码的单文件媒体，未支持 HLS。

WPF 播放器不直接处理会员会话。每次播放在本机回环地址启动一个临时 Kestrel 服务，仅接受该次随机路径的 GET 和 HEAD，转发媒体范围读取请求。同站 /api/media/ 通过登录会话读取，外部 HTTPS 签名地址使用独立无 Cookie 客户端。仅将回环地址交给播放器，关闭窗口时取消读取、停止监听、释放席位。应用包包含 .NET 10、Windows Desktop 和 ASP.NET Core 运行库。之前的 0.2 包保留作恢复副本。构建日志见 .local-data/windows/publish.log。

已在 Mac 交叉构建并检查 ZIP 内容。使用本机模拟服务和实际 C# 客户端验证排队取消、费用变化拦截、票据续期、两次授权、四次释放、进度恢复与清除、退出后停止监听。FFmpeg 通过临时地址从第 0 秒和第 12 秒分别解码 12 帧并逐帧对照原文件。未实测 Windows 系统上的 WPF 界面、系统播放器、真实片源或扣费。

从仓库根目录在一个终端启动 `node apps/apple/test-online.mjs --stream-check`，另一个终端运行 `dotnet run --project apps/native-tests/CatalogChecks.csproj -- --stream --decode`。若测试机没有 FFmpeg，可省略 --decode，此时只比较媒体字节。关闭服务后核对剩余会话和票据均为零。

## Android 0.3 在线播放

登录后进入影片详情，选择剧集及国内或国际线路，点击「检查线路与费用」。可播放时显示费用，点确认后才申请席位。取消排队会释放票据。客户端在获得席位后再次核对片源、线路、费用及余额，变化时中止，需重新确认。播放过程中每 20 秒刷新有票据的席位，退出、切到后台、播放结束或发生错误时停止播放并尝试释放票据。若提交授权请求后连接中断，不能由客户端判断扣费结果，请先核对账号记录。

当前针对可直接读取的单文件媒体，支持按字节范围跳转。仅对本站 /api/media/ 请求附带该站会话，外部 HTTPS 签名地址不附带站点 Cookie，不跟随媒体重定向。播放器解码回退复用同一授权。HLS 分段流暂未接入，真实片源兼容性和实际费用未验证。会员进度按站点、会员和片源标识的摘要保存在设备上，不存储签名地址。回到同一集检查费用后可续看，片尾清除进度。没有稳定会员标识时不落盘。没有跨设备同步。

测试使用下文的独立 fixture APK 和竖屏手机模拟器。停止其他使用 18567 端口的本项目测试后运行 `node apps/apple/test-online.mjs --stream-check`，另一终端执行 `python3 -B apps/native-tests/android_stream.py`，Windows 可用 `py -3 -B apps/native-tests/android_stream.py`。每轮使用新启动的服务。测试完成后按 Ctrl+C 停止服务，核对授权、释放、续期、范围读取及会话清理计数。

本轮交付 .local-data/delivery/WWP-Android-0.3-debug.apk，保留 0.2，校验值见 SHA256SUMS。已验证调试签名、包内无回环测试地址、禁用明文 HTTP。使用 API 37 竖屏手机模拟器和本机回环样片，四次准入依次验证排队取消、费用变化拦截、快进并暂停续期、退出后续播到片尾。仅发出两次授权，续期一次，释放四张票据，无剩余票据和登录会话。交付 APK 冷启动后保留本地样片 00:12 的进度。空格切换播放，左右键跳转十秒。未测试实体 Android 设备。

验证材料保留于 .local-data/android/，包括 catalog-build.log、stream12.png（模拟费用）、stream13.png（跳转后）、stream15.png（续播）、local-v3.png 和 local-v3-home.png。早期调试截图为后续归档候选。模拟器运行在只读临时实例中，已随测试服务一同关闭。

## Android 和 Windows 在线片库 0.2

Android 首页和 Windows 侧栏均有「在线影视库」。选择家庭站或云端站，用邮箱和密码登录，使用通行码时留空邮箱。切换站点会清除输入。支持分页浏览、搜索、海报、剧情与版本列表。海报只读取同站 /api/posters/ 资源。暂未接入播放准入、在线扣费和串流，仍可在本地片库播放样片和本机文件。

网络会话独立保存在内存中，登录后核验身份，写请求带站点 Origin，退出请求附 CSRF。收到 401 后清除会话。返回本地片库或关闭在线窗口时尝试退出，网络中断或进程被终止时可能无法通知服务器。两端不保存账号密码。交付包只提供两个 HTTPS 站点，不能通过界面传入其他服务器。

交付目录 .local-data/delivery/ 中的 WWP-Android-0.2-debug.apk 为调试签名安装包，WWP-Windows-x64-0.2.zip 包含运行库和 WWP.exe，解压整个目录后运行。SHA256SUMS 同目录。保留旧版 0.1 用于对照，Android 降级可能需要卸载，卸载会清除应用数据。构建日志见 .local-data/android/catalog-build.log 和 .local-data/windows/publish.log。Windows 在 Mac 上交叉构建，尚未验证 Windows 实机界面和播放。

### 本机接口回归

在仓库根目录运行 `node apps/apple/test-online.mjs --catalog-only`，回环服务监听 127.0.0.1 的 18567 端口，使用随机会话和测试样片。另一个终端执行以下步骤，结束后按 Ctrl+C 关闭服务并检查剩余会话数。不要对真实账号执行这些测试。

1. 安装 .NET 10 SDK 后执行 `dotnet run --project apps/native-tests/CatalogChecks.csproj`。测试项目直接编译 Windows 客户端使用的 CatalogClient.cs，只有测试项目允许回环地址。
2. 在 apps/android 下用 `./gradlew :app:assembleFixture` 或 Windows 的 `gradlew.bat :app:assembleFixture` 构建独立测试包。选择专用 Android 模拟器，设置 ANDROID_SERIAL 为它在 adb devices 中的标识。确保 adb 在 PATH 中，运行 `adb install -r app/build/outputs/apk/fixture/app-fixture.apk`。回到仓库根目录运行 `python3 apps/native-tests/android_catalog.py`，Windows 可用 `py -3 apps/native-tests/android_catalog.py`。脚本只重启带 .fixture 后缀的测试应用，使用 adb reverse 并在结束时移除本次映射。测试包只允许访问回环服务，禁止用作交付物。

本轮用同一回环服务通过了 .NET 10 的 CatalogChecks 和 API 37 手机上 android_catalog.py 的界面检查。覆盖通行码、邮箱、会话过期、版本分页、a+b 搜索、详情、剧集、退出。服务器确认读取海报，关闭时无剩余会话或播放请求。另在模拟器安装交付 APK，切换站点后验证已清空凭据，未提交线上登录。截图在 .local-data/android/ 的 cloud-v2.png、paged-v2.png、detail-v2.png、search-v2.png。模拟器使用只读临时实例，结束后已关闭。

这台 Mac 的 ADB 37.0.1 曾在 mDNS 网络发现时中断。复测仅为独立模拟器测试进程设置 ADB_MDNS=0 和 ADB_SERVER_SOCKET=tcp:localhost:5052，使用完毕后停止该专用服务。不要停止其他开发任务使用的 ADB 服务。

## 2026-12-14 新增平台

三端共用 apps/apple/WWP 的三部 H.264 样片及封面。Android 和 Windows 在构建时复制素材，需保留相邻的 Apple 目录。两端 0.1 只支持本地片库，未接入账号或在线服务。

### Apple TV（暂缓，以下为已有验证记录）

用 Xcode 27 打开 apps/apple/WWP.xcodeproj，选择 WWPTV 和 Apple TV 模拟器，运行或按 Cmd+U 测试。遥控器移动焦点切换主视觉，选择播放，菜单键返回。在线影视库复用 Apple 登录和片库代码。tvOS 27 模拟器通过 TelevisionTests.testRemote，覆盖切换影片、选择播放、返回后显示进度、切换到登录页。tvOS 设备目标仅通过未签名 Release 编译，未验证真机及线上播放。本轮同时回归了 iOS 模拟器与 Apple Silicon Mac 的 Release 构建，未替换已安装的 Mac 预览版。

### Android 手机

在 apps/android 下使用 JDK 21、Android SDK 37 和 Gradle Wrapper，macOS 运行 `./gradlew :app:assembleDebug`，Windows 运行 `gradlew.bat :app:assembleDebug`。从 app/build/outputs/apk/debug/app-debug.apk 获取调试包。最低 Android 9。通过系统文档选择器取得单个影片的持久读取权限，移除时释放权限并清除该片记录。

API 37 手机模拟器验证安装、片名搜索空结果、导入、收藏筛选、移除、横屏收起控件、快进与重启续播。移除后核对原文件 SHA-256 一致。模拟器默认 H.264 解码器失败时，Media3 可重试一次软件解码。未验证平板、物理设备和音频输出。

### Windows x64

在仓库根目录使用 .NET 10 SDK 运行下列命令。

```sh
dotnet publish apps/windows/WWP.csproj -c Release -r win-x64 --self-contained true -o .local-data/windows/WWP
```

解压整个目录后启动 WWP.exe。片库支持拖入本机影片、搜索、收藏和继续观看，记录位于 `%LOCALAPPDATA%/WWP/library.json`。播放时空格暂停或继续，左右键跳转十秒，F 或 F11 切换全屏，Esc 退出全屏或返回。系统媒体组件须支持片源编码。当前仅在 macOS 交叉构建并核对 x64 程序、WPF 运行库和资源，Windows 启动、媒体解码与交互均待实测。

### 本机交付与恢复

首版预览包保留在 worktree 的 .local-data/delivery/，包括 WWP-Android-0.1-debug.apk、WWP-Windows-x64-0.1.zip 和 SHA256SUMS。APK 已验证调试签名，两包均已校验压缩内容并逐字节对照七份素材。Windows 包未做发行签名。

模拟器运行时使用本机系统存储，活跃构建与 SDK 依赖保留在本机以便增量编译。.local-data/tvos/ 保存测试日志、构建与 home.png，.local-data/android/ 保存构建日志、library.png、landscape.png 与 resumed.png，.local-data/windows/ 保存独立 SDK、依赖、发布日志和可重新压缩的 WWP 目录。重建使用以上命令或 Xcode 工程。旧构建日志、早期截图和历史测试结果为后续归档候选，未迁移或删除。Mac 旧版恢复副本见下节。

## macOS 原生预览版 0.6 外挂字幕

退出正在运行的旧版后打开 `.local-data/delivery/WWP-Mac-0.6.app`。压缩副本为同目录的 WWP-Mac-0.6.zip，校验值在 SHA256SUMS。未替换 ~/Applications/WWP.app，上一版 0.5 的应用和压缩包可用于回退。通用二进制含 arm64 和 x86_64，仅做了本地签名，未公证。

本地影片会优先加载同目录、同名的 .srt，其次是 .vtt。例如 Moon.mp4 可配 Moon.srt。移动鼠标后在播放器顶部点字幕气泡，可手动载入另一份本地字幕。在线播放也提供这个菜单。支持 UTF-8 和带 BOM 的 UTF-16，显示纯文本与多行对白，不保留排版标签。菜单能开关外挂字幕，每次提前或延后半秒，也可恢复原时间。手动选择和偏移仅在当前播放窗口生效。系统全屏中继续显示字幕，修改设置时先退出全屏。字幕文件仅在本机读取。

Apple Silicon Mac 上用独立测试片库运行 Release 版，核对自动载入双语 SRT、通过系统文件选择器换成 WebVTT、暂停、退出和续播记录。独立播放器窗口还实测了全屏、前后十秒跳转、字幕偏移菜单和关闭字幕。MacChecks 覆盖重叠、乱序、空档、边界、编码、失效替换和清理，以及在线授权播放与释放。未在真实线上影片、Intel Mac 或 NAS 上实测字幕。iOS 只复查了未签名 Release 构建。

本机构建日志为 `.local-data/apple/mac-v6.log`、`.local-data/apple/ios-v6.log`。测试样片、字幕、辅助程序和截图位于 `.local-data/apple/subs-v6/`。release.png、manual.png 为 Release 截图，full.png 为独立播放器全屏截图。早期调试截图与辅助程序留作归档候选，不是构建依赖。

## macOS 原生预览版 0.5

退出正在使用的 WWP，再打开 .local-data/delivery/WWP-Mac-0.5.app。压缩副本 WWP-Mac-0.5.zip 和 SHA256SUMS 在同一目录。已安装的 0.2 和上版 0.4 交付物保留，可退出新版后打开。此版本为通用二进制，本地签名，未公证。

本地和在线播放共用 AVPlayerView。移动鼠标显示标题和十秒跳转按钮，停在画面上约三秒后隐藏顶部工具条。W 在 832 × 468 和 1280 × 720 两档间切换，小屏幕按可用空间缩小。点击左上角系统全屏按钮进入全屏，Esc 先退出全屏，再按一次返回。空格播放或暂停，左右键跳转十秒，上下键调节播放器音量，M 切换静音，方括号键在 0.5 至 2 倍速间调节，数字 0 恢复正常速度。窗口大小切换用于非全屏状态。

Apple Silicon Mac 实测样片播放、两档尺寸、系统全屏、全屏内十秒跳转、退出后保留进度。MacChecks 用本机回环样片验证倍速、暂停、播放器音量与静音状态、组合键放行、跳转边界、在线进度和票据释放。样片无声，实际听感、生产在线播放和 Intel Mac 尚未验证。本轮 iOS 模拟器仅验证 Release 构建。日志和截图位于 .local-data/apple/ 的 mac-v5.log、ios-v5.log、player-v5.log、player-mac-v5.png。临时检查工具、重复截图及旧版预览包留作后续归档候选。

## macOS 原生预览版 0.4 与 iPhone、iPad 在线续播

退出原来的 WWP 后打开 .local-data/delivery/WWP-Mac-0.4.app。另有 WWP-Mac-0.4.zip 和 SHA256SUMS。当前安装的 0.2 未覆盖，0.3 也保留为恢复副本。0.4 为本地签名通用应用，未公证。构建日志见 .local-data/apple/mac-v4.log。

登录后，在线影视库在未搜索时展示「继续观看」。卡片显示片名、剧集、线路、时间和进度。点击后重新获取详情，按片源标识恢复剧集与线路，再检查可用性和费用。用户仍须明确点击播放。片源下架时提示重新选择。看完即清除，卡片右侧的叉号也能清除这一条本机进度，不改动在线片单。

每个站点和会员组合最多保留最近 50 条未看完的片源。记录仅位于本机偏好设置，包含片名、片目与片源标识、集名、线路、进度和时长，不含会话、播放地址或票据。缺少稳定会员标识时只在当前会话保留。退出后清空内存，重新登录同一站点和会员后恢复。旧版的在线进度未区分站点，保留原数据但不自动并入新版。离线片库和本地播放记录不受影响。

MacChecks 通过本机回环服务验证 AVPlayer 鉴权范围请求、跳转和播放、进度记录、票据释放、跨账号隔离、旧会话写入拦截、重新登录、片尾清除和记录容量。真实账号与生产片源仍待验证。

Mac 详情页改为左侧海报、右侧选集、线路、费用和播放按钮。用独立回环预览窗口核对了续播卡片、进入详情、清除记录和退出。截图位于 .local-data/apple/recent-mac.png 与 detail-mac-v4.png。最初的单栏 0.4 测试包留在 .local-data/apple/preflight-04/，与临时预览工具及早期截图一同列为归档候选，交付以 delivery 内的双栏版为准。

iPhone 18 Pro 和 iPad Pro 11 英寸模拟器通过 OnlineTests.testCatalog。回环服务在第二次请求详情时将原剧集移到第二位，验证仍能恢复原剧集、国际线路和播放位置。两台设备共获取六次播放地址，取消两次排队，续期两次，释放十张票据，无残留。日志见 .local-data/apple/ios-v4-final.log。

## macOS 原生预览版 0.3

退出正在运行的 0.2 后，打开 .local-data/delivery/WWP-Mac-0.3.app。压缩副本为同目录的 WWP-Mac-0.3.zip。两版使用相同的本机片库和偏好设置，请避免同时编辑。旧版仍保留在 ~/Applications/WWP.app，退出新版后可直接打开旧版。

在侧栏点击「添加文件夹」或按 ⇧⌘O，也可以把目录拖到窗口。导入包含子文件夹，按文件名自然顺序查找系统识别的视频，跳过隐藏项目、包和目录内的符号链接。按标准化路径合并重复影片。扫描只在本次执行，后续新增影片需再次添加目录。取消会放弃本批次，读取失败时保留同批次中可播放的影片。只保存文件引用，不复制或移动原片。网络卷需自行保持挂载。

本轮已在 Apple Silicon Mac 上启动并验证选择器打开和取消，独立 MacChecks 用临时目录验证递归导入、重复选择、空目录、损坏视频、符号链接环、取消、收藏持久化及原文件完整性。没有在实际 NAS 上跑批量导入。已验证通用二进制、本地签名和 ZIP 完整性，未公证，Intel Mac 未实测。构建和启动日志为 .local-data/apple/mac-v3.log 和 mac-v3-launch.log。

## macOS 原生预览版 0.2

在「我的影片」按 ⌘O 选择一部或多部影片，或将文件拖入窗口。片库为空时显示内置样片，添加个人影片后仍可在「本地样片」找到示例。支持范围取决于本机 AVFoundation 的解码能力。移动文件或断开外置磁盘后，需恢复原路径或重新添加文件。

影片保留在原位置。偏好设置保存本地文件路径、时长、分辨率、本机收藏和观看进度，缩略图在内存中生成。右键可从头播放、定位源文件或移出片库。移出时同时清除该条本机进度和收藏，原文件保持不变。本机收藏与在线账号分开。本机「继续观看」按最后播放时间倒序展示未看完的影片。

「在线片单」与网页版使用相同的 /api/member/collection 接口。登录后可筛选和搜索，详情页可标记想看、看过，剧集还可标记在看。再点已选状态即移出在线片单。只有用户点击标记才写入服务端，遇到版本冲突时重新读取，不自动重放写请求。退出会话会清除内存片单。本轮仅使用模拟服务验证在线片单，未改动真实账号。

0.2 安装位置为 ~/Applications/WWP.app。0.1 的本机恢复副本保留在 worktree 的 .local-data/apple/WWP-0.1.app，退出应用后可从该目录恢复。当前构建日志为 .local-data/apple/mac-v2.log 与 mac-v2-ios.log。Mac mini 实测系统选片、播放、进度保留、收藏、搜索、保留原文件的移除。iOS 模拟器仅重新构建。未在 Intel Mac 和 Windows 实测。

从 apps/apple 运行以下独立检查。二进制使用独立的临时偏好设置和本机回环服务，验证重复导入、缺失文件、收藏持久化、原文件完整性、片单版本冲突与退出清理。

```zsh
mkdir -p ../../.local-data/apple
xcrun swiftc -DWWP_LOCAL_TESTS -parse-as-library WWP/{Library,MacFiles,MacPlayback,MacQueue,MacSubtitles,SubtitleTrack,MemberShelf,OnlineLibrary,PlaybackAPI,ProgressSync,Player,Service,Streaming}.swift MacChecks.swift -o ../../.local-data/apple/MacChecks
node test-online.mjs --mac
```

### 从源码构建

2026-12-13 已在这台 Mac 的 ~/Applications/WWP.app 安装本机预览，使用本地签名，未公证。源代码在 apps/apple，选择 WWPMac scheme。macOS 14 及以上，使用 SwiftUI、AVPlayer 和 AVPlayerView。构建命令从 worktree 根目录执行。

```sh
xcodebuild -project apps/apple/WWP.xcodeproj -scheme WWPMac -configuration Release -destination 'platform=macOS' -derivedDataPath .local-data/apple/mac build
```

构建产物为 .local-data/apple/mac/Build/Products/Release/WWP.app，验证日志见 .local-data/apple/mac.log 和 mac-ios.log。安装副本与构建目录分开，重新构建不会更新已安装的应用。

实测环境为 Apple Silicon Mac mini，macOS 27.0。选中封面后按回车播放，Esc 返回。侧栏「继续观看」列出未看完的本地影片和样片。验证了选片、播放、退出、断点续播和打开在线登录界面。首次试播时发生系统播放器加载崩溃，改为显式使用 AVPlayerView 后复测通过。未使用真实账号验证在线播放。Intel 架构已编译，未实机验证。此版本不提供 Windows 安装包。

## 运行 iPhone 和 iPad 客户端

在 Mac 上用 Xcode 打开 [WWP.xcodeproj](../apps/apple/WWP.xcodeproj)，选择 WWP 和 iOS 17 或以上的 iPhone 或 iPad 模拟器。按 ⌘R 运行，按 ⌘U 测试。本地样片的测试进度与普通运行使用不同的 UserDefaults 存储。在线测试按随机测试账号隔离。

首页可直接播放，点击卡片可查看详情。搜索支持中文片名和英文副标题。播放超过一秒后返回，进度保存在设备上，最近未看完的样片会出现在首页。看完后清除该片进度。三段原创无声样片各 24 秒，均为 1280 × 720 H.264，随工程保存以便离线运行。本地样片不联网、不登录、不扣积分。

切换到「在线影视库」后，可用邮箱与密码或通行码登录。默认使用[家庭站](./HOME-SITE-RUNBOOK.md)，也可手动选择[云端站](./HANDOFF.md)的同源网页代理。切换站点会清空凭据，不会自动跨站重试。登录后如需切换，请先退出。登录后通过 /api/auth/check 核对会话，浏览列表按页加载，搜索支持中文和含加号的关键词。详情按公开 ID 或资源键获取。海报优先读取本站 /api/posters/，其次使用 Azure Blob 的 HTTPS 地址。外部海报请求不携带登录 Cookie，无法加载时显示占位图。已就绪片源可从详情页进入在线播放，尚未就绪时可切换线路。客户端不主动创建缓存任务，也不提供离线下载。

会话 Cookie 保存在内存，退出登录会请求服务端撤销会话并清空本地会话。直接关闭进程后需重新登录，服务端会话可能仍有效。不会保存密码。仅模拟器 Debug 构建接受本机回环测试端口。

### iPhone 和 iPad 外挂字幕

打开本地样片，点右上角字幕气泡并选择「样片双语字幕」。三部无声样片均附中英双语画面描述，默认关闭。左上角提供后退和快进十秒。在线播放也能通过字幕菜单的「从文件载入字幕…」选择本地 SRT 或 WebVTT。打开系统选择器时暂停，选取或取消后恢复先前的播放状态。只有当前播放窗口保留字幕和偏移，退出后释放。允许提前或延后半秒、复位、开启和关闭。字幕按播放器时间渲染，没有上传字幕的请求。

Mac 和移动端共用 `WWP/SubtitleTrack.swift` 解析 UTF-8 及带 BOM 的 UTF-16，支持重叠对白和多行纯文本。iOS 通过系统文件访问授权读取所选文件，读取完成即释放。载入失败时保留现有字幕。

常规 UI 测试中的 `LibraryTests.testSubtitles` 覆盖内置样片的字幕显示、前后跳转、偏移、开关与旋转。验证系统文件选择器需将 `apps/native-tests/WWPCaptionProbe67.vtt` 放入专用模拟器「文件」的「我的 iPhone」或「我的 iPad」根目录。使用中文或英文系统，在下方回环测试命令前加 `TEST_RUNNER_WWP_CAPTION_PICKER=1`，运行 SubtitleImportTests.testPicker 和 OnlineTests.testCatalog。未显式启用时不会在文件选择器中查找测试文件。该测试文件不打入应用。

本轮 iPhone 18 Pro 和 iPad Pro 11 英寸 M5 模拟器的 testSubtitles、testPicker、testSearchAndResume 和 testCatalog 均已通过。用系统选择器在本地和模拟在线播放中导入 WebVTT，播放结束时无剩余会话或票据。iOS 未签名 Release 包中的三份 SRT 与源文件逐字节一致。Mac 通用构建和 MacChecks 回归通过。未做真机、实际线上账号或第三方云盘验证。

验收目录为 `.local-data/apple/`，横竖屏截图在 cap4/，模拟在线字幕截图为 online-cap2.png，日志为 captions4.log、online-captions.log、ios-captions-final.log 和 mac-shared-captions.log。模拟器中的临时 VTT 已核对内容并移除。cap1 至 cap3、cap4-live 和 picker-fail 系列为历史诊断材料，可在以后归档。保留 Mac 0.6 既有交付包。

### iPhone 和 iPad 在线片单

会员和管理员登录后，点影视库右上角的星标列表图标进入「在线片单」。可搜索片名，按想看、在看、看过筛选，或用右上角的刷新按钮获取其他设备的更新。打开详情可切换标记，再点已选标记即可移除。仅剧集等支持「在看」的条目显示该按钮。浏览权限与播放权限独立，操作片单不会申请播放席位。

与 Mac 共用片单接口和会话内缓存。若其他设备先提交了修改，客户端读取服务端的新版本，提示核对后重新选择，避免自动覆盖。退出或会话过期会清空缓存并关闭片单。

iOS 27 模拟器上的 iPhone 18 Pro 和 iPad Pro 11 英寸均已通过 OnlineTests.testShelf。测试使用本机模拟接口，验证添加、冲突刷新、筛选、改标、移除和退出。复测时可在下方 Node 命令后追加 `-only-testing:WWPUITests/OnlineTests/testShelf`。本轮截图在 `.local-data/apple/shelf-ui/{iPhone,iPad}.png`，专项日志在 `.local-data/apple/ios-shelf.log`。双设备 OnlineTests 共六项通过，包含在线播放、续播、片单及切换站点清除凭据，结束后会话与播放席位均为零，见 `.local-data/apple/ios-shelf-full.log`。未签名的 iOS Release 构建在 `.local-data/apple/device`，未做真机或真实账号验收。旧截图和日志保留在本地，后续可归档。

### 在线播放

1. 登录有播放权限的账号，打开片目，选择版本或剧集和国内、国际线路。默认选第一项和国内线路。客户端向 /api/assets 查询是否就绪，再向 /api/credit-preview 获取费用。仅浏览账号不会请求播放。
2. 检查预计积分后点击播放。排队时可以退出，客户端会请求释放票据。轮到播放时再次核对费用和余额，费用变化时返回详情重新确认。预览与实际播放是两次请求，最终扣费由服务端决定。请求失败时不自动重试扣费操作。
3. AVPlayer 读取授权地址。本站 /api/media/ 与 /api/hls/ 使用本次登录的 Cookie，外部 HTTPS 签名地址不附加本站 Cookie。获准的席位每 20 秒续期，退出或出错时尝试释放。进程意外终止或断网时依赖服务端租约回收。
4. 使用系统进度条拖动或点快进十秒。播放进度仅写入本机，在站点与会员的独立记录中按片源区分。同一片源切换线路可以沿用进度，片尾清除。签名地址失效后需要手动重新进入播放流程。

### 本机集成测试

在 macOS 上从仓库根目录运行以下命令。可用 xcrun simctl list devices available 查找本机设备名进行替换。测试脚本启动仅监听回环地址的临时 Node 服务，测试结束时关闭。普通 ⌘U 运行本地样片和站点切换测试，未指定端口时跳过需要模拟服务的用例。

```sh
node apps/apple/test-online.mjs -destination 'platform=iOS Simulator,name=iPhone 18 Pro'
```

本次开发在独立 worktree 内完成。源文件和样片位于 apps/apple，构建缓存、测试结果、样片生成工具和模拟器截图留在本机 .local-data/apple/，无需这些文件即可从工程重新构建。当前未生成签名分发包。

## 平台范围和交互

当前重点是 Mac、iPhone、iPad、Android 手机和平板，以及 Windows 桌面端。开发者和现有用户均无 Apple TV 设备，保留 tvOS 工程，暂缓新功能与专项测试。其他平台发布无需等待 tvOS 验收。出现实际设备需求时再评估。Android TV 暂列为可选扩展。

| 客户端 | 当前技术 | 重点验收 |
| --- | --- | --- |
| iPhone、iPad | SwiftUI、AVPlayer | 横竖屏切换、分屏、画中画、后台恢复 |
| Mac | SwiftUI、AVPlayer | 窗口缩放、全屏切换、键盘和鼠标 |
| Android 手机、平板 | Kotlin、Android Views、Media3 | 系统返回、屏幕旋转、音频焦点和进程恢复 |
| Windows 桌面 | C#、WPF、MediaElement | 键盘快进、窗口和全屏切换、多显示器、休眠后恢复 |

## 共享范围和开发顺序

各端复用现有 WWP 后端。以 packages/shared/src/index.ts 和实际 API 响应为依据，维护一组脱敏 JSON 样例和预期行为，供 Swift、Kotlin 和 C# 的测试共同读取。Apple 各端共享会话、片库和播放状态代码，按设备分别设计导航和播放控件。保留三套原生工程会增加维护成本，接口变更时需同时跑三端契约测试。

1. 先用 iPhone 和 iPad 走通登录、搜索、播放、本机续播。同步准备各端共用的测试样例。
2. 在扩展完整界面前，用 Android 和 Windows 的最小播放器验证同一组样片。按 domestic 和 international 两条线路分别测试 H.264、HEVC，记录设备、系统版本、首帧耗时、拖动结果和失败原因。Windows 另测缺少 HEVC 解码能力时能否给出明确提示，有兼容片源时允许切换。
3. 完善 Mac、iPhone 和 iPad 的在线观影体验，补齐 Android 和 Windows 的在线片库与播放界面。各端独立验收，无需捆绑发布。

## 后续真机和真实服务验证

用测试账号和授权样片走通下列流程。先用模拟响应覆盖排队、过期和错误，再接测试服务。播放请求可能涉及积分，禁止在失败时无条件重发。

1. 登录并恢复会话。对照 apps/web/src/api.ts、apps/api/src/auth-http.ts 和 server.ts 验证 Cookie、Origin、CSRF 和退出登录。先验证原生请求能否通过现有校验，保留网页端安全策略。客户端只访问 WWP 服务和获准的媒体地址，不持有云端密钥。
2. 用 /api/search 找到样片，按需通过 /api/assets 和 /api/cache 检查资源状态。第一轮选已缓存电影，暂不开发缓存管理界面。
3. 按网页流程请求播放准入，处理排队和取消。获得许可后向 /api/playback/{assetKey} 提交播放请求，按 packages/shared/src/index.ts 中的 PlaybackResponse 解码。退出或取消时释放已取得的票据，验证异常中断后的回收。
4. 分线路验证首帧、跨段拖动、音画同步和地址过期恢复。网页 OSS 线路使用 Service Worker，需单独确认播放器能否直接读取媒体并请求字节范围。记录失败线路和原因，不记录完整签名地址。
5. 按账号和资源标识保存本机进度。杀掉进程再打开，重新取得有效播放地址，恢复到原位置。换账号不能看到上一位用户的记录。跨设备同步另行评估。

## 通过后再扩展

先做继续观看、搜索、详情和全屏播放器，再加剧集选集与短剧章节。用 packages/shared/src/chapters.test.ts 的用例核对同一文件内的章节跳转。离线下载、跨端同步和商店分发单独规划。

## 本次验证

在 macOS、Xcode 27.0 和 iOS 27.0 模拟器上，iPhone 18 Pro、iPad Pro 11 英寸均通过 LibraryTests.testSearchAndResume。测试搜索 polar、打开详情、播放、返回、重启应用、从首页续播，并核对进度增加。两种尺寸均检查了首页截图。真机、生产片源播放、音频、HEVC、后台恢复和画中画尚未验证。

两台模拟器均通过在线用例 OnlineTests.testCatalog。该用例使用本地 HTTP 回环服务，覆盖通行码登录、会话检查、带 Cookie 请求海报、带版本分页、片目详情、返回后保留列表、搜索 a+b、401 过期、邮箱重新登录和携带 CSRF 的退出。测试服务要求会话全部失效后才能通过。该用例不验证真实账号、HTTPS 生产 Cookie 或实际片库内容。

2026-12-13 从 Mac 匿名访问家庭站点 /api/auth/check，TLS 握手完成，但 30 秒内没有收到 HTTP 响应。未提交任何实际账号凭据。后续需先确认站点能及时返回未认证响应，再用测试账号联调。

当前构建与验证文件均在 .local-data/apple/。device/Build/Products/Release-iphoneos/WWP.app 为未签名 arm64 构建，device.log 为编译日志。build/Logs/Test 下的 xcresult 由 Xcode 管理，早期诊断包已不在当前目录中。保留验收日志和截图以便复核，历史测试日志和失败运行的 xcresult 可作为后续归档候选。测试脚本已关闭全量模拟器诊断采集。

## 在线播放测试范围

模拟器调用 test-online.mjs 启动的本机服务，使用工程内的无声 MP4。第一位测试用户只可浏览，第二位可播放。测试使用模拟积分和短期随机会话，既不读取真实密码，也不访问真实片源。每台设备应申请五次准入，依次验证排队取消、费用变化、快进后退出、续播到结束、完整播放到结束。只有后三次应请求播放地址。测试检查 HTTP 206 字节范围响应、Cookie、播放票据、授权、续期、释放和退出后的会话数。

2026-12-13 再次检查时，家庭站 TLS 握手完成，匿名会话检查仍然超时。云端站 /api/auth/check 在未登录时返回 HTTP 401 和 JSON。两个站点均未使用真实凭据登录，未触发生产播放或扣费。生产 OSS、Azure 签名地址与 HLS 兼容性仍需独立验证。

最终验收见 .local-data/apple/stream-final.log。iPhone 18 Pro 和 iPad Pro 11 英寸模拟器各通过本地续播、在线流程及切换站点清空凭据三个用例。合计申请播放地址 6 次，取消排队 2 次，续期 2 次，释放 10 张票据，剩余 0 张。测试服务确认收到了带有效会话和授权的范围请求。切换站点的用例只检查界面和凭据清除，没有向生产服务提交表单。费用预览和播放画面分别见 fee-check.png、ipad-video.png。未签名 iOS Release 构建通过，未在真机上运行。云端 BFF 的 15 个既有代理测试均通过。

### Android 专区隔离开发验证（未发版）

普通片库、搜索、片单、站点续播及详情按会话内已识别的影片分区过滤。站点续播只显示本次已加载并确认属于普通区的影片，未加载的记录保留在原始同步数据中。普通页面连续过滤为空时最多追加四页。专区解锁入口尚未接入，暂不分发。

macOS 本地使用 Android API 37 只读模拟器和 app_process 执行 fixture 内的 local.wwp.cinema.ZoneChecks，覆盖混合列表、同键重复和稀疏标签、搜索、片单、未识别续播及详情拒绝。调试版仅编译。验证包保留在 apps/android/app/build/outputs/apk/fixture/，日志在 .local-data/android/zone-*.log，交付版仍为 0.88。尚未做界面与实机验证。

### Android 家长 PIN 开发验证（未发版）

已接入专区入口。普通区只显示“专区”，验证后按当前会员权限选择区域。首次设置及重置使用独立会话验证当前账号，重置还要求匹配本机原设置者的站点与身份。PIN 校验使用 AndroidKeyStore 与 PBKDF2，连续输错五次后开始等待。退到后台时结束专区播放并返回普通片库。

macOS 上在一次性 API 37 模拟器安装本地 fixture 包，使用 ANDROID_SERIAL 指向该模拟器运行 apps/native-tests/android_pin.py。测试需要全新 fixture 应用数据以及空闲的 adb reverse 18567，服务仅监听本机并使用虚构会员。已验证普通区隐藏限定片、设置 PIN 后选择 BL 短剧、后台返回普通区、账号密码重置、旧 PIN 被拒及新 PIN 解锁。另已复跑 ZoneChecks 与 CatalogZoneCheck。构建日志为 .local-data/android/pin-build.log，模拟器日志为 pin-emu.log。不同账号重置拒绝、连续失败等待、真实会员和实机播放仍待验证，未更新交付包。

### Android 家长 PIN 重试保护（开发验证）

同次开机内按系统单调时钟计算等待时间，跨进程保留。检测到设备重启后按保存的截止时间恢复，并将剩余时间限制在当前失败次数对应的等待时长以内。

macOS 上的 Android API 37 模拟器已运行 fixture 专用 PinChecks。安装 fixture APK 后依次对 local.wwp.cinema.fixture/local.wwp.cinema.PinChecks 执行 adb shell am instrument -w -e phase lock 和 restart（组件名置于命令最后）。两次运行使用独立进程和测试专用偏好记录。确认其他账号、其他站点及管理员身份不能覆盖设置者的 PIN，第五次错误后等待 30 秒，进程重启后等待继续，第六次延长至 60 秒，原账号重置后恢复正常。通过测试记录模拟启动计数变化和时钟回拨，尚未在实体设备重启测试。保留 .local-data/android/pin-policy-{build,lock,restart,emu}.log，未发布。

### 2026-12-21 Windows 0.84 安装版

可选登录保持使用当前 Windows 用户的 DPAPI，恢复需重新确认服务端会话。专区 PIN 由本机家长设置，首次设置和重置均需重新验证账号。失去应用焦点时关闭专区窗口。站点续播按不同影片逐项检查详情后再展示，记录较多时会有等待。

在原生工作树根目录使用 .NET 10 SDK 发布到空目录，安装包依赖 Python 3.9+、NSIS 3 和 7-Zip。在 macOS 用 7zz，Windows 可用 7z。当前安装包未签名。

```
dotnet publish apps/windows/WWP.csproj -c Release -r win-x64 --self-contained true -p:DebugType=None -p:DebugSymbols=false -o .local-data/windows/v84/WWP
python3 apps/windows/package.py .local-data/windows/v84/WWP
```

macOS 交叉发布和安装程序内 548 个文件比对通过。CatalogChecks 的 --windows-access 配合 test-online.mjs --catalog-only --android-keep 测试恢复、过期、站点隔离、503 后重试和账号切换。另通过 --episodes、--bookmarks、--waiting、--grant-retry。Windows 安装卸载、DPAPI、PIN 窗口和实际播放待实测。

本机保留 .local-data/windows/v84/ 中的发布目录、安装程序、验证日志与传输状态，交付文件为 .local-data/delivery/WWP-Windows-x64-0.84-Setup.zip 和 SHA256SUMS。保留 0.83 供回退，更早的构建与诊断日志可评估归档。

### 2026-12-21 iOS 448 收起播放器后的时长

底部播放条在空间允许时显示已播时间 / 总时长。合集和短剧按当前集计算，空间不足时保留已播时间。传输速度、音频暂停原因和播放中断提示优先。

本地样片验证通过。iPhone 18 Pro 模拟器 testDockResume 收起后切到我的，暂停在 00:10，返回仍暂停，结束后的记录为 00:10 / 1:00:24。WWP Air 模拟器 testMergedBoundary 从第 4 集（5 秒）自动跨入第 5 集（15 秒），进度回到 4%，经正在播放返回。两项测试结束时 unexpected 与 active 均为 0。本机保留 .local-data/apple/{build,dock448.log,mergedDock448.log}，447 仍为最近签名交付。未安装到实体设备。

### 2026-12-21 iOS 449 小屏播放条提示

播放条根据宽度依次显示暂停原因和时间、完整原因、短提示。辅助功能标签保留完整原因与时间。iPhone 13 mini 模拟器 WWP Compact 在最大辅助字体下执行 testLargeDockInterruption，截图核实“音频中断”完整可见。切换到我的保持暂停，恢复后经正在播放返回，进度滑块时间前进。默认字体 testDockDisconnect 模拟音频设备断开也通过。两次本地样片测试均只请求一次播放，unexpected 和 active 均为 0。未验证实体耳机或真实来电。

.local-data/apple/ 保留 build、compactAudioFinal449.log、compactAudioFinal449/ 和 disconnect449.log。compactAudio448、compactAudioB448、compactAudio449 诊断日志与截图供归档评估，447 的签名包仍供恢复。未安装实体设备。

### 2026-12-21 iOS 449 签名与覆盖升级

macOS 上从 0.102.48（449）冻结源码构建 Release，归档 67 个输入文件与工作树逐字节匹配。两组 IPA 和源码包位于 .local-data/delivery/WWP-iOS-0.102.48-449-*，均通过 SHA256SUMS。沿用 447 两组签名，支持四台配对设备。与 421、426 签名身份及钥匙串组一致。北京时间 12 月 24 日 21:40（iPhone 15 Pro、两台 iPad）、21:44（iPhone 18 Pro Max）到期，未找到更晚的本机描述文件。19 项交付工具测试通过。只读升级预检仅 iPad mini 在线并匹配 426，另三台离线，未安装实机。

独立保留 449 模拟器应用，使用本地 HTTP 样片和测试账号。iPhone 18 Pro 模拟器从 421 升级，首次恢复 503，重试成功，00:09 续播至 00:13，00:16 保存后立即终止并重启仍为 00:16。iPad mini 模拟器从 426 升级，PIN 限制等待由 29 秒延续至 19 秒，普通区无专区卡片，旧 PIN 解锁后原 00:09 记录可续播。两次各只登录一次，unexpected 和 active 均为 0。

本地工作集位于 .local-data/apple/，保留 WWP-iOS-0.102.48-449、signed449、sign449.py、upgrade449-current.app、upgrade438-from421.app、upgrade438-from426.app 及 snapshot449、sign449、mixed449、renewal449、from421to449、from426to449 日志。保留 447 签名交付供回退，更早的解压核验副本和测试诊断待归档评估。

### 2026-12-21 iOS 450 收起后原地重试

普通影片在底部播放条中断时，圆形箭头调用原会话手动重试并保留当前页面。片名和正在播放入口仍打开详情。需从头播放、等待限流或无法重试的情况保留详情按钮。未增加自动重试次数。

模拟器使用本地 HTTP 样片，播放中断后自动换址收到 503。iPhone 18 Pro 的 testDockInlineRetry 在我的页面点圆形箭头，重试点为 12.330 秒。WWP Air 的 testDockBufferFailure 点片名再从详情重试，重试点为 12.318 秒。两次均核对同一会话内的自动、手动重试位置相同，返回播放器后时间前进，unexpected 为 0。未验证真实网络、实体设备或限流倒计时下的新按钮。

macOS 上从冻结源码构建，保留 .local-data/delivery/WWP-iOS-0.102.49-450-* 和 SHA256SUMS，.local-data/apple/ 下的 WWP-iOS-0.102.49-450、signed450、sign450.py、dockInlineB450.log、dockDetail450.log、snapshot450.log、sign450.log、mixed450.log。初次断言错误的 dockInline450.log 待归档评估，449 保留回退。签名与钥匙串组匹配 421、426，覆盖四台设备。仅 iPad mini 在线为 426，未覆盖安装。

### 2026-12-21 iOS 451 播放条重试倒计时

收起时沿用全屏播放器的站点等待时间，倒计时结束后允许手动重试。收起时移除全屏上下控制栏，避免重连后辅助功能误读。iPhone 18 Pro 模拟器 testDockRateLimit（429，等待 10 秒）和 WWP Air 模拟器 testDockServiceDelay（503，HTTP 日期）均通过。切到我的后倒计时继续，等待期间没有提前请求。原地重试分别从 12.330 秒、12.319 秒恢复，辅助功能查询不再返回全屏时钟与退出按钮，展开后播放时间继续前进。仅使用本地 HTTP 样片。

macOS 从冻结源码构建，67 个文件与工作树相符。两组 IPA 覆盖四台设备，与 421 和 426 签名身份及钥匙串组匹配，12 月 24 日晚到期。仅 mini 在线且为 426，未安装实机。保留 .local-data/delivery/WWP-iOS-0.102.50-451-*、SHA256SUMS 和 .local-data/apple/ 下的 WWP-iOS-0.102.50-451、signed451、sign451.py、snapshot451.log、sign451.log、mixed451.log、dockLimitFinal451.log、dockService451.log。保留 450 回退，limit451fail 和初测日志可评估归档。

### 2026-12-21 iOS 452 收起播放重连

在播放器就绪后才提供底部播放或暂停操作。等待新地址时保留关闭和返回画面入口。因音频设备断开暂停时，片头也应用就绪等待上限。

本地 HTTP 样片验证，iPhone 18 Pro 模拟器 testDockRetryDisconnect 在手动重连时模拟耳机断开，延迟 3.5 秒返回地址。显示断开原因且进度在 00:12 保持 3 秒，手动恢复后继续播放。iPad Air 模拟器 testDockCancelRetry 在取址期间关闭，服务器确认取消一次请求，再次打开使用新会话且显示 00:14。iPhone testDockAuto 第一集进度 6% 到 15%，自动进入第二集后 4%，展开仍为第二集。未实测真实耳机、外放或站点。

本地保留 .local-data/delivery/WWP-iOS-0.102.51-452-*、SHA256SUMS 和 .local-data/apple/ 中 WWP-iOS-0.102.51-452、signed452、sign452.py、snapshot452.log、sign452.log、mixed452.log、dockAudio452.log、cancelDock452.log、autoDock452.log。两组签名覆盖四台设备，匹配 421 和 426 的签名身份与钥匙串组。签名有效至北京时间 12 月 24 日晚。仅 iPad mini 在线为 426，未覆盖安装。保留 451 回退，更早的解压校验副本可评估归档。

### 2026-12-21 iOS 453 重连中换片和同片重播

播放器在绑定底部控制、处理重试、取址和开始播放时同时核对请求 UUID 与当前文件。相同文件的旧会话不能重新保存并覆盖新进度，切到不同文件或停止播放仍保留正常收尾保存。

本地 HTTP 样片验证。iPhone 18 Pro 模拟器 testDockReplaceRetry 在原片约 12 秒重连时换片，新片从 00:00 到 00:04。iPad Air 模拟器 testDockRestartRetry 在同一情况下从头重播，首次读数 00:01，暂停后为 00:04。两次都确认取址请求取消一次、新会话独立、展开仍暂停且退出后保存新位置。iPhone testDockAuto 跨集前 7% 到 16%，第二集 4%。未验证实体设备音频输出。

本机保留 .local-data/delivery/WWP-iOS-0.102.52-453-*、SHA256SUMS 和 .local-data/apple/ 下 WWP-iOS-0.102.52-453、signed453、sign453.py、snapshot453.log、sign453.log、mixed453.log、replaceDockB453.log、restartDock453.log、autoDock453.log。初测 replaceDock453.log 为测试服务请求顺序错误，可评估归档。保留 452 回退。两组签名匹配 421、426 身份与钥匙串组，覆盖四台设备，12 月 24 日晚到期。预检仅 mini 在线为 426，未安装实机。

### 2026-12-21 Android 0.92 播放取址等待

同一登录会话内，direct-download 的 429 和 503 响应带有效 Retry-After 时，用单调时钟保存等待期限，倒计时结束后手动从原位置重试。返回详情重开仍受限制。仅作用于播放取址，未修改登录和片库请求。

macOS 使用 JDK 21 离线编译 debug 和 fixture。在 API 37 只读模拟器使用专用 ADB，ADB_MDNS=0。test-online.mjs --direct-check 和 android_stream.py --direct 两端分别追加 --hold-seconds、--hold-date，18 秒等待期间重开详情，服务器收到的第三次请求分别晚于截止时间 3286、557 毫秒，两次均从 00:03 续播至 00:06。--access-check 与 --access 回归 403、404、409、410、503、429、401，无额外请求和残留会话。交付 debug APK 与 0.91 同签名，模拟器覆盖安装 0.91 到 0.92 并启动成功。未验证实体 Android 或真实站点。专用模拟器与 ADB 已关闭。

交付文件为 .local-data/delivery/WWP-Android-0.92-debug.apk 和 SHA256SUMS，保留 0.91 回退、apps/android/app/build、.local-data/android/hold92-build.log、hold92c-* 测试日志。早期 ADB 断开日志 hold92-hold-* 和 hold92b-* 可评估归档。

### 2026-12-21 Windows 0.85 取址重试倒计时

初次播放和换址共用登录会话内的取址期限。429、503 带有效 Retry-After 时显示剩余秒数，等待期间可取消，重新打开仍检查原期限。到期后需确认重试，退出登录清除等待状态。

macOS 运行本地 HTTP 样片，test-online.mjs --direct-check 和 CatalogChecks --direct 两端分别增加 --hold-seconds、--hold-date。取消后另一集未提前发起请求，重新打开倒计时结束仅提示一次，重新取址分别晚于或正好达到服务端期限 3、0 毫秒。MediaBridge 从偏移 398241 读取 2048 字节，与样片一致。另通过 --access、--grant-retry、--waiting、--episodes、--bookmarks、--confirmation。未在 Windows 实机验证 WPF 倒计时交互、安装或播放。

从 macOS 交叉发布 Windows x64，自包含 NSIS 安装包未签名。解包逐字节核对 548 个文件并验证 ZIP 与 SHA256SUMS。保留 .local-data/windows/v85/ 和 .local-data/delivery/WWP-Windows-x64-0.85-Setup.zip，0.84 仍为共享库版本及回退包。历史 v83 及更早构建日志可评估归档。

### 2026-12-21 macOS 0.98（99）播放重试倒计时

取址接口响应 429、503 并带有效 Retry-After 时，Mac 显示剩余秒数。关闭再打开仍保留期限，等待结束后点击重试即可从保存位置播放。

本机 MacStreamChecks98 使用本地 HTTP 样片和 AVPlayer。test-online.mjs --mac-stream 分别带 --hold-seconds、--hold-date，等待时关窗再打开，点击重试后服务器分别在截止后 1048、695 毫秒收到请求，均从约 3 秒继续至自然结束。普通播放和 --access 也通过。iOS 模拟器编译通过，未测真实站点、Intel 实机或 iOS 实机。

本地保留 .local-data/apple/ 下的 mac98-build、mac98-verify、MacStreamChecks98 和 mac98*.log，交付为 .local-data/delivery/WWP-Mac-0.98.zip 与 SHA256SUMS。解压核验版本、arm64 与 x86_64、临时签名和校验和，未公证。0.97 ZIP 保留供回退，其构建和诊断日志可评估归档。

### 2026-12-21 iOS 454 播放服务时钟偏差

Apple 取址遇到日期形式的 Retry-After 时优先使用响应 Date 计算相对间隔，缺失或解析失败才用本机时间。等待中重新打开使用原始 429 或 503 提示。秒数形式保持原逻辑。

iPhone 18 Pro 模拟器 testDockServiceDelay 使用快一小时的本地 HTTP 站点，收起后切到我的，倒计时结束再手动重试，自动和手动均记录 12.318 秒，未提前请求。MacStreamChecks99 为测试程序，使用慢一小时的站点，关窗再开后在期限后 1880 毫秒收到请求并续播至结束。Mac 0.98 交付包未重打。未测真实站点或实体 iOS 设备。

保留 .local-data/delivery/WWP-iOS-0.102.53-454-*、SHA256SUMS 和 .local-data/apple/ 下的 WWP-iOS-0.102.53-454、signed454、sign454.py、sign454.log、snapshot454.log、clock454.log、mac99compile.log、mac99-hold-date.log。两组 IPA 验签和源包校验通过，未安装。453 留作回退，旧模拟器测试日志可评估归档。

### 2026-12-21 iOS 455 登录恢复与片库刷新

登录、恢复登录、片库、站点进度、播放取址共用响应时间解析。日期型 Retry-After 优先使用同一响应 Date，保留秒数与缺失 Date 时的原有行为。

iPhone 18 Pro 模拟器对本地 HTTP 站点执行 testRefreshDelay，时钟快一小时，503 期间重复下拉保留原片单，四次请求无提前请求。testRestoreCooldown 先返回 429 秒数，再返回慢一小时的 503 日期，恢复仅提交一次凭据，四次检查后无残留会话。MacStreamChecks455 --hold-date 倒计时重开续播，晚于期限 1277 毫秒，播放自然完成。未测真实站点或 iOS 实机。

保留 .local-data/delivery/WWP-iOS-0.102.54-455-*、SHA256SUMS 和 .local-data/apple/ 中的 WWP-iOS-0.102.54-455、signed455、sign455.py、sign455.log、snapshot455.log、RefreshDelay455.log、RestoreCooldown455.log、MacStreamChecks455、mac455compile.log、mac455-hold-date.log。两组 IPA 与源包校验通过，四台设备签名 12 月 24 日 21:40 至 21:44 到期，未安装。保留 454 回退，早期测试构建可评估归档。

### 2026-12-21 iOS 456 收起后显示重试位置

播放中断时底部正在播放入口变橙，等待使用沙漏，其他中断使用感叹号。迷你播放条、底部入口辅助功能提示及展开后的重试按钮共用时间文案，倒计时明确需要手动重试。

本地 HTTP 样片在 iPhone 18 Pro 模拟器 testDockBufferFailure 从底部入口展开，验证两处均显示从 00:12 重试。iPad Air 模拟器 testDockRateLimit 切换到我的后倒计时 10 秒至 7 秒，到期直接从播放条续播。两端均从 12.33 秒恢复，无额外请求。未测实机、真实站点或 VoiceOver 朗读。

保留 .local-data/delivery/WWP-iOS-0.102.55-456-*、SHA256SUMS 与 .local-data/apple/ 下 WWP-iOS-0.102.55-456、signed456、sign456.py、sign456.log、snapshot456.log、DockBufferFailure456.log、DockRateLimit456.log。两组签名包和源包校验通过，未安装。455 保留回退，早期模拟器诊断日志可评估归档。

### 2026-12-21 Windows 0.86 登录故障

从开发 Mac 仅匿名 GET /api/auth/check，两站首轮 25 秒未返回。两次延长等待后家庭站分别约 61.6、61.2 秒返回 HTTP 504，云端站分别约 12.3、1.5 秒返回预期的 401 JSON。未提交真实凭据，未确认用户网络和具体报错。家庭站需单独排查。

新登录默认云端站，连接设置置顶并标明站点，已保存会话按原站点恢复。手动换站保留输入，需用户重新点击登录，不自动跨站发送凭据。分类显示超时、站点、连接和响应错误，错误提示不含原始异常或服务响应。邮箱与通行码请求先缓冲以明确 Content-Length。macOS 本地 WWP_LOGIN_RECOVERY=1 WWP_REQUIRE_LOGIN_LENGTH=1 的 --catalog-only 测试服务在修改前返回 411，修改后 CatalogChecks --login-recovery 完成 5 次请求、冷启动和退出，无多余请求。--confirmation 通过。此兼容问题不能解释已观测的匿名 GET 504。

本地保留 .local-data/windows/v86/ 下的构建、安装程序和基线与回归日志、.local-data/delivery/WWP-Windows-x64-0.86-Setup.zip 及 SHA256SUMS。macOS 交叉构建，自包含 x64 NSIS 未签名，核验 548 个解包文件与 ZIP。未验证 Windows 实机。保留 v85 回退与共享库 v84，历史构建可评估归档。

### 2026-12-21 Windows 0.87 直接连接影库

Windows 仅提供在线影库。启动主窗口为 CatalogWindow，已有会话按原站点恢复，未登录时显示连接影库，默认云端站。播放器由影库在取址成功后创建，退出播放返回影库。关闭主窗口取消待处理请求并为非保留会话退出留出有界等待。没有本地片库、拖放导入、样片、文件夹扫描或本地播放队列入口。保留外挂字幕、在线进度和可选的登录保持。升级不删除旧文件或已有本地记录。

macOS 交叉发布自包含 x64 版本。生成的 App.g.cs 和发布 DLL 均确认 CatalogWindow.xaml 入口，package.py 的发布检查拒绝 v86 并接受 v87。未打包 Media。解压比对 538 个文件，ZIP 和 SHA256SUMS 通过。CatalogChecks 的 --episodes、--waiting、--captions、--grant-retry、--confirmation 通过，--login-recovery 在要求 Content-Length 的本地测试站点完成 5 次请求，无意外请求。未验证 Windows 实机安装、窗口交互或真实会员登录。

保留 .local-data/windows/v87/ 下 pre-online-only.tgz、WWP、安装程序与日志，交付 .local-data/delivery/WWP-Windows-x64-0.87-Setup.zip，未签名。保留 v86 回退，历史测试日志可评估归档。旧版 Windows 本地片库的验收说明仅供历史参考。

### 2026-12-21 Windows 0.88 隐藏站点

登录页直接显示连接影库与邮箱、通行码。移除站点选择、地址和错误提示中的站点名称与切换建议。登录、恢复及家长 PIN 身份校验均使用云端。旧来源的会话不发送、不自动删除，提示重新登录，可手动清除本机登录。

macOS 交叉发布。对照 0.87、0.88 发布程序集确认站点文案与 ChangedSite 仅存在于旧版。CatalogChecks --confirmation、--login-recovery 通过，五次请求无意外请求。NSIS 解包核对 538 个文件，ZIP 与 SHA256SUMS 验证通过。未测 Windows 实机或真实会员登录。

保留 .local-data/windows/v88/ 下的发布、打包和登录验证日志及 .local-data/delivery/WWP-Windows-x64-0.88-Setup.zip。安装包未签名。保留 0.87 回退，早期构建日志可评估归档。

### 2026-12-21 Windows 0.89 仅邮箱密码登录

移除通行码入口和请求，邮箱为空时本地拒绝。旧通行码会话需重新登录，旧邮箱会话可恢复。专区保留六位 PIN，设置和忘记 PIN 时验证同一账号邮箱与密码。

macOS 上对照 0.88 与 0.89 发布程序集，确认通行码文案、切换事件及 auth/login 均已移除。CatalogChecks --confirmation、--login-recovery、--windows-access、--direct 通过。主线本地 API 使用临时邮箱账号验证仅浏览、会员授权、刷新、取址、解码和退出，4 次范围读取、1 次取址、1 次退出。未测 Windows 实机、真实站点及 PIN 窗口交互。

本地保留 .local-data/windows/v89/ 的构建、安装程序、验证日志及 .local-data/delivery/WWP-Windows-x64-0.89-Setup.zip 与 SHA256SUMS。未签名，自包含 x64，解包核对 538 个文件与 ZIP。0.88 留作回退，早期日志可评估归档。

### 2026-12-21 Windows 0.89 共享库交付

[私人库记录](https://app.notion.com/p/WWP-Windows-x64-0-89-43d20ac12f0a8199ad18fd226ae95172) 已核验为仅自己、未公开批准、可用。唯一附件 WWP-Windows-x64-0.89-Setup.zip 共 53117793 字节，下载后逐字节匹配，SHA-256 为 c253ed0b8693fc1054e79c75a7578725d69ee485df9823b0183228e3db0ff349。保留 .local-data/windows/v89/ 下 share.mjs、record.json、upload.json、download.json、download.json.segments 和 readback/ 作为交付凭据与恢复材料。0.84 记录未改动，旧回读材料可评估归档。

### 2026-12-21 iOS 457 邮箱登录

正式版直接显示邮箱与密码，登录、恢复和网络错误不提供站点选择，不再提交通行码。旧家庭站会话不转发，云端钥匙串记录没有登录方式标记，保留仍有效的云端会话。家长 PIN 验证独立。只有 Debug 模拟器连接回环测试服务时可使用历史样片场景的登录选择，邮箱登录测试传入 -emailOnlyFixture。

iPhone 18 Pro 模拟器 testLoginRecovery 通过，7 次提交，分别取消一次提交与确认，无残余会话。iPad Air 模拟器用主线本地会员 API 的 testMemberAPI 验证登录、仅浏览、权限刷新、取址、解码及退出，2 次范围读取、1 次授权。两项均检查站点与通行码入口不可见。Mac 共用代码通过类型检查。未验证真实站点及 iOS 实机。

保留 .local-data/delivery/WWP-iOS-0.102.56-457-*、SHA256SUMS 和 .local-data/apple/ 的 WWP-iOS-0.102.56-457、signed457、sign457.py、sign457.log、snapshot457.log、email457.log、member457.log、mac457check.log。两组签名包与源包通过校验，未安装，456 留作回退，早期模拟器日志可评估归档。

### 2026-12-21 macOS 0.99（100）直接进入影库

启动直接显示居中邮箱登录或已登录影库。移除本地片库、导入和样片入口，不删除已有文件。保留可选钥匙串登录、片单工具栏及专区自动锁定。旧家庭站记录不会转发，需重新登录。仍有效的云端登录可继续恢复。

Mac 本机 AppKit 渲染 DesktopCatalog 登录画面，MacStreamChecks100 与本地 HTTP 样片通过 --search-scopes --keep-login、--short-autoplay --exit-private 及普通播放续播测试。iOS 模拟器编译通过。未测真实会员、Intel 实机和片单弹窗交互。

保留 .local-data/delivery/WWP-Mac-0.99.zip 与 SHA256SUMS、.local-data/apple/ 中 mac100-build、mac100-verify、mac100*.log、mac100.png、mac100-thumb.png、Startup100.swift、DesktopCatalog100.swift、startup100、MacStreamChecks100 和旧版 MacCinema98.swift。ZIP 解包验证版本、arm64、x86_64、临时签名和摘要，无样片文件或通行码登录接口。未公证。保留 0.98 回退，早期构建与日志可评估归档。

### 2026-12-21 Android 0.93 直接登录影库

主入口改为 CatalogActivity。只保留邮箱与密码、可选登录保持和独立六位家长 PIN。旧家庭站会话不转发，旧通行码会话不恢复。CinemaActivity 和样片仅进入独立 fixture 包。旧本地文件不删除。

在 macOS 用 JDK 21、Gradle 离线构建 debug 和 fixture。API 37 只读模拟器用独立 ADB 5063，核对签名，覆盖安装 0.92 到 0.93，系统解析启动目标、冷启动和登录页检查通过。交付 APK 不含样片、本地 Activity 或通行码请求。独立测试包运行本地主线会员 API 验证邮箱登录、权限刷新、取址和播放，6 次范围请求、1 次取址及退出。登录保持、503 恢复、未勾选时退出、专区设置、后台上锁、重置与旧 PIN 拒绝通过。模拟器和独立 ADB 已停止。未验证实体 Android 或实际站点。

交付 .local-data/delivery/WWP-Android-0.93-debug.apk 和 SHA256SUMS，保留 .local-data/android/online93* 日志、截图、证书摘要与 apps/android/app/build，0.92 回退。早期模拟器日志可评估归档。

### 2026-12-21 iOS 458 仅在线资源与桌面图标

iOS Debug 和 Release 排除 scene*.mp4 和 scene*.srt，源码仍保留本地测试素材。仅 WWP_LOCAL_TESTS 编译原本地片库视图。沿用现有 WWP 1024 像素图标。snapshot-ios.py 检查在线包不含 MP4/SRT 且 iPhone 与 iPad 都有主图标。两个签名包各移除 2545572 字节原始素材，增加图标后 IPA 约 5.61 MB，比 457 增加约 0.24 MB。仅做开发签名验证，未验证应用商店图标要求。

macOS 上 19 个交付脚本测试通过。检查 457 和 458 解包内容及新旧构建检查差异。iPad Air 模拟器已确认运行 458，主线本地会员服务通过邮箱登录、权限刷新、取址、两次范围读取、视频解码和退出。未安装实体设备或访问真实片源。

保留 .local-data/delivery/WWP-iOS-0.102.57-458-*、SHA256SUMS 和 .local-data/apple/ 下 WWP-iOS-0.102.57-458、signed458、sign458.py、sign458.log、snapshot458.log、online458.log、icon458.png、delivery458.log、member458-air.log。457 留作回退，member458.log 为初次模拟器编号错误，可评估归档。

### 2026-12-21 iOS 459 邮箱登录布局

宽屏登录表单居中，最大宽度 520 点。紧凑高度及辅助功能大字模式隐藏品牌图。iPhone 模拟器横屏验证邮箱回车切换到密码、取消、保留输入和限流重试。登录恢复测试共 7 次提交，取消提交和确认各一次，无残余会话。iPad Air 模拟器通过布局检查及主线本地会员 API 登录、刷新、取址、两次范围读取、解码与退出。未安装真机或访问线上服务。

两份开发签名 IPA 和源码 ZIP 已通过 SHA-256 校验。保留 .local-data/delivery/WWP-iOS-0.102.58-459-*、SHA256SUMS 与 .local-data/apple/ 下 WWP-iOS-0.102.58-459、signed459、sign459.py、sign459.log、snapshot459.log、land459b.log、member459-air.log、email459.log、login459-phone、login459-shots、login459-ipad.png。458 留作回退，初次编译日志 land459.log 可评估归档。

### 2026-12-21 iOS 459 专区退出回归

仅追加测试和调整模拟服务，未更改已打包应用。iPhone 18 Pro 模拟器 testPrivateQuickResume 在两次退出后实际进入正在播放，验证空状态、辅助功能值和迷你播放器消失。重新解锁后文件时间由暂停的 6 秒恢复至 8 秒并前进至 11 秒。testPrivateSearchSwitcher 使用邮箱登录，专区搜索后切换任务，返回出现 PIN，取消后搜索、发现和首页均无专区查询、结果或搜索历史。多任务截图中当前可见的 WWP 卡片部分为黑色，未检查整张卡片。两次测试结束均无活动会话。

保留 .local-data/apple/ 下 private459.log、searchPrivate459b.log、switch459/、switch459.png。首次 searchPrivate459.log 触发了其他用例的模拟片单变更，留作诊断。该变更现仅供 testParentGate 使用。

### 2026-12-21 iPad Air 459 专区多任务预览

在 iOS 27 iPad Air 竖屏模拟器运行 testPrivateSearchSwitcher 和 testPrivateSwitcher。手动检查两张完整卡片，搜索结果及锁定控件的播放画面均遮黑。点击原卡片后均要求 PIN。两次自动检测卡片内侧灰度峰值为 0（允许上限 8），避开系统图标和圆角。最终搜索测试已加白底防止绘制失败误通过。检测区域依赖当前系统竖屏卡片布局，横屏和手机不做此像素断言。本次仅改 UI 测试，未改签名包或安装真机。

保留 .local-data/apple/airPrivate459.log、airPrivate459b.log、airPlay459.log、airPrivate459/、airPlay459/ 和同名 PNG 作为验证资料。初次搜索测试日志可评估归档。

### 2026-12-21 iPad Air 459 横屏专区播放器

新增 testPrivateLandscapeSwitcher。iOS 27 iPad Air 模拟器上，专区退出、解锁续播、转为横屏、锁定控件后上滑查看多任务。完整卡片人工检查遮黑，内部灰度峰值 0。直接点击原卡片后要求 PIN，取消后普通片库的正在播放为空，退出后无活动会话。横屏点击沿用打开多任务时的应用坐标，系统桌面仍报告竖屏尺寸。仅修改测试，未更新实体设备。

保留 .local-data/apple/airRot459c.log、airRot459c/、airRot459c.png。前两次点击定位失败的 airRot459、airRot459b 目录、同名日志和 airRot459.png、airRotEnd.png、airRotEndb.png 可评估归档。

### 2026-12-21 iOS 460 断流速度显示

AVPlayer 累积流量更新间隔达到 4 秒时不再显示过时的媒体平均速度。设备采样连续有效时显示“设备 ↓”，计数回退时显示占位，下一次及时的媒体采样恢复影片速度。Apple 共享源码已更新，macOS 未重新发布。

macOS ProgressChecks 覆盖 3 秒批量更新、4 秒和 9 秒过期数据、设备计数重置及恢复。临时进度服务 48 读、16 写、无活动会话。iPhone 18 Pro 模拟器本地断流测试 testManualReconnect 首次读数设备 ↓ 15.9 KB/s，约 12 秒处重连。testStalledJump 在 1:00:10 跳转断流后重试，播放时钟继续前进，保留 1.25×，退出保存通过。未在实体设备或线上片源测试。

保留 .local-data/delivery/WWP-iOS-0.102.59-460-* 和 SHA256SUMS，.local-data/apple/ 下 WWP-iOS-0.102.59-460、signed460、sign460.py、sign460.log、snapshot460.log、ProgressChecks460、progress460.log、reconnect460.log、jump460.log。459 留作回退，旧测试二进制可评估归档。

### 2026-12-21 iOS 461 旧登录升级

更新 457 的恢复策略。主线 API 的 auth/check 通过 member.emailAccount 标识邮箱会员。仅邮箱模式下先检查此标记，再恢复影库和历史。缺失或为假时清除本机旧会话并尝试向服务器退出，提示邮箱重新登录。判定的是账号类型，无法从历史 cookie 判断当时输入的登录凭据。若旧服务器没有此字段，重启也会要求重新登录。Apple 共享源码已更新，Mac 安装包未重发。

iPhone 18 Pro 模拟器用 test-upgrade-resume.py --login-upgrade email 和 passcode 分别覆盖安装 456 到 461。邮箱会话恢复后手动退出，纯通行码会话被清除，两次测试均再次冷启动，分别 1 次登录、2 次校验、无活动会话。iPad Air 模拟器 member-api.mjs --ios 加 --email-relaunch 连接主线本地 API，重启后刷新会员权限、取址、两次范围读取、解码和退出通过。macOS ProgressChecks 48 读、16 写、无活动会话。未测线上站点或实体设备。

保留 .local-data/delivery/WWP-iOS-0.102.60-461-*、SHA256SUMS 与 .local-data/apple/ 下 WWP-iOS-0.102.60-461、signed461、sign461.py、sign461.log、snapshot461.log、email461.log、passcode461.log、member461.log、ProgressChecks461、progress461.log。460 留作回退。overlay456、overlay461 及对应日志为本地覆盖测试构建，合计约 799 MiB，可在验收后评估归档。

### 2026-12-21 iOS 462 邮箱会话兼容

邮箱登录确认后在同一钥匙串记录中保存会员 ID，随会话续期更新。每次恢复仍需服务端校验有效会话。缺失 emailAccount 时只接受已绑定且 ID 相同的会员，明确为 false 或 ID 改变均拒绝。旧记录无 ID 时仍要求服务端确认邮箱身份，首次遇到缺失标记的旧服务需重新登录一次。未保存密码或邮箱地址。

iPhone 18 Pro 模拟器 testRenewedLogin 缺少邮箱标记场景在 461 复现，462 在续期后终止应用并等待初始 15 秒有效期结束再启动，1 次登录、3 次校验，退出无残余会话。456 覆盖至 462 的邮箱保留及通行码清除测试均通过。macOS ProgressChecks 检查缺失标记、明确拒绝、ID 变化及双客户端进度。未更新 Mac 安装包，未测实体设备及线上服务。

保留 .local-data/delivery/WWP-iOS-0.102.61-462-*、SHA256SUMS 和 .local-data/apple/ 下 WWP-iOS-0.102.61-462、signed462、sign462.py、sign462.log、snapshot462.log、overlay462、email462.log、passcode462.log、ProgressChecks462、progress462.log、renew462.log。461 留作回退，renew461before.log 为旧版复现记录，历史测试构建可评估归档。

### 2026-12-21 macOS 0.100（101）登录保持与断流网速

同步 Apple 共享源码中 460 至 462 的过期流量过滤、邮箱会话恢复和会员 ID 核对。AppKit 在本机渲染 DesktopCatalog，核对默认关闭登录保持及纯邮箱入口。MacStreamChecks --search-scopes --keep-login 父子进程均强制邮箱模式，本地服务不返回 emailAccount，初次恢复返回 503，再试成功，退出清除钥匙串。--buffer 断流停在约 12.32 秒，显示设备下载速度，暂停隐藏胶片且保留进度，恢复后退出并读回 14.15 秒。使用本机测试程序和本地媒体，未验证线上服务或 Intel 实机。

保留 .local-data/delivery/WWP-Mac-0.100.zip、SHA256SUMS 与 .local-data/apple/ 下 mac101-build、mac101-verify、mac101*.log、MacStreamChecks101、Startup101.swift、DesktopCatalog101.swift、startup101、mac101.png、mac101-thumb.png。解包逐文件比对、版本、arm64 和 x86_64 架构、临时签名及摘要通过，无通行码登录路径或样片，未公证。0.99 保留回退，旧测试构建可评估归档。

### 2026-12-21 iOS 462 从在用版本升级的专区回归

只读实机预检确认 462 两包覆盖四台设备，421 和 426 的签名身份及钥匙串组匹配。iPad19,1 读回 426，另外三台离线，整体预检返回 2，未安装。未找到更晚的本地签名描述文件，当前包有效期至 12 月 24 日 21:40 和 21:44（上海时间）。

用冻结源码重建旧模拟器应用。test-upgrade-resume.py --parent-lock 在 457 及以上目标版本强制使用邮箱模式，退出登录后检查无站点、通行码入口。iPhone 18 Pro 模拟器 421 → 462、iPad mini A17 Pro 模拟器 426 → 462 均通过。各 1 次登录、2 次校验，普通页及正在播放无专区记录，原 PIN 生效，拒绝错误 PIN，解锁后保留分集位置 00:09，续播及退出重新上锁通过。测试使用本地服务，无线上或实机播放验证。

保留 .local-data/apple/ 下 pre462.log、renewCheck462.log、pin421to462.log、pin426to462.log、overlay421、overlay426、overlay462 和对应构建日志。旧模拟器构建约 366 MiB，验收后可评估归档，签名包未更改。

### 2026-12-21 Windows 0.90 登录确认中断

邮箱 POST 成功后，若确认账号时中断或取消，使用本次签发的令牌尝试退出，最多等待 2 秒，保留原始错误。401 已失效及读取已有登录失败时不额外退出。网络不可达时无法保证服务端完成退出。

macOS .NET 10 本地 HTTP 截断确认响应，修复前 2 次登录后残留 1 个会话，修复后 2 次退出且无残留。--confirmation、--windows-access、--login-recovery 及主线本地会员 API 登录、刷新、取址、解码、退出通过。Windows x64 跨平台发布，解包比对 538 个文件、ZIP 和摘要通过，无通行码登录路径。未签名，未在 Windows 实机或线上复现用户的原始报错。

保留 .local-data/windows/v90/ 的构建、安装包、loopBefore.log、loopAfter.log、loopRestore.log、loopRecovery.log、member.log、check.log、build.log、package.log 以及 .local-data/delivery/WWP-Windows-x64-0.90-Setup.zip 和 SHA256SUMS。保留 0.89 的回读和回退材料。旧构建可评估归档。

### 2026-12-21 Windows 0.90 共享库交付

[私人库记录](https://app.notion.com/p/WWP-Windows-x64-0-90-43d20ac12f0a815e980ef2b7bd6b6e1a) 已回读确认仅自己、未公开批准、可用。唯一附件 WWP-Windows-x64-0.90-Setup.zip 共 53108777 字节，下载后与本地文件逐字节匹配，SHA-256 为 0749a035a52a4a79ea112c8a7ca6b5759ce026ca1a414cf43695f53dd32099d0。保留 .local-data/windows/v90/ 下 share.mjs、record.json、upload.json、download.json、download.json.segments、readback/。0.89 记录未改动，旧回读材料可评估归档。

### 2026-12-21 iOS 463 迷你播放器亮度与手势

PlaybackBrightness 在未持有屏幕时也记录是否活跃，缩小或退到后台后忽略迟到的亮度手势。展开时仅在系统亮度未被外部调整时恢复影片亮度。PlaybackSwipes 遵循父视图的禁用状态，缩小后清除手势和临时撤销按钮。

macOS 确定性屏幕替身测试修复前新增 4 项失败，修复后 14 项通过。testDockLevels 首次在缩小后仍发现音量撤销按钮，修正后 iPhone 18 Pro 和 iPad Air 模拟器均通过，切到我的再切回正在播放，时钟前进，左右滑动区域的纵向手势沿用先前级别。模拟器音量使用测试滑块，真实系统亮度和音量仍待实机验证。

保留 .local-data/delivery/WWP-iOS-0.102.62-463-* 和 SHA256SUMS，.local-data/apple/ 下 WWP-iOS-0.102.62-463、signed463、sign463.py、sign463.log、snapshot463.log、light463.log、dock463b.log、dockair463.log。462 保留回退，light463-before.log 和 dock463.log 为初次复现日志，可评估归档。

### 2026-12-21 iOS 463 画面边缘双击

testPictureTaps 改用邮箱登录，在 iPhone 18 Pro 和 iPad Air 模拟器分别完成横竖屏 20 次双击。控件显示时测横向 18%、50%、82%，确认暂停一秒时钟不变；隐藏时测 2%、98% 与高度 29%、71% 的交点，确认暂停和继续提示及控件保持隐藏。最后横滑有快进反馈。XCUITest 的 isHittable 对部分控件返回 false，改为实际点击并核验倍速面板开关、播放键和比例切换结果。两端各一次播放授权，无残余会话。仅增强回归测试，不改安装包，未测实体设备。

保留 .local-data/apple/ 下 tap463c.log、tapair463.log、tap463c/、tap463-land.png。初次诊断的 tap463.log、tap463b.log、tap463/ 和 tap463.png 可评估归档。

### 2026-12-21 Android 0.94

播放画面任意位置双击暂停或继续，横滑调整进度。API 37 独立模拟器通过 android_gestures.py 横竖屏、隐藏控制栏、锁定、亮度与媒体音量测试。android_stream.py --direct --swipe 使用本地 HTTP 样片通过邮箱登录、双击、横滑、静音续播和退出，服务端无意外请求。0.93 覆盖升级至 0.94 后冷启动仅显示邮箱密码和保持登录。未测实体设备与生产账号。

本机保留 .local-data/delivery/WWP-Android-0.94-debug.apk、SHA256SUMS、apps/android/app/build/outputs/apk/ 和 .local-data/android/gesture94* 验证记录。0.93 包保留用于回退测试，旧构建和首次 ADB 诊断记录可归档，未清理。

### 2026-12-21 iOS 464 登录失败提示

邮箱登录与会话检查的 HTTP 404、410 归为影库连接问题，保留影片接口自己的错误提示。iPhone 18 Pro 模拟器 testConfirmationTransport 使用邮箱模式，依次注入登录 404、410 和会话确认断连，不重新输入即可重试成功。退出后服务端剩余会话和意外请求均为零。未验证生产账号及真机。

本机保留 .local-data/delivery/WWP-iOS-0.102.63-464-*、SHA256SUMS 和 .local-data/apple/ 下的 WWP-iOS-0.102.63-464、signed464、sign464.py、sign464.log、snapshot464.log、auth464-both.log。463 留作回退，单独验证 404 的 auth464.log 可归档。

### 2026-12-21 iOS 465 恢复登录

恢复登录的只读 GET auth/check 在 10 秒内遇到连接中断，或没有 Retry-After 的 502、503、504 时，等待一秒重试一次。保持凭据提交次数不变。未改变普通会员刷新及 macOS 恢复策略。

iPhone 18 Pro 模拟器邮箱模式通过 testRestoreExpiry、testRestoreDraft、testRestoreCooldown。覆盖短暂 503 与断连后自动恢复、连续失败手动重试、401 后清理会话、取消和输入保留、429 与 503 跨重启倒计时。三组各一次登录，结束无残余会话。未安装实体设备。

本机保留 .local-data/delivery/WWP-iOS-0.102.64-465-* 和 SHA256SUMS，.local-data/apple/ 下 WWP-iOS-0.102.64-465、signed465、sign465.py、sign465.log、snapshot465.log、restore465-*.log。464 保留回退，旧构建缓存可评估归档。

### 2026-12-21 iOS 466 收起后的暂停状态

底部正在播放图标与迷你条同步显示暂停，读屏提示已暂停，点击仍返回原播放器。中断和重试提示优先。邮箱模式 testDockResume 在 iPhone 18 Pro 和 iPad Air 模拟器使用本地 HTTP 样片通过。暂停后返回保持暂停，继续再暂停后首页快捷入口和记录均为 00:12，关闭后可续播。两端各取址两次，无额外请求或残余会话。未覆盖安装真机。

本机保留 .local-data/delivery/WWP-iOS-0.102.65-466-* 与 SHA256SUMS，.local-data/apple/ 下 WWP-iOS-0.102.65-466、signed466、sign466.py、sign466.log、snapshot466.log、dock466b-*.log。465 保留回退，首次测试编译诊断 dock466-*.log 可归档。

### 2026-12-21 iOS 467 专区进度隐私

受限同步冲突只显示记录详情已隐藏，不显示本机或站点进度。站点进度采用失败后，只有当前仍可见的记录能展示片名、时间与重试入口。iPhone 18 Pro 模拟器使用本地服务通过 testRestrictedConflict、testSiteAdoptionRetry、testPrivateQuickResume、testPrivateSearchSwitcher，覆盖权限撤销后的冲突隐藏、有权重试、锁定后首页和正在播放隐藏、PIN 解锁续播、切换应用后公共搜索不继承专区搜索词。未实测重试页停留期间动态撤权，未安装实体设备。

本机保留 .local-data/delivery/WWP-iOS-0.102.66-467-* 与 SHA256SUMS，.local-data/apple/ 下 WWP-iOS-0.102.66-467、signed467、sign467.py、sign467.log、snapshot467.log、privacy467-*.log。466 包保留回退，旧构建缓存可评估归档。

### 2026-12-21 iOS 469 站点续播权限变化

弹窗打开时绑定账号的 lockID，任务启动前检查取消与权限状态，采用站点进度前核对记录仍可见，关闭时再检查权限及影片可访问性。模拟器专用按钮仅在指定本地测试中触发账号刷新，发行版不包含此按钮，也没有新增后台轮询。

iPhone 18 Pro 模拟器 testSiteAdoptionRevoked 和 testSiteAdoptionRetry 在调整最终版本号前通过。前者在第 97 集重试页面刷新会员权限并撤销专区，回普通片库后无原片名、进度、重试入口或续播卡。读取进度仅一次且在撤权前，无写入，无额外播放。后者验证有权时正常重试及续播。未测真机或生产账号。

本机保留 .local-data/delivery/WWP-iOS-0.102.68-469-* 和 SHA256SUMS、.local-data/apple/ 下 WWP-iOS-0.102.68-469、signed469、sign469.py、sign469.log、snapshot469.log 和 privacy468c-*.log。467 用于回退，未签名的 468 源码快照、构建及 privacy468-、privacy468b- 诊断日志可评估归档。

### 2026-12-21 Windows 0.91 邮箱会话恢复

保存登录时记录会员 ID。已绑定的会话要求会员一致且服务端没有明确否认邮箱身份。旧记录无 ID 时仅在服务端明确确认邮箱会员后迁移，无法确认需重新登录。通行码标记继续在请求前拒绝。

macOS 上 .NET 10.0.405 运行 CatalogChecks --confirmation、--windows-access 和 --confirmation-transport，通过七组身份组合、本地 HTTP 会话恢复、换账号和登录确认中断。交叉发布 win-x64 并用 NSIS 打包，7-Zip 解包核对 538 个文件，ZIP 与 SHA256SUMS 校验通过。Windows 真机安装和凭据存储升级未验证。

保留 .local-data/windows/v91/ 发布目录、安装程序、检查和回环服务日志，.local-data/delivery/WWP-Windows-x64-0.91-Setup.zip 及 SHA256SUMS。共享库仍为 0.90，保留对应包供回退，历史发布目录可评估归档。

### 2026-12-21 Windows 0.91 共享库交付

[私人库 0.91](https://app.notion.com/p/WWP-Windows-x64-0-91-43d20ac12f0a81d6a1eed9cfb382dfef) 唯一记录，目标仅自己，公开批准关闭，状态可用。唯一附件 WWP-Windows-x64-0.91-Setup.zip 共 53113640 字节，SHA-256 5ed8f1602ec7988471775815db390887890ac9ccddb6ab606918071ea195e57d。三段上传完成，回读块 ID、名称、清单、下载逐字节比对与 ZIP 检查通过。保留 .local-data/windows/v91/ 的 share.mjs、record.json、upload.json、download.json、分段及 readback/，保留 0.90 回退包。未验证 Windows 实机。

### 2026-12-21 iOS 470 系统暂停后跳转换址

记录跳转时与等待期间播放器的暂停状态，换址时避免从失败后自动暂停的播放器推断用户意图。iPhone 18 Pro 模拟器 testExternalPausedSeekExpiry 用直接 pause 模拟未发送应用内通知的系统暂停。修复前从 1:00:10 播至 1:00:15，修复后保持 1:00:10 和 1.25 倍速，手动恢复通过。testPausedSeekExpiry 和 testStalledJump 分别验证应用内暂停和播放中跳转恢复。未实测真机控制中心。

保留 .local-data/delivery/WWP-iOS-0.102.69-470-*、SHA256SUMS 和 .local-data/apple/ 下 WWP-iOS-0.102.69-470、signed470、sign470.py、sign470.log、snapshot470.log、seek470-*.log。469 供回退，旧构建及首次失败日志可评估归档。

### 2026-12-21 iOS 470 收起后系统暂停换址回归

新增 testDockExternalSeekExpiry。iPhone 18 Pro、iPad Air 横屏（仅 iPad 固定横屏）模拟器使用邮箱登录本地测试服务。模拟系统暂停，跳转后立即收起并切至我的，确认先显示传输速度再恢复进度，正在播放的辅助说明同步暂停状态，返回保持 1:00:10 和 1.25 倍速，手动播放后进度继续推进。两端均首次取址加一次自动重试，未发生意外请求。保留 .local-data/apple/seekdock470-*.log。初步验证日志 seekdock471-air-* 可归档。本次只更新测试，签名安装包仍为 470，未操作真机。

### 2026-12-21 iOS 471 传输速度来源

“影片 ↓”表示根据当前播放项日志增量估算的影片下载速度，“设备 ↓”表示整机接口接收流量，可能包含其他应用。主播放器、迷你条和使用说明统一区分来源。macOS 共享代码已更新，未重新发布 Mac 包。

macOS ProgressChecks 合成接口计数测试覆盖网络切换、其他应用同时下载、过期日志与计数重置。iPhone 18 Pro 模拟器 testManualReconnect 和 iPad Air 横屏 testDockExternalSeekExpiry 通过，本地样片观察到设备读数，未验证真机蜂窝与 Wi-Fi 切换。两份真机包签名及清单校验通过，未安装。

保留 .local-data/delivery/WWP-iOS-0.102.70-471-*、SHA256SUMS 和 .local-data/apple/ 下 WWP-iOS-0.102.70-471、signed471、sign471.py、sign471.log、snapshot471.log、ProgressChecks471、transfer471*.log。470 用于回退，首次测试链接诊断 transfer471-build.log 可归档。

### 2026-12-21 Android 0.95 胶片转盘和影片传输速度

播放中连续缓冲 800 毫秒后显示五孔胶片转盘与影片速度，按当前 MediaGrant 的媒体读取字节采样，排除 HLS 播放列表。数字约每 1.5 秒刷新，暂停和恢复时隐藏，保留超时提示。取址阶段仍单独显示请求状态。

API 37 独立模拟器测试本地 HTTP 样片，WWP_ANDROID_BUFFER=1 WWP_LIMITED_TRANSFER=1 配合 --direct --buffer --limited-transfer，限速每 250 毫秒 1024 字节，截图 4.0 KB/s、测试 3.9 KB/s，恢复至 15 秒。WWP_ANDROID_BUFFER=pause 配合 --direct --buffer --pause-buffer，暂停 32 秒后进度不变，恢复后推进至 17 秒。均无意外请求。0.94 覆盖安装 0.95 后冷启动邮箱登录页，签名一致，未包含本地样片。未测真机与 HLS 实际速率。

保留 .local-data/delivery/WWP-Android-0.95-debug.apk、SHA256SUMS、apps/android/app/build/outputs/apk/ 及 .local-data/android/reel95*。0.94 供回退。首次文字裁切与采样诊断可评估归档，最终速率截图 reel95d-rate-small.png。专用模拟器和 ADB 已关闭。

### 2026-12-21 iOS 冻结版本打包与续签

在 macOS 上先使用 snapshot-ios.py --compile 创建新版本未签名的 Release 和源码 ZIP。sign-snapshot-ios.py 从已校验的旧包复用有效描述文件及权限，只签本机冻结的新版本，不申请新证书、不续期、不安装。指定新的输出目录，后续 verify-ios-delivery.py 或 renew-ios.py 使用 --delivery 指向该目录。重放示例使用 470 的配置签 471，已有结果目录不能重复使用。

```sh
python3 apps/apple/sign-snapshot-ios.py 0.102.70 471 --profiles-from 0.102.69 470 --model iPhone16,1 --model iPhone19,7 --model iPad14,8 --model iPad19,1 --min-hours 72 --output .local-data/apple/repack471
```

本机重放两包覆盖四台，20 项工具测试通过，拒绝已有目录及剩余不足 120 小时的配置。renew-ios.py --rehearse 两包通过。四台暂无更晚本地配置。471 与 421 及 426 签名和钥匙串组一致，iPad19,1 在线为 426，另外三台离线。iPhone16,1、iPad14,8、iPad19,1 的开发包北京时间 12 月 24 日 21:40:29 到期，iPhone19,7 为 21:44:01。保留原 .local-data/delivery/WWP-iOS-0.102.70-471-* 文件作为安装来源，.local-data/apple/repack471/ 和 repack471-*.log 为可归档验证材料。工具变更从下一次冻结开始进入源码包。

## 2026-12-21 iOS 472 详情页

多版本或多集影片在辅助字号下将播放移到选集之后，自动连播和规格保留在下方。iPad mini 横屏最大字号双集 2160p 样例和 iPhone 单集模拟器 testLargeDock 通过，含播放和收起恢复。472 未装机。与 471 的签名、钥匙串组及有效期一致。
本机交付保留 .local-data/delivery/WWP-iOS-0.102.71-472-* 和 SHA256SUMS，signed-1 供 15 Pro 和两台 iPad，signed-2 供 18 Pro Max。构建与验收在 .local-data/apple/ 下的 WWP-iOS-0.102.71-472、signed472、sign472.log、snapshot472.log、detail472*。保留 471 回退，旧诊断日志可归档。

472 冻结后补充选集回归（仅工作树测试变更）。在 iPad mini 模拟器运行 testLargeDock 时设置 TEST_RUNNER_WWP_LARGE_SERIES=2，验证最大辅助字号下从第一集 2160p 切到第二集 1080p，播放按钮仍在首屏，模拟服务只收到 demo/next 取址并读到对应媒体请求，收起后显示第二集，暂停、恢复大画面和退出通过。日志 .local-data/apple/detail472-next-LargeDock.log。值 1 保留首集路径。

## 2026-12-21 iOS 473 窄屏大字号选集

辅助字号下精简选集图标，宽度不足 600 点的多版本详情将海报和信息移到播放选项后。iPhone 18 Pro 竖屏、iPad mini 横屏模拟器 testLargeDock（TEST_RUNNER_WWP_LARGE_SERIES=2）通过，截图确认手机首屏完整显示第一集和立即播放，切换后只读取第二集。未装机。
交付 .local-data/delivery/WWP-iOS-0.102.72-473-* 与 SHA256SUMS，签名分组和期限同 472，保留 472 回退。构建和验收在 .local-data/apple/ 的 WWP-iOS-0.102.72-473、signed473、snapshot473.log、sign473.log 和 detail473*，修复前截图及日志可归档。

## 2026-12-21 iOS 474 正在播放旁白

正在播放标签随迷你播放器更新多集名称，按播放请求和片源匹配。iPhone 18 Pro 模拟器 testLargeDock（TEST_RUNNER_WWP_LARGE_SERIES=2）核对第二集标签、暂停进度和跨发现及首页返回，只取址一次。testDockResume 电影最近播放和续播通过，未装机。
交付 .local-data/delivery/WWP-iOS-0.102.73-474-* 与 SHA256SUMS，签名分组、期限同 473，保留 473 回退。构建和验收在 .local-data/apple/ 的 WWP-iOS-0.102.73-474、signed474、snapshot474.log、sign474.log 和 detail474*，之前的测试日志可归档。

474 冻结后补充专区回归（工作树测试，未改安装包）。testPrivateLockedBackground 在 iPhone 18 Pro 模拟器检查片名，在 iPad Air 模拟器同时检查片名和章节名。先确认解锁续播时可检出标记，再检查主动退出后的首页和正在播放、后台返回的 PIN 页面及取消后的两个标签，无对应无障碍 label/value 或迷你播放控件。测试服务确认两次独立播放会话和注销。保留 .local-data/apple/privacy474-{phone,air}-PrivateLockedBackground.log。未覆盖实体锁屏或系统媒体面板。

474 冻结后新增 testPrivateControlCenter。iPhone 18 Pro 及 iPad Air 模拟器均在专区续播时锁定播放器、下拉控制中心，截图背景为黑，收起后要求 PIN，取消后检查首页及正在播放。iPhone 日志记录 cc-root-folder-view，Air 加入该元素断言。两个模拟器均未渲染媒体卡片，Air 有远程元素层次读取警告，不能据此断言系统媒体卡片或实体锁屏无泄露。保留 .local-data/apple/control474-{phone,air} 的 PNG、测试日志和导出附件，导出副本可归档。真机需播放带可辨识元数据的专区样片，分别检查控制中心和实体锁屏的标题、集名、画面与播放按键，返回须验证 PIN。

## 2026-12-21 iOS 475 专区屏幕捕获保护

系统报告 isSceneCaptured 时，替换专区视图、退出播放、重置 PIN 挑战。普通片库可用。模拟器 testPrivateCapture 使用 DEBUG 下的 UIWindowScene 捕获特征覆盖，iPhone 18 Pro 验证退出并再次进入，iPad Air 验证直接结束捕获后要求 PIN。未测试实际系统录屏、镜像、音频或实体锁屏，不保证屏蔽单帧截图。
交付 .local-data/delivery/WWP-iOS-0.102.74-475-* 与 SHA256SUMS，签名分组和期限同 474，未装机。保留 474 回退。.local-data/apple/ 下的 WWP-iOS-0.102.74-475、signed475、snapshot475.log、sign475.log、capture475* 为构建和验收材料，privacy475-phone* 初次编译失败日志可归档。

## 2026-12-21 iOS 476 专区入口保护普通播放

首页和我的共用 ZoneEntry。普通影片收起后进入专区先确认停播，捕获期间仅提示，保留原播放。iPhone 18 Pro 模拟器 testDockZone 默认及 TEST_RUNNER_WWP_CAPTURE_ZONE=1 均通过，两入口取消后进度继续，每轮取址一次。模拟捕获结束后未设置 PIN 的账号须验证密码。未验证实机录屏或镜像。
交付 .local-data/delivery/WWP-iOS-0.102.75-476-* 和 SHA256SUMS，签名分组和期限同 475，未装机，保留 475 回退。构建和验收在 .local-data/apple/ 下的 WWP-iOS-0.102.75-476、signed476、snapshot476.log、sign476.log、zone476*、zoneCapture476b*。初次断言错误的 zoneCapture476-phone 日志可归档。

## 2026-12-21 iOS 477 登录错误提示

Apple 登录及会话检查的 HTTP 408、504 按超时处理，409 不再误报影片地址不可用。iPhone 18 Pro 模拟器 476 testLoginRecovery（TEST_RUNNER_WWP_LOGIN_TIMEOUT=1）无响应 90077 ms 后原凭据重试，取消、限流、慢登录和退出通过。477 testConfirmationTransport 覆盖 404、408、409、504、410 以及确认连接断开，测试服务器逐次验证相同邮箱密码，最终进入片库且注销后零会话。macOS 14 目标类型检查通过，未运行 Mac 客户端。
交付 .local-data/delivery/WWP-iOS-0.102.76-477-* 和 SHA256SUMS，保留 476 回退，签名分组及期限不变。未更新真机。构建和验收在 .local-data/apple/ 下的 WWP-iOS-0.102.76-477、signed477、snapshot477.log、sign477.log、cold476* 和 login477*，往期登录诊断日志可归档。

## 2026-12-21 iOS 478 登录恢复

登录确认及恢复的只读 GET 在 10 秒内收到无 Retry-After 的 HTTP 408 时同 502/503/504，等一秒再查一次。登录请求遇到这些状态且有有效 Retry-After 时保留等待期限，不自动重发密码。iPhone 18 Pro 模拟器 testRestoreExpiry 在 477 复现 408 中断，478 通过 408/504 自动恢复、409 手动重试、408 指定等候 6 秒、401 后两次启动不再恢复。模拟服务共签发一次会话，检查 17 次，结束零会话。macOS 14 目标仅类型检查。未装机。
交付 .local-data/delivery/WWP-iOS-0.102.77-478-* 和 SHA256SUMS，保留 477 回退，签名分组及期限不变。构建和验收在 .local-data/apple/ 下的 WWP-iOS-0.102.77-478、signed478、snapshot478.log、sign478.log、expiry478b* 和 login478-mac.log，修复前 expiry478-phone* 可归档。

## 2026-12-21 Windows 0.92 登录确认与限流

只读会话检查在十秒内遇到不含 Retry-After 的 408 时也单次重试。登录和恢复遇到 408、429、502、503、504 的有效等待期限时，两个按钮及回车提交共同等待，仍可编辑凭据。HTTP 日期优先按服务器 Date 计算，当前窗口使用单调计时，关闭后不持久化。
macOS 上 .NET 10 CatalogChecks --confirmation 测试覆盖一次 408 恢复、429 提交、偏差一小时的 408 HTTP 日期、倒计时到期和取消。Windows x64 自包含交叉发布，NSIS 安装程序解包核对 538 个文件，ZIP 验证通过。未在 Windows 运行界面或安装。保留 .local-data/windows/v92/ 发布目录、构建测试日志和安装程序，交付 .local-data/delivery/WWP-Windows-x64-0.92-Setup.zip 及 SHA256SUMS。共享库仍为 0.91，保留 v91 回退，早期构建日志可归档。

0.92 打包后补充 Windows 回环 HTTP 回归。启动 node --import tsx apps/apple/test-online.mjs --catalog-only --windows-restore，服务就绪后用另一终端执行 dotnet run -c Release --project apps/native-tests/CatalogChecks.csproj -- --windows-restore，完成后停止服务并检查统计。macOS 本机经 .NET 10 验证原会话遇到 408 自动复查一次，503 使用相差一小时的服务器 Date 和绝对 Retry-After 计算两秒等待，等待期间没有提前复查，之后由新建客户端恢复同一会员并成功切换账号。两次登录、六次检查、两次注销，无意外请求或残留会话。另测 --android-keep 配合 --windows-access 和 --confirmation-transport 两组通过。测试客户端负责按返回期限等待，未执行 WPF 界面。记录保留在 .local-data/windows/v92/ 的 loopBuild.log、windows-restore.log、android-keep.log 和 confirmation-transport.log。

### 478 覆盖升级检查

2026-12-21 14:06 只读实机检查，iPad19,1 在线匹配 426，其余三台离线。478 与 421 和 426 的签名身份及钥匙串组一致。无更晚本地描述文件，iPhone19,7 期限为北京时间 12 月 24 日 21:44:01，其他三台为 21:40:29。未装机。
模拟器 test-upgrade-resume.py，iPhone 18 Pro 421 至 478 --login-upgrade email，iPad mini 426 至 478 --parent-lock --parent-cooldown 均通过。两轮各一次邮箱登录、两次会话校验，注销后无残余会话。mini 保留第 9 秒进度，PIN 等待由 29 秒降至 19 秒，普通首页和正在播放未显示专区内容。保留 .local-data/apple/upgrade478-current.app、upgrade438-from421.app、upgrade438-from426.app、from421to478.log、from426to478.log、preflight478.log、renewal478.log。历史模拟器升级日志可归档。

478 冻结后补充升级播放回归。工作树 testUpgradeResume 目标 457 及以上时旧版以邮箱登录，新版使用邮箱专用模拟环境，测试服务要求邮箱接口且拒绝通行码路径。iPhone 18 Pro 模拟器 test-upgrade-resume.py 使用 upgrade438-from421.app 和 upgrade478-current.app，参数 --restore-unavailable --background-before-upgrade。421 保存 00:10，后台退出后覆盖 478，首次恢复遇到 503 和 8 秒等待，手动重试无需输密码。最近播放显示 00:10，实播至 00:13，收起后暂停于 00:16，跨标签返回并关闭，立即重启保持 00:16。退出再启动回到登录页。模拟服务一次登录、四次校验、两次同一影片取址，零异常和残留会话。保留 .local-data/apple/resume421to478.log。未更新实机。

## 2026-12-21 iOS 479 迷你播放重连

缓冲满 8 秒时迷你条提供立即重连，继续显示胶片、速率及暂停和关闭，按当前播放请求、片源、权限与播放器实例校验后复用全屏重连逻辑。testManualReconnect 在 iPhone 18 Pro（TEST_RUNNER_WWP_MINI_RECONNECT=1，先断流再收起）及 iPad Air 横屏（early，先收起切换到我的再断流）模拟器通过。两轮均约 12.32 秒手动重连，两次取址，无意外请求。实机尚未更新。
交付 .local-data/delivery/WWP-iOS-0.102.78-479-* 及 SHA256SUMS，签名分组与到期时间同 478，保留 478 回退。构建与验收位于 .local-data/apple/ 下的 WWP-iOS-0.102.78-479、signed479、snapshot479.log、sign479.log 和 mini479*。mini479shots 导出副本可归档。

479 冻结后补充 testCancelReconnect，TEST_RUNNER_WWP_MINI_RECONNECT=1。iPhone 18 Pro 模拟器本地断流，00:12 收起后点重连，在替换地址尚未返回时点迷你关闭。确认等待期间不提供重复重试或暂停，关闭后正在播放回到最近播放。服务端仅一个挂起请求且已取消，取址尝试 1、2、1，第三次来自新播放会话。详情页保留 00:12，重新播放到 00:16，零意外请求。保留 .local-data/apple/mini479-phone-CancelReconnect.log。未改安装包或更新实机。

## 2026-12-21 iOS 480 迷你播放器等待期间暂停

替换地址或媒体尚未就绪时可在迷你条要求暂停，保持速度显示，准备好后由用户恢复。退出和新建播放会话时重置。iPhone 18 Pro 模拟器 TEST_RUNNER_WWP_MINI_RECONNECT=pause，testManualReconnect 延迟 6.5 秒，恢复后保持 00:12 再等待三秒，点播放推进至 00:17。testCancelReconnect 暂停后关闭，挂起请求取消一次，新会话从 00:12 播至 00:16。未装机。
本机交付 .local-data/delivery/WWP-iOS-0.102.79-480-* 与 SHA256SUMS，签名分组和期限同 479，保留 479 回退。构建和验收在 .local-data/apple/ 下的 WWP-iOS-0.102.79-480、signed480、snapshot480.log、sign480.log、pause480*，往期断流日志可归档。

## 2026-12-21 iOS 481 等待期间撤销暂停

迷你条加载时允许再次点击撤销本次暂停，仅对已完成定位且允许自动播放的播放器生效。iPhone 18 Pro 模拟器 testManualReconnect，TEST_RUNNER_WWP_MINI_RECONNECT=undo 恢复至 00:19，随后补充就绪时传递暂停意图，disconnect 模拟断开音频设备后仍保持 00:12，pause 保持 00:12 再主动播放至 00:17。每次两次取址，零意外请求。未验证实体耳机、未装机。
交付 .local-data/delivery/WWP-iOS-0.102.80-481-* 与 SHA256SUMS，签名分组和期限同 480，保留 480 回退。构建及验收位于 .local-data/apple/ 下的 WWP-iOS-0.102.80-481、signed481、snapshot481.log、sign481.log、undo481*、disconnect481*、pause481*。旧重连测试日志可归档。

### 481 重连时换集回归

iPhone 18 Pro 模拟器用 TEST_RUNNER_WWP_MINI_RECONNECT=replace 运行 testCancelReconnect。第一集 00:12 手动重连并点暂停，换集后旧请求取消一次，第二集从 00:00 播放至 00:02，返回第一集仍可从 00:12 继续。两次成功取址，零意外请求。仅新增测试，未重新打包。验证日志 .local-data/apple/replace481-phone-CancelReconnect.log，历史同类日志可归档。

## 2026-12-21 iOS 482 重连中音频中断

迷你条加载时收到音频断开信号即显示原因与速度，隐藏不能生效的暂停操作，防止延迟点击改变播放意图。就绪后仍需主动恢复。iPhone 18 Pro 模拟器 testManualReconnect 的 disconnect 在 00:12 保持暂停，点击后至 00:17，undo 正常撤销暂停。两组各两次取址，零意外请求。未验证真实耳机和实体设备。
本机交付 .local-data/delivery/WWP-iOS-0.102.81-482-* 与 SHA256SUMS，签名分组和期限同 481，保留 481 回退。构建与验证在 .local-data/apple/ 下的 WWP-iOS-0.102.81-482、signed482、snapshot482.log、sign482.log、disconnect482*、undo482*，早期诊断日志可归档。

### 482 iPad 横屏重连中展开播放器

iPad Air 模拟器用 TEST_RUNNER_WWP_MINI_RECONNECT=expandDisconnect 运行 testManualReconnect。迷你条手动重连期间模拟音频断开，通过“正在播放”回到加载画面。就绪后全屏显示断开原因，进度保持 00:12，点击继续后播放推进。诊断记录、退出后续播入口验证通过，取址两次，无意外请求。日志 .local-data/apple/expand482-air-ManualReconnect.log。仅增加回归测试，未重打包。

## 2026-12-21 iOS 483 全屏撤销加载期间的暂停

迷你条点暂停后，在加载期间展开播放器可点“撤销暂停”。仅当前播放请求仍处于等待暂停且无音频中断时生效。testManualReconnect 配合 TEST_RUNNER_WWP_MINI_RECONNECT，iPad Air 横屏模拟器 expandUndo 从 00:12 恢复至 00:17，iPhone 18 Pro 模拟器 expandDisconnect 隐藏撤销按钮，保持 00:12 到主动继续后至 00:16。均取址两次，零意外请求。未装机，真实耳机待测。
本机交付 .local-data/delivery/WWP-iOS-0.102.82-483-* 与 SHA256SUMS，签名分组和期限同 482，保留 482 回退。构建与验证位于 .local-data/apple/ 下的 WWP-iOS-0.102.82-483、signed483、snapshot483.log、sign483.log、expand483-*。早期同类诊断日志可归档。

## 2026-12-21 iOS 484 全屏重连暂停

全屏重连等待期间可直接暂停或撤销暂停，首次取址不显示新增操作。迷你条和全屏共用暂停状态，检查操作来自当前界面。testManualReconnect 使用 TEST_RUNNER_WWP_MINI_RECONNECT，iPad Air 横屏模拟器 fullPause 在 00:12 暂停，双击后至 00:15。iPhone 18 Pro 模拟器 expandUndo 验证迷你条暂停并从全屏撤销。各两次取址，无意外请求。未装机。
本机交付 .local-data/delivery/WWP-iOS-0.102.83-484-* 与 SHA256SUMS，签名分组和期限同 483，保留 483 回退。构建及验证在 .local-data/apple/ 下的 WWP-iOS-0.102.83-484、signed484、snapshot484.log、sign484.log、full484-*、undo484-*。旧同类诊断日志可归档。

## 2026-12-21 iOS 485 重连等待时双击暂停

全屏重连等待时，画面背景双击和暂停按钮共用判断，按钮位于手势层上方。testManualReconnect 设置 TEST_RUNNER_WWP_MINI_RECONNECT=tapPause，iPad Air 横屏、iPhone 18 Pro 竖屏模拟器分别在宽度 12%、50%、88% 位置双击，依次暂停、撤销、暂停。就绪后保持 00:12，双击继续。各两次取址，无意外请求。未装机。
本机交付 .local-data/delivery/WWP-iOS-0.102.84-485-* 与 SHA256SUMS，签名分组和期限同 484，保留 484 回退。构建及验证在 .local-data/apple/ 下的 WWP-iOS-0.102.84-485、signed485、snapshot485.log、sign485.log、tap485-*。旧同类日志可归档。

### 485 直接升级验证

2026-12-21 只读预检 preflight485.log，实机 IPA 严格签名通过，与 421、426 的签名身份和钥匙串组一致。iPad19,1 在线匹配 426，另外三台离线，未安装。有效期北京时间 12 月 24 日 21:40:29，iPhone19,7 至 21:44:01。
本机 .local-data/apple/ 中从共享模拟器构建目录复制的 upgrade485-current.app 及其原件 Assets.car 与签名不符，禁止作为验证基线。独立 CONFIGURATION_BUILD_DIR=upgrade485-products 重建 Debug 模拟器版并通过严格签名校验。保留 upgrade485-products/WWP.app、upgrade485-build.log、upgrade438-from421.app、upgrade438-from426.app、preflight485.log 和 from421to485.log、from426to485.log。签名异常副本及早期验证日志可归档。
test-upgrade-resume.py 在 iPhone 18 Pro 421→485 使用 --restore-unavailable --background-before-upgrade，503 恢复后无需重输密码，立即重启后保留 00:16。iPad mini 426→485 使用 --parent-lock --parent-cooldown，公开影库隐藏专区卡片，PIN 等待从 29 秒变为 19 秒，解锁后同一集重新取址。两轮各登录一次，零意外请求，注销后零活跃会话。

### 485 旧通行码迁移与独立模拟器构建

macOS + Xcode，使用专用已启动的 iOS 模拟器。执行 python3 apps/apple/test-upgrade-resume.py "$UDID" .local-data/apple/upgrade438-from421.app --build-current .local-data/apple/upgrade485-login --login-upgrade passcode。--build-current 需要全新目录，禁止写入共享 DerivedData，重用已验证版本时用第二个 .app 路径代替该选项。两份应用均预检并在安装前再次严格验证。已验证拒绝已有目录、共享构建子目录、冲突参数及 Assets.car 损坏样本。
iPhone 18 Pro 模拟器 421→485。旧版通行码会话退出，升级提示改用邮箱，重启仍只有邮箱登录。改用邮箱成功后立即重启仍能进入影库，再注销。模拟服务两次登录、四次校验、零意外请求、零残留会话。旧版首次进入首页即强制退出有一轮未出现迁移提示，原因未确定，最终用旧版退到系统后台再覆盖的流程通过，未证明旧版强制退出稳定。
本机保留 .local-data/apple/upgrade485-login/WWP.app、legacyHome485.log 和异常样本 legacyEmail485.log。早期 legacy485.log、legacyRetry485.log 可归档。本轮仅调整测试工具及用例，485 实机包不变。

## 2026-12-21 iOS 486 缺少登录标记时处理旧记录

421 在首次进入影库后强制退出，覆盖前后偏好中的登录标记均缺失，485 未提示迁移。iOS 邮箱模式下，缺标记时用独立临时会话检查云端钥匙串记录，清除可读的旧记录，有效记录提示重新登录并尽力注销服务端会话。不会将凭据装入当前登录会话。此规则也适用于重装后遗留的记录，网络不可用时无法保证远端注销。
iPhone 18 Pro 模拟器 test-upgrade-resume.py --login-upgrade passcode --terminate-after-login，421→486 复现缺标记，正确提示、邮箱登录、重启恢复和注销通过。正常 --login-upgrade email 保留标记且只登录一次。模拟服务两组均零异常、零残留。未安装到实机。
本机交付 .local-data/delivery/WWP-iOS-0.102.85-486-* 与 SHA256SUMS，签名分组和期限同 485，保留 485 回退。构建及验证在 .local-data/apple/ 下的 WWP-iOS-0.102.85-486、signed486、snapshot486.log、sign486.log、upgrade486-login、abrupt485.log、abrupt486.log、normalEmail486.log。早期同类日志可归档。

## 2026-12-21 iOS 487 登录后立即退出

钥匙串写入成功后在显示影库前原子写入 Application Support/LoginMarkers，仅包含站点名称。旧偏好仍可读取并保留兼容写入。注销、凭据过期或缺失时清理两处。标记写入失败时仍依赖旧偏好。iPhone 18 Pro 模拟器 testDurableEmailLogin 禁用偏好写入，登录后首页出现立即终止，重启恢复，注销后重启回登录页。421→487 --login-upgrade email 旧偏好升级通过。两轮各登录一次、校验两次、零异常、注销后零会话。未装机。
本机交付 .local-data/delivery/WWP-iOS-0.102.86-487-* 与 SHA256SUMS，签名分组和期限同 486，保留 486 回退。构建及验证在 .local-data/apple/ 下的 WWP-iOS-0.102.86-487、signed487、snapshot487.log、sign487.log、upgrade487-login、marker487-phone.log、normalEmail487.log。旧同类测试日志可归档。

## 2026-12-21 iOS 488 主动注销与会话过期

注销时原子写入空标记，避免进程退出时旧偏好未清除引起过期误报。首次登录仍兼容旧版。iPhone 18 Pro 模拟器 testDurableEmailLogin 用启动参数重现旧偏好残留，487 误报，488 通过。iPad mini 模拟器 testLocalLoginExpiry 验证自然过期提示仅一次。iPhone 421→488 --login-upgrade email 保留登录，主动退出后重启无误报。均使用本地测试服务，未装机。
本机交付 .local-data/delivery/WWP-iOS-0.102.87-488-* 与 SHA256SUMS，签名分组和期限同 487，保留 487 回退。构建及验证在 .local-data/apple/ 下的 WWP-iOS-0.102.87-488、signed488、snapshot488.log、sign488.log、upgrade488-login、stale487-phone.log、stale488-phone.log、expire488-mini.log、normalEmail488.log。旧同类日志可归档。

## 2026-12-21 iOS 489 邮箱账号校验

Apple 邮箱模式首次认证和刷新会员权限时，若 auth/check 明确返回 member.emailAccount 为 false 则拒绝登录或结束已有会话，尝试注销。旧服务端省略该字段时保留已有的邮箱登录绑定逻辑。对照 main 的 apps/api/src/server.ts authPayload，未调用生产服务。
iPhone 18 Pro 模拟器 testEmailIdentityChange 覆盖首次拒绝、保留输入重试、刷新拒绝和重启不恢复。testRenewedLogin 验证省略字段时刷新并跨原始有效期恢复。Mac 本机编译 MacStreamChecks489，--mac-stream --search-scopes --keep-login 通过。均使用本地服务，零异常请求及残留会话。未重发 Mac，未装机。
本机交付 .local-data/delivery/WWP-iOS-0.102.88-489-* 与 SHA256SUMS，签名分组和期限同 488，保留 488 回退。构建及验证在 .local-data/apple/ 下的 WWP-iOS-0.102.88-489、signed489、snapshot489.log、sign489.log、identity489-phone.log、renew489-phone.log、MacStreamChecks489、mac489-*.log。旧同类日志可归档。

### 489 家长 PIN 恢复与验证过期

模拟器测试切换到 -emailOnlyFixture，服务端断言不调用旧通行码登录。iPhone 18 Pro testParentRecovery 拒绝会员编号相同但 emailAccount 为 false 的临时登录、错误密码和其他会员；服务暂时不可用后等待重试，验证设锁账号成功后可改 PIN，重启后旧 PIN 失效。iPad mini testParentExpiry 验证切后台和 90 秒超时均撤销尚未完成的重置，原 PIN 仍能解锁。两轮均无取址、异常请求或残余会话。保留 .local-data/apple/recovery489-phone.log、expiry489-mini.log，旧回归日志可归档。本轮仅更新测试，未重打包或装机。

### 489 重置家长 PIN 时取消和切后台

新增 testParentCancelRecovery。iPhone 18 Pro 模拟器在临时账号确认过程中手动取消，随后在第二次验证的注销响应延迟 10 秒期间切后台再进入。重新打开的表单不能直接提交，没有显示新 PIN 输入区或专区，原 PIN 仍能解锁。模拟服务确认一次校验中止、两次临时会话注销、主会话保留到主动退出，零异常及残留。首次自动化返回时按钮尚不可点击，改为等待可点击后复测通过。保留 .local-data/apple/retryPIN489-phone.log，首次 cancelPIN489-phone.log 可归档。仅补测试，未装机。

## 2026-12-21 iOS 490 家长账号键盘提交

家长账号验证从邮箱下一步进入密码，密码按前往提交，和按钮共用有效性、处理中及重试等待检查。iPhone 18 Pro 模拟器 testParentLandscape 在横屏通过纯邮箱键盘输入验证，确认新 PIN 输入框及取消可操作。testParentRecovery 验证等待 8 秒时回车不能提前提交，等待结束可重试，重启后仅新 PIN 有效。Mac 本机 MacStreamChecks490 的 --search-scopes --keep-login 通过，未测 Mac 家长锁键盘交互。未装机。
本机交付 .local-data/delivery/WWP-iOS-0.102.89-490-* 与 SHA256SUMS，签名分组和期限同 489，保留 489 回退。构建及验证在 .local-data/apple/ 下的 WWP-iOS-0.102.89-490、signed490、snapshot490.log、sign490.log、land490-phone.log、recovery490-phone.log、MacStreamChecks490、mac490-*.log。旧同类日志可归档。

## 2026-12-21 iOS 491 PIN 输入提交

iPad 与 Mac 输入 6 位后保留焦点，PIN 输入框提交和按钮共用检查。iPhone 仍在输满 6 位后收键盘。iPad Air 模拟器 testParentLandscape 的 field.typeKey("\n") 验证错误 PIN 及新 PIN 确认，testParentCooldown 验证 5 位不提交、等待期间不可解锁、重启后保留等待、期满解锁。独立 XCUIKeyboardKeyReturn 及 "\r" 事件在模拟器未能提交，重启仍未通过，不能据换行输入测试宣称实体键盘可用。iPhone 横屏触屏流程通过，Mac 本机 MacStreamChecks491 仅验证登录恢复。未装机。
本机交付 .local-data/delivery/WWP-iOS-0.102.90-491-* 与 SHA256SUMS，签名分组和期限同 490，保留 490 回退。构建及验证位于 .local-data/apple/ 下的 WWP-iOS-0.102.90-491、signed491、snapshot491.log、sign491.log、lf491-air.log、cool491-air.log、touch491-phone.log、MacStreamChecks491、mac491-*.log。保留 bootPress491-air.log 和 cr491-air.log 用于对照，早期同类日志可归档。

### 491 iPad 输入事件对照

iPad Air 模拟器 testParentLandscape 增加 TEST_RUNNER_WWP_PIN_KEY 选项。默认或 newline 向 PIN 框发送 LF，验证通过。return、enter 分别发 XCTest 的 Return、Enter，未触发 PIN 提交。password-return 用 LF 通过 PIN 步骤后在普通家长账号密码框发 Return，同样未提交，模拟服务只观察到初次登录。实体键盘行为仍待验证。临时诊断观察到焦点保持，SwiftUI 未收到提交。原生输入框与 UIKeyCommand 试验未改善，已全部撤销，OnlineLibrary.swift 与 491 交付快照逐字节相同。仅保留测试选择器，未重打包。
.local-data/apple/ 下保留 baseline492-air.log、enter492-air.log、control492-air.log、diag492-air.log。native492-air.log 与 command492-air.log 可归档。492 为实验日志编号，当前应用仍是 491。

## 2026-12-21 iOS 492 最近播放清除与同步冲突

最近播放和全部进度行提供可见清除按钮，保留左滑、确认范围和同步流程。迷你播放器当前文件禁用清除。修复登录后首次同步随登录视图消失被取消的问题，等待当前会话的同步完成。iPhone 18 Pro 和 iPad Air 模拟器 testDockResume 检查暂停时禁删、取消后续播及删除最后一项。TEST_RUNNER_WWP_REMOVE_FROM_RECENT=1，testKeepRemoteRemoval 在修复前两次重启未显示冲突选项，修复后 iPhone 选择站点恢复 9 秒，零写入。iPad testSyncedRemoval 选择保留本机一次写入清除，关闭同步重启保持。Mac 本机 MacStreamChecks492 配合 TEST_RUNNER_WWP_SYNC_CHECK=1，样片同步条数 1→0。仅本地服务，未装机。
本机交付 .local-data/delivery/WWP-iOS-0.102.91-492-* 与 SHA256SUMS，签名分组和期限同 491，保留 491 回退。构建及验证位于 .local-data/apple/ 下的 WWP-iOS-0.102.91-492、signed492、snapshot492.log、sign492.log、recent492-*、fixSync492-phone.log、syncLocal492-air.log、MacStreamChecks492、mac492-*.log。保留 retrySync492-phone.log 对照，最初 sync492-phone.log 和 sync492*.png 可归档。

## 2026-12-21 iOS 493 最近播放内处理同步冲突

“最近播放”及全部进度列表复用首页的冲突选择与隐私检查，最后一条被清除后仍可重试和决策。iPhone 18 Pro 模拟器 testKeepRemoteRemoval 重启后在最近播放选择站点，恢复 9 秒且零写入；iPad Air testSyncedRemoval 设置 TEST_RUNNER_WWP_RECENT_SYNC_RETRY=1 先遇 503 再就地重试，重启后选择本机，单次写入清除。两者均用 TEST_RUNNER_WWP_REMOVE_FROM_RECENT=1。iPhone testRestrictedConflict 复核首页和最近播放文字与按钮标签均不显示受限片名、集名和位置。仅模拟服务，未装机。
本机交付 .local-data/delivery/WWP-iOS-0.102.92-493-* 与 SHA256SUMS，签名分组和期限同 492，保留 492 回退。构建及验证在 .local-data/apple/ 下的 WWP-iOS-0.102.92-493、signed493、snapshot493.log、sign493.log、recentSync493-phone.log、syncLocal493-air.log、private493-phone.log。旧同类日志可归档。

## 2026-12-21 iOS 494 多条进度冲突重试

最近播放和全部进度列表同步时保留面板并禁用操作。同一批选择遇到未确认响应仍展开，新冲突重新选择。iPhone 18 Pro 模拟器用 TEST_RUNNER_WWP_CHOICES_FROM_RECENT=1 跑 testRetryProgressChoices，从专区全部进度列表保留第 96 集本机进度、第 97 集站点 19 秒，失败后直接再应用，刷新核对并注销。模拟服务零异常请求、零残留会话。未装机。
本机交付 .local-data/delivery/WWP-iOS-0.102.93-494-* 与 SHA256SUMS，签名分组、钥匙串和期限同 493，保留 493 回退。构建与验证在 .local-data/apple/ 下的 WWP-iOS-0.102.93-494、signed494、snapshot494.log、sign494.log、choices494-phone.log，早期 multi494、multiList494、retryList494 诊断日志可归档。

### 494 iPad Air 确认丢失回归

iPad Air 模拟器使用 TEST_RUNNER_WWP_CHOICES_FROM_RECENT=1 运行 testLostProgressAck。模拟服务先保存并检查内部响应成功，再向客户端返回 503。全部进度列表的两项选择仍然可见，重新应用后刷新核对第 96 集本机 3.915 秒、第 97 集站点 19 秒。全程 6 次读取、仅 1 次写入，注销后零残留会话和意外请求。证据 .local-data/apple/ack494-air.log。本次只验证同一会话中的重试，未覆盖强退后重启或生产服务。

## 2026-12-21 iOS 495 同步确认丢失后重启

POST 前在账号进度快照中保存待回读条目，仅当快照中的本机记录仍一致、服务端回读精确匹配才采用确认结果。发生版本冲突、回读不匹配、采用站点记录或关闭同步时清除。旧快照可不带该字段。
模拟器 testLostProgressAck 打开 TEST_RUNNER_WWP_CHOICES_FROM_RECENT=1 和 TEST_RUNNER_WWP_ACK_RESTART=1。模拟服务保存后返回 503，强退重启再用 PIN 解锁专区。iPhone 18 Pro 自动恢复第 96 集 3.946 秒和第 97 集 19 秒，6 读 1 写。iPad Air 增加 TEST_RUNNER_WWP_ACK_CHANGED=1，模拟另一设备把第 97 集改为 21 秒，仅此集提示冲突，采用站点后 7 读 1 写，第 96 集仍为 3.942 秒。两轮零异常请求与残余会话。未实机安装。
本机 .local-data/delivery/WWP-iOS-0.102.94-495-* 和 SHA256SUMS 已验证，四台设备签名、期限和钥匙串同 494，保留 494 回退。构建验证在 .local-data/apple/ 的 WWP-iOS-0.102.94-495、signed495、snapshot495.log、sign495.log、verified495-phone.log、changed495-air.log。初测 restart495-phone.log 可归档。

### 495 跨端续播和 main 本地回归

macOS arm64 重编 MacStreamChecks 与 .NET 10 CatalogChecks。WWP_SYNC_CHECK 的 Mac 播放测试通过。通过 apps/native-tests/member-api.mjs --member-api --handoff 使用原生工作树 BFF（server.ts SHA256 前缀 833f92e281cc），AVPlayer 上传 3.065311583 秒，Windows 核心在 macOS 读取并用 FFmpeg 校验两个位置的画面，写回 12.5 秒，Mac 续播至结束，服务端列表清空。未运行 Windows GUI。
iPhone 18 Pro 模拟器 testMemberAPI --sync 在同一份 BFF 源码上通过。WWP_API_ROOT 指向 main 工作树（eaacee8，server.ts 含未提交修改，SHA256 前缀 7a30faa8cc57）的 --local-only 也通过。进度接口 GET 404，未写入，取消删除后仍能按原位置续播。两轮均为本机隔离服务及样片，未部署或核验线上站点。
保留 .local-data/apple/ 下的 MacStreamChecks495、mac495-build.log、mac495-sync.log、dotnet495.log、handoff495.log、member495-phone.log、main495-phone.log。旧同类检查程序与日志可归档。未改动交付包。

### 495 进度接口接入 main 隔离演练

在 .local-data/sync/main495/ 内用 main eaacee8 工作目录的 apps/api/src 和配置做副本，依赖目录 node_modules、apps/api/node_modules、tools、packages、apps/web 链接到原工作树，仅供本机验证。保留 progress.patch（SHA256 4ab5d2e2be826c305b4d106b8678fcede015574efeeb0c9d606519ddc08d781e），内容为原生分支工作区 server.ts 的 git diff -U2 和两份 member-progress*.ts 新文件。原始三行上下文与 main 新增的 memberCollections.forViewer 不兼容，缩短上下文后保留该逻辑，git apply --check 在 main 通过。实际只应用到副本。未改动 main 或线上服务。
unit.log 四项均通过。设置 WWP_API_ROOT 为副本绝对路径，member-api.mjs --ios 对 iPhone 18 Pro 模拟器执行 --sync，及 MacStreamChecks495 --member-api --handoff 两轮通过。ios.log、handoff.log、dotnet.log 保留。Mac 3.070 秒，macOS 上的 Windows 核心写回 12.5 秒，Mac 播至片尾后服务端为空。非 Windows 桌面实测。tsc -p apps/api 的 baseline.log 与 types2.log 逐字节相同，main 既有 notion-source.ts:2015 TS2345 仍未解决。types.log 是未挂齐依赖的初测日志，可归档。

### 495 iOS 与 Windows 核心双向续播

apps/native-tests/member-api.mjs 和 WWPUITests/OnlineTests.swift 增加 iOS --sync --handoff 联测，沿用 Mac 的 .NET 独立会话。先构建 Debug net10.0 CatalogChecks，确保 dotnet、FFmpeg 在 PATH，WWP_API_ROOT 指向含进度接口的隔离副本，执行 node --import tsx apps/native-tests/member-api.mjs --ios "platform=iOS Simulator,id=<模拟器 UDID>" --sync --handoff。检查两次邮箱登录、进度请求顺序、三次播放授权、Windows 核心解码与 12.5 秒写回、iOS 恢复播放及最终清除、两次注销。
本机 .local-data/sync/main495/peer-phone.log 为 iPhone 18 Pro 5.321 秒，peerRetry-air.log 为 iPad Air 5.368 秒，后者增加了续播后列表保存至 13 至 19 秒的断言，peer-mac.log 为 Mac 3.085 秒回归。iPad 初测 peer-air.log 在首次同步前超时，未确定原因，增加操作日志后复跑通过。air-screen.png、air-small.png、初测日志可归档。使用本机样片、模拟器与 macOS 上的 Windows 核心，未验证实机或 Windows 桌面。本轮只改测试，未更新安装包。

## 2026-12-21 iOS 496 最近播放主动刷新

已开启同步且具备权限时，最近播放及全部进度列表支持下拉和工具栏同步，正在播放空页也有同步入口。同步中和待处理冲突不重复请求。iPhone 18 Pro 下拉、iPad Air 按钮分别通过 member-api.mjs --ios --sync --handoff，Windows 核心写回 12.5 秒后，列表、详情和实际播放更新，重新保存至 13 到 19 秒。使用模拟器、macOS 上的 .NET 核心和 495 隔离副本，日志 .local-data/sync/main495/pull496-final.log、button496-air.log。iPad Air testSyncedRemoval 复核 503 重试、清除冲突与空页按钮。未实机安装或上线。
本机 .local-data/delivery/WWP-iOS-0.102.95-496-* 和 SHA256SUMS 已验证，四台设备签名、期限和钥匙串同 495，保留 495 回退。构建验证在 .local-data/apple/ 的 WWP-iOS-0.102.95-496、signed496、snapshot496.log、sign496.log、syncLocal496-air.log。初测 pull496-phone.log 可归档。

### 496 空列表接收其他会话的新进度

扩展 member-api.mjs --ios --sync --handoff 与 testMemberAPI。关闭同步并清除本机记录时空页无同步按钮。重开同步、清除最后一条后，独立会员会话 GET 确认站点为空，再用当前修订号写回同一影片 8.5 秒。正在播放空页点击同步只读一次，列表显示 00:08。再次清除后核对首页和站点均为空。iPhone 18 Pro 和 iPad mini (A17 Pro) 模拟器通过，日志 .local-data/sync/main495/empty496-phone.log 与 empty496-mini.log。前段跨端续播使用 macOS 上的 Windows 核心，后段新增记录使用隔离 BFF 的独立 API 会话。仅改测试，未重打包或装机。

## 2026-12-21 iOS 497 顶部按钮横滑

右上控件移至顶部后，54 点保留区阻止从倍速和时间按钮起手横滑。现允许从可见右上工具区水平起滑，保留点按、竖滑限制和底部进度条。testLongSwipe 和 testLandscapeLongSwipe 使用邮箱登录，短暂提示改为立即轮询。iPhone 18 Pro 模拟器 496 复现从倍速按钮左滑停在 31:35。497 通过横竖屏半幅 661 秒、横屏从两个按钮分别退到 00:02、撤销、面板点按、两边双击、锁定和边缘 36 分钟往返。iPad mini 模拟器 497 一小时本地样片验证微调不到一秒、10% 屏宽 6 秒、半幅 661 秒、最大 36 分钟、指定时间跳转及片源变短后从头播放。未装机。
本机 .local-data/delivery/WWP-iOS-0.102.96-497-* 与 SHA256SUMS 已验证，四台设备签名、期限和钥匙串同 496，保留 496 回退。构建验证在 .local-data/apple/ 的 WWP-iOS-0.102.96-497、signed497、snapshot497.log、sign497.log、land497-phone.log、long497-mini.log。保留复现 landPoll496-phone.log，初测 land496、landRetry496、landFinal496、long496 日志可归档。

## 2026-12-21 iOS 498 双击提示计时

497 模拟器连续双击间隔接近 1.5 秒时，录像中播放已恢复但提示消失。旧提示到期时增加序号核对，避免清除下一次操作的反馈。旧 doubleTapSeconds 只控制键盘跳转，画面双击仍为暂停或继续。testPictureTaps 使用旧值 30 秒，单独检查每个隐藏控件边缘的连续暂停、继续与时钟增量，避免相反方向的错误跳转互相抵消。iPhone 18 Pro 和 iPad Air 模拟器各横竖屏合计 28 次双击通过，横滑仍有效，无残留会话。未实机安装。
本机 .local-data/delivery/WWP-iOS-0.102.97-498-* 和 SHA256SUMS 已验证，四台设备签名、期限和钥匙串同 497，保留 497 回退。构建验证在 .local-data/apple/ 的 WWP-iOS-0.102.97-498、signed498、snapshot498.log、sign498.log、picture498-phone.log、picture498-air.log。picture497-phone.log、pictureRetry497-phone.log 和 pictureRetry497/ 录像与诊断可归档。

## 2026-12-21 iOS 499 播放手势反馈

手势提示按每次反馈的标识计时，拖动时不清除，结束后普通提示保留 1.5 秒，临时提示 2 秒。外部音量、音量确认和画面比例延迟任务核对当前值。模拟器使用邮箱登录，iPhone 18 Pro testUndoVolume 模拟迟到回调，65% 降到 31% 后撤销，再次播放重复滑动仍为 31%。testRouteBeforeRestore 模拟输出切换，旧音量未恢复，新输出上滑至 17%。iPad Air testRestoreBrightness 验证亮度与声音恢复按钮不重叠、分别点击及旋转和锁定。XCTest isHittable 返回 false，改为实际点击并核对操作结果。未验证真机系统音量、实际耳机切换及连续操作精确撞上超时时刻。
本机 .local-data/delivery/WWP-iOS-0.102.98-499-* 和 SHA256SUMS 已验证，签名分组、期限和钥匙串同 498，保留 498 回退，未装机。工作集 .local-data/apple/ 下 WWP-iOS-0.102.98-499、signed499、snapshot499.log、sign499.log、volume499-phone.log、brightTap499-air.log、route499-phone.log。初测 brightness499-air.log 和历史测试录像可归档，内置盘余约 4 GiB，未清理。

### 499 设备基线与覆盖回归

12 月 21 日 16:56 macOS 运行 verify-ios-delivery.py --check-before-upgrade，421 与 mini 426 签名和钥匙串组均匹配，mini 实机可读 426，另三台离线，全设备预检未通过。--check-renewal 未发现更晚的本机描述文件，现有包有效至 12 月 24 日 21:40（iPhone 18 Pro Max 为 21:44）。未安装或续期。
test-upgrade-resume.py 新增 --touch-swipe-after-upgrade，与键盘参数互斥。保留原快捷键流程，421 到 499 模拟器 Command-Right 未观察到快进提示，未验证硬件键盘。独立触屏流程加 --background-before-upgrade，在 iPhone 18 Pro 模拟器 421 到 499 继承邮箱会话、进度和 20 分钟横滑上限。时间按钮返回不可点击时以实际打开并关闭面板验证。设置 10 分钟后退出，强退重启保留 20:17，实际续播 20:19 到 20:21，横滑退至 10:21 并核对暂停帧。iPad mini 模拟器 426 到 499 --parent-lock --parent-cooldown，普通影库及正在播放隐藏私人进度，PIN 等待期升级前 29 秒，约 12 秒后剩 18 秒，原 PIN 可解锁。两轮各一次邮箱登录、无意外请求或残余会话。
.local-data/apple/ 保留 upgrade438-from421.app、upgrade438-from426.app、upgrade499-current.app、pin499-mini.log、touchRetry499-phone.log。键盘诊断 upgrade499-phone.log 和初测 touch499-phone.log 可归档。本次仅修改测试。

## 2026-12-21 Windows 0.93 冷启动与登录反馈

邮箱提交 401 与已签发会话后确认 401 分开提示，失败和主动取消保留输入。登录和恢复共用等待状态，5 秒后显示已等待秒数；取消后禁用重复取消，结束时停止计时器。启动仍直接显示在线影库邮箱登录。macOS arm64 用 .local-data/windows/sdk 下 .NET 10 交叉编译 win-x64，零警告零错误。CatalogChecks --confirmation 新增两种 401 断言，均只提交一次密码。--windows-restore 本机 HTTP 验证 2 次登录、6 次校验、2 次注销、零异常与残余会话。未在 Windows 运行 WPF 界面或实测用户原始网络。
.local-data/windows/v93/ 保留 WWP 自包含发布目录、NSIS 安装程序、ZIP 与 build、check、restore、publish、package 日志。解包核对 538 个文件，ZIP 校验通过。.local-data/delivery/WWP-Windows-x64-0.93-Setup.zip 与 SHA256SUMS 已核对，保留 0.92 回退。未上传，最近一次记录的共享版本为 0.91。内置盘余约 3.8 GiB，旧版发布目录可归档，未清理。

### 2026-12-21 Windows 0.93 共享库交付

[共享文件｜私人库 0.93](https://app.notion.com/p/WWP-Windows-x64-0-93-43d20ac12f0a81a290d4cb8990ec6814) 唯一记录，目标仅自己，公开批准关闭，状态可用。唯一附件 WWP-Windows-x64-0.93-Setup.zip 共 53122384 字节，SHA-256 6ba24296bdf6a3c8cfd58d6e0af91bd8e9e509e65223cb64310794e854dac640。共享传输工具直连分三段上传，回读块 ID、清单与元数据，单连接下载后 cmp、SHA-256 和 ZIP 验证通过。保留 .local-data/windows/v93/ 下 share.mjs、record.json、upload.json、download.json、分段和 readback/。原 0.91 共享记录不变。未实测 Windows 安装。

### 2026-12-21 iOS 499 登录恢复验证

修复 test-online.mjs 结束时误读请求对象的问题，开启 WWP_REQUIRE_LOGIN_LENGTH=1 后在请求到达时检查长度头，并逐次核对邮箱登录路径及测试凭据。iPad Air 和 iPhone 18 Pro 模拟器 testLoginRecovery 均通过，后者启用 TEST_RUNNER_WWP_LOGIN_TIMEOUT=1，模拟服务不响应约 90 秒后客户端超时，无需重输即可重试。两次运行退出后均无残留会话或意外请求。仅测试脚本变动，沿用 499 交付包。保留 .local-data/apple/recovery499-air.log 和 timeout499-phone.log，旧诊断日志可归档。未使用真实账号或实机。

### 2026-12-21 iOS 499 退出换账号

扩展 testConfirmationTransport，登录并退出后重新检查仅邮箱登录，输入另一邮箱时仍需新密码才能提交，不提交第二个账号。iPhone 18 Pro、iPad Air 模拟器通过，模拟服务均无残留会话。验证日志 .local-data/apple/switch499-phone.log 和 switch499-air.log。仅修改 UI 测试，沿用 499 包，不涉及系统自动填充实机验证。

### 2026-12-21 iOS 0.102.99（500）播放限流原位重试

取址 429 未提供有效正数等待时间或未来日期时，iOS 使用 10 秒等待，复用原会话倒计时和手动重试入口。有效 Retry-After 优先。iPhone 18 Pro 模拟器 testPlaybackAccess 在无头 429 后倒计时结束手动重试，随后 401 正常返回登录。iPad Air 模拟器 testChapterRateLimit 验证 9 秒等待没有提前取址，短剧恢复。均为本地服务，无意外请求或残留会话。
本机 .local-data/delivery/WWP-iOS-0.102.99-500-* 与 SHA256SUMS 已校验，两包覆盖四台配对设备，签名及钥匙串组与 421、426、499 匹配，未安装，签名期限未延长。保留 499 回退，.local-data/apple/ 下保留 WWP-iOS-0.102.99-500、signed500、snapshot500.log、sign500.log、access500-phone.log、chapter500-air.log，旧版构建和诊断日志可归档，未清理。

### 2026-12-21 iOS 500 迷你播放器中途限流

新增 testDockMissingRetryAfter，模拟正常播放后媒体请求停滞，自动换址返回不带 Retry-After 的 429。iPhone 18 Pro、iPad Air 模拟器切换到“我的”后倒计时继续，10 秒内无提前请求，手动重试与自动换址记录的进度相同（约 12.32 秒），通过“正在播放”展开时均为 00:15，之后时间继续增长。两次均无意外请求。保留 .local-data/apple/dock500-phone.log 和 dock500-air.log。仅新增测试，沿用 500 包。未验证真实网络或实机。

### 2026-12-21 iOS 500 专区选择页再次上锁

testParentGate 改从仅邮箱登录入口启动，新增 PIN 解锁后停在专区选择页打开任务切换器再返回的检查。iPhone 18 Pro 和 iPad Air 模拟器均重新要求 PIN，确认按钮不可用，辅助功能树中无两个专区按钮或名称。普通短剧与专区检索隔离、播放退后台、重启、跨专区续播隔离以及历史页重新上锁均通过，iPad 还覆盖旋转和窗口播放。两端模拟服务无意外请求或残留会话。保留 .local-data/apple/parent500-phone.log 和 parent500-air.log。仅更新 UI 测试，沿用 500 包，未实机验证。

### 2026-12-21 iOS 500 家长 PIN 重置中断

iPhone 18 Pro 模拟器 testParentExpiry 覆盖验证账号并第一次输入新 PIN 后打开任务切换器、返回主屏幕及前台等待 90 秒。切走后重新打开重置表单无原邮箱且不能直接提交，前台超时后要求重新验证，未确认的新 PIN 无法解锁，原 PIN 仍可用。模拟服务签发及核对会话各 4 次，无意外请求和残留会话。保留 .local-data/apple/expiry500-phone.log。仅更新回归测试，沿用 500 包；本次未测 iPad 或实机。

### 2026-12-21 iOS 500 iPad 小窗双击与横滑

testTabletWindowGestures 使用仅邮箱登录，设置键盘跳转 5 秒、横滑上限 36 分钟。iPad Air 与 mini 模拟器在手动旋转再切小窗后，工具栏显示时分别在窗口宽度 12%、50%、88% 位置原地双击继续再双击暂停，两台时钟分别自然推进 1、2、1 秒，未出现跳转撤销。隐藏工具栏的边缘双击也通过。长片横滑 50% 前进 660 秒，88% 前进 2160 秒，撤销回原处。保留 .local-data/apple/window500-air.log 和 window500-mini.log。仅更新 UI 测试，沿用 500 包；未测实机。

### 2026-12-21 iOS 500 慢取址与最大辅助字号

iPhone 18 Pro 模拟器 testLargeSlowGrant 使用仅邮箱登录。卡片中心在底栏下方时先滚动，避免误点搜索。首次、取消重开、续播取址均验证唯一速度标签及设备读数。横屏检查速度和按钮边界不重叠，XCUI 的 isHittable 曾返回 false，改为点按钮中心并核对原进度续播和手动重连记录。模拟服务续播位置 3.63 秒，无意外请求和残留会话。仅更新测试，沿用 500 包。保留 .local-data/apple/slow500d-phone.log、slow500-view.png、slow500c.png。此前 slow500 系列诊断日志和附件可归档，未清理。未测实机流量。

### 2026-12-21 iOS 0.103.0（501）横屏辅助字号重连

500 在高度 402 点的横屏最大辅助字号下，立即重连挡住时间。501 在宽大于高且高度不足 480 点、使用辅助字号时横排速度与重连，保留独立时间条。iPhone 18 Pro 模拟器 testManualReconnect 使用 TEST_RUNNER_WWP_MINI_RECONNECT=largePause，图像及控件边界复核通过。约 12.33 秒中断，重连取址延迟 15 秒，暂停与重新获取地址同时出现时点击暂停，重连后停在原处，双击继续。未测实机。
.local-data/delivery/WWP-iOS-0.103.0-501-* 与 SHA256SUMS 已校验，两包覆盖四台设备，签名及钥匙串组与 500 一致，期限未延长，未安装。保留 500 回退。保留 .local-data/apple/ 下 WWP-iOS-0.103.0-501、signed501、snapshot501.log、sign501.log、largePause501a-phone.log、stalled500 和 stalled501 截图及目录。此前 largePause500 系列日志与截图可归档，未清理。

### 2026-12-21 iOS 0.103.1（502）小窗重连

iPad mini 模拟器最大辅助字号、竖屏小窗 684×385 点，501 的“立即重连”末字换行，502 限单行并允许按可用宽度缩小，截图确认文字完整，按钮高度 126 降为 64 点。testManualReconnect 的 largePause 模式在 iPad 切到小窗，重连前记录窗口范围，检查速度、时间及按钮边界。12.34 秒重连，加载时点暂停，恢复后保持小窗与暂停状态，双击继续，退出无意外请求。未在实机验证。
本机 .local-data/delivery/WWP-iOS-0.103.1-502-* 及 SHA256SUMS 已校验，签名和钥匙串组与 501 一致，两包覆盖四台设备，签名期限未延长，未安装。保留 501 回退。.local-data/apple/ 下保留 WWP-iOS-0.103.1-502、signed502、snapshot502.log、sign502.log、largePause502-mini.log 和 miniStall501、miniStall502 截图与目录。早期诊断日志可归档，未清理。

### 2026-12-21 iOS 502 跨版本升级

17:56 北京时间 verify-ios-delivery.py --check-before-upgrade 核对两包、源码、421 和 426 签名与钥匙串组通过。iPad mini 在线为 426，另三台离线未能重查安装版本，未执行安装。签名有效期至 12 月 24 日 21:40:29，iPhone 18 Pro Max 至 21:44:01。
test-upgrade-resume.py 在 iPhone 18 Pro 模拟器从 421 覆盖至 502，--background-before-upgrade --restore-unavailable 首次恢复遇到 503，等待后手动恢复，9 秒记录续播到 14 秒，迷你播放器暂停至 16 秒并重启保留。一次登录、四次校验。iPad mini 模拟器 426 至 502，--parent-lock --parent-cooldown，PIN 等待 29 秒降至 18 秒，专区 9 秒续播到 16 秒，重新上锁生效。一次登录、两次校验。两端均无意外请求和残留会话。保留 .local-data/apple/upgrade438-from421.app、upgrade438-from426.app、upgrade502-current.app、restore502-phone.log 和 pin502-mini.log。之前模拟器升级副本可归档，未清理。

### 2026-12-21 iOS 502 多版本归档覆盖检查

在 macOS 上通过 Xcode 读取已配对设备列表，按型号检查基线包是否覆盖相应设备。设备可离线，不查询已安装应用。示例：

```sh
python3 apps/apple/verify-ios-delivery.py 0.103.1 502 --model iPhone16,1 --model iPhone19,7 --model iPad14,8 --model iPad19,1 --expect 4 --require-source --upgrade-from 0.102.20 421 --model-baseline iPad19,1 0.102.25 426 --min-hours 72 --check-archives
```

安装前将 --check-archives 换为 --check-before-upgrade 核对实机，两个选项互斥。--min-hours 72 是本次检查所用的剩余时长。21 项工具测试通过，502 对两台 iPhone 和 Air 的 421、mini 的 426 归档验证通过。实机预检返回 2，mini 匹配 426，其余离线。renew-ios.py --rehearse 仅在临时目录重签两包，覆盖四台，未写交付目录或安装。无更晚本地配置，原有效期不变。沿用 502 安装包，工具未在 Windows 运行。

### 2026-12-21 macOS 0.101（102）播放限流重试

与 iOS 共用取址 429 无有效 Retry-After 时的 10 秒等待。MacStreamChecks102 在 Apple Silicon 本机对本地 HTTP 模拟服务执行 --hold-missing 和 --hold-seconds，等待中关闭重开、点击重试并续播至自然结束，分别在 10 秒和 18 秒期限后 961、978 毫秒请求，未提前取址。--access 匹配 7 种错误，无媒体请求或残留会话。未在 Intel 或生产站点实测。
本机 .local-data/delivery/WWP-Mac-0.101.zip 和 SHA256SUMS 已核对，保留 0.100 回退。复用 .local-data/apple/build 的 macOS Release 产品目录，保留 mac102-verify 解包比对、MacStreamChecks102 与 mac102*.log，早期独立 Mac 构建缓存可归档，未清理。解包逐文件相同，版本和双架构、临时签名、无样片和仅邮箱接口已检查，未公证、安装或上传。

### 2026-12-21 Android 0.96 与 Windows 0.94 播放限流

两端取址 429 未提供有效正等待时间时默认等待 10 秒再允许手动重试。日期优先按响应 Date 计算时间差，使用单调时钟倒计时。macOS 本机 test-online.mjs --direct-check 分别加 --hold-missing、--hold-date --hold-skew（服务时钟慢一小时），另用 --access-check 覆盖 403 至 401 七次异常响应，两端均无提前请求或残余会话。
Windows .NET 10 CatalogChecks --direct 验证取消、重开后提示一次，读取样片偏移 398241 的 2048 字节一致。WPF win-x64 交叉构建通过，NSIS 解包逐一比对 538 个文件。未在 Windows 实测。保留 .local-data/windows/v94 的构建、测试日志、WWP 发布目录和安装包。
Android API 37 只读模拟器 fixture 倒计时重开分别从 8 降至 4、17 降至 13，续播均由 3 秒至 7 秒。debug APK 签名与 0.95 一致，模拟器实际覆盖 0.95 至 0.96 并回读版本。专用模拟器和 5077 ADB 已关，未测实机。保留 .local-data/android/hold96* 与 apps/android/app/build/outputs/apk。
本机 .local-data/delivery/WWP-Windows-x64-0.94-Setup.zip、WWP-Android-0.96-debug.apk 和 SHA256SUMS 已核对。保留 Windows 0.93 与 Android 0.95 回退，旧构建缓存可归档，未清理。未上传，Windows 共享库仍为 0.93。

### 2026-12-21 Android 0.96 专区播放与账号切换

在只读 API 37 模拟器专用 fixture 中执行。Android 的 --bl 测试服务现用 node --import tsx apps/apple/test-online.mjs --direct-check --android-zones，配合 python3 apps/native-tests/android_stream.py --direct --bl，替代该场景的 WWP_BL_CHECK=1。仅用独立模拟器生成的测试 PIN。列表和搜索混入普通、BL 及成人标记条目。验证首次设置与已设 PIN 两条路径，解锁后仅有授权分区，搜索 lake、按 #027 选择湖心，播至第 14 秒。换混合会员后普通首页、搜索及短剧标签无受限片名；最后一轮无权限账号即使收到 BL 条目也只显示普通影片，无专区入口。两轮均无意外请求、无残留会话。首次尝试在详情切换时未找到选集，增加等待后两轮通过。
保留 .local-data/android/zone96{b,c}-android-zones.log 和 zone96-emu.log，早期 zone96-android-zones.log 可归档。仅修改测试，交付 APK 未变，未测实机。

### 2026-12-21 Windows 0.95 专区跨页面过滤

本次登录期间记住已识别的专区影片，在线片单补标后过滤旧搜索结果，专区标记冲突时隐藏，切换账号清除记录。仅支持邮箱密码登录。macOS 上 .NET 10 编译通过，模拟接口混合分区和旧 BL 片单测试通过。未在 Windows 实测安装、WPF 登录或 PIN。保留 .local-data/windows/v95 下发布目录、安装包与构建、混合分区、旧片单及打包日志。已核对 538 个发布文件和 .local-data/delivery/WWP-Windows-x64-0.95-Setup.zip 的 SHA256SUMS。保留 0.94 回退，历史构建可归档，未清理。未更新共享库。

### 2026-12-21 iOS 邮箱登录重试回归

iPhone 18 Pro 模拟器运行 testConfirmationTransport，增加邮箱登录 400 与 401 的提示检查，随后依次模拟 404、408、409、504、410 和确认连接中断。仅输入一次凭据，模拟服务核对邮箱接口和重试内容，最终进入影库并退出，未发现异常请求或残留会话。日志保留在 .local-data/apple/mail-retry-phone.log。本次仅更新测试，沿用 502 安装包，未连接真实账号或更新设备。

### 2026-12-21 iOS 0.103.2（503）

普通区不再接受含空白标签的分组，包括公开与全角空格混用的情况。空数组仍可作为普通分组。iPhone 18 Pro 模拟器 testParentGate 验证普通短剧和搜索过滤、PIN、专区播放及重新解锁。共享 Swift 规则也影响 macOS，未重新构建 Mac。保留 .local-data/apple/parent503-phone.log、snapshot503.log、sign503.log、signed503 与 .local-data/delivery 下 503 源码包和两份 IPA，已校验摘要、四台设备签名覆盖及相对 502 的钥匙串访问组。沿用原签名期限，未安装。保留 502 回退，旧日志可归档，未清理。

### 2026-12-21 iOS 0.103.3（504）

影片详情在分区判断和播放之前核对 assetKey，编号不符时保留所选标题并提示重试。iPhone 模拟器 testDetailDelay 模拟 503 限时等待、另一部片可用、错误详情被拒、重试成功。503 的 iPad Air 模拟器 testParentGate 增加横屏普通短剧、搜索及竖屏恢复后的异常分组过滤检查，专区播放和重新上锁通过。保留 .local-data/apple 下 parent503-air.log、detail504-phone.log、snapshot504.log、sign504.log、signed504 和 .local-data/delivery 下 504 源码及两份 IPA。已核对摘要、四台配对设备签名覆盖和相对 503 的钥匙串访问组。未更新实体设备，未验证 macOS。保留 503 回退，历史日志可归档，未清理。

### 2026-12-21 iOS 0.103.4（505）

分组字段缺省和空数组仍兼容，显式 null、非数组、数组内含非字符串或空白标签时仅隐藏异常影片，禁止播放。提取同版 Swift 模型的 10 条混合样本通过。iPhone 18 Pro 与 iPad Air 模拟器 testParentGate 均通过，覆盖普通短剧、搜索、BL 专区、播放和重新上锁。iPhone 首轮连续等待动画通知，主动停止后完整重测通过。保留 .local-data/apple 下 groups505.swift 与日志、parent505 开头的日志和截图、snapshot505.log、sign505.log、signed505，及 .local-data/delivery 下 505 源码与两份 IPA。摘要、四台设备签名覆盖与相对 504 的钥匙串访问组已核验。未安装实机，未测试 macOS 应用。保留 504 回退，历史构建和诊断日志可归档，未清理。

### 2026-12-21 iOS 505 升级与临时登录故障

test-upgrade-resume.py 现支持 --parent-lock --restore-unavailable，模拟已设置 PIN 的账号在覆盖安装后首次校验遇到 503。iPad Air 模拟器从 421 升至 505，按 Retry-After 等待后手动恢复，普通首页和正在播放未出现专区记录，原 PIN 验证后可续播，发生一次登录和三次校验。iPad mini 模拟器从 426 升至 505，PIN 等待 29 秒降至 18 秒，9 秒续播至 16 秒。iPhone 模拟器从 421 升至 505，后台升级并模拟 503，10 秒续播到 13 秒，迷你播放器暂停于 16 秒。三项均无异常请求和残留会话。测试服务的 PIN 确认请求有同步加载警告。保留 .local-data/apple/upgrade438-from421.app、upgrade438-from426.app、upgrade505-current.app、pin503restore505-air.log、pin505-mini.log、restore505-phone.log，旧模拟器副本可归档，未清理。505 安装包未改。实体设备只读核验仅 mini 在线，仍为 426。签名北京时间 12 月 24 日 21:40:29 和 21:44:01 到期。

### 2026-12-21 iOS 0.103.5（506）

暂停状态重试按钮显示“重试并保持暂停”和目标位置。iPhone 模拟器 testPausedManualRecovery 横滑后重试停在 36:03，解码画面与时钟均为 2163 秒。iPad Air 模拟器 testExternalPauseManualRetry 模拟外部暂停，重试停在零秒，手动播放恢复。iPhone testReturnBeforeFailedSwipe 失败面板中 XCUI 的 isHittable 返回 false，截图确认没有遮挡，测试核对边界并触摸按钮中心，从 36:03 返回 00:03，继续播放后暂停，解码和时钟均为 10 秒。三项均无异常请求。
保留 .local-data/apple 下 pause506-phone、external506-air、normal506-phone-touch 日志及 normal506 诊断截图和录屏、snapshot506.log、sign506.log、signed506，与 .local-data/delivery 下 506 源码及两份 IPA。已校验摘要、四台设备签名覆盖及 505、421 和 426 归档签名兼容性。未更新实机。保留 505 回退。内置盘仅余约 1.3 GiB，旧构建与录屏可归档，未清理。

### 2026-12-21 iOS 506 迷你播放器等待期间的暂停与撤销

新增 testDockPendingPauseRetry 与 testDockUndoPendingPauseRetry。迷你播放器中断后，模拟自动取址等待 8 秒再返回 429，等待 10 秒后在“我的”页手动重试。iPhone 18 Pro 模拟器保留暂停，自动与手动位置均为 12.3205 秒，保持 3 秒后手动播放。iPad Air 模拟器撤销暂停，两次位置均为 12.3183 秒，自动续播至 00:15。两个测试均校验底栏提示、正在播放入口、恢复后进度和服务请求顺序。共享中断测试改用邮箱登录界面。保留 .local-data/apple/dock506-phone-keep.log 和 undoDock506-air.log，首轮 dock506-phone.log 可归档。仅修改测试，沿用 506 安装包，未更新实体设备。

### 2026-12-21 iOS 0.103.6（507）

迷你播放条等待重连时，主动暂停后同时显示暂停状态和传输速度，撤销暂停保留速度，音频设备中断提示优先。iPhone 18 Pro 模拟器 testDockPendingPauseRetry 与 iPad Air 模拟器 testDockUndoPendingPauseRetry 通过，分别核验保留暂停和自动续播，iPhone 截图已检查。保留 .local-data/apple 下 dock507-phone.log、undoDock507-air.log、dock507.png 与缩略图、snapshot507.log、sign507.log、signed507，及 .local-data/delivery 中 507 源码和两个 IPA。已校验摘要、四台设备签名覆盖与 506、421、426 签名兼容性。未安装实机，签名期限未延长。保留 506 回退，历史诊断可归档，未清理。

### 2026-12-21 iOS 0.103.7（508）

迷你播放器切换文件时清除旧传输速度与重连按钮，速度回调同时核对请求和分集。testDockAuto 改为邮箱登录，模拟第二集取址延迟 4 秒。iPhone 18 Pro、iPad Air 模拟器均验证新集等待期设备速度、无旧进度和重连按钮，加载后恢复第二集进度并展开播放。未直接注入乱序回调。保留 .local-data/apple 下 auto508-phone.log、auto508-air.log、snapshot508.log、sign508.log、signed508 与 .local-data/delivery 的 508 源码包和两份 IPA。摘要、四台设备签名覆盖与 507、421、426 归档兼容检查通过，签名期限不变。未更新实体设备，507 保留回退，历史诊断可归档，未清理。

### 2026-12-21 iOS 508 迷你播放器换集取消

新增 testDockCancelAuto 和 testDockReopenAuto。第二集首次取址延迟 5 秒，iPhone 18 Pro 模拟器关闭后等待 6 秒，确认没有自动恢复，手动开启第二集从 00:01 播到 00:03。iPad Air 模拟器关闭后立即重开，测试服务确认延迟结束前新请求已到达，播放从 00:01 到 00:07。每项第二集均请求两次、取消一次，仅成功读取一次，未模拟客户端收到取消后仍成功返回的数据。保留 .local-data/apple/cancelAuto508-phone.log 与 reopenAuto508-air.log。仅更新测试，沿用 508 安装包，未安装实机。

### 2026-12-21 iOS 0.103.8（509）

迷你播放条读取当前媒体音量，零音量时在状态图标右下角增加静音标志和旁白标签，保留进度条，不写入音量。iPhone 18 Pro 与 iPad Air 模拟器 testReopenMutedStream 使用邮箱登录及模拟音量，重开后从零调整到 35% 与 31%，标志消失。iPhone 截图已核对。未进行真机音量或旁白朗读验证。保留 .local-data/apple 下 mute509 开头的日志与截图、snapshot509.log、sign509.log、signed509，及 .local-data/delivery 下 509 源码包、两份 IPA。校验摘要、四台设备签名及 508、421、426 归档兼容性通过。未安装，签名期限不变，保留 508 回退，历史输出可归档，未清理。

### 2026-12-21 iOS 0.103.9（510）

详情页在影片和分集匹配时每半秒从迷你播放器读取位置和时长，暂停时保持，尚未就绪时回退到已保存进度。历史写入策略不变。iPhone 与 iPad Air 模拟器 testReopenMutedStream 核验详情时间前进、暂停时一致、重开后继续。iPhone 截图两处 00:09。合并迷你播放器时长与位置读取后 iPad Air 重开测试、iPhone testDockAuto 自动换集通过。保留 .local-data/apple 下 live510 日志与截图、auto510-phone.log、snapshot510.log、sign510.log、signed510 与 .local-data/delivery 的 510 源码包和两份 IPA。摘要、四设备签名覆盖与 509、421、426 归档兼容检查通过。未安装实机，未重新测试 macOS，签名期限未延长，509 保留回退。旧诊断可归档，未清理。

### 2026-12-21 iOS 0.103.10（511）

首页继续观看卡片、历史行与快捷播放标签在迷你播放器的影片和分集均匹配时每半秒刷新。播放记录和同步策略未改。iPhone 18 Pro 与 iPad Air 模拟器 testDockResume 分别验证 00:13 和 00:14 的实时进度、暂停、关闭保存和重新打开。iPhone testMergedBoundary 在同文件第 4 集进入第 5 集后，历史与迷你条均显示第 5 集 00:00 / 00:15。保留 .local-data/apple 的 recent511-phone.log、recent511-air.log、merged511-phone.log、snapshot511.log、sign511.log、signed511，及 .local-data/delivery 的 511 源码包和两份 IPA。摘要、四设备签名与 510、421、426 归档兼容检查通过。未更新实体设备，未重测 macOS。保留 510 回退。内置盘剩余约 1 GiB，旧构建及历史诊断为归档候选，未清理。

### 2026-12-21 iOS 构建存储

[归档与恢复索引](storage-archive-20261221.md)记录 41 个历史构建的 NAS 副本。后续冻结构建保留产品、调试符号及日志，独立临时缓存随进程正常退出清理。511 源码隔离重建并通过签名前检查。macOS 上 22 项测试通过，包括异常退出和中断，未验证 Windows 归档读取。未改变 511 实机包。

### 2026-12-21 iOS 511 实机安装

Wi-Fi 覆盖安装前核对两台 iPhone 和 iPad Air 为 421，iPad mini 为 426。四台通过 devicectl 安装，verify-ios-delivery.py --check-installed 回读 0.103.10（511），matched=4。保留 .local-data/apple/install511.log、installed511.log、renewal511.log。未启动实机播放，签名北京时间 12 月 24 日 21:40–21:44 到期，未发现更晚本地配置。保留 421 和 426 原基线。

### 2026-12-21 iOS 511 安装后诊断

19:35 左右只读查询四台实机的 systemCrashLogs，按 WWP 搜索均无匹配文件。当天各机仅见一份 JetsamEvent，文件时间均早于本次安装。未检查无关报告正文，未启动实机应用，不能据此证明真实播放稳定。

verify-ios-delivery.py 新增 --symbols 参数。传入 .local-data/apple/WWP-iOS-0.103.10-511/build/Build/Products/Release-iphoneos/WWP.app.dSYM 后核对两份 511 IPA 内 arm64 可执行文件和符号的 UUID，通过。macOS 上用 atos 对本地 retryPlayback 地址抽查，解析到 Streaming.swift 第 1768、1775 行。这是本地样本，未发生对应崩溃。23 项工具测试通过。保留 511 的 dSYM、源包、两份 IPA 及 .local-data/apple 下 symbol-tests511.log、symbol511.log、lookup511.log，未更新装机版本。

### 2026-12-21 iOS 0.103.11（512）

复制播放排查码时网络失败附加阶段和 URLError 数值，不拼接地址、账号或原始错误信息。iPhone 模拟器 testChapterRepeatedDisconnect 在第 97 集验证两次取址中断 via=grant urlError=-1005 且手动重试成功。iPad Air 模拟器 testPrivateRecoveryReference 确认自动恢复后排查码不含 URL、退出专区无上次排查码入口。未验证真机网络错误，未安装 512。保留 .local-data/apple 下 net512-phone.log、private512-air.log、symbol512.log、snapshot512.log、sign512.log、signed512、冻结目录的产品及 dSYM、.local-data/delivery 下两份 IPA 与源码包。签名覆盖四台，核对 511 归档身份、钥匙串及 512 调试符号。实机基线为 511。历史原件未删除。

### 2026-12-21 Windows 0.96 本地构建

邮箱登录确认拒绝缺少会员 ID、未知角色、空白 CSRF 的响应，按已有流程注销新会话。macOS 上 .NET 10 交叉构建 win-x64 Release 通过。CatalogChecks --confirmation 先复现缺 ID 被接受，修复后三类异常均通过。--confirmation-transport 回环测试两次登录、四次确认、两次注销，无残留会话。--bl --windows-zones 通过。--grant-retry 同步既有 429 冷却行为，验证等待期间再次点击不会发出请求。未验证 Windows 真机和线上账号。日志保留在 .local-data/windows/v96，增量产物在 apps/windows/bin 和 apps/native-tests/bin。保留 .local-data/delivery/WWP-Windows-x64-0.95-Setup.zip 供回退，本轮未打包、上传或删除历史文件。

### 2026-12-21 iOS 0.103.12（513）

Apple 登录和会话确认统一检查角色、会员身份和非空白 CSRF。iPhone 18 Pro 模拟器 testConfirmationTransport 通过。一次输入后依次经历七种 HTTP 错误、会员对象缺失、空白 ID、未知角色、空白令牌及确认中断，最后进入影库并退出，六次签发全部注销，无残留。未运行 90 秒超时分支，未实测 macOS 或真机。保留 .local-data/apple 下 auth513-phone.log、symbol513.log、snapshot513.log、sign513.log、signed513、冻结构建及 dSYM，.local-data/delivery 下两份 IPA 和源码包。SHA256、符号、相对 511 和 512 的签名身份及钥匙串均通过。四台仍为 511，签名未续期，保留旧版回退。

### 2026-12-21 iPad 超时验证与 Android 0.97

513 在 iPad Air 模拟器运行 testConfirmationTransport，开启 TEST_RUNNER_WWP_CONFIRM_TIMEOUT=1。回环服务挂起登录后的会话确认，90.261 秒后连接关闭。一次输入后手动重试，确认中断后再次登录并进入影库，七次签发全部退出。日志 .local-data/apple/auth513-air-timeout.log。未测试生产站点冷启动。

Android 的加密登录记录新增 memberId，恢复时核对原会员。旧记录仅在服务端明确确认邮箱账号时迁移，否则需重新登录。登录、恢复和权限刷新检查角色、ID、令牌及邮箱标记。macOS 上离线编译 compileFixtureKotlin、compileDebugKotlin 和运行 checks/LoginIdentityCheck.kt 通过，保留 .local-data/android/auth97-build.log、auth97/check.log 及原 0.96 安装包。未运行 Android 模拟器或实机，未生成新版 APK。

### 2026-12-21 macOS 0.102（103）

Apple Silicon 上 MacStreamChecks103 使用回环服务验证四种无效确认、断线恢复、退出、跨进程恢复（--search-scopes --keep-login，一次登录三次确认）、七种取址错误及播放续播到自然结束。mac103-keep-login.log 实际覆盖普通续播，跨进程结果见 mac103-restore.log。未在 Intel 或生产站点实测。
复用 .local-data/apple/build，保留 mac103*.log、MacStreamChecks103 和 mac103-verify。交付 .local-data/delivery/WWP-Mac-0.102.zip，解包与 Release 逐文件相同，核对版本、arm64 和 x86_64、临时签名、邮箱接口、无样片及 SHA256。保留 0.101 回退，未公证、安装或上传。

### 2026-12-21 iOS 0.103.13（514）

迷你条手动暂停时展示已暂停和时间，窄屏可缩短，旁白标签保留总时长和位置。iPhone 18 Pro 模拟器 testDockResume 验证 6 至 13 秒实时进度、暂停、恢复及首页返回原位置。iPad Air 模拟器 testMergedBoundary 验证第 4 集转第 5 集，暂停时迷你条及历史同为 00:00 / 00:15。未在真机或生产环境验证。
本机 .local-data/apple 保留 dock514-phone.log、merged514-air.log、snapshot514.log、sign514.log、symbol514.log、signed514、冻结构建和 dSYM。两份 IPA 及源码包存于 .local-data/delivery，核验 SHA256、符号、相对 511 和 513 的签名及钥匙串。未续签或安装，保留 511 回退。磁盘空间紧张，已归档旧构建未清理。

### 2026-12-21 iOS 514 重连时暂停后返回播放器

iPhone 18 Pro 模拟器增加 TEST_RUNNER_WWP_MINI_RECONNECT=heldReturn 的 testManualReconnect 路径，模拟断流后在迷你条重连、等待中暂停、恢复后从正在播放切回。核对等待时保留速度、就绪后替换为暂停和时间、回到完整播放器停在 00:12，手动播放后到 00:15。回环服务确认两次取址、手动重试一次、退出无残留会话。保留 .local-data/apple/held514-phone.log。仅更新测试，未变更 514 安装包。内置盘一度只余 190 MiB，卷 2 NFS 可用 1.6 TiB，USB 盘未挂载，未清理旧构建。

### 2026-12-21 Windows 0.96 安装包

内置盘剩余不足 0.5 GiB，本次 win-x64 自包含发布和 NSIS 临时目录选用 NAS 的 192.168.1.16:/volume2/2，挂载点需重新查询。相对目录 wwp-working/native-app-archives/20261221-windows-096，保留 WWP 发布树、publish.log、package.log、WWP-Windows-x64-0.96-Setup.zip、同名 exe 和 SHA256SUMS。校验副本 .local-data/windows/v96/nas.sha256。本机 .local-data/delivery 仍保留 0.95 回退。未删除历史产物。
macOS 上运行 python3 apps/windows/test_package.py，覆盖附属文件排除和旧本地片库拒绝。正式安装包核对完整清单，7zz 解包后 538 个文件逐字节一致，ZIP 测试、内含 EXE 比对、SHA256 回读通过。未在 Windows 实机安装，未上传 Notion。

### 2026-12-21 Android 0.97 测试 APK

macOS 本机复用 apps/android/app/build 做离线 assembleDebug。交付 .local-data/delivery/WWP-Android-0.97-debug.apk（9.2 MiB），保留同目录 0.96 供回退，已核对 SHA256SUMS。保留 .local-data/android/auth97-{apk,verify,repeat,fixture}.log。旧构建未清理。
运行 python3 apps/android/checks/verify_apk.py 旧APK 新APK --version 0.97 --build-tools SDK构建工具目录，使用 37.0.0 的 aapt2、apksigner 检查包名、入口、递增版本及签名一致，检查 DEX 登录标记、账号校验类和无样片。旧包重复和 fixture 包均被拒绝。该检查无法证明真实升级和登录行为，未在 Android 设备安装、未上传。

### 2026-12-21 iOS 514 签名及后续源码归档

20:03 左右以 verify-ios-delivery.py --check-renewal 检查两份 IPA。iPhone16,1、iPad14,8、iPad19,1 有效期至北京时间 12 月 24 日 21:40:29，iPhone19,7 至 21:44:01。四台均无更晚本地配置，返回 2。未申请或修改签名。见 .local-data/apple/renewal514.log。
后续 snapshot-ios.py 在交付目录内临时写入压缩 ZIP，关闭后检查 CRC 和摘要，macOS 通过硬链接原子发布到本机 APFS，Windows 使用不覆盖目标的 rename。macOS 请在支持硬链接的工作盘生成，外接 ExFAT 只作已完成包的转存目的地。模拟写满、键盘中断、坏条目、并发抢先发布通过，24 项测试见 .local-data/apple/freeze514-tests.log。实际源目录 70 文件两次试打包摘要一致，逐项比对通过，8008674 字节压缩至 6578984 字节，见 freeze514-trial.log。仅更新后续构建工具，既有包、符号及 511 回退不变。未在 Windows 上实测。

### 2026-12-21 iOS 514 专区退出后的观看历史

扩展 privateQuickResume 共享回归路径，重新锁定并取消 PIN 后从「我的」进入「观看历史」，确认暂无观看进度，无私人片名、集名、历史入口、删除控件、迷你播放条及上次排查码入口。iPhone 18 Pro 模拟器 testPrivateControlCenter 和 iPad Air 模拟器 testPrivateLockedBackground 均通过，回环服务各一次登录，退出后活跃会话为零。保留 .local-data/apple/cc514-phone.log 和 bg514-air.log。控制中心只检查模拟器可访问性树，未验证实体机媒体卡片。仅变更 UI 测试，514 包和 511 实机未变。

### 2026-12-21 iOS 514 iPad 详情旋转选集

扩展 testLargeDock（TEST_RUNNER_WWP_LARGE_SERIES=2）。iPad mini A17 Pro 和 Air 模拟器在辅助功能最大字号下，长片名选择第二集后横转竖再转横。两次切换后仍选择 1080p 第二集，播放按钮可点且在底栏上方，回环服务仅收到 demo/next，退出无残留。横屏海报位于标题左侧，竖屏改回紧凑布局。检查截图可见最大字号下详细规格需要滚动，迷你条片名省略，保留集名和暂停时间。保留 .local-data/apple/rotate514-mini.log、rotate514-air.log、rotate514-shots、rotate514-air-shots 和对应导出日志。仅修改测试，未生成新安装包或更新实机。

### 2026-12-21 iOS 0.103.14（515）

iPad 多版本与剧集选择器有足够空间时显示当前分辨率，不重复标题已有规格，窄屏保留原有完整规格。iPad mini 与 Air 模拟器最大字号 testLargeDock 切换 2160p 到 1080p、旋转、播放和迷你条返回通过，仅取第二集。已看截图。保留 .local-data/apple/rotate515-{mini,air}.log、对应 shots 及导出日志。
本机卷空间不足导致首次构建失败，临时 RAM 盘重试时 actool 仍需内置盘。已关闭测试完成的两台 iPad 模拟器，保留日志并卸载临时盘，未删历史构建。内置盘恢复超过 3 GiB 后比对冻结源 ZIP 摘要与所有解包文件，原目录调用 build_release、校验版本和在线包并写来源标记，签名成功。保留 .local-data/apple 下 snapshot515.log、recover515.log、sign515.log、symbol515.log、signed515、冻结目录内失败日志、构建和 dSYM，.local-data/delivery 下两份 IPA 与源码包。核对 SHA256、符号及相对 514 和 511 的签名身份与钥匙串，未续期或安装，实机基线 511。

### 2026-12-21 iOS 0.103.15（516）

iPhone 选集按钮去掉列表图标，沿用 iPad 的自适应分辨率标记，窄屏或最大字号下优先保留集名和集数。iPhone 18 Pro 模拟器 testSeriesVersions 默认 Command-Right 未观察到快进，录屏中仍为 00:12 / 00:24，测试超时，未验证硬件键盘。保留该分支，另加 TEST_RUNNER_WWP_NATURAL_SERIES=1，正常播完后同清晰度续播第二集通过，testLargeDock 最大字号选第二集、播放和返回通过。
保留 .local-data/apple 下 series516-phone.log 和 series516-shots、natural516-phone.log、large516-phone.log、large516-phone-shots、snapshot516.log、sign516.log、symbol516.log、signed516、冻结构建及 dSYM，.local-data/delivery 下两份 IPA 和源码包。核对 SHA256、符号、相对 515 及 511 签名身份与钥匙串，未续期或安装，实机回退基线 511。

### 2026-12-21 iOS 516 键盘对照

iPhone 18 Pro 模拟器原 516 的 testSeriesVersions 早先超时。临时尝试 UIKeyCommand 与 pressesBegan，记录取得焦点但未观察到方向键回调，两次均未改善，已撤回并 cmp 比对 516 的 MobileSubtitles.swift、工程和 OnlineTests.swift。未交付 517。重启模拟器后原 516 Command-Right 到片尾切集成功，随后 testPlaybackKeys 两次在空格暂停后 Command-Left 未归零，仍显示 00:03。新启动 iPad Air 模拟器同一 testPlaybackKeys 通过，回到片头、前进到 00:15、锁定、隐藏控件、倍速面板和时间输入均通过，已关闭本次启动的 Air。不能证明实体键盘正常，iPhone 模拟器异常仍未定位。诊断候选保留在 .local-data/apple 的 series517-phone、keys517-phone、hid517-phone、bootkeys516、reboot516-phone、keys516-phone、keys516-repeat、airkeysboot516 和 keys516-air 日志。未修改签名交付与实机。

### 2026-12-21 iOS 516 多清晰度选集与自然连播

testSeriesVersions 开启 TEST_RUNNER_WWP_NATURAL_SERIES=1，并分别启用或不启用 TEST_RUNNER_WWP_UHD_SERIES=1。iPhone 18 Pro 模拟器上手动选择 2160p 后前后切集、自然连播、播放器内选中项及关闭后详情一致，第二集把 1080p 放在前面，回环服务只签发并读取 demo/high-1 和 demo/high-2。1080p 对照路径读取 demo/episode 和 demo/next。均无残留会话。验证的是元数据与文件选择，媒体为模拟样片，未验证实际 4K 解码。首次断言错误期待“第二集”，改为 UHD 2 后通过。保留 .local-data/apple/uhd516-phone.log、uhd516b-phone.log、sd516-check.log。仅测试变更，未重新打包或安装。

### 2026-12-21 iOS 0.103.16（517）

Apple 共用 Service.swift 在相邻集选择和版本搜索中把 4K 与 2160p 视为同档，保留原始展示文本及原有版本、音轨优先级。iPhone 18 Pro 模拟器 testSeriesVersions 开启 TEST_RUNNER_WWP_NATURAL_SERIES、TEST_RUNNER_WWP_UHD_SERIES、TEST_RUNNER_WWP_ALIAS_SERIES。516 在第 2 集误选 1080p，517 搜索 4K 2160p 返回两项，前后切集及自然播完只请求并读取 demo/high-1 和 demo/high-2，退出无残留。模拟媒体验证选源，未测真实 4K 解码或 macOS。
保留 .local-data/apple 下 alias516-before.log、alias517-phone.log、snapshot517.log、sign517.log、symbol517.log、signed517、冻结构建与 dSYM，.local-data/delivery 两份 IPA 及源码包。已核对 SHA256、符号、与 511 和 516 的签名及钥匙串。未续期或安装，实机基线 511。

### 2026-12-21 iOS 517 HEVC UHD 解码与续播

iPhone 18 Pro 模拟器 testStreamFrame 支持 TEST_RUNNER_WWP_HEVC_SAMPLE 指向本地 64 MiB 以内、至少 24 秒的 HEVC UHD 片段。ffprobe 先查视频流，模拟器 Debug 读取 AVPlayerItemVideoOutput 的像素缓冲尺寸，Release 不添加测试信息。合成样片由 ffmpeg 的 testsrc2=size=3840x2160:rate=24:duration=24 经 hevc_videotoolbox、10M、hvc1、GOP 48、yuv420p、faststart 生成，无音轨，576 帧。首轮因本地化数字分隔符导致断言不匹配，改为原样输出后通过。最终第 3 秒画面 3840x2160，保存 00:08，重开读取时 00:10，第 13 秒仍为 3840x2160。两次取址，无残留。没有测真机硬解、HDR、持续码率或线上影片。
保留 .local-data/apple/hevc517/uhd.mp4（29 MiB）、encode.log、probe.json、phone.log、phone-b.log、position.log 供重放，首轮失败日志可归档。未变更 Release 安装包或实机。

### 2026-12-21 iOS 0.103.17（518）

截图时取消待触发单击，预览时移除播放快捷键，关闭预览恢复控制栏。517 测试曾在关闭后无法看到时间，录屏中控制栏隐藏。518 的 iPhone 18 Pro 模拟器 testStreamFrame 通过 HEVC Main 10 BT.2020 PQ 与 SDR 对照。首次 00:03 和续播 00:13 两次均为 3840×2160，保存 00:08、重开读取 00:10。PQ 测试两次断言解码 CIImage 色彩空间含 PQ，SDR 首帧显示 CoreMedia709。未验证硬件解码、真机亮度色彩或分享后图像是否保留 HDR。
python3 apps/native-tests/prepare_hevc_pq.py 新文件.mp4 生成 24 秒静音移动灰阶，macOS 已测 hevc_videotoolbox，Windows 的 libx265 未测。设置 TEST_RUNNER_WWP_HEVC_SAMPLE 为绝对路径并设 TEST_RUNNER_WWP_REQUIRE_PQ=1，校验输入标签且错误 SDR 输入会被拒绝。.local-data/apple/hevc517 保留 main10.mp4、main10-probe.json、levels.log、pq518.log、sdr518.log 和 negative518.log，早期 pq.mp4、pq-tagged.mp4 和 pq-failure 可归档。保留 .local-data/apple 的 snapshot518.log、sign518.log、symbol518.log、signed518、冻结产品及 dSYM，.local-data/delivery 两份 IPA 与源码包，验证 SHA256、符号及相对 511 和 517 的签名和钥匙串。未续期或安装，实机基线 511。

### 2026-12-21 iOS 0.103.18（519）

iOS 18 及以上的 HDR 截帧预览和分享图使用 CIToneMapHeadroom 映射到 SDR，源余量未知时按 10 处理。播放、SDR 和 iOS 17 路径保持原样。iPhone 18 Pro 模拟器首次播放和续播的 400、600、800、1000 尼特测试条灰度从 249、254、255、255 改为 223、238、248、255。普通 BT.709 回归通过。实机显示和第三方接收待测。

本地 .local-data/delivery 保留 519 源码、两份 IPA 和 SHA256SUMS，518 可供回查。四台仍安装 511。签名、符号和升级检查见 .local-data/apple/symbol519.log，测试记录见 hevc517 下 bright518-before、bright519c 和 sdr519 日志。历史构建保留待归档评估。

### 2026-12-21 iOS 519 外接键盘回归

iPhone 18 Pro 模拟器的 testPlaybackKeys 保留原断言。空格暂停后首次 ⌘← 仍停在 00:03，延迟两秒也复现。改先按 ⌘→ 时首次读取仍为 00:03，随后 ⌘← 归零。先打开 ⌘J 再取消后快退一次通过、一次失败，无法确定事件丢失原因。未验证实体键盘。

独立新增 testPausedJumpCancellation，暂停后 ⌘J 输入 15 并取消，保持暂停和原进度，再点播放后时间推进。测试服务按可播放视频配置此用例。完整流程通过，退出后 active 和 unexpected 均为 0。记录在 .local-data/apple/keys520-{base,delay,order,jump,cancel3,cancel4}.log，cancel 和 cancel2 为未配置片源的诊断记录。仅测试变更，未生成 520 安装包。

### 2026-12-21 iOS 0.103.19（520）

播放界面支持 J 后退、K 播放暂停、L 快进，沿用键盘跳转秒数和原快捷键限制。iPhone 18 Pro 模拟器 testPlaybackLetterKeys 对 15 秒间隔、片头边界、锁定时 J/K 无效、解锁恢复播放验证通过。testPausedJumpCancellation 验证 ⌘J 打开时间输入、取消和恢复通过。记录位于 .local-data/apple/keys520-jkl.log 和 keys520-jkl-cancel.log。

单独诊断时 UIApplication 收到了空格事件，未观察到后续 ⌘ 方向键事件或对应 perform 调用。诊断代码已撤下，原 testPlaybackKeys 保留，模拟器组合键异常未解决，外接实体键盘待测。未安装实机。

.local-data/delivery 保留 520 源码、两份 IPA 和 SHA256SUMS，519 为上一版，实机仍是 511。签名和符号验证记录在 .local-data/apple/sign520.log 和 symbol520.log。keyprobe 备份、探测日志和历史构建为后续归档候选。

### 2026-12-21 iOS 520 专区隔离回归

iPhone 18 Pro 模拟器使用本地测试服务。testZoneShelfDetail 改用邮箱登录并等待首屏后处理系统保存密码提示，四次读取片单，私密详情开始一次、退出后取消一次，旧分类未回到普通片库。testPrivateSearchSwitcher 增加正在播放空态、再次解锁无旧搜索和手动退出后重新要求 PIN 的检查。testPrivateQuickResume 观察到进度 6、8、11 秒，退出后正在播放和我的观看历史均未显示专区片名或集名。三次运行均无意外请求和遗留会话。

本地证据在 .local-data/apple/{zone521b,search521,quick521}.log。zone521.log 和 zone521-shots 为系统弹窗阻挡首次测试的诊断归档候选。仅测试变更，沿用 520 签名包，实机待验。

### 2026-12-21 iOS 0.103.20（521）

单次横滑取片长 60% 和设置分钟数中较小的一项作为上限，修正短片基础曲线越过上限的问题。进度条仍可直接定位。13 种片长、三档设置的双向距离、单调性和上限验证见 .local-data/apple/curve521.swift 与同名日志。iPhone 18 Pro 模拟器 testPlayingSwipeShort 的 100 秒片前进 4→66、后退 69→10，testPlayingSwipeMovie 两小时片前进 4→2166、后退 2169→10，均继续播放。

testSwipeEndAuto 首集 12→23 秒、撤销与连播通过，第二集使用 ⌘→ 未退出。打包后另加 TEST_RUNNER_WWP_TOUCH_FINAL=1 测试选项，仅改变最后一步为拖动进度条，成功回到第二集详情。测试日志 sw521-{short,movie,end,touch}.log。实体键盘和设备待验。

本地 .local-data/delivery 保留 521 源码、两份 IPA、SHA256SUMS，520 为上一版，四台设备仍为 511。签名和升级核对见 .local-data/apple/{sign521,symbol521}.log。保留历史构建待归档。

### 2026-12-21 Android 0.98 横滑和续播

Android 横滑与 iOS 521 同步，最多取片长 60% 和所选分钟数中较小值，按秒计算后转毫秒。用 JDK 21 和 Gradle 内置 Kotlin 编译 SwipeSeek.kt 与 checks/SwipeSeekCheck.kt 运行，13 种片长、三档上限、双向滑动通过。与 Swift 实现比较 79,911 个毫秒读数一致。

macOS 离线构建 assembleDebug 和 assembleFixture。API 37 只读模拟器成功覆盖安装 0.97→0.98 调试包。独立 fixture 包运行 test-online.mjs --direct-check 加 --short-swipe 或 --long-swipe，android_stream.py --direct --edge 加对应参数。短片 3→63→13 秒，续播 17 秒。长片 3→2163→1502 秒，续播 1506 秒。未验证实体设备及生产账号。

本地 .local-data/delivery/WWP-Android-0.98-debug.apk 与 SHA256SUMS 已核对，0.97 留作回退。保留 .local-data/android/swipe98-* 和 parity98* 验证记录，首次换片诊断及中间编译产物可在下次授权归档时评估。已请求关闭本次只读模拟器，未上传。

### 2026-12-21 macOS 0.103（104）

J 和 L 按 Mac 原有方向键步长后退、快进 10 秒，K 与空格播放暂停，更新播放快捷键帮助。Apple Silicon 独立窗口 MacTrackChecks --jump 连续两次验证工具栏隐藏后 ⌘J 输入、暂停定位 9 秒、L 到 19 秒、J 返回、K 继续和暂停、J 到片头。测试进程在窗口失焦且没有弹窗时恢复焦点。MacStreamChecks --search-scopes --keep-login 验证 4K、２１６０Ｐ、2160 与集号组合筛选和本地服务登录恢复、普通搜索、短剧搜索、退出。未验证 Intel 运行或生产账号。

.local-data/delivery/WWP-Mac-0.103.zip 为本地临时签名通用包，解压比对、双架构、版本、签名和 SHA256SUMS 通过，无样片。未公证或上传，0.102 保留供回退。.local-data/apple/mac104-verify、mac104-build.log、mac104-scopes.log、mac104keys-d.log 和 mac104keys-repeat2.log 为验收记录。中间编译和失败日志可在授权归档时评估。

### 2026-12-21 Windows 0.97

播放器 J / L 跳转前后 10 秒，K 播放暂停，保留 Ctrl + J 和时间输入保护。版本筛选支持 4K、2160、2160p、全角字符、合辑集号范围与原始编号组合。macOS .NET 10 交叉发布 win-x64，CatalogChecks --specs、--confirmation-transport、--bl --windows-zones 回环检查通过。Windows 安装和键盘交互待验。

NAS 卷 2 相对目录 wwp-working/native-app-archives/20261221-windows-097 保留发布树 WWP、publish.log、package.log、WWP-Windows-x64-0.97-Setup.zip、同名 exe 及 SHA256SUMS。解包比对 538 个文件，ZIP、内含 EXE 和校验值回读通过。本地 .local-data/windows/v97 保留测试和 nas.sha256，bin/obj 用于增量构建。卷 2 的 096 留作回退，旧版输出待归档评估，未上传 Notion。

### 2026-12-21 iOS 0.103.21（522）与 macOS 0.104（105）

共享选集搜索和连播将 2160、2160p、4K 视为同一档，保留原标注。iPhone 18 Pro 模拟器 testSeriesVersions 设置 TEST_RUNNER_WWP_NATURAL_SERIES=1、TEST_RUNNER_WWP_UHD_SERIES=1、TEST_RUNNER_WWP_ALIAS_SERIES=2160。原 521 查询漏选，522 通过筛选、前后切换和自然连播。实际请求和读取均为 high-1、high-2。Apple Silicon MacStreamChecks --search-scopes --keep-login 覆盖带空白的全角 ２１６０、集号组合和登录恢复。

本地 .local-data/delivery 保留 522 源码、两份 IPA、WWP-Mac-0.104.zip 和 SHA256SUMS，上一版 521、Mac 0.103 可回查。Mac 为临时签名通用包。iOS 复用原签名，剩余不足 72 小时，按 48 小时核验，未续期或安装。实机仍为 511。记录在 .local-data/apple/alias522-{before,after}.log、symbol522.log、mac105-scopes.log、mac105-verify。历史构建保留待归档。

### 2026-12-21 iOS 511 到 522 覆盖升级

test-upgrade-resume.py --parent-lock 对 511 起的基线在升级前后都使用邮箱登录界面，旧版迁移仍走原测试。iPhone 18 Pro 模拟器，511 从冻结源码编译，522 使用已验证版本号的 Debug 模拟器产物。追加 --parent-cooldown 时输错五次后覆盖安装，29 秒等待在升级后剩 17 秒，经过 13.47 秒，原 PIN 仍可解锁。另一次追加 --restore-unavailable，首次恢复返回 503 后手动重试成功。两次均只登录一次，普通片库与正在播放未出现专区条目，解锁后原进度 00:08，续播成功，退出无遗留会话。

本地 .local-data/apple/upgrade522 保留 old/WWP.app、current.app、old.log、pin.log、outage.log、rehearse.log。renew522.log 显示四台没有更晚本地描述文件，522 临时重签演练未延长 12 月 24 日到期时间。未修改实体设备，未向 Apple 申请签名。模拟器构建及日志待后续归档评估。

### 2026-12-21 Android 0.99 多版本选集

普通剧集的详情前后切换、片尾下一集和自动连播使用集号及合辑首尾集号，按版本、音轨、清晰度优先匹配。同集多个版本仍可手选。已编号剧集之间缺集停止连播，无编号旧条目保留文件顺序。选集支持 4K、2160、2160p、全角数字、集号范围与 #序号筛选。短剧章节路径不变。

macOS 离线构建 Debug 与 Fixture。SeriesVersionCheck.kt 验证清晰度别名、合辑、缺集、旧条目与偏好。只读 Android API 37 模拟器调试包覆盖安装 0.98→0.99，verify_apk.py 核对签名及版本。独立测试包对 test-online.mjs --direct-check --uhd-series 运行 android_stream.py --direct --uhd-series 两次，搜 4K 得两项，前后切换及自然连播通过，只请求 high-1 和 high-2。未验证实体机及生产账号。

本地 .local-data/delivery/WWP-Android-0.99-debug.apk 与 SHA256SUMS 已核对，0.98 留作回退。保留 .local-data/android/series99-* 日志和测试 jar，首轮构建诊断可待归档。未上传。

### 2026-12-21 iOS 523 与 macOS 0.105（106）

全员有有效集号的普通剧集按同季区间寻找前后集，版本计数覆盖不相邻的同集文件，不改变选集列表原顺序。混有无编号条目时保留原来的相邻导航。Mac 详情和播放器也使用共享判定。iPhone 18 Pro 模拟器开启 TEST_RUNNER_WWP_INTERLEAVE_SERIES=1、TEST_RUNNER_WWP_NATURAL_SERIES=1、TEST_RUNNER_WWP_UHD_SERIES=1、TEST_RUNNER_WWP_ALIAS_SERIES=2160，testSeriesVersions 从 522 缺失版本计数到 523 通过，仅读取 high-1、high-2。快照后补充 testSeriesGap 自然播放选项，等待播放器退出并确认详情可点后，验证 3 播完停止、手动选 5 成功。MacStreamChecks --short-migration 验证倒序、同集多版本、跨季、缺集、合辑、旧标签及进度迁移，未实测 Mac 图形界面切集、Intel 或实体 iOS。

.local-data/delivery 保留 Mac 0.105 临时签名通用 ZIP、iOS 523 两份 IPA、源码 ZIP、SHA256SUMS。升级身份匹配 511 和 522，未续期或安装，旧 Mac 0.104、iOS 522 留作回查。.local-data/apple/inter523-{before,after}.log、gap523b.log、symbol523.log、mac106-migration.log 和 mac106-verify 为验收记录，gap523.log 为早期诊断归档候选。

### 2026-12-21 iOS 524 与 macOS 0.106（107）

独立 S02E02、2x02 等标签识别出的季号可用于选集查询，支持 S2、S2E2、2x02、第2季第2集、全角数字与 4K、#序号组合。元数据标题补充季号。未标季号的文件不猜测季别。iPhone 18 Pro 模拟器在上一版乱序用例上追加 TEST_RUNNER_WWP_SEASON_SERIES=1，含另一季同集号 4K 文件。S2 4K 只列 2/5 条，前后切集、自然连播、返回详情通过，仅请求和读取 high-1、high-2。MacStreamChecks --short-migration 通过季号、集号、清晰度、原编号和旧搜索回归。未验证实体 iOS、Mac 图形界面或 Intel。

本地 .local-data/delivery 保留 Mac 0.106 通用临时签名包、524 两份 IPA、源码 ZIP 和 SHA256SUMS。身份匹配 523、511，未安装或延长签名。保留 523 与 Mac 0.105 回查。.local-data/apple/season524-final.log、mac107-migration.log、mac107-verify 和 symbol524.log 为验收记录，season524-before、after 及 shots 为诊断归档候选。

### 2026-12-21 iOS 525 与 macOS 0.107（108）

中英文季集标签混排时统一识别第二季第一集、第２季 第２話和 S02E02。iPhone 模拟器增加 TEST_RUNNER_WWP_CHINESE_SEASON=1，复现旧版将 3 集显示为 5 个文件。新版只请求和读取 high-1、high-2。MacStreamChecks 通过混排与花絮、歧义集号反例。未验证 iOS 实机、Mac 图形界面或 Intel。

.local-data/delivery 保留两份 IPA、源码 ZIP、Mac 通用临时签名 ZIP 和校验值。升级身份对照 524 和 511，签名未延期。保留 524 和 Mac 0.106 供回查。.local-data/apple 下 cn525-after.log、mac108-migration.log、mac108-verify、symbol525.log 为验收记录，cn525-before.log 与历史诊断截图待归档。

### 2026-12-21 iOS 526 与 macOS 0.108（109）

有季号的剧集列表混入无编号花絮时，仍按同季集号和版本偏好前后切集。无季号的编号文件只与无季号文件相连。未标季的整部旧片单保留原回退逻辑。iPhone 模拟器在 525 用例增加 TEST_RUNNER_WWP_SPECIAL_SERIES=1，旧版误报缺集，新版自然连播仅请求和读取 high-1、high-2。MacStreamChecks 通过混合季号和未标季号的边界验证。未测 iOS 真机、Mac 界面及 Intel。

.local-data/delivery 保留两份 IPA、源码 ZIP、Mac 通用临时签名 ZIP 及校验值。对照 525、511 签名和钥匙串组，未续签。回查保留 525 和 Mac 0.107。验收见 .local-data/apple 下 mix526-after.log、mac109-migration.log、mac109-verify 和 symbol526.log，mix526-before.log 和旧截图可后续归档。

### 2026-12-21 Android 0.100（100）

剧集识别 S02E02、2x02、第二季第二集和全角数字。季号可组合搜索清晰度和原序号，集号优先使用元数据。多季列表按季匹配连续集号，跳过花絮。SeriesVersionCheck 覆盖季号、合辑、缺集、版本与音轨偏好。Prism_API_37 只读模拟器使用 --uhd-series --seasons，服务端启用 CHINESE_SEASON、SEASON_SERIES、INTERLEAVE_SERIES、SPECIAL_SERIES（均加 TEST_RUNNER_WWP_ 前缀），S2 4K 命中 2/6，前后切集和自然连播只请求 high-1、high-2。debug APK 从 99 覆盖到 100，未测 Android 真机或真实会员播放。

.local-data/delivery 保留 WWP-Android-0.100-debug.apk、SHA256SUMS 与 0.99 回查包。.local-data/android/series100-seasons*.log、series100-build.log 为验收记录，模拟器启动日志及历史测试 jar 可后续归档。

### 2026-12-21 Windows 0.98

详情前后切集和自动连播按同季连续集号选版本，优先匹配剪辑、音轨、清晰度。支持中英文季集和合辑范围。macOS .NET 10 交叉构建通过。CatalogChecks --series-order、--specs、--mixed-series 通过，最后一项使用 Android 0.100 同一组服务端开关及 --direct-check --uhd-series，6 个文件中只请求 high-1、high-2，两集均经 MediaBridge 解码取帧。未验证 Windows 实机安装、界面、真实会员播放。

NAS 卷 2 的 wwp-working/native-app-archives/20261221-windows-098 保存 WWP 发布目录、publish.log、package.log、WWP-Windows-x64-0.98-Setup.zip、同名 exe 及 SHA256SUMS。解包比对 538 个发布文件通过，ZIP 内安装程序一致，两个文件校验通过。本地 .local-data/windows/v98 保留测试日志和 nas.sha256，bin/obj 为增量构建目录。097 留作回退，历史发布树可后续归档。未上传 Notion。

### 2026-12-21 iOS 527 与 macOS 0.109（110）

播放器手选同季同集单集版本时，剪辑标识相等、时长均已知且相差不超过 1 秒、当前位置未超出任一版本时沿用当前时间。合辑、短剧、电影与不兼容版本保留原行为。iPhone 模拟器在 526 用例追加 TEST_RUNNER_WWP_SWITCH_QUALITY=1，旧版切换归零，新版暂停切换 1080p 到 4K 保留时钟，恢复并自然连播同季下一集，返回详情保持 4K。仅请求并读取 episode、high-1、high-2。MacStreamChecks 验证边界。未测 iOS 真机、Mac 图形界面或 Intel。

.local-data/delivery 存放两份 IPA、源码 ZIP、Mac 通用临时签名 ZIP 和校验值，签名与钥匙串组对照 526、511，未延长有效期。保留 526、Mac 0.108 回查。.local-data/apple 下 switch527-after.log、mac110-migration.log、mac110-verify、symbol527.log 为验收记录，switch527-before.log 及历史诊断截图可后续归档。

### 2026-12-21 iOS 528 与 macOS 0.110（111）

同集手选清晰度并沿用时钟时，新版本首次记录进度后才替换仍未变化的来源进度。527 的切换测试增加完整历史和重新打开详情检查，旧版残留第一集 1080p，新版模拟器只见 4K 第二集且可继续观看。MacStreamChecks 验证未能保存新进度、来源已变化、正常迁移。未测真实跨设备同步、iOS 实机、Mac 图形界面及 Intel。

.local-data/delivery 保留两份 IPA、源码 ZIP、Mac 通用临时签名 ZIP 和校验值，升级签名与钥匙串组对照 527 和 511，未续签。527 与 Mac 0.109 可回查。.local-data/apple 下 history528-after.log、mac111-migration.log、mac111-verify 和 symbol528.log 为验收记录，history528-before.log 及历史测试产物待归档评估。

### 2026-12-21 iOS 529 与 macOS 0.111（112）

切换清晰度后替换来源进度时复用手动清除的同步处理。开启同步时，局部损坏恢复保留待移除标记，另一端有更新则提示冲突。关闭同步时从本地同步基线移除旧项，避免重新开启后误删站点记录。ProgressChecks 在本机临时服务上使用两个独立 Swift 客户端，旧版在损坏恢复后错误地恢复原版本。新版通过恢复、并发更新、停用再启用同步，58 读 21 写。加上 Windows .NET 逻辑互通回归为 78 读 28 写，均无残留会话。iPhone 模拟器 testMixedProgressChoices 通过逐集选择冲突回归。未验证真实站点、实体机、Mac 界面和 Windows 实机。

.local-data/sync 保存 ProgressChecks529、sync529-before.log、sync529-after.log、cross529.log，.local-data/apple 保存 sync529.log、mac112-verify、symbol529.log。.local-data/delivery 存两份 IPA、源码 ZIP、Mac 通用临时签名 ZIP 和校验值。核对 528、511 升级身份和钥匙串组，未续签。保留 528、Mac 0.110 回查，较早的冻结构建和诊断日志可后续归档。

### 2026-12-21 iOS 530 与 macOS 0.112（113）

同集切换版本时若新片源加载失败且允许重试，原进度仍有效可返回原版本。遵守服务端冷却，点击时复核当前账号、访问权限、前台及播放请求归属。沿用 527 切换用例并加 TEST_RUNNER_WWP_QUALITY_FAILURE=1，模拟 4K 返回 503 和 Retry-After 4 秒。旧版无返回按钮。新版 iPhone 模拟器验证冷却结束后回到原 1080p 时钟和暂停状态，继续播放、返回详情及首页卡片均通过，取址顺序 episode、high-1、episode。未测真实站点、iOS 真机、Mac 图形界面或 Intel。

.local-data/delivery 存两份 IPA、源码 ZIP、Mac 临时签名通用 ZIP 与校验值。升级身份对照 529、511，未延长签名。保留 529 和 Mac 0.111 回查。.local-data/apple 下 return530-after.log、mac113-verify、symbol530.log 为验收记录，return530-before.log、较早诊断和构建输出待归档评估。

### 2026-12-21 iOS 531 与 macOS 0.113（114）

切换前未满一秒且无续播记录时只在当前会话保存返回位置。新片源就绪后不再提供旧位置。iPhone 模拟器在 530 的 503 冷却用例追加 TEST_RUNNER_WWP_ZERO_QUALITY=1，暂停回到零点后旧版无返回按钮，新版零点和已有进度两种回退都通过。未测试实体机、Mac 图形界面和 Intel。

.local-data/delivery 保留两份 IPA、源码 ZIP、Mac 通用临时签名 ZIP 与校验值。签名对照 530 和 511，未续签。保留 530 与 Mac 0.112 回查。验收见 .local-data/apple 下 zero531-after.log、return531-saved.log、symbol531.log、mac114-verify。zero531-before.log 和历史构建待归档评估。

531 快照和签名脚本可传同一 --work-root，本机临时编译目录记录在 .local-data/apple/work531.path。恢复时核对 NAS 卷 2 的挂载与空间，进入 wwp-working/native-app-archives/20261221-apple-531，使用本机 .local-data/apple/nas531.sha256 核验 WWP-iOS-0.103.30-531.tar.gz，再解压到空目录作为 --work-root。归档含源码、构建日志、未签名 app 和 dSYM。86 个文件均已回读比对，临时构建目录仅本次使用。

### 2026-12-21 iOS 532

普通影片可在可重试的失败页收起播放器，底部保留冷却和重试状态。530 用例增加 TEST_RUNNER_WWP_DOCK_QUALITY=1，iPhone 模拟器邮箱登录后切 4K 遇 503，旧版缺少收起入口。新版可切到「我的」，等待 9 秒冷却结束，经「正在播放」回到失败页，恢复原 1080p 暂停位置。testPrivateExitFailure 验证专区无收起与底部重试入口、退出后需 PIN。未验证实体机及真实站点。

.local-data/delivery 保留两份 IPA、源码 ZIP 和校验值。对照 531、511 签名与钥匙串组，未续签。保留 531 回查。.local-data/apple 下 dock532-after.log、private532.log、symbol532.log 为验收记录，dock532-before.log 及旧构建可后续归档。按 531 恢复流程使用 NAS 卷 2 的 wwp-working/native-app-archives/20261221-apple-532/WWP-iOS-0.103.31-532.tar.gz，校验文件 .local-data/apple/nas532.sha256，86 个文件回读一致。工作目录记录在 .local-data/apple/work532.path。

### 2026-12-21 iOS 533

底部播放栏在同集切换失败后提供独立的返回原版本按钮，冷却结束后才可操作，继续检查播放请求、权限和进度。iPhone 模拟器在 532 用例增加 TEST_RUNNER_WWP_MINI_QUALITY=1，旧版缺少该按钮。新版在「我的」直接退回 1080p，未展开播放器，保留暂停位置，通过「正在播放」展开验证。testDockInlineRetry 另测断流后普通重试，从 12.32 秒处恢复，无额外请求。未验真实站点和 iOS 实机。

.local-data/delivery 存放两份 IPA、源码 ZIP 和校验值，签名身份及钥匙串组对照 532、511，未续签。保留 532 供回查。.local-data/apple 下 mini533-after.log、retry533.log、symbol533.log 为验收记录，mini533-before.log 和历史构建为归档候选。恢复参照 531 流程，NAS 卷 2 的 wwp-working/native-app-archives/20261221-apple-533/WWP-iOS-0.103.32-533.tar.gz 已核验 86 个文件。校验记录 .local-data/apple/nas533.sha256，工作目录见 .local-data/apple/work533.path。

### 2026-12-21 iOS 534

底栏七个图标按钮明确设置矩形触控及辅助功能区域。533 的 iPad mini 横屏回退按钮辅助功能宽度只有 18 点。534 在 iPad mini 横屏及 iPhone 18 Pro 竖屏模拟器验证返回、重试、关闭均 44 × 44 点，相隔 4 点，点返回左上角成功恢复。未测实机。.local-data/apple 下 pad534.log、phone534.log 和对应 -shots 保存证据，pad533-scroll.log 用于复现。

.local-data/delivery 保留两份 IPA、源码及校验值，签名和钥匙串组对照 533、511，未续签。按 531 流程恢复 NAS 卷 2 的 wwp-working/native-app-archives/20261221-apple-534/WWP-iOS-0.103.33-534.tar.gz。86 个文件回读一致，校验和符号记录在 .local-data/apple/nas534.sha256、symbol534.log。

### 2026-12-21 原生构建磁盘维护

每轮构建前检查本地可用空间，结束后复核新增缓存和旧输出。主增量目录 .local-data/apple/build 继续使用。优先复用现有构建目录，避免为每次测试保留一套模块缓存。macOS 可运行 python3 apps/apple/clean-build-caches.py 预览已核实停用的 WWP 工程缓存清单，核对清单且无编译进程后加 --apply。仅清理匹配工程的指定 Xcode 缓存和 Intermediates.noindex。Windows 本机无此 Xcode 步骤。应用、符号、源码、日志、设备配置和签名包独立保管。

本轮 .local-data/apple/cache534*-plan.jsonl 与对应 applied 记录一致，共 135 + 115 个缓存目录，释放约 8.1 GiB。清理后复查无剩余候选，签名和符号复核见 postclean534.log。保留 511 实机基线与 533、534 最近两次工作副本。531 至 534 的 NAS 卷 2 归档逐个核验 SHA256 及全部 86 个文件，恢复索引 .local-data/apple/restore531-534.jsonl。531、532 原 work*.path 仅作为历史位置，临时副本已释放。恢复时查索引的 share、archive 和 sha256，按 531 流程解压到新的空工作目录。后续每次归档先核对挂载和可用空间，写入恢复索引并验证后再回收重复构建副本。旧的 Windows 发布树和 iOS 发布产品需另行核验归档，未按文件年龄清除。

### 2026-12-21 iOS 535

章节菜单由 40 点加宽至 44 点。iPhone 18 Pro 模拟器 testPausedEpisodeSwitch 检查章节、选集、上一集、下一集和自动播放均 44 × 44 点且不重叠。点击下一集左上角，从 96 到 97 再到 98，保留暂停、1.5 倍速和画面比例，退出后重新播放正常。本次未测 iPad 或实机。

.local-data/delivery 保留两份 IPA、源码 ZIP 和校验值，身份对照 534、511，未续签。验收见 .local-data/apple/toolbar535-after.log、symbol535.log、nas535.sha256。NAS 卷 2 按 531 流程恢复 wwp-working/native-app-archives/20261221-apple-535/WWP-iOS-0.103.34-535.tar.gz，86 个文件回读通过。本地保留 work534.path 和 work535.path 指向的工作副本。533 的恢复索引更新为 .local-data/apple/restore533.json，逐文件验证后已释放该临时构建副本。无待清理的已识别 Xcode 缓存目录。

### 2026-12-21 iOS 536 与 macOS 0.114（115）

多版本电影在播放器内可打开「影片版本」。非短剧且明确为 movie 的未编号片源，仅两份剪辑标识非空且相同、时长均已知相差不超过一秒、位置有效时继承进度。其他版本读取各自进度，不自动连播。iPhone 模拟器 testMovieVersions 复现旧版缺少入口，新版暂停切换院线 1080p 到 4K 保持 00:04，导演剪辑从零开始，首页保留院线进度。MacStreamChecks 通过无标识、跨剪辑、时长不符和禁止自动连播回归。未测真实站点、iOS 实机、Mac 界面及 Intel。

.local-data/delivery 保存两份 IPA、源码 ZIP、Mac 通用临时签名 ZIP 和校验值，签名身份及钥匙串组对照 535 和 511，未续签。.local-data/apple 下 film536-after.log、mac115-migration.log、mac115-verify、symbol536.log、nas536.sha256 用于验收。NAS 卷 2 按 531 流程恢复 wwp-working/native-app-archives/20261221-apple-536/WWP-iOS-0.103.35-536.tar.gz，86 文件核验。工作副本保留 535、536，534 逐文件核验后释放临时构建，恢复索引 restore534.json。film536-before.log 为诊断归档候选。

### 2026-12-21 iOS 537 与 macOS 0.115（116）

电影不同剪辑版单独记进度。新版本取址失败时，可按原剪辑名、分辨率和时间点返回。iPhone 模拟器 testMovieVersions 覆盖正常切换和 TEST_RUNNER_WWP_MOVIE_FAILURE=1 的 503 返回续播。日志在 .local-data/apple/film537-*.log。Mac 通过逻辑回归、通用包和临时签名检查，界面未实测。

.local-data/delivery 保留 537、回退版 536 和 Mac ZIP。537 已核对四机签名与 511、536 的升级兼容性，实机仍为 511。NAS 卷 2 的 wwp-working/native-app-archives/20261221-apple-537 已校验 86 个文件。保留本地 537、536 工作目录，535 经归档复核后释放，恢复索引为 .local-data/apple/restore535.json。

### 2026-12-21 Windows 历史发布目录归档

在 macOS 上将 .local-data/windows/v85/WWP 至 v95/WWP 归档至 NAS 卷 2 的 wwp-working/native-app-archives/20261221-windows-85-95/publish.tar.gz。回读对比 5938 个文件的 SHA-256，复核源文件并保存 .local-data/windows/restore85-95.json 后移除本地解包目录（逻辑大小 1922042235 字节）。保留安装程序、传输状态和日志。恢复时按索引验证压缩包摘要，在空目录解压并按 files 核对后再取需要的版本。磁盘可用空间仍显示 57 GiB。

### 2026-12-21 iOS 537 剪辑版历史回归

扩展 testMovieVersions，使用一小时有效的模拟会话，在 iPhone 模拟器连续切换院线 1080p、院线 4K、导演剪辑、院线 4K、导演剪辑，重启后验证首页展示最近剪辑版，全部历史分别保留院线 4K 00:04 与导演剪辑 00:07。模拟服务只签发一次登录，两次会话检查，退出后无残留会话。记录在 .local-data/apple/film537-persistent.log。本轮仅改验证代码，537 交付包未重建。

### 2026-12-21 iOS 537 历史快捷续播与版本下架

iPhone 模拟器 testMovieVersions 在重启后从全部历史点击较早的院线 4K 快捷播放。默认用例检查实际取址、播放器版本、进度推进以及导演剪辑记录未变。TEST_RUNNER_WWP_REMOVED_CUT=1 使院线 4K 在会话恢复后下架，验证提示重新选择、保留版本和播放按钮、无自动取址。两项通过，日志在 .local-data/apple/film537-quick.log 和 film537-removed.log。仅修改测试，实机未验证。

### 2026-12-21 iOS 538 与 macOS 0.116（117）

电影历史所指版本下架时，详情页提示原版本和进度，优先预选同一影片最近看过且仍可用的版本，沿用该版本自己的进度。保留原请求标识以防自动播放替代版本。iPhone 模拟器 testMovieVersions 正常续播与 TEST_RUNNER_WWP_REMOVED_CUT=1 均通过，见 .local-data/apple/film538-{quick,removed}.log。Mac 通过逻辑回归、通用包与临时签名检查，未实测界面。

.local-data/delivery 保留 538、回退版 537 和 Mac ZIP。四机签名核对 511 和 537，未安装。NAS 卷 2 的 wwp-working/native-app-archives/20261221-apple-538 回读 86 个文件通过。保留 538、537 本地构建，已核验并释放 536 构建，恢复索引为 .local-data/apple/restore536.json。

### 2026-12-21 iPad mini 横屏电影版本验证

iPad mini A17 Pro 模拟器横屏 1133 × 744 点，testMovieVersions 确认详情页版本和播放按钮可点且互不重叠，截图显示海报与操作区左右分栏。播放器内 XCUI 的 isHittable 对切换版本返回 false，改用实际坐标点按 44 × 44 点按钮并检查播放状态、菜单和取址。院线 4K 与导演剪辑版分别保留 4 秒、7 秒，横屏重启后从全部历史点院线版恢复正确。仅测试改动，非真机或 VoiceOver 验证。保留 .local-data/apple/film538-pad.log、film538-padTap.log 和 pad538-check 下的详情截图与首次失败记录。测试后模拟器已自动关闭。

### 2026-12-21 iOS 539

多版本电影详情将分辨率与版本编号放在一起，参数行保留 HDR、编码、音轨、字幕及大小，空行隐藏。普通剧集与单版本的参数显示沿用原逻辑。iPad mini 横屏模拟器完成切换、重启续播，iPhone 模拟器通过切换失败返回。两者都检查分辨率、HDR10、HEVC 和英语音轨的显示。见 .local-data/apple/film539-pad.log、film539-failure.log 和 pad539-check/detail.png。

.local-data/delivery 保留 539 与 538。已检查相对 511 与 538 的签名兼容，未续签或安装，实机仍为 511。NAS 卷 2 的 wwp-working/native-app-archives/20261221-apple-539 已逐项核对 86 个文件。537 构建副本已复核释放，索引 .local-data/apple/restore537.json。Mac 未重新打包。

### 2026-12-21 iOS 540

控件隐藏时允许从原工具栏和进度条区域横滑，保留上下各 12 点边缘及原有竖滑、可见控件规则。iPhone 18 Pro 模拟器 testLandscapeLongSwipe 在 539 复现顶部不响应，540 从顶部 36 点及距底部 48 点横滑半屏分别快进和后退 661 秒，双击、撤销、锁定与边缘往返通过。见 .local-data/apple/bands540-before.log 和 bands540-after.log。iPad 和实机待验。

.local-data/delivery 保留 540 与回退版 539，签名覆盖四机并与 511、539 匹配，未续期或安装。NAS 卷 2 的 wwp-working/native-app-archives/20261221-apple-540 已逐项核验 86 个文件。538 构建副本经复核释放，索引 .local-data/apple/restore538.json。

### 2026-12-21 iOS 540 iPad 隐藏工具栏手势

testTabletWindowGestures 在 iPad mini A17 Pro 模拟器通过。竖屏、播放器手动旋转、设备横屏、684 × 385 点小窗均从画面顶部 51 点和距底部 52 点处横滑，分别快进和后退 36 分钟，时钟回到原位并保持暂停。原有窗口外误触、亮度音量提示、撤销与双击检查通过。首次竖屏距屏幕顶部 38 点起滑被系统窗口拖动接管，未覆盖该区域，保留 iPadOS 操作。未测实机。仅更新测试，未重打包。保留 .local-data/apple/window540.log、win540check 和 window540b.log，模拟器已关闭。

### 2026-12-21 iOS 541

控件隐藏时，左侧亮度和右侧音量也能从原工具栏、进度条区域起滑，保留上下 12 点系统边缘。可见控件规则不变。iPhone 18 Pro 模拟器 testLandscapeLongSwipe 在 540 复现顶部下滑没有亮度反馈，541 距上 40 点下滑、距下 52 点上滑分别显示亮度 6% 和 50%、模拟音量 56% 和 100%，暂停与时钟保持。横滑、双击、撤销、锁定通过。见 .local-data/apple/levels541-before.log 和 levels541-after.log。iPad 新增竖滑和真机音量待验。

.local-data/delivery 保留 541 与回退版 540，签名覆盖四机并与 511、540 匹配，未续期或安装。NAS 卷 2 的 wwp-working/native-app-archives/20261221-apple-541 已核验 86 个文件。539 构建副本经复核释放，索引 .local-data/apple/restore539.json。

### 2026-12-21 iOS 541 iPad 隐藏控件竖滑回归

iPad mini A17 Pro 模拟器 testTabletWindowGestures 在竖屏、手动旋转、设备横屏和小窗分别从顶部 51 点向下及距底部 52 点向上滑动画面高度的 26%。共 16 次竖滑，左侧亮度与右侧模拟音量方向正确，原位置及暂停状态保持。横滑往返 36 分钟、窗口外误触、撤销和双击也通过。保留 .local-data/apple/window541.log，模拟器已关闭，仅变更测试。实机系统音量待验。

核对 511 和 541 两组 IPA 内嵌描述文件，分别在北京时间 2026-12-24 21:40:29 和 21:44:01 到期。verify-ios-delivery.py --check-renewal 核对四机后返回 2，本机暂无更晚的匹配描述文件。未申请或安装。

### 2026-12-21 iOS 升级前按设备比较签名期限

工作树 apps/apple/verify-ios-delivery.py 在 --check-before-upgrade 和 --check-archives 下，按设备及各自指定的 --upgrade-from 或 --model-baseline 版本比较归档有效期。有效期取描述文件与证书中较早者。多包覆盖时只列出有效期最长的匹配包，若仍短于旧版归档的最长有效期则检查失败。单用 --upgrade-from 仍是身份检查。设备查询仅核对已装版本，期限来自归档，不能推断同版本其他重签包的期限。

macOS 上 test_ios_delivery.py 26 项通过。541 相对 511 的四机 --check-archives 与 --check-before-upgrade 通过，实机均为 511。归档期限均未延长，见 .local-data/apple/preflight541-live.log。仅修改交付工具及测试，不改已签名源码包。

### 2026-12-21 冻结构建签名前选择有效期

工作树 sign-snapshot-ios.py 先验证 --profiles-from 的全部 IPA，再按设备选择有效期最长的归档签名。有效期相同时优先选有本机签名身份的一份，仍相同则按文件名排序。最长有效期无法满足或缺签名身份时停止。临时签名后通过 --check-archives 对比原目录再发布输出，不连接开发者门户。

macOS 上 test_ios_delivery.py 27 项通过。用冻结 541 和 540 的描述文件在本机临时目录实际重签，2 份 IPA 及源码摘要通过，四机分别对比 540 和 511 归档的有效期相同。已释放临时演练目录，541 交付件前后 SHA-256 相同。保留 .local-data/apple/sign541-preflight.log。未安装或续期。

### 2026-12-22 iOS 542

横滑预览对至少一小时且无分集时间轴的内容显示剩余时长，按显示的总时长和目标时间整秒相减。iPhone 18 Pro 模拟器 testPausedSwipeBounds 使用邮箱登录，经播放帮助重置并切换上限，1:00:24 样片滑到 10、20、36 分钟显示剩余 50:24、40:24、24:24。24 秒短片不加剩余提示。两种样片均已验证片头、片尾和暂停状态。见 .local-data/apple/remaining542c.log 和 remaining542short.log。打包后仅修订测试初始设置，未改应用逻辑。

.local-data/delivery 保留 542 和回退版 541，签名适配四台设备，未续签或安装。NAS 卷 2 的 wwp-working/native-app-archives/20261222-apple-542 已回读核对 86 个文件。释放 540 工作副本前已复核归档，索引 .local-data/apple/restore540.json。

### 2026-12-22 iOS 543

原始比例下可在字幕菜单切换上移横屏进度条，设备持久保存。默认关闭，竖屏不移动，铺满仍由保留画面底部控制。iPhone 18 Pro 模拟器 testLandscapeLongSwipe 使用 WWP_FIT_SAMPLE 指定硬字幕长片。542 截图见 .local-data/apple/seek542burn，543 见 seek543/landscape.png，进度条中心从 347 上移至 263 点，不再穿过样片底部单行硬字幕。验证横竖屏预览、撤销、进度条无交叠与恢复原位。菜单中心自动化点按未关闭菜单，改点文字区域通过，见 lift543c.log，真机待验。临时样片已释放，用 seek542/sample.png 以 ffmpeg -loop 1 -framerate 2 输入并指定 -t 3624 -c:v libx264 -preset ultrafast -g 6 -pix_fmt yuv420p -movflags faststart 可重建。

.local-data/delivery 保留 543 与 542，核对四机签名，未续期或安装。NAS 卷 2 的 wwp-working/native-app-archives/20261222-apple-543 已核验 86 个文件。541 构建副本经归档核对释放，索引 .local-data/apple/restore541.json。

### 2026-12-22 iOS 544

字幕菜单改为弹出列表，沿用 iPad 手动旋转专用面板。iPhone 18 Pro 模拟器 testLandscapeLongSwipe 标准点按完成恢复、上移 84 点、恢复。testCancelCaptionPicker 验证暂停与播放状态下取消文件选择器，testLiveCaptionFit 以 burn191.mp4 验证保留画面底部与恢复居中铺满，实际拖动进度条 2→16→4→16 秒且保持暂停。见 .local-data/apple/center544b.log、cancel544.log、fit544d.log。后者打包后修订测试起始方向和拖动验证，应用源码未改。iPad、实机待验。横屏系统保存密码弹窗曾遮挡模拟器首页，竖屏登录再旋转通过。

.local-data/delivery 保留 544 和 543，签名核对四机，未续期或安装。NAS 卷 2 的 wwp-working/native-app-archives/20261222-apple-544 已核验 86 个文件。542 工作副本经归档核对释放，索引 .local-data/apple/restore542.json。

### 2026-12-22 iPad mini 字幕面板回归

iOS 544 的 testCancelCaptionPicker 在 iPad mini A17 Pro 模拟器通过。测试等待播放按钮并点按其中心，避免误触返回。取消文件选择后暂停保持 00:03，播放从 00:08 到 00:10。手动旋转上移 149 点，设备切横屏后从弹出面板恢复 145 点，全程保持暂停位置。见 .local-data/apple/padCancel544b.log。仅改测试和记录，实机仍为 511。

### 2026-12-22 iOS 545

iPad 结束手动旋转时同步收起字幕面板，避免旧面板消失时立即呈现弹窗。544 在模拟器等待动画通知超时后手动结束测试应用。545 在 iPad mini A17 Pro 模拟器 testCancelCaptionPicker 通过，横屏弹窗转竖屏、手动旋转面板转横屏后可重新操作，暂停位置保持，无动画通知超时。见 .local-data/apple/rotatePanel{544,545}.log。实机待验。

.local-data/delivery 保留 545、544 和实机基线 511，签名及钥匙串组匹配四机，未安装或续期。NAS 卷 2 wwp-working/native-app-archives/20261222-apple-545 已核对 86 个文件。543 构建副本复核归档后释放，恢复索引 .local-data/apple/restore543.json。

### 2026-12-22 iOS 546

545 在最大辅助字体下 iPhone 横屏字幕弹窗首屏只见标题。546 对弹窗内列表使用与工具栏相同的 xxxLarge 字号上限，大字号时扩宽并加高短列表。iPhone 18 Pro 模拟器截图见 .local-data/apple/panel546，testLargeSubtitlePanel 实测文件选择、取消、进度条移动与还原、暂停位置和退出登录，见 largePanel546c.log，unexpected 和 active 均为零。打包后仅调整测试接入长片与退出登录。实机未验。

.local-data/delivery 保留 546、545 与实机基线 511。四机签名检查通过，未安装或续期。NAS 卷 2 wwp-working/native-app-archives/20261222-apple-546 核验 86 文件。544 工作副本核验归档后释放，见 .local-data/apple/restore544.json。

### 2026-12-22 iOS 546 大字体双设备验证

testLargeSubtitlePanel 扩展至 iPad。最大辅助字体下 iPad mini A17 Pro 和 iPhone 18 Pro 模拟器横屏文件导入取消、进度条移动与还原、暂停位置检查和退出登录均通过。iPad 额外检查手动旋转面板关闭、重开及取消文件选择，截图核对标题和按钮可见。两次 unexpected、active 均为 0。见 .local-data/apple/padLarge546.log、padLarge546/shot.jpg、largePanel546d.log。本轮仅更新测试和记录。

### 2026-12-22 iOS 546 正在播放双次切回

testDockOrientation 改用邮箱登录，iPhone 18 Pro 和 iPad mini A17 Pro 模拟器均通过。手动横屏后收起播放器，从我的切回时播放时间继续增加。暂停、上移进度条、收起并进入发现，从正在播放切回后，iPhone 保持 00:08 和上移 84 点，iPad 保持 00:07 和上移 149 点，横屏方向均保留。恢复进度条原位并退出登录后 unexpected、active 均为 0。见 .local-data/apple/dock546.log、padDock546.log。仅修改测试与记录。

### 2026-12-22 iOS 546 迷你播放器邮箱登录

后台恢复与换片测试改走邮箱登录，与亮度音量、自动连播和续播复用 launchEmailViewer。指定的八个迷你播放器单测单独运行时，测试服务校验邮箱请求路径和字段。iPhone 18 Pro 模拟器 testDockBackground 通过，播放中进入系统后台后返回已暂停，手动暂停保持 00:11。随后增加请求校验并通过 testDockReplacement，换片后迷你播放器显示日落之前，两片各请求一次。两轮 unexpected、active 均为 0。见 .local-data/apple/dockEmail546.log、replaceEmail546.log。未改应用或安装。

### 2026-12-22 iOS 547

迷你播放器增加回退 10 秒，沿用播放器跳转与恢复流程，按当前集起点截断。等待重连、音频中断提示或传输速度显示期间隐藏。iPhone 18 Pro 模拟器 testDockRewind 暂停 14→4→0 秒，播放中回退继续播放并从正在播放返回。testMergedBoundary 第 5 集回退至本集起点，历史行与迷你条均为第 5 集 00:00 / 00:15。见 .local-data/apple/rew547b.log、merge547.log。iPad、实机待验。

.local-data/delivery 保留 547 和 546 及实机基线 511，四机签名兼容检查通过，未安装或续期。NAS 卷 2 wwp-working/native-app-archives/20261222-apple-547 核对 86 个文件，545 构建副本归档复核后释放，索引 .local-data/apple/restore545.json。

### 2026-12-22 iOS 547 iPad 迷你播放器

iPad mini A17 Pro 模拟器 testDockRewind 确认横竖屏四个触控区域均在屏内、宽高至少 44 点且互不重叠。截图核对片名、分集、时间与按钮。横屏暂停 17→7→0 秒，播放中回退后切回全屏继续播放。testMergedBoundary 核对回退后迷你条和历史同为第 5 集 00:00 / 00:15。两轮 unexpected、active 均为 0。见 .local-data/apple/padRew547.log、padMerge547.log、padShots547/。仅修改测试与记录，未安装。

### 2026-12-22 iOS 548

窄屏辅助字号下迷你条省去重复的正常播放状态图标，允许长片名缩小至 85%，保留静音、音频中断与传输提示。iPhone 18 Pro 模拟器最大辅助字号 testLargeDock 第二集截图对比，片名由“极夜…”变为“极夜之湖…”，时间由“00:02”变为“暂停 00:02”。回退按钮 44 点，控件不重叠。testLargeDockInterruption 改用邮箱登录，模拟音频中断显示提示并隐藏回退，恢复后按钮重新出现且播放推进。见 .local-data/apple/bigDock547、bigDock548、audio548 各自目录及同名 .log。iPad 和实机待测。

.local-data/delivery 保留 548、547 及实机基线 511。两包覆盖四个设备，未安装或续期。NAS 卷 2 wwp-working/native-app-archives/20261222-apple-548 核验 86 个文件，546 构建副本核验归档后释放，索引 .local-data/apple/restore546.json。

### 2026-12-22 iOS 548 iPad 横屏与实机预检

iPad mini A17 Pro 模拟器最大辅助字体 testLargeDock 第二集横屏，截图确认片名、集数、暂停时间和总时长，回退、播放和关闭按钮各 44 点。首轮退出登录转竖屏时有 60 秒动画通知等待；增加邮箱输入验证后复测通过，无等待警告，未证明真机有此问题。见 .local-data/apple/padBig548.log、padBig548ok、padBig548b.log。仅改测试和文档。

只读预检 pre548-live.log 核对四台实机均为 0.103.10（511），548 的签名身份与钥匙串组匹配。renewal548.log 未找到更晚的本机描述文件，两包分别于北京时间 12 月 24 日 21:40:29、21:44:01 到期。未安装或续期。

### 2026-12-22 macOS 0.117（118）

在线播放器回退 10 秒按钮、左方向键和 J 键使用当前文件的合并分集或短剧分集起点，Shift 左方向键仍可精调跨集。MacStreamChecks --short-migration 边界测试通过。Apple Silicon MacChecks --mac 在本地服务 AVPlayer 暂停状态测试模拟按键，21.6→11.6→11.5→11.5，Shift 左到 10.5。未实测界面点击、Intel、生产站点。iOS 548 未改包。

.local-data/delivery/WWP-Mac-0.117.zip 已回读、比对构建目录、验证临时签名和双架构，保留 0.116 回退。保留 .local-data/apple/mac118-verify、mac118-build.log、macKeys118 和 macRewind548 相关日志，两个临时测试执行文件已释放。

### 2026-12-22 iOS 549

全屏时长按时钟的十秒回退和 J、⌘← 按当前分集起点截断，键盘触及非零边界显示“已到本集开头”。拖动进度和指定时间保持原行为。iPad mini 模拟器 testMergedBoundary 在第 5 集验证 14→9 秒、再次回退提示、L/J 往返与暂停。iPhone 18 Pro 模拟器 testPausedStepMenu 用邮箱登录，普通影片 0→10→20→10 秒与重开续播通过。见 .local-data/apple/padMerge549.log、step549.log。未测试实体键盘。

.local-data/delivery 保留 549、548 和实机基线 511。四机签名与钥匙串组核对通过，未安装或续期。NAS 卷 2 wwp-working/native-app-archives/20261222-apple-549 核验 86 文件，547 构建副本复核归档后释放，索引 .local-data/apple/restore547.json。

### 2026-12-22 iOS 550 与 macOS 0.118（119）

iOS 迷你播放器与 Mac 回退改用章节起点，避免用截断后的已播放时长反推起点。与 iOS 全屏共用 600 刻度向上取整。MacStreamChecks 章节 10.001 至 14 秒、下一集 21 秒，17 秒回退旧值 13.001667，修复后 10.001667。iPad mini 模拟器 testMergedBoundary 验证连续分集、历史、全屏按钮和键盘。见 .local-data/apple/macRewind550before.log、macRewind550.log、padMerge550.log。未测实体设备或 Intel 运行。

.local-data/delivery 保留 550、549、实机基线 511 及 Mac 0.118、0.117。四设备签名检查通过，未安装或续期。Mac 通用 ZIP 回读与临时签名、架构核验通过，保留 mac119-verify 和 mac119-build.log，释放两个临时测试执行文件。NAS 卷 2 wwp-working/native-app-archives/20261222-apple-550 核验 86 文件，548 工作副本复核后释放，见 .local-data/apple/restore548.json。

### 2026-12-22 历史编译产物 512–530

使用 tools/archive-ios-builds.py 在 NAS 的 192.168.1.16:/volume2/2 下 wwp-working/native-app-archives/20261222-ios-512-530 保存 19 份 build 归档和逐文件清单。归档合计 226,747,482 字节，665 个条目。[恢复索引](ios-archive-20261222.sha256) 与 NAS SHA256SUMS 相同，摘要 898ef949fbff1b3ca9a8f5c2515df35edd7c2005bfa9bc5625e5fbaf22f4f75a。

在本机 APFS 逐个试恢复，19 份均通过文件、版本、执行权限检查。再次核对索引和交付件后仅释放对应的 build/Build 目录，文件逻辑大小 779,128,346 字节。各版冻结源码、Logs、signed 与 delivery 仍在本机。保留 .local-data/apple 下 arc512-530.log、restore512-530.log、released512-530.jsonl。511 实机基线、549 回退及 550 工作副本未动。

恢复前核对 NAS 挂载导出和空间。以 512 为例，令 ARCHIVE 指向上述目录，运行 python3 tools/check-ios-restore.py docs/ios-archive-20261222.sha256 "$ARCHIVE" 512 --scratch .local-data/apple。该命令只试恢复，完成后清除临时目录。需要调试符号时，校验后将相应 tar.gz 解到新的空目录，从 apple/WWP-iOS-0.103.11-512/build/Build/Products/Release-iphoneos 取出 WWP.app.dSYM。不要覆盖现有工作目录。

### 2026-12-22 iOS 550 分集起点与重启续播

testMergedBoundary 增加持久测试会话、重启和历史入口验证，要求一次登录两次会话核验。iPad mini 和冷启动 iPhone 13 mini 模拟器均显示第 5 集 00:00，继续后文件时钟为 00:10（集首 9 秒）。已启动的 iPhone 18 Pro 模拟器首次运行未响应 ⌘→，未定位。iPhone 18 Pro 的 testChapterBoundaryResume 与 testChapterPickerResume 通过邮箱登录和专区 PIN，第 97 集回退后切到第 95 集再从选集进入正确分集，集首不出现重复继续按钮，中途显示继续第 97 集 00:05。见 .local-data/apple/padResume550b.log、compact550.log、short550-Boundary.log、short550-Picker.log。只改测试和记录，未改包。

### 2026-12-22 iOS 550 分集键盘隔离

iPhone 18 Pro iOS 27 模拟器同一台、同一测试代码，testMergedBoundary 在已启动状态首次 ⌘→ 无提示且停在 00:09。通过 python3 apps/apple/test-playback-keys.py <专用模拟器UUID> --restart --case testMergedBoundary 重启后提示快进 5 秒至 00:14，回退至 00:09，重启应用续播通过。随后直接连续运行再次无提示，停在 00:09。见 .local-data/apple/warm550.log、cold550.log、afterCold550.log。两次失败均在重启应用之前中止，未走到退出登录，测试服务随进程结束。结果与 378 版隔离现象一致，未定位系统或应用侧根因，未验证实体键盘。脚本已包含此用例，失败不自动重试。仅修改测试与记录。

### 2026-12-22 iOS 550 触屏与键盘独立回归

testMergedBoundary 现走纯触屏路径，testMergedBoundaryKeys 保留原键盘断言，二者共用分集、迷你条、历史、登录恢复和请求校验。键盘脚本现用 --case testMergedBoundaryKeys。iPhone 18 Pro 模拟器连续使用状态触屏测试通过，11 秒回退到第 5 集起点 9 秒，再退仍为 9 秒。独立冷启动键盘测试通过，⌘→ 至 14 秒，后退至 9 秒，验证边界提示和 L/J。两次重启应用后均从第 5 集续播，时钟 10 秒，unexpected 和 active 均为 0。见 .local-data/apple/touch550.log 和 splitKeys550.log。未解决连续运行模拟器键盘输入异常，未更改产品或安装包。

### 2026-12-22 iOS 551

全屏长按时钟选后退十秒，触及非零集首或文件开头分别提示已到本集开头、已到片头。已在起点时再次操作仍有提示，不重复跳转。触屏起点提示 2.5 秒，其余保持 1.5 秒。iPhone 18 Pro 模拟器 testMergedBoundary 11→9 秒并再次后退，均验证显示、消失、暂停和重启续播，testPausedStepMenu 验证片头提示与重开续播。见 .local-data/apple/touch551b.log、step551.log。iPad 与实机未验。

.local-data/delivery 保留 551、550 及 511 实机基线。签名覆盖四机，未安装或续期。NAS 卷 2 wwp-working/native-app-archives/20261222-apple-551 已回读核对 86 文件。549 工作副本归档核对后释放，索引 .local-data/apple/restore549.json。

### 2026-12-22 iOS 552

手动旋转 iPad 画面时，长按时钟的十秒跳转菜单跟随画面显示左退右进。iPad mini 模拟器 551 复现数字侧转和按钮竖排，552 截图和点击验证通过。iPhone 18 Pro 和 iPad mini 模拟器 testPausedStepMenu 验证暂停状态 0→10→20→10 秒、片头提示、取消时间面板与重开续播。见 .local-data/apple/steps551、steps552、padStep552.log、step552.log。

.local-data/delivery 保留 552、551 和 511 实机基线，签名覆盖四机，未安装或续期。NAS 卷 2 wwp-working/native-app-archives/20261222-apple-552 核验 86 文件，550 工作副本归档核对后释放，索引 .local-data/apple/restore550.json。

### 2026-12-22 iOS 552 播放中十秒菜单与自动隐藏

新增 testPlayingStepMenu，启用自动隐藏，在长片播放中长按时钟并等待 7 秒，再点快进，验证仍在播放、控件恢复自动隐藏、点画面唤出且进度继续。iPhone 18 Pro 竖屏与 iPad mini 手动旋转模拟器均通过。扣除单调时钟耗时后，整秒显示估算分别前进 10.82 和 9.85 秒，允许 2 秒读数误差。两轮 unexpected、active 均为 0。见 .local-data/apple/idleLong552b.log、padIdle552.log。初次 24 秒片源不足以完成隐藏后唤出检查，最终改用一小时片源。仅修改测试与记录，未重新打包或安装。

iOS 续签验收（2026-12-22）
在 verify-ios-delivery.py 的 --upgrade-from 配合 --check-archives 或 --check-before-upgrade 时，可加 --require-extension，逐台要求新包最佳有效期严格晚于该机旧包。renew-ios.py 使用 --output 和 --upgrade-from 交付时自动启用。普通升级和演练允许有效期相同。macOS 用 511 → 552 验证，四台普通检查通过，续签检查按预期拒绝。

### iOS 0.103.52（553）手动横屏的定时停止

iPad 手动旋转时，定时选项在跳转面板内随画面展开，普通方向仍使用系统菜单。iPad mini 与 iPhone 模拟器 testSleepTimer 完成设定、取消、到时暂停、点按锁定和解锁、继续播放。553 冻结后仅 OnlineTests.swift 更新了手机端点按验收，应用 Swift 源文件与归档一致。签名期限仍为 12 月 24 日晚，实机保留 511。NAS 卷 2 的 20261222-apple-553 已逐文件验证，保留本机 553 和 552，551 的恢复索引在 .local-data/apple/restore551.json。

### iOS 0.103.53（554）横屏定时面板字号适配

iPad 手动横屏时，本集结束和取消定时各占一行，分钟按钮普通字号双列，辅助功能字号按面板自身环境改成单列，下方选项可滚动。iPad mini 模拟器 testChapterStop 验证最大辅助字号下前两项宽度均为 448 点，第 96 集停在 00:11，继续进入第 97 集。testSleepTimer 验证普通字号设置、取消、暂停与恢复。NAS 卷 2 的 20261222-apple-554 已核对 86 个文件。本机保留 554 和 553，552 的恢复索引为 .local-data/apple/restore552.json。四台设备安装版本仍为 511。

### 2026-12-22 原生历史安装包恢复

NAS 导出 192.168.1.16:/volume2/2 下的 wwp-working/native-app-archives/20261222-native-packages 保存 Windows x64 0.70–0.93 和 iOS 512–552 安装包。106 个文件合计 2,109,635,974 字节，经 SHA-256 和 ZIP CRC 验证。两份相同 IPA 只存一次。[恢复索引](native-packages-20261222.sha256) 以 .local-data 为相对根，记录 188 条原路径，与 NAS RESTORE.sha256 相同，SHA-256 为 cf3c0a8d3b6c28ea8c5b985184b43ec93522487f596cf48d78ce20019f956d74。原 SHA256SUMS 保留历史记录。iOS 511、553、554 及 Windows 0.94、0.95 保留本机。Windows 0.98 仍在原 NAS 交付位置。

先检查挂载映射及容量，将 ARCHIVE 替换为实际归档目录，STAGE 替换为本机不存在的新目录。Python 3.11+ 在仓库根执行下列命令，Windows 可使用 py -3.12。

```
python3 tools/restore-native-packages.py docs/native-packages-20261222.sha256 "ARCHIVE" "STAGE" WWP-iOS-0.103.51-552-signed-1.ipa WWP-iOS-0.103.51-552-signed-2.ipa WWP-Windows-x64-0.93-Setup.zip
```

工具只在新目录还原所选副本和对应 SHA256SUMS。使用 --require-source 时，将本地 .local-data/delivery 同版 source.zip 复制到 STAGE/delivery。macOS 已按上述示例试恢复并验证 552 两个 IPA 的签名、源码摘要和四机覆盖。未在 Windows 实机验证。恢复不会延长签名期限。

### iOS 0.103.54（555）切换网络后加快恢复速率显示

胶片下方已有数值随后采样失效时，250 毫秒后重采一次。恢复数值或持续缺数后保持每秒一次。macOS 独立运行 ProgressChecks 中的速率用例，通过模拟换网、计数复位和过期日志检查。iPhone 模拟器 testPausedScrubReconnect 和 testSlowStart 均通过，验证初始等待和拖动卡住时出现数字速率。真机 Wi-Fi 与蜂窝切换待验。NAS 卷 2 的 20261222-apple-555 已复核 86 个文件，保留 555、554 构建及 511 实机基线，553 恢复记录在 .local-data/apple/restore553.json。

### iOS 0.103.55（556）胶片速率异步读取

Streaming.swift 的速率采样在 Swift 6.4 和 iOS/macOS 27 起使用异步日志获取，读取后复核任务取消状态和播放器当前条目。旧系统保留同步分支。iPhone 模拟器 testSlowStart 和 testDockAuto 通过，第二集加载时显示设备速率。macOS 独立采样检查通过，没有发布新 Mac 包。旧系统、真实网络切换仍待验证。NAS 卷 2 的 20261222-apple-556 核验 86 个文件。保留 556、555 构建和 511 实机基线，554 恢复索引 .local-data/apple/restore554.json。

### iOS 0.103.56（557）定位中断的诊断位置

拖动后卡顿、定位超时、重新载入和重试按请求目标记录。恢复播放仍记实际时钟。bufferedEnd 仅计算覆盖该时刻的连续缓存，空缺时省略。独立运行 ProgressChecks 的诊断断言，iPhone 模拟器 testSwipeReplacementRange 复测卡顿、两次超时和两次重试均为 2163.913 秒，恢复后 2165.405 秒。未验证线上中断。NAS 卷 2 的 20261222-apple-557 核验 86 个文件，保留 557、556 构建及 511 实机基线，555 恢复索引 .local-data/apple/restore555.json。

### iOS 0.103.57（558）专区预览遮罩

隐私遮罩使用模态辅助功能焦点和通用标签。iPhone 模拟器 testPrivateSearchSwitcher、testPrivateSwitcher 验证搜索页、输入三位 PIN 和全屏锁定播放时，多任务预览可见内部采样区峰值亮度均为 0，返回后清空未完成的 PIN 并重新验证。未在实机测试 VoiceOver。NAS 卷 2 的 20261222-apple-558 核验 86 个文件，保留 558、557 构建及 511 实机基线，556 恢复索引 .local-data/apple/restore556.json。

### 558 专区手动横屏弹窗回归

在 iPad mini (A17 Pro) 模拟器运行 testPrivateRotatedTimerSwitcher。设备保持竖屏，专区续播后在播放器内手动旋转，展开跳转面板和定时选项再进入多任务视图。当前应用卡片采样峰值亮度为 0。返回后重新要求 PIN，面板、播放位置、私密片名与集名均不可见，普通历史无该片，服务端测试会话归零。模拟器另有 local.wwp.WWP 0.57（57），与 com.boccaro.wwp 0.103.57（558）不同，未移除。只新增回归测试，未重打安装包。

### iOS 0.103.58（559）家长 PIN 重填

输入部分或全部 PIN 后，可清空并继续键入。重填时移除上一次错误提示。iPhone 与 iPad mini 模拟器 testParentLandscape 验证解锁、账号验证、新 PIN 重填和取消，iPad 验证回车。iPhone testParentCooldown 验证换账号后仍累计失败，冷却倒计时从 29 秒到 26 秒，重启后剩 19 秒。NAS 卷 2 的 20261222-apple-559 逐项核验 86 个文件，保留 559、558 构建及 511 实机基线，557 恢复索引 .local-data/apple/restore557.json。

### iOS 0.103.59（560）登录字段单独修改

邮箱和密码支持分别清空并继续输入。修改时移除旧凭据错误，网络提示和限流倒计时保留。iPhone 和 iPad mini 模拟器 testLoginRecovery 通过。iPad 使用 TEST_RUNNER_WWP_LOGIN_TIMEOUT=1，测试服务不应答后 90.924 秒连接关闭，未重填直接重试。首次退出被延迟的保存密码弹窗打断，冻结后仅更新 UI 测试等待逻辑，复测活动会话归零。NAS 卷 2 的 20261222-apple-560 核验 86 个文件，保留 560、559 构建及 511 实机基线，558 恢复索引 .local-data/apple/restore558.json。

### 2026-12-22 511 → 560 跨版本覆盖验证

四台实机只读回查均为 511。560 的签名、钥匙串组和覆盖检查通过，有效期未延长。test-upgrade-resume.py 从 511 起在普通续播测试的旧版也使用邮箱入口，测试端检查站点和通行码控件不可见。两版均由校验过的归档源码编译为模拟器应用，在 iPhone 18 Pro 模拟器分别覆盖安装，第一次恢复登录故意返回 503。每组只发起一次登录，退出后活动会话为零。

- --parent-lock --parent-cooldown --restore-unavailable 验证 PIN 限制剩余 29 秒，升级与恢复后剩 7 秒，普通片库不含私密卡片，原 PIN 解锁后可继续观看。记录在 .local-data/apple/parent511to560.log。
- --restore-unavailable --background-before-upgrade --background-seconds 2 --touch-swipe-after-upgrade 验证 00:09 续播和 20 分钟设置。再次保存 20:16 后终止并重启，实际播放从 20:17 继续。切换至 10 分钟后重启，后退 600 秒。记录在 .local-data/apple/public511to560.log。

NAS 卷 2 的 wwp-working/native-app-archives/20261222-upgrade-511-560/sim.tar.gz 已逐文件核对 3494 项，SHA-256 为 b67cd1b8c1f60f1fc532545bbde12041f66de2bb2e342c1ea434079a6348d63b。恢复索引 .local-data/apple/restoreSim511to560.json，已释放此次临时构建。未覆盖实机或发布新版本。

### iOS 0.103.60（561）等待地址时收起与重试

普通影片首次等待地址及播放器准备阶段可收起。小播放条沿用现有半秒刷新，等待地址满 8 秒出现重新获取按钮，重试前复核当前请求、授权及开始时间。iPhone 模拟器 testMiniSlowGrant 验证首次取消、续播时切到“我的”、手动重试一次、回到“正在播放”后继续推进。testPrivateBackgroundGrant 在冻结后增加按钮断言，验证专区等待地址期间不能收起、没有小播放条入口，后台返回重新上锁。NAS 卷 2 的 20261222-apple-561 核验 86 个文件，保留 561、560 构建及 511 实机基线，559 恢复索引 .local-data/apple/restore559.json。未覆盖安装。

### iOS 0.103.61（562）加载时保留目标集数

等待地址期间，小播放条和正在播放使用目标时间匹配集数。iPhone 模拟器 testMergedPicker 验证第 5 集收起和重新展开，testPendingShortEpisode 验证同文件第 26、27 集切换到第 27 集后加载时暂停，展开停在 00:11。两份签名包与四机 511 归档升级权限核验通过，未安装。NAS 卷 2 的 20261222-apple-562 已核验 86 个文件。保留 562、561 构建及 511 基线，560 核验后释放，恢复索引为 .local-data/apple/restore560.json。

### iOS 0.103.62（563）单文件剧集选集

详情页对只有一个文件且存在可选章节的普通剧集显示选集入口。小播放条和正在播放标签可识别有效章节，即使其他集号有多个起点。保留原有自动跳转校验。iPhone 与 iPad Air 模拟器 testSingleMergedPicker 均验证第 3 集有两个起点时不提供该集入口，可直接选择第 2 集，收起及重新展开后位置正确，仅请求一次目标文件。NAS 卷 2 的 20261222-apple-563 已核验 86 个文件，保留本机 563、562 与实机基线 511，561 恢复索引为 .local-data/apple/restore561.json。

### iOS 0.103.63（564）播放中切换单文件剧集

详情页和播放页共用选集入口条件，单文件合并剧集可以在播放器中直接选择有效章节。iPhone、iPad Air 模拟器 testSingleMergedPicker 验证第 2 集暂停后切回第 1 集，时间归零、保持暂停，冲突的第 3 集不显示，且全程只取址一次。四机 511 归档的升级签名和钥匙串组核验通过，未覆盖实机。NAS 卷 2 的 20261222-apple-564 已核验 86 个文件。本地保留 564、563 及实机基线 511，562 恢复索引为 .local-data/apple/restore562.json。

### iOS 0.103.64（565）合并剧集的集内进度

播放器、详情页、小播放条与普通剧集历史共用章节进度。若第 3 集有重复起点，前一集计时止于最早边界，重复集不参与进度定位。自动跳集规则保持原样。iPhone 模拟器 testSingleMergedPicker 验证顺序重复起点、详情页与首页卡片。iPad Air 模拟器用逆序重复起点验证重启后历史和详情页，iPhone 模拟器 testMergedPicker 回归多文件切换、重启和续播。macOS 仅执行 Swift 类型检查。四机 511 基线签名校验通过，未安装。NAS 卷 2 的 20261222-apple-565 已核验 86 个文件，本机留 565、564 构建及 511 基线。563 的交付包和源码摘要复核通过，冻结构建恢复索引为 .local-data/apple/restore563.json。

### iOS 0.103.65（566）部分章节异常时的本集回退

完整时间线缺失时，手动回退可引用当前有效章节的起点。小播放条、全屏后退十秒与键盘使用同一 600 刻度取整规则，不更改拖动和自动切集。iPhone 模拟器 testSingleMergedPicker 在 15 秒暂停后回到 11.5 秒，重复回退显示已到本集开头。iPad Air 模拟器第一次未捕获快捷键提示，拆分键盘用例后通过 test-playback-keys.py 冷启动执行 testSingleMergedPickerKeys，时钟 11→16→11→11，保持暂停，重启后第 2 集记录正确。日志 single566.log、singleAir566.log、key566.log。未验证实体键盘。macOS 仅类型检查。两包对四机 511 基线签名校验通过，未覆盖安装。NAS 卷 2 的 20261222-apple-566 已复核 86 个文件。本地保留 566、565 和 511 基线，564 恢复索引为 .local-data/apple/restore564.json。

### iOS 0.103.66（567）合并剧集的重试位置

播放中断时，重试按钮、正在播放与小播放条显示有效章节的集数和集内时间。取址与播放器跳转保留绝对时间。首次取址延迟 7.5 秒后返回 503，等待期间暂停。iPhone 模拟器 testMergedPausedRetry 修复前为 00:11，修复后为第 2 集 · 00:00，全屏重试通过。iPad Air 模拟器 testMergedMiniRetry 小播放条重试通过。两条路径均保持暂停且只为同一文件请求两次，见 retry567.log、retryAir567.log。仅模拟测试，未覆盖安装。两包对四机 511 签名基线检查通过，NAS 卷 2 的 20261222-apple-567 已校验 86 个文件。本机保留 567、566 与 511 基线，565 恢复索引为 .local-data/apple/restore565.json。

### iOS 0.103.67（568）普通合并剧集缺集恢复

实测片长短于所选章节起点时显示缺集提示，允许重新选集。按账号保存片长修正，目录时长、字节数或章节位置与集号变化时重新判断。iPhone 模拟器 testMissingMergedEpisode 验证 24 秒文件缺少从 32 秒开始的第 3 集，取消重选后可再次选第 2 集。iPad Air 模拟器同例增加重启后检查，选集页提示并隐藏缺集。testMissingShortSameFile 验证短剧 97→96 集，冻结后仅将该测试的退出登录步骤改为兼容“更多”菜单的已有方法，重跑通过。macOS 仅类型检查。两包与四机 511 签名基线一致，未安装。NAS 卷 2 的 20261222-apple-568 已校验 86 个文件。本地保留 568、567 与 511 基线，566 恢复索引为 .local-data/apple/restore566.json。

### iOS 0.103.68（569）跨文件保留章节片长

开始播放时按账号和当前目录取回全部有效片长修正，同一次播放中按文件更新。iPhone 模拟器 testMissingMergedCrossFile 修复前重启后从第 5 集打开播放器选集，首文件的缺集提示消失。修复后第 3 集仍隐藏，第 2 集可选。iPad Air 模拟器扩展验证目录更新后旧修正失效，第 3 集从 18 秒开播。见 beforeCross569.log、cross569.log、crossAir569.log。macOS 仅类型检查。两包对四机 511 归档签名基线核验通过，未安装。NAS 卷 2 的 20261222-apple-569 已核验 86 个文件，本地保留 569、568 及 511 基线，567 恢复索引为 .local-data/apple/restore567.json。

### iOS 0.103.69（570）跨文件导航遵守实测片长

跨文件前检查上一文件末集、下一文件首集的起点与已知片长。缺集时禁用跨缺口的快捷导航与连播，仍可手动选集。iPhone 模拟器 testMissingMergedCrossFile 修复前从第 5 集退到第 4 集仍能点第 3 集，修复后该入口消失，目录修正后恢复第 3 集到第 4 集的入口。iPad Air 模拟器 testTruncatedMergedAutoplay 开启连播后第 2 集自然播完停止，手选第 4 集成功。iPhone testMergedAuto 回归完整文件正常连播。日志 beforeCross570、cross570、auto570、normal570。macOS 仅类型检查。四机 511 签名基线核验通过，未安装。NAS 卷 2 的 20261222-apple-570 已核验 86 个文件，本地保留 570、569、511 基线，568 恢复索引为 .local-data/apple/restore568.json。

### iOS 0.103.70–71（571–572）停播原因和手动选集

详情页区分片源缺集、目录缺号和季号不完整。自然播完后提示已停止并提供手动选集。571 的旧目录测试把未标季的第三集与 S01E05 当作同一季，未通过。572 保留原有跨季限制，说明无法确认下一集。iPhone 模拟器 testLegacySeriesGap、testSeriesGap 与 iPad Air 模拟器 testTruncatedMergedAutoplay 均在 572 自然播完后手选下一文件成功。日志 legacy572、gap572、auto572。macOS 仅类型检查。两个版本的四机 511 归档签名基线与 NAS 卷 2 的 20261222-apple-571、20261222-apple-572 各 86 个文件已核验，未安装。保留本地 572、571 与 511 基线。569、570 恢复索引为 .local-data/apple/restore569.json 和 restore570.json。

### iOS 0.103.72（573）收起播放时的缺集提示

普通剧集开启连播并收起时，若播完遇到集号缺口，底栏保留片名和原因。点提示或正在播放可手动选集，取消保留提示，关闭或开始新播放清除。展示、选集返回时复核账号和播放权限。iPhone 模拟器 testDockTruncatedAutoplay 在我的页面停播，取消选集再手选第 4 集，退出仍在我的。iPad Air 模拟器 testDismissDockGap 关闭提示后没有额外请求。见 dockFinal573.log、dismiss573.log。未在真机验证。签名包核对四机 511 归档基线，NAS 卷 2 的 20261222-apple-573 已校验 86 个文件。本地保留 573、572 和 511 基线，571 恢复索引为 .local-data/apple/restore571.json。

### 2026-12-22 iOS 511 → 573 覆盖升级

iPhone 18 Pro 模拟器从卷 2 的 511→560 归档验摘要后只提取 511/WWP.app。首次取用的共享模拟器缓存 573/WWP.app 中 Assets.car 验签失败，未用它升级。核对冻结版 WWP 源码目录、工程和 MobileInfo.plist 后，通过 test-upgrade-resume.py --build-current 构建并验证 clean573/WWP.app。测试完成后共享缓存也已重新通过验签。

- parent511to573.log 记录 --parent-lock --parent-cooldown --restore-unavailable。PIN 失败限制从 29 秒经升级及账号恢复后剩 7 秒，普通片库隐藏专区内容，原 PIN 可解锁。
- public511to573.log 记录 --restore-unavailable --background-before-upgrade --background-seconds 2 --touch-swipe-after-upgrade。只登录一次，覆盖前后保存进度均为 9.738 秒，重启后 20:17 续播，滑动上限调整后实测回退 600 秒。此轮使用新增的安装前后文件核验，两次各 9 项一致。test_upgrade_bundle.py 的三项本地测试通过。脚本变动在 573 冻结后完成。未在 Windows 运行。
- NAS 卷 2 的 wwp-working/native-app-archives/20261222-upgrade-511-573/sim.tar.gz 逐项核验 42 个文件，恢复索引 .local-data/apple/restoreSim511to573.json，已释放本轮 191 MiB 临时目录。仅使用 511、clean573 两个有效子目录，573 子目录为验签失败诊断样本。
- preflight573.log 记录两份真机包的签名和钥匙串组校验。iPad19,1 实机回读 511，其余三台离线。未覆盖实机。

### 2026-12-22 iOS 历史签名副本恢复

本机保留实机基线 511、回退版 572、当前版 573，以及 .local-data/delivery 全部交付件和各签名目录的 SHA256SUMS。tools/archive-ios-signing-copies.py 只复制并校验。449–571 中跳过 468 和 511，共 199 个重复文件（1,322,284,218 字节）已归档到 NAS 卷 2 的 wwp-working/native-app-archives/20261222-signing-copies-449-571。macOS 全量恢复后与签名目录及交付件逐字节比对通过，已移除签名目录中对应副本。记录见 .local-data/apple/signing-copies-449-571.jsonl。Windows 未实测。

使用 Python 3.11+，将 ARCHIVE 换成上述归档的实际挂载路径，STAGE 换成尚不存在的暂存目录。按 docs/ios-signing-copies-20261222.sha256 选择文件名，恢复后目录结构相对 .local-data。

```sh
python3 tools/restore-native-packages.py docs/ios-signing-copies-20261222.sha256 "ARCHIVE" "STAGE" WWP-iOS-0.103.70-571-signed-1.ipa
```

### 573 搜索与播放切换回归

在 573 冻结后扩展 WWPUITests/OnlineTests/testPlaybackDock。暂停影片并收起播放器，输入 a+ 后直接点正在播放，核对入口暂停提示、返回后无屏幕键盘、播放时间不变、仍可按播放。再次收起后检查原文并续输 b 提交，测试服务只收到一次 demo/episode 请求，结束时无活动会话。iPhone 18 Pro 和 iPad Air 11 英寸 M2 模拟器均通过，后者还覆盖横竖屏切换。日志保留在 .local-data/apple/dockSearch573.log 和 dockPadSearch573.log。未重签或安装。

### 573 后开发版 · 小播放条撤销回退

小播放条每次回退后提供 6 秒撤销，恢复最近一次回退前的实际秒数。只对同一 AVPlayerItem 有效，其他手动跳转或收起小播放条会清除记录。首次测试发现跳转通知能清除刚设置的撤销记录，调整为在通知中按来源设置或清除。沿用 step 诊断分类。

testDockRewind 使用模拟服务，iPhone 18 Pro 竖屏暂停 15→5→0→撤销到 5 秒，iPad Air M2 横屏 16→6→0→撤销到 6 秒。两者均验证撤销按钮位置、保持暂停、再次回退后撤销过期、恢复播放及切回播放器。unexpected 和 active 均为零。保留 .local-data/apple/undoMini574.log 失败记录和 undoMini574b.log、undoMiniPad574.log 成功记录。未打包、未安装。

### iOS 0.103.73 (574) · 小播放条回退撤销交付

iPhone 18 Pro 模拟器 testDockRewind 增加播放中撤销，7 秒回退至片头，撤销后读到 8 秒，2 秒后继续前进，切回全屏也继续播放。测试服务仅请求一次，unexpected、active 均为 0。见 .local-data/apple/playingUndo574.log。

.local-data/delivery 保留源码及两份 IPA。symbol574.log 核对 arm64 符号和四台设备的 511 归档升级条件。preflight574.log 实机只读确认 iPad19,1 安装 511，签名和钥匙串组匹配。其他三台离线。本轮未安装，沿用签名在 2026-12-24 晚到期。

本机保留 574 和回退版 573 的冻结目录。NAS 卷 2 的 wwp-working/native-app-archives/20261222-apple-574 已核验 86 个文件，摘要见 .local-data/apple/nas574.sha256。572 冻结目录与归档逐文件比对后释放 50,727,766 字节，恢复索引 .local-data/apple/restore572.json。

### 574 后重签演练（macOS）

设备离线但本机保留配对记录时，可用以下命令对临时重签包核对归档升级条件。仅允许搭配 --rehearse 和 --upgrade-from，不能用于 --output 或 --check-installed。去掉 --check-archives 会逐台核对已安装版本。

```sh
python3 -B apps/apple/renew-ios.py 0.103.73 574 --model iPhone16,1 --model iPhone19,7 --model iPad14,8 --model iPad19,1 --min-hours 48 --rehearse --upgrade-from 0.103.10 511 --check-archives
```

2026-12-22 四台的 511 归档与 574 临时重签包身份和钥匙串组一致。iPad19,1 另行在线演练，回读为 511。28 项交付测试通过。日志见 .local-data/apple/renewOffline574.log、renewLive574.log、renewCheck574.log。本机没有更晚描述文件，未延长签名、安装或生成永久副本。此次工具调整在 574 冻结后完成。

### 574 后开发版 · 外部跳转清除旧撤销

小播放条监听当前 AVPlayerItem 的 timeJumpedNotification。收到跳变通知时，若实际位置与回退目标相差超过 1 秒，清除撤销。这个容差用于回退完成后已开始播放的情况。模拟器调试开关通过 AVPlayer 直接 seek，不走应用内跳转通知。

iPhone 18 Pro 模拟器 testDockRewindExternalSeek 修复前跳到 18 秒仍显示撤销，修复后返回播放器仍暂停在 18 秒且旧撤销消失。testDockRewind 正常暂停和播放撤销通过。两次各请求一次，unexpected、active 均为零。日志位于 .local-data/apple/，externalBefore575b.log 记录复现，externalAfter575b.log 和 normalAfter575.log 记录验收。未实际操作锁屏，未打包或覆盖设备。

### iOS 0.103.74 (575) · 小播放条外部跳转修复

iPhone 13 mini 模拟器 testDockRewind 在 375 点宽度下返回播放区域 159×48，撤销 44×44。截图确认测试片名、集数、暂停及时间完整。iPad Air M2 横屏 testDockRewindExternalSeek 验证直接 seek 至第 18 秒后撤销消失，恢复播放器仍暂停。两轮 unexpected 和 active 均为 0。记录在 .local-data/apple/compactUndo575.log、compactShots575/、airExternal575.log。两个模拟器已关机。尚未在实机锁屏上操作。

.local-data/delivery 的 575 源码及两份 IPA 已核验，symbol575.log 记录四台 511 归档升级条件和符号检查。preflight575.log 实机只读确认 iPad19,1 为 511，钥匙串组及签名身份一致。另三台离线，未安装或续签。保留 575 和 574 冻结目录。NAS 卷 2 的 wwp-working/native-app-archives/20261222-apple-575 逐文件核验 86 项，摘要在 .local-data/apple/nas575.sha256。573 冻结目录复核归档后释放 50,919,980 字节，恢复索引 .local-data/apple/restore573.json。

### 575 后专区隐私回归

iPhone 18 Pro 模拟器配合本机测试服务，testPrivateSearchSwitcher 在解锁专区内搜索成功，切换应用重新锁定后，普通搜索再次提交相同关键词。服务端 private-only-public-search 仅返回 BL 和成人分组测试条目，界面显示没有找到影片，辅助功能标签与值未显示受限片名，清空后搜索、发现、首页无最近搜索。再次输入部分 PIN 切后台后已清空，重新解锁无旧查询。testPrivateQuickResume 增加回退和撤销按钮隐藏检查，退出专区后首页、正在播放和我的观看历史均无专区片名与集名。两次 unexpected 和 active 均为 0。日志 .local-data/apple/privacy576.log、privatePlay576.log。仅调整测试，未生成新包或安装。

### 575 后开发版 · 跨标签删除最近搜索

iOS 每个片库标签单独跟踪当前有效搜索词。删除单条时按去除首尾空白后的词忽略大小写取消同名词的保存资格，其他页面的不同关键词仍能正常保存。清空仍重置全部记录。专区使用独立状态。

iPhone 18 Pro 模拟器 testSearchTabs 修复前删除搜索页的 a+b 后首页查看的 river 无法保存。修复后 a+b 未恢复，lake 仍保留，river 可以重新打开。退出再登录三个标签均无历史。testPrivateSearchSwitcher 验证专区上锁、普通搜索只有受限结果时无记录、重新解锁无旧搜索。两次运行 unexpected 和 active 均为 0。日志在 .local-data/apple/deleteSearch576.log、deleteSearchFixed576.log 和 privacyDelete576.log。尚未打包安装。

### iOS 0.103.75 (576) · 搜索页最近搜索

搜索框为空且有记录时，搜索标签显示最近搜索列表。点词沿用菜单的范围重搜，右侧 48 点按钮删除单条，菜单仍可清空。iPhone 18 Pro 模拟器 testSearchTabs 验证点击重搜、单删、跨标签保留、删至空态和退出后清空。testPrivateSearchSwitcher 检查上锁后无重搜或删除按钮。两次 unexpected 和 active 均为零。见 .local-data/apple/rows576.log、rowsShots576/ 和 privacyRows576.log。

.local-data/delivery 两份 IPA 和源码通过摘要检查，symbol576.log 记录 511 四台归档覆盖及符号检查。未安装或续签。保留 576 和 575 工作目录。NAS 卷 2 的 wwp-working/native-app-archives/20261222-apple-576 核验 86 文件，摘要 .local-data/apple/nas576.sha256。复核后释放 574 工作目录 51,442,810 字节，索引 .local-data/apple/restore574.json。

### 576 后开发版 · 最近搜索辅助字号

iOS 辅助字号下，已有最近搜索的空搜索页不主动唤起键盘，关键词最多三行，范围另起一行。历史图标限制最大字号，点击区域 44 点。普通字号横排。testRecentSearchLayout 使用本机测试服务，iPhone 13 mini 最大辅助字号下首次复现键盘遮挡删除按钮。修复后和 iPad Air M2 横屏均可点击并恢复完整关键词与仅短剧范围，unexpected 和 active 均为零。已看截图。日志和截图分别为 .local-data/apple/longIcon576.log、longIcon576Shots/、longPad576.log、longPad576Shots/。longCompact576.log、longFixed576.log 和 smallFail576/ 为复现与诊断材料。尚未打包安装。

### 576 后开发版 · 宽屏最近搜索

多条记录普通字号按容器宽度自适应，每列最小目标 420 点，列间距 12 点，内容最多 1200 点。单条或辅助字号保留单列。iPad Air M2 模拟器 testRecentSearchLayout 记录三条，横屏两列，竖屏单列删除 lake，转回横屏后两条同排，重搜恢复仅短剧。iPhone 13 mini 模拟器 testSearchTabs 普通字号键盘展开时两条记录和删除按钮都在屏内。已检查截图，测试服务 unexpected 和 active 均为零。日志和截图见 .local-data/apple/grid577b.log、grid577bShots/、gridPhone577.log 和 gridPhone577Shots/。模拟器已关机。未实测 iPad 分屏，未打包。

### iOS 0.103.76 (577) · 最近搜索布局交付

.local-data/delivery 的源码及两份 IPA 通过校验，symbol577.log 已核对符号、四台 511 归档升级条件。preflight577.log 只读确认 iPad19,1 仍为 511，签名身份和钥匙串组匹配，另三台离线。未安装或续签。NAS 卷 2 的 wwp-working/native-app-archives/20261222-apple-577 逐项复核 86 个文件，摘要 .local-data/apple/nas577.sha256。保留 577、576 冻结工作目录，575 核验后释放 51,491,709 字节，索引 .local-data/apple/restore575.json。

iPhone 13 mini 模拟器最大辅助字号首次打开搜索立即点击后输入失败，见 largeFinal577.log。冻结后仅调整测试，改为等待自动键盘再输入。largeFocus577.log 记录空搜索自动聚焦、有历史后键盘收起和重搜恢复仅短剧均通过，unexpected 和 active 均为零。首次立即点击失焦原因未确认。

### 577 搜索聚焦复查

largeFinal577.log 中 tab-search 和 onlineQuery 两次点击落点均为 (-1, -1)。.local-data/apple/focusFail577/ 的失败录屏显示仍在首页，系统保存密码提示晚到并覆盖首页。测试助手现同时检查 sheet 和 alert，testRecentSearchLayout 登录后额外等待 4 秒内的系统提示，点击前检查搜索标签可点，输入前检查已选中。只修改测试，577 应用代码未变。

iPhone 13 mini 模拟器最大辅助字号下，TEST_RUNNER_WWP_SEARCH_TAP=1 进入搜索立即点输入框，默认路径等待键盘自动弹出。两次均处理了系统提示，输入、恢复搜索范围、退出通过，unexpected 和 active 均为零。日志 .local-data/apple/immediate577.log 和 autoFocus577.log。失败录屏作为本地诊断材料保留。

### 577 后开发版 · 首页进度同步布局

ProgressControls 按可用宽度依次尝试单行、说明与按钮分行、纵向排列。iOS 按钮最小高度 44 点。iPhone 13 mini 模拟器最大辅助字号下说明两行，站点续播与开启同步分别占一行。iPad Air M2 横屏保持单行。testRecentSearchLayout 验证开启提示及取消、搜索范围重放，两轮 unexpected、active 均为 0。未测试实际同步。记录在 .local-data/apple/syncLarge578.log、syncLarge578Shots/、syncAir578.log、syncAir578Shots/。macOS WWPMac Release 编译通过，见 syncMac578.log，未启动或安装。模拟器已关机，未生成新版 IPA。

### 577 后开发版 · 同步开关回归

新增 testProgressControlsCycle。使用本机 member-progress 处理程序和临时存储，首次测试只有会话登录，重启后无法恢复。该用例改用一小时测试登录。iPhone 13 mini 最大辅助字号和 iPad Air M2 横屏均验证开启同步取得 6 秒、立即同步取得 15 秒、关闭重启仍显示 15 秒且按钮为开启同步。各一次登录、两次登录检查、两次进度 GET，无进度 POST，无额外请求和活动会话。只验证读取和本地保留，未测试生产账号。日志 .local-data/apple/syncCycle578.log、cycleLarge578.log、cyclePad578.log，截图 cycleLarge578Shots/ 和 cyclePad578Shots/。模拟器已关机，未打包。

### 577 后开发版 · 关闭同步后的本机删除

扩展 testProgressControlsCycle。关闭同步时清除本机进度，重启后本机为空，再次开启同步恢复站点保留的 15 秒。开启同步时清除并刷新后站点记录数为零，界面无卡片。两种确认提示分别核对。iPad Air M2 横屏、iPhone 13 mini 最大辅助字号均通过，进度接口各 GET 四次、POST 一次、GET 一次。测试只在前两次读取前写入样例，后续使用本地进度接口的真实存储结果。无生产账号变动。

日志 .local-data/apple/removePad578.log、removeLarge578b.log。小屏首次点击落在底部标签栏，见 removeLarge578.log 和 removeLarge578Shots/，已增加滚动与可点击范围检查。模拟器已关机。本轮只改测试。

### 577 后开发版 · 继续观看与频道栏

iOS 继续观看标题和全部入口按宽度换行，辅助字号下进度卡片将片名、集名与时间分行，播放和清除按钮移到底部两端。频道栏在辅助字号下单独一行，排序菜单在下方。iPhone 13 mini 最大辅助字号及 iPad Air M2 横屏 testProgressControlsCycle 验证进度、按钮位置和两种删除模式。频道栏改动后仅重跑小屏，校验推荐按钮位于排序上方并复核截图。macOS Release 在频道栏调整前编译通过，未实测运行。

记录见 .local-data/apple/cardLarge578.log、cardPad578.log、cardMac578.log、browseLarge578.log。对比截图 cardLarge578Shots/ 和 browseLarge578Shots/。模拟器已关机，未打包或安装。

### iOS 0.103.77 (578) · 首页进度与频道栏交付

最终频道栏改动后 iPad Air M2 模拟器横屏 testProgressControlsCycle 通过，普通字号频道和排序同排，截图已核对。五次进度 GET、一次 POST，最终站点记录为零，无意外请求及残留会话。WWPMac Release 编译通过，未实测运行。日志 .local-data/apple/browsePad578.log、browseMac578.log，截图 browsePad578Shots/。

.local-data/delivery 两份 IPA 和源码校验通过。symbol578.log 记录符号和四台设备 511 归档升级条件，preflight578.log 实机只读确认 iPad19,1 为 511，签名身份和钥匙串组匹配。其他三台离线。签名至 12 月 24 日晚，未安装或续签。NAS 卷 2 的 wwp-working/native-app-archives/20261222-apple-578 已核验 86 个文件，摘要 .local-data/apple/nas578.sha256。保留 578、577 工作目录，576 工作目录核验后释放 51,743,096 字节，索引 .local-data/apple/restore576.json。

### 578 后首页卡片播放验证

新增 testHomeCardPlayback，iPhone 13 mini 最大辅助字号和 iPad Air M2 横屏模拟器使用本地 HTTP 样片，两者均在 00:06 暂停关闭，首页继续播放后读到 00:07 并继续前进。00:09 暂停收起后，卡片清除按钮禁用，点返回播放仍暂停在 00:09。每轮共两次播放请求，确认有媒体区间请求，unexpected 和 active 均为零。日志 .local-data/apple/quickLarge579b.log、quickPad579.log。首次测试误读普通计时器，辅助字号改读 transportTimes，诊断见 quickLarge579.log 和 quickLarge579Shots/。模拟器已关机。只改测试，未打包或安装。

### 578 后开发版 · 最近播放与观看历史

iOS ResumeList 在辅助字号下把播放和清除按钮放在进度下方，时间放不下时分行显示已看、总长。testHomeCardPlayback 使用本地样片，iPhone 13 mini 最大辅助字号和 iPad Air M2 横屏验证最近播放时间、详情和操作区域无重叠、取消清除后首页可续播，iPad 另验我的观看历史与最近播放进度相同。每轮两次播放请求，unexpected 和 active 均为 0。已核对截图。见 .local-data/apple/histLarge579.log、histPad579.log、histLarge579Shots/、histPad579Shots/。模拟器已关机，未打包安装。

### 2026-12-22 iOS 579 · 收起播放时的观看历史

当前条目按播放状态显示正在播放、已暂停或播放中断。iPhone 13 mini、iPhone 18 Pro 模拟器 testDockResume 通过，检查播放、暂停、恢复、停止后移除标记及续播，两轮 unexpected 和 active 均为 0。见 .local-data/apple/active579b.log、active579bShots/、active579c.log。首次模拟器登录提示上次登录失效，复测未复现，保留 active579.log 和 active579Shots/。

.local-data/delivery 的两份 IPA 及源码校验通过，symbol579.log 记录四台 511 归档兼容性和符号校验。preflight579.log 只读回查 iPad19,1 为 511，另三台离线。未安装或续签。保留 579、578 工作目录，NAS 卷 2 的 wwp-working/native-app-archives/20261222-apple-579 核对 86 个文件，摘要 .local-data/apple/nas579.sha256。577 复核归档后释放 51,916,927 字节，索引 .local-data/apple/restore577.json。

### 579 后开发版 · 登录过期后重新输入

iOS 旧会话失效提示在编辑登录信息后消失。testExpiredEmailRelogin 用本地邮箱登录和 10 秒会话重启验证。修复前输入邮箱后提示未消失，录屏显示键盘挡住登录按钮，见 .local-data/apple/expiry580.log、expiry580Shots/。修复后 iPhone 18 Pro、iPhone 13 mini 模拟器验证提示消失、按钮可点且软键盘出现时没有覆盖、重登影库并退出。expiry580b.log、expirySmall580.log 各两次登录和确认，unexpected、active 均为零。未打包或安装。

### 2026-12-22 iOS 580 · 辅助字号登录

含上节过期提示修复。邮箱登录在辅助字号下使用顶部登录和取消操作。iPhone 13 mini 最大辅助字号模拟器 testLargeEmailLogin 原按钮 isHittable 失败，修复后键盘位置、点击、影库及退出通过。iPhone 18 Pro 普通字号 testExpiredEmailRelogin 回归通过。见 .local-data/apple/largeLogin580.log、largeLogin580Shots/、largeLogin580b.log、largeLogin580bShots/、expiry580c.log。

.local-data/delivery 源码和两份 IPA 摘要通过，symbol580.log 记录四台 511 归档升级及符号验证，preflight580.log 只读核实 iPad19,1 为 511，另三台离线。未安装或续签。保留 580、579 工作目录。NAS 卷 2 的 wwp-working/native-app-archives/20261222-apple-580 核验 86 个文件，摘要 .local-data/apple/nas580.sha256。578 复核后释放 52,072,329 字节，索引 .local-data/apple/restore578.json。

### 580 后开发版 · 观看历史中的自动连播

iOS 观看历史在有权限的收起播放器切集、列表暂时没有记录时隐藏“暂无观看进度”，保留底部播放器。iPhone 18 Pro 模拟器 testDockHistoryAuto 在第一集打开历史，第二集取址延迟 4 秒，核对第一集没有残留播放标记、无空列表提示、底栏有设备速度，第二集记录自动出现，正在播放标签返回第二集。见 .local-data/apple/switch581.log、switch581Shots/ 和加入等待阶段断言后的 switch581b.log。两集均发起请求并读取，unexpected、active 为 0。使用本地样片，未打包或覆盖实机。

### 580 后开发版 · 切集等待时返回播放

收起播放且可见历史为空时，观看历史提供片名和返回播放按钮。点击时校验请求、当前集及权限，展开当前播放器。iPhone 18 Pro 竖屏、iPad Air M2 横屏模拟器 testDockHistoryAuto 用本地样片验证第二集取址期间点返回、再次收起，第二集进度出现后入口消失，正在播放标签仍可展开。两轮各集仅一次取址，均读取两集媒体，unexpected 和 active 为 0。核对 .local-data/apple/back581.log、backPad581.log 和对应 back581Shots/、backPad581Shots/ 截图。iPad 模拟器已关机，未打包安装。

### iOS 581 · 连播等待期间停止

包含前两节切集和返回播放改动。iPhone 18 Pro 模拟器 testDockHistoryCancel 在历史页停止收起播放器。第二集取址延迟 5 秒，停止 6 秒后核对无播放器、无返回入口、无误存进度、正在播放标签为空。测试服务端只读到第一集，第二集一次取址已取消，无遗留登录。日志 .local-data/apple/cancelHistory581.log。

.local-data/delivery 源码和两份 IPA 摘要通过，symbol581.log 记录四台 511 归档升级及符号验证，preflight581.log 只读核实 iPad19,1 为 511，另三台离线。未安装或续签。保留 581、580 工作目录。NAS 卷 2 的 wwp-working/native-app-archives/20261222-apple-581 核验 86 个文件，摘要 .local-data/apple/nas581.sha256。579 复核后释放 52,256,937 字节，索引 .local-data/apple/restore579.json。

### iOS 582 · 测试版签名时间

macOS 签名与重签脚本在复制出的应用 Info.plist 写入 WWPSigningExpiry（Unix 秒）。从 582 起交付校验要求与描述文件和签名证书的较早到期时间相同。旧包可缺此字段。我的和播放帮助页脚按设备本地时间显示。iPhone 18 Pro 模拟器 testSigningExpiry 使用模拟时间验证登录前后，见 .local-data/apple/signing582.log 和 signing582Shots/。tests582.log 记录 29 项交付测试。renewal581.log 未找到更晚描述文件，rehearsal582.log 两包四机重签演练通过，有效期仍至北京时间 12 月 24 日晚。

.local-data/delivery 源码和两份 IPA 摘要通过，symbol582.log 记录四台 511 归档升级及符号验证，preflight582.log 只读核实 iPad19,1 为 511，另三台离线。未安装。保留 582、581 工作目录。NAS 卷 2 的 wwp-working/native-app-archives/20261222-apple-582 核验 86 个文件，摘要 .local-data/apple/nas582.sha256。580 复核后释放 52,259,110 字节，索引 .local-data/apple/restore580.json。

### 582 后开发版 · 观看历史中的中断恢复

iOS 收起播放器中断时，观看历史当前条目显示剩余等待秒数，随后显示播放条的重试位置及暂停策略。iPhone 18 Pro 模拟器 testDockPendingPauseRetry 用本地样片断流并模拟 429，核对倒计时、重试提示和暂停状态。自动与手动恢复位置均为 12.318826499 秒，重试后 3 秒仍暂停在 00:12，用户点播放后全屏为 00:14 并继续递增。unexpected 为 0。见 .local-data/apple/retry583.log 和 retry583Shots/。尚未打包和安装。

### 582 后开发版 · 从观看历史重试

当前条目允许重试时以重试按钮替代禁用的清除操作。点击重新校验服务、权限、请求、集数、恢复状态，复用播放条的恢复流程。iPhone 18 Pro 模拟器 testHistoryPendingPauseRetry 使用本地断流和 429 验证等待时无重试，恢复按钮与详情点击区域无重叠，点击后重试按钮消失，保持暂停至手动继续。自动和手动位置同为 12.317886917 秒，unexpected 为 0。记录 .local-data/apple/row583.log、row583Shots/。未打包安装。

### 582 后开发版 · iPad 历史重试与副本归档

iPad Air M2 横屏模拟器 testHistoryPlayingRetry 使用本地断流与 429 验证未暂停时从历史点击重试，自动及手动请求位置均为 12.338179 秒，首次读取 00:13，历史显示正在播放，切回全屏 00:16，期间实际经过 2.76 秒。初次测试将导航时间计入起播偏差导致失败，现按首次读数检查 0–5 秒偏差并核对后续播放与单调时钟。保留 .local-data/apple/rowPad583.log、rowPad583b.log、rowPad583bShots/。未打包或安装。

2026-12-22 在 macOS 使用 tools/archive-ios-signing-copies.py 归档 572–580 的 27 份签名目录重复件至 NAS 卷 2 的 wwp-working/native-app-archives/20261222-signing-copies-572-580。使用 tools/restore-native-packages.py 和 docs/ios-signing-copies-20261222-572-580.sha256 全量恢复到临时目录，与本地签名副本和交付件逐字节核对后释放签名副本 166,022,583 字节。恢复命令参见前文历史签名副本恢复，替换索引、挂载路径和文件名。保留各 SHA256SUMS、.local-data/delivery、511 实机基线及 581 和 582 工作目录。

### iOS 583 · 观看历史重试与 511 覆盖回归

包含前述历史断流重试。iPhone 18 Pro 模拟器从已验摘要的 NAS 归档恢复 511，使用 test-upgrade-resume.py --build-current 构建 583，--parent-lock --parent-cooldown --restore-unavailable 通过。PIN 等待时间从 29 秒降至 7 秒，原 PIN 可解锁，只登录一次，unexpected 和 active 为零。见 .local-data/apple/parent511to583.log。测试工具通知本地服务 pin-verified 使用同步请求触发主线程警告。两份模拟器包已验签并归档 NAS 卷 2 的 wwp-working/native-app-archives/20261222-upgrade-511-583，逐项比对 33 文件后释放 157,108,283 字节，索引 restoreSim511to583.json。

.local-data/delivery 源码和两份 IPA 摘要通过，symbol583.log 记录四台 511 归档升级及符号验证，preflight583.log 只读核实 iPad19,1 为 511，另三台离线。未安装或续签。保留 583、582 工作目录。NAS 卷 2 的 wwp-working/native-app-archives/20261222-apple-583 核验 86 个文件，摘要 .local-data/apple/nas583.sha256。581 复核后释放 52,351,386 字节，索引 .local-data/apple/restore581.json。

### 583 普通会员覆盖与后退续播

iPhone 18 Pro 模拟器两次从 NAS 卷 2 的 20261222-upgrade-511-583 归档按 restoreSim511to583.json 核验摘要、应用签名后恢复 511 和 clean583。使用 test-upgrade-resume.py --restore-unavailable --background-before-upgrade --background-seconds 2 --touch-swipe-after-upgrade。首次验证背景保存及模拟 503 后恢复，见 .local-data/apple/public511to583.log。

在 583 冻结后增强触屏升级测试，增加退出登录前重启并实际播放。见 .local-data/apple/replay511to583.log。覆盖前后保存值 9.691529041 秒一致。恢复 20 分钟滑动上限，修改为 10 分钟。重启后 1217 秒续播至 1220 秒，后退至 620 秒并核对解码帧。再次重启仍显示 10:20，续播读数 622→624 秒。退出登录后重启停在登录页。一次登录、五次校验、四次播放，unexpected 和 active 均为零。临时恢复目录已释放。未更改实机或 583 包。

### 583 后开发版 · 播放帮助横滑示例

无当前片长时以两小时电影为例，按播放器同一曲线计算半屏和 85% 横滑时间。播放中继续使用当前片长。辅助字号下从弹窗内读取动态字号，改用菜单，限制图标宽度避免与标题重叠。iPhone 18 Pro 模拟器 testLargeSwipeHelp 最大辅助字号三档半屏分别 3:37、6:28 和 11:01，未登录且无播放请求。最初从工具栏读字号仍显示小分段控件，见 .local-data/apple/example584.log、example584Shots/。修正后的日志和截图为 example584b.log、example584bShots/。testLandscapeLongSwipe 横竖屏半屏均为 661 秒，横屏 80% 实测 1894 秒，画面两侧双击、逆向滑动和撤销通过，见 gesture584.log。模拟器亮度和音量指示不代表实机效果。未打包安装。

### 583 后开发版 · 合并短剧横滑说明

播放帮助标明横滑按整段视频计算且可跨集，iPad 手动旋转后的时间面板也提示输入整段时间。手势算法未变。iPhone 18 Pro 模拟器 testChapterSwipe 使用 24 秒合并样片（第 96、97 集分界 11.5 秒）。原回归沿用 521 之前的片头预期，见 .local-data/apple/chapter584.log。按 60% 上限修正后验证 76% 位置后退 14.4 秒落在 00:03，撤销返回第 97 集 00:06，保持暂停。帮助页分别显示半屏 12 秒、85% 约 14 秒。11 秒与 12 秒分属两集，跳转和重开续播均到第 97 集。见 chapter584b.log，unexpected 和 active 为 0。手动旋转的 iPad 面板未实测，未打包或安装。

### iOS 584 · 手动旋转时间面板

时间示例按片长选择。iPad 手动旋转数字面板预留跨集提示空间并收紧间距。iPad Air M2 模拟器 testRotatedChapterTime 以 24 秒本地合并短剧验证输入提示、10 秒示例、按键位置、11 秒第 96 集、12 秒第 97 集、提交后保持暂停和一次取址。保留 .local-data/apple/rotate584.log、rotate584b.log 和同名 Shots 目录，复测截图确认末行完整。

.local-data/delivery 源码和两份 IPA 摘要通过，symbol584.log 记录四台 511 归档升级及符号验证，preflight584.log 只读核实 iPad19,1 为 511，另三台离线。未安装或续签。保留 584、583 工作目录。NAS 卷 2 的 wwp-working/native-app-archives/20261222-apple-584 核验 86 个文件，摘要 .local-data/apple/nas584.sha256。582 复核后释放 52,412,959 字节，索引 .local-data/apple/restore582.json。

### 584 后开发版 · 时间输入纠错

iPhone 和手动旋转的 iPad 共用时间输入提示。未完成的冒号输入提示继续填写，格式无效时不显示旧预览，超出片长时显示严格小于实际片长的最大整秒。iPad Air M2 模拟器 testRotatedChapterTime 验证 1:、1:65、99 秒不可提交，24 秒片源提示 00:23，取消保留暂停及原位置，再次打开输入 12 秒跳至第 97 集。首次运行日志 .local-data/apple/invalid585.log，随后将日志中的 00:23 改为固定断言。iPhone 18 Pro 模拟器 testLongSwipe 检查 1:00:24 片源限至 1:00:23，纠错为 130 秒并查看帮助后仍保留输入，跳至 02:10 附近继续播放，见 long585.log。两轮使用本地样片，unexpected、active 均为零。未打包或安装。

### 584 后开发版 · 填入最晚可跳时间

超出片长时点“填入”更新输入和预览，仍需点“跳转”才会定位。iPad Air M2 手动旋转模拟器 testRotatedChapterTime 验证 99 秒越界，填入 00:23 后预览第 97 集 00:11，取消保持暂停和原位置。iPhone 18 Pro 模拟器 testLongSwipe 验证填入 1:00:23，清空改为 130 秒，帮助页返回后确认跳到 02:10 附近并继续播放。使用本地样片，见 .local-data/apple/fill585.log、fillLong585.log，两轮 unexpected 和 active 均为 0。尚未打包或安装。

### iOS 585 · 指定时间跳转撤销

包含前两节输入纠错和填入操作。iOS 记录打开时间面板时的位置，跳转至少一秒后可在五秒内撤销。iPad Air M2 模拟器 testRotatedChapterTime 手动输入 12 秒和填入 23 秒均跨集，撤销返回第 96 集原处，保持暂停。iPhone 18 Pro 模拟器 testLongSwipe 从 36:15 跳到 02:10，撤销后 36:16→36:18，二次跳转后撤销自动消失。见 .local-data/apple/undo585.log、undo585Shots/、undoLong585.log，均为本地样片。macOS arm64 仅 swiftc 类型检查通过，见 macTime585.log。

.local-data/delivery 源码和两份 IPA 摘要通过，symbol585.log 记录四台 511 归档升级及符号验证，preflight585.log 只读核实 iPad19,1 为 511，另三台离线。未安装或续签。保留 585、584 工作目录。NAS 卷 2 的 wwp-working/native-app-archives/20261222-apple-585 核验 86 个文件，摘要 .local-data/apple/nas585.sha256。583 复核后释放 52,478,213 字节，索引 .local-data/apple/restore583.json。

### 585 后续 · 播放撤销时限

以操作创建时的单调时钟计算五秒期限，显示与点击均校验期限和当前播放项。iPhone 18 Pro 模拟器 testSwipeUndoEpisodeSwitch 通过，96 集撤销后再次横滑，切至 98 集清除撤销并可恢复模拟音量。测试竖滑从 30% 到 98%，避开顶部控件并覆盖静音所需距离。保留 .local-data/apple/switch586c.log，前两次手势诊断 switch586.log、switch586Shots/、switch586b.log 可归档。未打包或安装。

### 暂停横滑与画面锁定回归

iPhone 18 Pro 模拟器 testPausedSwipeBounds 新增重置测试历史、点击撤销回片头、再次横滑后锁定与解锁、滑至片尾再撤销。1:00:24 和 00:24 两种本地样片分别在 36:00 和 00:14 锁定，往返 0.795 和 0.814 秒，旧撤销消失且位置不变，片尾撤销恢复上述时间并保持暂停。XCUI 的 isHittable 在暂停时返回 false，按按钮中心点击并核对实际时间和播放状态通过，未验证 VoiceOver。保留 .local-data/apple/lockBounds586f.log、lockBoundsShort586.log，早期诊断 lockBounds586 至 586e 日志和导出录像可归档。仅更新测试，未打包或安装。

### 亮度和音量撤销时限

亮度和非静音音量调整在手势结束时记录单调时钟的五秒期限。定时清除和点击均核对本次期限，恢复声音仍可长期使用。iPhone 18 Pro 模拟器 testRestoreBrightness 验证二次滑动三秒后仍显示，随后消失，另覆盖旋转和锁定。testUndoVolume 验证延迟反馈、静音恢复、重新进入影片和自动消失。单独执行时各请求一、两次，unexpected 和 active 均为零。见 .local-data/apple/RestoreBrightness586.log、UndoVolume586.log。合并运行的 levels586.log 仅两项 XCTest 通过，服务端按单用例计数失败，可归档。模拟器未验证实机系统音量，未打包安装。共享构建目录约 2.2 GiB，仍在复用。

### iOS 586 · 播放器撤销期限

2026-12-22，包含进度、亮度、音量的五秒期限修订。源包、两份 IPA 和符号核验通过。四台 511 归档兼容，iPad19,1 在线只读核实为 511，另三台离线。未安装，签名未延期。见 .local-data/apple/symbol586.log、preflight586.log。保留 .local-data/delivery 交付件及 586 和 585 工作目录。NAS 卷 2 的 wwp-working/native-app-archives/20261222-apple-586 回读 86 个文件一致，摘要 .local-data/apple/nas586.sha256。复核 584 归档后释放本地临时工作目录 52,593,932 字节，恢复索引 .local-data/apple/restore584.json。

### 586 后续 · 测试签名提醒

“我的”和播放帮助在签名有效期剩余 72 小时内提示提前覆盖安装续签版，每分钟刷新，无弹窗。无到期数据时不显示。iPhone 18 Pro 模拟器 testSigningExpiry 分别以 71、73、-1 小时测试，登录前后检查日期与提醒，通过并人工核对“我的”截图。见 .local-data/apple/expiry587{,hours73,hours-1}.log 和对应 Shots 目录。过期仅模拟 UI，实机到期可能无法启动。586 的 renewal586.log 未找到更晚的本地签名，未续签、打包或安装。

### 586 本地自动签名核查

2026-12-22，macOS 上使用两个已验证 IPA 内相同的团队标识，按 WWP Release、generic/platform=iOS 和 CODE_SIGN_STYLE=Automatic 构建当前源码。未启用开发者网站更新或设备注册。Xcode 选中 12 月 24 日 21:44:01 到期的单设备描述文件，无法独自覆盖另外三台。通用目标构建成功不能作为四台均可升级的依据。临时 DerivedData 已随检查释放。

保留 .local-data/apple/coverage586.log 和 rehearse586.log。renew-ios.py 对 586 使用 --min-hours 48 --upgrade-from 0.103.10 511 --check-archives --rehearse，两个包合计覆盖四台。演练不延期、不交付、不安装。后续仍须分设备核验实际有效期。

### 586 后续 · 等待重试时显示续播位置

iOS 和 macOS 的播放失败页在倒计时期间显示非零续播位置，必须从头播放时隐藏。iPhone 18 Pro 模拟器本地样片 testChapterRateLimit（429 秒数）和 testChapterServiceDelay（503 日期）均验证第 97 集 00:05，位置与倒计时不重叠，返回详情再进仍一致，倒计时结束后位置提示消失并由重试按钮接替，重试后恢复原集进度。改动前 testChapterRepeatedDisconnect 验证两次取址断连后手动重试。见 .local-data/apple/cool587.log、delay587.log、chapter587.log，均无异常请求及残留会话。macOS 仅类型检查通过，见 macCooldown587.log。未打包安装。

### 586 后续 · 收起播放器时显示重试位置

iOS 迷你播放条、正在播放标签辅助功能值和观看历史共用等待重试位置，取自播放器实际重试目标。空间有限时迷你条优先显示倒计时。iPhone 18 Pro 横屏模拟器 testHistoryPlayingRetry 通过，三处状态核对 00:12，自动和手动请求均从 12.32851975 秒恢复，历史更新至 00:15、展开后 00:17 并继续推进。退出账号改为从列表内滑动。日志 .local-data/apple/history587c.log，前两次横屏退出测试诊断 history587、history587b 日志及 Shots 目录可归档。未打包安装。

### iOS 587 · 签名提醒和重试位置

2026-12-22，.local-data/delivery 源码与两份 IPA、符号及四台 511 归档升级身份通过，见 .local-data/apple/symbol587.log。preflight587.log 仅核实在线 iPad19,1 为 511，未安装、未延期。NAS 卷 2 的 wwp-working/native-app-archives/20261222-apple-587 回读 86 文件一致，见 nas587.sha256。保留 587 和 586 工作目录，585 复核后释放 52,680,438 字节，索引 restore585.json。

早期 upgrade485-login 至 upgrade488-login 模拟器测试产物改存 NAS 卷 2 的 wwp-working/native-app-archives/20261222-login-485-488/simulator.tar.gz。96 文件逐项 SHA256 回读一致，释放 402,845,989 字节。恢复时按 .local-data/apple/restore-login485-488.json 或 NAS 同目录 manifest.json 核对压缩包摘要，解至空目录后按 files 核验，再按需还原至 .local-data/apple 对应子目录。保留交付件、日志和实机回退基线。

### 511 → 587 覆盖升级验证

iPhone 18 Pro 模拟器从 NAS 恢复 511，按交付源码摘要独立构建 Debug 587，校验两份模拟器签名。test-upgrade-resume.py 两轮均注入登录恢复 503，使用本地样片与测试账号，每轮仅一次登录签发，退出无残留。--parent-lock --parent-cooldown 验证 PIN 等待期从 29 秒延续到升级后 6 秒，普通影库无专区卡片，解锁后能续播。--background-before-upgrade --background-seconds 2 --touch-swipe-after-upgrade 验证偏好记录 7.742 秒与原子文件 9.768 秒不一致时采用 00:09，横滑后立即重启实播 20:16→20:20，后退再重启实播 10:20→10:24。

保留 .local-data/apple/upgradeBuild587.log、parent511to587.log、play511to587.log 和 restoreSim511to587.json。两份模拟器应用存于 NAS 卷 2 的 wwp-working/native-app-archives/20261222-upgrade-511-587/sim.tar.gz，18 文件逐项回读通过，恢复时按索引核对 SHA256 并使用 valid 所列路径。已释放本轮临时源码、模拟器产品与独立 DerivedData。未操作实机。

### 587 后续 · 专区倒计时隐私回归

iPhone 18 Pro 模拟器 testChapterPrivateCooldown 使用本地合并短剧样片，邮箱登录，进入第 97 集后续播收到 429，在倒计时剩 8 秒时回到后台。前台重新要求 PIN，取消后普通片库和锁定页均未暴露第 97 集标签或辅助功能值、续播提示、重试按钮及专区卡片，正在播放为空。重新输入 PIN 后通过卡片恢复原集，时间落在保存值至其后 3 秒内。测试服务核对请求序列，unexpected 和 active 均为零。见 .local-data/apple/privacy588.log。仅补充测试，未打包安装。

### 587 后续 · 专区排查码隐私

iOS 仅在普通影库且 account.permits(work) 时为复制用的失败记录附加进度、分集时间、跳转起点和播放器时钟。保留会话和尝试编号、网络故障阶段与错误编号等。未改服务端诊断和续播记录。iPhone 18 Pro 模拟器 testChapterRepeatedDisconnect 验证专区第 97 集 00:05 重试提示仍显示，重试前后两条复制记录均仅含尝试编号、类型、原因、阶段与网络错误码。testResumeReconnect 验证普通影片保留进度和等待时长。见 .local-data/apple/redact588b.log、publicRef588.log。初次编译访问级别错误已修正，redact588.log 可归档。未单独模拟专区跳转超时，未打包安装。

### 587 后续 · 专区跳转连续超时回归

iPhone 18 Pro 模拟器用本地长片和 PIN 保护的测试账号运行 testPrivateSwipeRange。横滑目标 36:04，两次媒体范围请求超时，第三次取址恢复，1.5 倍速下 36:08→36:16。复制内容核对两条错误，保留 seekTimeout、缓冲状态、操作方式、播放器状态与等待时长，未附带目标、起点或时钟。确认截图、分享、收起入口不存在，关闭后无上次排查码。普通影片 testSwipeReplacementRange 对照验证三项位置、截图时间及上次排查码。两组均 grants=3、pendingMedia=0、unexpected=0。日志 .local-data/apple/seek588b.log 和 seekPublic588.log。首轮沿用普通截图步骤导致失败的 seek588.log 可归档。本轮仅改测试，未安装实机。

### iOS 588 · 专区排查码隐藏观看位置

2026-12-22，.local-data/delivery 源码与两份 IPA、符号和四台 511 归档兼容性核对通过，见 .local-data/apple/symbol588.log。preflight588.log 只读确认在线 iPad19,1 为 511。未安装或延期。保留 588、587 工作目录和原交付件。NAS 卷 2 的 wwp-working/native-app-archives/20261222-apple-588 回读 86 个文件一致，摘要 nas588.sha256。586 临时工作目录复核后释放 52,710,820 字节，恢复索引 restore586.json。

旧测试输出 switch586Shots、lockBounds586Shots、lockBounds586bShots、history587Shots、history587bShots 已归档至同一 NAS 卷的 wwp-working/native-app-archives/20261222-diagnostics-586-587/simulator.tar.gz。233 文件回读 SHA256 一致，释放 59,514,996 字节。按 .local-data/apple/restore-diagnostics586-587.json 或归档旁 manifest.json 验证，解到空目录逐文件核验后可按需恢复至 .local-data/apple。原日志留在本机。

### 588 后续 · iPad 详情页主创信息

iPad 宽屏常规字号将地区、导演和主演放在海报下方，右栏保留版本、播放、评分及简介。辅助字号或单栏保留原有宽文本布局。iPad Air M2 模拟器 testMovieVersions 通过，海报下方导演位置与版本、播放控件互不重叠，三个版本实际读取成功。testLargeDock（TEST_RUNNER_WWP_LARGE_SERIES=1）最大辅助字号长标题两行，选集和播放操作可见，完整音轨信息需滚动。已检查截图，保留 .local-data/apple/detail589.log、detail589Shots/、large589.log、large589Shots/。macOS 仅类型检查通过，见 macDetail589.log。未打包安装。

### 588 后续 · 主创姓名换行

详情页导演及主演按顿号分隔，八字符以内姓名用 Unicode 连接符保持完整，长名自然折行，辅助功能保留原文。iPad Air M2 模拟器 testMovieVersions 横屏截图确认八名演员各四人一行，横竖屏切换验证名单、1080p 和播放入口，三版读取成功，unexpected 和 active 均为零。日志和截图在 .local-data/apple/names589.log、names589Shots/，macNames589.log 为 macOS 类型检查。通过后将竖屏测试按 840 点阈值区分单双栏，未实测更宽的竖屏 iPad。未打包或安装。

### 588 后续 · 13 英寸 iPad Pro 双栏旋转

iOS 27 临时 iPad Pro M5 模拟器 testMovieVersions 从 1376 点横屏切至 1032 点竖屏，海报主创与播放区保持双栏，选择非默认 2160p 后旋转保留 HDR10 和版本，转回横屏后切回 1080p 并实测三版本播放、重开和历史续播。首次 XCUI 默认点击未进入详情，原因未定，改按卡片相对中心点击后通过。保留 .local-data/apple/pro589b.log、pro589bShots/，初次 pro589.log、pro589Shots/ 可归档。仅测试变更。已核对名称和标识并删除本轮临时模拟器，未操作实机。

### 588 后续 · 首页卡片点击覆盖

pro589.log 记录 XCUI 自动选点为 (-1,-1)。卡片已有矩形 contentShape，未更改应用。新增 testCatalogCardHits，13 英寸 iPad Pro M5 模拟器横屏先测边缘再测默认点击，随后改为先测默认点击，在同一模拟器及 iPhone 18 Pro 竖屏通过。每轮默认点击、海报边缘、标题右侧留白和片名均进入正确详情，退出登录无会话残留。未复现首次失败，不能推断真机表现。testMovieVersions 改等卡片可点击再按默认位置，修改后该完整用例未重跑。日志 .local-data/apple/card589.log、card589b.log、cardPhone589.log。临时模拟器已删除。

### iOS 589 · iPad 详情布局与主创姓名

2026-12-22，iPad Air M2 模拟器 testMovieVersions 使用默认卡片点击重跑通过，横屏双栏、竖屏单栏，切换时保留 2160p HDR10，三版本实际读取且历史续播通过，unexpected 和 active 均为零。日志和竖屏截图 .local-data/apple/airFinal589.log、airFinal589Shots/。模拟器已关机。

.local-data/delivery 源码和两份 IPA、符号及四台 511 归档升级身份核验通过。见 .local-data/apple/symbol589.log、preflight589.log，在线 iPad19,1 只读确认为 511，未安装或延期。NAS 卷 2 的 wwp-working/native-app-archives/20261222-apple-589 回读 86 个文件一致，摘要 nas589.sha256。保留 589、588 工作目录及原交付件，587 临时构建复核后释放 52,760,676 字节，恢复索引 restore587.json。

### 589 后续 · 演员名单展开

iOS 详情页按顿号分隔演员名单，超过八人默认展示前八位，可查看全名单并收起，剧情简介保持全文。iPhone 18 Pro 模拟器验证十二人展开及收起，iPad Air M2 模拟器追加竖屏展开、转横屏保留展开、海报下方收起，按钮高度至少 44 点。已核对截图。日志 .local-data/apple/cast590b.log、castPad590.log 及对应 Shots 目录。首次测试样片未返回名单，cast590.log 和 cast590Shots/ 可归档。macOS 仍显示全部演员，仅类型检查通过，见 macCast590.log。未打包或安装。

### 589 后续 · 影库主创展示字段

对照 apps/api/src/notion-source.ts 和 person-credit-name-sync.ts，Apple 客户端按斜杠、顿号或竖线解析导演与主演展示行，保留姓名内的逗号。优先 work.display，其次 display，空行或仅含分隔符时回退到原始姓名数组。短外文名使用不换行空格，读屏文本保留原空格。iPhone 18 Pro 模拟器 testCastDisclosure 混合名单十二人展开与收起通过，截图核对 Evans, Jr. 完整换行。iPad Air M2 以 TEST_RUNNER_WWP_ARRAY_CREDITS=1 在外文名换行微调前验证空行回退、旋转与收起。均为本地模拟数据，未请求真实 Notion。保留 .local-data/apple/credit590b.log、credit590bShots/、array590.log、macCredit590.log（macOS 仅类型检查）。早期 credit590.log 和 credit590Shots/ 可归档。未打包安装。

### 589 后续 · 从详情搜索主创作品

iOS 详情菜单可按导演或主演发起独立搜索，沿用当前权限过滤，不接入公共搜索历史。宽屏入口放在片名下方，避免长名单将入口推到底栏后面。iPhone 18 Pro 和 iPad Air M2 模拟器 testCastDisclosure 通过，验证林川、Evans, Jr. 查询、普通账号过滤受限样片和返回后保留展开状态。iPad 另测旋转与姓名数组回退。仅使用本地测试数据，未打包安装。保留 .local-data/apple/search590c.log、searchPad590b.log、searchPad590bShots/、macSearch590b.log（macOS 类型检查）。此前 search590、search590b、searchPad590 日志与截图为可归档诊断记录。

### 2026-12-22 · iOS 0.103.89（590）

主创展示、展开和按姓名搜索已打包。核对 .local-data/delivery 源码、两份 IPA、符号与四台 511 归档升级身份，记录见 .local-data/apple/symbol590.log。preflight590.log 在线只读核对 iPad19,1 为 511，未覆盖安装，沿用原签名期限。NAS 卷 2 的 wwp-working/native-app-archives/20261222-apple-590 回读 86 个文件一致，摘要 nas590.sha256。保留 590、589 工作目录与交付件，588 临时构建复核后释放 52,764,371 字节，恢复索引 restore588.json。

### 590 后续 · 主创搜索退出专区

iOS 专区的主创搜索页新增直接退出专区按钮。iPhone 18 Pro 模拟器本地样片 testPrivateSearchSwitcher 验证切后台锁定、按导演请求限定 extras、BL 结果过滤成人分组、直接退出后公共搜索无专区命中或记录、重新进入需要 PIN。testCastDisclosure 验证普通账号无退出专区按钮、清空主创查询并返回后公共搜索无新增记录。日志 .local-data/apple/private591.log 与 cast591.log，零意外请求。未打包，未实机验证，保留 590 交付件。

### 590 后续 · 主创搜索播放回归

testCastDisclosure 使用两部不同 publicId 与播放资源的本地样片。iPhone 18 Pro 和 iPad Air M2（竖屏展开后转横屏，姓名数组回退）模拟器从极夜之湖按导演找到日落之前，播放计时变化，最小化后返回搜索，确认小窗片名、搜索词，关闭小窗返回保留名单，随后按演员搜索并清空，公共搜索无新增记录。两次仅申请和读取 demo/next，未读取原片，退出后无活动登录会话。记录 .local-data/apple/play591.log、playPad591.log。仅修改测试，不涉及真实 Notion 或签名交付件。

### 2026-12-22 · 旧签名流程展开的 App 恢复索引

NAS 导出 192.168.1.16:/volume2/2 下的 wwp-working/native-app-archives/20261222-signing-payloads-449-471 保存 449–467、469–471 版两组设备的 Payload、baseline/Payload 和 verify/Payload。132 个 App，1,508 个文件，1,992,314,576 字节。保留本机 .local-data/apple/signing-payloads-449-471/ 下的 SHA256SUMS、roots、manifest.json、restored.json 和 check.py。原签名目录的校验单、证书文件与日志未纳入清理，实机 511、回退 589 和当前 590 不受影响。

在 macOS 重新核实挂载与空间后，将 ARCHIVE 指向上述目录，STAGE 指向新建空目录。先核对 payloads.tar.zst 的 SHA-256 为 678c0bf5279f0815792fb20164a634c8726d5eb191e4d5c19da8109986543879。归档内路径相对 .local-data，恢复和校验命令从仓库根目录执行。macOS 已全量恢复，比对路径、权限、大小和 SHA-256，并逐个通过 codesign --verify --strict。Windows 可用 zstd 和 tar 解包查看，签名验证需 macOS。

```sh
d="$PWD/.local-data/apple/signing-payloads-449-471"
(cd "$ARCHIVE" && shasum -a 256 -c "$d/SHA256SUMS") &&
zstd -qdc "$ARCHIVE/payloads.tar.zst" | tar -xpf - -C "$STAGE" &&
python3 "$d/check.py" "$STAGE" verify | cmp "$d/manifest.json" -
```

### 590 后续 · 搜索无结果时继续编辑

对照 apps/api/src/server.ts 和 film-search.ts，搜索会移除空格后整体匹配。Apple 客户端提示改为片名、导演或演员，iOS 和 macOS 有关键词但无结果时可用“修改关键词”保留输入并重新聚焦。限定范围时保留“搜索全部”。iPhone 18 Pro 模拟器 testCastDisclosure 从 linx 删除末字母后返回匹配结果，testMixedChannels 验证扩大搜索范围、历史和权限变化。均使用本地样片，日志 .local-data/apple/edit591.log、mixedEdit591.log。macOS 仅类型检查通过，见 macEdit591.log。未打包或实机验证。

### 2026-12-22 · iOS 0.103.90（591）

打包专区主创搜索直接退出、无匹配时修改关键词和搜索提示。已核对 .local-data/delivery 的源码、两个签名包和符号，与四台 511 归档签名身份兼容。见 .local-data/apple/symbol591.log。preflight591.log 在线只读确认 iPad19,1 为 511，其余三台离线。renewal591.log 检查 511 基线返回 2，未发现更晚本地配置，期限仍为 12 月 24 日 21:40 或 21:44，未安装、未续签。NAS 卷 2 的 wwp-working/native-app-archives/20261222-apple-591 回读 86 个文件一致，摘要 nas591.sha256。保留 591、590 工作目录和交付件，589 临时构建核对后释放 52,859,333 字节，恢复索引 restore589.json。

### 591 后续 · 详情页演职员数据来源

Apple 客户端导演与演员分别优先采用展示行、旧姓名数组，再依次读取 work.credits、metadata.credits 和已同步 OMDb 名单。结构化记录按 order 排序，同部门按 personId 去重，无 ID 时按姓名去重。缺少姓名时读 originalName。未增加外部请求。testCastDisclosure 使用 TEST_RUNNER_WWP_ARRAY_CREDITS=structured 在 iPhone 18 Pro 模拟器验证乱序、重复、异常项、按人名搜索与播放。随后增加旧姓名和 OMDb 数组容错，使用 omdb 在 iPad Air M2 模拟器验证错误字段、旋转、搜索、播放及返回。均为本地样片。日志 .local-data/apple/structured592.log、omdb592.log 和 macCredits592.log（macOS 仅类型检查）。未打包安装。

### 591 后续 · iOS 重连后再次发生媒体失败

同一次 run 内，自动换址后已有 30 次播放进度推进采样、播放器就绪且没有新跳转时，后续媒体失败与缓冲超时共用一次额外自动恢复机会。未放宽首次载入失败、取址拒绝或短时反复失败的处理。testLaterMediaFailure 在 iPhone 18 Pro 模拟器用本地视频阻断传输，首次缓冲超时后恢复，第二次卡顿时用 DEBUG 模拟器分支注入 PlaybackIssue.failed。日志 .local-data/apple/late592.log 显示同一会话第 2、3 次请求分别在 12.32 秒、61.77 秒自动重试，画面计时恢复至 01:05，合计三次取址，零意外请求。macLate592.log 为 macOS 类型检查。未实测公网故障，未打包安装。

### 591 后续 · 重连后短时再次失败

iPhone 18 Pro 模拟器 testBriefMediaFailure 本地样片第一次缓冲超时于 12.316767083 秒，自动恢复后于 29.5139159 秒模拟媒体失败，显示带位置的手动重试按钮。点击后进度到 00:32。同一会话三次取址，失败时间与两次重试起点分别精确一致，无意外请求。记录 .local-data/apple/brief592.log。新增校验也适用于 testLaterMediaFailure，后者尚未按新断言复测。本次仅测试改动。

### 2026-12-22 · iOS 0.103.91（592）

包括演职员来源回退与播放恢复。iPhone 18 Pro 模拟器 testLaterMediaFailure 按新增断言通过，同一会话两次故障位置与自动重试起点分别为 12.317837126、61.767839264 秒，第 3 次取址恢复，见 .local-data/apple/late592b.log。本地样片与模拟故障，尚未实测公网。

.local-data/delivery 的源码、两份 IPA 及符号核对通过，与四台 511 归档签名身份兼容。symbol592.log、preflight592.log、renewal592.log 记录仅 iPad19,1 在线为 511，本机无更晚配置，签名仍在 12 月 24 日 21:40 和 21:44 到期，未安装或续签。NAS 卷 2 的 wwp-working/native-app-archives/20261222-apple-592 回读 86 个文件一致，摘要 nas592.sha256。保留 592、591 工作目录和交付件，590 临时构建核对后释放 53,137,462 字节，恢复索引 restore590.json。

### 592 后续 · 小窗大字号传输速度

iOS 迷你播放器在单行放不下时拆分暂停状态与速率来源、数值与单位。iPhone 18 Pro 模拟器 TEST_RUNNER_WWP_LARGE_MINI_RATE=1 testMiniSlowGrant 竖屏最大辅助字号验证取消、慢取址期间暂停与撤销、重新取址、正在播放返回和进度继续。截图核对暂停、设备来源、3.0 KB/s 和右侧三键均完整。保留 .local-data/apple/mini593d.log 与 mini593dShots/small.png，mini593、mini593b、mini593c 的日志与截图为可归档诊断。未打包、未实机验证。

### 592 后续 · 小窗暂停进度

iOS 小窗宽度不足时将当前时间与总时长拆为两行。iPhone 18 Pro 模拟器本地样片 testLargeDock 最大辅助字号截图显示暂停 00:02 和共 1:00:24，右侧操作按钮通过点击区域检查。testPlaybackDock 默认字号截图显示已暂停 · 00:13 / 1:00:24，详情进度一致，切换标签、搜索键盘与恢复播放测试通过。保留 .local-data/apple/time593.log、norm593.log 和对应 Shots/small.png。未打包或实机验证。

### 592 后续 · iPad 小窗旋转和海报进度

iPad Air M2 模拟器 TEST_RUNNER_WWP_LARGE_SERIES=2 testLargeDock 最大辅助字号从详情选择第二集，旋转两次，再在发现页暂停小窗时竖横旋转，核对集数、暂停、时间、按钮和正在播放入口，继续后再次暂停返回位置一致。仅申请 demo/next。海报正进度不足 1% 显示单行“已看 <1%”，无有效进度不显示，封顶 100%。截图验收 00:02 / 1:00:24。保留 .local-data/apple/series593b.log、series593bShots/small.png 和 macSeries593.log（macOS 类型检查），series593.log 和 series593Shots/ 为修改前对照。未打包或实机验证。

### 2026-12-22 · iOS 0.103.92（593）

小窗传输速度、暂停进度及海报角标优化已打包。交付校验器 29 项测试通过，见 .local-data/apple/delivery593.log。核对 .local-data/delivery 源码、两份 IPA 和符号，与 511 四台归档身份兼容。symbol593.log、preflight593.log、renewal593.log 记录只有 iPad19,1 在线且仍为 511，无更新的本机描述文件，签名 12 月 24 日 21:40 和 21:44 到期，未安装或续签。NAS 卷 2 的 wwp-working/native-app-archives/20261222-apple-593 回读 86 个文件一致，摘要 nas593.sha256。保留 593、592 工作目录和交付件，591 临时构建核对后释放 53,231,535 字节，恢复索引 restore591.json。

### 511 → 593 覆盖升级回归

iPhone 18 Pro 模拟器使用 NAS 摘要核验的 511 和 593 冻结源码独立构建的 Debug 包。test-upgrade-resume.py 两轮均模拟首次恢复会话 503，各签发一次登录，退出后活跃会话和意外请求均为零。家长 PIN 等待 29 秒升级后仍剩 7 秒，专区隔离与原 PIN 解锁通过。后台 2 秒升级前后文件进度 9.719 秒，新版历史显示 00:09。横滑后重启实播 20:17 至 20:20，后退后重启实播 10:20 至 10:23。仅测试模拟器和本地样片。

保留 .local-data/apple/upgradeBuild593.log、parent511to593.log、play511to593.log、restoreSim511to593.json。NAS 卷 2 的 wwp-working/native-app-archives/20261222-upgrade-511-593/sim.tar.gz 回读 18 文件一致，两包验签通过，恢复时按索引验证 SHA256 和 valid 路径。已释放本轮临时源码、模拟器产品与独立 DerivedData。

### 593 后续 · 小窗播放期间海报实时进度

iOS 海报角标复用 ResumeProgress，仅对匹配当前小窗资源、作品和权限的观看记录读取实时位置，其他记录沿用保存值。iPhone 18 Pro 模拟器 TEST_RUNNER_WWP_LIVE_POSTER=1 testPlaybackDock 本地样片从搜索页验证 1:00:24 的影片在 00:37 暂停时显示 1%，小窗回退 10 秒变为 <1%，撤销后恢复 1%，从正在播放返回保持暂停位置。全程取址一次，见 .local-data/apple/live594.log。macLive594.log 为 macOS 类型检查，未打包、未实机验证。

### 593 后续 · 详情页分集暂停状态

iOS 分集详情使用小窗实时播放状态，暂停时显示已暂停，非活动记录仍显示上次看到。iPhone 18 Pro 模拟器 testMergedBoundary 使用本地样片从第 4 集播到第 5 集，核对暂停时间与小窗一致，回退到本集起点后详情、小窗、历史均为第 5 集 00:00 / 00:15，恢复全屏对应文件 00:09。日志 .local-data/apple/merged594.log 和 macMerged594.log（macOS 类型检查）。未打包或实机验证。

### 593 后续 · 横滑跨集提示

iOS 合并视频横滑预览跨过分集起点时标明跨集快进或跨集后退，保留原有跳转距离、目标集数和时间。iPhone 18 Pro 模拟器 testChapterSwipe 第 96、97 集双向跨集、集内微调、撤销与片尾通过。testLongSwipe 一小时样片滑动 88% 屏宽跳 36 分钟，半屏 11 分 1 秒，10% 屏宽 6 秒。日志 .local-data/apple/chapter594.log、long594.log。未打包安装。

### 2026-12-22 · iOS 0.103.93（594）

实时海报进度、分集详情暂停状态和跨集横滑提示已打包。Apple 目录 Python 单元测试 36 项通过，见 .local-data/apple/checks594.log。.local-data/delivery 源码、两份 IPA、符号及四台 511 归档升级身份核验通过。symbol594.log、preflight594.log、renewal594.log 记录仅 iPad19,1 在线，仍为 511。未安装，未续签，无更晚本地描述文件，12 月 24 日 21:40 和 21:44 到期。NAS 卷 2 的 wwp-working/native-app-archives/20261222-apple-594 回读 86 个文件一致，摘要 nas594.sha256。保留 594、593 工作目录和交付件，592 临时构建核对后释放 53,349,769 字节，恢复索引 restore592.json。

### 594 后续 · 跨集拖动和时间输入

横滑、进度条拖动、时间面板共用跨集边界判断。iPhone 18 Pro 模拟器 testChapterSwipe 和 iPad Air M2 模拟器 testRotatedChapterTime 均通过，输入 11 秒显示将跳到，12 秒显示跨集跳到第 97 集起点，验证暂停和撤销。iPhone 拖动截图核对松手前显示跨集、第 97 集 00:06 和整段 00:18。保留 .local-data/apple/chap595.log、pad595.log、pad595Shots/small.png 和 scrub595.png。rot595.log 为 iPhone 跳过 iPad 专用用例的记录。仅本地样片，未打包安装。

### 594 后续 · 按本集时间跳转

iOS 时间面板打开时默认整段视频。有多个分集且可确定当前集时允许选择本集，按打开时所在集起点及下集起点或片尾计算可输入区间。切换保留数字，越界可填入最后有效整秒。iPhone 18 Pro 模拟器 testChapterSwipe 验证 11.5 秒边界前后、切换和填入；iPad Air M2 模拟器 testRotatedChapterTime 验证从第 97 集输入本集 6 秒，整段时钟 00:17，保持暂停且可撤销至 00:12。横屏截图已核对。保留 .local-data/apple/scopePhone595.log、scope595b.log、scope595bShots/small.png，初版 scope595.log 和 scope595Shots/ 为调整前记录。均为本地样片，未打包或实机验证。

### 594 后续 · 本集结束边界

跳转、拖动和横滑按有效 endSeconds、下一集起点和可用片长限定本集。iPad Air M2 模拟器 testRotatedChapterTime 通过，首集结束改为 11 秒，整段 11 秒不标集号，本集最晚 10 秒，11.5 秒开始下一集，12 秒可跨集。Swift 单独检查空档、尾段、单集、无效结束值和重叠。保留 .local-data/apple/gap595.log、macGap595.log。macOS 类型检查通过，未重新打包或装机。

### 595 · 跨集时间与本集跳转交付

.local-data/delivery 保留源码及两份 IPA，.local-data/apple/checks595.log 记录 36 项通过，symbol595.log 核对符号与四台 511 归档。preflight595.log 实查 iPad19,1 为 511，其余三机离线。未覆盖安装，签名有效期未延长。NAS 卷 2 的 wwp-working/native-app-archives/20261222-apple-595 回读 86 个文件一致，摘要 nas595.sha256。保留 595、594 工作目录，593 临时构建核对后释放 53,536,496 字节，恢复索引 restore593.json。

### 595 后续 · 集间空档

iOS 播放标题和重试位置在有效 endSeconds 后到下一集前隐藏旧集号和集内时间。未改选集导航。iPad Air M2 模拟器 testRotatedChapterTime 在 11 秒验证集号、集内计时和本集选择均不存在，输入 12 秒预览和标题恢复第 97 集，见 .local-data/apple/gapTitle596b.log。首轮 gapTitle596.log 在提交后约 4.4 秒取消面板再查撤销未找到按钮，接近 5 秒有效期，原因待独立核查。第二轮改为输入 12 秒，保留原有两处即时撤销验证。macTitle596.log 为 macOS 类型检查。未打包、未装机。

### 595 后续 · 时间面板取消与撤销

iPad Air M2 模拟器 testRotatedChapterTime 新增从空档 11 秒跳到 12 秒，重开面板取消后立即查询撤销、核对整段时间标签并点回 11 秒，再跳回 12 秒。通过，见 .local-data/apple/undoPanel596.log，84.26 秒开始提交，86.40 秒检查，86.46 秒点击。旧 gapTitle596.log 在 78.89 秒开始提交，83.28 秒开始等待，84.32 秒才首次查询，相差 5.43 秒，可能已超过 5 秒期限。未改撤销期限。仅模拟器回归测试，未装机。

### iOS 命令行回归构建空间

test-online.mjs 的 iOS xcodebuild 关闭 COMPILER_INDEX_STORE_ENABLE，保留 Xcode 编辑器自身设置。macOS 可用 python3 apps/apple/clean-build-caches.py --test-index-only 预览，附加 --apply 只移除已核对项目且空闲的 .local-data/apple/build/Index.noindex。保留产品、模块、增量编译和测试证据。2026-12-22 清理时可用空间增加 1,220,173,824 字节，随后 iPhone 18 Pro 模拟器 testChapterSwipe 通过，索引未重建，build 约 1.2 GiB。保留 .local-data/apple/index596.log、noIndex596.log 和 checks596.log（37 项通过）。

### 595 后续 · 空档续播信息

iOS 短剧在有效 endSeconds 至下一集前不沿用上一集集号和集内进度。历史刷新保留文件级时间和频道标记。iPad Air M2 模拟器 testRotatedChapterTime 在第 11 秒退出后，详情页已看 00:11，无上次集号，显示从头播放。见 .local-data/apple/gapResume596.log、macResume596.log（macOS 类型检查）。尚未单独验证进程重启、正在播放标签和实机续播。未打包或装机。

### 595 后续 · 普通剧集空档重启与正在播放

iPhone 18 Pro 模拟器 testGapDockResume 使用普通剧集第 2 集 15 秒结束、第 3 集 18 秒开始的样片。暂停在 16 秒收起，检查小播放条、正在播放入口、切回时钟与暂停状态。关闭播放并终止应用，重启后首页卡片和历史保留 16 秒且无第 2 集标签，快速续播时钟落在 16 至 17 秒。两次取址，意外请求及剩余会话均为零。保留 .local-data/apple/dockGap596b.log，dockGap596.log 为输入方式修正前记录。未放宽专区禁止收起限制。未实机验证。

### 596 · 集间空档与续播交付

.local-data/delivery 保存源码和两份签名 IPA。播放标题、时间面板、历史与详情进度处理显式集尾。见 .local-data/apple/checksRelease596.log（37 项通过）、symbol596.log（符号与四机 511 归档兼容）、preflight596.log（iPad19,1 在线确认为 511）、renewal596.log（未找到更晚本地签名，未安装）。NAS 卷 2 的 wwp-working/native-app-archives/20261222-apple-596 已回读 86 个文件，摘要 nas596.sha256。保留 596、595 工作目录，核对后释放 594 临时构建 53,552,909 字节，恢复索引 restore594.json。

### 596 后续 · 按实际集尾暂停

iOS 本集结束时暂停使用时间面板的集内范围。有效 endSeconds 早于下一集时按标注暂停，空档不提供本集暂停选项。iPhone 18 Pro 模拟器 testExplicitChapterStop 在 8.5 秒集尾显示 00:08，停留两秒后手动继续进入 11.5 秒开始的第 97 集。无标注的 testChapterStopRetry 重新取址后在下集起点显示 00:11 并暂停。日志 .local-data/apple/stop597.log 和 stopRetry597.log。仅模拟器样片，尚未打包或安装。

### 596 后续 · 手动跨集取消本集暂停

iOS 章节暂停保存有效时间区间，手动跳出两端均取消，地址失效重建时仅在恢复点仍属本集才恢复。按文件末尾暂停也记录本集起点以处理回退。iPhone 18 Pro 模拟器 testBackwardChapterStop 暂停在 16 秒开启本集暂停，退至 12 秒仍保留，退至 11 秒自动取消，保持暂停。testChapterStopRetry 重新取址后 00:11 暂停，继续播放通过。见 .local-data/apple/back597.log 和 backRetry597.log。文件末尾路径未单独实测，未打包安装。

### 596 后续 · 文件末集定时验证

iPhone 18 Pro 模拟器 testLastChapterStop 通过。96 至 97 集同文件，97 集无独立结束标注。16 秒设定，退至 12 秒保留，退至 11 秒取消。连播开启时在 21 秒重新设置，播放至文件结束，播放器退出，详情自动连播仍可操作且开启，仅请求 demo/part-96 一次。保留 .local-data/apple/file597b.log。首轮 file597.log 因提前读取底层详情控件失败，现先等待播放器消失。未实机验证。

### 597 · 定时暂停交付

.local-data/delivery 保存源码及两份签名 IPA。定时使用实际集尾，跨集回退取消，覆盖片尾自动连播和重新取址场景。见 .local-data/apple/checks597.log（37 项通过）、macStop597.log（类型检查）、symbol597.log（符号与四机 511 归档兼容）、preflight597.log（在线 iPad19,1 仍是 511）、renewal597.log（12 月 24 日 21:40 和 21:44 到期，无更晚本地签名）。未安装。NAS 卷 2 的 wwp-working/native-app-archives/20261222-apple-597 已回读 86 个文件，摘要 nas597.sha256。保留 597、596 工作目录，校验后释放 595 临时构建 53,700,541 字节，恢复索引 restore595.json。

### 511 → 597 覆盖升级回归

iPhone 18 Pro 模拟器使用已核验的 511 归档应用和从 597 源码包独立构建的 Debug 应用，两轮首次恢复会话均模拟 503，各签发一次登录，意外请求和退出后活跃会话均为零。PIN 冷却升级前 29 秒、升级后剩 8 秒，专区仍要原 PIN。后台 2 秒后覆盖升级保留 9.698 秒文件进度，横滑后重启实播 20:17 至 20:21，后退 10 分钟后重启实播 10:21 至 10:24。仅本地样片，无实机安装。

保留 .local-data/apple/upgradeBuild597.log、parent511to597.log、play511to597.log、sim511to597.sha256、restoreSim511to597.json。NAS 卷 2 的 wwp-working/native-app-archives/20261222-upgrade-511-597/sim.tar.gz 回读 18 个文件一致，两包验签通过。恢复按索引验证摘要与 valid 路径。已释放本轮独立 DerivedData、临时源码和模拟器构建产品。

### 597 后续 · 缓冲速率读数到期

在线播放速度显示和采样计算共用 4 秒有效期。异步采样迟迟未返回时旧读数独立过期，恢复新样本后重新显示。iPhone 18 Pro 模拟器 testManualReconnect 对照 speed598.log 通过，TEST_RUNNER_WWP_MINI_RECONNECT=slowSample 延迟采样 speed598b.log 验证 15.7 KB/s → — KB/s → 0.0 KB/s，手动重连恢复 5,572,698 字节，两次取址，无意外请求。保留 .local-data/apple/sample598.log（Swift 采样检查）、macSpeed598.log（macOS 类型检查）。本地样片，未打包或实机验证。

### 597 后续 · 迷你播放条速度过期与手动重连

TEST_RUNNER_WWP_MINI_RECONNECT=slowMiniSample testManualReconnect 覆盖播放中收起、切换至我的、读数过期、恢复、手动重连及正在播放切回。iPhone 18 Pro 和横屏 iPad Air M2 模拟器均通过，播放条显示 — KB/s 后分别恢复 0.0 和 7.9 KB/s，重连进度 00:14 至 00:15，全屏无残余等待或重连按钮。各取址两次，恢复 5,572,698 字节，无意外请求。保留 .local-data/apple/miniSpeed598.log 和 miniPad598.log。仅本地样片，未装机。

### 598 · 缓冲速度读数交付

.local-data/delivery 保存源码与两份签名 IPA。全屏与迷你播放条读数过期清除。见 .local-data/apple/checks598.log（37 项通过）、symbol598.log（符号与四机 511 归档兼容）、preflight598.log（iPad19,1 实查 511）、renewal598.log（12 月 24 日 21:40、21:44 到期，无更晚本地签名）。未安装。NAS 卷 2 的 wwp-working/native-app-archives/20261222-apple-598 回读核对 86 个文件，摘要 nas598.sha256。保留 598、597 工作目录，核对后释放 596 临时构建 53,719,399 字节，恢复索引 restore596.json。

### 2026-12-22 · 581 至 596 签名目录重复件

macOS 使用 tools/archive-ios-signing-copies.py 归档至 NAS 卷 2 的 wwp-working/native-app-archives/20261222-signing-copies-581-596。恢复时用 tools/restore-native-packages.py，索引 docs/ios-signing-copies-20261222-581-596.sha256，按前文历史签名副本恢复步骤操作。48 个文件全部试恢复，与本地签名副本和交付件逐字节一致。再次核对三份摘要后释放签名工作目录中重复件 298,489,777 字节。保留各 SHA256SUMS、.local-data/delivery、511 基线及 597 和 598 工作目录。归档工具 4 项测试通过。

### 598 后续 · 双击重连防重复回归

testManualReconnect 配合 TEST_RUNNER_WWP_DOUBLE_RECONNECT=1，iPhone 18 Pro 模拟器 TEST_RUNNER_WWP_MINI_RECONNECT=heldReturn 双击迷你播放条重连，取址时暂停，回到全屏仍为 00:12。iPad Air M2 模拟器 fullPause 横屏双击全屏重连，取址期间暂停，恢复后保持 00:12。两轮均只取址两次（首次和一次重连），手动恢复播放通过，意外请求为零。保留 .local-data/apple/double599.log、full599.log。仅测试变更，未装机。

### 598 后续 · 轻滑快进避免倒退

iOS 向右横滑松手时复核播放器进度，已播过预览位置时保留现有播放和撤销，提示已播过目标位置。iPhone 18 Pro 模拟器 testLongSwipe 在 23 点轻滑按住 4 秒后进度从 00:20 走到 00:26，快速轻滑仍可双向微调不到一秒。10% 屏宽 6 秒，半屏 11 分 1 秒，88% 屏宽 36 分钟。保留 .local-data/apple/long599.log。仅本地长片样本，未打包安装。

### 598 后续 · 短剧轻滑停留验证

testHeldChapterSwipe 用 24 秒合并短剧横滑 10% 屏宽后按住 4 秒。iPhone 18 Pro 和 iPad Air M2 模拟器均从 00:02 自然播放至 00:07，无倒退或多余撤销按钮。暂停后同样操作预览与实际均到 00:10，撤销返回 00:07 并保持暂停。每轮取址一次，意外请求和剩余会话为零。保留 .local-data/apple/short599.log 和 shortPad599.log。未打包或安装。

### 599 · 横滑停留修复交付

.local-data/delivery 保存源码与两份签名 IPA。横滑快进松手时不再倒退至已播过的位置。见 .local-data/apple/checks599.log（37 项通过）、symbol599.log（符号与四机 511 归档兼容）、preflight599.log（iPad19,1 实查 511）、renewal599.log（12 月 24 日 21:40、21:44 到期，无更晚本地签名）。未安装。NAS 卷 2 的 wwp-working/native-app-archives/20261222-apple-599 回读核对 86 个文件，摘要 nas599.sha256。保留 599、598 工作目录与已核验的 598 回滚包，核对后释放 597 临时构建 53,731,882 字节，恢复索引 restore597.json。

### 599 后续 · 进度条向前微调停留

从滑块开始向前拖动，松手时若播放已超过预览目标则继续播放，保留直接点选、回退和暂停定位。iPhone 18 Pro 模拟器 testHourScrubber 验证上移 180 点右移 8 点后停留 4 秒，30:18 自然走到 30:24，无多余撤销。暂停微调至 35:59，播放时向后微调至 24:09，跨小时进度条宽度稳定。保留 .local-data/apple/scrub599.log。未打包或实机验证。

### 599 后续 · 横屏 iPad 进度条

iPad Air M2 模拟器 testHourScrubber 旋转至横屏后按滑轨屏幕坐标拖到中点，落点 30:11。跨小时宽度保持 779 点，向前微调停留后 30:17 至 30:24，暂停定位 36:43，播放中主动后退至 23:40。日志 .local-data/apple/ipadScrub600c.log。XCTest 的 slider.isHittable 在旋转后为 false，等待 4 秒仍为 false，见 ipadScrub600.log、ipadScrub600b.log 和各自 Shots 目录。坐标触控通过不能证明 VoiceOver 正常，辅助操作待单独验证。未安装。

### 599 后续 · 系统进度调节

iOS 可视进度条背景放置同宽、44 点高的原生滑块，保留手势层，辅助增减步长为 1% 片长并限制在 1 至 10 秒。旧 accessibilityRepresentation 在 iPad 横屏 XCTest 报告两个端点都是零。iPad Air M2 模拟器 testHourScrubber 新实现系统模拟拖动至 25% 得 15:18，目标 15:06，误差约 2.6 点，使用 3 点容差（原 10 秒限制未过）。同位置直接点选得到 15:07，3 秒容差。两次滑块读数和画面时钟一致。iPhone 18 Pro 模拟器 testPausedNativeScrubber 拖动与撤销通过。系统 isHittable 仍为 false，旧实现也能复现，工具栏可见性改按播放按钮存在性判断。未验证 VoiceOver 朗读及增减动作，未打包安装。保留 .local-data/apple/axPad600e.log、axPhone600d.log，axBase600.log、axPad600 至 600d 和 axPhone600 至 600c 为对照记录。

### 599 后续 · 辅助调节连续操作

修复滑块在播放器刷新前连续增减使用旧位置的问题。iPhone 18 Pro 模拟器从 9 秒连续两次增、一次减，修复前为 10、10、8，修复后为 10、11、10。macOS 运行 python3 apps/apple/test-slider-steps.py 加已启动 iOS 模拟器 UDID，直接编译当前 Track 并调用 UIKit 辅助动作，六组通过，日志 .local-data/apple/steps600.log。testChapterSwipe 验证分集与整段读数及撤销，见 axLabel600.log。临时探针已释放。尚未验证 VoiceOver 实际朗读，未打包安装。

### 600 · 进度条微调和连续调节交付

.local-data/delivery 保存源码及两份签名 IPA。进度条向前微调停留防倒退，辅助增减操作连续累加。VoiceOver 实际朗读与真机操作未验证。见 .local-data/apple/checks600.log（37 项通过）、macSlider600.log（类型检查）、symbol600.log（符号与四机 511 归档兼容）、preflight600.log（在线 iPad19,1 为 511）、renewal600.log（12 月 24 日 21:40 和 21:44 到期，无更晚本地签名）。未安装。NAS 卷 2 的 wwp-working/native-app-archives/20261222-apple-600 回读核对 86 个文件，摘要 nas600.sha256。保留 600、599 工作目录及已核验的 599 回滚包，释放 598 临时构建 53,770,964 字节，恢复索引 restore598.json。

### 600 · 进度条在锁定及收起后的辅助功能测试

iPhone 18 Pro 模拟器验证锁定、收起后滑块从辅助功能树消失，解锁或从正在播放返回后读数与暂停位置一致，回拖至零后再次播放从头开始。test-online.mjs 对这两个场景各预期两次播放请求，需分别运行。合跑 lock601.log 的界面断言通过但服务校验失败。独立运行见 .local-data/apple/testNativeRewind-600.log 和 testDockResume-600.log，两者均通过且无残留会话。未重新打包，真机 VoiceOver 待测。

### 600 后 · 旧进度条回调

播放器复用时，进度条只向创建回调时的影片发送跳转。移除控件时解除回调与辅助功能入口。iPhone 18 Pro 模拟器运行 test-slider-steps.py，以替身验证旧回调在换片及清空影片后失效，六组 UIKit 步进及移除后操作通过。testDockResume 通过。日志 .local-data/apple/steps601.log、swap601.log。临时探针自动清理，尚未打包或真机验证。

### 601 · 换片后忽略旧进度条操作

.local-data/delivery 保留 0.104.0（601）源码、两份签名 IPA 和 600 回滚包。签名有效期未延长。四机 511 归档、符号与回滚包核对见 .local-data/apple/symbol601.log 和 rollback601.log。仅 iPad19,1 在线核实仍为 511（preflight601.log）。未覆盖安装。NAS 卷 2 的 wwp-working/native-app-archives/20261222-apple-601 已回读 86 个文件，摘要 nas601.sha256。本地保留 601 和 600 构建，599 已核对归档并释放 53,775,849 字节，恢复索引 restore599.json。

### 601 后 · 跨影片拖动

拖动预览弱引用起手时的影片，换片后隐藏旧预览并忽略松手跳转。iPhone 18 Pro 模拟器 test-slider-steps.py 用播放器替身执行触屏回调，验证换片后旧拖动失效、新拖动有效。testNativeRewind 验证暂停拖动、撤销、锁定与回到片头后重新播放。日志 .local-data/apple/steps602.log、touch602.log。未打包，真机换片待测。

### 601 后 · 防止横滑操作跨播放条目

手指按下时弱引用 AVPlayerItem。条目变更后取消横滑预览，松手再次核对目标，长按开始加速也校验起手条目。iPhone 18 Pro 模拟器 test-slider-steps.py 使用 AVPlayer 替换及清空条目验证身份判断，testChapterSwipe 验证同一文件内跨集、撤销和恢复。日志 .local-data/apple/gestureSteps602.log 和 gesture602.log。未实机测试滑动中断线重连，尚未打包。

### 601 后 · 长按加速释放

松手时仅在起手影片仍在播放且倍速未改变时恢复原速，切换播放条目时撤掉加速提示。iPhone 18 Pro 模拟器以 AVPlayer 验证正常恢复、暂停、手动改速及同倍速换片，见 .local-data/apple/boostSteps602.log。testHoldSpeed 和 testHoldDisconnect 独立通过，见 testHoldSpeed-602.log、testHoldDisconnect-602.log。音频断开为模拟事件，尚未打包或真机测试。

### 602 · 换片手势保护

.local-data/delivery 保存 0.104.1（602）源码和两份签名 IPA，保留 601 回滚包。进度条拖动、横滑和长按加速均校验起手影片。.local-data/apple 下 checks602.log 记录 37 项测试通过，symbol602.log 和 rollback602.log 核对四机 511 归档及回滚包。preflight602.log 仅实查 iPad19,1 仍为 511，未安装。renewal602.log 未找到满足 72 小时的本地描述文件。NAS 卷 2 的 wwp-working/native-app-archives/20261222-apple-602 回读核对 86 个文件，摘要 nas602.sha256。保留 602 和 601 工作目录，600 已核对归档并释放 53,831,245 字节，恢复索引 restore600.json。

### 602 后 · 延迟单击

单击等待双击识别的 320 毫秒内换片或停止允许跳转时，忽略旧点击。iPhone 18 Pro 模拟器以 AVPlayer 执行实际单击回调，验证换片、取消与正常点击，见 .local-data/apple/tapSteps603.log。testDoubleTapVideo 通过，见 double603.log。未打包，未实机测试。

### 602 后 · iPad 暂停拖动重连

iPad Air M2 模拟器 testPausedScrubReconnect 在阻断媒体传输后从 51:19 再拖至 43:27，手动重连停在 43:27，画面时间码校验通过。双击画面右侧后到 43:28，无额外跳转。测试服务确认 stalled、retry 和 recovered 关联。日志 .local-data/apple/padRecover603.log。仅测试改动，未验证真实片源或真机网络。

### 602 后 · iPad 连续超时自动恢复

iPad Air M2 模拟器 testSwipeReplacementRange 在 1.5 倍速横滑至 36:04，原请求和首次替换的媒体范围请求超时，第二次自动重试恢复播放。5.55 秒内播放从 36:08 到 36:16，辅助进度条同步为 36:16，截图时间码 36:18 校验通过。测试服务共签发三次，无遗留请求。日志 .local-data/apple/padAuto603.log。新增进度读数校验，仅模拟场景。

### 602 后 · 收起播放器时的重连状态

迷你播放器允许立即重连时，底部正在播放图标切换为沙漏，辅助功能读数追加可手动重连，点击仍返回播放器。iPhone 18 Pro 模拟器 TEST_RUNNER_WWP_MINI_RECONNECT=early 运行 testManualReconnect，核验缓冲初期、可重连及恢复后标签读数，迷你进度从 00:13 到 00:15，返回播放器无等待提示。见 .local-data/apple/mini603.log。未打包或真机验证。

### 602 后 · 获取地址时的迷你播放器

收起播放器后，等待影片地址达到 8 秒时，正在播放入口和迷你播放器共用同一重试条件，显示沙漏并追加辅助功能提示“可重新获取地址”。新请求不会沿用旧提示。iPhone 18 Pro 模拟器 testMiniSlowGrant 通过，覆盖提前取消、正常等待、续播期间暂停及撤销、手动重新获取地址和恢复后的提示移除。见 .local-data/apple/grant603.log。未打包或真机验证。

### 603 · 延迟单击与迷你播放器重连

.local-data/delivery 保留 0.104.2（603）源码、两份签名 IPA 和 602 回滚包。签名 12 月 24 日 21:40 和 21:44 到期。.local-data/apple 下 checks603.log 记录 37 项测试通过，symbol603.log 和 rollback603.log 核对四台设备 511 归档及回滚包。preflight603.log 仅实查 iPad19,1 仍为 511，未安装。NAS 卷 2 的 wwp-working/native-app-archives/20261222-apple-603 回读核对 86 个文件，摘要 nas603.sha256。保留 603 和 602 构建，601 已核对归档并释放 53,834,804 字节，恢复索引 restore601.json。

NAS 卷 2 的 wwp-working/native-app-archives/20261222-signing-copies-597-600 通过 tools/archive-ios-signing-copies.py 归档 12 份签名工作副本。用 tools/restore-native-packages.py 和 docs/ios-signing-copies-20261222-597-600.sha256 试恢复，与工作副本及交付包逐字节一致，释放重复件 75,102,835 字节，保留交付包和 SHA256SUMS。

### 603 后 · 专区重锁后返回正在播放

模拟媒体加载未结束时，iPhone 18 Pro 模拟器 testPrivateBackgroundMedia 切后台、iPad Air M2 模拟器 testPrivateExitMedia 主动退出。重锁后核验 PIN 界面及普通区无测试影片标题或辅助功能值、进度条及迷你播放器入口，点正在播放进入空状态，无待处理媒体请求。见 .local-data/apple/priv604.log、privPad604.log。仅测试变更，未进行真机及系统快照视觉核验。

### 603 后 · 任务切换器的专区预览

iPhone 18 Pro 模拟器 testPrivateSwitcher 通过。系统任务切换器中右侧 WWP 卡片可见部分为黑色，抽样区域最大灰度为 0。新增 SpringBoard 辅助功能标签和值检查，未检出测试片名、集名和媒体标识，返回要求 PIN。证据 .local-data/apple/switch604.log 和 switch604Shots/small.png。仅验证模拟器可见区域，未实机验证。

### 603 后 · iPad 横屏专区任务切换预览

iPad Air M2 模拟器 testPrivateLandscapeSwitcher 通过，切回应用需要 PIN。系统任务切换器未检出测试片名、集名和媒体标识。目视核验右上角 WWP 卡片，使用 ffmpeg 读取 2360×1640 原图灰度，中心和四边共六处矩形最大灰度均为 0，避开圆角和图标。证据 .local-data/apple/land604.log、land604Shots/small.png 和 land604Shots/edge-check.txt。未实机验证。

### 603 后 · 专区搜索记录隔离

iOS Catalog 在专区内显式拒绝使用继承的普通区搜索历史。iPhone 18 Pro 模拟器 testPrivateSearchSwitcher 覆盖专区搜索、任务切换重锁、普通区多标签、仅含受限结果的普通搜索及按导演搜索退出。新增专区匹配片名、受限片名和导演辅助功能检查。两次任务切换截图抽样最大灰度均为 0。见 .local-data/apple/search604.log。未打包或真机验证。

### 603 后 · 普通搜索的跨账号隔离

iPhone 18 Pro 模拟器 testSearchTabs 改用纯邮箱登录和两个不同测试账号，测试服务校验登录顺序、无通行码、无重叠会话。首次运行 tabs604.log 未显示与专区共用标识的影片。改用独立普通影片 public-search-tabs，未清除受限记录。复测 .local-data/apple/tabs604b.log 通过，覆盖三标签共享、清空、单条删除、旧标签不回写、换账号后无搜索记录。两次登录两次退出，无活跃会话。未打包。

### 604 · 专区搜索记录隔离

.local-data/delivery 保留 0.104.3（604）源码、两份签名 IPA 与 603 回滚包。.local-data/apple 下 checks604.log 记录 37 项检查通过，symbol604.log 和 rollback604.log 核对符号、四台 511 归档及回滚包，preflight604.log 实查在线 iPad19,1 仍为 511，未安装。renewal604.log 以 603 演练，未找到满足 72 小时的本地描述文件。604 签名于 12 月 24 日 21:40、21:44 到期。NAS 卷 2 的 wwp-working/native-app-archives/20261222-apple-604 回读核验 86 个文件，摘要 nas604.sha256，保留本地 604、603 构建。602 核对归档后释放 53,881,113 字节，恢复索引 restore602.json。

### 511 → 604 · 邮箱会话和播放进度

iPhone 18 Pro 模拟器运行 test-upgrade-resume.py，使用 --restore-unavailable --background-before-upgrade --background-seconds 3。511 播放至 00:09，604 覆盖升级时首次会话校验模拟 503，恢复后进度 00:09，迷你播放器暂停于 00:15，再启动核验通过。共一次登录、四次会话校验、无异常请求。见 .local-data/apple/play511to604.log。真机升级待验证。NAS 卷 2 的 wwp-working/native-app-archives/20261222-upgrade-511-604/sim.tar.gz 已试恢复，33 个文件摘要一致，两份应用通过 codesign 校验，释放临时目录 161,881,845 字节。恢复索引 .local-data/apple/restoreSim511to604.json。

### 511 → 604 · 家长锁升级

从 restoreSim511to604.json 对应 NAS 归档校验并临时恢复模拟器应用。iPhone 18 Pro 模拟器两次运行 test-upgrade-resume.py --parent-lock --restore-unavailable，首次增加 --parent-cooldown。升级前显示 29 秒，经过 24.43 秒仍需等待 6 秒。第二次升级后错误 PIN 被拒绝。两次均保留原 PIN，普通区没有专区历史，解锁后能续播，退出后重锁。首次发现测试程序同步访问本地验证接口，改为异步并核验 HTTP 状态，第二次无此警告。见 .local-data/apple/parent511to604.log 和 parentWrong511to604.log。临时恢复目录已释放，未修改安装包，未实机验证。

### 604 后 · 构建索引与在线中断验证

macOS 下 snapshot-ios.py、test-upgrade-resume.py 和 test-interrupted-swipes.py 的命令行构建关闭编译器索引。保留 Xcode 交互开发设置。.local-data/apple/indexChecks604.log 记录 38 项通过，noIndex604.log 记录模拟器产品签名检查及无新增索引，indexRelease604.log 记录 604 归档源码重新编译并检查产品与 dSYM。临时验证产品已释放，未替换交付件。

旧长按中断测试因找不到本地片库失败（indexHold604.log），迁移至在线测试服务，运行 python3 apps/apple/test-interrupted-swipes.py 加已启动 iOS 模拟器 UDID 和 --hold-only。iPhone 18 Pro 模拟器切到设置打断长按，返回后 4 秒内从 00:08 前进到 00:12，见 indexHold604b.log。其余五项仍依赖已取消的本地入口，完整脚本尚未通过。

### 604 后 · 在线手势中断与暂停归零

macOS 运行 python3 apps/apple/test-interrupted-swipes.py 加已启动的 iPhone 18 Pro 模拟器 UDID。六项测试均使用邮箱登录、独立测试服务和在线播放器，覆盖长按、亮度、进度条、横滑、模拟音量与重启、连续滑动。无需本地片库入口。见 .local-data/apple/full605.log、steps605.log。

复现暂停后拖动未放手时切后台，播放器从 1.21 秒回到零，未收到手势跳转（twice605.log、trace605.log 对应复现，临时时间探针已移除）。失去焦点时取消预览，用户暂停且无待处理跳转时保留同一播放条目的位置，返回前台仅在时钟归零时恢复。显式跳转、播放意图、播放恢复或停止时清除。完整测试中 00:01、00:06 两处中断后仍暂停在原位，随后点击定位到 00:12。未打包，iPad 及真机待测。

### 604 后 · iOS 长按海报管理片单

普通影库与今日精选支持长按标记想看、看过，剧集另有在看。专区保留原有解锁流程。iPhone 模拟器 testShelf 通过，使用本地测试服务验证邮箱登录、海报角标、详情同步、其他设备修改冲突、筛选、移除和退出，日志在 .local-data/apple/shelf605c.log。尚未打包或安装到实机。

首页按服务实例异步加载普通会员片单，已有快照时跳过。iPad Air 横屏与 iPhone 竖屏模拟器用预置「看过」的测试账号验证首页自动显示、长按改为「想看」、详情冲突、筛选、移除和退出。日志位于 .local-data/apple/{padShelf605b,phoneShelf605d}.log。iPad 整屏现场截图 padShelf605full.png 拍到详情冲突提示，iPhone 首页截图在 phoneShelf605dShots/。保留当前增量编译目录供后续验证。

### 604 后 · 首页和发现页隐藏看过的影片

两个页面分别维护当前会话的筛选开关。仅统计当前已加载、可见且在片单中明确标记为看过的作品，不从播放进度推断。搜索和专区不筛选。发现页整批隐藏后保留换一批和显示全部，首页还有分页时保留加载更多。iPhone 竖屏模拟器验证首页隐藏、恢复与改标记，iPad Air 横屏模拟器额外验证跨标签状态和发现页整批隐藏时换一批按钮可点击。使用本地测试服务，日志在 .local-data/apple/filter605.log、padFilter605.log，截图在同目录 padFilter605Shots/。未安装到实机。

### iOS 0.104.4（605）· 片单和暂停恢复

.local-data/delivery 保留 605 源码与两份签名 IPA，保留 604 备用包及两版的本地构建。签名有效期至 2026-12-24 21:40、21:44（北京时间）。.local-data/apple/checks605.log 记录 38 项测试通过，symbol605.log 核验 dSYM 和四台设备的 511 归档，sign605.log 核验 604 至 605。rollback605.log 验证 604 对 511 的覆盖，未测试降级。preflight605.log 实查 iPad19,1 仍为 511，其余设备离线。未安装。
NAS 卷 2 的 wwp-working/native-app-archives/20261222-apple-605 已回读核对 86 个文件，摘要 nas605.sha256。603 的 NAS 副本逐文件核对后释放本地临时构建 54,000,950 字节，恢复索引 restore603.json。

### 511 → 605 / 606 · 首页片单预取和家长锁

iPhone 18 Pro 模拟器，511 取自已校验的归档，605 构建前比对源码包内全部 70 个 Apple 文件。首次恢复会话返回 503。play511to605.log 记录升级前后进度均为 00:09，迷你播放器暂停及重启后均为 00:15，一次登录、四次校验。parent511to605.log 的界面测试虽通过，服务端记录 1 次异常请求，605 不作为实机更新候选。
606 对具备专区权限的账号停用首页自动片单请求。保留原有 PIN 验证前请求限制，仅增加请求类别诊断。parent511to606.log 记录相同升级场景等待从 29 秒经过 24.17 秒后剩余 7 秒，普通首页没有专区记录，解锁后续播，异常请求为零。shelf606.log 普通会员自动加载和隐藏看过测试通过。606 尚未签名安装。
NAS 卷 2 的 wwp-working/native-app-archives/20261222-upgrade-511-605-606/sim.tar.gz 试恢复并核对 57 个文件与三个应用签名，释放本地临时构建 281,277,712 字节。恢复索引和测试日志在 .local-data/apple/，索引名 restoreSim511to606.json。

### iOS 0.104.5（606）· 专区账号首页预取修复

当前交付为 .local-data/delivery 中 606 源码和两份签名 IPA。保留 604 备用包及 604、606 本地构建。605 留作问题复现，不作为安装候选。macOS 下 .local-data/apple/checks606.log 记录 38 项检查通过，symbol606.log 核对符号和四台 511 基线，rollback606.log 核对 604 与 511 归档，preflight606.log 确认在线 iPad19,1 为 511，未安装。renewal606.log 记录四台均未找到满足 72 小时的本地续签文件。当前签名于 2026-12-24 北京时间 21:40、21:44 到期。
NAS 卷 2 的 wwp-working/native-app-archives/20261222-apple-606 回读核对 86 个文件，摘要 nas606.sha256。605 归档逐文件核对后释放 54,373,486 字节，恢复索引 restore605.json。

### 606 后 · 片单条目校验与专区退出

片单列表、详情标记、海报角标及看过筛选统一核对条目编号、元数据和当前区域权限。对错配条目阻止写入。iOS 片单每次打开使用独立的导航目标并关联当前区域，退出后原页面不能再启动读取。
iPhone 18 Pro 模拟器本地服务测试。zoneWrite607b.log 复现退出时第五次读取，zoneDetail607e.log 记录中间方案漏刷。最终 .local-data/apple/zoneWrite607f.log 和 zoneDetail607f.log 各读取四次，覆盖快速重开、失败重试、十页混合分类、缺失元数据、错配编号和专区退出。无异常请求，详情取消一次。normal607.log 普通会员片单测试通过。仍为开发源码，未替换 606 签名包。iPad、实机和 macOS 待验证。

### 606 后 · 片单数量与筛选恢复

片单按当前区域权限、搜索词和标记筛选后统计数量，空白搜索词忽略首尾空格。筛选无结果时可清除筛选，移除最后一条记录后显示空片单提示。iPad Air 横屏模拟器运行 testZoneShelfDetail，普通区两部、看过一部、专区两部，退出取消一次详情请求，四次片单读取，无异常请求。iPhone 18 Pro 模拟器 testShelf 验证清除筛选回到全部、移除最后一部，退出无残留会话。测试服务日志 .local-data/apple/padZone607.log、padCounts607.log、phoneCounts607.log，截图 phoneCounts607Shots/。未签名，实机和 macOS 待验证。

### 606 后 · 片单按导演、演员搜索

MemberShelf 先核对权限与标记，再对已加载的片名、导演、演员做本地匹配。人名命中时展示身份与姓名。iOS 片单搜索栏常显，清除筛选同时退出搜索。iPhone 18 Pro 竖屏和 iPad Air 横屏模拟器 testZoneShelfDetail 通过，涵盖 mira 匹配 Mira、renee 匹配 Renée、普通区搜索仅受限条目包含的人名不显示结果或数量。两次各四次片单读取，无异常请求。测试服务日志 .local-data/apple/creditShelf607.log、padCredit607.log，横屏截图 padCredit607Shots/。未打包，macOS 与真机待验证。

### iOS 0.104.6（607）· 片单搜索、计数与专区退出

.local-data/delivery 内 607 源码、两份 IPA 的 SHA-256 已核对，备用版为 606。本地保留两版构建。macOS 下 .local-data/apple/checks607.log 记录 38 项检查通过，macTypes607.log 对应 xcrun swiftc -typecheck -parse-as-library -swift-version 5 apps/apple/WWP/*.swift 成功，未实测 Mac 界面。symbol607.log 和 rollback607.log 对照四台 511 基线，preflight607.log 实查 iPad19,1 为 511，未安装。renewal607.log 未发现满足 72 小时的续签文件。签名于北京时间 2026-12-24 21:40、21:44 到期。
NAS 卷 2 的 wwp-working/native-app-archives/20261222-apple-607 回读校验 86 个文件，摘要 nas607.sha256。604 归档逐文件核对后释放临时构建 54,001,508 字节，恢复索引 restore604.json。
