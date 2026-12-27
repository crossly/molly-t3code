import { pasteboard } from '@kit.BasicServicesKit';
import { I18n } from '../common/I18n';
import { ThemeTokens } from '../common/ThemeTokens';
import { SyntaxToken, syntaxTokenColor, tokenizeCodeLine } from '../protocol/CodeSyntaxHighlighter';
import { LinkedThreadVisual, T3AppStore } from '../store/T3AppStore';
import { AdaptiveImageGrid, AdaptiveImageItem } from './AdaptiveImageGrid';
import { canRenderNativeMermaid, MermaidView } from './MermaidView';
import { WindowInsets } from './WindowInsets';

type BlockKind = 'code' | 'heading' | 'quote' | 'callout' | 'list' | 'table' | 'hr' | 'image_grid' | 'text';
type CalloutKind = 'note' | 'tip' | 'important' | 'warning' | 'caution';
type CellAlign = 'left' | 'center' | 'right';

interface InlineSpan {
  text: string;
  bold: boolean;
  italic: boolean;
  strike: boolean;
  code: boolean;
  url: string;
}

interface MdBlock {
  kind: BlockKind;
  content: string;
  meta: string;
  level: number;
  rows: string[][];
  colWidths: number[];
  colAligns: CellAlign[];
  images: AdaptiveImageItem[];
  codeLines?: string[];
  calloutKind?: CalloutKind;
}

interface ExtractedLineImages {
  images: AdaptiveImageItem[];
  remainingText: string;
}

function isWordChar(ch: string): boolean {
  if (ch.length === 0) {
    return false;
  }
  const c = ch.charCodeAt(0);
  return (c >= 48 && c <= 57) || (c >= 65 && c <= 90) || (c >= 97 && c <= 122) || c === 95;
}

function decodeHtmlEntities(text: string): string {
  if (text.indexOf('&') < 0 && text.indexOf('<') < 0) {
    return text;
  }
  return text
    .replace(/<br\s*\/?>/gi, '\n')
    .replace(/&nbsp;/gi, ' ')
    .replace(/&amp;/gi, '&')
    .replace(/&lt;/gi, '<')
    .replace(/&gt;/gi, '>')
    .replace(/&quot;/gi, '"')
    .replace(/&#39;/gi, '\'');
}

function findMatchingParen(source: string, openIdx: number): number {
  let depth = 1;
  let j = openIdx + 1;
  while (j < source.length && depth > 0) {
    if (source[j] === '\\' && j + 1 < source.length) {
      j += 2;
      continue;
    }
    if (source[j] === '(') {
      depth++;
    } else if (source[j] === ')') {
      depth--;
      if (depth === 0) {
        return j;
      }
    }
    j++;
  }
  return -1;
}

function findMatchingBracket(source: string, openIdx: number): number {
  let depth = 1;
  let j = openIdx + 1;
  while (j < source.length && depth > 0) {
    if (source[j] === '\\' && j + 1 < source.length) {
      j += 2;
      continue;
    }
    if (source[j] === '`') {
      let tickLen = 1;
      while (j + tickLen < source.length && source[j + tickLen] === '`') {
        tickLen++;
      }
      const delim = source.substring(j, j + tickLen);
      const endTick = source.indexOf(delim, j + tickLen);
      if (endTick > j + tickLen) {
        j = endTick + tickLen;
        continue;
      }
    }
    if (source[j] === '[') {
      depth++;
    } else if (source[j] === ']') {
      depth--;
      if (depth === 0) {
        return j;
      }
    }
    j++;
  }
  return -1;
}

function trimTrailingUrlPunct(raw: string): string {
  let u = raw;
  while (u.length > 0) {
    const last = u[u.length - 1];
    if (last === '.' || last === ',' || last === ';' || last === ':' || last === '!' || last === '?' ||
      last === '，' || last === '。' || last === '；' || last === '！' || last === '？' || last === '、') {
      u = u.substring(0, u.length - 1);
      continue;
    }
    if (last === ')') {
      let opens = 0;
      let closes = 0;
      for (let k = 0; k < u.length; k++) {
        if (u[k] === '(') opens++;
        else if (u[k] === ')') closes++;
      }
      if (closes > opens) {
        u = u.substring(0, u.length - 1);
        continue;
      }
    }
    break;
  }
  return u;
}

/**
 * Recursive nested inline Markdown parser:
 * Supports:
 * - Multi-backtick inline code `` `code` `` / `` ``a `b` c`` ``
 * - `***bold italic***`, `___bold italic___`, `**bold**`, `__bold__`, `*italic*`, `_italic_`, `~~strike~~`
 * - `[label](url)` with nested `**bold**` / `` `code` `` inside label and balanced parens in URL
 * - Angle-bracket autolinks `<https://...>` and bare `https://...` / `http://...` URLs
 * - `<br>` tags & common HTML entities outside code spans
 */
function parseInlineSpansInner(
  source: string,
  bold: boolean,
  italic: boolean,
  strike: boolean,
  url: string,
  depth: number,
  out: InlineSpan[]
): void {
  if (source.length === 0) {
    return;
  }
  if (depth > 6) {
    out.push({ text: decodeHtmlEntities(source), bold, italic, strike, code: false, url });
    return;
  }

  let i = 0;
  let plain = '';
  const flushPlain = (): void => {
    if (plain.length > 0) {
      out.push({ text: decodeHtmlEntities(plain), bold, italic, strike, code: false, url });
      plain = '';
    }
  };

  while (i < source.length) {
    const ch = source[i];

    // Escaped punctuation
    if (ch === '\\' && i + 1 < source.length && '*_`[]()~\\<>#+-!.'.indexOf(source[i + 1]) >= 0) {
      plain += source[i + 1];
      i += 2;
      continue;
    }

    // Inline code (highest precedence, raw content never decoded or recursively parsed)
    if (ch === '`') {
      let tickLen = 1;
      while (i + tickLen < source.length && source[i + tickLen] === '`') {
        tickLen++;
      }
      const delim = source.substring(i, i + tickLen);
      const end = source.indexOf(delim, i + tickLen);
      if (end > i + tickLen) {
        flushPlain();
        let codeTxt = source.substring(i + tickLen, end);
        if (codeTxt.length >= 2 && codeTxt.startsWith(' ') && codeTxt.endsWith(' ') && codeTxt.trim().length > 0) {
          codeTxt = codeTxt.substring(1, codeTxt.length - 1);
        }
        out.push({ text: codeTxt.length > 0 ? codeTxt : ' ', bold, italic, strike, code: true, url });
        i = end + tickLen;
        continue;
      }
    }

    // HTML <br> tag
    if (ch === '<') {
      const remLower = source.substring(i, Math.min(source.length, i + 7)).toLowerCase();
      if (remLower.startsWith('<br>') || remLower.startsWith('<br/>') || remLower.startsWith('<br />')) {
        const gt = source.indexOf('>', i + 2);
        if (gt > i) {
          plain += '\n';
          i = gt + 1;
          continue;
        }
      }
      // Autolink <https://...>
      if (url.length === 0 && (remLower.startsWith('<http:/') || remLower.startsWith('<https:'))) {
        const gt = source.indexOf('>', i + 7);
        if (gt > i + 7) {
          const autoUrl = source.substring(i + 1, gt).trim();
          if (autoUrl.indexOf(' ') < 0 && autoUrl.indexOf('\n') < 0) {
            flushPlain();
            out.push({ text: autoUrl, bold, italic, strike, code: false, url: autoUrl });
            i = gt + 1;
            continue;
          }
        }
      }
    }

    // Bold + Italic ***...***
    if (ch === '*' && i + 2 < source.length && source[i + 1] === '*' && source[i + 2] === '*') {
      const end = source.indexOf('***', i + 3);
      if (end > i + 3) {
        flushPlain();
        parseInlineSpansInner(source.substring(i + 3, end), true, true, strike, url, depth + 1, out);
        i = end + 3;
        continue;
      }
    }

    // Bold + Italic ___...___ (word boundary guarded)
    if (ch === '_' && i + 2 < source.length && source[i + 1] === '_' && source[i + 2] === '_' &&
      (i === 0 || !isWordChar(source[i - 1]))) {
      const end = source.indexOf('___', i + 3);
      if (end > i + 3 && (end + 3 >= source.length || !isWordChar(source[end + 3]))) {
        flushPlain();
        parseInlineSpansInner(source.substring(i + 3, end), true, true, strike, url, depth + 1, out);
        i = end + 3;
        continue;
      }
    }

    // Bold **...** (recursively parses nested `code` and `[links](...)`)
    if (ch === '*' && i + 1 < source.length && source[i + 1] === '*') {
      const end = source.indexOf('**', i + 2);
      if (end > i + 2) {
        flushPlain();
        parseInlineSpansInner(source.substring(i + 2, end), true, italic, strike, url, depth + 1, out);
        i = end + 2;
        continue;
      }
    }

    // Bold __...__ (avoid matching snake_case__identifiers)
    if (ch === '_' && i + 1 < source.length && source[i + 1] === '_' &&
      (i === 0 || !isWordChar(source[i - 1]))) {
      const end = source.indexOf('__', i + 2);
      if (end > i + 2 && (end + 2 >= source.length || !isWordChar(source[end + 2]))) {
        flushPlain();
        parseInlineSpansInner(source.substring(i + 2, end), true, italic, strike, url, depth + 1, out);
        i = end + 2;
        continue;
      }
    }

    // Strikethrough ~~...~~
    if (ch === '~' && i + 1 < source.length && source[i + 1] === '~') {
      const end = source.indexOf('~~', i + 2);
      if (end > i + 2) {
        flushPlain();
        parseInlineSpansInner(source.substring(i + 2, end), bold, italic, true, url, depth + 1, out);
        i = end + 2;
        continue;
      }
    }

    // Links [label](target) (recursively parses nested `code` / **bold** inside label)
    if (ch === '[') {
      const closeBracket = findMatchingBracket(source, i);
      if (closeBracket > i + 1 && closeBracket + 1 < source.length && source[closeBracket + 1] === '(') {
        const closeParen = findMatchingParen(source, closeBracket + 1);
        if (closeParen > closeBracket + 2) {
          const label = source.substring(i + 1, closeBracket);
          let linkTarget = source.substring(closeBracket + 2, closeParen).trim();
          if (linkTarget.startsWith('<') && linkTarget.endsWith('>')) {
            linkTarget = linkTarget.substring(1, linkTarget.length - 1).trim();
          }
          flushPlain();
          parseInlineSpansInner(label, bold, italic, strike, linkTarget, depth + 1, out);
          i = closeParen + 1;
          continue;
        }
      }
    }

    // Italic *...* (avoid matching standalone `* ` or math `2*3`)
    if (ch === '*' && i + 1 < source.length && source[i + 1] !== ' ' && source[i + 1] !== '*') {
      const end = source.indexOf('*', i + 1);
      if (end > i + 1 && source[end - 1] !== ' ') {
        flushPlain();
        parseInlineSpansInner(source.substring(i + 1, end), bold, true, strike, url, depth + 1, out);
        i = end + 1;
        continue;
      }
    }

    // Italic _..._ (word boundary guarded so snake_case_var stays untouched)
    if (ch === '_' && i + 1 < source.length && source[i + 1] !== ' ' && source[i + 1] !== '_' &&
      (i === 0 || !isWordChar(source[i - 1]))) {
      const end = source.indexOf('_', i + 1);
      if (end > i + 1 && source[end - 1] !== ' ' && (end + 1 >= source.length || !isWordChar(source[end + 1]))) {
        flushPlain();
        parseInlineSpansInner(source.substring(i + 1, end), bold, true, strike, url, depth + 1, out);
        i = end + 1;
        continue;
      }
    }

    // Bare URL auto-linking (only when not already inside a link)
    if (url.length === 0 && ch === 'h' &&
      (source.startsWith('https://', i) || source.startsWith('http://', i)) &&
      (i === 0 || !isWordChar(source[i - 1]))) {
      let end = i + 7;
      while (end < source.length) {
        const uc = source[end];
        if (uc === ' ' || uc === '\n' || uc === '\t' || uc === '<' || uc === '>' || uc === '"' || uc === '\'' ||
          uc === '`' || uc.charCodeAt(0) > 126) {
          break;
        }
        end++;
      }
      const cleanUrl = trimTrailingUrlPunct(source.substring(i, end));
      if (cleanUrl.length > 10) {
        flushPlain();
        out.push({ text: cleanUrl, bold, italic, strike, code: false, url: cleanUrl });
        i += cleanUrl.length;
        continue;
      }
    }

    plain += ch;
    i += 1;
  }

  flushPlain();
}

function parseInlineSpans(source: string): InlineSpan[] {
  const spans: InlineSpan[] = [];
  parseInlineSpansInner(source, false, false, false, '', 0, spans);
  if (spans.length === 0) {
    spans.push({ text: decodeHtmlEntities(source), bold: false, italic: false, strike: false, code: false, url: '' });
  }
  return spans;
}

function isTableSeparator(line: string): boolean {
  const trimmed = line.trim();
  if (trimmed.indexOf('|') < 0) {
    return false;
  }
  const stripped = trimmed.replace(/\|/g, '').replace(/-/g, '').replace(/:/g, '').replace(/\s/g, '');
  return stripped.length === 0 && trimmed.indexOf('-') >= 0;
}

function splitTableRow(line: string): string[] {
  let trimmed = line.trim();
  if (trimmed.startsWith('|')) {
    trimmed = trimmed.substring(1);
  }
  if (trimmed.endsWith('|')) {
    trimmed = trimmed.substring(0, trimmed.length - 1);
  }
  const cells: string[] = [];
  let cur = '';
  let inCode = false;
  for (let i = 0; i < trimmed.length; i++) {
    const c = trimmed[i];
    if (c === '\\' && i + 1 < trimmed.length && trimmed[i + 1] === '|') {
      cur += '|';
      i++;
      continue;
    }
    if (c === '`') {
      inCode = !inCode;
      cur += c;
      continue;
    }
    if (c === '|' && !inCode) {
      cells.push(cur.trim());
      cur = '';
      continue;
    }
    cur += c;
  }
  cells.push(cur.trim());
  return cells;
}

function parseTableAlignments(sepLine: string, colCount: number): CellAlign[] {
  const parts = splitTableRow(sepLine);
  const aligns: CellAlign[] = [];
  for (let c = 0; c < colCount; c++) {
    const token = (c < parts.length ? parts[c] : '').trim();
    const left = token.startsWith(':');
    const right = token.endsWith(':');
    if (left && right) {
      aligns.push('center');
    } else if (right) {
      aligns.push('right');
    } else {
      aligns.push('left');
    }
  }
  return aligns;
}

function estimateVisualUnits(cellText: string): number {
  const plain = cellText
    .replace(/\[([^\]]+)\]\([^)]+\)/g, '$1')
    .replace(/[*_`~]/g, '')
    .replace(/<br\s*\/?>/gi, '\n');
  const lines = plain.split('\n');
  let maxUnits = 0;
  for (let l = 0; l < lines.length; l++) {
    const line = lines[l];
    let units = 0;
    for (let i = 0; i < line.length; i++) {
      const code = line.charCodeAt(i);
      units += code > 255 ? 1.85 : 1.0;
    }
    if (units > maxUnits) {
      maxUnits = units;
    }
  }
  return maxUnits;
}

function computeUniformTableColWidths(rows: string[][], colCount: number): number[] {
  const widths: number[] = [];
  for (let c = 0; c < colCount; c++) {
    let maxUnits = 5;
    for (let r = 0; r < rows.length; r++) {
      const cell = c < rows[r].length ? rows[r][c] : '';
      const u = estimateVisualUnits(cell);
      if (u > maxUnits) {
        maxUnits = u;
      }
    }
    const px = Math.round(maxUnits * 7.4 + 22);
    widths.push(Math.max(76, Math.min(240, px)));
  }
  return widths;
}

function cleanMarkdownImageTarget(rawTarget: string): string {
  let target = rawTarget.trim();
  if (target.startsWith('<')) {
    const closeAngle = target.indexOf('>');
    if (closeAngle > 1) {
      return target.substring(1, closeAngle).trim();
    }
  }
  const quoteIdx = target.search(/\s+["']/);
  if (quoteIdx > 0) {
    target = target.substring(0, quoteIdx).trim();
  }
  return target;
}

function extractImagesFromLine(line: string, seqStart: number): ExtractedLineImages {
  const images: AdaptiveImageItem[] = [];
  let remaining = '';
  let i = 0;
  let seq = seqStart;

  while (i < line.length) {
    // Never extract example Markdown/HTML image syntax inside inline code spans (`...`)
    if (line[i] === '`') {
      let tickLen = 1;
      while (i + tickLen < line.length && line[i + tickLen] === '`') {
        tickLen++;
      }
      const delim = line.substring(i, i + tickLen);
      const closeTick = line.indexOf(delim, i + tickLen);
      if (closeTick > i + tickLen) {
        remaining += line.substring(i, closeTick + tickLen);
        i = closeTick + tickLen;
        continue;
      }
    }

    if (line[i] === '!' && i + 1 < line.length && line[i + 1] === '[') {
      const closeBracket = line.indexOf(']', i + 2);
      if (closeBracket >= i + 2 && closeBracket + 1 < line.length && line[closeBracket + 1] === '(') {
        const closeParen = findMatchingParen(line, closeBracket + 1);
        if (closeParen > closeBracket + 2) {
          const alt = line.substring(i + 2, closeBracket).trim();
          const target = cleanMarkdownImageTarget(line.substring(closeBracket + 2, closeParen));
          if (target.length > 0) {
            images.push({
              id: `mdimg_${seq++}_${target.length}`,
              kind: 'markdown',
              urlOrPath: target,
              attachmentId: '',
              fileName: alt,
              mimeType: 'image/png',
              caption: alt
            });
            i = closeParen + 1;
            continue;
          }
        }
      }
    }

    if (line[i] === '<' && line.substring(i, i + 4).toLowerCase() === '<img') {
      const closeTag = line.indexOf('>', i + 4);
      if (closeTag > i + 4) {
        const tagText = line.substring(i, closeTag + 1);
        const srcMatch = /\bsrc\s*=\s*(?:"([^"]+)"|'([^']+)')/i.exec(tagText);
        if (srcMatch !== null) {
          const src = (srcMatch[1] ?? srcMatch[2] ?? '').trim();
          const altMatch = /\balt\s*=\s*(?:"([^"]*)"|'([^']*)')/i.exec(tagText);
          const alt = (altMatch !== null ? (altMatch[1] ?? altMatch[2] ?? '') : '').trim();
          if (src.length > 0) {
            images.push({
              id: `htmlimg_${seq++}_${src.length}`,
              kind: 'markdown',
              urlOrPath: src,
              attachmentId: '',
              fileName: alt,
              mimeType: 'image/png',
              caption: alt
            });
            i = closeTag + 1;
            continue;
          }
        }
      }
    }

    remaining += line[i];
    i += 1;
  }

  return { images, remainingText: remaining.trim() };
}

function countLeadingSpaces(line: string): number {
  let spaces = 0;
  for (let i = 0; i < line.length; i++) {
    if (line[i] === ' ') {
      spaces += 1;
    } else if (line[i] === '\t') {
      spaces += 2;
    } else {
      break;
    }
  }
  return spaces;
}

function countLeadingIndent(line: string): number {
  return Math.min(3, Math.floor(countLeadingSpaces(line) / 2));
}

interface FenceInfo {
  ch: string;
  len: number;
  lang: string;
}

function detectFence(trimmed: string): FenceInfo | null {
  if (trimmed.length < 3) {
    return null;
  }
  const ch = trimmed[0];
  if (ch !== '`' && ch !== '~') {
    return null;
  }
  let len = 0;
  while (len < trimmed.length && trimmed[len] === ch) {
    len++;
  }
  if (len < 3) {
    return null;
  }
  const rest = trimmed.substring(len).trim();
  // Opening backtick fence info string cannot contain backticks
  if (ch === '`' && rest.indexOf('`') >= 0) {
    return null;
  }
  return { ch, len, lang: rest };
}

function isHorizontalRule(trimmed: string): boolean {
  if (trimmed.length < 3) {
    return false;
  }
  const ch = trimmed[0];
  if (ch !== '-' && ch !== '*' && ch !== '_') {
    return false;
  }
  let count = 0;
  for (let i = 0; i < trimmed.length; i++) {
    if (trimmed[i] === ch) {
      count++;
    } else if (trimmed[i] !== ' ' && trimmed[i] !== '\t') {
      return false;
    }
  }
  return count >= 3;
}

interface HeadingMatch {
  level: number;
  content: string;
}

interface ListPrefixMatch {
  marker: string;
  content: string;
}

function parseHeadingLine(trimmed: string): HeadingMatch | null {
  if (!trimmed.startsWith('#')) {
    return null;
  }
  let hashes = 0;
  while (hashes < trimmed.length && hashes < 6 && trimmed[hashes] === '#') {
    hashes++;
  }
  if (hashes === 0 || hashes >= trimmed.length) {
    return null;
  }
  if (trimmed[hashes] !== ' ' && trimmed[hashes] !== '\t') {
    return null;
  }
  let content = trimmed.substring(hashes).trim();
  // Strip optional closing ATX hashes (`## Title ##`)
  content = content.replace(/\s+#+\s*$/, '').trim();
  if (content.length === 0) {
    return null;
  }
  const match: HeadingMatch = { level: hashes, content };
  return match;
}

function parseCalloutMarker(firstLine: string): CalloutKind | null {
  const m = /^\[!(NOTE|TIP|IMPORTANT|WARNING|CAUTION)\]\s*$/i.exec(firstLine.trim());
  if (m === null) {
    return null;
  }
  const tag = m[1].toLowerCase();
  if (tag === 'note') return 'note';
  if (tag === 'tip') return 'tip';
  if (tag === 'important') return 'important';
  if (tag === 'warning') return 'warning';
  if (tag === 'caution') return 'caution';
  return null;
}

function parseListPrefix(trimmed: string, indentLevel: number): ListPrefixMatch | null {
  if (trimmed.startsWith('- [x] ') || trimmed.startsWith('- [X] ') ||
    trimmed.startsWith('* [x] ') || trimmed.startsWith('* [X] ')) {
    const m: ListPrefixMatch = { marker: '☑', content: trimmed.substring(6) };
    return m;
  }
  if (trimmed.startsWith('- [ ] ') || trimmed.startsWith('* [ ] ')) {
    const m: ListPrefixMatch = { marker: '☐', content: trimmed.substring(6) };
    return m;
  }
  if (trimmed.startsWith('- ') || trimmed.startsWith('* ') || trimmed.startsWith('+ ')) {
    const bullet = indentLevel === 0 ? '•' : (indentLevel === 1 ? '◦' : '▪');
    const m: ListPrefixMatch = { marker: bullet, content: trimmed.substring(2) };
    return m;
  }
  // Ordered list: `1. ` or `1) `
  const dotIdx = trimmed.indexOf('. ');
  const parenIdx = trimmed.indexOf(') ');
  const sepIdx = dotIdx > 0 && (parenIdx < 0 || dotIdx < parenIdx) ? dotIdx : parenIdx;
  if (sepIdx > 0 && sepIdx <= 4) {
    const prefix = trimmed.substring(0, sepIdx);
    let allDigits = true;
    for (let d = 0; d < prefix.length; d++) {
      if (prefix[d] < '0' || prefix[d] > '9') {
        allDigits = false;
        break;
      }
    }
    if (allDigits) {
      const m: ListPrefixMatch = { marker: `${prefix}.`, content: trimmed.substring(sepIdx + 2) };
      return m;
    }
  }
  return null;
}

function makeBlock(kind: BlockKind, content: string, meta: string = '', level: number = 0): MdBlock {
  return {
    kind,
    content,
    meta,
    level,
    rows: [],
    colWidths: [],
    colAligns: [],
    images: []
  };
}

function parseMarkdownBlocks(rawSource: string): MdBlock[] {
  const source = rawSource.replace(/\r\n?/g, '\n');
  const lines = source.split('\n');
  const blocks: MdBlock[] = [];
  let buffer: string[] = [];
  let pendingImages: AdaptiveImageItem[] = [];
  let inCode = false;
  let openFenceChar = '`';
  let openFenceLen = 3;
  let lang = '';
  let imgSeq = 0;

  const flushText = (): void => {
    if (buffer.length > 0) {
      blocks.push(makeBlock('text', buffer.join('\n')));
      buffer = [];
    }
  };

  const flushImages = (): void => {
    if (pendingImages.length > 0) {
      const b = makeBlock('image_grid', '', String(pendingImages.length));
      b.images = pendingImages;
      blocks.push(b);
      pendingImages = [];
    }
  };

  for (let i = 0; i < lines.length; i++) {
    const line = lines[i];
    const leadSpaces = countLeadingSpaces(line);
    const indentLevel = countLeadingIndent(line);
    const trimmed = line.trimStart();

    // Fenced code blocks (``` or ~~~, supports nested fences with longer backtick/tilde counts!)
    const fence = detectFence(trimmed);
    if (inCode) {
      if (fence !== null && fence.ch === openFenceChar && fence.len >= openFenceLen && fence.lang.length === 0) {
        const cb = makeBlock('code', buffer.join('\n'), lang);
        cb.codeLines = buffer.slice();
        blocks.push(cb);
        buffer = [];
        inCode = false;
        lang = '';
      } else {
        buffer.push(line);
      }
      continue;
    }

    if (fence !== null) {
      flushImages();
      flushText();
      inCode = true;
      openFenceChar = fence.ch;
      openFenceLen = fence.len;
      lang = fence.lang;
      continue;
    }

    if (trimmed.length === 0) {
      flushText();
      continue;
    }

    // Inline/standalone Markdown or HTML images
    const extracted = extractImagesFromLine(trimmed, imgSeq);
    if (extracted.images.length > 0) {
      imgSeq += extracted.images.length;
      const cleanRem = extracted.remainingText.replace(/^[-*>•]\s*/, '').trim();
      if (cleanRem.length > 0) {
        flushImages();
        buffer.push(cleanRem);
        flushText();
      } else {
        flushText();
      }
      for (let imgIdx = 0; imgIdx < extracted.images.length; imgIdx++) {
        pendingImages.push(extracted.images[imgIdx]);
      }
      continue;
    }

    flushImages();

    // Horizontal rule
    if (isHorizontalRule(trimmed)) {
      flushText();
      blocks.push(makeBlock('hr', ''));
      continue;
    }

    // Markdown GFM Table
    if (trimmed.indexOf('|') >= 0 && i + 1 < lines.length && isTableSeparator(lines[i + 1])) {
      flushText();
      const rawRows: string[][] = [];
      const sepLine = lines[i + 1];
      rawRows.push(splitTableRow(line));
      i += 2;
      while (i < lines.length && lines[i].trim().indexOf('|') >= 0 && lines[i].trim().length > 0) {
        rawRows.push(splitTableRow(lines[i]));
        i += 1;
      }
      i -= 1;

      let colCount = 0;
      for (let r = 0; r < rawRows.length; r++) {
        if (rawRows[r].length > colCount) {
          colCount = rawRows[r].length;
        }
      }
      const normRows: string[][] = [];
      for (let r = 0; r < rawRows.length; r++) {
        const padded = rawRows[r].slice();
        while (padded.length < colCount) {
          padded.push('');
        }
        normRows.push(padded);
      }
      const tb = makeBlock('table', '');
      tb.rows = normRows;
      tb.colWidths = computeUniformTableColWidths(normRows, colCount);
      tb.colAligns = parseTableAlignments(sepLine, colCount);
      blocks.push(tb);
      continue;
    }

    // Headings (# through ######)
    const heading = parseHeadingLine(trimmed);
    if (heading !== null) {
      flushText();
      blocks.push(makeBlock('heading', heading.content, '', heading.level));
      continue;
    }

    // Multi-line Blockquotes & GitHub Callout Alerts (> [!NOTE], > [!WARNING], etc.)
    if (trimmed.startsWith('>')) {
      flushText();
      const qLines: string[] = [];
      while (i < lines.length) {
        const qt = lines[i].trimStart();
        if (!qt.startsWith('>')) {
          break;
        }
        let body = qt.substring(1);
        if (body.startsWith(' ')) {
          body = body.substring(1);
        }
        qLines.push(body);
        i++;
      }
      i--;
      while (qLines.length > 0 && qLines[0].trim().length === 0) {
        qLines.shift();
      }
      while (qLines.length > 0 && qLines[qLines.length - 1].trim().length === 0) {
        qLines.pop();
      }
      if (qLines.length > 0) {
        const callout = parseCalloutMarker(qLines[0]);
        if (callout !== null) {
          qLines.shift();
          const cb = makeBlock('callout', qLines.join('\n').trim(), callout);
          cb.calloutKind = callout;
          blocks.push(cb);
        } else {
          blocks.push(makeBlock('quote', qLines.join('\n')));
        }
      }
      continue;
    }

    // Lists & Task Checklists (absorbs indented continuation lines!)
    const listItem = parseListPrefix(trimmed, indentLevel);
    if (listItem !== null) {
      flushText();
      const itemLines: string[] = [listItem.content];
      while (i + 1 < lines.length) {
        const nextLine = lines[i + 1];
        const nextTrim = nextLine.trimStart();
        if (nextTrim.length === 0) {
          break;
        }
        const nextSpaces = countLeadingSpaces(nextLine);
        // Only absorb as continuation if indented beyond current list marker and not a new block element
        if (nextSpaces >= leadSpaces + 2 &&
          detectFence(nextTrim) === null &&
          parseHeadingLine(nextTrim) === null &&
          !nextTrim.startsWith('>') &&
          !isHorizontalRule(nextTrim) &&
          parseListPrefix(nextTrim, countLeadingIndent(nextLine)) === null &&
          !(nextTrim.indexOf('|') >= 0 && i + 2 < lines.length && isTableSeparator(lines[i + 2]))) {
          itemLines.push(nextTrim);
          i++;
        } else {
          break;
        }
      }
      blocks.push(makeBlock('list', itemLines.join('\n'), listItem.marker, indentLevel));
      continue;
    }

    buffer.push(line);
  }

  flushImages();
  if (inCode && buffer.length > 0) {
    const cb = makeBlock('code', buffer.join('\n'), lang);
    cb.codeLines = buffer.slice();
    blocks.push(cb);
  } else {
    flushText();
  }
  return blocks;
}

const MAX_BLOCK_CACHE = 480;
const MAX_SPAN_CACHE = 1600;
const MAX_CODE_TOKEN_CACHE = 400;
const blockCache: Map<string, MdBlock[]> = new Map();
const spanCache: Map<string, InlineSpan[]> = new Map();
const codeTokenCache: Map<string, SyntaxToken[]> = new Map();

function cachedTokenizeCodeBlock(lines: string[], lang: string): SyntaxToken[] {
  const key = `${lang}|${lines.length}|${fnvHash(lines.join('\n'))}`;
  const hit = codeTokenCache.get(key);
  if (hit !== undefined) {
    codeTokenCache.delete(key);
    codeTokenCache.set(key, hit);
    return hit;
  }
  const merged: SyntaxToken[] = [];
  for (let i = 0; i < lines.length; i++) {
    const lineToks = tokenizeCodeLine(lines[i], lang);
    for (let t = 0; t < lineToks.length; t++) {
      const tok = lineToks[t];
      // Coalesce adjacent same-kind tokens to keep Span count minimal for 120Hz scrolling!
      if (merged.length > 0 && merged[merged.length - 1].kind === tok.kind) {
        merged[merged.length - 1] = {
          text: `${merged[merged.length - 1].text}${tok.text}`,
          kind: tok.kind
        };
      } else {
        merged.push({ text: tok.text, kind: tok.kind });
      }
    }
    if (i < lines.length - 1) {
      if (merged.length > 0 && merged[merged.length - 1].kind === 'plain') {
        merged[merged.length - 1] = {
          text: `${merged[merged.length - 1].text}\n`,
          kind: 'plain'
        };
      } else {
        merged.push({ text: '\n', kind: 'plain' });
      }
    }
  }
  if (codeTokenCache.size >= MAX_CODE_TOKEN_CACHE) {
    const firstKey = codeTokenCache.keys().next().value as string | undefined;
    if (firstKey !== undefined) {
      codeTokenCache.delete(firstKey);
    }
  }
  codeTokenCache.set(key, merged);
  return merged;
}

function fnvHash(s: string): number {
  let h = 2166136261 >>> 0;
  for (let i = 0; i < s.length; i++) {
    h ^= s.charCodeAt(i);
    h = Math.imul(h, 16777619) >>> 0;
  }
  return h;
}

function hashBlockContent(block: MdBlock): number {
  if (block.kind === 'table') {
    let h = 2166136261 >>> 0;
    for (let r = 0; r < block.rows.length; r++) {
      const row = block.rows[r];
      for (let c = 0; c < row.length; c++) {
        h ^= fnvHash(row[c]);
        h = Math.imul(h, 16777619) >>> 0;
      }
    }
    return h;
  }
  if (block.kind === 'image_grid') {
    let h = block.images.length;
    for (let i = 0; i < block.images.length; i++) {
      h ^= fnvHash(block.images[i].urlOrPath || block.images[i].fileName);
      h = Math.imul(h, 16777619) >>> 0;
    }
    return h;
  }
  return fnvHash(block.content);
}

function hashTableRow(row: string[]): number {
  let h = 2166136261 >>> 0;
  for (let i = 0; i < row.length; i++) {
    h ^= fnvHash(row[i]);
    h = Math.imul(h, 16777619) >>> 0;
  }
  return h;
}

function cachedParseInlineSpans(source: string): InlineSpan[] {
  if (source.length === 0) {
    return [];
  }
  const hit = spanCache.get(source);
  if (hit !== undefined) {
    spanCache.delete(source);
    spanCache.set(source, hit);
    return hit;
  }
  const parsed = parseInlineSpans(source);
  if (spanCache.size >= MAX_SPAN_CACHE) {
    const firstKey = spanCache.keys().next().value as string | undefined;
    if (firstKey !== undefined) {
      spanCache.delete(firstKey);
    }
  }
  spanCache.set(source, parsed);
  return parsed;
}

interface StreamingSplitResult {
  prefix: string;
  tail: string;
}

/**
 * Splits a live streaming Markdown buffer at the last safe top-level blank line outside any code fence.
 * This freezes all completed paragraphs in the LRU block cache (O(1) lookup) so every streaming tick
 * only parses the tiny active paragraph at the tail instead of re-parsing the entire 3,000+ char message!
 */
function splitStreamingMarkdownPrefix(source: string): StreamingSplitResult | null {
  if (source.length <= 360) {
    return null;
  }
  let inFence = false;
  let fenceChar = '';
  let fenceLen = 0;
  let lastSafeSplit = -1;
  let pos = 0;
  const n = source.length;

  while (pos < n) {
    let nl = source.indexOf('\n', pos);
    const lineEnd = nl >= 0 ? nl : n;
    const rawLine = source.substring(pos, lineEnd);
    const trimmed = rawLine.trim();

    if (inFence) {
      if (trimmed.length >= fenceLen) {
        let count = 0;
        while (count < trimmed.length && trimmed[count] === fenceChar) {
          count++;
        }
        if (count >= fenceLen && trimmed.substring(count).trim().length === 0) {
          inFence = false;
          fenceChar = '';
          fenceLen = 0;
        }
      }
    } else {
      const f = detectFence(trimmed);
      if (f !== null) {
        inFence = true;
        fenceChar = f.ch;
        fenceLen = f.len;
      } else if (trimmed.length === 0 && pos > 120 && nl >= 0 && nl + 1 < n) {
        // Safe top-level block boundary outside any code fence
        lastSafeSplit = nl + 1;
      }
    }

    if (nl < 0) {
      break;
    }
    pos = nl + 1;
  }

  if (lastSafeSplit <= 120 || lastSafeSplit >= n - 1) {
    return null;
  }
  return {
    prefix: source.substring(0, lastSafeSplit),
    tail: source.substring(lastSafeSplit)
  };
}

function cachedParseMarkdownBlocks(source: string, skipCache: boolean = false): MdBlock[] {
  if (source.length === 0) {
    return [];
  }
  if (skipCache) {
    return parseMarkdownBlocks(source);
  }
  const hit = blockCache.get(source);
  if (hit !== undefined) {
    blockCache.delete(source);
    blockCache.set(source, hit);
    return hit;
  }
  const parsed = parseMarkdownBlocks(source);
  if (blockCache.size >= MAX_BLOCK_CACHE) {
    const firstKey = blockCache.keys().next().value as string | undefined;
    if (firstKey !== undefined) {
      blockCache.delete(firstKey);
    }
  }
  blockCache.set(source, parsed);
  return parsed;
}

export function prewarmMarkdownTexts(texts: string[]): void {
  for (let i = 0; i < texts.length; i++) {
    const t = texts[i];
    if (t.length === 0 || t.length > 24000) {
      continue;
    }
    const blocks = cachedParseMarkdownBlocks(t, false);
    for (let b = 0; b < blocks.length; b++) {
      const blk = blocks[b];
      if (blk.kind === 'text' || blk.kind === 'heading' || blk.kind === 'list' || blk.kind === 'quote' || blk.kind === 'callout') {
        cachedParseInlineSpans(blk.content);
      }
    }
  }
}

const MAX_COLLAPSED_CODE_LINES = 32;

/**
 * Editorial Native ArkUI Markdown Renderer:
 * - Distinct rounded inline-code pills (`Span.textBackgroundStyle`) vs underlined accent links
 * - Full ATX headings H1–H6 with clear typographic hierarchy & subtle H1/H2 hairline rules
 * - Nested inline spans (`***bold italic***`, `**bold**`, `__bold__`, `*italic*`, `_italic_`, `~~strike~~`, `` `code` ``, links, bare URLs)
 * - Merged multi-line blockquotes + GitHub Callout alerts (`[!NOTE]`, `[!TIP]`, `[!IMPORTANT]`, `[!WARNING]`, `[!CAUTION]`)
 * - Uniform column-width Markdown tables with column alignment, header fill & zebra striping
 * - Nested-fence-safe syntax-highlighted code blocks (` ``` ` / `~~~`) + native Mermaid diagrams
 * - Adaptive multi-column image grids + streaming-safe rendering
 */
@ComponentV2
export struct MarkdownView {
  @Param text: string = '';
  @Param store: T3AppStore = T3AppStore.instance();
  @Param insets: WindowInsets = WindowInsets.connect();
  @Param fontSize: number = 14;
  @Param threadId: string = '';
  @Param isStreaming: boolean = false;

  @Local copiedBlockIndex: number = -1;
  @Local showMermaidSourceMap: Record<number, boolean> = {};
  @Local expandedCodeMap: Record<number, boolean> = {};
  private copyTimerId: number = -1;

  @Monitor('text')
  onMarkdownTextRecycled(): void {
    // Reset ephemeral UI toggles when ArkUI Repeat recycles this MarkdownView for another message
    if (!this.isStreaming) {
      if (this.copiedBlockIndex !== -1) {
        this.copiedBlockIndex = -1;
      }
      if (Object.keys(this.showMermaidSourceMap).length > 0) {
        this.showMermaidSourceMap = {};
      }
      if (Object.keys(this.expandedCodeMap).length > 0) {
        this.expandedCodeMap = {};
      }
    }
  }

  aboutToDisappear(): void {
    if (this.copyTimerId !== -1) {
      clearTimeout(this.copyTimerId);
      this.copyTimerId = -1;
    }
  }

  private isShowingMermaidSource(index: number): boolean {
    return this.showMermaidSourceMap[index] === true;
  }

  private toggleMermaidSource(index: number): void {
    const next: Record<number, boolean> = {};
    const keys = Object.keys(this.showMermaidSourceMap);
    for (let i = 0; i < keys.length; i++) {
      const k = Number(keys[i]);
      next[k] = this.showMermaidSourceMap[k];
    }
    next[index] = !this.isShowingMermaidSource(index);
    this.showMermaidSourceMap = next;
  }

  private isCodeExpanded(index: number): boolean {
    return this.expandedCodeMap[index] === true;
  }

  private toggleCodeExpanded(index: number): void {
    const next: Record<number, boolean> = {};
    const keys = Object.keys(this.expandedCodeMap);
    for (let i = 0; i < keys.length; i++) {
      const k = Number(keys[i]);
      next[k] = this.expandedCodeMap[k];
    }
    next[index] = !this.isCodeExpanded(index);
    this.expandedCodeMap = next;
  }

  private visibleCodeLines(block: MdBlock, index: number): string[] {
    const all = block.codeLines ?? block.content.split('\n');
    if (all.length <= MAX_COLLAPSED_CODE_LINES || this.isCodeExpanded(index)) {
      return all;
    }
    return all.slice(0, MAX_COLLAPSED_CODE_LINES);
  }

  private isMermaidDiagram(block: MdBlock): boolean {
    return block.meta.trim().toLowerCase() === 'mermaid' && canRenderNativeMermaid(block.content);
  }

  private getBlocks(): MdBlock[] {
    if (this.isStreaming && this.text.length > 360) {
      const split = splitStreamingMarkdownPrefix(this.text);
      if (split !== null) {
        const frozenPrefix = cachedParseMarkdownBlocks(split.prefix, false);
        const liveTail = parseMarkdownBlocks(split.tail);
        if (liveTail.length === 0) {
          return frozenPrefix;
        }
        return frozenPrefix.concat(liveTail);
      }
    }
    return cachedParseMarkdownBlocks(this.text, this.isStreaming);
  }

  private copyCode(code: string, index: number): void {
    try {
      const data = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, code);
      pasteboard.getSystemPasteboard().setData(data).catch((_e: Error) => {});
    } catch (_e) {}
    this.copiedBlockIndex = index;
    if (this.copyTimerId !== -1) {
      clearTimeout(this.copyTimerId);
    }
    this.copyTimerId = setTimeout(() => {
      this.copyTimerId = -1;
      if (this.copiedBlockIndex === index) {
        this.copiedBlockIndex = -1;
      }
    }, 1500);
    this.store.showToast(I18n.text('已复制代码块', 'Code copied'));
  }

  private handleLinkTap(rawUrl: string, label: string = ''): void {
    this.store.openMarkdownLink(rawUrl, label, this.threadId).catch((_e: Error) => {});
  }

  private headingSizeDelta(level: number): number {
    if (level === 1) return 5.5;
    if (level === 2) return 3.5;
    if (level === 3) return 2;
    if (level === 4) return 0.8;
    if (level === 5) return 0;
    return -0.5;
  }

  private calloutTitle(kind: CalloutKind): string {
    if (kind === 'tip') return I18n.text('技巧', 'Tip');
    if (kind === 'important') return I18n.text('重要', 'Important');
    if (kind === 'warning') return I18n.text('注意', 'Warning');
    if (kind === 'caution') return I18n.text('警告', 'Caution');
    return I18n.text('说明', 'Note');
  }

  private calloutSymbol(kind: CalloutKind): Resource {
    if (kind === 'tip') return $r('sys.symbol.wand_and_stars');
    if (kind === 'important') return $r('sys.symbol.exclamationmark_circle_fill');
    if (kind === 'warning') return $r('sys.symbol.exclamationmark_circle_fill');
    if (kind === 'caution') return $r('sys.symbol.exclamationmark_circle_fill');
    return $r('sys.symbol.info_circle');
  }

  private calloutAccentColor(kind: CalloutKind): string {
    const d = this.store.isDark;
    if (kind === 'tip') return ThemeTokens.successText(d);
    if (kind === 'important') return ThemeTokens.purpleText(d);
    if (kind === 'warning') return ThemeTokens.warningText(d);
    if (kind === 'caution') return ThemeTokens.dangerText(d);
    return ThemeTokens.accentText(d, this.store.settings.accent);
  }

  private calloutBgColor(kind: CalloutKind): string {
    const d = this.store.isDark;
    if (kind === 'tip') return ThemeTokens.successBg(d);
    if (kind === 'important') return ThemeTokens.purpleBg(d);
    if (kind === 'warning') return ThemeTokens.warningBg(d);
    if (kind === 'caution') return ThemeTokens.dangerBg(d);
    return ThemeTokens.accentSoftBg(d, this.store.settings.accent);
  }

  private toTextAlign(align: CellAlign): TextAlign {
    if (align === 'center') return TextAlign.Center;
    if (align === 'right') return TextAlign.End;
    return TextAlign.Start;
  }

  private toHorizontalAlign(align: CellAlign): HorizontalAlign {
    if (align === 'center') return HorizontalAlign.Center;
    if (align === 'right') return HorizontalAlign.End;
    return HorizontalAlign.Start;
  }

  private isHostFolderUrl(rawUrl: string): boolean {
    const clean = rawUrl.trim();
    if (clean.length === 0 || /^https?:\/\//i.test(clean) || clean.startsWith('t3-thread://') || clean.startsWith('t3-context://')) {
      return false;
    }
    let p = clean;
    if (p.startsWith('file://')) {
      p = p.substring(7);
    }
    const hashIdx = p.indexOf('#');
    if (hashIdx >= 0) {
      p = p.substring(0, hashIdx);
    }
    p = p.replace(/:\d+(?::\d+)?$/, '');
    if (!p.startsWith('/') && !p.startsWith('./') && !p.startsWith('../')) {
      return false;
    }
    if (p.endsWith('/')) {
      return true;
    }
    const slash = p.lastIndexOf('/');
    const base = slash >= 0 ? p.substring(slash + 1) : p;
    if (base.length === 0) {
      return true;
    }
    const dot = base.lastIndexOf('.');
    return !(dot > 0 && dot < base.length - 1 && base.length - dot <= 10);
  }

  private formatSpanDisplayText(span: InlineSpan): string {
    const label = span.url.length > 0 && this.isHostFolderUrl(span.url) ? `📁 ${span.text}` : span.text;
    if (span.code) {
      // Hair/thin space padding gives inline code pills clean breathing room inside TextBackgroundStyle
      return ` ${label} `;
    }
    return label;
  }

  private linkedThreadVisual(url: string): LinkedThreadVisual | null {
    if (url.length === 0) {
      return null;
    }
    return this.store.peekLinkedThreadVisual(url);
  }

  private threadLinkIconSize(sizeDelta: number): number {
    const textSize = Math.max(11.5, Math.round((this.fontSize + sizeDelta) * 10) / 10);
    return Math.max(13, Math.min(20, Math.round(textSize * 1.04)));
  }

  private spanForegroundColor(span: InlineSpan, tone: 'primary' | 'secondary'): string {
    const d = this.store.isDark;
    if (span.strike) {
      return ThemeTokens.textTertiary(d);
    }
    if (span.url.length > 0) {
      if (this.store.extractLinkedThreadId(span.url).length > 0) {
        return ThemeTokens.threadLinkColor(d);
      }
      return ThemeTokens.accentText(d, this.store.settings.accent);
    }
    if (span.code) {
      return ThemeTokens.inlineCodeText(d);
    }
    return tone === 'secondary' ? ThemeTokens.textSecondary(d) : ThemeTokens.textPrimary(d);
  }

  private isPlainSingleSpan(spans: InlineSpan[]): boolean {
    return (
      spans.length === 1 &&
      !spans[0].bold &&
      !spans[0].italic &&
      !spans[0].strike &&
      !spans[0].code &&
      spans[0].url.length === 0
    );
  }

  private scaledLineHeight(size: number, extra: number = 0): number {
    return Math.round((size * 1.46 + extra) * 10) / 10;
  }

  private effectiveCodeFontSize(): number {
    const raw = (this.store.settings.codeFontSize - 0.5) * this.store.settings.chatFontScale;
    return Math.max(11, Math.min(18.5, Math.round(raw * 10) / 10));
  }

  private scaledTableColWidth(baseWidth: number): number {
    const scale = this.store.settings.chatFontScale;
    if (scale <= 1.0) {
      return baseWidth;
    }
    return Math.min(300, Math.round(baseWidth * (1 + (scale - 1) * 0.85)));
  }

  @Builder
  private richText(
    content: string,
    sizeDelta: number,
    tone: 'primary' | 'secondary',
    baseWeight: FontWeight | number = FontWeight.Normal,
    textAlign: TextAlign = TextAlign.Start
  ) {
    if (this.isPlainSingleSpan(cachedParseInlineSpans(content))) {
      // Fast path: plain text paragraph -> single native Text node (zero ForEach/Span overhead!)
      Text(cachedParseInlineSpans(content)[0].text)
        .fontSize(Math.max(11.5, Math.round((this.fontSize + sizeDelta) * 10) / 10))
        .lineHeight(this.scaledLineHeight(Math.max(11.5, this.fontSize + sizeDelta), sizeDelta >= 2 ? 0.5 : 0))
        .fontWeight(baseWeight)
        .fontColor(tone === 'secondary' ? ThemeTokens.textSecondary(this.store.isDark) : ThemeTokens.textPrimary(this.store.isDark))
        .textAlign(textAlign)
        .copyOption(CopyOptions.LocalDevice)
    } else {
      Text() {
        ForEach(cachedParseInlineSpans(content), (span: InlineSpan) => {
          if (this.linkedThreadVisual(span.url) !== null) {
            if (this.linkedThreadVisual(span.url)!.faviconUrl.length > 0) {
              ImageSpan(this.linkedThreadVisual(span.url)!.faviconUrl)
                .width(this.threadLinkIconSize(sizeDelta))
                .height(this.threadLinkIconSize(sizeDelta))
                .objectFit(ImageFit.Cover)
                .borderRadius(4)
                .verticalAlign(ImageSpanAlignment.CENTER)
                .margin({ left: 2, right: 4 })
                .onError(() => {
                  const vis = this.linkedThreadVisual(span.url);
                  if (vis !== null && vis.faviconUrl.length > 0) {
                    this.store.markProjectFaviconFailed(vis.faviconUrl);
                  }
                })
                .onClick(() => {
                  this.handleLinkTap(span.url, span.text);
                })
            } else if (this.linkedThreadVisual(span.url)!.emoji.length > 0) {
              Span(`${this.linkedThreadVisual(span.url)!.emoji} `)
                .fontSize(Math.max(11.5, Math.round((this.fontSize + sizeDelta) * 10) / 10))
                .onClick(() => {
                  this.handleLinkTap(span.url, span.text);
                })
            } else {
              SymbolSpan($r('sys.symbol.ellipsis_message'))
                .fontSize(Math.max(11.5, Math.round((this.fontSize + sizeDelta) * 0.94 * 10) / 10))
                .fontColor([ThemeTokens.threadLinkColor(this.store.isDark)])
                .onClick(() => {
                  this.handleLinkTap(span.url, span.text);
                })
              Span(' ')
                .fontSize(Math.max(11.5, Math.round((this.fontSize + sizeDelta) * 10) / 10))
            }
          }

          Span(this.formatSpanDisplayText(span))
            .fontWeight(span.bold ? FontWeight.Bold : baseWeight)
            .fontStyle(span.italic ? FontStyle.Italic : FontStyle.Normal)
            .fontFamily(span.code ? 'monospace' : 'sans-serif')
            .fontSize(
              span.code
                ? Math.max(11, Math.round((this.fontSize + sizeDelta - 1) * 10) / 10)
                : Math.max(11.5, Math.round((this.fontSize + sizeDelta) * 10) / 10)
            )
            .fontColor(this.spanForegroundColor(span, tone))
            .textBackgroundStyle(
              span.code
                ? { color: ThemeTokens.inlineCodeBg(this.store.isDark), radius: 5 }
                : { color: Color.Transparent, radius: 0 }
            )
            .decoration(
              span.strike
                ? { type: TextDecorationType.LineThrough, color: ThemeTokens.textTertiary(this.store.isDark) }
                : (span.url.length > 0
                    ? {
                        type: TextDecorationType.Underline,
                        color: this.store.extractLinkedThreadId(span.url).length > 0
                          ? ThemeTokens.threadLinkColor(this.store.isDark)
                          : ThemeTokens.accentText(this.store.isDark, this.store.settings.accent)
                      }
                    : { type: TextDecorationType.None })
            )
            .onClick(() => {
              if (span.url.length > 0) {
                this.handleLinkTap(span.url, span.text);
              }
            })
        }, (span: InlineSpan, idx: number) => `${idx}_${Math.round(this.fontSize * 10)}_${span.bold ? 1 : 0}_${span.italic ? 1 : 0}_${span.strike ? 1 : 0}_${span.code ? 1 : 0}_${fnvHash(span.text)}_${fnvHash(span.url)}_${this.store.extractLinkedThreadId(span.url).length > 0 ? this.store.faviconCacheRevision : 0}`)
      }
      .fontSize(Math.max(11.5, Math.round((this.fontSize + sizeDelta) * 10) / 10))
      .lineHeight(this.scaledLineHeight(Math.max(11.5, this.fontSize + sizeDelta), sizeDelta >= 2 ? 0.5 : 0))
      .textAlign(textAlign)
      .copyOption(CopyOptions.LocalDevice)
    }
  }

  build() {
    Column({ space: 7 }) {
      ForEach(this.getBlocks(), (block: MdBlock, index: number) => {
        if (block.kind === 'code') {
          Column({ space: 0 }) {
            Row({ space: 6 }) {
              Text(block.meta.length > 0 ? block.meta.toLowerCase() : I18n.text('代码', 'code'))
                .fontSize(10.5)
                .fontWeight(600)
                .fontFamily('monospace')
                .fontColor(ThemeTokens.textSecondary(this.store.isDark))
                .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                .borderRadius(5)
                .backgroundColor(ThemeTokens.surfaceControlBg(this.store.isDark))

              Blank()

              if (this.isMermaidDiagram(block)) {
                Text(
                  this.isShowingMermaidSource(index)
                    ? I18n.text('图表', 'Diagram')
                    : I18n.text('源码', 'Code')
                )
                  .fontSize(11)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(ThemeTokens.accentText(this.store.isDark, this.store.settings.accent))
                  .height(22)
                  .padding({ left: 8, right: 8, top: 3 })
                  .borderRadius(6)
                  .backgroundColor(ThemeTokens.accentSoftBg(this.store.isDark, this.store.settings.accent))
                  .onClick(() => {
                    this.toggleMermaidSource(index);
                  })
              }

              Row({ space: 3 }) {
                SymbolGlyph(
                  this.copiedBlockIndex === index
                    ? $r('sys.symbol.checkmark')
                    : $r('sys.symbol.doc_text')
                )
                  .fontSize(11)
                  .fontColor([
                    this.copiedBlockIndex === index
                      ? ThemeTokens.successText(this.store.isDark)
                      : ThemeTokens.textSecondary(this.store.isDark)
                  ])
                Text(
                  this.copiedBlockIndex === index
                    ? I18n.text('已复制', 'Copied')
                    : I18n.text('复制', 'Copy')
                )
                  .fontSize(11)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(
                    this.copiedBlockIndex === index
                      ? ThemeTokens.successText(this.store.isDark)
                      : ThemeTokens.textSecondary(this.store.isDark)
                  )
              }
              .height(22)
              .padding({ left: 7, right: 7 })
              .borderRadius(6)
              .backgroundColor(ThemeTokens.surfaceControlBg(this.store.isDark))
              .onClick(() => {
                this.copyCode(block.content, index);
              })
            }
            .width('100%')
            .padding({ left: 9, right: 7, top: 5, bottom: 5 })
            .backgroundColor(ThemeTokens.codeHeaderBg(this.store.isDark))
            .border({ width: { bottom: 0.5 }, color: ThemeTokens.borderColor(this.store.isDark) })

            if (this.isMermaidDiagram(block) && !this.isShowingMermaidSource(index)) {
              MermaidView({ source: block.content, store: this.store })
            } else {
              Scroll() {
                // Single unified Text node with LRU-cached syntax tokens (32x-45x fewer ArkUI LayoutNodes during scroll!)
                Text() {
                  ForEach(cachedTokenizeCodeBlock(this.visibleCodeLines(block, index), block.meta), (tok: SyntaxToken) => {
                    Span(tok.text)
                      .fontColor(
                        syntaxTokenColor(tok.kind, this.store.isDark, ThemeTokens.textPrimary(this.store.isDark))
                      )
                  }, (tok: SyntaxToken, tIdx: number) => `${index}_${tIdx}_${tok.kind}_${tok.text.length}`)
                }
                .fontSize(this.effectiveCodeFontSize())
                .lineHeight(Math.round(this.effectiveCodeFontSize() * 1.44 * 10) / 10)
                .fontFamily('monospace')
                .copyOption(CopyOptions.LocalDevice)
              }
              .scrollable(ScrollDirection.Horizontal)
              .scrollBar(BarState.Auto)
              .width('100%')
              .padding({ left: 10, right: 10, top: 8, bottom: 9 })

              if ((block.codeLines?.length ?? 0) > MAX_COLLAPSED_CODE_LINES) {
                Row() {
                  Text(
                    this.isCodeExpanded(index)
                      ? I18n.text('收起长代码', 'Collapse code')
                      : I18n.text(
                          `展开全部 ${block.codeLines?.length ?? 0} 行`,
                          `Show all ${block.codeLines?.length ?? 0} lines`
                        )
                  )
                    .fontSize(11.5)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(ThemeTokens.accentText(this.store.isDark, this.store.settings.accent))
                }
                .width('100%')
                .justifyContent(FlexAlign.Center)
                .padding({ top: 6, bottom: 6 })
                .border({ width: { top: 0.5 }, color: ThemeTokens.borderSubtle(this.store.isDark) })
                .onClick(() => {
                  this.toggleCodeExpanded(index);
                })
              }
            }
          }
          .alignItems(HorizontalAlign.Start)
          .width('100%')
          .borderRadius(10)
          .clip(true)
          .backgroundColor(ThemeTokens.codeBlockBg(this.store.isDark))
          .border({ width: 0.7, color: ThemeTokens.borderColor(this.store.isDark) })
        } else if (block.kind === 'table') {
          Scroll() {
            Column({ space: 0 }) {
              ForEach(block.rows, (row: string[], rIdx: number) => {
                Row({ space: 0 }) {
                  ForEach(row, (cell: string, cIdx: number) => {
                    Column() {
                      this.richText(
                        cell,
                        -1.5,
                        'primary',
                        rIdx === 0 ? 600 : FontWeight.Normal,
                        this.toTextAlign(cIdx < block.colAligns.length ? block.colAligns[cIdx] : 'left')
                      )
                    }
                    .width(this.scaledTableColWidth(cIdx < block.colWidths.length ? block.colWidths[cIdx] : 110))
                    .alignItems(
                      this.toHorizontalAlign(cIdx < block.colAligns.length ? block.colAligns[cIdx] : 'left')
                    )
                    .padding({ left: 9, right: 9, top: 6.5, bottom: 6.5 })
                    .border(
                      cIdx > 0
                        ? { width: { left: 0.5 }, color: ThemeTokens.borderSubtle(this.store.isDark) }
                        : { width: 0 }
                    )
                  }, (cell: string, cIdx: number) => `${rIdx}_${cIdx}_${fnvHash(cell)}`)
                }
                .alignItems(VerticalAlign.Top)
                .backgroundColor(
                  rIdx === 0
                    ? ThemeTokens.codeHeaderBg(this.store.isDark)
                    : (rIdx % 2 === 0 ? ThemeTokens.quoteBg(this.store.isDark) : ThemeTokens.cardBg(this.store.isDark))
                )
                .border(
                  rIdx < block.rows.length - 1
                    ? {
                        width: { bottom: rIdx === 0 ? 0.8 : 0.5 },
                        color: rIdx === 0 ? ThemeTokens.borderColor(this.store.isDark) : ThemeTokens.borderSubtle(this.store.isDark)
                      }
                    : { width: 0 }
                )
              }, (row: string[], rIdx: number) => `row_${rIdx}_${hashTableRow(row)}`)
            }
            .borderRadius(10)
            .clip(true)
            .border({ width: 0.7, color: ThemeTokens.borderColor(this.store.isDark) })
          }
          .scrollable(ScrollDirection.Horizontal)
          .scrollBar(BarState.Auto)
          .width('100%')
        } else if (block.kind === 'hr') {
          Divider()
            .strokeWidth(0.7)
            .color(ThemeTokens.borderColor(this.store.isDark))
            .margin({ top: 4, bottom: 4 })
        } else if (block.kind === 'image_grid') {
          AdaptiveImageGrid({
            items: block.images,
            store: this.store,
            insets: this.insets,
            threadId: this.threadId,
            alignEnd: false
          })
        } else if (block.kind === 'heading') {
          Column({ space: 4 }) {
            this.richText(
              block.content,
              this.headingSizeDelta(block.level),
              block.level >= 6 ? 'secondary' : 'primary',
              block.level <= 3 ? FontWeight.Bold : 600
            )
            if (block.level <= 2) {
              Divider()
                .strokeWidth(block.level === 1 ? 0.8 : 0.5)
                .color(ThemeTokens.borderColor(this.store.isDark))
            }
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .margin({
            top: index === 0 ? 0 : (block.level === 1 ? 10 : (block.level === 2 ? 8 : (block.level === 3 ? 6 : 4))),
            bottom: block.level <= 2 ? 2 : 0
          })
        } else if (block.kind === 'callout') {
          Column({ space: 4 }) {
            Row({ space: 5 }) {
              SymbolGlyph(this.calloutSymbol(block.calloutKind ?? 'note'))
                .fontSize(13)
                .fontColor([this.calloutAccentColor(block.calloutKind ?? 'note')])
              Text(this.calloutTitle(block.calloutKind ?? 'note'))
                .fontSize(Math.max(12, this.fontSize - 1))
                .fontWeight(600)
                .fontColor(this.calloutAccentColor(block.calloutKind ?? 'note'))
            }
            if (block.content.length > 0) {
              this.richText(block.content, -0.5, 'primary')
            }
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .padding({ left: 11, right: 10, top: 8, bottom: 8 })
          .borderRadius(9)
          .backgroundColor(this.calloutBgColor(block.calloutKind ?? 'note'))
          .border({
            width: { left: 3, top: 0.5, right: 0.5, bottom: 0.5 },
            color: {
              left: this.calloutAccentColor(block.calloutKind ?? 'note'),
              top: ThemeTokens.borderSubtle(this.store.isDark),
              right: ThemeTokens.borderSubtle(this.store.isDark),
              bottom: ThemeTokens.borderSubtle(this.store.isDark)
            }
          })
        } else if (block.kind === 'quote') {
          Column() {
            this.richText(block.content, -0.5, 'secondary')
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .padding({ left: 11, right: 10, top: 7, bottom: 7 })
          .borderRadius({ topRight: 8, bottomRight: 8, topLeft: 2, bottomLeft: 2 })
          .backgroundColor(ThemeTokens.quoteBg(this.store.isDark))
          .border({
            width: { left: 3 },
            color: { left: ThemeTokens.quoteBarColor(this.store.isDark) }
          })
        } else if (block.kind === 'list') {
          Row({ space: 6 }) {
            if (block.meta === '☑' || block.meta === '☐') {
              SymbolGlyph(
                block.meta === '☑'
                  ? $r('sys.symbol.checkmark_square_fill')
                  : $r('sys.symbol.square')
              )
                .fontSize(14)
                .fontColor([
                  block.meta === '☑'
                    ? ThemeTokens.successText(this.store.isDark)
                    : ThemeTokens.textTertiary(this.store.isDark)
                ])
                .margin({ top: 3 })
            } else {
              Text(block.meta)
                .fontSize(block.level > 0 ? Math.max(12, this.fontSize - 1) : this.fontSize)
                .lineHeight(this.scaledLineHeight(this.fontSize))
                .fontWeight(600)
                .fontColor(
                  block.level > 0
                    ? ThemeTokens.textTertiary(this.store.isDark)
                    : ThemeTokens.accentText(this.store.isDark, this.store.settings.accent)
                )
                .constraintSize({ minWidth: 14 })
            }
            Column() {
              this.richText(block.content, 0, block.meta === '☑' ? 'secondary' : 'primary')
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)
          }
          .alignItems(VerticalAlign.Top)
          .width('100%')
          .padding({ left: 2 + Math.min(block.level, 3) * 14 })
        } else {
          Column() {
            this.richText(block.content, 0, 'primary')
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
        }
      }, (block: MdBlock, index: number) => `${index}_${block.kind}_${block.level}_${hashBlockContent(block)}_${this.copiedBlockIndex === index ? 1 : 0}_${this.isShowingMermaidSource(index) ? 1 : 0}_${this.isCodeExpanded(index) ? 1 : 0}`)

      if (this.isStreaming) {
        Text('▍')
          .fontSize(this.fontSize)
          .fontColor(ThemeTokens.accentText(this.store.isDark, this.store.settings.accent))
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }
}
