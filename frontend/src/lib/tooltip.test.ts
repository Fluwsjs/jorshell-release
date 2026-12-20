import { describe, expect, it } from 'vitest';
import { placeTooltip } from './tooltip';

describe('placeTooltip', () => {
  const viewport = { width: 1000, height: 800 };
  const tip = { width: 100, height: 24 };

  it('centers above the element', () => {
    expect(placeTooltip({ top: 100, left: 200, width: 40, height: 20 }, tip, viewport)).toEqual({ top: 70, left: 170 });
  });

  it('flips below when there is no room above', () => {
    expect(placeTooltip({ top: 10, left: 200, width: 40, height: 20 }, tip, viewport).top).toBe(36);
  });

  it('stays inside the window at the edges', () => {
    expect(placeTooltip({ top: 100, left: 980, width: 20, height: 20 }, tip, viewport).left).toBe(896);
    expect(placeTooltip({ top: 100, left: 0, width: 20, height: 20 }, tip, viewport).left).toBe(4);
  });

  it('goes right of the element, or left of it when the window ends', () => {
    expect(placeTooltip({ top: 100, left: 10, width: 40, height: 40 }, tip, viewport, 'right')).toEqual({ top: 108, left: 56 });
    expect(placeTooltip({ top: 100, left: 900, width: 40, height: 40 }, tip, viewport, 'right').left).toBe(794);
  });
});
