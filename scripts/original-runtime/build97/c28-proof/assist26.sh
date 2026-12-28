#!/bin/bash
set -euo pipefail
src=crates/horizon-client/src/game/visuals/assist.rs
temp=$(mktemp -d)
{ sed -n '/^struct Flight {/,/^}/p; /^pub(super) fn place_ms/,/^}/p; /^impl Flight {/,/^}/p' "$src" |sed -e 's/pub(super) fn/fn/g' -e 's/^struct Flight/#[derive(Default)] struct Flight/'
cat <<'RS'
#[test] fn retained_default_and_no_added_wait() {
 assert_eq!(place_ms(0.),0);
 assert_eq!(place_ms(1./9.),100);
 assert_eq!(place_ms(1.),500);
 assert!((0..1000).all(|i|place_ms(i as f32/1000.)<=place_ms((i+1) as f32/1000.)));
}
#[test] fn grant_and_existing_flight(){
 let mut f=Flight::default();
 for _ in 0..10 {assert!(!f.sample(true,true,false,0));}
 for _ in 0..10 {assert!(!f.sample(false,true,false,0));}
 for _ in 0..3 {assert!(!f.sample(true,false,false,1));}
 assert_eq!((0..4).map(|_|f.sample(true,false,false,0)).collect::<Vec<_>>(),vec![false,true,false,true]);
 assert!(!f.sample(true,true,false,0));
 assert_eq!((0..4).map(|_|f.sample(false,true,false,0)).collect::<Vec<_>>(),vec![false,true,false,true]);
 assert!(!f.sample(false,false,false,0));
}
#[test] fn no_retry_after_manual_or_rejection(){
 for manual in [true,false] {
  let mut f=Flight::default();
  let pulses=(0..200).filter(|&i|f.sample(true,false,i==0&&manual,0)).count();
  assert_eq!(pulses,if manual {0}else{2});
 }
}
RS
} >"$temp/pulse.rs"
rustc --edition=2024 --test "$temp/pulse.rs" -o "$temp/probe"
"$temp/probe"
