package agency.kumi.sumi.ffi

/**
 * The JNI functions of libsumi_ffi, exported by crates/sumi-ffi/src/jni.rs.
 *
 * Strings go in as UTF-8 byte arrays and values come back as byte arrays in
 * the flat format read by [FlatDecoder]. The object is internal, but its
 * members are public so that their JVM names match the exported symbols.
 */
internal object SumiNative {
    init {
        System.loadLibrary("sumi_ffi")
        val version = formatVersion()
        if (version != FlatDecoder.FORMAT_VERSION) {
            throw InternalException(
                "libsumi_ffi uses format $version but the Kotlin bindings expect " +
                    "${FlatDecoder.FORMAT_VERSION}; rebuild the native library",
            )
        }
    }

    /** Option bits, see `options` in jni.rs. */
    private const val SOFT_BREAK_NEWLINE = 1
    private const val OPTIMISTIC_INLINE = 2
    private const val HIGHLIGHT_CODE = 4
    private const val MATH = 8
    private const val DIAGRAMS = 16

    fun flags(options: ParseOptions?): Int {
        if (options == null) return 0
        var flags = 0
        if (options.softBreak == SoftBreak.NEWLINE) flags = flags or SOFT_BREAK_NEWLINE
        if (options.optimisticInline) flags = flags or OPTIMISTIC_INLINE
        if (options.highlightCode) flags = flags or HIGHLIGHT_CODE
        if (options.math) flags = flags or MATH
        if (options.diagrams) flags = flags or DIAGRAMS
        return flags
    }

    @JvmStatic external fun formatVersion(): Int

    @JvmStatic external fun parse(markdown: ByteArray, flags: Int): ByteArray?

    @JvmStatic external fun setTaskChecked(markdown: ByteArray, blockId: Long, checked: Boolean): ByteArray?

    @JvmStatic external fun highlightCode(code: ByteArray, language: ByteArray): ByteArray?

    @JvmStatic external fun renderHtml(markdown: ByteArray, title: ByteArray, css: ByteArray, print: Boolean): ByteArray?

    @JvmStatic external fun highlightLanguages(): ByteArray?

    @JvmStatic external fun mathLayout(latex: ByteArray, display: Boolean): ByteArray?

    @JvmStatic external fun diagramLayout(
        source: ByteArray,
        text: Int,
        secondaryText: Int,
        background: Int,
        accent: Int,
        line: Int,
    ): ByteArray?

    /** Returns a parser handle, or 0 if creating it failed. */
    @JvmStatic external fun parserNew(flags: Int): Long

    @JvmStatic external fun parserFree(handle: Long)

    @JvmStatic external fun parserPush(handle: Long, chunk: ByteArray): ByteArray?

    @JvmStatic external fun parserFinish(handle: Long): ByteArray?

    @JvmStatic external fun parserDocument(handle: Long): ByteArray?
}
