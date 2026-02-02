package ai.schnitt.bgremove_flutter

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.util.Base64
import android.webkit.JavascriptInterface
import android.webkit.WebView
import android.webkit.WebSettings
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
  private val mainHandler = Handler(Looper.getMainLooper())
  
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
      
      webView.addJavascriptInterface(WebAppInterface(), "FlutterBridge")
      
      // Load HTML with rembg-webgpu
      val htmlContent = """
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
                        FlutterBridge.onProgress(callbackId, phase, progress);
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
            
            FlutterBridge.onReady();
          </script>
        </head>
        <body></body>
        </html>
      """.trimIndent()
      
      webView.loadDataWithBaseURL("https://localhost", htmlContent, "text/html", "UTF-8", null)
      
      isInitialized = true
      result.success(null)
    }
  }

  private fun getCapabilities(result: Result) {
    executeJs("JSON.stringify(await window.bgremove.getCapabilities())") { jsonStr ->
      try {
        val json = JSONObject(jsonStr)
        val map = mapOf(
          "device" to json.getString("device"),
          "dtype" to json.getString("dtype")
        )
        result.success(map)
      } catch (e: Exception) {
        result.error("ERROR", "Failed to get capabilities: ${e.message}", null)
      }
    }
  }

  private fun removeBackground(imageData: ByteArray, outputFormat: String, callbackId: Int?, result: Result) {
    val base64 = Base64.encodeToString(imageData, Base64.NO_WRAP)
    val dataUrl = "data:image/jpeg;base64,$base64"
    
    executeJs("await window.bgremove.removeBackground('$dataUrl', $callbackId)") { resultDataUrl ->
      try {
        val base64Result = resultDataUrl.split(",")[1]
        val resultBytes = Base64.decode(base64Result, Base64.DEFAULT)
        
        val resultMap = mapOf(
          "imageData" to resultBytes,
          "format" to outputFormat
        )
        result.success(resultMap)
      } catch (e: Exception) {
        result.error("ERROR", "Failed to remove background: ${e.message}", null)
      }
    }
  }

  private fun removeBackgroundFromFile(filePath: String, outputFormat: String, callbackId: Int?, result: Result) {
    try {
      val file = File(filePath)
      val imageData = file.readBytes()
      removeBackground(imageData, outputFormat, callbackId, result)
    } catch (e: Exception) {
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
      webView.evaluateJavascript("(async () => { return $script })()") { value ->
        callback(value?.trim('"') ?: "")
      }
    }
  }

  inner class WebAppInterface {
    @JavascriptInterface
    fun onReady() {
      // WebView is ready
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