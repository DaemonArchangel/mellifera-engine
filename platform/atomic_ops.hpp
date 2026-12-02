#pragma once
namespace xof {
namespace atomics {
// Full ordering is intentional for the initial ARM64 correctness baseline.
template<class T> inline T increment(volatile T* p) { return __atomic_add_fetch(p,T(1),__ATOMIC_SEQ_CST); }
template<class T> inline T decrement(volatile T* p) { return __atomic_sub_fetch(p,T(1),__ATOMIC_SEQ_CST); }
template<class T> inline T exchange(volatile T* p,T v) { return __atomic_exchange_n(p,v,__ATOMIC_SEQ_CST); }
template<class T> inline T fetch_add(volatile T* p,T v) { return __atomic_fetch_add(p,v,__ATOMIC_SEQ_CST); }
template<class T> inline T compare_exchange(volatile T* p,T v,T expected) {
    __atomic_compare_exchange_n(p,&expected,v,false,__ATOMIC_SEQ_CST,__ATOMIC_SEQ_CST);
    return expected;
}
template<class T> inline bool assign_if(volatile T* p,T v,T expected) {
    return __atomic_compare_exchange_n(p,&expected,v,false,__ATOMIC_SEQ_CST,__ATOMIC_SEQ_CST);
}
}
}
