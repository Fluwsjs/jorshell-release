import { describe, expect, it } from 'vitest';
import { clamp, cx, formatDuration, personName, safeColor } from './util';
import { describeDetection, formatSize } from './packages';
import type { IntunePackage } from '../types';

describe('safeColor', () => {
  it('accepts only #RRGGBB, so a tenant color cannot inject CSS', () => {
    expect(safeColor('#3B82F6')).toBe('#3B82F6');
    expect(safeColor('red; background: url(x)')).toBe('#8DA1BF');
    expect(safeColor('#fff')).toBe('#8DA1BF');
    expect(safeColor(undefined)).toBe('#8DA1BF');
  });
});

describe('small helpers', () => {
  it('joins class names without falsy values', () => {
    expect(cx('a', false, null, undefined, 'b')).toBe('a b');
  });

  it('keeps a value between its bounds', () => {
    expect([clamp(-1, 0, 10), clamp(5, 0, 10), clamp(11, 0, 10)]).toEqual([0, 5, 10]);
  });

  it('shows the person without computer or domain', () => {
    expect(personName('PC01\\beheerder')).toBe('beheerder');
    expect(personName('anna@contoso.example')).toBe('anna@contoso.example');
  });

  it('formats durations in Dutch', () => {
    expect(formatDuration(250)).toBe('250 ms');
    expect(formatDuration(1543)).toBe('1,5 s');
  });

  it('formats package sizes', () => {
    expect(formatSize(10)).toBe('1 kB');
    expect(formatSize(5 * 1024 ** 2)).toBe('5.0 MB');
    expect(formatSize(2.5 * 1024 ** 3)).toBe('2.5 GB');
  });
});

describe('describeDetection', () => {
  const detection = (value: IntunePackage['detection']) => describeDetection({ detection: value } as IntunePackage);

  it('describes every kind of detection rule', () => {
    expect(detection({ type: 'msi', productCode: '{ABC}' })).toBe('MSI-productcode {ABC}');
    expect(detection({ type: 'app', name: '7-Zip', version: '24.08' })).toBe("App '7-Zip' 24.08 of nieuwer in de lijst met apps");
    expect(detection({ type: 'file', path: 'C:\\Program Files\\7-Zip', name: '7z.exe' })).toBe('Bestand C:\\Program Files\\7-Zip\\7z.exe');
  });
});
