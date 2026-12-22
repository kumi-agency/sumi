/*
 * Smoke test of the C interface in crates/sumi-ffi/include/sumi_ffi.h,
 * written against the header alone. scripts/test-c-bindings.sh runs it with
 * AddressSanitizer, LeakSanitizer and UBSan, so that a buffer or parser
 * that is not freed, or freed twice, fails the test.
 */
#include "sumi_ffi.h"

#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static int failures = 0;

#define CHECK(cond)                                                            \
    do {                                                                       \
        if (!(cond)) {                                                         \
            fprintf(stderr, "%s:%d: check failed: %s\n", __FILE__, __LINE__,   \
                    #cond);                                                    \
            failures++;                                                        \
        }                                                                      \
    } while (0)

static const uint8_t *bytes(const char *s) { return (const uint8_t *)s; }

/* The status byte of a response, after checking its version, and frees it. */
static int status_of(SumiBuffer b) {
    CHECK(b.data != NULL);
    CHECK(b.len >= 2);
    CHECK(b.capacity >= b.len);
    int status = -1;
    if (b.data != NULL && b.len >= 2) {
        CHECK(b.data[0] == SUMI_FORMAT_VERSION);
        status = b.data[1];
    }
    sumi_buffer_free(b);
    return status;
}

static uint32_t u32_at(const uint8_t *p) {
    return (uint32_t)p[0] | (uint32_t)p[1] << 8 | (uint32_t)p[2] << 16 | (uint32_t)p[3] << 24;
}

/* Whether a response holds the bytes of `text`. */
static bool contains(SumiBuffer b, const char *text) {
    size_t len = strlen(text);
    for (size_t i = 0; i + len <= b.len; i++) {
        if (memcmp(b.data + i, text, len) == 0) return true;
    }
    return false;
}

static void test_functions(void) {
    CHECK(sumi_format_version() == SUMI_FORMAT_VERSION);

    const char *md = "# Hi\n\n- [ ] task\n\n```c\nint x = 1;\n```\n";
    CHECK(status_of(sumi_parse(bytes(md), strlen(md),
                               SUMI_HIGHLIGHT_CODE | SUMI_SOFT_BREAK_NEWLINE)) == 0);
    CHECK(status_of(sumi_parse(NULL, 0, 0)) == 0);

    /* An empty document: no blocks and no outline. */
    SumiBuffer empty = sumi_parse(bytes(""), 0, 0);
    CHECK(empty.len == 2 + 4 + 4);
    CHECK(u32_at(empty.data + 2) == 0 && u32_at(empty.data + 6) == 0);
    sumi_buffer_free(empty);

    /* Not a task list item: the optional string is absent. */
    SumiBuffer none = sumi_set_task_checked(bytes(md), strlen(md), 0, true);
    CHECK(none.len == 3 && none.data[1] == 0 && none.data[2] == 0);
    sumi_buffer_free(none);

    const char *code = "let s = \"x\";";
    SumiBuffer tokens = sumi_highlight_code(bytes(code), strlen(code), bytes("rust"), 4);
    CHECK(tokens.data[1] == 0);
    CHECK(u32_at(tokens.data + 2) == 2); /* `let` and the string */
    sumi_buffer_free(tokens);

    /* An HTML page, as a string: status, then its length and bytes. */
    SumiBuffer page = sumi_render_html(bytes(md), strlen(md), bytes("Notes"), 5, NULL, 0, false);
    CHECK(page.data[1] == 0);
    CHECK(u32_at(page.data + 2) == page.len - 6);
    char *html = malloc(page.len - 5);
    memcpy(html, page.data + 6, page.len - 6);
    html[page.len - 6] = '\0';
    CHECK(strstr(html, "<title>Notes</title>") != NULL);
    free(html);
    sumi_buffer_free(page);

    SumiBuffer languages = sumi_highlight_languages();
    CHECK(languages.data[1] == 0);
    CHECK(u32_at(languages.data + 2) > 10);
    sumi_buffer_free(languages);

    /* Math: an ok result (tag 0) with a width, and an error (tag 1). */
    const char *md_math = "Area $\\pi r^2$\n";
    CHECK(status_of(sumi_parse(bytes(md_math), strlen(md_math), SUMI_MATH)) == 0);
    const char *formula = "\\frac{a}{b}";
    SumiBuffer layout = sumi_math_layout(bytes(formula), strlen(formula), true);
    CHECK(layout.data[1] == 0 && layout.data[2] == 0);
    float width;
    memcpy(&width, layout.data + 3, sizeof width); /* little-endian hosts */
    CHECK(width > 0.5f && width < 3.0f);
    sumi_buffer_free(layout);
    SumiBuffer invalid = sumi_math_layout(bytes("\\frac{"), 6, false);
    CHECK(invalid.data[1] == 0 && invalid.data[2] == 1);
    sumi_buffer_free(invalid);
    CHECK(status_of(sumi_math_layout(NULL, 0, false)) == 0);

    /* Misuse is reported, not undefined behavior. */
    CHECK(status_of(sumi_parse(NULL, 5, 0)) == 2);
    CHECK(status_of(sumi_parser_document(NULL)) == 2);
    sumi_parser_free(NULL);
    SumiBuffer null_buffer = {NULL, 0, 0};
    sumi_buffer_free(null_buffer);
}

static void test_diagrams(void) {
    SumiDiagramPalette palette = {0x1C1B1FFFu, 0x5F6368FFu, 0xFFFFFFFFu, 0x1A66D2FFu, 0x0000001Fu};
    const char *source = "flowchart LR\n A[Start] --> B{ok?}\n";
    SumiBuffer diagram = sumi_diagram_layout(bytes(source), strlen(source), palette);
    CHECK(diagram.len > 2 && diagram.data[1] == 0 && diagram.data[2] == 0);
    CHECK(contains(diagram, "Flowchart"));
    CHECK(contains(diagram, "Start"));
    sumi_buffer_free(diagram);
    /* An error is a value, not a failed call. */
    SumiBuffer error = sumi_diagram_layout(bytes("nope"), 4, palette);
    CHECK(error.len > 2 && error.data[1] == 0 && error.data[2] == 1);
    sumi_buffer_free(error);
    CHECK(status_of(sumi_diagram_layout(NULL, 0, palette)) == 0);
}

static void test_stream(void) {
    SumiStreamParser *parser = sumi_parser_new(SUMI_OPTIMISTIC_INLINE | SUMI_HIGHLIGHT_CODE);
    CHECK(parser != NULL);
    const char *text = "Some **bold** text\n\n```rust\nfn main() {}\n```\n";
    for (size_t i = 0; i < strlen(text); i += 3) {
        size_t n = strlen(text) - i < 3 ? strlen(text) - i : 3;
        CHECK(status_of(sumi_parser_push(parser, bytes(text) + i, n)) == 0);
    }
    CHECK(status_of(sumi_parser_document(parser)) == 0);
    CHECK(status_of(sumi_parser_finish(parser)) == 0);

    /* After the end: the error AlreadyFinished, code 1. */
    SumiBuffer finished = sumi_parser_push(parser, bytes("x"), 1);
    CHECK(finished.len == 3 && finished.data[1] == 1 && finished.data[2] == 1);
    sumi_buffer_free(finished);
    CHECK(status_of(sumi_parser_finish(parser)) == 1);
    sumi_parser_free(parser);
}

enum { THREADS = 8, PUSHES = 500 };

static void *push_many(void *arg) {
    SumiStreamParser *parser = arg;
    for (int i = 0; i < PUSHES; i++) {
        char chunk[32];
        int n = snprintf(chunk, sizeof chunk, "w%d *x* ", i);
        CHECK(status_of(sumi_parser_push(parser, bytes(chunk), (size_t)n)) == 0);
        if (i % 50 == 0) CHECK(status_of(sumi_parser_document(parser)) == 0);
    }
    return NULL;
}

static void *parse_many(void *arg) {
    (void)arg;
    const char *md = "# T\n\n| a | b |\n|---|---|\n| 1 | 2 |\n";
    for (int i = 0; i < PUSHES; i++) {
        CHECK(status_of(sumi_parse(bytes(md), strlen(md), SUMI_HIGHLIGHT_CODE)) == 0);
    }
    return NULL;
}

static void test_threads(void) {
    /* One parser shared by several threads, and parses on others. */
    SumiStreamParser *shared = sumi_parser_new(0);
    pthread_t threads[THREADS];
    for (int t = 0; t < THREADS; t++) {
        CHECK(pthread_create(&threads[t], NULL, t % 2 ? parse_many : push_many, shared) == 0);
    }
    for (int t = 0; t < THREADS; t++) pthread_join(threads[t], NULL);
    CHECK(status_of(sumi_parser_finish(shared)) == 0);
    sumi_parser_free(shared);
}

int main(void) {
    test_functions();
    test_diagrams();
    test_stream();
    test_threads();
    if (failures) {
        fprintf(stderr, "%d checks failed\n", failures);
        return 1;
    }
    printf("C bindings smoke test passed\n");
    return 0;
}
