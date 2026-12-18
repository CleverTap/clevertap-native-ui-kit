package com.clevertap.android.nativedisplay.handler

import com.clevertap.android.nativedisplay.BuildConfig
import com.clevertap.android.nativedisplay.models.Action
import com.clevertap.android.nativedisplay.models.ExecutionMode
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.longOrNull

/**
 * Pure helper that turns an [Action] into a flat map of key/value pairs that the bridge feeds
 * into Core SDK's element-click attribution path.
 *
 * All action entries (including action.metadata which carries BE-injected wzrk_* attribution
 * fields) become Core SDK's additionalProperties map.
 *
 * The BE injects attribution fields such as `wzrk_element_id`, `wzrk_btn_text`,
 * `wzrk_activity_type`, and `wzrk_data` into each action's `metadata` field server-side.
 * The `CustomAction` case already spreads `action.metadata` into the extras map, so these
 * keys reach Core SDK via `additionalProperties` without a dedicated `elementID` parameter.
 *
 * Per-action `metadata` / `params` / `properties` maps are spread verbatim so the client's
 * own keys land on the event with their original names. A `CustomAction.value` that is a
 * JSON object is treated the same way (entries spread); primitive values land under a
 * single `action_value` key.
 *
 * Output keys produced by this helper:
 * - `action_type` — one of `open_url` / `custom` / `navigate` / `event` / `composite`.
 * - `action_key` — the [Action.CustomAction.key] discriminator (e.g. `"kv"` for the BE's
 *   KV-bundle shape, `"close"` for the close-action shape).
 * - Action-specific keys scoped with the `action_` prefix (`action_url`, `action_destination`,
 *   `action_event_name`, …).
 * - Spread entries from `CustomAction.value` JsonObject / metadata / params / properties.
 *
 * Key collisions resolve last-write-wins under this order: reserved keys → value entries →
 * metadata entries.
 */
internal object ActionAttributionExtras {

    private const val KEY_ACTION_TYPE = "action_type"

    // ND SDK version attribution — attached on every clicked event so the server can
    // identify which ND SDK build produced the analytics. Non-`wzrk_` namespace
    // because the `wzrk_*` namespace is owned by the Core SDK / BE enrichment path.
    private const val KEY_ND_LIB_VERSION_NAME = "nd_lib_v_name"
    private const val KEY_ND_LIB_VERSION_CODE = "nd_lib_v_code"

    // Per-slide impression attribution (FR8). Mirrors the element-clicked path,
    // which attributes a tapped element via `wzrk_element_id` in additionalProperties.
    // `wzrk_index` carries the 0-based settled slide index so reporting can count
    // per-slide impressions off `Notification Viewed`.
    internal const val KEY_WZRK_ELEMENT_ID = "wzrk_element_id"
    internal const val KEY_WZRK_INDEX = "wzrk_index"

    fun from(action: Action?): Map<String, Any?> {
        val out = linkedMapOf<String, Any?>()
        if (action != null) appendAction(action, out)
        return out
    }

    private fun appendAction(action: Action, out: MutableMap<String, Any?>) {
        // TODO : we will get all wzrk fields from the server so handle this once after discussion
        when (action) {
            is Action.OpenUrl -> {
                out[KEY_ACTION_TYPE] = "open_url"
                out["action_url"] = action.url
                out["action_open_in_browser"] = action.openInBrowser
                action.metadata?.forEach { (k, v) -> out[k] = v }
            }
            is Action.CustomAction -> {
                out[KEY_ACTION_TYPE] = "custom"
                out["action_key"] = action.key
                val v = action.value
                if (v is JsonObject) {
                    // Spread the bundle entries so the dashboard can slice per KV name
                    // (e.g. the BE's `{ "type": "custom", "key": "kv", "value": {...} }` shape).
                    for ((entryKey, entryValue) in v) {
                        out[entryKey] = jsonElementToScalar(entryValue)
                    }
                } else {
                    out["action_value"] = jsonElementToScalar(v)
                }
                action.metadata?.forEach { (k, v) -> out[k] = v }
            }
            is Action.Navigate -> {
                out[KEY_ACTION_TYPE] = "navigate"
                out["action_destination"] = action.destination
                action.params?.forEach { (k, v) -> out[k] = v }
            }
            is Action.TrackEvent -> {
                out[KEY_ACTION_TYPE] = "event"
                out["action_event_name"] = action.eventName
                action.properties?.forEach { (k, v) -> out[k] = jsonElementToScalar(v) }
            }
            is Action.CompositeAction -> {
                out[KEY_ACTION_TYPE] = "composite"
                out["action_count"] = action.actions.size
                out["action_mode"] = when (action.executionMode) {
                    ExecutionMode.SEQUENTIAL -> "sequential"
                    ExecutionMode.PARALLEL -> "parallel"
                }
            }
        }
    }

    /**
     * Reduce a JsonElement to a Core-SDK-compatible scalar.
     * Scalars (string/number/bool) round-trip as their native type; objects/arrays are
     * serialized to a compact JSON string so the payload remains analytics-friendly.
     */
    private fun jsonElementToScalar(el: JsonElement): Any? = when (el) {
        is JsonNull -> null
        is JsonPrimitive -> when {
            el.isString -> el.content
            el.booleanOrNull != null -> el.boolean()
            el.longOrNull != null -> el.long()
            el.doubleOrNull != null -> el.double()
            else -> el.content
        }
        is JsonObject, is JsonArray -> el.toString()
    }

    private fun JsonPrimitive.boolean(): Boolean = booleanOrNull ?: content.toBoolean()
    private fun JsonPrimitive.long(): Long = longOrNull ?: content.toLong()
    private fun JsonPrimitive.double(): Double = doubleOrNull ?: content.toDouble()

    /**
     * Strip keys whose values are not Core-SDK-friendly scalars (`null`, exotic boxed types)
     * before handing the map to the Core SDK reflective call.
     *
     * Keeps `Number` / `Boolean` / `String` / nested `Map` & `List` (Core SDK serializes those)
     * and drops everything else.
     */
    fun sanitize(extras: Map<String, Any?>?): Map<String, Any> {
        val out = linkedMapOf<String, Any>()
        if (!extras.isNullOrEmpty()) {
            for ((k, v) in extras) {
                if (k.isEmpty() || v == null) continue
                when (v) {
                    is String, is Number, is Boolean, is Map<*, *>, is List<*> -> out[k] = v
                    else -> out[k] = v.toString()
                }
            }
        }
        // Always stamp the ND SDK version on the outgoing payload so the server can
        // attribute the click to a specific SDK build. Caller-supplied keys win — we
        // never overwrite an existing entry under the same key.
        // (Map.putIfAbsent requires API 24; minSdk is 23, so we hand-roll the check.)
        if (KEY_ND_LIB_VERSION_NAME !in out) out[KEY_ND_LIB_VERSION_NAME] = BuildConfig.ND_LIB_VERSION_NAME
        if (KEY_ND_LIB_VERSION_CODE !in out) out[KEY_ND_LIB_VERSION_CODE] = BuildConfig.ND_LIB_VERSION_CODE
        return out
    }

    /**
     * Standalone ND SDK version stamp used by event paths that have no other extras
     * to send (e.g. viewed events). The clicked-event path injects the same keys
     * inside [sanitize] alongside the action-derived extras.
     */
    fun versionStamp(): Map<String, Any> = linkedMapOf(
        KEY_ND_LIB_VERSION_NAME to BuildConfig.ND_LIB_VERSION_NAME,
        KEY_ND_LIB_VERSION_CODE to BuildConfig.ND_LIB_VERSION_CODE
    )

    /**
     * Build the per-slide `Notification Viewed` (FR8) attribution payload. An impression carries
     * ONLY the slide's `wzrk_*` METADATA — never the CLICK mechanics ([from] emits `action_type`,
     * `action_url`, `action_open_in_browser`, `action_key`, `action_value`, …). Those describe how
     * a tap behaves and have no meaning on a view, so this path deliberately does NOT call [from].
     *
     * - **Slide action carries a metadata map** (the BE-injected `wzrk_*` fields — `wzrk_element_id`,
     *   `wzrk_index`, `wzrk_act`, `wzrk_data`, …): spread ONLY that raw metadata. Then gap-fill the
     *   impression basics reporting needs — `wzrk_element_id` = the slide node id and
     *   `wzrk_index` = the settled 0-based index — only if the metadata didn't already carry them.
     * - **No action / action has no metadata map**: fall back to the basics so reporting can still
     *   count per-slide impressions — `wzrk_element_id` = the slide node id,
     *   `wzrk_index` = the settled 0-based index.
     *
     * The ND SDK version stamp (`nd_lib_v_name` / `nd_lib_v_code`) is NOT added here — the
     * bridge applies it via [sanitize] on the way out, identical to the element-clicked path.
     *
     * @param action the settled slide's action (typically `node.actions["onClick"]`), or `null`
     * @param elementId the settled gallery child id (fallback / gap-fill `wzrk_element_id`)
     * @param index the settled 0-based slide index (fallback / gap-fill `wzrk_index`)
     */
    fun slideViewedExtras(action: Action?, elementId: String, index: Int): Map<String, Any?> {
        val metadata = action?.metadataOrNull()
        if (!metadata.isNullOrEmpty()) {
            // Spread ONLY the BE-injected wzrk_* metadata — not the action_* click mechanics.
            val out = linkedMapOf<String, Any?>()
            for ((k, v) in metadata) out[k] = v
            // Gap-fill the impression keys if the metadata didn't carry them.
            if (KEY_WZRK_ELEMENT_ID !in out) out[KEY_WZRK_ELEMENT_ID] = elementId
            if (KEY_WZRK_INDEX !in out) out[KEY_WZRK_INDEX] = index
            return out
        }
        return linkedMapOf(
            KEY_WZRK_ELEMENT_ID to elementId,
            KEY_WZRK_INDEX to index
        )
    }

    /**
     * The action's BE-injected `metadata` map, or `null` for actions that have no metadata field.
     * Only [Action.OpenUrl] and [Action.CustomAction] expose a `metadata` map on the model.
     */
    private fun Action.metadataOrNull(): Map<String, String>? = when (this) {
        is Action.OpenUrl -> metadata
        is Action.CustomAction -> metadata
        else -> null
    }
}
