#include "tier0/platform.h"
#include "tier0/threadtools.h"
#include "tier1/checksum_crc.h"
#include "tier1/utlbuffer.h"
#include "tier1/interface.h"
#include "source_module_adapter.hpp"
#include <cstring>
namespace {
int token = 42;
void* local() { return &token; }
InterfaceReg local_reg(local, "XofFoundation001");
void* factory(const char* name, int* status) {
    bool ok = name && std::strcmp(name, "XofFoundation001") == 0;
    if (status) *status = ok ? IFACE_OK : IFACE_FAILED;
    return ok ? &token : nullptr;
}
}
int main() {
    volatile int32 n=4;
    if (ThreadInterlockedIncrement(&n)!=5 || ThreadInterlockedDecrement(&n)!=4 ||
        ThreadInterlockedExchange(&n,8)!=4 || ThreadInterlockedExchangeAdd(&n,2)!=8 ||
        ThreadInterlockedCompareExchange(&n,12,10)!=10 || !ThreadInterlockedAssignIf(&n,0,12)) return 7;
    volatile int64 wide=0x100000000LL;
    if (ThreadInterlockedExchange64(&wide,7)!=0x100000000LL ||
        ThreadInterlockedCompareExchange64(&wide,9,7)!=7) return 8;
    void* volatile ptr=nullptr;
    if (ThreadInterlockedExchangePointer(&ptr,&token)!=nullptr ||
        !ThreadInterlockedAssignPointerIf(&ptr,nullptr,&token)) return 9;
    ThreadMemoryBarrier();
    if (CRC32_ProcessSingleBuffer("123456789", 9) != 0xcbf43926u) return 1;
    CUtlBuffer buf(0, 64, 0);
    buf.PutInt(0x12345678);
    if (buf.GetInt() != 0x12345678) return 2;
    const double begin = Plat_FloatTime();
    ThreadSleep(20);
    if (!(Plat_FloatTime() > begin)) return 3;
    if (xof::source_modules::add("foundation", factory) != xof::RegisterResult::ok) return 4;
    CSysModule* module = Sys_LoadModule("foundation");
    int status = -1;
    auto fn = Sys_GetFactory(module);
    if (!fn || fn("XofFoundation001", &status) != &token || status != IFACE_OK) return 5;
    auto local_fn = Sys_GetFactoryThis();
    if (!local_fn || local_fn("XofFoundation001", &status) != &token) return 6;
    Sys_UnloadModule(module);
    return 0;
}
