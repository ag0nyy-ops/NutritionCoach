"""Search text, written exactly as the app's FoodText.normalize / FoodText.words write it (FoodSearch.swift), so a query typed in the
app finds what this build indexed. Keep the two in step; tests/test_text.py holds shared cases."""
import unicodedata, re, html

NUMBER_WORDS = {"one": "1", "two": "2", "three": "3", "four": "4", "five": "5", "six": "6", "seven": "7", "eight": "8", "nine": "9", "ten": "10", "twelve": "12"}

def fold(s):
    s = unicodedata.normalize("NFKD", s.lower())
    return "".join(ch for ch in s if not unicodedata.combining(ch))

def normalize(s):
    out, last = [], " "
    for ch in fold(s or ""):
        if ch in "'’`": continue
        if ch == "&": out.append(" and "); last = " "; continue
        if ch == "%": out.append(" % "); last = " "; continue
        if not ch.isalnum():
            if last != " ": out.append(" "); last = " "
            continue
        if last != " " and ch.isdigit() != last.isdigit(): out.append(" ")
        out.append(ch); last = ch
    return " ".join(NUMBER_WORDS.get(w, w) for w in "".join(out).split())

def stem(w):
    if len(w) > 3 and w.endswith("ies"): return w[:-3] + "y"
    if len(w) > 3 and w.endswith("es") and (w.endswith("ches") or w.endswith("shes") or w.endswith("xes")): return w[:-2]
    if len(w) > 3 and w.endswith("s") and not w.endswith("ss"): return w[:-1]
    return w

def words(s):
    return [stem(w) for w in re.split(r"[^0-9a-zÀ-￿]+", fold(s or "")) if w and any(c.isalnum() for c in w)]

SMALL = {"and", "or", "of", "with", "in", "the", "a", "an", "for", "to", "n", "w/"}
KEEP_UPPER = {"bbq", "usa", "xl", "xxl", "ii", "iii", "dha", "mct", "pb", "gf", "bcaa"}

def title(s):
    """USDA's ALL CAPS descriptions in title case ("GREEK NONFAT YOGURT, VANILLA" -> "Greek Nonfat Yogurt, Vanilla"); mixed case is kept."""
    s = re.sub(r"\s+", " ", html.unescape(s or "")).strip()
    if s != s.upper(): return s
    out = []
    for i, w in enumerate(s.lower().split(" ")):
        if i and w in SMALL: out.append(w); continue
        if w.strip(",.()") in KEEP_UPPER: out.append(w.upper()); continue
        out.append(re.sub(r"(^|[\s\-/(&])([a-z])", lambda m: m.group(1) + m.group(2).upper(), w))
    return " ".join(out)
