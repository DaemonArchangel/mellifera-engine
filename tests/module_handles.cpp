#include "../platform/module_registry.hpp"
#include <cassert>
#include <cstring>
#include <cstdio>
static int one = 1, two = 2;
static void* f1(const char* name, int* status) {
    if (std::strcmp(name,"Example001")) { *status=1; return nullptr; }
    *status=0; return &one;
}
static void* f2(const char* name, int* status) {
    if (std::strcmp(name,"Example001")) { *status=1; return nullptr; }
    *status=0; return &two;
}
int main() {
    xof::Registry r, other;
    using xof::RegisterResult;
    assert(r.add("client",f1)==RegisterResult::ok);
    assert(r.add("server",f2)==RegisterResult::ok);
    assert(other.add("client",f1)==RegisterResult::ok);
    assert(!r.acquire("client",true));
    assert(!r.acquire("missing"));
    auto a=r.acquire("client"), b=r.acquire("server");
    assert(a && b && a!=b);
    assert(r.acquire("client")==a);
    assert(r.acquire("client",true)==a);
    int status=-1;
    assert(r.factory(a)("Example001",&status)==&one && status==0);
    assert(r.factory(b)("Example001",&status)==&two && status==0);
    assert(!r.factory(other.acquire("client")));
    assert(!r.release(nullptr));
    assert(r.release(a) && r.factory(a)==f1);
    assert(r.release(a) && !r.factory(a));
    assert(!r.acquire("client",true) && !r.release(a));
    assert(r.release(b) && !r.factory(b));
    assert(r.acquire("client")==a && r.factory(a)==f1 && r.release(a));
    std::puts("PASS: module handle lifecycle, no-load, refcounts and isolation");
}
