import React, { createContext, useContext } from 'react';

/**
 * Pixel size of a node's immediate parent. Each container passes its own size
 * down to its children so a child can turn `width: '100%'` into real pixels.
 *
 * Why not just use RootSizeContext: on iOS, Yoga doesn't reliably resolve
 * percentage sizes, so we compute them ourselves. And "100%" should mean
 * "100% of my parent", not the whole view - so we track the parent size, not
 * just the root.
 *
 * `null` means "no parent yet" (top of the tree); consumers fall back to the
 * root size then.
 */
export interface ParentSize {
  width: number;
  height: number;
  /**
   * `false` when the parent's cross-axis extent is NOT bounded (e.g. a
   * `free_flow` gallery with a `wrap_content` cross-axis). A child with no
   * `height` then keeps wrapping its content instead of filling the parent.
   * Defaults to bounded (`true`) when omitted. Used by gallery slides to apply
   * the full-height default only when the carousel box is bounded (guide §4.1).
   */
  heightBounded?: boolean;
}

const ParentSizeContext = createContext<ParentSize | null>(null);

export function ParentSizeProvider({
  value,
  children,
}: {
  value: ParentSize;
  children: React.ReactNode;
}): React.ReactElement {
  return (
    <ParentSizeContext.Provider value={value}>
      {children}
    </ParentSizeContext.Provider>
  );
}

export function useParentSize(): ParentSize | null {
  return useContext(ParentSizeContext);
}
