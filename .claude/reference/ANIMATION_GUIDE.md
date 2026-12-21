# Animation Guide — Native Display

Source-of-truth for the `animation` block: how enter animations are declared in JSON, the
full set of animation types and easing curves (with their exact **wire values**), the
resilience contract for invalid backend values, and cross-platform parity notes.

> Animations are **enter transitions** — they play once, when a node first appears/renders.
> There is no exit or looping animation in this model. Android is the behavioural reference;
> iOS and Flutter match it; React Native follows where applicable.

---

## 1. The `animation` object

Any node (container or element) may carry an `animation` block in its JSON:

```jsonc
{
  "type": "element",
  "elementType": "image",
  "bindings": { "url": "https://…" },
  "layout": { "width": { "value": 100, "unit": "percent" }, "aspectRatio": 1.7778 },
  "animation": {
    "type": "fade_slide_in",   // enum, default "none"
    "duration": 400,            // ms,   default 300
    "delay": 100,               // ms,   default 0
    "easing": "ease_out"        // enum, default "ease_out"
  }
}
```

| Field | Type | Default | Meaning |
|-------|------|---------|---------|
| `type` | `AnimationType` (string) | `"none"` | Which enter transition to play (§2) |
| `duration` | number (ms) | `300` | How long the transition runs |
| `delay` | number (ms) | `0` | Wait before the transition starts |
| `easing` | `Easing` (string) | `"ease_out"` | Timing curve for the transition (§3) |

Omitting `animation` entirely (or `type: "none"`) means the node appears with no transition.

---

## 2. `AnimationType` — wire values

The JSON value is the **serial name** (lower-snake-case), not the enum constant.

| Wire value | Effect |
|------------|--------|
| `none` | No animation — node appears immediately. |
| `fade_in` | Fades from transparent to opaque. |
| `slide_in_left` | Slides in from the left edge while appearing. |
| `slide_in_right` | Slides in from the right edge. |
| `slide_in_top` | Slides in from the top edge. |
| `slide_in_bottom` | Slides in from the bottom edge. |
| `scale_in` | Scales up from a smaller size to full size. |
| `fade_scale_in` | Combined fade + scale. |
| `fade_slide_in` | Combined fade + slide. |

---

## 3. `Easing` — wire values

| Wire value | Curve |
|------------|-------|
| `linear` | Constant speed, no acceleration. |
| `ease_in` | Starts slow, accelerates. |
| `ease_out` | Starts fast, decelerates (the default). |
| `ease_in_out` | Slow start and end, fast middle. |
| `ease_in_back` | Anticipates (slight backward move) before moving in. |
| `ease_out_back` | Overshoots slightly, then settles. |

> There is **no** `spring` easing — older docs listed it, but it is not in the model.

---

## 4. Resilience contract (invalid values)

The backend is server-driven, so an `animation` block can contain a value the SDK doesn't
recognise (seen in production: `"type": "instant"`). **A bad animation value must never fail
the whole config parse.** Instead the SDK degrades gracefully, with a warning:

| Situation | Behaviour |
|-----------|-----------|
| Unknown/invalid `type` (e.g. `"instant"`) | Falls back to **`none`** (no animation) + logs a warning. |
| Unknown/invalid `easing` **value** | Falls back to **`linear`** + logs a warning. |
| `easing` key **absent** | Uses the normal default **`ease_out`** (not a warning — absent ≠ invalid). |
| `duration` / `delay` invalid or absent | Fall back to their defaults (300 / 0). |

**Scope:** this leniency is **limited to the animation enums** (`AnimationType`, `Easing`).
Structural enums (`ContainerType`, `ElementType`, `DimensionUnit`, …) stay **strict** — an
unknown container/element type is a genuine schema error and is not silently defaulted.

Warnings are logged under the tag **`NDAnimationEnum`**, e.g.
`Unknown animation type 'instant'; falling back to AnimationType.NONE (no animation)`.

### Note the invalid-vs-absent split for easing
- Invalid easing **value** → `linear`.
- **Absent** easing key → `ease_out`.

So "invalid" and "absent" are deliberately different: an absent key keeps the friendly
default, while a present-but-garbage value is corrected to a neutral `linear` and flagged.

---

## 5. Cross-platform parity

| Behaviour | Android | iOS | Flutter | React Native |
|-----------|---------|-----|---------|--------------|
| Enter transitions (`type`) | ✅ reference | ✅ | ✅ | ✅ |
| Easing curves | ✅ | ✅ | ✅ | ✅ |
| Invalid `type` → `none` + warn | ✅ | ✅ | ✅ | ✅ |
| Invalid `easing` value → `linear` + warn | ✅ | ✅ | ✅ | ✅ |
| Absent `easing` → `ease_out` | ✅ | ✅ | ✅ | ✅ |

Implementation notes:
- **Android** — custom `KSerializer`s for `AnimationType` / `Easing` (not `coerceInputValues`),
  so the fallback is independent of enclosing-field defaults and logs the offending value.
- **iOS** — lenient `init(from:)` on each enum; numeric durations unaffected.
- **Flutter** — `fromJson` routes unknown values through the warn-and-default path.
- **React Native** — unknown values map to the safe default; TS reads strings, so the guard
  is a normalisation step.

---

## 6. Dashboard vs SDK

- The CleverTap dashboard emits only the wire values above (lower-snake-case). Hand-authored
  JSON and tests may use any valid value; the resilience contract (§4) protects the renderer
  from anything outside the set.
- Animations are presentation-only — they never affect layout sizing or attribution.

---

## 7. Validation checklist

- [ ] `type` is one of the §2 values, or omitted (→ `none`).
- [ ] `easing` is one of the §3 values, or omitted (→ `ease_out`).
- [ ] `duration` / `delay` are non-negative numbers (ms).
- [ ] A config with an invalid animation value still parses and renders (just without the
      animation), with an `NDAnimationEnum` warning in logs.
