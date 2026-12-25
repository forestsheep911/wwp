# 统一登录设备

会员从网页「个人中心 → 账号与设备」管理本人登录。管理员从「个人中心 → 登录设备」或管理后台的登录审计页查看所有账号。原生端在登录和恢复时登记设备。管理员不限登录设备数量。普通会员每个账号同时最多登录 3 台设备，播放并发规则保持不变。

## 满额登录与释放名额

- 同一安装或同一浏览器配置重复登录只占一席。第 4 台通过凭据校验后，服务端返回 HTTP 409 和 `DEVICE_LIMIT`，列出旧设备、编号后缀及最近活跃时间。选择一台并确认后，客户端携带 `replaceDevice` 和原凭据再次登录。取消或未选择时，原有登录保持有效。
- 服务端重新校验凭据和所选会话。选择过期时刷新选项，有空位时直接登录。替换和签发在本地文件锁或 Azure 同分区事务下完成。平时也可从登录设备列表主动移除其他设备，释放名额。
- 已有超过 3 台的历史账号不会自动下线。旧会话在网页恢复登录时，如果仍超额，会自动打开设备管理，提示需要移除的数量。新登录时，网页可一次选齐，原生端按提示逐台选择，最后确认才统一生效。取消保留所有尚未确认退出的设备。设备编号由客户端保存，用于区分安装，不能证明物理设备身份。

## 设备信息与下线提示

- 列表显示最近登录、最近活跃、当前设备和已用名额。管理员不限名额。设备编号用于区分同型号设备。
- `x-wwpdw-model` 为可选型号。Apple 使用硬件型号标识，Android 使用系统型号，Windows 使用系统产品名称。网页使用浏览器和操作系统信息，仅在浏览器公开 Android 型号时补充。无法获取时保留平台信息，不采集序列号或用户给设备起的名字。型号不参与名额、身份或权限判定。
- 服务端只在会话密钥匹配且未过期时，为对应的 401 返回 `x-wwpdw-session-end`。客户端分别提示被新设备替换、其他设备手动移除或管理员移除。错误凭据、自然过期等情况保持原有提示。此提示在客户端下次访问受保护接口时出现，不依赖推送。
- 本地联调使用五台历史设备，验证恢复登录、手动移除一台、取消多选、重新选择两台并确认、保留原设备与指定旧设备以及超额提示消失。

## 原生端入口

- iOS 打开「我的 → 登录设备」。macOS 从在线片库工具栏打开「登录设备」，tvOS 在在线片库顶部选择「登录设备」。
- Android 从在线片库上方点「设备」，再选一台设备查看登录记录。Windows 在在线片库顶部点「登录设备」，展开对应设备的「登录记录」。
- 原生端仅管理当前账号。其他设备可以确认退出，当前设备仍使用原来的「退出登录」。管理员需要在网页切换到全账号管理。

## 登记与查询

- 网页、iOS、macOS、tvOS、Android 和 Windows 在登录、注册或校验登录时发送 `x-wwpdw-device`，内容为平台名、冒号和随机 UUID v4。网页代理转发该字段和 User-Agent。用户退出登录后保留本机编号。
- 服务端只将按账号区分的设备摘要写入会话。编号只用于归组，不作为身份凭证。浏览器配置、App 安装分别计数。清除数据、隐私浏览、重装或存储不可用可能产生新编号。旧会话首次通过带编号的登录校验后补登记，此前按单条会话显示。
- 会员使用 `GET /api/auth/devices`，管理员使用 `GET /api/admin/devices`。结果包含全部有效设备、按最近活跃时间排序的最多 30 台已退出或失效设备，以及每台最近 10 次成功登录。历史来自现有会话存储，清理会话会影响历史。失败尝试不在这里展示。
- 在对应路径后追加设备摘要并发送 DELETE，沿用原有登录和 CSRF 校验，撤销该账号在该设备上已匹配的有效会话。退出当前设备时同时清除 Cookie。其他端下一次访问受保护接口时失效，不会阻止重新登录，也不会中断已签发的媒体链接。
- 上线顺序为 API、网页和代理、各原生客户端。旧客户端无替换界面，满额时需升级或先从已登录设备释放名额。

## 本地验证

在 macOS 的独立工作区使用本地 APFS 构建。网页基线 4c500d9 的构建和代理保留在 `.audit/device-base/`。验证日志保留在 `.audit/`，网页构建在 `apps/web/dist/`，Windows 交叉编译产物在 `apps/windows/bin/`。没有生成安装包或更新交付及回滚版本。

本轮在 macOS 完成 API 类型检查和网页构建。Chromium 使用模拟接口验证手机和桌面宽度下的取消、替换，以及会员和管理员的设备管理。iPhone 和 Android API 37 模拟器覆盖选择旧设备、替换、取消日常移除、确认移除和本机退出。iPhone 还验证了选中后取消登录，重新输入密码时不保留上次选择。tvOS 模拟器通过遥控器验证满额时选择第二台旧设备、确认登录、日常移除和本机退出。macOS 使用本机 SwiftUI 窗口对接本地测试服务，验证取消、重新选择、替换、工具栏移除和退出，Windows 使用交叉编译和模拟 HTTP 测试。本地存储和 Azure Table 测试替身均验证了争用最后一个名额和同时替换同一台旧设备。iOS、Android、tvOS 实机、Windows 本机仍待验证。

### 设备操作回归

- 在仓库根目录执行 `node --import tsx --test apps/api/src/{login-devices,membership-http,session-subject-generation}.test.ts`（使用支持花括号展开的 shell，其他终端逐个传入文件名）。
- 用空的 `VITE_API_BASE_URL` 构建网页后，确保 Node 能解析 Playwright，执行 `node apps/web/test/device-limit-review.mjs`。可用 CHROME 指定本机 Chromium 可执行文件。
- macOS 客户端测试用 `-DWWP_LOCAL_TESTS -parse-as-library` 编译 `apps/apple/MacDeviceChecks.swift` 和除 MacCinema.swift 外的 WWP Swift 源文件。启动 `node --import tsx apps/apple/test-online.mjs --direct-check --mac-devices`，设置 WWP_FIXTURE_PORT 为 18567 后运行测试程序并传入 `-emailOnlyFixture`。结束测试服务并核对退出状态，避免与 Android 测试同时占用端口。
- 在 macOS 使用独立的 iPhone 模拟器，执行 `node --import tsx apps/apple/test-online.mjs -destination "platform=iOS Simulator,id=$UDID" -only-testing:WWPUITests/OnlineTests/testLoginDevices`。
- tvOS 使用独立的 Apple TV 模拟器执行 `node --import tsx apps/apple/test-online.mjs -destination "platform=tvOS Simulator,id=$UDID" -only-testing:TVTests/TelevisionTests/testLoginDevices`。
- Android 使用独立模拟器和 fixture APK。本机 ADB 37 的网络发现进程崩溃时，可对独立测试进程设置 `ADB_MDNS=0`，并在测试结束后关闭专用服务。运行 `node --import tsx apps/apple/test-online.mjs --direct-check --android-devices`，设置 ANDROID_SERIAL 并反向映射 18567 端口，然后执行 `python3 apps/native-tests/android_devices.py`。结束测试服务时核对退出状态。
- 使用 .NET 10 执行 `dotnet run --project apps/native-tests/CatalogChecks.csproj -- --devices`，验证 Windows 客户端登记、读取记录和携带 CSRF 令牌退出其他设备。
- 设备测试在此工作区的本地 APFS 上运行。保留 `.local-data/apple/build/Build/Products`、`.local-data/apple/build/Logs/Test`、`apps/android/app/build/outputs/apk/fixture` 和 `apps/native-tests/bin` 用于复核。上述构建仅供测试，不替换现有交付或回滚版本。

### Azure Tables 本地集成验证

在仓库根目录运行下列命令。测试使用仓库中的 Azure Tables SDK 和独立安装的 Azurite，仅监听本机回环地址。模拟器使用一次性账号和系统临时目录，测试退出时关闭进程并清理本次数据。安装目录位于工作树的 `.audit/azurite`，不参与发布。

```sh
npm install --prefix .audit/azurite --ignore-scripts --no-audit --no-fund azurite@3.35.0
node --import tsx apps/api/test/device-azurite.ts .audit/azurite/node_modules/azurite/dist/src/table/main.js
```

测试强制两个独立客户端在同一次读取结果上争用最后一个名额，检查一次 HTTP 412 版本冲突、刷新后要求用户选择、替换后同一安装的多个会话失效、其他设备保留、手动移除后可以重新登录和管理员豁免。已在 macOS 运行，Windows 本机尚未实测，云端结果见下文。


当一次替换涉及超过 98 条有效会话时，服务端先分批标记候选会话，每批通过账号行的 ETag 校验写入顺序。最后一个事务同时写入替换完成记录和新会话。没有完成记录的标记不会使旧会话失效。准备期间若发生新登录，服务端会重新核对选择。存储维护时，仍有会话引用的 `replacement-` 完成记录必须保留。启用此流程前应确保所有 API 实例均能识别这些记录。

### 网页、代理和 API 联调

使用空的 `VITE_API_BASE_URL` 构建网页，确保 Node 可解析 Playwright 并已安装 Chromium。执行 `node apps/web/test/device-login-integration.mjs`，可设置 CHROME 指定浏览器路径。测试在本机回环端口启动网页、项目代理处理程序和 API，使用临时数据目录和随机密码。四个独立浏览器配置验证会员满额时取消、替换、手动移除和恢复登录，另外四个配置验证管理员豁免及按账号移除。

macOS 上用下方编译方式将源文件换成 `apps/apple/MacDeviceChecks.swift`，输出到 `.local-data/apple/MacDeviceChecks`。执行 `node apps/web/test/device-login-integration.mjs --mac`，让原生客户端在同一会员账号上替换指定浏览器，再从另一浏览器移除 Mac，并检查原生客户端收到会话失效响应。测试无需启动额外的模拟服务。

### macOS 登录界面回归

从仓库根目录在 macOS 图形会话中执行。测试只操作本进程的 SwiftUI 窗口。测试服务自动选择本机回环端口，并在窗口测试结束时核对两次满额提示、指定设备替换、一次远程移除和零剩余会话。

```bash
mkdir -p .local-data/apple
files=()
for file in apps/apple/WWP/*.swift; do
  [[ $file == */MacCinema.swift ]] || files+=("$file")
done
xcrun swiftc -DWWP_LOCAL_TESTS -parse-as-library -swift-version 5 "${files[@]}" \
  apps/apple/MacDeviceUIChecks.swift -o .local-data/apple/MacDeviceUIChecks &&
  node --import tsx apps/apple/test-online.mjs --mac --device-ui
```

## 2026-12-24 上线前检查

在仓库根目录使用已登录的 Azure CLI 身份。此 Mac 在命令进程中指定 AZURE_CONFIG_DIR="$HOME/.azure-boccaro"。以下两个脚本分别接受存储账号、存储账号与表名。

```text
node --import tsx apps/api/test/device-azurite.ts --live-isolated <account>
node --import tsx apps/api/test/device-inventory.ts <account> <table>
```

- 云端测试新建随机表，已验证两个客户端争抢最后一个名额只有一个成功、指定替换使同一安装的两个会话失效、其他设备保留、主动释放后重新登录和管理员豁免。测试结束已核实表被清理。异常中断时按当次日志的完整表名核实归属及清理结果，禁止按前缀批量删除。198 条会话压力场景只在本地 Azurite 验证。
- 第二条命令仅用于切换前只读估算。北京时间 01:07 共发现 5 个会员账号的 13 条候选会话，均无安装编号。逐条计算时有 2 个账号可能超过上限。统计排除了过期、撤销和代次失效记录，未核对账号删除和密码版本，同一设备可能重复，只作上界参考。遇到待完成的替换记录应停止估算。保留历史登录，由本人选择要退出的设备。
- macOS 上的 Chromium 与本地 BFF、API 联测使用合成视频，模拟登录检查断网，恢复后确认替换原因及播放器卸载。网页播放票据每 20 秒续期，直链每 60 秒检查，恢复联网或页面重新可见也会检查。网络错误保留播放。后台计时器可能延后，已签发直链仍可能有效，原生端需等下一次受保护请求发现撤销。
- 浏览器清除 Cookie 和本地存储后重新登录会新增名额。用新 Android 安装编号模拟重装，第四台需选旧设备后才能进入。真机重装需另测系统备份恢复是否沿用编号。

## 发布顺序与回滚

1. 获准合并后从 main 发布。重新确认当前生产 API 修订、网页构建来源、静态资源和 BFF，留存可恢复版本。先用空 VITE_API_BASE_URL 重建原版，逐字节核对线上 JS/CSS，再构建目标版本。
2. 先备齐能处理 409 DEVICE_LIMIT 的网页、BFF 和原生客户端。发布前验证旧版遇到满额能通过升级或已登录网页释放名额。旧版可能仅显示登录失败，升级渠道和提示未就绪时暂缓切换。
3. 按 infra/deploy-api-containerapp 的对应平台脚本发布 API，切换期间暂停新增登录与设备变更，排空旧写入，避免两版同时签发。随后按 infra/deploy-web-staticapp 发布网页和 BFF，核验公开 JS/CSS 字节、BFF 版本及 API 活跃修订，再开放登录并跟进原生版本。使用专用测试账号复核第四台选择、取消、旧端 401 原因、主动释放及管理员豁免。
4. 若出现误踢、超过上限仍签发或集中登录失败，先暂停登录和设备变更。客户端故障可回退已保存的网页及 BFF，保留兼容新会话格式的 API。旧 API 可能误读 admission 记录、忽略跨批替换状态或放行已撤销会话。服务端回退前必须在隔离表验证兼容版本能识别新记录并保持撤销和限额，再切换和复测。禁止用旧快照覆盖在线会话或直接删除事务标记。
