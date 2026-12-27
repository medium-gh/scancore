package okhttp3.zstd;

import io.airlift.compress.zstd.ZstdInputStream;
import okhttp3.CompressionInterceptor;
import okio.BufferedSource;
import okio.Okio;
import okio.Source;

// iPhone and iPad: OkHttp's Zstd for the extensions that ask sites for it,
// read by a library in plain Java. OkHttp's own is compiled for each system,
// and there is none for these two.
public final class Zstd implements CompressionInterceptor.DecompressionAlgorithm {
    public static final Zstd INSTANCE = new Zstd();

    private Zstd() {}

    @Override
    public String getEncoding() { return "zstd"; }

    @Override
    public Source decompress(BufferedSource compressed) { return Okio.source(new ZstdInputStream(compressed.inputStream())); }
}
