package com.pulsenav.app.ai

import io.kotest.core.spec.style.FunSpec

class ModelCacheTest : FunSpec({
    fun key(name: String, mode: InferenceModeName, purpose: RequestPurpose) = ModelCacheKey(name, mode, purpose)

    test("same name and mode with different purposes build separate models") {
        val cache = ModelCache<String>()
        var built = 0
        val smart = cache.getOrBuild(key("m", InferenceModeName.PREFER_IN_CLOUD, RequestPurpose.SmartGlance)) { "s${++built}" }
        val deep = cache.getOrBuild(key("m", InferenceModeName.PREFER_IN_CLOUD, RequestPurpose.DeepVerify)) { "d${++built}" }
        check(smart != deep && built == 2) { "smart=$smart deep=$deep built=$built" }
    }

    test("the thinking variant is part of the key, so the retry model never replaces the configured one") {
        val cache = ModelCache<String>()
        var built = 0
        val mode = InferenceModeName.PREFER_IN_CLOUD
        val configured = cache.getOrBuild(ModelCacheKey("m", mode, RequestPurpose.SmartGlance, ThinkingVariant.Configured)) { "c${++built}" }
        val none = cache.getOrBuild(ModelCacheKey("m", mode, RequestPurpose.SmartGlance, ThinkingVariant.None)) { "n${++built}" }
        val again = cache.getOrBuild(ModelCacheKey("m", mode, RequestPurpose.SmartGlance, ThinkingVariant.Configured)) { "c${++built}" }
        check(configured != none && again == configured && built == 2 && cache.size == 2) { "c=$configured n=$none again=$again built=$built" }
    }

    test("the same key builds once") {
        val cache = ModelCache<String>()
        var built = 0
        repeat(3) { cache.getOrBuild(key("m", InferenceModeName.ONLY_IN_CLOUD, RequestPurpose.SmartGlance)) { "x${++built}" } }
        check(built == 1)
    }

    test("a new name for a purpose drops only that purpose's old entries") {
        val cache = ModelCache<String>()
        cache.getOrBuild(key("old", InferenceModeName.PREFER_ON_DEVICE, RequestPurpose.SmartGlance)) { "a" }
        cache.getOrBuild(key("old", InferenceModeName.PREFER_IN_CLOUD, RequestPurpose.DeepVerify)) { "b" }
        cache.getOrBuild(key("new", InferenceModeName.PREFER_ON_DEVICE, RequestPurpose.SmartGlance)) { "c" }
        check(cache.size == 2) { "size ${cache.size}" }
    }
})
