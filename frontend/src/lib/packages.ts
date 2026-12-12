import type { IntunePackage } from '../types';

/** How Intune recognizes that the app is installed, in words. */
export function describeDetection(item: IntunePackage): string {
  const detection = item.detection;
  if (detection.type === 'msi') return `MSI-productcode ${detection.productCode}`;
  if (detection.type === 'app')
    return `App '${detection.name}'${detection.version ? ` ${detection.version} of nieuwer` : ''} in de lijst met apps`;
  if (detection.type === 'file') return `Bestand ${detection.path}\\${detection.name ?? ''}`;
  return `Register ${detection.path}${detection.name ? ` (${detection.name})` : ''}`;
}

export const ARCHITECTURE_LABEL: Record<IntunePackage['architecture'], string> = { x64: '64-bit', x86: '32-bit', both: '32- en 64-bit' };

export function formatSize(bytes: number): string {
  if (bytes >= 1024 ** 3) return `${(bytes / 1024 ** 3).toFixed(1)} GB`;
  if (bytes >= 1024 ** 2) return `${(bytes / 1024 ** 2).toFixed(1)} MB`;
  return `${Math.max(1, Math.round(bytes / 1024))} kB`;
}
