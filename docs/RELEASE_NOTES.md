# 涟读 v0.1.0-alpha.1

ArkTS / ArkUI 原生 RSS 读者首版，参考 Folo BYOK 的自选模型阅读体验，独立实现，非官方客户端。详细对照见 [功能对照文档](https://github.com/renzhuhuai/folo-harmony-native/blob/main/docs/FEATURE_PARITY.md)。

## 包含

- 玻璃卡片与悬浮导航、柔色背景、原生段落阅读页。
- HTTPS RSS / Atom / RDF、未读与搜索、收藏、离线正文。
- OpenAI 兼容服务的自定义 HTTPS Base URL 和 API Key；Key 保存在 HarmonyOS 系统安全资产库。
- 从 `/models` 读取模型列表，并分别选择翻译模型和总结模型；也支持手动填写模型 ID。翻译与总结共用同一个服务地址和 API Key。
- 原文 / 译文逐段交替、AI 摘要缓存、深色与降低透明度。
- 明确隔离的本地演示模式；文章列表每批 40 篇加载。

## 验证

- 核心 strict TypeScript 检查与 42 项核心 / 页面状态测试通过。
- 网络 / 资产 / 持久化模拟行为测试通过。
- 本次 GitHub Actions 以提交 `efd2462` 成功编译 ArkTS 并上传未签名 HAP：[Build native HAP](https://github.com/renzhuhuai/folo-harmony-native/actions/runs/46825554065)。
- 使用 hnrss.org/frontpage 和阮一峰 Atom 真实 HTTPS 返回内容进行解析冒烟测试，分别读取到 20 篇 / 3 篇文章（2026-11-28，远端内容会变化）。此测试使用 Node 网络与相同核心解析器，不代表设备网络测试。

## 安装前必读

本 Release 附件为 `ripple-reader-v0.1.0-alpha.1-unsigned.hap`，是 **未签名开发包**，普通鸿蒙设备不能直接安装。请用 DevEco Studio 和自己的华为开发者身份 / 设备配置签名后安装。项目兼容 SDK 配置为 26.0.0，尚未验证旧系统兼容性。

当前环境未运行鸿蒙模拟器 / 真机；玻璃视觉、帧率、系统安全资产和实际模型调用仍待设备验收。没有 Folo 账号同步、OPML、后台刷新、图文 / 播客视图。正文以安全原生文本呈现。

源码按 AGPL-3.0-only 开源，不含 API Key、华为签名证书、账号会话或后端服务。
