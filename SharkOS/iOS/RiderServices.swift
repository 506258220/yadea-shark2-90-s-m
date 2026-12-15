// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI
import MediaPlayer
import Security

enum SharkKey {
    static var query: [CFString:Any] {
        [kSecClass:kSecClassGenericPassword,kSecAttrService:"sharkos.amap",kSecAttrAccount:"web"]
    }
    static func load() -> String? {
        var q = query
        q[kSecReturnData] = true
        var item: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary,&item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return String(data:data,encoding:.utf8)
    }
    static func save(_ key:String) -> Bool {
        var q = query
        if key.isEmpty {
            let code = SecItemDelete(q as CFDictionary)
            return code == errSecSuccess || code == errSecItemNotFound
        }
        let data = Data(key.utf8)
        let attrs: [CFString:Any] = [kSecValueData:data,
            kSecAttrAccessible:kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
        let code = SecItemUpdate(q as CFDictionary,attrs as CFDictionary)
        if code != errSecItemNotFound { return code == errSecSuccess }
        q.merge(attrs) { _,b in b }
        return SecItemAdd(q as CFDictionary,nil) == errSecSuccess
    }
}

struct SharkMusic: View {
    @ObservedObject var ride: Ride
    @State private var allowed = MPMediaLibrary.authorizationStatus() == .authorized
    @State private var denied = false
    @State private var playing = false
    @State private var listening = false
    private var player: MPMusicPlayerController { .systemMusicPlayer }

    private func update() {
        guard allowed else { return }
        if !listening { player.beginGeneratingPlaybackNotifications(); listening = true }
        playing = player.playbackState == .playing
        if let item = player.nowPlayingItem {
            ride.nowPlaying = [item.title,item.artist].compactMap { $0 }.joined(separator:" · ")
        } else { ride.nowPlaying = "" }
    }

    var body: some View {
        HStack(spacing:12) {
            Image(systemName:"music.note").foregroundStyle(.orange)
            if allowed {
                Text(ride.nowPlaying.isEmpty ? "请先在音乐中选歌" : ride.nowPlaying)
                    .font(.subheadline).lineLimit(2).frame(maxWidth:.infinity,alignment:.leading)
                Button { player.skipToPreviousItem() } label: { Image(systemName:"backward.fill") }
                    .accessibilityLabel("上一首")
                Button { if playing { player.pause() } else { player.play() } } label: {
                    Image(systemName:playing ? "pause.fill" : "play.fill").frame(width:36,height:44)
                }.accessibilityLabel(playing ? "暂停" : "播放")
                Button { player.skipToNextItem() } label: { Image(systemName:"forward.fill") }
                    .accessibilityLabel("下一首")
            } else {
                Button(denied ? "请在系统设置中允许访问音乐" : "连接 Apple Music") {
                    if denied { UIApplication.shared.open(URL(string:UIApplication.openSettingsURLString)!); return }
                    MPMediaLibrary.requestAuthorization { state in
                        DispatchQueue.main.async {
                            allowed = state == .authorized
                            denied = !allowed
                            update()
                        }
                    }
                }.font(.subheadline)
                Spacer()
            }
        }
        .padding(.horizontal,18).frame(minHeight:55)
        .background(.white.opacity(0.055),in:RoundedRectangle(cornerRadius:18))
        .onAppear { allowed = MPMediaLibrary.authorizationStatus() == .authorized; update() }
        .onReceive(NotificationCenter.default.publisher(for:.MPMusicPlayerControllerNowPlayingItemDidChange)) { _ in update() }
        .onReceive(NotificationCenter.default.publisher(for:.MPMusicPlayerControllerPlaybackStateDidChange)) { _ in update() }
        .onDisappear { if listening { player.endGeneratingPlaybackNotifications(); listening = false } }
    }
}

struct QuickRoutes: View {
    @ObservedObject var ride: Ride
    var body: some View {
        Section {
            ForEach(["家","公司"],id:\.self) { name in
                let place = ride.rider.saved[name]
                HStack {
                    Button {
                        if let place { ride.quickRoute(place) }
                    } label: {
                        Label(name == "家" ? "回家" : "去公司",systemImage:name == "家" ? "house.fill" : "building.2.fill")
                    }.disabled(place == nil)
                    Spacer()
                    Text(place?.title ?? "从搜索结果添加").font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                    if place != nil {
                        Button { ride.changeRider { $0.saved[name] = nil } } label: {
                            Image(systemName:"xmark.circle")
                        }.accessibilityLabel("移除常用地点")
                    }
                }.buttonStyle(.borderless)
            }
            if ride.queuedPlace != nil { Button("取消等待定位") { ride.endRoute() } }
        } header: { Text("快捷导航") }
        footer: { Text("点击已保存地点会开始 GPS 记录并向高德请求路线。常用地点只保存在本机。") }
    }
}
