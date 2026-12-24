use {std::{hint::black_box,time::Instant,sync::Arc}, chunk::{Chunk,Section},paletted::{PalettedContainer,Strategy},fast_hash::FxHashMap};
type World=FxHashMap<(i32,i32),Arc<Chunk>>;
fn rng(s:&mut u64)->u64{*s^=*s<<13;*s^=*s>>7;*s^=*s<<17;*s}
fn world(kind:u32)->World{
    let mut w=World::default(); let mut seed=42;
    for z in -8i32..=8 {for x in -8i32..=8{
        if kind==2 && (x+3*z).rem_euclid(5)==0 {continue}
        if kind==3 {continue}
        let min_y= if (x,z)==(0,0){-32}else{-64};
        let sections=(0..24).map(|k|{
            let id=match kind {0=>7, 1=>(x+z+k).rem_euclid(4) as u32, _=>5};
            let mut p=PalettedContainer::new(Strategy::biomes(12),id);
            if kind==2 || kind==4 {for i in 0..64 {p.set(i,(rng(&mut seed)%if kind==4 {64}else{7}) as u32);}}
            Arc::new(Section{biomes:p})
        }).collect();w.insert((x,z),Arc::new(Chunk{sections,min_y}));
    }}w
}
fn frames()->Vec<[f64;3]> {
    let mut s=31;
    let mut out=vec![[0.,0.,0.],[-0.001,63.,-16.001],[-16.,-64.,16.],[30_000_000.,0.,-30_000_000.]];
    for x in -24..25 {for z in -24..25{out.push([x as f64,60.125+f64::from(x),z as f64]);}}
    for _ in 0..3000{out.push(std::array::from_fn(|i| (rng(&mut s)%if i==1{18000}else{8333})as f64*0.03125-120.0));}out
}
fn original(w:&World,p:[f64;3])->Vec<(u16,f64)>{
    biome::gaussian_weights(p,|x,y,z|w.get(&(x>>2,z>>2)).map_or(0,|c|c.biome(4*x,4*y,4*z)))
}
fn next(w:&World,p:[f64;3])->frame_biome::FrameBiomes{
    frame_biome::sample(p,0,|x,z|w.get(&(x,z)).map(AsRef::as_ref))
}
fn color(id:u16,ch:u32)->[f32;3]{
    std::array::from_fn(|i|(((u32::from(id)*41+(17+ch)*(i as u32)+ch*47)&255)as f32)/255.0)
}
fn oldrgb(w:&World,p:[f64;3])->[[u32;3];3]{
    let b=original(w,p);
    std::array::from_fn(|n|biome::blend_rgb(&b,|id|color(id,n as u32)).map(f32::to_bits))
}
fn newrgb(w:&World,p:[f64;3])->[[u32;3];3]{
    let b=next(w,p);
    std::array::from_fn(|n|b.blend(|id|color(id,n as u32)).map(f32::to_bits))
}
type Rows=[u16;256];
fn volume(mut open:impl FnMut(i32,i32,i32)->bool)->Rows{
    std::array::from_fn(|r| (0..16).fold(0,|m,x|m|(u16::from(open(x,(r>>4)as i32,(r&15)as i32))<<x)))
}
fn patterns()->Vec<(&'static str,Rows)>{
    let mut list=vec![("air",volume(|_,_,_|true)),("solid",volume(|_,_,_|false)),("flat",volume(|_,y,_|y>=8)),
    ("slope",volume(|x,y,z| y>=2+(x+z)/3)),
    ("wall",volume(|x,_,_| x!=8)),("cavity",volume(|x,y,z|[x,y,z].iter().all(|n|(2..14).contains(n)))),
    ("checker",volume(|x,y,z|(x+y+z)%2==0)),("tunnel",volume(|x,y,z|[x,y,z].iter().filter(|n| **n==8).count()>=2))];
    for (name,c) in [("dense",5),("medium",48),("open",97)]{let mut seed=859;list.push((name,volume(|_,_,_|rng(&mut seed)%100<c)));}
    list
}
fn flood_oracle(rows:&Rows)->u64{
    let mut seen=[false;4096];let mut out=0;let mut stack=Vec::new();
    for i in 0..4096{if seen[i]||rows[i>>4]>>(i&15)&1==0 {continue}
        seen[i]=true;stack.push(i);let mut faces=0u64;
        while let Some(c)=stack.pop(){let x=c&15;let z=c>>4&15;let y=c>>8;
        for (f,coord,max,offset) in [(0,y,0,-256),(1,y,15,256),(2,z,0,-16),(3,z,15,16),(4,x,0,-1),(5,x,15,1)]{
            if coord==max{faces|=1<<f;} else{let n=c.wrapping_add_signed(offset);if !seen[n]&&rows[n>>4]>>(n&15)&1!=0 {seen[n]=true;stack.push(n);}}}}
        for f in 0..6{if faces>>f&1!=0{out|=faces<<(f*6);}}
    }out
}
fn timed<T>(n:usize,f:&impl Fn(usize)->T)->f64{
    let t=Instant::now();
    for i in 0..n{black_box(f(black_box(i)));}t.elapsed().as_nanos() as f64/n as f64
}
fn compare<T>(name:&str,n:usize,a:impl Fn(usize)->T,b:impl Fn(usize)->T){
    timed(n/4,&a);timed(n/4,&b);
    let mut old=Vec::new();let mut new=Vec::new();let mut ratio=Vec::new();
    for rep in 0..13 {let (x,y)=if rep%2==0{(timed(n,&a),timed(n,&b))}else{let y=timed(n,&b);(timed(n,&a),y)};old.push(x);new.push(y);ratio.push(x/y);}
    for v in [&mut old,&mut new,&mut ratio]{v.sort_by(f64::total_cmp);}
    println!("{name},{:.1},{:.1},{:.2},{:.2},{:.2}",old[6],new[6],ratio[6],ratio[2],ratio[10]);
}
fn main(){
    let only=std::env::args().any(|a|a=="--correctness-only");
    println!("case,base_ns,candidate_ns,paired_speedup,p20_speedup,p80_speedup");
    let positions=frames();
    for (k,name) in ["uniform","column_boundary","paletted_missing","missing","diverse"].iter().enumerate(){
        let w=world(k as u32);
        for &p in &positions {
            let b=original(&w,p);let mut reads=0;
            let v=frame_biome::sample(p,0,|x,z|{reads+=1; w.get(&(x,z)).map(AsRef::as_ref)});
            assert!((1..=9).contains(&reads));
            match v {
                frame_biome::FrameBiomes::Uniform(id)=>{assert_eq!(b.len(),1);assert_eq!(b[0].0,id);}
                frame_biome::FrameBiomes::Mixed(x)=>{assert_eq!(b.len(),x.len());for ((a,s),(b,t)) in x.iter().zip(&b){assert_eq!(a,b);assert_eq!(s.to_bits(),t.to_bits());}}
            }
            assert_eq!(oldrgb(&w,p),newrgb(&w,p));
        }
        // A far-outside camera uses the baseline path; NaN weights and zero-weight
        // biome entries must not create visible data that did not exist before.
        for p in [[30_000_017.0,64.0,0.0],[-45_000_000.0,-512.5,1024.0],
                  [0.0,f64::NAN,0.0],[f64::NAN,64.0,f64::NAN]] {
            assert_eq!(oldrgb(&w,p),newrgb(&w,p));
        }
        // Tight gameplay route within loaded data for timings (correctness above tests world edges).
        let route=&positions[4..2405];
        if !only{compare(&format!("frame_{name}"),3000,|i|oldrgb(black_box(&w),route[i%route.len()]),|i|newrgb(black_box(&w),route[i%route.len()]));}
    }
    let test=|r:&Rows| {let a=oldmesh::visibility_rows(r);let b=newmesh::visibility_rows(r);assert_eq!(a,b);assert_eq!(b,flood_oracle(r));};
    for (name,r) in patterns(){test(&r);if !only{compare(&format!("visibility_{name}"),300,|_|oldmesh::visibility_rows(black_box(&r)),|_|newmesh::visibility_rows(black_box(&r)));}}
    for m in 0..256{test(&volume(|x,y,z|m&(1<<((x>>3)|((z>>3)<<1)|((y>>3)<<2)))!=0));}
    let mut s=0xc122fa092c;
    for n in 0..1600{let c=n%101;test(&volume(|_,_,_|rng(&mut s)%101<c));}
    println!("PASS: {} camera samples across five worlds; bit-exact RGB & mixed biome weights, at most 9 map probes; {} section masks vs both old code and independent cell BFS",positions.len()*5,11+256+1600);
}
