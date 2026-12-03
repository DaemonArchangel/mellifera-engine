// First physical Switch test of actual linked Source VPhysics / IVP.
#include <switch.h>
#include <cstdio>
#include <cmath>
#include <sys/stat.h>
#include "tier1/interface.h"
#include "tier0/icommandline.h"
#include "mathlib/mathlib.h"
#include "vphysics_interface.h"
#ifndef XOF_REVISION
#define XOF_REVISION "unknown"
#endif
#define ROOT "sdmc:/switch/mellifera-engine-physics-runtime"
namespace {
FILE* log_file=nullptr;
unsigned checks=0, failures=0;
void stage(const char* n){
    std::fprintf(log_file,"BEGIN: %s\n",n);std::fflush(log_file);
    std::printf("BEGIN: %s\n",n);consoleUpdate(nullptr);
}
void check(const char* n,bool ok){
    ++checks;failures+=!ok;std::fprintf(log_file,"%s: %s\n",ok?"PASS":"FAIL",n);std::fflush(log_file);
    std::printf("%s: %s\n",ok?"PASS":"FAIL",n);consoleUpdate(nullptr);
}
bool near(float a,float b,float tol){return std::isfinite(a)&&std::fabs(a-b)<=tol;}
bool finite(const Vector& v){return std::isfinite(v.x)&&std::isfinite(v.y)&&std::isfinite(v.z);}
void sample(const char* label,unsigned step,IPhysicsEnvironment* env,IPhysicsObject* obj){
    Vector pos,vel;obj->GetPosition(&pos,nullptr);obj->GetVelocity(&vel,nullptr);
    std::fprintf(log_file,"%s step=%u t=%.6f pos=(%.6f,%.6f,%.6f) vel=(%.6f,%.6f,%.6f)\n",
        label,step,double(env->GetSimulationTime()),double(pos.x),double(pos.y),double(pos.z),
        double(vel.x),double(vel.y),double(vel.z));std::fflush(log_file);
}
objectparams_t params(const char* name){
    objectparams_t p={};p.mass=10.f;p.inertia=1.f;p.damping=0.f;p.rotdamping=0.f;
    p.rotInertiaLimit=.05f;p.pName=name;p.dragCoefficient=0.f;p.enableCollisions=true;return p;
}
bool configure(IPhysicsEnvironment* env){
    env->SetGravity(Vector(0,0,-600.f));env->SetSimulationTimestep(1.f/60.f);
    Vector gravity;env->GetGravity(&gravity);
    bool ok=near(gravity.x,0,.01f)&&near(gravity.y,0,.01f)&&near(gravity.z,-600,.01f);
    check("Gravity round trip",ok);
    bool dt=near(env->GetSimulationTimestep(),1.f/60.f,.00001f);
    check("Simulation timestep round trip",dt);return ok&&dt;
}
void freefall(IPhysics* physics,int material){
    stage("Free-fall environment create");
    auto* env=physics->CreateEnvironment();check("Free-fall environment",env!=nullptr);if(!env)return;
    check("Environment registry",physics->GetActiveEnvironmentByIndex(0)==env);
    if(configure(env)){
        stage("Free-fall sphere create");
        auto p=params("mellifera_freefall");
        auto* ball=env->CreateSphereObject(4.f,material,Vector(0,0,256),QAngle(0,0,0),&p,false);
        check("Dynamic sphere created",ball!=nullptr);
        if(ball){
            check("Sphere mass and radius",!ball->IsStatic()&&near(ball->GetMass(),10.f,.01f)&&near(ball->GetSphereRadius(),4.f,.01f));
            Vector initial;ball->GetPosition(&initial,nullptr);
            check("Initial sphere position",near(initial.x,0,.01f)&&near(initial.y,0,.01f)&&near(initial.z,256,.01f));
            ball->EnableGravity(true);ball->Wake();
            const float start=env->GetSimulationTime(),dt=env->GetSimulationTimestep();
            bool valid=true;const auto ticks=armGetSystemTick();
            stage("Free-fall first step");
            for(unsigned i=1;i<=30;++i){
                env->Simulate(dt);
                Vector pos,vel;ball->GetPosition(&pos,nullptr);ball->GetVelocity(&vel,nullptr);
                valid&=finite(pos)&&finite(vel)&&std::isfinite(env->GetSimulationTime());
                if(i==1||i%10==0)sample("fall",i,env,ball);
                if(!valid)break;
            }
            const double ms=1000.0*(armGetSystemTick()-ticks)/armGetSystemTickFreq();
            Vector pos,vel;ball->GetPosition(&pos,nullptr);ball->GetVelocity(&vel,nullptr);
            std::fprintf(log_file,"fall_elapsed_sim=%.6f diagnostic_wall_ms=%.3f\n",double(env->GetSimulationTime()-start),ms);
            check("Free-fall finite state",valid);
            check("Simulation clock advanced",near(env->GetSimulationTime()-start,.5f,.05f));
            // Broad first-pass tolerance for IVP interpolation / discrete integration.
            check("Gravity produces expected displacement",near(pos.z,181.f,12.f));
            check("Gravity produces expected velocity",near(vel.z,-300.f,25.f));
            check("No lateral drift",near(pos.x,0,.05f)&&near(pos.y,0,.05f)&&near(vel.x,0,.1f)&&near(vel.y,0,.1f));
            stage("Destroy free-fall sphere");env->DestroyObject(ball);env->CleanupDeleteList();
            int count=-1;env->GetObjectList(&count);check("Free-fall object removed",count==0);
        }
    }
    stage("Destroy free-fall environment");physics->DestroyEnvironment(env);
    check("Free-fall environment removed",physics->GetActiveEnvironmentByIndex(0)==nullptr);
}
void collision_test(IPhysics* physics,IPhysicsCollision* collision,int material){
    stage("Generate static floor collision geometry");
    auto* shape=collision->BBoxToCollide(Vector(-128,-128,-8),Vector(128,128,0));
    check("Floor collision shape",shape!=nullptr);if(!shape)return;
    Vector lo,hi;collision->CollideGetAABB(&lo,&hi,shape,Vector(0,0,0),QAngle(0,0,0));
    std::fprintf(log_file,"floor_aabb=(%.4f,%.4f,%.4f)-(%.4f,%.4f,%.4f)\n",double(lo.x),double(lo.y),double(lo.z),double(hi.x),double(hi.y),double(hi.z));
    check("Floor collision bounds",finite(lo)&&finite(hi)&&near(lo.x,-128,1)&&near(lo.y,-128,1)&&near(lo.z,-8,1)&&near(hi.x,128,1)&&near(hi.y,128,1)&&near(hi.z,0,1));
    stage("Collision environment create");
    auto* env=physics->CreateEnvironment();check("Collision environment",env!=nullptr);
    if(env){
        if(configure(env)){
            stage("Create static floor");auto fp=params("mellifera_floor");fp.volume=256.f*256.f*8.f;
            auto* floor=env->CreatePolyObjectStatic(shape,material,Vector(0,0,0),QAngle(0,0,0),&fp);
            check("Static floor object",floor&&floor->IsStatic());
            if(floor){
                stage("Create colliding sphere");auto bp=params("mellifera_drop");
                auto* ball=env->CreateSphereObject(4.f,material,Vector(0,0,64),QAngle(0,0,0),&bp,false);
                check("Collision sphere created",ball!=nullptr);
                if(ball){
                    ball->EnableGravity(true);ball->Wake();bool valid=true;float min_z=64.f;
                    const float dt=env->GetSimulationTimestep();const auto ticks=armGetSystemTick();
                    stage("Simulate floor impact and settling");
                    for(unsigned i=1;i<=180;++i){
                        env->Simulate(dt);Vector pos,vel;ball->GetPosition(&pos,nullptr);ball->GetVelocity(&vel,nullptr);
                        valid&=finite(pos)&&finite(vel)&&std::isfinite(env->GetSimulationTime());
                        if(valid)min_z=std::fmin(min_z,pos.z);
                        if(i==1||i%15==0)sample("contact",i,env,ball);
                        if(!valid)break;
                    }
                    Vector pos,vel,fp_actual;ball->GetPosition(&pos,nullptr);ball->GetVelocity(&vel,nullptr);floor->GetPosition(&fp_actual,nullptr);
                    std::fprintf(log_file,"contact_min_z=%.6f diagnostic_wall_ms=%.3f\n",double(min_z),1000.0*(armGetSystemTick()-ticks)/armGetSystemTickFreq());
                    check("Collision simulation finite",valid);
                    check("Sphere fell and did not tunnel through floor",valid&&min_z<16.f&&min_z>0.f);
                    check("Sphere rests near floor",near(pos.z,4.f,2.f)&&near(vel.z,0.f,12.f));
                    check("Static floor remained stationary",finite(fp_actual)&&near(fp_actual.x,0,.05f)&&near(fp_actual.y,0,.05f)&&near(fp_actual.z,0,.05f));
                    stage("Destroy collision sphere");env->DestroyObject(ball);env->CleanupDeleteList();
                }
                stage("Destroy static floor");env->DestroyObject(floor);env->CleanupDeleteList();
            }
            int count=-1;env->GetObjectList(&count);check("Collision objects removed",count==0);
        }
        stage("Destroy collision environment");physics->DestroyEnvironment(env);check("Collision environment removed",physics->GetActiveEnvironmentByIndex(0)==nullptr);
    }
    stage("Release floor collision shape");collision->DestroyCollide(shape);check("Collision shape release returned",true);
}
void run(){
    stage("Command line and MathLib");CommandLine()->CreateCmdLine("mellifera-engine-physics-runtime");MathLib_Init(2.2f,2.2f,0.f,2,false,false,false,false);
    stage("Source physics factories");auto factory=Sys_GetFactoryThis();check("Local factory",factory!=nullptr);if(!factory)return;
    int rc=-1;auto* physics=static_cast<IPhysics*>(factory(VPHYSICS_INTERFACE_VERSION,&rc));check("VPhysics031",physics&&rc==IFACE_OK);
    rc=-1;auto* collision=static_cast<IPhysicsCollision*>(factory(VPHYSICS_COLLISION_INTERFACE_VERSION,&rc));check("VPhysicsCollision007",collision&&rc==IFACE_OK);
    rc=-1;auto* surfaces=static_cast<IPhysicsSurfaceProps*>(factory(VPHYSICS_SURFACEPROPS_INTERFACE_VERSION,&rc));check("VPhysicsSurfaceProps001",surfaces&&rc==IFACE_OK);
    if(!physics||!collision||!surfaces||failures)return;
    stage("Physics Connect");bool connected=physics->Connect(factory);check("Physics Connect",connected);if(!connected)return;
    stage("Physics Init");bool init=physics->Init()==INIT_OK;check("Physics Init",init);
    if(init){
        stage("Parse generated default surface");
        surfaces->ParseSurfaceData("mellifera_synthetic_surface.txt","default { density 1000 friction 0.8 elasticity 0.0 }\n");
        int material=surfaces->GetSurfaceIndex("default");check("Default surface registered",material>=0);
        if(material>=0){
            float density=0,thickness=0,friction=0,elasticity=0;surfaces->GetPhysicsProperties(material,&density,&thickness,&friction,&elasticity);
            check("Surface physics properties",near(density,1000,.1f)&&near(friction,.8f,.001f)&&near(elasticity,0,.001f));
            freefall(physics,material);
            collision_test(physics,collision,material);
        }
        stage("Physics Shutdown");physics->Shutdown();check("Physics Shutdown returned",true);
    }
    stage("Physics Disconnect");physics->Disconnect();check("Physics Disconnect returned",true);
}
}
int main(){
    consoleInit(nullptr);mkdir(ROOT,0777);
    log_file=std::fopen(ROOT "/mellifera-engine-physics-runtime.log","w");
    if(log_file){std::fprintf(log_file,"revision=%s build=O0-diagnostic\n",XOF_REVISION);std::fflush(log_file);run();std::fprintf(log_file,"Checks: %u\nFailures: %u\n",checks,failures);std::fclose(log_file);}
    else{++failures;std::puts("FAIL: log open");}
    std::printf("Checks: %u Failures: %u\nPress + to exit.\n",checks,failures);
    padConfigureInput(1,HidNpadStyleSet_NpadStandard);PadState pad;padInitializeDefault(&pad);
    while(appletMainLoop()){padUpdate(&pad);if(padGetButtonsDown(&pad)&HidNpadButton_Plus)break;consoleUpdate(nullptr);}
    consoleExit(nullptr);return failures?1:0;
}
