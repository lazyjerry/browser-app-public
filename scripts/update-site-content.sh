#!/usr/bin/env bash
# 以專案功能與 Jerry 視覺規範重建 Cloudflare Pages 靜態網站。
set -euo pipefail

cd "$(dirname "$0")/.."

mkdir -p site/assets site/privacy site/support site/download

[[ -f site/assets/icon.png ]] || { echo "缺少 site/assets/icon.png（Localcove 網站圖示）。" >&2; exit 1; }
[[ -f site/jerry.png ]] || { echo "缺少 site/jerry.png（Build Jerry Cloudflare Page 標記圖）。" >&2; exit 1; }

rm -f \
  site/assets/style.css \
  site/assets/style-20261104.css \
  site/assets/style-20261104-2.css \
  site/assets/style-20261205.css \
  site/assets/language-tabs.js \
  site/assets/language-tabs-20261104.js

cat > site/assets/style-20261205-2.css <<'CSS'
:root {
  color-scheme: light;
  --ink: #171e34;
  --muted: #687087;
  --paper: #f5f3ed;
  --card: #fffef9;
  --soft: #eeece4;
  --line: #d5d4cd;
  --coral: #ed735f;
  --coral-ink: #a53f30;
  --violet: #7652ca;
  --blue: #2679b9;
  --green: #398a70;
  --shadow: rgba(23, 30, 52, .11);
  font-family: Inter, ui-sans-serif, system-ui, -apple-system, BlinkMacSystemFont, "Segoe UI", "PingFang TC", "Noto Sans TC", sans-serif;
}

* { box-sizing: border-box; }
[hidden] { display: none !important; }
html { scroll-behavior: smooth; }
body {
  margin: 0;
  color: var(--ink);
  background:
    linear-gradient(rgba(23, 30, 52, .045) 1px, transparent 1px),
    linear-gradient(90deg, rgba(23, 30, 52, .045) 1px, transparent 1px),
    var(--paper);
  background-size: 24px 24px;
  font-size: 16px;
  line-height: 1.72;
}
a { color: var(--ink); text-underline-offset: .18em; }
a:hover { color: var(--coral-ink); }
img { max-width: 100%; }
code { padding: .1em .32em; background: var(--soft); font: .9em/1.5 ui-monospace, SFMono-Regular, Menlo, monospace; overflow-wrap: anywhere; }
.site-shell { width: min(1180px, calc(100% - 48px)); margin-inline: auto; }
.skip-link { position: fixed; z-index: 10; top: 8px; left: 8px; padding: 9px 12px; color: white; background: var(--ink); transform: translateY(-160%); }
.skip-link:focus { transform: translateY(0); }

.site-header { border-bottom: 2px solid var(--ink); background: rgba(245, 243, 237, .94); }
.nav-wrap { display: flex; min-height: 70px; align-items: center; justify-content: space-between; gap: 24px; }
.brand { display: inline-flex; align-items: center; gap: 10px; font-size: 1.12rem; font-weight: 900; letter-spacing: -.025em; text-decoration: none; }
.brand img { width: 38px; height: 38px; border: 1px solid var(--ink); border-radius: 9px; box-shadow: 3px 3px 0 var(--shadow); }
.site-nav { display: flex; flex-wrap: wrap; justify-content: flex-end; gap: 8px 22px; font: 750 .78rem/1.4 ui-monospace, SFMono-Regular, Menlo, monospace; letter-spacing: .04em; }
.site-nav a { text-decoration: none; }
.site-nav a[aria-current="page"] { color: var(--coral-ink); text-decoration: underline; text-decoration-thickness: 2px; }
.language-strip { background: var(--card); border-bottom: 1px solid var(--line); }
.language-tabs { display: flex; justify-content: flex-end; gap: 8px; padding-block: 10px 13px; }
.language-tab {
  appearance: none;
  min-width: 112px;
  min-height: 38px;
  padding: 7px 14px;
  border: 1px solid var(--ink);
  border-radius: 0;
  color: var(--ink);
  background: var(--card);
  box-shadow: 3px 3px 0 var(--shadow);
  font: 850 .76rem/1 ui-monospace, SFMono-Regular, Menlo, monospace;
  cursor: pointer;
  transition: background .12s, box-shadow .12s, color .12s, transform .12s;
}
.language-tab:hover { background: var(--soft); transform: translate(-1px, -1px); box-shadow: 4px 4px 0 var(--ink); }
.language-tab[aria-selected="true"] { position: relative; z-index: 1; color: white; background: var(--ink); box-shadow: 3px 3px 0 var(--coral); }
.language-tab[aria-selected="true"]:hover { color: white; background: var(--ink); box-shadow: 4px 4px 0 var(--coral); }
.language-tab:active { transform: translate(1px, 1px); box-shadow: 1px 1px 0 var(--coral); }
.language-tab:focus-visible { position: relative; z-index: 2; outline: 3px solid var(--coral); outline-offset: 2px; }
[role="tabpanel"]:focus { outline: none; }

.hero { display: grid; grid-template-columns: minmax(0, 1.35fr) minmax(280px, .65fr); gap: 34px; padding-block: 62px 44px; border-bottom: 2px solid var(--ink); }
.hero-copy { min-width: 0; }
.eyebrow { margin: 0 0 12px; color: var(--coral-ink); font: 800 .76rem/1.2 ui-monospace, SFMono-Regular, Menlo, monospace; letter-spacing: .2em; text-transform: uppercase; }
h1 { margin: 0; font-size: clamp(3.5rem, 7.5vw, 6.9rem); line-height: 1.02; letter-spacing: -.045em; }
h1 .outline { color: transparent; -webkit-text-stroke: 2px var(--ink); text-shadow: 3px 3px 0 rgba(23, 30, 52, .12); }
.hero-intro { align-self: end; margin: 0; padding-left: 22px; border-left: 5px solid var(--coral); font-size: 1.08rem; }
.hero-intro strong { display: block; margin-bottom: 8px; font-size: 1.18rem; }
.hero-actions { display: flex; flex-wrap: wrap; gap: 10px; margin-top: 22px; }
.button { display: inline-flex; min-height: 44px; align-items: center; justify-content: center; padding: 9px 16px; border: 1px solid var(--ink); color: white; background: var(--ink); font-weight: 850; text-decoration: none; }
.button:hover { color: var(--ink); background: var(--coral); transform: translate(-1px, -1px); box-shadow: 3px 3px 0 var(--ink); }
.button.secondary { color: var(--ink); background: var(--card); }
.store-button, .share-button {
  display: inline-flex;
  min-height: 52px;
  align-items: center;
  gap: 11px;
  padding: 8px 17px;
  border: 1px solid var(--ink);
  border-radius: 0;
  font: inherit;
  font-weight: 850;
}
.store-button { color: var(--ink); background: var(--card); box-shadow: 4px 4px 0 var(--coral); text-align: left; }
.store-button:disabled { opacity: 1; cursor: not-allowed; }
.store-button small { display: block; margin-bottom: 3px; color: var(--muted); font: 750 .68rem/1 ui-monospace, SFMono-Regular, Menlo, monospace; letter-spacing: .06em; text-transform: uppercase; }
.store-button svg, .share-button svg { width: 23px; height: 23px; flex: 0 0 auto; fill: none; stroke: currentColor; stroke-linecap: round; stroke-linejoin: round; stroke-width: 1.8; }
.share-button { color: white; background: var(--ink); text-decoration: none; }
.share-button:hover { color: var(--ink); background: var(--coral); transform: translate(-1px, -1px); box-shadow: 3px 3px 0 var(--ink); }
.store-button:focus-visible, .share-button:focus-visible { outline: 3px solid var(--coral); outline-offset: 3px; }
.status-line { margin: 17px 0 0; color: var(--muted); font: .78rem/1.6 ui-monospace, SFMono-Regular, Menlo, monospace; }

main { padding-block: 36px 58px; }
.section-heading { display: grid; grid-template-columns: auto minmax(0, 1fr); align-items: center; gap: 14px; margin: 0 0 18px; }
.section-heading .rule { height: 1px; background: var(--line); }
.section-label { margin: 0; font: 800 .78rem/1.2 ui-monospace, SFMono-Regular, Menlo, monospace; letter-spacing: .16em; text-transform: uppercase; }
.card-grid { display: grid; grid-template-columns: repeat(3, minmax(0, 1fr)); gap: 22px; }
.tool-card { --accent: var(--coral); min-width: 0; padding: 26px; background: var(--card); border: 1px solid var(--line); border-top: 7px solid var(--accent); box-shadow: 7px 7px 0 var(--shadow); }
.accent-violet { --accent: var(--violet); }
.accent-blue { --accent: var(--blue); }
.accent-green { --accent: var(--green); }
.card-heading { display: flex; gap: 15px; align-items: center; margin-bottom: 18px; }
.index { display: grid; width: 50px; height: 50px; flex: 0 0 auto; place-items: center; color: white; background: var(--accent); border-radius: 50%; font: 850 .92rem/1 ui-monospace, SFMono-Regular, Menlo, monospace; }
.tool-card:not(.accent-violet):not(.accent-blue):not(.accent-green) .index { color: var(--ink); }
h2, h3, p { margin-top: 0; }
h2 { margin-bottom: 4px; font-size: clamp(1.4rem, 2.4vw, 2rem); line-height: 1.18; letter-spacing: -.035em; }
h3 { margin: 22px 0 5px; font-size: 1.02rem; line-height: 1.45; }
.card-heading p { margin: 0; color: var(--muted); font-size: .88rem; line-height: 1.5; }
.journey { margin-bottom: 46px; }
.journey-lead { max-width: 780px; margin: 0 0 24px; font-size: 1.04rem; }
.journey-lead strong { display: block; margin-bottom: 6px; font-size: clamp(1.4rem, 2.4vw, 2rem); line-height: 1.18; letter-spacing: -.035em; }
.journey-steps { display: grid; grid-template-columns: repeat(5, minmax(0, 1fr)); gap: 16px; margin: 0; padding: 0; list-style: none; }
.journey-step { display: flex; min-width: 0; flex-direction: column; padding: 20px 18px 18px; background: var(--card); border: 1px solid var(--line); border-top: 7px solid var(--accent, var(--coral)); box-shadow: 5px 5px 0 var(--shadow); }
.journey-time { align-self: flex-start; margin-bottom: 12px; padding: 4px 8px; color: white; background: var(--accent, var(--coral)); font: 850 .74rem/1.2 ui-monospace, SFMono-Regular, Menlo, monospace; letter-spacing: .06em; }
.journey-step:not(.accent-violet):not(.accent-blue):not(.accent-green) .journey-time { color: var(--ink); }
.journey-step h3 { margin: 0 0 8px; font-size: 1.05rem; }
.journey-step p { margin: 0 0 14px; color: var(--muted); font-size: .9rem; line-height: 1.6; }
.journey-tag { align-self: flex-start; margin-top: auto; padding: 3px 8px; border: 1px solid var(--ink); font: 750 .7rem/1.4 ui-monospace, SFMono-Regular, Menlo, monospace; }
.journey-end { margin: 20px 0 0; padding-left: 16px; border-left: 5px solid var(--green); font-weight: 850; }
.tool-card > p:last-child, .tool-card > ul:last-child { margin-bottom: 0; }
.tool-card ul, .tool-card ol { margin: 8px 0 0; padding-left: 1.2em; }
.tool-card li + li { margin-top: 7px; }
.en { color: var(--muted); font-size: .91em; }

.split-band { display: grid; grid-template-columns: 1.15fr .85fr; gap: 22px; margin-top: 36px; }
.statement { padding: 28px; color: white; background: var(--ink); border: 1px solid var(--ink); box-shadow: 7px 7px 0 rgba(237, 115, 95, .42); }
.statement h2 { font-size: clamp(1.8rem, 4vw, 3.1rem); }
.statement a { color: white; }
.fact-list { display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 1px; padding: 1px; background: var(--line); }
.fact { padding: 18px; background: var(--card); }
.fact b { display: block; font: 850 .76rem/1.4 ui-monospace, SFMono-Regular, Menlo, monospace; letter-spacing: .07em; text-transform: uppercase; }
.fact span { color: var(--muted); font-size: .9rem; }
.download-closing { margin-top: 36px; padding: 34px; border: 1px solid var(--line); border-top: 7px solid var(--coral); background: var(--card); box-shadow: 7px 7px 0 var(--shadow); text-align: center; }
.download-closing img { width: 76px; height: 76px; border: 1px solid var(--ink); border-radius: 17px; box-shadow: 4px 4px 0 var(--shadow); }
.download-closing h2 { margin: 17px 0 6px; }
.download-closing > p { max-width: 620px; margin: 0 auto 20px; color: var(--muted); }
.download-actions { display: flex; flex-wrap: wrap; justify-content: center; gap: 12px; }
a.store-button { text-decoration: none; }
a.store-button:hover { color: var(--ink); transform: translate(-1px, -1px); box-shadow: 5px 5px 0 var(--coral); }
.download-panel .download-actions { justify-content: flex-start; margin-bottom: 26px; }
.checksum { display: block; overflow-wrap: anywhere; }

.page-hero { padding-block: 50px 34px; border-bottom: 2px solid var(--ink); }
.page-hero h1 { max-width: 900px; font-size: clamp(3rem, 7vw, 6.3rem); }
.page-hero .intro { max-width: 760px; margin: 20px 0 0; padding-left: 20px; border-left: 5px solid var(--coral); font-size: 1.03rem; }
.page-meta { margin: 14px 0 0; color: var(--muted); font: .78rem/1.6 ui-monospace, SFMono-Regular, Menlo, monospace; }
.language-stack { display: grid; gap: 26px; }
.language-card { padding: 30px; background: var(--card); border: 1px solid var(--line); border-top: 7px solid var(--coral); box-shadow: 7px 7px 0 var(--shadow); }
.language-card[lang="en"] { border-top-color: var(--violet); }
.language-card > h2 { display: flex; align-items: center; gap: 12px; padding-bottom: 14px; border-bottom: 1px solid var(--line); }
.language-card > h2::before { content: "ZH"; display: grid; width: 42px; height: 42px; place-items: center; color: var(--ink); background: var(--coral); border-radius: 50%; font: 850 .72rem/1 ui-monospace, SFMono-Regular, Menlo, monospace; }
.language-card[lang="en"] > h2::before { content: "EN"; color: white; background: var(--violet); }
.policy-grid, .support-grid { display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 16px 24px; }
.policy-grid section, .support-grid section { min-width: 0; padding: 0 0 16px; border-bottom: 1px solid var(--line); }
.policy-grid .wide, .support-grid .wide { grid-column: 1 / -1; }
.contact-card { margin-top: 26px; padding: 24px; background: var(--soft); border-left: 6px solid var(--green); }
.contact-card p:last-child { margin-bottom: 0; }
.faq { margin: 0; }
.faq dt { margin-top: 18px; font-weight: 850; }
.faq dd { margin: 4px 0 0; color: var(--muted); }

.share-dialog { max-width: none; max-height: none; padding: 0; border: 0; color: var(--ink); background: transparent; overflow: visible; }
.share-dialog::backdrop { background: rgba(23, 30, 52, .68); }
.share-sheet { display: flex; width: min(430px, calc(100vw - 32px)); max-height: calc(100dvh - 32px); flex-direction: column; gap: 14px; padding: 22px; border: 1px solid var(--ink); border-top: 7px solid var(--coral); background: var(--card); box-shadow: 8px 8px 0 rgba(23, 30, 52, .35); overflow-y: auto; }
.share-sheet h2 { margin: 0; }
.share-sheet img { width: min(100%, calc((100dvh - 260px) * .8)); margin-inline: auto; border: 1px solid var(--line); }
.share-hint { margin: 0; color: var(--muted); font-size: .88rem; line-height: 1.6; }
.share-hint .on-touch { display: none; }
.share-actions { display: flex; flex-wrap: wrap; gap: 9px; }
.share-actions .action { min-height: 42px; flex: 1 1 auto; padding: 8px 13px; border: 1px solid var(--ink); border-radius: 0; color: var(--ink); background: var(--card); font: inherit; font-weight: 800; text-align: center; text-decoration: none; cursor: pointer; }
.share-actions .action.primary { color: white; background: var(--ink); }
.share-actions [hidden] { display: none; }
@media (hover: none) and (pointer: coarse) {
  .share-hint .on-touch { display: inline; }
  .share-hint .on-pointer { display: none; }
}

.site-footer { padding-block: 26px 48px; border-top: 1px solid var(--line); color: var(--muted); font: .74rem/1.7 ui-monospace, SFMono-Regular, Menlo, monospace; letter-spacing: .04em; }
.footer-wrap { display: flex; justify-content: space-between; gap: 18px; }
.footer-links { display: flex; flex-wrap: wrap; gap: 8px 18px; }
.site-footer a { color: var(--muted); }

@media (max-width: 900px) {
  .site-shell { width: min(100% - 32px, 760px); }
  .hero { grid-template-columns: 1fr; }
  .hero-intro { max-width: 620px; }
  .card-grid { grid-template-columns: repeat(2, minmax(0, 1fr)); }
  .split-band { grid-template-columns: 1fr; }
  .journey-steps { grid-template-columns: 1fr; gap: 12px; }
}

@media (max-width: 760px) {
  .site-shell { width: calc(100% - 32px); }
  .nav-wrap { min-height: 62px; gap: 12px; }
  .brand span { display: none; }
  .site-nav { gap: 5px 13px; font-size: .69rem; }
  .language-tabs { padding-block: 7px; }
  .language-tab { min-width: 96px; min-height: 34px; padding: 6px 10px; font-size: .7rem; }
  .hero { gap: 10px; padding: 16px 0 14px; }
  .eyebrow { margin-bottom: 6px; font-size: .625rem; }
  h1 { font-size: 2.25rem; line-height: 1.02; letter-spacing: -.02em; }
  h1 .outline { -webkit-text-stroke-width: 1.5px; text-shadow: 2px 2px 0 rgba(23, 30, 52, .12); }
  .hero-intro { margin: 0; padding: 0 12px 0 0; border: 0; border-right: 4px solid var(--coral); font-size: .8125rem; line-height: 1.6; text-align: right; }
  .hero-intro strong { margin-bottom: 2px; font-size: .9rem; }
  .hero-actions { margin-top: 10px; justify-content: flex-end; }
  .hero-actions, .status-line, .hero-intro .en { display: none; }
  .button { min-height: 38px; padding: 7px 11px; font-size: .78rem; }
  main { padding-block: 26px 44px; }
  .card-grid, .policy-grid, .support-grid { grid-template-columns: 1fr; }
  .policy-grid .wide, .support-grid .wide { grid-column: auto; }
  .tool-card, .language-card, .download-closing { padding: 20px; box-shadow: 4px 4px 0 var(--shadow); }
  .split-band { margin-top: 28px; }
  .journey { margin-bottom: 32px; }
  .journey-step { padding: 16px; box-shadow: 4px 4px 0 var(--shadow); }
  .statement { padding: 22px; box-shadow: 4px 4px 0 rgba(237, 115, 95, .42); }
  .page-hero { padding-block: 28px 22px; }
  .page-hero h1 { font-size: 2.45rem; }
  .page-hero .intro { margin-top: 12px; padding-left: 12px; font-size: .9rem; }
  .footer-wrap { display: grid; }
}

@media (max-width: 420px) {
  h1 { font-size: 1.875rem; }
  .card-grid { grid-template-columns: minmax(0, 1fr); }
  .fact-list { grid-template-columns: 1fr; }
  .site-nav a:first-child { display: none; }
}

@media (prefers-reduced-motion: reduce) {
  html { scroll-behavior: auto; }
  .button:hover, .share-button:hover, .language-tab:hover, .language-tab:active { transform: none; }
}
CSS

cat > site/assets/site-20261104.js <<'JS'
(() => {
  const languageQuery = { zh: "zh-Hant", en: "en" };
  const tabs = [...document.querySelectorAll("[data-language-tab]")];
  const panels = [...document.querySelectorAll("[data-language-panel]")];
  const copies = [...document.querySelectorAll("[data-language-copy]")];
  if (!tabs.length || !panels.length) return;

  const params = new URLSearchParams(window.location.search);
  const requested = params.get("lang");
  const browserLanguages = navigator.languages?.length ? navigator.languages : [navigator.language];
  const automatic = browserLanguages.some((language) => language?.toLowerCase().startsWith("zh")) ? "zh" : "en";
  const initial = requested === "en" ? "en" : requested === "zh" || requested === "zh-Hant" ? "zh" : automatic;

  function languageHref(href, language) {
    const target = new URL(href, window.location.origin);
    target.searchParams.set("lang", languageQuery[language]);
    return `${target.pathname}${target.search}${target.hash}`;
  }

  function selectLanguage(language, updateUrl = false) {
    document.documentElement.lang = language === "zh" ? "zh-Hant-TW" : "en";
    document.documentElement.dataset.language = language;

    for (const tab of tabs) {
      const selected = tab.dataset.languageTab === language;
      tab.setAttribute("aria-selected", String(selected));
      tab.tabIndex = selected ? 0 : -1;
    }
    for (const panel of panels) panel.hidden = panel.dataset.languagePanel !== language;
    for (const copy of copies) copy.hidden = copy.dataset.languageCopy !== language;

    const title = language === "zh" ? document.documentElement.dataset.titleZh : document.documentElement.dataset.titleEn;
    const description = language === "zh" ? document.documentElement.dataset.descriptionZh : document.documentElement.dataset.descriptionEn;
    if (title) document.title = title;
    const descriptionMeta = document.querySelector('meta[name="description"]');
    if (description && descriptionMeta) descriptionMeta.content = description;

    for (const link of document.querySelectorAll('a[href^="/"]:not([data-language-static])')) {
      link.setAttribute("href", languageHref(link.getAttribute("href"), language));
    }

    if (updateUrl) {
      const next = new URL(window.location.href);
      next.searchParams.set("lang", languageQuery[language]);
      window.history.replaceState(null, "", `${next.pathname}${next.search}${next.hash}`);
    }
  }

  tabs.forEach((tab, index) => {
    tab.addEventListener("click", () => selectLanguage(tab.dataset.languageTab, true));
    tab.addEventListener("keydown", (event) => {
      let nextIndex;
      if (event.key === "ArrowLeft") nextIndex = (index - 1 + tabs.length) % tabs.length;
      if (event.key === "ArrowRight") nextIndex = (index + 1) % tabs.length;
      if (event.key === "Home") nextIndex = 0;
      if (event.key === "End") nextIndex = tabs.length - 1;
      if (nextIndex === undefined) return;
      event.preventDefault();
      tabs[nextIndex].focus();
      selectLanguage(tabs[nextIndex].dataset.languageTab, true);
    });
  });

  selectLanguage(initial);

  const shareDialog = document.getElementById("share-dialog");
  if (!shareDialog || typeof shareDialog.showModal !== "function") return;
  const shareImage = shareDialog.querySelector("img[data-src]");
  const nativeShare = shareDialog.querySelector("[data-share-native]");
  let shareFile = null;

  function prepareShareFile() {
    if (shareFile || !navigator.canShare || typeof File !== "function") return;
    fetch(shareImage.dataset.src)
      .then((response) => (response.ok ? response.blob() : Promise.reject(new Error("share image unavailable"))))
      .then((blob) => {
        const candidate = new File([blob], "localcove-share.png", { type: "image/png" });
        if (navigator.canShare({ files: [candidate] })) {
          shareFile = candidate;
          nativeShare.hidden = false;
        }
      })
      .catch(() => {});
  }

  document.querySelectorAll("[data-share-open]").forEach((link) => {
    link.addEventListener("click", (event) => {
      event.preventDefault();
      if (!shareImage.getAttribute("src")) shareImage.src = shareImage.dataset.src;
      shareDialog.showModal();
      prepareShareFile();
    });
  });

  nativeShare.addEventListener("click", () => {
    const language = document.documentElement.dataset.language;
    const title = language === "en" ? "Localcove" : "Localcove｜本機工具，專屬視窗";
    const text = language === "en"
      ? "Give local web tools their own Mac window. https://localcove.jlab-app.cloud/"
      : "讓本機網頁工具住進自己的 Mac 視窗。https://localcove.jlab-app.cloud/";
    navigator.share({ files: [shareFile], title, text }).catch(() => {});
  });
  shareDialog.querySelector("[data-share-close]").addEventListener("click", () => shareDialog.close());
  shareDialog.addEventListener("click", (event) => {
    if (event.target === shareDialog) shareDialog.close();
  });
})();
JS

python3 scripts/render-site-share-image.py site/assets/icon.png site/assets/localcove-share.png

cat > site/index.html <<'HTML'
<!doctype html>
<html lang="zh-Hant-TW" data-title-zh="Localcove｜本機網頁工具的專屬 Mac 視窗" data-title-en="Localcove | A dedicated Mac window for local web tools" data-description-zh="Localcove 把 localhost 上的網頁工具放進獨立 Mac 視窗，支援離線重試、網址名單、網站通知與可互動子母畫面。" data-description-en="Localcove gives localhost tools a dedicated Mac window with offline retry, URL lists, website notifications, and interactive floating windows.">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>Localcove｜本機網頁工具的專屬 Mac 視窗</title>
  <meta name="description" content="Localcove 把 localhost 上的網頁工具放進獨立 Mac 視窗，支援離線重試、網址名單、網站通知與可互動子母畫面。">
  <meta name="theme-color" content="#f5f3ed">
  <link rel="canonical" href="https://localcove.jlab-app.cloud/">
  <meta property="og:type" content="website">
  <meta property="og:title" content="Localcove｜本機工具，專屬視窗">
  <meta property="og:description" content="讓 localhost 工具離開分頁堆，住進自己的 Mac 視窗。">
  <meta property="og:url" content="https://localcove.jlab-app.cloud/">
  <meta property="og:image" content="https://localcove.jlab-app.cloud/assets/icon.png">
  <link rel="icon" href="/assets/icon.png">
  <link rel="stylesheet" href="/assets/style-20261205-2.css">
  <script src="/assets/site-20261104.js" defer></script>
</head>
<body>
  <a class="skip-link" href="#main-zh" data-language-copy="zh">跳到主要內容</a>
  <a class="skip-link" href="#main-en" data-language-copy="en" hidden>Skip to main content</a>
  <header class="site-header">
    <div class="site-shell nav-wrap">
      <a class="brand" href="/" aria-current="page"><img src="/assets/icon.png" width="38" height="38" alt=""><span>Localcove</span></a>
      <nav class="site-nav" aria-label="主要導覽" data-language-copy="zh"><a href="#features-zh">功能</a><a href="/download/">下載</a><a href="/privacy/">隱私權</a><a href="/support/">支援</a></nav>
      <nav class="site-nav" aria-label="Primary navigation" data-language-copy="en" hidden><a href="#features-en">Features</a><a href="/download/">Download</a><a href="/privacy/">Privacy</a><a href="/support/">Support</a></nav>
    </div>
  </header>
  <div class="language-strip"><div class="site-shell language-tabs" role="tablist" aria-label="語言 / Language"><button class="language-tab" id="language-tab-zh" type="button" role="tab" aria-controls="language-panel-zh" aria-selected="true" data-language-tab="zh">繁體中文</button><button class="language-tab" id="language-tab-en" type="button" role="tab" aria-controls="language-panel-en" aria-selected="false" tabindex="-1" data-language-tab="en">English</button></div></div>

  <div id="language-panel-zh" role="tabpanel" aria-labelledby="language-tab-zh" data-language-panel="zh" tabindex="0">
    <div class="site-shell">
      <section class="hero" aria-labelledby="hero-title-zh">
        <div class="hero-copy"><p class="eyebrow">Local web window · macOS</p><h1 id="hero-title-zh">本機工具，<br><span class="outline">專屬視窗。</span></h1><div class="hero-actions"><a class="store-button" href="/download/" data-download-cta><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M12 4v11M7 10l5 5 5-5M5 20h14"/></svg><span><small>macOS 13+ · DMG</small>免費下載</span></a><a class="share-button" href="/assets/localcove-share.png" data-share-open data-language-static><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M12 14.5V3.5M8 7.5l4-4 4 4M8 10.5H5.5v10h13v-10H16"/></svg>分享圖片</a></div><p class="status-line">免費下載 · Apple 公證 · macOS 13+</p></div>
        <p class="hero-intro"><strong>讓 localhost 工具離開分頁堆。</strong>Localcove 把本機 AI 工具、開發儀表板與自架網頁放進獨立 Mac 視窗；開啟就到工具，不被日常瀏覽打斷。</p>
      </section>
      <main id="main-zh">
        <section class="journey" id="journey-zh" aria-labelledby="journey-title-zh">
          <div class="section-heading"><h2 class="section-label" id="journey-title-zh">使用旅程</h2><span class="rule" aria-hidden="true"></span></div>
          <p class="journey-lead"><strong>跟著 Localcove 過一天</strong>你在 Mac 上跑著一個 AI 工具，網址是 <code>http://localhost:3000</code>。以前它埋在瀏覽器幾十個分頁裡；從今天起，它有自己的視窗。</p>
          <ol class="journey-steps">
            <li class="journey-step"><span class="journey-time">08:55</span><h3>只做一次的設定</h3><p>按 ⌘, 打開偏好設定，在「首頁網址」填入工具網址，選「儲存並開啟首頁」。之後每次打開 Localcove，直接就是這個工具。</p><span class="journey-tag">⌘, 偏好設定</span></li>
            <li class="journey-step accent-violet"><span class="journey-time">09:00</span><h3>服務還在暖機</h3><p>本機服務還沒跑起來，畫面不會丟給你一張錯誤頁。Localcove 先擺上一座時鐘，每 10 秒重試；服務一就緒，自動接回工具。</p><span class="journey-tag">離線時鐘</span></li>
            <li class="journey-step accent-blue"><span class="journey-time">10:30</span><h3>連結不再把你帶走</h3><p>工具的回覆附了一篇官方文件。點下去，文件在預設瀏覽器打開，Localcove 停在原本的對話，不會被拖去別的網站。</p><span class="journey-tag">換頁分流</span></li>
            <li class="journey-step accent-green"><span class="journey-time">14:00</span><h3>開會也盯得到進度</h3><p>會議開始前按 ⇧⌘P，整個視窗縮到右下角、浮在最上層。一邊看簡報，一邊看著長任務的進度條往前走。</p><span class="journey-tag">⇧⌘P 子母畫面</span></li>
            <li class="journey-step"><span class="journey-time">17:40</span><h3>任務跑完，叫你回來</h3><p>長任務結束，工具送出的通知出現在 macOS 通知中心。點一下就回到 Localcove，看完結果，收工。</p><span class="journey-tag">網頁通知</span></li>
          </ol>
          <p class="journey-end">隔天早上打開 Localcove，工具已經在等你。</p>
        </section>
        <section id="features-zh" aria-labelledby="features-title-zh">
          <div class="section-heading"><h2 class="section-label" id="features-title-zh">核心功能</h2><span class="rule" aria-hidden="true"></span></div>
          <div class="card-grid">
            <article class="tool-card"><div class="card-heading"><span class="index">01</span><div><h2>一開就到工具</h2><p>首頁與離線重試</p></div></div><p>設定首頁網址後，每次啟動直接載入。網站還沒開好時顯示離線時鐘，每 10 秒重試，恢復後自動接回。</p></article>
            <article class="tool-card accent-violet"><div class="card-heading"><span class="index">02</span><div><h2>把分頁留給瀏覽器</h2><p>跨網站連結分流</p></div></div><p>同一個工具留在 Localcove，跨網站連結與新視窗交給預設瀏覽器。工作視窗不再被連結帶走。</p></article>
            <article class="tool-card accent-blue"><div class="card-heading"><span class="index">03</span><div><h2>兩種浮動小窗</h2><p>APP 子母畫面與 Document PiP</p></div></div><p>⇧⌘P 把整個 APP 縮到角落並置頂；支援 Document PiP 的網頁，也能開啟可互動的置頂小視窗。</p></article>
            <article class="tool-card accent-green"><div class="card-heading"><span class="index">04</span><div><h2>網址名單守住範圍</h2><p>白名單與黑名單</p></div></div><p>用白名單、黑名單與 <code>*</code>／<code>**</code> 規則限制導覽範圍。這是網址導覽控制，不是內容過濾器。</p></article>
            <article class="tool-card"><div class="card-heading"><span class="index">05</span><div><h2>網站資料獨立保存</h2><p>與日常瀏覽分開</p></div></div><p>Cookie、localStorage 與快取跟 Safari 等瀏覽器分開。需要重來時，可從偏好設定一鍵清除。</p></article>
            <article class="tool-card accent-violet"><div class="card-heading"><span class="index">06</span><div><h2>通知回到 macOS</h2><p>網站通知轉成系統通知</p></div></div><p>網站要求通知時先由你決定；允許後顯示在 macOS 通知中心，點一下就回到 Localcove。</p></article>
          </div>
        </section>
        <section class="split-band" aria-label="隱私與系統需求"><div class="statement"><p class="eyebrow">Privacy by architecture</p><h2>沒有帳號。<br>沒有分析。<br>沒有追蹤。</h2><p>Localcove 不把你的設定、瀏覽網址或頁面內容傳給開發者。資料留在 Mac；你開啟的網站仍適用各自的隱私權政策。</p><p><a href="/privacy/">閱讀完整隱私權政策</a></p></div><div class="fact-list" aria-label="產品資訊"><div class="fact"><b>System</b><span>macOS 13.0 以上</span></div><div class="fact"><b>Processors</b><span>Apple 晶片與 Intel</span></div><div class="fact"><b>Web engine</b><span>系統 WKWebView</span></div><div class="fact"><b>Data</b><span>App Sandbox 本機保存</span></div><div class="fact"><b>Theme</b><span>淺色、深色、跟隨系統</span></div><div class="fact"><b>Availability</b><span>官網下載 DMG（Apple 公證）</span></div></div></section>
        <section class="download-closing" aria-labelledby="download-title-zh"><img src="/assets/icon.png" width="76" height="76" alt="Localcove App 圖示"><h2 id="download-title-zh">下載 Localcove</h2><p>免費下載經 Apple 公證的 DMG，打開後拖進「應用程式」就能用；也可以把介紹圖片分享給朋友。</p><div class="download-actions"><a class="store-button" href="/download/" data-download-cta><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M12 4v11M7 10l5 5 5-5M5 20h14"/></svg><span><small>macOS 13+ · DMG</small>免費下載</span></a><a class="share-button" href="/assets/localcove-share.png" data-share-open data-language-static><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M12 14.5V3.5M8 7.5l4-4 4 4M8 10.5H5.5v10h13v-10H16"/></svg>分享給朋友</a></div></section>
      </main>
    </div>
  </div>

  <div id="language-panel-en" role="tabpanel" aria-labelledby="language-tab-en" data-language-panel="en" tabindex="0" hidden>
    <div class="site-shell">
      <section class="hero" aria-labelledby="hero-title-en">
        <div class="hero-copy"><p class="eyebrow">Local web window · macOS</p><h1 id="hero-title-en">Local tools.<br><span class="outline">Their own window.</span></h1><div class="hero-actions"><a class="store-button" href="/download/" data-download-cta><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M12 4v11M7 10l5 5 5-5M5 20h14"/></svg><span><small>macOS 13+ · DMG</small>Free download</span></a><a class="share-button" href="/assets/localcove-share.png" data-share-open data-language-static><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M12 14.5V3.5M8 7.5l4-4 4 4M8 10.5H5.5v10h13v-10H16"/></svg>Share image</a></div><p class="status-line">FREE DOWNLOAD · NOTARIZED BY APPLE · macOS 13+</p></div>
        <p class="hero-intro"><strong>Take localhost tools out of the tab pile.</strong>Localcove gives local AI tools, development dashboards, and self-hosted pages a dedicated Mac window that opens straight to the work.</p>
      </section>
      <main id="main-en">
        <section class="journey" id="journey-en" aria-labelledby="journey-title-en">
          <div class="section-heading"><h2 class="section-label" id="journey-title-en">A day with Localcove</h2><span class="rule" aria-hidden="true"></span></div>
          <p class="journey-lead"><strong>One tool, one window, one whole day</strong>You run an AI tool on your Mac at <code>http://localhost:3000</code>. It used to hide among dozens of browser tabs. Starting today, it has a window of its own.</p>
          <ol class="journey-steps">
            <li class="journey-step"><span class="journey-time">08:55</span><h3>Set it up once</h3><p>Press ⌘, for Preferences, enter the tool's address as the Home URL, and choose “Save and Open Home.” From now on, opening Localcove takes you straight to the tool.</p><span class="journey-tag">⌘, Preferences</span></li>
            <li class="journey-step accent-violet"><span class="journey-time">09:00</span><h3>The server is still warming up</h3><p>Your local service isn't running yet, but there's no error page. Localcove shows a clock and retries every 10 seconds, then switches to the tool the moment it's ready.</p><span class="journey-tag">Offline clock</span></li>
            <li class="journey-step accent-blue"><span class="journey-time">10:30</span><h3>Links don't pull you away</h3><p>The tool's answer links to some official docs. Click it and the docs open in your default browser, while Localcove stays on the conversation you were in.</p><span class="journey-tag">Link routing</span></li>
            <li class="journey-step accent-green"><span class="journey-time">14:00</span><h3>Keep an eye on it in meetings</h3><p>Before the meeting, press ⇧⌘P. The whole window shrinks to the lower-right corner and stays on top, so you can follow a long task while the slides play.</p><span class="journey-tag">⇧⌘P Picture in picture</span></li>
            <li class="journey-step"><span class="journey-time">17:40</span><h3>Called back when it's done</h3><p>The long task finishes and the tool's notification appears in macOS Notification Center. One click brings you back to Localcove to check the result and call it a day.</p><span class="journey-tag">Web notifications</span></li>
          </ol>
          <p class="journey-end">Next morning, open Localcove. Your tool is already waiting.</p>
        </section>
        <section id="features-en" aria-labelledby="features-title-en">
          <div class="section-heading"><h2 class="section-label" id="features-title-en">Core features</h2><span class="rule" aria-hidden="true"></span></div>
          <div class="card-grid">
            <article class="tool-card"><div class="card-heading"><span class="index">01</span><div><h2>Open straight to your tool</h2><p>Home page and offline retry</p></div></div><p>Set a home URL once. If the tool is not ready, Localcove shows an offline clock, retries every 10 seconds, and reconnects automatically.</p></article>
            <article class="tool-card accent-violet"><div class="card-heading"><span class="index">02</span><div><h2>Keep browsing in your browser</h2><p>Cross-site link routing</p></div></div><p>Your tool stays in Localcove. Cross-site links and new windows open in the default browser, so the work window is not pulled away.</p></article>
            <article class="tool-card accent-blue"><div class="card-heading"><span class="index">03</span><div><h2>Two floating window modes</h2><p>App PiP and Document PiP</p></div></div><p>Press ⇧⌘P to shrink the app into an always-on-top corner window. Pages that support Document PiP can open an interactive floating window too.</p></article>
            <article class="tool-card accent-green"><div class="card-heading"><span class="index">04</span><div><h2>Keep navigation in bounds</h2><p>Allow and block lists</p></div></div><p>Limit navigation with allow lists, block lists, and <code>*</code> or <code>**</code> patterns. These rules control addresses, not page content.</p></article>
            <article class="tool-card"><div class="card-heading"><span class="index">05</span><div><h2>Separate website data</h2><p>Away from everyday browsing</p></div></div><p>Cookies, localStorage, and caches stay separate from Safari and other browsers. Clear them from Preferences whenever you need a fresh start.</p></article>
            <article class="tool-card accent-violet"><div class="card-heading"><span class="index">06</span><div><h2>Bring notifications to macOS</h2><p>Website notifications, native</p></div></div><p>You decide when a site first asks for notifications. Allowed notifications appear in macOS Notification Center and return you to Localcove when clicked.</p></article>
          </div>
        </section>
        <section class="split-band" aria-label="Privacy and requirements"><div class="statement"><p class="eyebrow">Privacy by architecture</p><h2>No account.<br>No analytics.<br>No tracking.</h2><p>Localcove does not send your settings, visited addresses, or page contents to the developer. Data stays on your Mac; websites you open remain subject to their own privacy policies.</p><p><a href="/privacy/">Read the full privacy policy</a></p></div><div class="fact-list" aria-label="Product details"><div class="fact"><b>System</b><span>macOS 13.0 or later</span></div><div class="fact"><b>Processors</b><span>Apple silicon and Intel</span></div><div class="fact"><b>Web engine</b><span>System WKWebView</span></div><div class="fact"><b>Data</b><span>Stored locally in App Sandbox</span></div><div class="fact"><b>Theme</b><span>Light, dark, or system</span></div><div class="fact"><b>Availability</b><span>DMG from this site, notarized by Apple</span></div></div></section>
        <section class="download-closing" aria-labelledby="download-title-en"><img src="/assets/icon.png" width="76" height="76" alt="Localcove app icon"><h2 id="download-title-en">Download Localcove</h2><p>Download the free, Apple-notarized DMG and drag Localcove into Applications. You can also share the introduction image with a friend.</p><div class="download-actions"><a class="store-button" href="/download/" data-download-cta><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M12 4v11M7 10l5 5 5-5M5 20h14"/></svg><span><small>macOS 13+ · DMG</small>Free download</span></a><a class="share-button" href="/assets/localcove-share.png" data-share-open data-language-static><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M12 14.5V3.5M8 7.5l4-4 4 4M8 10.5H5.5v10h13v-10H16"/></svg>Share with a friend</a></div></section>
      </main>
    </div>
  </div>

  <dialog class="share-dialog" id="share-dialog" aria-label="分享 Localcove / Share Localcove">
    <div class="share-sheet">
      <h2 id="share-title-zh" data-language-copy="zh">分享 Localcove</h2><h2 data-language-copy="en" hidden>Share Localcove</h2>
      <img data-src="/assets/localcove-share.png" width="1080" height="1350" alt="Localcove 分享圖片：本機工具，專屬視窗，並列出首頁、網址名單與浮動小窗功能">
      <p class="share-hint" data-language-copy="zh"><span class="on-touch">長按圖片，可以儲存或分享給朋友。</span><span class="on-pointer">在圖片上按右鍵另存，或用下方按鈕下載。</span></p>
      <p class="share-hint" data-language-copy="en" hidden><span class="on-touch">Touch and hold the image to save or share it.</span><span class="on-pointer">Right-click the image to save it, or use the download button below.</span></p>
      <div class="share-actions">
        <button class="action primary" type="button" data-share-native hidden><span data-language-copy="zh">分享</span><span data-language-copy="en" hidden>Share</span></button>
        <a class="action" href="/assets/localcove-share.png" download="localcove-share.png" data-language-static><span data-language-copy="zh">下載圖片</span><span data-language-copy="en" hidden>Download image</span></a>
        <button class="action" type="button" data-share-close><span data-language-copy="zh">關閉</span><span data-language-copy="en" hidden>Close</span></button>
      </div>
    </div>
  </dialog>

  <footer class="site-footer"><div class="site-shell footer-wrap"><span>© 2026 Localcove</span><span class="footer-links" data-language-copy="zh"><a href="/privacy/">隱私權政策</a><a href="/support/">支援</a></span><span class="footer-links" data-language-copy="en" hidden><a href="/privacy/">Privacy Policy</a><a href="/support/">Support</a></span></div></footer>
  <img src="/jerry.png" width="1" height="1" alt="" aria-hidden="true">
</body>
</html>
HTML

cat > site/privacy/index.html <<'HTML'
<!doctype html>
<html lang="zh-Hant-TW" data-title-zh="隱私權政策｜Localcove" data-title-en="Privacy Policy | Localcove" data-description-zh="Localcove 隱私權政策：APP 不收集、不傳送或分享個人資料；設定與網站資料保存在使用者的 Mac。" data-description-en="Localcove does not collect, transmit, or share personal data. Settings and website data stay on the user's Mac.">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>隱私權政策 Privacy Policy｜Localcove</title>
  <meta name="description" content="Localcove 隱私權政策：APP 不收集、不傳送或分享個人資料；設定與網站資料保存在使用者的 Mac。">
  <meta name="theme-color" content="#f5f3ed">
  <link rel="canonical" href="https://localcove.jlab-app.cloud/privacy/">
  <link rel="icon" href="/assets/icon.png">
  <link rel="stylesheet" href="/assets/style-20261205-2.css">
  <script src="/assets/site-20261104.js" defer></script>
</head>
<body>
  <a class="skip-link" href="#main" data-language-copy="zh">跳到主要內容</a><a class="skip-link" href="#main" data-language-copy="en" hidden>Skip to main content</a>
  <header class="site-header"><div class="site-shell nav-wrap"><a class="brand" href="/"><img src="/assets/icon.png" width="38" height="38" alt=""><span>Localcove</span></a><nav class="site-nav" aria-label="主要導覽" data-language-copy="zh"><a href="/">首頁</a><a href="/download/">下載</a><a href="/privacy/" aria-current="page">隱私權</a><a href="/support/">支援</a></nav><nav class="site-nav" aria-label="Primary navigation" data-language-copy="en" hidden><a href="/">Home</a><a href="/download/">Download</a><a href="/privacy/" aria-current="page">Privacy</a><a href="/support/">Support</a></nav></div></header>
  <div class="language-strip"><div class="site-shell language-tabs" role="tablist" aria-label="語言 / Language"><button class="language-tab" id="language-tab-zh" type="button" role="tab" aria-controls="language-panel-zh" aria-selected="true" data-language-tab="zh">繁體中文</button><button class="language-tab" id="language-tab-en" type="button" role="tab" aria-controls="language-panel-en" aria-selected="false" tabindex="-1" data-language-tab="en">English</button></div></div>

  <div class="site-shell">
    <header class="page-hero">
      <p class="eyebrow">Localcove · Legal</p>
      <h1><span data-language-copy="zh">隱私權政策</span><span class="outline" data-language-copy="en" hidden>Privacy Policy</span></h1>
      <p class="intro" data-language-copy="zh">Localcove 本身不收集、不傳送或分享個人資料。你選擇開啟的網站可能有自己的資料處理方式。</p><p class="intro" data-language-copy="en" hidden>Localcove does not collect, transmit, or share personal data. Websites you choose to open may have their own data practices.</p>
      <p class="page-meta" data-language-copy="zh">生效日期 · 2026-11-04</p><p class="page-meta" data-language-copy="en" hidden>EFFECTIVE DATE · 2026-11-04</p>
    </header>

    <main id="main" class="language-stack">
      <article class="language-card" id="language-panel-zh" role="tabpanel" aria-labelledby="language-tab-zh" data-language-panel="zh" tabindex="0" lang="zh-Hant-TW">
        <p>Localcove 是在 Mac 上開啟本機網頁工具的專屬視窗，例如在 <code>http://localhost</code> 執行的服務。<strong>Localcove 不收集、不傳送，也不分享你的個人資料。</strong></p>
        <div class="policy-grid">
          <section><h3>開發者不會收到的資料</h3><ul><li>不需要建立帳號或登入 Localcove。</li><li>APP 沒有分析、廣告、追蹤或當機回報。</li><li>開發者看不到你開啟的網址、頁面內容、設定或網站資料。</li></ul></section>
          <section><h3>保存在 Mac 的資料</h3><ul><li>首頁、網址名單、外觀、視窗與子母畫面偏好。</li><li>網站建立的 Cookie、localStorage、IndexedDB 與快取。</li><li>你對各網站通知權限的決定。</li></ul><p>這些資料位於 Localcove 的 App Sandbox 容器，不會由 APP 上傳給開發者。</p></section>
          <section><h3>網路連線</h3><p>Localcove 只連線到你設定、點選或網頁本身載入的網址。載入首頁前，APP 會直接從你的 Mac 檢查該網址是否可連線。</p><p>偏好設定與離線頁由只監聽 <code>127.0.0.1</code> 隨機埠的本機服務提供，API 以每次啟動產生的隨機代碼保護。</p></section>
          <section><h3>你開啟的網站</h3><p>網頁由各自的網站營運者提供。網站可能透過頁面收集資料或連到其他服務，適用該網站的隱私權政策。Localcove 不是內容過濾器，也不替網站提供隱私保證。</p></section>
          <section><h3>相機與麥克風</h3><p>只有網頁提出要求時，macOS 才會詢問相機或麥克風權限。Localcove 本身不錄製或保存聲音與影像；頁面如何處理資料由該網站負責。</p></section>
          <section><h3>網站通知</h3><p>網站第一次要求通知時，Localcove 會先詢問你。允許後，通知由 macOS 通知中心顯示；你的決定只存在本機，可在偏好設定移除。</p></section>
          <section><h3>刪除資料</h3><p>在偏好設定選擇「清除網站資料」，可刪除所有 Cookie、localStorage、IndexedDB 與快取。刪除 APP 會移除 App Sandbox 容器內的設定與資料。</p></section>
          <section><h3>政策變更</h3><p>政策如有變更，我們會更新此頁與生效日期。若 APP 未來加入資料收集功能，會先更新政策與必要的使用者選項。</p></section>
        </div>
        <div class="contact-card"><h3>聯絡我們</h3><p>隱私權問題請寄至 <!--email_off--><a href="mailto:service@crazyjerry.studio">service@crazyjerry.studio</a><!--/email_off-->。</p></div>
      </article>

      <article class="language-card" id="language-panel-en" role="tabpanel" aria-labelledby="language-tab-en" data-language-panel="en" tabindex="0" lang="en" hidden>
        <p>Localcove is a dedicated Mac window for web tools running on your computer, such as services at <code>http://localhost</code>. <strong>Localcove does not collect, transmit, or share your personal data.</strong></p>
        <div class="policy-grid">
          <section><h3>Data the developer does not receive</h3><ul><li>No Localcove account or sign-in is required.</li><li>The app contains no analytics, advertising, tracking, or crash reporting.</li><li>The developer cannot see the addresses you open, page contents, settings, or website data.</li></ul></section>
          <section><h3>Data stored on your Mac</h3><ul><li>Home URL, URL lists, appearance, window, and picture-in-picture preferences.</li><li>Cookies, localStorage, IndexedDB, and caches created by websites.</li><li>Your notification decision for each website.</li></ul><p>This data stays in Localcove's App Sandbox container and is not uploaded to the developer by the app.</p></section>
          <section><h3>Network connections</h3><p>Localcove connects only to addresses you set or open and to resources loaded by those pages. Before loading the home page, the app checks from your Mac whether the address is reachable.</p><p>Preferences and offline pages are served locally on a random <code>127.0.0.1</code> port. Their APIs are protected by a random token generated at each launch.</p></section>
          <section><h3>Websites you open</h3><p>Pages are provided by their own operators. A website may collect data or connect to other services under its own privacy policy. Localcove is not a content filter and does not provide a privacy guarantee for those sites.</p></section>
          <section><h3>Camera and microphone</h3><p>macOS asks for permission only when a web page requests camera or microphone access. Localcove itself does not record or store audio or video; the website is responsible for how page data is handled.</p></section>
          <section><h3>Website notifications</h3><p>Localcove asks you when a website first requests notifications. If allowed, macOS Notification Center displays them. Your decision stays on your Mac and can be removed in Preferences.</p></section>
          <section><h3>Deleting data</h3><p>Choose “Clear Website Data” in Preferences to remove all cookies, localStorage, IndexedDB, and caches. Deleting the app removes settings and data in its App Sandbox container.</p></section>
          <section><h3>Changes</h3><p>If this policy changes, this page and its effective date will be updated. Any future data collection feature will be preceded by an updated policy and the required user controls.</p></section>
        </div>
        <div class="contact-card"><h3>Contact</h3><p>Privacy questions: <!--email_off--><a href="mailto:service@crazyjerry.studio">service@crazyjerry.studio</a><!--/email_off-->.</p></div>
      </article>
    </main>
  </div>

  <footer class="site-footer"><div class="site-shell footer-wrap"><span>© 2026 Localcove</span><span class="footer-links" data-language-copy="zh"><a href="/">首頁</a><a href="/support/">支援</a></span><span class="footer-links" data-language-copy="en" hidden><a href="/">Home</a><a href="/support/">Support</a></span></div></footer>
  <img src="/jerry.png" width="1" height="1" alt="" aria-hidden="true">
</body>
</html>
HTML

cat > site/support/index.html <<'HTML'
<!doctype html>
<html lang="zh-Hant-TW" data-title-zh="支援｜Localcove" data-title-en="Support | Localcove" data-description-zh="Localcove 開始使用、常見問題、快捷鍵與聯絡方式。" data-description-en="Localcove setup instructions, troubleshooting, keyboard shortcuts, and contact details.">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>支援 Support｜Localcove</title>
  <meta name="description" content="Localcove 開始使用、常見問題、快捷鍵與聯絡方式。">
  <meta name="theme-color" content="#f5f3ed">
  <link rel="canonical" href="https://localcove.jlab-app.cloud/support/">
  <link rel="icon" href="/assets/icon.png">
  <link rel="stylesheet" href="/assets/style-20261205-2.css">
  <script src="/assets/site-20261104.js" defer></script>
</head>
<body>
  <a class="skip-link" href="#main" data-language-copy="zh">跳到主要內容</a><a class="skip-link" href="#main" data-language-copy="en" hidden>Skip to main content</a>
  <header class="site-header"><div class="site-shell nav-wrap"><a class="brand" href="/"><img src="/assets/icon.png" width="38" height="38" alt=""><span>Localcove</span></a><nav class="site-nav" aria-label="主要導覽" data-language-copy="zh"><a href="/">首頁</a><a href="/download/">下載</a><a href="/privacy/">隱私權</a><a href="/support/" aria-current="page">支援</a></nav><nav class="site-nav" aria-label="Primary navigation" data-language-copy="en" hidden><a href="/">Home</a><a href="/download/">Download</a><a href="/privacy/">Privacy</a><a href="/support/" aria-current="page">Support</a></nav></div></header>
  <div class="language-strip"><div class="site-shell language-tabs" role="tablist" aria-label="語言 / Language"><button class="language-tab" id="language-tab-zh" type="button" role="tab" aria-controls="language-panel-zh" aria-selected="true" data-language-tab="zh">繁體中文</button><button class="language-tab" id="language-tab-en" type="button" role="tab" aria-controls="language-panel-en" aria-selected="false" tabindex="-1" data-language-tab="en">English</button></div></div>

  <div class="site-shell">
    <header class="page-hero">
      <p class="eyebrow">Localcove · Help desk</p>
      <h1><span data-language-copy="zh">支援</span><span class="outline" data-language-copy="en" hidden>Support</span></h1>
      <p class="intro" data-language-copy="zh">先確認本機工具已啟動、網址與埠號正確。仍有問題時，請附上 Localcove 與 macOS 版本來信。</p><p class="intro" data-language-copy="en" hidden>Make sure the local tool is running and its address and port are correct. If the issue remains, contact us with your Localcove and macOS versions.</p>
      <p class="page-meta">macOS 13+</p>
    </header>

    <main id="main" class="language-stack">
      <article class="language-card" id="language-panel-zh" role="tabpanel" aria-labelledby="language-tab-zh" data-language-panel="zh" tabindex="0" lang="zh-Hant-TW">
        <div class="support-grid">
          <section><h3>開始使用</h3><ol><li>開啟 Localcove，按 ⌘, 進入偏好設定。</li><li>在「首頁網址」輸入工具網址，例如 <code>http://localhost:3000</code>。</li><li>選擇「儲存並開啟首頁」。之後每次啟動都會先檢查並載入這個網址。</li></ol></section>
          <section><h3>常用快捷鍵</h3><ul><li>⌘,：偏好設定</li><li>⇧⌘H：回首頁</li><li>⇧⌘O：用預設瀏覽器開啟目前頁面</li><li>⇧⌘P：切換 APP 子母畫面</li><li>⌥⌘=／⌥⌘-：調整子母畫面大小</li></ul></section>
          <section class="wide"><h3>常見問題</h3><dl class="faq"><dt>為什麼只看到時鐘？</dt><dd>首頁目前無法連線。先確認本機服務已啟動、網址包含正確埠號，並確認使用 <code>http://</code> 或 <code>https://</code>。Localcove 每 10 秒自動重試，也可選「立即重試」。</dd><dt>為什麼連結開到其他瀏覽器？</dt><dd>跨網站連結與新視窗預設交給系統瀏覽器，讓 Localcove 留在原工具。可在偏好設定的「換頁行為」調整同網站導覽。</dd><dt>子母畫面怎麼用？</dt><dd>按 ⇧⌘P 把整個 APP 縮到右下角並置頂。網頁若使用 Document PiP，也能開可互動小視窗；macOS 版不支援網頁影片的系統 PiP。</dd><dt>網站被擋住了？</dt><dd>檢查偏好設定的白名單與黑名單。黑名單優先；白名單有內容時，未命中的網址會依設定外開或封鎖。名單只控制導覽，不會阻擋圖片、script、fetch 或 WebSocket。</dd><dt>如何登出網站或清除資料？</dt><dd>在偏好設定選擇「清除網站資料」。Cookie、localStorage、IndexedDB 與快取會立即移除，偏好設定與通知決定不受影響。</dd><dt>網站通知沒有顯示？</dt><dd>確認偏好設定內該網站已允許，再到「系統設定 › 通知 › Localcove」開啟通知。Service Worker 推播與 iframe 內通知不支援。</dd><dt>相機或麥克風不能用？</dt><dd>到「系統設定 › 隱私權與安全性」確認 Localcove 的相機與麥克風權限。權限只會在網頁提出要求後出現。</dd></dl></section>
        </div>
        <div class="contact-card"><h3>聯絡支援</h3><p>請寄信至 <!--email_off--><a href="mailto:service@crazyjerry.studio">service@crazyjerry.studio</a><!--/email_off-->，並附上：</p><ul><li>「Localcove › 關於 Localcove」顯示的版本</li><li>macOS 版本與 Mac 處理器類型</li><li>問題發生步驟、畫面訊息，以及網址是否為 localhost（不必寄送密碼、權杖或私人頁面內容）</li></ul></div>
      </article>

      <article class="language-card" id="language-panel-en" role="tabpanel" aria-labelledby="language-tab-en" data-language-panel="en" tabindex="0" lang="en" hidden>
        <div class="support-grid">
          <section><h3>Getting started</h3><ol><li>Open Localcove and press ⌘, for Preferences.</li><li>Enter your tool's address as the Home URL, such as <code>http://localhost:3000</code>.</li><li>Choose “Save and Open Home.” Localcove checks and loads this address whenever it starts.</li></ol></section>
          <section><h3>Keyboard shortcuts</h3><ul><li>⌘, — Preferences</li><li>⇧⌘H — Go home</li><li>⇧⌘O — Open the current page in your default browser</li><li>⇧⌘P — Toggle app picture-in-picture</li><li>⌥⌘= / ⌥⌘- — Resize picture-in-picture</li></ul></section>
          <section class="wide"><h3>FAQ</h3><dl class="faq"><dt>Why do I only see a clock?</dt><dd>The home page is unreachable. Make sure the local service is running, the port is correct, and the address uses <code>http://</code> or <code>https://</code>. Localcove retries every 10 seconds, or you can choose Retry Now.</dd><dt>Why does a link open in another browser?</dt><dd>Cross-site links and new windows go to your system browser by default, keeping Localcove on the tool. Same-site navigation can be adjusted under Navigation in Preferences.</dd><dt>How does picture-in-picture work?</dt><dd>Press ⇧⌘P to shrink the entire app into an always-on-top window in the lower-right corner. Pages using Document PiP can also open an interactive floating window. System video PiP is not supported in the macOS version.</dd><dt>Why was a page blocked?</dt><dd>Check the allow and block lists in Preferences. The block list takes priority. When an allow list is present, unmatched addresses open externally or are blocked according to your setting. These lists control navigation, not images, scripts, fetch requests, or WebSockets.</dd><dt>How do I sign out or clear website data?</dt><dd>Choose “Clear Website Data” in Preferences. Cookies, localStorage, IndexedDB, and caches are removed immediately; preferences and notification decisions remain.</dd><dt>Why are website notifications missing?</dt><dd>Make sure the site is allowed in Preferences, then enable Localcove under System Settings › Notifications. Service Worker push and notifications inside iframes are not supported.</dd><dt>Why can a site not use my camera or microphone?</dt><dd>Check Localcove under System Settings › Privacy &amp; Security. These permissions appear only after a web page requests access.</dd></dl></section>
        </div>
        <div class="contact-card"><h3>Contact support</h3><p>Email <!--email_off--><a href="mailto:service@crazyjerry.studio">service@crazyjerry.studio</a><!--/email_off--> with:</p><ul><li>The version shown under Localcove › About Localcove</li><li>Your macOS version and Mac processor type</li><li>Steps to reproduce, any on-screen message, and whether the address is localhost (do not send passwords, tokens, or private page contents)</li></ul></div>
      </article>
    </main>
  </div>

  <footer class="site-footer"><div class="site-shell footer-wrap"><span>© 2026 Localcove</span><span class="footer-links" data-language-copy="zh"><a href="/">首頁</a><a href="/privacy/">隱私權政策</a></span><span class="footer-links" data-language-copy="en" hidden><a href="/">Home</a><a href="/privacy/">Privacy Policy</a></span></div></footer>
  <img src="/jerry.png" width="1" height="1" alt="" aria-hidden="true">
</body>
</html>
HTML

# 下載頁：DMG 由 public repo 的 GitHub Release 提供；發新版時更新下面的版本號、連結與 SHA-256。
cat > site/download/index.html <<'HTML'
<!doctype html>
<html lang="zh-Hant-TW" data-title-zh="下載｜Localcove" data-title-en="Download | Localcove" data-description-zh="免費下載 Localcove 1.2.0：經 Apple 公證的 DMG，支援 macOS 13 以上的 Apple 晶片與 Intel Mac。" data-description-en="Download Localcove 1.2.0 for free: an Apple-notarized DMG for Apple silicon and Intel Macs running macOS 13 or later.">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>下載 Download｜Localcove</title>
  <meta name="description" content="免費下載 Localcove 1.2.0：經 Apple 公證的 DMG，支援 macOS 13 以上的 Apple 晶片與 Intel Mac。">
  <meta name="theme-color" content="#f5f3ed">
  <link rel="canonical" href="https://localcove.jlab-app.cloud/download/">
  <link rel="icon" href="/assets/icon.png">
  <link rel="stylesheet" href="/assets/style-20261205-2.css">
  <script src="/assets/site-20261104.js" defer></script>
</head>
<body>
  <a class="skip-link" href="#main" data-language-copy="zh">跳到主要內容</a><a class="skip-link" href="#main" data-language-copy="en" hidden>Skip to main content</a>
  <header class="site-header"><div class="site-shell nav-wrap"><a class="brand" href="/"><img src="/assets/icon.png" width="38" height="38" alt=""><span>Localcove</span></a><nav class="site-nav" aria-label="主要導覽" data-language-copy="zh"><a href="/">首頁</a><a href="/download/" aria-current="page">下載</a><a href="/privacy/">隱私權</a><a href="/support/">支援</a></nav><nav class="site-nav" aria-label="Primary navigation" data-language-copy="en" hidden><a href="/">Home</a><a href="/download/" aria-current="page">Download</a><a href="/privacy/">Privacy</a><a href="/support/">Support</a></nav></div></header>
  <div class="language-strip"><div class="site-shell language-tabs" role="tablist" aria-label="語言 / Language"><button class="language-tab" id="language-tab-zh" type="button" role="tab" aria-controls="language-panel-zh" aria-selected="true" data-language-tab="zh">繁體中文</button><button class="language-tab" id="language-tab-en" type="button" role="tab" aria-controls="language-panel-en" aria-selected="false" tabindex="-1" data-language-tab="en">English</button></div></div>

  <div class="site-shell">
    <header class="page-hero">
      <p class="eyebrow">Localcove · Download</p>
      <h1><span data-language-copy="zh">下載</span><span class="outline" data-language-copy="en" hidden>Download</span></h1>
      <p class="intro" data-language-copy="zh">免費下載經 Apple 公證的 DMG。打開後把 Localcove 拖進「應用程式」，第一次開啟不會跳出未知開發者警告。</p><p class="intro" data-language-copy="en" hidden>Download the free, Apple-notarized DMG. Open it and drag Localcove into Applications; it opens without an unidentified-developer warning.</p>
      <p class="page-meta">Localcove 1.2.0 · macOS 13+ · Apple silicon &amp; Intel</p>
    </header>

    <main id="main" class="language-stack">
      <article class="language-card download-panel" id="language-panel-zh" role="tabpanel" aria-labelledby="language-tab-zh" data-language-panel="zh" tabindex="0" lang="zh-Hant-TW">
        <div class="download-actions"><a class="store-button" href="https://github.com/lazyjerry/browser-app-public/releases/download/v1.2.0/Localcove-1.2.0.dmg" data-download-dmg><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M12 4v11M7 10l5 5 5-5M5 20h14"/></svg><span><small>Localcove 1.2.0 · 8.4 MB</small>下載 DMG</span></a><a class="share-button" href="https://github.com/lazyjerry/browser-app-public/releases"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M14 4h6v6M20 4l-9 9M18 14v6H4V6h6"/></svg>所有版本</a></div>
        <div class="support-grid">
          <section><h3>安裝步驟</h3><ol><li>下載 DMG，按兩下打開。</li><li>把 Localcove 拖到「應用程式」資料夾。</li><li>從「應用程式」開啟 Localcove，按 ⌘, 在「首頁網址」填入工具網址，例如 <code>http://localhost:3000</code>。</li></ol></section>
          <section><h3>系統需求</h3><ul><li>macOS 13.0 以上</li><li>Apple 晶片與 Intel 處理器（universal）</li><li>App 與 DMG 都以 Developer ID 簽章並經 Apple 公證</li></ul></section>
          <section class="wide"><h3>更新與驗證</h3><p>這個版本沒有自動更新，有新版時回到這裡或「所有版本」下載，覆蓋「應用程式」裡的舊版即可，設定會保留。</p><p>DMG 的 SHA-256：<code class="checksum">e5bf97b8a8d334944df142a14a462996f5f737395acdcb4dbe288db3758706b6</code></p></section>
        </div>
      </article>

      <article class="language-card download-panel" id="language-panel-en" role="tabpanel" aria-labelledby="language-tab-en" data-language-panel="en" tabindex="0" lang="en" hidden>
        <div class="download-actions"><a class="store-button" href="https://github.com/lazyjerry/browser-app-public/releases/download/v1.2.0/Localcove-1.2.0.dmg" data-download-dmg><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M12 4v11M7 10l5 5 5-5M5 20h14"/></svg><span><small>Localcove 1.2.0 · 8.4 MB</small>Download DMG</span></a><a class="share-button" href="https://github.com/lazyjerry/browser-app-public/releases"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M14 4h6v6M20 4l-9 9M18 14v6H4V6h6"/></svg>All releases</a></div>
        <div class="support-grid">
          <section><h3>Install</h3><ol><li>Download the DMG and double-click to open it.</li><li>Drag Localcove into the Applications folder.</li><li>Open Localcove from Applications, press ⌘, and enter your tool's address as the Home URL, such as <code>http://localhost:3000</code>.</li></ol></section>
          <section><h3>Requirements</h3><ul><li>macOS 13.0 or later</li><li>Apple silicon and Intel (universal)</li><li>The app and the DMG are signed with Developer ID and notarized by Apple</li></ul></section>
          <section class="wide"><h3>Updates and verification</h3><p>This version does not update itself. When a new version is out, download it here or from All releases and replace the copy in Applications; your settings stay.</p><p>DMG SHA-256: <code class="checksum">e5bf97b8a8d334944df142a14a462996f5f737395acdcb4dbe288db3758706b6</code></p></section>
        </div>
      </article>
    </main>
  </div>

  <footer class="site-footer"><div class="site-shell footer-wrap"><span>© 2026 Localcove</span><span class="footer-links" data-language-copy="zh"><a href="/">首頁</a><a href="/privacy/">隱私權政策</a><a href="/support/">支援</a></span><span class="footer-links" data-language-copy="en" hidden><a href="/">Home</a><a href="/privacy/">Privacy Policy</a><a href="/support/">Support</a></span></div></footer>
  <img src="/jerry.png" width="1" height="1" alt="" aria-hidden="true">
</body>
</html>
HTML

cat > site/404.html <<'HTML'
<!doctype html>
<html lang="zh-Hant-TW" data-title-zh="找不到頁面｜Localcove" data-title-en="Page Not Found | Localcove">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <meta name="robots" content="noindex">
  <title>找不到頁面｜Localcove</title>
  <link rel="icon" href="/assets/icon.png">
  <link rel="stylesheet" href="/assets/style-20261205-2.css">
  <script src="/assets/site-20261104.js" defer></script>
</head>
<body>
  <header class="site-header"><div class="site-shell nav-wrap"><a class="brand" href="/"><img src="/assets/icon.png" width="38" height="38" alt=""><span>Localcove</span></a><nav class="site-nav" aria-label="主要導覽" data-language-copy="zh"><a href="/">首頁</a><a href="/download/">下載</a><a href="/privacy/">隱私權</a><a href="/support/">支援</a></nav><nav class="site-nav" aria-label="Primary navigation" data-language-copy="en" hidden><a href="/">Home</a><a href="/download/">Download</a><a href="/privacy/">Privacy</a><a href="/support/">Support</a></nav></div></header>
  <div class="language-strip"><div class="site-shell language-tabs" role="tablist" aria-label="語言 / Language"><button class="language-tab" id="language-tab-zh" type="button" role="tab" aria-controls="language-panel-zh" aria-selected="true" data-language-tab="zh">繁體中文</button><button class="language-tab" id="language-tab-en" type="button" role="tab" aria-controls="language-panel-en" aria-selected="false" tabindex="-1" data-language-tab="en">English</button></div></div>
  <div class="site-shell"><main><section class="language-card" id="language-panel-zh" role="tabpanel" aria-labelledby="language-tab-zh" data-language-panel="zh" tabindex="0"><p class="eyebrow">Error 404</p><h1 style="font-size:clamp(2.8rem,7vw,5.8rem)">找不到頁面</h1><p>這個網址不存在或已經移動。</p><p><a class="button" href="/">回到首頁</a></p></section><section class="language-card" id="language-panel-en" role="tabpanel" aria-labelledby="language-tab-en" data-language-panel="en" tabindex="0" lang="en" hidden><p class="eyebrow">Error 404</p><h1 style="font-size:clamp(2.8rem,7vw,5.8rem)"><span class="outline">Page not found</span></h1><p>This address does not exist or has moved.</p><p><a class="button" href="/">Back to home</a></p></section></main></div>
  <footer class="site-footer"><div class="site-shell">© 2026 Localcove</div></footer>
  <img src="/jerry.png" width="1" height="1" alt="" aria-hidden="true">
</body>
</html>
HTML

cat > site/_headers <<'HEADERS'
/*
  X-Content-Type-Options: nosniff
  Referrer-Policy: strict-origin-when-cross-origin
  X-Frame-Options: DENY
  Content-Security-Policy: default-src 'self'; style-src 'self'; img-src 'self'; script-src 'self'; frame-ancestors 'none'; base-uri 'none'; form-action 'none'
HEADERS

cat > site/_redirects <<'REDIRECTS'
# 隱私權政策與支援頁的別名路由；正式網址是 /privacy/ 與 /support/
/privacy-policy   /privacy/  301
/privacy-policy/  /privacy/  301
/privacy.html     /privacy/  301
/support.html     /support/  301
REDIRECTS

echo "已更新 site/ 行銷頁、下載頁、隱私權政策、支援頁、404 頁、共用樣式與圖示。"
