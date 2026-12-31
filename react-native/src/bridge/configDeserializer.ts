import { NativeDisplayConfig } from '../models/NativeDisplayConfig';
import { NativeDisplayNode } from '../models/NativeDisplayNode';
import { parseDimension } from '../models/Layout';
import { parseTextDimension } from '../models/Style';
import type { Action } from '../models/Action';
import type { Animation } from '../models/Animation';
import type { AnimationType, EasingType } from '../models/enums';
import { NDLogger } from '../internal/NDLogger';

type Raw = Record<string, unknown>;

// Valid animation-config enum values. These mirror the AnimationType / EasingType
// unions in models/enums.ts and the lenient custom serializers the other
// platforms use (Android AnimationTypeSerializer / EasingSerializer, iOS/Flutter
// equivalents): the backend may send an unknown/invalid animation value (e.g.
// "instant") and the renderer must degrade gracefully with a warning rather than
// throw or mis-handle it. Scope is STRICTLY the animation enums — structural
// enums (container/element/dimension types) are left strict on purpose.
const VALID_ANIMATION_TYPES = new Set<string>([
  'none',
  'fade_in',
  'slide_in_left',
  'slide_in_right',
  'slide_in_top',
  'slide_in_bottom',
  'scale_in',
  'fade_scale_in',
  'fade_slide_in',
]);

const VALID_EASINGS = new Set<string>([
  'linear',
  'ease_in',
  'ease_out',
  'ease_in_out',
  'ease_in_back',
  'ease_out_back',
]);

/**
 * Parse an `animation` object leniently, matching the other platforms' custom
 * serializers:
 *   - unknown/invalid `type`         → 'none' (no animation) + warn
 *   - unknown/invalid `easing` value → 'linear' + warn
 *   - absent `type`                  → 'none' (default, no warn)
 *   - absent `easing`                → left undefined so the renderer applies its
 *                                      'ease_out' default (unchanged, no warn)
 * Never throws on an unrecognized value.
 */
/**
 * Coerce a backend value to a finite number, or `undefined` when it isn't one
 * (e.g. a non-numeric string like "fast"). Keeps a bad value from reaching the
 * renderer as NaN — the field just falls back to its default. This is the
 * invalid-value resilience contract: a malformed field degrades, never breaks.
 */
function finiteNum(v: unknown): number | undefined {
  if (v == null) return undefined;
  const n = Number(v);
  return Number.isFinite(n) ? n : undefined;
}

function parseAnimation(raw: Raw): Animation {
  const rawType = raw['type'];
  let type: AnimationType;
  if (typeof rawType === 'string' && VALID_ANIMATION_TYPES.has(rawType)) {
    type = rawType as AnimationType;
  } else {
    if (rawType !== undefined && rawType !== null) {
      NDLogger.w(
        'ConfigDeserializer',
        `Unknown animation type '${String(rawType)}'; falling back to 'none' (no animation)`,
      );
    }
    type = 'none';
  }

  const rawEasing = raw['easing'];
  let easing: EasingType | undefined;
  if (rawEasing === undefined || rawEasing === null) {
    // Absent key: keep undefined so the renderer's default ('ease_out') applies.
    easing = undefined;
  } else if (typeof rawEasing === 'string' && VALID_EASINGS.has(rawEasing)) {
    easing = rawEasing as EasingType;
  } else {
    NDLogger.w(
      'ConfigDeserializer',
      `Unknown easing '${String(rawEasing)}'; falling back to 'linear'`,
    );
    easing = 'linear';
  }

  return {
    type,
    duration: finiteNum(raw['duration']),
    delay: finiteNum(raw['delay']),
    easing,
  };
}

/**
 * Turn every value in a record into a string. The backend sometimes sends
 * bindings/metadata as numbers, booleans, or nested objects, and callers
 * (like evaluateBoolean) expect strings. null/undefined are dropped;
 * objects and arrays are JSON.stringify'd.
 */
/**
 * Parse a map of triggers (`onClick`, `onAppear`, ...) to actions. Each
 * value goes through parseAction. Returns undefined if the input isn't a
 * usable object, so callers can keep `actions` optional.
 */
function parseActions(raw: unknown): Record<string, Action> | undefined {
  if (!raw || typeof raw !== 'object' || Array.isArray(raw)) return undefined;
  const out: Record<string, Action> = {};
  for (const [trigger, value] of Object.entries(raw as Record<string, unknown>)) {
    const action = parseAction(value);
    if (action) out[trigger] = action;
  }
  return Object.keys(out).length > 0 ? out : undefined;
}

/**
 * Parse one Action based on its `type`. For open_url and custom, it pulls
 * out `metadata` (where server attribution fields land) and coerces values
 * to strings. Unknown types return undefined so the caller can drop them.
 */
function parseAction(raw: unknown): Action | undefined {
  if (!raw || typeof raw !== 'object' || Array.isArray(raw)) return undefined;
  const r = raw as Raw;
  const type = r['type'];

  switch (type) {
    case 'open_url': {
      const metadata = coerceStringMap(r['metadata']);
      const action: import('../models/Action').OpenUrlAction = {
        type: 'open_url',
        url: r['url'] as import('../models/Action').OpenUrlAction['url'],
        openInBrowser: r['openInBrowser'] as boolean | undefined,
        customTabsEnabled: r['customTabsEnabled'] as boolean | undefined,
      };
      if (Object.keys(metadata).length > 0) action.metadata = metadata;
      return action;
    }
    case 'custom': {
      const metadata = coerceStringMap(r['metadata']);
      const action: import('../models/Action').CustomAction = {
        type: 'custom',
        key: (r['key'] as string) ?? '',
        value: r['value'],
      };
      if (Object.keys(metadata).length > 0) action.metadata = metadata;
      return action;
    }
    case 'navigate':
      return {
        type: 'navigate',
        destination: (r['destination'] as string) ?? '',
        params: coerceStringMap(r['params']),
      };
    case 'event':
      return {
        type: 'event',
        eventName: (r['eventName'] as string) ?? '',
        properties: (r['properties'] as Record<string, unknown> | undefined) ?? undefined,
      };
    case 'composite': {
      const actionsRaw = r['actions'];
      const subActions: Action[] = Array.isArray(actionsRaw)
        ? (actionsRaw as unknown[])
            .map(parseAction)
            .filter((a): a is Action => !!a)
        : [];
      return {
        type: 'composite',
        actions: subActions,
        executionMode: (r['executionMode'] as import('../models/enums').ExecutionMode) ?? 'sequential',
      };
    }
    default:
      return undefined;
  }
}

function coerceStringMap(raw: unknown): Record<string, string> {
  if (!raw || typeof raw !== 'object' || Array.isArray(raw)) return {};
  const out: Record<string, string> = {};
  for (const [key, value] of Object.entries(raw as Record<string, unknown>)) {
    if (value == null) continue;
    if (typeof value === 'string') {
      out[key] = value;
    } else if (typeof value === 'number' || typeof value === 'boolean') {
      out[key] = String(value);
    } else {
      try {
        out[key] = JSON.stringify(value);
      } catch {
        out[key] = String(value);
      }
    }
  }
  return out;
}

export function parseNativeDisplayConfig(raw: Raw): NativeDisplayConfig {
  return {
    version: (raw['version'] as string) ?? '1.0',
    theme: raw['theme'] ? parseTheme(raw['theme'] as Raw) : undefined,
    styleClasses: Array.isArray(raw['styleClasses'])
      ? (raw['styleClasses'] as Raw[]).map(parseStyleClass)
      : [],
    variables: (raw['variables'] as Record<string, unknown>) ?? {},
    root: raw['root'] ? parseNode(raw['root'] as Raw) : undefined,
  };
}

function parseTheme(raw: Raw) {
  return {
    id: (raw['id'] as string) ?? 'default',
    defaultStyle: raw['defaultStyle'] ? parseStyle(raw['defaultStyle'] as Raw) : {},
    colors: (raw['colors'] as Record<string, string>) ?? {},
  };
}

function parseStyleClass(raw: Raw) {
  return {
    name: (raw['name'] as string) ?? '',
    style: raw['style'] ? parseStyle(raw['style'] as Raw) : {},
  };
}

function parseNode(raw: Raw): NativeDisplayNode {
  const type = raw['type'] as string;

  if (type === 'container') {
    return {
      type: 'container',
      id: (raw['id'] as string) ?? '',
      containerType: (raw['containerType'] as string)?.toLowerCase() as import('../models/enums').ContainerType ?? 'vertical',
      children: Array.isArray(raw['children'])
        ? (raw['children'] as Raw[]).map(parseNode)
        : [],
      layout: raw['layout'] ? parseLayout(raw['layout'] as Raw) : undefined,
      style: raw['style'] ? parseStyle(raw['style'] as Raw) : undefined,
      styleClass: raw['styleClass'] as string | undefined,
      visible: raw['visible'] as string | undefined,
      actions: parseActions(raw['actions']),
      animation: raw['animation'] ? parseAnimation(raw['animation'] as Raw) : undefined,
      galleryConfig: raw['galleryConfig'] ? raw['galleryConfig'] as import('../models/GalleryConfig').GalleryConfig : undefined,
      dividerConfig: raw['dividerConfig'] ? raw['dividerConfig'] as import('../models/NativeDisplayNode').DividerConfig : undefined,
    };
  }

  // element (default)
  return {
    type: 'element',
    id: (raw['id'] as string) ?? '',
    elementType: (raw['elementType'] as string)?.toLowerCase() as import('../models/enums').ElementType ?? 'text',
    bindings: coerceStringMap(raw['bindings']),
    layout: raw['layout'] ? parseLayout(raw['layout'] as Raw) : undefined,
    style: raw['style'] ? parseStyle(raw['style'] as Raw) : undefined,
    styleClass: raw['styleClass'] as string | undefined,
    visible: raw['visible'] as string | undefined,
    // Parse element actions the same way as containers so metadata gets
    // coerced and typed. (Casting the raw map used to skip that.)
    actions: parseActions(raw['actions']),
    animation: raw['animation'] ? parseAnimation(raw['animation'] as Raw) : undefined,
    dividerConfig: raw['dividerConfig'] ? raw['dividerConfig'] as import('../models/NativeDisplayNode').DividerConfig : undefined,
    imageConfig: raw['imageConfig'] ? raw['imageConfig'] as import('../models/NativeDisplayNode').ImageConfig : undefined,
    htmlConfig: raw['htmlConfig'] ? raw['htmlConfig'] as import('../models/NativeDisplayNode').HtmlConfig : undefined,
  };
}

function parseLayout(raw: Raw): import('../models/Layout').Layout {
  return {
    width: parseDimension(raw['width']),
    height: parseDimension(raw['height']),
    aspectRatio: finiteNum(raw['aspectRatio']),
    offset: raw['offset'] ? raw['offset'] as import('../models/Layout').Offset : undefined,
    padding: raw['padding'] ? raw['padding'] as import('../models/Layout').Spacing : undefined,
    arrangement: raw['arrangement'] ? raw['arrangement'] as import('../models/Layout').ChildArrangement : undefined,
  };
}

function parseStyle(raw: Raw): import('../models/Style').Style {
  return {
    textColor: raw['textColor'] as string | undefined,
    fontSize: raw['fontSize'] != null ? parseTextDimension(raw['fontSize']) : undefined,
    fontFamily: raw['fontFamily'] as string | undefined,
    fontWeight: raw['fontWeight'] as import('../models/enums').FontWeight | undefined,
    fontStyle: raw['fontStyle'] as import('../models/enums').FontStyle | undefined,
    lineHeight: raw['lineHeight'] != null ? parseTextDimension(raw['lineHeight']) : undefined,
    letterSpacing: finiteNum(raw['letterSpacing']),
    textDecoration: raw['textDecoration'] as import('../models/enums').TextDecoration | undefined,
    textAlign: raw['textAlign'] as string | undefined,
    maxLines: finiteNum(raw['maxLines']),
    overflow: raw['overflow'] as import('../models/enums').TextOverflow | undefined,
    textShadow: raw['textShadow'] ? raw['textShadow'] as import('../models/Style').TextShadow : undefined,
    textGradient: raw['textGradient'] ? raw['textGradient'] as import('../models/Style').TextGradient : undefined,
    background: raw['background'] ? raw['background'] as import('../models/Background').Background : undefined,
    backgroundColor: raw['backgroundColor'] as string | undefined,
    borderRadius: raw['borderRadius'] != null ? parseDimension(raw['borderRadius']) : undefined,
    borderWidth: finiteNum(raw['borderWidth']),
    borderColor: raw['borderColor'] as string | undefined,
    shadowColor: raw['shadowColor'] as string | undefined,
    shadowRadius: finiteNum(raw['shadowRadius']),
    shadowOffsetX: finiteNum(raw['shadowOffsetX']),
    shadowOffsetY: finiteNum(raw['shadowOffsetY']),
    opacity: finiteNum(raw['opacity']),
  };
}
