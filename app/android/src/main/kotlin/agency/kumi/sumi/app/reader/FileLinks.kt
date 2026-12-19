package agency.kumi.sumi.app.reader

/** What became of a link to another file. */
enum class FileLinkResult {
    /** The file is being opened. */
    OPENED,

    /** The link leads to the file being read. */
    SAME_FILE,

    /** The folder has no such Markdown file, or the link leads outside it. */
    NOT_FOUND,

    /** The link leads to a file that is not Markdown. */
    NOT_MARKDOWN,

    /** The document is not in an opened folder, so other files cannot be read. */
    UNSUPPORTED,
}
