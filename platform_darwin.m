//go:build darwin

// 非 ARC：全域物件手動 retain，生命週期等同 APP。
#import <Cocoa/Cocoa.h>
#import <WebKit/WebKit.h>
#import <UserNotifications/UserNotifications.h>
#include <stdlib.h>
#include <string.h>
#include "platform_darwin.h"
#include "_cgo_export.h"

// 與 app.go 的 NavKind、Command 數值一致。
enum { kNavOther = 0, kNavLink = 1, kNavNewWindow = 2, kNavFrame = 3 };
enum { kCmdPreferences = 1, kCmdHome, kCmdReload, kCmdBack, kCmdForward, kCmdOpenInBrowser, kCmdTogglePip, kCmdPipLarger, kCmdPipSmaller, kCmdToggleOnTop };

static NSWindow *gWindow;
static WKWebView *gWebView;
static NSString *gAppName;
static NSMenuItem *gPipItem;
static BOOL gFloating;
static NSRect gSavedFrame;
static NSWindowLevel gSavedLevel;
static NSWindowCollectionBehavior gSavedBehavior;

// 視窗置頂（偏好設定）。子母畫面期間 gSavedLevel 會跟著這個值，離開時還原成置頂或一般層級。
static BOOL gOnTop;
static NSMenuItem *gOnTopItem;

// Document PiP 小視窗，一次只開一個。要跟 docpip.js 的 MARKER 一致。
static NSString *const kDocPipMarker = @"about:blank#ba-docpip";
static NSPanel *gDocPipPanel;
static WKWebView *gDocPipView;
static BOOL gDocPipClosing;
static WKWebView *openDocPip(WKWebViewConfiguration *configuration, WKWindowFeatures *features);
static void closeDocPip(void);

// 網頁通知（見 docs/adr/0014）：各網站的權限由 Go 交過來，notify.js 經 baNotify 訊息要求權限、發通知。
typedef void (^BANotifyReply)(id reply, NSString *errorMessage);
static NSString *const kNotifyScriptMarker = @"// ba-notify";
static NSDictionary *gNotifyPerms;
// 同時只跳一個詢問；等待期間同一個網站再要求，就排在 gNotifyPromptReplies 一起回覆。
static NSString *gNotifyPromptOrigin;
static NSMutableArray *gNotifyPromptReplies;
static BOOL notifyAvailable(void);
static NSString *notifyOrigin(WKFrameInfo *frame);
static void requestNotifyPermission(NSString *origin, BANotifyReply reply);
static void showNotification(NSString *origin, NSDictionary *body, BANotifyReply reply);
static void closeNotification(NSString *origin, NSDictionary *body, BANotifyReply reply);

static char *dupString(NSString *s) {
	if (s == nil) return NULL;
	return strdup([s UTF8String]);
}

static void openExternal(NSURL *url) {
	if (url == nil) return;
	[[NSWorkspace sharedWorkspace] openURL:url];
}

// ---- 導覽與 UI delegate ----

@interface BADelegate : NSObject <WKNavigationDelegate, WKUIDelegate, NSWindowDelegate, WKScriptMessageHandlerWithReply, UNUserNotificationCenterDelegate>
@end

@implementation BADelegate

- (void)webView:(WKWebView *)webView decidePolicyForNavigationAction:(WKNavigationAction *)action decisionHandler:(void (^)(WKNavigationActionPolicy))decisionHandler {
	NSURL *url = action.request.URL;
	int kind;
	if (action.targetFrame == nil) {
		kind = kNavNewWindow;
	} else if (!action.targetFrame.isMainFrame) {
		// iframe 內的導覽只套白名單與黑名單，由 Go 決定要不要取消。
		kind = kNavFrame;
	} else {
		kind = action.navigationType == WKNavigationTypeLinkActivated ? kNavLink : kNavOther;
	}
	// 按住 ⌘ 點連結等同開新分頁。
	if (kind == kNavLink && (action.modifierFlags & NSEventModifierFlagCommand)) kind = kNavNewWindow;
	// Document PiP 小視窗是原頁的一部分：自己的換頁比照 iframe 只套名單，被擋下時不能把主視窗換成封鎖頁。
	if (webView == gDocPipView && kind == kNavOther) kind = kNavFrame;
	char *target = dupString(url.absoluteString);
	char *current = dupString(webView.URL.absoluteString);
	int cancel = goDecideNavigation(target ? target : "", current ? current : "", kind);
	free(target);
	free(current);
	decisionHandler(cancel ? WKNavigationActionPolicyCancel : WKNavigationActionPolicyAllow);
}

// 回應是 WebKit 顯示不了的類型（附件下載、zip…）時，交給預設瀏覽器去下載。
// 只有主視窗的主框架才交出去：iframe 或小視窗裡的下載不是使用者換頁，交出去會讓網頁不經點擊就叫出預設瀏覽器。
- (void)webView:(WKWebView *)webView decidePolicyForNavigationResponse:(WKNavigationResponse *)response decisionHandler:(void (^)(WKNavigationResponsePolicy))decisionHandler {
	if (!response.canShowMIMEType) {
		NSURL *url = response.response.URL;
		NSString *scheme = url.scheme.lowercaseString;
		BOOL web = [scheme isEqualToString:@"http"] || [scheme isEqualToString:@"https"];
		if (web && response.forMainFrame && webView == gWebView) openExternal(url);
		decisionHandler(WKNavigationResponsePolicyCancel);
		return;
	}
	decisionHandler(WKNavigationResponsePolicyAllow);
}

- (void)webView:(WKWebView *)webView didFailProvisionalNavigation:(WKNavigation *)navigation withError:(NSError *)error {
	// Document PiP 小視窗共用這個 delegate；它載入失敗不能把主視窗換成離線頁。
	if (webView != gWebView) return;
	// -999 是被新導覽打斷；WebKitErrorDomain 102 是政策取消（例如交給預設瀏覽器），都不是真的連不上。
	if ([error.domain isEqualToString:NSURLErrorDomain] && error.code == NSURLErrorCancelled) return;
	if ([error.domain isEqualToString:@"WebKitErrorDomain"]) return;
	NSString *failed = error.userInfo[NSURLErrorFailingURLStringErrorKey];
	if (failed == nil) failed = [error.userInfo[NSURLErrorFailingURLErrorKey] absoluteString];
	char *s = dupString(failed);
	goLoadFailed(s ? s : "");
	free(s);
}

// WebContent 程序被系統回收（記憶體壓力）時畫面會變白，直接重新載入。
- (void)webViewWebContentProcessDidTerminate:(WKWebView *)webView {
	// 小視窗的內容是原頁放進去的，重新載入只會剩空白頁，直接關掉。
	if (webView == gDocPipView) {
		closeDocPip();
		return;
	}
	[webView reload];
}

// window.open()：ba_setup 關了 javaScriptCanOpenWindowsAutomatically，只有使用者手勢內的呼叫會走到這裡。
- (WKWebView *)webView:(WKWebView *)webView createWebViewWithConfiguration:(WKWebViewConfiguration *)configuration forNavigationAction:(WKNavigationAction *)action windowFeatures:(WKWindowFeatures *)windowFeatures {
	NSURL *url = action.request.URL;
	// WebKit 交過來的網址會把 # 編碼成 %23，解碼後再比對。
	if (webView == gWebView && [url.absoluteString.stringByRemovingPercentEncoding isEqualToString:kDocPipMarker]) return openDocPip(configuration, windowFeatures);
	if (url != nil && url.absoluteString.length > 0 && ![url.absoluteString isEqualToString:@"about:blank"]) {
		char *target = dupString(url.absoluteString);
		char *current = dupString(webView.URL.absoluteString);
		goDecideNavigation(target, current ? current : "", kNavNewWindow);
		free(target);
		free(current);
	}
	return nil;
}

- (void)webView:(WKWebView *)webView runJavaScriptAlertPanelWithMessage:(NSString *)message initiatedByFrame:(WKFrameInfo *)frame completionHandler:(void (^)(void))completionHandler {
	NSAlert *alert = [[[NSAlert alloc] init] autorelease];
	alert.messageText = webView.title.length ? webView.title : gAppName;
	alert.informativeText = message;
	[alert addButtonWithTitle:@"好"];
	[alert runModal];
	completionHandler();
}

- (void)webView:(WKWebView *)webView runJavaScriptConfirmPanelWithMessage:(NSString *)message initiatedByFrame:(WKFrameInfo *)frame completionHandler:(void (^)(BOOL))completionHandler {
	NSAlert *alert = [[[NSAlert alloc] init] autorelease];
	alert.messageText = webView.title.length ? webView.title : gAppName;
	alert.informativeText = message;
	[alert addButtonWithTitle:@"確定"];
	[alert addButtonWithTitle:@"取消"];
	completionHandler([alert runModal] == NSAlertFirstButtonReturn);
}

- (void)webView:(WKWebView *)webView runJavaScriptTextInputPanelWithPrompt:(NSString *)prompt defaultText:(NSString *)defaultText initiatedByFrame:(WKFrameInfo *)frame completionHandler:(void (^)(NSString *))completionHandler {
	NSAlert *alert = [[[NSAlert alloc] init] autorelease];
	alert.messageText = webView.title.length ? webView.title : gAppName;
	alert.informativeText = prompt;
	NSTextField *field = [[[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, 280, 24)] autorelease];
	field.stringValue = defaultText ?: @"";
	alert.accessoryView = field;
	[alert addButtonWithTitle:@"確定"];
	[alert addButtonWithTitle:@"取消"];
	completionHandler([alert runModal] == NSAlertFirstButtonReturn ? field.stringValue : nil);
}

// <input type=file>：webview_go 原本的 UI delegate 會被換掉，這裡重做檔案選擇。
- (void)webView:(WKWebView *)webView runOpenPanelWithParameters:(WKOpenPanelParameters *)parameters initiatedByFrame:(WKFrameInfo *)frame completionHandler:(void (^)(NSArray<NSURL *> *))completionHandler {
	NSOpenPanel *panel = [NSOpenPanel openPanel];
	panel.canChooseFiles = YES;
	panel.canChooseDirectories = parameters.allowsDirectories;
	panel.allowsMultipleSelection = parameters.allowsMultipleSelection;
	completionHandler([panel runModal] == NSModalResponseOK ? panel.URLs : nil);
}

- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
	if ([keyPath isEqualToString:@"title"]) {
		NSString *title = gWebView.title;
		gWindow.title = title.length ? title : gAppName;
	}
}

- (void)menuCommand:(NSMenuItem *)item {
	goMenuCommand((int)item.tag);
}

// 用不到的指令停用，不留按了沒反應的選單項目：放大縮小只在子母畫面中有效，上一頁／下一頁看瀏覽紀錄。
- (BOOL)validateMenuItem:(NSMenuItem *)item {
	if (item.action != @selector(menuCommand:)) return YES;
	switch (item.tag) {
	case kCmdPipLarger:
	case kCmdPipSmaller:
		return gFloating;
	case kCmdBack:
		return gWebView.canGoBack;
	case kCmdForward:
		return gWebView.canGoForward;
	}
	return YES;
}

- (void)appWillTerminate:(NSNotification *)note {
	// 先讓 Go 端記下子母畫面目前的大小，還原尺寸後就量不到了。
	goWillTerminate();
	// 在子母畫面中結束時，先還原尺寸，讓自動儲存的視窗位置是正常大小。
	// 滿版模式沒開自動儲存（ba_startup_window），這時不存，免得把滿版大小當成上次的一般視窗大小。
	if (gFloating) {
		[gWindow setFrame:gSavedFrame display:NO];
		if (gWindow.frameAutosaveName.length) [gWindow saveFrameUsingName:gAppName];
	}
}

// 網頁對 Document PiP 小視窗呼叫 window.close()。
- (void)webViewDidClose:(WKWebView *)webView {
	if (webView == gDocPipView) closeDocPip();
}

// 使用者按小視窗的關閉鈕：先通知原頁，等它處理完 pagehide 再由 closeDocPip 關掉。
- (BOOL)windowShouldClose:(NSWindow *)sender {
	if (sender != gDocPipPanel) return YES;
	closeDocPip();
	return NO;
}

// 關掉主視窗就結束 APP，走正常的 terminate 流程，appWillTerminate 才會存子母畫面大小與視窗位置。
- (void)windowWillClose:(NSNotification *)note {
	if (note.object == gWindow) [NSApp terminate:nil];
}

// notify.js 送來的要求。網站來源一律用 WebKit 給的 frameInfo，不信任網頁自己帶的值。
- (void)userContentController:(WKUserContentController *)controller didReceiveScriptMessage:(WKScriptMessage *)message replyHandler:(BANotifyReply)replyHandler {
	NSString *origin = message.webView == gWebView ? notifyOrigin(message.frameInfo) : nil;
	NSDictionary *body = [message.body isKindOfClass:[NSDictionary class]] ? message.body : nil;
	if (origin == nil || body == nil || !notifyAvailable()) {
		replyHandler(nil, @"not allowed");
		return;
	}
	NSString *type = body[@"type"];
	if ([type isEqual:@"request"]) requestNotifyPermission(origin, replyHandler);
	else if ([type isEqual:@"show"]) showNotification(origin, body, replyHandler);
	else if ([type isEqual:@"close"]) closeNotification(origin, body, replyHandler);
	else replyHandler(nil, @"unknown type");
}

// APP 在前景時系統預設不顯示通知；網頁通知不管 APP 在不在前景都要看得到，跟 Chrome 一樣。
- (void)userNotificationCenter:(UNUserNotificationCenter *)center willPresentNotification:(UNNotification *)notification withCompletionHandler:(void (^)(UNNotificationPresentationOptions))completionHandler {
	completionHandler(UNNotificationPresentationOptionBanner | UNNotificationPresentationOptionList | UNNotificationPresentationOptionSound);
}

// 點通知：把 APP 帶到前景；發通知的頁面還在的話，觸發網頁的 click 事件。
- (void)userNotificationCenter:(UNUserNotificationCenter *)center didReceiveNotificationResponse:(UNNotificationResponse *)response withCompletionHandler:(void (^)(void))completionHandler {
	NSString *nid = response.notification.request.content.userInfo[@"id"];
	BOOL clicked = [response.actionIdentifier isEqualToString:UNNotificationDefaultActionIdentifier];
	dispatch_async(dispatch_get_main_queue(), ^{
		if (clicked) {
			[NSApp activateIgnoringOtherApps:YES];
			if (gWindow.miniaturized) [gWindow deminiaturize:nil];
			[gWindow makeKeyAndOrderFront:nil];
			if ([nid isKindOfClass:[NSString class]] && nid.length) {
				NSData *json = [NSJSONSerialization dataWithJSONObject:nid options:NSJSONWritingFragmentsAllowed error:nil];
				NSString *arg = [[[NSString alloc] initWithData:json encoding:NSUTF8StringEncoding] autorelease];
				[gWebView evaluateJavaScript:[NSString stringWithFormat:@"window.__baNotifyEvent && window.__baNotifyEvent(%@, 'click')", arg] completionHandler:nil];
			}
		}
		completionHandler();
	});
}

@end

static BADelegate *gDelegate;

// ---- Document PiP ----

static const CGFloat kPipMargin = 16;

static void finishDocPip(void) {
	if (gDocPipPanel == nil) return;
	NSPanel *panel = gDocPipPanel;
	WKWebView *view = gDocPipView;
	gDocPipPanel = nil;
	gDocPipView = nil;
	gDocPipClosing = NO;
	panel.delegate = nil;
	view.navigationDelegate = nil;
	view.UIDelegate = nil;
	[panel close];
	[view release];
	[panel release];
}

// 原頁收到小視窗的 pagehide（docpip.js 的 __baDocPipClosed）之後才真的關，網頁才來得及把元素搬回去。
static void closeDocPip(void) {
	if (gDocPipPanel == nil || gDocPipClosing) return;
	gDocPipClosing = YES;
	NSPanel *panel = gDocPipPanel;
	[gWebView evaluateJavaScript:@"window.__baDocPipClosed && window.__baDocPipClosed()" completionHandler:^(id result, NSError *error) {
		// 等待期間網頁可能已經開了新的小視窗，那個不能關。
		if (gDocPipPanel == panel) finishDocPip();
	}];
}

// 網頁的 documentPictureInPicture.requestWindow() 帶標記網址呼叫 window.open（見 docpip.js），這裡開一個右下角置頂的小視窗。
// 回傳的 WKWebView 必須用 WebKit 給的 configuration 建立，原頁才拿得到同源、可直接操作的 about:blank 文件。
static WKWebView *openDocPip(WKWebViewConfiguration *configuration, WKWindowFeatures *features) {
	finishDocPip();
	NSRect area = (gWindow.screen ?: [NSScreen mainScreen]).visibleFrame;
	CGFloat width = features.width ? features.width.doubleValue : 480;
	CGFloat height = features.height ? features.height.doubleValue : 320;
	width = MAX(MIN(width, NSWidth(area) - 2 * kPipMargin), 160);
	height = MAX(MIN(height, NSHeight(area) - 2 * kPipMargin), 90);

	NSWindowStyleMask style = NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskResizable | NSWindowStyleMaskUtilityWindow;
	NSPanel *panel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, width, height) styleMask:style backing:NSBackingStoreBuffered defer:NO];
	NSRect frame = panel.frame;
	frame.origin.x = NSMaxX(area) - NSWidth(frame) - kPipMargin;
	frame.origin.y = NSMinY(area) + kPipMargin;
	[panel setFrame:frame display:NO];
	panel.releasedWhenClosed = NO;
	// NSPanel 預設在 APP 失去焦點時隱藏，子母畫面就是要在切到別的 APP 時繼續看得到。
	panel.hidesOnDeactivate = NO;
	panel.level = NSFloatingWindowLevel;
	panel.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces | NSWindowCollectionBehaviorFullScreenAuxiliary;
	panel.contentMinSize = NSMakeSize(160, 90);
	panel.title = gWebView.title.length ? gWebView.title : gAppName;
	panel.delegate = gDelegate;

	WKWebView *view = [[WKWebView alloc] initWithFrame:panel.contentView.bounds configuration:configuration];
	view.navigationDelegate = gDelegate;
	view.UIDelegate = gDelegate;
	panel.contentView = view;
	gDocPipPanel = panel;
	gDocPipView = view;
	[panel orderFront:nil];
	return view;
}

// ---- 網頁通知 ----

// UNUserNotificationCenter 只能在 .app 裡用，直接執行 go build 出來的執行檔會丟例外。
static BOOL notifyAvailable(void) {
	return NSBundle.mainBundle.bundleIdentifier != nil;
}

// 只接受主框架、安全來源（https，或 http 的 localhost）。回傳格式跟網頁的 location.origin 相同，預設埠不寫。
static NSString *notifyOrigin(WKFrameInfo *frame) {
	if (!frame.isMainFrame) return nil;
	WKSecurityOrigin *o = frame.securityOrigin;
	NSString *scheme = o.protocol.lowercaseString;
	NSString *host = o.host.lowercaseString;
	if (host.length == 0) return nil;
	BOOL local = [host isEqualToString:@"localhost"] || [host hasSuffix:@".localhost"] || [host isEqualToString:@"127.0.0.1"];
	if (!([scheme isEqualToString:@"https"] || ([scheme isEqualToString:@"http"] && local))) return nil;
	if (o.port == 0) return [NSString stringWithFormat:@"%@://%@", scheme, host];
	return [NSString stringWithFormat:@"%@://%@:%ld", scheme, host, (long)o.port];
}

static NSString *originHost(NSString *origin) {
	NSRange r = [origin rangeOfString:@"://"];
	return r.location == NSNotFound ? origin : [origin substringFromIndex:NSMaxRange(r)];
}

static NSString *stringField(NSDictionary *body, NSString *key) {
	id value = body[key];
	return [value isKindOfClass:[NSString class]] ? value : @"";
}

// result 是 granted、denied 或 default（沒有決定，不記錄，下次再問）。
static void finishNotifyPrompt(NSString *result) {
	NSString *origin = gNotifyPromptOrigin;
	NSArray *replies = gNotifyPromptReplies;
	gNotifyPromptOrigin = nil;
	gNotifyPromptReplies = nil;
	if (![result isEqualToString:@"default"]) {
		// Go 存檔後會再交回完整名單；先自己記上，網頁拿到 granted 立刻發通知時才不會被擋。
		NSMutableDictionary *perms = [NSMutableDictionary dictionaryWithDictionary:gNotifyPerms ?: @{}];
		perms[origin] = result;
		[gNotifyPerms release];
		gNotifyPerms = [perms copy];
		char *s = dupString(origin);
		goNotifyDecided(s, [result isEqualToString:@"granted"]);
		free(s);
	}
	for (BANotifyReply reply in replies) reply(result, nil);
	[origin release];
	[replies release];
}

// 網站第一次要求權限時先在 APP 裡問使用者；允許後再向 macOS 要 APP 的通知授權（第一次會跳系統詢問）。
static void requestNotifyPermission(NSString *origin, BANotifyReply reply) {
	NSString *saved = gNotifyPerms[origin];
	if (saved != nil) {
		reply(saved, nil);
		return;
	}
	if (gNotifyPromptOrigin != nil) {
		// 別的網站（原頁已換頁）不排隊，直接回 default。
		if ([gNotifyPromptOrigin isEqualToString:origin]) [gNotifyPromptReplies addObject:[[reply copy] autorelease]];
		else reply(@"default", nil);
		return;
	}
	gNotifyPromptOrigin = [origin copy];
	gNotifyPromptReplies = [[NSMutableArray alloc] initWithObjects:[[reply copy] autorelease], nil];
	NSAlert *alert = [[[NSAlert alloc] init] autorelease];
	alert.messageText = [NSString stringWithFormat:@"「%@」想要傳送通知", originHost(origin)];
	alert.informativeText = @"允許後，這個網站的通知會顯示在 macOS 通知中心。之後可在偏好設定移除。";
	[alert addButtonWithTitle:@"允許"];
	[alert addButtonWithTitle:@"不允許"];
	[alert beginSheetModalForWindow:gWindow completionHandler:^(NSModalResponse response) {
		if (response != NSAlertFirstButtonReturn) {
			finishNotifyPrompt(@"denied");
			return;
		}
		[UNUserNotificationCenter.currentNotificationCenter requestAuthorizationWithOptions:UNAuthorizationOptionAlert | UNAuthorizationOptionSound completionHandler:^(BOOL granted, NSError *error) {
			dispatch_async(dispatch_get_main_queue(), ^{
				if (!granted) {
					NSAlert *off = [[[NSAlert alloc] init] autorelease];
					off.messageText = [NSString stringWithFormat:@"%@ 的系統通知已關閉", gAppName];
					off.informativeText = @"請到「系統設定 › 通知」開啟後，再讓網站重新要求一次。";
					[off runModal];
				}
				finishNotifyPrompt(granted ? @"granted" : @"default");
			});
		}];
	}];
}

// 識別碼以網站來源開頭，close 時用來確認只能關自己網站的通知；同一個 tag 會取代前一則，跟瀏覽器一樣。
static void showNotification(NSString *origin, NSDictionary *body, BANotifyReply reply) {
	if (![gNotifyPerms[origin] isEqualToString:@"granted"]) {
		reply(nil, @"permission denied");
		return;
	}
	NSString *tag = stringField(body, @"tag");
	NSString *suffix = tag.length ? [@"\ntag:" stringByAppendingString:tag] : [@"\nid:" stringByAppendingString:NSUUID.UUID.UUIDString];
	NSString *identifier = [origin stringByAppendingString:suffix];
	UNMutableNotificationContent *content = [[[UNMutableNotificationContent alloc] init] autorelease];
	content.title = stringField(body, @"title");
	content.subtitle = originHost(origin);
	content.body = stringField(body, @"body");
	id silent = body[@"silent"];
	if (!([silent isKindOfClass:[NSNumber class]] && [silent boolValue])) content.sound = UNNotificationSound.defaultSound;
	content.threadIdentifier = origin;
	content.userInfo = @{@"origin": origin, @"id": stringField(body, @"id")};
	UNNotificationRequest *request = [UNNotificationRequest requestWithIdentifier:identifier content:content trigger:nil];
	[UNUserNotificationCenter.currentNotificationCenter addNotificationRequest:request withCompletionHandler:^(NSError *error) {
		dispatch_async(dispatch_get_main_queue(), ^{
			if (error) reply(nil, error.localizedDescription);
			else reply(identifier, nil);
		});
	}];
}

static void closeNotification(NSString *origin, NSDictionary *body, BANotifyReply reply) {
	NSString *identifier = stringField(body, @"identifier");
	if ([identifier hasPrefix:[origin stringByAppendingString:@"\n"]]) {
		UNUserNotificationCenter *center = UNUserNotificationCenter.currentNotificationCenter;
		[center removeDeliveredNotificationsWithIdentifiers:@[identifier]];
		[center removePendingNotificationRequestsWithIdentifiers:@[identifier]];
	}
	reply(nil, nil);
}

// ---- 選單 ----

static NSMenuItem *addItem(NSMenu *menu, NSString *title, SEL action, NSString *key, NSEventModifierFlags mods, id target, NSInteger tag) {
	NSMenuItem *item = [[[NSMenuItem alloc] initWithTitle:title action:action keyEquivalent:key] autorelease];
	item.keyEquivalentModifierMask = mods;
	item.target = target;
	item.tag = tag;
	[menu addItem:item];
	return item;
}

static NSMenuItem *addCommand(NSMenu *menu, NSString *title, NSString *key, NSEventModifierFlags mods, NSInteger cmd) {
	return addItem(menu, title, @selector(menuCommand:), key, mods, gDelegate, cmd);
}

static NSMenu *addSubmenu(NSMenu *bar, NSString *title) {
	NSMenuItem *holder = [[[NSMenuItem alloc] initWithTitle:title action:nil keyEquivalent:@""] autorelease];
	NSMenu *menu = [[[NSMenu alloc] initWithTitle:title] autorelease];
	holder.submenu = menu;
	[bar addItem:holder];
	return menu;
}

// 沒有「編輯」選單時 WKWebView 收不到 ⌘C／⌘V，所以標準項目一定要有。
static void buildMenu(void) {
	const NSEventModifierFlags cmd = NSEventModifierFlagCommand;
	const NSEventModifierFlags cmdShift = NSEventModifierFlagCommand | NSEventModifierFlagShift;
	NSMenu *bar = [[[NSMenu alloc] init] autorelease];

	NSMenu *app = addSubmenu(bar, gAppName);
	addItem(app, [@"關於 " stringByAppendingString:gAppName], @selector(orderFrontStandardAboutPanel:), @"", 0, nil, 0);
	[app addItem:[NSMenuItem separatorItem]];
	addCommand(app, @"偏好設定…", @",", cmd, kCmdPreferences);
	[app addItem:[NSMenuItem separatorItem]];
	addItem(app, [@"隱藏 " stringByAppendingString:gAppName], @selector(hide:), @"h", cmd, nil, 0);
	addItem(app, @"隱藏其他", @selector(hideOtherApplications:), @"h", cmd | NSEventModifierFlagOption, nil, 0);
	addItem(app, @"全部顯示", @selector(unhideAllApplications:), @"", 0, nil, 0);
	[app addItem:[NSMenuItem separatorItem]];
	addItem(app, [@"結束 " stringByAppendingString:gAppName], @selector(terminate:), @"q", cmd, nil, 0);

	// 關掉主視窗等於結束 APP（windowWillClose）；Document PiP 小視窗在前景時只關小視窗。
	NSMenu *file = addSubmenu(bar, @"檔案");
	addItem(file, @"關閉視窗", @selector(performClose:), @"w", cmd, nil, 0);

	NSMenu *edit = addSubmenu(bar, @"編輯");
	addItem(edit, @"還原", @selector(undo:), @"z", cmd, nil, 0);
	addItem(edit, @"重做", @selector(redo:), @"z", cmdShift, nil, 0);
	[edit addItem:[NSMenuItem separatorItem]];
	addItem(edit, @"剪下", @selector(cut:), @"x", cmd, nil, 0);
	addItem(edit, @"拷貝", @selector(copy:), @"c", cmd, nil, 0);
	addItem(edit, @"貼上", @selector(paste:), @"v", cmd, nil, 0);
	addItem(edit, @"全選", @selector(selectAll:), @"a", cmd, nil, 0);

	NSMenu *view = addSubmenu(bar, @"顯示");
	addCommand(view, @"重新載入", @"r", cmd, kCmdReload);
	addCommand(view, @"回首頁", @"h", cmdShift, kCmdHome);
	addCommand(view, @"上一頁", @"[", cmd, kCmdBack);
	addCommand(view, @"下一頁", @"]", cmd, kCmdForward);
	[view addItem:[NSMenuItem separatorItem]];
	addCommand(view, @"在預設瀏覽器開啟目前頁面", @"o", cmdShift, kCmdOpenInBrowser);
	gPipItem = [addCommand(view, @"子母畫面模式", @"p", cmdShift, kCmdTogglePip) retain];
	addCommand(view, @"放大子母畫面", @"=", cmd | NSEventModifierFlagOption, kCmdPipLarger);
	addCommand(view, @"縮小子母畫面", @"-", cmd | NSEventModifierFlagOption, kCmdPipSmaller);
	[view addItem:[NSMenuItem separatorItem]];
	addItem(view, @"進入全螢幕", @selector(toggleFullScreen:), @"f", cmd | NSEventModifierFlagControl, nil, 0);

	NSMenu *window = addSubmenu(bar, @"視窗");
	addItem(window, @"縮到最小", @selector(performMiniaturize:), @"m", cmd, nil, 0);
	addItem(window, @"縮放", @selector(performZoom:), @"", 0, nil, 0);
	[window addItem:[NSMenuItem separatorItem]];
	gOnTopItem = [addCommand(window, @"視窗置頂", @"", 0, kCmdToggleOnTop) retain];
	gOnTopItem.state = gOnTop ? NSControlStateValueOn : NSControlStateValueOff;
	[NSApp setWindowsMenu:window];

	[NSApp setMainMenu:bar];
}

// ---- 對 Go 公開的函式 ----

// ba_create 建好視窗與 WKWebView 之後呼叫，接上 delegate、選單與通知。
void ba_setup(void) {
	if (gWebView == nil) return;
	gDelegate = [[BADelegate alloc] init];
	gWindow.delegate = gDelegate;

	// WKWebView 的 delegate 是 weak，物件由 gDelegate 全域持有。
	gWebView.navigationDelegate = gDelegate;
	gWebView.UIDelegate = gDelegate;
	gWebView.allowsBackForwardNavigationGestures = YES;
	// 沒有使用者手勢的 window.open 不放行，否則網頁可以一直叫出預設瀏覽器的分頁。
	gWebView.configuration.preferences.javaScriptCanOpenWindowsAutomatically = NO;
	[gWebView addObserver:gDelegate forKeyPath:@"title" options:NSKeyValueObservingOptionNew context:NULL];
	// 網頁通知：notify.js 由 ba_set_notifications 注入，要求權限與發通知走 baNotify 訊息。
	[gWebView.configuration.userContentController addScriptMessageHandlerWithReply:gDelegate contentWorld:WKContentWorld.pageWorld name:@"baNotify"];
	if (notifyAvailable()) UNUserNotificationCenter.currentNotificationCenter.delegate = gDelegate;

	gWindow.collectionBehavior |= NSWindowCollectionBehaviorFullScreenPrimary;
	gWindow.minSize = NSMakeSize(240, 160);

	buildMenu();
	[[NSNotificationCenter defaultCenter] addObserver:gDelegate selector:@selector(appWillTerminate:) name:NSApplicationWillTerminateNotification object:nil];
}

// ---- 視窗與 WKWebView（自建，取代 webview_go，見 docs/adr/0015）----

static BOOL gUnbundled;

// debug 驗收掛鉤的 Bind：網頁呼叫 window.<name>(...) → baBind 訊息 → Go 的 goBindCall。
@interface BABindHandler : NSObject <WKScriptMessageHandler>
@end

@implementation BABindHandler
- (void)userContentController:(WKUserContentController *)controller didReceiveScriptMessage:(WKScriptMessage *)message {
	if (![message.body isKindOfClass:[NSString class]]) return;
	goBindCall((char *)[(NSString *)message.body UTF8String]);
}
@end

static BABindHandler *gBindHandler;

// 只用公開 API 建立視窗與 WKWebView；不設任何私有偏好設定。
void ba_create(int debug, const char *app_name, int width, int height) {
	NSApplication *app = [NSApplication sharedApplication];
	// 沒包成 .app 直接執行時，預設不會出現在 Dock，也拿不到焦點。
	gUnbundled = ![[NSBundle mainBundle].bundlePath hasSuffix:@".app"];
	if (gUnbundled) app.activationPolicy = NSApplicationActivationPolicyRegular;
	gAppName = [[NSString stringWithUTF8String:app_name] retain];

	WKWebViewConfiguration *config = [[[WKWebViewConfiguration alloc] init] autorelease];
	// 網頁元素全螢幕（例如影片播放器的全螢幕鈕），macOS 12.3 起的公開 API。
	config.preferences.elementFullscreenEnabled = YES;
	gWebView = [[WKWebView alloc] initWithFrame:NSMakeRect(0, 0, width, height) configuration:config];
	if (debug) {
		if (@available(macOS 13.3, *)) gWebView.inspectable = YES;
	}

	NSWindowStyleMask style = NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskResizable;
	gWindow = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, width, height) styleMask:style backing:NSBackingStoreBuffered defer:NO];
	gWindow.releasedWhenClosed = NO;
	gWindow.title = gAppName;
	gWindow.contentView = gWebView;
	[gWindow center];
}

// 套用開啟時的視窗大小後才顯示，避免先閃一下預設大小。NSApp terminate 會直接結束程序，不會回到 Go。
void ba_run(void) {
	[gWindow makeKeyAndOrderFront:nil];
	if (gUnbundled) [NSApp activateIgnoringOtherApps:YES];
	[NSApp run];
}

void ba_terminate(void) {
	dispatch_async(dispatch_get_main_queue(), ^{ [NSApp terminate:nil]; });
}

void ba_dispatch(uintptr_t handle) {
	dispatch_async(dispatch_get_main_queue(), ^{ goDispatch(handle); });
}

void ba_navigate(const char *url) {
	NSURL *u = [NSURL URLWithString:[NSString stringWithUTF8String:url]];
	if (u != nil) [gWebView loadRequest:[NSURLRequest requestWithURL:u]];
}

// 每個頁面的主框架在文件開始時執行。
void ba_add_user_script(const char *js) {
	WKUserScript *s = [[[WKUserScript alloc] initWithSource:[NSString stringWithUTF8String:js] injectionTime:WKUserScriptInjectionTimeAtDocumentStart forMainFrameOnly:YES] autorelease];
	[gWebView.configuration.userContentController addUserScript:s];
}

void ba_eval(const char *js) {
	[gWebView evaluateJavaScript:[NSString stringWithUTF8String:js] completionHandler:nil];
}

void ba_bind_enable(void) {
	if (gBindHandler != nil) return;
	gBindHandler = [[BABindHandler alloc] init];
	[gWebView.configuration.userContentController addScriptMessageHandler:gBindHandler name:@"baBind"];
}

void ba_startup_window(int maximized) {
	if (gWindow == nil) return;
	if (maximized) {
		// 不用原生全螢幕：全螢幕時無法切換子母畫面，也會把選單列藏起來。
		[gWindow setFrame:(gWindow.screen ?: [NSScreen mainScreen]).visibleFrame display:YES];
		return;
	}
	// 有存過位置就還原，沒有就維持 ba_create 置中的預設。只有一般視窗模式才自動儲存，滿版不會蓋掉上次的一般大小。
	[gWindow setFrameUsingName:gAppName];
	gWindow.frameAutosaveName = gAppName;
}

void ba_open_external(const char *url) {
	openExternal([NSURL URLWithString:[NSString stringWithUTF8String:url]]);
}

char *ba_current_url(void) {
	return dupString(gWebView.URL.absoluteString);
}

void ba_reload(void) { [gWebView reload]; }
void ba_go_back(void) { [gWebView goBack]; }
void ba_go_forward(void) { [gWebView goForward]; }

// 子母畫面：縮到畫面右下角、浮在其他視窗上、跟著切換桌面空間；全螢幕時不切換。
int ba_set_floating(int on, int width, int height) {
	if (gWindow == nil) return 0;
	if (on == gFloating) return 1;
	if (gWindow.styleMask & NSWindowStyleMaskFullScreen) {
		NSBeep();
		return 0;
	}
	if (on) {
		gSavedFrame = gWindow.frame;
		gSavedLevel = gWindow.level;
		gSavedBehavior = gWindow.collectionBehavior;
		NSRect area = (gWindow.screen ?: [NSScreen mainScreen]).visibleFrame;
		NSRect frame = [gWindow frameRectForContentRect:NSMakeRect(0, 0, width, height)];
		frame.origin.x = NSMaxX(area) - frame.size.width - kPipMargin;
		frame.origin.y = NSMinY(area) + kPipMargin;
		gWindow.level = NSFloatingWindowLevel;
		gWindow.collectionBehavior = (gSavedBehavior & ~NSWindowCollectionBehaviorFullScreenPrimary)
			| NSWindowCollectionBehaviorCanJoinAllSpaces | NSWindowCollectionBehaviorFullScreenAuxiliary;
		[gWindow setFrame:frame display:YES animate:YES];
	} else {
		gWindow.level = gSavedLevel;
		gWindow.collectionBehavior = gSavedBehavior;
		[gWindow setFrame:gSavedFrame display:YES animate:YES];
	}
	gFloating = on;
	gPipItem.state = on ? NSControlStateValueOn : NSControlStateValueOff;
	return 1;
}

// 子母畫面目前的內容大小，以及在這個螢幕上還放得下的最大內容大小（點）。不在子母畫面時回 0。
int ba_floating_geometry(double *width, double *height, double *max_width, double *max_height) {
	if (gWindow == nil || !gFloating) return 0;
	NSRect frame = gWindow.frame;
	NSRect content = [gWindow contentRectForFrameRect:frame];
	NSRect area = (gWindow.screen ?: [NSScreen mainScreen]).visibleFrame;
	*width = NSWidth(content);
	*height = NSHeight(content);
	*max_width = NSWidth(area) - 2 * kPipMargin - (NSWidth(frame) - NSWidth(content));
	*max_height = NSHeight(area) - 2 * kPipMargin - (NSHeight(frame) - NSHeight(content));
	return 1;
}

// 調整子母畫面內容大小，右下角不動；超出螢幕可用範圍時往內推。
void ba_resize_floating(double width, double height) {
	if (gWindow == nil || !gFloating) return;
	NSRect old = gWindow.frame;
	NSRect area = (gWindow.screen ?: [NSScreen mainScreen]).visibleFrame;
	NSRect frame = [gWindow frameRectForContentRect:NSMakeRect(0, 0, width, height)];
	frame.origin.x = MAX(NSMaxX(old) - NSWidth(frame), NSMinX(area));
	frame.origin.y = NSMinY(old);
	if (NSMaxY(frame) > NSMaxY(area)) frame.origin.y = MAX(NSMaxY(area) - NSHeight(frame), NSMinY(area));
	[gWindow setFrame:frame display:YES animate:YES];
}

// 外觀：0 跟隨系統、1 淺色、2 深色。WKWebView 跟著視窗外觀，網頁的 prefers-color-scheme 也會一起變。
void ba_set_appearance(int mode) {
	NSAppearanceName name = mode == 1 ? NSAppearanceNameAqua : mode == 2 ? NSAppearanceNameDarkAqua : nil;
	NSApp.appearance = name ? [NSAppearance appearanceNamed:name] : nil;
}

// 視窗置頂：浮在其他 APP 的視窗上。子母畫面本來就置頂，這時只改 gSavedLevel，離開子母畫面才生效。
void ba_set_on_top(int on) {
	gOnTop = on;
	gOnTopItem.state = on ? NSControlStateValueOn : NSControlStateValueOff;
	NSWindowLevel level = on ? NSFloatingWindowLevel : NSNormalWindowLevel;
	if (gFloating) gSavedLevel = level;
	else gWindow.level = level;
}

// 網頁通知權限：Go 存檔後交回完整名單。notify.js 把名單寫在原始碼裡，要換掉舊的 user script，之後載入的頁面才看得到。
void ba_set_notifications(const char *perms_json, const char *script) {
	if (gWebView == nil) return;
	NSData *data = [NSData dataWithBytes:perms_json length:strlen(perms_json)];
	id perms = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
	[gNotifyPerms release];
	gNotifyPerms = [perms isKindOfClass:[NSDictionary class]] ? [perms copy] : [[NSDictionary alloc] init];
	// WKUserContentController 不能只移除一份 user script：留下其他的（webview_go、docpip.js），全部移除後再依原順序加回去。
	WKUserContentController *controller = gWebView.configuration.userContentController;
	NSMutableArray *scripts = [NSMutableArray array];
	for (WKUserScript *s in controller.userScripts) {
		if (![s.source hasPrefix:kNotifyScriptMarker]) [scripts addObject:s];
	}
	WKUserScript *notify = [[[WKUserScript alloc] initWithSource:[NSString stringWithUTF8String:script] injectionTime:WKUserScriptInjectionTimeAtDocumentStart forMainFrameOnly:YES] autorelease];
	[scripts addObject:notify];
	[controller removeAllUserScripts];
	for (WKUserScript *s in scripts) [controller addUserScript:s];
}

// 清除所有網站資料（cookie 含記憶體中的 session cookie、localStorage、IndexedDB、快取）。公開 API，MAS 版可沿用。
void ba_clear_website_data(void) {
	WKWebsiteDataStore *store = gWebView ? gWebView.configuration.websiteDataStore : [WKWebsiteDataStore defaultDataStore];
	[store removeDataOfTypes:[WKWebsiteDataStore allWebsiteDataTypes] modifiedSince:[NSDate distantPast] completionHandler:^{
		goWebsiteDataCleared();
	}];
}

void ba_alert(const char *title, const char *message) {
	[NSApplication sharedApplication];
	NSAlert *alert = [[[NSAlert alloc] init] autorelease];
	alert.messageText = [NSString stringWithUTF8String:title];
	alert.informativeText = [NSString stringWithUTF8String:message];
	[alert runModal];
}

// debug 驗收用：在網頁座標 (x, y) 合成一次原生滑鼠點擊。WebKit 會當成真的使用者手勢，
// 用來驗證 requestPictureInPicture() 這類需要使用者手勢的 API。
void ba_debug_click(double x, double y) {
	[NSApp activateIgnoringOtherApps:YES];
	[gWindow makeKeyAndOrderFront:nil];
	NSPoint p = NSMakePoint(x, gWebView.isFlipped ? y : NSHeight(gWebView.bounds) - y);
	NSPoint w = [gWebView convertPoint:p toView:nil];
	NSEventType types[2] = {NSEventTypeLeftMouseDown, NSEventTypeLeftMouseUp};
	for (int i = 0; i < 2; i++) {
		NSEvent *e = [NSEvent mouseEventWithType:types[i] location:w modifierFlags:0 timestamp:[NSProcessInfo processInfo].systemUptime
			windowNumber:gWindow.windowNumber context:nil eventNumber:0 clickCount:1 pressure:i == 0 ? 1.0 : 0.0];
		[NSApp sendEvent:e];
	}
}
