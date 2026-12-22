// Mock bindings only. No HTTP leaves this Node process.
import assert from 'node:assert/strict';
import worker from '../experiments/assistant-worker-preview.mjs';
let nAI=0, allowed=true, diagnostics=true, throwModel=false, overrides;
let response;
let seen;
const env={
 ASSISTANT_ENABLED:"true",
 get ASSISTANT_PREVIEW_DIAGNOSTICS(){return diagnostics ? "true" : "false"},
 RATE:{limit:async()=>({success:allowed})},
 AI:{run:async(_,q)=>{
   nAI++; seen=q;
   if(throwModel) throw Error("Provider detail that must stay private");
   return overrides ?? {response};
 }}
};
const step=(id,value,proof)=>({kind:"capability",id,value,proof});
const plan=(...steps)=>({kind:"plan",steps});
const request=(phrase)=>({version:3,consent:true,phrase});
async function call(input,{route="/v3/assistant",method="POST",header=true}={}){
 const req=new Request("https://example.invalid"+route,{method,headers:{"Content-Type":"application/json","CF-Connecting-IP":"test",
    ...(header?{"X-Horizon-Preview-Diagnostics":"1"}:{})},...(method==="POST"?{body:JSON.stringify(input)}:{})});
 return worker.fetch(req,env);
}
async function expect(phrase,body,{status=200,stage="plan",out=body}={}){
 response=body;
 const before=nAI,r=await call(request(phrase));
 assert.equal(r.status,status,phrase);
 assert.equal(r.headers.get("X-Horizon-Assistant-Stage"),stage,phrase);
 assert.equal(nAI,before+1,phrase);
 assert.equal(seen.messages.at(-1).content,phrase);
 if(status===200) assert.deepEqual(await r.json(),out);
 else assert.deepEqual(await r.json(),{kind:"fallback",reason:"invalid_model"});
}
const failingLive="убери режим promotion а потом вруби гироскоп";
const two=[step("fps","60","убери режим promotion"),step("gyro","on","вруби гироскоп")];
await expect(failingLive,plan(...two));
assert.match(seen.messages[0].content,/не переводи/i);
assert.notEqual(seen.messages[0].content.includes(failingLive),true);
assert.equal(seen.response_format.type,"json_object");
await expect(failingLive,plan(step("fps","60","«Убери режим PROMOTION,»"),step("gyro","on","а   потом вруби гироскоп!")),{out:plan(...two)});
await expect(failingLive,plan(step("fps","60","убери режим promotion а потом"),step("gyro","on","вруби гироскоп")),{out:plan(...two)});
await expect("включи гироскоп",plan(step("gyro","on","включи гироскоп")));
await expect("поставь 60 fps затем включи гироскоп",plan(step("fps","60","поставь 60 fps"),step("gyro","on","включи гироскоп")));
await expect("пожалуйста выруби promotion 120 fps и переключи рендер на 65 процентов",
  plan(step("fps","60","пожалуйста выруби promotion 120 fps"),step("render","65","переключи рендер на 65 процентов")));
await expect("сначала отключай hud после этого откройте управление",
  plan(step("hud","off","сначала отключай hud"),step("controls","open","откройте управление")),
  {out:plan(step("hud","off","отключай hud"),step("controls","open","откройте управление"))});
await expect("давай играть затем открой админ панель если у меня есть доступ",
  plan(step("play","start","давай играть"),step("admin","open","открой админ панель если у меня есть доступ")));
await expect("можешь включить гироскоп",plan(step("gyro","on","можешь включить гироскоп")));
await expect("поменяй рендер на 75 процентов",plan(step("render","75","поменяй рендер на 75 процентов")));
assert.equal(seen.max_completion_tokens,768);
const help = {kind:"answer",text:"Гироскоп поворачивает камеру, когда ты наклоняешь телефон."};
await expect("а зачем нужен гироскоп ?",help,{stage:"answer"});
assert.match(seen.messages[0].content,/не запускает действия/);
assert.equal(seen.max_completion_tokens,256);
await expect("что такое гироскоп а подробнее ?",help,{stage:"answer"});
await expect("привет",{kind:"answer",text:"Привет! Могу объяснить настройки лаунчера."},{stage:"answer"});
await expect("поменяй рендер",{kind:"clarify",text:"Какой масштаб рендера выбрать?"},{stage:"clarify"});
await expect("включи promotion нет точнее выключи promotion",{kind:"clarify",text:"Уточни, оставить лимит 60 или 120 FPS?"},{stage:"clarify"});
console.log("PASS exact reported inputs, normal help, one-turn question, clarification, natural verbs, quote formatting, one inference");

for(const [phrase,out,stage] of [
 [failingLive,plan(two[1],two[0]),"evidence"],
 [failingLive,plan(two[0]),"coverage"],
 [failingLive,plan(step("fps","120",two[0].proof),two[1]),"meaning"],
 [failingLive,plan(step("fps","60","выключи promotion"),two[1]),"evidence"],
 [failingLive,plan(step("fps","60",failingLive)),"meaning"],
 [failingLive,plan({...two[0],value:60},two[1]),"capability"],
 [failingLive,plan({...two[0],role:"owner"},two[1]),"capability"],
 ["включи гироскоп затем",plan(step("gyro","on","включи гироскоп затем")),"coverage"],
 ["не включи гироскоп",plan(step("gyro","on","не включи гироскоп")),"read_only"],
 ["включи гироскоп ?",plan(step("gyro","on","включи гироскоп")),"read_only"],
 ["включи promotion нет точнее выключи promotion",plan(step("fps","60","выключи promotion")),"read_only"],
 ["включи гироскоп после включи promotion",plan(step("gyro","on","включи гироскоп"),step("fps","120","включи promotion")),"read_only"],
 ["включи гироскоп сначала включи promotion",plan(step("gyro","on","включи гироскоп"),step("fps","120","включи promotion")),"read_only"],
 ["включи гироскоп если у меня есть доступ",plan(step("gyro","on","включи гироскоп если у меня есть доступ")),"meaning"],
 ["включи гироскоп",plan(step("admin","open","включи гироскоп")),"meaning"],
 ["открой права",plan(step("rights","grant","открой права")),"capability"],
 ["поставь fps до 60 процентов",plan(step("fps","60","поставь fps до 60 процентов")),"meaning"],
 ["а зачем нужен гироскоп ?",{kind:"answer",text:"Я уже включил гироскоп."},"text"],
 ["а зачем нужен гироскоп ?",{kind:"answer",text:"Читай docs.example.ru."},"text"],
 ["а зачем нужен гироскоп ?",{kind:"answer",text:"Текст",action:{kind:"launch"}},"text"],
 [failingLive,"[","json"], [failingLive,undefined,"envelope"],
]) await expect(phrase,out,{status:503,stage});
overrides={choices:[{message:{content:"```json\n"+JSON.stringify(plan(...two))+"\n```"},finish_reason:"stop"}]};
await expect(failingLive,undefined,{out:plan(...two)});
overrides={choices:[{message:{content:JSON.stringify(plan(...two))},finish_reason:"length"}],response:plan(...two)};
await expect(failingLive,undefined,{status:503,stage:"truncated"});
overrides=undefined;
throwModel=true;
let before=nAI,r=await call(request(failingLive));
assert.equal(nAI,before+1);
assert.equal(r.headers.get("X-Horizon-Assistant-Stage"),"provider");
assert.deepEqual(await r.json(),{kind:"fallback",reason:"unavailable"});
throwModel=false;
before=nAI; allowed=false;
assert.equal((await call(request(failingLive))).status,429);
assert.equal(nAI,before); allowed=true;
for (const bad of [{...request(failingLive),consent:false},{...request(failingLive),phrase:failingLive+" Player228"},
 request("отправь пароль"),{...request(failingLive),role:"owner"},request("?")]){
 assert.equal((await call(bad)).status,400);assert.equal(nAI,before);
}
response="[";
diagnostics=false;
r=await call(request(failingLive));
assert.equal(r.status,503); assert.equal(r.headers.get("X-Horizon-Assistant-Stage"),null);
assert.deepEqual(await r.json(),{kind:"fallback",reason:"invalid_model"});
diagnostics=true;
r=await call(request(failingLive),{header:false});
assert.equal(r.headers.get("X-Horizon-Assistant-Stage"),null);
console.log("PASS wrong proof/order/value/unit/permissions/negation, stage gating without raw data, no retries or downgrade");

response={kind:"answer",text:"Гироскоп поворачивает камеру при наклоне устройства."};
for(const version of [1,2]){
 r=await call({version,consent:true,phrase:"что такое гироскоп"},{route:"/v1/assistant"});
 assert.equal(r.status,200);assert.deepEqual(await r.json(),response);
 assert.equal(r.headers.get("X-Horizon-Assistant-Stage"),null);
}
before=nAI;
const snapshot=await (await call(null,{route:"/v1/quota",method:"GET"})).json();
assert.equal(snapshot.status,"no_local_cap"); assert.equal(nAI,before);
console.log("PASS legacy v1/v2 request formats and quota route");

const noisy="вруби геро скоп патом убири прамаушын и пастаф шысат эфпээс и играть";
const noisySteps=[
 step("gyro","on","вруби геро скоп"),
 step("fps","60","убири прамаушын"),
 step("fps","60","пастаф шысат эфпээс"),
 step("play","start","играть")
];
await expect(noisy,plan(...noisySteps));
assert.equal(seen.messages[1].content,noisy);
assert.match(seen.messages[0].content,/ошибки диктовки/);
await expect("выруби прамаушын а затим вруби гиросокп",plan(
 step("fps","60","выруби прамаушын"),step("gyro","on","вруби гиросокп")));
await expect("включи хад затем пастаф 65 процентов рендер",plan(
 step("hud","on","включи хад"),step("render","65","пастаф 65 процентов рендер")));
const missing="вруби геро скоп патом пастаф эфпээс и играть";
await expect(missing,{kind:"clarify",text:"Какой лимит FPS?"},{stage:"clarify"});
await expect(missing,plan(noisySteps[0],step("fps","60","пастаф эфпээс"),noisySteps.at(-1)),
 {stage:"clarify_fps",out:{kind:"clarify",text:"Какой лимит FPS выбрать: 60 или 120?"}});
await expect("вруби геро скоп патом пастаф эфпээс 60 и играть",
 plan(noisySteps[0],step("fps","60","пастаф эфпээс 60"),noisySteps.at(-1)));
await expect(noisy,plan(...noisySteps.slice().reverse()),{status:503,stage:"evidence"});
await expect(noisy,plan(step("gyro","off",noisySteps[0].proof),...noisySteps.slice(1)),{status:503,stage:"meaning"});
await expect(noisy,plan(noisySteps[0],noisySteps[1],step("fps","120",noisySteps[2].proof),noisySteps[3]),{status:503,stage:"meaning"});
await expect(noisy,plan(step("gyro","on","вруби геро"),...noisySteps.slice(1)),{status:503,stage:"evidence"});
await expect(noisy,plan(step("gyro","on","вруби гироскоп"),...noisySteps.slice(1)),{status:503,stage:"evidence"});
for(const p of [
 noisy+" Hunter123",noisy+" m@example.com",noisy+" https://invalid.example/x",
 "пароль прамаушын вруби геро скоп","вруби геро скоп и пароль шысат",
 "вруби геро скоп напиши привет в личку","вруби геро скоп ник прамаушын",
 "вруби геро скоп и скачай Sky Halo","ни вруби геро скоп","не вруби геро скоп",
 "вруби геро скоп потом админ права","вруби геро скоп потом убири секрет"
]){
 const before=nAI,r=await call(request(p));
 assert.equal(r.status,400,p);
 assert.equal(nAI,before,p);
 assert.equal(r.headers.get("X-Horizon-Assistant-Stage"),"input",p);
}
console.log("PASS noisy source goes intact to model; verifies original spans/polarity/order, precise value clarification, rejects private or ambiguous input before inference");

const directShort="вруби геро скоп затем поставь 60 fps";
await expect(directShort,plan(noisySteps[0],step("fps","60","поставь 60 fps")));
const folded=step("fps","60","убири прамаушын и пастаф шысат эфпээс");
await expect(noisy,plan(noisySteps[0],folded,noisySteps[3]),{out:plan(...noisySteps)});
await expect(noisy,plan(noisySteps[0],step("fps","60","патом убири прамаушын и пастаф шысат эфпээс и"),noisySteps[3]),
 {out:plan(...noisySteps)});
await expect(noisy,plan(noisySteps[0],noisySteps[1],noisySteps[3]),{status:503,stage:"evidence"});
await expect(noisy,plan(noisySteps[0],noisySteps[1],noisySteps[2]),{status:503,stage:"coverage"});
await expect(noisy,plan(noisySteps[0],step("fps","60","пастаф шысат эфпээс"),noisySteps[3]),{status:503,stage:"evidence"});
await expect(noisy,plan(noisySteps[0],step("fps","120",folded.proof),noisySteps[3]),{status:503,stage:"meaning"});
await expect(noisy,plan(noisySteps[0],step("fps","60",folded.proof+" и играть")),{status:503,stage:"meaning"});
await expect(noisy,plan(noisySteps[0],step("play","start","убири прамаушын и пастаф шысат эфпээс и играть")),{status:503,stage:"meaning"});
await expect(noisy.replace("шысат","120"),plan(noisySteps[0],step("fps","60",folded.proof.replace("шысат","120")),noisySteps[3]),
 {status:503,stage:"meaning"});
await expect("вруби геро скоп патом пастаф шысат эфпээс и пастаф 60 fps",
 plan(noisySteps[0],step("fps","60","пастаф шысат эфпээс и пастаф 60 fps")),
 {out:plan(noisySteps[0],noisySteps[2],step("fps","60","пастаф 60 fps"))});
console.log("PASS short live control, repeats only with complete adjacent same-value evidence, no omitted/mixed launch or value changes");

const clarifiedFps={kind:"clarify",text:"Какой лимит FPS выбрать: 60 или 120?"};
const noisyNumber="пастаф шысат эфпээс";
await expect(noisyNumber,plan(step("fps","60",noisyNumber)));
assert.match(seen.messages[0].content,/"quote":"шысат","reading":"60"/);
assert.equal(seen.messages.at(-1).content,noisyNumber);
await expect(noisyNumber,clarifiedFps,{stage:"clarify"});
await expect("пастаф ста двацать эфпээс",plan(step("fps","120","пастаф ста двацать эфпээс")));
assert.match(seen.messages[0].content,/"quote":"ста двацать","reading":"120"/);
await expect(noisy.replace(/ и играть$/u,""),plan(...noisySteps.slice(0,3)));
assert.match(seen.messages[0].content,/"quote":"шысат","reading":"60"/);
await expect(noisy,plan(...noisySteps));
assert.match(seen.messages[0].content,/"quote":"шысат","reading":"60"/);
const withNumber=noisy.replace("шысат","60");
await expect(withNumber,plan(noisySteps[0],noisySteps[1],step("fps","60","пастаф 60 эфпээс"),noisySteps[3]));
assert.doesNotMatch(seen.messages[0].content,/Проверенные варианты чтения числа/u);
await expect(noisy,plan(noisySteps[0],noisySteps[1],step("fps","120","пастаф шысат эфпээс"),noisySteps[3]),{status:503,stage:"meaning"});
const choice="вруби геро скоп патом пастаф шысат или сто двацать эфпээс и играть";
await expect(choice,clarifiedFps,{stage:"clarify"});
assert.doesNotMatch(seen.messages[0].content,/Проверенные варианты чтения числа/u);
await expect(choice,plan(noisySteps[0],step("fps","60","пастаф шысат или сто двацать эфпээс"),noisySteps[3]),
 {stage:"clarify_fps",out:clarifiedFps});
await expect(choice,"{broken",{stage:"clarify_fps",out:clarifiedFps});
const sensitiveProvider={choices:[{finish_reason:"content_filter"}]};
overrides=sensitiveProvider;
await expect(choice,undefined,{status:503,stage:"refused"});
overrides=undefined;
for(const phrase of ["пастаф невыдуманное эфпээс","пастаф шысат или сохрани пароль эфпээс","пастаф шысат или 75 эфпээс",
 "вруби геро скоп патом пастаф шысат или сто двацать эфпээс и играть User123"]){
 const calls=nAI,r=await call(request(phrase));
 assert.equal(r.status,400,phrase);
 assert.equal(nAI,calls,phrase);
}
console.log("PASS isolated 60/120 numeric hints without rewriting request, full chain with/without Play, focused clarification, wrong/unknown/alternative values and private text");
