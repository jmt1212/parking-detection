"""Backend API untuk aplikasi deteksi lot parkir (dipakai oleh UI Flutter di parking_ui/).

Mendukung konfigurasi slot poligon 4 titik (pts) sekaligus kompatibel dengan bbox lama,
serta mendukung model YOLO 2 kelas (empty/occupied) maupun 1 kelas (car).
"""
import json
import os
import threading
import time
import uuid
from contextlib import asynccontextmanager
from datetime import datetime
from pathlib import Path
from typing import Optional

import cv2
import numpy as np
from fastapi import APIRouter, Depends, FastAPI, File, HTTPException, UploadFile
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import FileResponse, RedirectResponse
from pydantic import BaseModel
from ultralytics import YOLO

if __package__:
    from . import auth
else:
    import auth

BASE_DIR = Path(__file__).resolve().parent
REPO_DIR = BASE_DIR.parent
DATA_DIR = BASE_DIR / "data"
PHOTO_DIR = DATA_DIR / "photos"
DB_PATH = DATA_DIR / "db.json"

DEFAULT_SETTINGS = {
    "model_dir": str(REPO_DIR / "trial1"),
    "model": "best_3.pt",
    "conf": 0.35,
    "overlap": 0.45,
}
DEFAULT_BUILDINGS = {
    "Gedung T": "Kampus Timur",
    "Gedung Q": "Kampus Pusat",
    "Gedung W": "Kampus Timur",
}
ALLOWED_EXT = {".jpg", ".jpeg", ".png", ".bmp", ".webp"}
VEHICLE_KEYWORDS = ("car", "occupied", "mobil", "vehicle", "truck", "bus", "van", "suv")
EMPTY_KEYWORDS = ("empty", "vacant", "free", "kosong")


@asynccontextmanager
async def lifespan(app):
    auth.initialize()
    yield


app = FastAPI(title="Deteksi Lot Parkir", lifespan=lifespan)
admin = APIRouter(dependencies=[Depends(auth.require_admin)])
viewer = APIRouter(dependencies=[Depends(auth.optional_role)])
app.include_router(auth.router)
app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_methods=["*"],
    allow_headers=["*"],
)

db_lock = threading.Lock()
model_lock = threading.Lock()
model_cache = {}


# ---------------------------------------------------------------------------
# Penyimpanan (file JSON sederhana)
# ---------------------------------------------------------------------------

def now_iso():
    return time.strftime("%Y-%m-%dT%H:%M:%S")


def new_id():
    return uuid.uuid4().hex[:12]


def save_db(db):
    tmp = DB_PATH.with_suffix(".tmp")
    tmp.write_text(json.dumps(db, indent=2, ensure_ascii=False), encoding="utf-8")
    tmp.replace(DB_PATH)


def seed_db():
    """Isi awal: Gedung T, Q, W. Gedung Q diberi contoh foto + slot dari trial1."""
    db = {"settings": dict(DEFAULT_SETTINGS), "buildings": [], "photos": []}
    for name, location in DEFAULT_BUILDINGS.items():
        db["buildings"].append({
            "id": new_id(),
            "name": name,
            "location": location,
            "layout_photo_id": None,
            "created_at": now_iso(),
        })

    sample_img = REPO_DIR / "trial1" / "cropgedq.jpg"
    sample_cfg_poly = REPO_DIR / "trial1" / "slots_config-polq.json"
    sample_cfg_box = REPO_DIR / "trial1" / "slots_config.json"
    sample_cfg = sample_cfg_poly if sample_cfg_poly.exists() else sample_cfg_box

    if sample_img.exists() and sample_cfg.exists():
        gedung_q = next(b for b in db["buildings"] if b["name"] == "Gedung Q")
        data = sample_img.read_bytes()
        db["photos"].append(store_photo(gedung_q["id"], sample_img.name, data))
        photo = db["photos"][-1]
        slots = json.loads(sample_cfg.read_text(encoding="utf-8"))
        for i, slot in enumerate(slots, start=1):
            slot["label"] = f"Q-{i:02d}"
        photo["slots"] = normalize_slots(slots, photo["width"], photo["height"])
    save_db(db)
    return db


def load_db():
    DATA_DIR.mkdir(exist_ok=True)
    PHOTO_DIR.mkdir(exist_ok=True)
    if not DB_PATH.exists():
        return seed_db()
    db = json.loads(DB_PATH.read_text(encoding="utf-8"))
    db["settings"] = {**DEFAULT_SETTINGS, **db.get("settings", {})}
    for building in db["buildings"]:
        building.setdefault("location", DEFAULT_BUILDINGS.get(building["name"], ""))
        building.setdefault("layout_photo_id", None)
    return db


def find(items, item_id, what):
    for item in items:
        if item["id"] == item_id:
            return item
    raise HTTPException(404, f"{what} tidak ditemukan")


# ---------------------------------------------------------------------------
# Foto & slot (Mendukung Poligon 4 Titik `pts` & Backward-Compatible `bbox`)
# ---------------------------------------------------------------------------

def store_photo(building_id, original_name, data):
    img = cv2.imdecode(np.frombuffer(data, np.uint8), cv2.IMREAD_COLOR)
    if img is None:
        raise HTTPException(400, "File bukan gambar yang valid")
    ext = Path(original_name).suffix.lower()
    if ext not in ALLOWED_EXT:
        ext = ".jpg"
    photo_id = new_id()
    filename = photo_id + ext
    (PHOTO_DIR / filename).write_bytes(data)
    return {
        "id": photo_id,
        "building_id": building_id,
        "filename": filename,
        "original_name": original_name,
        "width": int(img.shape[1]),
        "height": int(img.shape[0]),
        "slots": [],
        "uploaded_at": now_iso(),
        "last_result": None,
    }


def normalize_slots(slots, width, height):
    """Normalisasi slot menjadi format poligon 4 titik (`pts`) sekaligus menyimpan `bbox` pembungkus."""
    result = []
    for slot in slots:
        raw_pts = slot.get("pts")
        raw_bbox = slot.get("bbox")

        pts = []
        if raw_pts and len(raw_pts) >= 3:
            for pt in raw_pts:
                px = round(max(0.0, min(float(pt[0]), float(width))))
                py = round(max(0.0, min(float(pt[1]), float(height))))
                pts.append([px, py])
        elif raw_bbox and len(raw_bbox) == 4:
            x1, y1, x2, y2 = [float(v) for v in raw_bbox]
            x1, x2 = sorted((max(0.0, min(x1, float(width))), max(0.0, min(x2, float(width)))))
            y1, y2 = sorted((max(0.0, min(y1, float(height))), max(0.0, min(y2, float(height)))))
            if x2 - x1 < 2 or y2 - y1 < 2:
                continue
            pts = [
                [round(x1), round(y1)],
                [round(x2), round(y1)],
                [round(x2), round(y2)],
                [round(x1), round(y2)],
            ]
        else:
            continue

        xs = [p[0] for p in pts]
        ys = [p[1] for p in pts]
        if max(xs) - min(xs) < 2 or max(ys) - min(ys) < 2:
            continue

        slot_id = len(result) + 1
        label = str(slot.get("label") or "").strip() or f"Slot A{slot_id}"
        result.append({
            "id": slot_id,
            "label": label,
            "pts": pts,
            "bbox": [min(xs), min(ys), max(xs), max(ys)],
        })
    return result


def photo_summary(photo):
    out = {k: v for k, v in photo.items() if k != "filename"}
    out["slot_count"] = len(photo["slots"])
    return out


def layout_photo(db, building):
    photos = [p for p in db["photos"] if p["building_id"] == building["id"] and p["slots"]]
    chosen = next((p for p in photos if p["id"] == building.get("layout_photo_id")), None)
    return chosen or (photos[0] if photos else None)


def camera_photos(db, building_id):
    """Semua foto gedung yang sudah punya hasil deteksi. Tiap foto = satu sudut kamera CCTV."""
    return [p for p in db["photos"] if p["building_id"] == building_id
            and (p.get("last_result") or {}).get("slots")]


def combined_occupancy(photos):
    """Jumlahkan ringkasan hasil deteksi dari semua kamera dalam satu gedung."""
    if not photos:
        return None
    total = {"total": 0, "empty": 0, "occupied": 0, "anomaly": 0}
    for photo in photos:
        for key in total:
            total[key] += photo["last_result"]["summary"].get(key, 0)
    return total


def building_summary(db, building):
    cameras = camera_photos(db, building["id"])
    layout = layout_photo(db, building)
    return {
        **building,
        "occupancy": combined_occupancy(cameras),
        "camera_count": len(cameras),
        "layout_photo_id": layout["id"] if layout else None,
        "lot_count": len(layout["slots"]) if layout else 0,
        "photo_count": sum(1 for p in db["photos"] if p["building_id"] == building["id"]),
    }


def scale_slots(slots, src_w, src_h, dst_w, dst_h):
    """Menskalakan koordinat poligon pts dan bbox ke ukuran foto baru."""
    sx, sy = dst_w / src_w, dst_h / src_h
    scaled = []
    for s in slots:
        item = {**s}
        if "pts" in s and s["pts"]:
            scaled_pts = [[round(p[0] * sx), round(p[1] * sy)] for p in s["pts"]]
            item["pts"] = scaled_pts
            xs = [p[0] for p in scaled_pts]
            ys = [p[1] for p in scaled_pts]
            item["bbox"] = [min(xs), min(ys), max(xs), max(ys)]
        elif "bbox" in s and s["bbox"]:
            item["bbox"] = [
                round(s["bbox"][0] * sx), round(s["bbox"][1] * sy),
                round(s["bbox"][2] * sx), round(s["bbox"][3] * sy),
            ]
        scaled.append(item)

    warning = None
    if abs(sx - sy) / max(sx, sy) > 0.03:
        warning = (
            "Ukuran foto berbeda dengan foto acuan gedung ini, "
            "sehingga posisi lot mungkin kurang tepat."
        )
    return scaled, warning


# ---------------------------------------------------------------------------
# Model & deteksi (Poligon 4 Titik + Multi-Titik Sampel)
# ---------------------------------------------------------------------------

def list_models(model_dir):
    path = Path(model_dir)
    if not path.is_dir():
        raise HTTPException(400, f"Folder tidak ditemukan: {model_dir}")
    return [
        {"name": p.name, "size_mb": round(p.stat().st_size / 1e6, 1)}
        for p in sorted(path.glob("*.pt"))
    ]


def nearest_existing_dir(path):
    """Folder terdekat yang masih ada, dipakai saat folder model hilang."""
    candidate = path
    while True:
        try:
            if candidate.is_dir():
                return candidate
        except OSError:
            pass
        if candidate.parent == candidate:
            return None
        candidate = candidate.parent


def get_model(path):
    key = str(path)
    with model_lock:
        if key not in model_cache:
            model_cache[key] = YOLO(key)
        return model_cache[key]


def _is_vehicle_label(label: str, total_classes: int) -> bool:
    clean = label.lower().strip()
    if any(k in clean for k in EMPTY_KEYWORDS):
        return False
    if any(k in clean for k in VEHICLE_KEYWORDS):
        return True
    # Jika model hanya punya 1 kelas dan namanya bukan 'empty', anggap sebagai kendaraan
    return total_classes == 1


# def car_in_slot_polygon(car_box, slot):
#     """Cek apakah mobil berada di dalam poligon slot memakai titik pusat dan area bawah bodi."""
#     x1, y1, x2, y2 = car_box
#     cx = int((x1 + x2) / 2)
#     w = max(1.0, x2 - x1)
#     h = max(1.0, y2 - y1)

#     sample_points = [
#         (cx, int(y1 + h * 0.50)),
#         (cx, int(y1 + h * 0.65)),
#         (cx, int(y1 + h * 0.80)),
#         (int(x1 + w * 0.35), int(y1 + h * 0.70)),
#         (int(x1 + w * 0.65), int(y1 + h * 0.70)),
#     ]

#     if "pts" in slot and slot["pts"] and len(slot["pts"]) >= 3:
#         poly = np.array(slot["pts"], dtype=np.int32)
#     else:
#         sx1, sy1, sx2, sy2 = slot["bbox"]
#         poly = np.array([[sx1, sy1], [sx2, sy1], [sx2, sy2], [sx1, sy2]], dtype=np.int32)

#     return any(cv2.pointPolygonTest(poly, pt, False) >= 0 for pt in sample_points)

# def _box_iou(box_a, box_b) -> float:
#     ax1, ay1, ax2, ay2 = box_a
#     bx1, by1, bx2, by2 = box_b
#     ix1, iy1 = max(ax1, bx1), max(ay1, by1)
#     ix2, iy2 = min(ax2, bx2), min(ay2, by2)
#     inter = max(0.0, ix2 - ix1) * max(0.0, iy2 - iy1)
#     if inter <= 0.0:
#         return 0.0
#     area_a = max(1e-6, (ax2 - ax1) * (ay2 - ay1))
#     area_b = max(1e-6, (bx2 - bx1) * (by2 - by1))
#     return inter / max(1e-6, area_a + area_b - inter)


# def _dedup_cars(raw_cars, iou_thresh=0.35):
#     """Gabungkan/saring kotak ganda yang menumpuk pada kendaraan yang sama."""
#     ordered = sorted(raw_cars, key=lambda c: c["conf"], reverse=True)
#     kept = []
#     for cand in ordered:
#         if any(_box_iou(cand["bbox"], existing["bbox"]) >= iou_thresh for existing in kept):
#             continue
#         kept.append(cand)
#     return kept

def car_in_slot_polygon(car_box, slot):
    """Cek apakah titik tengah-bawah mobil berada di dalam poligon slot."""
    x1, y1, x2, y2 = car_box
    cx = int((x1 + x2) / 2)
    h = max(1.0, y2 - y1)

    sample_points = [
        (cx, int(y1 + h * 0.55)),
        (cx, int(y1 + h * 0.70)),
    ]

    if "pts" in slot and slot["pts"] and len(slot["pts"]) >= 3:
        poly = np.array(slot["pts"], dtype=np.int32)
    else:
        sx1, sy1, sx2, sy2 = slot["bbox"]
        poly = np.array([[sx1, sy1], [sx2, sy1], [sx2, sy2], [sx1, sy2]], dtype=np.int32)

    return any(cv2.pointPolygonTest(poly, pt, False) > 0 for pt in sample_points)


def _box_overlap_score(box_a, box_b) -> float:
    """Hitung maksimum antara IoU dan rasio irisan terhadap kotak terkecil (IoS)."""
    ax1, ay1, ax2, ay2 = box_a
    bx1, by1, bx2, by2 = box_b
    ix1, iy1 = max(ax1, bx1), max(ay1, by1)
    ix2, iy2 = min(ax2, bx2), min(ay2, by2)
    inter = max(0.0, ix2 - ix1) * max(0.0, iy2 - iy1)
    if inter <= 0.0:
        return 0.0
    area_a = max(1e-6, (ax2 - ax1) * (ay2 - ay1))
    area_b = max(1e-6, (bx2 - bx1) * (by2 - by1))
    iou = inter / max(1e-6, area_a + area_b - inter)
    ios = inter / min(area_a, area_b)
    return max(iou, ios)


def _dedup_cars(raw_cars, overlap_thresh=0.35):
    """Saring kotak ganda yang menumpuk pada kendaraan yang sama."""
    ordered = sorted(raw_cars, key=lambda c: c["conf"], reverse=True)
    kept = []
    for cand in ordered:
        if any(_box_overlap_score(cand["bbox"], existing["bbox"]) >= overlap_thresh for existing in kept):
            continue
        kept.append(cand)
    return kept

def run_detection(photo, slots_in, model_path, conf, overlap):
    model = get_model(model_path)
    conf_val = float(conf) if conf is not None else DEFAULT_SETTINGS["conf"]
    overlap_val = float(overlap) if overlap is not None else DEFAULT_SETTINGS["overlap"]
    nms_iou = max(0.15, min(0.85, overlap_val))

    started = time.perf_counter()
    with model_lock:
        results = model.predict(
            source=str(PHOTO_DIR / photo["filename"]),
            conf=conf_val,
            iou=nms_iou,
            imgsz=960,
            save=False,
            verbose=False,
        )[0]
    elapsed_ms = round((time.perf_counter() - started) * 1000)

    class_names = [str(n) for n in results.names.values()]
    total_classes = len(results.names)

    raw_cars = []
    if results.boxes is not None:
        for box in results.boxes:
            cls_id = int(box.cls[0].item())
            label = str(results.names.get(cls_id, ""))
            if _is_vehicle_label(label, total_classes):
                raw_cars.append({
                    "bbox": [round(v, 1) for v in box.xyxy[0].cpu().numpy().tolist()],
                    "conf": round(float(box.conf[0].item()), 3),
                    "label": label,
                })

    dedup_thresh = max(0.20, min(nms_iou, 0.35))
    cars = _dedup_cars(raw_cars, overlap_thresh=dedup_thresh)

    cars.sort(key=lambda c: c["conf"], reverse=True)

    slots = []
    counts = {"empty": 0, "occupied": 0, "anomaly": 0}
    for slot in slots_in:
        matching = sum(1 for car in cars if car_in_slot_polygon(car["bbox"], slot))
        status = "empty" if matching == 0 else "occupied" if matching == 1 else "anomaly"
        counts[status] += 1
        slots.append({**slot, "status": status, "cars": matching})

    warning = None
    if not any(_is_vehicle_label(n, total_classes) for n in class_names):
        warning = f"Model ini tidak punya kelas kendaraan yang dikenali (kelas: {', '.join(class_names)})"

    return {
        "model": Path(model_path).name,
        "conf": conf_val,
        "overlap": overlap_val,
        "class_names": class_names,
        "warning": warning,
        "summary": {"total": len(slots), **counts},
        "slots": slots,
        "cars": cars,
        "elapsed_ms": elapsed_ms,
        "detected_at": datetime.now().astimezone().isoformat(timespec="microseconds"),
    }


# ---------------------------------------------------------------------------
# Skema request
# ---------------------------------------------------------------------------

class BuildingIn(BaseModel):
    name: str
    location: str = ""


class BuildingPatch(BaseModel):
    name: Optional[str] = None
    location: Optional[str] = None
    layout_photo_id: Optional[str] = None


class SlotIn(BaseModel):
    label: Optional[str] = None
    pts: Optional[list[list[float]]] = None
    bbox: Optional[list[float]] = None


class SlotsIn(BaseModel):
    slots: list[SlotIn]


class SettingsIn(BaseModel):
    model_dir: Optional[str] = None
    model: Optional[str] = None
    conf: Optional[float] = None
    overlap: Optional[float] = None


class DetectIn(BaseModel):
    model: Optional[str] = None
    conf: Optional[float] = None
    overlap: Optional[float] = None
    slots: Optional[list[SlotIn]] = None


# ---------------------------------------------------------------------------
# Endpoint
# ---------------------------------------------------------------------------

@app.get("/", include_in_schema=False)
def open_web_app():
    return RedirectResponse(os.environ.get("PETRAPARK_WEB_URL", "http://localhost:5600/"))


@app.get("/api/health")
def health():
    return {"status": "ok"}


@admin.get("/api/settings")
def get_settings():
    with db_lock:
        return load_db()["settings"]


@admin.put("/api/settings")
def update_settings(body: SettingsIn):
    with db_lock:
        db = load_db()
        settings = db["settings"]
        model_dir = body.model_dir if body.model_dir is not None else settings["model_dir"]
        models = [m["name"] for m in list_models(model_dir)]
        model = body.model if body.model is not None else settings["model"]
        if model not in models:
            if body.model is not None:
                raise HTTPException(400, f"Model '{model}' tidak ada di folder ini")
            model = models[0] if models else ""
        if body.conf is not None and not 0 < body.conf < 1:
            raise HTTPException(400, "Confidence harus di antara 0 dan 1")
        if body.overlap is not None and not 0 < body.overlap < 1:
            raise HTTPException(400, "Batas overlap harus di antara 0 dan 1")
        settings.update({
            "model_dir": str(Path(model_dir).resolve()),
            "model": model,
            "conf": body.conf if body.conf is not None else settings["conf"],
            "overlap": body.overlap if body.overlap is not None else settings["overlap"],
        })
        save_db(db)
        return settings


@admin.get("/api/models")
def get_models(dir: Optional[str] = None):
    with db_lock:
        model_dir = dir or load_db()["settings"]["model_dir"]
    return {"dir": str(Path(model_dir).resolve()), "models": list_models(model_dir)}


@admin.get("/api/browse")
def browse(path: Optional[str] = None):
    """Daftar subfolder dan file .pt, untuk memilih folder model dari UI."""
    with db_lock:
        current = Path(path or load_db()["settings"]["model_dir"]).resolve()
    parent = str(current.parent) if current.parent != current else None
    if not current.is_dir():
        nearest = nearest_existing_dir(current.parent)
        return {
            "path": str(current),
            "parent": parent,
            "dirs": [],
            "models": [],
            "exists": False,
            "nearest": str(nearest) if nearest is not None else None,
            "message": f"Folder tidak ditemukan: {current}",
        }
    dirs = []
    for p in sorted(current.iterdir(), key=lambda p: p.name.lower()):
        try:
            if p.is_dir() and not p.name.startswith("."):
                dirs.append(p.name)
        except OSError:
            continue
    return {
        "path": str(current),
        "parent": parent,
        "dirs": dirs,
        "models": list_models(current),
        "exists": True,
        "nearest": None,
        "message": None,
    }


@viewer.get("/api/buildings")
def get_buildings():
    with db_lock:
        db = load_db()
    return [building_summary(db, b) for b in db["buildings"]]


@viewer.get("/api/buildings/{building_id}/occupancy")
def get_occupancy(building_id: str):
    with db_lock:
        db = load_db()
        building = find(db["buildings"], building_id, "Gedung")
        return {
            "building": building_summary(db, building),
            "photos": [photo_summary(p) for p in camera_photos(db, building_id)],
        }


@admin.get("/api/buildings/{building_id}")
def get_building(building_id: str):
    with db_lock:
        db = load_db()
    return building_summary(db, find(db["buildings"], building_id, "Gedung"))


@admin.get("/api/buildings/{building_id}/layout")
def get_layout(building_id: str):
    with db_lock:
        db = load_db()
    layout = layout_photo(db, find(db["buildings"], building_id, "Gedung"))
    if layout is None:
        return {"width": None, "height": None, "slots": []}
    return {"width": layout["width"], "height": layout["height"], "slots": layout["slots"]}


def clean_name(name, db, skip_id=None):
    name = name.strip()
    if not name:
        raise HTTPException(400, "Nama gedung tidak boleh kosong")
    if any(b["name"].lower() == name.lower() and b["id"] != skip_id for b in db["buildings"]):
        raise HTTPException(409, f"'{name}' sudah ada")
    return name


@admin.post("/api/buildings", status_code=201)
def add_building(body: BuildingIn):
    with db_lock:
        db = load_db()
        building = {
            "id": new_id(),
            "name": clean_name(body.name, db),
            "location": body.location.strip(),
            "layout_photo_id": None,
            "created_at": now_iso(),
        }
        db["buildings"].append(building)
        save_db(db)
        return building_summary(db, building)


@admin.patch("/api/buildings/{building_id}")
def update_building(building_id: str, body: BuildingPatch):
    with db_lock:
        db = load_db()
        building = find(db["buildings"], building_id, "Gedung")
        if body.name is not None:
            building["name"] = clean_name(body.name, db, skip_id=building_id)
        if body.location is not None:
            building["location"] = body.location.strip()
        if body.layout_photo_id is not None:
            photo = find(db["photos"], body.layout_photo_id, "Foto")
            if photo["building_id"] != building_id:
                raise HTTPException(400, "Foto ini bukan milik gedung tersebut")
            if not photo["slots"]:
                raise HTTPException(400, "Foto acuan harus punya slot. Atur slotnya dulu.")
            building["layout_photo_id"] = photo["id"]
        save_db(db)
        return building_summary(db, building)


@admin.delete("/api/buildings/{building_id}", status_code=204)
def delete_building(building_id: str):
    with db_lock:
        db = load_db()
        find(db["buildings"], building_id, "Gedung")
        for photo in [p for p in db["photos"] if p["building_id"] == building_id]:
            (PHOTO_DIR / photo["filename"]).unlink(missing_ok=True)
        db["photos"] = [p for p in db["photos"] if p["building_id"] != building_id]
        db["buildings"] = [b for b in db["buildings"] if b["id"] != building_id]
        save_db(db)


@admin.get("/api/buildings/{building_id}/photos")
def get_photos(building_id: str):
    with db_lock:
        db = load_db()
    find(db["buildings"], building_id, "Gedung")
    return [photo_summary(p) for p in db["photos"] if p["building_id"] == building_id]


@admin.post("/api/buildings/{building_id}/photos", status_code=201)
async def upload_photo(building_id: str, file: UploadFile = File(...)):
    data = await file.read()
    with db_lock:
        db = load_db()
        find(db["buildings"], building_id, "Gedung")
        photo = store_photo(building_id, file.filename or "foto.jpg", data)
        db["photos"].append(photo)
        save_db(db)
    return photo_summary(photo)


@admin.get("/api/photos/{photo_id}")
def get_photo(photo_id: str):
    with db_lock:
        db = load_db()
    return photo_summary(find(db["photos"], photo_id, "Foto"))


@viewer.get("/api/photos/{photo_id}/image")
def get_photo_image(photo_id: str, role: Optional[str] = Depends(auth.optional_role)):
    with db_lock:
        db = load_db()
    photo = find(db["photos"], photo_id, "Foto")
    if role != "admin" and photo not in camera_photos(db, photo["building_id"]):
        raise HTTPException(404, "Foto tidak ditemukan")
    return FileResponse(PHOTO_DIR / photo["filename"], headers={"Cache-Control": "private, no-store"})


@admin.delete("/api/photos/{photo_id}", status_code=204)
def delete_photo(photo_id: str):
    with db_lock:
        db = load_db()
        photo = find(db["photos"], photo_id, "Foto")
        (PHOTO_DIR / photo["filename"]).unlink(missing_ok=True)
        db["photos"] = [p for p in db["photos"] if p["id"] != photo_id]
        save_db(db)


@admin.put("/api/photos/{photo_id}/slots")
def save_slots(photo_id: str, body: SlotsIn):
    with db_lock:
        db = load_db()
        photo = find(db["photos"], photo_id, "Foto")
        slots = normalize_slots(
            [s.model_dump() for s in body.slots], photo["width"], photo["height"]
        )
        result = photo["last_result"]
        if result and [s["pts"] for s in slots] == [s.get("pts") for s in result["slots"]]:
            for slot, res in zip(slots, result["slots"]):
                res["label"] = slot["label"]
        else:
            photo["last_result"] = None
        photo["slots"] = slots
        save_db(db)
    return photo_summary(photo)


@admin.post("/api/photos/{photo_id}/detect")
def detect(photo_id: str, body: DetectIn):
    with db_lock:
        db = load_db()
        photo = find(db["photos"], photo_id, "Foto")
        settings = db["settings"]
        layout_warning = None
        if body.slots is not None:
            slots = normalize_slots([s.model_dump() for s in body.slots], photo["width"], photo["height"])
            photo["slots"] = slots
            photo["last_result"] = None
            save_db(db)
            source = "manual"
        elif photo["slots"]:
            slots, source = photo["slots"], "photo"
        else:
            building = find(db["buildings"], photo["building_id"], "Gedung")
            layout = layout_photo(db, building)
            if layout:
                slots, layout_warning = scale_slots(
                    layout["slots"], layout["width"], layout["height"], photo["width"], photo["height"]
                )
                source = "building"
            else:
                slots, source = [], "none"
    model_name = body.model or settings["model"]
    model_path = Path(settings["model_dir"]) / model_name
    if not model_path.is_file():
        raise HTTPException(400, f"Model tidak ditemukan: {model_path}")
    result = run_detection(
        photo,
        slots,
        model_path,
        body.conf if body.conf is not None else settings["conf"],
        body.overlap if body.overlap is not None else settings["overlap"],
    )
    result["layout_source"] = source
    result["layout_warning"] = layout_warning
    with db_lock:
        db = load_db()
        stored = next((p for p in db["photos"] if p["id"] == photo_id), None)
        if stored is None:
            raise HTTPException(404, "Foto tidak ditemukan")
        if stored["slots"] != photo["slots"]:
            raise HTTPException(409, "Konfigurasi lot berubah. Jalankan deteksi kembali.")
        stored["last_result"] = result
        save_db(db)
    return result


app.include_router(viewer)
app.include_router(admin)


if __name__ == "__main__":
    import uvicorn

    uvicorn.run(app, host="127.0.0.1", port=8001)