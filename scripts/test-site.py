#!/usr/bin/env python3
import os
from pathlib import Path

from playwright.sync_api import sync_playwright


BASE_URL = os.environ.get("SITE_URL", "http://127.0.0.1:4173").rstrip("/")
PAGES = ("/", "/download/", "/privacy/", "/support/")
DMG_URL = "https://github.com/lazyjerry/browser-app-public/releases/download/v1.2.0/Localcove-1.2.0.dmg"
LANGUAGES = {
    "zh": {"locale": "zh-TW", "html_lang": "zh-Hant-TW", "query": "zh-Hant"},
    "en": {"locale": "en-US", "html_lang": "en", "query": "en"},
}
VIEWPORTS = {
    "wide": {"width": 1440, "height": 900},
    "mobile": {"width": 375, "height": 667},
}
SCREENSHOT_DIR = Path("/tmp/localcove-site-screenshots")


def record_console_error(errors: list[str], message) -> None:
    if message.type != "error":
        return
    text = message.text
    blocked_cloudflare_beacon = (
        BASE_URL.startswith("https://")
        and "static.cloudflareinsights.com/beacon.min.js" in text
        and "violates the following Content Security Policy directive" in text
    )
    if not blocked_cloudflare_beacon:
        errors.append(f"console error: {text}")


def assert_language_state(page, language: str) -> None:
    expected = LANGUAGES[language]
    assert page.locator("html").get_attribute("lang") == expected["html_lang"]
    assert page.locator("html").get_attribute("data-language") == language
    assert page.locator('[data-language-tab][aria-selected="true"]').get_attribute("data-language-tab") == language
    assert page.locator('[data-language-panel]:visible').count() == 1
    assert page.locator('[data-language-panel]:visible').get_attribute("data-language-panel") == language
    assert page.locator("h1:visible").count() == 1

    wrong_language = "en" if language == "zh" else "zh"
    assert page.locator(f'[data-language-copy="{wrong_language}"]:visible').count() == 0

    root_links = page.locator('a[href^="/"]:not([data-language-static])')
    for index in range(root_links.count()):
        href = root_links.nth(index).get_attribute("href")
        assert f"lang={expected['query']}" in href, f"language missing from {href}"


def assert_language_tab_style(page) -> None:
    selected = page.locator('[data-language-tab][aria-selected="true"]')
    unselected = page.locator('[data-language-tab][aria-selected="false"]')
    selected_style = selected.evaluate(
        """node => {
          const style = getComputedStyle(node);
          return {
            backgroundColor: style.backgroundColor,
            borderRadius: style.borderRadius,
            boxShadow: style.boxShadow,
            color: style.color,
          };
        }"""
    )
    unselected_style = unselected.evaluate(
        """node => {
          const style = getComputedStyle(node);
          return {
            backgroundColor: style.backgroundColor,
            borderRadius: style.borderRadius,
            boxShadow: style.boxShadow,
          };
        }"""
    )

    assert selected_style["backgroundColor"] == "rgb(23, 30, 52)", selected_style
    assert selected_style["color"] == "rgb(255, 255, 255)", selected_style
    assert selected_style["borderRadius"] == "0px", selected_style
    assert selected_style["boxShadow"] != "none" and "inset" not in selected_style["boxShadow"], selected_style
    assert unselected_style["backgroundColor"] == "rgb(255, 254, 249)", unselected_style
    assert unselected_style["borderRadius"] == "0px", unselected_style
    assert unselected_style["boxShadow"] != "none", unselected_style


def assert_marketing_actions(page) -> None:
    download_cta = page.locator("[data-download-cta]:visible")
    assert download_cta.count() >= 1
    for index in range(download_cta.count()):
        control = download_cta.nth(index)
        assert control.evaluate("node => node.tagName") == "A"
        assert control.get_attribute("href").startswith("/download/"), control.get_attribute("href")

    share_link = page.locator("[data-share-open]:visible").last
    assert share_link.get_attribute("href") == "/assets/localcove-share.png"
    share_link.click()
    dialog = page.locator("#share-dialog")
    assert dialog.get_attribute("open") is not None
    assert dialog.locator("img").get_attribute("src") == "/assets/localcove-share.png"
    dialog.locator("[data-share-close]").click()
    assert dialog.get_attribute("open") is None


def assert_page(page, path: str, language: str, viewport_name: str) -> None:
    errors: list[str] = []
    page.on("console", lambda message: record_console_error(errors, message))
    page.on("pageerror", lambda error: errors.append(f"pageerror: {error}"))

    response = page.goto(f"{BASE_URL}{path}", wait_until="networkidle")
    assert response is not None and response.status == 200, f"{path} status={response.status if response else 'none'}"
    assert_language_state(page, language)

    title_key = "data-title-zh" if language == "zh" else "data-title-en"
    assert page.title() == page.locator("html").get_attribute(title_key), f"{path} title={page.title()!r}"
    assert page.locator('[data-language-tab]').count() == 2
    assert_language_tab_style(page)
    assert page.locator('img[src="/jerry.png"][width="1"][height="1"][alt=""][aria-hidden="true"]').count() == 1

    overflow = page.evaluate("document.documentElement.scrollWidth - document.documentElement.clientWidth")
    assert overflow <= 1, f"{path} {language} {viewport_name} horizontal overflow={overflow}px"

    duplicate_ids = page.evaluate(
        """[...document.querySelectorAll('[id]')]
        .map((node) => node.id)
        .filter((id, index, ids) => ids.indexOf(id) !== index)"""
    )
    assert not duplicate_ids, f"{path} duplicate ids={duplicate_ids}"

    if path == "/" and viewport_name == "mobile":
        hero_height = page.locator(".hero:visible").bounding_box()["height"]
        ratio = hero_height / VIEWPORTS["mobile"]["height"]
        assert ratio <= 0.34, f"mobile hero ratio={ratio:.3f}"

    if path == "/":
        assert_marketing_actions(page)

    if path == "/download/":
        dmg_link = page.locator("[data-download-dmg]:visible")
        assert dmg_link.count() == 1
        assert dmg_link.get_attribute("href") == DMG_URL

    assert not errors, f"{path} {language} {viewport_name} errors={errors}"

    slug = "home" if path == "/" else path.strip("/")
    page.screenshot(path=str(SCREENSHOT_DIR / f"{slug}-{language}-{viewport_name}.png"), full_page=True)


def assert_manual_switch(page, start_language: str, method: str = "click") -> None:
    target = "en" if start_language == "zh" else "zh"
    target_tab = page.locator(f'[data-language-tab="{target}"]')
    if method == "click":
        target_tab.click()
    else:
        page.locator(f'[data-language-tab="{start_language}"]').focus()
        page.keyboard.press("ArrowRight" if start_language == "zh" else "ArrowLeft")
    assert_language_state(page, target)
    assert f"lang={LANGUAGES[target]['query']}" in page.url


def main() -> None:
    SCREENSHOT_DIR.mkdir(parents=True, exist_ok=True)
    with sync_playwright() as playwright:
        browser = playwright.chromium.launch(headless=True)

        for viewport_name, viewport in VIEWPORTS.items():
            for language, config in LANGUAGES.items():
                context = browser.new_context(viewport=viewport, locale=config["locale"])
                for path in PAGES:
                    page = context.new_page()
                    assert_page(page, path, language, viewport_name)
                    assert_manual_switch(page, language)
                    page.close()
                context.close()

        override_context = browser.new_context(locale="en-US")
        page = override_context.new_page()
        page.goto(f"{BASE_URL}/?lang=zh-Hant", wait_until="networkidle")
        assert_language_state(page, "zh")
        assert_manual_switch(page, "zh", method="keyboard")
        override_context.close()

        override_context = browser.new_context(locale="zh-TW")
        page = override_context.new_page()
        page.goto(f"{BASE_URL}/privacy/?lang=en", wait_until="networkidle")
        assert_language_state(page, "en")
        override_context.close()

        page = browser.new_page(locale="en-US")
        response = page.goto(f"{BASE_URL}/missing-page", wait_until="networkidle")
        assert response is not None and response.status == 404, f"404 status={response.status if response else 'none'}"
        response = page.goto(f"{BASE_URL}/404.html", wait_until="networkidle")
        assert response is not None and response.status == 200, f"404 document status={response.status if response else 'none'}"
        assert_language_state(page, "en")
        assert page.title() == "Page Not Found | Localcove"

        page.goto(f"{BASE_URL}/?lang=en", wait_until="networkidle")
        internal_links = page.locator('a[href^="/"]').evaluate_all("nodes => [...new Set(nodes.map((node) => node.getAttribute('href')))]")
        for href in internal_links:
            link_response = page.context.request.get(f"{BASE_URL}{href}")
            assert link_response.status == 200, f"internal link {href} status={link_response.status}"
        browser.close()

    print(f"site language checks passed; screenshots: {SCREENSHOT_DIR}")


if __name__ == "__main__":
    main()
