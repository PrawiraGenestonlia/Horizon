// Only imported by the Store service. The ordinary discovery service has
// neither Apple's billing key nor the Node compatibility requirement.
import {Buffer} from "node:buffer";
import {hex} from "./membership.mjs";

async function trustRoot(env) {
  if (!["Sandbox","Production"].includes(env.STORE_ENVIRONMENT) ||
      !/^[A-Z0-9]{10}$/.test(env.STORE_KEY_ID??"") || env.STORE_KEY_ID===env.APNS_KEY_ID ||
      !/^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i.test(env.STORE_ISSUER??"") ||
      !env.STORE_ROOT_G3 || typeof env.STORE_IAP_KEY!=="string" || !env.STORE_IAP_KEY ||
      !Number.isSafeInteger(Number(env.STORE_APP_ID)) || Number(env.STORE_APP_ID)<1) throw Error();
  // A copied APNs key can have the right encoding and the wrong label.
  // Reject it before both the public availability probe and Apple calls.
  if (typeof env.APNS_PRIVATE_KEY==="string" &&
      env.STORE_IAP_KEY.replace(/\s/g,"")===env.APNS_PRIVATE_KEY.replace(/\s/g,"")) throw Error();
  const root=Buffer.from(env.STORE_ROOT_G3,"base64");
  if (hex(await crypto.subtle.digest("SHA-256",root))!==
      "63343abfb89a6a03ebb57e9b3f5fa7be7c4f5c756f3017b3a8c488c3653e9179") throw Error();
  return root;
}

// A Mac sends its signed transaction only after HEAD. A copied key ID,
// broken PEM or incorrect trust root must never advertise this route.
// This is a local check. Only a real purchase can verify Apple permissions.
export async function billingReady(env) {
  try {
    await trustRoot(env);
    const pem=env.STORE_IAP_KEY.trim();
    const match=/^-----BEGIN PRIVATE KEY-----\s+([a-z0-9+/=\s]+)\s+-----END PRIVATE KEY-----$/i.exec(pem);
    if (!match) return false;
    const bytes=Buffer.from(match[1],"base64");
    if (bytes.toString("base64")!==match[1].replace(/\s/g,"")) return false;
    await crypto.subtle.importKey("pkcs8",bytes,{name:"ECDSA",namedCurve:"P-256"},false,["sign"]);
    return true;
  } catch { return false; }
}

export async function appleProvider(env) {
  const root=await trustRoot(env);
  // This dependency initializes randomness. Cloudflare allows it inside a
  // request, never at module load. Only Apple's pinned trust root is used.
  const {SignedDataVerifier,AppStoreServerAPIClient,VerificationException,VerificationStatus}=
    await import("@apple/app-store-server-library");
  // A restored transaction may be much older than its signing certificate.
  // Use it only to identify the purchase. Every grant also needs the current
  // Apple response, checked online, including certificate revocation.
  const verifier=online=>new SignedDataVerifier([root],online,env.STORE_ENVIRONMENT,
    env.STORE_BUNDLE,Number(env.STORE_APP_ID));
  const historic=verifier(false),current=verifier(true);
  const client=new AppStoreServerAPIClient(env.STORE_IAP_KEY,env.STORE_KEY_ID,env.STORE_ISSUER,
    env.STORE_BUNDLE,env.STORE_ENVIRONMENT);
  const verify=async operation=>{
    try { return await operation(); }
    catch (error) {
      // A provider outage must not be treated like a confirmed refund.
      if (error instanceof VerificationException &&
          error.status!==VerificationStatus.RETRYABLE_VERIFICATION_FAILURE) return null;
      throw error;
    }
  };
  return {
    transaction:jws=>verify(()=>historic.verifyAndDecodeTransaction(jws)),
    currentTransaction:jws=>verify(()=>current.verifyAndDecodeTransaction(jws)),
    notification:jws=>verify(()=>current.verifyAndDecodeNotification(jws)),
    status:id=>client.getAllSubscriptionStatuses(id),
    renewal:jws=>current.verifyAndDecodeRenewalInfo(jws)
  };
}
