"""Spec 27: the vision board. Photos are JPEG files in VISION_DIR, rows keep caption and order."""

import uuid
from pathlib import Path

from fastapi import APIRouter, Depends, HTTPException, Request, Response
from fastapi.responses import FileResponse
from pydantic import BaseModel, Field
from sqlalchemy import select

from app import activity
from app.auth import require_token
from app.clock import Clock, get_clock
from app.models import VisionPhoto

router = APIRouter(dependencies=[Depends(require_token)])
MAX_BYTES = 2 * 1024 * 1024


def _dir(request: Request) -> Path:
    d = Path(request.app.state.settings.vision_dir).expanduser()
    d.mkdir(parents=True, exist_ok=True)
    return d


class CaptionIn(BaseModel):
    caption: str = Field("", max_length=120)


@router.get("/vision")
def list_photos(request: Request):
    with request.app.state.session_factory() as db:
        rows = db.scalars(select(VisionPhoto).order_by(VisionPhoto.id)).all()
        return [{"id": p.id, "caption": p.caption} for p in rows]


@router.post("/vision")
async def add_photo(request: Request, caption: str = "", clock: Clock = Depends(get_clock)):
    if request.headers.get("content-type") != "image/jpeg":
        raise HTTPException(422, "send a JPEG")
    data = await request.body()
    if len(data) > MAX_BYTES:
        raise HTTPException(413, "photo is over 2 MB")
    if not data.startswith(b"\xff\xd8\xff"):
        raise HTTPException(422, "send a JPEG")
    name = f"{uuid.uuid4().hex}.jpg"  # never a client chosen name, so no path tricks
    (_dir(request) / name).write_bytes(data)
    with request.app.state.session_factory() as db:
        p = VisionPhoto(file=name, caption=caption.strip()[:120], created_at=clock.now())
        db.add(p)
        db.commit()
        out = {"id": p.id, "caption": p.caption}
    activity.record(
        request.app.state.session_factory,
        clock.now(),
        "vision_add",
        "vision board: added a photo" + (f" ({out['caption']})" if out["caption"] else ""),
    )
    return out


def _get(db, pid: int) -> VisionPhoto:
    p = db.get(VisionPhoto, pid)
    if not p:
        raise HTTPException(404, "no such photo")
    return p


@router.get("/vision/{pid}")
def get_photo(pid: int, request: Request):
    with request.app.state.session_factory() as db:
        f = _get(db, pid).file
    return FileResponse(_dir(request) / f, media_type="image/jpeg")


@router.patch("/vision/{pid}")
def caption_photo(pid: int, body: CaptionIn, request: Request):
    with request.app.state.session_factory() as db:
        p = _get(db, pid)
        p.caption = body.caption.strip()
        db.commit()
        return {"id": p.id, "caption": p.caption}


@router.delete("/vision/{pid}", status_code=204)
def delete_photo(pid: int, request: Request, clock: Clock = Depends(get_clock)):
    with request.app.state.session_factory() as db:
        p = _get(db, pid)
        (_dir(request) / p.file).unlink(missing_ok=True)
        db.delete(p)
        db.commit()
    activity.record(
        request.app.state.session_factory,
        clock.now(),
        "vision_remove",
        "vision board: removed a photo",
    )
    return Response(status_code=204)
