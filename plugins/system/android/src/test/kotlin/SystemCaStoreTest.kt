package com.follow.clash.system

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.security.KeyStore
import java.security.cert.CertificateFactory
import java.security.cert.X509Certificate

class SystemCaStoreTest {
    private fun locate(vararg held: Pair<String, X509Certificate>) = SystemCaStore.locate(
        ca,
        KeyStore.getInstance(KeyStore.getDefaultType()).apply {
            load(null)
            held.forEach { (alias, certificate) -> setCertificateEntry(alias, certificate) }
        },
    )

    @Test
    fun `a CA of the same name does not count as this one`() {
        assertEquals(ca.subjectX500Principal, namesake.subjectX500Principal)

        val found = locate("system:$HASH.0" to namesake, "user:$HASH.0" to namesake)

        assertFalse(found.system)
        assertFalse(found.user)
        assertEquals(FINGERPRINT, found.fingerprint)
    }

    @Test
    fun `the CA is found behind one of the same name`() {
        val found = locate("system:$HASH.0" to namesake, "system:$HASH.1" to ca)

        assertTrue(found.system)
        assertFalse(found.user)
    }

    @Test
    fun `the user's store is told from the system's`() {
        val found = locate("user:$HASH.0" to ca)

        assertTrue(found.user)
        assertFalse(found.system)
    }

    private companion object {
        const val HASH = "3d72d34a"
        const val FINGERPRINT =
            "FA:05:7B:3F:C9:69:D7:7E:F4:B4:27:73:87:E0:02:84:13:2F:60:94:5E:92:C8:D3:3B:5B:6E:F0:9E:AA:82:78"

        val ca = parse(
            """
            -----BEGIN CERTIFICATE-----
            MIIBajCCARCgAwIBAgIUPdqRyYscWOSuQS+yjSQRoEAYUC8wCgYIKoZIzj0EAwIw
            GjEYMBYGA1UEAwwPRmxDbGFzaCBDQSBURVNUMCAXDTI2MTIyNTAzNDEwMFoYDzIx
            MjYxMjAxMDM0MTAwWjAaMRgwFgYDVQQDDA9GbENsYXNoIENBIFRFU1QwWTATBgcq
            hkjOPQIBBggqhkjOPQMBBwNCAAQVn1iGVTb/xkhaLy0DZWAcL0vJALtNAyeQ37KT
            3rB7V+Y3KxgmwuyK312OAvF7uE4yH4QO4CYmhNG0CA7kttIwozIwMDAdBgNVHQ4E
            FgQUl/mtZbVm6iYRpZjv6x5jCyMa8KMwDwYDVR0TAQH/BAUwAwEB/zAKBggqhkjO
            PQQDAgNIADBFAiEAuSB47ChEVM+utebQtB/OIaOPKaKYVD9B6dV8mIslwMECIFCl
            HHwXUmLX2k48FrALWokylq/96iJdjcwfqqIBpfPN
            -----END CERTIFICATE-----
            """,
        )
        val namesake = parse(
            """
            -----BEGIN CERTIFICATE-----
            MIIBajCCARCgAwIBAgIUP+UCU8H2I0F6V6suEzuy4KJ50r8wCgYIKoZIzj0EAwIw
            GjEYMBYGA1UEAwwPRmxDbGFzaCBDQSBURVNUMCAXDTI2MTIyNTAzNDEwMFoYDzIx
            MjYxMjAxMDM0MTAwWjAaMRgwFgYDVQQDDA9GbENsYXNoIENBIFRFU1QwWTATBgcq
            hkjOPQIBBggqhkjOPQMBBwNCAATMJDKTX20KkOm8SBvATaIsUgpV4RBdZJqUJHG+
            hlAQjKJrsL4k6FEETTE9gDlgDOI3FULuoVdnaPd9kbknDOVeozIwMDAdBgNVHQ4E
            FgQUKSfD4M0XkWSSaFgSWab3rQmIoSAwDwYDVR0TAQH/BAUwAwEB/zAKBggqhkjO
            PQQDAgNIADBFAiA+v0iCqV0t4BOfGWXVj2geXur4dIYH/BLtnjKbjhYEJwIhALnh
            glLObciaW03admp75FQelXiwfX3zIInbrzJO8tMH
            -----END CERTIFICATE-----
            """,
        )

        fun parse(pem: String) = CertificateFactory.getInstance("X.509")
            .generateCertificate(pem.trimIndent().byteInputStream()) as X509Certificate
    }
}
