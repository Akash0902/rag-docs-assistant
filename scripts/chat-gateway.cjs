// One temporary loopback-only Streamlit gateway. No external dependencies.
'use strict';
const http = require('node:http');
const crypto = require('node:crypto');
const secret = process.env.PREVIEW_WEB_PASSWORD || '';
delete process.env.PREVIEW_WEB_PASSWORD;
if (!/^[a-f0-9]{64}$/.test(secret)) throw Error('Expected a fresh 64-character lowercase hex preview password');
const expected = Buffer.from('Basic ' + Buffer.from('preview:' + secret).toString('base64'));
const token = crypto.randomBytes(32).toString('hex');
const cookie = '__Host-ragpreview=' + token;
function equal(a,b) {
  return a.length === b.length && crypto.timingSafeEqual(a,b);
}
function authorized(req) {
  return equal(Buffer.from(req.headers.authorization || ''),expected) ||
    (req.headers.cookie || '').split(/;\s*/).some(v=>equal(Buffer.from(v),Buffer.from(cookie)));
}
function sameOrigin(req) {
  const origin=req.headers.origin;
  if (req.headers['sec-fetch-site']==='cross-site' && req.headers['sec-fetch-mode']!=='navigate') return false;
  return !origin || origin==='https://same-late-chill.ngrok-free.dev';
}
function upstream(req,ws=false) {
  const headers={...req.headers};
  for (const h of ['authorization','proxy-authorization','connection','upgrade','forwarded',
    'x-forwarded-host','x-forwarded-for','transfer-encoding','proxy-connection','expect']) delete headers[h];
  headers.cookie=(headers.cookie||'').split(/;\s*/).filter(v=>!v.startsWith('__Host-ragpreview=')).join('; ');
  headers['x-forwarded-proto']='https';
  if(ws) Object.assign(headers,{connection:'Upgrade',upgrade:'websocket'});
  return http.request({hostname:'127.0.0.1',port:28502,path:req.url,method:req.method,headers,agent:false});
}
const server=http.createServer((req,res)=>{
  res.setHeader('Cache-Control','private, no-store');
  if(!authorized(req)){
    res.writeHead(401,{'WWW-Authenticate':'Basic realm="RAG preview"'});
    return res.end('Preview login required');
  }
  if(!sameOrigin(req) || !req.url.startsWith('/')) {res.writeHead(403);return res.end();}
  const proxy=upstream(req);
  proxy.on('error',()=>{if(!res.headersSent) res.writeHead(502);res.end();});
  proxy.on('response',r=>{
    const h={...r.headers};
    delete h.connection;
    delete h['cache-control'];
    h['set-cookie']=[...(h['set-cookie']||[]),cookie+'; Secure; HttpOnly; SameSite=Strict; Path=/; Max-Age=900'];
    res.writeHead(r.statusCode,h);
    r.pipe(res);
  });
  res.on('close',()=>proxy.destroy());
  req.pipe(proxy);
});
server.on('upgrade',(req,client,head)=>{
  if(!authorized(req)||!sameOrigin(req)||!req.headers.origin||req.method!=='GET'||
      !req.url.startsWith('/')||req.headers.upgrade?.toLowerCase()!=='websocket'){
    client.end('HTTP/1.1 403 Forbidden\r\nConnection: close\r\n\r\n');return;
  }
  const proxy=upstream(req,true);
  proxy.on('error',()=>client.destroy());
  client.on('error',()=>proxy.destroy());
  proxy.on('response',r=>{r.resume();client.destroy();});
  proxy.on('upgrade',(r,socket,extra)=>{
    socket.on('error',()=>client.destroy());
    client.on('close',()=>socket.destroy());
    socket.on('close',()=>client.destroy());
    client.write('HTTP/1.1 101 Switching Protocols\r\n');
    for(let i=0;i<r.rawHeaders.length;i+=2) client.write(r.rawHeaders[i]+': '+r.rawHeaders[i+1]+'\r\n');
    client.write('\r\n');
    if(extra.length) client.write(extra);
    if(head.length) socket.write(head);
    socket.pipe(client).pipe(socket);
  });
  proxy.end();
});
server.listen(28501,'127.0.0.1');
