package com.pulsenav.app.vision

import io.kotest.core.spec.style.FunSpec

class OrientationMapperTest : FunSpec({
    val r0 = OrientationMapper.ROTATION_0
    val r90 = OrientationMapper.ROTATION_90
    val r180 = OrientationMapper.ROTATION_180
    val r270 = OrientationMapper.ROTATION_270

    fun expect(actual: Int, expected: Int, what: String) {
        check(actual == expected) { "$what: expected $expected but was $actual" }
    }

    test("plain buckets without a valid previous value (CameraX documented mapping)") {
        val cases = mapOf(
            0 to r0, 44 to r0, 315 to r0, 359 to r0,
            45 to r270, 90 to r270, 134 to r270,
            135 to r180, 180 to r180, 224 to r180,
            225 to r90, 270 to r90, 314 to r90,
        )
        for ((deg, want) in cases) {
            expect(OrientationMapper.surfaceRotation(deg, -1), want, "degrees $deg")
        }
    }

    test("unknown and out-of-range angles keep the previous rotation") {
        for (prev in r0..r270) {
            expect(OrientationMapper.surfaceRotation(OrientationMapper.ORIENTATION_UNKNOWN, prev), prev, "unknown")
            expect(OrientationMapper.surfaceRotation(360, prev), prev, "360")
        }
    }

    test("hysteresis keeps the previous rotation near a bucket edge") {
        // Previous ROTATION_0 (center 0): 45 to 49 stays, 50 switches to ROTATION_270.
        expect(OrientationMapper.surfaceRotation(45, r0), r0, "45 from 0")
        expect(OrientationMapper.surfaceRotation(49, r0), r0, "49 from 0")
        expect(OrientationMapper.surfaceRotation(50, r0), r270, "50 from 0")
        // The same margin applies on the other side (315 is an edge for ROTATION_0 to ROTATION_90).
        expect(OrientationMapper.surfaceRotation(311, r0), r0, "311 from 0")
        expect(OrientationMapper.surfaceRotation(310, r0), r90, "310 from 0")
        // Previous ROTATION_270 (center 90): 44 and 41 stay, 40 is 50 degrees away and switches.
        expect(OrientationMapper.surfaceRotation(44, r270), r270, "44 from 270")
        expect(OrientationMapper.surfaceRotation(41, r270), r270, "41 from 270")
        expect(OrientationMapper.surfaceRotation(40, r270), r0, "40 from 270")
    }

    test("a large jump switches immediately") {
        expect(OrientationMapper.surfaceRotation(180, r0), r180, "0 to 180")
        expect(OrientationMapper.surfaceRotation(270, r270), r90, "270 to 90")
    }

    test("quarter turns from transformation rotation") {
        expect(OrientationMapper.quarterTurns(0), 0, "0")
        expect(OrientationMapper.quarterTurns(90), 1, "90")
        expect(OrientationMapper.quarterTurns(180), 2, "180")
        expect(OrientationMapper.quarterTurns(270), 3, "270")
        expect(OrientationMapper.quarterTurns(360), 0, "360")
        expect(OrientationMapper.quarterTurns(-90), 3, "-90")
        expect(OrientationMapper.quarterTurns(45), 0, "45 is not a quarter turn")
        expect(OrientationMapper.normalizedRotation(450), 90, "450")
    }
})
