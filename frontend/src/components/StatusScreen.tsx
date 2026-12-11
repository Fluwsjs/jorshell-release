import { LoaderCircle } from 'lucide-react';
import { Logo, Wordmark } from './Logo';

interface Props {
  kind: 'loading' | 'auth' | 'error';
  message?: string;
}

export function StatusScreen({ kind, message }: Props) {
  return (
    <div className="grid h-full place-items-center bg-canvas p-6">
      <div className="w-full max-w-md rounded-xl border border-line bg-panel p-7 shadow-2xl shadow-black/40">
        <div className="mb-5 flex items-center gap-2.5">
          <Logo className="size-8" />
          <Wordmark />
        </div>
        {kind === 'loading' && (
          <p className="flex items-center gap-2 text-sm text-fg-3">
            <LoaderCircle className="size-4 animate-spin text-accent" aria-hidden="true" />
            JorShell laden…
          </p>
        )}
        {kind === 'auth' && (
          <>
            <h1 className="text-base font-semibold text-fg">Niet aangemeld</h1>
            <p className="mt-2 text-sm leading-relaxed text-fg-3">
              Deze browsersessie heeft geen geldige aanmelding, of de server is opnieuw gestart. Sluit dit tabblad en
              start JorShell opnieuw:
            </p>
            <pre className="mt-3 rounded-md border border-line bg-well px-3 py-2 font-mono text-xs text-accent">
              .\Start-JorShell.ps1
            </pre>
            <p className="mt-3 text-xs text-subtle">De browser opent dan automatisch met een nieuwe, eenmalige aanmeldlink.</p>
          </>
        )}
        {kind === 'error' && (
          <>
            <h1 className="text-base font-semibold text-fg">Server niet bereikbaar</h1>
            <p className="mt-2 text-sm leading-relaxed text-fg-3">
              {message ?? 'De JorShell-server reageert niet.'} Controleer of het PowerShell-venster met de server nog
              open staat.
            </p>
          </>
        )}
      </div>
    </div>
  );
}
