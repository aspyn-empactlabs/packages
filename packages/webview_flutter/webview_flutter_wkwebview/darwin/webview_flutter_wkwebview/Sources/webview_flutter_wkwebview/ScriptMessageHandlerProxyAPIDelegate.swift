// Copyright 2013 The Flutter Authors
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

import WebKit

/// Implementation of `WKScriptMessageHandler` that calls to Dart in callback methods.
class ScriptMessageHandlerImpl: NSObject, WKScriptMessageHandler {
  let api: PigeonApiProtocolWKScriptMessageHandler
  // Held weakly: the `WKUserContentController` strongly retains this handler and
  // can outlive the registrar (owned by the plugin/engine) during teardown or
  // when a prewarmed web view is reused. A dangling `unowned` reference here
  // aborts the process when a late script message arrives.
  weak var registrar: ProxyAPIRegistrar?

  init(api: PigeonApiProtocolWKScriptMessageHandler, registrar: ProxyAPIRegistrar) {
    self.api = api
    self.registrar = registrar
  }

  func userContentController(
    _ userContentController: WKUserContentController, didReceive message: WKScriptMessage
  ) {
    guard let registrar = registrar else { return }
    registrar.dispatchOnMainThread { onFailure in
      self.api.didReceiveScriptMessage(
        pigeonInstance: self, controller: userContentController, message: message
      ) { result in
        if case .failure(let error) = result {
          onFailure("WKScriptMessageHandler.didReceiveScriptMessage", error)
        }
      }
    }
  }
}

/// ProxyApi implementation for `WKScriptMessageHandler`.
///
/// This class may handle instantiating native object instances that are attached to a Dart instance
/// or handle method calls on the associated native class or an instance of that class.
class ScriptMessageHandlerProxyAPIDelegate: PigeonApiDelegateWKScriptMessageHandler {
  func pigeonDefaultConstructor(pigeonApi: PigeonApiWKScriptMessageHandler) throws
    -> WKScriptMessageHandler
  {
    return ScriptMessageHandlerImpl(
      api: pigeonApi, registrar: pigeonApi.pigeonRegistrar as! ProxyAPIRegistrar)
  }
}
