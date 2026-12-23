import { hasDuplicateIds, makeSlideKeyExtractor } from '../src/renderer/containers/galleryKeys';

type Slide = { id: string };

const slides = (...ids: string[]): Slide[] => ids.map((id) => ({ id }));

// Applies an extractor across a children list the way FlatList does.
const keysFor = (
  children: Slide[],
  extractor: (item: Slide, index: number) => string,
): string[] => children.map((item, index) => extractor(item, index));

describe('hasDuplicateIds', () => {
  it('returns false when all ids are unique', () => {
    expect(hasDuplicateIds(slides('a', 'b', 'c'))).toBe(false);
  });

  it('returns false for an empty list', () => {
    expect(hasDuplicateIds([])).toBe(false);
  });

  it('returns true when any sibling id repeats', () => {
    expect(hasDuplicateIds(slides('a', 'b', 'a'))).toBe(true);
  });
});

describe('makeSlideKeyExtractor', () => {
  it('uses ids as-is when they are unique (unchanged behaviour)', () => {
    const warn = jest.fn();
    const children = slides('a', 'b', 'c');
    const extractor = makeSlideKeyExtractor(children, warn);
    expect(keysFor(children, extractor)).toEqual(['a', 'b', 'c']);
    expect(warn).not.toHaveBeenCalled();
  });

  it('produces unique keys for duplicate-id children', () => {
    const warn = jest.fn();
    const children = slides('dup', 'dup', 'other', 'dup');
    const extractor = makeSlideKeyExtractor(children, warn);
    const keys = keysFor(children, extractor);

    // Every key is unique even though three slides share the id "dup".
    expect(new Set(keys).size).toBe(children.length);
    // Keys are index-suffixed and stable per position.
    expect(keys).toEqual(['dup#0', 'dup#1', 'other#2', 'dup#3']);
  });

  it('warns once when a duplicate id is detected', () => {
    const warn = jest.fn();
    makeSlideKeyExtractor(slides('a', 'a'), warn);
    expect(warn).toHaveBeenCalledTimes(1);
    expect(warn.mock.calls[0]![0]).toMatch(/duplicate/i);
  });
});
