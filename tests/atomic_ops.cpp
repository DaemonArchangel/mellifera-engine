#include "../platform/atomic_ops.hpp"
#include <cassert>
#include <cstdint>
#include <thread>
#include <vector>
#include <cstdio>
int main() {
    namespace a=xof::atomics;
    volatile std::int32_t n=3;
    assert(a::increment(&n)==4 && a::decrement(&n)==3);
    assert(a::exchange(&n,10)==3 && a::fetch_add(&n,5)==10);
    assert(a::compare_exchange(&n,20,14)==15 && n==15);
    assert(a::compare_exchange(&n,20,15)==15 && n==20);
    assert(!a::assign_if(&n,0,19) && a::assign_if(&n,0,20));
    volatile std::int64_t wide=INT64_C(0x100000000);
    assert(a::fetch_add(&wide,INT64_C(1))==INT64_C(0x100000000));
    assert(a::exchange(&wide,INT64_C(7))==INT64_C(0x100000001));
    int one=1,two=2;
    void* volatile p=&one;
    assert(a::exchange(&p,static_cast<void*>(&two))==&one);
    assert(a::compare_exchange(&p,static_cast<void*>(&one),static_cast<void*>(&one))==&two);
    assert(a::assign_if(&p,static_cast<void*>(&one),static_cast<void*>(&two)));
    std::vector<std::thread> threads;
    for (int i=0;i<4;++i) threads.emplace_back([&]{for (int j=0;j<50000;++j) a::increment(&n);});
    for(auto& t:threads) t.join();
    assert(n==200000);
    std::puts("PASS: atomic return semantics, pointer width and concurrent increments");
}
