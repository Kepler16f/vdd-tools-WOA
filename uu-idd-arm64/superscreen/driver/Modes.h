#pragma once
#include <cstdint>
#include <cstring>
#include <cstddef>

namespace flex {
using U = std::uint32_t;
constexpr U maxInput = 256;
constexpr U capacity = maxInput + 2;
struct Mode {
    U width, height, hz;
    bool valid() const {
        return width >= 200 && height >= 200 && width <= 8192 && height <= 8192 &&
            std::uint64_t(width)*height <= 8192ull*4320 && hz >= 1 && hz <= 240;
    }
};
static_assert(sizeof(Mode)==12);
struct List {
    U count;
    Mode entries[capacity];
    bool add(Mode m) {
        if (!m.valid()) return false;
        for (U i=0; i<count; ++i) {
            const auto& a=entries[i];
            if(a.width==m.width && a.height==m.height && a.hz==m.hz) return true;
        }
        if(count>=capacity) return false;
        entries[count++]=m;
        return true;
    }
    void defaults() {
        add({1920,1080,60});
        add({1280,720,60});
    }
};
struct Request { U connector; List list; };
// UU uses two 32-bit header fields, followed by packed width, height, Hz triples.
// Validate the entire request before publishing a new mode table.
inline bool decode(const void* raw, std::size_t len, U connectors, Request& dst) {
    if(!raw || len<8) return false;
    U head[2];
    std::memcpy(head,raw,8);
    if(head[0]>=connectors || !head[1] || head[1]>maxInput ||
       len != 8+sizeof(Mode)*head[1]) return false;
    Request tmp{};
    tmp.connector=head[0];
    const auto* p=static_cast<const unsigned char*>(raw)+8;
    for(U i=0;i<head[1];++i) {
        Mode m;
        std::memcpy(&m,p+i*sizeof(m),sizeof(m));
        if(!tmp.list.add(m)) return false;
    }
    tmp.list.defaults();
    dst=tmp;
    return true;
}
struct Pending {
    List list{};
    std::uint64_t when{};
    void stage(const List& l, std::uint64_t tick) {list=l;when=tick;}
    List get(std::uint64_t tick) const {
        List out{};
        if(list.count && tick-when<=30000) return list;
        out.defaults();
        return out;
    }
    void clear(){list.count=0;when=0;}
};
}
