#include <algorithm>
#include <fstream>
#include <iostream>
#include <memory>
#include <sstream>
#include <stdexcept>
#include <string>
#include <vector>
#include "dictionary/structure/dictionary_structure_with_buffer_policy_factory.h"
#include "dictionary/property/unigram_property.h"
#include "suggest/core/dictionary/dictionary.h"
using namespace latinime;
using Factory = DictionaryStructureWithBufferPolicyFactory;
static std::vector<int> ascii(const std::string &s){return std::vector<int>(s.begin(),s.end());}
struct Entry {std::vector<int> word;int frequency;};
int main(int argc,char **argv) {
    if(argc!=4) {std::cerr<<"usage: build_dictionary <tsv> <new-output-directory> <new-checkpoint-prefix>\n";return 2;}
    std::ifstream input(argv[1]);std::string line;std::vector<Entry> entries;
    if(!input) return 2;
    while(std::getline(input,line)){
        auto tab=line.find('\t');if(tab==std::string::npos)return 2;
        Entry entry;entry.frequency=std::stoi(line.substr(0,tab));
        std::istringstream codes(line.substr(tab+1));std::string v;
        while(std::getline(codes,v,','))entry.word.push_back(std::stoi(v));
        if(entry.word.empty()||entry.word.size()>=MAX_WORD_LENGTH||entry.frequency<0||entry.frequency>255)return 2;
        entries.push_back(std::move(entry));
    }
    if(entries.size()!=94799)return 2;
    DictionaryHeaderStructurePolicy::AttributeMap attrs;
    attrs[ascii("dictionary")]=ascii("main:iw");
    attrs[ascii("locale")]=ascii("iw");
    attrs[ascii("version")]=ascii("44");
    attrs[ascii("date")]=ascii("1393228136");
    attrs[ascii("MAX_UNIGRAM_ENTRY_COUNT")]=ascii("100000");
    attrs[ascii("USES_FORGETTING_CURVE")]=ascii("0");
    auto p=Factory::newPolicyForOnMemoryDict(403,ascii("iw"),&attrs);
    if(!p)return 3;
    auto dict=std::make_unique<Dictionary>(nullptr,std::move(p));
    int n=0,checkpoints=0;
    for(const auto &e:entries){
        if(dict->needsToRunGC(true)){
            std::string path=std::string(argv[3])+"-"+std::to_string(++checkpoints);
            if(!dict->flushWithGC(path.c_str())) {std::cerr<<"GC failed at "<<n<<"\n";return 4;}
            dict.reset();
            auto reopened=Factory::newPolicyForExistingDictFile(path.c_str(),0,0,true);
            if(!reopened)return 4;
            dict=std::make_unique<Dictionary>(nullptr,std::move(reopened));
            std::cout<<"GC checkpoint "<<checkpoints<<" after "<<n<<std::endl;
        }
        UnigramProperty prop(false,false,false,false,e.frequency,HistoricalInfo());
        if(!dict->addUnigramEntry(CodePointArrayView(e.word),&prop)) {std::cerr<<"add failed at "<<n<<"\n";return 5;}
        ++n;
        if(n%10000==0)std::cout<<"added "<<n<<std::endl;
    }
    if(!dict->flushWithGC(argv[2]))return 6;
    dict.reset();
    auto readonly=Factory::newPolicyForExistingDictFile(argv[2],0,0,false);
    if(!readonly)return 7;
    dict=std::make_unique<Dictionary>(nullptr,std::move(readonly));
    int exact=0,recognized=0;
    for(const auto &e:entries){
        const int prob=dict->getProbability(CodePointArrayView(e.word));
        const auto wp=dict->getWordProperty(CodePointArrayView(e.word));
        if(prob>=0)recognized++;
        if(wp.getUnigramProperty().getProbability()==e.frequency)exact++;
    }
    std::cout<<"DICTIONARY roundtrip "<<recognized<<"/"<<n<<" original probability "<<exact<<"/"<<n<<std::endl;
    return (recognized==n&&exact==n)?0:8;
}
