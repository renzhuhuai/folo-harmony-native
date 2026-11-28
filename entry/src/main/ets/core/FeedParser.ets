import { Article, Feed, ParsedFeed } from '../models/Models';
import { decodeEntities, htmlToParagraphs } from './Content';
import { requireHttpsUrl, resolveHttpUrl } from './Urls';

// Hard limits prevent untrusted feeds from allocating unbounded trees or article bodies.
const MAX_FEED_LENGTH: number = 2097152;
const MAX_ENTRY_LENGTH: number = 262144;
const MAX_ENTRIES: number = 500;
const MAX_NODES: number = 30000;
const MAX_DEPTH: number = 64;
const MAX_TAG_LENGTH: number = 8192;

class XmlAttribute {
  name: string = '';
  value: string = '';
}

class XmlNode {
  name: string = '';
  contentStart: number = 0;
  contentEnd: number = 0;
  base: string = '';
  attributes: XmlAttribute[] = [];
  children: XmlNode[] = [];
}

function localName(name: string): string {
  const colon = name.indexOf(':');
  return colon < 0 ? name : name.slice(colon + 1);
}

function attribute(node: XmlNode, name: string): string {
  for (let index = 0; index < node.attributes.length; index++) {
    if (node.attributes[index].name === name) {
      return node.attributes[index].value;
    }
  }
  return '';
}

function parseTag(raw: string): XmlNode {
  const match = /^([A-Za-z_][A-Za-z0-9_.:-]*)/.exec(raw);
  if (match === null) {
    throw new Error('Malformed XML tag');
  }
  const node = new XmlNode();
  node.name = match[1].toLowerCase();
  let cursor = match[0].length;
  while (cursor < raw.length) {
    const rest = raw.slice(cursor);
    if (/^\s*\/?\s*$/.test(rest)) {
      break;
    }
    const next = /^\s+([A-Za-z_][A-Za-z0-9_.:-]*)\s*=\s*(["'])([\s\S]*?)\2/.exec(rest);
    if (next === null || node.attributes.length >= 64) {
      throw new Error('Malformed XML attributes');
    }
    const item = new XmlAttribute();
    item.name = next[1].toLowerCase();
    item.value = decodeEntities(next[3]);
    if (next[3].indexOf('<') >= 0) {
      throw new Error('Malformed XML attribute value');
    }
    for (let index = 0; index < node.attributes.length; index++) {
      if (node.attributes[index].name === item.name) {
        throw new Error('Duplicate XML attribute');
      }
    }
    node.attributes.push(item);
    cursor += next[0].length;
  }
  return node;
}

function safeResolve(value: string, base: string): string {
  if (value.trim().length === 0) {
    return '';
  }
  try {
    return resolveHttpUrl(value.trim(), base);
  } catch (_error) {
    return '';
  }
}

function scanXml(xml: string, base: string): XmlNode {
  const document = new XmlNode();
  document.base = base;
  const stack: XmlNode[] = [document];
  let cursor = 0;
  let count = 0;
  while (cursor < xml.length) {
    const start = xml.indexOf('<', cursor);
    if (start < 0) {
      if (stack.length === 1 && xml.slice(cursor).trim().length > 0) {
        throw new Error('Text outside XML root');
      }
      break;
    }
    if (stack.length === 1 && xml.slice(cursor, start).replace(/\uFEFF/g, '').trim().length > 0) {
      throw new Error('Text outside XML root');
    }
    if (xml.startsWith('<!--', start)) {
      const end = xml.indexOf('-->', start + 4);
      if (end < 0) {
        throw new Error('Unclosed XML comment');
      }
      cursor = end + 3;
      continue;
    }
    if (xml.startsWith('<![CDATA[', start)) {
      const end = xml.indexOf(']]>', start + 9);
      if (end < 0 || stack.length === 1) {
        throw new Error('Invalid XML CDATA');
      }
      cursor = end + 3;
      continue;
    }
    if (xml.startsWith('<?', start)) {
      const end = xml.indexOf('?>', start + 2);
      if (end < 0 || end - start > MAX_TAG_LENGTH) {
        throw new Error('Invalid XML processing instruction');
      }
      cursor = end + 2;
      continue;
    }
    if (xml.startsWith('<!', start)) {
      throw new Error('XML declarations and DTDs are not supported');
    }
    let end = start + 1;
    let quote = '';
    for (; end < xml.length && end - start <= MAX_TAG_LENGTH; end++) {
      const character = xml.charAt(end);
      if (quote.length > 0) {
        if (character === quote) {
          quote = '';
        }
      } else if (character === '"' || character === "'") {
        quote = character;
      } else if (character === '>') {
        break;
      }
    }
    if (end >= xml.length || end - start > MAX_TAG_LENGTH) {
      throw new Error('Unclosed or oversized XML tag');
    }
    const raw = xml.slice(start + 1, end);
    if (raw.startsWith('/')) {
      const close = /^\/([A-Za-z_][A-Za-z0-9_.:-]*)\s*$/.exec(raw);
      if (close === null || stack.length <= 1 || stack[stack.length - 1].name !== close[1].toLowerCase()) {
        throw new Error('Mismatched XML closing tag');
      }
      stack[stack.length - 1].contentEnd = start;
      stack.pop();
    } else {
      const node = parseTag(raw);
      node.contentStart = end + 1;
      node.contentEnd = end + 1;
      const parent = stack[stack.length - 1];
      node.base = parent.base;
      const xmlBase = attribute(node, 'xml:base');
      if (xmlBase.length > 0) {
        node.base = safeResolve(xmlBase, parent.base);
      }
      parent.children.push(node);
      count++;
      if (count > MAX_NODES || stack.length >= MAX_DEPTH) {
        throw new Error('Feed XML exceeds structural limits');
      }
      if (!/\/\s*$/.test(raw)) {
        stack.push(node);
      }
    }
    cursor = end + 1;
  }
  if (stack.length !== 1 || document.children.length !== 1) {
    throw new Error('Feed XML must contain one complete root');
  }
  return document.children[0];
}

function child(node: XmlNode, name: string): XmlNode | null {
  for (let index = 0; index < node.children.length; index++) {
    if (localName(node.children[index].name) === name) {
      return node.children[index];
    }
  }
  return null;
}

function payload(xml: string, node: XmlNode | null): string {
  if (node === null || node.contentEnd - node.contentStart > MAX_ENTRY_LENGTH) {
    return '';
  }
  let raw = xml.slice(node.contentStart, node.contentEnd);
  raw = raw.replace(/<!--[\s\S]*?-->/g, '').replace(/<\?[\s\S]*?\?>/g, '');
  if (raw.indexOf('<![CDATA[') >= 0) {
    return raw.replace(/<!\[CDATA\[([\s\S]*?)\]\]>/g, (_whole: string, content: string): string => content);
  }
  // XML escaped HTML needs one XML decoding pass before HTML text conversion.
  return decodeEntities(raw);
}

function plain(xml: string, node: XmlNode | null): string {
  return htmlToParagraphs(payload(xml, node)).join(' ').trim();
}

function stableId(feedId: string, identity: string): string {
  // Two independent 32-bit hashes keep identifiers short and stable across refreshes.
  const value = feedId.length.toString() + ':' + feedId + ':' + identity;
  let first = 2166136261;
  let second = 5381;
  for (let index = 0; index < value.length; index++) {
    const code = value.charCodeAt(index);
    first = Math.imul(first ^ code, 16777619) >>> 0;
    second = (Math.imul(second, 33) ^ code) >>> 0;
  }
  return feedId + ':' + first.toString(16) + second.toString(16);
}

function entryLink(xml: string, node: XmlNode, atom: boolean): string {
  if (atom) {
    for (let index = 0; index < node.children.length; index++) {
      const link = node.children[index];
      if (localName(link.name) === 'link') {
        const relation = attribute(link, 'rel').toLowerCase();
        if (relation === '' || relation === 'alternate') {
          const resolved = safeResolve(attribute(link, 'href'), link.base);
          if (resolved.length > 0) {
            return resolved;
          }
        }
      }
    }
    return '';
  }
  const link = child(node, 'link');
  if (link !== null) {
    const resolved = safeResolve(plain(xml, link), link.base);
    if (resolved.length > 0) {
      return resolved;
    }
  }
  const guid = child(node, 'guid');
  if (guid !== null && attribute(guid, 'ispermalink').toLowerCase() !== 'false') {
    return safeResolve(plain(xml, guid), guid.base);
  }
  return safeResolve(attribute(node, 'rdf:about'), node.base);
}

function articleFromEntry(xml: string, node: XmlNode, feed: Feed, title: string, atom: boolean): Article {
  const url = entryLink(xml, node, atom);
  let content = child(node, 'encoded');
  if (content === null) {
    content = child(node, atom ? 'content' : 'description');
  }
  if (content === null || payload(xml, content).trim().length === 0) {
    content = child(node, atom ? 'summary' : 'summary');
  }
  const paragraphs = htmlToParagraphs(payload(xml, content));
  const articleTitle = plain(xml, child(node, 'title')) || '未命名文章';
  let author = child(node, 'author');
  if (author !== null && atom) {
    const authorName = child(author, 'name');
    if (authorName !== null) {
      author = authorName;
    }
  }
  if (author === null) {
    author = child(node, 'creator');
  }
  let date = child(node, atom ? 'published' : 'pubdate');
  if (date === null) {
    date = child(node, atom ? 'updated' : 'date');
  }
  const parsedDate = Date.parse(plain(xml, date));
  const publishedAt = Number.isFinite(parsedDate) ? parsedDate : 0;
  let identity = plain(xml, child(node, atom ? 'id' : 'guid'));
  if (identity.length === 0) {
    identity = attribute(node, 'rdf:about');
  }
  if (identity.length === 0) {
    identity = url;
  }
  if (identity.length === 0) {
    identity = articleTitle + '\n' + publishedAt.toString() + '\n' + paragraphs.join('\n');
  }
  return {
    id: stableId(feed.id, identity),
    feedId: feed.id,
    feedTitle: title,
    title: articleTitle,
    url: url,
    author: plain(xml, author),
    publishedAt: publishedAt,
    paragraphs: paragraphs,
    read: false,
    starred: false,
    translations: [],
    summary: ''
  };
}

export function parseFeed(xml: string, feed: Feed): ParsedFeed {
  if (xml.length === 0 || xml.length > MAX_FEED_LENGTH) {
    throw new Error('Feed is empty or exceeds the 2 MiB text limit');
  }
  if (/<!\s*(?:DOCTYPE|ENTITY)\b/i.test(xml)) {
    throw new Error('DOCTYPE and entity declarations are forbidden');
  }
  const root = scanXml(xml, requireHttpsUrl(feed.url));
  const rootName = localName(root.name);
  const atom = rootName === 'feed';
  if (!atom && rootName !== 'rss' && rootName !== 'rdf') {
    throw new Error('Unsupported feed format: expected RSS, Atom, or RDF');
  }
  let metadata = root;
  if (!atom) {
    const channel = child(root, 'channel');
    if (channel === null) {
      throw new Error('RSS/RDF feed is missing its channel');
    }
    metadata = channel;
  }
  const title = plain(xml, child(metadata, 'title')) || feed.title;
  const container = rootName === 'rss' ? metadata : root;
  const articles: Article[] = [];
  let seenEntries = 0;
  for (let index = 0; index < container.children.length; index++) {
    const node = container.children[index];
    if (localName(node.name) !== (atom ? 'entry' : 'item')) {
      continue;
    }
    seenEntries++;
    if (seenEntries > MAX_ENTRIES) {
      break;
    }
    if (node.contentEnd - node.contentStart > MAX_ENTRY_LENGTH) {
      continue;
    }
    const article = articleFromEntry(xml, node, feed, title, atom);
    let duplicate = false;
    for (let existing = 0; existing < articles.length; existing++) {
      if (articles[existing].id === article.id) {
        duplicate = true;
        break;
      }
    }
    if (!duplicate) {
      articles.push(article);
    }
  }
  return { title: title, articles: articles };
}
