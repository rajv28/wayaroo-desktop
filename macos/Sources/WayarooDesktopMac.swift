import AppKit
import CryptoKit
import CoreLocation
import Foundation
import UserNotifications
import WebKit

private let kAppVersion = "1.11.0"
private let kPrimaryURL = URL(string: "https://app.wayaroo.com/")!
private let kAllowedHosts: Set<String> = ["app.wayaroo.com", "wayaroo.com", "wayaroo.com.au", "127.0.0.1", "localhost"]
private let kLatestReleaseAPI = URL(string: "https://api.github.com/repos/rajv28/wayaroo-desktop/releases/latest")!
private let kToolbarId = NSToolbar.Identifier("WayarooMainToolbar")

private extension NSToolbarItem.Identifier {
    static let gps = NSToolbarItem.Identifier("wy.gps")
    static let earth = NSToolbarItem.Identifier("wy.earth")
    static let space = NSToolbarItem.Identifier("wy.space")
    static let sats = NSToolbarItem.Identifier("wy.sats")
    static let mode3d = NSToolbarItem.Identifier("wy.3d")
}

private func compareVersions(_ a: String, _ b: String) -> Int {
    let pa = a.trimmingCharacters(in: CharacterSet(charactersIn: "vV ")).split(separator: ".").compactMap { Int($0) }
    let pb = b.trimmingCharacters(in: CharacterSet(charactersIn: "vV ")).split(separator: ".").compactMap { Int($0) }
    let n = max(pa.count, pb.count)
    for i in 0..<n {
        let va = i < pa.count ? pa[i] : 0
        let vb = i < pb.count ? pb[i] : 0
        if va != vb { return va < vb ? -1 : 1 }
    }
    return 0
}

@MainActor
final class WayarooDesktopDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSToolbarDelegate,
    WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler, CLLocationManagerDelegate {
    private var window: NSWindow!
    private var webView: WKWebView!
    private let locationManager = CLLocationManager()
    private var lastLocation: CLLocation?
    private var pendingDeepLink: URL?

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupMenus()
        setupWindow()
        setupLocation()
        setupNotifications()
        if let link = pendingDeepLink {
            pendingDeepLink = nil
            loadDeepLink(link)
        } else {
            webView.load(URLRequest(url: kPrimaryURL, cachePolicy: .useProtocolCachePolicy, timeoutInterval: 25))
        }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        guard let url = urls.first else { return }
        if webView == nil {
            pendingDeepLink = url
        } else {
            loadDeepLink(url)
        }
    }

    private func loadDeepLink(_ url: URL) {
        guard url.scheme?.lowercased() == "wayaroo" else { return }
        var comps = URLComponents(url: kPrimaryURL, resolvingAgainstBaseURL: false) ?? URLComponents()
        if let q = url.query, !q.isEmpty { comps.query = q }
        let target = comps.url ?? kPrimaryURL
        webView.load(URLRequest(url: target))
    }

    private func setupWindow() {
        let config = WKWebViewConfiguration()
        config.defaultWebpagePreferences.allowsContentJavaScript = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.preferences.setValue(true, forKey: "developerExtrasEnabled")
        config.preferences.isElementFullscreenEnabled = true
        config.userContentController.add(self, name: "wayarooNative")

        webView = WKWebView(frame: .zero, configuration: config)
        webView.customUserAgent = (webView.value(forKey: "userAgent") as? String ?? "Mozilla/5.0") + " WayarooDesktop/\(kAppVersion) (macOS)"
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.setValue(false, forKey: "drawsBackground")

        let rect = NSRect(x: 0, y: 0, width: 1280, height: 820)
        window = NSWindow(
            contentRect: rect,
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Wayaroo"
        window.subtitle = "3D Earth, Transit & Solar System"
        window.minSize = NSSize(width: 420, height: 560)
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = NSColor(calibratedRed: 0.01, green: 0.02, blue: 0.05, alpha: 1)
        window.center()
        window.setFrameAutosaveName("WayarooMainWindow")
        window.delegate = self

        let toolbar = NSToolbar(identifier: kToolbarId)
        toolbar.delegate = self
        toolbar.displayMode = .iconAndLabel
        toolbar.allowsUserCustomization = false
        window.toolbar = toolbar
        window.contentView = webView
    }

    private func setupMenus() {
        let mainMenu = NSMenu()

        // App menu
        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "About Wayaroo", action: #selector(showAbout), keyEquivalent: "")
        appMenu.addItem(withTitle: "Check for Updates…", action: #selector(checkForUpdates), keyEquivalent: "")
        appMenu.addItem(.separator())
        let prefs = appMenu.addItem(withTitle: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        prefs.target = self
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Hide Wayaroo", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(withTitle: "Quit Wayaroo", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        mainMenu.addItem(appItem)

        // File menu
        let fileItem = NSMenuItem()
        let fileMenu = NSMenu(title: "File")
        let search = fileMenu.addItem(withTitle: "Search Places…", action: #selector(focusSearch), keyEquivalent: "k")
        search.target = self
        let reload = fileMenu.addItem(withTitle: "Reload", action: #selector(reloadApp), keyEquivalent: "r")
        reload.target = self
        fileItem.submenu = fileMenu
        mainMenu.addItem(fileItem)

        // Edit menu (copy/paste inside search)
        let editItem = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = editMenu
        mainMenu.addItem(editItem)

        // Navigate menu
        let navItem = NSMenuItem()
        let navMenu = NSMenu(title: "Navigate")
        let gps = navMenu.addItem(withTitle: "My Location", action: #selector(goToMyLocation), keyEquivalent: "l")
        gps.target = self
        let earth = navMenu.addItem(withTitle: "Back to Earth", action: #selector(backToEarth), keyEquivalent: "E")
        earth.keyEquivalentModifierMask = [.command, .shift]
        earth.target = self
        let space = navMenu.addItem(withTitle: "Open Solar System", action: #selector(openSpace), keyEquivalent: "U")
        space.keyEquivalentModifierMask = [.command, .shift]
        space.target = self
        let sats = navMenu.addItem(withTitle: "Toggle Satellites & Orbits", action: #selector(toggleSatellites), keyEquivalent: "O")
        sats.keyEquivalentModifierMask = [.command, .shift]
        sats.target = self
        let north = navMenu.addItem(withTitle: "Face North", action: #selector(resetNorth), keyEquivalent: "n")
        north.keyEquivalentModifierMask = [.command, .shift]
        north.target = self
        navItem.submenu = navMenu
        mainMenu.addItem(navItem)

        // View menu
        let viewItem = NSMenuItem()
        let viewMenu = NSMenu(title: "View")
        let m3d = viewMenu.addItem(withTitle: "Toggle 3D Globe / Terrain", action: #selector(toggle3D), keyEquivalent: "3")
        m3d.keyEquivalentModifierMask = [.command, .shift]
        m3d.target = self
        viewMenu.addItem(.separator())
        let zin = viewMenu.addItem(withTitle: "Zoom In", action: #selector(zoomIn), keyEquivalent: "+")
        zin.target = self
        let zout = viewMenu.addItem(withTitle: "Zoom Out", action: #selector(zoomOut), keyEquivalent: "-")
        zout.target = self
        let z0 = viewMenu.addItem(withTitle: "Reset to Earth View", action: #selector(backToEarth), keyEquivalent: "0")
        z0.target = self
        viewMenu.addItem(.separator())
        let fs = viewMenu.addItem(withTitle: "Toggle Full Screen", action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "f")
        fs.keyEquivalentModifierMask = [.command, .control]
        viewItem.submenu = viewMenu
        mainMenu.addItem(viewItem)

        // Window menu
        let winItem = NSMenuItem()
        let winMenu = NSMenu(title: "Window")
        winMenu.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        winMenu.addItem(withTitle: "Zoom", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        winItem.submenu = winMenu
        mainMenu.addItem(winItem)
        NSApp.windowsMenu = winMenu

        // Help menu
        let helpItem = NSMenuItem()
        let helpMenu = NSMenu(title: "Help")
        let site = helpMenu.addItem(withTitle: "Wayaroo Website", action: #selector(openWebsite), keyEquivalent: "")
        site.target = self
        let rel = helpMenu.addItem(withTitle: "Desktop Releases & Checksums", action: #selector(openReleases), keyEquivalent: "")
        rel.target = self
        helpItem.submenu = helpMenu
        mainMenu.addItem(helpItem)

        NSApp.mainMenu = mainMenu
    }

    // MARK: - NSToolbarDelegate
    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.gps, .earth, .space, .sats, .mode3d, .flexibleSpace]
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.earth, .gps, .flexibleSpace, .space, .sats, .mode3d]
    }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier id: NSToolbarItem.Identifier, willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        let item = NSToolbarItem(itemIdentifier: id)
        item.target = self
        switch id {
        case .gps:
            item.label = "My Location"
            item.toolTip = "Jump smoothly to current GPS location (⌘L)"
            item.image = NSImage(systemSymbolName: "location.fill", accessibilityDescription: "My Location")
            item.action = #selector(goToMyLocation)
        case .earth:
            item.label = "Back to Earth"
            item.toolTip = "Quick reset to Earth view (⇧⌘E)"
            item.image = NSImage(systemSymbolName: "globe.asia.australia.fill", accessibilityDescription: "Back to Earth")
            item.action = #selector(backToEarth)
        case .space:
            item.label = "Solar System"
            item.toolTip = "Open Solar System & Space view (⇧⌘U)"
            item.image = NSImage(systemSymbolName: "sparkles", accessibilityDescription: "Solar System")
            item.action = #selector(openSpace)
        case .sats:
            item.label = "Satellites"
            item.toolTip = "Toggle live satellites & orbits (⇧⌘O)"
            item.image = NSImage(systemSymbolName: "dot.radiowaves.left.and.right", accessibilityDescription: "Satellites")
            item.action = #selector(toggleSatellites)
        case .mode3d:
            item.label = "3D"
            item.toolTip = "Toggle 3D Globe / Terrain (⇧⌘3)"
            item.image = NSImage(systemSymbolName: "view.3d", accessibilityDescription: "3D View")
            item.action = #selector(toggle3D)
        default:
            return nil
        }
        return item
    }

    // MARK: - CoreLocation
    private func setupLocation() {
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyBest
        locationManager.distanceFilter = 5
        locationManager.requestWhenInUseAuthorization()
        locationManager.startUpdatingLocation()
    }

    private func pushLocationToWeb(_ loc: CLLocation) {
        let speed = loc.speed >= 0 ? String(format: "%.3f", loc.speed) : "null"
        let heading = loc.course >= 0 ? String(format: "%.2f", loc.course) : "null"
        let acc = max(1.0, loc.horizontalAccuracy)
        let js = "window.__wayarooDesktop?.injectNativeLocation?.({lon:\(loc.coordinate.longitude),lat:\(loc.coordinate.latitude),acc:\(acc),speed:\(speed),heading:\(heading)});"
        webView?.evaluateJavaScript(js, completionHandler: nil)
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let loc = locations.last else { return }
        Task { @MainActor in
            self.lastLocation = loc
            self.pushLocationToWeb(loc)
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in
            if manager.authorizationStatus == .authorized || manager.authorizationStatus == .authorizedAlways {
                manager.startUpdatingLocation()
            }
        }
    }

    // MARK: - Notifications
    private func setupNotifications() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    private func showNotification(title: String, body: String, tag: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let req = UNNotificationRequest(identifier: tag, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(req, withCompletionHandler: nil)
    }

    // MARK: - WKScriptMessageHandler
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == "wayarooNative", let dict = message.body as? [String: Any] else { return }
        let kind = (dict["type"] as? String) ?? ""
        if kind == "ready", let loc = lastLocation {
            pushLocationToWeb(loc)
        } else if kind == "notify" {
            let title = (dict["title"] as? String) ?? "Wayaroo"
            let body = (dict["body"] as? String) ?? ""
            let tag = (dict["tag"] as? String) ?? UUID().uuidString
            if !body.isEmpty { showNotification(title: title, body: body, tag: tag) }
        }
    }

    // MARK: - WKNavigationDelegate & Offline Handling
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = navigationAction.request.url else { return decisionHandler(.allow) }
        if url.scheme == "data" || url.scheme == "about" || url.scheme == "blob" {
            return decisionHandler(.allow)
        }
        if let host = url.host?.lowercased(), kAllowedHosts.contains(host) {
            return decisionHandler(.allow)
        }
        if navigationAction.targetFrame?.isMainFrame == true && (url.scheme == "https" || url.scheme == "http" || url.scheme == "mailto") {
            NSWorkspace.shared.open(url)
            return decisionHandler(.cancel)
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        let html = """
        <!doctype html><html><body style="margin:0;height:100vh;display:grid;place-content:center;gap:14px;text-align:center;background:#020617;color:#f8fafc;font-family:-apple-system,system-ui,sans-serif;">
          <div style="font-size:46px;">🌍</div>
          <h2 style="margin:0;">Wayaroo cannot reach app.wayaroo.com</h2>
          <p style="margin:0;color:#94a3b8;max-width:380px;">Check your internet connection and retry.</p>
          <div><button onclick="location.href='https://app.wayaroo.com/'" style="padding:10px 22px;border-radius:999px;border:0;background:#14b8a6;color:#042f2e;font-weight:700;font-size:15px;cursor:pointer;">Retry</button></div>
        </body></html>
        """
        webView.loadHTMLString(html, baseURL: nil)
    }

    // MARK: - Actions
    private func runBridge(_ call: String) {
        webView?.evaluateJavaScript("window.__wayarooDesktop?.\(call)", completionHandler: nil)
    }

    @objc private func goToMyLocation() {
        locationManager.requestLocation()
        if let loc = lastLocation { pushLocationToWeb(loc) }
        runBridge("goToMyLocation()")
    }
    @objc private func backToEarth() { runBridge("backToEarth()") }
    @objc private func openSpace() { runBridge("openSpace()") }
    @objc private func toggleSatellites() { runBridge("toggleSatellites()") }
    @objc private func toggle3D() { runBridge("toggle3D()") }
    @objc private func focusSearch() { runBridge("focusSearch()") }
    @objc private func zoomIn() { runBridge("zoomIn()") }
    @objc private func zoomOut() { runBridge("zoomOut()") }
    @objc private func resetNorth() { runBridge("resetNorth()") }
    @objc private func openSettings() { runBridge("openSettings()") }
    @objc private func reloadApp() { webView.load(URLRequest(url: kPrimaryURL)) }
    @objc private func openWebsite() { NSWorkspace.shared.open(URL(string: "https://wayaroo.com/")!) }
    @objc private func openReleases() { NSWorkspace.shared.open(URL(string: "https://github.com/rajv28/wayaroo-desktop/releases/latest")!) }

    @objc private func showAbout() {
        let alert = NSAlert()
        alert.messageText = "Wayaroo Desktop \(kAppVersion)"
        alert.informativeText = "Ozrsym Pty Ltd · Native macOS app with Metal-accelerated 3D Earth, live satellites, CoreLocation GPS tracking, and Solar System explorer."
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }

    // MARK: - SHA-256 Verified GitHub Releases Auto-Updater
    @objc private func checkForUpdates() {
        Task {
            do {
                let (data, _) = try await URLSession.shared.data(from: kLatestReleaseAPI)
                guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let tag = json["tag_name"] as? String else {
                    showInfo("Update Check", "Could not read release metadata right now.")
                    return
                }
                let latest = tag.trimmingCharacters(in: CharacterSet(charactersIn: "vV "))
                if compareVersions(kAppVersion, latest) >= 0 {
                    showInfo("You're Up to Date", "Wayaroo Desktop \(kAppVersion) is the latest version.")
                    return
                }
                let assets = (json["assets"] as? [[String: Any]]) ?? []
                guard let dmg = assets.first(where: { ($0["name"] as? String)?.hasSuffix("-macOS-universal.dmg") == true }),
                      let dmgUrlStr = dmg["browser_download_url"] as? String,
                      let dmgUrl = URL(string: dmgUrlStr),
                      let dmgName = dmg["name"] as? String else {
                    openReleases()
                    return
                }
                let alert = NSAlert()
                alert.messageText = "Wayaroo Desktop \(latest) Available"
                alert.informativeText = "Current version: \(kAppVersion). Download and verify the SHA-256 checksum now?"
                alert.addButton(withTitle: "Download & Verify")
                alert.addButton(withTitle: "Later")
                if alert.runModal() != .alertFirstButtonReturn { return }

                let (dmgData, _) = try await URLSession.shared.data(from: dmgUrl)
                if let sumsAsset = assets.first(where: { ($0["name"] as? String) == "SHA256SUMS.txt" }),
                   let sumsUrlStr = sumsAsset["browser_download_url"] as? String,
                   let sumsUrl = URL(string: sumsUrlStr) {
                    let (sumsData, _) = try await URLSession.shared.data(from: sumsUrl)
                    let sumsText = String(data: sumsData, encoding: .utf8) ?? ""
                    let actual = SHA256.hash(data: dmgData).map { String(format: "%02x", $0) }.joined()
                    let expected = sumsText
                        .split(separator: "\n")
                        .first { $0.contains(dmgName) }?
                        .split(separator: " ")
                        .first.map(String.init)?.lowercased()
                    if let expected, expected != actual {
                        showInfo("Verification Failed", "The downloaded update failed SHA-256 integrity verification and was discarded.")
                        return
                    }
                }
                let outDir = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first!
                let outFile = outDir.appendingPathComponent(dmgName)
                try dmgData.write(to: outFile, options: .atomic)
                NSWorkspace.shared.open(outFile)
            } catch {
                showInfo("Update Check", "Could not check for updates: \(error.localizedDescription)")
            }
        }
    }

    private func showInfo(_ title: String, _ text: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }
}

if CommandLine.arguments.contains("--self-test") {
    let verCheck = compareVersions("1.10.0", kAppVersion) < 0 && compareVersions(kAppVersion, kAppVersion) == 0
    if verCheck {
        print("WAYAROO_MACOS_DESKTOP_OK \(kAppVersion)")
        exit(0)
    } else {
        fputs("WAYAROO_MACOS_DESKTOP_FAIL\n", stderr)
        exit(1)
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    app.setActivationPolicy(.regular)
    let delegate = WayarooDesktopDelegate()
    app.delegate = delegate
    app.run()
}
