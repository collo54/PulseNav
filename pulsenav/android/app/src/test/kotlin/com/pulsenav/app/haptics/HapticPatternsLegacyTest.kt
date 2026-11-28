package com.pulsenav.app.haptics

import io.kotest.core.spec.style.FunSpec
import io.kotest.property.Arb
import io.kotest.property.arbitrary.int
import io.kotest.property.arbitrary.list
import io.kotest.property.checkAll

/** Fallback for vibrators without amplitude control (legacy createWaveform(timings, repeat)). */
class HapticPatternsLegacyTest : FunSpec({
    fun legacy(t: List<Long>, a: List<Int>): List<Long>? =
        HapticPatterns.toLegacyPattern(t.toLongArray(), a.toIntArray())?.toList()

    test("a waveform starting with a pulse gets a leading 0 ms off entry") {
        // pageNumberReady: pulse 200 ms, gap 100 ms, pulse 80 ms.
        val out = legacy(listOf(200L, 100L, 80L), listOf(200, 0, 200))
        check(out == listOf(0L, 200L, 100L, 80L)) { "$out" }
    }

    test("a single pulse vibrates instead of staying silent") {
        val out = legacy(listOf(30L), listOf(120))
        check(out == listOf(0L, 30L)) { "$out" }
    }

    test("a Morse waveform that already starts with 0 ms off is unchanged") {
        val t = listOf(0L, 250L, 250L, 750L)
        val out = legacy(t, listOf(0, 200, 0, 255))
        check(out == t) { "$out" }
    }

    test("neighbouring entries in the same state merge and 0 ms entries are dropped") {
        val out = legacy(listOf(50L, 0L, 50L, 40L, 60L), listOf(100, 0, 200, 0, 0))
        check(out == listOf(0L, 100L, 100L)) { "$out" }
    }

    test("nothing to vibrate or mismatched sizes give null") {
        check(legacy(listOf(100L, 200L), listOf(0, 0)) == null)
        check(legacy(emptyList(), emptyList()) == null)
        check(legacy(listOf(100L), listOf(100, 0)) == null)
    }

    test("on and off totals are kept and entries alternate starting with off") {
        checkAll(300, Arb.list(Arb.int(0..400), 1..12), Arb.list(Arb.int(0..255), 12..12)) { ts, amps ->
            val t = ts.map { it.toLong() }
            val a = amps.take(t.size)
            val out = legacy(t, a)
            val onTotal = t.indices.filter { a[it] > 0 }.sumOf { t[it] }
            val offTotal = t.indices.filter { a[it] == 0 }.sumOf { t[it] }
            if (onTotal == 0L) {
                check(out == null) { "$t $a -> $out" }
            } else {
                check(out != null) { "$t $a" }
                val o = out
                check(o.filterIndexed { i, _ -> i % 2 == 1 }.sum() == onTotal) { "$t $a -> $o" }
                check(o.filterIndexed { i, _ -> i % 2 == 0 }.sum() == offTotal) { "$t $a -> $o" }
                check(o.drop(1).all { it > 0 }) { "$t $a -> $o" }
            }
        }
    }
})