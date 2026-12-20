import { useRef } from 'react';
import { cx } from '../lib/util';

interface Props {
  orientation: 'vertical' | 'horizontal';
  label: string;
  onDragStart: () => void;
  /** Total pointer movement since the drag started. */
  onDrag: (dx: number, dy: number) => void;
  onDoubleClick?: () => void;
  /** The current size in pixels and its limits, for screen readers. */
  value: { now: number; min: number; max: number };
}

/** Pixels per arrow key; with Shift four times as far. */
const STEP = 16;

/** Thin drag handle between two panels. Vertical = resizes width, horizontal = resizes height. */
export function Splitter({ orientation, label, onDragStart, onDrag, onDoubleClick, value }: Props) {
  const origin = useRef<{ x: number; y: number } | null>(null);
  const vertical = orientation === 'vertical';

  return (
    // A focusable separator (WCAG 2.1.1 and 2.5.7): the arrows move it, as dragging does.
    // oxlint-disable-next-line jsx-a11y/no-noninteractive-element-interactions, jsx-a11y/no-noninteractive-tabindex -- een focusbare separator is een widget (ARIA 1.2)
    <div
      role="separator"
      tabIndex={0}
      aria-orientation={vertical ? 'vertical' : 'horizontal'}
      aria-label={label}
      aria-valuenow={Math.round(value.now)}
      aria-valuemin={value.min}
      aria-valuemax={Math.round(value.max)}
      data-tip={onDoubleClick ? `${label} (pijltjes; dubbelklik of Enter om in te klappen)` : `${label} (pijltjes)`}
      onKeyDown={(event) => {
        const back = vertical ? 'ArrowLeft' : 'ArrowUp';
        const forward = vertical ? 'ArrowRight' : 'ArrowDown';
        if (event.key === 'Enter' && onDoubleClick) {
          event.preventDefault();
          onDoubleClick();
        } else if (event.key === back || event.key === forward) {
          event.preventDefault();
          const step = (event.key === forward ? 1 : -1) * (event.shiftKey ? STEP * 4 : STEP);
          onDragStart();
          onDrag(vertical ? step : 0, vertical ? 0 : step);
        }
      }}
      onPointerDown={(event) => {
        event.currentTarget.setPointerCapture(event.pointerId);
        origin.current = { x: event.clientX, y: event.clientY };
        document.body.style.userSelect = 'none';
        onDragStart();
      }}
      onPointerMove={(event) => {
        if (origin.current) {
          onDrag(event.clientX - origin.current.x, event.clientY - origin.current.y);
        }
      }}
      onPointerUp={(event) => {
        origin.current = null;
        document.body.style.userSelect = '';
        event.currentTarget.releasePointerCapture(event.pointerId);
      }}
      onDoubleClick={onDoubleClick}
      className={cx(
        'group relative z-20 shrink-0 touch-none focus-visible:outline-none',
        vertical ? '-mx-[3px] w-1.5 cursor-col-resize' : '-my-[3px] h-1.5 cursor-row-resize',
      )}
    >
      <div
        className={cx(
          'absolute bg-transparent transition-colors group-hover:bg-accent/60 group-focus-visible:bg-accent group-active:bg-accent',
          vertical ? 'inset-y-0 left-1/2 w-0.5 -translate-x-1/2' : 'inset-x-0 top-1/2 h-0.5 -translate-y-1/2',
        )}
      />
    </div>
  );
}
