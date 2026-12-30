import {DurableObject} from "cloudflare:workers";
import discovery from "../worker.mjs";
export {Meeting,AlertBudget} from "../worker.mjs";
import {configured,enroll,receiveNotice,routeSettings,hostLimit} from "./membership.mjs";
import {appleProvider,billingReady} from "./provider.mjs";

// One strongly consistent partition per app-scoped Apple account. Multiple
// Macs have independent keys, pairing and expiry. No email or receipt on disk.
export class StoreAccount extends DurableObject {
  constructor(ctx,env) {
    super(ctx,env);
    this.sql=ctx.storage.sql;
    // On eviction outstanding lookups must start again, never inherit a
    // matching initial counter. This token stays inside the Worker.
    this.revision=crypto.randomUUID();
  }
  generation() { return this.revision; }
  beginNotice(period) {
    this.revision=crypto.randomUUID();
    return this.hasPeriod(period);
  }
  // An unknown account lookup must not create any persistent account data.
  hasState() {
    return this.sql.exec("SELECT 1 FROM sqlite_master WHERE type='table' AND name='leases'").toArray().length>0;
  }
  prepare() {
    this.sql.exec("CREATE TABLE IF NOT EXISTS leases (host TEXT PRIMARY KEY, period TEXT, checked INTEGER, issued INTEGER, until INTEGER, alerts INTEGER, connections INTEGER)");
    this.sql.exec("CREATE TABLE IF NOT EXISTS withdrawn (period TEXT PRIMARY KEY, checked INTEGER)");
  }
  async cleanupBy(seconds) {
    const next=(seconds+1)*1000;
    const scheduled=await this.ctx.storage.getAlarm();
    if (scheduled===null || scheduled>next) await this.ctx.storage.setAlarm(next);
  }
  // This method is called only on the single capacity partition. The other
  // partitions contain account-specific approvals. Key possession and Apple
  // verification are checked before any slot is requested.
  async reserveHost(host,until) {
    const limit=hostLimit(this.env);
    if (limit===null || !/^host-v1:[0-9a-f]{64}$/.test(host) || !Number.isSafeInteger(until)) return false;
    const before=Math.floor(Date.now()/1000);
    if (until<=before || until>before+1800) return false;
    await this.cleanupBy(until);
    // No await between counting and reserving. Allow an existing host to
    // renew at capacity. A delayed cleanup alarm cannot occupy a free slot.
    const now=Math.floor(Date.now()/1000);
    if (until<=now) return false;
    this.sql.exec("CREATE TABLE IF NOT EXISTS slots (host TEXT PRIMARY KEY, until INTEGER)");
    const current=this.sql.exec("SELECT until FROM slots WHERE host=?",host).toArray()[0];
    if (!current || current.until<=now) {
      if (this.sql.exec("SELECT COUNT(*) AS n FROM slots WHERE until>?",now).one().n>=limit) return false;
    } else if (current.until>=until) return true;
    this.sql.exec("INSERT INTO slots VALUES (?,?) ON CONFLICT(host) DO UPDATE SET until=excluded.until",host,until);
    return true;
  }
  async admit({host,period,now,issued,until,alerts,connections,generation}) {
    const seconds=Math.floor(Date.now()/1000);
    if (generation!==this.revision || until<=seconds || until>seconds+1800 || Math.abs(issued-seconds)>45) return false;
    // Schedule cleanup before writing. A failure never leaves a permanent row.
    await this.cleanupBy(until);
    const checked=Math.floor(Date.now()/1000);
    if (generation!==this.revision || until<=checked || Math.abs(issued-checked)>45) return false;
    this.prepare();
    // Do this *after* the last await. An Apple lookup begun before a refund
    // can finish after it, even for a Mac with no prior row in this account.
    if (this.sql.exec("SELECT 1 FROM withdrawn WHERE period=? AND checked>=?",period,now).toArray().length)
      return false;
    const result=this.sql.exec("INSERT INTO leases VALUES (?,?,?,?,?,?,?) ON CONFLICT(host) DO UPDATE SET period=excluded.period, checked=excluded.checked, issued=excluded.issued, until=excluded.until, alerts=excluded.alerts, connections=excluded.connections WHERE excluded.issued>leases.issued AND excluded.checked>leases.checked RETURNING host",
      host,period,now,issued,until,Number(alerts),Number(connections));
    return result.toArray().length===1;
  }
  async invalidate(period,now) {
    await this.cleanupBy(Math.floor(now/1000)+1800);
    this.revision=crypto.randomUUID();
    this.prepare();
    this.sql.exec("INSERT INTO withdrawn VALUES (?,?) ON CONFLICT(period) DO UPDATE SET checked=MAX(checked,excluded.checked)",period,now);
    this.sql.exec("UPDATE leases SET until=0, checked=? WHERE period=? AND checked<=?",now,period,now);
  }
  hasPeriod(period) {
    return this.hasState() && this.sql.exec("SELECT 1 FROM leases WHERE period=? AND until>? LIMIT 1",
      period,Math.floor(Date.now()/1000)).toArray().length===1;
  }
  connectionDeadline(host) {
    if (!this.hasState()) return 0;
    const row=this.sql.exec("SELECT until FROM leases WHERE host=? AND connections=1 AND until>?",
      host,Math.floor(Date.now()/1000)).toArray()[0];
    return row ? row.until*1000 : 0;
  }
  permits(host,scope) {
    if (!this.hasState()) return false;
    const row=this.sql.exec("SELECT * FROM leases WHERE host=? AND until>?",host,Math.floor(Date.now()/1000)).toArray()[0];
    return !!row && (scope==="alert"?row.alerts===1:["wait","bridge"].includes(scope)&&row.connections===1);
  }
  async alarm() {
    const now=Math.floor(Date.now()/1000);
    if (this.sql.exec("SELECT 1 FROM sqlite_master WHERE type='table' AND name='slots'").toArray().length) {
      this.sql.exec("DELETE FROM slots WHERE until<=?",now);
      const next=this.sql.exec("SELECT MIN(until) AS due FROM slots").one().due;
      if (next!==null) await this.ctx.storage.setAlarm((next+1)*1000);
      return;
    }
    if (!this.hasState()) return;
    this.sql.exec("DELETE FROM leases WHERE until<=?",now);
    this.sql.exec("DELETE FROM withdrawn WHERE checked<=?",(now-1800)*1000);
    const next=this.sql.exec("SELECT MIN(until) AS due FROM (SELECT until FROM leases UNION ALL SELECT checked/1000+1800 FROM withdrawn)").one().due;
    if (next!==null) await this.ctx.storage.setAlarm((next+1)*1000);
  }
}
export default {
  async fetch(request,env) {
    const url=new URL(request.url);
    if (url.protocol==="https:" && !url.search &&
        (url.pathname==="/membership" || url.pathname.startsWith("/membership/"))) {
      const settings=routeSettings(env,url.pathname);
      if (!settings) return new Response(null,{status:404,headers:{"Cache-Control":"no-store"}});
      const notice=url.pathname.endsWith("/notifications");
      if (notice && settings.STORE_NOTIFICATIONS!=="enabled")
        return new Response(null,{status:404,headers:{"Cache-Control":"no-store"}});
      // A client can skip HEAD. Refuse all bodies before reading a receipt
      // when a deployment is staged or a key rotation is incomplete.
      if (!configured(settings) || hostLimit(settings)===null || !await billingReady(settings))
        return new Response(null,{status:503,headers:{"Cache-Control":"no-store","Retry-After":"300"}});
      if (notice) return receiveNotice(request,settings,appleProvider);
      if (request.method==="HEAD")
        return new Response(null,{status:204,headers:{"Cache-Control":"no-store",
          "X-HZ-Store":settings.STORE_ENVIRONMENT}});
      return enroll(request,settings,appleProvider);
    }
    return discovery.fetch(request,env);
  }
};
