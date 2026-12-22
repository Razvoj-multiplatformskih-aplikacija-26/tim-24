package rs.hedrion.gpu

import android.opengl.EGL14 as EGL
import android.opengl.EGLConfig
import android.opengl.GLES20 as GL
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec

class HedrionGpuPlugin : FlutterPlugin {
    private var channel: MethodChannel? = null

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        val messenger = binding.binaryMessenger
        channel = MethodChannel(messenger, "rs.hedrion/gpu", StandardMethodCodec.INSTANCE,
            messenger.makeBackgroundTaskQueue()).apply {
            setMethodCallHandler { call, result ->
                if (call.method != "textureLimits") {
                    result.notImplemented()
                } else {
                    try {
                        result.success(textureLimits())
                    } catch (_: SecurityException) {
                        result.error("denied", null, null)
                    } catch (_: RuntimeException) {
                        result.error("unavailable", null, null)
                    }
                }
            }
        }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel?.setMethodCallHandler(null)
        channel = null
    }

    // Use a private pbuffer on the platform task queue, never Flutter's context.
    private fun textureLimits(): Map<String, Any> {
        val display = EGL.eglGetDisplay(EGL.EGL_DEFAULT_DISPLAY)
        check(display != EGL.EGL_NO_DISPLAY)
        check(EGL.eglInitialize(display, null, 0, null, 0))
        var surface = EGL.EGL_NO_SURFACE
        var context = EGL.EGL_NO_CONTEXT
        try {
            val configs = arrayOfNulls<EGLConfig>(1)
            val attributes = intArrayOf(EGL.EGL_SURFACE_TYPE, EGL.EGL_PBUFFER_BIT,
                EGL.EGL_RENDERABLE_TYPE, EGL.EGL_OPENGL_ES2_BIT, EGL.EGL_NONE)
            val count = IntArray(1)
            check(EGL.eglChooseConfig(display, attributes, 0, configs, 0, 1, count, 0))
            check(count[0] > 0)
            val config = checkNotNull(configs[0])
            context = EGL.eglCreateContext(display, config, EGL.EGL_NO_CONTEXT,
                intArrayOf(EGL.EGL_CONTEXT_CLIENT_VERSION, 2, EGL.EGL_NONE), 0)
            check(context != EGL.EGL_NO_CONTEXT)
            surface = EGL.eglCreatePbufferSurface(display, config,
                intArrayOf(EGL.EGL_WIDTH, 1, EGL.EGL_HEIGHT, 1, EGL.EGL_NONE), 0)
            check(surface != EGL.EGL_NO_SURFACE)
            check(EGL.eglMakeCurrent(display, surface, surface, context))
            val limit = IntArray(1)
            GL.glGetIntegerv(GL.GL_MAX_TEXTURE_SIZE, limit, 0)
            check(GL.glGetError() == GL.GL_NO_ERROR && limit[0] > 0)
            return mapOf("renderer" to checkNotNull(GL.glGetString(GL.GL_RENDERER)),
                "maxTextureSize" to limit[0])
        } finally {
            EGL.eglMakeCurrent(display, EGL.EGL_NO_SURFACE, EGL.EGL_NO_SURFACE, EGL.EGL_NO_CONTEXT)
            if (surface != EGL.EGL_NO_SURFACE) EGL.eglDestroySurface(display, surface)
            if (context != EGL.EGL_NO_CONTEXT) EGL.eglDestroyContext(display, context)
            EGL.eglTerminate(display)
            EGL.eglReleaseThread()
        }
    }
}
