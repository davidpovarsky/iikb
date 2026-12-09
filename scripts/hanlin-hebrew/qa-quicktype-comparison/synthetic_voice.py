# Stand-in for Listener, only on an explicitly designated isolated simulator.
# Implements the existing app/keyboard test protocol (see scripts/voiceapp.py).
import fcntl, json, math, os, struct, subprocess, sys, tempfile, time, uuid
from pathlib import Path
assert len(sys.argv) == 3 and sys.argv[2] == "--isolated-qa", "Explicit isolated simulator acknowledgement required"
sim = sys.argv[1]
group = Path(subprocess.check_output(["xcrun", "simctl", "get_app_container", sim, "com.itorah.niv", "group.com.itorah.niv"], text=True).strip())
assert "/CoreSimulator/Devices/" + sim + "/" in str(group)
assert "Containers/Shared/AppGroup" in str(group)
lib = group / "Library"
prefix = "com.itorah.niv.dictation"
status = lib / "dictation.json"
old = status.read_bytes() if status.exists() else None
if old is not None:
    prior = json.loads(old)
    assert not prior.get("listening") and not prior.get("writing"), "Not an idle QA group"
def notify(*args):
    return subprocess.check_output(["xcrun", "simctl", "spawn", sim, "notifyutil", *args], text=True, timeout=10)
def atomic(path, data):
    with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as f:
        f.write(data)
        name = f.name
    os.replace(name, path)
def publish(listening=False, writing=()):
    atomic(status, json.dumps({"listening": listening, "writing": list(writing)}).encode())
    notify("-p", prefix)
def waiter(signal):
    return subprocess.Popen(["xcrun", "simctl", "spawn", sim, "notifyutil", "-1", prefix + "." + signal], stdout=subprocess.DEVNULL)
note = None
start = finish = None
with (lib / "mic.lock").open("a+b") as lock:
    fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
    try:
        start = waiter("start")
        publish()
        print("FIXTURE_READY", flush=True)
        if start.wait(timeout=95) != 0:
            raise RuntimeError("start wait failed")
        finish = waiter("finish")
        publish(listening=True)
        print("FIXTURE_START", flush=True)
        began = time.monotonic()
        while finish.poll() is None:
            elapsed = time.monotonic() - began
            if elapsed > 20: raise RuntimeError("stop not received")
            bits = struct.unpack("<I", struct.pack("<f", 0.04 + 0.08 * abs(math.sin(elapsed * 7))))[0]
            notify("-s", prefix + ".level", str(int(elapsed * 1000) << 32 | bits))
            notify("-p", prefix + ".level")
            time.sleep(0.12)
        if finish.returncode != 0: raise RuntimeError("finish wait failed")
        keyboard = int(notify("-g", prefix + ".finish").split()[-1])
        assert keyboard > 0
        publish(writing=[round(time.monotonic() - began, 2)])
        print("FIXTURE_FINISH", flush=True)
        time.sleep(1.5)
        notes = lib / "notes"
        notes.mkdir(exist_ok=True)
        note = notes / ("%020d-%s.json" % (time.time_ns(), uuid.uuid4()))
        text = "בדיקת הכתבה סינתטית"
        atomic(note, json.dumps({"heard":{"_0":text,"plain":text,"keyboard":keyboard,"id":str(uuid.uuid4()),"localeIdentifier":"he_IL"}},ensure_ascii=False).encode())
        publish()
        print("FIXTURE_NOTE", flush=True)
    finally:
        for p in [start, finish]:
            if p is not None and p.poll() is None: p.terminate()
        if old is not None: atomic(status, old)
        elif status.exists(): status.unlink()
        fcntl.flock(lock, fcntl.LOCK_UN)
        notify("-p", prefix)
# Wait for actual extension to consume only our synthetic note.
if note is not None:
    for _ in range(50):
        if not note.exists():
            print("FIXTURE_CONSUMED", flush=True)
            break
        time.sleep(0.2)
    else:
        note.unlink(missing_ok=True)
        raise RuntimeError("Synthetic note was not consumed")
