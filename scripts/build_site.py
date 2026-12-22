# /// script
# requires-python = ">=3.10"
# dependencies = ["jinja2>=3.1", "markdown>=3.6"]
# ///
"""Build the static docs site into ``site/`` (or the directory given as the first argument).

Pages are Markdown files in ``docs/pages/`` with ``title:`` / ``blurb:`` front matter.
Every page is written twice: as HTML (``docs/<slug>/index.html``) and as its raw Markdown
twin (``docs/<slug>.md``), next to ``llms.txt``, so people and agents read the same text.

    uv run scripts/build_site.py            # -> site/
    make serve-site                         # build and serve on http://127.0.0.1:8090
"""

from __future__ import annotations

import re
import shutil
import sys
from dataclasses import dataclass
from pathlib import Path

import markdown
from jinja2 import Environment, FileSystemLoader, select_autoescape

REPO_ROOT = Path(__file__).resolve().parent.parent
DOCS = REPO_ROOT / "docs"
PAGES = DOCS / "pages"
THEME = DOCS / "site"
REPO_URL = "https://github.com/koaning/sketcher"
SITE_URL = "https://koaning.github.io/sketcher/"

# The nav taxonomy lives here; per-page display text lives in each .md's front matter.
SECTIONS_STRUCTURE: tuple[tuple[str, tuple[str, ...]], ...] = (
    ("Getting started", ("install",)),
    ("Using Sketcher", ("drawing", "selection", "text", "latex", "images", "charts", "canvas", "agents")),
    ("Notebooks & the web", ("python", "web")),
    ("Reference", ("shortcuts", "file-format", "development")),
)


@dataclass(frozen=True)
class Topic:
    slug: str
    title: str
    blurb: str
    body: str  # Markdown without front matter


@dataclass(frozen=True)
class Section:
    title: str
    topics: tuple[Topic, ...]


def parse_front_matter(text: str) -> tuple[dict[str, str], str]:
    if not text.startswith("---\n"):
        return {}, text
    head, _, body = text[4:].partition("\n---\n")
    meta = {}
    for line in head.splitlines():
        key, _, value = line.partition(":")
        if key.strip():
            meta[key.strip()] = value.strip()
    return meta, body.lstrip("\n")


def load_topic(slug: str) -> Topic:
    meta, body = parse_front_matter((PAGES / f"{slug}.md").read_text(encoding="utf-8"))
    for key in ("title", "blurb"):
        if key not in meta:
            raise SystemExit(f"docs/pages/{slug}.md: missing `{key}:` in front matter")
    return Topic(slug, meta["title"], meta["blurb"], body)


def picture(match: re.Match[str], root: str) -> str:
    """``x-light.png`` with an ``x-dark.png`` next to it becomes a pair that follows the site theme."""
    attrs, name = match["attrs"], match["name"]
    rest = match["rest"].rstrip(" /")

    def img(file: str, extra: str = "") -> str:
        return f'<img {attrs}src="{root}images/{file}"{rest} loading="lazy"{extra}>'

    dark = name.replace("-light.", "-dark.")
    if "-light." in name and (DOCS / "images" / dark).exists():
        return img(name, ' class="only-light"') + img(dark, ' class="only-dark"')
    return img(name)


def to_html(md_text: str, root: str) -> str:
    """Markdown -> HTML, with repo-relative links rewritten for the site layout.

    Sources link to each other as ``other.md`` and to pictures as ``../images/x.png`` so they
    also work when browsed on GitHub; on the site those become ``../other/`` and ``<root>images/x.png``.
    """
    html = markdown.markdown(
        md_text,
        extensions=["tables", "fenced_code", "toc", "attr_list", "md_in_html"],
        extension_configs={"toc": {"permalink": "#", "permalink_title": "Link to this section"}},
    )

    def link(match: re.Match[str]) -> str:
        slug, anchor = match["slug"], match["anchor"] or ""
        target = f"{root}docs/" if slug == "index" else f"{root}docs/{slug}/"
        return f'href="{target}{anchor}"'

    html = re.sub(r'href="(?P<slug>[a-z0-9-]+)\.md(?P<anchor>#[^"]*)?"', link, html)
    html = re.sub(r'<img (?P<attrs>[^>]*?)src="\.\./images/(?P<name>[^"]+)"(?P<rest>[^>]*)>', lambda m: picture(m, root), html)
    # Wide tables scroll on their own instead of stretching the page.
    html = html.replace("<table>", '<div class="table-wrap"><table>').replace("</table>", "</table></div>")
    return html


def build(out_dir: Path) -> None:
    sections = tuple(
        Section(name, tuple(load_topic(slug) for slug in slugs)) for name, slugs in SECTIONS_STRUCTURE
    )
    topics = [t for s in sections for t in s.topics]
    listed = {t.slug for t in topics} | {"index"}
    unlisted = sorted(p.stem for p in PAGES.glob("*.md") if p.stem not in listed)
    if unlisted:
        raise SystemExit(f"docs/pages has pages missing from SECTIONS_STRUCTURE: {unlisted}")

    if out_dir.exists():
        shutil.rmtree(out_dir)
    (out_dir / "docs").mkdir(parents=True)
    shutil.copytree(THEME / "static", out_dir / "static")
    shutil.copytree(DOCS / "images", out_dir / "images")
    shutil.copy2(DOCS / "llms.txt", out_dir / "llms.txt")
    (out_dir / ".nojekyll").write_text("", encoding="utf-8")

    env = Environment(loader=FileSystemLoader(THEME / "templates"), autoescape=select_autoescape(["html"]))
    common = {"sections": sections, "repo_url": REPO_URL, "site_url": SITE_URL}

    def write(rel: str, template: str, root: str, **ctx) -> None:
        html = env.get_template(template).render(root=root, **common, **ctx)
        path = out_dir / rel
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(html, encoding="utf-8")

    write("index.html", "landing.html", "./", active="home")
    write("docs/index.html", "hub.html", "../", active_slug=None, markdown_url="../docs.md")
    _, hub_md = parse_front_matter((PAGES / "index.md").read_text(encoding="utf-8"))
    # docs.md sits at the site root, one level above the pages it links to.
    (out_dir / "docs.md").write_text(re.sub(r"\]\(([a-z0-9-]+\.md)", r"](docs/\1", hub_md), encoding="utf-8")

    for i, topic in enumerate(topics):
        write(
            f"docs/{topic.slug}/index.html",
            "page.html",
            "../../",
            topic=topic,
            active_slug=topic.slug,
            body_html=to_html(topic.body, "../../"),
            markdown_url=f"../{topic.slug}.md",
            prev=topics[i - 1] if i > 0 else None,
            next=topics[i + 1] if i + 1 < len(topics) else None,
        )
        (out_dir / "docs" / f"{topic.slug}.md").write_text(f"# {topic.title}\n\n{topic.body}", encoding="utf-8")

    print(f"Built {len(topics) + 2} pages into {out_dir}")


if __name__ == "__main__":
    build(Path(sys.argv[1]).resolve() if len(sys.argv) > 1 else REPO_ROOT / "site")
