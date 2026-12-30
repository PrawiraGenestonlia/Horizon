import AppKit
import WebKit

/// Offline by default. --published checks the same pages in a temporary
/// WebKit session without a user profile, sign-in, or page scripts.
@main @MainActor
struct CheckSite {
    static func main() async throws {
        _ = NSApplication.shared
        let published = CommandLine.arguments.dropFirst().elementsEqual(["--published"])
        guard CommandLine.arguments.count == 1 || published else { exit(2) }
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
            .appendingPathComponent(".build/beta-site", isDirectory: true)
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        let filter = published
            ? #"[{"trigger":{"url-filter":".*"},"action":{"type":"block"}},{"trigger":{"url-filter":"^https://horizon[.]x-dream[.]tech/","resource-type":["document","image"]},"action":{"type":"ignore-previous-rules"}}]"#
            : #"[{"trigger":{"url-filter":"^https?://"},"action":{"type":"block"}}]"#
        guard let rules = try await WKContentRuleListStore.default().compileContentRuleList(
            forIdentifier: published ? "HorizonTestPublicSite" : "HorizonTestNoNetwork", encodedContentRuleList: filter
        ) else { exit(2) }
        configuration.userContentController.add(rules)
        var failures = 0
        var checks = 0
        for width in [320, 390, 740, 1120] {
            let frame = NSRect(x: 0, y: 0, width: width, height: 844)
            let web = WKWebView(frame: frame, configuration: configuration)
            for name in ["index", "help", "privacy", "downloads"] {
                let file = root.appendingPathComponent(name + ".html")
                guard FileManager.default.fileExists(atPath: file.path) else {
                    print("Run python3 Tools/site.py first.")
                    exit(2)
                }
                let route = name == "index" ? "" : name
                let expected = published ? URL(string: "https://horizon.x-dream.tech/" + route)! : file
                if published {
                    web.load(URLRequest(url: expected, timeoutInterval: 8))
                } else {
                    web.loadFileURL(file, allowingReadAccessTo: root)
                }
                for _ in 0..<120 {
                    try await Task.sleep(for: .milliseconds(75))
                    if !web.isLoading && web.url == expected { break }
                }
                guard !web.isLoading, web.url == expected else {
                    print("Could not load \(name)")
                    exit(2)
                }
                for zoom in [100, 200] {
                    let result = try await web.evaluateJavaScript("""
                        (() => {
                          const root = document.documentElement;
                          root.style.fontSize = '\(zoom)%';
                          const issues = new Set();
                          const all = s => [...document.querySelectorAll(s)];
                          if (document.readyState !== 'complete' || all('h1').length !== 1
                              || Math.abs(innerWidth - \(width)) > 1) issues.add('page not ready');
                          if (location.pathname.endsWith('/index.html') || location.pathname === '/') {
                            const previews = all('input[type=radio]').map(input => input.id);
                            if (previews.join(',') !== 'paired,monitor,locked') issues.add('wrong check-in previews');
                            if (document.querySelector('#simple,.desktop') || all('.tour img.server').length !== 2)
                              issues.add('expected the home server at both widths');
                            let level = 0;
                            for (const header of all('h1,h2,h3,h4,h5,h6')) {
                              const rank = Number(header.tagName[1]);
                              if (rank > level + 1) issues.add('skipped heading level');
                              level = rank;
                            }
                            const footer = document.querySelector('footer .wrap');
                            if (!footer || !footer.children.length) issues.add('missing footer');
                            else {
                              const top = Math.min(...[...footer.children].map(e => e.getBoundingClientRect().top));
                              const inset = top - footer.getBoundingClientRect().top
                                - parseFloat(getComputedStyle(footer).borderTopWidth);
                              if (inset < 16) issues.add('footer top inset ' + inset);
                            }
                          }
                          if (location.pathname.endsWith('/help') || location.pathname.endsWith('/help.html')) {
                            for (const path of ['issues','security/advisories/new']) {
                              if (!all('a').some(a => a.href === 'https://github.com/PrawiraGenestonlia/Horizon/' + path))
                                issues.add('missing support channel');
                            }
                            if (!document.querySelector('#updates')) issues.add('missing update guidance');
                          }
                          all('details').forEach(d => d.open = true);
                          all('img').forEach(img => {
                            if (!img.naturalWidth) issues.add('missing image');
                          });
                          const measure = () => {
                            const edge = root.clientWidth;
                            if (root.scrollWidth > edge + 1) issues.add('page wider by ' + (root.scrollWidth-edge));
                            all('h1,h2,h3,a,summary,label,li,p').forEach(e => {
                              const rect = e.getBoundingClientRect();
                              if (rect.width && (rect.right > edge + 1 || rect.left < -1
                                  || (e.clientWidth && e.scrollWidth > e.clientWidth + 1)))
                                issues.add(e.localName + ' ' + e.textContent.trim().slice(0,26));
                            });
                          };
                          measure();
                          for (const r of all('input[type=radio]')) {
                            if (!r.labels.length || r.labels[0].getBoundingClientRect().height < 44
                                || r.tabIndex < 0) issues.add('unreachable preview control');
                            r.checked = true;
                            measure();
                            const group = r.name === 'mode' ? '.stage' : '.phone';
                            const visible = all(group + ' img').filter(img => {
                              const rect = img.getBoundingClientRect();
                              const style = getComputedStyle(img);
                              return rect.width > 0 && style.visibility !== 'hidden' && style.opacity !== '0';
                            });
                            if (visible.length !== 1) issues.add('unexpected preview count');
                          }
                          return [...issues].join(', ');
                        })()
                        """)
                    checks += 1
                    if let problem = result as? String, !problem.isEmpty {
                        print("\(name) · \(width) pt · \(zoom)% — \(problem)")
                        failures += 1
                    }
                }
            }
        }
        print("WebKit layout checks passed \(checks - failures) of \(checks)")
        if failures != 0 { exit(1) }
    }
}
