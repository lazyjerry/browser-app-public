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
