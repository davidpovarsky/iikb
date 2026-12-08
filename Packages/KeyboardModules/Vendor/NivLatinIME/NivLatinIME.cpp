#include "NivLatinIME.h"
#include <algorithm>
#include <cmath>
#include <memory>
#include <mutex>
#include <vector>
#include "dictionary/structure/dictionary_structure_with_buffer_policy_factory.h"
#include "dictionary/property/ngram_context.h"
#include "suggest/core/dictionary/dictionary.h"
#include "suggest/core/layout/proximity_info.h"
#include "suggest/core/session/dic_traverse_session.h"
#include "suggest/core/result/suggestion_results.h"
#include "suggest/core/suggest_options.h"

using namespace latinime;
static_assert(NIV_LATINIME_MAX_WORD == MAX_WORD_LENGTH && NIV_LATINIME_MAX_RESULTS == MAX_RESULTS);
struct NivLatinIME {
    std::unique_ptr<Dictionary> dictionary;
    explicit NivLatinIME(DictionaryStructureWithBufferPolicy::StructurePolicyPtr p)
        : dictionary(new Dictionary(nullptr, std::move(p))) {}
};
// Upstream TimeKeeper and scoring have process-wide state. One caller at a time.
static std::mutex engineMutex;
static bool codepointsValid(const int32_t *p, int32_t n) {
    if (n < 0 || n >= MAX_WORD_LENGTH || (n && !p)) return false;
    for (int i=0;i<n;i++)
        if (p[i] <= 0 || p[i] > 0x10ffff || (p[i]>=0xd800 && p[i]<=0xdfff)) return false;
    return true;
}
extern "C" NivLatinIME *niv_latinime_open(const char *path) {
    if (!path || !*path) return nullptr;
    std::lock_guard<std::mutex> lock(engineMutex);
    try {
        auto policy=DictionaryStructureWithBufferPolicyFactory::newPolicyForExistingDictFile(path,0,0,false);
        if (!policy || policy->isCorrupted()) return nullptr;
        return new NivLatinIME(std::move(policy));
    } catch (...) { return nullptr; }
}
extern "C" void niv_latinime_close(NivLatinIME *h) {
    std::lock_guard<std::mutex> lock(engineMutex);
    delete h;
}
extern "C" int32_t niv_latinime_probability(NivLatinIME *h,const int32_t *word,int32_t length) {
    if (!h || length<1 || !codepointsValid(word,length)) return -1;
    std::lock_guard<std::mutex> lock(engineMutex);
    try { return h->dictionary->getProbability(CodePointArrayView(word,length)); }
    catch (...) { return -1; }
}
extern "C" int32_t niv_latinime_suggest(NivLatinIME *h,
    const NivLatinIMEKey *keys,int32_t key_count,int32_t width,int32_t height,
    int32_t common_width,int32_t common_height,
    const int32_t *word,const int32_t *xs,const int32_t *ys,int32_t length,
    const int32_t *previous,int32_t previous_length,NivLatinIMEResult *out,int32_t capacity) {
    if (!h || !out || capacity<1 || capacity>MAX_RESULTS || !codepointsValid(word,length)
        || !codepointsValid(previous,previous_length)) return -1;
    if (length && (!keys || key_count<1 || key_count>MAX_KEY_COUNT_IN_A_KEYBOARD
        || width<1 || height<1 || width>8192 || height>8192
        || common_width<1 || common_width>width || common_height<1 || common_height>height)) return -1;
    std::lock_guard<std::mutex> lock(engineMutex);
    try {
        NgramContext context(previous,previous_length,false);
        SuggestionResults results(capacity);
        if (!length) {
            if (!previous_length) return 0;
            h->dictionary->getPredictions(&context,&results);
        } else {
            constexpr int gw=10,gh=5;
            int xkey[64]={},ykey[64]={},wkey[64]={},hkey[64]={},ckey[64]={};
            int proximity[gw*gh*MAX_PROXIMITY_CHARS_SIZE];
            std::fill_n(proximity,gw*gh*MAX_PROXIMITY_CHARS_SIZE,NOT_A_CODE_POINT);
            for (int i=0;i<key_count;i++) {
                const auto &k=keys[i];
                if (!codepointsValid(&k.code,1) || k.x<0 || k.y<0 || k.width<1 || k.height<1
                    || k.x>width || k.y>height || k.width>width-k.x || k.height>height-k.y) return -1;
                xkey[i]=k.x; ykey[i]=k.y; wkey[i]=k.width; hkey[i]=k.height; ckey[i]=k.code;
            }
            // Geometry adapter only: select nearby keys for each grid cell, then let original
            // ProximityInfo/TypingSuggest determine corrections and scores.
            const int cw=(width+gw-1)/gw,ch=(height+gh-1)/gh;
            for (int r=0;r<gh;r++) for(int c=0;c<gw;c++) {
                const double x=(c+0.5)*cw,y=(r+0.5)*ch;
                std::vector<std::pair<double,int>> candidates;
                for (int i=0;i<key_count;i++) {
                    const double dx=x-(xkey[i]+wkey[i]*0.5),dy=y-(ykey[i]+hkey[i]*0.5);
                    candidates.emplace_back(dx*dx+dy*dy,i);
                }
                std::sort(candidates.begin(),candidates.end());
                int n=std::min<int>(MAX_PROXIMITY_CHARS_SIZE,candidates.size());
                for(int i=0;i<n;i++) proximity[(r*gw+c)*MAX_PROXIMITY_CHARS_SIZE+i]=ckey[candidates[i].second];
            }
            ProximityInfo info(width,height,gw,gh,common_width,common_height,proximity,key_count,xkey,ykey,wkey,hkey,ckey);
            DicTraverseSession session(nullptr,nullptr,false);
            int x[MAX_WORD_LENGTH]={},y[MAX_WORD_LENGTH]={},times[MAX_WORD_LENGTH]={},pointers[MAX_WORD_LENGTH]={},codes[MAX_WORD_LENGTH]={};
            for(int i=0;i<length;i++) {
                codes[i]=word[i];
                x[i]=xs&&xs[i]>=0&&xs[i]<width?xs[i]:NOT_A_COORDINATE;
                y[i]=ys&&ys[i]>=0&&ys[i]<height?ys[i]:NOT_A_COORDINATE;
                if(x[i]<0||y[i]<0) x[i]=y[i]=NOT_A_COORDINATE;
                times[i]=i*100;
            }
            const int options[]={0,1,0,0,1000};
            SuggestOptions suggestOptions(options,5);
            h->dictionary->getSuggestions(&info,&session,x,y,times,pointers,codes,length,
                &context,&suggestOptions,NOT_A_WEIGHT_OF_LANG_MODEL_VS_SPATIAL_MODEL,&results);
        }
        const auto list=results.getNativeResults();
        for(size_t i=0;i<list.size();i++) {
            out[i]={};
            out[i].length=list[i].getCodePointCount();
            out[i].score=list[i].getScore();
            out[i].type=static_cast<uint32_t>(list[i].getType());
            std::copy_n(list[i].getCodePoint(),out[i].length,out[i].codepoints);
        }
        return static_cast<int32_t>(list.size());
    } catch (...) { return -2; }
}
