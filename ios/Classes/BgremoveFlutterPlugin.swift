import Flutter
import UIKit
import WebKit

public class BgremoveFlutterPlugin: NSObject, FlutterPlugin, WKScriptMessageHandler, WKNavigationDelegate {
  private var channel: FlutterMethodChannel?
  private var webView: WKWebView?
  private var isInitialized = false
  private var isWebViewReady = false
  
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
      self.webView?.navigationDelegate = self
      
      let htmlContent = """
        <!DOCTYPE html>
        <html>
        <head>
          <meta charset="UTF-8">
          <meta name="viewport" content="width=device-width, initial-scale=1.0">
          <script type="module">
            console.log('Starting to load rembg-webgpu...');
            
            try {
              const { removeBackground, getCapabilities } = await import('https://esm.sh/rembg-webgpu@0.2.1');
              console.log('rembg-webgpu loaded successfully');
              
              window.bgremove = {
                getCapabilities: async function() {
                  console.log('Getting capabilities...');
                  const caps = await getCapabilities();
                  console.log('Capabilities:', caps);
                  return caps;
                },
                
                removeBackground: async function(base64Image, callbackId) {
                  try {
                    console.log('Starting background removal...');
                    console.log('Image data length:', base64Image.length);
                    
                    const blob = await fetch(base64Image).then(r => r.blob());
                    console.log('Blob created, size:', blob.size);
                    
                    const result = await removeBackground(blob, {
                      progress: (phase, progress) => {
                        console.log('Progress:', phase, progress);
                        if (callbackId !== null && callbackId !== -1) {
                          window.webkit.messageHandlers.FlutterBridge.postMessage({
                            type: 'progress',
                            callbackId: callbackId,
                            phase: phase,
                            progress: progress
                          });
                        }
                      }
                    });
                    
                    console.log('Background removed, result size:', result.size);
                    
                    const reader = new FileReader();
                    reader.readAsDataURL(result);
                    return new Promise((resolve, reject) => {
                      reader.onloadend = () => {
                        console.log('Data URL created, length:', reader.result.length);
                        resolve(reader.result);
                      };
                      reader.onerror = (error) => {
                        console.error('FileReader error:', error);
                        reject(error);
                      };
                    });
                  } catch (error) {
                    console.error('Error in removeBackground:', error);
                    throw new Error(error.message || String(error));
                  }
                }
              };
              
              console.log('Notifying Flutter bridge that we are ready...');
              window.webkit.messageHandlers.FlutterBridge.postMessage({type: 'ready'});
            } catch (error) {
              console.error('Error loading rembg-webgpu:', error);
              window.webkit.messageHandlers.FlutterBridge.postMessage({
                type: 'error',
                message: 'Failed to load rembg-webgpu: ' + error.message
              });
            }
          </script>
        </head>
        <body>
          <div id="status">Loading...</div>
        </body>
        </html>
      """
      
      self.webView?.loadHTMLString(htmlContent, baseURL: URL(string: "https://localhost"))
      self.isInitialized = true
      
      // Wait for WebView to be ready
      DispatchQueue.main.asyncAfter(deadline: .now() + 5.0) {
        if self.isWebViewReady {
          print("BgremoveFlutter: WebView is ready")
          result(nil)
        } else {
          print("BgremoveFlutter: WebView initialization timeout - proceeding anyway")
          result(nil)
        }
      }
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
      print("BgremoveFlutter: WebView ready callback received")
      isWebViewReady = true
    case "error":
      if let errorMessage = dict["message"] as? String {
        print("BgremoveFlutter: WebView error: \(errorMessage)")
      }
    default:
      break
    }
  }
  
  private func getCapabilities(result: @escaping FlutterResult) {
    guard isWebViewReady else {
      result(FlutterError(code: "NOT_READY", message: "WebView not ready yet, please wait", details: nil))
      return
    }
    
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
    guard isWebViewReady else {
      result(FlutterError(code: "NOT_READY", message: "WebView not ready yet, please wait", details: nil))
      return
    }
    
    print("BgremoveFlutter: Starting removeBackground, image size: \(imageData.count) bytes")
    
    let base64 = imageData.base64EncodedString()
    let dataUrl = "data:image/jpeg;base64,\(base64)"
    
    print("BgremoveFlutter: Data URL created, length: \(dataUrl.count)")
    
    let callbackIdValue = callbackId ?? -1
    
    executeJs(script: "await window.bgremove.removeBackground('\(dataUrl)', \(callbackIdValue))") { resultDataUrl in
      print("BgremoveFlutter: JS result received, length: \(resultDataUrl.count)")
      
      // Check if result is valid
      guard !resultDataUrl.isEmpty else {
        result(FlutterError(code: "ERROR", message: "Empty result from background removal", details: nil))
        return
      }
      
      // Check if it's a data URL
      guard resultDataUrl.starts(with: "data:") else {
        print("BgremoveFlutter: Invalid result format: \(resultDataUrl)")
        result(FlutterError(code: "ERROR", message: "Invalid result format: \(resultDataUrl)", details: nil))
        return
      }
      
      // Split and validate
      guard let commaIndex = resultDataUrl.firstIndex(of: ",") else {
        print("BgremoveFlutter: Result doesn't contain comma-separated data")
        result(FlutterError(code: "ERROR", message: "Invalid data URL format (no comma found)", details: nil))
        return
      }
      
      let base64Result = String(resultDataUrl[resultDataUrl.index(after: commaIndex)...])
      print("BgremoveFlutter: Extracting base64, length: \(base64Result.count)")
      
      guard let resultData = Data(base64Encoded: base64Result) else {
        result(FlutterError(code: "ERROR", message: "Failed to decode base64 result", details: nil))
        return
      }
      
      print("BgremoveFlutter: Decoded result, size: \(resultData.count) bytes")
      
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
      let fullScript = "(async () => { try { return \(script); } catch(e) { return 'ERROR: ' + e.message; } })()"
      
      self.webView?.evaluateJavaScript(fullScript) { (value, error) in
        if let error = error {
          print("BgremoveFlutter: JavaScript execution error: \(error.localizedDescription)")
          callback("")
          return
        }
        
        let result = (value as? String) ?? ""
        print("BgremoveFlutter: JS execution result: \(result.prefix(100))...")
        
        if result.starts(with: "ERROR: ") {
          print("BgremoveFlutter: JavaScript error: \(result)")
        }
        
        callback(result)
      }
    }
  }
}