#!/usr/bin/env python3
"""Mock Snapmaker U1 (Moonraker + camera-streamer) for NotchPrint stress tests. stdlib only.

  python3 mock_printer.py --port 8099 [--jpeg frame.jpg] [--epoch UNIXTIME] [--fps 30]

Stream chaos:  /webcam/stream.mjpg?chaos=MODE[&p=PROB]
  die stall garbage nolength drip truncate badjpeg http500 slowstart
  (garbage/truncate/badjpeg hit ~25% of frames; the others are per connection;
   p = probability that a connection is chaotic at all, default 1)
JSON chaos (global):  /__chaos?mode=off|500|timeout|badjson|empty|partialjson
Introspection:        /__stats  -> {"active":N,"total":N,...}
"""
import argparse, json, os, random, select, shutil, socket, struct, subprocess, tempfile
import threading, time, zlib
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import urlparse, parse_qs

ARGS = None
JPEG = b""
LOCK = threading.Lock()
STATS = {"active": 0, "total": 0, "requests": 0}
JSON_CHAOS = "off"
CYCLE = [("printing", 12.0), ("paused", 3.0), ("printing", 12.0), ("complete", 3.0), ("standby", 3.0)]
FILE = "stress_benchy_0.2mm_PLA.gcode"
START_B, END_B, SIZE_B, LAYERS = 1000, 101000, 103000, 100


def make_synthetic_jpeg():
    r = random.Random(1)
    body = bytes(r.getrandbits(8) for _ in range(120000)).replace(b"\xff", b"\xfe")
    return b"\xff\xd8\xff\xe0\x00\x10JFIF\x00\x01\x01\x00\x00\x01\x00\x01\x00\x00" + body + b"\xff\xd9"


def generate_jpeg():
    cache = os.path.join(tempfile.gettempdir(), "notchprint_mock_frame.jpg")
    if os.path.exists(cache) and os.path.getsize(cache) > 1000:
        return open(cache, "rb").read()
    try:
        w, h = 1280, 720
        rnd = random.Random(7)
        rows = []
        for y in range(h):
            row = bytearray(w * 3)
            for x in range(0, w * 3, 3):
                row[x] = (x // 12 + y) & 255
                row[x + 1] = (y // 3) & 255
                row[x + 2] = (x // 9) & 255
            for _ in range(60):
                row[rnd.randrange(w * 3)] = rnd.randrange(256)
            rows.append(b"\x00" + bytes(row))
        raw = b"".join(rows)

        def chunk(t, d):
            return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d) & 0xffffffff)
        png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)) + \
            chunk(b"IDAT", zlib.compress(raw, 1)) + chunk(b"IEND", b"")
        d = tempfile.mkdtemp()
        p = os.path.join(d, "f.png")
        open(p, "wb").write(png)
        subprocess.run(["sips", "-s", "format", "jpeg", p, "--out", cache], check=True,
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=20)
        shutil.rmtree(d, ignore_errors=True)
        return open(cache, "rb").read()
    except Exception:
        return make_synthetic_jpeg()


def tag_jpeg(jpeg, tag):
    """Insert a COM segment right after SOI so the two cameras are distinguishable."""
    com = tag.encode()
    return jpeg[:2] + b"\xff\xfe" + struct.pack(">H", len(com) + 2) + com + jpeg[2:]


def job(now):
    """Time-based job cycle: printing 0..0.5, paused, printing 0.5..1, complete, standby."""
    scale = ARGS.cycle_scale
    total = sum(d for _, d in CYCLE) * scale
    t = (now - ARGS.epoch) % total
    acc = 0.0
    for i, (s, d) in enumerate(CYCLE):
        d *= scale
        if t < acc + d or i == len(CYCLE) - 1:
            local = t - acc
            if s == "printing":
                base = 0.0 if i == 0 else 0.5
                printed = local if i == 0 else 12.0 * scale + local
                return s, base + 0.5 * local / d, printed
            if s == "paused":
                return s, 0.5, 12.0 * scale
            if s == "complete":
                return s, 1.0, 24.0 * scale
            return "standby", 0.0, 0.0
        acc += d


def status_json(now):
    state, prog, printed = job(now)
    active = state in ("printing", "paused")
    has_job = active or state == "complete"
    fname = FILE if has_job else ""
    pos = int(START_B + prog * (END_B - START_B)) if has_job else 0
    hot = active
    st = {
        "print_stats": {"filename": fname, "total_duration": printed, "print_duration": printed,
                        "filament_used": prog * 1234.5, "state": state, "message": "",
                        "info": {"total_layer": LAYERS if has_job else None,
                                 "current_layer": int(prog * LAYERS) if has_job else None}},
        "virtual_sdcard": {"file_path": "/home/lava/printer_data/gcodes/" + FILE if fname else None,
                           "progress": pos / SIZE_B if has_job else 0.0, "is_active": state == "printing",
                           "file_position": pos},
        "display_status": {"message": None, "progress": prog},
        "heater_bed": {"temperature": 60.0 if hot else 24.0, "target": 60.0 if hot else 0.0, "power": 0.3},
        "extruder": {"temperature": 220.1 if hot else 25.0, "target": 220.0 if hot else 0.0, "power": 0.2},
        "extruder1": {"temperature": 30.0, "target": 0.0, "power": 0.0},
        "extruder2": {"temperature": 29.0, "target": 0.0, "power": 0.0},
        "extruder3": {"temperature": 28.0, "target": 0.0, "power": 0.0},
    }
    return {"result": {"eventtime": now, "status": st}}


def cam(name, path, fps, service="mjpegstreamer-adaptive", uid="x"):
    return {"name": name, "location": "printer", "service": service, "enabled": True, "icon": "mdiWebcam",
            "target_fps": fps, "target_fps_idle": 5, "stream_url": path + "stream.mjpg" if service != "iframe" else path,
            "snapshot_url": path + "snapshot.jpg" if service != "iframe" else "", "flip_horizontal": False,
            "flip_vertical": False, "rotation": 0, "aspect_ratio": "16:9", "extra_data": {},
            "source": "database", "uid": uid}


WEBCAMS = {"result": {"webcams": [cam("case", "/webcam/", 30, uid="a1"), cam("usb", "/webcam2/", 15, uid="a2"),
                                  cam("gui", "/gui/", 15, "iframe", "a3")]}}


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, *a):
        pass

    def _send(self, code, body, ctype="application/json"):
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        global JSON_CHAOS
        u = urlparse(self.path)
        q = parse_qs(u.query)
        path = u.path
        with LOCK:
            STATS["requests"] += 1
        try:
            if path == "/__stats":
                with LOCK:
                    return self._send(200, json.dumps(dict(STATS, chaos=JSON_CHAOS)).encode())
            if path == "/__chaos":
                JSON_CHAOS = q.get("mode", ["off"])[0]
                return self._send(200, json.dumps({"chaos": JSON_CHAOS}).encode())
            if path in ("/webcam/stream.mjpg", "/webcam2/stream.mjpg"):
                return self.stream(path, q)
            if path in ("/webcam/snapshot.jpg", "/webcam2/snapshot.jpg"):
                tag = "CAM1" if path.startswith("/webcam/") else "CAM2"
                return self._send(200, tag_jpeg(JPEG, tag), "image/jpeg")
            if path.startswith("/server/") or path.startswith("/printer/"):
                return self.json_endpoint(path, q)
            self._send(404, b'{"error":"not found"}')
        except OSError:
            self.close_connection = True

    def json_endpoint(self, path, q):
        mode = JSON_CHAOS
        if mode == "500":
            return self._send(500, b'{"error":{"code":500,"message":"Internal Server Error"}}')
        if mode == "timeout":
            time.sleep(6)
            self.close_connection = True
            return
        if mode == "badjson":
            return self._send(200, b"<html><body>502 Bad Gateway \x00\xff</body></html>", "text/html")
        if mode == "empty":
            return self._send(200, b"")
        now = time.time()
        if path == "/server/info":
            body = {"result": {"klippy_connected": True, "klippy_state": "ready", "components": ["file_manager"],
                               "moonraker_version": "v0.9.3-mock", "api_version": [1, 5, 0]}}
        elif path == "/server/webcams/list":
            body = WEBCAMS
        elif path == "/server/files/metadata":
            body = {"result": {"filename": q.get("filename", [FILE])[0], "size": SIZE_B,
                               "estimated_time": 24 * ARGS.cycle_scale, "gcode_start_byte": START_B,
                               "gcode_end_byte": END_B, "layer_count": LAYERS, "object_height": 20.0}}
        elif path == "/printer/objects/query":
            body = status_json(now)
        else:
            return self._send(404, b'{"error":"not found"}')
        raw = json.dumps(body).encode()
        if mode == "partialjson":
            raw = raw[: max(1, len(raw) // 2)]
        self._send(200, raw)

    # ---- MJPEG ----
    def stream(self, path, q):
        camname = "CAM1" if path.startswith("/webcam/") else "CAM2"
        fps = ARGS.fps if camname == "CAM1" else ARGS.fps / 2
        chaos = q.get("chaos", [""])[0]
        if random.random() >= float(q.get("p", ["1"])[0]):
            chaos = ""
        with LOCK:
            STATS["active"] += 1
            STATS["total"] += 1
        try:
            self._stream(camname, fps, chaos)
        except OSError:
            pass
        finally:
            self.close_connection = True
            with LOCK:
                STATS["active"] -= 1

    def _client_gone(self):
        try:
            r, _, _ = select.select([self.connection], [], [], 0)
            if r:
                return self.connection.recv(1, socket.MSG_PEEK) == b""
        except OSError:
            return True
        return False

    def _stream(self, camname, fps, chaos):
        sock = self.connection
        sock.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
        if chaos == "http500":
            return self._send(500, b"camera busy", "text/plain")
        if chaos == "slowstart":
            end = time.time() + 3
            while time.time() < end:
                if self._client_gone():
                    return
                time.sleep(0.05)
        self.send_response(200)
        self.send_header("Content-Type", "multipart/x-mixed-replace; boundary=frame")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Connection", "close")
        self.end_headers()
        jpeg = tag_jpeg(JPEG, camname)
        interval = 1.0 / fps
        nxt = time.time()
        t0 = time.time()
        die_at = t0 + random.uniform(0.3, 2.0)
        stall_at = t0 + random.uniform(0.5, 1.5)
        rnd = random
        while True:
            now = time.time()
            if chaos == "die" and now >= die_at:
                hdr = b"--frame\r\nContent-Type: image/jpeg\r\nContent-Length: %d\r\n\r\n" % len(jpeg)
                sock.sendall(hdr + jpeg[: rnd.randrange(1, len(jpeg))])
                try:
                    sock.shutdown(socket.SHUT_RDWR)
                except OSError:
                    pass
                return
            if chaos == "stall" and now >= stall_at:
                end = now + 120
                while time.time() < end:
                    if self._client_gone():
                        return
                    time.sleep(0.1)
                return
            hdr_lines = [b"--frame", b"Content-Type: image/jpeg"]
            body = jpeg
            pre = b""
            declared = len(jpeg)
            if chaos == "garbage" and rnd.random() < 0.25:
                pre = bytes(rnd.getrandbits(8) for _ in range(rnd.randrange(1, 300))).replace(b"-", b"+")
                hdr_lines.insert(1, b"X-Junk: " + bytes(rnd.randrange(32, 127) for _ in range(rnd.randrange(1, 60))))
                if rnd.random() < 0.3:
                    hdr_lines.append(b"\x00\x01garbage-without-colon")
            if chaos == "truncate" and rnd.random() < 0.25:
                body = jpeg[: int(len(jpeg) * rnd.uniform(0.2, 0.9))]
            if chaos == "badjpeg" and rnd.random() < 0.25:
                body = b"\x00\x00" + bytes(rnd.getrandbits(8) for _ in range(len(jpeg) // 4)).replace(b"-", b"+")
                declared = len(body)
            if chaos != "nolength":
                hdr_lines.append(b"Content-Length: %d" % declared)
            data = pre + b"\r\n".join(hdr_lines) + b"\r\n\r\n" + body + b"\r\n"
            if chaos == "drip":
                i = 0
                while i < len(data):
                    n = rnd.randrange(1, 201)
                    sock.sendall(data[i:i + n])
                    i += n
                    time.sleep(0.0001)
            else:
                sock.sendall(data)
            nxt += interval
            d = nxt - time.time()
            if d > 0:
                time.sleep(d)
            elif d < -1:
                nxt = time.time()


def main():
    global ARGS, JPEG
    ap = argparse.ArgumentParser()
    ap.add_argument("--port", type=int, default=8099)
    ap.add_argument("--jpeg")
    ap.add_argument("--fps", type=float, default=30.0)
    ap.add_argument("--epoch", type=float, default=time.time())
    ap.add_argument("--cycle-scale", type=float, default=1.0)
    ARGS = ap.parse_args()
    JPEG = open(ARGS.jpeg, "rb").read() if ARGS.jpeg else generate_jpeg()
    assert JPEG[:2] == b"\xff\xd8" and JPEG[-2:] == b"\xff\xd9", "not a JPEG"
    ThreadingHTTPServer.daemon_threads = True
    ThreadingHTTPServer.allow_reuse_address = True
    ThreadingHTTPServer.request_queue_size = 256
    srv = ThreadingHTTPServer(("127.0.0.1", ARGS.port), Handler)
    print("mock_printer ready on", ARGS.port, "jpeg bytes", len(JPEG), flush=True)
    try:
        srv.serve_forever()
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()
