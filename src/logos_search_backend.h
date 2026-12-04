#pragma once

#include "rep_logos_search_source.h"
#include "logos_ui_plugin_context.h"

class LogosSearchBackend : public LogosSearchSimpleSource,
                           public LogosUiPluginContext
{
public:
    explicit LogosSearchBackend(QObject* parent = nullptr);
    void httpRequest(QString reqId, QString method, QString url, QString body) override;
};
