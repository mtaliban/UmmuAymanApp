# SEHEMU A — FastAPI (tayari kwa copy-paste)

Hati hii ina code ya backend kwa PDF zote zilizokwisha fanywa kwenye app:

| PDF | Kinachoongezwa |
|---|---|
| UMMU-STOCK-FUTA | K4 (`qty` ni idadi mpya), K5, K6 + ulinzi wa aina iliyofutwa |
| UMMU-SIKU-ZA-NYUMA | S12 `GET /daily/calendar` |
| UMMU-RISITI-PDF | `customer.address`, `item.category`, jibu kamili la risiti + `shop.signature_name` |
| UMMU-RIPOTI-PDF-KAMILI | P1–P4: `expenses`, `expense_list`, `expense_groups`, `bars[].name/sales/capital/expenses` |
| UMMU-DAFTARI-PICHA | S13 `POST /daily/{date}/scan` (`app/routers/scan.py`) |
| UMMU-OFFLINE-CACHE | A1 gzip · A2 timing · A3 indexes |
| UMMU-PIN-TOKA | `PUT /auth/pin` + `POST /auth/logout` (204) |

## Anza hapa — faili 8, kwa mpangilio huu

| # | Faili | Nini cha kuongeza | Sehemu |
|---|---|---|---|
| 1 | `app/main.py` | gzip, `X-Time-Ms`, indexes (pamoja na za `client_id`) | 1 · 9.4 |
| 2 | `app/routers/stock.py` | K4 (qty kamili), K5, K6, ulinzi `_alive` | 2 |
| 3 | `app/routers/daily.py` | S12 kalenda; `client_id` kwenye `LineIn`/`ExpenseIn`; `insert_line`/`insert_expense` | 3 · 9.1–9.2 |
| 4 | `app/routers/scan.py` *(mpya)* | picha ya daftari → AI → mauzo | 4 |
| 5 | `app/routers/reports.py` | P1–P4: `expenses`, `expense_list`, `expense_groups`, `bars[].name/sales/capital/expenses` | 5 |
| 6 | `app/routers/receipts.py` | `customer.address`, `item.category`, jibu kamili + `client_id` | 6 · 9.3 |
| 7 | `app/routers/auth.py` | `PUT /auth/pin` (400), `POST /auth/logout` (204) | 7 |
| 8 | `tests/` | pytest | 8 · 9.5 |

Mwanzo: `.env` + nginx (sehemu 0). Mwisho: orodha ya kukagua (sehemu 11).

**Kabla ya kubandika:** code hii inatumia helpers zilizopo kwenye backend yako —
`db`, `current_shop`, `err()`, `detail()`, `stock_list()`, `move()`, `day_sheet()`,
`editable()`, `today()`, `iso()`, `rows()`, `summarize()`, `by_name()`, `unsold()`,
`has_data_before()`, `SIKU`, `MW`, `MWEZI`. Kama jina la helper yako tofauti,
badilisha mstari mmoja tu pale inapotumika.

---

## 0. Mipangilio

```bash
# requirements.txt — ongeza
httpx
pillow
python-multipart
```

```bash
# .env — funguo za AI (zisiandikwe kwenye git)
AI_PROVIDER=gemini            # gemini | groq | claude
AI_FALLBACK=groq              # hiari, tenganisha kwa koma
GEMINI_API_KEY=...
GEMINI_MODEL=gemini-flash-latest
GROQ_API_KEY=...
GROQ_MODEL=meta-llama/llama-4-scout-17b-16e-instruct
ANTHROPIC_API_KEY=
CLAUDE_MODEL=
```

```nginx
# nginx (mbele ya FastAPI)
gzip on;
gzip_types application/json;
client_max_body_size 8m;      # picha ya daftari
proxy_read_timeout 90s;       # AI inaweza kuchukua sekunde 5–30
```

> Usiweke gzip ya nginx **na** `GZipMiddleware` kwa mpigo — chagua moja.

---

## 1. `app/main.py` — gzip, kipimo cha muda, indexes

```python
import logging
import time

from fastapi import FastAPI, Request
from fastapi.middleware.gzip import GZipMiddleware

from app.db import db

log = logging.getLogger("timing")


async def ensure_indexes() -> None:
    """Inaitwa mara moja server ikianza (startup/lifespan)."""
    await db.daily_sheets.create_index([("shop_id", 1), ("date", 1)], unique=True)
    await db.receipts.create_index([("shop_id", 1), ("date", 1)])
    await db.variants.create_index([("shop_id", 1)])
    await db.variants.create_index([("product_id", 1)])
    await db.products.create_index([("shop_id", 1), ("name", 1)])
    await db.stock_movements.create_index([("variant_id", 1)])
    # Historia / Kalenda / Ripoti
    await db.receipts.create_index([("shop_id", 1), ("cancelled", 1), ("date", 1)])


# app = FastAPI()  ← iliyopo; ongeza mistari hii miwili baada yake
app.add_middleware(GZipMiddleware, minimum_size=500)


@app.middleware("http")
async def timing(request: Request, call_next):
    t = time.perf_counter()
    resp = await call_next(request)
    ms = (time.perf_counter() - t) * 1000
    resp.headers["X-Time-Ms"] = f"{ms:.0f}"
    if ms > 800:
        log.warning("POLEPOLE %s %s %.0fms", request.method, request.url.path, ms)
    return resp
```

Na kwenye startup yako ya sasa:

```python
@app.on_event("startup")          # au ndani ya lifespan(), kama unatumia
async def _startup() -> None:
    await ensure_indexes()
```

**Lengo la muda** (server yenyewe): `/home`, `/daily/{d}`, `/stock`, `/stock/products/{id}` ≤ 300 ms ·
`/daily/history`, `/reports/day|week|month` ≤ 600 ms · `/reports/year` ≤ 1500 ms.

---

## 2. `app/routers/stock.py` — K4, K5, K6

```python
from fastapi import APIRouter, Depends
from bson import ObjectId
from pydantic import BaseModel, Field

from app.auth import current_shop
from app.db import db
from app.errors import err            # err(422, "…") kama ilivyo kwako

router = APIRouter(prefix="/stock")


class VariantPatch(BaseModel):
    qty: int | None = Field(default=None, ge=0)      # idadi mpya KAMILI
    buying: int | None = Field(default=None, ge=0)
    selling: int | None = Field(default=None, ge=1)
    add_qty: int | None = None                        # ya zamani — imeondolewa


# ---------- K4 (badilisha ile ya zamani yote)
@router.patch("/variants/{vid}")
async def edit_variant(vid: str, body: VariantPatch, shop=Depends(current_shop)):
    if body.add_qty is not None:
        err(422, "Tumia qty")

    v = await db.variants.find_one({"_id": ObjectId(vid), "shop_id": shop["_id"]})
    if not v:
        err(404, "Haipo")

    upd = {}
    if body.qty is not None:
        upd["qty"] = body.qty
    if body.buying is not None:
        upd["buying"] = body.buying
    if body.selling is not None:
        upd["selling"] = body.selling

    if upd:
        await db.variants.update_one({"_id": v["_id"]}, {"$set": upd})

    # R2: idadi ikibadilika → stock_movements (delta, si idadi mpya)
    if body.qty is not None and body.qty != v["qty"]:
        await move(v["_id"], body.qty - v["qty"], "adjust")

    return await detail(shop["_id"], v["product_id"])      # ProductDetail


# ---------- K5 (mpya)
@router.delete("/variants/{vid}")
async def delete_variant(vid: str, shop=Depends(current_shop)):
    v = await db.variants.find_one({"_id": ObjectId(vid), "shop_id": shop["_id"]})
    if not v:
        err(404, "Haipo")

    p = await db.products.find_one({"_id": v["product_id"]})
    if p and not p.get("has_variants"):
        err(400, "Futa bidhaa nzima")        # R4 — bidhaa bila aina haifutwi peke yake

    await db.stock_movements.delete_many({"variant_id": v["_id"]})
    await db.variants.delete_one({"_id": v["_id"]})
    return await detail(shop["_id"], v["product_id"])      # aina zilizobaki, [] kama hakuna


# ---------- K6 (mpya)
@router.delete("/products/{pid}")
async def delete_product(pid: str, shop=Depends(current_shop)):
    p = await db.products.find_one({"_id": ObjectId(pid), "shop_id": shop["_id"]})
    if not p:
        err(404, "Haipo")

    vids = [v["_id"] async for v in db.variants.find({"product_id": p["_id"]}, {"_id": 1})]
    if vids:
        await db.stock_movements.delete_many({"variant_id": {"$in": vids}})
        await db.variants.delete_many({"_id": {"$in": vids}})
    await db.products.delete_one({"_id": p["_id"]})

    # daily_sheets na receipts HAZIGUSWI (R7)
    return await stock_list(shop)                            # StockList nzima (K0)
```

### Ulinzi: aina iliyofutwa kwenye Mauzo / Risiti

Mistari ya zamani inabaki na `variant_id` ya aina isiyopo tena. Kurudisha stock
kusilete kosa — ongeza mwanzoni mwa `take()` na `give_back()` (`daily.py`) na
popote stock inarudishwa (`receipts.py`):

```python
async def _alive(variant_id) -> bool:
    return bool(variant_id) and bool(await db.variants.find_one({"_id": variant_id}, {"_id": 1}))


# ndani ya take() / give_back() / cancel-receipt, kabla ya kugusa stock:
if not await _alive(variant_id):
    return 0        # aina imefutwa — usiguse stock, endelea na kazi
```

---

## 3. `app/routers/daily.py` — S12 (kalenda) + helpers za S13

```python
from datetime import date as dt, timedelta

from fastapi import Depends, APIRouter

from app.auth import current_shop
from app.db import db
from app.errors import err

router = APIRouter()


async def data_dates(shop_id, start: str, end: str) -> set[str]:
    """Tarehe (pamoja) zenye mistari, gharama au risiti isiyofutwa."""
    out: set[str] = set()
    async for s in db.daily_sheets.find(
        {
            "shop_id": shop_id,
            "date": {"$gte": start, "$lte": end},
            "$or": [{"lines.0": {"$exists": True}}, {"expenses.0": {"$exists": True}}],
        },
        {"date": 1},
    ):
        out.add(s["date"])
    for d in await db.receipts.distinct(
        "date",
        {"shop_id": shop_id, "date": {"$gte": start, "$lte": end}, "cancelled": {"$ne": True}},
    ):
        out.add(d)
    return out


async def first_date(shop_id) -> str | None:
    a = await db.daily_sheets.find_one(
        {"shop_id": shop_id, "$or": [{"lines.0": {"$exists": True}}, {"expenses.0": {"$exists": True}}]},
        {"date": 1},
        sort=[("date", 1)],
    )
    b = await db.receipts.find_one(
        {"shop_id": shop_id, "cancelled": {"$ne": True}}, {"date": 1}, sort=[("date", 1)]
    )
    ds = [x["date"] for x in (a, b) if x]
    return min(ds) if ds else None


# MUHIMU: iwe JUU ya /daily/{d} (kama /daily/history)
@router.get("/daily/calendar")
async def calendar(month: str | None = None, shop=Depends(current_shop)):
    t = dt.fromisoformat(today())
    y, m = (int(x) for x in month.split("-")) if month else (t.year, t.month)

    if (y, m) > (t.year, t.month):
        err(400, "Huwezi kuchagua mwezi ujao")

    start = dt(y, m, 1)
    end = (start.replace(day=28) + timedelta(days=4)).replace(day=1) - timedelta(days=1)
    days = await data_dates(shop["_id"], start.isoformat(), min(end, t).isoformat())
    fd = await first_date(shop["_id"])

    return {
        "month": f"{y:04d}-{m:02d}",
        "label": f"{MWEZI[m - 1].title()} {y}",
        "today": t.isoformat(),
        "days": sorted(days),
        "has_prev": bool(fd and fd < start.isoformat()),
        "has_next": (y, m) < (t.year, t.month),
    }
```

**Ulinzi uliopo (hakikisha upo kwa S2–S5):**

```python
if d > today():
    err(400, "Huwezi kuandika siku ijayo")
try:
    dt.fromisoformat(d)
except ValueError:
    err(422, "Tarehe si sahihi")
```

### S13 — toa mwili wa S2/S4 kwenye helpers

`scan.py` (sehemu 4) inaita `insert_line` na `insert_expense`, ili picha na **+**
zifanye kitu kile kile. Hamisha mwili wa `add_line` (S2) na `add_expense` (S4):

```python
async def insert_line(shop_id, d: str, body: "LineIn") -> None:
    """Mauzo: stock inapungua, stock_movements, mstari unaingia daily_sheets."""
    ...    # mwili uliokuwa ndani ya add_line (S2), bila Response


async def insert_expense(shop_id, d: str, body: "ExpenseIn") -> None:
    """Gharama: mstari unaingia daily_sheets.expenses."""
    ...    # mwili uliokuwa ndani ya add_expense (S4)


@router.post("/daily/{d}/lines")
async def add_line(d: str, body: LineIn, shop=Depends(current_shop)):
    await guard_day(d)                     # siku ijayo → 400, tarehe mbovu → 422
    await editable(shop["_id"], d)         # imehifadhiwa → 409
    await insert_line(shop["_id"], d, body)
    return await day_sheet(shop["_id"], d)


@router.post("/daily/{d}/expenses")
async def add_expense(d: str, body: ExpenseIn, shop=Depends(current_shop)):
    await guard_day(d)
    await editable(shop["_id"], d)
    await insert_expense(shop["_id"], d, body)
    return await day_sheet(shop["_id"], d)
```

---

## 4. `app/routers/scan.py` — S13 (picha → AI → mauzo)

```python
import base64
import difflib
import io
import json
import os
import re

import httpx
from fastapi import APIRouter, Depends, File, HTTPException, UploadFile
from PIL import Image, ImageOps
from pydantic import BaseModel, Field, ValidationError

from app.auth import current_shop
from app.db import db
from app.routers.daily import (
    LineIn,
    ExpenseIn,
    day_sheet,
    editable,
    insert_expense,
    insert_line,
    today,
)

router = APIRouter()

PROMPT = """Wewe ni msomaji wa daftari la mauzo la duka la nguo Tanzania.
Picha ni ukurasa wa daftari (Kiswahili, mwandiko wa mkono, unaweza kuwa orodha au jedwali).
Rudisha JSON PEKEE (bila maelezo, bila alama za code), kwa muundo huu kamili:
{"lines":[{"name":string,"qty":integer,"price":integer,"total":integer|null,"buying":integer|null}], "expenses":[{"name":string,"amount":integer}]}

SHERIA:
1. lines = bidhaa ZILIZOUZWA. price = bei ya kuuza ya KIMOJA kwa TSh.
   "3 x 8000", "3 @ 8000", "8000 x3", "abaya @8k x3" -> qty 3, price 8000, total 24000
   "Kanga 2 = 44000", "kanga 2pc 44000" -> qty 2, price 22000, total 44000
   "Pazua 35000" (hakuna idadi) -> qty 1, price 35000
   Jedwali (Bidhaa | Idadi | Bei | Jumla) -> soma kila safu hivyo hivyo.
2. Namba: "8,000" "8.000" "8000" "8k" "8 elfu" zote = 8000. "1.5k" = 1500. "laki 1" = 100000.
3. buying = bei ya KUNUNUA tu kama imeandikwa wazi (mf. "nunua 5000", "mtaji 5000"); vinginevyo null.
4. expenses = matumizi/gharama: usafiri, bodaboda, nauli, chakula, chai, kodi, umeme, luku, mifuko, maji, vocha, n.k.
   Hizi SI lines.
5. PUUZA: tarehe, vichwa (Bidhaa, Idadi...), majumla ya ukurasa ("Jumla", "Total"), mistari iliyokatwa,
   madeni na majina ya wateja.
6. Jina la bidhaa: kama linafanana na moja ya majina haya ya duka, tumia jina hilo la duka kamili;
   vinginevyo andika jina kama lilivyo: {names}
7. Usibuni chochote. Kama mstari hausomeki, uache.
8. Hakuna mauzo wala matumizi -> {"lines":[],"expenses":[]}
"""


# ---------------- muundo wa jibu la AI (A3)
class AiLine(BaseModel):
    name: str
    qty: int = Field(default=1)
    price: int = Field(default=0)
    total: int | None = None
    buying: int | None = None


class AiExpense(BaseModel):
    name: str
    amount: int


class AiResult(BaseModel):
    lines: list[AiLine] = []
    expenses: list[AiExpense] = []


# ---------------- picha
def prepare(data: bytes) -> str:
    img = ImageOps.exif_transpose(Image.open(io.BytesIO(data))).convert("RGB")
    img.thumbnail((1600, 1600))
    buf = io.BytesIO()
    img.save(buf, "JPEG", quality=85)
    return base64.b64encode(buf.getvalue()).decode()


# ---------------- watoa huduma (REST — hakuna SDK)
async def ask_gemini(b64: str, prompt: str) -> str:
    model, key = os.environ["GEMINI_MODEL"], os.environ["GEMINI_API_KEY"]
    url = f"https://generativelanguage.googleapis.com/v1beta/models/{model}:generateContent"
    body = {
        "contents": [{"parts": [{"text": prompt}, {"inline_data": {"mime_type": "image/jpeg", "data": b64}}]}],
        "generationConfig": {"temperature": 0, "responseMimeType": "application/json"},
    }
    async with httpx.AsyncClient(timeout=60) as c:
        r = await c.post(url, params={"key": key}, json=body)
        r.raise_for_status()
        return r.json()["candidates"][0]["content"]["parts"][0]["text"]


async def ask_groq(b64: str, prompt: str) -> str:
    body = {
        "model": os.environ["GROQ_MODEL"],
        "temperature": 0,
        "response_format": {"type": "json_object"},
        "messages": [
            {
                "role": "user",
                "content": [
                    {"type": "text", "text": prompt},
                    {"type": "image_url", "image_url": {"url": f"data:image/jpeg;base64,{b64}"}},
                ],
            }
        ],
    }
    async with httpx.AsyncClient(timeout=60) as c:
        r = await c.post(
            "https://api.groq.com/openai/v1/chat/completions",
            json=body,
            headers={"Authorization": f"Bearer {os.environ['GROQ_API_KEY']}"},
        )
        r.raise_for_status()
        return r.json()["choices"][0]["message"]["content"]


async def ask_claude(b64: str, prompt: str) -> str:
    body = {
        "model": os.environ["CLAUDE_MODEL"],
        "max_tokens": 2000,
        "temperature": 0,
        "messages": [
            {
                "role": "user",
                "content": [
                    {"type": "image", "source": {"type": "base64", "media_type": "image/jpeg", "data": b64}},
                    {"type": "text", "text": prompt},
                ],
            }
        ],
    }
    async with httpx.AsyncClient(timeout=60) as c:
        r = await c.post(
            "https://api.anthropic.com/v1/messages",
            json=body,
            headers={"x-api-key": os.environ["ANTHROPIC_API_KEY"], "anthropic-version": "2023-06-01"},
        )
        r.raise_for_status()
        return "".join(b.get("text", "") for b in r.json()["content"])


PROVIDERS = {"gemini": ask_gemini, "groq": ask_groq, "claude": ask_claude}


async def read_notebook(b64: str, prompt: str) -> AiResult:
    order = [os.environ.get("AI_PROVIDER", "gemini")] + [
        p.strip() for p in os.environ.get("AI_FALLBACK", "").split(",") if p.strip()
    ]
    last: Exception | None = None
    for p in order:
        try:
            txt = await PROVIDERS[p](b64, prompt)
        except (httpx.HTTPError, KeyError, IndexError) as e:
            last = e
            continue
        m = re.search(r"\{.*\}", txt, re.S)          # ondoa ``` au maneno
        try:
            return AiResult.model_validate(json.loads(m.group(0))) if m else AiResult()
        except (json.JSONDecodeError, ValidationError) as e:
            last = e
            continue
    raise HTTPException(503, "Jaribu tena baadaye")


# ---------------- ukaguzi (A6)
def _norm(s: str) -> str:
    s = re.sub(r"[^a-z0-9 ]", " ", s.lower())
    s = re.sub(r"\b(ya|za|la|wa|cha|vya)\b", " ", s)
    return " ".join(s.split())


def match(name: str, variants: list[dict]) -> dict | None:
    n = _norm(name)
    best, score = None, 0.0
    for v in variants:
        vn = _norm(v["name"])
        if vn == n:
            return v
        r = difflib.SequenceMatcher(None, n, vn).ratio()
        a, b = set(n.split()), set(vn.split())
        if a and b and (a <= b or b <= a):
            r = max(r, 0.9)
        if r > score:
            best, score = v, r
    return best if score >= 0.78 else None


def clean(res: AiResult) -> AiResult:
    lines, seen = [], set()
    for l in res.lines:
        name = " ".join(l.name.split()).strip(" -:.")
        if not name or re.fullmatch(r"(jumla|total|bidhaa|idadi|bei)", name, re.I):
            continue                                  # vichwa / majumla
        qty = l.qty if 1 <= l.qty <= 999 else 1
        price = l.price
        if l.total:
            if not price or abs(qty * price - l.total) > 1:
                if price and l.total % price == 0 and 1 <= l.total // price <= 999:
                    qty = l.total // price            # "8000 … 24000" -> idadi 3
                elif qty and l.total % qty == 0:
                    price = l.total // qty            # jumla tu -> bei ya kimoja
        if not (100 <= price <= 50_000_000):
            continue                                  # bei isiyowezekana
        key = (name.lower(), qty, price)
        if key in seen:
            continue
        seen.add(key)
        lines.append(AiLine(name=name, qty=qty, price=price, total=None, buying=l.buying))

    exps = [
        AiExpense(name=" ".join(e.name.split()), amount=e.amount)
        for e in res.expenses
        if e.name.strip() and 50 <= e.amount <= 50_000_000
    ]
    return AiResult(lines=lines, expenses=exps)


# ---------------- endpoint (A7)
@router.post("/daily/{d}/scan")
async def scan(d: str, image: UploadFile = File(...), shop=Depends(current_shop)):
    if d > today():
        raise HTTPException(400, "Huwezi kuandika siku ijayo")

    await editable(shop["_id"], d)                    # imehifadhiwa → 409

    data = await image.read()
    if not data or len(data) > 6 * 1024 * 1024:
        raise HTTPException(422, "Picha si sahihi")
    try:
        b64 = prepare(data)
    except Exception:
        raise HTTPException(422, "Picha si sahihi")

    variants = [v async for v in db.variants.find({"shop_id": shop["_id"]}, {"name": 1})]
    names = "\n".join(f"- {v['name']}" for v in variants[:400])

    res = clean(await read_notebook(b64, PROMPT.replace("{names}", names)))
    if not res.lines and not res.expenses:
        raise HTTPException(422, "Haikusomeka — piga picha tena")

    for l in res.lines:
        v = match(l.name, variants)
        body = (
            LineIn(variant_id=str(v["_id"]), qty=l.qty, selling=l.price)
            if v
            else LineIn(
                variant_id=None,
                name=l.name[:1].upper() + l.name[1:],
                qty=l.qty,
                selling=l.price,
                buying=l.buying or l.price,           # faida 0 mpaka irekebishwe
            )
        )
        await insert_line(shop["_id"], d, body)       # logic ile ile ya S2

    for e in res.expenses:
        await insert_expense(shop["_id"], d, ExpenseIn(name=e.name[:1].upper() + e.name[1:], amount=e.amount))

    return await day_sheet(shop["_id"], d)            # DaySheet ile ile ya S1
```

Sajili router: `app.include_router(scan.router)` kwenye `app/main.py`.

---

## 5. `app/routers/reports.py` — P1–P4 (PDF ya Ripoti)

```python
def chunk_name(kind: str, a: date, b: date) -> str:
    """Jina kamili la kipindi kidogo kwa PDF."""
    if kind == "week":
        return f"{SIKU[a.weekday()]} {a.day}"
    if kind == "month":
        return f"{a.day} {MW[a.month - 1]}" if a == b else f"{a.day} – {b.day} {MW[b.month - 1]}"
    return MWEZI[a.month - 1]


async def expense_items(shop_id, start: date, end: date) -> list[dict]:
    """Gharama zote kati ya tarehe (pamoja), kwa mpangilio wa tarehe."""
    out = []
    cur = db.daily_sheets.find(
        {"shop_id": shop_id, "date": {"$gte": iso(start), "$lte": iso(end)}},
        {"date": 1, "expenses": 1},
    ).sort("date", 1)
    async for s in cur:
        for e in s.get("expenses", []):
            out.append(
                {
                    "date": s["date"],
                    "name": (e.get("name") or "").strip() or "Gharama",
                    "amount": int(e.get("amount", 0)),
                }
            )
    return out


def group_expenses(items: list[dict]) -> list[dict]:
    g: dict[str, dict] = {}
    for e in items:
        k = e["name"].strip().lower()
        a = g.setdefault(k, {"name": e["name"].strip(), "count": 0, "amount": 0})
        a["count"] += 1
        a["amount"] += e["amount"]
    return sorted(g.values(), key=lambda a: (-a["amount"], a["name"]))
```

**P1 — `day_report`:** kabla ya `return`:

```python
exps = await expense_items(shop["_id"], day, day)
```

na ndani ya dict ya return ongeza:

```python
"expenses": [{"name": e["name"], "amount": e["amount"]} for e in exps],
"items": products,   # kama jina lilikuwa `items`, liache; app inasoma `products`
```

**P2–P4 — `period()` (badilisha yote):**

```python
async def period(shop, start: date, end: date, chunks, kind, label, short):
    """chunks = [(key_date, label, chunk_start, chunk_end)]"""
    rs, exp = await rows(shop["_id"], start, end)
    t = today()
    bars = []
    for key, lab, a, b in chunks:
        name = chunk_name(kind, a, b)
        if a > t:
            bars.append(
                {"key": iso(key), "label": lab, "name": name,
                 "net": None, "sales": None, "capital": None, "expenses": None}
            )
            continue
        part = [r for r in rs if iso(a) <= r[0] <= iso(b)]
        e = sum(v for k, v in exp.items() if iso(a) <= k <= iso(b))
        s_ = summarize(part, e)
        bars.append(
            {"key": iso(key), "label": lab, "name": name,
             "net": s_["net"], "sales": s_["sales"], "capital": s_["capital"], "expenses": s_["expenses"]}
        )

    prods = by_name(rs)
    top = prods[:5]
    rest = [p for p in prods if p not in top]
    low = sorted(rest, key=lambda a: (a["qty"], a["sales"]))[:3]
    s = summarize(rs, sum(exp.values()))
    exps = await expense_items(shop["_id"], start, end)

    return {
        "period": kind,
        "start": iso(start),
        "end": iso(end),
        "label": label,
        "short_label": short,
        "has_prev": await has_data_before(shop["_id"], start),
        "has_next": end < t,
        "summary": s,
        "bars": bars,
        "top": [{"name": p["name"], "qty": p["qty"], "profit": p["profit"]} for p in top],
        "low": [{"name": p["name"], "qty": p["qty"], "profit": p["profit"]} for p in low],
        "unsold": await unsold(shop["_id"], rs),
        "expense_list": exps,
        "expense_groups": group_expenses(exps),
    }
```

**Lazima zilingane:** `Σ expense_list[].amount == Σ expense_groups[].amount == summary.expenses` ·
`Σ bars[].net (zisizo null) == summary.net` · `Σ bars[].sales == summary.sales`.

---

## 6. `app/routers/receipts.py` — risiti mpya (muundo wa PDF)

```python
def item_json(it: dict) -> dict:
    qty, price, disc = int(it["qty"]), int(it["price"]), int(it.get("discount", 0))
    return {
        "name": it["name"],
        "category": it.get("category", ""),          # jina la bidhaa kuu (A2)
        "qty": qty,
        "price": price,
        "discount": disc,
        "amount": qty * (price - disc),
    }


async def receipt_json(shop: dict, r: dict) -> dict:
    items = [item_json(i) for i in r["items"]]
    total_qty = sum(i["qty"] for i in items)
    gross = sum(i["qty"] * i["price"] for i in items)
    discount = sum(i["qty"] * i["discount"] for i in items)
    paid = sum(i["amount"] for i in items)
    c = r.get("customer", {})
    return {
        "id": str(r["_id"]),
        "number": r["number"],
        "date": r["date"],
        "time": r.get("time", ""),
        "customer": {
            "name": c.get("name", ""),
            "phone": c.get("phone", ""),
            "address": (c.get("address") or c.get("location") or "").strip(),
        },
        "items": items,
        "total_qty": total_qty,
        "gross": gross,
        "discount": discount,
        "paid": paid,
        "shop": {
            "name": shop.get("name", "UMMU AYMAN OUTFITS"),
            "phone": shop.get("phone", ""),
            "email": shop.get("email", ""),
            "signature_name": shop.get("signature_name", "Ummu Ayman"),
        },
    }
```

**`POST /receipts` (C1):**

```python
class CustomerIn(BaseModel):
    name: str = ""
    phone: str | None = None
    address: str | None = None        # A1 — mpya
    location: str | None = None       # ya zamani (bado inakubaliwa)


@router.post("/receipts", status_code=201)
async def create_receipt(body: ReceiptIn, shop=Depends(current_shop)):
    name = (body.customer.name or "").strip()
    if not name:
        err(422, "Andika jina la mteja")

    address = (body.customer.address or body.customer.location or "").strip()[:120]
    phone = re.sub(r"\D", "", body.customer.phone or "")

    # … hesabu ya stock/bei kama ilivyo …
    items = []
    for it in body.items:
        v = await db.variants.find_one({"_id": ObjectId(it.variant_id), "shop_id": shop["_id"]})
        p = await db.products.find_one({"_id": v["product_id"]}, {"name": 1}) if v else None
        items.append(
            {
                "variant_id": v["_id"],
                "name": v["name"],
                "category": (p or {}).get("name", ""),      # A2 — hifadhi wakati wa kuandika
                "qty": it.qty,
                "price": it.price,
                "discount": it.discount,
                "buying": v["buying"],
            }
        )

    doc = {
        "shop_id": shop["_id"],
        "number": number,
        "date": today(),
        "time": now_hhmm(),
        "customer": {"name": name, "phone": phone, "address": address},
        "items": items,
        "cancelled": False,
    }
    res = await db.receipts.insert_one(doc)
    doc["_id"] = res.inserted_id
    return await receipt_json(shop, doc)
```

`GET /receipts/{id}` na `GET /receipts?date=` na `GET /receipts/history` zirudishe
`receipt_json(shop, doc)` (badala ya muundo wa zamani). `GET /me` iongezwe
`"signature_name": shop.get("signature_name", "Ummu Ayman")`.

---

## 7. `app/routers/auth.py` — Badilisha PIN · Toka

```python
import re

import bcrypt
from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel

from app.auth import current_shop
from app.db import db

router = APIRouter(prefix="/auth")


class PinChange(BaseModel):
    old_pin: str
    new_pin: str


@router.put("/pin")
async def change_pin(body: PinChange, shop=Depends(current_shop)):
    old, new = body.old_pin.strip(), body.new_pin.strip()

    # 400 (si 401!) — 401 inafanya app imtoe mtu nje
    if not bcrypt.checkpw(old.encode(), shop["pin_hash"].encode()):
        raise HTTPException(400, "PIN ya sasa si sahihi")
    if not re.fullmatch(r"\d{4}", new):
        raise HTTPException(400, "PIN mpya iwe namba 4")
    if new == old:
        raise HTTPException(400, "PIN mpya isiwe sawa na ya sasa")

    h = bcrypt.hashpw(new.encode(), bcrypt.gensalt()).decode()
    await db.shops.update_one({"_id": shop["_id"]}, {"$set": {"pin_hash": h}})
    return {"ok": True}


@router.post("/logout", status_code=204)
async def logout(shop=Depends(current_shop)):
    return None          # 204, bila body
```

Majaribio 5 mabaya ndani ya dakika 10 → `429 {"detail": "Subiri dakika 10"}`
(kizuizi kile kile cha `POST /auth/pin`). Token iliyopo inaendelea kufanya kazi
baada ya kubadilisha PIN.

---

## 8. pytest — nyongeza

```python
async def test_receipt_address_roundtrip(client, auth):
    r = await client.post("/receipts", json={
        "customer": {"name": "Ummu Ayman", "phone": "0763795801", "address": "Dar es Salaam, Ilala"},
        "items": [{"variant_id": VID_KANGA, "qty": 2, "price": 21000, "discount": 0}],
    }, headers=auth)
    assert r.status_code == 201
    rid = r.json()["id"]
    g = await client.get(f"/receipts/{rid}", headers=auth)
    assert g.json()["customer"]["address"] == "Dar es Salaam, Ilala"


async def test_receipt_without_address(client, auth):
    r = await client.post("/receipts", json={
        "customer": {"name": "Said Hamad"},
        "items": [{"variant_id": VID_KANGA, "qty": 1, "price": 1000}],
    }, headers=auth)
    assert r.json()["customer"]["address"] == ""      # "" si None


async def test_receipt_category(client, auth):
    r = await client.post("/receipts", json={
        "customer": {"name": "X"},
        "items": [{"variant_id": VID_ABAYA, "qty": 3, "price": 60000, "discount": 5000}],
    }, headers=auth)
    item = r.json()["items"][0]
    assert item["category"] == "Abaya"
    assert item["amount"] == 3 * (60000 - 5000)


async def test_receipt_totals(client, auth):
    r = await client.post("/receipts", json={"customer": {"name": "X"}, "items": [
        {"variant_id": VID_KANGA, "qty": 2, "price": 21000},
        {"variant_id": VID_ABAYA, "qty": 3, "price": 60000, "discount": 5000},
        {"variant_id": VID_KOFIA, "qty": 2, "price": 11000, "discount": 1000},
    ]}, headers=auth)
    j = r.json()
    assert (j["total_qty"], j["gross"], j["discount"], j["paid"]) == (7, 244000, 17000, 227000)
    assert sum(i["amount"] for i in j["items"]) == j["paid"]


async def test_calendar(client, auth):
    j = (await client.get("/daily/calendar?month=2026-11", headers=auth)).json()
    assert j["month"] == "2026-11" and j["today"] and isinstance(j["days"], list)
    assert j["has_next"] is False            # mwezi wa leo


async def test_calendar_future_month(client, auth):
    assert (await client.get("/daily/calendar?month=2099-01", headers=auth)).status_code == 400


async def test_stock_patch_qty_is_absolute(client, auth):
    await client.patch(f"/stock/variants/{VID_KANGA}", json={"qty": 2}, headers=auth)
    j = (await client.patch(f"/stock/variants/{VID_KANGA}", json={"qty": 1}, headers=auth)).json()
    qty = [v["qty"] for v in j["variants"] if v["id"] == VID_KANGA][0]
    assert qty == 1                          # 1, si 3


async def test_stock_delete_single_variant_of_simple_product(client, auth):
    r = await client.delete(f"/stock/variants/{VID_SIMPLE}", headers=auth)
    assert r.status_code == 400 and r.json()["detail"] == "Futa bidhaa nzima"


async def test_auth_pin_errors(client, auth):
    a = await client.put("/auth/pin", json={"old_pin": "9999", "new_pin": "1234"}, headers=auth)
    assert a.status_code == 400 and a.json()["detail"] == "PIN ya sasa si sahihi"
    b = await client.put("/auth/pin", json={"old_pin": "1234", "new_pin": "12"}, headers=auth)
    assert b.status_code == 400 and b.json()["detail"] == "PIN mpya iwe namba 4"
    c = await client.put("/auth/pin", json={"old_pin": "1234", "new_pin": "1234"}, headers=auth)
    assert c.status_code == 400 and c.json()["detail"] == "PIN mpya isiwe sawa na ya sasa"
```

---

## 9. `client_id` — Awamu 2 (kuandika bila mtandao)

Awamu 1 (cache) haitaji API mpya. **Awamu 2** inahitaji kitu kimoja tu:
app inaweza kutuma kitendo mara mbili (mtandao ulikatika baada ya server
kupokea), kwa hiyo kila kitendo cha kuandika kinakuja na `client_id`.
Server ikipokea `client_id` ile ile mara ya pili — **haiingizi mara ya pili**,
inarudisha jibu la mafanikio tu.

Ni nyongeza ndogo: field ya hiari. Maombi yasiyo na `client_id` (curl, tests,
app ya zamani) yanaendelea kufanya kazi kama kawaida.

### 9.1 Models — ongeza field moja kwa kila moja

```python
class LineIn(BaseModel):
    ...                                  # variant_id, name, qty, selling, buying
    client_id: str | None = None         # ← mpya


class ExpenseIn(BaseModel):
    ...                                  # name, amount
    client_id: str | None = None         # ← mpya


class ReceiptIn(BaseModel):
    ...                                  # customer, items, date
    client_id: str | None = None         # ← mpya
```

### 9.2 `insert_line` / `insert_expense` — usiingize mara mbili

Ndani ya `insert_line` (sehemu 3, S13), **kabla ya kugusa stock**:

```python
async def insert_line(shop_id, d: str, body: LineIn) -> None:
    if body.client_id:
        # Tayari imeingia (ombi lilirudi tena)? — usiingize tena, usigonge stock.
        old = await db.daily_sheets.find_one(
            {"shop_id": shop_id, "date": d, "lines.client_id": body.client_id},
            {"_id": 1},
        )
        if old:
            return
    ...    # mwili uliokuwa ndani ya add_line (S2)
    line = {
        ...,
        "client_id": body.client_id,      # ← hifadhi ili ukaguzi ufanye kazi
    }


async def insert_expense(shop_id, d: str, body: ExpenseIn) -> None:
    if body.client_id:
        old = await db.daily_sheets.find_one(
            {"shop_id": shop_id, "date": d, "expenses.client_id": body.client_id},
            {"_id": 1},
        )
        if old:
            return
    ...    # mwili uliokuwa ndani ya add_expense (S4)
    exp = {
        ...,
        "client_id": body.client_id,
    }
```

S2, S4 na `scan.py` zinaiita helpers hizi, kwa hiyo ukaguzi unafanyika sehemu
moja tu. **Muhimu:** ukaguzi uwe KABLA ya kupunguza stock, vinginevyo stock
inapungua mara mbili.

### 9.3 Risiti — namba halisi badala ya namba ya muda

App inaweza kutoa risiti bila mtandao ikiwa na namba ya muda (`T-01`). Server
ikipokea, inatoa namba halisi (`0007`):

```python
if body.client_id:
    old = await db.receipts.find_one(
        {"shop_id": shop["_id"], "client_id": body.client_id}, {"_id": 1}
    )
    if old:
        return await receipt_json(old["_id"])   # ile ile ya awali, si mpya

number = await next_number(shop["_id"])          # 0007
await db.receipts.insert_one({..., "client_id": body.client_id, "number": number})
```

Index ya kuzuia mara mbili hata kwa maombi yanayofika kwa wakati mmoja:

```python
await db.receipts.create_index(
    [("shop_id", 1), ("client_id", 1)], unique=True, sparse=True
)
```

### 9.4 Index za foleni (startup, sehemu 1)

```python
await db.daily_sheets.create_index(
    [("shop_id", 1), ("lines.client_id", 1)], sparse=True
)
await db.daily_sheets.create_index(
    [("shop_id", 1), ("expenses.client_id", 1)], sparse=True
)
```

### 9.5 pytest

```python
async def test_kuandika_mara_mbili_haingizi_mara_mbili(client, auth):
    body = {"name": "Pazua", "qty": 2, "selling": 35000, "buying": 25000,
            "client_id": "abc123"}
    a = await client.post("/daily/2026-11-25/lines", json=body, headers=auth)
    assert a.status_code == 200
    qty1 = a.json()["lines"][0]["qty"]

    b = await client.post("/daily/2026-11-25/lines", json=body, headers=auth)   # tena
    assert b.status_code == 200
    assert len(b.json()["lines"]) == 1          # haijaongezwa mara ya pili
    assert b.json()["lines"][0]["qty"] == qty1

    # stock ilipungua mara MOJA tu
    v = await client.get("/products/search-list", headers=auth)
    assert [x for x in v.json() if x["name"] == "Pazua"][0]["qty"] == 3   # 5 - 2
```

### 9.6 Mambo ya kuzingatia

- `client_id` ni string ya herufi 32 (hex) — `str | None`, bila validation ngumu.
- Kosa la kawaida linabaki lile lile (`409` siku imehifadhiwa, `400` siku ijayo):
  app inaondoa kitendo kwenye foleni na kuonyesha maneno mekundu mara moja.
- `409`/`400`/`422` **hazirudiwi** na app; ni `5xx` na kukosa mtandao pekee.
- Hakuna endpoint mpya, hakuna kubadilisha muundo wa majibu.

---

## 10. Amri za kukagua kwenye server

```bash
# muda na ukubwa wa jibu (badilisha TOKEN)
curl -s -o /dev/null -w "muda %{time_total}s · ukubwa %{size_download} bytes\n" \
  -H "Authorization: Bearer TOKEN" -H "Accept-Encoding: gzip" \
  "http://13.60.24.131/reports/year?date=2026-11-25"

curl -s -o /dev/null -w "muda %{time_total}s · ukubwa %{size_download} bytes\n" \
  -H "Authorization: Bearer TOKEN" "http://13.60.24.131/daily/history?limit=40"

# log za server
journalctl -u ummu-api -f | grep -E "POLEPOLE|ERROR|Traceback"
docker logs -f ummu-api 2>&1 | grep -E "POLEPOLE|ERROR|Traceback"
```

---

## 11. Orodha ya kukagua baada ya kubandika

- [ ] `PATCH /stock/variants/{id}` na `{"qty": 1}` inaweka idadi **1** (haiongezi), na `add_qty` inarudisha 422
- [ ] `DELETE /stock/variants/{id}` ya bidhaa bila aina → 400 “Futa bidhaa nzima”
- [ ] `DELETE /stock/products/{id}` inafuta aina + `stock_movements`, na `daily_sheets`/`receipts` hazigusi
- [ ] Kurekebisha mstari wa Mauzo wa aina iliyofutwa hakileti kosa (ulinzi wa `_alive`)
- [ ] `GET /daily/calendar?month=YYYY-MM` inarudisha `days`, `has_prev`, `has_next`; mwezi ujao → 400
- [ ] Risiti: `customer.address` inarudi ile ile, `category` ni jina la bidhaa kuu, `paid == Σ amount`
- [ ] Ripoti: `Σ expense_list == Σ expense_groups == summary.expenses`, `bars[].name` ni “Jumapili 22”, “1 – 7 Nov”, “Januari”
- [ ] `PUT /auth/pin` makosa ni **400** (si 401); `POST /auth/logout` → 204 bila body
- [ ] `POST /daily/{date}/scan` inarudisha `DaySheet`; picha mbovu → 422; siku iliyohifadhiwa → 409
- [ ] `X-Time-Ms` inaonekana kwenye majibu; `GET /reports/year` ≤ 1500 ms
- [ ] `POST /daily/{d}/lines` mara mbili na `client_id` ile ile → mstari mmoja, stock inapungua mara moja
- [ ] `POST /daily/{d}/expenses` mara mbili na `client_id` ile ile → gharama moja
- [ ] `POST /receipts` mara mbili na `client_id` ile ile → risiti moja, namba ile ile
- [ ] Index za `lines.client_id` / `expenses.client_id` / `receipts.client_id` zimeundwa
- [ ] `POST /receipts/{id}/items` inaongeza mstari kwenye risiti **hiyo hiyo** (namba ile ile), stock inapungua, jumla zinahesabiwa upya

---

## 12. Nyongeza: kuongeza bidhaa kwenye risiti iliyoandikwa

App (kitufe “Ongeza bidhaa” kwenye dirisha la **Hariri bidhaa**) sasa inaita
`POST /receipts/{id}/items` — risiti ni ile ile, namba haibadiliki. Kama route
hii haipo, seva inarudisha `404 Not Found` na app inaandika
“Seva haijawezesha kuongeza bidhaa kwenye risiti bado”.

Mkataba (umehakikiwa): mwili ni `variant_id` (au `null`), `name`, `qty`,
`price`, `discount` (kwa **kila kipande**, si jumla ya mstari), `buying` (hiari);
jibu ni risiti KAMILI kama `GET /receipts/{id}` — app inaichukua yote, haiihesabu
jumla yenyewe. 404 yenye `detail` halisi (“Risiti haipo”, “Bidhaa haipo”)
inaonyeshwa kama ilivyo; 404/405 ya router tu ndiyo inakuwa ujumbe wa “bado”.

Bandika hii kwenye `app/routers/receipts.py` (kando ya `edit_receipt_item`):

```python
class ReceiptItemAdd(BaseModel):
    variant_id: str | None = None
    name: str | None = None
    qty: int = 1
    price: int = 0
    discount: int = 0
    buying: int | None = None


@router.post("/receipts/{receipt_id}/items")
async def add_receipt_item(receipt_id: str, body: ReceiptItemAdd, shop=Depends(current_shop)):
    """Kuongeza bidhaa MPYA kwenye risiti iliyoandikwa (namba haibadiliki).

    Stock inatolewa kwa mstari mpya (`receipt_edit`) na jumla zinahesabiwa
    upya kwa `receipt_json` — jibu ni risiti kamili, sawa na `GET /receipts/{id}`.
    """
    try:
        oid = ObjectId(receipt_id)
    except Exception:
        err(404, "Risiti haipo")

    r = await db.receipts.find_one({"_id": oid, "shop_id": shop["_id"]})
    if not r:
        err(404, "Risiti haipo")
    if r.get("cancelled") or r.get("status") == "cancelled":
        err(400, "Risiti imekwisha kufutwa")

    qty = int(body.qty or 0)
    price = int(body.price or 0)
    disc = int(body.discount or 0)
    if qty < 1:
        err(422, "Jaza idadi")
    if price < 1:
        err(422, "Jaza bei")
    if disc < 0 or disc > price:
        err(422, "Punguzo ni kubwa kuliko bei")
    if body.buying is not None and int(body.buying) < 0:
        err(422, "Jaza buying")

    v = None
    if body.variant_id:
        try:
            v = await db.variants.find_one({"_id": ObjectId(body.variant_id), "shop_id": shop["_id"]})
        except Exception:
            v = None
        if not v:
            err(404, "Bidhaa haipo kwenye stock")

    name = (body.name or "").strip() or (v or {}).get("name", "")
    if not name:
        err(422, "Chagua au andika bidhaa")

    if v:
        res = await db.variants.update_one(
            {"_id": v["_id"], "shop_id": shop["_id"], "qty": {"$gte": qty}},
            {"$inc": {"qty": -qty}},
        )
        if res.modified_count == 0:
            err(400, f"{v['name']}: zipo {int(v.get('qty', 0))} tu")
        await db.stock_movements.insert_one({
            "shop_id": shop["_id"],
            "variant_id": v["_id"],
            "qty": -qty,
            "reason": "receipt_edit",
            "at": datetime.now(TZ),
        })

    p = await db.products.find_one({"_id": v["product_id"]}, {"name": 1}) if v else None
    item = {
        "id": str(ObjectId()),
        "variant_id": v["_id"] if v else None,
        "name": (v or {}).get("name") or name,
        "category": (p or {}).get("name", ""),
        "qty": qty,
        "price": price,
        "discount": disc,
        "buying": int(body.buying if body.buying is not None else (v or {}).get("buying", 0)),
    }

    await db.receipts.update_one({"_id": r["_id"]}, {"$push": {"items": item}})
    fresh = await db.receipts.find_one({"_id": r["_id"]})
    return await receipt_json(shop, fresh)
```

**Lazima:** `item_json()` (iliyopo kwenye faili hilo) irudishe `id` ya mstari —
app inaitumia kwa `PATCH`/`DELETE` ya mstari huo. Kama haitoi, ongeza:

```python
def item_json(it: dict) -> dict:
    ...
    return {
        "id": str(it.get("id") or it.get("_id", "")),
        # … fields zilizopo tayari (name, category, qty, price, discount, amount)
    }
```
