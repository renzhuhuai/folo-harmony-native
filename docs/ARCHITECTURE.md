# 架构与设计

## 数据流

ArkUI Index 页面持有 Snapshot，调用 LibraryRepository 载入本地书库。订阅操作经过 URL 校验 → HttpClient HTTPS 请求 → FeedParser → mergeArticles → 保存快照 → 更新页面。明确确认保存成功后才用新状态替换当前页面，避免把失败操作显示成已持久保存。

AI 操作从安全资产库取 Key，向用户配置的 HTTPS 服务发送 OpenAI 兼容请求。逐段翻译串行执行，完整成功后才写入译文数组，确保原文 / 译文索引一一对应。正文内容变化时失效旧摘要和译文。

## 目录分工

- `models`：数据结构、空书库、明确标注的演示数据。
- `core`：无平台依赖的解析、实体处理、URL 规则、文章合并、搜索与 AI 协议。
- `services`：网络、安全资产与持久化；所有平台能力集中在此层。
- `components`：玻璃材质配色。
- `pages/Index.ets`：首版四个主入口及原生阅读页。
- `entryability`：Stage UIAbility 入口。

首版为减少跨组件状态同步问题，使用一个根页面和局部 Builder；后续扩大功能时再分离 ViewModel、ReaderPage 和 SettingsPage，避免在验证前引入复杂状态框架。

## 液态玻璃视觉

使用 ArkUI `backgroundBlurStyle(BlurStyle.COMPONENT_THIN)`；透明表面、细浅色边界、柔阴影、静态柔色背景形成层次。顶部保留系统安全区域，底部导航最大宽度限制避免平板拉长。文章正文保持高对比度，不叠加持续动画。

降低透明度后使用实色表面并禁用材质模糊及背景模糊。深色主题由本地设置明确选择。效果是原生材质模拟，不包含特定厂商专有折射算法，也不声称已通过性能基准测试。

## 数据与安全

- Snapshot 中没有 API Key 字段；写入时只复制声明过的字段。
- Key 由系统 Asset Store 保管；读取失败不会降级明文保存。
- HTTPS URL 拒绝用户名、密码与控制字符，AI 地址拒绝 query / fragment。
- HTTP 请求禁止自动跳转，防止 Bearer 转发；不记录请求头、正文和密钥。
- XML 不支持 DOCTYPE / ENTITY，限定大小、条数和嵌套深度。
- 正文作为 Text 段落渲染，不执行 HTML、JavaScript 或远程图片。
- 本地内容受应用沙箱隔离，但正文缓存本身没有额外加密；卸载可能丢失本地数据。
- 收藏永不自动淘汰；移除订阅时保留该源的收藏。容量上限错误明确告知用户。
- 文件 / 偏好持久化异常保护原数据，不自动重置损坏快照。

## 外部依赖与边界

原生应用没有第三方运行时 npm 依赖。TypeScript 仅用于开发机核心测试。HarmonyOS 编译依赖 SDK / Hvigor；CI 使用第三方公开工具链容器，版本固定 tag，但未固定 digest，正式供应链发布前应自行构建并锁定镜像。

不包含后台代理和服务器。网络源、模型端点的可达性和收费由提供方决定。首版不提供 Folo 登录，避免未经验证地处理用户账号会话。
