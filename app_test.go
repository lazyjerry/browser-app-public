package main

import "testing"

// 內建頁面（功能測試）的通知權限只放記憶體，合併時不能改到偏好設定裡的那份。
func TestNotificationPermissionsMergesLocal(t *testing.T) {
	a := &App{localNotify: map[string]string{"http://127.0.0.1:5000": NotifyGranted}}
	saved := map[string]string{"https://example.com": NotifyDenied}

	got := a.NotificationPermissions(saved)
	if got["https://example.com"] != NotifyDenied || got["http://127.0.0.1:5000"] != NotifyGranted || len(got) != 2 {
		t.Fatalf("合併結果不對：%v", got)
	}
	if len(saved) != 1 {
		t.Fatalf("偏好設定的 map 被改到了：%v", saved)
	}
}

func TestNotificationPermissionsWithoutLocal(t *testing.T) {
	a := &App{}
	saved := map[string]string{"https://example.com": NotifyGranted}
	if got := a.NotificationPermissions(saved); len(got) != 1 || got["https://example.com"] != NotifyGranted {
		t.Fatalf("沒有內建頁面權限時應原樣回傳：%v", got)
	}
	if got := a.NotificationPermissions(nil); got != nil {
		t.Fatalf("偏好設定沒有通知權限時應回傳 nil：%v", got)
	}
}
