"""Spec 29: ask chats, kept so they survive reinstalling the app. Bodies are never logged."""

import json
import uuid

from fastapi import APIRouter, Depends, HTTPException, Request, Response
from sqlalchemy import select

from app.auth import require_token
from app.clock import Clock, get_clock
from app.models import ChatRecord

router = APIRouter(dependencies=[Depends(require_token)])
MAX_BYTES = 1024 * 1024


@router.get("/chats")
def list_chats(request: Request):
    with request.app.state.session_factory() as db:
        rows = db.scalars(select(ChatRecord).order_by(ChatRecord.updated_at.desc())).all()
        return [json.loads(r.body) for r in rows]


@router.put("/chats/{cid}", status_code=204)
async def put_chat(cid: uuid.UUID, request: Request, clock: Clock = Depends(get_clock)):
    raw = await request.body()
    if len(raw) > MAX_BYTES:
        raise HTTPException(413, "chat is over 1 MB")
    try:
        json.loads(raw)
    except ValueError:
        raise HTTPException(422, "send the chat as JSON") from None
    with request.app.state.session_factory() as db:
        db.merge(ChatRecord(id=str(cid), body=raw.decode(), updated_at=clock.now()))
        db.commit()
    return Response(status_code=204)


@router.delete("/chats/{cid}", status_code=204)
def delete_chat(cid: uuid.UUID, request: Request):
    with request.app.state.session_factory() as db:
        if r := db.get(ChatRecord, str(cid)):
            db.delete(r)
            db.commit()
    return Response(status_code=204)
