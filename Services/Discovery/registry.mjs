// Optional private pilot binding. No viewer registration, per-customer
// configuration changes or public endpoint that can issue a grant. The key
// identifies a service registration only, never a Mac login or a pairing.
const algorithm = {name:"ECDSA",namedCurve:"P-256"};
const proof = {name:"ECDSA",hash:"SHA-256"};
const decode = text => Uint8Array.from(atob(text), c => c.charCodeAt(0));

// Full migration always wins. An empty or unavailable registry must never
// cause a registered host to fall back to a different source of authority.
export function registryFor(env) {
  if (env.HOST_REGISTRY !== undefined) return env.HOST_REGISTRY;
  // Only the original personal service supports a parallel Store pilot.
  if (env.BRIDGE_KEYS !== undefined || typeof env.BRIDGE_KEY !== "string" ||
      env.BRIDGE_KEY.length !== 88) return undefined;
  return env.PILOT_REGISTRY;
}

export async function registrationID(bytes) {
  const id = new Uint8Array(await crypto.subtle.digest("SHA-256",bytes));
  return "host-v1:" + Array.from(id,b=>b.toString(16).padStart(2,"0")).join("");
}

// Store hosts get a separate, short-lived lease. A missing or misspelled
// account must never turn a Store request into a personal/pilot request.
export const storeEnabled = env => !!env.STORE_ACCOUNTS &&
  ["Sandbox","Production"].includes(env.STORE_ENVIRONMENT);

// The server selects the Apple verifier. A test receipt must never create
// a production account, even while TestFlight and the Store are both live.
export const sandboxEnabled = env => storeEnabled(env) && (env.STORE_ENVIRONMENT==="Sandbox" ||
  (env.STORE_ENVIRONMENT==="Production" && env.STORE_ALLOW_SANDBOX==="enabled"));
export function acceptsAccount(env,account) {
  if (typeof account!=="string" || !storeEnabled(env)) return false;
  if (/^test-[0-9a-f]{64}$/.test(account)) return sandboxEnabled(env);
  return env.STORE_ENVIRONMENT==="Production" && /^[0-9a-f]{64}$/.test(account);
}

export async function signedHost(request, signed) {
  const publicKey = request.headers.get("x-hz-registration");
  const signature = request.headers.get("x-hz-host");
  if (publicKey?.length !== 88 || signature?.length !== 88 ||
      btoa(atob(publicKey)) !== publicKey || btoa(atob(signature)) !== signature) return null;
  const raw = decode(publicKey);
  if (raw.length !== 65 || raw[0] !== 4) return null;
  const key = await crypto.subtle.importKey("raw",raw,algorithm,false,["verify"]);
  if (!await crypto.subtle.verify(proof,key,decode(signature),signed)) return null;
  return registrationID(raw);
}

export async function registeredPermission(request,env,signed,scope,now) {
  try {
    const registry = registryFor(env);
    const account = request.headers.get("x-hz-account");
    if (!["wait","bridge","alert"].includes(scope)) return null;
    if (account === null ? !registry : !acceptsAccount(env,account)) return null;
    const publicKey = request.headers.get("x-hz-registration");
    // A pilot record must never upgrade the existing personal registration.
    if (env.HOST_REGISTRY === undefined && publicKey === env.BRIDGE_KEY) return null;
    const id = await signedHost(request,signed);
    if (!id) return null;
    if (account !== null) {
      const leases = env.STORE_ACCOUNTS.getByName(account);
      if (!await leases.permits(id,scope)) return null;
      // Rate limit alerts across all Macs on the same subscription.
      return "store-v1:"+account;
    }
    // Check the service record on every new admission. Storage errors fail
    // closed. A registration is never implicitly extended or downgraded.
    const record = await registry.get(id,{type:"json"});
    if (record?.v !== 1 || record.enabled !== true ||
        !Number.isSafeInteger(record.from) || !Number.isSafeInteger(record.until) ||
        record.from < 0 || record.from > now || record.until <= now ||
        record.until - record.from > 14 * 86400 || record[scope] !== true) return null;
    return id;
  } catch { return null; }
}
