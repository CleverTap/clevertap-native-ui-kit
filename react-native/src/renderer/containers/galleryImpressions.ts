/**
 * Pure helpers for gallery per-slide impressions (FR8) and active-index
 * selection. Kept free of React / react-native imports so the settle logic can
 * be unit-tested in a plain node environment, mirroring the other pure gallery
 * helpers (galleryLayout, galleryKeys, boxDimensions).
 */

/**
 * Decide which slide indices to impress for a given set of currently-viewable
 * indices (as FlatList reports them, leading-first).
 *
 * - Normal settle: impress the focused (leading) slide only. Trailing peeked
 *   slides get impressed later, when they become leading.
 * - Physical end (the last slide is visible): impress the whole visible tail
 *   group, because those trailing slides can never become leading in a peek
 *   carousel. Parity with native/Flutter `_impressSettled` + tail-group.
 *
 * The caller dedups per (unit, index), so returning an index more than once
 * across calls is harmless.
 */
export function slidesToImpress(viewableIndices: number[], count: number): number[] {
  if (viewableIndices.length === 0) return [];
  const leading = viewableIndices[0]!;
  const lastVisible = viewableIndices[viewableIndices.length - 1]!;
  const atEnd = lastVisible === count - 1;
  return atEnd ? [...viewableIndices] : [leading];
}

/**
 * The index to highlight in the dots / arrows for a set of viewable indices, or
 * null when nothing is visible.
 *
 * At the physical end the last slide can never become the leading item in a peek
 * carousel, so pin to the last slide — this activates the final dot and lets the
 * autoscroll `next >= count` wrap reach slide 0. Otherwise it is the leading
 * (focused) slide.
 */
export function activeIndexFor(viewableIndices: number[], count: number): number | null {
  if (viewableIndices.length === 0) return null;
  const leading = viewableIndices[0]!;
  const lastVisible = viewableIndices[viewableIndices.length - 1]!;
  return lastVisible === count - 1 && leading > 0 ? count - 1 : leading;
}
