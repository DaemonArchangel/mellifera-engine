// Selected only for the Horizon implementation of Tier0 threadtools.cpp.
// Match the declarations in threadtools.h, particularly int32 (not LP64 long).
int32 ThreadInterlockedIncrement(int32 volatile* p) { return xof::atomics::increment(p); }
int32 ThreadInterlockedDecrement(int32 volatile* p) { return xof::atomics::decrement(p); }
int32 ThreadInterlockedExchange(int32 volatile* p,int32 v) { return xof::atomics::exchange(p,v); }
int32 ThreadInterlockedExchangeAdd(int32 volatile* p,int32 v) { return xof::atomics::fetch_add(p,v); }
int32 ThreadInterlockedCompareExchange(int32 volatile* p,int32 v,int32 expected) { return xof::atomics::compare_exchange(p,v,expected); }
bool ThreadInterlockedAssignIf(int32 volatile* p,int32 v,int32 expected) { return xof::atomics::assign_if(p,v,expected); }
void* ThreadInterlockedExchangePointer(void* volatile* p,void* v) { return xof::atomics::exchange(p,v); }
void* ThreadInterlockedCompareExchangePointer(void* volatile* p,void* v,void* expected) { return xof::atomics::compare_exchange(p,v,expected); }
bool ThreadInterlockedAssignPointerIf(void* volatile* p,void* v,void* expected) { return xof::atomics::assign_if(p,v,expected); }
int64 ThreadInterlockedCompareExchange64(int64 volatile* p,int64 v,int64 expected) { return xof::atomics::compare_exchange(p,v,expected); }
bool ThreadInterlockedAssignIf64(int64 volatile* p,int64 v,int64 expected) { return xof::atomics::assign_if(p,v,expected); }
