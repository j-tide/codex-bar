import AppKit
import ApplicationServices
import SwiftUI

@MainActor
final class AntigravityAccessibilityPrompt: NSObject, NSWindowDelegate {
    private static let shared = AntigravityAccessibilityPrompt()
    private var panel: NSPanel?
    private var permissionCheck: Task<Void, Never>?
    private var retry: AntigravityStore.AccessibilityRetry?

    static func show() { shared.present() }

    static func show(resuming retry: @escaping AntigravityStore.AccessibilityRetry) {
        shared.retry = retry
        shared.present()
    }

    private func present() {
        if AXIsProcessTrusted() {
            finish()
            return
        }
        let panel = panel ?? makePanel()
        panel.orderFrontRegardless()
        Self.openSettings()

        guard permissionCheck == nil else { return }
        permissionCheck = Task { [weak self] in
            while !Task.isCancelled {
                if AXIsProcessTrusted() {
                    self?.finish()
                    return
                }
                do { try await Task.sleep(for: .milliseconds(400)) } catch { return }
            }
        }
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.titled, .closable, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.title = L.zh ? "辅助功能授权" : "Accessibility Access"
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        panel.delegate = self
        let view = NSHostingView(rootView: AccessibilitySetupView(appURL: Bundle.main.bundleURL,
                                                                 openSettings: Self.openSettings))
        panel.contentView = view
        panel.setContentSize(view.fittingSize)
        if let screen = NSScreen.main?.visibleFrame {
            panel.setFrameTopLeftPoint(NSPoint(x: screen.minX + 24, y: screen.midY + panel.frame.height / 2))
        } else {
            panel.center()
        }
        self.panel = panel
        return panel
    }

    private static func openSettings() {
        let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!
        NSWorkspace.shared.open(url)
    }

    private func finish() {
        let retry = self.retry
        self.retry = nil
        panel?.close()
        Task {
            if let retry {
                await retry()
            } else {
                await AntigravityStore.shared.checkDesktop(interactive: false)
                await AntigravityTaskCenter.shared.refreshOnce()
            }
        }
    }

    func windowWillClose(_ notification: Notification) {
        permissionCheck?.cancel()
        permissionCheck = nil
        retry = nil
        panel = nil
    }
}

private struct AccessibilitySetupView: View {
    let appURL: URL
    let openSettings: () -> Void

    var body: some View {
        let icon = NSWorkspace.shared.icon(forFile: appURL.path)
        VStack(alignment: .leading, spacing: 16) {
            Text(L.zh
                 ? "把下方图标拖到「系统设置 → 隐私与安全性 → 辅助功能」列表，再打开 codex-bar 的开关。"
                 : "Drag the icon below into the Accessibility list in System Settings → Privacy & Security, then turn on codex-bar.")
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 12) {
                Image(nsImage: icon)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 48, height: 48)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text("codex-bar").font(.headline)
                    Text(L.zh ? "拖动到辅助功能列表" : "Drag to the Accessibility list")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "hand.draw")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            .padding(12)
            .background(.tint.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
            .overlay {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(.tint.opacity(0.35), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
            }
            .overlay { AccessibilityAppDragSource(appURL: appURL, icon: icon).accessibilityHidden(true) }

            HStack(spacing: 7) {
                ProgressView().controlSize(.small)
                Text(L.zh ? "等待授权，完成后自动关闭" : "Waiting for access. This window will close automatically.")
                    .foregroundStyle(.secondary)
            }
            .font(.callout)

            HStack {
                Button(L.zh ? "在 Finder 中显示" : "Show in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([appURL])
                }
                Spacer()
                Button(L.zh ? "打开系统设置" : "Open System Settings", action: openSettings)
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(20)
        .frame(width: 350)
    }
}

private struct AccessibilityAppDragSource: NSViewRepresentable {
    let appURL: URL
    let icon: NSImage

    func makeNSView(context: Context) -> DragView { DragView() }

    func updateNSView(_ view: DragView, context: Context) {
        view.appURL = appURL
        view.icon = icon
    }

    final class DragView: NSView, NSDraggingSource {
        var appURL: URL?
        var icon: NSImage?

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
        override func mouseDown(with event: NSEvent) {}

        override func mouseDragged(with event: NSEvent) {
            guard let appURL, let icon else { return }
            // Use the file URL for the running bundle, matching a drag from Finder.
            let item = NSDraggingItem(pasteboardWriter: appURL as NSURL)
            let point = convert(event.locationInWindow, from: nil)
            item.setDraggingFrame(NSRect(x: point.x - 24, y: point.y - 24, width: 48, height: 48), contents: icon)
            beginDraggingSession(with: [item], event: event, source: self)
        }

        func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
            .copy
        }
    }
}

#Preview("Accessibility setup") {
    AccessibilitySetupView(appURL: Bundle.main.bundleURL, openSettings: {})
}
