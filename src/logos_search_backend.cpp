#include "logos_search_backend.h"
#include "logos_fns_ffi.h"

#include <QDir>
#include <QJsonDocument>
#include <QJsonObject>
#include <QMetaObject>
#include <QPointer>
#include <QStandardPaths>
#include <QUrl>
#include <thread>

namespace {
// Updated to public LEZ Testnet URL + Program ID once deployed on Monday Nov 30
constexpr const char* kDefaultSequencerUrl = "https://testnet.lez.logos.co";
constexpr const char* kDefaultProgramIdHex = "E4A3k9s8xpCngcUt8MJfsS93Ngrs7BbxhCHzEa4jtGjX";

QString buildRuntimeConfigJson()
{
    QString dataRoot = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation);
    if (dataRoot.isEmpty()) {
        dataRoot = QDir::homePath() + QStringLiteral("/.local/share/Logos/LogosFNS");
    } else {
        dataRoot += QStringLiteral("/LogosFNS");
    }
    QDir().mkpath(dataRoot);

    QString walletDir = qEnvironmentVariable("FNS_WALLET_DIR");
    if (walletDir.isEmpty()) {
        walletDir = dataRoot + QStringLiteral("/wallet");
    }
    QDir().mkpath(walletDir);

    QString seqUrl = qEnvironmentVariable("FNS_SEQUENCER_URL");
    if (seqUrl.isEmpty()) {
        seqUrl = QString::fromUtf8(kDefaultSequencerUrl);
    }

    QString programId = qEnvironmentVariable("LOGOS_FNS_PROGRAM_ID");
    if (programId.isEmpty()) {
        programId = QString::fromUtf8(kDefaultProgramIdHex);
    }

    QJsonObject cfg;
    cfg.insert(QStringLiteral("wallet_path"), walletDir);
    cfg.insert(QStringLiteral("sequencer_url"), seqUrl);
    cfg.insert(QStringLiteral("program_id_hex"), programId);
    cfg.insert(QStringLiteral("index_path"), dataRoot + QStringLiteral("/index.json"));
    return QString::fromUtf8(QJsonDocument(cfg).toJson(QJsonDocument::Compact));
}
} // namespace

LogosSearchBackend::LogosSearchBackend(QObject* parent)
    : LogosSearchSimpleSource(parent)
{
    setStatus(QStringLiteral("Ready"));
}

void LogosSearchBackend::httpRequest(QString reqId, QString method, QString url, QString body)
{
    QUrl targetUrl(url);
    QString pathAndQuery = targetUrl.isValid() ? targetUrl.path() : url;
    if (targetUrl.isValid() && targetUrl.hasQuery()) {
        pathAndQuery += QLatin1Char('?') + targetUrl.query();
    }
    if (pathAndQuery.isEmpty()) {
        pathAndQuery = QStringLiteral("/state");
    }

    const QByteArray methodUtf8 = method.toUpper().toUtf8();
    const QByteArray pathUtf8 = pathAndQuery.toUtf8();
    const QByteArray bodyUtf8 = body.toUtf8();
    const QByteArray cfgUtf8 = buildRuntimeConfigJson().toUtf8();

    QPointer<LogosSearchBackend> self(this);
    std::thread([self, reqId, methodUtf8, pathUtf8, bodyUtf8, cfgUtf8]() {
        char* raw = logos_fns_dispatch(
            methodUtf8.constData(),
            pathUtf8.constData(),
            bodyUtf8.constData(),
            cfgUtf8.constData()
        );

        bool ok = false;
        QString responseStr;
        if (raw != nullptr) {
            responseStr = QString::fromUtf8(raw);
            logos_fns_contract_free_string(raw);
            ok = true;
        } else {
            responseStr = QStringLiteral("{\"success\":false,\"error\":\"Null response from native FNS FFI\"}");
        }

        if (!self.isNull()) {
            QMetaObject::invokeMethod(
                self,
                [self, reqId, ok, responseStr]() {
                    if (!self.isNull()) {
                        emit self->responseReady(reqId, ok, responseStr);
                    }
                },
                Qt::QueuedConnection
            );
        }
    }).detach();
}
