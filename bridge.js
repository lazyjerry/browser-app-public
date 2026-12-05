// Windows 專用：WebView2 沒有可掛的原生導覽政策，由這段注入腳本把換頁、開新視窗與快捷鍵交給 Go。
// macOS 走 WKNavigationDelegate，不注入這段。數值與 app.go 的 NavKind、Command 一致。
(() => {
  if (window.top !== window || window.__browserAppBridge) return;
  window.__browserAppBridge = true;

  const KIND_LINK = 1, KIND_NEW_WINDOW = 2;
  const CMD = { preferences: 1, home: 2, openInBrowser: 6, togglePip: 7, pipLarger: 8, pipSmaller: 9 };
  const abs = (u) => { try { return new URL(u, location.href).href; } catch { return null; } };

  // 重新導向、JS 改網址這類攔不到的導覽，進頁面時補查白名單與黑名單，被擋下時 Go 會換成封鎖頁。
  window.__baCheck(location.href);

  // 掛在 window 的冒泡階段：SPA 路由已經 preventDefault 的點擊（站內切畫面）不攔。
  window.addEventListener('click', (e) => {
    if (e.defaultPrevented || e.button !== 0 || e.altKey) return;
    const a = e.composedPath().find((n) => n instanceof HTMLAnchorElement && n.hasAttribute('href'));
    if (!a || a.hasAttribute('download')) return;
    const raw = a.getAttribute('href');
    if (/^\s*javascript:/i.test(raw) || raw.startsWith('#')) return;
    const href = abs(a.href);
    if (!href) return;
    const t = (a.target || '').toLowerCase();
    const newWindow = (t && t !== '_self' && t !== '_top' && t !== '_parent') || e.ctrlKey || e.shiftKey || e.metaKey;
    e.preventDefault();
    window.__baDecide(href, location.href, newWindow ? KIND_NEW_WINDOW : KIND_LINK).then((cancel) => {
      if (!cancel) location.href = href;
    });
  });

  // window.open 一律交給預設瀏覽器；about:blank 這類先開空視窗再寫入的用法維持原狀。
  const nativeOpen = window.open;
  window.open = function (u, ...rest) {
    const href = u ? abs(String(u)) : null;
    if (!href || href === 'about:blank') return nativeOpen.call(window, u, ...rest);
    window.__baDecide(href, location.href, KIND_NEW_WINDOW);
    return null;
  };

  window.addEventListener('keydown', (e) => {
    let cmd = 0;
    if (e.ctrlKey && !e.shiftKey && e.key === ',') cmd = CMD.preferences;
    else if (e.ctrlKey && e.shiftKey && e.code === 'KeyP') cmd = CMD.togglePip;
    else if (e.ctrlKey && e.shiftKey && e.code === 'KeyO') cmd = CMD.openInBrowser;
    else if (e.ctrlKey && e.altKey && e.code === 'Equal') cmd = CMD.pipLarger;
    else if (e.ctrlKey && e.altKey && e.code === 'Minus') cmd = CMD.pipSmaller;
    else if (e.altKey && e.key === 'Home') cmd = CMD.home;
    if (!cmd) return;
    e.preventDefault();
    e.stopPropagation();
    window.__baCommand(cmd, location.href);
  }, true);
})();
