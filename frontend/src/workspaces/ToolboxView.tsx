import { Wrench } from 'lucide-react';
import { EmptyState } from '../components/EmptyState';

/** The Toolbox workspace (feature flag toolbox). Its tools come in a next version. */
export default function ToolboxView() {
  return (
    <section aria-label="Toolbox" className="flex min-w-0 flex-1 items-center justify-center">
      <EmptyState icon={Wrench} title="Toolbox">
        Netwerk-, DNS-, mail- en certificaattools zonder tenant. Deze werkruimte komt in een volgende versie.
      </EmptyState>
    </section>
  );
}
