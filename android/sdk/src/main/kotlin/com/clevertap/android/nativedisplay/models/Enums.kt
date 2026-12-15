package com.clevertap.android.nativedisplay.models

import com.clevertap.android.nativedisplay.internal.NDLogger
import kotlinx.serialization.KSerializer
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.descriptors.PrimitiveKind
import kotlinx.serialization.descriptors.PrimitiveSerialDescriptor
import kotlinx.serialization.descriptors.SerialDescriptor
import kotlinx.serialization.encoding.Decoder
import kotlinx.serialization.encoding.Encoder

/**
 * Types of containers that can be rendered.
 * Containers hold and organize child nodes (both containers and elements).
 */
@Serializable
enum class ContainerType {
    @SerialName("vertical")
    VERTICAL,
    
    @SerialName("horizontal")
    HORIZONTAL,
    
    @SerialName("box")
    BOX,

    @SerialName("gallery")
    GALLERY
}

/**
 * Types of UI elements that can be rendered.
 * Elements are leaf nodes that display actual content.
 */
@Serializable
enum class ElementType {
    @SerialName("text")
    TEXT,
    
    @SerialName("image")
    IMAGE,
    
    @SerialName("button")
    BUTTON,
    
    @SerialName("video")
    VIDEO,
    
    @SerialName("spacer")
    SPACER,
    
    @SerialName("divider")
    DIVIDER,

    @SerialName("html")
    HTML
}

/**
 * Units for dimension values.
 */
@Serializable
enum class DimensionUnit {
    @SerialName("dp")
    DP,
    
    @SerialName("sp")
    SP,
    
    @SerialName("percent")
    PERCENT,
    
    @SerialName("px")
    PX
}

/**
 * Special dimension values.
 */
@Serializable
enum class SpecialDimension {
    @SerialName("wrap_content")
    WRAP_CONTENT,
    
    @SerialName("match_parent")
    MATCH_PARENT
}

/**
 * Font weight values.
 */
@Serializable
enum class FontWeight {
    @SerialName("normal")
    NORMAL,

    @SerialName("medium")
    MEDIUM,

    @SerialName("bold")
    BOLD,

    @SerialName("light")
    LIGHT
}

/**
 * Font style values.
 */
@Serializable
enum class FontStyle {
    @SerialName("normal")
    NORMAL,

    @SerialName("italic")
    ITALIC
}

/**
 * Text alignment values.
 */
@Serializable
enum class TextAlign {
    @SerialName("left") LEFT,
    @SerialName("center") CENTER,
    @SerialName("right") RIGHT,
    @SerialName("justify") JUSTIFY
}

/**
 * Text decoration values.
 */
@Serializable
enum class TextDecoration {
    @SerialName("none")
    NONE,

    @SerialName("underline")
    UNDERLINE,

    @SerialName("strikethrough")
    STRIKETHROUGH
}

/**
 * Text overflow behavior when text exceeds available space.
 */
@Serializable
enum class TextOverflow {
    @SerialName("clip")
    CLIP,           // Cut off at container edge

    @SerialName("ellipsis")
    ELLIPSIS,       // Show ellipsis (...)

    @SerialName("visible")
    VISIBLE         // Allow text to overflow container
}

/**
 * Orientation for divider and gallery.
 */
@Serializable
enum class Orientation {
    @SerialName("horizontal")
    HORIZONTAL,
    
    @SerialName("vertical")
    VERTICAL
}

/**
 * Snap behavior for gallery/carousel.
 */
@Serializable
enum class SnapBehavior {
    @SerialName("none")
    NONE,           // Currently treated as CENTER snap; free-scroll mode requires a future LazyRow renderer
    
    @SerialName("start")
    START,          // Snap to start
    
    @SerialName("center")
    CENTER,         // Snap to center (one item centered)
    
    @SerialName("end")
    END             // Snap to end
}

/**
 * Arrangement strategies for positioning children in Column/Row containers.
 * Maps to Jetpack Compose Arrangement options.
 */
@Serializable
enum class ArrangementStrategy {
    /**
     * Fixed spacing between children.
     * Uses the spacing value from ChildArrangement.
     * Maps to: Arrangement.spacedBy(spacing.dp)
     */
    @SerialName("spaced")
    SPACED,
    
    /**
     * Space between children, no space at edges.
     * Example: [child1]---[child2]---[child3]
     * Maps to: Arrangement.SpaceBetween
     */
    @SerialName("space_between")
    SPACE_BETWEEN,
    
    /**
     * Equal space between children AND at edges.
     * Example: ---[child1]---[child2]---[child3]---
     * Maps to: Arrangement.SpaceEvenly
     */
    @SerialName("space_evenly")
    SPACE_EVENLY,
    
    /**
     * Equal space around each child (half space at edges).
     * Example: -[child1]--[child2]--[child3]-
     * Maps to: Arrangement.SpaceAround
     */
    @SerialName("space_around")
    SPACE_AROUND,
    
    /**
     * Align children to start, no extra spacing.
     * Example: [child1][child2][child3]          
     * Maps to: Arrangement.Start (horizontal) / Arrangement.Top (vertical)
     */
    @SerialName("start")
    START,
    
    /**
     * Center children, no extra spacing.
     * Example:     [child1][child2][child3]     
     * Maps to: Arrangement.Center
     */
    @SerialName("center")
    CENTER,
    
    /**
     * Align children to end, no extra spacing.
     * Example:          [child1][child2][child3]
     * Maps to: Arrangement.End (horizontal) / Arrangement.Bottom (vertical)
     */
    @SerialName("end")
    END
}

/**
 * Shape of gallery page indicators.
 */
@Serializable
enum class IndicatorShape {
    @SerialName("circle") CIRCLE,
    @SerialName("rectangle") RECTANGLE
}

/**
 * Position of gallery page indicators relative to the gallery.
 */
@Serializable
enum class IndicatorPosition {
    @SerialName("top") TOP,
    @SerialName("bottom") BOTTOM,
    @SerialName("left") LEFT,
    @SerialName("right") RIGHT
}

/**
 * Animation types for component entrance effects.
 * Each component animates independently on first appearance.
 */
@Serializable(with = AnimationTypeSerializer::class)
enum class AnimationType {
    @SerialName("none")
    NONE,

    // === FADE ANIMATIONS ===
    @SerialName("fade_in")
    FADE_IN,

    // === SLIDE ANIMATIONS ===
    @SerialName("slide_in_left")
    SLIDE_IN_LEFT,

    @SerialName("slide_in_right")
    SLIDE_IN_RIGHT,

    @SerialName("slide_in_top")
    SLIDE_IN_TOP,

    @SerialName("slide_in_bottom")
    SLIDE_IN_BOTTOM,

    // === SCALE ANIMATIONS ===
    @SerialName("scale_in")
    SCALE_IN,

    // === COMBINED ANIMATIONS ===
    @SerialName("fade_scale_in")
    FADE_SCALE_IN,

    @SerialName("fade_slide_in")
    FADE_SLIDE_IN
}

/**
 * Easing functions for animations.
 * Maps to Compose's built-in easing functions.
 */
@Serializable(with = EasingSerializer::class)
enum class Easing {
    @SerialName("linear")
    LINEAR,

    @SerialName("ease_in")
    EASE_IN,

    @SerialName("ease_out")
    EASE_OUT,

    @SerialName("ease_in_out")
    EASE_IN_OUT,

    @SerialName("ease_in_back")
    EASE_IN_BACK,

    @SerialName("ease_out_back")
    EASE_OUT_BACK
}

// ---------------------------------------------------------------------------
// Lenient serializers for animation enums.
//
// Scope note: these lenient fallbacks are intentionally limited to the
// animation-config enums (AnimationType, Easing). Structural enums such as
// ContainerType / ElementType / DimensionUnit deliberately keep strict
// (throwing) serialization — an unknown container/element type is a genuine
// schema problem that should be handled as before, not silently defaulted.
//
// Rationale: the backend may send an invalid animation value (e.g.
// `type: "instant"`). Strict enum decoding would throw and fail the ENTIRE
// config parse, discarding an otherwise-renderable payload. Instead we map an
// unknown value to a safe default (no animation) and log a WARNING naming the
// bad value, so the rest of the config still renders.
//
// A custom serializer (rather than Json { coerceInputValues = true }) is used
// deliberately: it works regardless of whether the enclosing field has a
// default, it does not change coercion behaviour for any other enum, and it
// lets us log the exact offending value.
// ---------------------------------------------------------------------------

private const val ANIMATION_ENUM_LOG_TAG = "NDAnimationEnum"

/**
 * Lenient [KSerializer] for [AnimationType]. Serializes to the entry's
 * `@SerialName` string; deserializes a known serial-name string to its enum
 * value, and any unknown/invalid value to [AnimationType.NONE] after logging a
 * warning. Never throws on an unrecognized value.
 */
internal object AnimationTypeSerializer : KSerializer<AnimationType> {

    override val descriptor: SerialDescriptor =
        PrimitiveSerialDescriptor("AnimationType", PrimitiveKind.STRING)

    private val bySerialName: Map<String, AnimationType> = mapOf(
        "none" to AnimationType.NONE,
        "fade_in" to AnimationType.FADE_IN,
        "slide_in_left" to AnimationType.SLIDE_IN_LEFT,
        "slide_in_right" to AnimationType.SLIDE_IN_RIGHT,
        "slide_in_top" to AnimationType.SLIDE_IN_TOP,
        "slide_in_bottom" to AnimationType.SLIDE_IN_BOTTOM,
        "scale_in" to AnimationType.SCALE_IN,
        "fade_scale_in" to AnimationType.FADE_SCALE_IN,
        "fade_slide_in" to AnimationType.FADE_SLIDE_IN
    )

    private val toSerialName: Map<AnimationType, String> =
        bySerialName.entries.associate { (name, value) -> value to name }

    override fun serialize(encoder: Encoder, value: AnimationType) {
        encoder.encodeString(toSerialName.getValue(value))
    }

    override fun deserialize(decoder: Decoder): AnimationType {
        val raw = decoder.decodeString()
        return bySerialName[raw] ?: run {
            NDLogger.w(
                ANIMATION_ENUM_LOG_TAG,
                "Unknown animation type '$raw'; falling back to AnimationType.NONE (no animation)"
            )
            AnimationType.NONE
        }
    }
}

/**
 * Lenient [KSerializer] for [Easing]. Serializes to the entry's `@SerialName`
 * string; deserializes a known serial-name string to its enum value, and any
 * unknown/invalid value to [Easing.LINEAR] after logging a warning. Never
 * throws on an unrecognized value.
 */
internal object EasingSerializer : KSerializer<Easing> {

    override val descriptor: SerialDescriptor =
        PrimitiveSerialDescriptor("Easing", PrimitiveKind.STRING)

    private val bySerialName: Map<String, Easing> = mapOf(
        "linear" to Easing.LINEAR,
        "ease_in" to Easing.EASE_IN,
        "ease_out" to Easing.EASE_OUT,
        "ease_in_out" to Easing.EASE_IN_OUT,
        "ease_in_back" to Easing.EASE_IN_BACK,
        "ease_out_back" to Easing.EASE_OUT_BACK
    )

    private val toSerialName: Map<Easing, String> =
        bySerialName.entries.associate { (name, value) -> value to name }

    override fun serialize(encoder: Encoder, value: Easing) {
        encoder.encodeString(toSerialName.getValue(value))
    }

    override fun deserialize(decoder: Decoder): Easing {
        val raw = decoder.decodeString()
        return bySerialName[raw] ?: run {
            NDLogger.w(
                ANIMATION_ENUM_LOG_TAG,
                "Unknown easing '$raw'; falling back to Easing.LINEAR"
            )
            Easing.LINEAR
        }
    }
}
