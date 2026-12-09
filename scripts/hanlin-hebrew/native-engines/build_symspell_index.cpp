// Compact disk-backed candidate routing for the pinned upstream SymSpellSwift engine.
// Every ranked form is indexed; actual edit distance and result ordering are calculated by SymSpell.
#include <algorithm>
#include <cstdint>
#include <fstream>
#include <iostream>
#include <string>
#include <vector>
using namespace std;
struct Item { uint32_t hash,id; };
uint32_t hashkey(const string &s,uint8_t length){
 uint32_t h=2166136261u;
 for(unsigned char c:s) h=(h^c)*16777619u;
 return (h^length)*16777619u;
}
void put32(ostream& o,uint32_t v){for(int i=0;i<4;i++)o.put(char(v>>(i*8)));}
int main(int argc,char **argv){
 if(argc!=3)return 2;
 ifstream in(argv[1]); if(!in)return 3;
 vector<uint32_t> offsets{0};vector<Item> items;
 string words,line;
 while(getline(in,line)){
  auto tab=line.find('\t');if(tab==string::npos)return 4;
  auto w=line.substr(0,tab);auto freq=stoul(line.substr(tab+1));
  if(w.size()%2||w.size()>96||w.empty())return 5;
  uint32_t id=offsets.size()-1;uint8_t length=w.size()/2;
  for(int i=0;i<4;i++)words+=char(freq>>(i*8));
  words+=w;offsets.push_back(words.size());
  auto prefix=w.substr(0,14);
  vector<uint32_t> keys{hashkey(prefix,length)};
  for(size_t i=0;i<prefix.size();i+=2)
   keys.push_back(hashkey(prefix.substr(0,i)+prefix.substr(i+2),length));
  sort(keys.begin(),keys.end());keys.erase(unique(keys.begin(),keys.end()),keys.end());
  for(auto key:keys)items.push_back({key,id});
 }
 sort(items.begin(),items.end(),[](const Item &a,const Item &b){return a.hash == b.hash ? a.id < b.id : a.hash < b.hash;});
 ofstream out(argv[2],ios::binary);
 out.write("NSS1",4);put32(out,offsets.size()-1);put32(out,items.size());put32(out,words.size());
 for(auto off:offsets)put32(out,off);
 for(auto row:items){put32(out,row.hash);put32(out,row.id);}
 out.write(words.data(),words.size());out.close();
 if(!out)return 6;
 cout<<"words="<<offsets.size()-1<<" indexed_deletes="<<items.size()<<" payload_bytes="<<words.size()<<"\n";
}
