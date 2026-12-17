import type { ParameterType } from '../types';

/** Parameter types that are targets of a tool; the server checks them again (ConvertTo-JorTargetValue). */
export type TargetType = 'host' | 'ip' | 'cidr' | 'url' | 'port';

const TARGET_TYPES: readonly ParameterType[] = ['host', 'ip', 'cidr', 'url', 'port'];

export const isTargetType = (type: ParameterType): type is TargetType => TARGET_TYPES.includes(type);

const LABEL = '[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?';
const HOST_NAME = new RegExp(`^${LABEL}(?:\\.${LABEL})*$`);

function isIpv4(text: string): boolean {
  const match = /^(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})$/.exec(text);
  return match !== null && match.slice(1).every((part) => Number(part) <= 255);
}

function isIpv6(text: string): boolean {
  if (!text.includes(':') || text.includes('%') || !/^[0-9a-f:.]+$/i.test(text)) return false;
  try {
    new URL(`http://[${text}]/`);
    return true;
  } catch {
    return false;
  }
}

const isIp = (text: string) => isIpv4(text) || isIpv6(text);

function isHostName(text: string): boolean {
  if (/[/?#@:\\[\]]/.test(text)) return false;
  let ascii: string;
  try {
    // The URL parser turns an international name into punycode, as IdnMapping does on the server.
    ascii = new URL(`http://${text.replace(/\.$/, '')}/`).hostname.toLowerCase();
  } catch {
    return false;
  }
  return ascii.length <= 253 && HOST_NAME.test(ascii) && !/^[0-9.]+$/.test(ascii);
}

/** Why a target value is refused, in the words of the server; null when it is valid (or empty). */
export function targetProblem(type: TargetType, value: string): string | null {
  const text = value.trim();
  if (text === '') return null;
  if (text.length > 2048) return 'is te lang.';
  if (/[\s\p{Cc}\p{Cf}]/u.test(text)) return 'bevat spaties of ongeldige tekens.';
  switch (type) {
    case 'port': {
      const port = Number(text);
      return /^\d{1,5}$/.test(text) && port >= 1 && port <= 65535 ? null : 'moet een poort van 1 tot en met 65535 zijn.';
    }
    case 'ip':
      return isIp(text) ? null : 'moet een IPv4- of IPv6-adres zijn, bijvoorbeeld 192.168.1.10.';
    case 'cidr': {
      const [address, prefix, ...rest] = text.split('/');
      const max = isIpv6(address) ? 128 : 32;
      const valid = rest.length === 0 && isIp(address) && prefix !== undefined && /^\d{1,3}$/.test(prefix) && Number(prefix) <= max;
      return valid ? null : 'moet een subnet zijn, bijvoorbeeld 192.168.1.0/24.';
    }
    case 'host':
      return isIp(text) || isHostName(text) ? null : 'moet een hostnaam of IP-adres zijn, bijvoorbeeld mail.contoso.nl.';
    case 'url': {
      let url: URL;
      try {
        url = new URL(text);
      } catch {
        return 'moet een adres zijn dat begint met https:// of http://.';
      }
      if (url.protocol !== 'http:' && url.protocol !== 'https:') return 'moet een adres zijn dat begint met https:// of http://.';
      if (url.username || url.password) return 'mag geen gebruikersnaam of wachtwoord bevatten.';
      const host = url.hostname.replace(/^\[|\]$/g, '');
      return isIp(host) || isHostName(host) ? null : 'heeft geen geldige hostnaam.';
    }
  }
}
