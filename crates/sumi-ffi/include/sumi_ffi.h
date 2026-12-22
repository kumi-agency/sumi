/*
 * C interface of libsumi_ffi, for the hand-written Swift bindings in
 * apple/Sources/SumiFFI. The functions are defined in
 * crates/sumi-ffi/src/capi.rs; keep the two in step.
 *
 * Strings go in as UTF-8 bytes and a byte length; the bytes are only read
 * during the call. A pointer may be NULL when its length is 0.
 *
 * Values come back as a SumiBuffer in the flat binary format described in
 * crates/sumi-ffi/src/flat.rs:
 *
 *   version:u8 status:u8 body
 *   status 0: the value follows
 *   status 1: an error code:u8 follows (1 = AlreadyFinished)
 *   status 2: a panic message follows (byte length:u32, then UTF-8)
 *
 * The caller owns every returned buffer and must pass it, unchanged, to
 * sumi_buffer_free exactly once. No function unwinds or aborts on a Rust
 * panic; panics come back as status 2.
 *
 * All functions may be called from any thread. A SumiStreamParser locks
 * internally, so calls on one parser may come from several threads, but it
 * must not be freed while a call on it is running.
 */
#ifndef SUMI_FFI_H
#define SUMI_FFI_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/* The flat format version that these declarations go with. */
#define SUMI_FORMAT_VERSION 3

/* Option bits for sumi_parse and sumi_parser_new. Unknown bits are ignored. */
/* Soft line breaks become newlines rather than spaces. */
#define SUMI_SOFT_BREAK_NEWLINE 1u
/* While streaming, unclosed inline markers render as if closed. */
#define SUMI_OPTIMISTIC_INLINE 2u
/* Syntax tokens for code blocks. */
#define SUMI_HIGHLIGHT_CODE 4u
/* LaTeX math: $...$, $$...$$ and math code blocks. */
#define SUMI_MATH 8u
/* Mermaid diagrams: mermaid code blocks become diagram blocks. */
#define SUMI_DIAGRAMS 16u

/* A response in the flat format, owned by the caller. */
typedef struct SumiBuffer {
    /* The bytes; never NULL for a buffer that the library returned. */
    uint8_t *data;
    /* The number of bytes. */
    size_t len;
    /* Needed to free the buffer; do not change it. */
    size_t capacity;
} SumiBuffer;

/* An incremental parser for streaming Markdown. */
typedef struct SumiStreamParser SumiStreamParser;

/* The flat format version of the library's responses. */
uint8_t sumi_format_version(void);

/* Frees a buffer that the library returned. A NULL data pointer is ignored. */
void sumi_buffer_free(SumiBuffer buffer);

/* Parses a Markdown document. Returns a Document. */
SumiBuffer sumi_parse(const uint8_t *markdown, size_t markdown_len, uint32_t flags);

/* Sets the checkbox of the GFM task list item block_id. Returns an optional
 * string: the edited text, or none if block_id is not a task list item. */
SumiBuffer sumi_set_task_checked(const uint8_t *markdown, size_t markdown_len,
                                 uint64_t block_id, bool checked);

/* Splits code into syntax tokens. language is a code block's info string,
 * such as "rust". Returns a list of CodeTokens. */
SumiBuffer sumi_highlight_code(const uint8_t *code, size_t code_len,
                               const uint8_t *language, size_t language_len);

/* Lays out a LaTeX formula (KaTeX syntax), in display style if display is
 * true. Returns a math result: a MathLayout, or the error message when the
 * formula is invalid. */
SumiBuffer sumi_math_layout(const uint8_t *latex, size_t latex_len, bool display);

/* The colors of a diagram, as 0xRRGGBBAA. */
typedef struct SumiDiagramPalette {
    /* The color of text. Light text gives the diagram a dark look. */
    uint32_t text;
    /* The color of less important text. */
    uint32_t secondary_text;
    /* The color behind the diagram. */
    uint32_t background;
    /* The color of borders and highlights, such as that of links. */
    uint32_t accent;
    /* The color of thin lines, such as rules. */
    uint32_t line;
} SumiDiagramPalette;

/* Lays out a Mermaid diagram. Returns a diagram result: a DiagramLayout, or
 * the error message when the source has a mistake or is of a kind that is
 * not supported. */
SumiBuffer sumi_diagram_layout(const uint8_t *source, size_t source_len,
                               SumiDiagramPalette palette);

/* markdown as one self-contained HTML page titled title, with highlighted
 * code; css replaces the built-in style sheet when it is not empty, and
 * print keeps its light look alone, for paper and PDF. Returns a string. */
SumiBuffer sumi_render_html(const uint8_t *markdown, size_t markdown_len,
                            const uint8_t *title, size_t title_len,
                            const uint8_t *css, size_t css_len, bool print);

/* The language names and aliases that sumi_highlight_code knows. Returns a
 * list of strings. */
SumiBuffer sumi_highlight_languages(void);

/* Creates a stream parser. Returns NULL if that failed. */
SumiStreamParser *sumi_parser_new(uint32_t flags);

/* Frees a stream parser. NULL is ignored. */
void sumi_parser_free(SumiStreamParser *parser);

/* Appends a chunk of Markdown. Returns a StreamPatch, or the error
 * AlreadyFinished. */
SumiBuffer sumi_parser_push(const SumiStreamParser *parser, const uint8_t *chunk,
                            size_t chunk_len);

/* Ends the stream, freezing every block. Returns the final StreamPatch, or
 * the error AlreadyFinished. */
SumiBuffer sumi_parser_finish(const SumiStreamParser *parser);

/* A snapshot of the parser's current document. Returns a Document. */
SumiBuffer sumi_parser_document(const SumiStreamParser *parser);

#ifdef __cplusplus
}
#endif

#endif /* SUMI_FFI_H */
