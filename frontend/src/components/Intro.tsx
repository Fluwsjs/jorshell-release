import { useEffect, useLayoutEffect, useRef, useState } from 'react';
import { Logo } from './Logo';
import { INTRO_PLAYED_KEY } from '../lib/intro';
import { greeting, personName } from '../lib/util';

/**
 * The opening of JorShell, once per window, over the app while it loads:
 *   welcome  the logo large in the middle while the app loads, then the greeting (GREETING_MS);
 *   fly      the greeting fades and the logo flies to its place in the sidebar (data-intro-logo);
 *   build    the app plays the entrance animations it held until now (App: intro-hold).
 * A click or Escape, Enter or Space skips it. App leaves it out when the system asks for less motion.
 */
type Phase = 'welcome' | 'fly' | 'build';

const GREETING_MS = 700;
const FLY_MS = 650;
const BUILD_MS = 550;
const FLY_EASE = 'cubic-bezier(0.65, 0, 0.35, 1)';

interface Props {
  /** The data of the app is there: the app is mounted (held) under the opening. */
  ready: boolean;
  /** The Windows account, for the greeting; null until the session is known. */
  user: string | null;
  /** Releases the entrance animations of the app (false = no longer held). */
  setHold: (hold: boolean) => void;
  /** Ends the opening (false = no longer playing). */
  setPlaying: (playing: boolean) => void;
}

/** The logo the opening lands on: the visible one of the sidebar, or of the top bar on a first start. */
function findTarget(): DOMRect | null {
  for (const element of document.querySelectorAll('[data-intro-logo]')) {
    const rect = element.getBoundingClientRect();
    if (rect.width > 0 && rect.height > 0) return rect;
  }
  return null;
}

export function Intro({ ready, user, setHold, setPlaying }: Props) {
  const [waited, setWaited] = useState(false);
  const [skipped, setSkipped] = useState(false);
  const [landed, setLanded] = useState(false);
  const phase: Phase = landed ? 'build' : ready && waited && !skipped ? 'fly' : 'welcome';
  const [now] = useState(() => new Date());
  const backdrop = useRef<HTMLDivElement>(null);
  const logo = useRef<HTMLImageElement>(null);
  const text = useRef<HTMLParagraphElement>(null);

  useEffect(() => {
    try {
      // Set at the start: a reload during the opening does not play it again.
      sessionStorage.setItem(INTRO_PLAYED_KEY, '1');
    } catch {
      // Blocked storage: shouldPlayIntro then never plays it, so there is nothing to remember.
    }
    const onKey = (event: KeyboardEvent) => {
      if (event.key === 'Escape' || event.key === 'Enter' || event.key === ' ') setSkipped(true);
    };
    const onPointer = () => setSkipped(true);
    window.addEventListener('keydown', onKey);
    window.addEventListener('pointerdown', onPointer);
    return () => {
      window.removeEventListener('keydown', onKey);
      window.removeEventListener('pointerdown', onPointer);
    };
  }, []);

  // The greeting appears when the session is known, and stays long enough to read.
  useEffect(() => {
    if (!ready) return;
    const timer = window.setTimeout(() => setWaited(true), GREETING_MS);
    return () => window.clearTimeout(timer);
  }, [ready]);

  // Skipped: straight to the app as soon as it is there.
  useEffect(() => {
    if (skipped && ready) {
      setHold(false);
      setPlaying(false);
    }
  }, [skipped, ready, setHold, setPlaying]);

  // Measured after the app is in the DOM, before the browser paints the frame.
  useLayoutEffect(() => {
    if (phase !== 'fly') return;
    const target = findTarget();
    const from = logo.current?.getBoundingClientRect();
    if (!target || !from || !logo.current) {
      // Nothing to land on: go on with the app in the next frame.
      const frame = requestAnimationFrame(() => setLanded(true));
      return () => cancelAnimationFrame(frame);
    }
    const dx = target.left + target.width / 2 - (from.left + from.width / 2);
    const dy = target.top + target.height / 2 - (from.top + from.height / 2);
    const scale = target.width / from.width;
    const flight = logo.current.animate(
      [
        { transform: 'none', filter: 'drop-shadow(0 0 28px var(--glow))' },
        { transform: `translate(${dx}px, ${dy}px) scale(${scale})`, filter: 'none' },
      ],
      { duration: FLY_MS, easing: FLY_EASE, fill: 'forwards' },
    );
    backdrop.current?.animate([{ opacity: 1 }, { opacity: 0 }], { duration: FLY_MS, easing: 'ease-in', fill: 'forwards' });
    text.current?.animate([{ opacity: 1 }, { opacity: 0, transform: 'translateY(4px)' }], {
      duration: 220,
      easing: 'ease-out',
      fill: 'forwards',
    });
    flight.onfinish = () => setLanded(true);
    // Only a flight cut short (skipped) is undone; a landed logo keeps its end position during build.
    return () => {
      if (flight.playState !== 'finished') flight.cancel();
    };
  }, [phase]);

  useEffect(() => {
    if (phase !== 'build') return;
    setHold(false);
    // The logo stays on top of the one in the sidebar until the app has faded in under it.
    const timer = window.setTimeout(() => setPlaying(false), BUILD_MS);
    return () => window.clearTimeout(timer);
  }, [phase, setHold, setPlaying]);

  return (
    <div
      className="fixed inset-0 z-100 cursor-pointer data-[phase=build]:pointer-events-none"
      data-phase={phase}
      data-tip="Klik om over te slaan"
    >
      <div
        ref={backdrop}
        className="absolute inset-0 bg-canvas bg-[radial-gradient(ellipse_60%_45%_at_50%_0%,color-mix(in_srgb,var(--color-brand)_14%,transparent),transparent)]"
      />
      <div className="relative grid h-full place-items-center">
        <div className="flex flex-col items-center gap-6">
          <Logo ref={logo} className="intro-logo size-24" />
          <div className="min-h-7">
            {ready && (
              <p ref={text} className="intro-greeting text-xl font-semibold tracking-tight text-fg">
                {user ? `${greeting(now)}, ${personName(user)}` : greeting(now)}
              </p>
            )}
          </div>
        </div>
      </div>
      <p className="sr-only" role="status">
        {ready ? 'JorShell is geladen.' : 'JorShell laden…'}
      </p>
    </div>
  );
}
