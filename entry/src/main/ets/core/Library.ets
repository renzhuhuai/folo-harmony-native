import { Article } from '../models/Models';

function sameParagraphs(first: string[], second: string[]): boolean {
  if (first.length !== second.length) {
    return false;
  }
  for (let index = 0; index < first.length; index++) {
    if (first[index] !== second[index]) {
      return false;
    }
  }
  return true;
}

function copyArticle(article: Article): Article {
  return {
    id: article.id,
    feedId: article.feedId,
    feedTitle: article.feedTitle,
    title: article.title,
    url: article.url,
    author: article.author,
    publishedAt: article.publishedAt,
    paragraphs: article.paragraphs.slice(),
    read: article.read,
    starred: article.starred,
    translations: article.translations.slice(),
    summary: article.summary
  };
}

function newestFirst(first: Article, second: Article): number {
  const firstTime = Number.isFinite(first.publishedAt) ? first.publishedAt : 0;
  const secondTime = Number.isFinite(second.publishedAt) ? second.publishedAt : 0;
  if (firstTime !== secondTime) {
    return secondTime - firstTime;
  }
  return first.id < second.id ? -1 : first.id > second.id ? 1 : 0;
}

function indexOfArticle(articles: Article[], id: string): number {
  for (let index = 0; index < articles.length; index++) {
    if (articles[index].id === id) {
      return index;
    }
  }
  return -1;
}

export function mergeArticles(existing: Article[], incoming: Article[], limit: number = 1000): Article[] {
  const merged: Article[] = [];
  for (let index = 0; index < existing.length; index++) {
    const current = existing[index];
    const position = indexOfArticle(merged, current.id);
    if (position < 0) {
      merged.push(copyArticle(current));
    } else {
      const previous = merged[position];
      // Existing duplicates may carry local state; never lose a star or read flag.
      const replacement = current.publishedAt > previous.publishedAt ? copyArticle(current) : previous;
      replacement.starred = previous.starred || current.starred;
      replacement.read = previous.read || current.read;
      merged[position] = replacement;
    }
  }
  for (let index = 0; index < incoming.length; index++) {
    const replacement = copyArticle(incoming[index]);
    const position = indexOfArticle(merged, replacement.id);
    if (position < 0) {
      merged.push(replacement);
      continue;
    }
    const previous = merged[position];
    replacement.read = previous.read;
    replacement.starred = previous.starred;
    if (sameParagraphs(previous.paragraphs, replacement.paragraphs)) {
      replacement.translations = previous.translations.slice();
      replacement.summary = previous.summary;
    } else {
      replacement.translations = [];
      replacement.summary = '';
    }
    merged[position] = replacement;
  }
  merged.sort(newestFirst);
  const maximum = Number.isFinite(limit) ? Math.max(0, Math.floor(limit)) : 1000;
  let starredCount = 0;
  for (let index = 0; index < merged.length; index++) {
    if (merged[index].starred) {
      starredCount++;
    }
  }
  let ordinarySlots = Math.max(0, maximum - starredCount);
  const result: Article[] = [];
  for (let index = 0; index < merged.length; index++) {
    if (merged[index].starred) {
      result.push(merged[index]);
    } else if (ordinarySlots > 0) {
      result.push(merged[index]);
      ordinarySlots--;
    }
  }
  return result;
}

export function visibleArticles(articles: Article[], query: string, unreadOnly: boolean,
  starredOnly: boolean, feedId: string): Article[] {
  const terms = query.trim().toLowerCase().split(/\s+/).filter((term: string): boolean => term.length > 0);
  const result: Article[] = [];
  for (let index = 0; index < articles.length; index++) {
    const article = articles[index];
    if ((unreadOnly && article.read) || (starredOnly && !article.starred) ||
      (feedId.length > 0 && article.feedId !== feedId)) {
      continue;
    }
    const searchable = (article.title + '\n' + article.feedTitle + '\n' + article.author + '\n' +
      article.paragraphs.join('\n') + '\n' + article.translations.join('\n') + '\n' + article.summary).toLowerCase();
    let matches = true;
    for (let term = 0; term < terms.length; term++) {
      if (searchable.indexOf(terms[term]) < 0) {
        matches = false;
        break;
      }
    }
    if (matches) {
      result.push(article);
    }
  }
  result.sort(newestFirst);
  return result;
}
