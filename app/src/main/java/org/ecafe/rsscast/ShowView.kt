package org.ecafe.rsscast

import android.content.Context
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebView
import android.webkit.WebViewClient

/** A table or some code from an article. It's someone else's HTML, so it gets no scripts, no network and no files, and its links go nowhere. */
class ShowView(c: Context) : WebView(c) {
    init {
        settings.apply {
            javaScriptEnabled = false; blockNetworkLoads = true; allowFileAccess = false; allowContentAccess = false
            domStorageEnabled = false; builtInZoomControls = true; displayZoomControls = false; setGeolocationEnabled(false)
        }
        webViewClient = object : WebViewClient() {
            override fun shouldOverrideUrlLoading(v: WebView, r: WebResourceRequest?) = true
            override fun shouldInterceptRequest(v: WebView, r: WebResourceRequest) = WebResourceResponse("text/plain", "utf-8", null)
        }
        setBackgroundColor(c.getColor(R.color.card))
    }

    fun show(html: String) = loadDataWithBaseURL(null, page(html), "text/html", "utf-8", null)

    private fun page(html: String): String {
        fun css(colour: Int) = "#%06X".format(context.getColor(colour) and 0xFFFFFF)
        return """<!doctype html><meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'">
            <meta name="viewport" content="width=device-width"><style>body{color:${css(R.color.text)};background:${css(R.color.card)};font:15px sans-serif;margin:12px}
            table{border-collapse:collapse}td,th{border:1px solid ${css(R.color.dim)};padding:6px;text-align:left;vertical-align:top}pre{font:13px monospace}</style>$html"""
    }
}
