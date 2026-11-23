package com.pulsenav.app.vision

import kotlin.math.roundToInt

/** Integer rectangle in upright frame pixels. */
data class CropRect(val left: Int, val top: Int, val width: Int, val height: Int) {
    val right: Int get() = left + width
    val bottom: Int get() = top + height
}

/** ROI offsets above the fingertip and ROI width, in upright frame pixels. */
data class RoiSpec(val gapNearPx: Int, val gapFarPx: Int, val widthPx: Int)

/** Pure geometry for the Smart Glance Context_Crop and the Spell ROI scale. No Android imports. */
object CropGeometry {
    const val WIDTH_FRACTION = 0.60
    const val HEIGHT_FRACTION = 0.35
    const val REFERENCE_HEIGHT_PX = 720
    const val GAP_NEAR_REF_PX = 15
    const val GAP_FAR_REF_PX = 40
    const val ROI_WIDTH_REF_PX = 160

    /**
     * Rectangle of about 60 percent of the frame width and 35 percent of its height, centered
     * horizontally on the fingertip with its bottom edge [RoiSpec.gapNearPx] above the fingertip row.
     * It is shifted (not shrunk) into the frame. A null or non-finite fingertip gives the full frame.
     */
    fun contextCrop(frameW: Int, frameH: Int, fingerX: Float?, fingerY: Float?): CropRect {
        val fw = frameW.coerceAtLeast(1)
        val fh = frameH.coerceAtLeast(1)
        if (fingerX == null || fingerY == null || !fingerX.isFinite() || !fingerY.isFinite()) {
            return CropRect(0, 0, fw, fh)
        }
        val w = (WIDTH_FRACTION * fw).roundToInt().coerceIn(1, fw)
        val h = (HEIGHT_FRACTION * fh).roundToInt().coerceIn(1, fh)
        val bottom = fingerY.toDouble() - scaleRoi(fh).gapNearPx
        val left = (fingerX.toDouble() - w / 2.0).coerceIn(0.0, (fw - w).toDouble()).roundToInt()
        val top = (bottom - h).coerceIn(0.0, (fh - h).toDouble()).roundToInt()
        return CropRect(left, top, w, h)
    }

    /** 15, 40 and 160 px at a 720 px upright height, linear in [frameH], each rounded and at least 1. */
    fun scaleRoi(frameH: Int): RoiSpec {
        val s = frameH.coerceAtLeast(1) / REFERENCE_HEIGHT_PX.toDouble()
        fun scaled(ref: Int) = (ref * s).roundToInt().coerceAtLeast(1)
        return RoiSpec(scaled(GAP_NEAR_REF_PX), scaled(GAP_FAR_REF_PX), scaled(ROI_WIDTH_REF_PX))
    }
}
