#include "NovelSource.h"

#include <QRegularExpression>
#include <QSet>

#include <algorithm>

namespace sc::novels {

QVariantMap Book::toMap() const {
    return {{"source", source}, {"url", url},       {"sourceUrl", url},       {"title", title},
            {"author", author}, {"cover", cover},   {"description", description}, {"status", status},
            {"rating", rating}, {"genres", genres}, {"chapterCount", chapterCount}};
}

bool Source::owns(const QUrl &url) const {
    const auto host = url.host().toLower();
    return std::any_of(m_config.hosts.begin(), m_config.hosts.end(),
                       [&](const QString &allowed) { return hostMatches(host, allowed); });
}

Response Source::page(const QString &url) {
    return Http::getOk(QUrl(url),
                       {{"Accept", "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8"},
                        {"Accept-Language", "en-US,en;q=0.9"},
                        {"Referer", origin().toUtf8()}},
                       20000);
}

QString imgSrc(const HtmlNode &img, const QString &base) {
    for (const char *attr : {"data-src", "data-lazy-src", "data-original", "src"}) {
        const auto value = img.attr(attr).trimmed();
        if (!value.isEmpty() && !value.startsWith(QLatin1String("data:")))
            return resolveUrl(base, value);
    }
    return {};
}

namespace {

struct Marks {
    bool italic = false;
    bool bold = false;
    bool underline = false;
    bool strike = false;
    QString note;
    bool operator==(const Marks &) const = default;
};

struct Run {
    QString text;
    Marks marks;
};

const QSet<QString> kBoundaries{QStringLiteral("p"),          QStringLiteral("div"),     QStringLiteral("li"),
                                QStringLiteral("blockquote"), QStringLiteral("h1"),      QStringLiteral("h2"),
                                QStringLiteral("h3"),         QStringLiteral("h4"),      QStringLiteral("h5"),
                                QStringLiteral("h6"),         QStringLiteral("section"), QStringLiteral("article"),
                                QStringLiteral("table"),      QStringLiteral("tr")};
const QSet<QString> kOmitted{QStringLiteral("script"), QStringLiteral("style"),  QStringLiteral("noscript"),
                             QStringLiteral("iframe"), QStringLiteral("form"),   QStringLiteral("object"),
                             QStringLiteral("embed"),  QStringLiteral("svg"),    QStringLiteral("math"),
                             QStringLiteral("button"), QStringLiteral("ins")};

class Builder {
public:
    const QHash<QString, QString> *notes = nullptr;
    QString imageBase;
    PictureAt picture;
    lxb_dom_node *heading = nullptr;
    int headingAt = -1;
    int images = 0;
    int noteBudget = 65536;
    QList<Block> blocks;

    void walk(const HtmlNode &node, Marks marks, bool insideElement) {
        if (node.isText()) {
            const auto data = node.text();
            if (insideElement) {
                append(data, marks);
                return;
            }
            const auto lines = data.split(QRegularExpression(QStringLiteral("\\n+")));
            for (int i = 0; i < lines.size(); ++i) {
                if (i)
                    finish();
                append(lines[i], marks);
            }
            return;
        }
        if (!node.isElement())
            return;
        const auto tag = node.tag();
        if (heading && node.raw() == heading) {
            finish();
            if (picture)
                for (const auto &inside : node.select(QStringLiteral("img, image")))
                    place(inside);
            headingAt = int(blocks.size());
            return;
        }
        // Books wrap their full-page pictures in one.
        if (picture && tag == QLatin1String("svg")) {
            for (const auto &inside : node.select(QStringLiteral("image")))
                place(inside);
            return;
        }
        const auto style = node.attr("style");
        static const QRegularExpression hiddenStyle(QStringLiteral(R"((display\s*:\s*none|visibility\s*:\s*hidden))"),
                                                    QRegularExpression::CaseInsensitiveOption);
        if (kOmitted.contains(tag) || node.hasAttr("hidden") || node.attr("aria-hidden") == QLatin1String("true") ||
            hiddenStyle.match(style).hasMatch())
            return;
        if (tag == QLatin1String("img") && picture) {
            place(node);
            return;
        }
        if (tag == QLatin1String("img")) {
            if (imageBase.isEmpty() || images >= 80) return;
            const QUrl image(imgSrc(node, imageBase));
            if (!image.isValid() || image.host().isEmpty() || !image.userInfo().isEmpty() ||
                (image.scheme() != QLatin1String("https") && image.scheme() != QLatin1String("http"))) return;
            if (node.attr("width") == "1" || node.attr("height") == "1") return;
            finish();
            blocks.append({QStringLiteral("image"), node.attr("alt").trimmed(), {}, image.toString(QUrl::FullyEncoded)});
            ++images;
            return;
        }
        if (tag == QLatin1String("br")) {
            finish();
            return;
        }
        if (tag == QLatin1String("hr")) {
            finish();
            blocks.append({QStringLiteral("break"), QString(), QString()});
            return;
        }
        const bool boundary = kBoundaries.contains(tag);
        const auto previousKind = m_kind;
        if (boundary) {
            finish();
            if (tag.size() == 2 && tag[0] == QLatin1Char('h') && tag[1].isDigit())
                m_kind = QStringLiteral("heading");
            else if (tag == QLatin1String("blockquote"))
                m_kind = QStringLiteral("quote");
        }
        Marks next = marks;
        if (notes && !notes->isEmpty() && tag == "a") {
            const auto href = node.attr("href");
            if (href.startsWith('#')) next.note = notes->value(href.mid(1)).trimmed();
        }
        static const QRegularExpression italic(QStringLiteral(R"(font-style\s*:\s*(italic|oblique))"),
                                               QRegularExpression::CaseInsensitiveOption);
        static const QRegularExpression bold(QStringLiteral(R"(font-weight\s*:\s*(bold|[7-9]00))"),
                                             QRegularExpression::CaseInsensitiveOption);
        static const QRegularExpression underline(QStringLiteral(R"(text-decoration(-line)?\s*:[^;]*underline)"),
                                                  QRegularExpression::CaseInsensitiveOption);
        static const QRegularExpression strike(QStringLiteral(R"(text-decoration(-line)?\s*:[^;]*line-through)"),
                                               QRegularExpression::CaseInsensitiveOption);
        if (tag == QLatin1String("i") || tag == QLatin1String("em") || tag == QLatin1String("cite") ||
            italic.match(style).hasMatch())
            next.italic = true;
        if (tag == QLatin1String("b") || tag == QLatin1String("strong") || bold.match(style).hasMatch())
            next.bold = true;
        if (tag == QLatin1String("u") || underline.match(style).hasMatch())
            next.underline = true;
        if (tag == QLatin1String("s") || tag == QLatin1String("del") || tag == QLatin1String("strike") ||
            strike.match(style).hasMatch())
            next.strike = true;
        for (const auto &child : node.childNodes())
            walk(child, next, tag != QLatin1String("pre"));
        if (boundary) {
            finish();
            m_kind = previousKind;
        }
    }

    void place(const HtmlNode &node) {
        if (images >= 400 || node.attr("width") == QLatin1String("1") || node.attr("height") == QLatin1String("1"))
            return;
        const auto at = picture(node);
        if (at.isEmpty())
            return;
        finish();
        blocks.append({QStringLiteral("image"), node.attr("alt").trimmed(), {}, at});
        ++images;
    }

    void finish() {
        while (!m_runs.isEmpty()) {
            auto &first = m_runs.first().text;
            while (!first.isEmpty() && first.front().isSpace())
                first.remove(0, 1);
            if (!first.isEmpty())
                break;
            m_runs.removeFirst();
        }
        while (!m_runs.isEmpty()) {
            auto &last = m_runs.last().text;
            while (!last.isEmpty() && last.back().isSpace())
                last.chop(1);
            if (!last.isEmpty())
                break;
            m_runs.removeLast();
        }
        if (m_runs.isEmpty())
            return;
        QString text;
        QString html;
        for (const auto &run : std::as_const(m_runs)) {
            text += run.text;
            QString piece = run.text.toHtmlEscaped();
            if (run.marks.strike)
                piece = QStringLiteral("<s>%1</s>").arg(piece);
            if (run.marks.underline)
                piece = QStringLiteral("<u>%1</u>").arg(piece);
            if (run.marks.italic)
                piece = QStringLiteral("<i>%1</i>").arg(piece);
            if (run.marks.bold)
                piece = QStringLiteral("<b>%1</b>").arg(piece);
            if (!run.marks.note.isEmpty() && run.marks.note.size() <= noteBudget) {
                noteBudget -= run.marks.note.size();
                const auto encoded = QString::fromLatin1(QUrl::toPercentEncoding(run.marks.note));
                piece = QStringLiteral("<a href=\"note:%1\">%2</a>").arg(encoded, piece);
            }
            html += piece;
        }
        if (!text.isEmpty())
            blocks.append({m_kind, text, html});
        m_runs.clear();
    }

private:
    void append(QString text, const Marks &marks) {
        static const QRegularExpression ws(QStringLiteral("\\s+"));
        text.replace(ws, QStringLiteral(" "));
        text.replace(QChar(0xA0), QLatin1Char(' '));
        if (text.isEmpty())
            return;
        if (!m_runs.isEmpty() && m_runs.last().text.endsWith(QLatin1Char(' ')) && text.startsWith(QLatin1Char(' ')))
            text.remove(0, 1);
        if (text.isEmpty())
            return;
        if (!m_runs.isEmpty() && m_runs.last().marks == marks)
            m_runs.last().text += text;
        else
            m_runs.append({text, marks});
    }

    QList<Run> m_runs;
    QString m_kind = QStringLiteral("paragraph");
};

} // namespace

QList<Block> textBlocks(const HtmlNode &container, const QHash<QString, QString> &notes, const QString &imageBase,
                        const PictureAt &picture, const HtmlNode &heading) {
    Builder builder;
    builder.imageBase = imageBase;
    builder.notes = &notes;
    builder.picture = picture;
    builder.heading = heading.raw();
    for (const auto &child : container.childNodes())
        builder.walk(child, {}, false);
    builder.finish();
    const auto before = builder.blocks.begin(), title = before + std::max(0, builder.headingAt);
    if (std::all_of(before, title, [](const Block &b) { return b.kind == QLatin1String("image"); }))
        std::for_each(before, title, [](Block &b) { b.above = true; });
    // Collapse runs of breaks and drop leading/trailing ones.
    QList<Block> out;
    for (const auto &block : std::as_const(builder.blocks)) {
        if (block.kind == QLatin1String("break") && (out.isEmpty() || out.last().kind == QLatin1String("break")))
            continue;
        out.append(block);
    }
    while (!out.isEmpty() && out.last().kind == QLatin1String("break"))
        out.removeLast();
    return out;
}

} // namespace sc::novels
