import { LoaderCircle } from 'lucide-react';
import { Logo, Wordmark } from './Logo';

interface Props {
  kind: 'loading' | 'auth' | 'error';
  message?: string;
}

export function StatusScreen({ kind, message }: Props) {
  return (
    // The same soft blue light from above as the Windows loading screen, so the two feel like one.
    <div className="grid h-full place-items-center bg-canvas bg-[radial-gradient(ellipse_60%_45%_at_50%_0%,color-mix(in_srgb,var(--color-brand)_14%,transparent),transparent)] p-6">
      <div className="panel-enter w-full max-w-md rounded-2xl border border-line bg-card p-7 shadow-(--shadow-pop)">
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
              Deze browsersessie heeft geen geldige aanmelding, of de server is opnieuw gestart. Sluit dit tabblad en start JorShell
              opnieuw:
            </p>
            <pre className="mt-3 rounded-md border border-line bg-well px-3 py-2 font-mono text-xs text-accent">.\Start-JorShell.ps1</pre>
            <p className="mt-3 text-xs text-subtle">De browser opent dan automatisch met een nieuwe, eenmalige aanmeldlink.</p>
          </>
        )}
        {kind === 'error' && (
          <>
            <h1 className="text-base font-semibold text-fg">Server niet bereikbaar</h1>
            <p className="mt-2 text-sm leading-relaxed text-fg-3">
              {message ?? 'De JorShell-server reageert niet.'} Controleer of het PowerShell-venster met de server nog open staat.
            </p>
          </>
        )}
      </div>
    </div>
  );
}
