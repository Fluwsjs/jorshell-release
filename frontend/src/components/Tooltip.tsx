import { useEffect, useState } from 'react';
import { placeTooltip, type TooltipSide } from '../lib/tooltip';

const TIP_ID = 'jorshell-tooltip';
/** Long enough not to flash while the pointer crosses a toolbar, short enough to feel direct. */
const HOVER_DELAY_MS = 350;

type Tip = { text: string; anchor: DOMRect; side: TooltipSide };

/**
 * The tooltips of the whole app, mounted once. Any element with data-tip="…" gets one: on hover
 * (after a short wait) and right away on keyboard focus, so it works without a mouse too, unlike the
 * native title. data-tip-side="right" or "bottom" picks the side (default above, flipped when there
 * is no room). While it shows, the element is described by it (aria-describedby), unless the tip
 * only repeats the element's aria-label. Escape, a click, scrolling or leaving the window hides it.
 */
export function TooltipLayer() {
  const [tip, setTip] = useState<Tip | null>(null);

  useEffect(() => {
    let timer = 0;
    let anchor: HTMLElement | null = null;
    let described = false;

    const hide = () => {
      window.clearTimeout(timer);
      if (anchor && described) anchor.removeAttribute('aria-describedby');
      anchor = null;
      described = false;
      setTip(null);
    };
    const show = (element: HTMLElement, delay: number) => {
      if (element === anchor) return;
      hide();
      anchor = element;
      timer = window.setTimeout(() => {
        const text = element.dataset.tip?.trim();
        if (!text || !element.isConnected) return;
        if (!element.hasAttribute('aria-describedby') && element.getAttribute('aria-label') !== text) {
          element.setAttribute('aria-describedby', TIP_ID);
          described = true;
        }
        const side = element.dataset.tipSide;
        setTip({ text, anchor: element.getBoundingClientRect(), side: side === 'right' || side === 'bottom' ? side : 'top' });
      }, delay);
    };
    const tipped = (event: Event) => (event.target instanceof Element ? event.target.closest<HTMLElement>('[data-tip]') : null);

    const onOver = (event: PointerEvent) => {
      if (event.pointerType === 'touch') return;
      const element = tipped(event);
      if (element) show(element, HOVER_DELAY_MS);
      else if (anchor && anchor !== document.activeElement) hide();
    };
    const onFocusIn = (event: FocusEvent) => {
      const element = tipped(event);
      // Only for keyboard focus: a click already shows the hover tip, or hides it on purpose.
      if (element && element.matches(':focus-visible')) show(element, 0);
      else if (anchor) hide();
    };
    const onFocusOut = (event: FocusEvent) => {
      if (anchor && tipped(event) === anchor) hide();
    };
    const onKey = (event: KeyboardEvent) => {
      if (event.key === 'Escape' && anchor) hide();
    };

    document.addEventListener('pointerover', onOver);
    document.addEventListener('focusin', onFocusIn);
    document.addEventListener('focusout', onFocusOut);
    document.addEventListener('pointerdown', hide, true);
    document.addEventListener('keydown', onKey, true);
    document.addEventListener('scroll', hide, true);
    window.addEventListener('blur', hide);
    return () => {
      hide();
      document.removeEventListener('pointerover', onOver);
      document.removeEventListener('focusin', onFocusIn);
      document.removeEventListener('focusout', onFocusOut);
      document.removeEventListener('pointerdown', hide, true);
      document.removeEventListener('keydown', onKey, true);
      document.removeEventListener('scroll', hide, true);
      window.removeEventListener('blur', hide);
    };
  }, []);

  if (!tip) return null;
  return (
    <span
      // A fresh element per tip: it is drawn hidden, measured, then placed (see place).
      key={`${tip.text}|${tip.anchor.top}|${tip.anchor.left}`}
      ref={(node) => place(node, tip)}
      id={TIP_ID}
      role="tooltip"
      className="pointer-events-none fixed top-0 left-0 z-[70] max-w-xs rounded-md border border-line-strong/70 bg-raised-2 px-2 py-1 text-xs leading-snug whitespace-pre-line text-fg invisible shadow-(--shadow-pop)"
    >
      {tip.text}
    </span>
  );
}

function place(node: HTMLSpanElement | null, tip: Tip) {
  if (!node) return;
  const { width, height } = node.getBoundingClientRect();
  const { top, left } = placeTooltip(tip.anchor, { width, height }, { width: window.innerWidth, height: window.innerHeight }, tip.side);
  node.style.top = `${top}px`;
  node.style.left = `${left}px`;
  node.classList.replace('invisible', 'reveal');
}
