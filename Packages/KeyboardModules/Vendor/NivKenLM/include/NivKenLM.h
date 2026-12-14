#ifndef NIV_KENLM_H
#define NIV_KENLM_H
#ifdef __cplusplus
extern "C" {
#endif
typedef struct NivKenLM NivKenLM;
NivKenLM *niv_kenlm_open(const char *path);
void niv_kenlm_close(NivKenLM *model);
int niv_kenlm_order(const NivKenLM *model);
/* Returns natural-log contextual boost relative to unigram, or 0 for OOV/no usable context. */
double niv_kenlm_boost(const NivKenLM *model, const char *context, const char *word);
/* Returns conditional mass (zero for an OOV word), or NaN for unusable context/input. */
double niv_kenlm_probability(const NivKenLM *model, const char *context, const char *word);
#ifdef __cplusplus
}
#endif
#endif
