import { useEffect, useRef, useState } from 'react';
import { ArrowRight, LogIn, RotateCcw, X } from 'lucide-react';
import { api } from '../api';
import type { FoundTenant, Tenant } from '../types';
import { cx, formatDuration } from '../lib/util';
import { inputClass } from './ParameterField';
import { Banner, buttonClass } from './ui';

const DOMAIN = /^(?=.{4,253}$)([a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?\.)+[a-zA-Z]{2,63}$/;

type State =
  | { kind: 'idle' }
  | { kind: 'waiting' }
  | { kind: 'found'; found: FoundTenant; existing: Tenant | null }
  | { kind: 'error'; message: string };

interface Props {
  /** A sign-in started: from now on the form must clean it up when it is left unsaved. */
  onStart: () => void;
  onFound: (found: FoundTenant, existing: Tenant | null) => void;
  /** The sign-in was cancelled, failed or is set aside for another tenant. */
  onReset: () => void;
  onOpenExisting: (tenant: Tenant) => void;
}

/** "Aanmelden en invullen": sign in first, JorShell reads the tenant details (Find-JorTenant). */
export function TenantDiscovery({ onStart, onFound, onReset, onOpenExisting }: Props) {
  const [state, setState] = useState<State>({ kind: 'idle' });
  const [domain, setDomain] = useState('');
  const [exchange, setExchange] = useState(true);
  const [elapsed, setElapsed] = useState(0);
  const cancelled = useRef(false);

  useEffect(() => {
    if (state.kind !== 'waiting') return;
    const started = Date.now();
    setElapsed(0);
    const timer = window.setInterval(() => setElapsed(Date.now() - started), 500);
    return () => window.clearInterval(timer);
  }, [state.kind]);

  const start = async () => {
    const value = domain.trim().toLowerCase();
    if (value !== '' && !DOMAIN.test(value)) {
      setState({ kind: 'error', message: 'Vul een geldige domeinnaam in, zoals klant.nl, of laat het veld leeg.' });
      return;
    }
    cancelled.current = false;
    setState({ kind: 'waiting' });
    onStart();
    try {
      const result = await api.discoverTenant({ domain: value || undefined, services: exchange ? ['graph', 'exchange'] : ['graph'] });
      setState({ kind: 'found', found: result.found, existing: result.tenant });
      onFound(result.found, result.tenant);
    } catch (error) {
      onReset();
      setState(
        cancelled.current ? { kind: 'idle' } : { kind: 'error', message: error instanceof Error ? error.message : 'Aanmelden is mislukt.' },
      );
    }
  };

  const cancel = () => {
    cancelled.current = true;
    api.cancelDiscovery().catch(() => undefined);
  };

  const startOver = () => {
    onReset();
    api.cancelDiscovery().catch(() => undefined);
    setState({ kind: 'idle' });
  };

  if (state.kind === 'waiting') {
    return (
      <Banner
        tone="info"
        busy
        action={
          <div className="flex items-center gap-3">
            <span className="text-xs text-muted tabular-nums">{formatDuration(elapsed)}</span>
            <button type="button" onClick={cancel} className={buttonClass.secondary}>
              <X className="size-3.5" aria-hidden="true" />
              Annuleren
            </button>
          </div>
        }
      >
        <p className="text-fg">Meld je aan in het browservenster dat nu geopend is, met het beheerdersaccount van de klant.</p>
        <p className="text-xs text-muted">Voor Exchange Online volgt soms een tweede venster. Na 5 minuten stopt JorShell met wachten.</p>
      </Banner>
    );
  }

  if (state.kind === 'found') {
    const { found, existing } = state;
    if (existing) {
      return (
        <Banner
          tone="info"
          action={
            <button type="button" onClick={() => onOpenExisting(existing)} className={buttonClass.primary}>
              {existing.displayName} openen
              <ArrowRight className="size-3.5" aria-hidden="true" />
            </button>
          }
        >
          <div className="min-w-56">
            <p className="text-fg">
              {found.displayName} staat al in JorShell als <strong className="font-semibold">{existing.displayName}</strong>.
            </p>
            <p className="mt-0.5 text-xs text-muted">
              {found.existingAuthMode === 'delegated'
                ? `Je bent daar nu aangemeld als ${found.account}.`
                : 'Dat profiel verbindt via app-registraties; de aanmelding is niet bewaard.'}
            </p>
          </div>
        </Banner>
      );
    }
    return (
      <Banner
        tone="success"
        action={
          <button type="button" onClick={startOver} className={buttonClass.secondary}>
            <RotateCcw className="size-3.5" aria-hidden="true" />
            Andere tenant
          </button>
        }
      >
        <div className="min-w-56">
          <p className="wrap-anywhere text-fg">
            Aangemeld als <strong className="font-semibold">{found.account}</strong> bij{' '}
            <strong className="font-semibold">{found.displayName}</strong>
          </p>
          <p className="mt-0.5 text-xs text-muted">
            Tenant-ID <code className="font-mono">{found.tenantId}</code>. De gegevens hieronder zijn ingevuld: controleer ze, kies een kleur
            en klik op Tenant toevoegen.
            {found.onPremisesSyncEnabled && ' Directory-synchronisatie staat aan, dus Hybride is ingeschakeld.'}
          </p>
        </div>
      </Banner>
    );
  }

  return (
    <div className="rounded-lg border border-accent/40 bg-accent/5 p-4">
      <div className="flex items-start gap-3">
        <span className="grid size-8 shrink-0 place-items-center rounded-full bg-accent/15">
          <LogIn className="size-4 text-accent" aria-hidden="true" />
        </span>
        <div>
          <h3 className="text-sm font-semibold text-fg">Aanmelden en invullen</h3>
          <p className="mt-0.5 text-xs leading-relaxed text-muted">
            Meld je aan met het beheerdersaccount van de klant. JorShell leest de tenant-ID, naam en domeinen uit en vult het formulier
            in. Daarna blijf je aangemeld.
          </p>
        </div>
      </div>
      <div className="mt-3.5 flex flex-wrap items-end gap-3">
        <div className="min-w-56 flex-1">
          <label htmlFor="discover-domain" className="mb-1.5 block text-body font-medium text-fg-2">
            Domein van de klant <span className="font-normal text-subtle">(optioneel)</span>
          </label>
          <input
            id="discover-domain"
            value={domain}
            onChange={(e) => setDomain(e.target.value)}
            onKeyDown={(e) => {
              if (e.key === 'Enter') {
                e.preventDefault();
                void start();
              }
            }}
            placeholder="klant.nl"
            autoComplete="off"
            className={cx(inputClass, 'h-9')}
          />
        </div>
        <label className="flex h-9 items-center gap-2 text-xs whitespace-nowrap text-fg-3">
          <input type="checkbox" checked={exchange} onChange={(e) => setExchange(e.target.checked)} className="size-4 accent-accent" />
          Ook Exchange Online
        </label>
        <button
          type="button"
          onClick={() => void start()}
          className={cx(buttonClass.primary, 'h-9 px-3.5')}
        >
          <LogIn className="size-3.5" aria-hidden="true" />
          Aanmelden
        </button>
      </div>
      <p className="mt-1.5 text-meta text-subtle">
        Het domein is alleen nodig als je account in een andere tenant woont, zoals een partner- of gastaccount.
      </p>
      {state.kind === 'error' && (
        <Banner tone="danger" className="mt-3">
          {state.message}
        </Banner>
      )}
    </div>
  );
}
