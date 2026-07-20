// Copyright 2013 The Flutter Authors
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

import WebKit

/// Guarantees a WebKit completion/decision handler is invoked exactly once.
///
/// WebKit's `CompletionHandlerCallChecker` aborts the process with an
/// `NSInternalInconsistencyException` if a delegate completion handler is
/// deallocated without being called. When the web view or Flutter engine is torn
/// down while a call to Dart is still pending, the reply never arrives and the
/// captured handler would otherwise be released without being invoked. This
/// wrapper invokes the handler with `defaultValue` when it is deallocated if it
/// has not already been called, and ignores any subsequent calls.
final class CallOnceCompletionHandler<Value> {
  private var handler: ((Value) -> Void)?
  private let defaultValue: Value

  init(defaultValue: Value, _ handler: @escaping (Value) -> Void) {
    self.defaultValue = defaultValue
    self.handler = handler
  }

  /// Invokes the wrapped handler with `value`, or does nothing if it has already
  /// been invoked. Must be called on the main thread.
  func complete(_ value: Value) {
    guard let handler = self.handler else { return }
    self.handler = nil
    handler(value)
  }

  deinit {
    guard let handler = self.handler else { return }
    self.handler = nil
    // The reply from Dart never arrived (e.g. the web view / Flutter engine was
    // torn down while the callback was pending). Invoke the handler with a safe
    // default on the main thread so WebKit's completion-handler checker is
    // satisfied instead of aborting the process.
    let defaultValue = self.defaultValue
    DispatchQueue.main.async {
      handler(defaultValue)
    }
  }
}

/// Implementation of `WKNavigationDelegate` that calls to Dart in callback methods.
public class NavigationDelegateImpl: NSObject, WKNavigationDelegate {
  let api: PigeonApiProtocolWKNavigationDelegate
  // Held weakly for consistency with `ScriptMessageHandlerImpl` and as
  // defense-in-depth. `WKWebView.navigationDelegate` is a weak property, so this
  // delegate is owned by the registrar's instance manager and does not normally
  // outlive the registrar; `weak` (rather than `unowned`) simply ensures any
  // unexpected late callback is a safe no-op instead of a dangling-reference
  // abort. Crash-safety for pending completion handlers is provided separately
  // by `CallOnceCompletionHandler`.
  weak var registrar: ProxyAPIRegistrar?

  init(api: PigeonApiProtocolWKNavigationDelegate, registrar: ProxyAPIRegistrar) {
    self.api = api
    self.registrar = registrar
  }

  public func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
    guard let registrar = registrar else { return }
    registrar.dispatchOnMainThread { onFailure in
      self.api.didFinishNavigation(
        pigeonInstance: self, webView: webView, url: webView.url?.absoluteString
      ) { result in
        if case .failure(let error) = result {
          onFailure("WKNavigationDelegate.didFinishNavigation", error)
        }
      }
    }
  }

  public func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!)
  {
    guard let registrar = registrar else { return }
    registrar.dispatchOnMainThread { onFailure in
      self.api.didStartProvisionalNavigation(
        pigeonInstance: self, webView: webView, url: webView.url?.absoluteString
      ) { result in
        if case .failure(let error) = result {
          onFailure("WKNavigationDelegate.didStartProvisionalNavigation", error)
        }
      }
    }
  }

  public func webView(
    _ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error
  ) {
    guard let registrar = registrar else { return }
    registrar.dispatchOnMainThread { onFailure in
      self.api.didFailNavigation(pigeonInstance: self, webView: webView, error: error as NSError) {
        result in
        if case .failure(let error) = result {
          onFailure("WKNavigationDelegate.didFailNavigation", error)
        }
      }
    }
  }

  public func webView(
    _ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!,
    withError error: Error
  ) {
    guard let registrar = registrar else { return }
    registrar.dispatchOnMainThread { onFailure in
      self.api.didFailProvisionalNavigation(
        pigeonInstance: self, webView: webView, error: error as NSError
      ) { result in
        if case .failure(let error) = result {
          onFailure("WKNavigationDelegate.didFailProvisionalNavigation", error)
        }
      }
    }
  }

  public func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
    guard let registrar = registrar else { return }
    registrar.dispatchOnMainThread { onFailure in
      self.api.webViewWebContentProcessDidTerminate(pigeonInstance: self, webView: webView) {
        result in
        if case .failure(let error) = result {
          onFailure("WKNavigationDelegate.webViewWebContentProcessDidTerminate", error)
        }
      }
    }
  }

  #if compiler(>=6.0)
    public func webView(
      _ webView: WKWebView, decidePolicyFor navigationAction: WebKit.WKNavigationAction,
      decisionHandler: @escaping @MainActor (WebKit.WKNavigationActionPolicy) -> Void
    ) {
      let completion = CallOnceCompletionHandler<WKNavigationActionPolicy>(defaultValue: .cancel) {
        decisionHandler($0)
      }
      guard let registrar = registrar else {
        completion.complete(.cancel)
        return
      }
      registrar.dispatchOnMainThread { onFailure in
        self.api.decidePolicyForNavigationAction(
          pigeonInstance: self, webView: webView, navigationAction: navigationAction
        ) { result in
          DispatchQueue.main.async {
            switch result {
            case .success(let policy):
              switch policy {
              case .allow:
                completion.complete(.allow)
              case .cancel:
                completion.complete(.cancel)
              case .download:
                if #available(iOS 14.5, macOS 11.3, *) {
                  completion.complete(.download)
                } else {
                  completion.complete(.cancel)
                  assertionFailure(
                    registrar.createUnsupportedVersionMessage(
                      "WKNavigationActionPolicy.download",
                      versionRequirements: "iOS 14.5, macOS 11.3"
                    ))
                }
              }
            case .failure(let error):
              completion.complete(.cancel)
              onFailure("WKNavigationDelegate.decidePolicyForNavigationAction", error)
            }
          }
        }
      }
    }
  #else
    public func webView(
      _ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
      decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
      let completion = CallOnceCompletionHandler<WKNavigationActionPolicy>(defaultValue: .cancel) {
        decisionHandler($0)
      }
      guard let registrar = registrar else {
        completion.complete(.cancel)
        return
      }
      registrar.dispatchOnMainThread { onFailure in
        self.api.decidePolicyForNavigationAction(
          pigeonInstance: self, webView: webView, navigationAction: navigationAction
        ) { result in
          DispatchQueue.main.async {
            switch result {
            case .success(let policy):
              switch policy {
              case .allow:
                completion.complete(.allow)
              case .cancel:
                completion.complete(.cancel)
              case .download:
                if #available(iOS 14.5, macOS 11.3, *) {
                  completion.complete(.download)
                } else {
                  completion.complete(.cancel)
                  assertionFailure(
                    registrar.createUnsupportedVersionMessage(
                      "WKNavigationActionPolicy.download",
                      versionRequirements: "iOS 14.5, macOS 11.3"
                    ))
                }
              }
            case .failure(let error):
              completion.complete(.cancel)
              onFailure("WKNavigationDelegate.decidePolicyForNavigationAction", error)
            }
          }
        }
      }
    }
  #endif

  #if compiler(>=6.0)
    public func webView(
      _ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse,
      decisionHandler: @escaping @MainActor (WKNavigationResponsePolicy) -> Void
    ) {
      let completion = CallOnceCompletionHandler<WKNavigationResponsePolicy>(defaultValue: .cancel)
      {
        decisionHandler($0)
      }
      guard let registrar = registrar else {
        completion.complete(.cancel)
        return
      }
      registrar.dispatchOnMainThread { onFailure in
        self.api.decidePolicyForNavigationResponse(
          pigeonInstance: self, webView: webView, navigationResponse: navigationResponse
        ) { result in
          DispatchQueue.main.async {
            switch result {
            case .success(let policy):
              switch policy {
              case .allow:
                completion.complete(.allow)
              case .cancel:
                completion.complete(.cancel)
              case .download:
                if #available(iOS 14.5, macOS 11.3, *) {
                  completion.complete(.download)
                } else {
                  completion.complete(.cancel)
                  assertionFailure(
                    registrar.createUnsupportedVersionMessage(
                      "WKNavigationResponsePolicy.download",
                      versionRequirements: "iOS 14.5, macOS 11.3"
                    ))
                }
              }
            case .failure(let error):
              completion.complete(.cancel)
              onFailure("WKNavigationDelegate.decidePolicyForNavigationResponse", error)
            }
          }
        }
      }
    }
  #else
    public func webView(
      _ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse,
      decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void
    ) {
      let completion = CallOnceCompletionHandler<WKNavigationResponsePolicy>(defaultValue: .cancel)
      {
        decisionHandler($0)
      }
      guard let registrar = registrar else {
        completion.complete(.cancel)
        return
      }
      registrar.dispatchOnMainThread { onFailure in
        self.api.decidePolicyForNavigationResponse(
          pigeonInstance: self, webView: webView, navigationResponse: navigationResponse
        ) { result in
          DispatchQueue.main.async {
            switch result {
            case .success(let policy):
              switch policy {
              case .allow:
                completion.complete(.allow)
              case .cancel:
                completion.complete(.cancel)
              case .download:
                if #available(iOS 14.5, macOS 11.3, *) {
                  completion.complete(.download)
                } else {
                  completion.complete(.cancel)
                  assertionFailure(
                    registrar.createUnsupportedVersionMessage(
                      "WKNavigationResponsePolicy.download",
                      versionRequirements: "iOS 14.5, macOS 11.3"
                    ))
                }
              }
            case .failure(let error):
              completion.complete(.cancel)
              onFailure("WKNavigationDelegate.decidePolicyForNavigationResponse", error)
            }
          }
        }
      }
    }
  #endif

  #if compiler(>=6.0)
    public func webView(
      _ webView: WKWebView, didReceive challenge: URLAuthenticationChallenge,
      completionHandler:
        @escaping @MainActor (URLSession.AuthChallengeDisposition, URLCredential?)
        ->
        Void
    ) {
      let completion = CallOnceCompletionHandler<
        (URLSession.AuthChallengeDisposition, URLCredential?)
      >(
        defaultValue: (.performDefaultHandling, nil)
      ) { completionHandler($0.0, $0.1) }
      guard let registrar = registrar else {
        completion.complete((.performDefaultHandling, nil))
        return
      }
      registrar.dispatchOnMainThread { onFailure in
        self.api.didReceiveAuthenticationChallenge(
          pigeonInstance: self, webView: webView, challenge: challenge
        ) { result in
          DispatchQueue.main.async {
            switch result {
            case .success(let response):
              completion.complete((response.disposition, response.credential))
            case .failure(let error):
              completion.complete((.cancelAuthenticationChallenge, nil))
              onFailure("WKNavigationDelegate.didReceiveAuthenticationChallenge", error)
            }
          }
        }
      }
    }
  #else
    public func webView(
      _ webView: WKWebView, didReceive challenge: URLAuthenticationChallenge,
      completionHandler:
        @escaping (URLSession.AuthChallengeDisposition, URLCredential?) ->
        Void
    ) {
      let completion = CallOnceCompletionHandler<
        (URLSession.AuthChallengeDisposition, URLCredential?)
      >(
        defaultValue: (.performDefaultHandling, nil)
      ) { completionHandler($0.0, $0.1) }
      guard let registrar = registrar else {
        completion.complete((.performDefaultHandling, nil))
        return
      }
      registrar.dispatchOnMainThread { onFailure in
        self.api.didReceiveAuthenticationChallenge(
          pigeonInstance: self, webView: webView, challenge: challenge
        ) { result in
          DispatchQueue.main.async {
            switch result {
            case .success(let response):
              completion.complete((response.disposition, response.credential))
            case .failure(let error):
              completion.complete((.cancelAuthenticationChallenge, nil))
              onFailure("WKNavigationDelegate.didReceiveAuthenticationChallenge", error)
            }
          }
        }
      }
    }
  #endif
}

/// ProxyApi implementation for `WKNavigationDelegate`.
///
/// This class may handle instantiating native object instances that are attached to a Dart instance
/// or handle method calls on the associated native class or an instance of that class.
class NavigationDelegateProxyAPIDelegate: PigeonApiDelegateWKNavigationDelegate {
  func pigeonDefaultConstructor(pigeonApi: PigeonApiWKNavigationDelegate) throws
    -> WKNavigationDelegate
  {
    return NavigationDelegateImpl(
      api: pigeonApi, registrar: pigeonApi.pigeonRegistrar as! ProxyAPIRegistrar)
  }
}
