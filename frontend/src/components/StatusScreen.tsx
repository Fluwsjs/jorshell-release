import { LoaderCircle } from 'lucide-react';
import { Logo, Wordmark } from './Logo';

interface Props {
  kind: 'loading' | 'auth' | 'error';
  message?: string;
}

export function StatusScreen({ kind, message }: Props) {
  return (
    // The same composition as the Windows loading screen and the opening: they follow each other.
    <div className="grid h-full place-items-center bg-panel p-6">
      <div className="panel-enter w-full max-w-md">
        <div className="mb-8 flex items-center gap-3">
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
            <h1 className="text-display font-semibold tracking-[-0.03em] text-fg">Niet aangemeld</h1>
            <p className="mt-2 text-body leading-relaxed text-fg-3">
              Deze browsersessie heeft geen geldige aanmelding, of de server is opnieuw gestart. Sluit dit tabblad en start JorShell
              opnieuw:
            </p>
            <pre className="mt-3 rounded-md border border-line bg-well px-3 py-2 font-mono text-xs text-fg-2">.\Start-JorShell.ps1</pre>
            <p className="mt-3 text-xs text-muted">De browser opent dan automatisch met een nieuwe, eenmalige aanmeldlink.</p>
          </>
        )}
        {kind === 'error' && (
          <>
            <h1 className="text-display font-semibold tracking-[-0.03em] text-fg">Server niet bereikbaar</h1>
            <p className="mt-2 text-body leading-relaxed text-fg-3">
              {message ?? 'De JorShell-server reageert niet.'} Controleer of het PowerShell-venster met de server nog open staat.
            </p>
          </>
        )}
      </div>
    </div>
  );
}
