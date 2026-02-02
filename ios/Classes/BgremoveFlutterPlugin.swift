import Flutter
import UIKit
import WebKit

public class BgremoveFlutterPlugin: NSObject, FlutterPlugin, WKScriptMessageHandler {
  private var channel: FlutterMethodChannel?
  private var webView: WKWebView?
  private var isInitialized = false
  
  public static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(name: "bgremove_flutter", binaryMessenger: registrar.messenger())
    let instance = BgremoveFlutterPlugin()
    instance.channel = channel
    registrar.addMethodCallDelegate(instance, channel: channel)
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "initialize":
      initializeWebView(result: result)
    case "getCapabilities":
      getCapabilities(result: result)
    case "removeBackground":
      guard let args = call.arguments as? [String: Any],
            let imageData = args["imageData"] as? FlutterStandardTypedData,
            let outputFormat = args["outputFormat"] as? String else {
        result(FlutterError(code: "INVALID_ARGS", message: "Invalid arguments", details: nil))
        return
      }
      let callbackId = args["callbackId"] as? Int
      removeBackground(imageData: imageData.data, outputFormat: outputFormat, callbackId: callbackId, result: result)
    case "removeBackgroundFromFile":
      guard let args = call.arguments as? [String: Any],
            let filePath = args["filePath"] as? String,
            let outputFormat = args["outputFormat"] as? String else {
        result(FlutterError(code: "INVALID_ARGS", message: "Invalid arguments", details: nil))
        return
      }
      let callbackId = args["callbackId"] as? Int
      removeBackgroundFromFile(filePath: filePath, outputFormat: outputFormat, callbackId: callbackId, result: result)
    case "isWebGpuSupported":
      isWebGpuSupported(result: result)
    default:
      result(FlutterMethodNotImplemented)
    }
  }
  
  private func initializeWebView(result: @escaping FlutterResult) {
    if isInitialized {
      result(nil)
      return
    }
    
    DispatchQueue.main.async {
      let config = WKWebViewConfiguration()
      config.preferences.setValue(true, forKey: "allowFileAccessFromFileURLs")
      
      let contentController = WKUserContentController()
      contentController.add(self, name: "FlutterBridge")
      config.userContentController = contentController
      
      self.webView = WKWebView(frame: .zero, configuration: config)
      
      let htmlContent = """
        <!DOCTYPE html>
        <html>
        <head>
          <meta charset="UTF-8">
          <script type="module">
            import { removeBackground, getCapabilities } from 'https://esm.sh/rembg-webgpu@0.2.1';
            
            window.bgremove = {
              getCapabilities: async function() {
                return await getCapabilities();
              },
              
              removeBackground: async function(base64Image, callbackId) {
                try {
                  const blob = await fetch(base64Image).then(r => r.blob());
                  
                  const result = await removeBackground(blob, {
                    progress: (phase, progress) => {
                      if (callbackId !== null) {
                        window.webkit.messageHandlers.FlutterBridge.postMessage({
                          type: 'progress',
                          callbackId: callbackId,
                          phase: phase,
                          progress: progress
                        });
                      }
                    }
                  });
                  
                  const reader = new FileReader();
                  reader.readAsDataURL(result);
                  return new Promise((resolve) => {
                    reader.onloadend = () => resolve(reader.result);
                  });
                } catch (error) {
                  throw error.message;
                }
              }
            };
            
            window.webkit.messageHandlers.FlutterBridge.postMessage({type: 'ready'});
          </script>
        </head>
        <body></body>
        </html>
      """
      
      self.webView?.loadHTMLString(htmlContent, baseURL: URL(string: "https://localhost"))
      self.isInitialized = true
      result(nil)
    }
  }
  
  public func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
    guard let dict = message.body as? [String: Any],
          let type = dict["type"] as? String else {
      return
    }
    
    switch type {
    case "progress":
      guard let callbackId = dict["callbackId"] as? Int,
            let phase = dict["phase"] as? String,
            let progress = dict["progress"] as? Double else {
        return
      }
      channel?.invokeMethod("onProgress", arguments: [
        "callbackId": callbackId,
        "phase": phase,
        "progress": progress
      ])
    case "ready":
      break
    default:
      break
    }
  }
  
  private func getCapabilities(result: @escaping FlutterResult) {
    executeJs(script: "JSON.stringify(await window.bgremove.getCapabilities())") { jsonStr in
      guard let data = jsonStr.data(using: .utf8),
            let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
        result(FlutterError(code: "ERROR", message: "Failed to parse capabilities", details: nil))
        return
      }
      result(json)
    }
  }
  
  private func removeBackground(imageData: Data, outputFormat: String, callbackId: Int?, result: @escaping FlutterResult) {
    let base64 = imageData.base64EncodedString()
    let dataUrl = "data:image/jpeg;base64,\(base64)"
    
    executeJs(script: "await window.bgremove.removeBackground('\(dataUrl)', \(callbackId ?? -1))") { resultDataUrl in
      guard let commaIndex = resultDataUrl.firstIndex(of: ",") else {
        result(FlutterError(code: "ERROR", message: "Invalid result format", details: nil))
        return
      }
      
      let base64Result = String(resultDataUrl[resultDataUrl.index(after: commaIndex)...])
      guard let resultData = Data(base64Encoded: base64Result) else {
        result(FlutterError(code: "ERROR", message: "Failed to decode result", details: nil))
        return
      }
      
      result([
        "imageData": FlutterStandardTypedData(bytes: resultData),
        "format": outputFormat
      ])
    }
  }
  
  private func removeBackgroundFromFile(filePath: String, outputFormat: String, callbackId: Int?, result: @escaping FlutterResult) {
    guard let imageData = try? Data(contentsOf: URL(fileURLWithPath: filePath)) else {
      result(FlutterError(code: "ERROR", message: "Failed to read file", details: nil))
      return
    }
    removeBackground(imageData: imageData, outputFormat: outputFormat, callbackId: callbackId, result: result)
  }
  
  private func isWebGpuSupported(result: @escaping FlutterResult) {
    executeJs(script: "'gpu' in navigator") { supported in
      result(supported == "true")
    }
  }
  
  private func executeJs(script: String, callback: @escaping (String) -> Void) {
    DispatchQueue.main.async {
      self.webView?.evaluateJavaScript("(async () => { return \(script) })()") { (value, error) in
        if let error = error {
          callback("")
          return
        }
        callback((value as? String) ?? "")
      }
    }
  }
}