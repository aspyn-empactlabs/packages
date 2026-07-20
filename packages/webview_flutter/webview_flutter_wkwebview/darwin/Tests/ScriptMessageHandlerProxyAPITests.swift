// Copyright 2013 The Flutter Authors
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

import WebKit
import XCTest

@testable import webview_flutter_wkwebview

class ScriptMessageHandlerProxyAPITests: XCTestCase {
  func testPigeonDefaultConstructor() {
    let registrar = TestProxyApiRegistrar()
    let api = registrar.apiDelegate.pigeonApiWKScriptMessageHandler(registrar)

    let instance = try? api.pigeonDelegate.pigeonDefaultConstructor(pigeonApi: api)
    XCTAssertNotNil(instance)
  }

  @MainActor func testDidReceiveScriptMessage() {
    let api = TestScriptMessageHandlerApi()
    let registrar = TestProxyApiRegistrar()
    let instance = ScriptMessageHandlerImpl(api: api, registrar: registrar)
    let controller = WKUserContentController()
    let message = WKScriptMessage()

    instance.userContentController(controller, didReceive: message)

    XCTAssertEqual(api.didReceiveScriptMessageArgs, [controller, message])
  }

  /// Regression test for the fatal `SIGABRT` ("Attempted to read an unowned
  /// reference but object ... was already destroyed"). A prewarmed / reused
  /// `WKWebView`'s `WKUserContentController` strongly retains this handler, so a
  /// late script message from the web content process can arrive after the
  /// `ProxyAPIRegistrar` (owned by the plugin/engine) has been deallocated
  /// during teardown. Reading the registrar used to abort because it was held
  /// `unowned`; the late message must instead be a safe no-op.
  @MainActor func testDidReceiveScriptMessageAfterRegistrarDeallocatedIsIgnored() {
    let api = TestScriptMessageHandlerApi()
    var registrar: TestProxyApiRegistrar? = TestProxyApiRegistrar()
    let instance = ScriptMessageHandlerImpl(api: api, registrar: registrar!)

    // Simulate engine/plugin teardown: nothing else retains the registrar, so
    // this deallocates it while the handler is still alive.
    registrar = nil

    let controller = WKUserContentController()
    let message = WKScriptMessage()
    instance.userContentController(controller, didReceive: message)

    XCTAssertNil(api.didReceiveScriptMessageArgs)
  }
}

class TestScriptMessageHandlerApi: PigeonApiProtocolWKScriptMessageHandler {
  var didReceiveScriptMessageArgs: [AnyHashable?]? = nil

  func didReceiveScriptMessage(
    pigeonInstance pigeonInstanceArg: WKScriptMessageHandler,
    controller controllerArg: WKUserContentController, message messageArg: WKScriptMessage,
    completion: @escaping (Result<Void, PigeonError>) -> Void
  ) {
    didReceiveScriptMessageArgs = [controllerArg, messageArg]
  }
}
