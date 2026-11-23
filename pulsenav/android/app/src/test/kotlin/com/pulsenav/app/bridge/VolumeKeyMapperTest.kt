package com.pulsenav.app.bridge

import io.kotest.core.spec.style.FunSpec

class VolumeKeyMapperTest : FunSpec({
    // android.view.KeyEvent values, repeated here because the mapper has no Android imports.
    val up = 24
    val down = 25
    val back = 4

    fun <T> expect(actual: T, expected: T, what: String) {
        check(actual == expected) { "$what: expected $expected but was $actual" }
    }

    test("key codes map to up and down, anything else to null") {
        expect(VolumeKeyMapper.direction(up), "up", "volume up")
        expect(VolumeKeyMapper.direction(down), "down", "volume down")
        expect(VolumeKeyMapper.direction(back), null, "back")
        expect(VolumeKeyMapper.direction(0), null, "unknown")
    }

    test("constants match the Android key codes") {
        expect(VolumeKeyMapper.KEYCODE_VOLUME_UP, 24, "KEYCODE_VOLUME_UP")
        expect(VolumeKeyMapper.KEYCODE_VOLUME_DOWN, 25, "KEYCODE_VOLUME_DOWN")
    }

    test("otherKey is the opposite volume key") {
        expect(VolumeKeyMapper.otherKey(up), down, "other of up")
        expect(VolumeKeyMapper.otherKey(down), up, "other of down")
        expect(VolumeKeyMapper.otherKey(back), null, "other of back")
    }

    test("event carries direction, repeatCount and otherKeyDown and no morseUnitMs") {
        val e = VolumeKeyMapper.event(up, 0, false)!!
        expect(e, mapOf("type" to "volumeKey", "direction" to "up", "repeatCount" to 0, "otherKeyDown" to false), "up event")
        check(!e.containsKey("morseUnitMs")) { "morseUnitMs must not be sent" }

        val d = VolumeKeyMapper.event(down, 3, true)!!
        expect(d, mapOf("type" to "volumeKey", "direction" to "down", "repeatCount" to 3, "otherKeyDown" to true), "down event")
    }

    test("a negative repeat count is sent as 0") {
        expect(VolumeKeyMapper.event(up, -1, false)!!["repeatCount"], 0, "repeatCount")
    }

    test("no event for a key that is not a volume key") {
        expect(VolumeKeyMapper.event(back, 0, false), null, "back event")
    }

    test("consume only volume keys while active, pass through otherwise") {
        expect(VolumeKeyMapper.shouldConsume(true, up), true, "active up")
        expect(VolumeKeyMapper.shouldConsume(true, down), true, "active down")
        expect(VolumeKeyMapper.shouldConsume(true, back), false, "active back")
        expect(VolumeKeyMapper.shouldConsume(false, up), false, "inactive up")
        expect(VolumeKeyMapper.shouldConsume(false, down), false, "inactive down")
    }
})
