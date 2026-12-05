#!/usr/bin/env python3
"""Render the Localcove marketing share card as a deterministic PNG."""

import sys
import tempfile
from pathlib import Path

from playwright.sync_api import sync_playwright


def main() -> None:
    if len(sys.argv) != 3:
        raise SystemExit("usage: render-site-share-image.py <icon.png> <output.png>")

    icon = Path(sys.argv[1]).resolve()
    output = Path(sys.argv[2]).resolve()
    if not icon.is_file():
        raise SystemExit(f"missing icon: {icon}")
    output.parent.mkdir(parents=True, exist_ok=True)

    html = f"""<!doctype html>
<html lang="zh-Hant-TW">
<meta charset="utf-8">
<style>
  * {{ box-sizing: border-box; }}
  html, body {{ width: 1080px; height: 1350px; margin: 0; overflow: hidden; }}
  body {{
    color: #171e34;
    background:
      linear-gradient(rgba(23, 30, 52, .055) 1px, transparent 1px),
      linear-gradient(90deg, rgba(23, 30, 52, .055) 1px, transparent 1px),
      #f5f3ed;
    background-size: 30px 30px;
    font-family: Inter, -apple-system, BlinkMacSystemFont, "PingFang TC", "Noto Sans TC", sans-serif;
  }}
  .poster {{ height: 100%; display: flex; flex-direction: column; padding: 72px; }}
  .brand {{ display: flex; align-items: center; gap: 24px; }}
  .brand img {{ width: 88px; height: 88px; border: 2px solid #171e34; border-radius: 19px; box-shadow: 7px 7px 0 rgba(23, 30, 52, .13); }}
  .brand strong {{ display: block; font-size: 42px; line-height: 1; letter-spacing: -.035em; }}
  .brand span {{ display: block; margin-top: 10px; color: #687087; font: 700 18px/1.2 ui-monospace, monospace; letter-spacing: .13em; text-transform: uppercase; }}
  .availability {{ margin-left: auto; padding: 13px 18px; border: 2px solid #171e34; background: #fffef9; box-shadow: 5px 5px 0 #ed735f; font: 800 17px/1.2 ui-monospace, monospace; text-transform: uppercase; }}
  h1 {{ margin: 72px 0 18px; font-size: 92px; line-height: 1.02; letter-spacing: -.055em; }}
  h1 span {{ color: transparent; -webkit-text-stroke: 2px #171e34; text-shadow: 4px 4px 0 rgba(23, 30, 52, .13); }}
  .lead {{ max-width: 850px; margin: 0; padding-left: 24px; border-left: 7px solid #ed735f; font-size: 28px; line-height: 1.55; }}
  .scene {{ position: relative; height: 360px; margin: 48px 0 34px; }}
  .window {{ position: absolute; left: 0; top: 0; width: 760px; height: 320px; overflow: hidden; border: 2px solid #171e34; background: #fffef9; box-shadow: 12px 12px 0 rgba(23, 30, 52, .13); }}
  .bar {{ height: 52px; display: flex; align-items: center; gap: 9px; padding: 0 18px; border-bottom: 2px solid #171e34; background: #eeece4; }}
  .dot {{ width: 14px; height: 14px; border: 2px solid #171e34; border-radius: 50%; background: #ed735f; }}
  .dot:nth-child(2) {{ background: #f2c14e; }}
  .dot:nth-child(3) {{ background: #398a70; }}
  .address {{ flex: 1; margin-left: 10px; padding: 7px 13px; border: 1px solid #d5d4cd; background: #fff; color: #687087; font: 16px/1 ui-monospace, monospace; }}
  .workspace {{ display: grid; grid-template-columns: 180px 1fr; height: 268px; }}
  .side {{ padding: 22px 18px; border-right: 1px solid #d5d4cd; background: #f8f7f2; }}
  .side b {{ display: block; margin-bottom: 22px; font-size: 18px; }}
  .side i, .content i {{ display: block; height: 10px; margin: 13px 0; background: #d5d4cd; }}
  .side i:nth-child(3) {{ width: 78%; }}
  .side i:nth-child(4) {{ width: 62%; }}
  .content {{ padding: 28px 32px; }}
  .content h2 {{ margin: 0 0 18px; font-size: 25px; }}
  .content i:nth-of-type(1) {{ width: 94%; }}
  .content i:nth-of-type(2) {{ width: 78%; }}
  .content i:nth-of-type(3) {{ width: 86%; }}
  .content .result {{ margin-top: 25px; padding: 18px; border-left: 6px solid #398a70; background: #eeece4; font-size: 18px; font-weight: 700; }}
  .pip {{ position: absolute; right: 0; bottom: 0; width: 310px; height: 218px; padding: 24px; color: white; border: 2px solid #171e34; background: #171e34; box-shadow: 9px 9px 0 #ed735f; }}
  .pip strong {{ display: block; margin-bottom: 24px; font-size: 22px; }}
  .pip p {{ margin: 0 0 12px; color: #fff; font: 17px/1.4 ui-monospace, monospace; }}
  .progress {{ height: 10px; border: 1px solid #fff; }}
  .progress span {{ display: block; width: 72%; height: 100%; background: #ed735f; }}
  .features {{ display: grid; grid-template-columns: repeat(3, 1fr); gap: 14px; }}
  .feature {{ min-height: 92px; padding: 18px; border: 1px solid #171e34; background: #fffef9; box-shadow: 4px 4px 0 rgba(23, 30, 52, .1); font-size: 20px; font-weight: 800; line-height: 1.35; }}
  .feature small {{ display: block; margin-bottom: 6px; color: #a53f30; font: 800 14px/1 ui-monospace, monospace; text-transform: uppercase; letter-spacing: .1em; }}
  footer {{ display: flex; align-items: flex-end; justify-content: space-between; margin-top: auto; padding-top: 28px; border-top: 2px solid #171e34; }}
  footer strong {{ color: #2679b9; font-size: 31px; }}
  footer span {{ color: #687087; font-size: 20px; }}
</style>
<body>
  <main class="poster">
    <header class="brand">
      <img src="{icon.as_uri()}" alt="">
      <div><strong>Localcove</strong><span>Local web window · macOS</span></div>
      <div class="availability">Coming soon</div>
    </header>
    <h1>本機工具，<br><span>專屬視窗。</span></h1>
    <p class="lead">讓 localhost 工具離開分頁堆。開啟就到工具，不被日常瀏覽打斷。</p>
    <section class="scene" aria-hidden="true">
      <div class="window">
        <div class="bar"><span class="dot"></span><span class="dot"></span><span class="dot"></span><span class="address">http://localhost:3000</span></div>
        <div class="workspace"><div class="side"><b>Workbench</b><i></i><i></i><i></i></div><div class="content"><h2>Local AI dashboard</h2><i></i><i></i><i></i><div class="result">Ready on this Mac · 41 tok/s</div></div></div>
      </div>
      <div class="pip"><strong>浮動小窗</strong><p>INDEXING PROJECT</p><div class="progress"><span></span></div><p>72% · 1,844 files</p></div>
    </section>
    <section class="features">
      <div class="feature"><small>01</small>開啟就到工具</div>
      <div class="feature"><small>02</small>網址名單守住範圍</div>
      <div class="feature"><small>03</small>可互動浮動小窗</div>
    </section>
    <footer><strong>localcove.jlab-app.cloud</strong><span>macOS 13+ · Apple 晶片與 Intel</span></footer>
  </main>
</body>
</html>"""

    with tempfile.TemporaryDirectory(prefix="localcove-share-") as temporary:
        source = Path(temporary) / "share.html"
        source.write_text(html, encoding="utf-8")
        with sync_playwright() as playwright:
            browser = playwright.chromium.launch(headless=True)
            page = browser.new_page(viewport={"width": 1080, "height": 1350}, device_scale_factor=1)
            page.goto(source.as_uri(), wait_until="networkidle")
            page.screenshot(path=str(output))
            browser.close()

    print(f"rendered {output}")


if __name__ == "__main__":
    main()
