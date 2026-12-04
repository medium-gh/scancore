#include "LocalMt.h"

#include "Onnx.h"
#include "core/Http.h"

#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLocale>
#include <QRegularExpression>
#include <QSet>

#include <algorithm>
#include <cmath>
#include <limits>
#include <map>

namespace sc::translation {

namespace {

// A model caught in a loop says the same few pieces again and again ("oh,
// oh, oh, ..."): once the last one to eight pieces have come three times
// running, the repeats are dropped and the answer ends there. `fixed` is
// how many pieces at the start are not the answer's own.
bool endLoop(std::vector<int64_t> &out, size_t fixed) {
    const auto size = out.size();
    for (size_t span = 1; span <= 8 && size >= fixed + 3 * span; ++span)
        if (std::equal(out.end() - span, out.end(), out.end() - 2 * span) && std::equal(out.end() - span, out.end(), out.end() - 3 * span)) {
            out.resize(size - 2 * span);
            return true;
        }
    return false;
}

} // namespace

namespace {

const QString kSpace = QStringLiteral("▁");

QJsonObject readJson(const QString &path) {
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly))
        throw Error(QStringLiteral("The translation model is missing a file (%1). Download it again.").arg(path.section(QLatin1Char('/'), -1)));
    return QJsonDocument::fromJson(file.readAll()).object();
}

} // namespace

Marian::Marian(const QString &dir) {
    // The vocabulary both sides share, with each piece's score: the source
    // side's pieces have theirs; the target's alone are at -100, so they are
    // never chosen for the source (tokenizer.json, as transformers.js reads it).
    const auto tokenizer = readJson(dir + QStringLiteral("/tokenizer.json"));
    const auto model = tokenizer.value(QStringLiteral("model")).toObject();
    if (model.value(QStringLiteral("type")).toString() != QLatin1String("Unigram"))
        throw Error(QStringLiteral("This translation model's tokenizer is not supported."));
    const auto vocab = model.value(QStringLiteral("vocab")).toArray();
    m_vocab = int(vocab.size());
    m_pieces.reserve(m_vocab);
    m_scores.reserve(m_vocab);
    float lowest = 0;
    for (int i = 0; i < vocab.size(); ++i) {
        const auto entry = vocab[i].toArray();
        const auto piece = entry[0].toString();
        const auto score = float(entry[1].toDouble());
        m_pieces.append(piece);
        m_scores.append(score);
        m_ids.insert(piece, i);
        m_longest = std::max(m_longest, int(piece.size()));
        if (score > -100)
            lowest = std::min(lowest, score);
        // A model that writes several languages is told which first.
        if (piece.startsWith(QLatin1String(">>")) && piece.endsWith(QLatin1String("<<")) && piece.size() > 4)
            m_targets.insert(piece.mid(2, piece.size() - 4), i);
    }
    // SentencePiece's own: an unknown character costs 10 below the worst piece.
    m_unkScore = lowest - 10;
    m_unk = m_ids.value(QStringLiteral("<unk>"), 1);
    const auto config = readJson(dir + QStringLiteral("/config.json"));
    m_eos = config.value(QStringLiteral("eos_token_id")).toInteger(0);
    m_pad = config.value(QStringLiteral("pad_token_id")).toInteger(m_vocab - 1);
    m_start = config.value(QStringLiteral("decoder_start_token_id")).toInteger(m_pad);

    m_encoder = std::make_unique<onnx::Session>(dir + QStringLiteral("/encoder.onnx"));
    m_decoder = std::make_unique<onnx::Session>(dir + QStringLiteral("/decoder.onnx"));
}

Marian::~Marian() = default;

// The best split of one word into pieces (Viterbi over their scores).
QVector<qint64> Marian::encodeWord(const QString &word) const {
    const int n = int(word.size());
    constexpr float none = -std::numeric_limits<float>::infinity();
    QVector<float> best(n + 1, none);
    QVector<int> from(n + 1, -1);
    QVector<qint64> via(n + 1, -1);
    best[0] = 0;
    for (int i = 0; i < n; ++i) {
        if (best[i] == none || word[i].isLowSurrogate())
            continue;
        bool covered = false;
        for (int len = 1; len <= std::min(m_longest, n - i); ++len) {
            if (i + len < n && word[i + len].isLowSurrogate())
                continue;
            const auto it = m_ids.constFind(word.mid(i, len));
            if (it == m_ids.cend())
                continue;
            covered = covered || len == 1 || (len == 2 && word[i].isHighSurrogate());
            const float score = best[i] + m_scores[*it];
            if (score > best[i + len]) {
                best[i + len] = score;
                from[i + len] = i;
                via[i + len] = *it;
            }
        }
        if (!covered) {
            // A character no piece starts with alone: <unk>.
            const int len = word[i].isHighSurrogate() && i + 1 < n ? 2 : 1;
            const float score = best[i] + m_unkScore;
            if (score > best[i + len]) {
                best[i + len] = score;
                from[i + len] = i;
                via[i + len] = m_unk;
            }
        }
    }
    QVector<qint64> out;
    for (int at = n; at > 0 && from[at] >= 0; at = from[at])
        out.prepend(via[at]);
    // Runs of unknown characters are one <unk>, as SentencePiece makes them.
    out.erase(std::unique(out.begin(), out.end(), [this](qint64 a, qint64 b) { return a == m_unk && b == m_unk; }), out.end());
    return out;
}

QVector<qint64> Marian::encode(const QString &text) const {
    QVector<qint64> ids;
    for (const auto &word : text.split(QRegularExpression(QStringLiteral("\\s+")), Qt::SkipEmptyParts))
        ids += encodeWord(kSpace + word);
    ids.append(m_eos);
    return ids;
}

QString Marian::decode(const QVector<qint64> &ids) const {
    QString out;
    for (const auto id : ids) {
        if (id == m_eos || id == m_pad || id == m_unk || id < 0 || id >= m_vocab)
            continue;
        out += m_pieces[id];
    }
    return out.replace(kSpace, QStringLiteral(" ")).trimmed();
}

qint64 Marian::targetToken(const QString &target) const {
    if (m_targets.isEmpty())
        return -1;
    const auto base = target.section(QLatin1Char('-'), 0, 0);
    // The model's names: ISO 639-3, Chinese by its script.
    QStringList names;
    if (base == QLatin1String("zh"))
        names = target == QLatin1String("zh-Hant") ? QStringList{"cmn_Hant", "zho_Hant", "yue_Hant"} : QStringList{"cmn_Hans", "zho_Hans", "cmn"};
    const QLocale locale(base);
    if (locale.language() != QLocale::C) {
        const auto three = QLocale::languageToCode(locale.language(), QLocale::ISO639Part3);
        names << three << three + QStringLiteral("_Latn");
    }
    names << base;
    for (const auto &n : std::as_const(names))
        if (const auto it = m_targets.constFind(n); it != m_targets.cend())
            return *it;
    throw Error(QStringLiteral("This translation model does not write %1.").arg(target));
}

QString Marian::translate(const QString &text, const QString &target) const {
    const auto source = text.simplified();
    if (source.isEmpty())
        return {};
    // Long texts in sentences' worth: the models were trained on those.
    auto ids = encode(source);
    if (ids.size() > 400) {
        ids.resize(399);
        ids.append(m_eos);
    }
    if (const auto token = targetToken(target); token >= 0)
        ids.prepend(token);
    const auto n = int64_t(ids.size());
    std::vector<int64_t> input(ids.begin(), ids.end());
    std::vector<int64_t> mask(size_t(n), 1);
    const auto hidden = m_encoder->run({{"input_ids", onnx::Tensor::ofInts({1, n}, input)}, {"attention_mask", onnx::Tensor::ofInts({1, n}, mask)}})
                            .at(0);

    // Greedy, one piece at a time (no beam): fast, and good enough for a
    // bubble's worth of text.
    std::vector<int64_t> out{m_start};
    const auto limit = std::min<int64_t>(512, 3 * n + 16);
    while (int64_t(out.size()) < limit) {
        const auto t = int64_t(out.size());
        const auto logits = m_decoder->run({{"encoder_attention_mask", onnx::Tensor::ofInts({1, n}, mask)},
                                            {"input_ids", onnx::Tensor::ofInts({1, t}, out)},
                                            {"encoder_hidden_states", hidden}},
                                           {"logits"})
                                .at(0);
        const auto vocab = logits.shape.back();
        const float *last = logits.floats.data() + (t - 1) * vocab;
        int64_t next = 0;
        float top = -std::numeric_limits<float>::infinity();
        for (int64_t v = 0; v < vocab; ++v)
            if (v != m_pad && last[v] > top) {
                top = last[v];
                next = v;
            }
        if (next == m_eos)
            break;
        out.push_back(next);
        if (endLoop(out, 1))
            break;
    }
    return decode(QVector<qint64>(out.begin() + 1, out.end()));
}

// M2M-100 ---------------------------------------------------------------

namespace {

// The languages M2M-100 has (its own codes).
const QStringList &m2mCodes() {
    static const QStringList codes{"af", "am", "ar", "ast", "az", "ba", "be", "bg", "bn", "br", "bs", "ca", "ceb", "cs", "cy", "da", "de",
                                   "el", "en", "es", "et", "fa", "ff", "fi", "fr", "fy", "ga", "gd", "gl", "gu", "ha", "he", "hi", "hr",
                                   "ht", "hu", "hy", "id", "ig", "ilo", "is", "it", "ja", "jv", "ka", "kk", "km", "kn", "ko", "lb", "lg",
                                   "ln", "lo", "lt", "lv", "mg", "mk", "ml", "mn", "mr", "ms", "my", "ne", "nl", "no", "ns", "oc", "or",
                                   "pa", "pl", "ps", "pt", "ro", "ru", "sd", "si", "sk", "sl", "so", "sq", "sr", "ss", "su", "sv", "sw",
                                   "ta", "th", "tl", "tn", "tr", "uk", "ur", "uz", "vi", "wo", "xh", "yi", "yo", "zh", "zu"};
    return codes;
}

} // namespace

QString M2m100::codeFor(const QString &language) {
    auto base = language.section(QLatin1Char('-'), 0, 0).toLower();
    if (base == QLatin1String("fil"))
        base = QStringLiteral("tl");
    return m2mCodes().contains(base) ? base : QString();
}

QStringList M2m100::languages() {
    QStringList out;
    for (const auto &c : m2mCodes())
        out.append(c == QLatin1String("tl") ? QStringLiteral("fil") : c);
    return out;
}

M2m100::M2m100(const QString &dir) {
    // A BPE vocabulary with its merges (tokenizer.json as transformers.js
    // reads it): the special tokens and __xx__ language tokens come after
    // the pieces.
    const auto tokenizer = readJson(dir + QStringLiteral("/tokenizer.json"));
    const auto model = tokenizer.value(QStringLiteral("model")).toObject();
    if (model.value(QStringLiteral("type")).toString() != QLatin1String("BPE"))
        throw Error(QStringLiteral("This translation model's tokenizer is not supported."));
    const auto vocab = model.value(QStringLiteral("vocab")).toObject();
    qint64 largest = 0;
    for (auto it = vocab.begin(); it != vocab.end(); ++it) {
        const auto id = it.value().toInteger();
        m_ids.insert(it.key(), id);
        largest = std::max(largest, id);
    }
    const auto added = tokenizer.value(QStringLiteral("added_tokens")).toArray();
    for (const auto &v : added)
        largest = std::max(largest, v.toObject().value(QStringLiteral("id")).toInteger());
    m_pieces.resize(largest + 1);
    m_special.fill(false, largest + 1);
    for (auto it = m_ids.cbegin(); it != m_ids.cend(); ++it)
        m_pieces[*it] = it.key();
    static const QRegularExpression language(QStringLiteral("^__([a-z]+)__$"));
    for (const auto &v : added) {
        const auto o = v.toObject();
        const auto content = o.value(QStringLiteral("content")).toString();
        const auto id = o.value(QStringLiteral("id")).toInteger();
        m_pieces[id] = content;
        m_special[id] = true;
        if (const auto m = language.match(content); m.hasMatch())
            m_languages.insert(m.captured(1), id);
    }
    int rank = 0;
    for (const auto &v : model.value(QStringLiteral("merges")).toArray()) {
        // "a b", or ["a", "b"] in newer files.
        const auto key = v.isArray() ? v.toArray().at(0).toString() + QLatin1Char(' ') + v.toArray().at(1).toString() : v.toString();
        m_ranks.insert(key, rank++);
    }
    m_unk = m_ids.value(QStringLiteral("<unk>"), 3);
    const auto config = readJson(dir + QStringLiteral("/config.json"));
    m_eos = config.value(QStringLiteral("eos_token_id")).toInteger(2);
    m_pad = config.value(QStringLiteral("pad_token_id")).toInteger(1);
    m_start = config.value(QStringLiteral("decoder_start_token_id")).toInteger(m_eos);
    m_heads = config.value(QStringLiteral("decoder_attention_heads")).toInt(16);
    m_headSize = config.value(QStringLiteral("d_model")).toInt(1024) / std::max(1, m_heads);
    if (m_languages.isEmpty())
        throw Error(QStringLiteral("The translation model is missing its languages. Download it again."));

    m_encoder = std::make_unique<onnx::Session>(dir + QStringLiteral("/encoder.onnx"));
    m_decoder = std::make_unique<onnx::Session>(dir + QStringLiteral("/decoder.onnx"));
    for (const auto &name : m_decoder->inputs()) {
        if (name.rfind("past_key_values.", 0) == 0)
            m_past.push_back(name);
        else if (name == "use_cache_branch")
            m_cacheSwitch = true;
    }
}

M2m100::~M2m100() = default;

QVector<qint64> M2m100::encodeWord(const QString &word) const {
    // The whole word when the vocabulary has it (as the tokenizer does,
    // ignore_merges), else its characters merged pair by pair, the pair
    // ranked first each time.
    if (const auto it = m_ids.constFind(word); it != m_ids.cend())
        return {*it};
    QStringList parts;
    for (int i = 0; i < word.size(); ++i) {
        if (word[i].isHighSurrogate() && i + 1 < word.size()) {
            parts.append(word.mid(i, 2));
            ++i;
        } else {
            parts.append(word.mid(i, 1));
        }
    }
    while (parts.size() > 1) {
        int best = std::numeric_limits<int>::max(), at = -1;
        for (int i = 0; i + 1 < parts.size(); ++i) {
            const auto it = m_ranks.constFind(parts[i] + QLatin1Char(' ') + parts[i + 1]);
            if (it != m_ranks.cend() && *it < best) {
                best = *it;
                at = i;
            }
        }
        if (at < 0)
            break;
        const auto a = parts[at], b = parts[at + 1];
        QStringList merged;
        for (int i = 0; i < parts.size();) {
            if (i + 1 < parts.size() && parts[i] == a && parts[i + 1] == b) {
                merged.append(a + b);
                i += 2;
            } else {
                merged.append(parts[i++]);
            }
        }
        parts = merged;
    }
    QVector<qint64> out;
    for (const auto &p : std::as_const(parts)) {
        const auto id = m_ids.value(p, m_unk);
        // Runs of unknown characters are one <unk>.
        if (id == m_unk && !out.isEmpty() && out.last() == m_unk)
            continue;
        out.append(id);
    }
    return out;
}

QVector<qint64> M2m100::encode(const QString &text) const {
    QVector<qint64> ids;
    for (const auto &word : text.normalized(QString::NormalizationForm_KC).split(QRegularExpression(QStringLiteral("\\s+")), Qt::SkipEmptyParts))
        ids += encodeWord(kSpace + word);
    return ids;
}

QString M2m100::decode(const QVector<qint64> &ids) const {
    QString out;
    for (const auto id : ids) {
        if (id < 0 || id >= m_pieces.size() || m_special[id] || id == m_unk)
            continue;
        out += m_pieces[id];
    }
    return out.replace(kSpace, QStringLiteral(" ")).trimmed();
}

QString M2m100::translate(const QString &text, const QString &from, const QString &to) const {
    const auto source = text.simplified();
    if (source.isEmpty())
        return {};
    const auto fromId = m_languages.value(codeFor(from), -1), toId = m_languages.value(codeFor(to), -1);
    if (toId < 0)
        throw Error(QStringLiteral("The many-language model does not write %1.").arg(to));
    // __xx__ text </s>; a language it does not know is read as English.
    auto ids = encode(source);
    if (ids.size() > 400)
        ids.resize(400);
    ids.prepend(fromId >= 0 ? fromId : m_languages.value(QStringLiteral("en")));
    ids.append(m_eos);
    const auto n = int64_t(ids.size());
    std::vector<int64_t> input(ids.begin(), ids.end());
    std::vector<int64_t> mask(size_t(n), 1);
    const auto hidden = m_encoder->run({{"input_ids", onnx::Tensor::ofInts({1, n}, input)}, {"attention_mask", onnx::Tensor::ofInts({1, n}, mask)}})
                            .at(0);

    // Greedy, the language forced first; with the decoder's cache each
    // step reads only the newest piece.
    std::vector<int64_t> out{m_start, toId};
    const auto limit = std::min<int64_t>(400, 2 * n + 24);
    const bool cached = !m_past.empty();
    std::map<std::string, onnx::Tensor> past;
    std::vector<std::string> wanted{"logits"};
    for (const auto &name : m_past) {
        // past_key_values.0.decoder.key → present.0.decoder.key
        const auto present = "present" + name.substr(std::string("past_key_values").size());
        wanted.push_back(present);
        past[name] = onnx::Tensor::ofFloats({1, m_heads, 0, m_headSize}, {});
    }
    bool first = true;
    while (int64_t(out.size()) < limit) {
        std::vector<std::pair<std::string, onnx::Tensor>> inputs;
        inputs.emplace_back("encoder_attention_mask", onnx::Tensor::ofInts({1, n}, mask));
        inputs.emplace_back("encoder_hidden_states", hidden);
        if (cached) {
            // The first step reads the start and the language together.
            std::vector<int64_t> step = first ? out : std::vector<int64_t>{out.back()};
            inputs.emplace_back("input_ids", onnx::Tensor::ofInts({1, int64_t(step.size())}, step));
            for (const auto &name : m_past)
                inputs.emplace_back(name, past.at(name));
            if (m_cacheSwitch)
                inputs.emplace_back("use_cache_branch", onnx::Tensor::ofBool(!first));
        } else {
            inputs.emplace_back("input_ids", onnx::Tensor::ofInts({1, int64_t(out.size())}, out));
        }
        // After the first step the encoder's half of the cache stays as it is.
        std::vector<std::string> outputs{"logits"};
        for (size_t i = 0; cached && i < m_past.size(); ++i)
            if (first || wanted[i + 1].find(".decoder.") != std::string::npos)
                outputs.push_back(wanted[i + 1]);
        auto results = m_decoder->run(inputs, outputs);
        for (size_t i = 1; i < outputs.size(); ++i)
            past["past_key_values" + outputs[i].substr(std::string("present").size())] = std::move(results[i]);
        first = false;
        const auto &logits = results.at(0);
        const auto vocab = logits.shape.back();
        const auto t = logits.shape.size() == 3 ? logits.shape[1] : 1;
        const float *last = logits.floats.data() + (t - 1) * vocab;
        int64_t next = m_eos;
        float top = -std::numeric_limits<float>::infinity();
        for (int64_t v = 0; v < vocab; ++v)
            if (last[v] > top && v != m_pad && (v == m_eos || v >= m_special.size() || !m_special[v])) {
                top = last[v];
                next = v;
            }
        if (next == m_eos)
            break;
        out.push_back(next);
        if (endLoop(out, 2))
            break;
    }
    return decode(QVector<qint64>(out.begin() + 2, out.end()));
}

} // namespace sc::translation
