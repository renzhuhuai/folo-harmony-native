// All limits are measured in UTF-16 code units. No DOM or network access is used.
const MAX_CONTENT_LENGTH: number = 524288;
const MAX_PARAGRAPHS: number = 512;

function namedEntity(name: string): string {
  switch (name) {
    case 'amp': return '&';
    case 'lt': return '<';
    case 'gt': return '>';
    case 'quot': return '"';
    case 'apos': return "'";
    case 'nbsp': return ' ';
    case 'ensp': return ' ';
    case 'emsp': return ' ';
    case 'thinsp': return ' ';
    case 'ndash': return '–';
    case 'mdash': return '—';
    case 'lsquo': return '‘';
    case 'rsquo': return '’';
    case 'ldquo': return '“';
    case 'rdquo': return '”';
    case 'hellip': return '…';
    case 'bull': return '•';
    case 'middot': return '·';
    case 'copy': return '©';
    case 'reg': return '®';
    case 'trade': return '™';
    case 'euro': return '€';
    case 'pound': return '£';
    case 'yen': return '¥';
    default: return '&' + name + ';';
  }
}

export function decodeEntities(text: string): string {
  const bounded = text.slice(0, MAX_CONTENT_LENGTH);
  return bounded.replace(/&(#(?:[xX][0-9a-fA-F]+|[0-9]+)|[a-zA-Z][a-zA-Z0-9]{0,31});/g,
    (entity: string, name: string): string => {
      if (name.charAt(0) !== '#') {
        return namedEntity(name);
      }
      const hex = name.charAt(1).toLowerCase() === 'x';
      const point = parseInt(name.slice(hex ? 2 : 1), hex ? 16 : 10);
      if (!Number.isFinite(point) || point <= 0 || point > 0x10FFFF || point === 0xFFFE || point === 0xFFFF ||
        (point >= 0xD800 && point <= 0xDFFF) || (point < 32 && point !== 9 && point !== 10 && point !== 13)) {
        return '\uFFFD';
      }
      return String.fromCodePoint(point);
    });
}

function stripMarkup(html: string): string {
  const output: string[] = [];
  const lower = html.toLowerCase();
  let cursor = 0;
  while (cursor < html.length) {
    const start = html.indexOf('<', cursor);
    if (start < 0) {
      output.push(html.slice(cursor));
      break;
    }
    output.push(html.slice(cursor, start));
    if (html.startsWith('<!--', start)) {
      const end = html.indexOf('-->', start + 4);
      cursor = end < 0 ? html.length : end + 3;
      continue;
    }
    const nameMatch = /^<\/?([a-zA-Z][a-zA-Z0-9:-]*)\b/.exec(html.slice(start, start + 100));
    if (nameMatch === null) {
      output.push('<');
      cursor = start + 1;
      continue;
    }
    let quote = '';
    let end = start + nameMatch[0].length;
    for (; end < html.length; end++) {
      const character = html.charAt(end);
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
    if (end >= html.length) {
      break;
    }
    const name = nameMatch[1].toLowerCase();
    const closing = html.charAt(start + 1) === '/';
    if (!closing && /^(?:script|style|noscript|template)$/.test(name)) {
      const close = lower.indexOf('</' + name, end + 1);
      cursor = close < 0 ? html.length : close;
      continue;
    }
    // Opening paragraph tags also delimit paragraphs when closing tags are omitted.
    if (/^(?:p|div|section|article|header|footer|h[1-6]|blockquote|li|ul|ol|pre|tr|table|br|hr)$/.test(name)) {
      output.push('\n\n');
    }
    cursor = end + 1;
  }
  return output.join('');
}

export function htmlToParagraphs(html: string): string[] {
  let text = stripMarkup(html.slice(0, MAX_CONTENT_LENGTH));
  text = decodeEntities(text).replace(/\r\n?/g, '\n');
  const pieces = text.split(/\n[\t ]*\n+/);
  const paragraphs: string[] = [];
  for (let index = 0; index < pieces.length && paragraphs.length < MAX_PARAGRAPHS; index++) {
    const paragraph = pieces[index].replace(/[\s\u00A0]+/g, ' ').trim();
    if (paragraph.length > 0) {
      paragraphs.push(paragraph);
    }
  }
  return paragraphs;
}
