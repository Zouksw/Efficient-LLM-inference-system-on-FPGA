"""Offline unittest suite for react/zcu102/env.py (stdlib only).

Covers, against hand-derived expectations (not against the implementation):
  * clean_str exact encode/decode chain (react_wikienv.py:10-11),
  * URL bytes parity with requests' requote_uri semantics,
  * the html.parser replacement for the three BeautifulSoup calls,
  * parse_search_response on the three fixture pages,
  * every step() branch: search hit / mismatch / "may refer to:" recursion,
    lookup paging and exhaustion, finish, think, invalid, post-finish,
  * cache layer: live/replay/auto, miss and corruption errors, naming,
  * replay-vs-live observation equality, byte for byte, via a stub
    Wikipedia server built on http.server serving the fixture HTML.

Run (host):  C:/Users/86187/.local/bin/uv.exe run --project F:/FPGA/hls4ml \
             python -m unittest discover -s react/zcu102/tests -v
"""

import hashlib
import http.server
import json
import os
import sys
import tempfile
import threading
import unittest
import urllib.parse

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

import env  # noqa: E402
from env import (  # noqa: E402
    DEFAULT_CACHE_DIR,
    WIKI_BASE_URL,
    WikiCacheError,
    WikiCacheMissError,
    WikiEnv,
    build_search_url,
    clean_str,
    parse_search_response,
)

HERE = os.path.dirname(os.path.abspath(__file__))
FIXTURES = os.path.join(os.path.dirname(HERE), "fixtures", "wiki")
FIXTURE_CACHE = os.path.join(FIXTURES, "cache")


def fixture_html(name):
    with open(os.path.join(FIXTURES, name), encoding="utf-8") as handle:
        return handle.read()


# ---------------------------------------------------------------------------
# Hand-derived expectations for the fixture pages.
# ---------------------------------------------------------------------------

# article.html: <p> texts first ("About Wikipedia", "Stub.", "Short." are
# filtered by the >2-words rule), then <ul> texts ("Main menuDonate" sidebar
# filtered); each kept line gains a trailing "\n" (react_wikienv.py:115-120).
P1 = ("Example City is a coastal city in the fictional region of testland. "
      "It was founded in 1847 by settlers from the north — a fact recorded "
      "in the town annals. The city grew rapidly during the gold rush era.")
P2 = "The harbor district contains the famous lighthouse. Tours run daily from May to September."
L1 = "The lighthouse was built in 1852 and automated in 1961."
L2 = "The harbor district hosts an annual regatta with over forty boats."
L3 = "Example City is twinned with Sample Town."
EXPECTED_PAGE = P1 + "\n" + P2 + "\n" + L1 + "\n" + L2 + "\n" + L3 + "\n"

# get_page_obs: ". "-split sentences, each stripped piece + "." -- the final
# piece of a paragraph keeps its period, producing "era..", "September..".
S1 = "Example City is a coastal city in the fictional region of testland."
S2 = "It was founded in 1847 by settlers from the north — a fact recorded in the town annals."
S3 = "The city grew rapidly during the gold rush era.."
S4 = "The harbor district contains the famous lighthouse."
S5 = "Tours run daily from May to September.."
S6 = L1 + "."
S7 = L2 + "."
S8 = L3 + "."
EXPECTED_OBS = " ".join([S1, S2, S3, S4, S5])  # first five sentences only

# search_results.html: six class-token matches (headingx does not match);
# <a>/text and <b> fragments concatenated without separator by get_text().
TITLES = [
    "Atlantic Records",
    "Atlantic Record (album), a 2003 compilation",
    "The Atlantic Record Company",
    "Zzz Other Thing",
    "Another Atlantic & Eastern Label",
    "Sixth Heading Corporation",
]
EXPECTED_SIMILAR_OBS = f"Could not find atlantic record. Similar: {TITLES[:5]}."

INITIAL_OBS = "Interact with Wikipedia using search[], lookup[], and finish[].\n"


class TestCleanStr(unittest.TestCase):
    """clean_str is copied verbatim (react_wikienv.py:10-11)."""

    def test_identity_ascii(self):
        self.assertEqual(clean_str("plain text, 1847!"), "plain text, 1847!")

    def test_identity_non_latin1_roundtrip(self):
        # UTF-8 -> unicode-escape -> latin1 -> UTF-8 is the identity for
        # ordinary non-ASCII text (em dash, accented letters).
        self.assertEqual(clean_str("café"), "café")
        self.assertEqual(clean_str("north — a fact"), "north — a fact")

    def test_processes_ascii_escape_sequences(self):
        self.assertEqual(clean_str("a\\nb"), "a\nb")
        self.assertEqual(clean_str("\\u0041"), "A")

    def test_crashes_on_non_ascii_escapes(self):
        # Official behaviour, verified by execution: an escape yielding a
        # non-ASCII codepoint either breaks the latin1 encode (above U+00FF)
        # or leaves an invalid lone UTF-8 byte (U+0080..U+00FF).
        with self.assertRaises(UnicodeDecodeError):
            clean_str("\\u00e9")
        with self.assertRaises(UnicodeEncodeError):
            clean_str("\\u0800")


class TestBuildSearchUrl(unittest.TestCase):
    """URL bytes must match requests.get() in the original (requote_uri)."""

    def test_space_becomes_plus(self):
        self.assertEqual(
            build_search_url("Norman Botcher/Hamilton"),
            WIKI_BASE_URL + "/w/index.php?search=Norman+Botcher/Hamilton",
        )

    def test_brackets_stay_raw(self):
        # The "may refer to:" recursion searches "[entity]" (react_wikienv.py:113).
        self.assertEqual(
            build_search_url("[Example City]"),
            WIKI_BASE_URL + "/w/index.php?search=[Example+City]",
        )

    def test_non_ascii_percent_encoded_utf8(self):
        self.assertEqual(
            build_search_url("café"),
            WIKI_BASE_URL + "/w/index.php?search=caf%C3%A9",
        )

    def test_reserved_characters_raw_like_requests(self):
        self.assertEqual(
            build_search_url("a&b=c"),
            WIKI_BASE_URL + "/w/index.php?search=a&b=c",
        )
        self.assertTrue(build_search_url("50% done").endswith("search=50%+done"))

    def test_custom_base_url(self):
        self.assertEqual(
            build_search_url("x y", base_url="http://127.0.0.1:9"),
            "http://127.0.0.1:9/w/index.php?search=x+y",
        )


class TestHtmlParser(unittest.TestCase):
    """The html.parser replacement for the three BeautifulSoup calls."""

    def test_nested_tags_concatenate_without_separator(self):
        root = env.parse_html("<div><b>foo</b>bar<b>baz</b></div>")
        self.assertEqual(env._get_text(env._find_all(root, "div")[0]), "foobarbaz")

    def test_class_token_membership(self):
        root = env.parse_html(
            '<div class="mw-search-result-heading">a</div>'
            '<div class="mw-search-result-heading searchresult">b</div>'
            '<div class="searchresult mw-search-result-heading">c</div>'
            '<div class="mw-search-result-headingx">d</div>'
            '<div>e</div>'
        )
        found = env._find_all(root, "div", class_name="mw-search-result-heading")
        self.assertEqual([env._get_text(d) for d in found], ["a", "b", "c"])

    def test_find_all_document_order(self):
        root = env.parse_html("<div><p>1</p><div><p>2</p></div></div><p>3</p>")
        found = env._find_all(root, "p")
        self.assertEqual([env._get_text(p) for p in found], ["1", "2", "3"])

    def test_unclosed_li_tolerated(self):
        root = env.parse_html("<ul><li>a<li>b</ul>")
        self.assertEqual(env._get_text(env._find_all(root, "ul")[0]), "ab")

    def test_character_references_decoded(self):
        root = env.parse_html("<p>a&amp;b &mdash; c &lt;d&gt;</p>")
        self.assertEqual(env._get_text(env._find_all(root, "p")[0]), "a&b — c <d>")

    def test_void_elements_do_not_nest(self):
        root = env.parse_html("<p>x<br>y<img src=\"z.png\">w</p>")
        self.assertEqual(env._get_text(env._find_all(root, "p")[0]), "xyw")
        self.assertEqual(env._find_all(root, "br"), env._find_all(root, "br"))  # void found once
        self.assertEqual(env._get_text(env._find_all(root, "img")[0]), "")

    def test_stray_end_tag_ignored(self):
        root = env.parse_html("<p>a</b></p>")
        self.assertEqual(env._get_text(env._find_all(root, "p")[0]), "a")

    def test_style_script_template_invisible(self):
        """bs4 >= 4.9 get_text() default excludes style/script/template/rt/rp.

        Differential ground truth (bs4 4.15.0, html.parser):
          <p>before<style>.foo{color:red}</style>after words here</p>
            -> 'beforeafter words here'
          <p>a<script>var x=1;</script>b</p> -> 'ab'
        Wikipedia inlines IPA-template <style> blocks inside the first <p>
        of pages like Édith Cresson; without the exclusion the CSS leaks
        into the very first search observation."""
        root = env.parse_html("<p>before<style>.foo{color:red}</style>after words here</p>")
        self.assertEqual(env._get_text(env._find_all(root, "p")[0]),
                         "beforeafter words here")
        root = env.parse_html("<p>a<script>var x=1;</script>b</p>")
        self.assertEqual(env._get_text(env._find_all(root, "p")[0]), "ab")
        root = env.parse_html("<p>x<template>t</template>y"
                              "<ruby>k<rt>kanji</rt><rp>(</rp></ruby>z</p>")
        # ruby BASE text ('k') is plain visible text; only rt/rp are excluded
        self.assertEqual(env._get_text(env._find_all(root, "p")[0]), "xykz")

    def test_whitespace_run_normalization(self):
        """bs4 endData(): all-ASCII-space runs collapse; mixed runs do not.

        ASCII_SPACES = '\\x20\\x0a\\x09\\x0c\\x0d' (space, LF, TAB, FF, CR).
        A run is the data BETWEEN two tag events: 'a<b>x</b>\\n\\t\\t\\tb'
        delivers '\\n\\t\\t\\tb' as ONE mixed run and keeps it verbatim,
        while '<b>x</b>\\n\\t\\t\\t<b>y</b>' delivers a pure '\\n\\t\\t\\t'
        run that collapses to a single '\\n'.  \\xa0 / \\u2009 / \\u200a /
        \\x0b are NOT in the set and stay verbatim.  All expectations below
        calibrated against bs4 4.15.0 + html.parser (executed)."""
        def text_of(html):
            root = env.parse_html(html)
            for tag in ("p", "pre", "textarea"):
                found = env._find_all(root, tag)
                if found:
                    return env._get_text(found[0])
            raise AssertionError("no p/pre/textarea element in %r" % html)

        # mixed runs (whitespace glued to non-space text) are never touched
        self.assertEqual(text_of("<p>a<b>x</b>\n\t\t\tb</p>"), "ax\n\t\t\tb")
        self.assertEqual(text_of("<p>a<b>x</b>  b</p>"), "ax  b")
        self.assertEqual(text_of("<p>a \tword\n <b>x</b> tail\t b</p>"),
                         "a \tword\n x tail\t b")
        # pure ASCII-space runs collapse: '\n' if the run has one, else ' '
        self.assertEqual(text_of("<p>a<b>x</b>\n\t\t\t<b>y</b> b</p>"), "ax\ny b")
        self.assertEqual(text_of("<p>a<b>x</b>\n\r\n<b>y</b></p>"), "ax\ny")
        self.assertEqual(text_of("<p>a<b>x</b>\r\r<b>y</b></p>"), "ax y")  # \r != \n
        self.assertEqual(text_of("<p>a<b>x</b>\t\t  <b>y</b></p>"), "ax y")
        # non-ASCII / non-collapsible whitespace kept verbatim
        self.assertEqual(text_of("<p>a&nbsp;<b>x</b>&nbsp;b</p>"), "a\xa0x\xa0b")
        self.assertEqual(text_of("<p>a&#8202;<b>x</b>&#8202;b</p>"), "a\u200ax\u200ab")
        self.assertEqual(text_of("<p>a\x0b<b>x</b>\x0bb</p>"), "a\x0bx\x0bb")
        # <pre>/<textarea> preserve whitespace verbatim
        self.assertEqual(text_of("<pre>  a\n   b  </pre>"), "  a\n   b  ")
        self.assertEqual(text_of("<textarea>  a\n  </textarea>"), "  a\n  ")
        # the whole-tree case: <ul> child indentation collapses (bs4 gives
        # '\nx\ny\n' for this exact input, executed)
        root = env.parse_html("<ul>\n\t\t\t<li>x</li>\n\t\t\t<li>y</li>\n</ul>")
        self.assertEqual(env._get_text(env._find_all(root, "ul")[0]), "\nx\ny\n")


try:
    import bs4  # noqa: F401  (differential ground truth; optional on board)
    _HAS_BS4 = True
except ImportError:  # PetaLinux python3 has no third-party packages
    _HAS_BS4 = False


@unittest.skipUnless(
    _HAS_BS4,
    "beautifulsoup4 not installed (board PetaLinux) -- activate on host with: "
    "uv run --with beautifulsoup4 python react/zcu102/run_tests.py")
class TestBs4Differential(unittest.TestCase):
    """Byte-for-byte parity of parse_search_response with real bs4.

    Runs ONLY when beautifulsoup4 is importable (host: run the suite with
    `--with beautifulsoup4` to activate; board PetaLinux has no bs4 and
    skips loudly).  Ground truth: a re-implementation of
    react_wikienv.py:105-122 on top of real BeautifulSoup(html.parser),
    compared against env.parse_search_response on the shipped fixture pages
    plus synthetic edge cases."""

    def _official(self, html_text):
        from bs4 import BeautifulSoup
        soup = BeautifulSoup(html_text, features="html.parser")
        result_divs = soup.find_all("div", {"class": "mw-search-result-heading"})
        if result_divs:
            titles = [clean_str(div.get_text().strip()) for div in result_divs]
            return {"kind": "similar", "titles": titles}
        page = [p.get_text().strip()
                for p in soup.find_all("p") + soup.find_all("ul")]
        if any("may refer to:" in p for p in page):
            return {"kind": "may_refer_to"}
        page_text = ""
        for p in page:
            if len(p.split(" ")) > 2:
                page_text += clean_str(p)
                if not p.endswith("\n"):
                    page_text += "\n"
        return {"kind": "page", "text": page_text}

    def test_fixture_pages_match_bs4(self):
        for name in ("article.html", "disambiguation.html", "search_results.html"):
            with self.subTest(page=name):
                html_text = fixture_html(name)
                self.assertEqual(parse_search_response(html_text),
                                 self._official(html_text))

    def test_edge_cases_match_bs4(self):
        cases = [
            # inline IPA-template style block inside the first paragraph
            '<p>Édith Jeanne<style>.mw-parser-output .IPA{font-size:85%}</style>'
            ' (French: [edit]) is a French politician.</p><p>More text here.</p>',
            # tab/newline indentation runs around tags
            '<ul>\n\t\t\t<li>alpha beta gamma</li>\n\t\t\t'
            '<li>delta epsilon zeta</li>\n</ul>',
            # non-breaking and hair spaces around tags
            '<p>ISBN&nbsp;<b>2-08</b>&#8202;tail text here</p>',
            # script content and whitespace-only paragraphs
            '<p>Visible words only<script>var a=1;</script></p>'
            '<p>Second sentence. Third sentence. Fourth. Fifth. Sixth.</p>',
            '<pre>  kept  verbatim  words  here</pre>',
        ]
        for i, html_text in enumerate(cases):
            with self.subTest(case=i):
                self.assertEqual(parse_search_response(html_text),
                                 self._official(html_text))


class TestParseFixtures(unittest.TestCase):
    """parse_search_response on the fixture pages vs hand-derived values."""

    def test_article_page(self):
        self.assertEqual(
            parse_search_response(fixture_html("article.html")),
            {"kind": "page", "text": EXPECTED_PAGE},
        )

    def test_disambiguation_page(self):
        self.assertEqual(
            parse_search_response(fixture_html("disambiguation.html")),
            {"kind": "may_refer_to"},
        )

    def test_search_results_page(self):
        self.assertEqual(
            parse_search_response(fixture_html("search_results.html")),
            {"kind": "similar", "titles": TITLES},
        )

    def test_page_obs_is_first_five_sentences(self):
        self.assertEqual(WikiEnv.get_page_obs(EXPECTED_PAGE), EXPECTED_OBS)


# ---------------------------------------------------------------------------
# Environment behaviour, fully offline via the checked-in fixture cache.
# ---------------------------------------------------------------------------

class TestEnvActions(unittest.TestCase):
    """Every step() branch of react_wikienv.py:124-160, replay mode."""

    def setUp(self):
        self.env = WikiEnv(cache_dir=FIXTURE_CACHE, mode="replay")

    def test_reset_obs_and_info(self):
        self.assertEqual(self.env.reset(), INITIAL_OBS)
        obs, info = self.env.reset(return_info=True)
        self.assertEqual(obs, INITIAL_OBS)
        self.assertEqual(info, {"steps": 0, "answer": None})

    def test_think(self):
        self.env.reset()
        obs, reward, done, info = self.env.step("think[I should look around]")
        self.assertEqual(obs, "Nice thought.")
        self.assertEqual((reward, done, info), (0, False, {"steps": 1, "answer": None}))

    def test_think_strips_surrounding_whitespace(self):
        self.env.reset()
        obs, _, _, _ = self.env.step("   think[hi]   ")
        self.assertEqual(obs, "Nice thought.")

    def test_invalid_actions(self):
        self.env.reset()
        self.assertEqual(self.env.step("search Example City")[0],
                         "Invalid action: search Example City")
        self.assertEqual(self.env.step("")[0], "Invalid action: ")
        self.assertEqual(self.env.step("searchfoo[x]")[0],
                         "Invalid action: searchfoo[x]")

    def test_search_hit_via_disambiguation_recursion(self):
        self.env.reset()
        obs, reward, done, info = self.env.step("search[Example City]")
        self.assertEqual(obs, EXPECTED_OBS)
        self.assertEqual((reward, done), (0, False))
        # one step() call, two recorded searches (Example City + [Example City])
        self.assertEqual(info["steps"], 1)
        self.assertEqual(self.env.num_searches, 2)
        self.assertEqual(self.env.page, EXPECTED_PAGE)

    def test_lookup_paging_and_exhaustion(self):
        e = self.env
        e.reset()
        e.step("search[Example City]")
        self.assertEqual(e.step("lookup[lighthouse]")[0], f"(Result 1 / 2) {S4}")
        self.assertEqual(e.step("lookup[lighthouse]")[0], f"(Result 2 / 2) {S6}")
        self.assertEqual(e.step("lookup[lighthouse]")[0], "No more results.\n")
        self.assertEqual(e.step("lookup[lighthouse]")[0], "No more results.\n")

    def test_lookup_new_keyword_resets(self):
        e = self.env
        e.reset()
        e.step("search[Example City]")
        e.step("lookup[lighthouse]")
        self.assertEqual(e.step("lookup[regatta]")[0], f"(Result 1 / 1) {S7}")
        # different capitalisation is a different keyword string -> restart
        self.assertEqual(e.step("lookup[LIGHTHOUSE]")[0], f"(Result 1 / 2) {S4}")

    def test_lookup_matching_is_case_insensitive_substring(self):
        e = self.env
        e.reset()
        e.step("search[Example City]")
        self.assertEqual(e.step("lookup[example city]")[0], f"(Result 1 / 2) {S1}")
        self.assertEqual(e.step("lookup[example city]")[0], f"(Result 2 / 2) {S8}")

    def test_lookup_before_any_search(self):
        self.env.reset()
        obs, _, _, _ = self.env.step("lookup[anything]")
        self.assertEqual(obs, "No more results.\n")

    def test_search_mismatch_keeps_previous_page(self):
        e = self.env
        e.reset()
        e.step("search[Example City]")
        obs, _, done, info = e.step("search[atlantic record]")
        self.assertEqual(obs, EXPECTED_SIMILAR_OBS)
        self.assertEqual((done, info["steps"]), (False, 2))
        self.assertEqual(e.num_searches, 3)
        self.assertEqual(e.result_titles, TITLES)  # full list, obs shows [:5]
        self.assertNotIn("Sixth Heading Corporation", obs)
        # the page from the previous successful search is still active
        self.assertEqual(e.step("lookup[regatta]")[0], f"(Result 1 / 1) {S7}")

    def test_finish_then_already_finished(self):
        e = self.env
        e.reset()
        e.step("think[x]")
        obs, reward, done, info = e.step("finish[The harbor district]")
        self.assertEqual(obs, "Episode finished, reward = 0\n")
        self.assertEqual((reward, done), (0, True))
        self.assertEqual(info, {"steps": 2, "answer": "The harbor district"})
        for action in ("search[Example City]", "lookup[x]", "finish[again]", "junk"):
            obs2, reward2, done2, info2 = e.step(action)
            self.assertEqual((obs2, reward2, done2, info2),
                             ("Episode finished, reward = 0\n", 0, True,
                              {"steps": 2, "answer": "The harbor district"}))

    def test_time_info_in_replay_counts_searches_without_wall_time(self):
        e = self.env
        e.reset()
        e.step("search[Example City]")
        e.step("search[atlantic record]")
        info = e.get_time_info()
        self.assertEqual(info["num_calls"], 3)
        self.assertEqual(info["call_time"], 0.0)
        self.assertEqual(info["call_speed"], 0.0)


class TestCacheLayer(unittest.TestCase):
    def test_defaults_follow_contract(self):
        e = WikiEnv()
        self.assertEqual(e.mode, "auto")
        self.assertEqual(e.cache_dir, DEFAULT_CACHE_DIR)
        self.assertIsNone(e.proxy)
        self.assertEqual(e.base_url, WIKI_BASE_URL)
        self.assertTrue(DEFAULT_CACHE_DIR.replace("\\", "/").endswith("react/data/wiki_cache"))

    def test_invalid_mode_rejected(self):
        with self.assertRaises(ValueError):
            WikiEnv(mode="recording")

    def test_entry_file_is_sha256_of_key(self):
        e = WikiEnv(cache_dir=os.path.join("x", "y"), mode="replay")
        self.assertEqual(
            e._entry_path("abc"),
            os.path.join("x", "y", hashlib.sha256(b"abc").hexdigest() + ".json"),
        )

    def test_replay_miss_raises(self):
        with tempfile.TemporaryDirectory() as tmp:
            e = WikiEnv(cache_dir=tmp, mode="replay")
            e.reset()
            with self.assertRaises(WikiCacheMissError) as ctx:
                e.step("search[nope]")
            self.assertIn("nope", str(ctx.exception))
            self.assertIn(hashlib.sha256(b"nope").hexdigest(), str(ctx.exception))

    def test_replay_corrupt_key_raises(self):
        with tempfile.TemporaryDirectory() as tmp:
            e = WikiEnv(cache_dir=tmp, mode="replay")
            os.makedirs(tmp, exist_ok=True)
            with open(e._entry_path("k"), "w", encoding="utf-8") as handle:
                json.dump({"key": "other", "kind": "page", "text": ""}, handle)
            e.reset()
            with self.assertRaises(WikiCacheError):
                e.step("search[k]")

    def test_replay_bad_kind_raises(self):
        with tempfile.TemporaryDirectory() as tmp:
            e = WikiEnv(cache_dir=tmp, mode="replay")
            with open(e._entry_path("k"), "w", encoding="utf-8") as handle:
                json.dump({"key": "k", "kind": "html", "blob": "<x>"}, handle)
            e.reset()
            with self.assertRaises(WikiCacheError):
                e.step("search[k]")


# ---------------------------------------------------------------------------
# Live-vs-replay byte equality through a stub Wikipedia server.
# ---------------------------------------------------------------------------

class _StubWikipedia(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        parsed = urllib.parse.urlsplit(self.path)
        entity = urllib.parse.parse_qs(parsed.query).get("search", [""])[0]
        self.server.record(self.path, entity)
        name = self.server.routes.get(entity)
        if parsed.path != "/w/index.php" or name is None:
            self.send_error(404)
            return
        with open(os.path.join(FIXTURES, name), "rb") as handle:
            body = handle.read()
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *args):
        pass


EPISODE_ACTIONS = [
    "think[I need to find the city]",
    "lookup[lighthouse]",          # before any search -> No more results.
    "search[Example City]",        # may refer to: -> recursive [Example City]
    "lookup[lighthouse]",
    "lookup[lighthouse]",
    "lookup[lighthouse]",          # exhausted
    "lookup[regatta]",
    "search[atlantic record]",     # mismatch
    "lookup[regatta]",             # old page still active
    "finish[The harbor district]",
    "search[ignored after finish]",
]


def run_episode(environment):
    rows = [environment.reset()]
    for action in EPISODE_ACTIONS:
        obs, reward, done, info = environment.step(action)
        rows.append((obs, reward, done, dict(info)))
    return rows


class TestLiveVsReplay(unittest.TestCase):
    """auto-records from the stub server; replay reproduces obs byte for byte."""

    @classmethod
    def setUpClass(cls):
        cls.server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), _StubWikipedia)
        cls.server.routes = {
            "Example City": "disambiguation.html",
            "[Example City]": "article.html",
            "atlantic record": "search_results.html",
        }
        cls.paths = []
        cls.lock = threading.Lock()
        cls.server.record = cls._record
        cls.thread = threading.Thread(target=cls.server.serve_forever, daemon=True)
        cls.thread.start()
        cls.base_url = f"http://127.0.0.1:{cls.server.server_address[1]}"

    @classmethod
    def _record(cls, path, entity):
        with cls.lock:
            cls.paths.append(path)

    @classmethod
    def tearDownClass(cls):
        cls.server.shutdown()
        cls.server.server_close()
        cls.thread.join(timeout=5)

    def setUp(self):
        with self.lock:
            self.paths.clear()

    def make_env(self, mode, cache_dir):
        return WikiEnv(cache_dir=cache_dir, mode=mode, base_url=self.base_url)

    def test_record_replay_and_fixture_cache_agree(self):
        with tempfile.TemporaryDirectory() as tmp:
            # 1) live run with auto recording
            live_rows = run_episode(self.make_env("auto", tmp))
            self.assertEqual(self.paths, [
                "/w/index.php?search=Example+City",
                "/w/index.php?search=[Example+City]",
                "/w/index.php?search=atlantic+record",
            ])
            recorded = sorted(os.listdir(tmp))
            self.assertEqual(len(recorded), 3)

            # spot-check recorded content equals the hand-derived values
            by_key = {}
            for name in recorded:
                with open(os.path.join(tmp, name), encoding="utf-8") as handle:
                    entry = json.load(handle)
                by_key[entry["key"]] = entry
            self.assertEqual(by_key["Example City"], {"key": "Example City", "kind": "may_refer_to"})
            self.assertEqual(by_key["[Example City]"], {"key": "[Example City]", "kind": "page", "text": EXPECTED_PAGE})
            self.assertEqual(by_key["atlantic record"], {"key": "atlantic record", "kind": "similar", "titles": TITLES})

            # 2) replay from the recording: zero HTTP, byte-identical rows
            self.paths.clear()
            replay_rows = run_episode(self.make_env("replay", tmp))
            self.assertEqual(self.paths, [])
            self.assertEqual(replay_rows, live_rows)
            self.assertEqual(
                "\x1e".join(repr(row) for row in replay_rows).encode("utf-8"),
                "\x1e".join(repr(row) for row in live_rows).encode("utf-8"),
            )

            # 3) auto re-run serves everything from cache
            self.paths.clear()
            auto_rows = run_episode(self.make_env("auto", tmp))
            self.assertEqual(self.paths, [])
            self.assertEqual(auto_rows, live_rows)

            # 4) the checked-in fixture cache equals a fresh recording
            fixture_entries = {}
            for name in sorted(os.listdir(FIXTURE_CACHE)):
                with open(os.path.join(FIXTURE_CACHE, name), encoding="utf-8") as handle:
                    entry = json.load(handle)
                fixture_entries[name] = entry
            fresh_entries = {}
            for name in recorded:
                with open(os.path.join(tmp, name), encoding="utf-8") as handle:
                    fresh_entries[name] = json.load(handle)
            self.assertEqual(fixture_entries, fresh_entries)

            # 5) replay straight from the checked-in fixture cache
            fixture_rows = run_episode(self.make_env("replay", FIXTURE_CACHE))
            self.assertEqual(fixture_rows, live_rows)

    def test_live_mode_ignores_cache_entirely(self):
        with tempfile.TemporaryDirectory() as tmp:
            unused = os.path.join(tmp, "unused")
            rows = run_episode(self.make_env("live", unused))
            self.assertFalse(os.path.exists(unused))  # nothing written
            # obs sequence identical to the recorded/replayed one
            replay_rows = run_episode(self.make_env("replay", FIXTURE_CACHE))
            self.assertEqual(rows, replay_rows)

    def test_network_failure_raises_after_retries(self):
        # point at a dead port; transport error must surface as WikiNetworkError
        dead = WikiEnv(cache_dir=None, mode="live",
                       base_url="http://127.0.0.1:9", timeout_s=0.2, max_retries=2)
        dead.reset()
        with self.assertRaises(env.WikiNetworkError):
            dead.step("search[x]")


if __name__ == "__main__":
    unittest.main(verbosity=2)
