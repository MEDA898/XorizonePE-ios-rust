// Mock bindings only. No HTTP leaves this Node process.
import assert from 'node:assert/strict';
import worker from '../experiments/assistant-worker-preview.mjs';
let nAI=0,nRate=0, allowed=true;
const phrase="выключи promotion затем включи гироскоп";
let response={kind:"plan",steps:[
  {kind:"capability",id:"fps",value:"60",proof:"выключи promotion"},
  {kind:"capability",id:"gyro",value:"on",proof:"включи гироскоп"}
]};
const env={ASSISTANT_ENABLED:"true",RATE:{limit:async()=>{nRate++;return {success:allowed}}},
 AI:{run:async(_,q)=>{nAI++;assert.equal(q.messages.at(-1).content,phrase);return {response}}}};
async function call(input, route="/v3/assistant", m="POST"){
 const req=new Request("https://example.invalid"+route,{method:m,headers:{"Content-Type":"application/json","CF-Connecting-IP":"test"},...(m==="POST"?{body:JSON.stringify(input)}:{})});
 return worker.fetch(req,env);
}
const p={version:3,consent:true,phrase};
assert.deepEqual(await (await call(p)).json(),response);
response={kind:"plan",steps:response.steps.slice().reverse()};
assert.equal((await call(p)).status,503);
response={kind:"plan",steps:[response.steps[1]]};
assert.equal((await call(p)).status,503);
let before=nAI; allowed=false; assert.equal((await call(p)).status,429); assert.equal(nAI,before); allowed=true;
for (const bad of [{...p,consent:false},{...p,phrase:phrase+" Player228"},{...p,phrase:"отправь пароль"},{...p,role:"owner"}]){
 assert.equal((await call(bad)).status,400);assert.equal(nAI,before);
}
const snapshot=await (await call(null,"/v1/quota","GET")).json();
assert.equal(snapshot.status,"no_local_cap"); assert.equal(nAI,before);
console.log("PASS Preview worker: ordered evidence, missing/reordered steps, limits, consent, unapproved words, no role input, old quota entry");
