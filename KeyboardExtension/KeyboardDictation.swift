import UIKit
import WebKit
import KeyboardCore
@preconcurrency import Speech
@preconcurrency import AVFoundation

/// Dictation inside the keyboard. Needs Full Access; its switch starts on and
/// the person can turn it off. Skipped when memory is short.
///
/// iOS does not let a keyboard extension record with AVAudioEngine even with
/// Full Access, so the audio comes from a small hidden web page that asks
/// WebKit for the microphone and hands back 16-bit samples. Recognition is
/// Apple's on-device speech recognizer; if this device cannot recognize on
/// device, nothing is recorded. No audio or text leaves the device, and
/// neither is kept after the text is inserted.
///
/// The capture approach (a hidden `WKWebView`, `getUserMedia` and a script
/// processor that posts PCM) is adapted from Hex's `KeyboardWebCapture`
/// (github.com/anomalyco/hex, MIT License, Copyright (c) 2026 Christopher
/// Langton). See THIRD_PARTY_NOTICES.md.
///
/// This has not been proven on every device. Every failure ends the session
/// and reports a reason, and the keyboard then offers the app handoff instead.
@MainActor
final class KeyboardDictation: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
    enum Failure: String {
        case notAuthorized, noOnDeviceRecognition, microphone, page, recognizer
        var message: String {
            switch self {
            case .notAuthorized: "Allow microphone and speech recognition in the TabForge app first"
            case .noOnDeviceRecognition: "This device can’t recognize speech on the device here"
            case .microphone: "The keyboard couldn’t reach the microphone here"
            case .page, .recognizer: "Dictation in the keyboard stopped unexpectedly"
            }
        }
    }

    /// Longest single recording. The session then finishes by itself.
    static let maximumDuration: Duration = .seconds(60)
    /// How long the microphone may take to start before the session gives up.
    static let startupAllowance: Duration = .seconds(6)

    var onStarted: (() -> Void)?
    /// How loud each short slice of sound was, 0 to 1, about 20 times a
    /// second while listening. Only this number leaves the recorder.
    var onLevel: ((Float) -> Void)?
    /// The finished text, once. Empty when nothing was heard.
    var onFinished: ((String) -> Void)?
    var onFailed: ((Failure) -> Void)?
    private(set) var isActive = false

    private var webView: WKWebView?
    private var isLoaded = false
    private var recognizer: SFSpeechRecognizer?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var format: AVAudioFormat?
    private var transcript = ""
    private var finishing = false
    private var timeout: Task<Void, Never>?
    private var generation = 0

    /// Whether a session could start at all. Permission prompts belong to the
    /// app; the keyboard never asks.
    static var isAuthorized: Bool {
        SFSpeechRecognizer.authorizationStatus() == .authorized && AVAudioApplication.shared.recordPermission == .granted
    }

    func start(in host: UIView) {
        guard !isActive else { return }
        guard Self.isAuthorized else { onFailed?(.notAuthorized); return }
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US")),
              recognizer.isAvailable, recognizer.supportsOnDeviceRecognition else { onFailed?(.noOnDeviceRecognition); return }
        self.recognizer = recognizer
        isActive = true; finishing = false; transcript = ""
        generation += 1
        if webView == nil {
            let configuration = WKWebViewConfiguration()
            configuration.allowsInlineMediaPlayback = true
            configuration.mediaTypesRequiringUserActionForPlayback = []
            configuration.websiteDataStore = .nonPersistent()
            configuration.userContentController.add(WeakScriptHandler(self), name: "tabforge")
            let view = WKWebView(frame: CGRect(x: 0, y: 0, width: 2, height: 2), configuration: configuration)
            view.navigationDelegate = self
            view.uiDelegate = self
            view.isUserInteractionEnabled = false
            view.alpha = 0.02
            view.accessibilityElementsHidden = true
            webView = view
            isLoaded = false
            view.loadHTMLString(Self.page, baseURL: Self.pageURL)
        }
        if let webView, webView.superview !== host { host.addSubview(webView) }
        if isLoaded { webView?.evaluateJavaScript("tfStart()") }
        let current = generation
        timeout = Task { [weak self] in
            // The page must reach the microphone promptly. If it never
            // answers, say so, and the keyboard offers the app instead.
            try? await Task.sleep(for: Self.startupAllowance)
            guard !Task.isCancelled, let self, self.generation == current else { return }
            if self.request == nil { self.fail(.microphone); return }
            try? await Task.sleep(for: Self.maximumDuration)
            guard !Task.isCancelled, self.generation == current else { return }
            self.finish()
        }
    }

    /// Stops listening and delivers what was recognized.
    func finish() {
        guard isActive, !finishing else { return }
        finishing = true
        webView?.evaluateJavaScript("tfStop()")
        request?.endAudio()
        let current = generation
        // The recognizer normally answers at once; never wait on it for long.
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))
            guard let self, self.generation == current, self.isActive else { return }
            self.complete()
        }
        if task == nil { complete() }
    }

    /// Stops at once, frees the web view and delivers what was recognized so
    /// far, without waiting for the recognizer. For a memory warning, where
    /// the memory must go back now and the words should not be lost.
    func finishNow() {
        guard isActive else { cancel(); return }
        let text = transcript
        generation += 1
        end()
        tearDown()
        onFinished?(text)
    }

    /// Stops and discards everything, including the web view.
    func cancel() {
        guard isActive || webView != nil else { return }
        generation += 1
        end()
        tearDown()
    }

    private func complete() {
        guard isActive else { return }
        let text = transcript
        end()
        onFinished?(text)
    }

    private func fail(_ failure: Failure) {
        guard isActive else { return }
        end()
        tearDown()
        onFailed?(failure)
    }

    private func end() {
        isActive = false; finishing = false
        timeout?.cancel(); timeout = nil
        webView?.evaluateJavaScript("tfStop()")
        task?.cancel(); task = nil
        request = nil; format = nil; recognizer = nil
        transcript = ""
        webView?.removeFromSuperview()
    }

    private func tearDown() {
        guard let webView else { return }
        webView.stopLoading()
        webView.navigationDelegate = nil; webView.uiDelegate = nil
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "tabforge")
        webView.removeFromSuperview()
        self.webView = nil; isLoaded = false
    }

    private func beginRecognition(sampleRate: Double) {
        guard isActive, let recognizer, let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1) else {
            fail(.recognizer); return
        }
        self.format = format
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = true
        request.addsPunctuation = true
        self.request = request
        let current = generation
        task = recognizer.recognitionTask(with: request) { [weak self] result, error in
            let text = result?.bestTranscription.formattedString
            let isFinal = result?.isFinal ?? false
            let failed = error != nil
            Task { @MainActor in
                guard let self, self.generation == current, self.isActive else { return }
                if let text { self.transcript = text }
                if isFinal || (failed && self.finishing) { self.complete() }
                else if failed { self.fail(.recognizer) }
            }
        }
        onStarted?()
    }

    private func append(_ data: Data) {
        guard isActive, !finishing, let format, let request else { return }
        let count = data.count / 2
        guard count > 0, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count)),
              let target = buffer.floatChannelData?[0] else { return }
        buffer.frameLength = AVAudioFrameCount(count)
        var squares: Float = 0
        data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            let samples = raw.bindMemory(to: Int16.self)
            for index in 0..<count {
                let value = Float(Int16(littleEndian: samples[index])) / 32_768
                target[index] = value
                squares += value * value
            }
        }
        request.append(buffer)
        onLevel?(DictationWaveform.level(rootMeanSquare: (squares / Float(count)).squareRoot()))
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
        // The page is a string built into the keyboard. Nothing else may load,
        // and the page's own policy refuses every network request.
        let url = navigationAction.request.url
        decisionHandler(url == Self.pageURL || url?.scheme == "about" ? .allow : .cancel)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        isLoaded = true
        if isActive, !finishing { webView.evaluateJavaScript("tfStart()") }
    }

    func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin,
                 initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType,
                 decisionHandler: @escaping @MainActor (WKPermissionDecision) -> Void) {
        // Only this keyboard's own page is ever loaded, and only for the microphone.
        decisionHandler(type == .microphone && isActive ? .grant : .deny)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        isLoaded = false
        fail(.page)
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], let type = body["type"] as? String else { return }
        switch type {
        case "started": beginRecognition(sampleRate: (body["rate"] as? Double) ?? 48_000)
        case "pcm":
            if let encoded = body["data"] as? String, let data = Data(base64Encoded: encoded) { append(data) }
        case "error": fail(.microphone)
        default: break
        }
    }

    /// A name that can never resolve. It gives the page the secure origin
    /// WebKit requires before it offers the microphone.
    private static let pageURL = URL(string: "https://keyboard.tabforge.invalid/")!

    private static let page = """
    <!doctype html><meta charset="utf-8">
    <meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src 'unsafe-inline'; media-src mediastream:">
    <script>
    let ctx = null, stream = null, source = null, node = null, running = false;
    const post = (m) => webkit.messageHandlers.tabforge.postMessage(m);
    async function tfStart() {
      if (running) return;
      running = true;
      try {
        const s = await navigator.mediaDevices.getUserMedia({ audio: { channelCount: 1 } });
        if (!running) { s.getTracks().forEach((t) => t.stop()); return; }
        stream = s;
        ctx = new AudioContext();
        await ctx.resume();
        source = ctx.createMediaStreamSource(stream);
        node = ctx.createScriptProcessor(2048, 1, 1);
        node.onaudioprocess = (event) => {
          if (!running) return;
          const input = event.inputBuffer.getChannelData(0);
          const pcm = new Int16Array(input.length);
          for (let i = 0; i < input.length; i++) {
            const v = Math.max(-1, Math.min(1, input[i]));
            pcm[i] = v < 0 ? v * 0x8000 : v * 0x7fff;
          }
          const bytes = new Uint8Array(pcm.buffer);
          let binary = "";
          for (let i = 0; i < bytes.length; i += 0x8000) binary += String.fromCharCode.apply(null, bytes.subarray(i, i + 0x8000));
          post({ type: "pcm", data: btoa(binary) });
        };
        source.connect(node);
        node.connect(ctx.destination);
        post({ type: "started", rate: ctx.sampleRate });
      } catch (error) {
        running = false;
        post({ type: "error", message: (error && error.name) || "unknown" });
      }
    }
    async function tfStop() {
      running = false;
      try { node && node.disconnect(); source && source.disconnect(); } catch (e) {}
      if (stream) stream.getTracks().forEach((t) => t.stop());
      if (ctx) { try { await ctx.close(); } catch (e) {} }
      ctx = stream = source = node = null;
    }
    </script>
    """
}

private final class WeakScriptHandler: NSObject, WKScriptMessageHandler {
    weak var target: (any WKScriptMessageHandler)?
    init(_ target: any WKScriptMessageHandler) { self.target = target }
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(controller, didReceive: message)
    }
}
