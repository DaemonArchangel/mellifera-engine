// Generated fixtures; no game assets or GPU required.
#include <switch.h>
#include <cstdio>
#include <cstring>
#include <sys/stat.h>
#include "bitmap/imageformat.h"
#include "vtf/vtf.h"
#include "tier1/utlbuffer.h"
#include "mathlib/mathlib.h"
#ifndef XOF_REVISION
#define XOF_REVISION "unknown"
#endif
namespace {
FILE* log_file=nullptr;
unsigned failures=0, checks=0;
void stage(const char* n){
    std::printf("BEGIN: %s\n",n);
    std::fprintf(log_file,"BEGIN: %s\n",n);
    std::fflush(log_file); consoleUpdate(nullptr);
}
void check(const char* n,bool ok){
    ++checks; failures+=!ok;
    std::printf("%s: %s\n",ok?"PASS":"FAIL",n);
    std::fprintf(log_file,"%s: %s\n",ok?"PASS":"FAIL",n);
    std::fflush(log_file); consoleUpdate(nullptr);
}
void bitmap(){
    stage("Bitmap size and conversion");
    check("RGBA8888 mip size",ImageLoader::GetMemRequired(4,4,1,IMAGE_FORMAT_RGBA8888,true)==84);
    check("DXT1 one block",ImageLoader::GetMemRequired(4,4,1,IMAGE_FORMAT_DXT1,false)==8);
    check("DXT5 one block",ImageLoader::GetMemRequired(4,4,1,IMAGE_FORMAT_DXT5,false)==16);
    const unsigned char rgba[]={1,2,3,4,17,32,64,128,255,0,33,200,0,255,99,255};
    const unsigned char expected[]={3,2,1,4,64,32,17,128,33,0,255,200,99,255,0,255};
    unsigned char bgra[16]={}, restored[16]={};
    check("RGBA to BGRA",ImageLoader::ConvertImageFormat(rgba,IMAGE_FORMAT_RGBA8888,bgra,IMAGE_FORMAT_BGRA8888,2,2));
    check("BGRA channel order",std::memcmp(bgra,expected,16)==0);
    check("BGRA to RGBA",ImageLoader::ConvertImageFormat(bgra,IMAGE_FORMAT_BGRA8888,restored,IMAGE_FORMAT_RGBA8888,2,2));
    check("RGBA roundtrip",std::memcmp(rgba,restored,16)==0);
    stage("Known compressed blocks");
    alignas(8) const unsigned char red[]={0,0xf8,0,0,0,0,0,0};
    alignas(8) const unsigned char green[]={255,0,0,0,0,0,0,0,0xe0,0x07,0,0,0,0,0,0};
    alignas(8) unsigned char pixels[64]={};
    bool converted=ImageLoader::ConvertImageFormat(red,IMAGE_FORMAT_DXT1,pixels,IMAGE_FORMAT_RGBA8888,4,4);
    check("DXT1 decode",converted);
    bool correct=converted;
    for(int i=0;i<64;i+=4)correct&=pixels[i]>=248&&pixels[i+1]==0&&pixels[i+2]==0&&pixels[i+3]==255;
    check("DXT1 red pixels",correct);
    std::memset(pixels,0,64);
    converted=ImageLoader::ConvertImageFormat(green,IMAGE_FORMAT_DXT5,pixels,IMAGE_FORMAT_RGBA8888,4,4);
    check("DXT5 decode",converted);
    correct=converted;
    for(int i=0;i<64;i+=4)correct&=pixels[i]==0&&pixels[i+1]>=252&&pixels[i+2]==0&&pixels[i+3]==255;
    check("DXT5 green and alpha",correct);
}
unsigned char pattern(int f,int m,int i){return static_cast<unsigned char>((f*71+m*29+i*13)&255);}
void vtf(){
    stage("VTF factory and mip chain");
    IVTFTexture* src=CreateVTFTexture();
    IVTFTexture* dst=CreateVTFTexture();
    check("VTF factory",src&&dst);
    if(!src||!dst){if(src)DestroyVTFTexture(src);if(dst)DestroyVTFTexture(dst);return;}
    bool initialized=src->Init(4,4,1,IMAGE_FORMAT_RGBA8888,0,2);
    check("VTF initialize",initialized);
    bool layout=initialized&&src->Width()==4&&src->Height()==4&&src->Depth()==1&&src->FrameCount()==2&&src->MipCount()==3;
    check("VTF dimensions and frames",layout);
    bool filled=layout;
    const int sizes[]={64,16,4};
    if(layout)for(int f=0;f<2;++f)for(int m=0;m<3;++m){
        unsigned char* p=src->ImageData(f,0,m);
        if(!p||src->ComputeMipSize(m)!=sizes[m]){filled=false;continue;}
        for(int i=0;i<sizes[m];++i)p[i]=pattern(f,m,i);
    }
    check("All six frame/mip payloads written",filled);
    if(filled){
        stage("VTF serialization and readback");
        CUtlBuffer buf;
        bool serialized=src->Serialize(buf)&&buf.IsValid()&&buf.TellPut()>168;
        check("Serialize generated VTF",serialized);
        if(serialized){
            std::fprintf(log_file,"serialized_bytes=%d\n",buf.TellPut());std::fflush(log_file);
            CUtlBuffer input(buf.Base(),buf.TellPut(),CUtlBuffer::READ_ONLY);
            bool loaded=dst->Unserialize(input);
            check("Unserialize generated VTF",loaded);
            bool meta=loaded&&dst->Width()==4&&dst->Height()==4&&dst->Depth()==1&&dst->Format()==IMAGE_FORMAT_RGBA8888&&dst->MipCount()==3&&dst->FrameCount()==2;
            check("Restored metadata",meta);
            bool equal=meta;
            if(meta)for(int f=0;f<2;++f)for(int m=0;m<3;++m){
                const unsigned char* p=dst->ImageData(f,0,m);
                if(!p||dst->ComputeMipSize(m)!=sizes[m]){equal=false;continue;}
                for(int i=0;i<sizes[m];++i)equal&=p[i]==pattern(f,m,i);
            }
            check("Restored every frame/mip byte",equal);
        }
    }
    stage("VTF cleanup");
    DestroyVTFTexture(dst);DestroyVTFTexture(src);
    check("VTF objects destroyed",true);
}
}
int main(){
    consoleInit(nullptr);
    mkdir("sdmc:/switch",0777);mkdir("sdmc:/switch/mellifera-engine-texture-runtime",0777);
    log_file=std::fopen("sdmc:/switch/mellifera-engine-texture-runtime/mellifera-engine-texture-runtime.log","w");
    if(!log_file){std::printf("Cannot open log\n");consoleUpdate(nullptr);consoleExit(nullptr);return 1;}
    std::fprintf(log_file,"Mellifera Engine texture runtime revision=%s\n",XOF_REVISION);
    stage("MathLib initialization");
    MathLib_Init(2.2f,2.2f,0.0f,2,false,false,false,false);
    const u64 begin=armGetSystemTick();
    bitmap();vtf();
    std::fprintf(log_file,"Checks: %u\nFailures: %u\nDiagnostic wall ms: %.3f\n",checks,failures,1000.0*double(armGetSystemTick()-begin)/armGetSystemTickFreq());
    std::fclose(log_file);
    std::printf("Checks: %u  Failures: %u\nPress + to exit.\n",checks,failures);
    padConfigureInput(1,HidNpadStyleSet_NpadStandard);
    PadState pad;padInitializeDefault(&pad);
    while(appletMainLoop()){padUpdate(&pad);if(padGetButtonsDown(&pad)&HidNpadButton_Plus)break;consoleUpdate(nullptr);}
    consoleExit(nullptr);return failures?1:0;
}
