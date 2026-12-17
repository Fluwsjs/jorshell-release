import type { CheckResult, CheckResultStatus } from '../types';

export const CHECK_STATUS_LABEL: Record<CheckResultStatus, string> = {
  Pass: 'Goed',
  Warning: 'Let op',
  Fail: 'Fout',
  Error: 'Mislukt',
  Info: 'Info',
};

/** At most this many recent targets per tool, newest first. */
export const RECENT_MAX = 10;

/** Puts a target at the front of the recent list, without duplicates. */
export function addRecent(list: readonly string[], value: string): string[] {
  const text = value.trim();
  if (text === '') return [...list];
  return [text, ...list.filter((item) => item.toLowerCase() !== text.toLowerCase())].slice(0, RECENT_MAX);
}

/**
 * The result as plain text for a ticket: tool, target, time and per check the status and the
 * summary. Never the raw data: that can hold headers or other details that do not belong in a ticket.
 */
export function ticketText(tool: string, target: string, startedAt: string, checks: readonly CheckResult[]): string {
  const time = new Date(startedAt).toLocaleString('nl-NL', { dateStyle: 'short', timeStyle: 'short' });
  return [
    `JorShell Toolbox: ${tool}`,
    `Doel: ${target || '(geen)'}`,
    `Tijd: ${time}`,
    '',
    ...checks.map((check) => `[${CHECK_STATUS_LABEL[check.status] ?? check.status}] ${check.summary}`),
  ].join('\n');
}
