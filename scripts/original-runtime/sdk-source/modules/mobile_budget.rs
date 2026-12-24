//! Wasmi's resumable fuel quantum plus monotonic wall-time guard.
//! Host errors are terminal, never "resumed" with forged results.
use std::time::{Duration, Instant};
use wasmi::{AsContextMut, Error, Func, ResumableCall, StoreContextMut, TypedFunc,
            TypedResumableCall, Val, WasmParams, WasmResults};

const QUANTUM: u64 = 65_536;
const MAX_ATOMIC_COST: u64 = 1_048_576;
/// Generic finite ceiling for the official default 100ms wall-clock hook.
/// Never change the monotonic deadline, quantum, atomic, memory or depth limits.
pub(crate) const STANDARD_HOOK_FUEL: u64 = 135_000_000;

/// A Budget belongs to one top-level execution and one Store, including all
/// synchronously nested SDK calls. `remaining` counts fuel not in the live
/// grant; Wasmi itself deducts consumed fuel from that grant. Never maintain
/// per-frame grants: nested calls use the same Store's fuel counter.
pub struct Budget {
    deadline: Instant,
    remaining: u64,
    issued: Option<u64>,
    stopped: bool,
}
impl Budget {
    pub fn new(time: Duration, fuel: u64) -> Self {
        Self { deadline: Instant::now()+time, remaining:fuel, issued:None, stopped:false }
    }
    pub fn check(&self) -> Result<(),Error> {
        if self.stopped { return Err(Error::new("WASM group stopped")); }
        if Instant::now() >= self.deadline { return Err(Error::new("WASM monotonic deadline")); }
        Ok(())
    }
    pub fn stop(&mut self) {self.stopped=true;}
    fn replacement(&self,live:u64,required:u64)->Result<(u64,u64),Error>{
        self.check()?;
        // Bound each grant and the minimum fuel for a single operation. Even
        // unused fuel from a large operation cannot create an oversized grant.
        if required>MAX_ATOMIC_COST { return Err(Error::new("WASM operation exceeds bounded fuel quantum")); }
        let available=match self.issued {
            // A *new* outer budget has no outstanding grant. Ignore any
            // leftover Store fuel from the previous load/export budget.
            None=>self.remaining,
            Some(issued) if live<=issued=>self.remaining.checked_add(live)
                .ok_or_else(||Error::new("WASM cumulative fuel ledger overflow"))?,
            Some(_)=>return Err(Error::new("WASM fuel counter exceeds live grant")),
        };
        let amount=available.min(QUANTUM.max(required));
        if amount==0||amount<required{return Err(Error::new("WASM cumulative fuel exhausted"));}
        Ok((amount,available-amount))
    }
}
pub trait Clocked { fn budget(&mut self)-> &mut Budget; }
fn charge<T:Clocked>(store:&mut StoreContextMut<'_,T>,required:u64)->Result<(),Error>{
    let live=store.get_fuel()?;
    let (n, remaining)=store.data_mut().budget().replacement(live,required)?;
    // Commit only after Wasmi installs the replacement. The old grant's
    // remainder is reclaimed exactly once, including nested callbacks and
    // resumptions after out-of-fuel (whose failed deduction leaves fuel intact).
    store.set_fuel(n)?;
    let budget=store.data_mut().budget();
    budget.remaining=remaining;
    budget.issued=Some(n);
    Ok(())
}
pub fn typed<T:Clocked,P:WasmParams,R:WasmResults>(
    mut store:impl AsContextMut<Data=T>, func:TypedFunc<P,R>, params:P
)->Result<R,Error>{
    let mut store=store.as_context_mut();charge(&mut store,1)?;
    let mut flow=func.call_resumable(&mut store,params)?;
    loop {
        match flow {
            TypedResumableCall::Finished(v)=>{store.data_mut().budget().check()?;return Ok(v);}
            TypedResumableCall::HostTrap(trap)=>return Err(Error::new(trap.host_error().to_string())),
            TypedResumableCall::OutOfFuel(next)=>{
                charge(&mut store,next.required_fuel())?;
                flow=next.resume(&mut store)?;
            }
        }
    }
}
pub fn dynamic<T:Clocked>(
    mut store:impl AsContextMut<Data=T>,func:Func,args:&[Val],out:&mut[Val]
)->Result<(),Error>{
    let mut store=store.as_context_mut();charge(&mut store,1)?;
    let mut flow=func.call_resumable(&mut store,args,out)?;
    loop {
        match flow {
            ResumableCall::Finished=>{store.data_mut().budget().check()?;return Ok(());}
            ResumableCall::HostTrap(trap)=>return Err(trap.into_host_error()),
            ResumableCall::OutOfFuel(next)=>{
                charge(&mut store,next.required_fuel())?;
                flow=next.resume(&mut store,out)?;
            }
        }
    }
}
