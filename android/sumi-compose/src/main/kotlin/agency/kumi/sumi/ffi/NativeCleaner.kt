package agency.kumi.sumi.ffi

import java.lang.ref.PhantomReference
import java.lang.ref.ReferenceQueue
import java.util.Collections
import java.util.IdentityHashMap

/**
 * Runs a cleanup action once its object has become unreachable, or earlier
 * through [Cleanable.clean], whichever comes first. A small stand-in for
 * `java.lang.ref.Cleaner`, which Android only has from API 33.
 */
internal object NativeCleaner {
    fun interface Cleanable {
        fun clean()
    }

    private val queue = ReferenceQueue<Any>()

    // Keeps the references reachable until they are cleaned.
    private val pending: MutableSet<Ref> = Collections.synchronizedSet(Collections.newSetFromMap(IdentityHashMap()))

    private class Ref(referent: Any, private var action: Runnable?) :
        PhantomReference<Any>(referent, queue), Cleanable {
        override fun clean() {
            val run = synchronized(this) { action.also { action = null } } ?: return
            pending.remove(this)
            clear()
            run.run()
        }
    }

    init {
        Thread({
            while (true) {
                try {
                    (queue.remove() as Ref).clean()
                } catch (_: InterruptedException) {
                    // Keep cleaning; this is a daemon thread.
                } catch (_: Throwable) {
                    // An action failed; the others must still run.
                }
            }
        }, "sumi-cleaner").apply {
            isDaemon = true
            start()
        }
    }

    /** Registers [action] to run when [obj] becomes unreachable. */
    fun register(obj: Any, action: Runnable): Cleanable = Ref(obj, action).also { pending.add(it) }
}
