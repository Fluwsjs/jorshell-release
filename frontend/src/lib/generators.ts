import type { ActionManifest } from '../types';

/**
 * The Generators of the Toolbox: everything runs in the browser, nothing goes to the server or is
 * stored (no run, no run history), so a generated password or decoded text stays on this screen.
 */
export const GENERATORS_TOOL: ActionManifest = {
  id: 'local.generators',
  name: 'Generators',
  description: 'Wachtwoord, GUID, hash (SHA), Base64 en URL coderen, en Unix- en Windows-tijd omzetten. Werkt in je browser: er gaat niets naar de server.',
  product: 'Toolbox',
  category: 'Hulpmiddelen',
  risk: 'read',
  supportsWhatIf: false,
  services: [],
  parameters: [],
  icon: 'dices',
};

export const PASSWORD_MIN = 8;
export const PASSWORD_MAX = 128;
/** The largest text the hash and coding tools accept, in bytes (UTF-8). */
export const MAX_INPUT_BYTES = 1_000_000;

const SETS = {
  lower: 'abcdefghijklmnopqrstuvwxyz',
  upper: 'ABCDEFGHIJKLMNOPQRSTUVWXYZ',
  digits: '0123456789',
  symbols: '!@#$%^&*()-_=+[]{};:,.?/',
} as const;
/** Characters people mix up when they read or type a password: 0/O/o, 1/l/I, and |. */
const AMBIGUOUS = /[0Oo1lI|]/g;

export type PasswordSet = keyof typeof SETS;

export interface PasswordOptions {
  length: number;
  sets: PasswordSet[];
  avoidAmbiguous: boolean;
}

/** Fills the array with random values; tests pass their own. */
export type RandomSource = (array: Uint32Array<ArrayBuffer>) => void;
const cryptoRandom: RandomSource = (array) => {
  crypto.getRandomValues(array);
};

/** A uniform random number below max, without the bias of a plain modulo. */
export function randomBelow(max: number, random: RandomSource = cryptoRandom): number {
  const limit = Math.floor(0x1_0000_0000 / max) * max;
  const buffer = new Uint32Array(1);
  do random(buffer);
  while (buffer[0] >= limit);
  return buffer[0] % max;
}

/** A password with at least one character of every chosen set, shuffled. Throws on invalid options. */
export function generatePassword(options: PasswordOptions, random: RandomSource = cryptoRandom): string {
  const { length, avoidAmbiguous } = options;
  if (!Number.isInteger(length) || length < PASSWORD_MIN || length > PASSWORD_MAX) {
    throw new Error(`De lengte is ${PASSWORD_MIN} tot ${PASSWORD_MAX} tekens.`);
  }
  const sets = [...new Set(options.sets)].map((name) => (avoidAmbiguous ? SETS[name].replace(AMBIGUOUS, '') : SETS[name]));
  if (sets.length === 0) throw new Error('Kies minstens één soort tekens.');
  const all = sets.join('');
  const chars = sets.map((set) => set[randomBelow(set.length, random)]);
  while (chars.length < length) chars.push(all[randomBelow(all.length, random)]);
  for (let i = chars.length - 1; i > 0; i--) {
    const j = randomBelow(i + 1, random);
    [chars[i], chars[j]] = [chars[j], chars[i]];
  }
  return chars.join('');
}

export const newGuid = (): string => crypto.randomUUID();

const utf8Length = (text: string) => new TextEncoder().encode(text).length;

function checkSize(text: string) {
  if (utf8Length(text) > MAX_INPUT_BYTES) throw new Error('De tekst is groter dan 1 MB.');
}

export type HashAlgorithm = 'SHA-1' | 'SHA-256' | 'SHA-512';

/** The hash of the UTF-8 bytes of the text, as lowercase hex. */
export async function hashText(algorithm: HashAlgorithm, text: string): Promise<string> {
  checkSize(text);
  const digest = await crypto.subtle.digest(algorithm, new TextEncoder().encode(text));
  return [...new Uint8Array(digest)].map((byte) => byte.toString(16).padStart(2, '0')).join('');
}

export function encodeBase64(text: string): string {
  checkSize(text);
  const bytes = new TextEncoder().encode(text);
  let binary = '';
  for (let i = 0; i < bytes.length; i += 0x8000) binary += String.fromCharCode(...bytes.subarray(i, i + 0x8000));
  return btoa(binary);
}

/** Decodes Base64 and Base64url (as in a JWT) to UTF-8 text; throws when it is neither. */
export function decodeBase64(text: string): string {
  checkSize(text);
  const clean = text.replace(/\s/g, '').replace(/-/g, '+').replace(/_/g, '/');
  if (!/^[A-Za-z0-9+/]*={0,2}$/.test(clean) || clean.replace(/=+$/, '').length % 4 === 1) {
    throw new Error('Dit is geen geldige Base64.');
  }
  const padded = clean.replace(/=+$/, '').padEnd(Math.ceil(clean.replace(/=+$/, '').length / 4) * 4, '=');
  const binary = atob(padded);
  const bytes = Uint8Array.from(binary, (char) => char.charCodeAt(0));
  try {
    return new TextDecoder('utf-8', { fatal: true }).decode(bytes);
  } catch {
    throw new Error('De Base64 is geldig, maar de inhoud is geen tekst (UTF-8): het is binaire data.');
  }
}

export function encodeUrl(text: string): string {
  checkSize(text);
  return encodeURIComponent(text);
}

export function decodeUrl(text: string): string {
  checkSize(text);
  try {
    return decodeURIComponent(text.replace(/\+/g, ' '));
  } catch {
    throw new Error('Dit is geen geldige URL-codering (een % zonder twee hexadecimale tekens).');
  }
}

/** 100-nanosecond intervals between 1601-01-01 (Windows FILETIME, AD) and 1970-01-01 (Unix). */
const FILETIME_UNIX_OFFSET = 116_444_736_000_000_000n;
/** In AD, 0 and the largest 64-bit number mean "never" (accountExpires, lastLogonTimestamp). */
const FILETIME_NEVER = 9_223_372_036_854_775_807n;

export type TimeKind = 'unix-seconds' | 'unix-milliseconds' | 'filetime' | 'date' | 'never';

export interface ParsedTime {
  kind: TimeKind;
  date: Date | null;
}

export const TIME_KIND_LABEL: Record<TimeKind, string> = {
  'unix-seconds': 'Unix-tijd in seconden',
  'unix-milliseconds': 'Unix-tijd in milliseconden',
  filetime: 'Windows FILETIME / AD-tijd (100 ns sinds 1601)',
  date: 'Datum en tijd',
  never: 'AD-waarde voor "nooit"',
};

/**
 * Reads a time as Unix seconds (up to 11 digits), Unix milliseconds (12 to 14), Windows FILETIME
 * or AD time (17 or 18 digits, as lastLogonTimestamp or pwdLastSet), or an ISO date. Null when unknown.
 */
export function parseTime(input: string): ParsedTime | null {
  const text = input.trim();
  if (/^\d+$/.test(text)) {
    const digits = text.replace(/^0+(?=\d)/, '').length;
    const value = BigInt(text);
    if (value === 0n || value === FILETIME_NEVER) return { kind: 'never', date: null };
    const [kind, ms]: [TimeKind, bigint] | [null, null] =
      digits <= 11
        ? ['unix-seconds', value * 1000n]
        : digits <= 14
          ? ['unix-milliseconds', value]
          : digits <= 19
            ? ['filetime', (value - FILETIME_UNIX_OFFSET) / 10_000n]
            : [null, null];
    if (kind === null) return null;
    const date = new Date(Number(ms));
    return Number.isNaN(date.getTime()) ? null : { kind, date };
  }
  if (!/^\d{4}-\d{2}-\d{2}/.test(text)) return null;
  const date = new Date(text);
  return Number.isNaN(date.getTime()) ? null : { kind: 'date', date };
}

export interface TimeFormats {
  utc: string;
  local: string;
  unixSeconds: string;
  unixMilliseconds: string;
  fileTime: string;
}

export function formatTime(date: Date): TimeFormats {
  const ms = BigInt(date.getTime());
  return {
    utc: date.toISOString(),
    local: date.toLocaleString('nl-NL', { dateStyle: 'full', timeStyle: 'medium' }),
    unixSeconds: String(Math.floor(date.getTime() / 1000)),
    unixMilliseconds: String(date.getTime()),
    fileTime: String(ms * 10_000n + FILETIME_UNIX_OFFSET),
  };
}
