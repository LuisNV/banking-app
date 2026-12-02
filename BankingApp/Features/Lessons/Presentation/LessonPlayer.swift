import AVFoundation
import AVKit
import Observation
import SwiftUI
import WebKit

/// Trình phát của bài nghe: YouTube (IFrame Player chính thức, luôn hiển thị) hoặc tệp video của server.
/// Mốc câu truyền vào tính từ đầu đoạn; YouTube tự cộng `clipStart`.
@Observable
@MainActor
final class LessonPlayer {
    let media: LessonMedia
    private(set) var isReady = false
    private(set) var isPlaying = false
    private(set) var errorMessage: String?
    var rate: Double = 1 {
        didSet { applyRate() }
    }

    // YouTube
    @ObservationIgnored fileprivate weak var webView: WKWebView?
    @ObservationIgnored private var pendingSegment: (Double, Double?)?
    // Tệp video
    @ObservationIgnored let avPlayer: AVPlayer?
    @ObservationIgnored private var boundaryObserver: Any?

    init(media: LessonMedia, accessToken: String?) {
        self.media = media
        switch media {
        case .youtube:
            avPlayer = nil
        case .file(let url):
            // Endpoint tệp cần Bearer token; hỗ trợ HTTP Range để tua.
            let headers = accessToken.map { ["Authorization": "Bearer \($0)"] } ?? [:]
            let asset = AVURLAsset(url: url, options: ["AVURLAssetHTTPHeaderFieldsKey": headers])
            let player = AVPlayer(playerItem: AVPlayerItem(asset: asset))
            player.audiovisualBackgroundPlaybackPolicy = .pauses
            avPlayer = player
            isReady = true
        }
    }

    /// Độ lệch để đổi mốc câu sang thời gian trên video gốc.
    private var offset: Double {
        if case .youtube(_, let clipStart, _) = media { return clipStart }
        return 0
    }

    /// Phát từ `start` tới `end` (giây, tính từ đầu đoạn) rồi tự dừng. `end = nil`: phát tới hết đoạn.
    func play(from start: Double, to end: Double?) {
        let absoluteStart = start + offset
        var absoluteEnd = end.map { $0 + offset }
        if absoluteEnd == nil, case .youtube(_, _, let clipEnd) = media { absoluteEnd = clipEnd }
        switch media {
        case .youtube:
            guard isReady, let webView else {
                pendingSegment = (absoluteStart, absoluteEnd)
                return
            }
            let endJS = absoluteEnd.map { String($0) } ?? "null"
            webView.evaluateJavaScript("playSegment(\(absoluteStart), \(endJS), \(rate))")
        case .file:
            guard let avPlayer else { return }
            if let boundaryObserver { avPlayer.removeTimeObserver(boundaryObserver) }
            boundaryObserver = nil
            if let absoluteEnd {
                boundaryObserver = avPlayer.addBoundaryTimeObserver(
                    forTimes: [NSValue(time: CMTime(seconds: absoluteEnd, preferredTimescale: 600))],
                    queue: .main
                ) { [weak self] in
                    MainActor.assumeIsolated { self?.pause() }
                }
            }
            avPlayer.seek(to: CMTime(seconds: absoluteStart, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
                Task { @MainActor in
                    guard let self, let avPlayer = self.avPlayer else { return }
                    avPlayer.playImmediately(atRate: Float(self.rate))
                    self.isPlaying = true
                }
            }
        }
    }

    func pause() {
        switch media {
        case .youtube: webView?.evaluateJavaScript("pauseVideo()")
        case .file: avPlayer?.pause()
        }
        isPlaying = false
    }

    private func applyRate() {
        switch media {
        case .youtube:
            webView?.evaluateJavaScript("setRate(\(rate))")
        case .file:
            if isPlaying { avPlayer?.rate = Float(rate) }
            avPlayer?.defaultRate = Float(rate)
        }
    }

    // MARK: Sự kiện từ trang YouTube

    fileprivate func handle(_ message: [String: Any]) {
        if message["ready"] != nil {
            isReady = true
            errorMessage = nil
            applyRate()
            if let (start, end) = pendingSegment {
                pendingSegment = nil
                let endJS = end.map { String($0) } ?? "null"
                webView?.evaluateJavaScript("playSegment(\(start), \(endJS), \(rate))")
            }
        }
        if let state = message["state"] as? Int {
            isPlaying = state == 1 // YT.PlayerState.PLAYING
        }
        if message["segmentEnded"] != nil {
            isPlaying = false
        }
        if let code = message["error"] as? Int {
            // 101/150: chủ kênh không cho nhúng; 100: video đã bị xóa hoặc riêng tư.
            errorMessage = [100: "Video không còn trên YouTube.", 101: "Chủ kênh không cho phép phát video này trong ứng dụng.",
                            150: "Chủ kênh không cho phép phát video này trong ứng dụng."][code]
                ?? "Không phát được video (mã \(code))."
        }
    }
}

/// Khung video 16:9 của bài nghe.
struct LessonPlayerView: View {
    let player: LessonPlayer

    var body: some View {
        ZStack {
            Color.black
            switch player.media {
            case .youtube(let videoID, let clipStart, _):
                YouTubePlayerWebView(player: player, videoID: videoID, start: clipStart)
            case .file:
                if let avPlayer = player.avPlayer {
                    VideoPlayer(player: avPlayer)
                }
            }
            if let error = player.errorMessage {
                VStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill").font(.title2)
                    Text(error).font(.footnote).multilineTextAlignment(.center)
                }
                .foregroundStyle(.white)
                .padding()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.black.opacity(0.75))
            }
        }
        .aspectRatio(16 / 9, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

/// Trang HTML nhúng YouTube IFrame Player API. Trình phát luôn hiển thị (theo điều khoản YouTube).
private struct YouTubePlayerWebView: UIViewRepresentable {
    let player: LessonPlayer
    let videoID: String
    let start: Double

    /// YouTube cần trang nhúng có địa chỉ https hợp lệ (gửi kèm làm Referer/origin),
    /// nếu không trình phát báo lỗi cấu hình. Đổi thành tên miền của bạn khi có.
    static let embedOrigin = URL(string: "https://tingting.app")!

    func makeCoordinator() -> Coordinator { Coordinator(player: player) }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = []
        configuration.userContentController.add(context.coordinator, name: "yt")
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.isOpaque = false
        webView.backgroundColor = .black
        webView.scrollView.isScrollEnabled = false
        player.webView = webView
        webView.loadHTMLString(Self.html(videoID: videoID, start: start), baseURL: Self.embedOrigin)
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {}

    static func dismantleUIView(_ webView: WKWebView, coordinator: Coordinator) {
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "yt")
    }

    final class Coordinator: NSObject, WKScriptMessageHandler {
        let player: LessonPlayer

        init(player: LessonPlayer) {
            self.player = player
        }

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let body = message.body as? [String: Any] else { return }
            Task { @MainActor [player] in player.handle(body) }
        }
    }

    private static func html(videoID: String, start: Double) -> String {
        let safeID = videoID.filter { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }
        return """
        <!DOCTYPE html><html><head>
        <meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1,user-scalable=no">
        <style>html,body{margin:0;padding:0;background:#000;height:100%;overflow:hidden}#p{position:absolute;inset:0;width:100%;height:100%}</style>
        </head><body><div id="p"></div>
        <script src="https://www.youtube.com/iframe_api"></script>
        <script>
        var player, endAt = null, timer = null;
        function post(m){ window.webkit.messageHandlers.yt.postMessage(m); }
        function onYouTubeIframeAPIReady(){
          player = new YT.Player('p', {
            videoId: '\(safeID)',
            playerVars: { playsinline: 1, rel: 0, modestbranding: 1, controls: 1, start: \(Int(start)), origin: '\(embedOrigin.absoluteString)' },
            events: {
              onReady: function(){ post({ ready: true }); },
              onStateChange: function(e){ post({ state: e.data }); },
              onError: function(e){ post({ error: e.data }); }
            }
          });
        }
        function playSegment(s, e, r){
          endAt = e; clearInterval(timer);
          player.seekTo(s, true); player.setPlaybackRate(r); player.playVideo();
          if (e !== null) {
            timer = setInterval(function(){
              if (player.getCurrentTime() >= endAt) {
                player.pauseVideo(); endAt = null; clearInterval(timer); post({ segmentEnded: true });
              }
            }, 100);
          }
        }
        function pauseVideo(){ clearInterval(timer); endAt = null; if (player) player.pauseVideo(); }
        function setRate(r){ if (player) player.setPlaybackRate(r); }
        </script></body></html>
        """
    }
}
