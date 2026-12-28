#!/bin/bash
set -euo pipefail
t=$(mktemp -d)
src=crates/horizon-client/src/game/visuals/instruments.rs
sed -n '/^fn heart_slots(/,/^pub(super) fn hearts(/{ /^pub(super) fn hearts(/!p; }' "$src" > "$t/health.rs"
cat >> "$t/health.rs" <<'TEST'
fn row(a:f32,m:f32,b:f32) -> Vec<usize> {
    let (red,n,gold)=heart_slots(a,m,b).unwrap();
    (0..n+gold.div_ceil(2)).map(|i|heart_index(i,red,n,gold)).collect()
}
#[test]fn integer_fractional_and_bonus(){
    assert_eq!(row(20.,20.,0.),vec![1;10]);
    assert_eq!(row(18.01,20.,3.),vec![1,1,1,1,1,1,1,1,1,2,3,4]);
    assert_eq!(row(3.,6.,4.),vec![1,2,0,3,3]);
    assert_eq!(row(0.,3.,0.),vec![0,0]);
    assert_eq!(row(3.,3.,1.),vec![1,2,4]);
}
#[test]fn unknown_or_invalid(){
    assert!(heart_slots(f32::NAN,1.,1.).is_none());
    assert!(heart_slots(1.,0.,1.).is_none());
    assert_eq!(row(2.,2.,f32::NAN),vec![1]);
    assert_eq!(row(1.,2.,-5.),vec![2]);
}
TEST
rustc --edition 2024 --test "$t/health.rs" -o "$t/check"
"$t/check"
