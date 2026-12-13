import { useRef } from 'react';
import { cx } from '../lib/util';

interface Props {
  orientation: 'vertical' | 'horizontal';
  label: string;
  onDragStart: () => void;
  /** Total pointer movement since the drag started. */
  onDrag: (dx: number, dy: number) => void;
  onDoubleClick?: () => void;
}

/** Thin drag handle between two panels. Vertical = resizes width, horizontal = resizes height. */
export function Splitter({ orientation, label, onDragStart, onDrag, onDoubleClick }: Props) {
  const origin = useRef<{ x: number; y: number } | null>(null);
  const vertical = orientation === 'vertical';

  return (
    // oxlint-disable-next-line jsx-a11y/interactive-supports-focus, jsx-a11y/no-noninteractive-element-interactions -- alleen met de muis te verslepen; toetsenbordbediening staat als open punt (WCAG 2.5.7)
    <div
      role="separator"
      aria-orientation={vertical ? 'vertical' : 'horizontal'}
      aria-label={label}
      title={onDoubleClick ? `${label} (dubbelklik om in/uit te klappen)` : label}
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
        'group relative z-20 shrink-0 touch-none',
        vertical ? '-mx-[3px] w-1.5 cursor-col-resize' : '-my-[3px] h-1.5 cursor-row-resize',
      )}
    >
      <div
        className={cx(
          'absolute bg-transparent transition-colors group-hover:bg-accent/60 group-active:bg-accent',
          vertical ? 'inset-y-0 left-1/2 w-0.5 -translate-x-1/2' : 'inset-x-0 top-1/2 h-0.5 -translate-y-1/2',
        )}
      />
    </div>
  );
}
