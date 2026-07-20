// Copyright 2013 The Flutter Authors
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

import WebKit
import XCTest

@testable import webview_flutter_wkwebview

class UIDelegateProxyAPITests: XCTestCase {
  func testPigeonDefaultConstructor() {
    let registrar = TestProxyApiRegistrar()
    let api = registrar.apiDelegate.pigeonApiWKUIDelegate(registrar)

    let instance = try? api.pigeonDelegate.pigeonDefaultConstructor(pigeonApi: api)
    XCTAssertNotNil(instance)
  }

  @MainActor func testOnCreateWebView() {
    let api = TestDelegateApi()
    let registrar = TestProxyApiRegistrar()
    let instance = UIDelegateImpl(api: api, registrar: registrar)
    let webView = WKWebView(frame: .zero)
    let configuration = WKWebViewConfiguration()
    let navigationAction = TestNavigationAction()

    let result = instance.webView(
      webView, createWebViewWith: configuration, for: navigationAction,
      windowFeatures: WKWindowFeatures())

    XCTAssertEqual(api.onCreateWebViewArgs, [webView, configuration, navigationAction])
    XCTAssertNil(result)
  }

  @available(iOS 15.0, macOS 12.0, *)
  @MainActor func testRequestMediaCapturePermission() {
    let api = TestDelegateApi()
    let registrar = TestProxyApiRegistrar()
    let instance = UIDelegateImpl(api: api, registrar: registrar)
    let webView = WKWebView(frame: .zero)
    let origin = SecurityOriginProxyAPITests.testSecurityOrigin
    let frame = TestFrameInfo.instance
    let type: WKMediaCaptureType = .camera

    var resultDecision: WKPermissionDecision?
    let callbackExpectation = expectation(description: "Wait for callback.")
    instance.webView(
      webView, requestMediaCapturePermissionFor: origin, initiatedByFrame: frame, type: type
    ) { decision in
      resultDecision = decision
      callbackExpectation.fulfill()
    }

    wait(for: [callbackExpectation], timeout: 1.0)

    XCTAssertEqual(
      api.requestMediaCapturePermissionArgs, [webView, origin, frame, MediaCaptureType.camera])
    XCTAssertEqual(resultDecision, .prompt)
  }

  @MainActor func testRunJavaScriptAlertPanel() {
    let api = TestDelegateApi()
    let registrar = TestProxyApiRegistrar()
    let instance = UIDelegateImpl(api: api, registrar: registrar)
    let webView = WKWebView(frame: .zero)
    let message = "myString"
    let frame = TestFrameInfo.instance

    instance.webView(webView, runJavaScriptAlertPanelWithMessage: message, initiatedByFrame: frame)
    {
    }

    XCTAssertEqual(api.runJavaScriptAlertPanelArgs, [webView, message, frame])
  }

  @MainActor func testRunJavaScriptConfirmPanel() {
    let api = TestDelegateApi()
    let registrar = TestProxyApiRegistrar()
    let instance = UIDelegateImpl(api: api, registrar: registrar)
    let webView = WKWebView(frame: .zero)
    let message = "myString"
    let frame = TestFrameInfo.instance

    var confirmedResult: Bool?
    let callbackExpectation = expectation(description: "Wait for callback.")
    instance.webView(
      webView, runJavaScriptConfirmPanelWithMessage: message, initiatedByFrame: frame
    ) { confirmed in
      confirmedResult = confirmed
      callbackExpectation.fulfill()
    }

    wait(for: [callbackExpectation], timeout: 1.0)

    XCTAssertEqual(api.runJavaScriptConfirmPanelArgs, [webView, message, frame])
    XCTAssertEqual(confirmedResult, true)
  }

  @MainActor func testRunJavaScriptTextInputPanel() {
    let api = TestDelegateApi()
    let registrar = TestProxyApiRegistrar()
    let instance = UIDelegateImpl(api: api, registrar: registrar)
    let webView = WKWebView(frame: .zero)
    let prompt = "myString"
    let defaultText = "myString3"
    let frame = TestFrameInfo.instance

    var inputResult: String?
    let callbackExpectation = expectation(description: "Wait for callback.")
    instance.webView(
      webView, runJavaScriptTextInputPanelWithPrompt: prompt, defaultText: defaultText,
      initiatedByFrame: frame
    ) { input in
      inputResult = input
      callbackExpectation.fulfill()
    }

    wait(for: [callbackExpectation], timeout: 1.0)

    XCTAssertEqual(api.runJavaScriptTextInputPanelArgs, [webView, prompt, defaultText, frame])
    XCTAssertEqual(inputResult, "myString2")
  }

  /// Regression test for the fatal `NSInternalInconsistencyException` ("Completion
  /// handler passed to ... runJavaScriptAlertPanel ... was not called"). When the
  /// web view / Flutter engine is torn down while a JavaScript dialog is pending,
  /// the Dart reply never arrives and the captured completion handler used to be
  /// released without being invoked, crashing the app via WebKit's
  /// `CompletionHandlerCallChecker`. The completion handler must always be called.
  @MainActor func testRunJavaScriptAlertPanelCallsCompletionHandlerWhenReplyNeverArrives() {
    let api = TestUIDelegateApiNeverReplies()
    let registrar = TestProxyApiRegistrar()
    let instance = UIDelegateImpl(api: api, registrar: registrar)
    let webView = WKWebView(frame: .zero)
    let frame = TestFrameInfo.instance

    let callbackExpectation = expectation(
      description: "completion handler must be called even when Dart never replies")
    instance.webView(
      webView, runJavaScriptAlertPanelWithMessage: "message", initiatedByFrame: frame
    ) {
      callbackExpectation.fulfill()
    }

    wait(for: [callbackExpectation], timeout: 2.0)
  }

  /// See `testRunJavaScriptAlertPanelCallsCompletionHandlerWhenReplyNeverArrives`.
  /// The confirm panel must resolve to the safe default (`false`, i.e. cancelled)
  /// when the Dart reply never arrives.
  @MainActor func testRunJavaScriptConfirmPanelCallsCompletionHandlerWhenReplyNeverArrives() {
    let api = TestUIDelegateApiNeverReplies()
    let registrar = TestProxyApiRegistrar()
    let instance = UIDelegateImpl(api: api, registrar: registrar)
    let webView = WKWebView(frame: .zero)
    let frame = TestFrameInfo.instance

    var confirmedResult: Bool?
    let callbackExpectation = expectation(
      description: "completion handler must be called even when Dart never replies")
    instance.webView(
      webView, runJavaScriptConfirmPanelWithMessage: "message", initiatedByFrame: frame
    ) { confirmed in
      confirmedResult = confirmed
      callbackExpectation.fulfill()
    }

    wait(for: [callbackExpectation], timeout: 2.0)
    XCTAssertEqual(confirmedResult, false)
  }

  /// See `testRunJavaScriptAlertPanelCallsCompletionHandlerWhenReplyNeverArrives`.
  /// The text input panel must resolve to the safe default (`nil`, i.e. cancelled)
  /// when the Dart reply never arrives.
  @MainActor func testRunJavaScriptTextInputPanelCallsCompletionHandlerWhenReplyNeverArrives() {
    let api = TestUIDelegateApiNeverReplies()
    let registrar = TestProxyApiRegistrar()
    let instance = UIDelegateImpl(api: api, registrar: registrar)
    let webView = WKWebView(frame: .zero)
    let frame = TestFrameInfo.instance

    var inputResult: String? = "unset"
    let callbackExpectation = expectation(
      description: "completion handler must be called even when Dart never replies")
    instance.webView(
      webView, runJavaScriptTextInputPanelWithPrompt: "prompt", defaultText: "default",
      initiatedByFrame: frame
    ) { input in
      inputResult = input
      callbackExpectation.fulfill()
    }

    wait(for: [callbackExpectation], timeout: 2.0)
    XCTAssertNil(inputResult)
  }

  /// See `testRunJavaScriptAlertPanelCallsCompletionHandlerWhenReplyNeverArrives`.
  /// The media capture permission decision handler must resolve to the safe
  /// default (`.deny`) when the Dart reply never arrives.
  @available(iOS 15.0, macOS 12.0, *)
  @MainActor func testRequestMediaCapturePermissionCallsDecisionHandlerWhenReplyNeverArrives() {
    let api = TestUIDelegateApiNeverReplies()
    let registrar = TestProxyApiRegistrar()
    let instance = UIDelegateImpl(api: api, registrar: registrar)
    let webView = WKWebView(frame: .zero)
    let origin = SecurityOriginProxyAPITests.testSecurityOrigin
    let frame = TestFrameInfo.instance

    var resultDecision: WKPermissionDecision?
    let callbackExpectation = expectation(
      description: "decision handler must be called even when Dart never replies")
    instance.webView(
      webView, requestMediaCapturePermissionFor: origin, initiatedByFrame: frame, type: .camera
    ) { decision in
      resultDecision = decision
      callbackExpectation.fulfill()
    }

    wait(for: [callbackExpectation], timeout: 2.0)
    XCTAssertEqual(resultDecision, .deny)
  }

  /// Regression test for the fatal `SIGABRT` ("Attempted to read an unowned
  /// reference but object ... was already destroyed"). If a `WKUIDelegate`
  /// callback ever arrives after the `ProxyAPIRegistrar` (owned by the
  /// plugin/engine) has been deallocated during teardown, reading the registrar
  /// must be a safe no-op instead of aborting the process.
  @MainActor func testRunJavaScriptAlertPanelAfterRegistrarDeallocatedIsIgnored() {
    let api = TestDelegateApi()
    var registrar: TestProxyApiRegistrar? = TestProxyApiRegistrar()
    let instance = UIDelegateImpl(api: api, registrar: registrar!)

    // Simulate engine/plugin teardown: nothing else retains the registrar, so
    // this deallocates it while the delegate is still alive.
    registrar = nil

    let webView = WKWebView(frame: .zero)
    instance.webView(
      webView, runJavaScriptAlertPanelWithMessage: "message",
      initiatedByFrame: TestFrameInfo.instance
    ) {}

    XCTAssertNil(api.runJavaScriptAlertPanelArgs)
  }
}

class TestDelegateApi: PigeonApiProtocolWKUIDelegate {
  var onCreateWebViewArgs: [AnyHashable?]? = nil
  var requestMediaCapturePermissionArgs: [AnyHashable?]? = nil
  var runJavaScriptAlertPanelArgs: [AnyHashable?]? = nil
  var runJavaScriptConfirmPanelArgs: [AnyHashable?]? = nil
  var runJavaScriptTextInputPanelArgs: [AnyHashable?]? = nil

  func onCreateWebView(
    pigeonInstance pigeonInstanceArg: WKUIDelegate, webView webViewArg: WKWebView,
    configuration configurationArg: WKWebViewConfiguration,
    navigationAction navigationActionArg: WKNavigationAction,
    completion: @escaping (Result<Void, PigeonError>) -> Void
  ) {
    onCreateWebViewArgs = [webViewArg, configurationArg, navigationActionArg]
  }

  func requestMediaCapturePermission(
    pigeonInstance pigeonInstanceArg: WKUIDelegate, webView webViewArg: WKWebView,
    origin originArg: WKSecurityOrigin, frame frameArg: WKFrameInfo, type typeArg: MediaCaptureType,
    completion: @escaping (Result<PermissionDecision, PigeonError>) -> Void
  ) {
    requestMediaCapturePermissionArgs = [webViewArg, originArg, frameArg, typeArg]
    completion(.success(.prompt))
  }

  func runJavaScriptAlertPanel(
    pigeonInstance pigeonInstanceArg: WKUIDelegate, webView webViewArg: WKWebView,
    message messageArg: String, frame frameArg: WKFrameInfo,
    completion: @escaping (Result<Void, PigeonError>) -> Void
  ) {
    runJavaScriptAlertPanelArgs = [webViewArg, messageArg, frameArg]
  }

  func runJavaScriptConfirmPanel(
    pigeonInstance pigeonInstanceArg: WKUIDelegate, webView webViewArg: WKWebView,
    message messageArg: String, frame frameArg: WKFrameInfo,
    completion: @escaping (Result<Bool, PigeonError>) -> Void
  ) {
    runJavaScriptConfirmPanelArgs = [webViewArg, messageArg, frameArg]
    completion(.success(true))
  }

  func runJavaScriptTextInputPanel(
    pigeonInstance pigeonInstanceArg: WKUIDelegate, webView webViewArg: WKWebView,
    prompt promptArg: String, defaultText defaultTextArg: String?, frame frameArg: WKFrameInfo,
    completion: @escaping (Result<String?, PigeonError>) -> Void
  ) {
    runJavaScriptTextInputPanelArgs = [webViewArg, promptArg, defaultTextArg, frameArg]
    completion(.success("myString2"))
  }
}

/// Simulates the Dart side never sending a reply for a `WKUIDelegate` callback,
/// e.g. because the web view or Flutter engine was torn down while a JavaScript
/// dialog was on screen. Each reply closure is neither invoked nor retained, so
/// it is released without the completion handler ever being called.
class TestUIDelegateApiNeverReplies: TestDelegateApi {
  override func requestMediaCapturePermission(
    pigeonInstance pigeonInstanceArg: WKUIDelegate, webView webViewArg: WKWebView,
    origin originArg: WKSecurityOrigin, frame frameArg: WKFrameInfo, type typeArg: MediaCaptureType,
    completion: @escaping (Result<PermissionDecision, PigeonError>) -> Void
  ) {
    requestMediaCapturePermissionArgs = [webViewArg, originArg, frameArg, typeArg]
    // Intentionally does not call or retain `completion`.
  }

  override func runJavaScriptAlertPanel(
    pigeonInstance pigeonInstanceArg: WKUIDelegate, webView webViewArg: WKWebView,
    message messageArg: String, frame frameArg: WKFrameInfo,
    completion: @escaping (Result<Void, PigeonError>) -> Void
  ) {
    runJavaScriptAlertPanelArgs = [webViewArg, messageArg, frameArg]
    // Intentionally does not call or retain `completion`.
  }

  override func runJavaScriptConfirmPanel(
    pigeonInstance pigeonInstanceArg: WKUIDelegate, webView webViewArg: WKWebView,
    message messageArg: String, frame frameArg: WKFrameInfo,
    completion: @escaping (Result<Bool, PigeonError>) -> Void
  ) {
    runJavaScriptConfirmPanelArgs = [webViewArg, messageArg, frameArg]
    // Intentionally does not call or retain `completion`.
  }

  override func runJavaScriptTextInputPanel(
    pigeonInstance pigeonInstanceArg: WKUIDelegate, webView webViewArg: WKWebView,
    prompt promptArg: String, defaultText defaultTextArg: String?, frame frameArg: WKFrameInfo,
    completion: @escaping (Result<String?, PigeonError>) -> Void
  ) {
    runJavaScriptTextInputPanelArgs = [webViewArg, promptArg, defaultTextArg, frameArg]
    // Intentionally does not call or retain `completion`.
  }
}
