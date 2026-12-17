import { FolderOpen } from 'lucide-react';
import { EmptyState } from '../components/EmptyState';

/** The Dossiers workspace (feature flag cases): one case per ticket. Its screens come in a next version. */
export default function CasesView() {
  return (
    <section aria-label="Dossiers" className="flex min-w-0 flex-1 items-center justify-center">
      <EmptyState icon={FolderOpen} title="Dossiers">
        Alles rond één ticket bij elkaar: diagnoses, runs, notities en een rapport. Deze werkruimte komt in een volgende versie.
      </EmptyState>
    </section>
  );
}
