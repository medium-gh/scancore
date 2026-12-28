package android.webkit;

/**
 * What went wrong while a page or a part of it loaded, for
 * {@link WebViewClient#onReceivedError(WebView, WebResourceRequest, WebResourceError)}.
 */
public abstract class WebResourceError {
    /** One of WebViewClient's ERROR_* codes. */
    public abstract int getErrorCode();

    /** The browser's own words for it. */
    public abstract CharSequence getDescription();
}
