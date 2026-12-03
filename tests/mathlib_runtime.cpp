// Numerical hardware diagnostic of linked Source MathLib and ARM SIMD.
#include <switch.h>
#include <cstdio>
#include <cmath>
#include <sys/stat.h>
#include "mathlib/mathlib.h"
#include "mathlib/vector.h"
#include "mathlib/ssemath.h"
#include "sse.h"
#ifndef XOF_REVISION
#define XOF_REVISION "unknown"
#endif
#define ROOT "sdmc:/switch/mellifera-engine-math-runtime"
namespace {
FILE* log_file=nullptr;
unsigned failures=0,checks=0;
bool near(float a,float b,float tol=.0001f){return std::isfinite(a)&&std::fabs(a-b)<=tol;}
void stage(const char* n){std::fprintf(log_file,"BEGIN: %s\n",n);std::fflush(log_file);std::printf("BEGIN: %s\n",n);consoleUpdate(nullptr);}
void check(const char* n,bool ok){++checks;failures+=!ok;std::fprintf(log_file,"%s: %s\n",ok?"PASS":"FAIL",n);std::fflush(log_file);std::printf("%s: %s\n",ok?"PASS":"FAIL",n);consoleUpdate(nullptr);}
void run(){
    stage("MathLib_Init scalar baseline");
    auto start=armGetSystemTick();
    MathLib_Init(2.2f,2.2f,0.f,2,false,false,false,false);
    std::fprintf(log_file,"init_ms=%.3f\n",1000.0*(armGetSystemTick()-start)/armGetSystemTickFreq());std::fflush(log_file);
    check("No x86 dispatch enabled",!MathLib_3DNowEnabled()&&!MathLib_MMXEnabled()&&!MathLib_SSEEnabled()&&!MathLib_SSE2Enabled());
    check("Canonical origin",vec3_origin.x==0&&vec3_origin.y==0&&vec3_origin.z==0);
    stage("Vector operations");
    Vector v(3,4,0);float len=VectorNormalize(v);
    check("Vector normalize length",near(len,5.f));
    check("Vector normalize components",near(v.x,.6f)&&near(v.y,.8f)&&near(v.z,0.f));
    Vector zero(0,0,0);float z=VectorNormalize(zero);
    check("Zero vector normalization",near(z,0.f)&&near(zero.x,0.f)&&near(zero.y,0.f)&&near(zero.z,0.f));
    check("Dot product",near(DotProduct(Vector(1,2,3),Vector(4,5,6)),32.f));
    Vector cross;CrossProduct(Vector(1,0,0),Vector(0,1,0),cross);
    check("Cross product",near(cross.x,0.f)&&near(cross.y,0.f)&&near(cross.z,1.f));
    stage("Affine transformations");
    matrix3x4_t m,inv;AngleMatrix(QAngle(0,90,0),Vector(10,20,30),m);
    Vector input(1,0,0),out,back;
    VectorTransform(input,m,out);
    check("Rotation and translation",near(out.x,10.f)&&near(out.y,21.f)&&near(out.z,30.f));
    VectorITransform(out,m,back);
    check("Inverse transform",near(back.x,1.f)&&near(back.y,0.f)&&near(back.z,0.f));
    MatrixInvert(m,inv);VectorTransform(out,inv,back);
    check("Inverse matrix",near(back.x,1.f)&&near(back.y,0.f)&&near(back.z,0.f));
    stage("Quaternion interpolation");
    Quaternion q0,q1,qmid;AngleQuaternion(QAngle(0,0,0),q0);AngleQuaternion(QAngle(0,90,0),q1);
    QuaternionSlerp(q0,q1,.5f,qmid);matrix3x4_t qm;QuaternionMatrix(qmid,qm);
    VectorTransform(input,qm,out);
    check("Quaternion midpoint",near(out.x,.70710678f)&&near(out.y,.70710678f)&&near(out.z,0.f));
    check("Quaternion unit norm",near(qmid.x*qmid.x+qmid.y*qmid.y+qmid.z*qmid.z+qmid.w*qmid.w,1.f));
    stage("Scalar and ARM compatibility trigonometry");
    float max_s=0,max_c=0;
    for(int i=-512;i<=512;++i){
        float angle=i*.025f,ss,sc,ns,nc;SinCos(angle,&ss,&sc);_SSE_SinCos(angle,&ns,&nc);
        if(!std::isfinite(ss)||!std::isfinite(sc)||!std::isfinite(ns)||!std::isfinite(nc)){max_s=max_c=INFINITY;break;}
        const float ref_s=static_cast<float>(std::sin(static_cast<double>(angle)));
        const float ref_c=static_cast<float>(std::cos(static_cast<double>(angle)));
        max_s=std::fmax(max_s,std::fmax(std::fabs(ss-ref_s),std::fabs(ns-ref_s)));
        max_c=std::fmax(max_c,std::fmax(std::fabs(sc-ref_c),std::fabs(nc-ref_c)));
    }
    std::fprintf(log_file,"trig_samples=1025 max_sin_error=%g max_cos_error=%g\n",double(max_s),double(max_c));
    check("Trigonometry sweep",max_s<=.00001f&&max_c<=.00001f);
    stage("Source four-lane SIMD");
    float aa[4]={1,4,9,16},bb[4]={2,-3,4,.5f},got[4]={};
    fltx4 av=LoadUnalignedSIMD(aa),bv=LoadUnalignedSIMD(bb);
    StoreUnalignedSIMD(got,AddSIMD(av,bv));bool ok=true;for(int i=0;i<4;++i)ok&=near(got[i],aa[i]+bb[i]);check("SIMD add",ok);
    StoreUnalignedSIMD(got,MulSIMD(av,bv));ok=true;for(int i=0;i<4;++i)ok&=near(got[i],aa[i]*bb[i]);check("SIMD multiply",ok);
    StoreUnalignedSIMD(got,SubSIMD(av,bv));ok=true;for(int i=0;i<4;++i)ok&=near(got[i],aa[i]-bb[i]);check("SIMD subtract",ok);
    StoreUnalignedSIMD(got,SqrtSIMD(av));ok=true;for(int i=0;i<4;++i)ok&=near(got[i],std::sqrt(aa[i]),.001f);check("SIMD square root",ok);
    StoreUnalignedSIMD(got,ReciprocalSqrtSIMD(av));ok=true;for(int i=0;i<4;++i)ok&=near(got[i],1.f/std::sqrt(aa[i]),.001f);check("SIMD reciprocal square root",ok);
    StoreUnalignedSIMD(got,Dot3SIMD(av,bv));check("SIMD dot3",near(got[0],26.f));
    stage("Repeated deterministic SIMD reference comparisons");
    unsigned mismatches=0;float max_error=0;start=armGetSystemTick();
    for(unsigned n=0;n<4096;++n){
        for(unsigned i=0;i<4;++i){aa[i]=float((n*17+i*13)%1000+1)/32.f;bb[i]=float((n*11+i*7)%129)/16.f-4.f;}
        av=LoadUnalignedSIMD(aa);bv=LoadUnalignedSIMD(bb);
        StoreUnalignedSIMD(got,AddSIMD(MulSIMD(av,bv),av));
        for(int i=0;i<4;++i){float ref=aa[i]*bb[i]+aa[i];if(!near(got[i],ref,.0001f))++mismatches;if(std::isfinite(got[i]))max_error=std::fmax(max_error,std::fabs(got[i]-ref));}
    }
    std::fprintf(log_file,"simd_lane_comparisons=16384 mismatches=%u max_error=%g diagnostic_ms=%.3f\n",mismatches,double(max_error),1000.0*(armGetSystemTick()-start)/armGetSystemTickFreq());
    check("SIMD deterministic sweep",mismatches==0);
}
}
int main(){
    consoleInit(nullptr);mkdir(ROOT,0777);
    log_file=std::fopen(ROOT "/mellifera-engine-math-runtime.log","w");
    if(log_file){std::fprintf(log_file,"revision=%s build=O0-diagnostic\n",XOF_REVISION);std::fflush(log_file);run();std::fprintf(log_file,"Checks: %u\nFailures: %u\n",checks,failures);std::fclose(log_file);}
    else{++failures;std::puts("FAIL: log open");}
    std::printf("Checks: %u Failures: %u\nPress + to exit.\n",checks,failures);
    padConfigureInput(1,HidNpadStyleSet_NpadStandard);PadState pad;padInitializeDefault(&pad);
    while(appletMainLoop()){padUpdate(&pad);if(padGetButtonsDown(&pad)&HidNpadButton_Plus)break;consoleUpdate(nullptr);}
    consoleExit(nullptr);return failures?1:0;
}
