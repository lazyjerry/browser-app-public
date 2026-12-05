// macOS WKWebView 沒有 Document Picture-in-Picture API，這裡用 window.open 補上：
// 原生層看到標記網址就開一個右下角置頂的小視窗，回傳同源的 about:blank，網頁可以直接把元素或 iframe 放進去。見 docs/adr/0003。
(() => {
  'use strict';
  if (window.top !== window || location.protocol === 'about:' || 'documentPictureInPicture' in window) return;

  // 要跟 platform_darwin.m 的 kDocPipMarker 一致。
  const MARKER = 'about:blank#ba-docpip';
  let pipWindow = null;

  // Chrome 關閉子母畫面時會在小視窗觸發 pagehide，網頁靠它把元素搬回原頁或更新按鈕狀態。
  const close = () => {
    const win = pipWindow;
    if (!win) return;
    pipWindow = null;
    win.dispatchEvent(new PageTransitionEvent('pagehide', { persisted: false }));
    win.close();
  };
  // 原生層關閉小視窗前（使用者按關閉、網頁呼叫 close()）先呼叫這個，等它跑完才真的關。
  Object.defineProperty(window, '__baDocPipClosed', { value: close });
  // 原頁換頁或重新整理時一起關掉，跟 Chrome 一樣。
  window.addEventListener('pagehide', close);

  class DocumentPictureInPicture extends EventTarget {
    constructor() {
      super();
      this.onenter = null;
    }

    get window() {
      return pipWindow && !pipWindow.closed ? pipWindow : null;
    }

    // window.open 只在使用者手勢內放行，所以這裡不能先 await，必須同步開窗。
    requestWindow(options = {}) {
      close();
      const features = ['popup'];
      if (options.width > 0) features.push('width=' + Math.round(options.width));
      if (options.height > 0) features.push('height=' + Math.round(options.height));
      const win = window.open(MARKER, '_blank', features.join(','));
      if (!win) return Promise.reject(new DOMException('requestWindow() requires user activation', 'NotAllowedError'));
      pipWindow = win;
      // 小視窗真的拆掉時 WebKit 會再送一次 pagehide，只讓網頁收到第一次。
      let hidden = false;
      win.addEventListener('pagehide', (e) => {
        if (hidden) e.stopImmediatePropagation();
        hidden = true;
      }, true);
      const event = new Event('enter');
      Object.defineProperty(event, 'window', { value: win });
      this.dispatchEvent(event);
      if (typeof this.onenter === 'function') this.onenter(event);
      return Promise.resolve(win);
    }
  }

  Object.defineProperty(window, 'documentPictureInPicture', {
    value: new DocumentPictureInPicture(), enumerable: true, configurable: true,
  });
})();
