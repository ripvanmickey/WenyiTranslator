import AppKit
import ApplicationServices
import Foundation
import AirTranslateCore

enum VideoPlaybackBrowser: String, CaseIterable, Identifiable, Sendable {
    case chrome, safari
    var id: String { rawValue }
    var title: String { self == .chrome ? "Chrome" : "Safari" }
    var bundleID: String { self == .chrome ? "com.google.Chrome" : "com.apple.Safari" }
}

struct VideoPlaybackSnapshot: Decodable, Sendable {
    let url: String?
    let time: Double?
    let paused: Bool?
    let rate: Double?
    let ad: Bool?
    let unsupported: Bool?
    var title: String? = nil
}

enum VideoPlaybackReadError: LocalizedError, Sendable {
    case temporary(String)
    case configuration(String)
    var errorDescription: String? {
        switch self { case .temporary(let text), .configuration(let text): text }
    }
    var canRetry: Bool {
        if case .temporary = self { return true }
        return false
    }
}

protocol VideoPlaybackReading: Sendable {
    func locateVideo(_ browser: VideoPlaybackBrowser, videoID: String?) async throws -> VideoBrowserTabSnapshot?
    func read(_ browser: VideoPlaybackBrowser, initial: Bool, videoID: String?) async throws -> VideoPlaybackSnapshot
    func setPaused(_ paused: Bool, browser: VideoPlaybackBrowser, videoID: String) async throws -> VideoPlaybackSnapshot
}

extension VideoPlaybackReading {
    func locateVideo(_ browser: VideoPlaybackBrowser, videoID: String?) async throws -> VideoBrowserTabSnapshot? { nil }
}

struct VideoBrowserTabSnapshot: Sendable {
    let url: String
    let title: String
}

/// Read the selected browser and control playback only on explicit user actions. After the first successful read, follow the
/// linked video rather than whichever window becomes frontmost during fullscreen.
actor VideoBrowserConnection: VideoPlaybackReading {
    private var chromeTabID: Int32?
    private var chromeVideoID: String?

    private static func validVideoID(_ value: String?) -> String? {
        guard let value, value.utf8.count == 11,
              value.utf8.allSatisfy({ (65...90).contains($0) || (97...122).contains($0)
                  || (48...57).contains($0) || $0 == 45 || $0 == 95 }) else { return nil }
        return value
    }

    // Keep the selection in browser metadata. An exact host, video path and ID
    // prevent a YouTube home page or unrelated query value from winning discovery.
    private static let videoMatchingScript = """
    on splitText(value, separator)
      set oldDelimiters to AppleScript's text item delimiters
      set AppleScript's text item delimiters to separator
      set pieces to text items of value
      set AppleScript's text item delimiters to oldDelimiters
      return pieces
    end splitText
    on matchesVideo(candidateURL, videoID)
      if candidateURL is missing value then return false
      set withoutFragment to item 1 of (my splitText(candidateURL, "#"))
      set addressParts to my splitText(withoutFragment, "?")
      set segments to my splitText(item 1 of addressParts, "/")
      if (count of segments) < 4 then return false
      if item 1 of segments is not "https:" or item 2 of segments is not "" then return false
      set hostName to item 3 of segments
      set pageKind to item 4 of segments
      set foundID to missing value
      if hostName is in {"youtu.be", "www.youtu.be"} then
        if (count of segments) is 4 or ((count of segments) is 5 and item 5 of segments is "") then set foundID to pageKind
      else if hostName is in {"youtube.com", "www.youtube.com", "m.youtube.com"} then
        considering case
          if pageKind is "watch" and (count of segments) is 4 and (count of addressParts) > 1 then
            repeat with parameter in (my splitText(item 2 of addressParts, "&"))
              set pair to my splitText(contents of parameter, "=")
              if item 1 of pair is "v" then
                if (count of pair) is 2 then set foundID to item 2 of pair
                exit repeat
              end if
            end repeat
          else if pageKind is in {"shorts", "live", "embed"} then
            if (count of segments) is 5 or ((count of segments) is 6 and item 6 of segments is "") then set foundID to item 5 of segments
          end if
        end considering
      end if
      considering case
        if foundID is missing value then return false
        if (length of foundID) is not 11 then return false
        repeat with glyph in characters of foundID
          if "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_-" does not contain (contents of glyph) then return false
        end repeat
        return videoID is missing value or foundID is videoID
      end considering
    end matchesVideo
    """

    /// Prefer the selected tab in each browser window, in front-to-back order,
    /// before considering background tabs. Activation is limited to this explicit action.
    static func discoveryScriptSource(_ browser: VideoPlaybackBrowser, videoID: String?) -> String {
        let expectedID = validVideoID(videoID).map { "\"\($0)\"" } ?? "missing value"
        let selectedTab = browser == .chrome ? "active tab" : "current tab"
        let selectTab = browser == .chrome
            ? "set active tab index of selectedWindow to selectedIndex"
            : "set current tab of selectedWindow to matchedTab"
        let minimized = browser == .chrome ? "minimized" : "miniaturized"
        let title = browser == .chrome ? "title" : "name"
        let tabID = browser == .chrome ? "(id of matchedTab as integer)" : "0"
        return """
        \(videoMatchingScript)
        with timeout of 60 seconds
          tell application id "\(browser.bundleID)"
            activate
            repeat 12 times
              if (count of windows) > 0 then exit repeat
              delay 0.25
            end repeat
            set selectedWindow to missing value
            set matchedTab to missing value
            set selectedIndex to missing value
            repeat with browserWindow in windows
              try
                set browserTab to \(selectedTab) of browserWindow
                if my matchesVideo(URL of browserTab, \(expectedID)) then
                  set selectedWindow to contents of browserWindow
                  set matchedTab to browserTab
                  exit repeat
                end if
              end try
            end repeat
            if matchedTab is missing value then
              repeat with browserWindow in windows
                set tabNumber to 0
                repeat with browserTab in tabs of browserWindow
                  set tabNumber to tabNumber + 1
                  try
                    if my matchesVideo(URL of browserTab, \(expectedID)) then
                      set selectedWindow to contents of browserWindow
                      set matchedTab to contents of browserTab
                      set selectedIndex to tabNumber
                      exit repeat
                    end if
                  end try
                end repeat
                if matchedTab is not missing value then exit repeat
              end repeat
            end if
            if matchedTab is missing value then return {}
            set matchedURL to URL of matchedTab
            if not my matchesVideo(matchedURL, \(expectedID)) then return {}
            set matchedTitle to \(title) of matchedTab
            set matchedID to \(tabID)
            if selectedIndex is not missing value then
              \(selectTab)
            end if
            try
              if \(minimized) of selectedWindow then set \(minimized) of selectedWindow to false
              set index of selectedWindow to 1
            end try
            return {matchedURL, matchedTitle, matchedID}
          end tell
        end timeout
        """
    }

    private static func liveContextScriptSource(_ browser: VideoPlaybackBrowser, videoID: String) -> String {
        let javascript = """
        (() => {
          if (!['www.youtube.com', 'youtube.com', 'm.youtube.com'].includes(location.hostname)) return '';
          const player = document.querySelector('video.html5-main-video');
          if (!player || player.paused || document.querySelector('.html5-video-player.ad-showing')) return '';
          const summary = document.querySelector("meta[name='description']")?.content || '';
          return JSON.stringify({url: location.href, title: document.title.slice(0, 512), summary: summary.slice(0, 2400)});
        })()
        """.replacingOccurrences(of: "\"", with: "\\\"").replacingOccurrences(of: "\n", with: " ")
        let command = browser == .chrome
            ? "return execute selectedTab javascript \"\(javascript)\""
            : "return do JavaScript \"\(javascript)\" in selectedTab"
        let selectedTab = browser == .chrome ? "active tab of front window" : "current tab of front window"
        return """
        \(videoMatchingScript)
        with timeout of 3 seconds
          tell application id "\(browser.bundleID)"
            if (count of windows) is 0 then return ""
            set selectedTab to \(selectedTab)
            if not my matchesVideo(URL of selectedTab, "\(videoID)") then return ""
            \(command)
          end tell
        end timeout
        """
    }

    func liveVideoContext(_ browser: VideoPlaybackBrowser, videoID: String) -> VideoTranscriptionContext? {
        guard let videoID = Self.validVideoID(videoID),
              !NSRunningApplication.runningApplications(withBundleIdentifier: browser.bundleID).isEmpty else { return nil }
        let target = NSAppleEventDescriptor(bundleIdentifier: browser.bundleID)
        guard AEDeterminePermissionToAutomateTarget(target.aeDesc, typeWildCard, typeWildCard, false) == noErr,
              let script = NSAppleScript(source: Self.liveContextScriptSource(browser, videoID: videoID)) else { return nil }
        struct Metadata: Decodable {
            let url: String
            let title: String
            let summary: String
        }
        var details: NSDictionary?
        guard let value = script.executeAndReturnError(&details).stringValue,
              details == nil, value.utf8.count < 16_384,
              let metadata = try? JSONDecoder().decode(Metadata.self, from: Data(value.utf8)),
              (try? YouTubeVideoReference(metadata.url))?.id == videoID else { return nil }
        let title = metadata.title.replacingOccurrences(
            of: #"\s+[-–—|]\s*YouTube\s*$"#, with: "", options: [.regularExpression, .caseInsensitive]
        )
        let context = VideoTranscriptionContext(title: title, summary: metadata.summary)
        return context.prompt == nil ? nil : context
    }

    func locateVideo(_ browser: VideoPlaybackBrowser, videoID: String?) async throws -> VideoBrowserTabSnapshot? {
        try Task.checkCancellation()
        guard await MainActor.run(body: { NSWorkspace.shared.urlForApplication(withBundleIdentifier: browser.bundleID) != nil }) else {
            throw VideoPlaybackReadError.configuration(AppText.ui("请安装 \(browser.title) 或选择另一浏览器。", "Install \(browser.title) or select another browser.", "\(browser.title) をインストールするか、別のブラウザを選択してください。"))
        }
        try Task.checkCancellation()
        if browser == .chrome {
            chromeTabID = nil
            chromeVideoID = nil
        }
        guard let script = NSAppleScript(source: Self.discoveryScriptSource(browser, videoID: videoID)) else {
            throw VideoPlaybackReadError.configuration(AppText.ui("无法读取浏览器标签页。请在 \(browser.title) 打开目标视频后重试。", "Cannot read browser tabs. Open the intended video in \(browser.title) and try again.", "ブラウザのタブを読み取れません。\(browser.title) で対象の動画を開いて再試行してください。"))
        }
        var details: NSDictionary?
        let descriptor = script.executeAndReturnError(&details)
        if let details {
            let code = details[NSAppleScript.errorNumber] as? Int ?? 0
            if code == -1743 || code == -10004 {
                throw Self.automationPermissionError(browser)
            }
            throw VideoPlaybackReadError.configuration(AppText.ui("无法读取 \(browser.title) 的标签页。请打开 YouTube 视频后重试。", "Cannot read \(browser.title) tabs. Open a YouTube video and try again.", "\(browser.title) のタブを読み取れません。YouTube 動画を開いて再試行してください。"))
        }
        guard let value = descriptor.atIndex(1)?.stringValue, value.utf8.count < 16_384,
              let video = try? YouTubeVideoReference(value), videoID == nil || video.id == videoID else {
            throw VideoPlaybackReadError.configuration(AppText.ui("请在 \(browser.title) 打开要同步的 YouTube 视频，然后重新连接。", "Open the YouTube video you want to sync in \(browser.title), then reconnect.", "\(browser.title) で同期したい YouTube 動画を開いてから、再接続してください。"))
        }
        if browser == .chrome {
            chromeTabID = descriptor.atIndex(3)?.int32Value
            chromeVideoID = video.id
        }
        return .init(url: video.url.absoluteString, title: String((descriptor.atIndex(2)?.stringValue ?? "").prefix(512)))
    }

    private static func automationPermissionError(_ browser: VideoPlaybackBrowser) -> VideoPlaybackReadError {
        .configuration(AppText.ui("请在系统设置 → 隐私与安全性 → 自动化中，允许闻译访问 \(browser.title)。", "Allow Wenyi to access \(browser.title) in System Settings → Privacy & Security → Automation.", "「システム設定 → プライバシーとセキュリティ → オートメーション」で、聞訳から \(browser.title) へのアクセスを許可してください。"))
    }

    private static let probe = """
    (()=>{
      if(!['www.youtube.com','youtube.com','m.youtube.com'].includes(location.hostname))return JSON.stringify({unsupported:true});
      const v=document.querySelector('video.html5-main-video')||document.querySelector('video');
      if(!v)return JSON.stringify({unsupported:true});
      return JSON.stringify({url:location.href,title:document.title.slice(0,512),time:v.currentTime,paused:v.paused,rate:v.playbackRate,
        ad:!!document.querySelector('.html5-video-player.ad-showing')});
    })()
    """

    // URL filtering reads tab metadata only. JavaScript runs solely in the linked
    // YouTube tab; unrelated pages are never probed.
    static func scriptSource(_ browser: VideoPlaybackBrowser, initial: Bool, videoID: String?, chromeTabID: Int32? = nil, paused: Bool? = nil) -> String {
        let validID = validVideoID(videoID)
        let action: String
        if let paused, let validID {
            action = """
            (()=>{
              const u=new URL(location.href);
              const id=u.pathname==='/watch'?u.searchParams.get('v'):u.pathname.split('/').filter(Boolean)[1];
              if(id!=='\(validID)')throw new Error('Linked video changed');
              if(!['www.youtube.com','youtube.com','m.youtube.com'].includes(u.hostname))throw new Error('Unsupported host');
              const v=document.querySelector('video.html5-main-video')||document.querySelector('video');
              if(!v)throw new Error('Video unavailable');
              \(paused ? "v.pause();" : "v.play().catch(()=>{});")
              return \(probe);
            })()
            """
        } else { action = probe }
        let javascript = action.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"").replacingOccurrences(of: "\n", with: " ")
        let selectTab: String
        if let validID {
            func searchAllTabs(idCheck: String) -> String {
                """
                if selectedTab is missing value then
                  repeat with browserWindow in windows
                    repeat with browserTab in tabs of browserWindow
                      try
                        set candidateURL to URL of browserTab
                        if (my matchesVideo(candidateURL, "\(validID)"))\(idCheck) then
                          set selectedTab to contents of browserTab
                          exit repeat
                        end if
                      end try
                    end repeat
                    if selectedTab is not missing value then exit repeat
                  end repeat
                end if
                """
            }
            let selectedTabProperty = browser == .chrome ? "active tab" : "current tab"
            let searchCurrentTabs = """
            if selectedTab is missing value then
              repeat with browserWindow in windows
                try
                  set browserTab to \(selectedTabProperty) of browserWindow
                  if my matchesVideo(URL of browserTab, "\(validID)") then
                    set selectedTab to browserTab
                    exit repeat
                  end if
                end try
              end repeat
            end if
            """
            let searchLocatedTab = browser == .chrome ? chromeTabID.map {
                searchAllTabs(idCheck: " and (id of browserTab as integer) is \($0)")
            } : nil
            selectTab = [searchLocatedTab, searchCurrentTabs, searchAllTabs(idCheck: "")].compactMap { $0 }.joined(separator: "\n")
        } else {
            selectTab = browser == .chrome
                ? "if (count of windows) > 0 then set selectedTab to active tab of front window"
                : "if (count of windows) > 0 then set selectedTab to current tab of front window"
        }
        let command = browser == .chrome
            ? "set playbackJSON to execute selectedTab javascript \"\(javascript)\"\nreturn {playbackJSON, (id of selectedTab as integer)}"
            : "set playbackJSON to do JavaScript \"\(javascript)\" in selectedTab\nreturn {playbackJSON, 0}"
        return """
        \(videoMatchingScript)
        with timeout of \(initial ? 60 : 3) seconds
          tell application id "\(browser.bundleID)"
            set selectedTab to missing value
            \(selectTab)
            if selectedTab is missing value then error "Linked YouTube tab is temporarily unavailable" number -1728
            if not my matchesVideo(URL of selectedTab, \(validID.map { "\"\($0)\"" } ?? "missing value")) then error "Linked YouTube tab is temporarily unavailable" number -1728
            \(command)
          end tell
        end timeout
        """
    }

    func setPaused(_ paused: Bool, browser: VideoPlaybackBrowser, videoID: String) async throws -> VideoPlaybackSnapshot {
        guard Self.validVideoID(videoID) != nil else {
            throw VideoPlaybackReadError.configuration("Invalid linked video")
        }
        _ = try execute(browser, initial: false, videoID: videoID, paused: paused)
        try await Task.sleep(for: .milliseconds(200))
        let snapshot = try execute(browser, initial: false, videoID: videoID)
        guard snapshot.paused == paused else {
            throw VideoPlaybackReadError.temporary(AppText.ui("浏览器未完成播放操作，请在视频页面点击播放后重试。", "The browser could not change playback. Click play on the video page and try again.", "ブラウザで再生状態を変更できませんでした。動画ページで再生してから再試行してください。"))
        }
        return snapshot
    }

    func read(_ browser: VideoPlaybackBrowser, initial: Bool = false, videoID: String? = nil) async throws -> VideoPlaybackSnapshot {
        try execute(browser, initial: initial, videoID: videoID)
    }

    private func execute(_ browser: VideoPlaybackBrowser, initial: Bool, videoID: String?, paused: Bool? = nil) throws -> VideoPlaybackSnapshot {
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: browser.bundleID).isEmpty else {
            throw VideoPlaybackReadError.configuration(AppText.ui("请先在 \(browser.title) 打开 YouTube 视频。", "Open a YouTube video in \(browser.title) first.", "先に \(browser.title) で YouTube 動画を開いてください。"))
        }
        let pinnedChromeTabID = videoID != nil && videoID == chromeVideoID ? chromeTabID : nil
        guard let script = NSAppleScript(source: Self.scriptSource(browser, initial: initial, videoID: videoID, chromeTabID: pinnedChromeTabID, paused: paused)) else {
            throw VideoPlaybackReadError.configuration(AppText.ui("无法创建浏览器同步连接。", "Cannot create the browser sync connection.", "ブラウザ同期接続を作成できません。"))
        }
        var details: NSDictionary?
        let descriptor = script.executeAndReturnError(&details)
        if let details {
            let code = details[NSAppleScript.errorNumber] as? Int ?? 0
            if code == -1743 || code == -10004 {
                throw Self.automationPermissionError(browser)
            }
            let explanation = details[NSAppleScript.errorMessage] as? String ?? AppText.ui("浏览器未返回播放位置", "The browser did not return a playback position.", "ブラウザから再生位置を取得できませんでした。")
            let javascriptSettingsDisabled = explanation.localizedCaseInsensitiveContains("JavaScript")
                && ["turned off", "disabled", "not allowed", "allow javascript from apple events", "允许来自", "不允许", "未启用", "無効", "許可"].contains {
                    explanation.localizedCaseInsensitiveContains($0)
                }
            if javascriptSettingsDisabled {
                throw VideoPlaybackReadError.configuration(AppText.ui("连接 \(browser.title) 失败（\(code)）：\(explanation)", "Cannot connect to \(browser.title) (\(code)): \(explanation)", "\(browser.title) に接続できません（\(code)）：\(explanation)"))
            }
            throw VideoPlaybackReadError.temporary(AppText.ui("连接 \(browser.title) 暂时不可用（\(code)）：\(explanation)", "\(browser.title) connection temporarily unavailable (\(code)): \(explanation)", "\(browser.title) に一時的に接続できません（\(code)）：\(explanation)"))
        }
        guard let raw = descriptor.atIndex(1)?.stringValue?.data(using: .utf8), raw.count < 16_384,
              let snapshot = try? JSONDecoder().decode(VideoPlaybackSnapshot.self, from: raw),
              snapshot.unsupported != true, let url = snapshot.url,
              let video = try? YouTubeVideoReference(url), let time = snapshot.time,
              time.isFinite, time >= 0, let rate = snapshot.rate, rate.isFinite, rate > 0,
              videoID == nil || video.id == videoID else {
            throw VideoPlaybackReadError.temporary(AppText.ui("暂时无法读取关联视频，请保持原 YouTube 视频标签页打开。", "The linked video is temporarily unavailable. Keep its YouTube tab open.", "関連付けた動画を一時的に読み取れません。元の YouTube タブを開いたままにしてください。"))
        }
        if browser == .chrome {
            chromeTabID = descriptor.atIndex(2)?.int32Value
            chromeVideoID = video.id
        }
        return snapshot
    }
}
