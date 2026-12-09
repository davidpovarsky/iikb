#define main previous_counter_main
#include "../niv-completion-expansion-20261209/count_corpus.cpp"
#undef main
int main(int argc,char**argv) {
 if(argc!=3)return 2;
 std::ifstream f(argv[1]); std::ofstream out(argv[2]);std::string line;
 uint64_t seen=0, selected=0, tokens=0, segments=0;
 while(std::getline(f,line)){
  ++seen;
  auto words=tokenize(line);
  auto h=hashline(words);
  if(h%20<2 || (h>>16)%16!=0)continue;
  ++selected;
  bool start=true;
  for(const auto &w:words){
   if(w.empty()){if(!start){out<<'\n';++segments;}start=true;continue;}
   if(!start)out<<' ';
   out<<w;start=false;++tokens;
  }
  if(!start){out<<'\n';++segments;}
 }
 std::cout<<"{\"lines\":"<<seen<<",\"selected_lines\":"<<selected<<",\"segments\":"<<segments<<",\"tokens\":"<<tokens<<"}\n";
}
