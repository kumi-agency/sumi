package agency.kumi.sumi.compose

import android.os.Handler
import android.os.Looper
import java.util.concurrent.Executor

/** Runs work on the main thread, in the order it was posted. */
internal object MainThreadExecutor : Executor {
    private val handler by lazy { Handler(Looper.getMainLooper()) }

    override fun execute(command: Runnable) {
        handler.post(command)
    }
}
