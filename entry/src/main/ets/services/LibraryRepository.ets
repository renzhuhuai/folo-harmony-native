import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { util } from '@kit.ArkTS';
import { Feed, Article, AiSettings, ReaderSettings, Snapshot, createDefaultSnapshot } from '../models/Models';
import { normalizeFeedUrl, normalizeAiBaseUrl } from '../core/Urls';
import { ServiceError } from './ServiceError';

const STORE_NAME: string = 'ripple_library_v1';
const SNAPSHOT_KEY: string = 'snapshot';
const MAX_CACHE_BYTES: number = 2 * 1024 * 1024;

function invalid(): void {
  throw new ServiceError('CACHE_SCHEMA', '本地书库数据格式异常；原始数据已保留，请先恢复或导出数据。');
}

function text(value: string, max: number, required: boolean = false): string {
  if (typeof value !== 'string' || value.length > max || (required && value.trim().length === 0)) {
    invalid();
  }
  return value;
}

function strings(values: string[], maxItems: number, maxLength: number): string[] {
  if (!Array.isArray(values) || values.length > maxItems) {
    invalid();
  }
  const result: string[] = [];
  for (let i: number = 0; i < values.length; i++) {
    result.push(text(values[i], maxLength));
  }
  return result;
}

function checkedFeed(feed: Feed): Feed {
  if (feed === null || typeof feed !== 'object') {
    invalid();
  }
  const address: string = text(feed.url, 8192, true);
  normalizeFeedUrl(address);
  return {
    id: text(feed.id, 512, true), url: address,
    title: text(feed.title, 4096, true), color: text(feed.color, 64, true)
  };
}

function checkedArticle(article: Article): Article {
  if (article === null || typeof article !== 'object' ||
    typeof article.publishedAt !== 'number' || !Number.isFinite(article.publishedAt) ||
    article.publishedAt < -8640000000000000 || article.publishedAt > 8640000000000000 ||
    typeof article.read !== 'boolean' || typeof article.starred !== 'boolean') {
    invalid();
  }
  const paragraphs: string[] = strings(article.paragraphs, 512, 262144);
  const translations: string[] = strings(article.translations, 512, 262144);
  if (translations.length !== 0 && translations.length !== paragraphs.length) {
    invalid();
  }
  return {
    id: text(article.id, 512, true), feedId: text(article.feedId, 512, true),
    feedTitle: text(article.feedTitle, 4096), title: text(article.title, 8192, true),
    url: text(article.url, 8192), author: text(article.author, 4096),
    publishedAt: article.publishedAt, paragraphs: paragraphs,
    read: article.read, starred: article.starred, translations: translations,
    summary: text(article.summary, 65536)
  };
}

function checkedAi(ai: AiSettings): AiSettings {
  if (ai === null || typeof ai !== 'object') {
    invalid();
  }
  const base: string = text(ai.baseUrl, 8192, true);
  normalizeAiBaseUrl(base);
  return {
    baseUrl: base, translationModel: text(ai.translationModel, 256),
    summaryModel: text(ai.summaryModel, 256), targetLanguage: text(ai.targetLanguage, 80, true)
  };
}

function checkedReader(reader: ReaderSettings): ReaderSettings {
  if (reader === null || typeof reader !== 'object' ||
    typeof reader.darkMode !== 'boolean' || typeof reader.reduceTransparency !== 'boolean' ||
    typeof reader.fontSize !== 'number' || !Number.isFinite(reader.fontSize) ||
    reader.fontSize < 12 || reader.fontSize > 36) {
    invalid();
  }
  return { darkMode: reader.darkMode, reduceTransparency: reader.reduceTransparency, fontSize: reader.fontSize };
}

// Copy each declared field. Undeclared JSON properties (including credentials)
// never enter the application's live model or a subsequent persisted snapshot.
function checkedSnapshot(snapshot: Snapshot): Snapshot {
  if (snapshot === null || typeof snapshot !== 'object' || snapshot.version !== 1 ||
    !Array.isArray(snapshot.feeds) || snapshot.feeds.length > 200 ||
    !Array.isArray(snapshot.articles) || snapshot.articles.length > 2000) {
    invalid();
  }
  const feeds: Feed[] = [];
  const articles: Article[] = [];
  const feedIds: Set<string> = new Set();
  const articleIds: Set<string> = new Set();
  for (let i: number = 0; i < snapshot.feeds.length; i++) {
    const feed: Feed = checkedFeed(snapshot.feeds[i]);
    if (feedIds.has(feed.id)) {
      invalid();
    }
    feedIds.add(feed.id);
    feeds.push(feed);
  }
  for (let i: number = 0; i < snapshot.articles.length; i++) {
    const article: Article = checkedArticle(snapshot.articles[i]);
    if (articleIds.has(article.id) || (!feedIds.has(article.feedId) && !article.starred)) {
      invalid();
    }
    articleIds.add(article.id);
    articles.push(article);
  }
  return {
    version: 1, feeds: feeds, articles: articles,
    ai: checkedAi(snapshot.ai), reader: checkedReader(snapshot.reader)
  };
}

function deserialize(raw: string): Snapshot {
  try {
    if (raw.length > MAX_CACHE_BYTES || new util.TextEncoder().encodeInto(raw).byteLength > MAX_CACHE_BYTES) {
      invalid();
    }
    const parsed: Snapshot = JSON.parse(raw) as Snapshot;
    return checkedSnapshot(parsed);
  } catch (_) {
    throw new ServiceError('CACHE_CORRUPT', '本地书库损坏或版本不受支持；原始数据已保留，暂停保存以避免覆盖。');
  }
}

export class LibraryRepository {
  private context: common.Context;
  private static pending: Promise<void> = Promise.resolve();
  private static corrupt: boolean = false;

  constructor(context: common.Context) {
    this.context = context;
  }

  async load(): Promise<Snapshot> {
    const operation: Promise<Snapshot> = LibraryRepository.pending.then(() => this.loadStored());
    LibraryRepository.pending = operation.then(() => {}, () => {});
    return operation;
  }

  async save(snapshot: Snapshot): Promise<void> {
    let raw: string;
    try {
      // Capture a detached, validated snapshot before joining the async queue.
      raw = JSON.stringify(checkedSnapshot(snapshot));
    } catch (_) {
      throw new ServiceError('SAVE_SCHEMA', '书库数据不符合保存要求，本次更改未写入。');
    }
    if (new util.TextEncoder().encodeInto(raw).byteLength > MAX_CACHE_BYTES) {
      throw new ServiceError('CACHE_LIMIT', '书库超过 2 MiB，未保存；请清理不需要的文章后重试，收藏不会自动删除。');
    }
    const operation: Promise<void> = LibraryRepository.pending.then(() => this.saveStored(raw));
    LibraryRepository.pending = operation.then(() => {}, () => {});
    return operation;
  }

  private async openStore(): Promise<preferences.Preferences> {
    try {
      return await preferences.getPreferences(this.context, { name: STORE_NAME });
    } catch (_) {
      throw new ServiceError('STORE_OPEN', '无法打开本地书库，请稍后重试。');
    }
  }

  private async readExisting(store: preferences.Preferences): Promise<Snapshot> {
    try {
      if (!(await store.has(SNAPSHOT_KEY))) {
        return createDefaultSnapshot();
      }
      const value: preferences.ValueType = await store.get(SNAPSHOT_KEY, '');
      if (typeof value !== 'string') {
        LibraryRepository.corrupt = true;
        invalid();
      }
      try {
        return deserialize(value as string);
      } catch (error) {
        LibraryRepository.corrupt = true;
        throw error as Error;
      }
    } catch (error) {
      if (error instanceof ServiceError) {
        throw error;
      }
      throw new ServiceError('STORE_READ', '无法读取本地书库，原始数据未改动。');
    }
  }

  private async loadStored(): Promise<Snapshot> {
    const store: preferences.Preferences = await this.openStore();
    return await this.readExisting(store);
  }

  private async saveStored(raw: string): Promise<void> {
    if (LibraryRepository.corrupt) {
      throw new ServiceError('CACHE_CORRUPT', '本地书库异常，保存已暂停；请先恢复原始数据。');
    }
    const store: preferences.Preferences = await this.openStore();
    // Also protects callers that try saving before their first load.
    await this.readExisting(store);
    // API 26 documents 16 MiB. Fail explicitly on older native implementations.
    if (new util.TextEncoder().encodeInto(raw).byteLength > preferences.MAX_VALUE_LENGTH) {
      throw new ServiceError('STORE_LIMIT', '系统首选项容量不足，本次书库未写入；请更新系统后重试。');
    }
    try {
      await store.put(SNAPSHOT_KEY, raw);
      await store.flush();
    } catch (_) {
      throw new ServiceError('STORE_WRITE', '书库未能确认写入磁盘，请稍后重试；当前更改可能尚未持久保存。');
    }
  }
}
