// Link diagnostic only. No execution or asset distribution by CI.
#include "filesystem.h"
#include "tier1/interface.h"
#include "tier0/platform.h"
#include "tier1/checksum_crc.h"
#include <cstring>
int main() {
    int status=-1;
    auto factory=Sys_GetFactoryThis();
    if (!factory) return 1;
    auto* fs=static_cast<IFileSystem*>(factory(FILESYSTEM_INTERFACE_VERSION,&status));
    if (!fs || status!=IFACE_OK) return 2;
    status=-1;
    auto* base=static_cast<IBaseFileSystem*>(factory(BASEFILESYSTEM_INTERFACE_VERSION,&status));
    if (!base || status!=IFACE_OK) return 3;
    // Global factory registration and interface ABI are the first integration gate.
    // Do not pretend that finding the interface initializes the filesystem.
    if (static_cast<IBaseFileSystem*>(fs)!=base) return 4;
    return CRC32_ProcessSingleBuffer("123456789",9)==0xcbf43926u ? 0 : 5;
}
