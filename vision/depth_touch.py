"""iPhone/iPad LiDAR 깊이 -> 꼬마 테이블(Godot) 터치 + 손 영역 브리지

폰의 '깊이 스트림' 앱(ios/)이 Wi-Fi로 보내는 깊이 영상을 받아서
  - 테이블 면보다 높은 것(손·팔·장난감) = 손 영역 다각형 "h"
  - 테이블에 거의 닿은 부분(높이 3.5cm 이하)  = 터치 "t"
로 바꿔 웹캠 브리지와 같은 형식으로 UDP(127.0.0.1:4242)에 보낸다.

사용:
  python depth_touch.py --phone 192.168.0.23   # 폰 앱 화면에 보이는 주소 (한 번 넣으면 기억)
  python depth_touch.py                         # 지난번 주소로
  python depth_touch.py --calib                 # 보정 다시
  python depth_touch.py --sim                   # 폰 대신 시뮬레이터(phone_sim.py)에 접속

보정 (처음 한 번, 폰을 옮기면 다시):
  1) 테이블 위를 비우고 SPACE  -> 빈 테이블 깊이를 찍어 테이블 면(평면)을 구함
  2) 게임 테이블에 뜨는 색깔 점 4개를 빨강 -> 초록 -> 파랑 -> 보라 순서로 클릭 -> Enter

미리보기 키: c = 다시 보정, ] / [ = 터치 높이 +/-, = / - = 물체 감지 높이 +/-, q = 종료
"""

from __future__ import annotations

import argparse
import json
import math
import socket
import struct
import sys
import threading
import time
import zlib
from pathlib import Path

import cv2
import numpy as np

from hand_touch import MARKERS, MARKER_BGR, MARKER_NAMES, TABLE_R, Tracker

HERE = Path(__file__).resolve().parent
CALIB_PATH = HERE / "depth_calib.json"
SCALE = 3  # 미리보기 확대 배율 (256x192 -> 768x576)


# ---------------------------------------------------------------- 수신
def _inflate(b: bytes) -> bytes:
    try:
        return zlib.decompress(b, -15)  # 헤더 없는 raw DEFLATE (Apple COMPRESSION_ZLIB)
    except zlib.error:
        return zlib.decompress(b)


def decode(hdr: dict, payload: bytes) -> dict:
    w, h = hdr["w"], hdr["h"]
    off = 0

    def part(n):
        nonlocal off
        b = payload[off:off + n]
        off += n
        return _inflate(b) if n else None

    d = part(hdr["dl"])
    c = part(hdr["cl"])
    g = part(hdr["gl"])
    out = {"w": w, "h": h, "K": (hdr["fx"], hdr["fy"], hdr["cx"], hdr["cy"]), "n": hdr.get("n", 0)}
    out["depth"] = (np.frombuffer(d, "<u2").reshape(h, w).astype(np.float32) / 1000.0) if d else None
    out["conf"] = np.frombuffer(c, np.uint8).reshape(h, w) if c else None
    out["gray"] = np.frombuffer(g, np.uint8).reshape(hdr["gh"], hdr["gw"]) if g else None
    return out


class PhoneStream(threading.Thread):
    """폰 앱(TCP 서버)에 접속해 최신 프레임을 계속 받아 둔다. 끊기면 다시 접속."""

    def __init__(self, host: str, port: int):
        super().__init__(daemon=True)
        self.host, self.port = host, port
        self.latest = None
        self.gray = None   # 흑백은 가끔 오므로 마지막 것을 따로 보관
        self.count = 0
        self.state = "connecting"
        self.lock = threading.Lock()

    def _recv(self, s, n):
        buf = bytearray()
        while len(buf) < n:
            chunk = s.recv(n - len(buf))
            if not chunk:
                raise ConnectionError("closed")
            buf += chunk
        return bytes(buf)

    def run(self):
        while True:
            try:
                with socket.create_connection((self.host, self.port), timeout=3) as s:
                    s.settimeout(5)
                    self.state = "connected"
                    while True:
                        if self._recv(s, 4) != b"DPT1":
                            raise ConnectionError("bad magic")
                        (hl,) = struct.unpack("<I", self._recv(s, 4))
                        hdr = json.loads(self._recv(s, hl))
                        payload = self._recv(s, hdr["dl"] + hdr["cl"] + hdr["gl"])
                        f = decode(hdr, payload)
                        with self.lock:
                            if f["gray"] is not None:
                                self.gray = f["gray"]
                            if f["depth"] is not None:
                                self.latest = f
                                self.count += 1
            except (OSError, ConnectionError, ValueError) as e:
                self.state = f"reconnecting ({e.__class__.__name__})"
                time.sleep(1.0)

    def frame(self):
        with self.lock:
            return self.latest, self.gray


# ---------------------------------------------------------------- 기하
_ray_cache: dict = {}


def rays(w, h, K):
    key = (w, h) + tuple(round(v, 3) for v in K)
    if key not in _ray_cache:
        fx, fy, cx, cy = K
        u, v = np.meshgrid(np.arange(w, dtype=np.float32), np.arange(h, dtype=np.float32))
        _ray_cache.clear()
        _ray_cache[key] = np.stack([(u - cx) / fx, (v - cy) / fy, np.ones_like(u)], -1)
    return _ray_cache[key]


def fit_plane(pts: np.ndarray):
    """최소제곱 평면 + 바깥값 두 번 걸러내기. (원점, 단위 법선)"""
    for _ in range(3):
        o = pts.mean(0)
        _, _, vt = np.linalg.svd(pts - o, full_matrices=False)
        n = vt[2]
        dist = np.abs((pts - o) @ n)
        keep = dist < max(0.01, np.percentile(dist, 80))
        if keep.sum() < 50:
            break
        pts = pts[keep]
    return o, n / np.linalg.norm(n)


class Geometry:
    """깊이 화소 -> (테이블 좌표, 테이블 면 위 높이)"""

    def __init__(self, d: dict):
        self.o = np.float32(d["o"])
        self.n = np.float32(d["n"])
        self.e1 = np.float32(d["e1"])
        self.e2 = np.float32(d["e2"])
        self.H = np.float64(d["H"])
        self.Hinv = np.linalg.inv(self.H)

    def map(self, X: np.ndarray):
        rel = X - self.o
        a = rel @ self.e1
        b = rel @ self.e2
        hgt = rel @ self.n
        H = self.H
        w = H[2, 0] * a + H[2, 1] * b + H[2, 2]
        tx = (H[0, 0] * a + H[0, 1] * b + H[0, 2]) / w
        ty = (H[1, 0] * a + H[1, 1] * b + H[1, 2]) / w
        return tx.astype(np.float32), ty.astype(np.float32), hgt.astype(np.float32)

    def table_to_pixel(self, pts, K):
        """테이블 좌표 점들 -> 깊이 화소 (미리보기용)"""
        fx, fy, cx, cy = K
        q = cv2.perspectiveTransform(np.float32(pts).reshape(-1, 1, 2), self.Hinv).reshape(-1, 2)
        X = self.o + q[:, :1] * self.e1 + q[:, 1:] * self.e2
        return np.stack([fx * X[:, 0] / X[:, 2] + cx, fy * X[:, 1] / X[:, 2] + cy], 1)


def build_geometry(bg: np.ndarray, K, clicks: list) -> dict:
    """빈 테이블 깊이 bg 와 클릭한 색깔 점 4개(깊이 화소 좌표)로 테이블 좌표계 만들기"""
    h, w = bg.shape
    R = rays(w, h, K)
    X = R * bg[..., None]
    # 테이블 면: 색깔 점 4개를 잇는 사각형 안쪽(조금 넓게)의 빈 테이블 깊이로 평면 맞춤
    c = np.mean(clicks, 0)
    quad = np.int32([(np.float32(p) - c) * 1.15 + c for p in clicks])
    m = np.zeros((h, w), np.uint8)
    cv2.fillConvexPoly(m, cv2.convexHull(quad), 1)
    sel = (m > 0) & (bg > 0.05)
    if sel.sum() < 100:
        raise ValueError("테이블 깊이를 충분히 읽지 못했습니다")
    o, n = fit_plane(X[sel])
    if np.dot(n, -o) < 0:  # 법선은 카메라 쪽(위)을 향하게
        n = -n
    # 클릭한 점의 시선이 테이블 면과 만나는 3D 점
    P = []
    for (u, v) in clicks:
        r = R[int(round(v)), int(round(u))]
        t = np.dot(o, n) / np.dot(r, n)
        P.append(r * t)
    P = np.float32(P)
    o = P.mean(0)
    e1 = P[1] - P[3]               # 9시 -> 3시 방향
    e1 = e1 - np.dot(e1, n) * n
    e1 /= np.linalg.norm(e1)
    e2 = np.cross(n, e1)
    q = np.float32([[np.dot(p - o, e1), np.dot(p - o, e2)] for p in P])
    H = cv2.getPerspectiveTransform(q, MARKERS)
    size = float(np.mean([np.linalg.norm(P[i] - P[(i + 2) % 4]) for i in range(2)])) / 0.76
    print(f"[보정] 테이블 지름 약 {size * 100:.0f} cm, 카메라~테이블 {float(np.linalg.norm(o)) * 100:.0f} cm")
    return {"o": o.tolist(), "n": n.tolist(), "e1": e1.tolist(), "e2": e2.tolist(), "H": H.tolist()}


# ---------------------------------------------------------------- 설정
DEFAULTS = {"obj_h": 0.015, "touch_h": 0.035}


def read_settings() -> dict:
    if CALIB_PATH.exists():
        try:
            return json.loads(CALIB_PATH.read_text(encoding="utf-8"))
        except ValueError:
            pass
    return {}


def write_settings(d: dict) -> None:
    CALIB_PATH.write_text(json.dumps(d, ensure_ascii=False, indent=1), encoding="utf-8")


# ---------------------------------------------------------------- 보정 화면
def heat(depth_or_h, lo, hi):
    v = np.clip((depth_or_h - lo) / (hi - lo), 0, 1)
    img = cv2.applyColorMap((v * 255).astype(np.uint8), cv2.COLORMAP_TURBO)
    return img


def banner(img, text, color=(255, 255, 255)):
    cv2.rectangle(img, (0, 0), (img.shape[1], 40), (0, 0, 0), -1)
    cv2.putText(img, text, (10, 28), cv2.FONT_HERSHEY_SIMPLEX, 0.62, color, 2)


def calibrate(stream: PhoneStream, win: str, ping, auto_clicks=None) -> dict:
    # 1) 빈 테이블
    print("[보정] 1) 테이블 위를 비우고 SPACE")
    while auto_clicks is None:
        f, _ = stream.frame()
        if f is None:
            view = np.zeros((192 * SCALE, 256 * SCALE, 3), np.uint8)
            banner(view, f"Waiting for phone ... {stream.state}")
        else:
            view = cv2.resize(heat(f["depth"], 0.3, 2.5), None, fx=SCALE, fy=SCALE,
                              interpolation=cv2.INTER_NEAREST)
            banner(view, "1) Clear the table, then press SPACE   (q = quit)")
        cv2.imshow(win, view)
        k = cv2.waitKey(30) & 0xFF
        if k == 32 and f is not None:
            break
        if k in (27, ord("q")):
            sys.exit(0)
    while stream.frame()[0] is None:
        time.sleep(0.05)
    stack, last = [], -1
    while len(stack) < 20:  # 20프레임 중앙값 = 떨림 없는 빈 테이블
        f, _ = stream.frame()
        if f["n"] != last:
            last = f["n"]
            d = f["depth"].copy()
            if f["conf"] is not None:
                d[f["conf"] < 1] = np.nan
            d[d <= 0] = np.nan
            stack.append(d)
        time.sleep(0.01)
    bg = np.nan_to_num(np.nanmedian(np.stack(stack), 0), nan=0.0).astype(np.float32)
    K = f["K"]
    w, h = f["w"], f["h"]

    # 2) 색깔 점 클릭 (흑백 카메라 영상 위)
    clicks: list = list(auto_clicks) if auto_clicks else []

    def on_mouse(ev, x, y, *_):
        if ev == cv2.EVENT_LBUTTONDOWN and len(clicks) < 4:
            clicks.append((x / SCALE, y / SCALE))

    if not auto_clicks:
        cv2.setMouseCallback(win, on_mouse)
    geo = None
    while True:
        ping()
        _, gray = stream.frame()
        if gray is not None:
            view = cv2.cvtColor(cv2.resize(gray, (w * SCALE, h * SCALE)), cv2.COLOR_GRAY2BGR)
        else:
            view = cv2.resize(heat(bg, 0.3, 2.5), None, fx=SCALE, fy=SCALE, interpolation=cv2.INTER_NEAREST)
        if len(clicks) < 4:
            i = len(clicks)
            cv2.circle(view, (24, 60), 14, MARKER_BGR[i], -1)
            banner(view, f"2) Click the {MARKER_NAMES[i]} dot ({i + 1}/4)   r = redo")
        else:
            if geo is None:
                try:
                    raw = build_geometry(bg, K, clicks)
                    geo = Geometry(raw)
                    geo.raw = raw
                except ValueError as e:
                    print("[보정]", e)
                    clicks.clear()
            banner(view, "Table outline OK?  Enter = save   r = redo")
        for i, (u, v) in enumerate(clicks):
            cv2.circle(view, (int(u * SCALE), int(v * SCALE)), 9, MARKER_BGR[i], -1)
        if geo is not None:
            draw_outline(view, geo, K)
        if auto_clicks:
            return geo.raw
        cv2.imshow(win, view)
        k = cv2.waitKey(30) & 0xFF
        if k == ord("r"):
            clicks.clear()
            geo = None
        elif k in (13, 10, 32) and geo is not None:
            cv2.setMouseCallback(win, lambda *a: None)
            return geo.raw
        elif k in (27, ord("q")):
            sys.exit(0)


def draw_outline(view, geo: Geometry, K):
    ang = np.linspace(0, 2 * math.pi, 72)
    circ = np.stack([np.cos(ang) * TABLE_R, np.sin(ang) * TABLE_R], 1)
    px = geo.table_to_pixel(circ, K) * SCALE
    cv2.polylines(view, [px.astype(np.int32)], True, (255, 255, 0), 2)


# ---------------------------------------------------------------- 인식
def detect(f: dict, geo: Geometry, obj_h: float, touch_h: float):
    """반환: 손 영역 다각형들(테이블 좌표, 평평한 목록), 터치 후보 점들, 높이맵, 물체 마스크, 윤곽(화소)"""
    d = f["depth"]
    h, w = d.shape
    valid = d > 0.05
    if f["conf"] is not None:
        valid &= f["conf"] >= 1
    X = rays(w, h, f["K"]) * d[..., None]
    tx, ty, hgt = geo.map(X)
    on_table = tx * tx + ty * ty < (TABLE_R * 1.1) ** 2
    obj = valid & on_table & (hgt > obj_h) & (hgt < 0.8)
    m = obj.astype(np.uint8)
    k3 = np.ones((3, 3), np.uint8)
    m = cv2.morphologyEx(m, cv2.MORPH_OPEN, k3)
    m = cv2.morphologyEx(m, cv2.MORPH_CLOSE, k3)
    n, lab, stats, _ = cv2.connectedComponentsWithStats(m, 8)
    keep = np.zeros(n, bool)
    keep[1:] = stats[1:, cv2.CC_STAT_AREA] >= 12
    m = keep[lab].astype(np.uint8)

    polys, contours_px = [], []
    cs, _ = cv2.findContours(m, cv2.RETR_EXTERNAL, cv2.CHAIN_APPROX_NONE)
    for c in cs:
        c = cv2.approxPolyDP(c, 1.0, True).reshape(-1, 2)
        if len(c) < 3:
            continue
        contours_px.append(c)
        xs, ys = c[:, 0], c[:, 1]
        poly = np.stack([tx[ys, xs], ty[ys, xs]], 1)
        polys.append([round(float(v), 1) for v in poly.reshape(-1)])

    # 터치: 물체(덩어리)마다, 안쪽(가장자리 깊이 번짐 제외)에서 테이블에 거의 닿은 부분의 중심 하나
    inner = cv2.erode(m, k3) > 0
    low = inner & (hgt < touch_h)
    n2, lab2 = cv2.connectedComponents(m, connectivity=8)
    touches = []
    for i in range(1, n2):
        sel = low & (lab2 == i)
        if sel.sum() >= 4:
            touches.append(np.float32([tx[sel].mean(), ty[sel].mean()]))
    return polys, touches, hgt, m, contours_px


# ---------------------------------------------------------------- 메인
def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--phone", help="폰 앱에 보이는 주소 (예: 192.168.0.23)")
    ap.add_argument("--phone-port", type=int, default=9090)
    ap.add_argument("--port", type=int, default=4242, help="게임 UDP 포트")
    ap.add_argument("--calib", action="store_true")
    ap.add_argument("--sim", action="store_true", help="phone_sim.py 에 접속 (127.0.0.1)")
    ap.add_argument("--no-preview", action="store_true")
    ap.add_argument("--calib-points", help="(테스트) 색깔 점 4개 깊이 화소 u,v,u,v,... 클릭 대신")
    ap.add_argument("--frames", type=int, default=0, help="(테스트) N프레임 처리 후 종료")
    ap.add_argument("--debug", action="store_true")
    args = ap.parse_args()

    st = read_settings()
    host = "127.0.0.1" if args.sim else (args.phone or st.get("phone"))
    if not host:
        sys.exit("폰 주소가 필요합니다: DepthSensor.cmd 192.168.x.x  (폰 앱 화면에 보이는 주소)")
    if not args.sim and args.phone:
        st["phone"] = args.phone
        write_settings(st)
    for k, v in DEFAULTS.items():
        st.setdefault(k, v)

    stream = PhoneStream(host, args.phone_port)
    stream.start()
    print(f"[깊이] {host}:{args.phone_port} 에 접속 중 ...")

    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)

    def ping():
        sock.sendto(b'{"calib": 1}', ("127.0.0.1", args.port))

    win = "kids-table depth touch"
    preview = not args.no_preview
    if preview or not args.calib_points:
        cv2.namedWindow(win, cv2.WINDOW_NORMAL)

    geo_key = "sim_geometry" if args.sim else "geometry"
    if args.calib_points:
        v = [float(x) for x in args.calib_points.split(",")]
        while stream.frame()[0] is None:
            time.sleep(0.05)
        raw = calibrate(stream, win, ping, auto_clicks=[(v[i], v[i + 1]) for i in range(0, 8, 2)])
    elif args.calib or geo_key not in st:
        raw = calibrate(stream, win, ping)
        st[geo_key] = raw
        write_settings(st)
    else:
        raw = st[geo_key]
    geo = Geometry(raw)

    tracker = Tracker(match_dist=120.0, confirm=2, keep=3, smooth=0.4)
    last_n, done, fps, t_last = -1, 0, 0.0, time.monotonic()
    while True:
        f, _ = stream.frame()
        if f is None or f["n"] == last_n:
            if preview:
                if (cv2.waitKey(5) & 0xFF) in (27, ord("q")):
                    break
            else:
                time.sleep(0.003)
            continue
        last_n = f["n"]
        polys, cands, hgt, mask, cpx = detect(f, geo, st["obj_h"], st["touch_h"])
        touches = tracker.update(cands)
        packet = {"t": [[i, round(x, 1), round(y, 1)] for i, x, y in touches], "h": polys}
        sock.sendto(json.dumps(packet).encode(), ("127.0.0.1", args.port))
        now = time.monotonic()
        fps = fps * 0.9 + 0.1 / max(now - t_last, 1e-6)
        t_last = now
        done += 1
        if args.debug and done % 10 == 0:
            print(f"[{done}] hands {len(polys)} touches {packet['t']}  fps {fps:.0f}", flush=True)
        if args.frames and done >= args.frames:
            break
        if preview:
            view = heat(np.where(f["depth"] > 0, hgt, 0), 0.0, 0.3)
            view[mask == 0] = (view[mask == 0] * 0.35).astype(np.uint8)
            view = cv2.resize(view, None, fx=SCALE, fy=SCALE, interpolation=cv2.INTER_NEAREST)
            draw_outline(view, geo, f["K"])
            for c in cpx:
                cv2.polylines(view, [(c * SCALE + SCALE // 2).astype(np.int32)], True, (255, 255, 255), 2)
            if touches:
                px = geo.table_to_pixel([(x, y) for _, x, y in touches], f["K"]) * SCALE
                for p in px:
                    cv2.circle(view, (int(p[0]), int(p[1])), 14, (0, 0, 255), 3)
            banner(view, f"{stream.state}  hands {len(polys)} touches {len(touches)}  fps {fps:.0f}   c=recalib q=quit",
                   (80, 255, 80) if touches else (255, 255, 255))
            cv2.putText(view, f"touch height {st['touch_h'] * 100:.1f}cm ([ ])   object height {st['obj_h'] * 100:.1f}cm (- =)",
                        (10, view.shape[0] - 14), cv2.FONT_HERSHEY_SIMPLEX, 0.55, (255, 255, 255), 2)
            cv2.imshow(win, view)
            k = cv2.waitKey(1) & 0xFF
            if k in (27, ord("q")):
                break
            if k == ord("c"):
                raw = calibrate(stream, win, ping)
                st[geo_key] = raw
                write_settings(st)
                geo = Geometry(raw)
            elif k in (ord("]"), ord("[")):
                st["touch_h"] = round(min(0.1, max(st["obj_h"] + 0.005, st["touch_h"] + (0.005 if k == ord("]") else -0.005))), 3)
                write_settings(st)
            elif k in (ord("="), ord("-")):
                st["obj_h"] = round(min(0.05, max(0.005, st["obj_h"] + (0.0025 if k == ord("=") else -0.0025))), 4)
                write_settings(st)
    cv2.destroyAllWindows()


if __name__ == "__main__":
    main()
