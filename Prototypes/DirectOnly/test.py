#!/usr/bin/env python3
"""Exercise one-shot discovery and a synthetic transfer on loopback only."""
import argparse
import os
from pathlib import Path
import re
import secrets
import shutil
import socket
import struct
import subprocess
import tempfile
import time
import uuid

LAB = Path(__file__).resolve().parents[2] / ".build/direct-lab"
APP = "org.example.HorizonDirectLab"
FRAMES = 12


def sim(*args):
    return subprocess.check_output(["xcrun", "simctl", *map(str, args)], text=True, timeout=30).strip()


def require(test, message):
    if not test:
        raise RuntimeError(message)


def read(path):
    return path.read_text().strip() if path.is_file() else ""


def wait_for(files, seconds, message):
    end = time.monotonic() + seconds
    while not all(file.exists() for file in files):
        require(time.monotonic() < end, message)
        time.sleep(0.02)


def stop(proc):
    if proc.poll() is None:
        proc.kill()
    proc.wait(timeout=3)


def reject_offers():
    # Stub only the two setup replies and the offer. No network beyond loopback.
    for target in ["setup", "self", "outside"]:
        with tempfile.TemporaryDirectory(dir=LAB) as tmp, socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as stub:
            root = Path(tmp)
            (root / "fixture").write_bytes(secrets.token_bytes(32))
            stub.bind(("127.0.0.1", 0))
            stub.settimeout(4)
            port = stub.getsockname()[1]
            peer = subprocess.Popen([LAB / "peer", root, "1", str(port), "none"])
            try:
                data, source = stub.recvfrom(128)
                require(len(data) == 20 and data[:4] == bytes.fromhex("00010000"), "Expected binding")
                mapping = struct.pack("!HI", source[1] ^ 0x2112, 0x7f000001 ^ 0x2112a442)
                stub.sendto(bytes.fromhex("0101000c") + data[4:] + bytes.fromhex("002000080001") + mapping, source)
                data, addr = stub.recvfrom(128)
                require(addr == source and data.startswith(b"HZQ1"), "Expected context request")
                stub.sendto(b"HZS1" + data[4:] + secrets.token_bytes(16), source)
                data, addr = stub.recvfrom(128)
                require(addr == source and data.startswith(b"HZM1"), "Expected lookup on original socket")
                # The client must reject all of these offers before it can send a proof.
                ip = "192.0.2.1" if target == "outside" else "127.0.0.1"
                candidate = {"setup": port, "self": source[1], "outside": 41000}[target]
                stub.sendto(b"HZR1" + data[39:] + socket.inet_aton(ip) + struct.pack("!H", candidate), source)
                require(peer.wait(timeout=4) == 1 and read(root / "result") == "unsafeEndpoint"
                        and not (root / "joined").exists(), "Invalid endpoint accepted")
            finally:
                stop(peer)
    print("PASS rejected coordinator, own socket and non-loopback offers", flush=True)


def trial(pair_secret, fault="none", device=None):
    # A new setup attempt, even for the same two test identities.
    with tempfile.TemporaryDirectory(dir=LAB) as tmp:
        host, viewer = Path(tmp) / "host", Path(tmp) / "viewer"
        if device:
            data = Path(sim("get_app_container", device, APP, "data"))
            viewer = data / "tmp" / str(uuid.uuid4()).upper()
        processes = []
        try:
            for root in [host, viewer]:
                root.mkdir(mode=0o700)
                with (root / "fixture").open("xb") as file:
                    file.write(pair_secret)
            helper = subprocess.Popen([LAB / "meet"], stdout=subprocess.PIPE, text=True)
            processes.append(helper)
            port = helper.stdout.readline().strip()
            require(port.isdigit(), "Setup did not bind")
            if device:
                sim("launch", "--terminate-running-process", device, APP, "--lab", port, viewer.name)
            else:
                processes.append(subprocess.Popen([LAB / "peer", viewer, "1", port, fault]))
            processes.append(subprocess.Popen([LAB / "peer", host, "0", port, "none"]))
            require(helper.wait(timeout=16) == 0, "Setup failed")
            summary = helper.stdout.read().strip()
            match = re.fullmatch(r"bindings=(\d+) offers=(\d+)", summary)
            require(match and min(map(int, match.groups())) >= 2, "Missing setup replies")
            wait_for([host / "joined", viewer / "joined"], 5, "Peer lookup failed")
            # No proof, frame, audio or input may precede coordinator exit.
            for root in [host, viewer]:
                for name in ["verified", "count", "result", "fixture"]:
                    require(not (root / name).exists(), f"Unexpected {name} before release")
            for root in [host, viewer]:
                (root / "offline").touch()
            wait_for([host / "result", viewer / "result"], 12, "Direct trial did not finish")
            results = [read(root / "result") for root in [host, viewer]]
            counts = [int(read(root / "count") or "0") for root in [host, viewer]]
            proofs = [(root / "verified").exists() for root in [host, viewer]]
            status, count, verified = {
                "none": ("ok", FRAMES, True),
                "ticket-only": ("noProof", 0, False),
                "silent": ("noProof", 0, False),
                "drop": ("interrupted", 1, True),
            }[fault]
            require(results == [status] * 2 and counts == [count] * 2 and proofs == [verified] * 2,
                    f"{fault} mismatch: {results}, counts={counts}, verified={proofs}")
            for proc in processes[1:]:
                require(proc.wait(timeout=3) == int(status != "ok"), "Unexpected exit status")
            target = "Mac → iPhone Simulator" if device else "Mac → Mac"
            print(f"PASS {target} [{fault}] • setup exited • {status} • {count} frames/audio/returns", flush=True)
            if device:
                # Only the dedicated synthetic trial is in the foreground.
                time.sleep(1.2)
                sim("io", device, "screenshot", LAB / "preview.png")
        finally:
            for proc in processes:
                stop(proc)
            if device and viewer.exists():
                shutil.rmtree(viewer)


def main():
    os.umask(0o077)
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--simulator", metavar="DEVICE", help="Name or UDID of a booted iPhone Simulator")
    args = parser.parse_args()
    reject_offers()
    pair = secrets.token_bytes(32)
    trial(pair)
    trial(pair, "ticket-only")
    trial(pair, "silent")
    trial(pair, "drop")
    trial(pair)  # A fresh rendezvous after losing a verified path.
    if args.simulator:
        device = args.simulator
        require(subprocess.run(["xcrun", "simctl", "get_app_container", device, APP, "app"],
                                   capture_output=True).returncode != 0,
                "A lab build already exists on this simulator. Choose a clean simulator.")
        sim("install", device, LAB / "DirectLab.app")
        try:
            trial(pair, device=device)
        finally:
            sim("uninstall", device, APP)


if __name__ == "__main__":
    main()
