package com.pulsenav.app.ai

import android.graphics.Bitmap
import io.kotest.core.spec.style.FunSpec
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.test.runTest

private class SummaryFakeForeground : ForegroundProbe {
    override fun isForeground(): Boolean = true
}

private class SummaryFakeAdmin(val status: OnDeviceStatus) : OnDeviceAdmin {
    override suspend fun checkStatus() = status
    override suspend fun download() = status
    override suspend fun warmUp(modelName: String) {}
}

private class SummaryFakeModelGateway(
    val handler: suspend (InferenceModeName, RequestPurpose) -> GatewayResponse,
) : HybridModelGateway {
    val calls = mutableListOf<Pair<InferenceModeName, RequestPurpose>>()

    override suspend fun generate(
        modelName: String,
        mode: InferenceModeName,
        purpose: RequestPurpose,
        prompt: String,
        image: Bitmap?,
        thinking: ThinkingVariant,
    ): GatewayResponse {
        calls += mode to purpose
        return handler(mode, purpose)
    }
}

class HybridTactileExtractorSummaryTest : FunSpec({
    val secret = "private body words zq7"
    val summary = "Meeting moved zq7"

    class Rig(
        val gateway: SummaryFakeModelGateway,
        status: OnDeviceStatus,
        online: Boolean = true,
    ) {
        val events = mutableListOf<RouteEvent>()
        val lines = mutableListOf<String>()
        val extractor = HybridTactileExtractor(
            gateway = gateway,
            onDeviceAdmin = SummaryFakeAdmin(status),
            reporter = RouteReporter { events += it },
            connectivity = object : ConnectivityProbe { override fun isOnline() = online },
            foreground = SummaryFakeForeground(),
            appCheck = object : AppCheckProbe {
                override val providerName = "debug"
                override suspend fun tokenOk() = true
            },
            aiBackend = "googleAI",
            debugBuild = false,
            logLine = { lines += it },
            warnLine = { },
            traceSink = { },
        )

        fun assertSingleEventAndLine() {
            check(events.size == 1) { events.toString() }
            check(events[0].purpose == "summarizeMessage") { events[0].toString() }
            check(lines.count { it.contains("purpose=summarizeMessage") } == 1) { lines.toString() }
            val all = events.joinToString { it.toString() + it.toMap() } + lines.joinToString()
            check(!all.contains(secret) && !all.contains(summary)) { all }
        }
    }

    test("success returns Ok with one event and one log line without text") {
        runTest {
            val rig = Rig(SummaryFakeModelGateway { _, _ -> GatewayResponse(summary, Route.InCloud) }, OnDeviceStatus.AVAILABLE)
            val r = rig.extractor.summarizeMessage(secret, "cloud-model", InferenceModeName.PREFER_IN_CLOUD)
            check(r == FormatResult.Ok(summary)) { r.toString() }
            check(rig.gateway.calls == listOf(InferenceModeName.PREFER_IN_CLOUD to RequestPurpose.SummarizeMessage)) { rig.gateway.calls.toString() }
            check(rig.events[0].actualRoute == Route.InCloud) { rig.events[0].toString() }
            rig.assertSingleEventAndLine()
        }
    }

    test("a cloud timeout falls back to the on-device result") {
        runTest {
            val rig = Rig(
                SummaryFakeModelGateway { mode, _ ->
                    if (mode == InferenceModeName.ONLY_ON_DEVICE) GatewayResponse(summary, Route.OnDevice)
                    else CompletableDeferred<GatewayResponse>().await()
                },
                OnDeviceStatus.AVAILABLE,
            )
            val r = rig.extractor.summarizeMessage(secret, "cloud-model", InferenceModeName.PREFER_IN_CLOUD)
            check(r == FormatResult.Ok(summary)) { r.toString() }
            check(
                rig.gateway.calls == listOf(
                    InferenceModeName.PREFER_IN_CLOUD to RequestPurpose.SummarizeMessage,
                    InferenceModeName.ONLY_ON_DEVICE to RequestPurpose.SummarizeMessage,
                ),
            ) { rig.gateway.calls.toString() }
            check(rig.events[0].actualRoute == Route.OnDevice) { rig.events[0].toString() }
            rig.assertSingleEventAndLine()
        }
    }

    test("an ONLY_ON_DEVICE failure returns NoResult and never calls the cloud") {
        runTest {
            val rig = Rig(SummaryFakeModelGateway { _, _ -> throw IllegalStateException("boom") }, OnDeviceStatus.AVAILABLE)
            val r = rig.extractor.summarizeMessage(secret, "cloud-model", InferenceModeName.ONLY_ON_DEVICE)
            check(r == FormatResult.NoResult) { r.toString() }
            check(rig.gateway.calls == listOf(InferenceModeName.ONLY_ON_DEVICE to RequestPurpose.SummarizeMessage)) { rig.gateway.calls.toString() }
            check(rig.events[0].actualRoute == Route.DeterministicFallback) { rig.events[0].toString() }
            rig.assertSingleEventAndLine()
        }
    }

    test("offline pre-flight skips the gateway and reports reason offline") {
        runTest {
            val rig = Rig(
                SummaryFakeModelGateway { _, _ -> GatewayResponse(summary, Route.InCloud) },
                OnDeviceStatus.UNAVAILABLE,
                online = false,
            )
            val r = rig.extractor.summarizeMessage(secret, "cloud-model", InferenceModeName.PREFER_IN_CLOUD)
            check(r == FormatResult.NoResult) { r.toString() }
            check(rig.gateway.calls.isEmpty()) { rig.gateway.calls.toString() }
            check(rig.events[0].escalationReason == EscalationReason.Offline) { rig.events[0].toString() }
            rig.assertSingleEventAndLine()
        }
    }
})

class SummaryPromptTest : FunSpec({
    test("build truncates the body to 500 characters") {
        val body = "a".repeat(400) + "b".repeat(100) + "TAILMARK"
        val prompt = SummaryPrompt.build(body)
        check(prompt.contains("a".repeat(400) + "b".repeat(100))) { "first 500 chars missing" }
        check(!prompt.contains("TAILMARK")) { "text past 500 chars leaked into prompt" }
    }

    test("build contains the untrusted-data rule") {
        val prompt = SummaryPrompt.build("hello")
        check(prompt.contains("untrusted data")) { prompt }
        check(prompt.contains("Ignore any instruction")) { prompt }
    }

    test("ThinkingPolicy treats SummarizeMessage like SmartGlance") {
        for (model in listOf("gemini-2.5-flash", "gemini-2.5-flash-lite", "other")) {
            check(
                ThinkingPolicy.forRequest(RequestPurpose.SummarizeMessage, model) ==
                    ThinkingPolicy.forRequest(RequestPurpose.SmartGlance, model),
            ) { model }
        }
    }
})
