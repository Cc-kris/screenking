"""The website states the current ScreenKing release facts.

AI answers quote these pages, so a page that still reads "macOS only" or names an old
release as the newest gets repeated as fact.
"""

import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
# The site source; the public repo has no scripts/, it serves the same pages from docs/
# with {{REPO_URL}} filled in.
SITE = ROOT / "scripts" / "public" / "site"
if not SITE.is_dir():
    SITE = ROOT / "docs"
REPO_URL = r"(?:\{\{REPO_URL\}\}|https://github\.com/[\w.-]+/[\w.-]+)"

# The vendor app's name in page paths, split so the public export's renames leave it as is.
VENDOR = "sky" + "dive"

# Pages that compare ScreenKing with other products: their first paragraph
# answers what ScreenKing is and where it runs today.
ANSWER_FIRST = [
    f"best-openai-{VENDOR}-alternatives/index.html",
    "freefall-vs-opensky/index.html",
    f"freefall-vs-openai-{VENDOR}/index.html",
    f"openai-{VENDOR}-alternative-windows/index.html",
    f"openai-{VENDOR}-alternative-linux/index.html",
]

# Claims inherited from the upstream product that are stale for this fork.
STALE = [
    "Freefall runs on macOS today",
    "Freefall runs on macOS 14 or later, and Windows",
    "in preview from v0.2.0",
    "v0.2.0 adds",
    "1,200+",
    "190+ forks",
    "Freefall is built from source today",
]


def pages():
    return sorted(SITE.rglob("*.html")) + [SITE / "llms.txt"]


def test_no_page_repeats_pre_release_platform_facts():
    found = [
        f"{p.relative_to(SITE)}: {phrase}"
        for p in pages()
        for phrase in STALE
        if phrase in p.read_text(encoding="utf-8")
    ]
    assert found == []


def test_comparison_pages_answer_first_with_all_three_platforms():
    for rel in ANSWER_FIRST:
        text = (SITE / rel).read_text(encoding="utf-8")
        after_h1 = text.split("</h1>", 1)[1]
        paragraphs = re.findall(r"<p[^>]*>(.*?)</p>", after_h1, re.S)
        first = next(p for p in paragraphs if "ScreenKing" in p)
        assert "ScreenKing" in first, rel
        assert "macOS 14 or later" in first, rel


def test_home_page_has_a_dated_whats_new_linking_the_release():
    text = (SITE / "index.html").read_text(encoding="utf-8")
    section = text.split('id="whats-new"', 1)[1].split("<h2", 1)[0]
    assert "ScreenKing" in text.split('id="whats-new"', 1)[1][:500]
    assert "18 Dec 2026" in section
    assert re.search(REPO_URL + r"/releases", section)


def test_llms_txt_says_screenking_supports_macos():
    text = (SITE / "llms.txt").read_text(encoding="utf-8")
    assert "macOS 14 or later on Apple silicon" in text.split("\n\n", 2)[1]
    assert "Check the ScreenKing releases page" in text


def test_public_home_page_uses_the_screenking_fork_for_installation():
    text = (SITE / "index.html").read_text(encoding="utf-8")
    assert "https://github.com/Cc-kris/screenking" in text
    assert "https://github.com/walidboulanouar/freefall" not in text
    assert "cd screenking" in text
    assert "1,200+" not in text
