# 涟读 · Ripple Reader for HarmonyOS

ArkTS + ArkUI 原生 RSS / Atom 阅读器，采用柔和彩色背景、薄雾玻璃卡片和悬浮导航，支持用户自带密钥的 AI 逐段翻译与总结。

> **非官方独立客户端 / v0.1.0 首版。** 本项目参考 [Folo BYOK 发布说明](https://github.com/renzhuhuai/folo-byok-releases) 的功能需求，独立实现原生界面和阅读逻辑，不是 Folo 官方产品。没有复用或反编译其 APK，也未接入 Folo 账号、付费权益或云端 API。

## 首版功能

- 原生阅读 / 订阅 / 收藏 / 设置四个界面，无 WebView 外壳。
- 添加 HTTPS RSS 2.0、Atom、RDF 订阅；刷新时保留阅读状态与收藏。
- 搜索标题、订阅名和正文；仅未读筛选；按订阅查看文章。
- 正文纯文本安全呈现，支持 CDATA、HTML 段落、换行和 XML 实体；不执行文章脚本。
- 正文、收藏、已读状态、摘要与译文保存在应用本地，已获取内容可离线阅读。
- OpenAI 兼容接口：自定义 HTTPS Base URL、读取模型列表、翻译 / 总结分别设置模型。
- 原文与译文按段落交替展示；仅在手动触发时发送正文，不自动消费 Token。
- API Key 保存在 HarmonyOS 系统安全资产库，不能使用时明确失败，无明文降级。
- 深色模式、正文字号、降低透明度；示例模式与实际书库隔离。

## 开发与运行

项目构建配置使用 **SDK 26.0.0**，与已验证的 CI 工具链对应；当前兼容版本也设为 26.0.0，因此不能宣称兼容旧系统。将兼容版本降低前，需要给 `maxRedirects` 等 API 23+ 功能增加兼容分支并重新验证。

1. 使用安装了对应 HarmonyOS SDK 的 DevEco Studio 打开此仓库。
2. 执行项目同步 / `ohpm install --all`。
3. 在 Signing Configs 中使用自己的华为开发者身份自动签名。
4. 连接匹配系统版本的鸿蒙设备或模拟器，运行 `entry`。

命令行环境已配置 SDK / Hvigor 时：

```sh
ohpm install --all
hvigorw assembleHap --mode module -p product=default -p buildMode=debug --no-daemon
```

仓库不包含证书、签名配置或密钥。GitHub Actions 构建产物为 **unsigned HAP**，需由开发者签名后安装；编译通过不等于真机验收通过。

## 本地核心测试

```sh
npm ci --ignore-scripts
npm run validate
```

纯核心 `.ets` 在本地按 TypeScript strict 检查并运行 Node 测试；这不能代替原生 ArkTS 编译。原生编译由独立 `Build native HAP` 工作流完成。

## 使用 BYOK

在「设置」中填写兼容服务的 Base URL，例如 `https://api.example.com/v1`。Key 点击「安全保存 Key」单独保存，翻译模型、总结模型与目标语言点击「保存模型设置」保存。支持先读取模型列表，再点击模型分别指定用途。

阅读文章时点击「AI 总结」或「逐段翻译」，会把该文内容发送给配置的服务，费用、模型权限、数据保留方式由该服务决定。应用不内置可用 Key、代理后端或免费额度。模型 ID 由你选择，不假设某一厂商当前可用型号。

## 已知边界

- 没有 Folo 登录 / 同步、订阅发现、OPML 导入导出、后台刷新、推送、视频 / 播客播放与图文排版；后续规划见 [实施计划](docs/PLAN.md)。
- 仅接受 HTTPS；请求不跟随重定向，需填写最终订阅地址，避免凭据被转发。
- 文章以段落文字呈现；不会加载正文图片、执行脚本或解析远程网页全文。订阅仅提供摘要时可用系统浏览器打开原文。
- 书库上限 2 MiB / 200 订阅 / 2000 文章；刷新合并通常保留最近 1200 篇，收藏不会自动淘汰。达到容量上限会明确报错，未确认持久化的变化不冒充保存成功。
- 逐段翻译采用串行请求；长文超限时提示失败，不静默截断成不完整译文。不支持流式输出和后台任务。
- 液态玻璃采用 ArkUI 官方背景模糊、半透明叠层、细边框和阴影实现；没有宣称使用某系统专有的物理折射渲染。
- 当前验证状态与设备验收清单见 [验证记录](docs/VALIDATION.md)；与 Folo BYOK 的逐项对照见 [功能对照](docs/FEATURE_PARITY.md)。

## 架构与开源

核心解析、URL 校验、合并与 AI 协议位于 `entry/src/main/ets/core`，系统网络、持久化与安全资产位于 `services`，ArkUI 界面位于 `pages` / `components`。具体设计见 [架构文档](docs/ARCHITECTURE.md)。

本项目以 AGPL-3.0-only 发布，许可证全文见 [LICENSE](LICENSE)。上游 Folo 名称与标志属于各自权利人，本项目使用自行绘制的涟读图标，不主张官方关系。来源与技术依据见 [参考资料](docs/REFERENCES.md)。
