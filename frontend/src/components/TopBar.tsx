import type { SessionInfo } from '../types';
import { Logo, Wordmark } from './Logo';
import { UpdateNotice } from './UpdateNotice';
import { UserMenu } from './UserMenu';

/** Only on a first start, while there is no tenant yet and so no sidebar: the brand and the account. */
export function TopBar({ session }: { session: SessionInfo }) {
  return (
    <header className="relative z-30 flex h-12 shrink-0 items-center gap-2 px-3">
      <div className="mr-auto flex items-center gap-2.5 px-1" data-tip={`JorShell ${session.version}`} data-tip-side="bottom">
        <Logo className="size-6" data-intro-logo />
        <Wordmark />
      </div>
      <UpdateNotice place="top-full right-0 mt-1.5" />
      <UserMenu session={session} place="top-full right-0 mt-1.5" />
    </header>
  );
}
