"""Spec 31: my hand set queue order. The ids I send lead the ranking in that order."""

from fastapi import APIRouter, Depends, Request
from pydantic import BaseModel, Field
from sqlalchemy import select, update

from app.auth import require_token
from app.models import Task

router = APIRouter(dependencies=[Depends(require_token)])


class QueueIn(BaseModel):
    ids: list[int] = Field(max_length=500)


@router.put("/queue")
def set_queue(body: QueueIn, request: Request):
    with request.app.state.session_factory() as db:
        db.execute(update(Task).values(manual_rank=None))
        known = {t.id: t for t in db.scalars(select(Task).where(Task.id.in_(body.ids)))}
        for n, i in enumerate(dict.fromkeys(body.ids)):  # repeats keep their first place
            if i in known:
                known[i].manual_rank = n
        db.commit()
    return {"ok": True}


@router.delete("/queue")
def clear_queue(request: Request):
    """Back to the automatic order."""
    with request.app.state.session_factory() as db:
        db.execute(update(Task).values(manual_rank=None))
        db.commit()
    return {"ok": True}
