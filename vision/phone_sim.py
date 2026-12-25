"""'깊이 스트림' 폰 앱 시뮬레이터 (폰 없이 depth_touch.py 시험용)

폰 앱과 같은 형식으로 TCP 9090 에서 깊이 프레임을 보낸다.
장면: 비스듬히 내려다보는 카메라, 지름 1m 원형 테이블, 테이블 위를 맴돌며 가끔 내려와 닿는 손(타원체).
흑백 영상에는 게임이 보정 때 띄우는 색깔 점 4개 위치에 어두운 점을 그린다.

  python phone_sim.py            # 실행 후 다른 창에서: python depth_touch.py --sim
"""

from __future__ import annotations

import argparse
import json
import math
import socket
import struct
import threading
import time
import zlib

import numpy as np

W, H, GW, GH = 256, 192, 384, 288
FX = FY = 200.0
CX, CY = 128.0, 96.0
CAM = np.array([0.0, -0.75, 1.25])           # 카메라 위치 (m). 테이블 중심 = 원점, 테이블 면 z = 0
TABLE_R, FLOOR_Z = 0.5, -0.72
MARKERS = [(0, -380), (380, 0), (0, 380), (-380, 0)]  # 게임 테이블 좌표 (500 = 테이블 반지름)


def basis():
    f = -CAM / np.linalg.norm(CAM)
    r = np.cross(f, [0, 0, 1.0])
    r /= np.linalg.norm(r)
    dn = np.cross(f, r)  # 영상 아래쪽
    return r, dn, f


R_, D_, F_ = basis()


def table_to_world(tx, ty):
    return np.array([tx / 1000.0, -ty / 1000.0, 0.0])


def world_to_pixel(p, fx=FX, fy=FY, cx=CX, cy=CY):
    v = p - CAM
    x, y, z = v @ R_, v @ D_, v @ F_
    return fx * x / z + cx, fy * y / z + cy


def hand_at(t):
    """손 중심(테이블 좌표 mm), 높이(m): 3초 중 1초는 테이블에 닿음"""
    a = t * 0.6
    tx, ty = 250 * math.cos(a), 200 * math.sin(a * 1.3)
    touching = (t % 3.0) < 1.0
    return tx, ty, (0.022 if touching else 0.12), touching


def render(t, rng):
    u, v = np.meshgrid(np.arange(W, dtype=np.float64), np.arange(H, dtype=np.float64))
    d = (R_[None, None] * ((u - CX) / FX)[..., None] + D_[None, None] * ((v - CY) / FY)[..., None]
         + F_[None, None])
    d /= np.linalg.norm(d, axis=-1, keepdims=True)
    # 테이블 / 바닥
    tt = -CAM[2] / d[..., 2]
    p = CAM + d * tt[..., None]
    on_table = np.hypot(p[..., 0], p[..., 1]) <= TABLE_R
    tf = (FLOOR_Z - CAM[2]) / d[..., 2]
    hit = np.where(on_table, tt, tf)
    # 손: 타원체 (반지름 5 x 8 x 2.2 cm)
    tx, ty, hz, _ = hand_at(t)
    c = np.array([tx / 1000, -ty / 1000, hz])
    rad = np.array([0.05, 0.08, 0.022])
    o = (CAM - c) / rad
    dd = d / rad
    a = (dd * dd).sum(-1)
    b = 2 * (dd * o).sum(-1)
    cc = (o * o).sum() - 1
    disc = b * b - 4 * a * cc
    th = (-b - np.sqrt(np.maximum(disc, 0))) / (2 * a)
    hand = (disc > 0) & (th > 0) & (th < hit)
    hit = np.where(hand, th, hit)
    depth = hit * (d @ F_)  # 광축 방향 거리 (ARKit 과 같은 z-깊이)
    depth += rng.normal(0, 0.003, depth.shape)
    mm = np.clip(depth * 1000, 0, 65535).astype("<u2")
    conf = np.full((H, W), 2, np.uint8)
    return mm, conf


def gray_image():
    g = np.full((GH, GW), 40, np.uint8)
    u, v = np.meshgrid(np.arange(GW), np.arange(GH))
    s = GW / W
    # 테이블 영역: 화소마다 시선이 테이블에 닿는지
    d = (R_[None, None] * ((u / s - CX) / FX)[..., None] + D_[None, None] * ((v / s - CY) / FY)[..., None]
         + F_[None, None])
    tt = -CAM[2] / d[..., 2]
    p = CAM + d * tt[..., None]
    g[np.hypot(p[..., 0], p[..., 1]) <= TABLE_R] = 190
    for (mx, my) in MARKERS:
        px, py = world_to_pixel(table_to_world(mx, my))
        g[(u - px * s) ** 2 + (v - py * s) ** 2 < 36] = 70
    return g


def deflate(b: bytes) -> bytes:
    c = zlib.compressobj(6, zlib.DEFLATED, -15)
    return c.compress(b) + c.flush()


def serve(conn, fps):
    rng = np.random.default_rng(1)
    g = deflate(gray_image().tobytes())
    t0, n = time.monotonic(), 0
    try:
        while True:
            t = time.monotonic() - t0
            mm, conf = render(t, rng)
            n += 1
            dp, cp = deflate(mm.tobytes()), deflate(conf.tobytes())
            gp = g if n % 3 == 0 else b""
            hdr = json.dumps({"w": W, "h": H, "fx": FX, "fy": FY, "cx": CX, "cy": CY, "ts": t, "n": n,
                              "dl": len(dp), "cl": len(cp), "gl": len(gp), "gw": GW, "gh": GH,
                              "enc": "deflate"}).encode()
            conn.sendall(b"DPT1" + struct.pack("<I", len(hdr)) + hdr + dp + cp + gp)
            time.sleep(max(0.0, n / fps - (time.monotonic() - t0)))
    except OSError:
        pass
    finally:
        conn.close()


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--port", type=int, default=9090)
    ap.add_argument("--fps", type=float, default=30)
    args = ap.parse_args()
    pts = []
    for (mx, my) in MARKERS:
        pts += [round(c, 2) for c in world_to_pixel(table_to_world(mx, my))]
    print("[sim] 색깔 점 깊이 화소 좌표 (--calib-points):", ",".join(str(p) for p in pts), flush=True)
    srv = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    srv.bind(("0.0.0.0", args.port))
    srv.listen(4)
    print(f"[sim] 포트 {args.port} 대기 중", flush=True)
    while True:
        conn, addr = srv.accept()
        print("[sim] 접속:", addr, flush=True)
        threading.Thread(target=serve, args=(conn, args.fps), daemon=True).start()


if __name__ == "__main__":
    main()
