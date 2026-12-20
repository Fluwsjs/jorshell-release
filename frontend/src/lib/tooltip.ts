/** Where a tooltip goes (components/Tooltip.tsx): beside its element, flipped and kept inside the window. */
export type TooltipSide = 'top' | 'bottom' | 'right';

interface Box {
  top: number;
  left: number;
  width: number;
  height: number;
}

const GAP = 6;
const EDGE = 4;

const clamp = (value: number, min: number, max: number) => Math.max(min, Math.min(value, Math.max(min, max)));

export function placeTooltip(
  anchor: Box,
  tip: { width: number; height: number },
  viewport: { width: number; height: number },
  side: TooltipSide = 'top',
): { top: number; left: number } {
  const bottom = anchor.top + anchor.height;
  const right = anchor.left + anchor.width;
  if (side === 'right') {
    const fits = right + GAP + tip.width <= viewport.width - EDGE;
    return {
      top: clamp(anchor.top + anchor.height / 2 - tip.height / 2, EDGE, viewport.height - tip.height - EDGE),
      left: fits ? right + GAP : Math.max(EDGE, anchor.left - GAP - tip.width),
    };
  }
  const above = anchor.top - GAP - tip.height;
  const below = bottom + GAP;
  // Flip when the preferred side has no room and the other side has.
  const useTop =
    side === 'top'
      ? above >= EDGE || below + tip.height > viewport.height - EDGE
      : below + tip.height > viewport.height - EDGE && above >= EDGE;
  return {
    top: useTop ? above : below,
    left: clamp(anchor.left + anchor.width / 2 - tip.width / 2, EDGE, viewport.width - tip.width - EDGE),
  };
}
