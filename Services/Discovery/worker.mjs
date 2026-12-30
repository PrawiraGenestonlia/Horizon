import {requestAlert} from "./alerts.mjs";
export {AlertBudget} from "./alerts.mjs";
import {policy} from "./privacy.mjs";

import {Bridge,admission,waitAdmission} from "./bridge.mjs";
import {registrationID,acceptsAccount} from "./registry.mjs";

// For networks which block WebSocket upgrades. Only the outer Worker keeps
// this HTTP response open. The room still owns a hibernating hint socket.
// No request body, arbitrary payload, user URL or session traffic is forwarded.
async function streamWait(target,mode,signal,headers) {
  if (signal?.aborted) return reply(null,503);
  const held=mode==="2" || mode==="3";
  const buffered=mode==="4";
  const parked=await target.fetch("https://internal.invalid/wait",{headers});
  const socket=parked.webSocket;
  if (!socket) return reply(null,parked.status===409?409:503);
  let finished=false,ready=false,beat,timeout,onDisconnect;
  const stop=()=>{
    if (finished) return;
    finished=true;
    if (onDisconnect) signal?.removeEventListener("abort",onDisconnect);
    if (held) clearTimeout(beat); else clearInterval(beat);
    clearTimeout(timeout);
    try { socket.close(1000,""); } catch {}
  };
  const stream=new ReadableStream({
    start(controller) {
      const end=()=>{
        if (finished) return;
        stop();
        try { controller.close(); } catch {}
      };
      const emit=value=>{
        if (finished) return;
        // A client that stopped reading must not grow a response queue.
        if (controller.desiredSize<=0) return end();
        controller.enqueue(Uint8Array.of(value));
      };
      socket.addEventListener("message",({data})=>{
        if (!ready && data==="ready") {
          ready=true;
          if (!held) emit(1);
          return;
        }
        if (ready && data==="check") emit(2);
        end();
      });
      socket.addEventListener("close",end);
      socket.addEventListener("error",end);
      // Some gateways release bytes only after the entire response closes.
      // Complete on a hint or after 55s. A separately authorized shorter
      // request accommodates networks that close idle responses at 30s.
      if (buffered) {
        // Some gateways buffer the response but observe upstream activity.
        // Close on the first hint. During idle, terminate with a distinct
        // marker after 55s so a partial response can never signal a viewer.
        beat=setInterval(()=>ready?emit(0):end(),5000);
        timeout=setTimeout(()=>{ if (ready) emit(3); end(); },55000);
      } else if (held) {
        beat=setTimeout(()=>{ if (!ready) end(); },5000);
        timeout=setTimeout(()=>{ if (ready) emit(3); end(); },mode==="3"?25000:55000);
      } else {
        beat=setInterval(()=>ready?emit(0):end(),5000);
        timeout=setTimeout(end,345000);
      }
      socket.accept();
      // A buffering intermediary can delay stream cancellation until the
      // next write. Release this wait slot as soon as the client leaves.
      onDisconnect=end;
      if (signal?.aborted) end();
      else if (!finished) signal?.addEventListener("abort",end,{once:true});
    },
    cancel:stop
  },{highWaterMark:4});
  return new Response(stream,{headers:{"Cache-Control":"no-store, no-transform",
    "Content-Type":"application/octet-stream","X-HZ-Wait":held||buffered?mode:"1","X-Content-Type-Options":"nosniff"}});
}

// Direct discovery and the separately authorized fallback share a room.
const reply = (body = null, status = body ? 200 : 204) =>
  new Response(body, {status, headers: {"Cache-Control":"no-store", "Content-Type":"application/octet-stream"}});

export function acceptable(b, now) {
  if (b.byteLength === 33) return b[0] === 0 || b[0] === 3 || b[0] === 6;
  if (b.byteLength !== 111 && b.byteLength !== 129) return false;
  if (b[0] !== 1 && b[0] !== 2) return false;
  const record = new DataView(b.buffer, b.byteOffset + 33, b.byteLength - 33);
  const time = Number(record.getBigUint64(0));
  if (Math.abs(now - time) > 20) return false;
  const has4 = record.getUint32(8) !== 0 || record.getUint16(12) !== 0;
  const has6 = b.byteLength === 129;
  if (!has4 && !has6) return false;
  if (has4) {
    const [a, c, d] = b.subarray(41,44);
    if (record.getUint16(12) < 1024 || a === 0 || a === 10 || a === 127 || a >= 224 ||
        (a === 169 && c === 254) || (a === 192 && c === 168) ||
        (a === 100 && c >= 64 && c <= 127) || (a === 172 && c >= 16 && c <= 31) ||
        (a === 192 && ((c === 0 && (d === 0 || d === 2)) || (c === 88 && d === 99))) ||
        (a === 198 && (c === 18 || c === 19 || (c === 51 && d === 100))) ||
        (a === 203 && c === 0 && d === 113)) return false;
  }
  if (has6) {
    // The Mac nominates one family. A phone may offer both.
    const prefix = record.getUint32(46);
    if ((has4 && b[0] === 2) || record.getUint16(62) < 1024 ||
        (prefix >>> 29) !== 1 || (prefix >>> 16) === 0x2002 ||
        (prefix >= 0x20010000 && prefix < 0x20010200) ||
        prefix === 0x20010db8 || (prefix >>> 12) === 0x3fff0) return false;
  }
  return b[0] === 1 ? b.subarray(63,79).every(x => !x) : b.subarray(63,79).some(Boolean);
}

// Leave one overlapping listener during a route change. After a stable
// interval a new signed listener can replace the oldest unresponsive socket.
// During a handoff an HTTP wait may survive its client's cancellation until
// its next write. A newer signed request from the same host can replace one
// of its own waits after the client's one-second retry interval. No authority
// to evict other hosts or established sessions comes from a wait request.
export function reserveWait(sockets, now, next) {
  if (sockets.length >= 4) return false;
  const active = sockets.filter(s => s.readyState === 1);
  if (active.length < 2) return true;
  if (active.length > 2) return false;
  const age = socket => socket.deserializeAttachment()?.opened ?? 0;
  const oldest = age(active[0]) <= age(active[1]) ? active[0] : active[1];
  const elapsed=now-age(oldest);
  if (elapsed<30000) {
    if (elapsed<1000 || !next?.owner || !Number.isSafeInteger(next.issued)) return false;
    if (!active.every(socket=>{
      const previous=socket.deserializeAttachment();
      return previous?.owner===next.owner && Number.isSafeInteger(previous.issued) && previous.issued<next.issued;
    })) return false;
  }
  oldest.close(1000,"");
  return true;
}

export class Meeting {
  bridge = new Bridge();
  async fetch(request) {
    const path = new URL(request.url).pathname;
    if (path === "/wait") return this.park(request.headers);
    if (path === "/bridge") {
      // Admission already checked the signature. Bind the live fallback to
      // the very same account and device. Neither side sets its own expiry.
      const account=request.headers.get("x-hz-account");
      let lease;
      if (account!==null) {
        if (!acceptsAccount(this.env,account) || request.headers.get("x-hz-side")!=="host") return reply(null,403);
        try {
          const host=await registrationID(Uint8Array.from(atob(request.headers.get("x-hz-registration")),c=>c.charCodeAt(0)));
          const check=()=>this.env.STORE_ACCOUNTS.getByName(account).connectionDeadline(host);
          const until=await check();
          if (!Number.isSafeInteger(until) || until<=Date.now()) return reply(null,403);
          lease={check,until};
        } catch { return reply(null,503); }
      }
      const response = this.bridge.join(request);
      if (response.status===101 && lease) this.bridge.watchLease(lease);
      if (response.status === 101 && this.bridge.pending()) this.notify();
      return response;
    }
    const b = new Uint8Array(await request.arrayBuffer());
    const now = Date.now();
    if (!acceptable(b, Math.floor(now / 1000))) return reply(null,400);
    if (!this.expires || now >= this.expires) this.erase();
    if (b[0] === 6) {
      const offer = this.bridge.pending();
      if (offer) return reply(offer);
    }
    // Legacy pollers cannot parse an extended offer. Do not return an
    // already answered offer when a Mac comes back from a failed path.
    if (b[0] === 0 || b[0] === 3 || b[0] === 6) {
      if (this.host || (b[0] === 0 && this.viewer?.length === 96)) return reply();
      return reply(this.viewer);
    }
    const candidate = b.slice(33);
    if (b[0] === 1) {
      if (!this.viewer) {
        this.viewer = candidate;
        this.expires = now + 15000;
        this.timer = setTimeout(() => {
          if (this.viewer === candidate) this.erase();
        },15000);
        this.notify();
      }
      if (candidate.length !== this.viewer.length || !candidate.every((v,i) => v === this.viewer[i])) return reply(null,409);
      // One bounded waiter per *matching* offer. Registration and the
      // normal 15s room expiry do not change. A busy or legacy client
      // still gets the previous immediate response.
      if (!this.host && !this.answerWait && request.headers.get("x-hz-reply")==="1") {
        const offered=this.viewer;
        await new Promise(resolve=>{
          const finish=()=>{
            if (this.answerWait!==finish) return;
            this.answerWait=undefined;
            clearTimeout(timer);
            request.signal?.removeEventListener("abort",finish);
            resolve();
          };
          const timer=setTimeout(finish,Math.min(1500,Math.max(0,this.expires-Date.now())));
          this.answerWait=finish;
          if (request.signal?.aborted) finish();
          else request.signal?.addEventListener("abort",finish,{once:true});
        });
        if (offered!==this.viewer || Date.now()>=this.expires) return reply();
      }
      return reply(this.host);
    }
    if (!this.viewer || !candidate.subarray(30,46).every((v,i) => v === this.viewer[14+i])) {
      return reply(null,409);
    }
    if (candidate.length === 96 && this.viewer.length !== 96) return reply(null,409);
    if (candidate.length === 78 && this.viewer.subarray(8,14).every(x => !x)) return reply(null,409);
    if (this.host && (candidate.length !== this.host.length ||
        !candidate.every((v,i) => v === this.host[i]))) return reply(null,409);
    this.host = candidate;
    this.answerWait?.();
    return reply();
  }

  constructor(ctx,env) { this.ctx = ctx; this.env=env; }

  // Hibernation keeps the idle socket without depending on JS heap state.
  // Only accepting a viewer offer wakes the Mac. No tunnel or device data.
  park(headers) {
    const waiting = this.ctx.getWebSockets("wait");
    const opened = Date.now();
    const attachment={opened,owner:headers.get("x-wait-owner"),issued:Number(headers.get("x-wait-issued"))};
    if (!reserveWait(waiting,opened,attachment)) return reply(null,409);
    const [client, server] = Object.values(new WebSocketPair());
    this.ctx.acceptWebSocket(server,["wait"]);
    server.serializeAttachment(attachment);
    server.send("ready");
    if ((this.viewer && !this.host && this.expires > Date.now()) || this.bridge.pending()) this.notify();
    return new Response(null,{status:101,webSocket:client});
  }
  notify() {
    for (const socket of this.ctx?.getWebSockets("wait") ?? []) {
      try { socket.send("check"); socket.close(1000,""); } catch {}
    }
  }
  webSocketMessage(socket) { socket.close(1008,""); }
  webSocketClose(socket) { try { socket.close(1000,""); } catch {} }
  webSocketError(socket) { try { socket.close(1011,""); } catch {} }

  erase() {
    this.answerWait?.();
    clearTimeout(this.timer);
    this.viewer = this.host = this.expires = undefined;
  }
}

export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    if (url.pathname === "/privacy" && !url.search && ["GET","HEAD"].includes(request.method)) {
      return new Response(request.method === "HEAD" ? null : policy, {headers: {
        "Content-Type":"text/html; charset=utf-8",
        "Content-Security-Policy":"default-src 'none'; style-src 'unsafe-inline'; base-uri 'none'; frame-ancestors 'none'; form-action 'none'",
        "Referrer-Policy":"no-referrer",
        "X-Content-Type-Options":"nosniff",
        "Cache-Control":"public, no-transform, max-age=600"
      }});
    }
    if (url.pathname === "/alert" && !url.search) return requestAlert(request,env);
    if (url.pathname === "/wait" && !url.search) {
      const room = await waitAdmission(request,env);
      if (!room) return reply(null,403);
      const target=env.MEETINGS.get(env.MEETINGS.idFromName(room));
      // Build private headers from scratch after authentication. Never trust
      // client-supplied owner or time overrides. Only the single legacy key
      // and individually signed registrations have unambiguous identities.
      const key=request.headers.get("x-hz-registration")??(env.BRIDGE_KEYS===undefined?env.BRIDGE_KEY:null);
      const headers={upgrade:"websocket"};
      if (key) {
        // Scope the tag to one rotating room. Do not persist a public key,
        // account identifier or signature on the socket.
        const bytes=new TextEncoder().encode("wait-owner/"+room+"/"+key);
        headers["x-wait-owner"]=await registrationID(bytes);
        headers["x-wait-issued"]=request.headers.get("x-hz-time");
      }
      return request.method==="POST"
        ? streamWait(target,request.headers.get("x-hz-wait"),request.signal,headers)
        : target.fetch("https://internal.invalid/wait",{headers});
    }
    if (url.pathname === "/bridge" && !url.search) {
      const room = await admission(request,env);
      if (!room) return reply(null,403);
      const id = env.MEETINGS.idFromName(room);
      return env.MEETINGS.get(id).fetch(request);
    }
    if (url.pathname !== "/v1" || url.search || request.method !== "POST") return reply(null,404);
    if (!["33","111","129"].includes(request.headers.get("content-length")) ||
        request.headers.get("content-type") !== "application/octet-stream" ||
        request.headers.has("content-encoding")) return reply(null,400);
    const b = new Uint8Array(await request.arrayBuffer());
    if (b.length !== Number(request.headers.get("content-length")) ||
        !acceptable(b, Math.floor(Date.now()/1000))) return reply(null,400);
    const id = env.MEETINGS.idFromName(btoa(String.fromCharCode(...b.subarray(1,33))));
    const wait=b[0]===1 && request.headers.get("x-hz-reply")==="1";
    return env.MEETINGS.get(id).fetch("https://internal.invalid/", {
      method:"POST",body:b,...(wait?{headers:{"x-hz-reply":"1"},signal:request.signal}:{})
    });
  }
};
