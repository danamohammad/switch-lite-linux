#!/usr/bin/python3
"""Talks to YouTube for switch-tube. One JSON request per line in, one JSON answer per line out."""
import hashlib, http.server, json, os, re, secrets, shutil, sys, threading, time, urllib.error, urllib.parse, urllib.request
from concurrent.futures import ThreadPoolExecutor

API = "https://www.youtube.com/youtubei/v1/"
CONTEXT = {"client": {"clientName": "WEB", "clientVersion": "2.20261201.00.00", "hl": "en"}}
AGENT = "Mozilla/5.0 (X11; Linux aarch64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0.0.0 Safari/537.36"
START = ("night city 4k", "new game trailers", "music mix", "tech review", "nature documentary 4k")
VIDEOS = "EgZ2aWRlb3PyBgQKAjoA"
out = threading.Lock()


LOGIN = os.path.expanduser("~/.config/switch-tube-login")       # the small browser where the person signed in at Google
SITE = "https://www.youtube.com"


class Me:
    """The sign-in, read from that browser. It stays on the Switch and is only ever sent to YouTube."""
    stamp, jar, lock = None, {}, threading.Lock()

    def cookies(self):
        f = next((p for p in (LOGIN + "/Default/Cookies", LOGIN + "/Default/Network/Cookies") if os.path.exists(p)), "")
        if not f:
            self.stamp, self.jar = None, {}
            return self.jar
        stamp = os.stat(f).st_mtime
        with self.lock:
            if stamp != self.stamp:
                sys.path.insert(0, "/opt/switch-tube/yt-dlp")
                from yt_dlp.cookies import extract_cookies_from_browser
                quiet = type("No", (), dict.fromkeys(("debug", "info", "warning", "error"), lambda *a, **k: None))
                quiet.progress_bar = lambda *a: None
                self.jar = {c.name: c.value for c in extract_cookies_from_browser("chromium", LOGIN, quiet()) if c.domain.endswith("youtube.com")}
                self.stamp = stamp
        return self.jar

    def headers(self):
        c = self.cookies()
        key = c.get("SAPISID") or c.get("__Secure-3PAPISID")
        if not key:
            raise RuntimeError("Not signed in")
        now = str(int(time.time()))
        return {"Cookie": "; ".join(f"{k}={v}" for k, v in c.items()), "Origin": SITE, "X-Goog-AuthUser": "0",
                "Authorization": f"SAPISIDHASH {now}_" + hashlib.sha1(f"{now} {key} {SITE}".encode()).hexdigest()}


me = Me()


def mine(name, **body):
    """Like api(), but as the signed-in person."""
    return get(f"{API}{name}?prettyPrint=false", {"context": CONTEXT, **body}, me.headers())


def get(url, body=None, extra=()):
    r = urllib.request.Request(url, json.dumps(body).encode() if body else None,
                               {"User-Agent": AGENT, **({"Content-Type": "application/json"} if body else {}), **dict(extra)})
    with urllib.request.urlopen(r, timeout=12) as f:
        return json.loads(f.read())


def api(name, **body):
    return get(f"{API}{name}?prettyPrint=false", {"context": CONTEXT, **body})


def find(d, *keys):
    """Every value stored under one of the keys, in page order."""
    if isinstance(d, dict):
        for k, v in d.items():
            if k in keys:
                yield k, v
            elif k not in ("adSlotRenderer", "reelShelfRenderer"):
                yield from find(v, *keys)
    elif isinstance(d, list):
        for v in d:
            yield from find(v, *keys)


def first(d, key, other=None):
    return next((v for _, v in find(d, key)), other)


def text(o):
    if not isinstance(o, dict):
        return o if isinstance(o, str) else ""
    return o.get("simpleText") or o.get("content") or "".join(r.get("text", "") for r in o.get("runs", []))


def picture(o):
    s = first(o, "thumbnails") or first(o, "sources") or []
    u = s[-1].get("url", "") if s else ""
    return "https:" + u if u.startswith("//") else u


def video(kind, v):
    if kind == "videoRenderer":
        return {"id": v["videoId"], "title": text(v.get("title")), "length": text(v.get("lengthText")) or "LIVE",
                "channel": text(v.get("ownerText") or v.get("longBylineText")), "cid": first(v.get("ownerText") or v.get("longBylineText"), "browseId", ""),
                "views": text(v.get("shortViewCountText")), "date": text(v.get("publishedTimeText")), "avatar": picture(v.get("channelThumbnailSupportedRenderers"))}
    if v.get("contentType", "LOCKUP_CONTENT_TYPE_VIDEO") != "LOCKUP_CONTENT_TYPE_VIDEO" or not v.get("contentId"):
        return None
    m = first(v, "lockupMetadataViewModel", {})
    parts = [text(p.get("text")) for _, row in find(m.get("metadata"), "metadataParts") for p in row if p.get("text")]
    views = next((p for p in parts if re.search(r"view|watching", p)), "")
    date = next((p for p in parts if re.search(r" ago$|Streamed|Premier", p)), "")
    short = re.match(r"(\d+)(mo|[smhdwy]) ago$", date)
    if short:
        date = f"{short[1]} {WORD[short[2]]}{'' if short[1] == '1' else 's'} ago"
    length = next((text(b.get("text")) for _, b in find(v.get("contentImage"), "thumbnailBadgeViewModel") if re.match(r"[\d:]+$|LIVE", text(b.get("text")) or "")), "")
    return {"id": v["contentId"], "title": text(m.get("title")), "length": length, "channel": next((p for p in parts if p not in (views, date) and " ago" not in p), ""),
            "cid": first(m, "browseId", ""), "views": views, "date": date, "avatar": picture(m.get("image"))}


def videos(d):
    seen, found = set(), []
    for kind, v in find(d, "videoRenderer", "lockupViewModel"):
        try:
            x = video(kind, v)
        except (KeyError, TypeError, AttributeError):
            x = None
        if x and x["id"] not in seen and x["title"]:
            seen.add(x["id"])
            found.append(x)
    return found


def more(d):
    tokens = [first(c, "token") for _, c in find(d, "continuationItemRenderer")]
    return next((t for t in reversed(tokens) if t), "")


def search(q="", token=""):
    d = api("search", **({"continuation": token} if token else {"query": q}))
    return {"items": videos(d), "token": more(d)}


def channel(cid="", token=""):
    d = api("browse", **({"continuation": token} if token else {"browseId": cid, "params": VIDEOS}))
    meta = first(d, "channelMetadataRenderer", {})
    items = videos(d)
    for x in items:
        x["channel"], x["cid"], x["avatar"] = x["channel"] or meta.get("title", ""), cid or x["cid"], x["avatar"] or picture(meta.get("avatar"))
    return {"items": items, "token": more(d), "name": meta.get("title", ""), "avatar": picture(meta.get("avatar"))}


def watch(id):
    d = api("next", videoId=id)
    a, b = first(d, "videoPrimaryInfoRenderer", {}), first(d, "videoSecondaryInfoRenderer", {})
    o = first(b, "videoOwnerRenderer", {})
    return {"title": text(a.get("title")), "views": text(first(a, "viewCount", {}).get("videoViewCountRenderer", {}).get("viewCount") or first(a, "shortViewCount")),
            "date": text(a.get("relativeDateText")), "channel": text(o.get("title")), "cid": first(o.get("navigationEndpoint"), "browseId", ""),
            "avatar": picture(o.get("thumbnail")), "subs": text(o.get("subscriberCountText")), "about": text(b.get("attributedDescription"))[:3000],
            "items": [x for x in videos(first(d, "secondaryResults", {})) if x["id"] != id]}


def mix(lists, skip=()):
    seen, found = set(skip), []
    for n in range(max(map(len, lists), default=0)):
        for l in lists:
            if n < len(l) and l[n]["id"] not in seen:
                seen.add(l[n]["id"])
                found.append(l[n])
    return found


def together(jobs):
    """Runs the calls side by side. One that fails is left out, all failing is an error."""
    def one(j):
        try:
            return j()
        except Exception as e:
            return e
    with ThreadPoolExecutor(6) as p:
        done = list(p.map(one, jobs))
    good = [x for x in done if not isinstance(x, Exception)]
    if done and not good:
        raise done[0]
    return good


def home(seeds=(), subs=(), skip=()):
    jobs = [lambda s=s: watch(s)["items"][:12] for s in seeds] + [lambda c=c: channel(c)["items"][:4] for c in subs]
    if len(jobs) < 3:
        jobs += [lambda q=q: search(q)["items"][:8] for q in START]
    return {"items": mix(together(jobs), skip)}


AGE = {"s": 1, "m": 60, "h": 3600, "d": 86400, "w": 604800, "mo": 2.6e6, "y": 3.2e7}
WORD = {"s": "second", "m": "minute", "h": "hour", "d": "day", "w": "week", "mo": "month", "y": "year"}


def age(x):
    m = re.search(r"(\d+) ?(mo|[smhdwy])", x["date"])
    return int(m[1]) * AGE[m[2]] if m else 0


def latest(subs=()):
    lists = together([lambda c=c: channel(c)["items"][:12] for c in subs])
    return {"items": sorted((x for l in lists for x in l), key=age)}


def suggest(q):
    u = "https://suggestqueries.google.com/complete/search?client=firefox&ds=yt&hl=en&oe=utf-8&ie=utf-8&q=" + urllib.parse.quote(q)
    return {"words": get(u)[1][:6]}


finder, busy = None, threading.Lock()


def load():
    global finder
    with busy:
        if not finder:
            sys.path.insert(0, "/opt/switch-tube/yt-dlp")
            import yt_dlp
            finder = yt_dlp.YoutubeDL({"quiet": True, "no_warnings": True, "noprogress": True, "logger": type("No", (), dict.fromkeys(("debug", "info", "warning", "error"), lambda *a: None))()})
    return finder


def open_(id, height=720):
    y = load()
    with busy:
        d = y.extract_info("https://www.youtube.com/watch?v=" + id, download=False, process=False)
        y.params["format"] = (f"bv*[height<={height}][vcodec^=avc1]+ba[ext=m4a]/bv*[height<={height}][vcodec^=vp]+ba/b[height<={height}]/b")
        y.format_selector = y.build_format_selector(y.params["format"])
        d = y.process_video_result(d, download=False)
    f = d.get("requested_formats") or [d]
    return {"video": Pieces.way(f[0]["url"]), "audio": Pieces.way(f[1]["url"]) if len(f) > 1 else "", "subs": captions(id, d), "live": bool(d.get("is_live")),
            "length": d.get("duration") or 0, "size": f"{f[0].get('height') or ''}p{round(f[0].get('fps') or 0) or ''}"}


LANGS = {
    "ab": "Abkhazian", "aa": "Afar", "af": "Afrikaans", "ak": "Akan", "sq": "Albanian", "am": "Amharic", "ar": "Arabic", "hy": "Armenian",
    "as": "Assamese", "ay": "Aymara", "az": "Azerbaijani", "bn": "Bangla", "ba": "Bashkir", "eu": "Basque", "be": "Belarusian", "bho": "Bhojpuri",
    "bs": "Bosnian", "br": "Breton", "bg": "Bulgarian", "my": "Burmese", "ca": "Catalan", "ceb": "Cebuano", "zh-Hans": "Chinese (Simplified)",
    "zh-Hant": "Chinese (Traditional)", "co": "Corsican", "hr": "Croatian", "cs": "Czech", "da": "Danish", "dv": "Divehi", "nl": "Dutch",
    "dz": "Dzongkha", "en": "English", "eo": "Esperanto", "et": "Estonian", "ee": "Ewe", "fo": "Faroese", "fj": "Fijian", "fil": "Filipino",
    "fi": "Finnish", "fr": "French", "gaa": "Ga", "gl": "Galician", "lg": "Ganda", "ka": "Georgian", "de": "German", "el": "Greek", "gn": "Guarani",
    "gu": "Gujarati", "ht": "Haitian Creole", "ha": "Hausa", "haw": "Hawaiian", "iw": "Hebrew", "hi": "Hindi", "hmn": "Hmong", "hu": "Hungarian",
    "is": "Icelandic", "ig": "Igbo", "id": "Indonesian", "iu": "Inuktitut", "ga": "Irish", "it": "Italian", "ja": "Japanese", "jv": "Javanese",
    "kl": "Kalaallisut", "kn": "Kannada", "kk": "Kazakh", "kha": "Khasi", "km": "Khmer", "rw": "Kinyarwanda", "ko": "Korean", "kri": "Krio",
    "ku": "Kurdish (Kurmanji)", "ckb": "Kurdish (Sorani)", "ky": "Kyrgyz", "lo": "Lao", "la": "Latin", "lv": "Latvian", "ln": "Lingala", "lt": "Lithuanian", "lua": "Luba-Lulua",
    "luo": "Luo", "lb": "Luxembourgish", "mk": "Macedonian", "mg": "Malagasy", "ms": "Malay", "ml": "Malayalam", "mt": "Maltese", "gv": "Manx",
    "mr": "Marathi", "mn": "Mongolian", "mfe": "Morisyen", "mi": "Māori", "ne": "Nepali", "new": "Newari", "nso": "Northern Sotho", "no": "Norwegian",
    "ny": "Nyanja", "oc": "Occitan", "or": "Odia", "om": "Oromo", "os": "Ossetic", "pam": "Pampanga", "ps": "Pashto", "fa": "Persian", "pl": "Polish",
    "pt": "Portuguese", "pt-PT": "Portuguese (Portugal)", "pa": "Punjabi", "qu": "Quechua", "ro": "Romanian", "rn": "Rundi", "ru": "Russian",
    "sm": "Samoan", "sg": "Sango", "sa": "Sanskrit", "gd": "Scottish Gaelic", "sr": "Serbian", "crs": "Seselwa Creole French", "sn": "Shona",
    "sd": "Sindhi", "si": "Sinhala", "sk": "Slovak", "sl": "Slovenian", "so": "Somali", "st": "Southern Sotho", "es": "Spanish", "su": "Sundanese",
    "sw": "Swahili", "ss": "Swati", "sv": "Swedish", "tg": "Tajik", "ta": "Tamil", "tt": "Tatar", "te": "Telugu", "th": "Thai", "bo": "Tibetan",
    "ti": "Tigrinya", "to": "Tongan", "ts": "Tsonga", "tn": "Tswana", "tum": "Tumbuka", "tr": "Turkish", "tk": "Turkmen", "uk": "Ukrainian",
    "ur": "Urdu", "ug": "Uyghur", "uz": "Uzbek", "ve": "Venda", "vi": "Vietnamese", "war": "Waray", "cy": "Welsh", "fy": "Western Frisian",
    "wo": "Wolof", "xh": "Xhosa", "yi": "Yiddish", "yo": "Yoruba", "zu": "Zulu"}
RIGHT = {"ar", "ckb", "fa", "ur", "iw", "he", "ps", "sd", "ug", "yi", "dv", "ks", "nqo", "prs"}       # written from right to left
WORDS = os.path.expanduser("~/.cache/switch-tube/captions/")
tracks = {}


def captions(id, d):
    """Every subtitle a video can have: made by people, by YouTube's ear, and YouTube's translations of one of those into any language."""
    url = lambda t: next((re.sub(r"&fmt=\w+", "", x["url"]) for x in t if "/api/timedtext" in x.get("url", "")), "")
    name = lambda k, t: LANGS.get(k) or next((x["name"] for x in t if x.get("name")), "") or (f"{LANGS[k.split('-')[0]]} ({k.split('-', 1)[1]})" if k.split("-")[0] in LANGS else k)
    found = {}
    for k, t in (d.get("subtitles") or {}).items():
        u = url(t)
        if u and k != "live_chat":
            found["own:" + k] = (u, name(k, t))
    for k, t in (d.get("automatic_captions") or {}).items():
        u, k = url(t), k.replace("-orig", "")
        if u and "&tlang=" not in u and "kind=asr" in u:
            found["auto:" + k] = (u, name(k, t))
    source = next((v[0] for k, v in found.items() if k.startswith("own:en")), "") or next((v[0] for k, v in found.items() if k.startswith("auto:")), "") or next((v[0] for v in found.values()), "")
    have = {k.split(":")[1] for k in found if k.startswith("own:")} | {k.split(":")[1] for k in found if k.startswith("auto:")}
    if source:
        found.update({"to:" + k: (source + "&tlang=" + k, n) for k, n in LANGS.items() if k not in have})
    while len(tracks) > 7:
        tracks.pop(next(iter(tracks)))
    tracks[id] = {k: v[0] for k, v in found.items()}
    return [{"kind": k.split(":")[0], "code": k.split(":")[1], "name": v[1]} for k, v in found.items()]


def caption(id, kind, code):
    """One subtitle as a file for the player. YouTube allows only few translations in a short time, so they are kept. The app asks again later, with longer and longer pauses."""
    path = f"{WORDS}{id}.{kind}.{code}.srt"
    if os.path.exists(path):
        os.utime(path)
        return {"path": path}
    url = tracks[id][f"{kind}:{code}"] + "&fmt=json3"
    try:
        who = me.headers() if kind == "to" else {}
    except Exception:
        who = {}
    try:
        d = get(url, extra=who)
    except urllib.error.HTTPError as e:
        raise RuntimeError("busy" if e.code == 429 else f"YouTube answered {e.code}")
    lines = []
    for e in d.get("events", ()):
        words = "".join(x.get("utf8", "") for x in e.get("segs") or ()).strip()
        if words and not e.get("aAppend"):
            lines.append([e.get("tStartMs", 0), e.get("tStartMs", 0) + e.get("dDurationMs", 4000), words])
    if not lines:
        raise RuntimeError("empty")
    if "kind=asr" in url:                       # spoken lines overlap: each one ends where the next begins
        for x, y in zip(lines, lines[1:]):
            x[1] = min(x[1], max(y[0], x[0] + 200))
    clock = lambda t: f"{t // 3600000:02}:{t // 60000 % 60:02}:{t // 1000 % 60:02},{t % 1000:03}"
    side = (lambda w: "\n".join("\u202b" + l + "\u202c" for l in w.split("\n"))) if code.split("-")[0] in RIGHT else (lambda w: w)
    os.makedirs(WORDS, exist_ok=True)
    with open(path + ".new", "w") as f:
        f.write("".join(f"{i}\n{clock(a)} --> {clock(b)}\n{side(re.sub(chr(10) + '{2,}', chr(10), w))}\n\n" for i, (a, b, w) in enumerate(lines, 1)))
    os.replace(path + ".new", path)
    old = sorted((os.path.join(WORDS, n) for n in os.listdir(WORDS)), key=os.path.getmtime)
    for n in old[:-200]:
        os.remove(n)
    return {"path": path}


class Pieces(http.server.BaseHTTPRequestHandler):
    """YouTube sends a whole file slower than it plays, but pieces of it at full speed. The player asks here, and this asks YouTube for pieces.
    Only this Switch can reach it, and only for the videos opened by the app."""
    protocol_version, files, port = "HTTP/1.1", {}, 0

    def log_message(self, *a):
        pass

    def do_GET(self):
        url = self.files.get(self.path)
        if not url:
            return self.send_error(404)
        m = re.match(r"bytes=(\d+)-(\d*)", self.headers.get("Range") or "")
        at, last, size, step = int(m[1]) if m else 0, int(m[2]) if m and m[2] else None, None, 1 << 19
        try:
            while size is None or at <= last:
                end = at + step - 1 if last is None else min(at + step - 1, last)
                for again in range(3):
                    try:
                        with urllib.request.urlopen(urllib.request.Request(url, headers={"User-Agent": AGENT, "Range": f"bytes={at}-{end}"}), timeout=12) as r:
                            data, whole = r.read(), int(r.headers["Content-Range"].rsplit("/", 1)[1])
                        break
                    except urllib.error.HTTPError as e:
                        if size is None:
                            return self.send_error(e.code)
                        raise
                    except OSError:
                        if again == 2:
                            raise
                if size is None:
                    size, last = whole, whole - 1 if last is None else min(last, whole - 1)
                    self.send_response(206 if m else 200)
                    self.send_header("Content-Type", "application/octet-stream")
                    self.send_header("Accept-Ranges", "bytes")
                    self.send_header("Content-Length", str(last - at + 1))
                    if m:
                        self.send_header("Content-Range", f"bytes {at}-{last}/{size}")
                    self.end_headers()
                if not data:
                    break
                self.wfile.write(data)
                at, step = at + len(data), 1 << 21
        except (OSError, KeyError, ValueError):
            self.close_connection = True            # the player moved on, or the network went: it asks again by itself
            if size is None:
                self.send_error(502)

    @classmethod
    def way(cls, url):
        if "googlevideo.com/videoplayback" not in url:
            return url                              # live broadcasts come in pieces already
        if not cls.port:
            s = http.server.ThreadingHTTPServer(("127.0.0.1", 0), cls)
            s.daemon_threads, cls.port = True, s.server_port
            threading.Thread(target=s.serve_forever, daemon=True).start()
        while len(cls.files) > 7:
            cls.files.pop(next(iter(cls.files)))
        path = "/" + secrets.token_urlsafe(16)
        cls.files[path] = url
        return f"http://127.0.0.1:{cls.port}{path}"


PAGES = {"home": "FEwhat_to_watch", "subs": "FEsubscriptions"}


def account():
    """Who is signed in. Signed out is an answer, not an error; no network is an error."""
    try:
        me.headers()
    except RuntimeError:
        return {"in": False}
    a = first(mine("account/account_menu"), "activeAccountHeaderRenderer")
    return {"in": bool(a), "name": text((a or {}).get("accountName")), "avatar": picture((a or {}).get("accountPhoto"))}


def own(page="home", token=""):
    d = mine("browse", **({"continuation": token} if token else {"browseId": PAGES[page]}))
    return {"items": videos(d), "token": more(d)}


def leave():
    """Signs out on the Switch: the small browser with the sign-in is thrown away."""
    shutil.rmtree(LOGIN, ignore_errors=True)
    me.stamp, me.jar = None, {}
    return {}


OPS = {"account": account, "own": own, "leave": leave, "search": search, "channel": channel, "watch": watch, "home": home, "latest": latest, "suggest": suggest, "open": open_, "caption": caption}


def answer(line):
    q = {}
    try:
        q = json.loads(line)
        a = {"ok": True, **OPS[q["op"]](**q.get("args", {}))}
    except Exception as e:
        a = {"ok": False, "error": re.sub(r"\x1b\[[\d;]*m|^ERROR: ", "", str(e))[:200] or type(e).__name__}
    with out:
        print(json.dumps({"n": q.get("n", 0), "a": a}), flush=True)


if __name__ == "__main__":
    pool = ThreadPoolExecutor(6)
    pool.submit(load)
    for line in sys.stdin:
        pool.submit(answer, line)
    os._exit(0)
