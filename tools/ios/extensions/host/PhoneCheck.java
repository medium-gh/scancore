import java.net.HttpURLConnection;
import java.net.URI;
import java.nio.charset.Charset;
import java.nio.file.Files;
import java.nio.file.Path;
import java.sql.Connection;
import java.sql.DriverManager;
import java.sql.ResultSet;
import java.sql.Statement;
import java.text.SimpleDateFormat;
import java.util.Calendar;
import java.util.Locale;
import java.util.TimeZone;

// What extensions expect of Java beside the host itself, in the Java that the
// iPhone gets (check/app, "--phone"): secure connections, letters and dates
// of other languages, the database, and pictures (PicturesCheck).
public class PhoneCheck {
    private static int failed;

    private interface Step { Object run() throws Throwable; }

    // `expected`: what the step has to answer; null when anything but an error will do.
    private static void check(String what, Object expected, Step step) {
        final long begun = System.nanoTime();
        Object seen;
        boolean good;
        try {
            seen = step.run();
            good = expected == null || expected.equals(seen);
        } catch (Throwable e) {
            seen = e;
            good = false;
        }
        if (!good) failed++;
        System.err.println((good ? "ok   " : "WRONG ") + what + ": " + seen + " (" + (System.nanoTime() - begun) / 1_000_000 + " ms)");
    }

    private static Object status(String address) throws Exception {
        final HttpURLConnection connection = (HttpURLConnection) URI.create(address).toURL().openConnection();
        connection.setConnectTimeout(20000);
        connection.setReadTimeout(20000);
        connection.setRequestProperty("User-Agent", "check");
        return connection.getResponseCode() > 0;
    }

    private static Object day(String text, String pattern, Locale language) throws Exception {
        final SimpleDateFormat format = new SimpleDateFormat(pattern, language);
        format.setTimeZone(TimeZone.getTimeZone("UTC"));
        final Calendar calendar = Calendar.getInstance(TimeZone.getTimeZone("UTC"));
        calendar.setTime(format.parse(text));
        return calendar.get(Calendar.YEAR) * 10000 + calendar.get(Calendar.MONTH) * 100 + 100 + calendar.get(Calendar.DAY_OF_MONTH);
    }

    public static void main(String[] args) throws Exception {
        final Path root = Path.of(args[1]);
        System.err.println(System.getProperty("java.vm.name") + ", " + System.getProperty("java.version") + ", " + System.getProperty("os.name") + " " + System.getProperty("os.arch"));
        check("a secure connection (EC)", true, () -> status("https://api.github.com/"));
        check("a secure connection (RSA)", true, () -> status("https://www.google.com/generate_204"));
        check("letters of other countries", "漫画 만화 漫畫", () -> {
            final StringBuilder all = new StringBuilder();
            for (String[] one : new String[][] {{"GBK", "漫画"}, {"EUC-KR", "만화"}, {"Big5", "漫畫"}, {"Shift_JIS", "漫画"}, {"windows-1251", "манга"}}) {
                final String back = new String(one[1].getBytes(Charset.forName(one[0])), Charset.forName(one[0]));
                if (!back.equals(one[1])) return one[0] + ": " + back;
                if (all.length() < 7) all.append(all.length() == 0 ? "" : " ").append(back);
            }
            return all.toString();
        });
        check("a French date", 20240812, () -> day("12 août 2024", "d MMMM yyyy", Locale.FRENCH));
        check("a Russian date", 20240301, () -> day("1 марта 2024", "d MMMM yyyy", Locale.forLanguageTag("ru")));
        check("an Indonesian date", 20241005, () -> day("5 Oktober 2024", "d MMMM yyyy", Locale.forLanguageTag("id")));
        check("the database", "One 2", () -> {
            final Path file = root.resolve("check.db");
            Files.deleteIfExists(file);
            try (Connection connection = DriverManager.getConnection("jdbc:sqlite:" + file); Statement statement = connection.createStatement()) {
                statement.execute("CREATE TABLE things (name TEXT, count INTEGER)");
                statement.execute("INSERT INTO things VALUES ('One', 2)");
                try (ResultSet rows = statement.executeQuery("SELECT name, count FROM things")) {
                    return rows.next() ? rows.getString(1) + " " + rows.getInt(2) : "no row";
                }
            }
        });
        check("many threads at once", 64, () -> {
            final Thread[] threads = new Thread[64];
            final java.util.concurrent.atomic.AtomicInteger done = new java.util.concurrent.atomic.AtomicInteger();
            final java.util.concurrent.CountDownLatch all = new java.util.concurrent.CountDownLatch(64);
            for (int i = 0; i < 64; i++) {
                threads[i] = new Thread(() -> {
                    all.countDown();
                    try { all.await(); done.incrementAndGet(); } catch (InterruptedException ignored) {}
                });
                threads[i].start();
            }
            for (Thread thread : threads) thread.join();
            return done.get();
        });
        check("a deep recursion ends in an error, not a crash", "StackOverflowError", () -> {
            try { return deeper(0); } catch (StackOverflowError e) { return "StackOverflowError"; }
        });
        check("pictures", 0, () -> PicturesCheck.run(root.resolve("page.png")));
        System.err.flush();
        System.out.println("RESULT {\"good\":" + (failed == 0) + ",\"step\":\"phone\"}");
        System.out.flush();
        System.exit(failed == 0 ? 0 : 1);
    }

    private static int deeper(int depth) { return deeper(depth + 1) + 1; }
}
