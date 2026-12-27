export type SyntaxTokenKind = 'plain' | 'keyword' | 'string' | 'comment' | 'number' | 'type';

export interface SyntaxToken {
  text: string;
  kind: SyntaxTokenKind;
}

const TS_KEYWORDS: Set<string> = new Set([
  'import', 'export', 'from', 'default', 'as', 'const', 'let', 'var', 'function', 'return',
  'if', 'else', 'for', 'while', 'do', 'switch', 'case', 'break', 'continue', 'try', 'catch',
  'finally', 'throw', 'new', 'class', 'struct', 'interface', 'type', 'enum', 'extends',
  'implements', 'public', 'private', 'protected', 'readonly', 'static', 'async', 'await',
  'true', 'false', 'null', 'undefined', 'void', 'this', 'super', 'typeof', 'instanceof', 'in', 'of'
]);

const PY_KEYWORDS: Set<string> = new Set([
  'def', 'class', 'import', 'from', 'as', 'return', 'if', 'elif', 'else', 'for', 'while',
  'break', 'continue', 'pass', 'try', 'except', 'finally', 'raise', 'with', 'yield', 'lambda',
  'async', 'await', 'and', 'or', 'not', 'in', 'is', 'None', 'True', 'False', 'self'
]);

const CLIKE_KEYWORDS: Set<string> = new Set([
  'if', 'else', 'for', 'while', 'do', 'switch', 'case', 'break', 'continue', 'return',
  'class', 'struct', 'enum', 'union', 'public', 'private', 'protected', 'static', 'const',
  'final', 'void', 'int', 'long', 'float', 'double', 'bool', 'boolean', 'char', 'auto',
  'fn', 'let', 'mut', 'pub', 'use', 'mod', 'impl', 'trait', 'match', 'func', 'var', 'package',
  'go', 'defer', 'chan', 'range', 'true', 'false', 'null', 'nil', 'nullptr', 'new', 'this', 'self'
]);

const SHELL_KEYWORDS: Set<string> = new Set([
  'if', 'then', 'else', 'elif', 'fi', 'for', 'in', 'do', 'done', 'while', 'case', 'esac',
  'function', 'export', 'local', 'return', 'echo', 'exit', 'set', 'unset', 'cd', 'git', 'npm', 'pnpm', 'hvigorw'
]);

const SQL_KEYWORDS: Set<string> = new Set([
  'SELECT', 'FROM', 'WHERE', 'JOIN', 'LEFT', 'RIGHT', 'INNER', 'OUTER', 'ON', 'GROUP', 'BY',
  'ORDER', 'LIMIT', 'INSERT', 'INTO', 'VALUES', 'UPDATE', 'SET', 'DELETE', 'CREATE', 'TABLE',
  'ALTER', 'DROP', 'INDEX', 'AND', 'OR', 'NOT', 'NULL', 'AS', 'DISTINCT', 'HAVING', 'UNION'
]);

const EMPTY_SET: Set<string> = new Set();

// Bounded LRU cache so scrolling/re-rendering code blocks is O(1) zero-CPU!
const MAX_TOKEN_LINE_CACHE = 1200;
const tokenLineCache: Map<string, SyntaxToken[]> = new Map();

export function normalizeCodeLanguage(rawLang: string): string {
  const lower = rawLang.trim().toLowerCase();
  if (lower.length === 0) {
    return '';
  }
  if (
    lower === 'ts' || lower === 'tsx' || lower === 'typescript' ||
    lower === 'ets' || lower === 'arkts' ||
    lower === 'js' || lower === 'jsx' || lower === 'javascript' || lower === 'mjs'
  ) {
    return 'ts';
  }
  if (lower === 'py' || lower === 'python') {
    return 'py';
  }
  if (lower === 'sh' || lower === 'bash' || lower === 'zsh' || lower === 'shell' || lower === 'console') {
    return 'shell';
  }
  if (lower === 'json' || lower === 'json5' || lower === 'jsonc') {
    return 'json';
  }
  if (lower === 'sql' || lower === 'sqlite' || lower === 'postgres') {
    return 'sql';
  }
  if (lower === 'yml' || lower === 'yaml' || lower === 'toml') {
    return 'yaml';
  }
  if (lower === 'xml' || lower === 'html' || lower === 'svg') {
    return 'xml';
  }
  if (lower === 'css' || lower === 'scss' || lower === 'less') {
    return 'css';
  }
  if (
    lower === 'c' || lower === 'cpp' || lower === 'c++' || lower === 'h' ||
    lower === 'java' || lower === 'kt' || lower === 'kotlin' ||
    lower === 'swift' || lower === 'rs' || lower === 'rust' || lower === 'go' || lower === 'golang'
  ) {
    return 'clike';
  }
  return '';
}

function keywordSetFor(lang: string): Set<string> {
  if (lang === 'ts') return TS_KEYWORDS;
  if (lang === 'py') return PY_KEYWORDS;
  if (lang === 'clike') return CLIKE_KEYWORDS;
  if (lang === 'shell') return SHELL_KEYWORDS;
  if (lang === 'sql') return SQL_KEYWORDS;
  return EMPTY_SET;
}

function isIdentStart(c: number): boolean {
  return (c >= 65 && c <= 90) || (c >= 97 && c <= 122) || c === 95 || c === 36 || c === 64;
}

function isIdentChar(c: number): boolean {
  return (c >= 65 && c <= 90) || (c >= 97 && c <= 122) || (c >= 48 && c <= 57) || c === 95 || c === 36;
}

function isNumTail(c: number): boolean {
  return (c >= 48 && c <= 57) || (c >= 65 && c <= 70) || (c >= 97 && c <= 102) ||
    c === 120 || c === 88 || c === 111 || c === 79 || c === 98 || c === 66 || c === 95 || c === 46;
}

function isPascalType(word: string): boolean {
  if (word.length <= 1) {
    return false;
  }
  const first = word.charCodeAt(0);
  if (first < 65 || first > 90) {
    return false;
  }
  for (let i = 1; i < word.length; i++) {
    const c = word.charCodeAt(i);
    if (!((c >= 65 && c <= 90) || (c >= 97 && c <= 122) || (c >= 48 && c <= 57) || c === 95)) {
      return false;
    }
  }
  return true;
}

/**
 * High-speed O(N) single-pass ArkTS syntax tokenizer with branchless ASCII checks,
 * O(1) Set keyword lookup, and bounded LRU line memoization.
 */
export function tokenizeCodeLine(line: string, rawLang: string): SyntaxToken[] {
  const lang = normalizeCodeLanguage(rawLang);
  if (line.length === 0 || lang.length === 0 || line.length > 500) {
    return [{ text: line.length > 0 ? line : ' ', kind: 'plain' }];
  }

  const cacheKey = `${lang}\0${line}`;
  const cached = tokenLineCache.get(cacheKey);
  if (cached !== undefined) {
    // True O(1) LRU promotion
    tokenLineCache.delete(cacheKey);
    tokenLineCache.set(cacheKey, cached);
    return cached;
  }

  const tokens: SyntaxToken[] = [];
  const push = (text: string, kind: SyntaxTokenKind): void => {
    if (text.length === 0) {
      return;
    }
    if (tokens.length > 0 && tokens[tokens.length - 1].kind === kind) {
      tokens[tokens.length - 1].text += text;
    } else {
      tokens.push({ text, kind });
    }
  };

  const hashComment = lang === 'py' || lang === 'yaml' || lang === 'shell';
  const slashComment = lang === 'ts' || lang === 'clike' || lang === 'json' || lang === 'css';
  const sqlComment = lang === 'sql';
  const keywords = keywordSetFor(lang);
  const len = line.length;
  let i = 0;

  while (i < len) {
    const code = line.charCodeAt(i);

    if (slashComment && code === 47 && i + 1 < len && line.charCodeAt(i + 1) === 47) {
      push(line.substring(i), 'comment');
      break;
    }
    if (hashComment && code === 35) {
      push(line.substring(i), 'comment');
      break;
    }
    if (sqlComment && code === 45 && i + 1 < len && line.charCodeAt(i + 1) === 45) {
      push(line.substring(i), 'comment');
      break;
    }
    if (slashComment && code === 47 && i + 1 < len && line.charCodeAt(i + 1) === 42) {
      const end = line.indexOf('*/', i + 2);
      if (end >= 0) {
        push(line.substring(i, end + 2), 'comment');
        i = end + 2;
      } else {
        push(line.substring(i), 'comment');
        break;
      }
      continue;
    }
    if (code === 34 || code === 39 || (code === 96 && (lang === 'ts' || lang === 'shell'))) {
      let j = i + 1;
      while (j < len) {
        const jc = line.charCodeAt(j);
        if (jc === 92) {
          j += 2;
          continue;
        }
        if (jc === code) {
          j += 1;
          break;
        }
        j += 1;
      }
      push(line.substring(i, j), 'string');
      i = j;
      continue;
    }
    if (lang === 'xml' && code === 60) {
      const end = line.indexOf('>', i + 1);
      if (end >= 0) {
        push(line.substring(i, end + 1), 'keyword');
        i = end + 1;
        continue;
      }
    }
    if (code >= 48 && code <= 57 && (i === 0 || !isIdentChar(line.charCodeAt(i - 1)))) {
      let j = i + 1;
      while (j < len && isNumTail(line.charCodeAt(j))) {
        j += 1;
      }
      push(line.substring(i, j), 'number');
      i = j;
      continue;
    }
    if (isIdentStart(code)) {
      let j = i + 1;
      while (j < len && isIdentChar(line.charCodeAt(j))) {
        j += 1;
      }
      const word = line.substring(i, j);
      if (code === 64) {
        push(word, 'keyword');
      } else if (lang === 'sql' ? keywords.has(word.toUpperCase()) : keywords.has(word)) {
        push(word, 'keyword');
      } else if (lang === 'json' && (word === 'true' || word === 'false' || word === 'null')) {
        push(word, 'keyword');
      } else if (isPascalType(word)) {
        push(word, 'type');
      } else {
        push(word, 'plain');
      }
      i = j;
      continue;
    }

    push(line.charAt(i), 'plain');
    i += 1;
  }

  const out: SyntaxToken[] = tokens.length > 0 ? tokens : [{ text: ' ', kind: 'plain' }];
  if (tokenLineCache.size >= MAX_TOKEN_LINE_CACHE) {
    const oldest = tokenLineCache.keys().next().value as string | undefined;
    if (oldest !== undefined) {
      tokenLineCache.delete(oldest);
    }
  }
  tokenLineCache.set(cacheKey, out);
  return out;
}

export function syntaxTokenColor(kind: SyntaxTokenKind, isDark: boolean, plainColor: string): string {
  if (kind === 'keyword') {
    return isDark ? '#C792EA' : '#7C3AED';
  }
  if (kind === 'string') {
    return isDark ? '#A6E3A1' : '#15803D';
  }
  if (kind === 'comment') {
    return isDark ? '#7A869A' : '#6B7280';
  }
  if (kind === 'number') {
    return isDark ? '#FAB387' : '#C2410C';
  }
  if (kind === 'type') {
    return isDark ? '#89B4FA' : '#0369A1';
  }
  return plainColor;
}
