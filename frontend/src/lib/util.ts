/** Joins class names, skipping falsy values. */
export function cx(...classes: Array<string | false | null | undefined>): string {
  return classes.filter(Boolean).join(' ');
}

const HEX_COLOR = /^#[0-9a-fA-F]{6}$/;
const FALLBACK_TENANT_COLOR = '#8DA1BF';

/** Tenant colors come from configuration: only accept #RRGGBB to keep CSS injection out. */
export function safeColor(color: string | undefined): string {
  return color && HEX_COLOR.test(color) ? color : FALLBACK_TENANT_COLOR;
}

export function clamp(value: number, min: number, max: number): number {
  return Math.min(max, Math.max(min, value));
}

export function formatDuration(ms: number): string {
  if (ms < 1000) {
    return `${Math.round(ms)} ms`;
  }
  return `${(ms / 1000).toLocaleString('nl-NL', { maximumFractionDigits: 1 })} s`;
}

export function formatTime(iso: string): string {
  return new Date(iso).toLocaleTimeString('nl-NL', { hour: '2-digit', minute: '2-digit', second: '2-digit' });
}

/** DESKTOP-123\jordy -> jordy: the person, without the computer or domain. */
export function personName(user: string): string {
  return user.includes('\\') ? user.slice(user.lastIndexOf('\\') + 1) : user;
}

/** Workflows show their steps live on the Result tab instead of the log. */
export const isWorkflow = (actionId: string, product: string) => product === 'Workflows' || actionId.startsWith('workflow.');
