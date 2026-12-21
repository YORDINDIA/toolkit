package dev.yord.toolkit

import android.Manifest
import android.app.*
import android.content.Intent
import android.content.pm.ServiceInfo
import android.hardware.display.DisplayManager
import android.hardware.display.VirtualDisplay
import android.media.MediaRecorder
import android.media.projection.MediaProjection
import android.media.projection.MediaProjectionManager
import android.os.*
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import kotlinx.coroutines.delay
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp

@Composable
internal fun ScreenRecorder() {
    val context = LocalContext.current
    var permission by remember { mutableStateOf<Intent?>(null) }
    val service = remember { Intent(context, CaptureService::class.java) }
    var timed by remember { mutableStateOf(false) }
    var seconds by remember { mutableFloatStateOf(15f) }
    var elapsed by remember { mutableLongStateOf(0L) }
    LaunchedEffect(CaptureService.recording) {
        while (CaptureService.recording) {
            elapsed = (SystemClock.elapsedRealtime() - CaptureService.startedAt) / 1000
            delay(500)
        }
    }
    var playback by remember { mutableStateOf(false) }
    var mic by remember { mutableStateOf(false) }
    val save = rememberLauncherForActivityResult(CreateDocument("video/mp4")) { file ->
        val token = permission
        permission = null
        if (file != null && token != null) {
            context.startForegroundService(Intent(context, CaptureService::class.java).setData(file)
                .putExtra("playback", playback)
                .putExtra("seconds", if (timed) seconds.toInt() else 0).putExtra("permission", token).putExtra("mic", mic))
        }
    }
    val consent = rememberLauncherForActivityResult(StartActivityForResult()) { result ->
        if (result.resultCode == Activity.RESULT_OK && result.data != null) {
            permission = result.data
            save.launch("Recording.mp4")
        }
    }
    fun requestCapture() {
        consent.launch(context.getSystemService(MediaProjectionManager::class.java).createScreenCaptureIntent())
    }
    val audio = rememberLauncherForActivityResult(RequestPermission()) {
        if (it) requestCapture() else { mic = false; playback = false }
    }
    Column(Modifier.verticalScroll(rememberScrollState()).padding(20.dp), verticalArrangement = Arrangement.spacedBy(16.dp)) {
        Text("Select what to share, then choose where to save the MP4. Keep the device in its starting orientation. Protected content may appear black.")
        if (Build.VERSION.SDK_INT >= 29) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text("Record device audio", Modifier.weight(1f))
                Switch(playback, { playback = it; if (it) mic = false }, enabled = !CaptureService.recording)
            }
            if (playback) Text("Only media and games that allow audio capture will be audible.", style = MaterialTheme.typography.bodySmall)
        }
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text("Record microphone", Modifier.weight(1f))
            Switch(mic, { mic = it; if (it) playback = false }, enabled = !CaptureService.recording)
        }
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text("Stop automatically", Modifier.weight(1f))
            Switch(timed, { timed = it }, enabled = !CaptureService.recording)
        }
        if (timed) {
            Text("Duration in seconds   " + seconds.toInt())
            Slider(seconds, { seconds = it }, valueRange = 1f..120f, steps = 118, enabled = !CaptureService.recording)
        }
        if (CaptureService.recording) Text("%02d:%02d".format(elapsed / 60, elapsed % 60), style = MaterialTheme.typography.displaySmall)
        Button({
            if (CaptureService.recording) context.stopService(service)
            else if (mic || playback) audio.launch(Manifest.permission.RECORD_AUDIO)
            else requestCapture()
        }, Modifier.fillMaxWidth(), enabled = !CaptureService.finalizing) {
            Text(if (CaptureService.recording) "Stop and save" else "Start capture")
        }
        Text(CaptureService.status)
    }
}

@Suppress("DEPRECATION")
class CaptureService : Service() {
    companion object {
        var finalizing by mutableStateOf(false)
            private set
        var startedAt = 0L
            private set
        var recording by mutableStateOf(false)
            private set
        var status by mutableStateOf("")
            private set
    }
    private val timer = Handler(Looper.getMainLooper())
    private var projection: MediaProjection? = null
    private var playback: PlaybackCapture? = null
    private var recorder: MediaRecorder? = null
    private var display: VirtualDisplay? = null
    private var output: ParcelFileDescriptor? = null

    override fun onBind(intent: Intent?) = null

    override fun onStartCommand(intent: Intent, flags: Int, startId: Int): Int {
        if (intent.action == "stop") {
            stopSelf()
            return START_NOT_STICKY
        }
        if (recording) return START_NOT_STICKY
        try {
            val mic = intent.getBooleanExtra("mic", false)
            getSystemService(NotificationManager::class.java).createNotificationChannel(
                NotificationChannel("capture", "Screen capture", NotificationManager.IMPORTANCE_LOW))
            val stop = PendingIntent.getService(this, 0, Intent(this, CaptureService::class.java).setAction("stop"), PendingIntent.FLAG_IMMUTABLE)
            val notification = Notification.Builder(this, "capture").setSmallIcon(android.R.drawable.presence_video_online)
                .setContentTitle("ToolKit is recording your screen").setOngoing(true)
                .addAction(Notification.Action.Builder(null, "Stop and save", stop).build()).build()
            if (Build.VERSION.SDK_INT >= 29) {
                val audio = if (mic && Build.VERSION.SDK_INT >= 30) ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE else 0
                startForeground(1, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION or audio)
            } else startForeground(1, notification)
            val data = checkNotNull(intent.getParcelableExtra<Intent>("permission"))
            val capture = checkNotNull(getSystemService(MediaProjectionManager::class.java).getMediaProjection(Activity.RESULT_OK, data))
            projection = capture
            capture.registerCallback(object : MediaProjection.Callback() {
                override fun onStop() { stopSelf() }
            }, Handler(mainLooper))
            val metrics = resources.displayMetrics
            val scale = minOf(1.0, 1920.0 / maxOf(metrics.widthPixels, metrics.heightPixels))
            val width = (metrics.widthPixels * scale).toInt() / 2 * 2
            val height = (metrics.heightPixels * scale).toInt() / 2 * 2
            output = checkNotNull(contentResolver.openFileDescriptor(checkNotNull(intent.data), "rw"))
            if (Build.VERSION.SDK_INT >= 29 && intent.getBooleanExtra("playback", false)) {
                val stream = PlaybackCapture { timer.post { stopSelf() } }
                playback = stream
                val surface = stream.prepare(this, capture, output!!.fileDescriptor, width, height)
                display = checkNotNull(capture.createVirtualDisplay("ToolKit", width, height, metrics.densityDpi,
                    DisplayManager.VIRTUAL_DISPLAY_FLAG_AUTO_MIRROR, surface, null, null))
                stream.start()
            } else {
                val video = if (Build.VERSION.SDK_INT >= 31) MediaRecorder(this) else MediaRecorder()
                recorder = video
                if (mic) video.setAudioSource(MediaRecorder.AudioSource.MIC)
                video.setVideoSource(MediaRecorder.VideoSource.SURFACE)
                video.setOutputFormat(MediaRecorder.OutputFormat.MPEG_4)
                video.setVideoEncoder(MediaRecorder.VideoEncoder.H264)
                if (mic) video.setAudioEncoder(MediaRecorder.AudioEncoder.AAC)
                video.setVideoSize(width, height)
                video.setVideoFrameRate(30)
                video.setVideoEncodingBitRate(6000000)
                video.setOutputFile(output!!.fileDescriptor)
                video.setOnErrorListener { _, _, _ -> status = "Recording interrupted."; stopSelf() }
                video.prepare()
                display = checkNotNull(capture.createVirtualDisplay("ToolKit", width, height, metrics.densityDpi,
                    DisplayManager.VIRTUAL_DISPLAY_FLAG_AUTO_MIRROR, video.surface, null, null))
                video.start()
            }
            startedAt = SystemClock.elapsedRealtime()
            val seconds = intent.getIntExtra("seconds", 0)
            if (seconds > 0) timer.postDelayed({ stopSelf() }, seconds * 1000L)
            recording = true
            status = "Recording. Return here to stop and save."
        } catch (_: Exception) {
            status = "Could not start recording. Check permissions and the selected destination."
            stopSelf()
        }
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        timer.removeCallbacksAndMessages(null)
        val wasRecording = recording
        recording = false
        val stream = playback
        if (Build.VERSION.SDK_INT >= 29 && stream != null) {
            finalizing = true
            if (wasRecording) status = "Saving recording…"
            stream.stop()
            display?.release()
            projection?.stop()
            kotlin.concurrent.thread(name = "Finish recording") {
                val saved = runCatching { stream.finish() }.getOrDefault(false)
                runCatching { output?.close() }
                timer.post {
                    finalizing = false
                    if (wasRecording) status = if (saved) "Recording saved." else "Could not finalize the recording."
                }
            }
        } else {
            if (wasRecording) status = if (runCatching { recorder?.stop() }.isSuccess) "Recording saved." else "Could not finalize the recording."
            display?.release()
            recorder?.release()
            runCatching { output?.close() }
            projection?.stop()
        }
        super.onDestroy()
    }
}
