# 来源与技术依据

查阅日期：2026-11-28。

- [用户提供的 Folo BYOK 发布仓库](https://github.com/renzhuhuai/folo-byok-releases)：仅发布 Android APK，无源码树与许可证元数据；功能依据为 v0.6.2-byok-8 等发布说明中的逐段双语、OpenAI 兼容 BYOK、模型列表与翻译 / 总结分别选模型。
- [Folo 上游](https://github.com/RSSNext/Folo)：项目名称仅用于描述兼容方向，本原生工程不复制其客户端实现或 APK 资源。
- [ArkUI 官方背景材质 API](https://github.com/openharmony/docs/blob/master/en/application-dev/reference/apis-arkui/arkui-ts/ts-universal-attributes-background.md)：背景模糊、COMPONENT_THIN 与背景效果。
- [HTTP 官方类型定义](https://github.com/openharmony/interface_sdk-js/blob/master/api/%40ohos.net.http.d.ts)：请求、限时、响应与 maxRedirects。禁用跳转依赖 API 23+。
- [系统资产官方接口](https://github.com/openharmony/interface_sdk-js/blob/master/api/%40ohos.security.asset.d.ts)：Key 安全保管。
- [Preferences 官方类型定义](https://github.com/openharmony/interface_sdk-js/blob/master/api/%40ohos.data.preferences.d.ts)：本地快照存储。
- [Preferences 官方参考](https://github.com/openharmony/docs/blob/master/zh-cn/application-dev/reference/apis-arkdata/js-apis-data-preferences.md)：API 26 资料中单值上限 MAX_VALUE_LENGTH 为 16 MB，本应用自限 2 MiB，并在运行时检测上限。
- [现有 HarmonyOS 构建镜像](https://github.com/renzhuhuai/folo-harmony/actions)：同一账户旧工程使用 ghcr.io/dalongzhuazi/harmonyos-ci:api26r 完成过 HAP 构建；本项目仍独立编译验证，不以旧工程成功替代本工程结果。

官方 master 文档随时间变化。正式发布应以目标 SDK 自带 `.d.ts` 和实际编译、真机行为为准。
