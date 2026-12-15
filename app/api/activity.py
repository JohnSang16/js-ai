"""Spec 32: phone-only actions, and "push log now"."""

from typing import Literal
from zoneinfo import ZoneInfo

from fastapi import APIRouter, Depends, HTTPException, Request
from pydantic import BaseModel, Field

from app import activity
from app.auth import require_token
from app.clock import Clock, get_clock

router = APIRouter(dependencies=[Depends(require_token)])


class ActivityIn(BaseModel):
    kind: Literal["eod_closed", "reminder_completed"]
    text: str = Field(min_length=1, max_length=300)


@router.post("/activity")
def add(body: ActivityIn, request: Request, clock: Clock = Depends(get_clock)):
    activity.record(request.app.state.session_factory, clock.now(), body.kind, body.text)
    return {"ok": True}


@router.post("/activity/push")
def push_now(request: Request, clock: Clock = Depends(get_clock)):
    st = request.app.state.settings
    try:
        return activity.push(
            st.obsidian_vault_path,
            request.app.state.session_factory,
            clock.now(),
            ZoneInfo(st.user_timezone),
            "manual",
        )
    except FileNotFoundError as e:
        raise HTTPException(409, str(e)) from e
    except Exception as e:  # git said no: say so instead of a bare 500
        raise HTTPException(502, "couldn't commit the activity log in the vault") from e
