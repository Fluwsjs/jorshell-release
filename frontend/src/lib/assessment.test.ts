import { describe, expect, it } from 'vitest';
import {
  assessmentFrameworks,
  exceptionDateRange,
  findingFrameworks,
  initialExceptionForm,
  openCounts,
  trendScores,
  validateExceptionForm,
} from './assessment';
import type { AssessmentScore, Finding } from '../types';

const finding = (tags?: string[]): Finding => ({
  id: 'CA-02',
  category: 'Conditional Access',
  title: 'MFA',
  severity: 'High',
  status: 'Pass',
  detail: null,
  recommendation: null,
  affectedObjects: [],
  affectedCount: 0,
  reference: null,
  tags,
});

describe('frameworks', () => {
  it('lists only the frameworks that occur, also for findings of an older assessment without tags', () => {
    expect(assessmentFrameworks([finding(['SCuBA:MS.AAD.3.2v2']), finding()])).toEqual(['SCuBA']);
    expect(assessmentFrameworks([finding()])).toEqual([]);
  });
});

describe('openCounts', () => {
  const counts = { Pass: 3, Fail: 4, Warning: 2, NotApplicable: 0, Error: 0 };
  it('takes the accepted risks out of not in order and attention', () => {
    const summary: AssessmentScore = { score: 50, counts, categories: [], accepted: 2, acceptedByStatus: { Fail: 1, Warning: 1 } };
    expect(openCounts(summary)).toEqual({ fail: 3, warning: 1, accepted: 2 });
  });
  it('reads an older assessment without accepted risks', () => {
    expect(openCounts({ score: 50, counts, categories: [] })).toEqual({ fail: 4, warning: 2, accepted: 0 });
  });
});

describe('exception form', () => {
  const today = new Date(2026, 11, 19);
  it('suggests six months ahead and allows tomorrow up to twelve months', () => {
    expect(exceptionDateRange(today)).toEqual({ min: '2026-12-20', max: '2027-12-19', suggested: '2027-06-19' });
  });
  it('checks the reason and the end date', () => {
    expect(validateExceptionForm({ severity: '', accept: true, until: '2027-06-19', reason: 'ok' }, today)).toEqual({
      reason: 'Geef een reden van 3 tot 500 tekens.',
    });
    expect(validateExceptionForm({ severity: '', accept: true, until: '2026-12-19', reason: 'Een reden' }, today).until).toMatch(
      /na vandaag/,
    );
    expect(validateExceptionForm({ severity: '', accept: true, until: '2027-12-20', reason: 'Een reden' }, today).until).toMatch(
      /12 maanden/,
    );
    expect(validateExceptionForm({ severity: '', accept: false, until: '', reason: 'Een reden' }, today).severity).toBeDefined();
    expect(validateExceptionForm({ severity: 'High', accept: false, until: '', reason: 'Een reden' }, today)).toEqual({});
  });
});

describe('trend', () => {
  const point = (score: number | null, n: number) => ({ id: `a${n}`, startedAt: `2026-12-0${n}`, score });
  it('draws nothing for 0 or 1 points and every score for 6', () => {
    expect(trendScores(undefined)).toBeNull();
    expect(trendScores([point(70, 1)])).toBeNull();
    expect(trendScores([1, 2, 3, 4, 5, 6].map((n) => point(60 + n, n)))).toEqual([61, 62, 63, 64, 65, 66]);
  });
});

describe('framework filter', () => {
  it('keeps only the findings with a label of the chosen framework', () => {
    const findings = [finding(['SCuBA:MS.AAD.1.1v1']), finding(['CIS:1.1.1']), finding()];
    expect(findings.filter((f) => findingFrameworks(f).includes('SCuBA'))).toHaveLength(1);
    expect(assessmentFrameworks(findings)).toEqual(['CIS', 'SCuBA']);
  });
});

describe('exception dialog', () => {
  it('fills in the existing exception, or starts empty with the suggested date', () => {
    const existing = {
      checkId: 'CA-03',
      severity: 'Low' as const,
      accepted: true,
      until: '2027-03-01',
      reason: 'Oude scanner',
      updatedAt: '2026-12-19T10:00:00Z',
      updatedBy: 'CONTOSO\\jordy',
    };
    expect(initialExceptionForm(existing, '2027-06-19')).toEqual({
      severity: 'Low',
      accept: true,
      until: '2027-03-01',
      reason: 'Oude scanner',
    });
    expect(initialExceptionForm(undefined, '2027-06-19')).toEqual({ severity: '', accept: false, until: '2027-06-19', reason: '' });
  });
});

describe('coverageGaps', () => {
  it('names the reasons with their counts, and nothing for an old assessment', async () => {
    const { coverageGaps } = await import('../components/AssessmentView');
    expect(coverageGaps({ NotLicensed: 2, PermissionDenied: 1, Skipped: 0, Unsupported: 0, Error: 0 })).toBe(
      '2 geen licentie, 1 geen recht',
    );
    expect(coverageGaps(undefined)).toBe('');
  });
});
