package android.text;


import android.graphics.drawable.Drawable;
import org.jetbrains.annotations.NotNull;
import org.jsoup.Jsoup;
import org.jsoup.nodes.Node;
import org.jsoup.nodes.TextNode;
import org.jsoup.select.NodeTraversor;
import org.jsoup.select.NodeVisitor;
import org.xml.sax.XMLReader;

import java.util.Set;

/**
 * Project: TachiServer
 * Author: nulldev
 * Creation Date: 16/08/16
 *
 * Android compat class for processing HTML
 */

public class Html {

    public static final int FROM_HTML_MODE_LEGACY = 0x00000000;

    public static Spanned fromHtml(String source) {
        return fromHtml(source, FROM_HTML_MODE_LEGACY);
    }

    public static Spanned fromHtml(String source, int flags) {
        // SCANCORE: the text as Android gives it: "&amp;" is "&", a line
        // break is one, and paragraphs stand apart. (clean() gives HTML.)
        final StringBuilder out = new StringBuilder();
        NodeTraversor.traverse(new NodeVisitor() {
            @Override public void head(Node node, int depth) {
                if (node instanceof TextNode) {
                    final String text = ((TextNode) node).getWholeText().replaceAll("[ \\t\\r\\n]+", " ");
                    final boolean starts = out.length() == 0 || out.charAt(out.length() - 1) == '\n' || out.charAt(out.length() - 1) == ' ';
                    out.append(starts && text.startsWith(" ") ? text.substring(1) : text);
                } else if (node.nameIs("br")) out.append('\n');
                else apart(node);
            }

            @Override public void tail(Node node, int depth) { apart(node); }

            private void apart(Node node) {
                final int breaks = PARAGRAPHS.contains(node.nodeName()) ? 2 : LINES.contains(node.nodeName()) ? 1 : 0;
                if (breaks == 0 || out.length() == 0) return;
                while (out.length() > 0 && out.charAt(out.length() - 1) == ' ') out.setLength(out.length() - 1);
                int had = 0;
                while (had < out.length() && out.charAt(out.length() - 1 - had) == '\n') had++;
                for (; had < breaks; had++) out.append('\n');
            }
        }, Jsoup.parse(source == null ? "" : source).body());
        return new FakeSpanned(out.toString());
    }

    private static final Set<String> PARAGRAPHS = Set.of("p", "blockquote", "h1", "h2", "h3", "h4", "h5", "h6", "ul");
    private static final Set<String> LINES = Set.of("div", "li");

    public static Spanned fromHtml(String source, Html.ImageGetter imageGetter, Html.TagHandler tagHandler) {
        return fromHtml(source, FROM_HTML_MODE_LEGACY);
    }

    public static Spanned fromHtml(String source, int flags, Html.ImageGetter imageGetter, Html.TagHandler tagHandler) {
        return fromHtml(source, flags);
    }

    public static String toHtml(Spanned text) {
        return text.toString();
    }

    /** From: http://stackoverflow.com/a/25228492/5054192 **/
    public static String escapeHtml(CharSequence s) {
        StringBuilder out = new StringBuilder(Math.max(16, s.length()));
        for (int i = 0; i < s.length(); i++) {
            char c = s.charAt(i);
            if (c > 127 || c == '"' || c == '<' || c == '>' || c == '&') {
                out.append("&#");
                out.append((int) c);
                out.append(';');
            } else {
                out.append(c);
            }
        }
        return out.toString();
    }

    public interface TagHandler {
        void handleTag(boolean var1, String var2, Editable var3, XMLReader var4);
    }

    public interface ImageGetter {
        Drawable getDrawable(String var1);
    }

    private static class FakeSpanned implements Spanned {

        String string;

        public FakeSpanned(String string) {
            this.string = string;
        }

        @Override
        @SuppressWarnings("unchecked")
        public <T> T[] getSpans(int i, int i1, Class<T> aClass) {
            return (T[]) java.lang.reflect.Array.newInstance(aClass == null ? Object.class : aClass, 0);
        }

        @Override
        public int getSpanStart(Object o) {
            return 0;
        }

        @Override
        public int getSpanEnd(Object o) {
            return 0;
        }

        @Override
        public int getSpanFlags(Object o) {
            return 0;
        }

        @Override
        public int nextSpanTransition(int i, int i1, Class aClass) {
            return i1;
        }

        @Override
        public int length() {
            return string.length();
        }

        @Override
        public char charAt(int index) {
            return string.charAt(index);
        }

        @Override
        public CharSequence subSequence(int start, int end) {
            return string.subSequence(start, end);
        }

        @NotNull
        @Override
        public String toString() {
            return string;
        }
    }
}
