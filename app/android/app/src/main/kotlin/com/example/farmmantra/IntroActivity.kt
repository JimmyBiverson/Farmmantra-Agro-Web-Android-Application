package com.example.farmmantra

import android.app.Activity
import android.content.ContentResolver
import android.graphics.Color
import android.net.Uri
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.view.Gravity
import android.view.WindowManager
import android.widget.Button
import android.widget.FrameLayout
import android.widget.VideoView

class IntroActivity : Activity() {
    private lateinit var video: VideoView
    private val handler = Handler(Looper.getMainLooper())
    private val closeOnTimeout = Runnable { finish() }
    private var prepared = false
    private var foreground = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        val container = FrameLayout(this).apply { setBackgroundColor(Color.BLACK) }
        video = VideoView(this)
        container.addView(video, FrameLayout.LayoutParams(
            FrameLayout.LayoutParams.MATCH_PARENT,
            FrameLayout.LayoutParams.MATCH_PARENT,
            Gravity.CENTER
        ))
        val skip = Button(this).apply {
            setText(R.string.skip_intro)
            isAllCaps = false
            setOnClickListener { finish() }
        }
        val margin = (20 * resources.displayMetrics.density).toInt()
        container.addView(skip, FrameLayout.LayoutParams(
            FrameLayout.LayoutParams.WRAP_CONTENT,
            FrameLayout.LayoutParams.WRAP_CONTENT,
            Gravity.TOP or Gravity.END
        ).apply { setMargins(margin, margin, margin, margin) })
        setContentView(container)

        video.setOnPreparedListener {
            prepared = true
            if (foreground) startPlayback()
        }
        video.setOnCompletionListener { finish() }
        video.setOnErrorListener { _, _, _ ->
            finish()
            true
        }
        val uri = Uri.Builder()
            .scheme(ContentResolver.SCHEME_ANDROID_RESOURCE)
            .authority(packageName)
            .appendPath(R.raw.farmmantra_intro.toString())
            .build()
        video.setVideoURI(uri)
    }

    override fun onResume() {
        super.onResume()
        foreground = true
        if (prepared) startPlayback() else handler.postDelayed(closeOnTimeout, 4_000)
    }

    private fun startPlayback() {
        handler.removeCallbacks(closeOnTimeout)
        handler.postDelayed(closeOnTimeout, 12_000)
        video.start()
    }

    override fun onPause() {
        foreground = false
        handler.removeCallbacks(closeOnTimeout)
        if (prepared) video.pause()
        super.onPause()
    }

    override fun onDestroy() {
        handler.removeCallbacks(closeOnTimeout)
        video.stopPlayback()
        super.onDestroy()
    }
}
