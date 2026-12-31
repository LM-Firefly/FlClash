package com.follow.clash

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.w3c.dom.Element
import java.io.File
import javax.xml.parsers.DocumentBuilderFactory

private val KEPT = listOf("mitm/ca.key", "mitm/ca.crt", "tailscale")

class BackupRulesTest {
    @Test
    fun `what identifies this device stays on it`() {
        val sections = rootOf("backup_rules").let(::listOf) +
            listOf("cloud-backup", "device-transfer").map { rootOf("data_extraction_rules").children(it).single() }

        assertEquals(3, sections.size)
        for (section in sections) {
            val excluded = section.children("exclude")
                .filter { it.getAttribute("domain") == "file" }
                .map { it.getAttribute("path") }
            assertTrue("${section.tagName}: $excluded", excluded.containsAll(KEPT))
        }
    }

    private fun rootOf(name: String): Element =
        DocumentBuilderFactory.newInstance().newDocumentBuilder().parse(File("src/main/res/xml/$name.xml")).documentElement

    private fun Element.children(tag: String): List<Element> =
        getElementsByTagName(tag).let { found -> (0 until found.length).map { found.item(it) as Element } }
}
