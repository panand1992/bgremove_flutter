package ai.schnitt.bgremove_flutter

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.util.Base64
import android.util.Log
import android.webkit.JavascriptInterface
import android.webkit.WebView
import android.webkit.WebSettings
import android.webkit.ConsoleMessage
import android.webkit.WebChromeClient
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.MethodChannel.MethodCallHandler
import io.flutter.plugin.common.MethodChannel.Result
import java.io.File
import org.json.JSONObject

class BgremoveFlutterPlugin: FlutterPlugin, MethodCallHandler {
  private lateinit var channel: MethodChannel
  private lateinit var context: Context
  private lateinit var webView: WebView
  private var isInitialized = false
  private var isWebViewReady = false
  private val mainHandler = Handler(Looper.getMainLooper())
  private val TAG = "BgremoveFlutter"
  
  override fun onAttachedToEngine(flutterPluginBinding: FlutterPlugin.FlutterPluginBinding) {
    channel = MethodChannel(flutterPluginBinding.binaryMessenger, "bgremove_flutter")
    channel.setMethodCallHandler(this)
    context = flutterPluginBinding.applicationContext
  }

  override fun onMethodCall(call: MethodCall, result: Result) {
    when (call.method) {
      "initialize" -> {
        initializeWebView(result)
      }
      "getCapabilities" -> {
        getCapabilities(result)
      }
      "removeBackground" -> {
        val imageData = call.argument<ByteArray>("imageData")!!
        val outputFormat = call.argument<String>("outputFormat") ?: "png"
        val callbackId = call.argument<Int>("callbackId")
        removeBackground(imageData, outputFormat, callbackId, result)
      }
      "removeBackgroundFromFile" -> {
        val filePath = call.argument<String>("filePath")!!
        val outputFormat = call.argument<String>("outputFormat") ?: "png"
        val callbackId = call.argument<Int>("callbackId")
        removeBackgroundFromFile(filePath, outputFormat, callbackId, result)
      }
      "isWebGpuSupported" -> {
        isWebGpuSupported(result)
      }
      else -> {
        result.notImplemented()
      }
    }
  }

  private fun initializeWebView(result: Result) {
    if (isInitialized) {
      result.success(null)
      return
    }
    
    mainHandler.post {
      webView = WebView(context)
      val settings: WebSettings = webView.settings
      settings.javaScriptEnabled = true
      settings.domStorageEnabled = true
      settings.allowFileAccess = true
      settings.allowContentAccess = true
      
      // Enable debugging
      WebView.setWebContentsDebuggingEnabled(true)
      
      // Add console logging
      webView.webChromeClient = object : WebChromeClient() {
        override fun onConsoleMessage(consoleMessage: ConsoleMessage): Boolean {
          Log.d(TAG, "WebView Console: ${consoleMessage.message()} -- From line ${consoleMessage.lineNumber()} of ${consoleMessage.sourceId()}")
          return true
        }
      }
      
      webView.addJavascriptInterface(WebAppInterface(), "FlutterBridge")
      
      // Load HTML with rembg-webgpu
      val htmlContent = """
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
                          FlutterBridge.onProgress(callbackId, phase, progress);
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
              FlutterBridge.onReady();
            } catch (error) {
              console.error('Error loading rembg-webgpu:', error);
              FlutterBridge.onError('Failed to load rembg-webgpu: ' + error.message);
            }
          </script>
        </head>
        <body>
          <div id="status">Loading...</div>
        </body>
        </html>
      """.trimIndent()
      
      webView.loadDataWithBaseURL("https://localhost", htmlContent, "text/html", "UTF-8", null)
      
      isInitialized = true
      
      // Wait a bit for the WebView to fully initialize
      mainHandler.postDelayed({
        if (isWebViewReady) {
          Log.d(TAG, "WebView is ready")
          result.success(null)
        } else {
          Log.w(TAG, "WebView initialization timeout - proceeding anyway")
          result.success(null)
        }
      }, 5000)
    }
  }

  private fun getCapabilities(result: Result) {
    if (!isWebViewReady) {
      result.error("NOT_READY", "WebView not ready yet, please wait", null)
      return
    }
    
    executeJs("JSON.stringify(await window.bgremove.getCapabilities())") { jsonStr ->
      try {
        Log.d(TAG, "Capabilities result: $jsonStr")
        val json = JSONObject(jsonStr)
        val map = mapOf(
          "device" to json.getString("device"),
          "dtype" to json.getString("dtype")
        )
        result.success(map)
      } catch (e: Exception) {
        Log.e(TAG, "Error getting capabilities", e)
        result.error("ERROR", "Failed to get capabilities: ${e.message}", null)
      }
    }
  }

  private fun removeBackground(imageData: ByteArray, outputFormat: String, callbackId: Int?, result: Result) {
    if (!isWebViewReady) {
      result.error("NOT_READY", "WebView not ready yet, please wait", null)
      return
    }
    
    Log.d(TAG, "Starting removeBackground, image size: ${imageData.size} bytes")
    
    val base64 = Base64.encodeToString(imageData, Base64.NO_WRAP)
    val dataUrl = "data:image/jpeg;base64,$base64"
    
    Log.d(TAG, "Data URL created, length: ${dataUrl.length}")
    
    val callbackIdValue = callbackId ?: -1
    
    executeJs("await window.bgremove.removeBackground('$dataUrl', $callbackIdValue)") { resultDataUrl ->
      try {
        Log.d(TAG, "JS result received, length: ${resultDataUrl.length}")
        
        // Check if result is valid
        if (resultDataUrl.isEmpty()) {
          result.error("ERROR", "Empty result from background removal", null)
          return@executeJs
        }
        
        // Check if it's a data URL
        if (!resultDataUrl.startsWith("data:")) {
          Log.e(TAG, "Invalid result format: $resultDataUrl")
          result.error("ERROR", "Invalid result format: $resultDataUrl", null)
          return@executeJs
        }
        
        // Split and validate
        val parts = resultDataUrl.split(",")
        if (parts.size < 2) {
          Log.e(TAG, "Result doesn't contain comma-separated data: $resultDataUrl")
          result.error("ERROR", "Invalid data URL format (no comma found)", null)
          return@executeJs
        }
        
        val base64Result = parts[1]
        Log.d(TAG, "Extracting base64, length: ${base64Result.length}")
        
        val resultBytes = Base64.decode(base64Result, Base64.DEFAULT)
        Log.d(TAG, "Decoded result, size: ${resultBytes.size} bytes")
        
        val resultMap = mapOf(
          "imageData" to resultBytes,
          "format" to outputFormat
        )
        result.success(resultMap)
      } catch (e: Exception) {
        Log.e(TAG, "Error processing result", e)
        result.error("ERROR", "Failed to remove background: ${e.message}", null)
      }
    }
  }

  private fun removeBackgroundFromFile(filePath: String, outputFormat: String, callbackId: Int?, result: Result) {
    try {
      val file = File(filePath)
      if (!file.exists()) {
        result.error("ERROR", "File not found: $filePath", null)
        return
      }
      val imageData = file.readBytes()
      removeBackground(imageData, outputFormat, callbackId, result)
    } catch (e: Exception) {
      Log.e(TAG, "Error reading file", e)
      result.error("ERROR", "Failed to read file: ${e.message}", null)
    }
  }

  private fun isWebGpuSupported(result: Result) {
    executeJs("'gpu' in navigator") { supported ->
      result.success(supported == "true")
    }
  }

  private fun executeJs(script: String, callback: (String) -> Unit) {
    mainHandler.post {
      val fullScript = "(async () => { try { return $script; } catch(e) { return 'ERROR: ' + e.message; } })()"
      
      webView.evaluateJavascript(fullScript) { value ->
        val cleanValue = value?.trim('"')?.replace("\\\"", "\"") ?: ""
        Log.d(TAG, "JS execution result: ${cleanValue.take(100)}...")
        
        if (cleanValue.startsWith("ERROR: ")) {
          Log.e(TAG, "JavaScript error: $cleanValue")
        }
        
        callback(cleanValue)
      }
    }
  }

  inner class WebAppInterface {
    @JavascriptInterface
    fun onReady() {
      Log.d(TAG, "WebView ready callback received")
      isWebViewReady = true
    }
    
    @JavascriptInterface
    fun onError(error: String) {
      Log.e(TAG, "WebView error: $error")
    }
    
    @JavascriptInterface
    fun onProgress(callbackId: Int, phase: String, progress: Double) {
      mainHandler.post {
        channel.invokeMethod("onProgress", mapOf(
          "callbackId" to callbackId,
          "phase" to phase,
          "progress" to progress
        ))
      }
    }
  }

  override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
    channel.setMethodCallHandler(null)
  }
}