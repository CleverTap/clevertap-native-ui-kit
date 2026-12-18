package com.clevertap.android.nativedisplay.handler

import com.clevertap.android.nativedisplay.BuildConfig
import com.clevertap.android.nativedisplay.models.Action
import com.clevertap.android.nativedisplay.models.ExecutionMode
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Unit tests for [ActionAttributionExtras] — the pure helper that turns an [Action] into
 * a flat property bag for the Core SDK's `pushDisplayUnit*EventForID(unitId, HashMap)` overload.
 */
class ActionAttributionExtrasTest {

    @Test
    fun `from with null action returns empty map`() {
        val extras = ActionAttributionExtras.from(action = null)
        assertTrue(extras.isEmpty())
    }

    @Test
    fun `from open_url emits url and browser flag`() {
        val action = Action.OpenUrl(
            url = "https://example.com",
            openInBrowser = true,
            customTabsEnabled = false
        )
        val extras = ActionAttributionExtras.from(action)

        assertEquals("open_url", extras["action_type"])
        assertEquals("https://example.com", extras["action_url"])
        assertEquals(true, extras["action_open_in_browser"])
        assertFalse(extras.containsKey("wzrk_btn_id"))
    }

    @Test
    fun `from custom_action spreads JsonObject value entries verbatim`() {
        val action = Action.CustomAction(
            key = "kv",
            value = buildJsonObject {
                put("sku", "SKU-123")
                put("qty", 2)
            },
            metadata = mapOf("campaign" to "summer", "tier" to "gold")
        )
        val extras = ActionAttributionExtras.from(action)

        assertEquals("custom", extras["action_type"])
        assertEquals("kv", extras["action_key"])
        // Value entries land as first-class extras (no stringified action_value blob).
        assertFalse(
            "action_value should not be set when value is a JsonObject",
            extras.containsKey("action_value")
        )
        assertEquals("SKU-123", extras["sku"])
        assertEquals(2L, extras["qty"])
        // metadata entries continue to spread verbatim alongside value entries
        assertEquals("summer", extras["campaign"])
        assertEquals("gold", extras["tier"])
    }

    @Test
    fun `from custom_action metadata wins on key collision with value entries`() {
        val action = Action.CustomAction(
            key = "kv",
            value = buildJsonObject {
                put("user_id", "from-value")
                put("only_in_value", "v")
            },
            metadata = mapOf("user_id" to "from-meta", "only_in_meta" to "m")
        )
        val extras = ActionAttributionExtras.from(action)

        // metadata is spread AFTER value entries → last-write-wins on collision
        assertEquals("from-meta", extras["user_id"])
        // non-colliding entries from both sides are preserved
        assertEquals("v", extras["only_in_value"])
        assertEquals("m", extras["only_in_meta"])
    }

    @Test
    fun `from custom_action with empty JsonObject value emits no spread entries`() {
        val action = Action.CustomAction(
            key = "kv",
            value = buildJsonObject { },
            metadata = null
        )
        val extras = ActionAttributionExtras.from(action)

        assertEquals("custom", extras["action_type"])
        assertEquals("kv", extras["action_key"])
        assertFalse(
            "Empty JsonObject value should not emit action_value",
            extras.containsKey("action_value")
        )
        // Exactly the reserved keys, nothing else.
        assertEquals(
            setOf("action_type", "action_key"),
            extras.keys
        )
    }

    @Test
    fun `from custom_action scalar value round-trips as native type`() {
        val action = Action.CustomAction(
            key = "amount",
            value = JsonPrimitive(42),
            metadata = null
        )
        val extras = ActionAttributionExtras.from(action)
        assertEquals(42L, extras["action_value"])
    }

    @Test
    fun `from custom_action metadata spreads BE-injected wzrk attribution fields`() {
        val action = Action.CustomAction(
            key = "kv",
            value = buildJsonObject { },
            metadata = mapOf(
                "wzrk_element_id" to "btn_hero",
                "wzrk_c2a" to "Buy Now",
                "wzrk_act" to "click"
            )
        )
        val extras = ActionAttributionExtras.from(action)

        // BE-injected wzrk_* fields arrive via metadata and flow through as-is
        assertEquals("btn_hero", extras["wzrk_element_id"])
        assertEquals("Buy Now", extras["wzrk_c2a"])
        assertEquals("click", extras["wzrk_act"])
    }

    @Test
    fun `from navigate emits destination and spreads params`() {
        val action = Action.Navigate(
            destination = "profile",
            params = mapOf("user_id" to "u-1")
        )
        val extras = ActionAttributionExtras.from(action)
        assertEquals("navigate", extras["action_type"])
        assertEquals("profile", extras["action_destination"])
        assertEquals("u-1", extras["user_id"])
        assertFalse(extras.containsKey("wzrk_btn_id"))
    }

    @Test
    fun `from track_event emits event name and spreads properties`() {
        val action = Action.TrackEvent(
            eventName = "Banner Tapped",
            properties = mapOf(
                "position" to JsonPrimitive(3),
                "is_hero" to JsonPrimitive(true)
            )
        )
        val extras = ActionAttributionExtras.from(action)
        assertEquals("Banner Tapped", extras["action_event_name"])
        assertEquals(3L, extras["position"])
        assertEquals(true, extras["is_hero"])
    }

    @Test
    fun `from composite emits count and mode`() {
        val action = Action.CompositeAction(
            actions = listOf(
                Action.OpenUrl("https://a", openInBrowser = false, customTabsEnabled = true),
                Action.Navigate("home", null)
            ),
            executionMode = ExecutionMode.PARALLEL
        )
        val extras = ActionAttributionExtras.from(action)
        assertEquals(2, extras["action_count"])
        assertEquals("parallel", extras["action_mode"])
    }

    // sanitize

    @Test
    fun `sanitize on null input returns only the ND lib version stamp`() {
        val out = ActionAttributionExtras.sanitize(null)
        assertEquals(BuildConfig.ND_LIB_VERSION_NAME, out["nd_lib_v_name"])
        assertEquals(BuildConfig.ND_LIB_VERSION_CODE, out["nd_lib_v_code"])
        assertEquals(setOf("nd_lib_v_name", "nd_lib_v_code"), out.keys)
    }

    @Test
    fun `sanitize on empty input returns only the ND lib version stamp`() {
        val out = ActionAttributionExtras.sanitize(emptyMap())
        assertEquals(BuildConfig.ND_LIB_VERSION_NAME, out["nd_lib_v_name"])
        assertEquals(BuildConfig.ND_LIB_VERSION_CODE, out["nd_lib_v_code"])
        assertEquals(setOf("nd_lib_v_name", "nd_lib_v_code"), out.keys)
    }

    @Test
    fun `sanitize keeps scalars and collections drops nulls and empty keys`() {
        val input: Map<String, Any?> = mapOf(
            "s" to "x",
            "i" to 1,
            "b" to true,
            "n" to null,
            "" to "ignored",
            "arr" to listOf(1, 2, 3),
            "obj" to mapOf("k" to "v")
        )
        val out = ActionAttributionExtras.sanitize(input)
        assertEquals("x", out["s"])
        assertEquals(1, out["i"])
        assertEquals(true, out["b"])
        assertFalse(out.containsKey("n"))
        assertFalse(out.containsKey(""))
        assertEquals(listOf(1, 2, 3), out["arr"])
        assertEquals(mapOf("k" to "v"), out["obj"])
        // Version stamp is always present alongside caller-supplied keys.
        assertEquals(BuildConfig.ND_LIB_VERSION_NAME, out["nd_lib_v_name"])
        assertEquals(BuildConfig.ND_LIB_VERSION_CODE, out["nd_lib_v_code"])
    }

    @Test
    fun `sanitize does not overwrite caller-supplied version keys`() {
        val input: Map<String, Any?> = mapOf(
            "nd_lib_v_name" to "caller-wins",
            "nd_lib_v_code" to 999_999
        )
        val out = ActionAttributionExtras.sanitize(input)
        assertEquals("caller-wins", out["nd_lib_v_name"])
        assertEquals(999_999, out["nd_lib_v_code"])
    }

    // versionStamp

    @Test
    fun `versionStamp returns exactly the ND lib version keys`() {
        val out = ActionAttributionExtras.versionStamp()
        assertEquals(BuildConfig.ND_LIB_VERSION_NAME, out["nd_lib_v_name"])
        assertEquals(BuildConfig.ND_LIB_VERSION_CODE, out["nd_lib_v_code"])
        assertEquals(setOf("nd_lib_v_name", "nd_lib_v_code"), out.keys)
    }

    // slideViewedExtras (FR8 per-slide impression payload) — built the SAME way element clicks
    // are: spread the slide action's metadata, or fall back to id + index basics. The version
    // stamp is NOT added here (the bridge adds it via sanitize, exactly like the clicked path).

    @Test
    fun `slideViewedExtras with no action falls back to wzrk_element_id and wzrk_index`() {
        val out = ActionAttributionExtras.slideViewedExtras(action = null, elementId = "slide_2", index = 2)

        assertEquals("slide_2", out["wzrk_element_id"])
        assertEquals(2, out["wzrk_index"])
        // Version stamp is added later by sanitize — the helper itself emits only the basics.
        assertEquals(setOf("wzrk_element_id", "wzrk_index"), out.keys)
        assertFalse(out.containsKey("nd_lib_v_name"))
        assertFalse(out.containsKey("nd_lib_v_code"))
    }

    @Test
    fun `slideViewedExtras fallback types are Core-SDK-friendly scalars`() {
        val out = ActionAttributionExtras.slideViewedExtras(action = null, elementId = "hero", index = 0)

        // wzrk_element_id must be a String, wzrk_index a 0-based Int (not a String/Long).
        assertTrue("wzrk_element_id should be a String", out["wzrk_element_id"] is String)
        assertTrue("wzrk_index should be an Int", out["wzrk_index"] is Int)
        assertEquals(0, out["wzrk_index"])
    }

    @Test
    fun `slideViewedExtras with an action spreads ONLY the BE wzrk metadata and drops action mechanics`() {
        // Settled slide carries an action whose metadata the BE injected with wzrk_* fields.
        // An impression must carry ONLY that metadata — NOT the CLICK mechanics (action_type,
        // action_url, action_open_in_browser, …) that `from()` adds.
        val action = Action.OpenUrl(
            url = "https://example.com/slide",
            openInBrowser = true,
            customTabsEnabled = false,
            metadata = mapOf(
                "wzrk_element_id" to "promo_slide",
                "wzrk_index" to "3",
                "wzrk_act" to "open_url",
                "wzrk_c2a" to "Shop"
            )
        )
        val out = ActionAttributionExtras.slideViewedExtras(action = action, elementId = "fallback_id", index = 99)

        // BE-injected metadata is spread verbatim; its own ids win over the fallback id/index.
        assertEquals("promo_slide", out["wzrk_element_id"])
        assertEquals("3", out["wzrk_index"])
        assertEquals("open_url", out["wzrk_act"])
        assertEquals("Shop", out["wzrk_c2a"])

        // NONE of the action_* click mechanics may leak onto the impression.
        assertFalse("action_type must not be present", out.containsKey("action_type"))
        assertFalse("action_url must not be present", out.containsKey("action_url"))
        assertFalse("action_open_in_browser must not be present", out.containsKey("action_open_in_browser"))
        assertFalse("action_key must not be present", out.containsKey("action_key"))
        assertFalse("action_value must not be present", out.containsKey("action_value"))
        // No action_* keys at all, and no version stamp yet (sanitize adds it on the bridge boundary).
        assertTrue("no action_* keys may leak", out.keys.none { it.startsWith("action_") })
        assertFalse(out.containsKey("nd_lib_v_name"))

        // Every emitted key is wzrk_* metadata.
        assertTrue("only wzrk_* keys expected", out.keys.all { it.startsWith("wzrk_") })
    }

    @Test
    fun `slideViewedExtras gap-fills wzrk_element_id and wzrk_index when metadata omits them`() {
        // The slide's action metadata carries some wzrk_* fields but not the impression basics —
        // the helper must gap-fill wzrk_element_id (node id) and wzrk_index (settled index).
        val action = Action.CustomAction(
            key = "kv",
            value = JsonPrimitive("noop"),
            metadata = mapOf("wzrk_c2a" to "Buy")
        )
        val out = ActionAttributionExtras.slideViewedExtras(action = action, elementId = "slide_7", index = 7)

        assertEquals("Buy", out["wzrk_c2a"])
        // Gap-filled from the node id / settled index.
        assertEquals("slide_7", out["wzrk_element_id"])
        assertEquals(7, out["wzrk_index"])
        // Still no action_* mechanics leaked.
        assertTrue("no action_* keys may leak", out.keys.none { it.startsWith("action_") })
    }

    @Test
    fun `slideViewedExtras with an action that has no metadata map falls back to basics`() {
        // Navigate exposes no metadata field — treat as no-metadata and fall back to id + index.
        val action = Action.Navigate(destination = "profile")
        val out = ActionAttributionExtras.slideViewedExtras(action = action, elementId = "slide_4", index = 4)

        assertEquals("slide_4", out["wzrk_element_id"])
        assertEquals(4, out["wzrk_index"])
        assertEquals(setOf("wzrk_element_id", "wzrk_index"), out.keys)
        assertTrue("no action_* keys may leak", out.keys.none { it.startsWith("action_") })
    }

    @Test
    fun `slideViewedExtras sanitized for the bridge gains the version stamp`() {
        // Mirrors the bridge: HashMap<String, Any>(sanitize(slideViewedExtras(...))).
        val payload = ActionAttributionExtras.sanitize(
            ActionAttributionExtras.slideViewedExtras(action = null, elementId = "slide_9", index = 9)
        )
        assertEquals("slide_9", payload["wzrk_element_id"])
        assertEquals(9, payload["wzrk_index"])
        // sanitize stamps the ND SDK version, same as the clicked path.
        assertEquals(BuildConfig.ND_LIB_VERSION_NAME, payload["nd_lib_v_name"])
        assertEquals(BuildConfig.ND_LIB_VERSION_CODE, payload["nd_lib_v_code"])
    }
}
