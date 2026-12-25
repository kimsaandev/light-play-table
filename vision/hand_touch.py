"""웹캠 손끝 인식 -> 꼬마 테이블(Godot) 터치 브리지

노트북 웹캠으로 테이블 위 손을 MediaPipe Hands로 찾고, 검지 끝(또는 손바닥 중심)을
테이블 좌표(중심 0,0 / 반지름 500)로 바꿔 UDP(127.0.0.1:4242)로 보낸다.

사용:
  python hand_touch.py              # 실행 (처음이면 카메라 보정부터)
  python hand_touch.py --calib      # 카메라 보정 다시 하기
  python hand_touch.py --pick       # 카메라 선택 화면 열기 (여러 대일 때)
  python hand_touch.py --cam 1      # 카메라 번호 직접 지정
  python hand_touch.py --point palm # 손바닥 중심으로 인식(아기가 손바닥으로 칠 때)
  python hand_touch.py --demo       # 카메라 없이 가짜 손끝으로 연결 테스트

카메라 보정: 게임에서 F1(맵핑 화면)을 켜면 테이블에 빨간 점 1~4가 보인다.
            미리보기 창에서 그 점들을 1 -> 2 -> 3 -> 4 순서로 클릭하고 Enter.

미리보기 창 키: c = 다시 보정, n = 카메라 바꾸기, q/Esc = 종료
              ] / [ = 터치점을 손가락 방향 뒤/앞으로 (손끝보다 앞에 잡히면 ])
              = / - = 카메라 시차 보정 (카메라 반대쪽으로 밀려 잡히면 =)
처음 실행 때 카메라가 여러 대면 선택 화면이 뜬다. 선택과 보정값은 카메라마다 저장(camera_calib.json).
"""

from __future__ import annotations

import argparse
import json
import math
import os
import socket
import sys
import time
import urllib.request
from pathlib import Path

import cv2
import numpy as np

# 실행 파일(PyInstaller)로 묶였으면 exe 옆 폴더에 보정값·모델을 둔다
HERE = Path(sys.executable).resolve().parent if getattr(sys, "frozen", False) else Path(__file__).resolve().parent
CALIB_PATH = HERE / "camera_calib.json"
MODEL_PATH = HERE / "hand_landmarker.task"
MODEL_URL = ("https://storage.googleapis.com/mediapipe-models/hand_landmarker/"
             "hand_landmarker/float16/latest/hand_landmarker.task")

# Godot main.gd 의 CAM_MARKERS 와 같아야 함 (테이블 좌표)
MARKERS = np.float32([[0, -380], [380, 0], [0, 380], [-380, 0]])
MARKER_NAMES = ["RED", "GREEN", "BLUE", "PURPLE"]  # Godot vision_input.gd MARKER_COLORS 와 같은 순서
MARKER_BGR = [(40, 40, 255), (50, 215, 25), (255, 90, 40), (240, 50, 215)]
TABLE_R = 500.0
TIP, PALM = 8, 9  # MediaPipe 랜드마크: 검지 끝, 중지 뿌리(손바닥 중심 근처)


# ---------------------------------------------------------------- 손 인식기
class HandDetector:
    """MediaPipe 버전에 따라 solutions(구) 또는 tasks(신) API 사용."""

    def __init__(self, max_hands: int = 4):
        import mediapipe as mp
        self.mp = mp
        self.legacy = None
        self.task = None
        if hasattr(mp, "solutions") and hasattr(mp.solutions, "hands"):
            self.legacy = mp.solutions.hands.Hands(
                max_num_hands=max_hands, model_complexity=0,
                min_detection_confidence=0.4, min_tracking_confidence=0.4)
            print("[mediapipe] solutions.hands 사용")
        else:
            from mediapipe.tasks import python as mp_python
            from mediapipe.tasks.python import vision
            if not MODEL_PATH.exists():
                print("[mediapipe] 손 인식 모델 다운로드 중 ...")
                urllib.request.urlretrieve(MODEL_URL, MODEL_PATH)
            # 경로로 주면 한글 폴더(예: 빛놀이테이블)에서 MediaPipe가 파일을 못 엶 → 내용을 직접 읽어 넘김
            opts = vision.HandLandmarkerOptions(
                base_options=mp_python.BaseOptions(model_asset_buffer=MODEL_PATH.read_bytes()),
                running_mode=vision.RunningMode.VIDEO,
                num_hands=max_hands,
                min_hand_detection_confidence=0.4,
                min_hand_presence_confidence=0.4,
                min_tracking_confidence=0.4)
            self.task = vision.HandLandmarker.create_from_options(opts)
            self.t0 = time.monotonic()
            print("[mediapipe] tasks HandLandmarker 사용")

    def detect(self, bgr) -> list[list[tuple[float, float]]]:
        """손마다 21개 랜드마크 (정규화 x, y) 목록"""
        rgb = cv2.cvtColor(bgr, cv2.COLOR_BGR2RGB)
        if self.legacy is not None:
            res = self.legacy.process(rgb)
            hands = res.multi_hand_landmarks or []
            return [[(p.x, p.y) for p in h.landmark] for h in hands]
        img = self.mp.Image(image_format=self.mp.ImageFormat.SRGB, data=rgb)
        ts = int((time.monotonic() - self.t0) * 1000)
        res = self.task.detect_for_video(img, ts)
        return [[(p.x, p.y) for p in h] for h in res.hand_landmarks]


class TiledDetector:
    """여러 사람 손을 함께 찾기.
    MediaPipe 손 찾기(손바닥 검출)는 화면 전체를 작게 줄여서 보기 때문에, 위에서 넓게 찍으면
    먼 쪽 사람·아기 손이 너무 작아 못 찾는다(이미 찾은 손은 추적이 계속돼서 '한 사람만' 되는 증상).
    → 카메라 화면에서 테이블 부분만 잘라내고, 그걸 겹치는 조각(기본 2x2)으로 나눠 조각마다 따로 찾은 뒤
      겹치는 데서 두 번 잡힌 손은 하나로 합친다."""

    def __init__(self, max_hands: int = 4, tiles: int = 2):
        self.max_hands = max_hands
        self.tiles = max(1, tiles)
        self.dets: list[HandDetector] = []
        self.regions: list[tuple[int, int, int, int]] = []
        self._key = None
        self._pool = None

    def set_table(self, cam_to_table, w: int, h: int) -> None:
        key = (w, h, cam_to_table.tobytes())
        if key == self._key:
            return
        self._key = key
        self.regions = table_regions(cam_to_table, w, h, self.tiles)
        while len(self.dets) < len(self.regions):
            self.dets.append(HandDetector(self.max_hands))
        print(f"[인식] 테이블 영역 {len(self.regions)}조각:", self.regions)

    def detect(self, bgr) -> list[list[tuple[float, float]]]:
        h, w = bgr.shape[:2]

        def one(job):
            (x0, y0, x1, y1), det = job
            return [[((x0 + x * (x1 - x0)) / w, (y0 + y * (y1 - y0)) / h) for x, y in hd]
                    for hd in det.detect(np.ascontiguousarray(bgr[y0:y1, x0:x1]))]

        jobs = list(zip(self.regions, self.dets))
        if len(jobs) > 1:  # 조각들을 동시에 (MediaPipe 계산 중엔 다른 스레드도 돌 수 있음)
            if self._pool is None:
                from concurrent.futures import ThreadPoolExecutor
                self._pool = ThreadPoolExecutor(max_workers=len(jobs))
            results = list(self._pool.map(one, jobs))
        else:
            results = [one(j) for j in jobs]
        return dedupe_hands([hd for r in results for hd in r], w, h)


def table_regions(cam_to_table, w: int, h: int, tiles: int) -> list[tuple[int, int, int, int]]:
    """카메라 화면에서 테이블(+여유)을 감싸는 사각형을 tiles x tiles 로 겹치게 나눔"""
    ang = np.linspace(0, 2 * math.pi, 48, dtype=np.float32)
    circle = np.stack([np.cos(ang), np.sin(ang)], 1).reshape(-1, 1, 2) * TABLE_R * 1.12
    cam = cv2.perspectiveTransform(circle, np.linalg.inv(cam_to_table)).reshape(-1, 2)
    x0, y0 = np.clip(cam.min(0), 0, [w, h])
    x1, y1 = np.clip(cam.max(0), 0, [w, h])
    if x1 - x0 < 64 or y1 - y0 < 64:  # 보정이 이상하면 화면 전체
        x0, y0, x1, y1 = 0, 0, w, h
    bw, bh = x1 - x0, y1 - y0
    n = tiles if min(bw, bh) >= 300 * tiles else 1  # 테이블이 작게 찍히면 나눠도 소용없음
    if n == 1:
        return [(int(x0), int(y0), int(x1), int(y1))]
    ov = 0.25  # 조각끼리 겹치는 비율: 경계에 걸친 손도 어느 한 조각엔 통째로 들어오게
    tw, th = bw / (n - (n - 1) * ov), bh / (n - (n - 1) * ov)
    out = []
    for r in range(n):
        for c in range(n):
            ax, ay = x0 + c * tw * (1 - ov), y0 + r * th * (1 - ov)
            out.append((int(ax), int(ay), int(min(ax + tw, w)), int(min(ay + th, h))))
    return out


def dedupe_hands(hands: list, w: int, h: int) -> list:
    """겹친 조각에서 두 번 잡힌 같은 손을 하나로 (더 온전하게 잡힌 = 큰 쪽을 남김)"""
    info = []
    for hd in hands:
        pts = np.float32([[x * w, y * h] for x, y in hd])
        lo, hi = pts.min(0), pts.max(0)
        info.append((float(np.prod(hi - lo)), pts.mean(0), float(np.linalg.norm(pts[9] - pts[0])), hd))
    info.sort(key=lambda v: -v[0])
    kept = []
    for area, c, scale, hd in info:
        if all(np.linalg.norm(c - kc) > 0.8 * max(scale, ks) for _, kc, ks, _ in kept):
            kept.append((area, c, scale, hd))
    return [k[3] for k in kept]


# ---------------------------------------------------------------- 추적
class Tracker:
    """프레임 간 손끝에 일정한 id를 붙이고, 떨림 보정과 깜빡임 방지를 한다."""

    def __init__(self, match_dist=140.0, confirm=2, keep=4, smooth=0.5):
        self.tracks: dict[int, dict] = {}
        self.next_id = 0
        self.match_dist = match_dist
        self.confirm = confirm  # 연속 N프레임 보여야 '누름'
        self.keep = keep        # N프레임 놓쳐도 유지
        self.smooth = smooth

    def update(self, points: list[np.ndarray]) -> list[tuple[int, float, float]]:
        unmatched = list(range(len(points)))
        for tid, tr in sorted(self.tracks.items(), key=lambda kv: -kv[1]["hits"]):
            best, bd = None, self.match_dist
            for i in unmatched:
                d = float(np.linalg.norm(points[i] - tr["p"]))
                if d < bd:
                    best, bd = i, d
            if best is None:
                tr["miss"] += 1
            else:
                unmatched.remove(best)
                tr["p"] = tr["p"] * self.smooth + points[best] * (1 - self.smooth)
                tr["hits"] += 1
                tr["miss"] = 0
        for i in unmatched:
            self.tracks[self.next_id] = {"p": points[i].copy(), "hits": 1, "miss": 0}
            self.next_id = (self.next_id + 1) % 10000
        self.tracks = {k: v for k, v in self.tracks.items() if v["miss"] <= self.keep}
        return [(k, float(v["p"][0]), float(v["p"][1]))
                for k, v in self.tracks.items() if v["hits"] >= self.confirm]


# ---------------------------------------------------------------- 카메라 보정
def _read_settings() -> dict:
    if CALIB_PATH.exists():
        try:
            d = json.loads(CALIB_PATH.read_text(encoding="utf-8"))
        except ValueError:
            return {"cams": {}}
        if "camera_points" in d:  # 예전 형식: 기본 카메라(0번) 보정값으로 이어받고, 선택은 다시 묻기
            d = {"cams": {"0": d["camera_points"]}}
        d.setdefault("cams", {})
        return d
    return {"cams": {}}


def _write_settings(d: dict) -> None:
    CALIB_PATH.write_text(json.dumps(d, ensure_ascii=False, indent=1), encoding="utf-8")


def load_calib(cam: int):
    pts = _read_settings()["cams"].get(str(cam))
    return np.float32(pts) if pts else None


def save_calib(cam: int, pts) -> None:
    d = _read_settings()
    d["cams"][str(cam)] = [[int(p[0]), int(p[1])] for p in pts]
    _write_settings(d)


## 터치점 보정 기본값 (손 크기 대비 비율). 카메라별로 키보드로 조절·저장됨
DEFAULT_ADJ = {"back": 0.15, "lift": 0.0}


def load_adj(cam: int) -> dict:
    a = dict(DEFAULT_ADJ)
    a.update(_read_settings().get("adjust", {}).get(str(cam), {}))
    return a


def save_adj(cam: int, a: dict) -> None:
    d = _read_settings()
    d.setdefault("adjust", {})[str(cam)] = {k: round(v, 3) for k, v in a.items()}
    _write_settings(d)


def touch_point(hd, idx: int, w: int, h: int, adj: dict) -> tuple[float, float]:
    """손끝(또는 손바닥) 픽셀 좌표를 보정해서 반환. 보정량은 손 크기에 비례(거리 무관).
    back: 손가락 방향 반대(손 쪽)로 당김 — 터치점이 손끝보다 앞에 잡힐 때
    lift: 영상 아래(카메라 쪽)로 내림 — 비스듬한 카메라의 시차(손이 떠 있어 먼 쪽으로 잡힘)"""
    px = lambda i: np.array([hd[i][0] * w, hd[i][1] * h])
    p = px(idx)
    scale = float(np.linalg.norm(px(9) - px(0)))  # 손목~중지 뿌리 = 손 크기
    a, b = (6, 8) if idx == TIP else (0, 9)       # 손가락(또는 손) 방향
    v = px(b) - px(a)
    n = float(np.linalg.norm(v))
    if n > 1e-6:
        p = p - v / n * scale * adj["back"]
    p = p + np.array([0.0, scale * adj["lift"]])
    return float(p[0]), float(p[1])


def hand_polygon(hd, w: int, h: int, adj: dict, cam_to_table) -> list:
    """손 관절 21개를 감싸는 볼록 다각형을 손가락 굵기만큼 부풀려 테이블 좌표로 변환.
    물 놀이처럼 '손 전체 영역'이 필요한 곳에 사용 (Kinect 깊이 blob도 같은 형식으로 보내면 됨)"""
    pts = np.float32([[x * w, y * h] for x, y in hd])
    scale = float(np.linalg.norm(pts[9] - pts[0]))
    pts[:, 1] += scale * adj["lift"]                      # 시차 보정 (터치점과 같은 양)
    hull = cv2.convexHull(pts).reshape(-1, 2)
    c = hull.mean(axis=0)
    out = []
    for p in hull:
        d = p - c
        n = float(np.linalg.norm(d))
        out.append(p + (d / n if n > 1e-3 else d) * scale * 0.16)  # 손가락 두께만큼
    tab = cv2.perspectiveTransform(np.float32(out).reshape(-1, 1, 2), cam_to_table).reshape(-1, 2)
    return [round(float(v), 1) for v in tab.reshape(-1)]


def saved_camera():
    return _read_settings().get("cam")


def save_camera(cam: int) -> None:
    d = _read_settings()
    d["cam"] = cam
    _write_settings(d)


# ---------------------------------------------------------------- 카메라 선택
def camera_names() -> list[str]:
    """DirectShow 장치 이름 (OpenCV 번호 순서와 같음). 실패하면 빈 목록"""
    try:
        from pygrabber.dshow_graph import FilterGraph
        return FilterGraph().get_input_devices()
    except Exception:
        return []


def open_camera(idx: int):
    backend = cv2.CAP_DSHOW if os.name == "nt" else cv2.CAP_ANY
    cap = cv2.VideoCapture(idx, backend)
    cap.set(cv2.CAP_PROP_FRAME_WIDTH, 1280)
    cap.set(cv2.CAP_PROP_FRAME_HEIGHT, 720)
    return cap


def probe_cameras(max_idx: int = 6) -> list[tuple[int, str, np.ndarray]]:
    names = camera_names()
    count = len(names) if names else max_idx
    found = []
    for i in range(count):
        cap = open_camera(i)
        frame = None
        if cap.isOpened():
            for _ in range(5):  # 첫 프레임이 검게 나오는 카메라가 있어 몇 장 버림
                ok, f = cap.read()
                if ok:
                    frame = f
        cap.release()
        if frame is not None:
            found.append((i, names[i] if i < len(names) else f"Camera {i}", frame))
    return found


def pick_camera(win: str, current=None) -> int:
    """카메라 썸네일을 보여주고 클릭(또는 숫자키)으로 선택. 선택은 저장된다."""
    print("[카메라] 연결된 카메라를 찾는 중 ...")
    cams = probe_cameras()
    if not cams:
        sys.exit("사용할 수 있는 카메라가 없습니다.")
    if len(cams) == 1:
        print(f"[카메라] 1대만 있어 자동 선택: {cams[0][1]}")
        save_camera(cams[0][0])
        return cams[0][0]
    tw, th = 480, 270
    cols = 2 if len(cams) <= 4 else 3
    rows = math.ceil(len(cams) / cols)
    top = 50
    canvas = np.zeros((top + rows * (th + 40), cols * tw, 3), np.uint8)
    cv2.putText(canvas, "Select camera: click or press number   (q = quit)", (12, 34),
                cv2.FONT_HERSHEY_SIMPLEX, 0.8, (255, 255, 255), 2)
    boxes = []
    for n, (idx, name, frame) in enumerate(cams):
        x, y = (n % cols) * tw, top + (n // cols) * (th + 40)
        canvas[y:y + th, x:x + tw] = cv2.resize(frame, (tw, th))
        color = (0, 220, 255) if idx == current else (255, 255, 255)
        cv2.rectangle(canvas, (x + 2, y + 2), (x + tw - 3, y + th + 37), color, 2)
        label = f"{n + 1}: {name.encode('ascii', 'replace').decode()}"
        cv2.putText(canvas, label, (x + 10, y + th + 28), cv2.FONT_HERSHEY_SIMPLEX, 0.7, color, 2)
        boxes.append((x, y, x + tw, y + th + 40, idx))
        print(f"  {n + 1}: {name}")

    chosen: list[int] = []

    def on_mouse(ev, mx, my, *_):
        if ev == cv2.EVENT_LBUTTONDOWN:
            for x0, y0, x1, y1, idx in boxes:
                if x0 <= mx < x1 and y0 <= my < y1:
                    chosen.append(idx)

    cv2.setMouseCallback(win, on_mouse)
    while not chosen:
        cv2.imshow(win, canvas)
        k = cv2.waitKey(30) & 0xFF
        if ord("1") <= k <= ord("9") and k - ord("1") < len(cams):
            chosen.append(cams[k - ord("1")][0])
        elif k in (27, ord("q")):
            sys.exit(0)
    cv2.setMouseCallback(win, lambda *a: None)
    name = next(c[1] for c in cams if c[0] == chosen[0])
    print(f"[카메라] 선택: {chosen[0]} ({name})")
    save_camera(chosen[0])
    return chosen[0]


def calibrate(cap, win: str, cam: int, ping=None):
    """테이블에 투사된 색깔 점 1~4를 순서대로 클릭. ping(): 게임에 마커를 띄우라고 알림"""
    pts: list[tuple[int, int]] = []

    def on_mouse(ev, x, y, *_):
        if ev == cv2.EVENT_LBUTTONDOWN and len(pts) < 4:
            pts.append((x, y))

    cv2.setMouseCallback(win, on_mouse)
    while True:
        if ping:
            ping()
        ok, frame = cap.read()
        if not ok:
            continue
        view = frame.copy()
        cv2.rectangle(view, (0, 0), (view.shape[1], 44), (0, 0, 0), -1)
        if len(pts) < 4:
            n = len(pts)
            name, color = MARKER_NAMES[n], MARKER_BGR[n]
            cv2.circle(view, (24, 22), 14, color, -1)
            cv2.circle(view, (24, 22), 14, (255, 255, 255), 2)
            cv2.putText(view, f"Click the {name} dot ({n + 1}/4) on the table   r = redo  q = quit",
                        (48, 31), cv2.FONT_HERSHEY_SIMPLEX, 0.75, (255, 255, 255), 2)
        else:
            cv2.putText(view, "Cyan circle on the table edge?  Enter = save   r = redo",
                        (12, 31), cv2.FONT_HERSHEY_SIMPLEX, 0.75, (255, 255, 255), 2)
        for i, p in enumerate(pts):
            cv2.circle(view, p, 11, (255, 255, 255), -1)
            cv2.circle(view, p, 8, MARKER_BGR[i], -1)
            cv2.putText(view, str(i + 1), (p[0] + 12, p[1] - 12),
                        cv2.FONT_HERSHEY_SIMPLEX, 1.0, MARKER_BGR[i], 2)
        if len(pts) == 4:
            h = cv2.getPerspectiveTransform(np.float32(pts), MARKERS)
            draw_table_outline(view, np.linalg.inv(h))
        cv2.imshow(win, view)
        k = cv2.waitKey(1) & 0xFF
        if k in (ord("r"), ord("c")):
            pts.clear()
        elif k in (13, 10, 32) and len(pts) == 4:
            save_calib(cam, pts)
            print(f"[보정] 카메라 {cam} 저장:", CALIB_PATH)
            cv2.setMouseCallback(win, lambda *a: None)
            return np.float32(pts)
        elif k in (27, ord("q")):
            sys.exit(0)


def draw_table_outline(img, table_to_cam):
    ang = np.linspace(0, 2 * math.pi, 72, dtype=np.float32)
    circle = np.stack([np.cos(ang) * TABLE_R, np.sin(ang) * TABLE_R], 1).reshape(-1, 1, 2)
    cam = cv2.perspectiveTransform(circle, table_to_cam).astype(np.int32)
    cv2.polylines(img, [cam], True, (255, 255, 0), 2)


# ---------------------------------------------------------------- 메인
def run_demo(sock, port):
    print("[demo] 가짜 손끝 2개 + 손 영역 1개를 보냅니다. Ctrl+C 로 종료")
    t0 = time.monotonic()
    while True:
        t = time.monotonic() - t0
        pts = [[0, 300 * math.cos(t * 0.7), 300 * math.sin(t * 0.7)]]
        if int(t) % 4 < 2:  # 두 번째 손은 2초 보였다 2초 사라짐 (누름/뗌 테스트)
            pts.append([1, 200 * math.cos(-t), 200 * math.sin(-t)])
        # 가짜 손 영역: 테이블 위를 천천히 휘젓는 손바닥 모양 (가로 길쭉한 타원)
        cx, cy = 260 * math.cos(t * 0.5 + 2.0), 180 * math.sin(t * 0.8)
        poly = []
        for k in range(16):
            a = k * math.tau / 16
            poly += [round(cx + math.cos(a) * 70, 1), round(cy + math.sin(a) * 45, 1)]
        sock.sendto(json.dumps({"t": pts, "h": [poly]}).encode(), ("127.0.0.1", port))
        time.sleep(1 / 30)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--cam", type=int, default=None, help="카메라 번호 직접 지정")
    ap.add_argument("--pick", action="store_true", help="카메라 선택 화면 열기")
    ap.add_argument("--port", type=int, default=4242)
    ap.add_argument("--calib", action="store_true", help="카메라 보정 다시 하기")
    ap.add_argument("--point", choices=["tip", "palm"], default="tip")
    ap.add_argument("--hands", type=int, default=4, help="조각 하나에서 찾을 최대 손 수")
    ap.add_argument("--tiles", type=int, default=2,
                    help="테이블을 N x N 조각으로 나눠 찾기 (1 = 테이블 부분만 잘라서 한 번에, 느린 PC용)")
    ap.add_argument("--bench", type=float, default=0, help="N초 동안 속도만 재고 종료 (개발용)")
    ap.add_argument("--demo", action="store_true", help="카메라 없이 가짜 좌표 전송")
    ap.add_argument("--no-preview", action="store_true")
    args = ap.parse_args()

    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    if args.demo:
        run_demo(sock, args.port)
        return

    win = "kids-table hand touch"
    cv2.namedWindow(win, cv2.WINDOW_NORMAL)

    def ping():  # 보정 중: 게임에 색깔 마커를 띄우라고 알림
        sock.sendto(b'{"calib": 1}', ("127.0.0.1", args.port))

    # 카메라: --cam > 지난번 선택 > 선택 화면
    cam = args.cam
    if cam is None and not args.pick:
        cam = saved_camera()
    if cam is None:
        cam = pick_camera(win)

    def start(cam_idx: int, force_calib: bool):
        c = open_camera(cam_idx)
        if not c.isOpened():
            print(f"카메라 {cam_idx} 를 열 수 없습니다. 선택 화면을 엽니다.")
            c.release()
            cam_idx = pick_camera(win)
            c = open_camera(cam_idx)
        pts = None if force_calib else load_calib(cam_idx)
        if pts is None:
            pts = calibrate(c, win, cam_idx, ping)
        return cam_idx, c, cv2.getPerspectiveTransform(pts, MARKERS)

    cam, cap, cam_to_table = start(cam, args.calib)
    adj = load_adj(cam)

    det = TiledDetector(args.hands, args.tiles)
    tracker = Tracker()
    lm_idx = TIP if args.point == "tip" else PALM
    fps, last = 0.0, time.monotonic()
    bench_end = time.monotonic() + args.bench if args.bench else None
    bench_n, bench_max = 0, 0

    while True:
        ok, frame = cap.read()
        if not ok:
            time.sleep(0.01)
            continue
        h, w = frame.shape[:2]
        det.set_table(cam_to_table, w, h)
        hands = det.detect(frame)
        if bench_end is not None:
            bench_n += 1
            bench_max = max(bench_max, len(hands))
            if time.monotonic() > bench_end:
                print(f"[bench] {bench_n / args.bench:.1f} fps, {len(det.regions)} regions, max hands {bench_max}")
                break

        pts_cam = np.float32([touch_point(hd, lm_idx, w, h, adj) for hd in hands]).reshape(-1, 1, 2)
        pts_tab = cv2.perspectiveTransform(pts_cam, cam_to_table).reshape(-1, 2) if len(hands) else []
        inside = [p for p in pts_tab if np.linalg.norm(p) <= TABLE_R * 1.04]
        touches = tracker.update(inside)
        polys = []
        for hd in hands:
            poly = hand_polygon(hd, w, h, adj, cam_to_table)
            cx = sum(poly[0::2]) / max(len(poly) // 2, 1)
            cy = sum(poly[1::2]) / max(len(poly) // 2, 1)
            if math.hypot(cx, cy) < TABLE_R * 1.2:
                polys.append(poly)
        packet = {"t": [[i, round(x, 1), round(y, 1)] for i, x, y in touches], "h": polys}
        sock.sendto(json.dumps(packet).encode(), ("127.0.0.1", args.port))

        now = time.monotonic()
        fps = fps * 0.9 + 0.1 / max(now - last, 1e-6)
        last = now
        if not args.no_preview:
            view = frame
            draw_table_outline(view, np.linalg.inv(cam_to_table))
            if len(det.regions) > 1:  # 손 찾는 조각 (옅은 선)
                for x0, y0, x1, y1 in det.regions:
                    cv2.rectangle(view, (x0, y0), (x1 - 1, y1 - 1), (90, 90, 90), 1)
            for hd in hands:
                for (x, y) in hd:
                    cv2.circle(view, (int(x * w), int(y * h)), 2, (0, 200, 0), -1)
            for hd, p in zip(hands, pts_cam.reshape(-1, 2)):
                raw = (int(hd[lm_idx][0] * w), int(hd[lm_idx][1] * h))
                cv2.circle(view, raw, 5, (0, 255, 255), -1)          # 원래 손끝 (노랑)
                cv2.line(view, raw, (int(p[0]), int(p[1])), (0, 255, 255), 1)
                cv2.circle(view, (int(p[0]), int(p[1])), 12, (0, 0, 255), 3)  # 보정된 터치점 (빨강)
            for p in pts_tab:  # 테이블 밖 손끝은 회색 표시
                if np.linalg.norm(p) > TABLE_R * 1.04:
                    q = cv2.perspectiveTransform(np.float32([[p]]), np.linalg.inv(cam_to_table)).ravel()
                    cv2.circle(view, (int(q[0]), int(q[1])), 14, (160, 160, 160), 3)
            cv2.rectangle(view, (0, 0), (view.shape[1], 44), (0, 0, 0), -1)
            status = (f"hands {len(hands)}  on table {len(touches)}" if hands
                      else "no hand detected")
            cv2.putText(view, f"[cam {cam}] {status}  fps {fps:.0f}   c=recalib n=camera q=quit",
                        (10, 31), cv2.FONT_HERSHEY_SIMPLEX, 0.65,
                        (80, 255, 80) if touches else (255, 255, 255), 2)
            cv2.putText(view, f"finger back {adj['back']:+.2f} ([ ])   camera lift {adj['lift']:+.2f} (- =)",
                        (10, view.shape[0] - 14), cv2.FONT_HERSHEY_SIMPLEX, 0.65, (255, 255, 255), 2)
            cv2.imshow(win, view)
            k = cv2.waitKey(1) & 0xFF
            if k in (27, ord("q")):
                break
            if k == ord("c"):
                cam_to_table = cv2.getPerspectiveTransform(calibrate(cap, win, cam, ping), MARKERS)
            elif k == ord("n"):  # 카메라 바꾸기 (보정값은 카메라별로 따로 저장)
                cap.release()
                tracker = Tracker()
                cam, cap, cam_to_table = start(pick_camera(win, cam), False)
                adj = load_adj(cam)
            elif k in (ord("]"), ord("[")):
                # 터치점이 손끝보다 (손가락 방향으로) 앞에 잡히면 ] , 너무 뒤면 [
                adj["back"] = max(-1.0, min(1.5, adj["back"] + (0.05 if k == ord("]") else -0.05)))
                save_adj(cam, adj)
            elif k in (ord("="), ord("-")):
                # 카메라 반대쪽(먼 쪽)으로 잡히면 = , 카메라 쪽으로 잡히면 -
                adj["lift"] = max(-1.0, min(1.5, adj["lift"] + (0.05 if k == ord("=") else -0.05)))
                save_adj(cam, adj)

    cap.release()
    cv2.destroyAllWindows()


if __name__ == "__main__":
    main()
