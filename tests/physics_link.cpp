// Link actual Source physics factory and simulation interfaces. Not executed in CI.
#include "tier1/interface.h"
#include "mathlib/mathlib.h"
#include "vphysics_interface.h"
#include <cmath>

int main(){
    MathLib_Init(2.2f,2.2f,0.0f,2,false,false,false,false);
    auto factory=Sys_GetFactoryThis();
    if(!factory)return 1;
    int rc=-1;
    auto* physics=static_cast<IPhysics*>(factory(VPHYSICS_INTERFACE_VERSION,&rc));
    if(!physics||rc!=IFACE_OK)return 2;
    auto* collision=static_cast<IPhysicsCollision*>(factory(VPHYSICS_COLLISION_INTERFACE_VERSION,&rc));
    if(!collision||rc!=IFACE_OK)return 3;
    auto* surfaces=static_cast<IPhysicsSurfaceProps*>(factory(VPHYSICS_SURFACEPROPS_INTERFACE_VERSION,&rc));
    if(!surfaces||rc!=IFACE_OK)return 4;
    if(!physics->Connect(factory))return 5;
    if(physics->Init()!=INIT_OK){physics->Disconnect();return 6;}
    auto* env=physics->CreateEnvironment();
    if(!env){physics->Shutdown();physics->Disconnect();return 7;}
    env->SetGravity(Vector(0,0,-600));
    Vector gravity;env->GetGravity(&gravity);
    const bool ok=std::fabs(gravity.z+600.f)<.01f;
    physics->DestroyEnvironment(env);
    physics->Shutdown();physics->Disconnect();
    return ok?0:8;
}
