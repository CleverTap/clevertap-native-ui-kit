package com.clevertap.android.nativedisplay.renderer

import androidx.compose.ui.unit.dp
import com.clevertap.android.nativedisplay.models.Dimension
import com.clevertap.android.nativedisplay.models.ElementType
import com.clevertap.android.nativedisplay.models.GalleryConfig
import com.clevertap.android.nativedisplay.models.Layout
import com.clevertap.android.nativedisplay.models.NativeDisplayElement
import com.clevertap.android.nativedisplay.models.SnapBehavior
import com.clevertap.android.nativedisplay.models.SpecialDimension
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Pure-logic coverage for the flow-mode (free_flow / free_flow_grid) layout
 * helpers. Guards the W1 fix (per-slide percent width must resolve against the
 * resolved carousel width, never collapse) and the W2 decisions
 * (full-height default D1, opt-in snap-to-viewport D2).
 */
class GalleryFlowLayoutTest {

    private fun element(layout: Layout?) =
        NativeDisplayElement(id = "slide", elementType = ElementType.TEXT, layout = layout)

    // --- W1: per-slide percent width resolves explicitly against the carousel ---

    @Test
    fun `percent width resolves against carousel width`() {
        val dim = Dimension(40f, com.clevertap.android.nativedisplay.models.DimensionUnit.PERCENT)
        // 40% of 300dp = 120dp — three such slides (+gaps) => ~2.5 visible.
        assertEquals(120.dp, slideMainAxisDp(dim, 300.dp))
    }

    @Test
    fun `match_parent width resolves to full carousel width`() {
        assertEquals(300.dp, slideMainAxisDp(Dimension.MATCH_PARENT, 300.dp))
    }

    // --- SDK-6499: 100% free_flow slides are edge-to-edge (no spacing strip) ---

    @Test
    fun `100 percent width fills full carousel extent despite spacing`() {
        // Hero slide: must be edge-to-edge, no spacing-sized gap at the edge.
        val dim = Dimension.percent(100f)
        assertEquals(300.dp, slideMainAxisDp(dim, 300.dp, spacing = 10.dp))
    }

    @Test
    fun `sub-100 percent width still subtracts one inter-item gap`() {
        // 50% => (300 - 10) * 0.5 = 145dp so two slides + the 10dp gap == 300dp.
        val dim = Dimension.percent(50f)
        assertEquals(145.dp, slideMainAxisDp(dim, 300.dp, spacing = 10.dp))
    }

    @Test
    fun `two 50 percent slides plus spacing fit the carousel exactly`() {
        val half = slideMainAxisDp(Dimension.percent(50f), 300.dp, spacing = 10.dp)!!
        val spacing = 10.dp
        assertEquals(300.dp, half + half + spacing)
    }

    @Test
    fun `over-100 percent width stays oversized against full extent`() {
        // 120% => 1.2 * 300 = 360dp (intentionally wider than the viewport).
        val dim = Dimension.percent(120f)
        assertEquals(360.dp, slideMainAxisDp(dim, 300.dp, spacing = 10.dp))
    }

    @Test
    fun `wrap_content and fixed and null widths defer to applySizing`() {
        assertNull(slideMainAxisDp(Dimension.WRAP_CONTENT, 300.dp))
        assertNull(slideMainAxisDp(Dimension.dp(80f), 300.dp))
        assertNull(slideMainAxisDp(null, 300.dp))
    }

    // --- W2 / D2: snap-to-viewport is opt-in; default (center) stays continuous ---

    @Test
    fun `flow snap is opt-in and off for none and center`() {
        assertFalse(GalleryConfig(snapBehavior = SnapBehavior.NONE).isFlowSnapEnabled())
        assertFalse(GalleryConfig(snapBehavior = SnapBehavior.CENTER).isFlowSnapEnabled())
        assertFalse(GalleryConfig().isFlowSnapEnabled()) // model default is CENTER
    }

    @Test
    fun `flow snap enabled for start and end`() {
        assertTrue(GalleryConfig(snapBehavior = SnapBehavior.START).isFlowSnapEnabled())
        assertTrue(GalleryConfig(snapBehavior = SnapBehavior.END).isFlowSnapEnabled())
    }

    // --- W2 / D1: full-height default unless the slide declares its own size ---

    @Test
    fun `horizontal slide with no height fills cross axis`() {
        assertTrue(element(Layout(width = Dimension.percent(40f))).shouldFillCrossAxis(horizontal = true))
        assertTrue(element(null).shouldFillCrossAxis(horizontal = true))
    }

    @Test
    fun `slide with explicit height or aspectRatio does not fill cross axis`() {
        assertFalse(element(Layout(height = Dimension.dp(200f))).shouldFillCrossAxis(horizontal = true))
        assertFalse(element(Layout(aspectRatio = 1.7778f)).shouldFillCrossAxis(horizontal = true))
    }

    // --- withSlideLayout neutralises the box-owned axis so applySizing won't double-apply ---

    @Test
    fun `withSlideLayout forces match_parent on the owned axes and preserves id`() {
        val original = element(Layout(width = Dimension.percent(40f)))
        val slide = original.withSlideLayout(
            forceFillMain = true,
            forceFillCross = true,
            horizontal = true,
        )
        assertEquals("slide", slide.id)
        assertEquals(SpecialDimension.MATCH_PARENT, slide.layout?.width?.special)
        assertEquals(SpecialDimension.MATCH_PARENT, slide.layout?.height?.special)
    }

    @Test
    fun `withSlideLayout leaves unforced declared dimensions untouched`() {
        val original = element(Layout(width = Dimension.percent(40f), height = Dimension.dp(200f)))
        val slide = original.withSlideLayout(
            forceFillMain = true,
            forceFillCross = false, // height is declared -> keep it
            horizontal = true,
        )
        assertEquals(SpecialDimension.MATCH_PARENT, slide.layout?.width?.special)
        assertEquals(200f, slide.layout?.height?.value)
        assertNull(slide.layout?.height?.special)
    }

    // --- W7 parity: flow currentPage tracks the LEADING slide, not the viewport center ---

    @Test
    fun `free_flow currentPage is leading slide 0 at initial rest`() {
        // 40%-width slides in a 300-wide viewport => each slide is 120 wide and
        // ~2.5 are visible at rest. The viewport center (150) falls inside slide 1,
        // but the leading edge (closest to viewport start 0) must be slide 0 so
        // the first dot is active.
        val visible = listOf(0 to 0, 1 to 120, 2 to 240)
        assertEquals(
            0,
            leadingEdgeIndex(
                visibleIndexOffsets = visible,
                viewportStartOffset = 0,
                fallbackIndex = 0,
            ),
        )
    }

    @Test
    fun `free_flow currentPage advances to the leading slide as it scrolls`() {
        // Scrolled so slide 1's leading edge sits ~at the viewport start
        // (slide 0 is mostly off-screen at -80, slide 1 at +40).
        val visible = listOf(0 to -80, 1 to 40, 2 to 160)
        assertEquals(
            1,
            leadingEdgeIndex(
                visibleIndexOffsets = visible,
                viewportStartOffset = 0,
                fallbackIndex = 0,
            ),
        )
    }

    @Test
    fun `leadingEdgeIndex falls back when nothing is visible`() {
        assertEquals(
            3,
            leadingEdgeIndex(
                visibleIndexOffsets = emptyList(),
                viewportStartOffset = 0,
                fallbackIndex = 3,
            ),
        )
    }
}
