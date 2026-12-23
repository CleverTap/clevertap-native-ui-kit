// Collision-safe key generation for GALLERY slides.
//
// The gallery FlatList keys items by `child.id` (keyExtractor + React keys).
// The schema requires sibling slide ids to be unique (GALLERY_CAROUSEL_GUIDE
// §1/§9), but a malformed config can still arrive with duplicates. Duplicate
// keys make React emit "duplicate key" warnings and mis-associate slide state
// (scroll position, viewability, recycling). To stay safe we detect duplicates
// once and, when present, suffix every key with its index so each slide gets a
// unique key that is stable for its position.

export function hasDuplicateIds(children: ReadonlyArray<{ id: string }>): boolean {
  const seen = new Set<string>();
  for (const child of children) {
    if (seen.has(child.id)) return true;
    seen.add(child.id);
  }
  return false;
}

// Builds the FlatList keyExtractor for a gallery's children. When all ids are
// unique it returns the id as-is (unchanged behaviour). When any id collides it
// warns once and returns `${id}#${index}`, which is unique per slide.
export function makeSlideKeyExtractor(
  children: ReadonlyArray<{ id: string }>,
  warn: (message: string) => void = console.warn,
): (item: { id: string }, index: number) => string {
  if (hasDuplicateIds(children)) {
    warn(
      '[CleverTap Native Display] GALLERY has duplicate sibling slide ids; ' +
        'keys are being made unique by index to avoid React duplicate-key ' +
        'warnings and state mis-association. Give every slide a unique id ' +
        '(see GALLERY_CAROUSEL_GUIDE §9).',
    );
    return (item, index) => `${item.id}#${index}`;
  }
  return (item) => item.id;
}
