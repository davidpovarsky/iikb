#include "NivKenLM.h"
#include "lm/model.hh"
#include "util/mmap.hh"
#include <algorithm>
#include <cmath>
#include <cstring>
#include <sstream>
#include <string>
#include <vector>

struct NivKenLM {
    lm::ngram::QuantArrayTrieModel model;
    explicit NivKenLM(const char *path, const lm::ngram::Config &config) : model(path, config) {}
};
NivKenLM *niv_kenlm_open(const char *path) {
    if (!path) return nullptr;
    try {
        lm::ngram::Config config;
        config.load_method = util::LAZY;
        config.show_progress = false;
        config.messages = nullptr;
        return new NivKenLM(path, config);
    } catch (...) { return nullptr; }
}
void niv_kenlm_close(NivKenLM *model) { delete model; }
int niv_kenlm_order(const NivKenLM *model) { return model ? model->model.Order() : 0; }
double niv_kenlm_boost(const NivKenLM *handle, const char *context, const char *word) {
    if (!handle || !context || !word || std::strlen(context)>512 || std::strlen(word)>192) return 0;
    try {
        const auto &model = handle->model;
        const auto &vocab = model.GetVocabulary();
        lm::WordIndex target = vocab.Index(word);
        if (!target) return 0;
        lm::ngram::State state(model.NullContextState()), out;
        double unigram = model.Score(state,target,out);
        std::istringstream stream(context);
        std::vector<std::string> tokens;
        for (std::string token; stream>>token;) tokens.push_back(token);
        if(tokens.empty() || tokens.size()>4) return 0;
        for (auto &token: tokens) {
            auto id=vocab.Index(token);
            if (!id) { state=model.NullContextState(); continue; }
            if (token=="<s>") {state=model.BeginSentenceState();continue;}
            model.Score(state,id,out);state=out;
        }
        auto score=model.FullScore(state,target,out);
        if(score.ngram_length<2) return 0;
        // Lift over the same model's unigram, not a replacement for Niv's own word prior.
        double lift=(score.prob-unigram)*std::log(10.0);
        return std::isfinite(lift)?std::max(0.,std::min(6.,lift)):0.;
    } catch (...) { return 0; }
}
