package com.pulsenav.app.vision

import io.kotest.core.spec.style.FunSpec
import io.kotest.property.Arb
import io.kotest.property.arbitrary.element
import io.kotest.property.arbitrary.filter
import io.kotest.property.arbitrary.float
import io.kotest.property.arbitrary.int
import io.kotest.property.arbitrary.map
import io.kotest.property.arbitrary.orNull
import io.kotest.property.checkAll
import kotlin.math.abs
import kotlin.math.roundToInt

/**
 * Feature: pulsenav-tactile-reader, Property 31: Context crop stays inside the frame and ROI scaling is linear.
 * **Validates: Requirements 6.45, 6.46, 6.47, 6.48, 7.23**
 */
class CropGeometryTest : FunSpec({
    val dim = Arb.int(1..4000)
    // Mix of in-frame, corner and far-outside fingertip coordinates.
    val coord = Arb.float(-6000f, 10000f).filter { it.isFinite() }
    val edge = Arb.element(-1f, 0f, 1f, 3999f, 4000f, 100000f)

    fun inside(r: CropRect, w: Int, h: Int) =
        r.left >= 0 && r.top >= 0 && r.width >= 1 && r.height >= 1 && r.right <= w && r.bottom <= h

    test("crop is inside the frame with the expected size for any fingertip") {
        checkAll(300, dim, dim, coord, coord) { w, h, fx, fy ->
            val r = CropGeometry.contextCrop(w, h, fx, fy)
            check(inside(r, w, h)) { "outside frame: $r in ${w}x$h at ($fx,$fy)" }
            check(r.width == (0.60 * w).roundToInt().coerceIn(1, w)) { "width $r for $w" }
            check(r.height == (0.35 * h).roundToInt().coerceIn(1, h)) { "height $r for $h" }
        }
    }

    test("crop is inside the frame for corner and far-outside fingertips") {
        checkAll(200, dim, dim, edge, edge) { w, h, fx, fy ->
            check(inside(CropGeometry.contextCrop(w, h, fx, fy), w, h)) { "outside frame ${w}x$h at ($fx,$fy)" }
        }
    }

    test("fingertip inside the frame sits within the crop horizontally when it fits") {
        checkAll(200, Arb.int(100..4000), Arb.int(100..4000)) { w, h ->
            val fx = w / 2f
            val r = CropGeometry.contextCrop(w, h, fx, h * 0.9f)
            check(fx >= r.left && fx <= r.right) { "finger x $fx outside $r" }
            check(r.bottom <= h * 0.9f + 1) { "crop bottom ${r.bottom} below fingertip row" }
        }
    }

    test("null fingertip gives the full frame") {
        checkAll(200, dim, dim, coord.orNull(), coord.orNull()) { w, h, fx, fy ->
            if (fx == null || fy == null) {
                check(CropGeometry.contextCrop(w, h, fx, fy) == CropRect(0, 0, w, h)) { "not full frame ${w}x$h" }
            }
        }
        check(CropGeometry.contextCrop(640, 480, null, null) == CropRect(0, 0, 640, 480))
    }

    test("scaleRoi is 15, 40 and 160 at 720") {
        check(CropGeometry.scaleRoi(720) == RoiSpec(15, 40, 160))
    }

    test("scaleRoi is linear in the frame height and at least 1") {
        checkAll(300, dim) { h ->
            val s = h / 720.0
            val spec = CropGeometry.scaleRoi(h)
            check(spec.gapNearPx == (15 * s).roundToInt().coerceAtLeast(1)) { "near at $h: $spec" }
            check(spec.gapFarPx == (40 * s).roundToInt().coerceAtLeast(1)) { "far at $h: $spec" }
            check(spec.widthPx == (160 * s).roundToInt().coerceAtLeast(1)) { "width at $h: $spec" }
            check(spec.gapNearPx >= 1 && spec.gapFarPx >= 1 && spec.widthPx >= 1)
            check(abs(spec.widthPx - 160 * s) <= 0.5 || spec.widthPx == 1) { "width off at $h: $spec" }
        }
        check(CropGeometry.scaleRoi(1440) == RoiSpec(30, 80, 320))
        check(CropGeometry.scaleRoi(1280) == RoiSpec(27, 71, 284))
    }
})
