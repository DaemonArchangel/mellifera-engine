// Hardware diagnostic for the real linked Source filesystem. No game assets required.
#include <switch.h>
#include <cstdio>
#include <cstring>
#include <sys/stat.h>
#include <unistd.h>
#include "filesystem.h"
#include "tier1/interface.h"
#include "tier0/icommandline.h"
#include "tier0/platform.h"
#include "tier1/utlbuffer.h"
#include "tier1/strtools.h"
#ifndef XOF_REVISION
#define XOF_REVISION "unknown"
#endif
namespace {
constexpr const char* root="sdmc:/switch/mellifera-engine-filesystem-runtime";
constexpr const char* file="mellifera-engine-fs-fixture.bin";
constexpr const char* full="sdmc:/switch/mellifera-engine-filesystem-runtime/mellifera-engine-fs-fixture.bin";
constexpr const char* pathid="HIDDEN_TEST";
constexpr unsigned char payload[]={0x48,0x49,0x44,0x44,0x45,0x4e,0,0xff,0x12,0x34,0x56,0x78};
FILE* log_file=nullptr;
unsigned failures=0;
void stage(const char* name){std::fprintf(log_file,"BEGIN: %s\n",name);std::fflush(log_file);std::printf("BEGIN: %s\n",name);consoleUpdate(nullptr);}
void check(const char* name,bool pass){std::fprintf(log_file,"%s: %s\n",pass?"PASS":"FAIL",name);std::fflush(log_file);std::printf("%s: %s\n",pass?"PASS":"FAIL",name);failures+=!pass;consoleUpdate(nullptr);}
void run(){
    stage("Fixture setup");
    // Refuse to overwrite a pre-existing file; cleanup only a fixture created by this run.
    if(access(full,F_OK)==0){check("Fixture path unused",false);return;}
    FILE* f=std::fopen(full,"wb");
    bool fixture=false;
    if(f){bool written=std::fwrite(payload,1,sizeof(payload),f)==sizeof(payload);bool closed=std::fclose(f)==0;fixture=written&&closed;}
    check("Native fixture creation",fixture);
    if(!fixture){if(f)std::remove(full);return;}
    stage("Source command line");
    CommandLine()->CreateCmdLine("mellifera-engine -noasync");
    check("Synchronous baseline selected",CommandLine()->FindParm("-noasync")!=0);
    stage("Filesystem interfaces");
    int status=-1;auto factory=Sys_GetFactoryThis();
    auto* fs=factory?static_cast<IFileSystem*>(factory(FILESYSTEM_INTERFACE_VERSION,&status)):nullptr;
    check("VFileSystem022",fs&&status==IFACE_OK);
    status=-1;auto* base=factory?static_cast<IBaseFileSystem*>(factory(BASEFILESYSTEM_INTERFACE_VERSION,&status)):nullptr;
    check("VBaseFileSystem011",fs&&base&&status==IFACE_OK&&static_cast<IBaseFileSystem*>(fs)==base);
    bool connected=false,initialized=false;
    if(fs){
        stage("Filesystem Connect");connected=fs->Connect(factory);check("Filesystem Connect",connected);
        if(connected){stage("Filesystem Init");initialized=fs->Init()==INIT_OK;check("Filesystem Init",initialized);}
    }
    if(initialized){
        stage("Source path classification");
        check("Horizon SD and RomFS absolute roots",V_IsAbsolutePath(full)&&V_IsAbsolutePath("sdmc:/")&&V_IsAbsolutePath("romfs:/assets/test.bin"));
        check("Relative paths remain relative",!V_IsAbsolutePath("materials/test.vmt")&&!V_IsAbsolutePath("name:relative"));
        char absolute[1024]={};
        V_MakeAbsolutePath(absolute,sizeof(absolute),full);
        check("Absolute path preserved",std::strcmp(absolute,full)==0);
        V_MakeAbsolutePath(absolute,sizeof(absolute),"mellifera-engine-fs-fixture.bin",root);
        check("Relative path joined once",std::strcmp(absolute,full)==0);
        stage("Empty search path lookup");
        check("Unregistered relative file rejected",!fs->FileExists(file,pathid));
        stage("Absolute Source open");
        auto direct=fs->Open(full,"rb",nullptr);
        check("Absolute Source open",direct!=FILESYSTEM_INVALID_HANDLE);
        if(direct!=FILESYSTEM_INVALID_HANDLE){
            unsigned char data[sizeof(payload)]={};
            check("Absolute Source read",fs->Read(data,sizeof(data),direct)==sizeof(data)&&std::memcmp(data,payload,sizeof(data))==0);
            fs->Close(direct);
        }
        stage("Search path registration");
        fs->AddSearchPath(root,pathid,PATH_ADD_TO_HEAD);
        char search[1024]={};int len=fs->GetSearchPath(pathid,false,search,sizeof(search));
        std::fprintf(log_file,"search_path=%s length=%d\n",search,len);std::fflush(log_file);
        char expected[1024]={};std::snprintf(expected,sizeof(expected),"%s/",root);
        bool correct_path=std::strcmp(search,expected)==0 && len==static_cast<int>(std::strlen(expected)+1);
        check("Exact search path registered",correct_path);
        stage("Fixture existence and size");
        check("Fixture exists via search path",fs->FileExists(file,pathid));
        check("Missing file rejected",!fs->FileExists("mellifera-engine-intentionally-absent-00.bin",pathid));
        stage("Source open/read/seek");
        auto h=fs->Open(file,"rb",pathid);
        check("Source Open",h!=FILESYSTEM_INVALID_HANDLE);
        if(h!=FILESYSTEM_INVALID_HANDLE){
            check("Source Size",fs->Size(h)==sizeof(payload));
            unsigned char buf[sizeof(payload)]={};
            int read=fs->Read(buf,sizeof(buf),h);
            check("Source Read",read==sizeof(buf)&&std::memcmp(buf,payload,sizeof(buf))==0);
            fs->Seek(h,3,FILESYSTEM_SEEK_HEAD);
            unsigned char byte=0;bool pos=fs->Tell(h)==3;
            check("Source Seek/Tell",pos&&fs->Read(&byte,1,h)==1&&byte==payload[3]);
            fs->Close(h);
        }
        stage("CUtlBuffer file read");
        CUtlBuffer buf(0,0,0);
        check("Source ReadFile",fs->ReadFile(file,pathid,buf)&&buf.TellPut()==sizeof(payload)&&std::memcmp(buf.Base(),payload,sizeof(payload))==0);
        stage("Source write roundtrip");
        // Only modify our own fixture, using the registered test search path.
        h=correct_path?fs->Open(file,"wb",pathid):FILESYSTEM_INVALID_HANDLE;
        check("Source write open",h!=FILESYSTEM_INVALID_HANDLE);
        if(h!=FILESYSTEM_INVALID_HANDLE){
            const unsigned char replacement[]={0x4e,0x58,0x00,0xa5};
            bool wrote=fs->Write(replacement,sizeof(replacement),h)==sizeof(replacement);
            fs->Flush(h);fs->Close(h);
            FILE* verify=std::fopen(full,"rb");unsigned char data[sizeof(replacement)]={};
            bool equal=false;if(verify){equal=std::fread(data,1,sizeof(data),verify)==sizeof(data)&&std::memcmp(data,replacement,sizeof(data))==0&&std::fgetc(verify)==EOF;std::fclose(verify);}
            check("Source write verified by native stdio",wrote&&equal);
        }
        stage("Search path removal");fs->RemoveSearchPaths(pathid);
        check("RemoveSearchPaths returned",true);
        stage("Post-removal search path enumeration");
        std::memset(search,0,sizeof(search));
        len=fs->GetSearchPath(pathid,false,search,sizeof(search));
        check("Search path list empty",len==1&&search[0]==0);
        stage("Post-removal relative existence");
        check("Search path removed",!fs->FileExists(file,pathid));
        stage("Post-removal absolute existence");
        check("Absolute fixture remains accessible",fs->FileExists(full,nullptr));
        stage("Filesystem Shutdown");fs->Shutdown();check("Filesystem Shutdown returned",true);
    }
    if(connected){stage("Filesystem Disconnect");fs->Disconnect();check("Filesystem Disconnect returned",true);}
    stage("Fixture cleanup");check("Fixture removed",std::remove(full)==0);
}
}
int main(){
    consoleInit(nullptr);mkdir(root,0777);
    log_file=std::fopen("sdmc:/switch/mellifera-engine-filesystem-runtime/mellifera-engine-filesystem-runtime.log","w");
    if(log_file){std::fprintf(log_file,"revision=%s\n",XOF_REVISION);std::fflush(log_file);run();std::fprintf(log_file,"Failures: %u\n",failures);std::fclose(log_file);}
    else{++failures;std::puts("FAIL: log open");}
    std::printf("Failures: %u\nPress + to exit.\n",failures);
    padConfigureInput(1,HidNpadStyleSet_NpadStandard);PadState pad;padInitializeDefault(&pad);
    while(appletMainLoop()){padUpdate(&pad);if(padGetButtonsDown(&pad)&HidNpadButton_Plus)break;consoleUpdate(nullptr);}
    consoleExit(nullptr);return failures?1:0;
}
