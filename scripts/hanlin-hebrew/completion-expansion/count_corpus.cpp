
#include <algorithm>
#include <array>
#include <cstdint>
#include <fstream>
#include <iostream>
#include <string>
#include <unordered_map>
#include <vector>
using namespace std;
using U=uint64_t;
struct Word { string s; U n=0; };
unordered_map<string,uint32_t> ids;
vector<Word> words(1);
unordered_map<U,uint32_t> pairs,triples;
U lines=0,train=0,tokens=0,sampled=0,dev=0,test=0,prunes=0;
uint32_t id(const string& s) {
 auto r=ids.try_emplace(s,words.size());
 if(r.second)words.push_back({s,0});
 return r.first->second;
}
U hashline(const vector<string>& ws) {
 U h=14695981039346656037ULL;
 for(auto& s:ws){for(unsigned char c:s){h^=c;h*=1099511628211ULL;} h^=32;h*=1099511628211ULL;}
 return h;
}
vector<string> tokenize(const string& s) {
 vector<string> v;
 string w;
 auto flush=[&](){if(!w.empty()&&w.size()<=96)v.push_back(w);else if(!w.empty())v.push_back(""); w.clear();};
 auto separator=[&](){flush(); if(!v.empty()&&!v.back().empty())v.push_back("");};
 for(size_t i=0;i<s.size();i++){
  unsigned char c=s[i],d=(i+1<s.size()?(unsigned char)s[i+1]:0);
  if(c==0xd7 && d>=0x90 && d<=0xaa){w+=s[i];w+=s[++i];}
  else if(c==0xd6 && d>=0x91 && d<=0xbd){++i;}
  else if(c==0xd6 && (d==0xbf)){++i;}
  else if(c==0xd7 && (d==0x81||d==0x82||d==0x84||d==0x85||d==0x87)){++i;}
  else if(c==0xd7&&(d==0xb3||d==0xb4)){
   if(!w.empty()){w+=s[i];w+=s[i+1];}++i;
  }
  else if((c=='\''||c=='"')&&!w.empty()&&d==0xd7&&i+2<s.size()&&(unsigned char)s[i+2]>=0x90&&(unsigned char)s[i+2]<=0xaa){
   w+=char(0xd7);w+=char(c=='\''?0xb3:0xb4);
  }else if(c==' '||c=='\t'){flush();}
  else {separator(); if((c&0xe0)==0xc0&&i+1<s.size())++i;else if((c&0xf0)==0xe0&&i+2<s.size())i+=2;else if((c&0xf8)==0xf0&&i+3<s.size())i+=3;}
 }
 flush();while(!v.empty()&&v.back().empty())v.pop_back();
 return v;
}
void prune(unordered_map<U,uint32_t>& m,size_t cap){
 if(m.size()<cap)return;
 for(auto it=m.begin();it!=m.end();)if(it->second<=1)it=m.erase(it);else ++it;
 if(m.size()>=cap)for(auto it=m.begin();it!=m.end();)if(it->second<=2)it=m.erase(it);else ++it;
 ++prunes;
}
void exportContexts(const unordered_map<U,uint32_t>& m,int n,const string& output){
 struct Entry{U key;uint32_t id,count;};
 vector<Entry> a;a.reserve(m.size());
 for(auto& kv:m) if(kv.second>=2) a.push_back({kv.first>>21,uint32_t(kv.first&((1<<21)-1)),kv.second});
 sort(a.begin(),a.end(),[](auto& x,auto& y){if(x.key!=y.key)return x.key<y.key;if(x.count!=y.count)return x.count>y.count;return x.id<y.id;});
 ofstream f(output);U saved=0;
 for(size_t i=0;i<a.size();){
  size_t j=i;U support=0;
  while(j<a.size()&&a[j].key==a[i].key){support+=a[j].count;++j;}
  if(support>=4){
   U k=a[i].key;
   if(n==2)f<<words[k].s;
   else f<<words[k>>21].s<<" "<<words[k&((1<<21)-1)].s;
   f<<'\t'<<support<<'\t'<<j-i;
   for(size_t x=i;x<min(j,i+24);++x)f<<'\t'<<words[a[x].id].s<<'\t'<<a[x].count;
   f<<'\n';++saved;
  }i=j;
 }
 cerr<<"contexts"<<n<<" "<<saved<<"\n";
}
int main(int argc,char**argv){
 if(argc!=3)return 2;
 ifstream f(argv[1]);string output=argv[2],line;
 if(!f)return 3;
 ofstream devf(output+".dev.tsv"),testf(output+".test.tsv");
 while(getline(f,line)){
  ++lines;
  auto ws=tokenize(line);
  if(ws.empty())continue;
  auto h=hashline(ws);
  auto part=h%20;
  if(part<2){
   // Fixed, deterministic holdouts; at most 2500 rows per split, no training counts.
   auto& c=part==0?dev:test;
   auto& out=part==0?devf:testf;
   if(c<2500&&h%997==0){
    for(size_t i=2;i<ws.size();++i)if(!ws[i].empty()&&!ws[i-1].empty()&&!ws[i-2].empty()&&ws[i].size()>=6){
     out<<ws[i-2]<<" "<<ws[i-1]<<" \t"<<ws[i]<<'\n';++c;break;
    }
   }
   continue;
  }
  ++train;
  bool context=(h>>10)%4==0;
  if(context)++sampled;
  uint32_t a=0,b=0;
  for(auto&s:ws){
   if(s.empty()){a=b=0;continue;}
   uint32_t c=id(s);++words[c].n;++tokens;
   if(context&&c<(1u<<21)&&b<(1u<<21)&&a<(1u<<21)){
    if(b)++pairs[(U(b)<<21)|c];
    if(a&&b)++triples[(U(a)<<42)|(U(b)<<21)|c];
   }
   a=b;b=c;
  }
  if(lines%100000==0){prune(pairs,3000000);prune(triples,3500000);}
  if(lines%2000000==0)cerr<<"lines "<<lines<<" words "<<words.size()-1<<" tokens "<<tokens<<" pairs "<<pairs.size()<<" triples "<<triples.size()<<"\n";
 }
 ofstream out(output+".words.tsv");
 for(size_t i=1;i<words.size();++i)out<<words[i].s<<'\t'<<words[i].n<<'\n';
 out.close();
 exportContexts(pairs,2,output+".bigrams.tsv");
 exportContexts(triples,3,output+".trigrams.tsv");
 cout<<"{\"lines\":"<<lines<<",\"train_lines\":"<<train<<",\"tokens\":"<<tokens<<",\"distinct\":"<<words.size()-1<<",\"sampled_context_lines\":"<<sampled<<",\"context_prunes\":"<<prunes<<",\"dev\":"<<dev<<",\"test\":"<<test<<"}\n";
}
