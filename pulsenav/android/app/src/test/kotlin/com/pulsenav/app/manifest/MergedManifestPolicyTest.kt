package com.pulsenav.app.manifest

import io.kotest.core.spec.style.FunSpec
import java.io.ByteArrayInputStream
import java.io.File
import javax.xml.parsers.DocumentBuilderFactory
import org.w3c.dom.Element

/**
 * Policy gate for the merged manifests of the debug and release builds
 * (incoming-message-reader requirement 1, criteria 1, 2, 4 and 6).
 *
 * The manifest paths come from the `pulsenav.mergedManifest.<variant>` system properties that
 * `app/build.gradle.kts` sets, and the test task depends on the manifest merge tasks.
 */
class MergedManifestPolicyTest : FunSpec({

    test("merged debug manifest satisfies the policy") {
        val violations = MergedManifestPolicy.check(readVariant("debug"))
        check(violations.isEmpty()) { "debug manifest violations: $violations" }
    }

    test("merged release manifest satisfies the policy") {
        val violations = MergedManifestPolicy.check(readVariant("release"))
        check(violations.isEmpty()) { "release manifest violations: $violations" }
    }

    test("a forbidden permission is reported by name") {
        val xml = manifest(permissions = BASELINE + MergedManifestPolicy.READ_CONTACTS + "android.permission.READ_SMS")
        val violations = MergedManifestPolicy.check(xml)
        check(violations.any { "android.permission.READ_SMS" in it }) { violations.toString() }
    }

    test("missing READ_CONTACTS is reported") {
        val violations = MergedManifestPolicy.check(manifest(permissions = BASELINE))
        check(violations.any { MergedManifestPolicy.READ_CONTACTS in it }) { violations.toString() }
    }

    test("duplicate READ_CONTACTS is reported") {
        val xml = manifest(permissions = BASELINE + MergedManifestPolicy.READ_CONTACTS + MergedManifestPolicy.READ_CONTACTS)
        val violations = MergedManifestPolicy.check(xml)
        check(violations.any { MergedManifestPolicy.READ_CONTACTS in it && "2" in it }) { violations.toString() }
    }

    test("an unexpected extra permission is reported by name") {
        val xml = manifest(permissions = BASELINE + MergedManifestPolicy.READ_CONTACTS + "android.permission.RECORD_AUDIO")
        val violations = MergedManifestPolicy.check(xml)
        check(violations.any { "android.permission.RECORD_AUDIO" in it }) { violations.toString() }
    }

    test("an accessibility service is reported by name") {
        val xml = manifest(
            permissions = BASELINE + MergedManifestPolicy.READ_CONTACTS,
            services = """
                <service android:name="com.example.A" android:permission="android.permission.BIND_ACCESSIBILITY_SERVICE">
                  <intent-filter><action android:name="android.accessibilityservice.AccessibilityService"/></intent-filter>
                </service>""",
        )
        val violations = MergedManifestPolicy.check(xml)
        check(violations.any { "com.example.A" in it }) { violations.toString() }
    }
})

private val BASELINE = listOf(
    "android.permission.CAMERA",
    "android.permission.VIBRATE",
    "android.permission.INTERNET",
)

private fun manifest(permissions: List<String>, services: String = ""): String = """
    <manifest xmlns:android="http://schemas.android.com/apk/res/android" package="com.pulsenav.app">
      ${permissions.joinToString("\n") { "<uses-permission android:name=\"$it\"/>" }}
      <application>$services</application>
    </manifest>""".trimIndent()

private fun readVariant(variant: String): String {
    val path = System.getProperty("pulsenav.mergedManifest.$variant")
        ?: error("System property pulsenav.mergedManifest.$variant is not set; run through Gradle")
    val file = File(path)
    check(file.isFile) { "Merged $variant manifest not found at $path" }
    return file.readText()
}

internal object MergedManifestPolicy {
    const val READ_CONTACTS = "android.permission.READ_CONTACTS"
    private const val ANDROID_NS = "http://schemas.android.com/apk/res/android"

    /** Permissions of requirement 1 criterion 1. */
    private val FORBIDDEN = setOf(
        "android.permission.READ_SMS",
        "android.permission.RECEIVE_SMS",
        "android.permission.SEND_SMS",
        "android.permission.RECEIVE_MMS",
        "android.permission.RECEIVE_WAP_PUSH",
        "android.permission.READ_CALL_LOG",
        "android.permission.WRITE_CALL_LOG",
        "android.permission.PROCESS_OUTGOING_CALLS",
        "android.permission.WRITE_CONTACTS",
        "android.permission.QUERY_ALL_PACKAGES",
        "android.permission.BIND_ACCESSIBILITY_SERVICE",
    )

    /**
     * Permissions in the merged manifest before this feature (own manifest plus the ones libraries
     * already added), without READ_CONTACTS. Any other entry fails the test.
     */
    private val PRE_FEATURE = setOf(
        "android.permission.CAMERA",
        "android.permission.VIBRATE",
        "android.permission.INTERNET",
        "android.permission.ACCESS_NETWORK_STATE",
        "com.google.android.apps.aicore.service.BIND_SERVICE",
        "com.google.android.providers.gsf.permission.READ_GSERVICES",
        "com.pulsenav.app.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION",
    )

    fun check(manifestXml: String): List<String> {
        val factory = DocumentBuilderFactory.newInstance().apply { isNamespaceAware = true }
        val doc = factory.newDocumentBuilder().parse(ByteArrayInputStream(manifestXml.toByteArray()))
        val violations = mutableListOf<String>()

        val declared = doc.getElementsByTagName("uses-permission").asElements()
            .mapNotNull { it.getAttributeNS(ANDROID_NS, "name").takeIf { n -> n.isNotEmpty() } }

        declared.filter { it in FORBIDDEN }.toSortedSet().forEach {
            violations += "forbidden permission declared: $it"
        }

        val contactsCount = declared.count { it == READ_CONTACTS }
        if (contactsCount != 1) {
            violations += "$READ_CONTACTS must be declared exactly once, found $contactsCount"
        }

        val allowed = PRE_FEATURE + READ_CONTACTS
        declared.filter { it !in allowed && it !in FORBIDDEN }.toSortedSet().forEach {
            violations += "unexpected uses-permission entry: $it"
        }

        for (service in doc.getElementsByTagName("service").asElements()) {
            val name = service.getAttributeNS(ANDROID_NS, "name")
            val permission = service.getAttributeNS(ANDROID_NS, "permission")
            val actions = service.getElementsByTagName("action").asElements()
                .map { it.getAttributeNS(ANDROID_NS, "name") }
            if (permission == "android.permission.BIND_ACCESSIBILITY_SERVICE" ||
                "android.accessibilityservice.AccessibilityService" in actions
            ) {
                violations += "accessibility service declared: $name"
            }
        }
        return violations
    }

    private fun org.w3c.dom.NodeList.asElements(): List<Element> =
        (0 until length).mapNotNull { item(it) as? Element }
}
