import json;
import math;
import re;
import secrets;
import time;

obj Outcome {
    has status: int,
        body: str;
}

glob id_re: re.Pattern = re.compile("[A-Za-z0-9_-]{8,64}"),
     color_re: re.Pattern = re.compile("#[0-9a-fA-F]{6}"),
     kinds: list[str] = ["rect", "ellipse", "sticky", "line", "frame", "image"],
     images: dict[str, bool] = {};

def need_num(d: dict[str, any], k: str) -> float;

def opt_num(d: dict[str, any], k: str) -> float | None;

def opt_text(d: dict[str, any]) -> str | None;

def opt_color(d: dict[str, any]) -> str | None;

def opt_frame(b: Board, d: dict[str, any], more: dict[str, bool], me: str) -> str | None;

def opt_opid(d: dict[str, any]) -> str | None;

def opt_id(d: dict[str, any]) -> str | None;

def opt_image(d: dict[str, any]) -> str | None;

def remove_shape(b: Board, sid: str, uid: str);

def restore_board(b: Board, uid: str, seq: int) -> Outcome;

def add_note(b: Board, sid: str, text: any, author: str) -> Outcome;

def read_shape(b: Board, d: dict[str, any], sid: str, more: dict[str, bool]) -> Shape;

def emit_shape(b: Board, s: Shape, uid: str, opid: str | None);

def emit_delete(b: Board, sid: str, uid: str);

def send_all(b: Board, data: str);

def new_id(b: Board) -> str;

def create_shape(b: Board, uid: str, d: dict[str, any]) -> Outcome;

def bulk_create(b: Board, uid: str, items: any) -> Outcome;

def patch_shape(b: Board, uid: str, sid: str, d: dict[str, any]) -> Outcome;

def delete_shape(b: Board, uid: str, sid: str) -> Outcome;
