// Synthetic BSP pack-lump runtime diagnostic; not a playable map.
#include <switch.h>
#include <cstdio>
#include <cstring>
#include <cstdint>
#include <vector>
#include <sys/stat.h>
#include <unistd.h>
#include "filesystem.h"
#include "tier1/interface.h"
#include "tier0/icommandline.h"
#include "tier1/checksum_crc.h"
#ifndef XOF_REVISION
#define XOF_REVISION "unknown"
#endif
#define ROOT "sdmc:/switch/mellifera-engine-bsp-runtime"
namespace {
using Bytes=std::vector<unsigned char>;
constexpr char map_a[]=ROOT "/mellifera-bsp-a.bsp";
constexpr char map_b[]=ROOT "/mellifera-bsp-b.bsp";
constexpr char asset[]="mellifera_probe/map_asset.bin";
constexpr unsigned char a[]={0x4d,0x41,0x50,0,0xa1,0xb2,0xc3,0xd4};
constexpr unsigned char b[]={0x4d,0x41,0x50,0,0x11,0x22,0x33,0x44};
FILE* log_file=nullptr;
unsigned failures=0;
void stage(const char* n){std::fprintf(log_file,"BEGIN: %s\n",n);std::fflush(log_file);std::printf("BEGIN: %s\n",n);consoleUpdate(nullptr);}
void check(const char* n,bool ok){std::fprintf(log_file,"%s: %s\n",ok?"PASS":"FAIL",n);std::fflush(log_file);std::printf("%s: %s\n",ok?"PASS":"FAIL",n);failures+=!ok;consoleUpdate(nullptr);}
void le16(Bytes& v,unsigned n){v.push_back(n&255);v.push_back((n>>8)&255);}
void le32(Bytes& v,uint32_t n){le16(v,n&65535);le16(v,n>>16);}
void name(Bytes& v){v.insert(v.end(),asset,asset+sizeof(asset)-1);}
Bytes zip(const unsigned char* payload,unsigned size){
    // Stored ZIP entry, no extras, comment or data descriptor.
    Bytes v;const auto crc=CRC32_ProcessSingleBuffer(payload,size);
    le32(v,0x04034b50);le16(v,20);le16(v,0);le16(v,0);le16(v,0);le16(v,0x21);
    le32(v,crc);le32(v,size);le32(v,size);le16(v,sizeof(asset)-1);le16(v,0);
    name(v);v.insert(v.end(),payload,payload+size);
    const unsigned central=v.size();
    le32(v,0x02014b50);le16(v,20);le16(v,20);le16(v,0);le16(v,0);le16(v,0);le16(v,0x21);
    le32(v,crc);le32(v,size);le32(v,size);le16(v,sizeof(asset)-1);
    le16(v,0);le16(v,0);le16(v,0);le16(v,0);le32(v,0);le32(v,0);name(v);
    const unsigned central_size=v.size()-central;
    le32(v,0x06054b50);le16(v,0);le16(v,0);le16(v,1);le16(v,1);
    le32(v,central_size);le32(v,central);le16(v,0);return v;
}
bool fixture(const char* path,const unsigned char* payload,unsigned size){
    // Source BSP v20, 64 16-byte lump records, map revision. Only lump 40 is populated.
    const auto packed=zip(payload,size);
    constexpr unsigned header_size=8+64*16+4;
    Bytes v;le32(v,0x50534256);le32(v,20);
    for(unsigned i=0;i<64;++i){le32(v,i==40?header_size:0);le32(v,i==40?packed.size():0);le32(v,0);le32(v,0);}
    le32(v,1);
    if(v.size()!=header_size||access(path,F_OK)==0)return false;
    v.insert(v.end(),packed.begin(),packed.end());
    FILE* f=std::fopen(path,"wb");if(!f)return false;
    bool wrote=std::fwrite(v.data(),1,v.size(),f)==v.size();bool closed=std::fclose(f)==0;
    if(!wrote||!closed){std::remove(path);return false;}
    std::fprintf(log_file,"fixture=%s bytes=%zu pak_offset=%u pak_size=%zu\n",path,v.size(),header_size,packed.size());std::fflush(log_file);return true;
}
bool mounted(IFileSystem* fs,const char* map){
    char paths[1024]={},expected[1024]={};
    std::snprintf(expected,sizeof(expected),"%s/",map);
    int len=fs->GetSearchPath("BSP",true,paths,sizeof(paths));
    std::fprintf(log_file,"bsp_search_path=%s length=%d\n",paths,len);std::fflush(log_file);
    return std::strcmp(paths,expected)==0&&len==static_cast<int>(std::strlen(expected)+1);
}
void read(IFileSystem* fs,const char* name,const char* id,const unsigned char* expected){
    auto h=fs->Open(name,"rb",id);check("Map asset open",h!=FILESYSTEM_INVALID_HANDLE);if(!h)return;
    check("Map asset size",fs->Size(h)==sizeof(a));
    unsigned char buf[sizeof(a)]={};
    check("Map asset exact bytes",fs->Read(buf,sizeof(buf),h)==sizeof(buf)&&std::memcmp(buf,expected,sizeof(buf))==0);
    fs->Seek(h,3,FILESYSTEM_SEEK_HEAD);unsigned char part[4]={};
    check("Map asset seek and partial read",fs->Tell(h)==3&&fs->Read(part,sizeof(part),h)==sizeof(part)&&std::memcmp(part,expected+3,sizeof(part))==0);
    fs->Close(h);
}
void exercise(IFileSystem* fs){
    stage("Mount BSP A");fs->AddSearchPath(map_a,"GAME",PATH_ADD_TO_HEAD);
    check("BSP A registered",mounted(fs,map_a));
    stage("Read BSP A by GAME path");read(fs,asset,"GAME",a);
    stage("Read BSP A by BSP path");read(fs,asset,"BSP",a);
    stage("Read BSP A absolute virtual path");
    char virtual_path[1024]={};std::snprintf(virtual_path,sizeof(virtual_path),"%s/%s",map_a,asset);read(fs,virtual_path,nullptr,a);
    check("Missing map asset rejected",!fs->FileExists("mellifera_probe/absent.bin","BSP"));
    stage("Duplicate mount");fs->AddSearchPath(map_a,"GAME",PATH_ADD_TO_HEAD);check("Duplicate map mount idempotent",mounted(fs,map_a));
    stage("Replace BSP A with BSP B");fs->AddSearchPath(map_b,"GAME",PATH_ADD_TO_HEAD);
    check("Only BSP B registered",mounted(fs,map_b));
    stage("Read replacement map asset");read(fs,asset,"BSP",b);
    stage("Unmount BSP B");check("Map removal succeeded",fs->RemoveSearchPath(map_b,"GAME"));
    stage("Verify no map mount");char paths[1024]={};
    check("BSP search path empty",fs->GetSearchPath("BSP",true,paths,sizeof(paths))==1&&paths[0]==0);
    check("Unmounted asset inaccessible",!fs->FileExists(asset,"GAME"));
    stage("Remount BSP A");fs->AddSearchPath(map_a,"GAME",PATH_ADD_TO_HEAD);check("BSP A remounted",mounted(fs,map_a));read(fs,asset,"BSP",a);
    stage("Final map removal");check("Final map removal succeeded",fs->RemoveSearchPath(map_a,"GAME"));
}
void run(){
    stage("Fixture creation");
    if(access(map_a,F_OK)==0||access(map_b,F_OK)==0){check("BSP fixture paths unused",false);return;}
    bool first=fixture(map_a,a,sizeof(a));bool second=first&&fixture(map_b,b,sizeof(b));check("Two BSP fixtures created",first&&second);
    if(first&&second){
        CommandLine()->CreateCmdLine("mellifera-engine -noasync");
        stage("Filesystem factory");int status=-1;auto factory=Sys_GetFactoryThis();auto* fs=factory?static_cast<IFileSystem*>(factory(FILESYSTEM_INTERFACE_VERSION,&status)):nullptr;
        check("Filesystem interface",fs&&status==IFACE_OK);
        if(fs&&status==IFACE_OK){
            stage("Filesystem Connect");bool connected=fs->Connect(factory);check("Filesystem Connect",connected);
            if(connected){
                stage("Filesystem Init");bool init=fs->Init()==INIT_OK;check("Filesystem Init",init);
                if(init){exercise(fs);stage("Filesystem Shutdown");fs->Shutdown();check("Filesystem Shutdown returned",true);}
                stage("Filesystem Disconnect");fs->Disconnect();check("Filesystem Disconnect returned",true);
            }
        }
    }
    stage("BSP fixture cleanup");if(first)check("BSP A removed",std::remove(map_a)==0);if(second)check("BSP B removed",std::remove(map_b)==0);
}
}
int main(){
    consoleInit(nullptr);mkdir(ROOT,0777);log_file=std::fopen(ROOT "/mellifera-engine-bsp-runtime.log","w");
    if(log_file){std::fprintf(log_file,"revision=%s\n",XOF_REVISION);std::fflush(log_file);run();std::fprintf(log_file,"Failures: %u\n",failures);std::fclose(log_file);}
    else{++failures;std::puts("FAIL: log open");}
    std::printf("Failures: %u\nPress + to exit.\n",failures);
    padConfigureInput(1,HidNpadStyleSet_NpadStandard);PadState pad;padInitializeDefault(&pad);
    while(appletMainLoop()){padUpdate(&pad);if(padGetButtonsDown(&pad)&HidNpadButton_Plus)break;consoleUpdate(nullptr);}
    consoleExit(nullptr);return failures?1:0;
}
