export interface Feed {
  id: string;
  url: string;
  title: string;
  color: string;
}

export interface Article {
  id: string;
  feedId: string;
  feedTitle: string;
  title: string;
  url: string;
  author: string;
  publishedAt: number;
  paragraphs: string[];
  read: boolean;
  starred: boolean;
  translations: string[];
  summary: string;
}

export interface AiSettings {
  baseUrl: string;
  translationModel: string;
  summaryModel: string;
  targetLanguage: string;
}

export interface ReaderSettings {
  darkMode: boolean;
  reduceTransparency: boolean;
  fontSize: number;
}

export interface Snapshot {
  version: number;
  feeds: Feed[];
  articles: Article[];
  ai: AiSettings;
  reader: ReaderSettings;
}

export interface ParsedFeed {
  title: string;
  articles: Article[];
}

export function createDefaultSnapshot(): Snapshot {
  return {
    version: 1,
    feeds: [],
    articles: [],
    ai: {
      baseUrl: 'https://api.openai.com/v1',
      translationModel: '',
      summaryModel: '',
      targetLanguage: '简体中文'
    },
    reader: { darkMode: false, reduceTransparency: false, fontSize: 18 }
  };
}

export function createDemoSnapshot(): Snapshot {
  const snapshot = createDefaultSnapshot();
  snapshot.feeds.push({
    id: 'demo-ripple',
    url: 'https://example.com/ripple-demo.xml',
    title: '涟读演示 · 本地示例',
    color: '#5B8F91'
  });
  snapshot.articles.push({
    id: 'demo-ripple-welcome',
    feedId: 'demo-ripple',
    feedTitle: '涟读演示 · 本地示例',
    title: '欢迎来到涟读（演示文章）',
    url: 'https://example.com/ripple-demo',
    author: '涟读 · 示例内容',
    publishedAt: 0,
    paragraphs: [
      '这是一篇随应用提供的本地演示文章，不是真实订阅源抓取的新闻。',
      '添加 HTTPS RSS 或 Atom 订阅源后，你可以阅读、收藏文章，并使用自己配置的模型进行翻译和摘要。',
      '演示不会连接任何 AI 服务。请在设置中填写兼容 OpenAI 的服务地址、模型和你自己的密钥后，再主动发起 AI 请求。'
    ],
    read: false,
    starred: false,
    translations: [],
    summary: ''
  });
  return snapshot;
}
