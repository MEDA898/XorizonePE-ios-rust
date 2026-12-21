// Only called with synthetic payloads by scripts/test-assistant.py.
// No network, customer data, production bindings or model calls.
import {pathToFileURL} from 'node:url'
import {readFileSync} from 'node:fs'
const worker=(await import(pathToFileURL(process.argv[2]))).default
const {input,answer}=JSON.parse(readFileSync(0,'utf8'))
const req=new Request('https://mock.invalid/'+(input.version===3?'v3':'v1')+'/assistant',{
  method:'POST',headers:{'Content-Type':'application/json','CF-Connecting-IP':'fixture'},
  body:JSON.stringify(input)
})
const env={ASSISTANT_ENABLED:'true',RATE:{limit:async()=>({success:true})},
  AI:{run:async()=>({response:answer})}}
const reply=await worker.fetch(req,env)
if(reply.status!==200) throw Error('preview rejected fixture: HTTP '+reply.status)
process.stdout.write(await reply.text())
