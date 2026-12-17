#include "Modes.h"
#include <cassert>
#include <cstdio>
#include <vector>
using namespace flex;
static bool parse(std::vector<U> v,Request& r) {return decode(v.data(),v.size()*4,10,r);}
int main(){
    Request r{};
    Pending p[10]{};
    assert(parse({2,3,3040,1904,144,1904,3040,120,3040,1904,144},r));
    assert(r.list.count==4 && r.connector==2);
    p[2].stage(r.list,100);
    assert(parse({7,1,1237,2701,90},r));
    p[7].stage(r.list,120);
    assert(p[7].get(122).entries[0].height==2701);
    assert(p[2].get(122).entries[1].width==1904);
    assert(p[2].get(30200).count==2);
    p[2].clear();assert(p[2].get(400).count==2);
    assert(!parse({0,0},r) && !parse({0,2,1237,2701,90},r));
    assert(!parse({0,1,640,0,60},r) && !parse({0,1,800,600,0},r));
    assert(!parse({10,1,800,600,60},r) && !parse({0,0xffffffff},r));
    assert(!parse({0,1,8192,8192,60},r) && !parse({0,1,1024,768,241},r));
    assert(r.connector==7 && r.list.entries[0].width==1237);
    std::vector<U> full{1,maxInput};
    for(U i=0;i<maxInput;i++) full.insert(full.end(),{900+i,1600,60});
    assert(parse(full,r) && r.list.count==capacity);
    for(U i=0;i<10000;i++){
        U w=320+(i*313)%3531,h=240+(i*197)%2903,hz=24+i%217;
        assert(parse({i%10,1,w,h,hz},r));
        auto a=r.list.entries[0];
        assert(a.width==w && a.height==h && a.hz==hz);
    }
    puts("PASS 10000 runtime modes, orientation, Hz, deduplication, two connectors, expiry, clear, malformed and max packets");
}
