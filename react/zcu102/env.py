"""Wikipedia environment for ReAct on ZCU102.

Line-by-line port of ``react/data/official-repo/react_wikienv.py`` from
ysymyth/ReAct.  Every observation string is produced by the same expressions
as the official implementation; line references below point at the official
file.  On top of the port a transparent cache layer (modes ``live`` /
``replay`` / ``auto``) is added so runs can be recorded on the host and
replayed byte-identically on the board without network access.

Dependencies: Python standard library only (>= 3.9).  The board's PetaLinux
Python has no gym / requests / bs4, therefore:

Port deviations (behaviour is unchanged wherever the original did not crash):

* ``gym.Env`` / ``textSpace`` dropped -- plain class (react_wikienv.py:4,14-17,20).
  ``reset(seed=None, return_info=False, options=None)`` keeps the official
  signature; ``seed``/``options`` are ignored exactly like the original
  (the ``super().reset(seed=seed)`` call was already commented out upstream).
* ``requests.get`` -> ``urllib.request``:
  - URL bytes match what requests sent: same requote safe set
    ``"!#$%&'()*+,/:;=?@[]~"`` (requests/utils.py ``requote_uri``), so spaces
    become ``+``, ``[``/``]`` stay raw and non-ASCII is UTF-8 percent-encoded.
  - A descriptive User-Agent is sent (Wikipedia throttles generic
    ``Python-urllib`` agents); requests sent ``python-requests/x.y``.
  - ``proxy=None`` means a *direct* connection (explicitly ignores
    HTTP(S)_PROXY env vars); pass the proxy URL to use one.  Needed for
    deterministic board behaviour and offline localhost tests.
  - 30 s timeout and 3 bounded retries on transport errors (the original had
    no timeout/retry and crashed); non-2xx bodies are returned like requests'
    ``.text`` without ``raise_for_status()`` (react_wikienv.py:102).
* ``BeautifulSoup(response_text, "html.parser")`` -> a minimal tree built on
  ``html.parser.HTMLParser`` reproducing exactly the three bs4 calls used
  upstream: ``find_all("div", {"class": "mw-search-result-heading"})``
  (class-token membership), ``find_all("p") + find_all("ul")`` (document
  order within each tag list, then concatenated) and ``get_text()``
  (concatenation of all descendant text with no separator, character
  references decoded; three bs4 string semantics are reproduced exactly:
  (a) per bs4 >= 4.9 defaults the contents of ``style`` / ``script`` /
  ``template`` / ``rt`` / ``rp`` subtrees are NOT visible text and are
  excluded -- Wikipedia inlines IPA-template <style> blocks inside the
  first <p> of pages like Édith Cresson; (b) bs4's endData() collapses
  every run consisting solely of ASCII spaces (``\\x20\\x0a\\x09\\x0c\\x0d``)
  to a single "\\n" (if it contains a newline) or a single " ", except
  inside <pre>/<textarea> -- non-breaking/hair spaces are NOT collapsed;
  (c) both verified against bs4 4.15.0 + html.parser.  Regression tests in
  tests/test_env.py TestHtmlParser and TestBs4Differential.  No full HTML5
  error recovery: unclosed tags are
  closed by the nearest matching end tag, stray end tags are ignored --
  text order is preserved, which is all the environment observes.
* ``self.result_titles`` initialised to ``None`` (upstream leaves the
  attribute unset until the first mismatched search).

Cache layer (new, no upstream equivalent):

* ``mode="live"``  -- network only; cache never read or written.
  ``mode="replay"`` -- cache only; a missing key raises ``WikiCacheMissError``.
  ``mode="auto"``  -- cache first, else fetch + record; replaying an "auto"
  session reproduces its observations byte for byte.
* Key: the literal search entity string, including the ``"[entity]"``
  variants produced by the "may refer to:" recursion (react_wikienv.py:113).
* Value: the *parsed* result, so replay needs no HTML parsing:
  ``{"key": E, "kind": "page", "text": <parsed page>}``
  ``{"key": E, "kind": "similar", "titles": [<all result titles>]}``
  ``{"key": E, "kind": "may_refer_to"}``
* Storage: one UTF-8 JSON file per key at
  ``<cache_dir>/<sha256(entity utf-8).hexdigest()>.json`` (atomic replace).
* ``num_searches`` counts a search in every mode (it counts searches, not
  sockets); ``search_time`` only accumulates real HTTP wall time.

Offline testing: ``base_url`` (default the official
``https://en.wikipedia.org``) can be pointed at a local stub server; the
cache key does not include it.  ``prepare_data.py`` pre-records the board
cache like::

    e = WikiEnv(cache_dir="react/data/wiki_cache", mode="auto",
                proxy="http://127.0.0.1:7897")
    ... drive searches ...
"""

from __future__ import annotations

import hashlib
import http.client
import json
import os
import time
import urllib.error
import urllib.parse
import urllib.request
from html.parser import HTMLParser

__all__ = [
    "WIKI_BASE_URL",
    "DEFAULT_CACHE_DIR",
    "WikiEnv",
    "WikiEnvError",
    "WikiCacheError",
    "WikiCacheMissError",
    "WikiNetworkError",
    "clean_str",
    "build_search_url",
    "parse_search_response",
]

WIKI_BASE_URL = "https://en.wikipedia.org"  # react_wikienv.py:100

# react/zcu102/env.py -> react/data/wiki_cache/
DEFAULT_CACHE_DIR = os.path.join(
    os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "data", "wiki_cache"
)

_USER_AGENT = (
    "react-zcu102/1.0 (Wikipedia environment port of "
    "github.com/ysymyth/ReAct; local research experiment)"
)

# requests/utils.py requote_uri() safe set; keeping the URL bytes identical.
_REQUESTS_URI_SAFE = "!#$%&'()*+,/:;=?@[]~"


def clean_str(p):  # react_wikienv.py:10-11, verbatim
    return p.encode().decode("unicode-escape").encode("latin1").decode("utf-8")


def build_search_url(entity, base_url=WIKI_BASE_URL):
    """react_wikienv.py:99-100, with requests' percent-encoding semantics."""
    entity_ = entity.replace(" ", "+")
    quoted = urllib.parse.quote(entity_, safe=_REQUESTS_URI_SAFE)
    return f"{base_url}/w/index.php?search={quoted}"


# --------------------------------------------------------------------------
# Minimal HTML tree on html.parser (replaces BeautifulSoup for the three
# calls the official environment makes).
# --------------------------------------------------------------------------

_VOID_ELEMENTS = frozenset({
    "area", "base", "br", "col", "embed", "hr", "img", "input",
    "link", "meta", "param", "source", "track", "wbr",
})

# Subtrees whose text is NOT visible to bs4's get_text() by default: their
# strings become specialised classes (bs4 builder/__init__.py
# DEFAULT_STRING_CONTAINERS: rt/rp -> Ruby*, style -> Stylesheet,
# script -> Script, template -> TemplateString) which get_text() excludes
# because it only yields exact NavigableString/CData types
# (bs4 element.py MAIN_CONTENT_STRING_TYPES).
_TEXT_EXCLUDED_TAGS = frozenset({"style", "script", "template", "rt", "rp"})

# bs4 HTML tree builders keep whitespace verbatim inside these tags only
# (TreeBuilder.preserve_whitespace_tags; everything else gets the
# whitespace-only-run normalisation below).
_PRESERVE_WHITESPACE_TAGS = frozenset({"pre", "textarea"})

# bs4 endData() collapses a data run to a single "\n"/" " only when EVERY
# character is one of these (bs4 __init__.py ASCII_SPACES).  Note \xa0
# (nbsp), \u2009/\u200a (thin/hair space) and \x0b (vtab) are NOT in the
# set: such runs are kept verbatim by bs4 (verified against 4.15.0).
_ASCII_SPACES = "\x20\x0a\x09\x0c\x0d"


class _Element:
    __slots__ = ("tag", "classes", "children")

    def __init__(self, tag, classes):
        self.tag = tag
        self.classes = classes  # frozenset of class tokens, or None w/o class attr
        self.children = []  # _Element and str interleaved in document order


class _TreeBuilder(HTMLParser):
    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.root = _Element("[document]", frozenset())
        self._stack = [self.root]
        self._pending = []  # consecutive data runs, joined before appending

    def _flush_data(self):
        """Append the joined data run, applying bs4's endData() rules.

        bs4 (bs4/__init__.py endData) collapses a run to a single '\\n' (if it
        contains a newline) or a single ' ' only when every character is one
        of ASCII_SPACES, and only outside preserve-whitespace tags
        (<pre>/<textarea>); every other run is kept verbatim.  A run is the
        data between two tag events, so 'a<b>x</b>\\n\\t\\t\\tb' delivers the
        MIXED run '\\n\\t\\t\\tb' (kept verbatim) while
        '<b>x</b>\\n\\t\\t\\t<b>y</b>' delivers the pure run '\\n\\t\\t\\t'
        (collapsed to '\\n').  Verified against bs4 4.15.0 + html.parser:
        nbsp/thin/hair-space runs and <pre> content are kept verbatim too.
        Without this, tab/newline indentation in Wikipedia HTML (sidebar/
        navbox markup) leaks verbatim into get_text(); with str.strip()
        instead of the ASCII_SPACES membership test, non-breaking/hair
        spaces would be wrongly collapsed.
        """
        if not self._pending:
            return
        text = "".join(self._pending)
        self._pending = []
        if not any(el.tag in _PRESERVE_WHITESPACE_TAGS for el in self._stack):
            if all(ch in _ASCII_SPACES for ch in text):
                text = "\n" if "\n" in text else " "
        if text:
            self._stack[-1].children.append(text)

    def handle_starttag(self, tag, attrs):
        self._flush_data()
        classes = None
        for name, value in attrs:
            if name == "class":
                classes = frozenset((value or "").split())
                break
        element = _Element(tag, classes)
        self._stack[-1].children.append(element)
        if tag not in _VOID_ELEMENTS:
            self._stack.append(element)

    def handle_endtag(self, tag):
        self._flush_data()
        if tag in _VOID_ELEMENTS:
            return
        stack = self._stack
        for i in range(len(stack) - 1, 0, -1):  # never pop the document root
            if stack[i].tag == tag:
                del stack[i:]  # implicitly closes unclosed descendants
                return
        # stray end tag: ignore

    def handle_data(self, data):
        if data:
            self._pending.append(data)


def parse_html(html_text):
    builder = _TreeBuilder()
    builder.feed(html_text)
    builder.close()
    builder._flush_data()  # trailing data run before EOF
    return builder.root


def _iter_elements(element):
    for child in element.children:
        if isinstance(child, _Element):
            yield child
            yield from _iter_elements(child)


def _find_all(root, tag, class_name=None):
    """bs4 find_all(tag) / find_all(tag, {"class": name}) subset, doc order."""
    found = []
    for element in _iter_elements(root):
        if element.tag != tag:
            continue
        if class_name is not None and (
            element.classes is None or class_name not in element.classes
        ):
            continue
        found.append(element)
    return found


def _get_text(element):
    """bs4 get_text(): all descendant text concatenated, no separator.

    bs4 >= 4.9 classifies the strings inside style/script/template elements
    as Stylesheet/Script/TemplateString, which get_text() excludes by
    default (only "visible" NavigableStrings are returned).  Verified
    against bs4 4.15.0 + html.parser: get_text() of
    ``<p>before<style>.foo{color:red}</style>after words here</p>`` is
    ``'beforeafter words here'`` -- without the exclusion, Wikipedia pages
    that inline IPA-template <style> blocks inside the first <p> leak CSS
    into the very first search observation (e.g. the Édith Cresson page).
    """
    parts = []

    def walk(node):
        for child in node.children:
            if isinstance(child, _Element):
                if child.tag not in _TEXT_EXCLUDED_TAGS:
                    walk(child)
            else:
                parts.append(child)

    walk(element)
    return "".join(parts)


def parse_search_response(response_text):
    """Pure translation of the parsing half of react_wikienv.py:105-122.

    Returns the cache entry dict ({"kind": ...}); see module docstring.
    """
    root = parse_html(response_text)
    result_divs = _find_all(root, "div", class_name="mw-search-result-heading")
    if result_divs:  # mismatch
        titles = [clean_str(_get_text(div).strip()) for div in result_divs]
        return {"kind": "similar", "titles": titles}
    page_texts = [
        _get_text(el).strip() for el in _find_all(root, "p") + _find_all(root, "ul")
    ]
    if any("may refer to:" in p for p in page_texts):
        return {"kind": "may_refer_to"}
    page = ""
    for p in page_texts:
        if len(p.split(" ")) > 2:
            page += clean_str(p)
            if not p.endswith("\n"):
                page += "\n"
    return {"kind": "page", "text": page}


# --------------------------------------------------------------------------
# Environment
# --------------------------------------------------------------------------

class WikiEnvError(Exception):
    pass


class WikiCacheError(WikiEnvError):
    pass


class WikiCacheMissError(WikiCacheError):
    pass


class WikiNetworkError(WikiEnvError):
    pass


class WikiEnv:
    """Wikipedia environment (react_wikienv.py:20-168, gym removed).

    Args:
        cache_dir: cache location; ``None`` -> ``DEFAULT_CACHE_DIR``
            (``react/data/wiki_cache``).  Ignored in ``live`` mode.
        mode: "live" (network only) | "replay" (cache only, missing key
            raises) | "auto" (cache first, else fetch and record).
        proxy: HTTP(S) proxy URL, or ``None`` for a direct connection
            (environment proxy variables are deliberately not consulted).
        timeout_s / max_retries: transport timeout and bounded retries.
        base_url: defaults to the official ``https://en.wikipedia.org``;
            overridable for offline stub-server testing only.
    """

    def __init__(self, cache_dir=None, mode="auto", proxy=None,
                 timeout_s=30.0, max_retries=3, base_url=WIKI_BASE_URL):
        if mode not in ("live", "replay", "auto"):
            raise ValueError(f"mode must be live/replay/auto, got {mode!r}")
        if max_retries < 1:
            raise ValueError("max_retries must be >= 1")
        self.mode = mode
        self.cache_dir = cache_dir if cache_dir is not None else DEFAULT_CACHE_DIR
        self.proxy = proxy
        self.timeout_s = timeout_s
        self.max_retries = max_retries
        self.base_url = base_url
        if proxy:
            self._opener = urllib.request.build_opener(
                urllib.request.ProxyHandler({"http": proxy, "https": proxy})
            )
        else:
            # Explicit no-proxy opener: ignore HTTP(S)_PROXY / registry proxies.
            self._opener = urllib.request.build_opener(
                urllib.request.ProxyHandler({})
            )

        # Official state (react_wikienv.py:27-36).
        self.page = None  # current Wikipedia page
        self.obs = None  # current observation
        self.lookup_keyword = None  # current lookup keyword
        self.lookup_list = None  # list of paragraphs containing current lookup keyword
        self.lookup_cnt = None  # current lookup index
        self.steps = 0  # current number of steps
        self.answer = None  # current answer from the agent
        self.result_titles = None  # set on the first mismatched search (:108)
        self.search_time = 0
        self.num_searches = 0

    # -- cache layer ------------------------------------------------------

    def _entry_path(self, entity):
        digest = hashlib.sha256(entity.encode("utf-8")).hexdigest()
        return os.path.join(self.cache_dir, digest + ".json")

    def _cache_read(self, entity):
        path = self._entry_path(entity)
        if not os.path.exists(path):
            return None
        with open(path, "r", encoding="utf-8") as handle:
            entry = json.load(handle)
        if entry.get("key") != entity:
            raise WikiCacheError(
                f"cache entry {path} holds key {entry.get('key')!r}, "
                f"expected {entity!r}"
            )
        if entry.get("kind") not in ("page", "similar", "may_refer_to"):
            raise WikiCacheError(f"cache entry {path} has bad kind {entry.get('kind')!r}")
        return entry

    def _cache_write(self, entity, entry):
        os.makedirs(self.cache_dir, exist_ok=True)
        path = self._entry_path(entity)
        payload = {"key": entity}
        payload.update(entry)
        tmp_path = path + ".tmp"
        with open(tmp_path, "w", encoding="utf-8") as handle:
            json.dump(payload, handle, ensure_ascii=False, indent=2)
            handle.write("\n")
        os.replace(tmp_path, path)

    # -- network ----------------------------------------------------------

    def _http_get(self, url):
        """GET url -> (body_text, wall_seconds). Bounded retries."""
        last_error = None
        for attempt in range(1, self.max_retries + 1):
            start = time.time()
            try:
                request = urllib.request.Request(url, headers={"User-Agent": _USER_AGENT})
                with self._opener.open(request, timeout=self.timeout_s) as response:
                    body = response.read().decode("utf-8", errors="replace")
                return body, time.time() - start
            except urllib.error.HTTPError as error:
                # requests without raise_for_status() returns the error body.
                try:
                    body = error.read().decode("utf-8", errors="replace")
                    return body, time.time() - start
                except (OSError, http.client.HTTPException):
                    last_error = error
            except (urllib.error.URLError, OSError, http.client.HTTPException) as error:
                last_error = error
            if attempt < self.max_retries:
                time.sleep(min(2.0, 0.5 * attempt))
        raise WikiNetworkError(
            f"Wikipedia search failed after {self.max_retries} attempts: {url}"
        ) from last_error

    # -- search (react_wikienv.py:98-122) ---------------------------------

    def _resolve_entry(self, entity):
        """(entry, fetch_seconds); fetch_seconds counts real HTTP only."""
        if self.mode in ("auto", "replay"):
            entry = self._cache_read(entity)
            if entry is not None:
                return entry, 0.0
            if self.mode == "replay":
                raise WikiCacheMissError(
                    f"replay cache miss for entity {entity!r}: "
                    f"no entry at {self._entry_path(entity)} "
                    f'(re-record with mode "auto")'
                )
        response_text, fetch_seconds = self._http_get(
            build_search_url(entity, self.base_url)
        )
        entry = parse_search_response(response_text)
        if self.mode == "auto":
            self._cache_write(entity, entry)
        return entry, fetch_seconds

    def search_step(self, entity):
        entry, fetch_seconds = self._resolve_entry(entity)
        self.search_time += fetch_seconds
        self.num_searches += 1
        if entry["kind"] == "similar":
            self.result_titles = list(entry["titles"])
            self.obs = f"Could not find {entity}. Similar: {self.result_titles[:5]}."
        elif entry["kind"] == "may_refer_to":
            self.search_step("[" + entity + "]")
        else:  # "page"
            self.page = entry["text"]
            self.obs = self.get_page_obs(self.page)
            self.lookup_keyword = self.lookup_list = self.lookup_cnt = None

    # -- gym.Env API (react_wikienv.py:38-57) ------------------------------

    def _get_obs(self):
        return self.obs

    def _get_info(self):
        return {"steps": self.steps, "answer": self.answer}

    def reset(self, seed=None, return_info=False, options=None):
        # super().reset(seed=seed) was already commented out upstream; the
        # gym base class call is dropped together with gym itself.
        self.obs = ("Interact with Wikipedia using search[], lookup[], and "
                    "finish[].\n")
        self.page = None
        self.lookup_keyword = None
        self.lookup_list = None
        self.lookup_cnt = None
        self.steps = 0
        self.answer = None
        observation = self._get_obs()
        info = self._get_info()
        return (observation, info) if return_info else observation

    # -- lookup helpers (react_wikienv.py:59-96) ---------------------------

    def construct_lookup_list(self, keyword):
        # find all paragraphs
        if self.page is None:
            return []
        paragraphs = self.page.split("\n")
        paragraphs = [p.strip() for p in paragraphs if p.strip()]

        # find all sentence
        sentences = []
        for p in paragraphs:
            sentences += p.split('. ')
        sentences = [s.strip() + '.' for s in sentences if s.strip()]

        parts = sentences
        parts = [p for p in parts if keyword.lower() in p.lower()]
        return parts

    @staticmethod
    def get_page_obs(page):
        # find all paragraphs
        paragraphs = page.split("\n")
        paragraphs = [p.strip() for p in paragraphs if p.strip()]

        # find all sentence
        sentences = []
        for p in paragraphs:
            sentences += p.split('. ')
        sentences = [s.strip() + '.' for s in sentences if s.strip()]
        return ' '.join(sentences[:5])

    # -- stepping (react_wikienv.py:124-160) -------------------------------

    def step(self, action):
        reward = 0
        done = False
        action = action.strip()
        if self.answer is not None:  # already finished
            done = True
            return self.obs, reward, done, self._get_info()

        if action.startswith("search[") and action.endswith("]"):
            entity = action[len("search["):-1]
            self.search_step(entity)
        elif action.startswith("lookup[") and action.endswith("]"):
            keyword = action[len("lookup["):-1]
            if self.lookup_keyword != keyword:  # reset lookup
                self.lookup_keyword = keyword
                self.lookup_list = self.construct_lookup_list(keyword)
                self.lookup_cnt = 0
            if self.lookup_cnt >= len(self.lookup_list):
                self.obs = "No more results.\n"
            else:
                self.obs = f"(Result {self.lookup_cnt + 1} / {len(self.lookup_list)}) " + self.lookup_list[self.lookup_cnt]
                self.lookup_cnt += 1
        elif action.startswith("finish[") and action.endswith("]"):
            answer = action[len("finish["):-1]
            self.answer = answer
            done = True
            self.obs = f"Episode finished, reward = {reward}\n"
        elif action.startswith("think[") and action.endswith("]"):
            self.obs = "Nice thought."
        else:
            self.obs = "Invalid action: {}".format(action)

        self.steps += 1

        return self.obs, reward, done, self._get_info()

    # -- stats (react_wikienv.py:162-168) ----------------------------------

    def get_time_info(self):
        speed = self.search_time / self.num_searches if self.num_searches else 0
        return {
            "call_speed": speed,
            "call_time": self.search_time,
            "num_calls": self.num_searches,
        }
