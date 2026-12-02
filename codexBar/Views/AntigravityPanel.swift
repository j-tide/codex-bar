import AppKit
import SwiftUI

struct AntigravityPanel: View {
    @ObservedObject var store: AntigravityStore
    @State private var editing = false
    @State private var portText = ""
    @State private var key = ""
    @State private var error: String?

    var body: some View {
        Group {
            if !store.enabled || editing {
                VStack(alignment: .leading, spacing: 8) {
                    Text(L.zh ? "连接本机 Antigravity Tools" : "Connect local Antigravity Tools").font(.headline)
                    HStack {
                        TextField(L.zh ? "本机端口" : "Local port", text: $portText)
                            .frame(width: 85).accessibilityLabel(L.zh ? "本机端口" : "Local port")
                        SecureField(L.zh ? "Tools 管理密钥" : "Tools admin key", text: $key)
                            .frame(maxWidth: 240).onSubmit(connect)
                        Button(L.zh ? "连接" : "Connect", action: connect)
                            .disabled(store.refreshing || key.isEmpty || Int(portText) == nil)
                        if store.enabled { Button(L.cancel) { editing = false; key = ""; error = nil } }
                    }
                    Text(L.zh ? "管理服务地址为本机 127.0.0.1，密钥保存在 macOS 钥匙串。" : "Uses the service on 127.0.0.1 and stores its key in macOS Keychain.")
                        .font(.caption).foregroundStyle(.secondary)
                    if let message = error ?? store.connectionError {
                        Text(message).font(.caption).foregroundStyle(.secondary)
                    }
                }
                .padding(14).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Antigravity Tools").font(.headline)
                    Text(L.zh ? "已读取 \(store.directory?.accounts.count ?? 0) 个账号" : "\(store.directory?.accounts.count ?? 0) managed accounts")
                    Button(L.zh ? "连接设置" : "Connection settings") { editing = true }
                }.padding(14).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            }
        }
        .onAppear { portText = String(store.port) }
    }

    private func connect() {
        guard let port = Int(portText) else { return }
        error = nil
        Task {
            do {
                try await store.connect(port: port, key: key)
                key = ""
                editing = false
            } catch { self.error = error.localizedDescription }
        }
    }
}
