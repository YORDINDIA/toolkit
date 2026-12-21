package dev.yord.toolkit

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.media.*
import android.media.projection.MediaProjection
import android.view.Surface
import androidx.annotation.RequiresApi
import java.io.FileDescriptor
import java.nio.ByteBuffer
import kotlin.concurrent.thread

/** Record only playback that other apps explicitly allow Android to capture.
 * Both encoders and the MP4 muxer run on one worker. No temporary media files.
 */
@RequiresApi(29)
internal class PlaybackCapture(private val failed: () -> Unit) {
    private lateinit var video: MediaCodec
    private lateinit var audio: MediaCodec
    private lateinit var source: AudioRecord
    private lateinit var muxer: MediaMuxer
    private lateinit var surface: Surface
    private var worker: Thread? = null
    @Volatile private var stopping = false
    @Volatile private var saved = false

    fun prepare(context: Context, projection: MediaProjection, fd: FileDescriptor, width: Int, height: Int): Surface {
        check(context.checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED)
        val config = AudioPlaybackCaptureConfiguration.Builder(projection)
            .addMatchingUsage(AudioAttributes.USAGE_MEDIA)
            .addMatchingUsage(AudioAttributes.USAGE_GAME)
            .addMatchingUsage(AudioAttributes.USAGE_UNKNOWN).build()
        val format = AudioFormat.Builder().setEncoding(AudioFormat.ENCODING_PCM_16BIT)
            .setSampleRate(48000).setChannelMask(AudioFormat.CHANNEL_IN_STEREO).build()
        source = AudioRecord.Builder().setAudioFormat(format).setAudioPlaybackCaptureConfig(config)
            .setBufferSizeInBytes(65536).build()
        check(source.state == AudioRecord.STATE_INITIALIZED)
        muxer = MediaMuxer(fd, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
        video = MediaCodec.createEncoderByType("video/avc")
        video.configure(MediaFormat.createVideoFormat("video/avc", width, height).apply {
            setInteger(MediaFormat.KEY_COLOR_FORMAT, MediaCodecInfo.CodecCapabilities.COLOR_FormatSurface)
            setInteger(MediaFormat.KEY_BIT_RATE, 6000000)
            setInteger(MediaFormat.KEY_FRAME_RATE, 30)
            setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, 1)
        }, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
        surface = video.createInputSurface()
        audio = MediaCodec.createEncoderByType("audio/mp4a-latm")
        audio.configure(MediaFormat.createAudioFormat("audio/mp4a-latm", 48000, 2).apply {
            setInteger(MediaFormat.KEY_AAC_PROFILE, MediaCodecInfo.CodecProfileLevel.AACObjectLC)
            setInteger(MediaFormat.KEY_BIT_RATE, 128000)
        }, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
        video.start()
        audio.start()
        return surface
    }

    fun start() {
        source.startRecording()
        check(source.recordingState == AudioRecord.RECORDSTATE_RECORDING)
        worker = thread(name = "ToolKit playback") {
            try {
                encode()
                muxer.stop()
                saved = true
            } catch (_: Exception) {
                if (!stopping) failed()
            } finally { release() }
        }
    }

    private fun encode() {
        val info = MediaCodec.BufferInfo()
        val tracks = mutableMapOf<MediaCodec, Int>()
        val done = mutableSetOf<MediaCodec>()
        var samples = 0L
        var videoStart = -1L
        var audioEnd = false
        var deadline = 0L
        while (done.size < 2) {
            if (stopping && deadline == 0L) {
                deadline = System.nanoTime() + 2000000000L
                video.signalEndOfInputStream()
            }
            if (deadline != 0L) check(System.nanoTime() < deadline)
            if (!audioEnd) {
                val index = audio.dequeueInputBuffer(5000)
                if (index >= 0) {
                    val buffer = checkNotNull(audio.getInputBuffer(index))
                    buffer.clear()
                    audioEnd = stopping
                    val count = if (audioEnd) 0 else source.read(buffer, minOf(4096, buffer.capacity()), AudioRecord.READ_NON_BLOCKING)
                    check(count >= 0)
                    if (count == 0 && !audioEnd) Thread.sleep(5)
                    audio.queueInputBuffer(index, 0, count, samples * 1000000L / 48000,
                        if (audioEnd) MediaCodec.BUFFER_FLAG_END_OF_STREAM else 0)
                    samples += count / 4
                }
            }
            for (codec in listOf(video, audio)) {
                if (codec in done || (tracks.size < 2 && codec in tracks)) continue
                while (true) {
                    val index = codec.dequeueOutputBuffer(info, if (audioEnd) 5000 else 0)
                    if (index == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                        tracks[codec] = muxer.addTrack(codec.outputFormat)
                        if (tracks.size == 2) muxer.start()
                        break
                    }
                    if (index < 0) break
                    if (info.size > 0 && info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG == 0) {
                        if (codec === video) {
                            if (videoStart < 0) videoStart = info.presentationTimeUs
                            info.presentationTimeUs -= videoStart
                        }
                        info.presentationTimeUs = maxOf(0, info.presentationTimeUs)
                        val data: ByteBuffer = checkNotNull(codec.getOutputBuffer(index))
                        muxer.writeSampleData(tracks.getValue(codec), data, info)
                    }
                    codec.releaseOutputBuffer(index, false)
                    if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) {
                        done.add(codec)
                        break
                    }
                }
            }
        }
        check(videoStart >= 0 && samples > 0)
    }

    fun stop() { stopping = true }

    fun finish(): Boolean {
        if (worker == null) release() else worker?.join()
        return saved
    }

    private fun release() {
        if (::source.isInitialized) source.release()
        if (::surface.isInitialized) surface.release()
        if (::video.isInitialized) video.release()
        if (::audio.isInitialized) audio.release()
        if (::muxer.isInitialized) muxer.release()
    }
}
