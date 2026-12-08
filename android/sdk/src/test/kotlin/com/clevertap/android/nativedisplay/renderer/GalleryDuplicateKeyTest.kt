package com.clevertap.android.nativedisplay.renderer

import com.clevertap.android.nativedisplay.models.ElementType
import com.clevertap.android.nativedisplay.models.NativeDisplayElement
import com.clevertap.android.nativedisplay.models.NativeDisplayNode
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * SDK-6460 (W6): the gallery must tolerate duplicate sibling slide ids.
 *
 * `LazyRow` / `LazyColumn` throw `IllegalArgumentException: Key "..." was already
 * used` when two items resolve to the same key, which hard-crashes the whole
 * carousel. [collisionSafeSlideKeys] is what every gallery mode now feeds into
 * `key = { ... }`, so proving it always returns distinct keys (and drops no
 * slide) proves the lazy lists can never receive a colliding key — i.e. the
 * carousel measures/renders without throwing, for every mode.
 */
class GalleryDuplicateKeyTest {

    private fun slide(id: String): NativeDisplayNode =
        NativeDisplayElement(id = id, elementType = ElementType.TEXT)

    private fun keysFor(vararg ids: String): List<String> =
        collisionSafeSlideKeys(ids.map { slide(it) })

    @Test
    fun `two children sharing an id produce distinct keys and drop no slide`() {
        val keys = keysFor("dup", "dup")

        assertEquals("no slide dropped", 2, keys.size)
        assertEquals("all keys unique", keys.size, keys.toSet().size)
    }

    @Test
    fun `first occurrence keeps the plain id and later duplicate is disambiguated`() {
        val keys = keysFor("dup", "dup")

        assertEquals("dup", keys[0])
        assertTrue("duplicate gets a composite key", keys[1] != "dup")
    }

    @Test
    fun `all-identical ids still produce fully distinct keys`() {
        val keys = keysFor("x", "x", "x", "x")

        assertEquals(4, keys.size)
        assertEquals("every key unique", 4, keys.toSet().size)
    }

    @Test
    fun `unique ids are preserved unchanged`() {
        val ids = listOf("a", "b", "c")
        val keys = collisionSafeSlideKeys(ids.map { slide(it) })

        assertEquals(ids, keys)
    }

    @Test
    fun `mixed unique and duplicate ids stay distinct and ordered`() {
        val keys = keysFor("a", "b", "a", "c", "b")

        assertEquals(5, keys.size)
        assertEquals("all keys unique", 5, keys.toSet().size)
        // Unique ids / first occurrences keep their plain id.
        assertEquals("a", keys[0])
        assertEquals("b", keys[1])
        assertEquals("c", keys[3])
    }

    @Test
    fun `empty children list yields empty keys`() {
        assertTrue(collisionSafeSlideKeys(emptyList()).isEmpty())
    }
}
