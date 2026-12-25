# iOS 历史构建归档 2026-12-21

本批使用 NAS 导出 `192.168.1.16:/volume2/2`，相对目录为 `wwp-working/native-app-archives/20261221-ios-builds`。本机恢复索引为 [ios-archive-20261221.sha256](ios-archive-20261221.sha256)，NAS 同目录的 SHA256SUMS 内容相同。索引 SHA-256 为 `fdc098b22fef0cc9614221149586a0dff08c3def7a8f9c542332a9fdd845559b`。

覆盖 449–467 和 469–490 共 41 个已完成的 iOS Release 构建。468 未找到 signed468/SHA256SUMS，未纳入。每包只含相对于 .local-data 的 apple/WWP-iOS-版本-编号/build 目录，共 16,008 个条目，文件内容 6,125,544,739 字节，压缩包总计 2,450,617,132 字节。原始字节数不代表实际可释放的 APFS 空间。保留各版本冻结源码、交付 ZIP 和 IPA、签名副本、独立验证日志、421 与 426 实机基线、510 回退和 511 当前工作集。

## 恢复一个版本

在 macOS 用 mount 确认导出和挂载路径，检查 df -h。Windows 使用已核对为同一 NAS 目录的共享路径。按构建号在本机索引中查找对应的 .tar.gz 和 .tar.json，在 macOS 使用 shasum -a 256，在 Windows 使用 Get-FileHash -Algorithm SHA256，分别对照索引。每份 JSON 的 files 保存逐文件 SHA-256，目录值为 null，packages 记录与构建配套的本地交付件摘要。

使用 tar -xzf 将选中的归档提取到新建的空目录。按 JSON 校验内容，在 Mac 上检查 WWP.app/Info.plist 版本、程序执行权限和签名前的来源摘要。只恢复需要的目录，避免覆盖本机原件。压缩包包含历史 Xcode 绝对路径与缓存，重新编译时从保留的源码包开始。签名和安装仍需 macOS 与 Xcode。

## 后续构建

tools/archive-ios-builds.py 接收外部目标目录和逐个列出的构建号。校验签名目录及 delivery 内交付件、构建版本、归档内所有条目并保存索引，不执行清理。中断后已完成的包会复核，未完成的 .partial 需先单独保留再重试。归档目录限内部使用。

snapshot-ios.py 使用每次独立的临时 DerivedData，退出时仅保留该次构建的 Build/Products 和 Logs。511 版隔离重建中，build 目录由 152,022,883 字节降至 40,870,798 字节。保留 .local-data/apple/compact-final-511.log、compact-tests-final.log、archive-20261221.log。原有构建及交付包未被测试重建覆盖。

## 恢复实测

449 版通过网络读取归档，在本机 APFS 新建的隔离目录用 Python 3.12 tarfile 的 data 过滤器解压。392 个条目的路径和文件摘要完全一致，应用版本为 449，执行权限存在。直接在 NAS 上解压的首次试验未通过目录清单全等检查，差异原因未定位。优先在本机 APFS 暂存并核验。尚未授权清理历史原件，本批没有释放本机副本。

复测已定位目录差异。tools/check-ios-restore.py 对照本机索引校验后在 NAS 解压 449，392 个清单条目全部一致，另有 391 个带 AppleDouble 文件头且存在对应原件的元数据文件。缺失、内容变化和其他意外文件均为零，版本及执行权限通过。490 在 APFS 验证 390 个条目全部一致。保留 .local-data/apple/restore449-nas.log 与 restore490-apfs.log。tools/test_ios_restore.py 五项测试通过。未删除历史原件。

## 2026-12-21 紧急清理后续

以上“未删除历史原件”描述本批最初归档时的状态。用户随后授权紧急整理：经当前身份、占用检查和新的完整 NAS 验收后，历史 Products、App/IPA 副本按精确清单释放；可重建的历史编译缓存另行清理。冻结源码、源码 ZIP、日志、验证记录及当前/回退/实机基线保留。最初的 41 份 NAS 归档与索引未改动。

当前权威处置及取回入口见 [紧急归档记录](storage-archive-20261221-urgent.md)，后续开发遵循 [项目存储规则](native-storage.md)。不要根据旧归档脚本的本地目录假设重跑清理，先查看最新索引。
