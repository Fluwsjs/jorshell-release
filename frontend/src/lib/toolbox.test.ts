import { describe, expect, it } from 'vitest';
import { targetProblem } from './targets';
import { addRecent, pingSeries, RECENT_MAX, ticketText } from './toolbox';
import type { CheckResult } from '../types';

describe('targetProblem', () => {
  it.each([
    ['host', 'mail.contoso.nl'],
    ['host', 'server01'],
    ['host', '192.168.1.10'],
    ['host', '2001:db8::1'],
    ['host', 'bücher.de'],
    ['ip', '10.0.0.1'],
    ['ip', 'fe80::1'],
    ['cidr', '192.168.1.0/24'],
    ['cidr', '2001:db8::/48'],
    ['url', 'https://www.contoso.nl/pad?x=1'],
    ['url', 'http://[2001:db8::1]:8080/'],
    ['port', '443'],
  ] as const)('accepts %s %s', (type, value) => {
    expect(targetProblem(type, value)).toBeNull();
  });

  it.each([
    ['host', 'contoso.nl; rm -rf /'],
    ['host', '$(calc)'],
    ['host', '<script>alert(1)</script>'],
    ['host', 'contoso.nl|whoami'],
    ['host', '..\\..\\windows'],
    ['host', '1.2.3.999'],
    ['ip', 'fe80::1%12'],
    ['ip', 'contoso.nl'],
    ['cidr', '10.0.0.0/33'],
    ['cidr', '10.0.0.0'],
    ['url', 'ftp://contoso.nl'],
    ['url', 'https://user:pw@contoso.nl'],
    ['url', 'javascript:alert(1)'],
    ['port', '0'],
    ['port', '65536'],
    ['port', '443 ; calc'],
  ] as const)('refuses %s %s', (type, value) => {
    expect(targetProblem(type, value)).not.toBeNull();
  });

  it('leaves an empty field to the required check', () => {
    expect(targetProblem('host', '  ')).toBeNull();
  });
});

describe('recent targets', () => {
  it('keeps the newest first, without duplicates, at most ten', () => {
    let list: string[] = [];
    for (let i = 0; i < 12; i++) list = addRecent(list, `host${i}.contoso.nl`);
    list = addRecent(list, 'HOST5.contoso.nl');
    expect(list).toHaveLength(RECENT_MAX);
    expect(list[0]).toBe('HOST5.contoso.nl');
    expect(list.filter((item) => item.toLowerCase() === 'host5.contoso.nl')).toHaveLength(1);
  });
});

describe('ticketText', () => {
  it('has the tool, the target and per check the status and summary, but no raw data', () => {
    const text = ticketText('DNS lookup', 'contoso.nl', '2026-12-17T13:05:00Z', [
      { check: 'dns.mx', target: 'contoso.nl', status: 'Pass', summary: '1 MX-record', evidence: { secret: 'geheim' }, durationMs: 4 },
      { check: 'dns.caa', target: 'contoso.nl', status: 'Info', summary: 'Geen CAA-records', evidence: null, durationMs: 2 },
    ]);
    expect(text).toContain('JorShell Toolbox: DNS lookup');
    expect(text).toContain('Doel: contoso.nl');
    expect(text).toContain('[Goed] 1 MX-record');
    expect(text).toContain('[Info] Geen CAA-records');
    expect(text).not.toContain('geheim');
  });
});

describe('pingSeries', () => {
  const check = (evidence: unknown, name = 'ping.summary'): CheckResult => ({
    check: name,
    target: 'x',
    status: 'Pass',
    summary: 's',
    evidence,
    durationMs: 0,
  });
  it('draws the round trip times of a ping with at least two answers', () => {
    expect(pingSeries(check({ rtts: [4, 5, 7] }))).toEqual([4, 5, 7]);
    expect(pingSeries(check({ rtts: [4] }))).toBeNull();
    expect(pingSeries(check({ rtts: [4, 5] }, 'dns.a'))).toBeNull();
    expect(pingSeries(check(null))).toBeNull();
  });
});
