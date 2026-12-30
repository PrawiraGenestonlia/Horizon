import {registeredPermission,registryFor,storeEnabled} from "./registry.mjs";
// One waiting viewer and one authorized host per rotating pair ID.
// Only already-encrypted TLS records pass through. No connection to a
// user-supplied destination, storage, payload logging or retry queue.
const decode = value => Uint8Array.from(atob(value), c => c.charCodeAt(0));
const reject = status => new Response(null, {status});
export const validOffer = (bytes, now) =>
  bytes.length === 64 && Math.abs(Number(new DataView(bytes.buffer,bytes.byteOffset).getBigUint64(0)) - now) <= 25;

// The optional pilot list replaces the old single binding, even when empty.
// Bound the cost per request and never send a stable host identifier on the wire.
const hostLimit = 4;
let imported;
async function approvedHosts(env) {
  // A migrated deployment must never admit a host through an old binding.
  if (env.HOST_REGISTRY !== undefined) return [];
  let list = env.BRIDGE_KEYS;
  if (list === undefined) list = [env.BRIDGE_KEY];
  if (typeof list === "string") {
    if (list.length > 512) return [];
    list = JSON.parse(list);
  }
  if (!Array.isArray(list) || !list.length || list.length > hostLimit ||
      list.some(k => typeof k !== "string" || k.length !== 88) ||
      new Set(list).size !== list.length) return [];
  const config = JSON.stringify(list);
  if (imported?.config === config) return imported.keys;
  const keys = [];
  for (const value of list) {
    const raw = decode(value);
    if (raw.length !== 65 || raw[0] !== 4 || btoa(atob(value)) !== value) return [];
    keys.push(await crypto.subtle.importKey("raw",raw,
      {name:"ECDSA",namedCurve:"P-256"},false,["verify"]));
  }
  // Cache only imported public keys. Requests, promises, devices and rooms
  // stay outside this cache. A changed binding must be checked from scratch.
  imported = {config,keys};
  return keys;
}

async function registered(keys, sig, data) {
  const bytes = decode(sig);
  if (bytes.length !== 64 || btoa(atob(sig)) !== sig) return false;
  for (const key of keys) {
    if (await crypto.subtle.verify({name:"ECDSA",hash:"SHA-256"},key,bytes,data)) return true;
  }
  return false;
}

export async function admission(request, env) {
  try {
    const role = request.headers.get("x-hz-side");
    if (!["host","viewer"].includes(role) || request.headers.has("origin") ||
        request.method !== "GET" || request.headers.get("upgrade")?.toLowerCase() !== "websocket") return null;
    const room = request.headers.get("x-hz-room");
    const offer = request.headers.get("x-hz-offer");
    if (room?.length !== 44 || offer?.length !== 88 || decode(room).length !== 32 ||
        btoa(atob(room)) !== room || btoa(atob(offer)) !== offer ||
        !validOffer(decode(offer),Math.floor(Date.now()/1000))) return null;
    const indexed = request.headers.has("x-hz-registration");
    if (request.headers.has("x-hz-account") && !indexed) return null;
    if (role === "viewer" && indexed) return null;
    const keys = indexed ? [] : await approvedHosts(env);
    if (!keys.length && !((registryFor(env) || storeEnabled(env)) && (indexed || role === "viewer"))) return null;
    if (role === "host") {
      const signature = request.headers.get("x-hz-host");
      if (signature?.length !== 88) return null;
      const message = new TextEncoder().encode("Horizon/bridge/1/"+room+"/"+offer);
      if (indexed) {
        if (!await registeredPermission(request,env,message,"bridge",Math.floor(Date.now()/1000))) return null;
      } else if (!await registered(keys,signature,message)) return null;
    }
    return room;
  } catch { return null; }
}

// A parked Mac can only receive a one-word hint to check its usual room.
// Never accept a bridge signature or a viewer as a waiting host.
export async function waitAdmission(request, env, now = Math.floor(Date.now()/1000)) {
  try {
    const room = request.headers.get("x-hz-room");
    const issued = request.headers.get("x-hz-time");
    const sig = request.headers.get("x-hz-host");
    const stream=request.method==="POST";
    const held=request.headers.get("x-hz-wait");
    if ((held!==null && (!stream || !["2","3","4"].includes(held))) || request.headers.has("origin") ||
        (stream ? request.headers.has("upgrade") || request.headers.has("content-encoding") ||
          (request.headers.get("content-length")??"0")!=="0" ||
          (request.body && !request.headers.has("content-length"))
        : request.method!=="GET" || request.headers.get("upgrade")?.toLowerCase()!=="websocket") ||
        room?.length !== 44 || decode(room).length !== 32 || btoa(atob(room)) !== room ||
        !/^[0-9]{10}$/.test(issued) || Math.abs(Number(issued)-now)>20 || sig?.length !== 88) return null;
    const purpose=held==="4"?"Horizon/hold/3/":held==="3"?"Horizon/hold/2/":held==="2"?"Horizon/hold/1/":
      stream?"Horizon/stream/1/":"Horizon/wait/1/";
    const data = new TextEncoder().encode(purpose+room+"/"+issued);
    if (request.headers.has("x-hz-registration")) {
      return await registeredPermission(request,env,data,"wait",now) ? room : null;
    }
    if (request.headers.has("x-hz-account")) return null;
    return await registered(await approvedHosts(env),sig,data) ? room : null;
  } catch { return null; }
}

export class Bridge {
  // Timers and close events may be queued behind an arriving reconnect.
  // Reap only unusable sockets. A second caller never displaces a live pair.
  reap() {
    if (!this.viewer) return;
    const now = Date.now();
    if (now >= this.deadline || now >= this.accessDeadline || this.viewer.readyState >= 2 || this.host?.readyState >= 2 ||
        (!this.host && !validOffer(decode(this.offer),Math.floor(now/1000)))) this.stop();
  }
  // Store-only. Recheck the local account record, never Apple, while a
  // session is active. A stalled lookup cannot extend an expired approval.
  watchLease({check,until}) {
    const host=this.host;
    if (!host) return;
    const arm=deadline=>{
      if (host!==this.host) return;
      const now=Date.now();
      this.reap();
      if (host!==this.host) return;
      if (!Number.isSafeInteger(deadline) || deadline<=now) return this.stop();
      // Revoke on the first negative check. Bound a provider interruption
      // even if the callback never returns or the room stays idle.
      this.accessDeadline=Math.min(now+60000,deadline);
      clearTimeout(this.leaseExpiry);
      this.leaseExpiry=setTimeout(()=>{if (host===this.host) this.reap();},this.accessDeadline-now);
      // At most one last lookup shortly before the known expiry.
      if (deadline-now<=5000) return;
      this.leaseRefresh=setTimeout(async()=>{
        if (host!==this.host) return;
        try { arm(await check()); } catch { /* original deadline remains */ }
      },Math.min(45000,deadline-now-5000));
    };
    arm(until);
  }
  expireAfter(ms, socket) {
    clearTimeout(this.timer);
    this.deadline = Date.now() + ms;
    this.timer = setTimeout(() => {
      // The viewer may already have paired or the room may have been reused.
      if ((this.host ?? this.viewer) === socket) this.stop();
    },ms);
  }
  pending() {
    this.reap();
    if (!this.viewer || this.host) return null;
    return decode(this.offer);
  }
  join(request) {
    this.reap();
    const viewer = request.headers.get("x-hz-side") === "viewer";
    const offer = request.headers.get("x-hz-offer");
    if (viewer ? this.viewer : (!this.pending() || this.offer !== offer)) return reject(409);
    const pair = new WebSocketPair();
    const socket = pair[1];
    socket.accept();
    socket.binaryType = "arraybuffer";
    if (viewer) {
      this.viewer = socket;
      this.offer = offer;
      this.bytes = 0;
      this.frames = 0;
      this.expireAfter(22000,socket);
    } else {
      this.host = socket;
      this.expireAfter(30*60*1000,socket);
    }
    const current = () => socket === (viewer ? this.viewer : this.host);
    const end = () => { if (current()) this.stop(); };
    socket.addEventListener("close",end);
    socket.addEventListener("error",end);
    socket.addEventListener("message",event=>{
      if (!current()) return;
      this.reap();
      if (!current()) return;
      const other = viewer ? this.host : this.viewer;
      const packet = event.data;
      if (!other || !(packet instanceof ArrayBuffer) || packet.byteLength<2 || packet.byteLength>65537 ||
          new Uint8Array(packet)[0]>1 || (this.bytes+=packet.byteLength)>512*1024*1024 ||
          ++this.frames>240000 || other.bufferedAmount>1024*1024) return this.stop();
      try { other.send(packet); } catch { this.stop(); }
    });
    if (!viewer) {
      try {
        this.viewer.send(new Uint8Array([2]));
        this.host.send(new Uint8Array([2]));
      } catch { this.stop(); return reject(409); }
    }
    return new Response(null,{status:101,webSocket:pair[0]});
  }
  stop() {
    clearTimeout(this.timer);
    clearTimeout(this.leaseRefresh);
    clearTimeout(this.leaseExpiry);
    this.leaseRefresh=this.leaseExpiry=this.accessDeadline=undefined;
    this.timer = this.deadline = undefined;
    const sockets = [this.viewer,this.host];
    this.viewer = this.host = this.offer = undefined;
    for (const socket of sockets) {
      try { socket?.close(1000,"Ended"); } catch {}
    }
  }
}
