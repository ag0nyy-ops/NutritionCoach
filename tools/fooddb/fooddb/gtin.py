"""Barcodes. Every product is keyed by its canonical GTIN: digits only, leading zeros dropped, so a UPC-A (12 digits),
the same code as EAN-13 (a leading 0) and as GTIN-14 (two leading 0s) are one key. The app does the same to a scanned code
(GTIN.swift); keep the two in step."""

def digits(code):
    return "".join(ch for ch in str(code or "") if ch.isdigit())

def check_digit(body):
    """GS1 check digit for the digits before it (any length)."""
    total = 0
    for i, ch in enumerate(reversed(body)):
        total += int(ch) * (3 if i % 2 == 0 else 1)
    return str((10 - total % 10) % 10)

def valid(code):
    d = digits(code)
    return len(d) in (8, 12, 13, 14) and check_digit(d[:-1]) == d[-1]

def upce_to_upca(code):
    """An 8-digit UPC-E (number system 0 or 1) expanded to its 12-digit UPC-A, or None."""
    d = digits(code)
    if len(d) != 8 or d[0] not in "01":
        return None
    ns, m, check = d[0], d[1:7], d[7]
    last = m[5]
    if last in "012":
        body = m[0:2] + last + "0000" + m[2:5]
    elif last == "3":
        body = m[0:3] + "00000" + m[3:5]
    elif last == "4":
        body = m[0:4] + "00000" + m[4]
    else:
        body = m[0:5] + "0000" + last
    upca = ns + body + check
    return upca if check_digit(upca[:-1]) == check else None

def canonical(code):
    """The lookup key for a barcode: digits without leading zeros ('' when there are no digits)."""
    return digits(code).lstrip("0")

def keys(code):
    """Every key a scanned code may be stored under: itself and, for a UPC-E, its UPC-A."""
    out = [canonical(code)]
    a = upce_to_upca(code)
    if a and canonical(a) not in out:
        out.append(canonical(a))
    return [k for k in out if k]

US_PREFIXES = tuple(f"{i:03d}" for i in range(0, 140))   # GS1 US and Canada company prefixes (000-139 as EAN-13)

def looks_us(code):
    """GS1 prefix 000-139 (EAN-13): a US or Canadian company number. A UPC-A gets its 0 back first."""
    d = digits(code)
    if len(d) == 14: d = d[1:]
    if len(d) == 12: d = "0" + d
    if len(d) == 8: return True                                  # UPC-E is a US/Canada format
    return len(d) == 13 and d.startswith(US_PREFIXES)
