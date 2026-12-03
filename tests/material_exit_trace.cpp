// Diagnostic-only function tracing of material archives.
// devkitA64 emits .fini_array callbacks. Do not intercept or replace them.
#include <cstdint>
#include <cstdio>
#include <fcntl.h>
#include <unistd.h>
#include <cerrno>
#include <cstring>
// Linker-defined boundaries require external C linkage at global scope.
using Finalizer=void(*)();
extern "C" {
extern Finalizer __fini_array_start[];
extern Finalizer __fini_array_end[];
}
namespace {
constexpr char path[]="sdmc:/switch/mellifera-engine-material-runtime/mellifera-engine-material-exit.log";
bool armed=false, tracing=false, busy=false;
unsigned sequence=0;
constexpr unsigned limit=16000;
void append(const char* msg){
    const int saved=errno;
    int fd=open(path,O_WRONLY|O_CREAT|O_APPEND,0666);
    if(fd>=0){
        size_t remaining=std::strlen(msg);
        while(remaining){
            ssize_t n=write(fd,msg,remaining);
            if(n<0&&errno==EINTR)continue;
            if(n<=0)break;
            msg+=n;remaining-=static_cast<size_t>(n);
        }
        close(fd);
    }
    errno=saved;
}
unsigned long long address(const void* p){
    return static_cast<unsigned long long>(reinterpret_cast<std::uintptr_t>(p));
}
void event(const char* kind,void* fn,void* caller){
    if(!__atomic_load_n(&tracing,__ATOMIC_ACQUIRE))return;
    if(__atomic_exchange_n(&busy,true,__ATOMIC_ACQUIRE))return;
    const int saved=errno;
    if(sequence<limit){
        char line[160];
        std::snprintf(line,sizeof(line),"%s seq=%u fn=0x%llx caller=0x%llx\n",kind,++sequence,address(fn),address(caller));
        append(line);
    }else if(sequence==limit){
        ++sequence;append("TRACE LIMIT reached\n");
    }
    errno=saved;
    __atomic_store_n(&busy,false,__ATOMIC_RELEASE);
}
}
extern "C" void __cyg_profile_func_enter(void* fn,void* caller){event("ENTER",fn,caller);}
extern "C" void __cyg_profile_func_exit(void* fn,void* caller){event("LEAVE",fn,caller);}
extern "C" void mellifera_exit_marker(const char* label){
    if(!__atomic_load_n(&armed,__ATOMIC_ACQUIRE))return;
    char line[192];std::snprintf(line,sizeof(line),"STAGE %s\n",label);append(line);
}
extern "C" bool mellifera_exit_arm(const char* revision){
    int fd=open(path,O_WRONLY|O_CREAT|O_TRUNC,0666);
    if(fd<0)return false;
    close(fd);
    char line[256];
    std::snprintf(line,sizeof(line),"revision=%s anchor=mellifera_exit_marker address=0x%llx mode=fini-array-function-trace\n",
        revision,static_cast<unsigned long long>(reinterpret_cast<std::uintptr_t>(&mellifera_exit_marker)));
    append(line);
    // Read-only enumeration: runtime order remains the responsibility of libnx.
    unsigned count=0;
    for(auto* entry=__fini_array_start;entry<__fini_array_end&&count<4096;++entry){
        std::snprintf(line,sizeof(line),"FINI index=%u fn=0x%llx\n",count++,
            static_cast<unsigned long long>(reinterpret_cast<std::uintptr_t>(*entry)));
        append(line);
    }
    __atomic_store_n(&armed,true,__ATOMIC_RELEASE);
    mellifera_exit_marker("Exit tracing ready");
    return count>0;
}
extern "C" void mellifera_exit_begin(){
    mellifera_exit_marker("Returning from main; enable material function tracing");
    __atomic_store_n(&tracing,true,__ATOMIC_RELEASE);
}
// With this object linked before the material archives, this marker is a late
// default-priority finalizer. It does not claim all platform teardown finished.
__attribute__((destructor)) static void late_fini_marker(){
    mellifera_exit_marker("Diagnostic fini callback reached");
}
