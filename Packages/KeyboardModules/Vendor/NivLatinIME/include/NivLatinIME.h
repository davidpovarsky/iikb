#ifndef NIV_LATINIME_H
#define NIV_LATINIME_H
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif
typedef struct NivLatinIME NivLatinIME;
enum { NIV_LATINIME_MAX_WORD = 48, NIV_LATINIME_MAX_RESULTS = 18, NIV_LATINIME_MAX_KEYS = 64 };
typedef struct { int32_t code, x, y, width, height; } NivLatinIMEKey;
typedef struct {
    int32_t codepoints[NIV_LATINIME_MAX_WORD];
    int32_t length, score;
    uint32_t type;
} NivLatinIMEResult;
/* Directory produced by original LatinIME v403 writer, opened read-only. */
NivLatinIME *niv_latinime_open(const char *path);
void niv_latinime_close(NivLatinIME *handle);
int32_t niv_latinime_probability(NivLatinIME *handle, const int32_t *word, int32_t length);
/* All input coordinates are in the same coordinate system as the keys, or -1 for exact input.
 * Returns 0 on no candidates, negative on invalid arguments/error. No network, no mutation.
 * Native result flags and scores are preserved; they are not calibrated against Niv scores. */
int32_t niv_latinime_suggest(NivLatinIME *handle,
    const NivLatinIMEKey *keys, int32_t key_count, int32_t width, int32_t height,
    int32_t common_key_width, int32_t common_key_height,
    const int32_t *word, const int32_t *xs, const int32_t *ys, int32_t length,
    const int32_t *previous, int32_t previous_length,
    NivLatinIMEResult *out, int32_t capacity);
#ifdef __cplusplus
}
#endif
#endif
