// ba-notify：原生層靠這行認出這份 user script，名單變動時換掉舊的。
// macOS WKWebView 的網頁通知一律被拒，這裡換成自己的 Notification，經 baNotify 訊息交給原生層發系統通知。見 docs/adr/0014。
// 結尾的權限佔位字串由 platform_darwin.go 換成各網站的權限名單（佔位字串只能出現一次）；只取自己網站那一筆，網頁讀不到其他網站。
((permissions) => {
  'use strict';
  const bridge = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.baNotify;
  // 跟瀏覽器一樣只開放安全來源（https、localhost）的主框架。
  if (!bridge || window.top !== window || !window.isSecureContext || !/^https?:$/.test(location.protocol)) return;

  let permission = permissions[location.origin] || 'default';
  // 通知 id 加上每頁不同的前綴，重新整理後點舊通知不會對到新頁面的同號通知。
  const pageKey = Math.random().toString(36).slice(2);
  let seq = 0;
  const live = new Map();

  const fire = (target, type) => {
    const event = new Event(type, { cancelable: type === 'click' });
    target.dispatchEvent(event);
    const handler = target['on' + type];
    if (typeof handler === 'function') handler.call(target, event);
  };

  class Notification extends EventTarget {
    static get permission() { return permission; }
    static get maxActions() { return 0; }

    static requestPermission(callback) {
      const result = permission !== 'default'
        ? Promise.resolve(permission)
        : bridge.postMessage({ type: 'request' }).then((r) => (permission = r), () => permission);
      if (typeof callback === 'function') result.then(callback);
      return result;
    }

    #id = pageKey + '-' + ++seq;
    #identifier = null;
    #closed = false;

    constructor(title, options = {}) {
      super();
      if (arguments.length === 0) throw new TypeError("Failed to construct 'Notification': 1 argument required, but only 0 present.");
      const fields = {
        title: String(title),
        body: String(options.body ?? ''),
        tag: String(options.tag ?? ''),
        icon: String(options.icon ?? ''),
        lang: String(options.lang ?? ''),
        dir: options.dir ?? 'auto',
        data: options.data ?? null,
        silent: options.silent ?? null,
        requireInteraction: !!options.requireInteraction,
      };
      for (const [key, value] of Object.entries(fields)) Object.defineProperty(this, key, { value, enumerable: true });
      this.onclick = this.onshow = this.onerror = this.onclose = null;

      if (permission !== 'granted') {
        setTimeout(() => fire(this, 'error'));
        return;
      }
      live.set(this.#id, this);
      bridge.postMessage({ type: 'show', id: this.#id, title: fields.title, body: fields.body, tag: fields.tag, silent: !!fields.silent })
        .then((identifier) => {
          this.#identifier = identifier;
          fire(this, 'show');
        }, () => {
          live.delete(this.#id);
          fire(this, 'error');
        });
    }

    close() {
      if (this.#closed) return;
      this.#closed = true;
      live.delete(this.#id);
      if (this.#identifier) bridge.postMessage({ type: 'close', identifier: this.#identifier }).catch(() => {});
      setTimeout(() => fire(this, 'close'));
    }
  }

  // 使用者點了通知：原生層把 APP 帶到前景後呼叫這個。
  Object.defineProperty(window, '__baNotifyEvent', {
    value: (id, type) => {
      const target = live.get(id);
      if (target && type === 'click') fire(target, 'click');
    },
  });
  Object.defineProperty(window, 'Notification', { value: Notification, writable: true, configurable: true });

  // 有些網站先用 Permissions API 查狀態，查到的要跟 Notification.permission 一致。
  const navPermissions = navigator.permissions;
  if (navPermissions && typeof navPermissions.query === 'function') {
    const query = navPermissions.query.bind(navPermissions);
    navPermissions.query = (descriptor) => {
      if (!descriptor || descriptor.name !== 'notifications') return query(descriptor);
      const status = new EventTarget();
      Object.assign(status, { name: 'notifications', state: permission === 'default' ? 'prompt' : permission, onchange: null });
      return Promise.resolve(status);
    };
  }
})(__BA_NOTIFY_PERMISSIONS__);
