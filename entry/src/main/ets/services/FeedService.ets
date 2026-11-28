import { Feed, ParsedFeed } from '../models/Models';
import { parseFeed } from '../core/FeedParser';
import { normalizeFeedUrl } from '../core/Urls';
import { HttpClient, MAX_RESPONSE_BYTES } from './HttpClient';
import { util } from '@kit.ArkTS';
import { ServiceError } from './ServiceError';

export class FeedService {
  private client: HttpClient = new HttpClient();

  async fetch(feed: Feed): Promise<ParsedFeed> {
    let address: string;
    try {
      address = normalizeFeedUrl(feed.url);
    } catch (_) {
      throw new ServiceError('FEED_URL', '订阅网址无效，请填写有效的 HTTPS RSS 或 Atom 地址。');
    }
    const xml: string = await this.client.request(address, 'GET');
    if (new util.TextEncoder().encodeInto(xml).byteLength > MAX_RESPONSE_BYTES) {
      throw new ServiceError('FEED_LIMIT', '订阅内容超过 2 MiB 限制。');
    }
    try {
      return parseFeed(xml, feed);
    } catch (_) {
      throw new ServiceError('FEED_PARSE', '无法解析订阅内容，请确认网址提供有效的 RSS 或 Atom。');
    }
  }
}
