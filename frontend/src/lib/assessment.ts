import type { AssessmentException, AssessmentScore, Finding, FindingEffort, TrendPoint } from '../types';

/** Dutch names of the effort of a finding; PowerShell has its own copy ($JorEffortLabels). */
export const EFFORT_LABEL: Record<FindingEffort, string> = {
  QuickWin: 'Snelle winst',
  ShortTerm: 'Korte termijn',
  Project: 'Project',
};

export type FrameworkKey = 'CIS' | 'SCuBA';

export const FRAMEWORK_LABEL: Record<FrameworkKey, string> = {
  CIS: 'CIS',
  SCuBA: 'CISA SCuBA',
};

/** The frameworks a finding has a label of. */
export function findingFrameworks(finding: Finding): FrameworkKey[] {
  const keys = new Set<FrameworkKey>();
  for (const tag of finding.tags ?? []) {
    const key = tag.split(':')[0];
    if (key === 'CIS' || key === 'SCuBA') keys.add(key);
  }
  return [...keys];
}

/** The frameworks that occur in an assessment, CIS first. */
export function assessmentFrameworks(findings: Finding[]): FrameworkKey[] {
  const present = new Set(findings.flatMap(findingFrameworks));
  return (['CIS', 'SCuBA'] as FrameworkKey[]).filter((key) => present.has(key));
}

/** Whether a finding is an accepted risk that has not expired. */
export function isAccepted(finding: Finding): boolean {
  return Boolean(finding.exception && !finding.exception.expired);
}

/** Not in order and attention without the accepted risks, and how many are accepted (0 for older assessments). */
export function openCounts(summary: AssessmentScore): { fail: number; warning: number; accepted: number } {
  const byStatus = summary.acceptedByStatus ?? { Fail: 0, Warning: 0 };
  return {
    fail: summary.counts.Fail - byStatus.Fail,
    warning: summary.counts.Warning - byStatus.Warning,
    accepted: summary.accepted ?? 0,
  };
}

/** yyyy-MM-dd of a local date. */
export function isoDate(date: Date): string {
  const pad = (n: number) => String(n).padStart(2, '0');
  return `${date.getFullYear()}-${pad(date.getMonth() + 1)}-${pad(date.getDate())}`;
}

/** The first and last allowed end date of an accepted risk: tomorrow up to 12 months ahead (the server checks too). */
export function exceptionDateRange(today: Date = new Date()): { min: string; max: string; suggested: string } {
  const day = new Date(today.getFullYear(), today.getMonth(), today.getDate());
  const plusMonths = (months: number) => new Date(day.getFullYear(), day.getMonth() + months, day.getDate());
  const tomorrow = new Date(day.getFullYear(), day.getMonth(), day.getDate() + 1);
  return { min: isoDate(tomorrow), max: isoDate(plusMonths(12)), suggested: isoDate(plusMonths(6)) };
}

export interface ExceptionForm {
  severity: string;
  accept: boolean;
  until: string;
  reason: string;
}

/** Problems per field for direct feedback; the server stays the judge. */
export function validateExceptionForm(form: ExceptionForm, today: Date = new Date()): Record<string, string> {
  const problems: Record<string, string> = {};
  const reason = form.reason.trim();
  if (reason.length < 3 || reason.length > 500) problems.reason = 'Geef een reden van 3 tot 500 tekens.';
  if (form.accept) {
    const range = exceptionDateRange(today);
    if (!/^\d{4}-\d{2}-\d{2}$/.test(form.until)) problems.until = 'Geef een einddatum.';
    else if (form.until < range.min) problems.until = 'De einddatum moet na vandaag liggen.';
    else if (form.until > range.max) problems.until = 'De einddatum mag hoogstens 12 maanden vooruit liggen.';
  } else if (!form.severity) {
    problems.severity = 'Kies een andere ernst of accepteer het risico.';
  }
  return problems;
}

/** The scores to draw as a trend, or null when there are fewer than 2 (nothing to show). */
export function trendScores(trend: TrendPoint[] | undefined): number[] | null {
  const scores = (trend ?? []).map((point) => point.score).filter((score): score is number => score !== null);
  return scores.length >= 2 ? scores : null;
}

/** The form of the exception dialog: the existing exception of the check, or empty with the suggested end date. */
export function initialExceptionForm(existing: AssessmentException | undefined, suggestedUntil: string): ExceptionForm {
  return {
    severity: existing?.severity ?? '',
    accept: existing?.accepted ?? false,
    until: existing?.until ?? suggestedUntil,
    reason: existing?.reason ?? '',
  };
}
