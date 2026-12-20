import { describe, expect, it } from 'vitest';
import {
  decodeBase64,
  decodeUrl,
  encodeBase64,
  encodeUrl,
  formatTime,
  generatePassword,
  hashText,
  newGuid,
  parseTime,
  randomBelow,
} from './generators';

describe('generatePassword', () => {
  it('has the length and a character of every chosen set', () => {
    for (let i = 0; i < 50; i++) {
      const password = generatePassword({ length: 12, sets: ['lower', 'upper', 'digits', 'symbols'], avoidAmbiguous: false });
      expect(password).toHaveLength(12);
      expect(password).toMatch(/[a-z]/);
      expect(password).toMatch(/[A-Z]/);
      expect(password).toMatch(/\d/);
      expect(password).toMatch(/[^a-zA-Z0-9]/);
    }
  });

  it('leaves out characters people mix up', () => {
    const password = generatePassword({ length: 128, sets: ['lower', 'upper', 'digits'], avoidAmbiguous: true });
    expect(password).not.toMatch(/[0Oo1lI|]/);
  });

  it('refuses a length outside 8 to 128 and no sets', () => {
    expect(() => generatePassword({ length: 7, sets: ['lower'], avoidAmbiguous: false })).toThrow('8 tot 128');
    expect(() => generatePassword({ length: 129, sets: ['lower'], avoidAmbiguous: false })).toThrow('8 tot 128');
    expect(() => generatePassword({ length: 12, sets: [], avoidAmbiguous: false })).toThrow('minstens één');
  });

  it('draws again instead of taking a biased value', () => {
    // 0xFFFFFFFF is above the largest multiple of 10 below 2^32, so it is skipped.
    const values = [0xffffffff, 23];
    const random = (array: Uint32Array) => {
      array[0] = values.shift() ?? 0;
    };
    expect(randomBelow(10, random)).toBe(3);
  });
});

describe('GUID and hash', () => {
  it('makes a version 4 GUID', () => {
    expect(newGuid()).toMatch(/^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/);
  });

  it('hashes the UTF-8 bytes (FIPS 180 test vector "abc")', async () => {
    expect(await hashText('SHA-256', 'abc')).toBe('ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad');
    expect(await hashText('SHA-1', 'abc')).toBe('a9993e364706816aba3e25717850c26c9cd0d89d');
  });
});

describe('Base64 and URL', () => {
  it('round-trips text with accents and emoji', () => {
    const text = 'Één café ☕';
    expect(decodeBase64(encodeBase64(text))).toBe(text);
    expect(encodeBase64('abc')).toBe('YWJj');
  });

  it('reads Base64url without padding, as in a JWT', () => {
    expect(decodeBase64('eyJhbGciOiJIUzI1NiJ9')).toBe('{"alg":"HS256"}');
    expect(decodeBase64('YWI')).toBe('ab');
  });

  it('refuses invalid Base64 and binary content', () => {
    expect(() => decodeBase64('abc$')).toThrow('geen geldige Base64');
    expect(() => decodeBase64('A')).toThrow('geen geldige Base64');
    expect(() => decodeBase64('/w==')).toThrow('binaire data');
  });

  it('codes and decodes URLs, and refuses a broken %', () => {
    expect(encodeUrl('a b&c=ü')).toBe('a%20b%26c%3D%C3%BC');
    expect(decodeUrl('a+b%26c')).toBe('a b&c');
    expect(() => decodeUrl('%zz')).toThrow('geen geldige URL-codering');
  });

  it('refuses more than 1 MB', () => {
    expect(() => encodeBase64('x'.repeat(1_000_001))).toThrow('1 MB');
  });
});

describe('parseTime', () => {
  it('reads Unix seconds, milliseconds, FILETIME and ISO', () => {
    expect(parseTime('1700000000')).toEqual({ kind: 'unix-seconds', date: new Date('2023-11-14T22:13:20Z') });
    expect(parseTime('1700000000000')?.kind).toBe('unix-milliseconds');
    // 2023-11-14T22:13:20Z as FILETIME: (1700000000 * 10^7) + 116444736000000000.
    expect(parseTime('133444736000000000')).toEqual({ kind: 'filetime', date: new Date('2023-11-14T22:13:20Z') });
    expect(parseTime('2024-02-29T12:00:00Z')?.date?.toISOString()).toBe('2024-02-29T12:00:00.000Z');
  });

  it('knows the AD values for never, and refuses nonsense', () => {
    expect(parseTime('0')).toEqual({ kind: 'never', date: null });
    expect(parseTime('9223372036854775807')).toEqual({ kind: 'never', date: null });
    expect(parseTime('morgen')).toBeNull();
    expect(parseTime('123456789012345678901')).toBeNull();
  });

  it('formats a moment in every notation', () => {
    const formats = formatTime(new Date('2023-11-14T22:13:20Z'));
    expect(formats.utc).toBe('2023-11-14T22:13:20.000Z');
    expect(formats.unixSeconds).toBe('1700000000');
    expect(formats.unixMilliseconds).toBe('1700000000000');
    expect(formats.fileTime).toBe('133444736000000000');
  });
});
