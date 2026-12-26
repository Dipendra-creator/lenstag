package com.lenstag.lenstag

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Matrix
import android.graphics.Paint
import org.tensorflow.lite.Interpreter
import java.io.FileInputStream
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.channels.FileChannel
import kotlin.math.abs
import kotlin.math.exp
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow

/** A person in a picture: their box in pixels and how sure the model is. */
class Person(val left: Float, val top: Float, val right: Float, val bottom: Float, val score: Float) {
    val width get() = right - left
    val height get() = bottom - top

    fun overlap(o: Person): Float {
        val w = min(right, o.right) - max(left, o.left)
        val h = min(bottom, o.bottom) - max(top, o.top)
        if (w <= 0 || h <= 0) return 0f
        val both = w * h
        return both / (width * height + o.width * o.height - both)
    }
}

/**
 * Finds people in a picture, from any side and even half hidden, and works out which pixels are them.
 *
 * Two small models in the app do this on the phone's processor (no Google Play services, no network):
 * EfficientDet-Lite0 draws a box around each person, and a selfie segmenter marks the body inside a box.
 * Both are Google's, under the Apache 2.0 licence. Use from one thread only.
 */
class PeopleFinder(context: Context) {
    private val threads = Runtime.getRuntime().availableProcessors().coerceIn(1, 4)
    private val detector = Interpreter(asset(context, "person_detector.tflite"), Interpreter.Options().setNumThreads(threads))
    private val masker = Interpreter(asset(context, "person_mask.tflite"), Interpreter.Options().setNumThreads(threads))

    private val detIn = ByteBuffer.allocateDirect(SIZE * SIZE * 3)
    private val detPixels = IntArray(SIZE * SIZE)
    private val detBitmap: Bitmap = Bitmap.createBitmap(SIZE, SIZE, Bitmap.Config.ARGB_8888)
    private val classes: Int
    private val scoreOut: Int
    private val scores: ByteBuffer
    private val boxes: ByteBuffer

    private val maskIn = ByteBuffer.allocateDirect(MASK * MASK * 3 * 4).order(ByteOrder.nativeOrder())
    private val maskOut = ByteBuffer.allocateDirect(MASK * MASK * 4).order(ByteOrder.nativeOrder())
    private val maskPixels = IntArray(MASK * MASK)
    private val maskBitmap: Bitmap = Bitmap.createBitmap(MASK, MASK, Bitmap.Config.ARGB_8888)
    private val paint = Paint(Paint.FILTER_BITMAP_FLAG)

    init {
        val first = detector.getOutputTensor(0).shape()
        scoreOut = if (first[2] == 4) 1 else 0
        classes = detector.getOutputTensor(scoreOut).shape()[2]
        scores = ByteBuffer.allocateDirect(ANCHORS.size / 4 * classes * 4).order(ByteOrder.nativeOrder())
        boxes = ByteBuffer.allocateDirect(ANCHORS.size * 4).order(ByteOrder.nativeOrder())
    }

    /** People inside the [x], [y], [w], [h] part of [picture], surest first, in [picture] pixels. */
    fun find(picture: Bitmap, x: Int, y: Int, w: Int, h: Int, minScore: Float = 0.35f): List<Person> {
        squeeze(picture, x, y, w, h, detBitmap)
        detBitmap.getPixels(detPixels, 0, SIZE, 0, 0, SIZE, SIZE)
        detIn.rewind()
        for (p in detPixels) {
            detIn.put((p shr 16).toByte())
            detIn.put((p shr 8).toByte())
            detIn.put(p.toByte())
        }
        detIn.rewind()
        scores.rewind()
        boxes.rewind()
        detector.runForMultipleInputsOutputs(arrayOf<Any>(detIn), mapOf(scoreOut to scores, 1 - scoreOut to boxes))
        val s = scores.apply { rewind() }.asFloatBuffer()
        val b = boxes.apply { rewind() }.asFloatBuffer()
        val sx = w / SIZE.toFloat()
        val sy = h / SIZE.toFloat()
        val found = ArrayList<Person>()
        for (i in 0 until ANCHORS.size / 4) {
            val score = s.get(i * classes) // class 0 is "person"
            if (score < minScore) continue
            val ha = ANCHORS[i * 4 + 2]
            val wa = ANCHORS[i * 4 + 3]
            val cy = b.get(i * 4) * ha + ANCHORS[i * 4]
            val cx = b.get(i * 4 + 1) * wa + ANCHORS[i * 4 + 1]
            val hh = exp(b.get(i * 4 + 2)) * ha / 2
            val ww = exp(b.get(i * 4 + 3)) * wa / 2
            found += Person(
                x + max(0f, cx - ww) * sx,
                y + max(0f, cy - hh) * sy,
                x + min(SIZE.toFloat(), cx + ww) * sx,
                y + min(SIZE.toFloat(), cy + hh) * sy,
                score,
            )
        }
        return dropRepeats(found)
    }

    /** For each pixel of a [MASK] x [MASK] grid over that part of [picture]: how likely it is a body, 0 to 1. */
    fun mask(picture: Bitmap, x: Int, y: Int, w: Int, h: Int): FloatArray {
        squeeze(picture, x, y, w, h, maskBitmap)
        maskBitmap.getPixels(maskPixels, 0, MASK, 0, 0, MASK, MASK)
        maskIn.rewind()
        for (p in maskPixels) {
            maskIn.putFloat((p shr 16 and 255) / 255f)
            maskIn.putFloat((p shr 8 and 255) / 255f)
            maskIn.putFloat((p and 255) / 255f)
        }
        maskIn.rewind()
        maskOut.rewind()
        masker.run(maskIn, maskOut)
        maskOut.rewind()
        return FloatArray(MASK * MASK).also { maskOut.asFloatBuffer().get(it) }
    }

    /** Draws part of [from] over the whole of [to]. */
    fun squeeze(from: Bitmap, x: Int, y: Int, w: Int, h: Int, to: Bitmap) {
        val m = Matrix()
        m.setTranslate(-x.toFloat(), -y.toFloat())
        m.postScale(to.width / w.toFloat(), to.height / h.toFloat())
        Canvas(to).drawBitmap(from, m, paint)
    }

    fun close() {
        detector.close()
        masker.close()
    }

    companion object {
        const val SIZE = 320
        const val MASK = 256

        /** Keeps the surest of boxes that cover the same person. */
        fun dropRepeats(found: List<Person>, most: Int = 8): List<Person> {
            val kept = ArrayList<Person>()
            for (p in found.sortedByDescending { it.score }) {
                if (kept.none { it.overlap(p) >= 0.5f }) kept += p
                if (kept.size >= most) break
            }
            return kept
        }

        /** EfficientDet-Lite0's anchor boxes: centre y, centre x, height, width, for a 320 x 320 picture. */
        val ANCHORS: FloatArray by lazy {
            val out = ArrayList<Float>()
            for (level in 3..7) {
                val stride = 1 shl level
                val n = (SIZE + stride - 1) / stride
                for (row in 0 until n) for (col in 0 until n) for (octave in 0..2) {
                    val side = 3f * stride * 2f.pow(octave / 3f)
                    for ((ax, ay) in listOf(1f to 1f, 1.4f to 0.7f, 0.7f to 1.4f)) {
                        out += (row + 0.5f) * stride
                        out += (col + 0.5f) * stride
                        out += side * ay
                        out += side * ax
                    }
                }
            }
            out.toFloatArray()
        }

        private fun asset(context: Context, name: String): ByteBuffer = context.assets.openFd(name).use { fd ->
            FileInputStream(fd.fileDescriptor).use {
                it.channel.map(FileChannel.MapMode.READ_ONLY, fd.startOffset, fd.declaredLength)
            }
        }
    }
}

/** What Dart gets for one looked-at picture. Places are shares of the picture's width and height, 0 to 1. */
object PeopleReport {
    /** The small picture of each person that Dart reads colours and shape from. */
    const val THUMB_W = 48
    const val THUMB_H = 96

    /**
     * Looks for people in [picture]. With [closeUp] only the middle half is searched, which sees a player far
     * away twice as well. The body shape is worked out for the [masks] people nearest the middle.
     */
    fun of(finder: PeopleFinder, picture: Bitmap, closeUp: Boolean, masks: Int = 1): Map<String, Any> {
        val pw = picture.width
        val ph = picture.height
        val found = if (closeUp) {
            finder.find(picture, pw / 4, ph / 4, pw / 2, ph / 2)
        } else {
            finder.find(picture, 0, 0, pw, ph)
        }
        val near = found.sortedBy { p ->
            val dx = max(0f, max(p.left - pw / 2f, pw / 2f - p.right))
            val dy = max(0f, max(p.top - ph / 2f, ph / 2f - p.bottom))
            dx + dy + 0.001f * abs((p.left + p.right) / 2 - pw / 2f)
        }.take(5)
        val thumb = Bitmap.createBitmap(THUMB_W, THUMB_H, Bitmap.Config.ARGB_8888)
        val pixels = IntArray(THUMB_W * THUMB_H)
        val people = near.mapIndexed { n, p ->
            val x = (p.left - p.width * 0.12f).toInt().coerceIn(0, pw - 2)
            val y = (p.top - p.height * 0.12f).toInt().coerceIn(0, ph - 2)
            val w = ((p.right + p.width * 0.12f).toInt().coerceAtMost(pw) - x).coerceAtLeast(2)
            val h = ((p.bottom + p.height * 0.12f).toInt().coerceAtMost(ph) - y).coerceAtLeast(2)
            finder.squeeze(picture, x, y, w, h, thumb)
            thumb.getPixels(pixels, 0, THUMB_W, 0, 0, THUMB_W, THUMB_H)
            val mask = if (n < masks) finder.mask(picture, x, y, w, h) else null
            val rgba = ByteArray(THUMB_W * THUMB_H * 4)
            for (i in pixels.indices) {
                val c = pixels[i]
                rgba[i * 4] = (c shr 16).toByte()
                rgba[i * 4 + 1] = (c shr 8).toByte()
                rgba[i * 4 + 2] = c.toByte()
                rgba[i * 4 + 3] = if (mask == null) {
                    0
                } else {
                    val mx = (i % THUMB_W * 2 + 1) * PeopleFinder.MASK / (THUMB_W * 2)
                    val my = (i / THUMB_W * 2 + 1) * PeopleFinder.MASK / (THUMB_H * 2)
                    (mask[my * PeopleFinder.MASK + mx] * 255).toInt().coerceIn(0, 255).toByte()
                }
            }
            mapOf(
                "box" to doubleArrayOf(
                    p.left / pw.toDouble(),
                    p.top / ph.toDouble(),
                    p.right / pw.toDouble(),
                    p.bottom / ph.toDouble(),
                ),
                "crop" to doubleArrayOf(
                    x / pw.toDouble(),
                    y / ph.toDouble(),
                    (x + w) / pw.toDouble(),
                    (y + h) / ph.toDouble(),
                ),
                "score" to p.score.toDouble(),
                "thumb" to rgba,
                "masked" to (mask != null),
            )
        }
        thumb.recycle()
        return mapOf("w" to pw, "h" to ph, "closeUp" to closeUp, "people" to people)
    }

    /** Whether someone in the report stands tall in the picture. */
    fun someoneNear(report: Map<String, Any>): Boolean = (report["people"] as List<*>).any {
        val box = (it as Map<*, *>)["box"] as DoubleArray
        box[3] - box[1] > 0.45
    }
}
