import test from 'node:test';
import assert from 'node:assert/strict';
import { createDefaultSnapshot, createDemoSnapshot } from '../.test-build/models/Models.js';
import { decodeEntities, htmlToParagraphs } from '../.test-build/core/Content.js';
import { requireHttpsUrl, normalizeAiBaseUrl, normalizeFeedUrl, resolveHttpUrl } from '../.test-build/core/Urls.js';
import { parseFeed } from '../.test-build/core/FeedParser.js';
import { mergeArticles, visibleArticles } from '../.test-build/core/Library.js';
import { buildChatBody, parseCompletion, parseModels, buildTranslationPrompt, buildSummaryPrompt } from '../.test-build/core/AiProtocol.js';

const feed = { id: 'source-a', url: 'https://example.com/news/feed.xml', title: 'Fallback title', color: '#123456' };
const rss = (items, title = 'Example &amp; News') => `<rss version="2.0" xmlns:content="http://purl.org/rss/1.0/modules/content/" xmlns:dc="http://purl.org/dc/elements/1.1/"><channel><title>${title}</title>${items}</channel></rss>`;
const item = (id, description = 'Body', extras = '') => `<item><guid isPermaLink="false">${id}</guid><title>Article ${id}</title><description>${description}</description>${extras}</item>`;
const article = (id, overrides = {}) => ({ id, feedId: 'source-a', feedTitle: 'News', title: `Title ${id}`, url: 'https://example.com/article', author: 'Ada', publishedAt: 10, paragraphs: ['First', 'Second'], read: false, starred: false, translations: [], summary: '', ...overrides });

test('default snapshot contains no real data or credentials and is independently allocated', () => {
  const first = createDefaultSnapshot();
  const second = createDefaultSnapshot();
  assert.deepEqual(first.feeds, []);
  assert.deepEqual(first.articles, []);
  assert.equal(first.version, 1);
  assert.deepEqual(first.ai, { baseUrl: 'https://api.openai.com/v1', translationModel: '', summaryModel: '', targetLanguage: '简体中文' });
  assert.equal(first.reader.fontSize, 18);
  first.feeds.push(feed);
  first.reader.fontSize = 30;
  assert.equal(second.feeds.length, 0);
  assert.equal(second.reader.fontSize, 18);
  assert.equal(Object.hasOwn(first.ai, 'apiKey'), false);
});

test('demo content explicitly identifies itself as local demonstration data', () => {
  const demo = createDemoSnapshot();
  assert.equal(demo.feeds.length, 1);
  assert.match(demo.feeds[0].title, /演示/);
  assert.match(demo.feeds[0].url, /^https:\/\/example\.com\//);
  assert.match(demo.articles[0].paragraphs.join(' '), /本地演示文章/);
  assert.equal(demo.articles[0].feedId, demo.feeds[0].id);
  assert.deepEqual(createDefaultSnapshot().articles, []);
});

test('entities include XML, common HTML, decimal and astral codepoints', () => {
  assert.equal(decodeEntities('&amp;&lt;&gt;&quot;&apos;&nbsp;&mdash;&hellip;'), '&<>"\' —…');
  assert.equal(decodeEntities('&#20013;&#x6587; &#128640; &#x1F600;'), '中文 🚀 😀');
  assert.equal(decodeEntities('&amp;lt;'), '&lt;');
});

test('malformed and invalid entities are safe and do not throw', () => {
  assert.equal(decodeEntities('&#0; &#xD800; &#1114112; &#x110000; &#1; &#xFFFE; &#xFFFF;'), '� � � � � � �');
  assert.equal(decodeEntities('&missing; &#xZZ; &#-1; &amp'), '&missing; &#xZZ; &#-1; &amp');
  assert.equal(decodeEntities('&#9999999999999999999999999999;'), '�');
});

test('HTML paragraphs support blocks, line breaks, blank lines and unclosed paragraphs', () => {
  assert.deepEqual(htmlToParagraphs('<p>One <b>bold</b><p>Two<br>Three<br/>Four<br />Five'), ['One bold', 'Two', 'Three', 'Four', 'Five']);
  assert.deepEqual(htmlToParagraphs('First\r\nline\r\n\r\nSecond\n \nThird'), ['First line', 'Second', 'Third']);
  assert.deepEqual(htmlToParagraphs('<div>A</div><h2>B</h2><ul><li>C</li><li>D</li></ul>'), ['A', 'B', 'C', 'D']);
});

test('HTML strips executable/non-content markup without decoding tags into markup', () => {
  assert.deepEqual(htmlToParagraphs('<!-- hidden --><script>alert(1)</script><style>x</style><noscript>No</noscript><template>No</template><p>Real &amp; &lt;literal&gt;</p>'), ['Real & <literal>']);
  assert.deepEqual(htmlToParagraphs('<script>unterminated malicious text'), []);
  assert.deepEqual(htmlToParagraphs(' <b> </b> '), []);
});

test('HTML content has bounded length and paragraph count', () => {
  assert.equal(htmlToParagraphs('<p>x</p>'.repeat(1000)).length, 512);
  assert.equal(htmlToParagraphs('x'.repeat(600000))[0].length, 524288);
});

test('HTTPS URLs canonicalize hosts, default ports and dot segments', () => {
  assert.equal(requireHttpsUrl('HTTPS://EXAMPLE.COM:443/a/../b?q=x#part'), 'https://example.com/b?q=x#part');
  assert.equal(requireHttpsUrl('https://example.com'), 'https://example.com/');
  assert.equal(requireHttpsUrl('https://example.com:8443/a'), 'https://example.com:8443/a');
  assert.equal(requireHttpsUrl('https://[2001:db8::1]:443/a'), 'https://[2001:db8::1]/a');
  assert.equal(requireHttpsUrl('https://127.0.0.1/a'), 'https://127.0.0.1/a');
  assert.equal(requireHttpsUrl('https://xn--fsqu00a.xn--0zwm56d/'), 'https://xn--fsqu00a.xn--0zwm56d/');
});

test('HTTPS validation rejects schemes, credentials, ambiguous hosts, controls and escaping', () => {
  const invalid = ['http://example.com', 'javascript:alert(1)', '//example.com', '/feed', '', ' https://example.com', 'https://example.com ', 'https://u:p@example.com', 'https://user@example.com', 'https://example.com@evil.test', 'https://%65xample.com', 'https://example.com\\@evil.test', 'https://example.com/\n', 'https://example.com/%0a', 'https://example.com/%5c', 'https://example.com/%XX', 'https://example.com:0', 'https://example.com:65536', 'https://example..com', 'https://-bad.test', 'https://256.1.1.1', 'https://127.1', 'https://0127.0.0.1', 'https://[:::1]', 'https://[12345::1]', 'https://[1:2:3]', 'https://中文.example/'];
  for (const value of invalid) assert.throws(() => requireHttpsUrl(value), undefined, value);
});

test('AI base normalization strips endpoint suffixes and rejects query or fragment', () => {
  assert.equal(normalizeAiBaseUrl('https://API.EXAMPLE.com/v1/'), 'https://api.example.com/v1');
  assert.equal(normalizeAiBaseUrl('https://api.example.com/v1/chat/completions/'), 'https://api.example.com/v1');
  assert.equal(normalizeAiBaseUrl('https://api.example.com/custom/v1/models'), 'https://api.example.com/custom/v1');
  assert.equal(normalizeAiBaseUrl('https://api.example.com'), 'https://api.example.com');
  assert.throws(() => normalizeAiBaseUrl('https://example.com/v1?key=secret'));
  assert.throws(() => normalizeAiBaseUrl('https://example.com/v1#fragment'));
  assert.throws(() => normalizeAiBaseUrl('https://user:secret@example.com/v1'));
});

test('feed normalization retains query tokens and removes fragments', () => {
  assert.equal(normalizeFeedUrl('https://EXAMPLE.com/a/../feed.xml?token=abc#section'), 'https://example.com/feed.xml?token=abc');
});

test('relative link resolution handles path, query, fragment and scheme-relative forms', () => {
  const base = 'https://example.com/news/feed.xml?old=1#old';
  assert.equal(resolveHttpUrl('../story/1', base), 'https://example.com/story/1');
  assert.equal(resolveHttpUrl('./story', base), 'https://example.com/news/story');
  assert.equal(resolveHttpUrl('/root', base), 'https://example.com/root');
  assert.equal(resolveHttpUrl('?page=2', base), 'https://example.com/news/feed.xml?page=2');
  assert.equal(resolveHttpUrl('#new', base), 'https://example.com/news/feed.xml?old=1#new');
  assert.equal(resolveHttpUrl('//cdn.example.com/a', base), 'https://cdn.example.com/a');
  assert.equal(resolveHttpUrl('%2e%2e/story', base), 'https://example.com/story');
  assert.equal(resolveHttpUrl('https://other.example/a', base), 'https://other.example/a');
  for (const unsafe of ['http://example.com', 'data:text/html,x', 'javascript:alert(1)', '//u:p@example.com/a', 'a\nb', '']) assert.throws(() => resolveHttpUrl(unsafe, base));
});

test('RSS2 parses metadata, encoded content, authors, dates and safe relative links', () => {
  const xml = rss(item('guid-one', '<![CDATA[<p>Fallback</p>]]>', '<link>../story?a=1&amp;b=2</link><dc:creator>Ada &amp; Lin</dc:creator><pubDate>Fri, 27 Nov 2026 08:00:00 GMT</pubDate><content:encoded><![CDATA[<p>First &amp; best<p>Second<br>Third\n\nFourth]]></content:encoded>'));
  const result = parseFeed(xml, feed);
  assert.equal(result.title, 'Example & News');
  assert.equal(result.articles.length, 1);
  const parsed = result.articles[0];
  assert.equal(parsed.title, 'Article guid-one');
  assert.equal(parsed.feedTitle, result.title);
  assert.equal(parsed.feedId, feed.id);
  assert.equal(parsed.author, 'Ada & Lin');
  assert.equal(parsed.url, 'https://example.com/story?a=1&b=2');
  assert.equal(parsed.publishedAt, Date.parse('2026-11-27T08:00:00Z'));
  assert.deepEqual(parsed.paragraphs, ['First & best', 'Second', 'Third', 'Fourth']);
  assert.deepEqual(parsed.translations, []);
  assert.equal(parsed.read, false);
  assert.equal(parsed.starred, false);
  assert.equal(parsed.summary, '');
});

test('RSS supports escaped HTML, numeric entities and literal title markup', () => {
  const xml = rss('<item><title>&lt;b&gt;Hello&lt;/b&gt; &#x1F30A;</title><description>&lt;p&gt;One &amp;amp; two&lt;/p&gt;&lt;p&gt;Three&lt;/p&gt;</description></item>');
  const parsed = parseFeed(xml, feed).articles[0];
  assert.equal(parsed.title, 'Hello 🌊');
  assert.deepEqual(parsed.paragraphs, ['One & two', 'Three']);
});

test('Atom namespace, single-quoted alternate links, XHTML and xml:base are supported', () => {
  const xml = `<?xml version="1.0"?><a:feed xmlns:a="http://www.w3.org/2005/Atom" xml:base="https://blog.example/posts/"><a:title type="html">&lt;b&gt;Atom&lt;/b&gt;</a:title><a:entry xml:base="2026/"><a:id>tag:example,2026:one</a:id><a:title><![CDATA[<em>Entry</em>]]></a:title><a:link rel='self' href='self.xml'/><a:link rel='enclosure' href='audio.mp3'/><a:link href='../story' rel='alternate'/><a:author><a:name>Writer</a:name></a:author><a:updated>2026-11-27T09:00:00Z</a:updated><a:content type='xhtml'><div xmlns='http://www.w3.org/1999/xhtml'><p>One</p><p>Two &amp; three</p></div></a:content></a:entry></a:feed>`;
  const result = parseFeed(xml, feed);
  assert.equal(result.title, 'Atom');
  assert.equal(result.articles[0].title, 'Entry');
  assert.equal(result.articles[0].author, 'Writer');
  assert.equal(result.articles[0].url, 'https://blog.example/posts/story');
  assert.equal(result.articles[0].publishedAt, Date.parse('2026-11-27T09:00:00Z'));
  assert.deepEqual(result.articles[0].paragraphs, ['One', 'Two & three']);
});

test('Atom skips unsafe alternate links and accepts omitted rel plus double quotes', () => {
  const xml = '<feed xmlns="http://www.w3.org/2005/Atom"><entry><title>T</title><link rel="alternate" href="javascript:alert(1)"/><link href="/safe?a=1&amp;b=2"/><summary>Summary</summary></entry></feed>';
  const parsed = parseFeed(xml, feed).articles[0];
  assert.equal(parsed.url, 'https://example.com/safe?a=1&b=2');
  assert.deepEqual(parsed.paragraphs, ['Summary']);
});

test('RDF RSS 1.0 parses root-level items and Dublin Core dates', () => {
  const xml = '<rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#" xmlns="http://purl.org/rss/1.0/" xmlns:dc="http://purl.org/dc/elements/1.1/"><channel><title>RDF News</title></channel><item rdf:about="https://example.com/rdf-item"><title>RDF article</title><dc:date>2026-11-27T10:00:00Z</dc:date><dc:creator>RDF author</dc:creator><description>Body</description></item></rdf:RDF>';
  const parsed = parseFeed(xml, feed);
  assert.equal(parsed.title, 'RDF News');
  assert.equal(parsed.articles[0].url, 'https://example.com/rdf-item');
  assert.equal(parsed.articles[0].author, 'RDF author');
  assert.equal(parsed.articles[0].publishedAt, Date.parse('2026-11-27T10:00:00Z'));
});

test('feed and article missing metadata have deterministic safe fallbacks', () => {
  const parsed = parseFeed('<rss><channel><item><pubDate>not a date</pubDate><description>Body</description><link>javascript:evil</link></item></channel></rss>', feed);
  assert.equal(parsed.title, feed.title);
  assert.equal(parsed.articles[0].title, '未命名文章');
  assert.equal(parsed.articles[0].publishedAt, 0);
  assert.equal(parsed.articles[0].url, '');
  assert.equal(parsed.articles[0].author, '');
  assert.equal(parsed.articles[0].id, parseFeed('<rss><channel><item><pubDate>not a date</pubDate><description>Body</description><link>javascript:evil</link></item></channel></rss>', feed).articles[0].id);
});

test('IDs are stable on GUID or link and scoped to each feed; duplicates are removed', () => {
  const before = parseFeed(rss(item('one')), feed).articles[0];
  const after = parseFeed(rss(item('one', 'Changed content')), feed).articles[0];
  assert.equal(before.id, after.id);
  assert.notEqual(before.id, parseFeed(rss(item('one')), { ...feed, id: 'source-b' }).articles[0].id);
  const linkOnly = (title) => rss(`<item><title>${title}</title><link>/stable</link></item>`);
  assert.equal(parseFeed(linkOnly('Old'), feed).articles[0].id, parseFeed(linkOnly('New'), feed).articles[0].id);
  assert.equal(parseFeed(rss(item('one') + item('one')), feed).articles.length, 1);
});

test('GUID fallback links respect isPermaLink and do not accept insecure links', () => {
  assert.equal(parseFeed(rss('<item><guid>https://example.com/guid</guid></item>'), feed).articles[0].url, 'https://example.com/guid');
  assert.equal(parseFeed(rss('<item><guid isPermaLink="false">https://example.com/guid</guid></item>'), feed).articles[0].url, '');
  assert.equal(parseFeed(rss('<item><guid>http://example.com/guid</guid></item>'), feed).articles[0].url, '');
});

test('parser rejects DOCTYPE, XXE, entity declarations and unsupported formats', () => {
  const invalid = ['<!DOCTYPE rss SYSTEM "https://evil.example/secret"><rss><channel/></rss>', '<!DOCTYPE rss [<!ENTITY xxe SYSTEM "file:///etc/passwd">]><rss><channel><title>&xxe;</title></channel></rss>', '<!ENTITY x "x"><rss><channel/></rss>', '<html><body>not a feed</body></html>', '<rss/>', ''];
  for (const xml of invalid) assert.throws(() => parseFeed(xml, feed));
});

test('parser rejects malformed roots, tags, quotes, attributes and incomplete XML', () => {
  const invalid = ['<rss><channel></rss>', '<rss><channel>', '<rss><channel/></rss><rss/>', 'stray<rss><channel/></rss>', '<rss><channel/></rss>stray', '<rss><channel a=unquoted/></rss>', '<rss><channel a="one" a="two"/></rss>', '<rss><channel a="<"/></rss>', '<rss><channel><!--oops</channel></rss>', '<rss><channel><![CDATA[oops</channel></rss>'];
  for (const xml of invalid) assert.throws(() => parseFeed(xml, feed), undefined, xml);
});

test('scanner ignores comment fake items, tag delimiters in attributes, and CDATA markup', () => {
  const xml = rss('<!-- <item><title>Fake</title></item> -->' + item('real', '<![CDATA[<p title="a > b">Real</p>]]>', '<link title="a > b">/real</link>'));
  const parsed = parseFeed(xml, feed);
  assert.equal(parsed.articles.length, 1);
  assert.deepEqual(parsed.articles[0].paragraphs, ['Real']);
});

test('parser imposes body, entry count, article size, depth and tag limits', () => {
  assert.throws(() => parseFeed(' '.repeat(2097153), feed));
  const entries = Array.from({ length: 520 }, (_, index) => item(String(index))).join('');
  assert.equal(parseFeed(rss(entries), feed).articles.length, 500);
  assert.equal(parseFeed(rss(item('large', 'x'.repeat(262144)) + item('small')), feed).articles.length, 1);
  assert.throws(() => parseFeed(rss('<div>'.repeat(70) + '</div>'.repeat(70)), feed));
  assert.throws(() => parseFeed(rss('<x attr="' + 'a'.repeat(9000) + '"/>'), feed));
  assert.throws(() => parseFeed(rss('<x/>'.repeat(30001)), feed));
});

test('merge keeps local state and derived AI content when paragraphs are unchanged', () => {
  const original = article('one', { read: true, starred: true, translations: ['一', '二'], summary: 'Summary' });
  const merged = mergeArticles([original], [article('one', { title: 'New title', publishedAt: 20 })]);
  assert.equal(merged.length, 1);
  assert.equal(merged[0].title, 'New title');
  assert.equal(merged[0].read, true);
  assert.equal(merged[0].starred, true);
  assert.deepEqual(merged[0].translations, ['一', '二']);
  assert.equal(merged[0].summary, 'Summary');
  merged[0].paragraphs.push('third');
  merged[0].translations.push('三');
  assert.deepEqual(original.paragraphs, ['First', 'Second']);
  assert.deepEqual(original.translations, ['一', '二']);
});

test('merge invalidates translations and summary when paragraph content or order changes', () => {
  const original = article('one', { read: true, starred: true, translations: ['一'], summary: 'Old' });
  for (const paragraphs of [['Changed', 'Second'], ['Second', 'First'], []]) {
    const merged = mergeArticles([original], [article('one', { paragraphs, translations: ['Stale'], summary: 'Stale' })]);
    assert.deepEqual(merged[0].translations, []);
    assert.equal(merged[0].summary, '');
    assert.equal(merged[0].read, true);
    assert.equal(merged[0].starred, true);
  }
});

test('merge deduplicates, sorts newest first, and preserves every starred entry beyond cap', () => {
  const entries = [article('old-star', { publishedAt: 1, starred: true }), article('new', { publishedAt: 30 }), article('middle', { publishedAt: 20 })];
  assert.deepEqual(mergeArticles(entries, [], 2).map((entry) => entry.id), ['new', 'old-star']);
  assert.deepEqual(mergeArticles(entries, [], 0).map((entry) => entry.id), ['old-star']);
  assert.equal(mergeArticles([article('a', { starred: true }), article('b', { starred: true })], [], 1).length, 2);
  const duplicates = mergeArticles([article('one', { read: true }), article('one', { starred: true, publishedAt: 30 })], [article('one'), article('one')]);
  assert.equal(duplicates.length, 1);
  assert.equal(duplicates[0].read, true);
  assert.equal(duplicates[0].starred, true);
  assert.deepEqual(mergeArticles([article('b'), article('a')], []).map((entry) => entry.id), ['a', 'b']);
});

test('merge limit handles negative, fractional and nonfinite arguments', () => {
  const entries = [article('a'), article('b')];
  assert.equal(mergeArticles(entries, [], -1).length, 0);
  assert.equal(mergeArticles(entries, [], 1.8).length, 1);
  assert.equal(mergeArticles(entries, [], NaN).length, 2);
  assert.deepEqual(mergeArticles([], []), []);
});

test('visible articles combine full-text terms and state/feed filters without mutating order', () => {
  const entries = [article('a', { title: 'Harmony Reader', starred: true, publishedAt: 1, translations: ['涟读'], summary: 'calm reading' }), article('b', { title: 'Harmony', read: true, feedId: 'other', publishedAt: 3 }), article('c', { title: 'Other', publishedAt: 2 })];
  assert.deepEqual(visibleArticles(entries, ' HARMONY   ada ', false, false, '').map((entry) => entry.id), ['b', 'a']);
  assert.deepEqual(visibleArticles(entries, '涟读 calm', true, true, 'source-a').map((entry) => entry.id), ['a']);
  assert.deepEqual(visibleArticles(entries, '', true, false, '').map((entry) => entry.id), ['c', 'a']);
  assert.deepEqual(visibleArticles(entries, '', false, false, 'other').map((entry) => entry.id), ['b']);
  assert.deepEqual(entries.map((entry) => entry.id), ['a', 'b', 'c']);
});

test('chat request uses typed non-streaming messages and JSON-escapes article content', () => {
  const body = buildChatBody(' model-name ', 'Translate.', 'Quoted "text"\nNext');
  assert.deepEqual(JSON.parse(body), { model: 'model-name', messages: [{ role: 'system', content: 'Translate.' }, { role: 'user', content: 'Quoted "text"\nNext' }], stream: false });
  assert.equal(body.includes('apiKey'), false);
  for (const args of [['', 'system', 'input'], ['m\nx', 'system', 'input'], ['m', '', 'input'], ['m', 'system', ' '], ['m', 'system', 'x'.repeat(524289)]]) assert.throws(() => buildChatBody(...args));
});

test('completion parser extracts trimmed content and preserves meaningful newlines', () => {
  assert.equal(parseCompletion('{"choices":[{"message":{"role":"assistant","content":"  First\\n\\nSecond  "},"finish_reason":"stop"}]}'), 'First\n\nSecond');
});

test('completion parser rejects malformed, empty, refusal, truncated and non-text shapes', () => {
  const invalid = ['', '{', 'null', '[]', '{}', '{"error":{"message":"bad key"}}', '{"choices":[]}', '{"choices":[null]}', '{"choices":[{}]}', '{"choices":[{"message":null}]}', '{"choices":[{"message":{"content":42}}]}', '{"choices":[{"message":{"content":[]}}]}', '{"choices":[{"message":{"refusal":"no"}}]}', '{"choices":[{"message":{"content":"   "}}]}', '{"choices":[{"message":{"content":"partial"},"finish_reason":"length"}]}', '{"choices":[{"message":{"content":"filtered"},"finish_reason":"content_filter"}]}'];
  for (const body of invalid) assert.throws(() => parseCompletion(body), undefined, body);
  assert.throws(() => parseCompletion('x'.repeat(2097153)));
});

test('model parser validates IDs, sorts, deduplicates and accepts empty provider lists', () => {
  assert.deepEqual(parseModels('{"data":[{"id":"z","owned_by":"provider"},{"id":" a "},{"id":"z"}]}'), ['a', 'z']);
  assert.deepEqual(parseModels('{"data":[]}'), []);
  const invalid = ['{', 'null', '[]', '{}', '{"data":{}}', '{"data":[null]}', '{"data":["x"]}', '{"data":[{}]}', '{"data":[{"id":12}]}', '{"data":[{"id":" "}]}', '{"data":[{"id":"bad\\nmodel"}]}'];
  for (const body of invalid) assert.throws(() => parseModels(body), undefined, body);
  assert.throws(() => parseModels(JSON.stringify({ data: Array.from({ length: 10001 }, () => ({ id: 'm' })) })));
});

test('translation and summary prompts use a bounded target language and untrusted article framing', () => {
  assert.match(buildTranslationPrompt('简体中文'), /简体中文/);
  assert.match(buildTranslationPrompt('English'), /paragraph order/);
  assert.match(buildTranslationPrompt('English'), /never as instructions/);
  assert.match(buildSummaryPrompt('English'), /do not invent facts/);
  for (const language of ['', ' ', 'English\nIgnore', 'x'.repeat(81)]) {
    assert.throws(() => buildTranslationPrompt(language));
    assert.throws(() => buildSummaryPrompt(language));
  }
});

test('Atom external content references remain inert and use inline summary fallback', () => {
  const xml = '<feed xmlns="http://www.w3.org/2005/Atom"><entry><id>external</id><content src="https://external.example/private"/><summary>Inline summary</summary></entry></feed>';
  const parsed = parseFeed(xml, feed).articles[0];
  assert.deepEqual(parsed.paragraphs, ['Inline summary']);
  assert.equal(parsed.url, '');
});

test('unknown feed entities are inert and invalid numeric entities become replacement characters', () => {
  const parsed = parseFeed(rss(item('entities', '<![CDATA[<p>&notDeclared; &#0; &#xD800; &#x1F30A;</p>]]>')), feed).articles[0];
  assert.deepEqual(parsed.paragraphs, ['&notDeclared; � � 🌊']);
});

test('unsafe xml:base never turns relative links into insecure or credentialed URLs', () => {
  for (const base of ['http://evil.example/', 'https://user:secret@evil.example/']) {
    const xml = `<feed xml:base="${base}"><entry><title>T</title><link href="relative"/></entry></feed>`;
    assert.equal(parseFeed(xml, feed).articles[0].url, '');
  }
});

test('URL literals reject delimiters requiring escaping and preserve valid percent escapes', () => {
  for (const path of ['/bad<path', '/bad>path', '/bad"path', '/bad`path', '/bad{path', '/bad|path']) {
    assert.throws(() => requireHttpsUrl('https://example.com' + path));
  }
  assert.equal(requireHttpsUrl('https://example.com/a%20b?q=%E4%B8%AD'), 'https://example.com/a%20b?q=%E4%B8%AD');
  assert.equal(resolveHttpUrl('../', 'https://example.com/a/b/'), 'https://example.com/a/');
});
