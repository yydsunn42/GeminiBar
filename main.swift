import Cocoa
import WebKit
import Carbon.HIToolbox

final class FloatingPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        titlebarAppearsTransparent = true
        titleVisibility = .hidden
        isFloatingPanel = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        minSize = NSSize(width: 340, height: 400)
        isMovableByWindowBackground = true
    }
}

enum LaunchAtLoginManager {
    static let label = "com.local.GeminiBar"
    static let executablePath = "/Applications/GeminiBar.app/Contents/MacOS/GeminiBar"

    static var plistURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents", isDirectory: true)
            .appendingPathComponent("\(label).plist")
    }

    static var isEnabled: Bool {
        FileManager.default.fileExists(atPath: plistURL.path)
    }

    static func setEnabled(_ enabled: Bool) {
        let url = plistURL
        if enabled {
            let dir = url.deletingLastPathComponent()
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let plist: [String: Any] = [
                "Label": label,
                "ProgramArguments": [executablePath],
                "RunAtLoad": true,
                "ProcessType": "Interactive",
            ]
            if let data = try? PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0) {
                try? data.write(to: url, options: .atomic)
            }
        } else {
            try? FileManager.default.removeItem(at: url)
        }
    }
}

final class WeakScriptHandler: NSObject, WKScriptMessageHandler {
    private weak var target: WKScriptMessageHandler?
    init(target: WKScriptMessageHandler) {
        self.target = target
    }
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(userContentController, didReceive: message)
    }
}

final class GeminiPanelController: NSObject, WKUIDelegate, WKNavigationDelegate, WKScriptMessageHandler, NSWindowDelegate {
    let panel: FloatingPanel
    let webView: WKWebView
    private let toolbarView = NSView()
    private let uploadButton: NSButton
    private let micButton: NSButton
    private let newChatButton: NSButton
    private let cleanModeButton: NSButton
    private let zoomOutButton: NSButton
    private let zoomResetButton: NSButton
    private let zoomInButton: NSButton
    private let pinButton: NSButton
    private let reloadButton: NSButton
    private let newWindowButton: NSButton

    private let isPrimary: Bool
    private var isPinned = true
    private var hasPositionedOnce = false
    private var lastWebProcessReloadTime: TimeInterval = 0
    private var popupControllers: [PopupWindowController] = []

    var onRequestNewWindow: (() -> Void)?
    var onWindowClosed: ((GeminiPanelController) -> Void)?
    var onZoomChanged: ((Double) -> Void)?
    var onCleanModeToggled: ((Bool) -> Void)?

    static let defaultZoom: Double = 0.77
    private static let minZoom: Double = 0.65
    private static let maxZoom: Double = 1.25
    private static let defaultSize = NSSize(width: 340, height: 400)
    private static let pageZoomKey = "pageZoom"
    private static let debugEnabled = ProcessInfo.processInfo.environment["GEMINIBAR_DEBUG"] == "1"
    private static let safariUserAgent =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.4 Safari/605.1.15"

    static var isCleanModeEnabled: Bool = true

    private static func makeCompactScript(initialCleanMode: Bool) -> String {
        let flag = initialCleanMode ? "true" : "false"
        return """
        (function() {
            window.__gbCleanMode = \(flag);

            if (!document.getElementById('geminibar-compact-style')) {
                const style = document.createElement('style');
                style.id = 'geminibar-compact-style';
                style.textContent = `
                    [contenteditable="true"] p {
                        margin: 0 !important;
                        padding: 0 !important;
                    }
                    input-container,
                    input-area-v2,
                    .input-area-container,
                    .bottom-container {
                        visibility: visible !important;
                        opacity: 1 !important;
                    }
                    input-container,
                    .input-area-container,
                    .bottom-container,
                    .input-gradient,
                    [class*="input-gradient"],
                    [class*="bottom-gradient"],
                    [data-gb-bottom-wrap="1"] {
                        padding-top: 0px !important;
                        margin-top: 0px !important;
                        background: transparent !important;
                        background-color: transparent !important;
                        background-image: none !important;
                        box-shadow: none !important;
                        border: none !important;
                    }
                    input-container,
                    .input-area-container,
                    .bottom-container {
                        padding-bottom: 6px !important;
                        margin-bottom: 0px !important;
                    }
                    input-container::before,
                    input-container::after,
                    .input-area-container::before,
                    .input-area-container::after,
                    .bottom-container::before,
                    .bottom-container::after,
                    .input-gradient::before,
                    .input-gradient::after,
                    [class*="input-gradient"]::before,
                    [class*="input-gradient"]::after,
                    [class*="bottom-gradient"]::before,
                    [class*="bottom-gradient"]::after,
                    [data-gb-bottom-wrap="1"]::before,
                    [data-gb-bottom-wrap="1"]::after {
                        display: none !important;
                        content: none !important;
                        background: none !important;
                        background-image: none !important;
                        height: 0px !important;
                        min-height: 0px !important;
                    }
                    .mat-drawer-inner-container,
                    side-navigation-content,
                    .sidenav-with-history-container,
                    .overflow-container,
                    conversations-list {
                        min-height: 0 !important;
                        overflow-y: auto !important;
                        overscroll-behavior: contain !important;
                        -webkit-overflow-scrolling: touch !important;
                    }
                    .cdk-overlay-pane,
                    .mat-mdc-menu-panel,
                    .mat-menu-panel,
                    .mat-mdc-menu-content,
                    mat-bottom-sheet-container,
                    [role="menu"],
                    [role="listbox"],
                    [role="dialog"] {
                        max-height: calc(100vh - 24px) !important;
                        overflow-y: auto !important;
                        overscroll-behavior: contain !important;
                    }
                    [contenteditable="true"]:focus::before,
                    .ql-editor.ql-blank:focus::before,
                    textarea:focus::placeholder,
                    [data-gb-role="gb-editor"]:focus-within .ql-blank::before,
                    [data-gb-role="gb-editor"]:focus-within [data-placeholder]::before {
                        opacity: 0 !important;
                        color: transparent !important;
                    }
                    [data-gb-pill="1"] {
                        min-height: 36px !important;
                        height: auto !important;
                        padding: 4px 10px !important;
                        margin-top: 2px !important;
                        border-radius: 20px !important;
                        transition: none !important;
                    }
                    [data-gb-pill="1"],
                    [data-gb-pill="1"] * {
                        transition: none !important;
                    }
                    [data-gb-mic-hidden="1"] {
                        position: fixed !important;
                        left: -9999px !important;
                        top: -9999px !important;
                        width: 1px !important;
                        height: 1px !important;
                        opacity: 0 !important;
                        overflow: hidden !important;
                        pointer-events: none !important;
                    }
                    [data-gb-role="gb-grid"] {
                        display: grid !important;
                        grid-template-areas: none !important;
                        grid-template-columns: minmax(0, 1fr) auto !important;
                        grid-template-rows: auto auto !important;
                        column-gap: 6px !important;
                        row-gap: 0px !important;
                        align-items: center !important;
                        width: 100% !important;
                        min-height: 30px !important;
                        height: auto !important;
                        padding: 2px 0px !important;
                        margin: 0 !important;
                        box-sizing: border-box !important;
                    }
                    [data-gb-role="gb-preview"],
                    .attachment-preview-wrapper {
                        grid-row: 1 !important;
                        grid-column: 1 / -1 !important;
                        justify-self: stretch !important;
                        width: 100% !important;
                        max-width: 100% !important;
                        min-width: 0 !important;
                        display: flex !important;
                        flex-direction: row !important;
                        flex-wrap: nowrap !important;
                        justify-content: flex-start !important;
                        align-items: center !important;
                        overflow-x: auto !important;
                        overflow-y: hidden !important;
                        gap: 6px !important;
                        margin: 0 0 6px 0 !important;
                        padding: 0 !important;
                    }
                    [data-gb-role="gb-preview"]:empty,
                    .attachment-preview-wrapper:empty {
                        display: none !important;
                        margin: 0 !important;
                    }
                    uploader-file-preview-container,
                    [class*="file-preview-container"] {
                        display: flex !important;
                        flex-direction: row !important;
                        flex-wrap: nowrap !important;
                        justify-content: flex-start !important;
                        align-items: center !important;
                        overflow-x: auto !important;
                        overflow-y: hidden !important;
                        gap: 6px !important;
                        width: 100% !important;
                        max-width: 100% !important;
                    }
                    [data-gb-role="gb-preview"],
                    [data-gb-role="gb-preview"] *,
                    .attachment-preview-wrapper,
                    .attachment-preview-wrapper *,
                    uploader-file-preview-container,
                    uploader-file-preview-container *,
                    [class*="file-preview-container"],
                    [class*="file-preview-container"] * {
                        mask-image: none !important;
                        -webkit-mask-image: none !important;
                        mask: none !important;
                        -webkit-mask: none !important;
                        filter: none !important;
                        backdrop-filter: none !important;
                        -webkit-backdrop-filter: none !important;
                    }
                    [data-gb-role="gb-preview"]::before,
                    [data-gb-role="gb-preview"]::after,
                    .attachment-preview-wrapper::before,
                    .attachment-preview-wrapper::after,
                    uploader-file-preview-container::before,
                    uploader-file-preview-container::after,
                    [class*="file-preview-container"]::before,
                    [class*="file-preview-container"]::after {
                        display: none !important;
                        content: none !important;
                    }
                    [data-gb-thumb-card="1"],
                    [data-gb-role="gb-preview"] uploader-file-preview,
                    [data-gb-role="gb-preview"] [class*="file-preview-item"],
                    [data-gb-role="gb-preview"] [class*="file-preview-container"] > *,
                    .attachment-preview-wrapper uploader-file-preview,
                    .attachment-preview-wrapper [class*="preview-card"],
                    .attachment-preview-wrapper [class*="file-preview"],
                    uploader-file-preview {
                        flex: 0 0 46px !important;
                        width: 46px !important;
                        min-width: 46px !important;
                        max-width: 46px !important;
                        height: 46px !important;
                        min-height: 46px !important;
                        max-height: 46px !important;
                        padding: 0 !important;
                        margin: 0 !important;
                        border-radius: 8px !important;
                        overflow: hidden !important;
                        position: relative !important;
                    }
                    [data-gb-thumb-card="1"] *,
                    uploader-file-preview * {
                        border-radius: 8px !important;
                    }
                    [data-gb-role="gb-preview"] img,
                    .attachment-preview-wrapper img,
                    uploader-file-preview img {
                        height: 46px !important;
                        width: 46px !important;
                        min-height: 46px !important;
                        min-width: 46px !important;
                        max-height: 46px !important;
                        max-width: 46px !important;
                        object-fit: cover !important;
                        border-radius: 8px !important;
                        display: block !important;
                    }
                    [data-gb-top-empty="1"] {
                        display: none !important;
                        height: 0px !important;
                        min-height: 0px !important;
                        padding: 0px !important;
                        margin: 0px !important;
                    }
                    [data-gb-top-mask="1"],
                    infinite-scroller,
                    chat-window,
                    .chat-history {
                        mask-image: none !important;
                        -webkit-mask-image: none !important;
                        mask: none !important;
                        -webkit-mask: none !important;
                    }
                    html.gb-clean [data-gb-top-gradient="1"],
                    html.gb-clean .desktop-ogb-buffer,
                    html.gb-clean [class*="top-gradient"] {
                        display: none !important;
                    }
                    html.gb-clean [data-gb-top-pad="1"] {
                        padding-top: 2px !important;
                    }
                    html body chat-app,
                    html body chat-app.mobile,
                    html body chat-app.mweb-header-ogb-allowed,
                    html body chat-app.mobile.mweb-header-ogb-allowed {
                        padding-top: 0px !important;
                        margin-top: 0px !important;
                    }
                    html.gb-clean [data-gb-top-offset="1"] {
                        margin-top: 0px !important;
                        top: 0px !important;
                        inset-block-start: 0px !important;
                    }
                    html.gb-clean [data-gb-top-grid="1"] {
                        grid-template-rows: auto minmax(0, 1fr) !important;
                    }
                    html:not(.gb-clean) [data-gb-hide="header"] {
                        position: fixed !important;
                        top: 0px !important;
                        left: 0px !important;
                        right: 0px !important;
                        width: 100% !important;
                        max-width: 100% !important;
                        box-sizing: border-box !important;
                        margin: 0px !important;
                        background: var(--gb-page-bg, #f8f9fa) !important;
                        background-color: var(--gb-page-bg, #f8f9fa) !important;
                        border: none !important;
                        box-shadow: none !important;
                        outline: none !important;
                        z-index: 5 !important;
                    }
                    html:not(.gb-clean) [data-gb-hide="header"]::after {
                        content: "" !important;
                        position: absolute !important;
                        left: 0 !important;
                        right: 0 !important;
                        top: 100% !important;
                        height: 12px !important;
                        background: linear-gradient(to bottom, var(--gb-page-bg, #f8f9fa), transparent) !important;
                        pointer-events: none !important;
                    }
                    [data-gb-role="gb-lead"] {
                        position: fixed !important;
                        top: 6px !important;
                        left: 10px !important;
                        width: 1px !important;
                        height: 1px !important;
                        opacity: 0 !important;
                        pointer-events: none !important;
                        margin: 0 !important;
                        padding: 0 !important;
                    }
                    [data-gb-role="gb-editor"] {
                        grid-row: 2 !important;
                        grid-column: 1 !important;
                        position: relative !important;
                        inset: auto !important;
                        align-self: center !important;
                        min-width: 0 !important;
                        min-height: 24px !important;
                        width: 100% !important;
                        margin: 0 !important;
                        padding: 0 2px !important;
                        z-index: 1 !important;
                    }
                    [data-gb-role="gb-editor"] rich-textarea,
                    [data-gb-role="gb-editor"] .ql-editor,
                    [data-gb-role="gb-editor"] [contenteditable="true"],
                    [data-gb-role="gb-editor"] textarea {
                        min-height: 20px !important;
                        padding: 1px 2px !important;
                        margin: 0 !important;
                        line-height: 1.35 !important;
                        width: 100% !important;
                        box-sizing: border-box !important;
                    }
                    [data-gb-role="gb-trail"] {
                        grid-row: 2 !important;
                        grid-column: 2 !important;
                        position: relative !important;
                        inset: auto !important;
                        align-self: center !important;
                        display: flex !important;
                        flex-direction: row !important;
                        align-items: center !important;
                        justify-content: flex-end !important;
                        width: auto !important;
                        min-width: 0 !important;
                        min-height: 26px !important;
                        height: auto !important;
                        gap: 0px !important;
                        margin: 0 !important;
                        padding: 0 !important;
                        z-index: 5 !important;
                    }
                    [data-gb-role="gb-lead"] button,
                    [data-gb-role="gb-lead"] [role="button"],
                    [data-gb-role="gb-trail"] button,
                    [data-gb-role="gb-trail"] [role="button"] {
                        min-height: 28px !important;
                        height: 28px !important;
                        margin: 0 !important;
                    }
                    #gb-turn-rail {
                        position: fixed !important;
                        right: 3px !important;
                        top: 50% !important;
                        transform: translateY(-50%) !important;
                        z-index: 8 !important;
                        display: flex !important;
                        flex-direction: column !important;
                        align-items: center !important;
                        gap: 2px !important;
                        padding: 6px 1px !important;
                        max-height: calc(100vh - 150px) !important;
                        overflow-y: auto !important;
                        scrollbar-width: none !important;
                        pointer-events: none !important;
                    }
                    #gb-turn-rail::-webkit-scrollbar {
                        display: none !important;
                    }
                    #gb-turn-rail.gb-hidden {
                        display: none !important;
                    }
                    .gb-turn-dot-btn {
                        width: 14px !important;
                        height: 12px !important;
                        display: flex !important;
                        align-items: center !important;
                        justify-content: center !important;
                        background: transparent !important;
                        border: none !important;
                        padding: 0 !important;
                        margin: 0 !important;
                        cursor: pointer !important;
                        pointer-events: auto !important;
                        flex: 0 0 auto !important;
                        outline: none !important;
                    }
                    .gb-turn-dot {
                        width: 6px !important;
                        height: 6px !important;
                        border-radius: 50% !important;
                        background-color: rgba(60, 64, 67, 0.22) !important;
                        transition: transform 0.14s ease, background-color 0.14s ease !important;
                        display: block !important;
                    }
                    .gb-turn-dot-btn:hover .gb-turn-dot {
                        background-color: rgba(60, 64, 67, 0.60) !important;
                        transform: scale(1.35) !important;
                    }
                    .gb-turn-dot-btn.is-active .gb-turn-dot {
                        background-color: rgba(32, 33, 36, 0.88) !important;
                        transform: scale(1.22) !important;
                    }
                    html.gb-dark .gb-turn-dot {
                        background-color: rgba(255, 255, 255, 0.20) !important;
                    }
                    html.gb-dark .gb-turn-dot-btn:hover .gb-turn-dot {
                        background-color: rgba(255, 255, 255, 0.58) !important;
                    }
                    html.gb-dark .gb-turn-dot-btn.is-active .gb-turn-dot {
                        background-color: rgba(232, 234, 237, 0.90) !important;
                    }
                    #gb-turn-tip {
                        position: fixed !important;
                        z-index: 40 !important;
                        pointer-events: none !important;
                        opacity: 0 !important;
                        max-width: 190px !important;
                        padding: 4px 8px !important;
                        border-radius: 7px !important;
                        font-size: 11px !important;
                        line-height: 1.35 !important;
                        font-family: -apple-system, BlinkMacSystemFont, sans-serif !important;
                        white-space: nowrap !important;
                        overflow: hidden !important;
                        text-overflow: ellipsis !important;
                        background: rgba(32, 33, 36, 0.90) !important;
                        color: #ffffff !important;
                        box-shadow: 0 2px 8px rgba(0, 0, 0, 0.16) !important;
                        transition: opacity 0.12s ease !important;
                    }
                    #gb-turn-tip.visible {
                        opacity: 1 !important;
                    }
                    html.gb-dark #gb-turn-tip {
                        background: rgba(48, 49, 52, 0.96) !important;
                        color: #e8eaed !important;
                        border: 1px solid rgba(255, 255, 255, 0.10) !important;
                    }
                `;
                (document.head || document.documentElement).appendChild(style);
            }

            function setImp(el, prop, val) {
                if (!el || !el.style) return;
                if (el.style.getPropertyValue(prop) === val && el.style.getPropertyPriority(prop) === 'important') return;
                el.style.setProperty(prop, val, 'important');
            }

            function collectAll(root, selector, out) {
                if (!root || !root.querySelectorAll) return;
                try {
                    const list = root.querySelectorAll(selector);
                    for (let i = 0; i < list.length; i++) out.push(list[i]);
                } catch (_) {}
            }

            function getParent(node) {
                if (!node) return null;
                if (node.parentElement) return node.parentElement;
                const root = node.getRootNode && node.getRootNode();
                if (root && root.host) return root.host;
                return null;
            }

            function isRoundedPill(node) {
                if (!node || node === document.body || node === document.documentElement) return false;
                if (node.getAttribute && node.getAttribute('data-gb-pill') === '1') return true;
                if ((node.tagName || '').toUpperCase() === 'INPUT-AREA-V2') return true;
                const rect = node.getBoundingClientRect();
                if (rect.width < 180 || rect.height < 36 || rect.height > 900) return false;
                const cs = getComputedStyle(node);
                const rtl = parseFloat(cs.borderTopLeftRadius) || 0;
                const rbl = parseFloat(cs.borderBottomLeftRadius) || 0;
                if (rtl < 16 || rbl < 16) return false;
                const bg = cs.backgroundColor;
                const hasBg = bg && bg !== 'rgba(0, 0, 0, 0)' && bg !== 'transparent';
                const hasShadow = cs.boxShadow && cs.boxShadow !== 'none';
                const hasBorder = (parseFloat(cs.borderTopWidth) || 0) > 0;
                return hasBg || hasShadow || hasBorder;
            }

            function setRole(el, role) {
                if (!el || !el.setAttribute) return;
                if (el.getAttribute('data-gb-role') !== role) {
                    el.setAttribute('data-gb-role', role);
                }
            }

            function setAttrIfChanged(el, attr, val) {
                if (!el || !el.setAttribute) return;
                if (el.getAttribute(attr) !== val) {
                    el.setAttribute(attr, val);
                }
            }

            function classifyGridChild(ch, ed, leadTaken, trailTaken) {
                if (ch === ed || ch.contains(ed)) return 'gb-editor';

                const ownInfo = ((ch.tagName || '') + ' ' + (typeof ch.className === 'string' ? ch.className : '')).toLowerCase();
                let descInfo = ownInfo;
                const someDesc = ch.querySelectorAll ? ch.querySelectorAll('*') : [];
                for (let i = 0; i < someDesc.length && i < 12; i++) {
                    const d = someDesc[i];
                    descInfo += ' ' + (d.tagName || '').toLowerCase() + ' ' + (typeof d.className === 'string' ? d.className.toLowerCase() : '');
                }

                if (ownInfo.includes('file-preview') || ownInfo.includes('preview-container') ||
                    (ch.querySelector && ch.querySelector('img, canvas, video, uploader-file-preview, [class*="file-preview"], [class*="image-preview"], [class*="preview-container"], [class*="preview-item"]'))) {
                    return 'gb-preview';
                }

                let btnLabels = '';
                const btns = ch.querySelectorAll ? ch.querySelectorAll('button, [role="button"]') : [];
                for (const b of btns) {
                    btnLabels += ' ' + (b.getAttribute('aria-label') || '') + ' ' +
                        (b.getAttribute('title') || '') + ' ' +
                        (b.getAttribute('mattooltip') || '') + ' ' +
                        (b.textContent || '');
                }

                if (descInfo.includes('trailing') || descInfo.includes('send') || descInfo.includes('submit') || descInfo.includes('mic') ||
                    /麦克风|语音|发送|停止|提交|Mic|Voice|Send|Submit|Stop|Live/i.test(btnLabels)) {
                    return 'gb-trail';
                }

                if (descInfo.includes('leading') || descInfo.includes('upload') || descInfo.includes('toolbox') || descInfo.includes('add') ||
                    /添加|上传|文件|工具|Add|Upload|File|Attach|Tools|[+]/i.test(btnLabels)) {
                    return 'gb-lead';
                }

                if (btns.length > 0) {
                    if (!leadTaken) return 'gb-lead';
                    if (!trailTaken) return 'gb-trail';
                }
                return 'gb-preview';
            }

            function hideMicButtonsIn(pill, gridNode) {
                const btns = [];
                collectAll(pill, 'button, [role="button"]', btns);
                for (const b of btns) {
                    const lbl = [
                        b.getAttribute('aria-label') || '',
                        b.getAttribute('title') || '',
                        b.getAttribute('data-tooltip') || '',
                        b.getAttribute('mattooltip') || '',
                    ].join(' ');
                    if (/麦克风|语音|Use microphone|Microphone|Voice input/i.test(lbl) &&
                        !/发送|停止|Send|Stop/i.test(lbl)) {
                        setAttrIfChanged(b, 'data-gb-mic-btn', '1');
                        setAttrIfChanged(b, 'data-gb-mic-hidden', '1');
                        let p = getParent(b);
                        for (let d = 0; d < 6 && p && p !== pill && p !== gridNode; d++) {
                            if (p.getAttribute('data-gb-role') === 'gb-trail') break;
                            if (p.querySelectorAll && p.querySelectorAll('button, [role="button"]').length === 1) {
                                setAttrIfChanged(p, 'data-gb-mic-hidden', '1');
                                p = getParent(p);
                            } else {
                                break;
                            }
                        }
                    }
                }
            }

            function tagUploadButtonIn(leadNode) {
                if (!leadNode) return;
                const btns = [];
                collectAll(leadNode, 'button, [role="button"]', btns);
                for (const b of btns) {
                    const lbl = [
                        b.getAttribute('aria-label') || '',
                        b.getAttribute('title') || '',
                        b.getAttribute('data-tooltip') || '',
                        b.getAttribute('mattooltip') || '',
                        b.textContent || '',
                    ].join(' ');
                    if (/添加|上传|文件|图片|Add|Upload|File|Attach|[+]/i.test(lbl) || btns.length === 1) {
                        setAttrIfChanged(b, 'data-gb-upload-btn', '1');
                        return;
                    }
                }
                if (btns.length > 0) {
                    setAttrIfChanged(btns[0], 'data-gb-upload-btn', '1');
                }
            }

            function compactThumbCards(pill) {
                const previews = [];
                collectAll(pill, '[data-gb-role="gb-preview"], .attachment-preview-wrapper', previews);
                for (const pv of previews) {
                    const imgs = pv.querySelectorAll ? pv.querySelectorAll('img') : [];
                    for (const img of imgs) {
                        let cur = getParent(img);
                        for (let d = 0; d < 4 && cur && cur !== pv; d++) {
                            const r = cur.getBoundingClientRect();
                            const imgCount = cur.querySelectorAll ? cur.querySelectorAll('img').length : 0;
                            if (imgCount === 1 && r.width > 54 && r.width < 220 && r.height > 0 && r.height <= 90) {
                                setAttrIfChanged(cur, 'data-gb-thumb-card', '1');
                            }
                            cur = getParent(cur);
                        }
                    }
                }
            }

            function tagBottomBaffles(pill) {
                if (!pill) return;
                let cur = getParent(pill);
                for (let d = 0; d < 5 && cur && cur !== document.body && cur !== document.documentElement; d++) {
                    const tag = (cur.tagName || '').toUpperCase();
                    if (tag === 'MAIN' || tag === 'CHAT-WINDOW' || tag === 'CHAT-APP') break;
                    if (tag === 'INPUT-AREA-V2') {
                        cur = getParent(cur);
                        continue;
                    }
                    if (!isInsideSidenav(cur) && !(cur.querySelector && cur.querySelector('infinite-scroller'))) {
                        setAttrIfChanged(cur, 'data-gb-bottom-wrap', '1');
                        setImp(cur, 'padding-top', '0px');
                        setImp(cur, 'margin-top', '0px');
                        setImp(cur, 'background', 'transparent');
                        setImp(cur, 'background-image', 'none');
                    }
                    cur = getParent(cur);
                }
            }

            window.__gbLastDebugJson = '';
            function emitStructDebug(pill, gridNode) {
                try {
                    const handler = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.gbDebug;
                    if (!handler) return;
                    const rectObj = (el) => {
                        const r = el.getBoundingClientRect();
                        return { x: Math.round(r.left), y: Math.round(r.top), w: Math.round(r.width), h: Math.round(r.height) };
                    };
                    const csGrid = getComputedStyle(gridNode);
                    const children = [];
                    for (const ch of gridNode.children) {
                        const cs = getComputedStyle(ch);
                        children.push({
                            tag: ch.tagName,
                            cls: typeof ch.className === 'string' ? ch.className : '',
                            role: ch.getAttribute('data-gb-role') || '',
                            display: cs.display,
                            rect: rectObj(ch),
                        });
                    }
                    const topChain = [];
                    const scroller = findMainScroller();
                    if (scroller) {
                        let cur = scroller;
                        for (let d = 0; d < 10 && cur && cur !== document.documentElement; d++) {
                            const sr = cur.getBoundingClientRect();
                            const scs = getComputedStyle(cur);
                            topChain.push({
                                tag: cur.tagName,
                                cls: typeof cur.className === 'string' ? cur.className : '',
                                top: Math.round(sr.top),
                                h: Math.round(sr.height),
                                display: scs.display,
                                pt: Math.round(parseFloat(scs.paddingTop) || 0),
                                mt: Math.round(parseFloat(scs.marginTop) || 0),
                                gridRows: scs.gridTemplateRows || '',
                                hide: cur.getAttribute('data-gb-hide') || '',
                            });
                            cur = getParent(cur);
                        }
                    }
                    const headerRects = [];
                    const headerEls = [];
                    collectAll(document, '[data-gb-hide="header"]', headerEls);
                    for (const hel of headerEls) {
                        const hr = hel.getBoundingClientRect();
                        headerRects.push({
                            tag: hel.tagName,
                            x: Math.round(hr.left),
                            y: Math.round(hr.top),
                            w: Math.round(hr.width),
                            h: Math.round(hr.height),
                        });
                    }
                    const bottomChain = [];
                    let bcur = getParent(pill);
                    for (let d = 0; d < 5 && bcur && bcur !== document.body && bcur !== document.documentElement; d++) {
                        const br = bcur.getBoundingClientRect();
                        const bcs = getComputedStyle(bcur);
                        bottomChain.push({
                            tag: bcur.tagName,
                            cls: typeof bcur.className === 'string' ? bcur.className : '',
                            display: bcs.display || '',
                            top: Math.round(br.top),
                            h: Math.round(br.height),
                            pt: Math.round(parseFloat(bcs.paddingTop) || 0),
                            mt: Math.round(parseFloat(bcs.marginTop) || 0),
                            bg: bcs.backgroundColor || '',
                            bgImg: bcs.backgroundImage || '',
                        });
                        bcur = getParent(bcur);
                    }
                    const payload = JSON.stringify({
                        vw: window.innerWidth,
                        vh: window.innerHeight,
                        cleanMode: !!window.__gbCleanMode,
                        bgColor: document.documentElement.style.getPropertyValue('--gb-page-bg') || '',
                        isDark: document.documentElement.classList.contains('gb-dark'),
                        turnCount: (window.__gbTurnEls || []).length,
                        railExists: !!document.getElementById('gb-turn-rail'),
                        headerRects: headerRects,
                        bottomChain: bottomChain,
                        scrollerTop: scroller ? Math.round(scroller.getBoundingClientRect().top) : -1,
                        hiddenHeadersCount: document.querySelectorAll('[data-gb-hide="header"]').length,
                        topMasksCount: document.querySelectorAll('[data-gb-top-mask="1"]').length,
                        topPadsCount: document.querySelectorAll('[data-gb-top-pad="1"]').length,
                        topOffsetsCount: document.querySelectorAll('[data-gb-top-offset="1"]').length,
                        topGridsCount: document.querySelectorAll('[data-gb-top-grid="1"]').length,
                        topEmptiesCount: document.querySelectorAll('[data-gb-top-empty="1"]').length,
                        topGradientsCount: document.querySelectorAll('[data-gb-top-gradient="1"]').length,
                        topChain: topChain,
                        pill: {
                            tag: pill.tagName,
                            cls: typeof pill.className === 'string' ? pill.className : '',
                            pillAttr: pill.getAttribute('data-gb-pill') || '',
                            rect: rectObj(pill),
                        },
                        grid: {
                            tag: gridNode.tagName,
                            cls: typeof gridNode.className === 'string' ? gridNode.className : '',
                            role: gridNode.getAttribute('data-gb-role') || '',
                            display: csGrid.display,
                            gridTemplateAreas: csGrid.gridTemplateAreas,
                            gridTemplateColumns: csGrid.gridTemplateColumns,
                            rect: rectObj(gridNode),
                            children: children,
                        },
                    });
                    if (payload !== window.__gbLastDebugJson) {
                        window.__gbLastDebugJson = payload;
                        handler.postMessage(payload);
                    }
                } catch (_) {}
            }

            function tagInputStructure() {
                const editors = [];
                collectAll(document, '[contenteditable="true"], textarea, [role="textbox"]', editors);
                for (const ed of editors) {
                    const edRect = ed.getBoundingClientRect();
                    if (edRect.width < 60 || edRect.height <= 0) continue;

                    let pill = null;
                    let cur = getParent(ed);
                    for (let depth = 0; depth < 12 && cur && cur !== document.body; depth++) {
                        if (isRoundedPill(cur)) {
                            pill = cur;
                            break;
                        }
                        cur = getParent(cur);
                    }
                    if (!pill) continue;

                    const outer = getParent(pill);
                    if (isRoundedPill(outer)) {
                        pill = outer;
                    }
                    setAttrIfChanged(pill, 'data-gb-pill', '1');

                    let gridNode = null;
                    cur = getParent(ed);
                    while (cur && cur !== document.body) {
                        const cs = getComputedStyle(cur);
                        const chCount = cur.children ? cur.children.length : 0;
                        const cls = typeof cur.className === 'string' ? cur.className : '';
                        const hasBtn = cur.querySelector && cur.querySelector('button, [role="button"]');
                        if (chCount >= 2 && hasBtn && (cs.display.includes('grid') || cls.includes('text-input-field') || cur === pill)) {
                            gridNode = cur;
                            if (cs.display.includes('grid')) break;
                        }
                        if (cur === pill) break;
                        cur = getParent(cur);
                    }
                    if (!gridNode) continue;

                    setRole(gridNode, 'gb-grid');

                    let leadTaken = false;
                    let trailTaken = false;
                    let leadNode = null;
                    for (const ch of gridNode.children) {
                        const role = classifyGridChild(ch, ed, leadTaken, trailTaken);
                        if (role === 'gb-lead') {
                            leadTaken = true;
                            leadNode = ch;
                        }
                        if (role === 'gb-trail') trailTaken = true;
                        setRole(ch, role);
                    }

                    tagUploadButtonIn(leadNode);
                    hideMicButtonsIn(pill, gridNode);
                    compactThumbCards(pill);
                    tagBottomBaffles(pill);
                    emitStructDebug(pill, gridNode);
                }
            }

            window.__gbClickUpload = function() {
                let upBtn = document.querySelector('[data-gb-upload-btn="1"]');
                if (!upBtn) {
                    tagInputStructure();
                    upBtn = document.querySelector('[data-gb-upload-btn="1"]');
                }
                if (upBtn) {
                    upBtn.click();
                    return;
                }
                const pill = document.querySelector('[data-gb-pill="1"]');
                const fileInput = pill && pill.querySelector('input[type="file"]');
                if (fileInput) {
                    fileInput.click();
                }
            };

            window.__gbClickMic = function() {
                let micBtn = document.querySelector('[data-gb-mic-btn="1"]');
                if (!micBtn) {
                    tagInputStructure();
                    micBtn = document.querySelector('[data-gb-mic-btn="1"]');
                }
                if (micBtn) {
                    micBtn.click();
                }
            };

            // True when el IS an input block or CONTAINS one (never hide these).
            function isInputBlock(el) {
                if (!el) return false;
                const tag = (el.tagName || '').toUpperCase();
                const cls = typeof el.className === 'string' ? el.className : '';
                if (tag === 'INPUT-CONTAINER' || tag === 'INPUT-AREA-V2' || tag === 'RICH-TEXTAREA' ||
                    tag === 'TEXTAREA' || tag === 'INPUT' ||
                    cls.includes('input-area') || cls.includes('input-container') ||
                    cls.includes('text-input-field') || cls.includes('bottom-container')) {
                    return true;
                }
                if (el.querySelector && el.querySelector('input-container, input-area-v2, rich-textarea, [contenteditable="true"], textarea, [role="textbox"], .input-area-container, .text-input-field')) {
                    return true;
                }
                return false;
            }

            // Stricter: also protects anything nested inside the input area.
            function isOrContainsInput(el) {
                if (!el) return false;
                if (isInputBlock(el)) return true;
                if (el.closest && el.closest('input-container, input-area-v2, .input-area-container, .bottom-container')) {
                    return true;
                }
                return false;
            }

            // The "对话 / 任务" toggle lives inside the input container, so it only
            // needs the lighter check; everything else uses the strict one.
            function isProtectedFromHide(el, kind) {
                return kind === 'mode-toggle' ? isInputBlock(el) : isOrContainsInput(el);
            }

            function tagHide(el, kind) {
                if (!el || isProtectedFromHide(el, kind)) return;
                if (el.getAttribute('data-gb-hide') !== kind) {
                    el.setAttribute('data-gb-hide', kind);
                }
            }

            function tagPermHide(el) {
                if (!el || isOrContainsInput(el)) return;
                if (el.getAttribute('data-gb-perm-hide') !== '1') {
                    el.setAttribute('data-gb-perm-hide', '1');
                }
            }

            function isInsideSidenav(el) {
                let cur = el;
                for (let d = 0; d < 12 && cur && cur !== document.body; d++) {
                    const tag = (cur.tagName || '').toUpperCase();
                    const role = (cur.getAttribute && cur.getAttribute('role')) || '';
                    const cls = typeof cur.className === 'string' ? cur.className : '';
                    if (tag === 'ASIDE' || tag === 'NAV' || tag === 'BARD-SIDENAV' ||
                        tag === 'MAT-SIDENAV' || tag === 'SIDE-NAVIGATION-CONTENT' ||
                        role === 'navigation' || role === 'dialog' ||
                        cls.includes('mat-drawer-inner-container') || cls.includes('sidenav-with-history')) {
                        return true;
                    }
                    cur = getParent(cur);
                }
                return false;
            }

            function ensureSidebarScrollable() {
                const drawers = [];
                collectAll(document, '.mat-drawer-inner-container, aside, [role="navigation"], .overflow-container, side-navigation-content, .sidenav-with-history-container, conversations-list', drawers);
                for (const el of drawers) {
                    const r = el.getBoundingClientRect();
                    if (r.width <= 0 || r.height <= 0) continue;
                    if (el.scrollHeight > el.clientHeight + 4) {
                        setImp(el, 'overflow-y', 'auto');
                        setImp(el, 'min-height', '0');
                        setImp(el, 'pointer-events', 'auto');
                    }
                }
            }

            function findHeaderAncestor(startEl) {
                if (!startEl || isOrContainsInput(startEl)) return null;
                let cur = startEl;
                let bestHeader = null;
                for (let d = 0; d < 12 && cur && cur !== document.body; d++) {
                    if (isInsideSidenav(cur)) break;
                    if (isOrContainsInput(cur)) break;
                    if (cur.querySelector && cur.querySelector('[contenteditable="true"], textarea, [role="textbox"]')) break;
                    const cr = cur.getBoundingClientRect();
                    if (cr.top >= -4 && cr.top <= 28 && cr.height >= 24 && cr.height <= 110 && cr.width >= 120) {
                        bestHeader = cur;
                    }
                    cur = getParent(cur);
                }
                return bestHeader;
            }

            function findMainScroller() {
                const vw = window.innerWidth || 340;
                const candidates = [];
                collectAll(document, 'infinite-scroller, chat-window, main', candidates);
                for (const el of candidates) {
                    if (isInsideSidenav(el)) continue;
                    const r = el.getBoundingClientRect();
                    if (r.width >= vw * 0.5 && r.height >= 120) {
                        return el;
                    }
                }
                let best = null;
                let bestArea = 0;
                const divs = [];
                collectAll(document, 'div, section', divs);
                for (const el of divs) {
                    if (isInsideSidenav(el)) continue;
                    const r = el.getBoundingClientRect();
                    if (r.width < vw * 0.5 || r.height < 120) continue;
                    const cs = getComputedStyle(el);
                    if ((cs.overflowY === 'auto' || cs.overflowY === 'scroll') && el.scrollHeight >= el.clientHeight) {
                        const area = r.width * r.height;
                        if (area > bestArea) {
                            bestArea = area;
                            best = el;
                        }
                    }
                }
                return best;
            }

            function tagTopSpacersAndMasks() {
                const vw = window.innerWidth || 340;
                const scroller = findMainScroller();
                if (scroller) {
                    let cur = scroller;
                    for (let d = 0; d < 12 && cur && cur !== document.body; d++) {
                        if (!isInsideSidenav(cur) &&
                            cur.getAttribute('data-gb-pill') !== '1' &&
                            !(cur.closest && cur.closest('[data-gb-pill="1"]'))) {
                            const r = cur.getBoundingClientRect();
                            const cs = getComputedStyle(cur);

                            const maskVal = cs.maskImage || cs.webkitMaskImage || '';
                            if (maskVal && maskVal !== 'none') {
                                setAttrIfChanged(cur, 'data-gb-top-mask', '1');
                            }

                            if ((parseFloat(cs.paddingTop) || 0) >= 12) {
                                setAttrIfChanged(cur, 'data-gb-top-pad', '1');
                            }

                            if (r.top > 6) {
                                if ((parseFloat(cs.marginTop) || 0) > 4 ||
                                    (cs.position !== 'static' && (parseFloat(cs.top) || 0) > 4)) {
                                    setAttrIfChanged(cur, 'data-gb-top-offset', '1');
                                }

                                const parent = getParent(cur);
                                if (parent && parent !== document.body) {
                                    const parentRect = parent.getBoundingClientRect();
                                    const parentCS = getComputedStyle(parent);
                                    if (parentCS.display && parentCS.display.includes('grid') && (r.top - parentRect.top) > 12) {
                                        setAttrIfChanged(parent, 'data-gb-top-grid', '1');
                                    }

                                    for (const sib of parent.children) {
                                        if (sib === cur) break;
                                        if (isInsideSidenav(sib)) continue;
                                        if (isOrContainsInput(sib)) continue;
                                        if (sib.querySelector && sib.querySelector('[contenteditable="true"], textarea, [role="textbox"]')) continue;
                                        const sr = sib.getBoundingClientRect();
                                        if (sr.height >= 14 && sr.bottom <= r.top + 8) {
                                            const txt = (sib.textContent || '').trim();
                                            const hasUI = sib.querySelector && sib.querySelector('button, a, img');
                                            if (txt === '' && !hasUI) {
                                                setAttrIfChanged(sib, 'data-gb-top-empty', '1');
                                            } else {
                                                tagHide(sib, 'header');
                                            }
                                        }
                                    }
                                }
                            }
                        }
                        cur = getParent(cur);
                    }
                }

                const nodes = [];
                collectAll(document, 'main, chat-window, chat-window-content, infinite-scroller, div, section', nodes);
                for (const el of nodes) {
                    if (isInsideSidenav(el)) continue;
                    if (isOrContainsInput(el)) continue;
                    if (el.getAttribute('data-gb-pill') === '1' || (el.closest && el.closest('[data-gb-pill="1"]'))) continue;

                    const r = el.getBoundingClientRect();
                    if (r.width < vw * 0.6 || r.height <= 0) continue;

                    const cs = getComputedStyle(el);
                    if (r.top <= 80) {
                        const maskVal = cs.maskImage || cs.webkitMaskImage || '';
                        if (maskVal && maskVal !== 'none') {
                            setAttrIfChanged(el, 'data-gb-top-mask', '1');
                        }
                    }

                    if (r.top >= -4 && r.top <= 16 && r.height >= 16 && r.height <= 96) {
                        const txt = (el.textContent || '').trim();
                        const hasInteractive = el.querySelector && el.querySelector('button, a, input, textarea, [contenteditable="true"], img');
                        const bgImg = cs.backgroundImage || '';
                        if (txt === '' && !hasInteractive && (bgImg.includes('gradient') || cs.pointerEvents === 'none')) {
                            setAttrIfChanged(el, 'data-gb-top-gradient', '1');
                        }
                    }

                    if (r.top >= -4 && r.top <= 24 && r.height >= 150) {
                        const pt = parseFloat(cs.paddingTop) || 0;
                        if (pt >= 32) {
                            setAttrIfChanged(el, 'data-gb-top-pad', '1');
                        }
                    }
                }
            }

            function findAndTagChrome() {
                const vw = window.innerWidth || 420;

                const headerCandidates = [];
                collectAll(document, 'header, [role="banner"], bard-header, top-bar-actions', headerCandidates);
                for (const el of headerCandidates) {
                    if (isInsideSidenav(el)) continue;
                    if (el.querySelector && el.querySelector('[contenteditable="true"], textarea, [role="textbox"]')) continue;
                    const r = el.getBoundingClientRect();
                    if (r.top >= -4 && r.top <= 28 && r.height >= 24 && r.height <= 110 && r.width >= 120) {
                        tagHide(el, 'header');
                    }
                }

                const allEls = [];
                collectAll(document, 'a, button, span, div, [role="button"]', allEls);
                for (const el of allEls) {
                    if (isInsideSidenav(el)) continue;
                    const r0 = el.getBoundingClientRect();
                    if (r0.top < -4 || r0.top >= 80 || r0.height <= 0) continue;
                    const t = (el.textContent || '').trim();

                    if (t === '下载应用' || t === 'Download app') {
                        let permTarget = el;
                        let cur = el;
                        for (let d = 0; d < 4 && cur && cur !== document.body; d++) {
                            const r = cur.getBoundingClientRect();
                            if ((cur.tagName === 'BUTTON' || cur.tagName === 'A' || cur.getAttribute('role') === 'button') &&
                                r.width < 180 && r.height < 60) {
                                permTarget = cur;
                                break;
                            }
                            cur = getParent(cur);
                        }
                        tagPermHide(permTarget);

                        const bestHeader = findHeaderAncestor(el);
                        if (bestHeader) tagHide(bestHeader, 'header');
                    }

                    if (t.includes('Gemini')) {
                        const bestHeader = findHeaderAncestor(el);
                        if (bestHeader) tagHide(bestHeader, 'header');
                    }
                }

                const topActions = [];
                collectAll(document, 'button, a, [role="button"]', topActions);
                for (const btn of topActions) {
                    if (isInsideSidenav(btn)) continue;
                    const r = btn.getBoundingClientRect();
                    if (r.top < -4 || r.top >= 80 || r.height <= 0) continue;

                    const label = [
                        btn.getAttribute('aria-label') || '',
                        btn.getAttribute('title') || '',
                        btn.getAttribute('data-tooltip') || '',
                        btn.getAttribute('mattooltip') || '',
                    ].join(' ');
                    const href = btn.getAttribute('href') || '';
                    const txt = (btn.textContent || '').trim();

                    if (label.includes('菜单') || label.includes('Menu') || (r.left < 70 && r.top < 70)) {
                        const bestHeader = findHeaderAncestor(btn);
                        if (bestHeader) tagHide(bestHeader, 'header');
                    }

                    if (label.includes('临时') || label.includes('Temporary') || label.includes('Incognito') ||
                        (r.left > 80 && r.left > vw * 0.55 && r.width <= 48 && r.height <= 48 && txt.length === 0)) {
                        tagPermHide(btn);
                    }

                    if (r.right >= vw - 80) {
                        const img = btn.querySelector('img');
                        const imgSrc = img ? (img.getAttribute('src') || '') : '';
                        const imgRadius = img ? (parseFloat(getComputedStyle(img).borderRadius) || 0) : 0;
                        const isAvatar = href.includes('accounts.google.com') ||
                                         label.includes('Google') || label.includes('账号') || label.includes('账户') || label.includes('Account') ||
                                         imgSrc.includes('googleusercontent.com') ||
                                         (img && imgRadius >= 12 && r.width <= 48);
                        if (isAvatar) {
                            tagPermHide(btn);
                        }
                    }
                }

                const modeBtns = [];
                collectAll(document, 'button, [role="tab"], [role="radio"], a', modeBtns);
                for (const btn of modeBtns) {
                    const t = (btn.textContent || '').trim();
                    if (t === '对话' || t === 'Chat') {
                        let cur = getParent(btn);
                        for (let d = 0; d < 4 && cur && cur !== document.body; d++) {
                            const r = cur.getBoundingClientRect();
                            const text = cur.textContent || '';
                            const hasPair = (text.includes('对话') && text.includes('任务')) ||
                                            (text.includes('Chat') && text.includes('Task'));
                            const hasEditor = cur.querySelector('[contenteditable="true"], textarea, [role="textbox"]');
                            if (hasPair && !hasEditor && r.height >= 24 && r.height <= 76 && r.width <= 320) {
                                tagHide(cur, 'mode-toggle');
                                break;
                            }
                            cur = getParent(cur);
                        }
                    }
                }

                const hdrTagged = [];
                collectAll(document, '[data-gb-hide="header"]', hdrTagged);
                for (const el of hdrTagged) {
                    let anc = getParent(el);
                    let hasTaggedAnc = false;
                    while (anc && anc !== document.body && anc !== document.documentElement) {
                        if (anc.getAttribute && anc.getAttribute('data-gb-hide') === 'header') {
                            hasTaggedAnc = true;
                            break;
                        }
                        anc = getParent(anc);
                    }
                    if (hasTaggedAnc) {
                        el.removeAttribute('data-gb-hide');
                    }
                }

                tagTopSpacersAndMasks();
            }

            function syncPageTheme() {
                const selectors = ['infinite-scroller', 'chat-window-content', 'chat-window', 'main.chat-app', 'chat-app'];
                const candidates = [];
                for (const sel of selectors) {
                    const el = document.querySelector(sel);
                    if (el) candidates.push(el);
                }
                if (document.body) candidates.push(document.body);
                if (document.documentElement) candidates.push(document.documentElement);

                let r = 255, g = 255, b = 255;
                let found = false;
                const re = /rgba?\\(\\s*(\\d+)\\s*,\\s*(\\d+)\\s*,\\s*(\\d+)(?:\\s*,\\s*([\\d.]+))?\\s*\\)/i;
                for (const el of candidates) {
                    const bg = getComputedStyle(el).backgroundColor || '';
                    const m = re.exec(bg);
                    if (m) {
                        const a = m[4] !== undefined ? parseFloat(m[4]) : 1;
                        if (a >= 0.5) {
                            r = parseInt(m[1], 10);
                            g = parseInt(m[2], 10);
                            b = parseInt(m[3], 10);
                            found = true;
                            break;
                        }
                    }
                }
                if (!found && document.body && typeof document.body.className === 'string' && document.body.className.includes('dark-theme')) {
                    r = 19; g = 19; b = 20;
                }
                const rgbStr = 'rgb(' + r + ', ' + g + ', ' + b + ')';
                const isDark = (0.299 * r + 0.587 * g + 0.114 * b) < 128;
                document.documentElement.style.setProperty('--gb-page-bg', rgbStr);
                document.documentElement.classList.toggle('gb-dark', isDark);

                const key = rgbStr + '|' + isDark;
                if (window.__gbLastThemeKey !== key) {
                    window.__gbLastThemeKey = key;
                    try {
                        const h = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.gbTheme;
                        if (h) h.postMessage({ r: r, g: g, b: b, isDark: isDark });
                    } catch (_) {}
                }
            }

            function isSidenavOpen() {
                const drawers = [];
                collectAll(document, 'mat-sidenav, bard-sidenav, .mat-drawer', drawers);
                for (const d of drawers) {
                    if (d.classList && d.classList.contains('mat-drawer-opened')) return true;
                    const r = d.getBoundingClientRect();
                    if (r.width > 120 && r.left >= -5 && r.right > 80) return true;
                }
                const panes = document.querySelectorAll('.cdk-overlay-pane');
                for (const p of panes) {
                    const r = p.getBoundingClientRect();
                    if (r.height > 40 && r.width > 80) return true;
                }
                return false;
            }

            function findConversationTurns() {
                const scope = findMainScroller() || document.querySelector('main') || document.body;
                if (!scope) return [];

                const raw1 = [];
                collectAll(scope, 'user-query', raw1);
                let matched = raw1.filter(el => {
                    if (isInsideSidenav(el)) return false;
                    const r = el.getBoundingClientRect();
                    return r.height > 0 && r.width > 0;
                });

                if (matched.length === 0) {
                    const raw2 = [];
                    collectAll(scope, '.conversation-container, [data-test-id="user-query"], [class*="user-query"], [data-message-author-role="user"]', raw2);
                    const filtered = raw2.filter(el => {
                        if (isInsideSidenav(el)) return false;
                        const r = el.getBoundingClientRect();
                        return r.height > 0 && r.width > 0;
                    });
                    matched = filtered.filter(el => !filtered.some(other => other !== el && other.contains(el)));
                }

                matched.sort((a, b) => a.getBoundingClientRect().top - b.getBoundingClientRect().top);
                return matched;
            }

            function getTurnLabel(el, idx) {
                const q = el.querySelector && el.querySelector('.query-text, user-query-content, [class*="query-text"], p');
                let txt = (q ? q.textContent : el.textContent) || '';
                txt = txt.replace(/^\\s*(你说|You said)[:：]?\\s*/i, '').replace(/\\s+/g, ' ').trim();
                if (!txt) return '第 ' + (idx + 1) + ' 轮对话';
                if (txt.length > 20) txt = txt.slice(0, 20) + '…';
                return (idx + 1) + '. ' + txt;
            }

            function getVisibleHeaderHeight() {
                if (window.__gbCleanMode) return 0;
                const hdrs = [];
                collectAll(document, '[data-gb-hide="header"]', hdrs);
                let maxH = 0;
                for (const h of hdrs) {
                    const r = h.getBoundingClientRect();
                    if (r.height > maxH) maxH = Math.round(r.height);
                }
                return maxH;
            }

            function findScrollBoxFor(el) {
                let cur = el ? getParent(el) : null;
                while (cur && cur !== document.documentElement) {
                    if (cur.scrollHeight > cur.clientHeight + 4) {
                        const oy = getComputedStyle(cur).overflowY || '';
                        if (/auto|scroll|overlay/i.test(oy)) return cur;
                    }
                    cur = getParent(cur);
                }
                return findMainScroller() || document.scrollingElement || document.documentElement;
            }

            function ensureRailDOM() {
                if (!document.body) return null;
                let rail = document.getElementById('gb-turn-rail');
                if (!rail) {
                    rail = document.createElement('div');
                    rail.id = 'gb-turn-rail';
                    rail.className = 'gb-hidden';
                    document.body.appendChild(rail);
                }
                let tip = document.getElementById('gb-turn-tip');
                if (!tip) {
                    tip = document.createElement('div');
                    tip.id = 'gb-turn-tip';
                    document.body.appendChild(tip);
                }
                return { rail: rail, tip: tip };
            }

            function updateActiveTurnDot() {
                if (Date.now() < (window.__gbManualActiveUntil || 0)) return;
                const rail = document.getElementById('gb-turn-rail');
                const turns = window.__gbTurnEls || [];
                if (!rail || turns.length === 0) return;

                const scrollBox = findScrollBoxFor(turns[0]);
                const scTop = (!scrollBox || scrollBox === document.documentElement || scrollBox === document.body)
                    ? 0
                    : scrollBox.getBoundingClientRect().top;

                let activeIdx = 0;
                if (scrollBox && (scrollBox.scrollTop + scrollBox.clientHeight >= scrollBox.scrollHeight - 18)) {
                    activeIdx = turns.length - 1;
                } else {
                    const threshold = scTop + getVisibleHeaderHeight() + 56;
                    for (let i = 0; i < turns.length; i++) {
                        if (turns[i].getBoundingClientRect().top <= threshold) {
                            activeIdx = i;
                        }
                    }
                }

                const btns = rail.querySelectorAll('.gb-turn-dot-btn');
                for (let i = 0; i < btns.length; i++) {
                    const isActive = i === activeIdx;
                    btns[i].classList.toggle('is-active', isActive);
                    if (isActive && rail.scrollHeight > rail.clientHeight) {
                        btns[i].scrollIntoView({ block: 'nearest' });
                    }
                }
            }

            function updateTurnRail() {
                const dom = ensureRailDOM();
                if (!dom) return;
                const rail = dom.rail;
                const tip = dom.tip;

                const turns = findConversationTurns();
                window.__gbTurnEls = turns;

                if (turns.length === 0 || isSidenavOpen()) {
                    rail.classList.add('gb-hidden');
                    tip.classList.remove('visible');
                    return;
                }
                rail.classList.remove('gb-hidden');

                const scrollBox = findScrollBoxFor(turns[0]);
                if (scrollBox && !scrollBox.__gbTurnScrollBound) {
                    scrollBox.__gbTurnScrollBound = true;
                    scrollBox.addEventListener('scroll', () => {
                        if (window.__gbTurnScrollRaf) return;
                        window.__gbTurnScrollRaf = true;
                        requestAnimationFrame(() => {
                            window.__gbTurnScrollRaf = false;
                            updateActiveTurnDot();
                        });
                    }, { passive: true });
                }

                const labels = [];
                for (let i = 0; i < turns.length; i++) {
                    labels.push(getTurnLabel(turns[i], i));
                }
                const sig = turns.length + '::' + labels.join('|');
                if (window.__gbLastTurnSig !== sig) {
                    window.__gbLastTurnSig = sig;
                    rail.textContent = '';
                    for (let i = 0; i < turns.length; i++) {
                        const idx = i;
                        const label = labels[i];
                        const btn = document.createElement('button');
                        btn.type = 'button';
                        btn.className = 'gb-turn-dot-btn';
                        const dot = document.createElement('span');
                        dot.className = 'gb-turn-dot';
                        btn.appendChild(dot);

                        btn.addEventListener('mouseenter', () => {
                            const vw = window.innerWidth || 340;
                            const vh = window.innerHeight || 400;
                            const br = btn.getBoundingClientRect();
                            tip.textContent = label;
                            tip.style.right = Math.max(18, Math.round(vw - br.left + 8)) + 'px';
                            tip.style.left = 'auto';
                            const centerY = Math.min(vh - 28, Math.max(16, Math.round(br.top + br.height / 2 - 12)));
                            tip.style.top = centerY + 'px';
                            tip.classList.add('visible');
                        });
                        btn.addEventListener('mouseleave', () => {
                            tip.classList.remove('visible');
                        });
                        btn.addEventListener('click', () => {
                            tip.classList.remove('visible');
                            const curTurns = window.__gbTurnEls || [];
                            const target = curTurns[idx];
                            if (!target) return;
                            window.__gbManualActiveIdx = idx;
                            window.__gbManualActiveUntil = Date.now() + 450;
                            const btns = rail.querySelectorAll('.gb-turn-dot-btn');
                            for (let j = 0; j < btns.length; j++) {
                                btns[j].classList.toggle('is-active', j === idx);
                            }
                            const sb = findScrollBoxFor(target);
                            if (sb && typeof sb.scrollTo === 'function') {
                                const tRect = target.getBoundingClientRect();
                                const scTop = (sb === document.documentElement || sb === document.body)
                                    ? 0
                                    : sb.getBoundingClientRect().top;
                                const destTop = Math.max(0, sb.scrollTop + (tRect.top - scTop) - (getVisibleHeaderHeight() + 8));
                                sb.scrollTo({ top: destTop, behavior: 'smooth' });
                            } else if (typeof target.scrollIntoView === 'function') {
                                target.scrollIntoView({ behavior: 'smooth', block: 'start' });
                            }
                        });
                        rail.appendChild(btn);
                    }
                }

                updateActiveTurnDot();
            }

            function applyHideState() {
                document.documentElement.classList.toggle('gb-clean', !!window.__gbCleanMode);

                const inputSafe = [];
                collectAll(document, 'input-container, input-area-v2, .input-area-container, .bottom-container', inputSafe);
                for (const node of inputSafe) {
                    let cur = node;
                    while (cur && cur !== document.body && cur !== document.documentElement) {
                        const tag = (cur.tagName || '').toUpperCase();
                        if (tag === 'CHAT-WINDOW' || tag === 'MAIN') break;
                        if (cur.hasAttribute) {
                            if (cur.hasAttribute('data-gb-hide')) cur.removeAttribute('data-gb-hide');
                            if (cur.hasAttribute('data-gb-perm-hide')) cur.removeAttribute('data-gb-perm-hide');
                            if (cur.hasAttribute('data-gb-top-empty')) cur.removeAttribute('data-gb-top-empty');
                            if (cur.hasAttribute('data-gb-top-gradient')) cur.removeAttribute('data-gb-top-gradient');
                        }
                        if (cur.style && cur.style.getPropertyValue('display') === 'none') {
                            cur.style.removeProperty('display');
                        }
                        cur = getParent(cur);
                    }
                }

                const permTagged = [];
                collectAll(document, '[data-gb-perm-hide="1"]', permTagged);
                for (const el of permTagged) {
                    if (isOrContainsInput(el)) {
                        el.removeAttribute('data-gb-perm-hide');
                        if (el.style && el.style.getPropertyValue('display') === 'none') {
                            el.style.removeProperty('display');
                        }
                        continue;
                    }
                    setImp(el, 'display', 'none');
                }

                const tagged = [];
                collectAll(document, '[data-gb-hide]', tagged);
                for (const el of tagged) {
                    if (isProtectedFromHide(el, el.getAttribute('data-gb-hide'))) {
                        el.removeAttribute('data-gb-hide');
                        if (el.style && el.style.getPropertyValue('display') === 'none') {
                            el.style.removeProperty('display');
                        }
                        continue;
                    }
                    if (window.__gbCleanMode) {
                        setImp(el, 'display', 'none');
                    } else {
                        if (el.style.getPropertyValue('display') === 'none') {
                            el.style.removeProperty('display');
                        }
                    }
                }

                const chatApps = [];
                collectAll(document, 'chat-app', chatApps);
                for (const el of chatApps) {
                    setImp(el, 'padding-top', '0px');
                    setImp(el, 'margin-top', '0px');
                }

                const topPads = [];
                collectAll(document, '[data-gb-top-pad="1"]', topPads);
                for (const el of topPads) {
                    if (el.tagName === 'CHAT-APP') continue;
                    if (window.__gbCleanMode) {
                        setImp(el, 'padding-top', '2px');
                    } else if (el.style.getPropertyValue('padding-top') === '2px') {
                        el.style.removeProperty('padding-top');
                    }
                }

                const topOffsets = [];
                collectAll(document, '[data-gb-top-offset="1"]', topOffsets);
                for (const el of topOffsets) {
                    if (window.__gbCleanMode) {
                        setImp(el, 'margin-top', '0px');
                        setImp(el, 'top', '0px');
                    } else {
                        if (el.style.getPropertyValue('margin-top') === '0px') {
                            el.style.removeProperty('margin-top');
                        }
                        if (el.style.getPropertyValue('top') === '0px') {
                            el.style.removeProperty('top');
                        }
                    }
                }
            }

            function runAll() {
                syncPageTheme();
                findAndTagChrome();
                applyHideState();
                updateTurnRail();
                tagInputStructure();
                ensureSidebarScrollable();
            }

            window.__gbSetCleanMode = function(enabled) {
                window.__gbCleanMode = !!enabled;
                runAll();
            };

            let runTimer = null;
            let runPending = false;
            function scheduleRunAll() {
                if (document.hidden) {
                    runPending = true;
                    return;
                }
                if (runTimer) {
                    runPending = true;
                    return;
                }
                runTimer = setTimeout(() => {
                    runTimer = null;
                    runPending = false;
                    if (!document.hidden) runAll();
                    if (runPending && !document.hidden) scheduleRunAll();
                }, 200);
            }

            if (!window.__gbVisBound) {
                window.__gbVisBound = true;
                document.addEventListener('visibilitychange', () => {
                    if (!document.hidden) {
                        runPending = false;
                        runAll();
                    }
                });
            }

            function bindMenuWheelFallback() {
                if (window.__gbMenuWheelBound) return;
                window.__gbMenuWheelBound = true;
                document.addEventListener('wheel', (e) => {
                    const rawTarget = e.target;
                    const t = (rawTarget && rawTarget.nodeType === 3) ? rawTarget.parentElement : rawTarget;
                    if (!t) return;

                    const menuSelector = '.cdk-overlay-pane, mat-bottom-sheet-container, [role="menu"], [role="listbox"], [role="dialog"], bard-sidenav, mat-sidenav, .mat-drawer';
                    let menuRoot = (t.closest && t.closest(menuSelector)) || null;
                    if (!menuRoot && !isInsideSidenav(t)) return;
                    if (!menuRoot) {
                        let cur = t;
                        while (cur && cur !== document.body && cur !== document.documentElement) {
                            const tag = (cur.tagName || '').toUpperCase();
                            const role = (cur.getAttribute && cur.getAttribute('role')) || '';
                            if (tag === 'BARD-SIDENAV' || tag === 'MAT-SIDENAV' || tag === 'ASIDE' || role === 'navigation' ||
                                (typeof cur.className === 'string' && cur.className.includes('mat-drawer'))) {
                                menuRoot = cur;
                                break;
                            }
                            cur = getParent(cur);
                        }
                        if (!menuRoot) menuRoot = document.body;
                    }

                    let targetScroll = null;
                    let fallbackScroll = null;
                    let walk = t;
                    while (walk && walk !== document.body && walk !== document.documentElement) {
                        if (walk.scrollHeight > walk.clientHeight + 2) {
                            if (!fallbackScroll) fallbackScroll = walk;
                            const canDown = e.deltaY > 0 && walk.scrollTop < walk.scrollHeight - walk.clientHeight - 1;
                            const canUp = e.deltaY < 0 && walk.scrollTop > 0;
                            if (canDown || canUp || e.deltaY === 0) {
                                targetScroll = walk;
                                break;
                            }
                        }
                        if (walk === menuRoot) break;
                        walk = getParent(walk);
                    }

                    if (!targetScroll && menuRoot) {
                        const candidates = [menuRoot];
                        if (menuRoot.querySelectorAll) {
                            const desc = menuRoot.querySelectorAll('*');
                            for (const d of desc) candidates.push(d);
                        }
                        let bestGap = 0;
                        let bestAnyGap = 0;
                        let bestAny = null;
                        for (const c of candidates) {
                            const r = c.getBoundingClientRect();
                            if (r.height <= 40 || r.width <= 40) continue;
                            const gap = c.scrollHeight - c.clientHeight;
                            if (gap <= 2) continue;
                            if (gap > bestAnyGap) {
                                bestAnyGap = gap;
                                bestAny = c;
                            }
                            const canDown = e.deltaY > 0 && c.scrollTop < c.scrollHeight - c.clientHeight - 1;
                            const canUp = e.deltaY < 0 && c.scrollTop > 0;
                            if ((canDown || canUp) && gap > bestGap) {
                                bestGap = gap;
                                targetScroll = c;
                            }
                        }
                        if (!targetScroll) targetScroll = fallbackScroll || bestAny;
                    }
                    if (!targetScroll) targetScroll = fallbackScroll;

                    if (targetScroll && e.deltaY !== 0) {
                        const oy = getComputedStyle(targetScroll).overflowY || '';
                        if (oy === 'hidden' || oy === 'clip') {
                            setImp(targetScroll, 'overflow-y', 'auto');
                        }
                        targetScroll.scrollTop += e.deltaY;
                        e.preventDefault();
                        e.stopPropagation();
                    }
                }, { passive: false, capture: true });
            }

            bindMenuWheelFallback();
            runAll();
            setTimeout(runAll, 400);
            setTimeout(runAll, 1200);
            setTimeout(runAll, 2500);

            const observer = new MutationObserver(scheduleRunAll);
            if (document.body) {
                observer.observe(document.body, { childList: true, subtree: true });
            }
        })();
        """
    }

    init(
        isPrimary: Bool = false,
        url: URL? = URL(string: "https://gemini.google.com/app"),
        offsetIndex: Int = 0
    ) {
        self.isPrimary = isPrimary
        let initialRect = NSRect(origin: .zero, size: Self.defaultSize)
        self.panel = FloatingPanel(contentRect: initialRect)

        let config = Self.makeDefaultConfiguration()
        self.webView = WKWebView(frame: .zero, configuration: config)

        self.uploadButton = Self.makeSymbolButton(
            symbolName: "paperclip",
            fallbackTitle: "+",
            toolTip: "上传图片或文件"
        )
        self.micButton = Self.makeSymbolButton(
            symbolName: "mic",
            fallbackTitle: "语",
            toolTip: "语音输入"
        )
        self.newChatButton = Self.makeSymbolButton(
            symbolName: "square.and.pencil",
            fallbackTitle: "新",
            toolTip: "新建对话"
        )
        self.cleanModeButton = Self.makeSymbolButton(
            symbolName: "eye.slash",
            fallbackTitle: "简",
            toolTip: "切换精简界面（隐藏网页顶栏与对话/任务）"
        )
        self.zoomOutButton = Self.makeSymbolButton(
            symbolName: "minus.magnifyingglass",
            fallbackTitle: "-",
            toolTip: "缩小界面 (⌘-)"
        )
        self.zoomResetButton = NSButton(title: "77%", target: nil, action: nil)
        self.zoomInButton = Self.makeSymbolButton(
            symbolName: "plus.magnifyingglass",
            fallbackTitle: "+",
            toolTip: "放大界面 (⌘+)"
        )
        self.pinButton = Self.makeSymbolButton(
            symbolName: "pin.fill",
            fallbackTitle: "钉",
            toolTip: "切换置顶悬浮"
        )
        self.reloadButton = Self.makeSymbolButton(
            symbolName: "arrow.clockwise",
            fallbackTitle: "↻",
            toolTip: "刷新页面"
        )
        self.newWindowButton = Self.makeSymbolButton(
            symbolName: "plus",
            fallbackTitle: "+",
            toolTip: "新建悬浮窗口"
        )

        super.init()

        let weakHandler = WeakScriptHandler(target: self)
        if Self.debugEnabled {
            webView.configuration.userContentController.add(weakHandler, name: "gbDebug")
        }
        webView.configuration.userContentController.add(weakHandler, name: "gbTheme")
        webView.customUserAgent = Self.safariUserAgent
        webView.allowsBackForwardNavigationGestures = true
        webView.uiDelegate = self
        webView.navigationDelegate = self

        let savedZoom = Self.savedPageZoom()
        applyZoom(savedZoom, persist: false)

        setupToolbarControls()
        attachContent()
        panel.delegate = self

        positionOnCurrentScreen(offsetIndex: offsetIndex)
        hasPositionedOnce = true

        if let url {
            webView.load(URLRequest(url: url))
        }
    }

    static func savedPageZoom() -> Double {
        let stored = UserDefaults.standard.double(forKey: pageZoomKey)
        if stored >= minZoom && stored <= maxZoom {
            return stored
        }
        return defaultZoom
    }

    private static func makeDefaultConfiguration() -> WKWebViewConfiguration {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.preferences.javaScriptCanOpenWindowsAutomatically = true

        let userScript = WKUserScript(
            source: makeCompactScript(initialCleanMode: isCleanModeEnabled),
            injectionTime: .atDocumentEnd,
            forMainFrameOnly: true
        )
        config.userContentController.addUserScript(userScript)
        return config
    }

    private static func makeSymbolButton(
        symbolName: String,
        fallbackTitle: String,
        toolTip: String
    ) -> NSButton {
        let config = NSImage.SymbolConfiguration(pointSize: 11.5, weight: .medium)
        let button: NSButton
        if let img = NSImage(systemSymbolName: symbolName, accessibilityDescription: toolTip)?.withSymbolConfiguration(config) {
            img.isTemplate = true
            button = NSButton(image: img, target: nil, action: nil)
            button.title = ""
            button.alternateTitle = ""
            button.imagePosition = .imageOnly
        } else {
            button = NSButton(title: fallbackTitle, target: nil, action: nil)
            button.font = .systemFont(ofSize: 11, weight: .medium)
            button.imagePosition = .noImage
        }
        button.translatesAutoresizingMaskIntoConstraints = false
        button.isBordered = false
        button.bezelStyle = .regularSquare
        button.toolTip = toolTip
        return button
    }

    private func setupToolbarControls() {
        toolbarView.translatesAutoresizingMaskIntoConstraints = false

        uploadButton.target = self
        uploadButton.action = #selector(clickUploadAction)

        micButton.target = self
        micButton.action = #selector(clickMicAction)

        newChatButton.target = self
        newChatButton.action = #selector(newChatAction)

        cleanModeButton.target = self
        cleanModeButton.action = #selector(toggleCleanModeAction)

        zoomOutButton.target = self
        zoomOutButton.action = #selector(zoomOutAction)

        zoomResetButton.translatesAutoresizingMaskIntoConstraints = false
        zoomResetButton.isBordered = false
        zoomResetButton.imagePosition = .noImage
        zoomResetButton.target = self
        zoomResetButton.action = #selector(zoomResetAction)
        zoomResetButton.font = .monospacedDigitSystemFont(ofSize: 10.5, weight: .medium)
        zoomResetButton.contentTintColor = .secondaryLabelColor
        zoomResetButton.toolTip = "点击恢复默认缩放 77% (⌘0)"

        zoomInButton.target = self
        zoomInButton.action = #selector(zoomInAction)

        pinButton.target = self
        pinButton.action = #selector(togglePin)

        reloadButton.target = self
        reloadButton.action = #selector(reloadPage)

        newWindowButton.target = self
        newWindowButton.action = #selector(createNewWindow)

        updatePinAppearance()
        updateCleanModeAppearance()
        updateZoomLabel(Double(webView.pageZoom))

        let spacer = NSView()
        spacer.translatesAutoresizingMaskIntoConstraints = false

        let stack = NSStackView(views: [
            spacer,
            uploadButton,
            micButton,
            newChatButton,
            cleanModeButton,
            zoomOutButton,
            zoomResetButton,
            zoomInButton,
            pinButton,
            reloadButton,
            newWindowButton,
        ])
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 2

        toolbarView.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: toolbarView.leadingAnchor, constant: 70),
            stack.trailingAnchor.constraint(equalTo: toolbarView.trailingAnchor, constant: -8),
            stack.topAnchor.constraint(equalTo: toolbarView.topAnchor),
            stack.bottomAnchor.constraint(equalTo: toolbarView.bottomAnchor),

            uploadButton.widthAnchor.constraint(equalToConstant: 20),
            uploadButton.heightAnchor.constraint(equalToConstant: 20),
            micButton.widthAnchor.constraint(equalToConstant: 20),
            micButton.heightAnchor.constraint(equalToConstant: 20),
            newChatButton.widthAnchor.constraint(equalToConstant: 20),
            newChatButton.heightAnchor.constraint(equalToConstant: 20),
            cleanModeButton.widthAnchor.constraint(equalToConstant: 20),
            cleanModeButton.heightAnchor.constraint(equalToConstant: 20),
            zoomOutButton.widthAnchor.constraint(equalToConstant: 20),
            zoomOutButton.heightAnchor.constraint(equalToConstant: 20),
            zoomResetButton.widthAnchor.constraint(greaterThanOrEqualToConstant: 30),
            zoomInButton.widthAnchor.constraint(equalToConstant: 20),
            zoomInButton.heightAnchor.constraint(equalToConstant: 20),
            pinButton.widthAnchor.constraint(equalToConstant: 20),
            pinButton.heightAnchor.constraint(equalToConstant: 20),
            reloadButton.widthAnchor.constraint(equalToConstant: 20),
            reloadButton.heightAnchor.constraint(equalToConstant: 20),
            newWindowButton.widthAnchor.constraint(equalToConstant: 20),
            newWindowButton.heightAnchor.constraint(equalToConstant: 20),
        ])
    }

    private func attachContent() {
        let container = NSView(frame: panel.contentView?.bounds ?? NSRect(origin: .zero, size: Self.defaultSize))
        container.autoresizingMask = [.width, .height]

        webView.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(toolbarView)
        container.addSubview(webView)

        NSLayoutConstraint.activate([
            toolbarView.topAnchor.constraint(equalTo: container.topAnchor),
            toolbarView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            toolbarView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            toolbarView.heightAnchor.constraint(equalToConstant: 30),

            webView.topAnchor.constraint(equalTo: toolbarView.bottomAnchor),
            webView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            webView.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])

        panel.contentView = container
        panel.level = isPinned ? .floating : .normal
        applySyncedBackground(r: 248, g: 249, b: 250, isDark: false)
    }

    private func applySyncedBackground(r: CGFloat, g: CGFloat, b: CGFloat, isDark: Bool) {
        let color = NSColor(srgbRed: r / 255.0, green: g / 255.0, blue: b / 255.0, alpha: 1.0)
        panel.backgroundColor = color
        panel.appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)
        toolbarView.wantsLayer = true
        toolbarView.layer?.backgroundColor = color.cgColor
        if let cv = panel.contentView {
            cv.wantsLayer = true
            cv.layer?.backgroundColor = color.cgColor
        }
    }

    func hidePanel() {
        panel.orderOut(nil)
    }

    func toggleVisibility() {
        if panel.isVisible {
            hidePanel()
        } else {
            showOnCurrentScreen()
        }
    }

    func showOnCurrentScreen() {
        if !hasPositionedOnce {
            positionOnCurrentScreen(offsetIndex: 0)
            hasPositionedOnce = true
        }
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
    }

    func applyZoom(_ zoom: Double, persist: Bool = true) {
        let clamped = min(Self.maxZoom, max(Self.minZoom, (zoom * 100).rounded() / 100))
        webView.pageZoom = CGFloat(clamped)
        updateZoomLabel(clamped)
        if persist {
            UserDefaults.standard.set(clamped, forKey: Self.pageZoomKey)
        }
        onZoomChanged?(clamped)
    }

    func syncCleanMode() {
        updateCleanModeAppearance()
        applyCleanModeToWebView()
    }

    private func applyCleanModeToWebView() {
        let enabled = Self.isCleanModeEnabled ? "true" : "false"
        webView.evaluateJavaScript("window.__gbSetCleanMode && window.__gbSetCleanMode(\(enabled));", completionHandler: nil)
    }

    private func updateZoomLabel(_ zoom: Double) {
        let percent = Int((zoom * 100).rounded())
        zoomResetButton.title = "\(percent)%"
    }

    private func updatePinAppearance() {
        let config = NSImage.SymbolConfiguration(pointSize: 11.5, weight: .medium)
        let symbol = isPinned ? "pin.fill" : "pin.slash"
        if let img = NSImage(systemSymbolName: symbol, accessibilityDescription: "置顶")?.withSymbolConfiguration(config) {
            img.isTemplate = true
            pinButton.image = img
        }
        pinButton.contentTintColor = isPinned ? .controlAccentColor : .secondaryLabelColor
    }

    private func updateCleanModeAppearance() {
        let enabled = Self.isCleanModeEnabled
        let config = NSImage.SymbolConfiguration(pointSize: 11.5, weight: .medium)
        let symbol = enabled ? "eye.slash" : "eye"
        if let img = NSImage(systemSymbolName: symbol, accessibilityDescription: "精简界面")?.withSymbolConfiguration(config) {
            img.isTemplate = true
            cleanModeButton.image = img
        }
        cleanModeButton.contentTintColor = enabled ? .controlAccentColor : .secondaryLabelColor
    }

    private func positionOnCurrentScreen(offsetIndex: Int) {
        let mouseLocation = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouseLocation, $0.frame, false) } ?? NSScreen.main
        guard let screen else { return }

        let visible = screen.visibleFrame
        let size = panel.frame.size
        let shift = CGFloat(offsetIndex * 26)
        let origin = NSPoint(
            x: max(visible.minX + 16, visible.maxX - size.width - 8 - shift),
            y: max(visible.minY + 16, visible.maxY - size.height - 6 - shift)
        )
        panel.setFrameOrigin(origin)
    }

    func resetToDefaultFrame() {
        var frame = panel.frame
        frame.size = Self.defaultSize
        panel.setFrame(frame, display: false)
        positionOnCurrentScreen(offsetIndex: 0)
        hasPositionedOnce = true
        showOnCurrentScreen()
    }

    @objc private func clickUploadAction() {
        webView.evaluateJavaScript("window.__gbClickUpload && window.__gbClickUpload();", completionHandler: nil)
    }

    @objc private func clickMicAction() {
        webView.evaluateJavaScript("window.__gbClickMic && window.__gbClickMic();", completionHandler: nil)
    }

    @objc private func newChatAction() {
        if let url = URL(string: "https://gemini.google.com/app") {
            webView.load(URLRequest(url: url))
        }
    }

    @objc private func toggleCleanModeAction() {
        let next = !Self.isCleanModeEnabled
        Self.isCleanModeEnabled = next
        syncCleanMode()
        onCleanModeToggled?(next)
    }

    @objc func zoomInAction() {
        applyZoom(Double(webView.pageZoom) + 0.05)
    }

    @objc func zoomOutAction() {
        applyZoom(Double(webView.pageZoom) - 0.05)
    }

    @objc func zoomResetAction() {
        applyZoom(Self.defaultZoom)
    }

    @objc private func togglePin() {
        isPinned.toggle()
        panel.level = isPinned ? .floating : .normal
        updatePinAppearance()
    }

    @objc private func reloadPage() {
        webView.reload()
    }

    @objc private func createNewWindow() {
        onRequestNewWindow?()
    }

    func windowWillClose(_ notification: Notification) {
        if Self.debugEnabled {
            webView.configuration.userContentController.removeScriptMessageHandler(forName: "gbDebug")
        }
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "gbTheme")
        onWindowClosed?(self)
    }

    private static func shouldStayInApp(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = url.host?.lowercased(), !host.isEmpty else {
            return true
        }
        if host == "gemini.google.com" ||
            host == "bard.google.com" ||
            host == "accounts.google.com" ||
            host.hasPrefix("accounts.google.") ||
            host == "accounts.youtube.com" ||
            host == "myaccount.google.com" ||
            host == "consent.google.com" ||
            host == "gds.google.com" ||
            host == "ogs.google.com" {
            return true
        }
        return false
    }

    // MARK: - WKScriptMessageHandler

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        if Self.debugEnabled, message.name == "gbDebug", let json = message.body as? String {
            try? json.write(toFile: "/tmp/geminibar_dom.json", atomically: true, encoding: .utf8)
            return
        }
        if message.name == "gbTheme", let dict = message.body as? [String: Any] {
            let r = (dict["r"] as? NSNumber)?.doubleValue ?? 255.0
            let g = (dict["g"] as? NSNumber)?.doubleValue ?? 255.0
            let b = (dict["b"] as? NSNumber)?.doubleValue ?? 255.0
            let isDark = (dict["isDark"] as? Bool) ?? false
            DispatchQueue.main.async { [weak self] in
                self?.applySyncedBackground(r: CGFloat(r), g: CGFloat(g), b: CGFloat(b), isDark: isDark)
            }
        }
    }

    // MARK: - WKNavigationDelegate

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        applyCleanModeToWebView()
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        if navigationAction.navigationType == .linkActivated,
           navigationAction.targetFrame?.isMainFrame == true,
           let url = navigationAction.request.url,
           let scheme = url.scheme?.lowercased(),
           scheme == "http" || scheme == "https",
           !Self.shouldStayInApp(url) {
            NSWorkspace.shared.open(url)
            decisionHandler(.cancel)
            return
        }
        decisionHandler(.allow)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        let now = Date().timeIntervalSince1970
        guard now - lastWebProcessReloadTime >= 5.0 else { return }
        lastWebProcessReloadTime = now
        if webView.url != nil {
            webView.reload()
        } else if let url = URL(string: "https://gemini.google.com/app") {
            webView.load(URLRequest(url: url))
        }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        let nsError = error as NSError
        if nsError.code == NSURLErrorCancelled { return }
        let safeMsg = error.localizedDescription
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
        let html = """
        <!doctype html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
        <style>
        :root{color-scheme:light dark;--bg:#faf9f9;--fg:#202124;--sub:#5f6368;--btn:#1a73e8;--btnfg:#fff;}
        @media(prefers-color-scheme:dark){:root{--bg:#131314;--fg:#e8eaed;--sub:#9aa0a6;--btn:#8ab4f8;--btnfg:#202124;}}
        body{margin:0;height:100vh;display:flex;flex-direction:column;align-items:center;justify-content:center;padding:24px;box-sizing:border-box;background:var(--bg);color:var(--fg);font-family:-apple-system,BlinkMacSystemFont,sans-serif;text-align:center;}
        h3{margin:0 0 8px;font-size:15px;font-weight:600;}
        p{margin:0 0 16px;font-size:12px;line-height:1.5;color:var(--sub);max-width:260px;}
        a{display:inline-block;padding:7px 16px;border-radius:999px;background:var(--btn);color:var(--btnfg);text-decoration:none;font-size:12px;font-weight:500;}
        </style></head><body>
        <h3>页面加载失败</h3>
        <p>\(safeMsg)</p>
        <a href="https://gemini.google.com/app">重新加载</a>
        </body></html>
        """
        webView.loadHTMLString(html, baseURL: nil)
    }

    // MARK: - WKUIDelegate

    @available(macOS 12.0, *)
    func webView(
        _ webView: WKWebView,
        requestMediaCapturePermissionFor origin: WKSecurityOrigin,
        initiatedByFrame frame: WKFrameInfo,
        type: WKMediaCaptureType,
        decisionHandler: @escaping (WKPermissionDecision) -> Void
    ) {
        decisionHandler(.grant)
    }

    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        if let url = navigationAction.request.url,
           let scheme = url.scheme?.lowercased(),
           scheme == "http" || scheme == "https",
           !Self.shouldStayInApp(url) {
            NSWorkspace.shared.open(url)
            return nil
        }
        let popup = PopupWindowController(configuration: configuration) { [weak self] closed in
            self?.popupControllers.removeAll { $0 === closed }
        }
        popupControllers.append(popup)
        popup.show(relativeTo: panel)
        return popup.webView
    }

    func webViewDidClose(_ webView: WKWebView) {
        if let popup = popupControllers.first(where: { $0.webView === webView }) {
            popup.close()
        }
    }

    func webView(
        _ webView: WKWebView,
        runOpenPanelWith parameters: WKOpenPanelParameters,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping ([URL]?) -> Void
    ) {
        let openPanel = NSOpenPanel()
        openPanel.canChooseFiles = true
        openPanel.canChooseDirectories = parameters.allowsDirectories
        openPanel.allowsMultipleSelection = parameters.allowsMultipleSelection
        openPanel.level = .modalPanel

        NSApp.activate(ignoringOtherApps: true)
        openPanel.beginSheetModal(for: panel) { response in
            completionHandler(response == .OK ? openPanel.urls : nil)
        }
    }
}

final class PopupWindowController: NSObject, WKUIDelegate, NSWindowDelegate {
    let panel: FloatingPanel
    let webView: WKWebView
    private let onClose: (PopupWindowController) -> Void

    init(
        configuration: WKWebViewConfiguration,
        onClose: @escaping (PopupWindowController) -> Void
    ) {
        self.panel = FloatingPanel(contentRect: NSRect(x: 0, y: 0, width: 460, height: 580))
        self.webView = WKWebView(frame: .zero, configuration: configuration)
        self.onClose = onClose
        super.init()

        webView.customUserAgent =
            "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.4 Safari/605.1.15"
        webView.uiDelegate = self
        panel.titlebarAppearsTransparent = false
        panel.titleVisibility = .visible
        panel.title = "登录 / 授权"
        panel.contentView = webView
        panel.delegate = self
    }

    func show(relativeTo parent: NSWindow) {
        let parentFrame = parent.frame
        let origin = NSPoint(x: parentFrame.minX + 20, y: parentFrame.minY + 20)
        panel.setFrameOrigin(origin)
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
    }

    func close() {
        panel.close()
    }

    func webViewDidClose(_ webView: WKWebView) {
        panel.close()
    }

    func windowWillClose(_ notification: Notification) {
        onClose(self)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    static weak var shared: AppDelegate?

    private var statusItem: NSStatusItem?
    private let statusMenu = NSMenu()
    private var cleanModeMenuItem = NSMenuItem()
    private var launchAtLoginItem = NSMenuItem()
    private var zoomMenuItems: [(Double, NSMenuItem)] = []
    private var panels: [GeminiPanelController] = []
    private var hiddenPanelsToRestore: [GeminiPanelController] = []
    private var hotKeyRef: EventHotKeyRef?
    private var eventHandlerRef: EventHandlerRef?

    func applicationDidFinishLaunching(_ notification: Notification) {
        AppDelegate.shared = self
        NSApp.setActivationPolicy(.accessory)

        setupMainMenu()
        setupStatusBar()
        registerGlobalHotKey()

        let primary = createPanel(isPrimary: true, offsetIndex: 0)
        primary.showOnCurrentScreen()
    }

    private func setupMainMenu() {
        let mainMenu = NSMenu()

        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "退出 GeminiBar", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: "编辑")
        editMenu.addItem(withTitle: "撤销", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "重做", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(NSMenuItem.separator())
        editMenu.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "拷贝", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        let viewMenuItem = NSMenuItem()
        let viewMenu = NSMenu(title: "视图")
        viewMenu.addItem(withTitle: "放大界面", action: #selector(zoomInKeyWindow), keyEquivalent: "=")
        viewMenu.addItem(withTitle: "缩小界面", action: #selector(zoomOutKeyWindow), keyEquivalent: "-")
        viewMenu.addItem(withTitle: "恢复默认大小 (77%)", action: #selector(zoomResetKeyWindow), keyEquivalent: "0")
        viewMenuItem.submenu = viewMenu
        mainMenu.addItem(viewMenuItem)

        let windowMenuItem = NSMenuItem()
        let windowMenu = NSMenu(title: "窗口")
        windowMenu.addItem(withTitle: "关闭窗口", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowMenuItem.submenu = windowMenu
        mainMenu.addItem(windowMenuItem)

        NSApp.mainMenu = mainMenu
    }

    private func makeGeminiCircleStarIcon() -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size, flipped: false) { rect in
            let cx = rect.midX
            let cy = rect.midY

            NSColor.black.setStroke()
            let circleRadius: CGFloat = 7.3
            let circleRect = NSRect(
                x: cx - circleRadius,
                y: cy - circleRadius,
                width: circleRadius * 2,
                height: circleRadius * 2
            )
            let circlePath = NSBezierPath(ovalIn: circleRect)
            circlePath.lineWidth = 1.35
            circlePath.stroke()

            let r: CGFloat = 4.9
            let c: CGFloat = 0.72
            let starPath = NSBezierPath()
            starPath.move(to: NSPoint(x: cx, y: cy + r))
            starPath.curve(
                to: NSPoint(x: cx + r, y: cy),
                controlPoint1: NSPoint(x: cx + c, y: cy + c * 2.1),
                controlPoint2: NSPoint(x: cx + c * 2.1, y: cy + c)
            )
            starPath.curve(
                to: NSPoint(x: cx, y: cy - r),
                controlPoint1: NSPoint(x: cx + c * 2.1, y: cy - c),
                controlPoint2: NSPoint(x: cx + c, y: cy - c * 2.1)
            )
            starPath.curve(
                to: NSPoint(x: cx - r, y: cy),
                controlPoint1: NSPoint(x: cx - c, y: cy - c * 2.1),
                controlPoint2: NSPoint(x: cx - c * 2.1, y: cy - c)
            )
            starPath.curve(
                to: NSPoint(x: cx, y: cy + r),
                controlPoint1: NSPoint(x: cx - c * 2.1, y: cy + c),
                controlPoint2: NSPoint(x: cx - c, y: cy + c * 2.1)
            )
            starPath.close()

            NSColor.black.setFill()
            starPath.fill()
            return true
        }
        image.isTemplate = true
        return image
    }

    private func setupStatusBar() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.isVisible = true
        if let button = item.button {
            button.title = ""
            button.image = makeGeminiCircleStarIcon()
            button.imagePosition = .imageOnly
            button.target = self
            button.action = #selector(statusItemClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.toolTip = "左键显示/隐藏 Gemini (⌥G)，右键打开菜单"
        }

        statusMenu.delegate = self

        let toggleItem = NSMenuItem(title: "显示 / 隐藏 Gemini (⌥G)", action: #selector(togglePrimaryPanelAction), keyEquivalent: "")
        toggleItem.target = self

        let newWinItem = NSMenuItem(title: "新建悬浮窗口", action: #selector(newWindowAction), keyEquivalent: "")
        newWinItem.target = self

        cleanModeMenuItem = NSMenuItem(title: "精简界面（隐藏顶栏与任务切换）", action: #selector(toggleCleanModeMenuAction), keyEquivalent: "")
        cleanModeMenuItem.target = self

        let zoomMenuItem = NSMenuItem(title: "界面缩放", action: nil, keyEquivalent: "")
        let zoomSubmenu = NSMenu(title: "界面缩放")
        let presets: [(String, Double)] = [
            ("75%（超紧凑）", 0.75),
            ("77%（默认）", 0.77),
            ("82%", 0.82),
            ("90%", 0.90),
            ("100%（原尺寸）", 1.00),
        ]
        for (title, factor) in presets {
            let mItem = NSMenuItem(title: title, action: #selector(selectZoomPreset(_:)), keyEquivalent: "")
            mItem.target = self
            mItem.representedObject = factor
            zoomSubmenu.addItem(mItem)
            zoomMenuItems.append((factor, mItem))
        }
        zoomMenuItem.submenu = zoomSubmenu

        let resetFrameItem = NSMenuItem(title: "恢复默认大小和位置", action: #selector(resetFrameAction), keyEquivalent: "")
        resetFrameItem.target = self

        launchAtLoginItem = NSMenuItem(title: "开机自启", action: #selector(toggleLaunchAtLogin), keyEquivalent: "")
        launchAtLoginItem.target = self

        let quitItem = NSMenuItem(title: "退出 GeminiBar", action: #selector(quitAppAction), keyEquivalent: "q")
        quitItem.target = self

        statusMenu.addItem(toggleItem)
        statusMenu.addItem(newWinItem)
        statusMenu.addItem(cleanModeMenuItem)
        statusMenu.addItem(zoomMenuItem)
        statusMenu.addItem(resetFrameItem)
        statusMenu.addItem(NSMenuItem.separator())
        statusMenu.addItem(launchAtLoginItem)
        statusMenu.addItem(NSMenuItem.separator())
        statusMenu.addItem(quitItem)

        self.statusItem = item
    }

    private func registerGlobalHotKey() {
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, _, _ -> OSStatus in
                DispatchQueue.main.async {
                    AppDelegate.shared?.togglePrimaryPanelAction()
                }
                return noErr
            },
            1,
            &eventType,
            nil,
            &eventHandlerRef
        )

        let hotKeyID = EventHotKeyID(signature: OSType(0x474D4252), id: 1) // 'GMBR'
        RegisterEventHotKey(
            UInt32(kVK_ANSI_G),
            UInt32(optionKey),
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        cleanModeMenuItem.state = GeminiPanelController.isCleanModeEnabled ? .on : .off
        launchAtLoginItem.state = LaunchAtLoginManager.isEnabled ? .on : .off
        let currentZoom = panels.first.map { Double($0.webView.pageZoom) } ?? GeminiPanelController.savedPageZoom()
        for (factor, item) in zoomMenuItems {
            item.state = abs(currentZoom - factor) < 0.015 ? .on : .off
        }
    }

    private func createPanel(isPrimary: Bool, offsetIndex: Int) -> GeminiPanelController {
        let controller = GeminiPanelController(isPrimary: isPrimary, offsetIndex: offsetIndex)
        controller.onRequestNewWindow = { [weak self] in
            guard let self else { return }
            let extra = self.createPanel(isPrimary: false, offsetIndex: self.panels.count)
            extra.showOnCurrentScreen()
        }
        controller.onWindowClosed = { [weak self] closed in
            guard let self else { return }
            if self.panels.count > 1 {
                self.panels.removeAll { $0 === closed }
            }
        }
        controller.onCleanModeToggled = { [weak self] _ in
            guard let self else { return }
            for panel in self.panels {
                panel.syncCleanMode()
            }
        }
        panels.append(controller)
        return controller
    }

    private func activePanelController() -> GeminiPanelController? {
        if let keyPanel = NSApp.keyWindow,
           let matched = panels.first(where: { $0.panel === keyPanel }) {
            return matched
        }
        return panels.first
    }

    @objc private func statusItemClicked(_ sender: NSStatusBarButton) {
        if let event = NSApp.currentEvent,
           event.type == .rightMouseUp || event.modifierFlags.contains(.control) {
            statusItem?.menu = statusMenu
            statusItem?.button?.performClick(nil)
            statusItem?.menu = nil
        } else {
            togglePrimaryPanelAction()
        }
    }

    @objc private func togglePrimaryPanelAction() {
        if panels.isEmpty {
            let primary = createPanel(isPrimary: true, offsetIndex: 0)
            primary.showOnCurrentScreen()
            return
        }

        let visible = panels.filter { $0.panel.isVisible }
        if !visible.isEmpty {
            hiddenPanelsToRestore = visible
            for controller in visible {
                controller.hidePanel()
            }
        } else {
            let toShow = hiddenPanelsToRestore.filter { candidate in
                panels.contains(where: { $0 === candidate })
            }
            let targets = toShow.isEmpty ? [panels[0]] : toShow
            for controller in targets {
                controller.showOnCurrentScreen()
            }
        }
    }

    @objc private func newWindowAction() {
        let extra = createPanel(isPrimary: false, offsetIndex: panels.count)
        extra.showOnCurrentScreen()
    }

    @objc private func toggleCleanModeMenuAction() {
        GeminiPanelController.isCleanModeEnabled.toggle()
        for controller in panels {
            controller.syncCleanMode()
        }
    }

    @objc private func selectZoomPreset(_ sender: NSMenuItem) {
        guard let factor = sender.representedObject as? Double else { return }
        for controller in panels {
            controller.applyZoom(factor)
        }
    }

    @objc private func resetFrameAction() {
        activePanelController()?.resetToDefaultFrame()
    }

    @objc private func toggleLaunchAtLogin() {
        LaunchAtLoginManager.setEnabled(!LaunchAtLoginManager.isEnabled)
    }

    @objc private func zoomInKeyWindow() {
        activePanelController()?.zoomInAction()
    }

    @objc private func zoomOutKeyWindow() {
        activePanelController()?.zoomOutAction()
    }

    @objc private func zoomResetKeyWindow() {
        activePanelController()?.zoomResetAction()
    }

    @objc private func quitAppAction() {
        NSApp.terminate(nil)
    }

    func applicationWillTerminate(_ notification: Notification) {
        if let hotKeyRef {
            UnregisterEventHotKey(hotKeyRef)
        }
        if let eventHandlerRef {
            RemoveEventHandler(eventHandlerRef)
        }
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
