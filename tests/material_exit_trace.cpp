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

#if MELLIFERA_TRACE_ATEXIT
// GCC uses plain atexit for function-local static objects in this build.
// A fixed thunk per registration preserves each original no-argument callback.
namespace {
using ExitCallback=void(*)();
constexpr unsigned callbackCapacity=256;
struct CallbackEntry { ExitCallback fn; void* caller; };
CallbackEntry callbacks[callbackCapacity]{};
unsigned callbackCount=0,callbackOverflow=0,callbackRejected=0;
void callback_record(const char* state,unsigned index){
    if(!__atomic_load_n(&armed,__ATOMIC_ACQUIRE))return;
    char line[192];
    std::snprintf(line,sizeof(line),"ATEXIT %s index=%u fn=0x%llx caller=0x%llx\n",
        state,index,static_cast<unsigned long long>(reinterpret_cast<std::uintptr_t>(callbacks[index].fn)),
        address(callbacks[index].caller));
    append(line);
}
template<unsigned I> void callback_thunk(){
    callback_record("BEGIN",I);
    callbacks[I].fn();
    callback_record("END",I);
}
template<unsigned... I> struct CallbackList {
    static constexpr ExitCallback entries[sizeof...(I)]={&callback_thunk<I>...};
};
template<unsigned... I> constexpr ExitCallback CallbackList<I...>::entries[sizeof...(I)];
template<unsigned N,unsigned... I> struct MakeCallbacks:MakeCallbacks<N-1,N-1,I...>{};
template<unsigned... I> struct MakeCallbacks<0,I...>:CallbackList<I...>{};
using Thunks=MakeCallbacks<callbackCapacity>;
void record_callback_inventory(){
    char line[192];
    const unsigned n=__atomic_load_n(&callbackCount,__ATOMIC_RELAXED);
    std::snprintf(line,sizeof(line),"ATEXIT registered=%u overflow=%u rejected=%u\n",
        n,__atomic_load_n(&callbackOverflow,__ATOMIC_RELAXED),__atomic_load_n(&callbackRejected,__ATOMIC_RELAXED));
    append(line);
    for(unsigned i=0;i<n&&i<callbackCapacity;++i)callback_record("REGISTERED",i);
}
}
extern "C" int __real_atexit(ExitCallback);
extern "C" int __wrap_atexit(ExitCallback fn){
    if(!fn)return __real_atexit(fn);
    const unsigned i=__atomic_fetch_add(&callbackCount,1,__ATOMIC_RELAXED);
    if(i>=callbackCapacity){
        __atomic_fetch_add(&callbackOverflow,1,__ATOMIC_RELAXED);
        return __real_atexit(fn);
    }
    callbacks[i]={fn,__builtin_return_address(0)};
    const int rc=__real_atexit(Thunks::entries[i]);
    if(rc)__atomic_fetch_add(&callbackRejected,1,__ATOMIC_RELAXED);
    callback_record(rc==0?"REGISTERED":"REJECTED",i);
    return rc;
}
extern "C" void __real___call_exitprocs(int,void*);
extern "C" void __wrap___call_exitprocs(int status,void* dso){
    mellifera_exit_marker("Before newlib __call_exitprocs");
    __real___call_exitprocs(status,dso);
    mellifera_exit_marker("After newlib __call_exitprocs");
}
// libnx calls this weak application hook before its default service cleanup.
// Do not override __appExit or alter the normal platform shutdown sequence.
extern "C" void userAppExit(){
    mellifera_exit_marker("libnx userAppExit before service cleanup");
}
#endif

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
#if MELLIFERA_TRACE_ATEXIT
    record_callback_inventory();
#endif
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
