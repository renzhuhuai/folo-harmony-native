class HttpsParts {
  origin: string = '';
  path: string = '/';
  query: string = '';
  fragment: string = '';
}

function validateCharacters(value: string): void {
  if (value.length === 0 || value.length > 8192 || /[\s\u0000-\u001F\u007F-\u009F\\<>"{}|^`]/.test(value)) {
    throw new Error('URL contains whitespace, control characters, or is too long');
  }
  if (/%(?![0-9a-fA-F]{2})/.test(value) || /%(?:0[0-9a-f]|1[0-9a-f]|7f|5c)/i.test(value)) {
    throw new Error('URL contains invalid or unsafe escaping');
  }
}

function normalizePath(path: string): string {
  const segments = path.split('/');
  const output: string[] = [];
  for (let index = 0; index < segments.length; index++) {
    const segment = segments[index];
    const dots = segment.replace(/%2e/gi, '.');
    if (dots === '..') {
      if (output.length > 1) {
        output.pop();
      }
    } else if (dots !== '.') {
      output.push(segment);
    }
  }
  let result = output.join('/');
  if (result.charAt(0) !== '/') {
    result = '/' + result;
  }
  if ((/\/(?:\.|%2e|\.\.|\.%2e|%2e\.|%2e%2e)$/i.test(path)) && !result.endsWith('/')) {
    result += '/';
  }
  return result.length === 0 ? '/' : result;
}

function parseHttps(value: string): HttpsParts {
  validateCharacters(value);
  const match = /^https:\/\/([^/?#]+)([^?#]*)(\?[^#]*)?(#.*)?$/i.exec(value);
  if (match === null) {
    throw new Error('An absolute HTTPS URL is required');
  }
  const authority = match[1];
  if (authority.indexOf('@') >= 0 || authority.indexOf('%') >= 0) {
    throw new Error('URL credentials and escaped hosts are not allowed');
  }
  let host = '';
  let port = '';
  if (authority.charAt(0) === '[') {
    const ipv6 = /^(\[[0-9a-fA-F:.]+\])(?::([0-9]+))?$/.exec(authority);
    if (ipv6 === null || ipv6[1].indexOf(':') < 0) {
      throw new Error('Invalid IPv6 host');
    }
    const address = ipv6[1].slice(1, -1);
    const halves = address.split('::');
    const groups = address.split(':').filter((group: string): boolean => group.length > 0);
    if (address.indexOf(':::') >= 0 || (address.startsWith(':') && !address.startsWith('::')) ||
      (address.endsWith(':') && !address.endsWith('::')) || halves.length > 2 || groups.length > 8 ||
      (halves.length === 1 && groups.length !== 8) ||
      (halves.length === 2 && groups.length >= 8)) {
      throw new Error('Invalid IPv6 host');
    }
    for (let index = 0; index < groups.length; index++) {
      if (!/^[0-9a-fA-F]{1,4}$/.test(groups[index])) {
        throw new Error('Invalid IPv6 host');
      }
    }
    host = ipv6[1].toLowerCase();
    port = ipv6[2] || '';
  } else {
    const hostname = /^([a-zA-Z0-9.-]+)(?::([0-9]+))?$/.exec(authority);
    if (hostname === null || hostname[1].length > 253) {
      throw new Error('Invalid HTTPS host');
    }
    host = hostname[1].toLowerCase();
    if (host.endsWith('.')) {
      host = host.slice(0, -1);
    }
    const labels = host.split('.');
    for (let index = 0; index < labels.length; index++) {
      if (!/^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$/.test(labels[index])) {
        throw new Error('Invalid HTTPS host');
      }
    }
    if (/^[0-9.]+$/.test(host)) {
      if (labels.length !== 4) {
        throw new Error('Invalid IPv4 host');
      }
      for (let index = 0; index < labels.length; index++) {
        if (Number(labels[index]) > 255 || (labels[index].length > 1 && labels[index].charAt(0) === '0')) {
          throw new Error('Invalid IPv4 host');
        }
      }
    }
    port = hostname[2] || '';
  }
  if (port.length > 0) {
    const numericPort = Number(port);
    if (numericPort < 1 || numericPort > 65535) {
      throw new Error('Invalid HTTPS port');
    }
    port = numericPort === 443 ? '' : ':' + numericPort.toString();
  }
  const result = new HttpsParts();
  result.origin = 'https://' + host + port;
  result.path = normalizePath(match[2] || '/');
  result.query = match[3] || '';
  result.fragment = match[4] || '';
  return result;
}

export function requireHttpsUrl(value: string): string {
  const parts = parseHttps(value);
  return parts.origin + parts.path + parts.query + parts.fragment;
}

export function normalizeAiBaseUrl(value: string): string {
  const parts = parseHttps(value);
  if (parts.query.length > 0 || parts.fragment.length > 0) {
    throw new Error('AI base URL cannot contain a query or fragment');
  }
  let path = parts.path.replace(/\/+$/, '');
  path = path.replace(/\/(?:chat\/completions|models)$/, '').replace(/\/+$/, '');
  return parts.origin + path;
}

export function normalizeFeedUrl(value: string): string {
  const parts = parseHttps(value);
  return parts.origin + parts.path + parts.query;
}

export function resolveHttpUrl(value: string, base: string): string {
  const parts = parseHttps(base);
  validateCharacters(value);
  if (/^https:/i.test(value)) {
    return requireHttpsUrl(value);
  }
  if (value.startsWith('//')) {
    return requireHttpsUrl('https:' + value);
  }
  if (/^[a-zA-Z][a-zA-Z0-9+.-]*:/.test(value)) {
    throw new Error('Only HTTPS links are allowed');
  }
  if (value.charAt(0) === '#') {
    return parts.origin + parts.path + parts.query + value;
  }
  if (value.charAt(0) === '?') {
    return requireHttpsUrl(parts.origin + parts.path + value);
  }
  if (value.charAt(0) === '/') {
    return requireHttpsUrl(parts.origin + value);
  }
  const directory = parts.path.slice(0, parts.path.lastIndexOf('/') + 1);
  return requireHttpsUrl(parts.origin + directory + value);
}
