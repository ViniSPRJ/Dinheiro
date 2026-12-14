"""
OCR text extraction and lightweight field parsing for card-receipt photos and
PDFs. ponytail: regex/heuristic field extraction tuned for common Brazilian
receipt formats (TOTAL/VALOR lines, DD/MM/YYYY dates) -- not a trained
receipt-layout model. Upgrade if accuracy on real receipts proves
insufficient; this is the small/cheap version the feature asked for.
"""
import io
import re
from datetime import datetime
from typing import Optional, Dict, Any


def extract_text(file_bytes: bytes, content_type: str) -> str:
    """OCRs an image or PDF receipt into raw text (Portuguese language pack).

    Imports pytesseract/pdf2image/Pillow lazily so this module (and the pure
    parse_receipt_fields below) stays importable -- and unit-testable -- in
    environments without the native tesseract/poppler binaries installed.
    """
    import pytesseract
    from PIL import Image
    from pdf2image import convert_from_bytes

    if content_type == "application/pdf":
        pages = convert_from_bytes(file_bytes)
        return "\n".join(pytesseract.image_to_string(page, lang="por") for page in pages)

    image = Image.open(io.BytesIO(file_bytes))
    return pytesseract.image_to_string(image, lang="por")


# Read one complete line at a time. A subtotal, discount or change due
# must never supply the amount just because it is larger than the total.
_TOTAL_PATTERN = re.compile(
    r"(?:valor\s*total|total|valor(?!\s+(?:recebido|pago|do\s+troco)\b))\b\s*(?::\s*|-\s*(?=R\$|BRL)|-\s+)?(.*)",
    re.IGNORECASE,
)
_DATE_PATTERN = re.compile(r"(?<!\d)(?<!\d[/.\-])(\d{2})[/.\-](\d{2})[/.\-](\d{4}|\d{2})(?!\d|[/.\-]\d)")


def _receipt_total(raw_text: str) -> Optional[float]:
    # The response has no currency field. Do not combine nominal amounts.
    if re.search(r"\b(?:USD|EUR|GBP)\b|US\s*\$|(?<!R)\$|[€£]", raw_text, re.IGNORECASE):
        return None

    total = None
    for line in raw_text.splitlines():
        match = _TOTAL_PATTERN.fullmatch(line.strip())
        if not match:
            continue
        value = re.sub(r"^(?:R\$|BRL)\s*", "", match.group(1), flags=re.IGNORECASE)
        candidate = _parse_amount(value)
        if candidate is None or (total is not None and candidate != total):
            return None
        total = candidate
    return total


def _parse_amount(raw: str) -> Optional[float]:
    # Require an unambiguous decimal separator. A lone 1.234 may be a
    # thousands group or a recognition error and needs manual confirmation.
    value = raw.strip()
    # OCR frequently writes thin, nonbreaking or ordinary spaces between groups.
    if re.fullmatch(r"[0-9]{1,3}(?:[ \u00a0\u202f\u2009][0-9]{3})+(?:[.,][0-9]{1,2})?", value):
        value = "".join(value.split())
    if re.fullmatch(r"[0-9]+", value):
        normalized = value
    elif re.fullmatch(r"(?:[0-9]+|[0-9]{1,3}(?:\.[0-9]{3})+),[0-9]{1,2}", value):
        normalized = value.replace(".", "").replace(",", ".")
    elif re.fullmatch(r"(?:[0-9]+|[0-9]{1,3}(?:,[0-9]{3})+)\.[0-9]{1,2}", value):
        normalized = value.replace(",", "")
    else:
        return None
    if len(normalized.split(".")[0]) > 13:
        return None
    return float(normalized)


def _parse_date(raw_text: str) -> Optional[str]:
    match = _DATE_PATTERN.search(raw_text)
    if not match:
        return None
    day, month, year = match.groups()
    if len(year) == 2:
        year = f"20{year}"
    try:
        return datetime(int(year), int(month), int(day)).date().isoformat()
    except ValueError:
        return None


def _parse_merchant(raw_text: str) -> Optional[str]:
    for line in raw_text.splitlines():
        candidate = line.strip()
        # ponytail: heuristic -- the first non-empty, mostly-alphabetic line is
        # usually the merchant name header on Brazilian receipts. Skip lines
        # that look like a date or are mostly digits/punctuation instead.
        if not candidate or len(candidate) < 3:
            continue
        if re.search(r"\d{2}[/.\-]\d{2}", candidate):
            continue
        if sum(c.isalpha() for c in candidate) < len(candidate) * 0.4:
            continue
        return candidate[:100]
    return None


def parse_receipt_fields(raw_text: str) -> Dict[str, Any]:
    """Best-effort extraction of amount/date/merchant from OCR'd receipt text."""
    return {
        "amount": _receipt_total(raw_text),
        "date": _parse_date(raw_text),
        "merchant": _parse_merchant(raw_text),
        "raw_text": raw_text,
    }
