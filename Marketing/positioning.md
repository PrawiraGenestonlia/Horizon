# Horizon · Your Mac at home

**Your Mac at home.**

See how your Mac is doing from your phone. Use Monitor for a private check-in. Open the desktop when you need to act.

Use the [product tour](index.html) to show the product and the [brand guide](Brand.md) to prepare screenshots and copy. This is a private beta. The [commercial launch plan](LAUNCH.md) covers the offer, distribution, capacity and pilot criteria.

## Who will want it first?

Start with people who already leave a Mac running for hours. A Mac mini owner running a local coding agent and a creator exporting a long video have the same question when they leave the room. “Is everything still going, or does it need me?”

Lead with the Mac’s availability and health. Use **personal home server** in search, guides and technical coverage. Describe the AI use case as **check on AI work running on your Mac**. Someone who has never configured a server should still understand the first screen.

Show the Mac’s current state on **Home**. Pair a phone, then tap **Monitor** for the first live check-in. Keep **Health → Checks** for people who want to watch a specific app, drive or command.

## Two ways to use Horizon

Start on **Home**. It shows whether the Mac is ready and what needs attention. Expand **Mac health** for readings or **Power & startup** for sleep and startup. Choose **Devices** to pair a phone and manage its permissions. **Advanced** holds the encrypted fallback control.

Show Monitor and Open Desktop together for a paired Mac. Make the difference between checking and controlling it clear before asking for access.

Follow the [brand palette](Brand.md) for the cool white and deep navy surfaces. Use blue for actions and reserve the warm sun for the mark and the device artwork. Keep green for healthy readings, amber for warnings and red for destructive actions. Use real app layouts with fictional names and sample data for demos. Distinguish a device the user trusts from a device they can reach right now.

## Copy for the store

**Name** — Horizon: Your Mac at Home

**Subtitle** — Keep awake, monitor & control

**Opening paragraph**

Your Mac can keep working while you make dinner. Start a long task in the app you already use, let the display sleep and check in from your phone. If a dialog needs an answer, you can see it and respond.

**Screenshot sequence**

1. **Your Mac at home.** Show the Mac dashboard with power and health first.
2. **Let the display sleep.** Show the plug-in setting with the difference between power and battery visible.
3. **See how your Mac is doing.** Show a live Monitor reading from a paired Mac. Make the reading time and health summary legible.
4. **Check on your AI run.** Show an approved view of a local model app with a fictional prompt. The app running the job supplies its progress.
5. **Step in when you need to.** Show a phone dismissing a harmless export dialog with keyboard and mouse permission.
6. **Your devices try a direct connection first.** Show **Devices** with sample names. Explain when encrypted fallback is used, its limits and where to turn it off.
7. **Device settings.** Show desktop and monitoring permissions together on the Mac.

**Launch demo, 20 seconds**

Start an export in a video editor. Turn on Keep awake on power. Cut to dinner, then an iPhone showing the export in the actual editor during a paired session. Finish on “Your Mac at home.” For the developer version, swap the video editor for a local coding agent asking the user to review a proposed edit. Show the person making the decision.

## Why someone would renew

Consider a paid plan when Horizon can answer **which job needs me?** without making the owner repeatedly open the desktop. The best initial paid feature is a reliable, private alert when a selected task finishes, fails or needs a decision.

One subscription for Horizon on Mac. The proposed US price is **$4.99 monthly or $49.99 annually**, with one **14-day trial**. The iPhone companion is free. Neither beta app collects payment. See the [launch gates](LAUNCH.md).

A price is a hypothesis. Keep consent, encryption and the ability to pause or revoke access available to everyone. Preserve existing access when a plan expires. Apple requires ongoing value for auto-renewing subscriptions. See [App Review Guidelines §3.1.2(a)](https://developer.apple.com/app-store/review/guidelines/#subscriptions).

## What to prove next

1. **One native integration.** The beta tracks a command’s exit or an app closing. Test one agent or export tool with explicit progress and approval events. CPU activity alone cannot prove a job is running. Show “Last update” and mark stale information as unknown.
2. **An independent health check.** Time the new biometric check on physical phones with keyboard permission off. Test refusal, expiry and handoff separately.
3. **An alert people trust.** Test a neutral, optional “Your Mac needs you” notification with explicit consent and clear delivery limits. Keep prompts, filenames and logs local. Authenticate before revealing details. Validate across sleep, locked Macs and mobile network changes before promising delivery.
4. **An honest way back.** Show the time of the last successful contact and a direct connection check. Make it obvious when someone must sign in at the Mac. A notification cannot guarantee a route for control.

Test the pitch with ten people who already leave jobs running. Show just the first screen for five seconds. Ask what they would use it for, then watch them prepare a Mac for an unattended export. Aim for eight who can explain the benefit and finish setup unaided. After a week, ask what they checked, how often they took action and which missed event would have justified paying. Test the price against real use before building a paywall.

## Claims to keep precise

- **Power** — Idle sleep prevention is optional and requires external power. Unplugging, stopping hosting, quitting or excess heat can pause protection. Closed-lid hosting and the virtual display are local development options. Leave them out of general availability claims.
- **Reachability** — Pair on the same trusted network. An awake Mac running Horizon can share approved health readings while locked. Desktop control requires an unlocked Mac. Remote unlock depends on the Mac’s sign-in state and the device’s permissions. Some networks block direct connections. No automatic unlock or guaranteed 24/7 access.
- **Health** — Alerts are local to the Mac. With separate permission and biometric approval, Monitor shows live readings in the foreground without opening the desktop. Existing one-time approvals stay limited to a single reading. The in-session Share Mac Health setting remains separate. There is no background phone alert service.
- **AI** — Horizon can follow a command’s exit result and show the app running an agent. It does not host models, run agents, certify progress or read prompts to generate status.
- **Privacy** — Discovery may use an internet service. Connections start direct. Supported devices start with encrypted fallback on and respect previous opt-outs. If a direct path fails, Cloudflare can carry encrypted traffic and see addresses, timing and volume. Either device can turn it off in Advanced. The software running a job may have separate data practices. Keep the beta label until the release and security reviews are complete.
