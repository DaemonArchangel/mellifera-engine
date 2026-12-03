// Real math library linkage diagnostic. Not executed on the hosted runner.
#include "mathlib/mathlib.h"
#include "mathlib/vector.h"
#include <cmath>
int main(){
    MathLib_Init(2.2f,2.2f,0.0f,2,false,false,false,false);
    Vector v(3,4,0);
    float length=VectorNormalize(v);
    matrix3x4_t m;
    AngleMatrix(QAngle(0,90,0),Vector(10,20,30),m);
    Vector out;
    VectorTransform(Vector(1,0,0),m,out);
    Quaternion q0,q1,qmid;
    AngleQuaternion(QAngle(0,0,0),q0);
    AngleQuaternion(QAngle(0,90,0),q1);
    QuaternionSlerp(q0,q1,0.5f,qmid);
    matrix3x4_t qm;
    QuaternionMatrix(qmid,qm);
    return std::fabs(length-5.f)<0.001f && std::fabs(v.x-0.6f)<0.001f &&
        std::fabs(out.x-10.f)<0.001f && std::fabs(out.y-21.f)<0.001f &&
        std::fabs(out.z-30.f)<0.001f && std::fabs(qm[0][0]-0.70710678f)<0.001f ? 0:1;
}
