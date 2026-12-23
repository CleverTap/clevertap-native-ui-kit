package com.clevertap.android.nativedisplay.renderer

import com.clevertap.android.nativedisplay.models.Dimension
import com.clevertap.android.nativedisplay.models.Layout
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Pure-logic coverage for [resolveSizingPlan], the decision that drives the
 * `Modifier`-chain ordering inside `applySizing`.
 *
 * The rule under test (mirrors the root contract in
 * `NativeDisplayRenderer.resolveRootHeightPx`): when `aspectRatio` is set AND
 * width/height are NOT both fixed (dp/px), the node resolves its **width**
 * against the parent and **derives height from the ratio**, ignoring any
 * explicit `height` percent. aspectRatio is skipped only when BOTH width AND
 * height are fixed dp/px simultaneously.
 */
class ApplySizingPlanTest {

    // 1. width% + height% + aspectRatio => width honored, height derived, height% ignored.
    @Test
    fun `dashboard payload honors width and derives height ignoring explicit height percent`() {
        // {offset:{x:13,y:11,%}, width:{69,%}, height:{38,%}, aspectRatio:1.3333}
        val layout = Layout(
            width = Dimension.percent(69f),
            height = Dimension.percent(38f),
            aspectRatio = 1.3333f,
        )
        val plan = resolveSizingPlan(layout)

        assertTrue("aspectRatio must be active", plan.aspectRatioActive)
        assertFalse("width-driven (not height-driven)", plan.heightDriven)
        assertEquals(1.3333f, plan.ratio)
        // Width modifier is applied FIRST; the ratio derives height.
        assertTrue("width modifier applied", plan.applyWidth)
        // Explicit height percent is IGNORED — height modifier skipped.
        assertFalse("explicit height% ignored", plan.applyHeight)
    }

    // 2. height-only + aspectRatio => height-driven, width derived.
    @Test
    fun `height only with aspectRatio is height driven and derives width`() {
        val layout = Layout(
            width = null,
            height = Dimension.percent(38f),
            aspectRatio = 1.5f,
        )
        val plan = resolveSizingPlan(layout)

        assertTrue(plan.aspectRatioActive)
        assertTrue("height-driven", plan.heightDriven)
        assertEquals(1.5f, plan.ratio)
        assertTrue("height modifier applied", plan.applyHeight)
        assertFalse("width derived from ratio", plan.applyWidth)
    }

    // 3. both-fixed dp width+height + aspectRatio => aspectRatio skipped, both honored.
    @Test
    fun `both fixed dp dimensions with aspectRatio skips ratio and honors both`() {
        val layout = Layout(
            width = Dimension.dp(200f),
            height = Dimension.dp(100f),
            aspectRatio = 1.7778f,
        )
        val plan = resolveSizingPlan(layout)

        assertFalse("aspectRatio skipped when both dims are fixed", plan.aspectRatioActive)
        assertNull(plan.ratio)
        assertFalse(plan.heightDriven)
        assertTrue("fixed width honored", plan.applyWidth)
        assertTrue("fixed height honored", plan.applyHeight)
    }

    // 4. width% + aspectRatio with no explicit height => width honored, height derived.
    @Test
    fun `width percent with aspectRatio and no height honors width and derives height`() {
        val layout = Layout(
            width = Dimension.percent(69f),
            height = null,
            aspectRatio = 1.3333f,
        )
        val plan = resolveSizingPlan(layout)

        assertTrue(plan.aspectRatioActive)
        assertFalse("width-driven", plan.heightDriven)
        assertTrue(plan.applyWidth)
        assertFalse("height derived, not applied", plan.applyHeight)
    }

    // --- Regression / edge guards ---

    @Test
    fun `no aspectRatio applies width and height independently`() {
        val plan = resolveSizingPlan(
            Layout(width = Dimension.percent(69f), height = Dimension.percent(38f)),
        )
        assertFalse(plan.aspectRatioActive)
        assertTrue(plan.applyWidth)
        assertTrue(plan.applyHeight)
    }

    @Test
    fun `non-positive aspectRatio is inactive`() {
        val plan = resolveSizingPlan(
            Layout(width = Dimension.percent(50f), aspectRatio = 0f),
        )
        assertFalse(plan.aspectRatioActive)
        assertTrue(plan.applyWidth)
        assertTrue(plan.applyHeight)
    }

    @Test
    fun `fixed width but percent height with aspectRatio stays active and width-driven`() {
        // Only ONE dimension is fixed, so aspectRatio is NOT skipped.
        val layout = Layout(
            width = Dimension.dp(200f),
            height = Dimension.percent(38f),
            aspectRatio = 1.3333f,
        )
        val plan = resolveSizingPlan(layout)

        assertTrue("one fixed dim does not disable aspectRatio", plan.aspectRatioActive)
        assertFalse("width present => width-driven", plan.heightDriven)
        assertTrue(plan.applyWidth)
        assertFalse(plan.applyHeight)
    }
}
