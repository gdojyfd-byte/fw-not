package dev.fwnotes.inkprobe

import android.graphics.*
import android.os.Bundle
import android.util.Log
import android.view.*
import androidx.annotation.RequiresApi
import androidx.graphics.lowlatency.LowLatencyCanvasView
import androidx.input.motionprediction.MotionEventPredictor
import io.flutter.embedding.android.FlutterActivity
import io.flutter.plugin.common.MethodChannel

// Isolated emulator experiment, never registered in the note application.
@RequiresApi(29)
class MainActivity : FlutterActivity() {
    private lateinit var ink: LowLatencyCanvasView
    private lateinit var predictor: MotionEventPredictor
    private var start = 0f
    private var predictions = 0
    @Volatile private var line: FloatArray? = null
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        ink = LowLatencyCanvasView(this)
        ink.setRenderCallback(object : LowLatencyCanvasView.Callback {
            override fun onRedrawRequested(canvas: Canvas, width: Int, height: Int) {
                canvas.drawColor(Color.TRANSPARENT, PorterDuff.Mode.CLEAR)
            }
            override fun onDrawFrontBufferedLayer(canvas: Canvas, width: Int, height: Int) {
                val p = line ?: return
                canvas.drawColor(Color.TRANSPARENT, PorterDuff.Mode.CLEAR)
                val brush = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.RED; strokeWidth = 14f }
                canvas.drawLine(p[0], p[1], p[2], p[1], brush)
                brush.color = Color.MAGENTA
                canvas.drawLine(p[2], p[1], p[3], p[1], brush)
            }
        })
        addContentView(ink, ViewGroup.LayoutParams(-1, -1))
        predictor = MotionEventPredictor.newInstance(ink)
        MethodChannel(flutterEngine!!.dartExecutor.binaryMessenger, "probe").setMethodCallHandler { call, result ->
            ink.postOnAnimation {
                ink.clear()
                Log.i("InkProbe", "Flutter samples=${call.arguments}, predictions=$predictions")
            }
            result.success(null)
        }
    }

    override fun dispatchTouchEvent(event: MotionEvent): Boolean {
        if (::ink.isInitialized) {
            predictor.record(event)
            val location = IntArray(2)
            ink.getLocationOnScreen(location)
            val x = event.rawX - location[0]
            val y = event.rawY - location[1]
            when (event.actionMasked) {
                MotionEvent.ACTION_DOWN -> start = x
                MotionEvent.ACTION_MOVE, MotionEvent.ACTION_UP -> {
                    val future = if (event.actionMasked == MotionEvent.ACTION_MOVE) predictor.predict() else null
                    if (future != null) predictions++
                    line = floatArrayOf(start, y, x, x + ((future?.x ?: event.x) - event.x))
                    future?.recycle()
                    ink.renderFrontBufferedLayer()
                }
                MotionEvent.ACTION_CANCEL -> ink.clear()
            }
        }
        return super.dispatchTouchEvent(event)
    }
}
