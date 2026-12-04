#pragma once

#include <QHash>
#include <QString>
#include <QStringList>
#include <QVector>

#include <memory>
#include <string>
#include <vector>

namespace sc::onnx {
class Session;
}

namespace sc::translation {

// Translating on the computer with an Opus-MT model (Helsinki-NLP, CC-BY
// 4.0) in ONNX: a folder with encoder.onnx, decoder.onnx, tokenizer.json and
// config.json, as OnDevice downloads them.
class Marian {
public:
    // Throws sc::Error when the folder is not a usable model.
    explicit Marian(const QString &dir);
    ~Marian();

    // One text (a bubble, a paragraph); "" stays "". `target` (a canonical
    // code, see Languages.h) picks the language of a model that writes
    // several (en-zh: Simplified or Traditional; en-ar, en-vi), which need
    // it said first (">>cmn_Hant<<").
    QString translate(const QString &text, const QString &target = {}) const;

    // The pieces' ids for `text`, ending with </s> (tests).
    QVector<qint64> encode(const QString &text) const;
    QString decode(const QVector<qint64> &ids) const;
    // The ">>xxx<<" token for `target`, or -1 for a model with one target.
    qint64 targetToken(const QString &target) const;

private:
    QVector<qint64> encodeWord(const QString &word) const;

    std::unique_ptr<onnx::Session> m_encoder, m_decoder;
    QHash<QString, int> m_ids;
    QVector<QString> m_pieces;
    QVector<float> m_scores;
    // The model's target languages (">>cmn_Hans<<" → id), if it has several.
    QHash<QString, qint64> m_targets;
    int m_longest = 1;
    float m_unkScore = -100;
    qint64 m_unk = 1, m_eos = 0, m_pad = 0, m_start = 0;
    int m_vocab = 0;
};

// Translating between any two of a hundred languages on the computer with
// M2M-100 (Meta, MIT; 418M parameters, quantized ONNX as Xenova exports
// it): a folder with encoder.onnx, decoder.onnx (the merged decoder, with
// its cache), tokenizer.json and config.json. For the pairs Opus-MT has no
// model for (into Japanese, Korean, Thai, Turkish, Polish, Portuguese…).
class M2m100 {
public:
    // Throws sc::Error when the folder is not a usable model.
    explicit M2m100(const QString &dir);
    ~M2m100();

    // The model's code for a canonical code (fil → tl, pt-BR → pt), or ""
    // when it does not have the language.
    static QString codeFor(const QString &language);
    // Every canonical code it has.
    static QStringList languages();

    // One text from `from` into `to` (canonical codes); "" stays "".
    QString translate(const QString &text, const QString &from, const QString &to) const;

    // The pieces' ids for `text` (no language or </s>; tests).
    QVector<qint64> encode(const QString &text) const;
    QString decode(const QVector<qint64> &ids) const;

private:
    QVector<qint64> encodeWord(const QString &word) const;

    std::unique_ptr<onnx::Session> m_encoder, m_decoder;
    QHash<QString, qint64> m_ids;
    QHash<QString, int> m_ranks;
    QVector<QString> m_pieces;
    QHash<QString, qint64> m_languages;
    QVector<bool> m_special;
    qint64 m_unk = 3, m_eos = 2, m_pad = 1, m_start = 2;
    int m_heads = 16, m_headSize = 64;
    // The decoder's cache inputs (past_key_values.*), when it has them.
    std::vector<std::string> m_past;
    bool m_cacheSwitch = false;
};

} // namespace sc::translation
