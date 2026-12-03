#include "../platform/horizon_paths.hpp"
#include <cassert>
#include <cstdio>
int main(){
    using xof::horizon::is_device_absolute;
    assert(is_device_absolute("sdmc:/"));
    assert(is_device_absolute("sdmc:/switch/test.bin"));
    assert(is_device_absolute("romfs:/assets"));
    assert(is_device_absolute("sdmc:\\switch"));
    assert(!is_device_absolute(nullptr));
    assert(!is_device_absolute(""));
    assert(!is_device_absolute("sdmc:relative"));
    assert(!is_device_absolute("sdmc"));
    assert(!is_device_absolute("foo:/bar"));
    assert(!is_device_absolute("path/sdmc:/bar"));
    assert(!is_device_absolute("materials/test.vmt"));
    std::puts("PASS: Horizon mount path classification");
}
