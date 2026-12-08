import QtQuick 2.15
import QtQuick.Controls 2.15
import QtQuick.Layouts 1.15
import "WallezKit" as WallezKit

Rectangle {
    id: root
    width: 1180
    height: 760
    color: bgDark

    // ═══ BOM THEME ENGINE (DARK / LIGHT) ═══
    property bool isLight: false
    property color bgDark: isLight ? "#F0F0F5" : "#050505"
    property color panelBg: isLight ? "#FFFFFF" : "#0A0A0C"
    property color inputBg: isLight ? "#F7F7FA" : "#050505"
    property color borderColor: isLight ? "#CCCCCC" : "#333333"
    property color dividerColor: isLight ? "#E2E2E8" : "#222222"
    property color accentMain: isLight ? "#000000" : "#FFFFFF"
    property color accentMuted: isLight ? "#666666" : "#888888"
    property color placeholderCol: isLight ? "#888888" : "#555555"
    property color termBg: isLight ? "#F5F5F7" : "#000000"
    property color termText: isLight ? "#333333" : "#9A9AA2"
    property color warnBg: isLight ? "#FEF3C7" : "#1F1807"
    property color warnBorder: isLight ? "#D97706" : "#EAB308"
    property color warnText: isLight ? "#92400E" : "#EAB308"
    property color okBg: isLight ? "#DCFCE7" : "#071F12"
    property color okBorder: isLight ? "#16A34A" : "#22C55E"
    property color okText: isLight ? "#166534" : "#4ADE80"
    property color web2Bg: isLight ? "#DBEAFE" : "#0A192F"
    property color web2Border: isLight ? "#2563EB" : "#3B82F6"
    property color web2Text: isLight ? "#1E40AF" : "#60A5FA"
    property color purpleBg: isLight ? "#F3E8FF" : "#1E1030"
    property color purpleBorder: isLight ? "#9333EA" : "#A855F7"
    property color purpleText: isLight ? "#6B21A8" : "#C084FC"
    property color errText: isLight ? "#DC2626" : "#F87171"

    // ═══ NAVIGATION & WALLET STATE ═══
    property string activeTab: "terminal" // "terminal" | "search" | "viewer" | "auction"
    property bool walletConnected: false
    property string walletMode: "local" // "wallez" | "local"
    property bool wallezEnabled: false
    property bool wallezOpenOnLoad: false
    property var wallezPendingPoll: null
    readonly property var wallezProvider: wallezLoader.item ? wallezLoader.item.provider : null
    property string walletAddress: ""
    property string walletAccountHex: ""
    property bool walletIsPublic: true
    property string walletBalance: "--"
    property var walletAccountsList: []
    property bool walletSendBusy: false
    property string walletSendStatus: ""
    property bool walletSendError: false
    property string lezSyncStatus: "--"

    // Reserved System Namespaces (Testnet List — AUCTION is genesis-routed to Auction House)
    property var reservedNames: ({
        "M": true, "F": true, "DM": true, "MC": true, "WC": true,
        "LOGOS": true, "BASECAMP": true, "LEZ": true, "CODEX": true,
        "WAKU": true, "NOMOS": true, "STORAGE": true, "FAUCET": true,
        "WALLET": true, "EXPLORER": true, "GOVERNANCE": true, "TESTNET": true,
        "MAINNET": true, "DOCS": true, "FNS": true, "BOM": true,
        "SEARCH": true, "REGISTRY": true, "RESOLVER": true,
        "BROWSER": true, "ROOT": true, "SYSTEM": true, "ADMIN": true,
        "CONTRACT": true, "TREASURY": true, "GENESIS": true, "LOCALHOST": true,
        "NULL": true, "API": true, "DNS": true, "HTTP": true, "HTTPS": true
    })

    // Global FNS Registry (Canonical UPPERCASE keys) & Auction State
    property var fnsRegistry: ({})
    property var auctionsMap: ({})
    property var primaryNamesByWallet: ({}) // walletAddress -> UPPERCASE domain
    property var monthlyReleasesByWallet: ({}) // walletAddress -> int (max 3/month)
    property var rawStorageItems: ([])

    // ═══ LIVE LOCALNET LEZ FNS BRIDGE (http://127.0.0.1:3045) ═══
    property string fnsBridgeUrl: "http://127.0.0.1:3045"
    property bool fnsBridgeOnline: false
    property bool fnsTxBusy: false
    property string fnsProgramId: ""
    property var fnsChainConfig: ({})
    property var localCategoriesByName: ({})
    readonly property var fnsBackend: (typeof logos !== "undefined" && logos.module) ? logos.module("logos_search") : null
    property bool fnsBackendReady: false
    property var fnsPendingRequests: ({})
    property int fnsReqCounter: 0

    Connections {
        target: (typeof logos !== "undefined") ? logos : null
        ignoreUnknownSignals: true
        function onViewModuleReadyChanged(moduleName, isReady) {
            if (moduleName === "logos_search") {
                fnsBackendReady = isReady && fnsBackend !== null
                if (fnsBackendReady && !fnsBridgeOnline) {
                    fnsBridgeSync(true)
                }
            }
        }
    }

    Connections {
        target: fnsBackend
        ignoreUnknownSignals: true
        function onResponseReady(reqId, ok, bodyText) {
            var cb = fnsPendingRequests[reqId]
            if (!cb) return
            delete fnsPendingRequests[reqId]
            try {
                var obj = JSON.parse(bodyText || "{}")
                cb(ok && obj.success !== false, obj)
            } catch (e) {
                cb(false, { error: bodyText || ("Invalid bridge JSON: " + String(e)) })
            }
        }
    }

    function fnsRawHttpJson(method, endpoint, payload, onDone) {
        var ready = fnsBackendReady || (fnsBackend !== null && typeof logos !== "undefined" && logos.isViewModuleReady && logos.isViewModuleReady("logos_search"))
        if (ready && fnsBackend !== null) {
            fnsBackendReady = true
            fnsReqCounter = fnsReqCounter + 1
            var reqId = "req_" + fnsReqCounter
            if (onDone) fnsPendingRequests[reqId] = onDone
            try {
                fnsBackend.httpRequest(reqId, method, fnsBridgeUrl + endpoint, payload ? JSON.stringify(payload) : "")
                return
            } catch (be) {
                delete fnsPendingRequests[reqId]
                if (onDone) onDone(false, { error: "C++ backend call failed: " + String(be) })
                return
            }
        }
        if (onDone) onDone(false, { error: "C++ FNS backend initializing..." })
    }

    function describeFnsAction(endpoint, payload, step) {
        var nm = (payload && payload.name) ? String(payload.name).toUpperCase() : ""
        if (endpoint === "/mint") return "FNS Mint: " + nm + " (" + (payload.term_months || 12) + " mo)"
        if (endpoint === "/update-route") return "FNS Update Route: " + nm
        if (endpoint === "/renew") return "FNS Renew: " + nm + " (" + (payload.term_months || 12) + " mo)"
        if (endpoint === "/transfer") return "FNS Transfer: " + nm + " -> " + String(payload.new_owner || "").substring(0, 12) + "..."
        if (endpoint === "/primary-id") return nm ? ("FNS Set Primary ID: " + nm) : "FNS Clear Primary ID"
        if (endpoint === "/release-auction") return "FNS List Auction: " + nm
        if (endpoint === "/bid") {
            if (step === "start_premium_auction") return "FNS Start Auction (Step 1/2): " + nm
            return "FNS Place Bid: " + nm + " (" + payload.bid_amount + " LEZ)"
        }
        if (endpoint === "/settle") return "FNS Settle Auction: " + nm
        return "FNS Contract Call (" + endpoint + ")"
    }

    function startWallezApprovalPoll(requestId, desc, meta, onDone) {
        wallezPendingPoll = {
            requestId: requestId,
            desc: desc,
            meta: meta || null,
            onDone: onDone || null,
            attempts: 0
        }
        wallezPollTimer.start()
    }

    function submitWallezContractPost(endpoint, payload, onDone) {
        var prepPayload = ({})
        if (payload) {
            var keys = Object.keys(payload)
            for (var i = 0; i < keys.length; i++) prepPayload[keys[i]] = payload[keys[i]]
        }
        prepPayload.wallet = walletAddress
        prepPayload.prepare_only = true

        fnsRawHttpJson("POST", endpoint, prepPayload, function(prepOk, prepRes) {
            if (!prepOk || !prepRes || !prepRes.prepared) {
                if (onDone) onDone(prepOk, prepRes || { error: "Failed to prepare FNS transaction" })
                return
            }
            var desc = describeFnsAction(endpoint, payload, prepRes.step || "")
            wallezProvider.proposePubTx(
                prepRes.mentions || [],
                prepRes.calldata_hex || "",
                {
                    rootIndex: typeof prepRes.root_index === "number" ? prepRes.root_index : 0,
                    payerId: prepRes.payer_id || walletAddress,
                    description: desc
                },
                function(propRes) {
                    if (!propRes || !propRes.ok) {
                        var err = (propRes && propRes.error) ? String(propRes.error) : "Wallez rejected transaction proposal"
                        if (onDone) onDone(false, { success: false, error: err })
                        return
                    }
                    if (propRes.status === "pending_approval" && propRes.request_id) {
                        logTerminal("WALLEZ APPROVAL REQUIRED: " + desc + " — confirm in Wallez...")
                        startWallezApprovalPoll(propRes.request_id, desc, {
                            endpoint: endpoint,
                            payload: payload,
                            step: prepRes.step || ""
                        }, onDone)
                        return
                    }
                    if (payload && payload.name) {
                        fnsRawHttpJson("POST", "/index/remember", { name: payload.name }, null)
                    }
                    if (onDone) onDone(true, { success: true, tx_hash: propRes.tx_hash || "submitted" })
                }
            )
        })
    }

    function fnsHttpJson(method, endpoint, payload, onDone) {
        if (method === "POST" && walletMode === "wallez" && wallezProvider && wallezProvider.isConnected && endpoint !== "/index/remember" && endpoint !== "/account/create") {
            if (endpoint === "/wallet/send") {
                var toAddr = payload ? String(payload.to || "") : ""
                var amt = payload ? String(payload.amount || "") : ""
                wallezProvider.proposeTransfer(toAddr, amt, function(res) {
                    if (!res || !res.ok) {
                        var err = (res && res.error) ? String(res.error) : "Wallez transfer proposal failed"
                        if (onDone) onDone(false, { success: false, error: err })
                        return
                    }
                    if (res.status === "pending_approval" && res.request_id) {
                        logTerminal("WALLEZ APPROVAL REQUIRED: Transfer " + amt + " LEZ -> " + toAddr)
                        startWallezApprovalPoll(res.request_id, "Transfer " + amt + " LEZ", { endpoint: "/wallet/send" }, onDone)
                        return
                    }
                    if (onDone) onDone(true, { success: true, tx_hash: res.tx_hash || "submitted" })
                })
                return
            }
            submitWallezContractPost(endpoint, payload, onDone)
            return
        }
        fnsRawHttpJson(method, endpoint, payload, onDone)
    }

    function csvToAliasesObj(csvStr) {
        var out = ({})
        if (!csvStr) return out
        var parts = String(csvStr).split(",")
        for (var i = 0; i < parts.length; i++) {
            var item = parts[i].trim()
            if (!item) continue
            var idx = item.indexOf(":")
            if (idx > 0) {
                var k = item.substring(0, idx).trim().toLowerCase()
                var v = item.substring(idx + 1).trim()
                if (k && v) out[k] = v
            }
        }
        return out
    }

    function aliasesObjToCsv(obj) {
        if (!obj) return ""
        var pairs = []
        var keys = Object.keys(obj)
        keys.sort()
        for (var i = 0; i < keys.length; i++) {
            var k = keys[i]
            var v = String(obj[k] || "").trim()
            if (k && v) pairs.push(k + ":" + v)
        }
        return pairs.join(",")
    }

    function formatAuctionTimeLeft(endsAtMs) {
        var diff = Number(endsAtMs || 0) - Date.now()
        if (diff <= 0) return "ENDED — READY TO SETTLE"
        var totalSec = Math.floor(diff / 1000)
        var hrs = Math.floor(totalSec / 3600)
        var mins = Math.floor((totalSec % 3600) / 60)
        var secs = totalSec % 60
        if (hrs > 0) return hrs + "h " + mins + "m LEFT"
        return mins + "m " + secs + "s LEFT"
    }

    function updateWalletAccounts(acctsObj) {
        if (!acctsObj || !acctsObj.accounts) return
        var raw = acctsObj.accounts
        var parsed = []
        for (var i = 0; i < raw.length; i++) {
            var item = raw[i]
            var addr = item.address || String(item.account_id || "").replace(/^Public\//, "")
            if (!addr) continue
            parsed.push({
                address: addr,
                balance: item.balance !== undefined ? String(item.balance) : "0",
                status: item.status || "uninitialized"
            })
        }
        parsed.sort(function(a, b) {
            return (Number(b.balance) || 0) - (Number(a.balance) || 0)
        })
        walletAccountsList = parsed
    }

    function selectWalletAccount(addr, bal) {
        if (!addr || addr === walletAddress) return
        walletAddress = addr
        walletAccountHex = ""
        walletBalance = (bal !== undefined && bal !== "") ? (String(bal) + " LEZ") : "--"
        if (editMode === "manage") closeEditor()
        if (walletMode === "wallez" && wallezProvider && wallezProvider.isConnected) {
            wallezProvider.selectAccount((walletIsPublic ? "Public/" : "Private/") + addr)
        }
        logTerminal("WALLET SWITCHED: " + addr + " (" + walletBalance + ")")
        fnsBridgeSync(false)
    }

    function applyBridgeState(data, verboseLog) {
        if (data.accounts && walletMode !== "wallez") updateWalletAccounts(data.accounts)
        fnsBridgeOnline = true
        fnsProgramId = data.program_id_hex || fnsProgramId
        if (data.config) {
            fnsChainConfig = data.config
            if (data.config.reserved_names_csv) {
                var rList = String(data.config.reserved_names_csv).split(",")
                var nextRes = ({})
                for (var ri = 0; ri < rList.length; ri++) {
                    var rn = rList[ri].trim().toUpperCase()
                    if (rn) nextRes[rn] = true
                }
                reservedNames = nextRes
            }
        }

        if (walletConnected && data.balance !== undefined && data.balance !== "--") {
            walletBalance = String(data.balance) + " LEZ"
            lezSyncStatus = (data.network && data.network !== "") ? String(data.network) : "LEZ TESTNET"
        }

        var graceMs = Number((fnsChainConfig && fnsChainConfig.grace_period_ms) ? fnsChainConfig.grace_period_ms : 1209600000)
        var nextReg = ({})
        if (fnsRegistry["AUCTION"]) nextReg["AUCTION"] = fnsRegistry["AUCTION"]
        var nextAucs = ({})

        var aucs = data.auctions || ({})
        var aucKeys = Object.keys(aucs)
        for (var ai = 0; ai < aucKeys.length; ai++) {
            var ak = aucKeys[ai]
            var a = aucs[ak]
            if (!a || !a.active) continue
            var alnumLen = ak.replace(/[.\-]/g, "").length
            var kindTag = a.is_protocol_auction ? (alnumLen === 1 ? "1-CHAR" : "2-CHAR") : "VOLUNTARY"
            var highBid = Number(a.highest_bid || 0)
            var resPrice = Number(a.reserve_price || 10)
            var hasBid = highBid > 0 && (a.highest_bidder_b58 || "") !== ""
            nextAucs[ak] = {
                domain: ak,
                kind: kindTag,
                startBid: resPrice,
                currentBid: hasBid ? highBid : resPrice,
                bidCount: hasBid ? 1 : 0,
                highestBidder: a.highest_bidder_b58 || "",
                seller: a.is_protocol_auction ? "FNS_AUCTION_CONTRACT" : (a.seller_b58 || ""),
                originalMinter: a.seller_b58 || "",
                transferCount: 0,
                timeLeft: formatAuctionTimeLeft(a.ends_at)
            }
        }

        var recs = data.records || ({})
        var recKeys = Object.keys(recs)
        for (var i = 0; i < recKeys.length; i++) {
            var rk = recKeys[i]
            var r = recs[rk]
            if (!r || !r.name) continue
            if (r.in_auction && nextAucs[rk]) continue
            var tCheck = classifyTarget(r.route_target || "")
            var expMs = Number(r.expires_at || 0)
            var mintMs = Number(r.minted_at || 0)
            var approxMo = (expMs > mintMs) ? Math.max(3, Math.round((expMs - mintMs) / (30 * 24 * 60 * 60 * 1000))) : 12
            var inGrace = (expMs > 0 && Date.now() > expMs && Date.now() <= (expMs + graceMs))
            var ownerB58 = r.owner_b58 || ""
            nextReg[rk] = {
                owner: ownerB58,
                originalMinter: ownerB58,
                transferCount: 0,
                cid: tCheck.valid ? tCheck.normalized : (r.route_target || ""),
                targetType: tCheck.valid ? tCheck.type : "NONE",
                durationMonths: approxMo,
                expiresAtMs: expMs,
                inGrace: inGrace,
                summary: r.description || "",
                category: localCategoriesByName[rk] || "SITE",
                aliases: csvToAliasesObj(r.aliases_csv || "")
            }
        }

        fnsRegistry = nextReg
        auctionsMap = nextAucs

        var targetW = walletConnected ? walletAddress : (data.wallet || "")
        if (targetW && data.profile) {
            if (data.profile.primary_name) {
                primaryNamesByWallet[targetW] = String(data.profile.primary_name).toUpperCase()
            } else {
                delete primaryNamesByWallet[targetW]
            }
            monthlyReleasesByWallet[targetW] = Number(data.profile.releases_in_window || 0)
        }

        if (editMode === "manage" && editingOriginalName && fnsRegistry[editingOriginalName]) {
            var cur = fnsRegistry[editingOriginalName]
            editingExpiresLabel = formatDateMs(cur.expiresAtMs)
            editingInGrace = !!cur.inGrace
            editingIsPrimary = walletConnected && (primaryNamesByWallet[walletAddress] === editingOriginalName)
            syncEditAliasesModel(cur)
        }

        if (verboseLog) {
            logTerminal("CHAIN SYNCED: " + recKeys.length + " on-chain name(s), " + Object.keys(nextAucs).length + " active auction(s) | Program " + fnsProgramId.substring(0, 12) + "...")
        }
        refreshAll()
        evaluateQuery()
    }

    function fnsBridgeSync(verboseLog) {
        var qs = (walletConnected && walletAddress) ? ("?wallet=" + encodeURIComponent(walletAddress)) : ""
        fnsHttpJson("GET", "/state" + qs, null, function(ok, data) {
            if (!ok) {
                if (verboseLog) logTerminal("BRIDGE OFFLINE (" + fnsBridgeUrl + "): running local UI mode.")
                return
            }
            applyBridgeState(data, verboseLog)
        })
    }

    // Telemetry Counters
    property int ownedCount: 0
    property int routedCount: 0
    property int unroutedStorageCount: 0
    property int globalRegistryCount: 0
    property int activeAuctionCount: 0
    property int currentWalletMonthlyReleases: 0
    property string currentPrimaryName: ""

    // [ 01 ] Live Query & Mint State
    property string queryState: "empty" // empty | invalid | reserved | auction | in_auction | available | minted
    property string queryError: ""
    property string queryName: ""
    property string queryOwner: ""
    property string queryCid: ""
    property string queryTargetType: "NONE" // NONE | STORAGE | WEB2 | SYSTEM
    property int queryDurationMonths: 12
    property bool queryTransferred: false
    property int queryTransferCount: 0
    property int selectedMintMonths: 12 // synced from on-chain FnsConfig (default 5 / 8 / 12 LEZ)

    // [ 02 ] Edit / Lifecycle / Alias State
    property string editMode: "idle" // "idle" | "manage" | "assign"
    property string editingOriginalName: ""
    property string editingExpiresLabel: ""
    property bool editingInGrace: false
    property bool editingIsPrimary: false
    property string editingCategory: "SITE"
    property string assignPendingCid: ""
    property string assignPendingFilename: ""
    property var unroutedNamesList: ([])

    // Global Search State
    property string lastGlobalQuery: ""
    property bool globalExactAvailable: false
    property string globalExactStatus: ""

    // Auction House State
    property string auctionFilter: "ALL" // ALL | LIVE | ONECHAR | TWOCHAR | EXPIRED | VOLUNTARY
    property string auctionSearchQuery: ""
    property string auctionSearchNotice: ""

    // In-Basecamp Browser / Viewer State
    property string viewDomain: ""
    property string viewOwner: ""
    property string viewCid: ""
    property string viewTargetType: "NONE" // NONE | STORAGE | WEB2
    property string viewFilename: ""
    property bool viewTransferred: false
    property int viewTransferCount: 0
    property bool viewIsYours: false
    property string viewDownloadState: "idle" // idle | downloading | ready | unrouted | error
    property string viewLocalPath: ""
    property string viewStatusMsg: ""
    property var webViewObj: null
    property bool webEngineFailed: false
    property string webEngineErr: ""
    property bool webLoading: false
    property int webLoadProgress: 0

    property string logBuffer: "> LOGOS FNS v0.5.3 by BOM Protocol initialized.\n> Embedded Browser, [ 02 ] Lifecycle, App Aliases, and AUCTION ready.\n> Connect Basecamp Wallet to mint, manage, or bid."

    TextEdit {
        id: clipboardHelper
        visible: false
    }

    function cleanJsonString(v) {
        if (v === undefined || v === null) return ""
        var s = String(v).trim()
        if (s.length >= 2 && s.charAt(0) === '"' && s.charAt(s.length - 1) === '"') {
            try { return String(JSON.parse(s)) } catch (e) { return s.substring(1, s.length - 1) }
        }
        return s
    }

    function logTerminal(msg) {
        logBuffer = logBuffer + "\n> " + msg
        logScrollTimer.restart()
    }

    Timer {
        id: logScrollTimer
        interval: 30
        onTriggered: {
            if (logFlick) {
                logFlick.contentY = Math.max(0, logFlick.contentHeight - logFlick.height)
            }
        }
    }

    Timer {
        id: browserLoadTimer
        interval: 950
        onTriggered: loadDownloadedIntoBrowser()
    }

    function copyText(txt, label) {
        clipboardHelper.text = txt
        clipboardHelper.selectAll()
        clipboardHelper.copy()
        logTerminal("Copied " + label + ": " + txt.substring(0, 26) + (txt.length > 26 ? "..." : ""))
    }

    function formatBytes(b) {
        if (b === undefined || b === null) return ""
        if (b < 1024) return b + " B"
        if (b < 1048576) return (b / 1024).toFixed(1) + " KB"
        return (b / 1048576).toFixed(2) + " MB"
    }

    function formatDateMs(ms) {
        if (!ms || ms <= 0) return "GENESIS"
        return Qt.formatDate(new Date(ms), "yyyy-MM-dd")
    }

    function addMonthsMs(baseMs, months) {
        var start = (baseMs && baseMs > Date.now()) ? baseMs : Date.now()
        return start + (months * 30 * 24 * 60 * 60 * 1000)
    }

    function mintFeeForMonths(m) {
        if (m === 3) return ((fnsChainConfig && fnsChainConfig.fee_3m) ? fnsChainConfig.fee_3m : "5") + " LEZ"
        if (m === 6) return ((fnsChainConfig && fnsChainConfig.fee_6m) ? fnsChainConfig.fee_6m : "8") + " LEZ"
        return ((fnsChainConfig && fnsChainConfig.fee_12m) ? fnsChainConfig.fee_12m : "12") + " LEZ"
    }

    function calcTreasuryCut(bidAmount) {
        var tenPct = Math.ceil(bidAmount * 0.10)
        return Math.max(tenPct, 15)
    }

    function calcMinNextBid(currentBid, bidCount, startBid) {
        if (bidCount <= 0) return startBid
        var inc = Math.max(Math.ceil(currentBid * 0.10), 2)
        return currentBid + inc
    }

    function detectFileType(filename, targetType) {
        if (targetType === "SYSTEM") return "NATIVE BASECAMP APP"
        if (targetType === "WEB2") return "WEB2 SITE"
        if (!filename) return "FILE"
        var low = filename.toLowerCase()
        if (low.endsWith(".html") || low.endsWith(".htm")) return "WEB / HTML"
        if (low.endsWith(".png") || low.endsWith(".jpg") || low.endsWith(".jpeg") || low.endsWith(".gif") || low.endsWith(".webp") || low.endsWith(".svg") || low.endsWith(".bmp")) return "IMAGE"
        if (low.endsWith(".mp4") || low.endsWith(".webm") || low.endsWith(".mov") || low.endsWith(".mkv")) return "VIDEO"
        if (low.endsWith(".mp3") || low.endsWith(".wav") || low.endsWith(".ogg")) return "AUDIO"
        if (low.endsWith(".pdf")) return "PDF"
        if (low.endsWith(".zip") || low.endsWith(".tar") || low.endsWith(".gz") || low.endsWith(".7z")) return "ARCHIVE"
        if (low.endsWith(".js") || low.endsWith(".ts") || low.endsWith(".py") || low.endsWith(".rs") || low.endsWith(".sol") || low.endsWith(".qml") || low.endsWith(".json") || low.endsWith(".css")) return "CODE"
        if (low.endsWith(".txt") || low.endsWith(".md") || low.endsWith(".csv")) return "TEXT"
        return "FILE"
    }

    function countAliases(aliasObj) {
        if (!aliasObj) return 0
        var keys = Object.keys(aliasObj)
        var c = 0
        for (var i = 0; i < keys.length; i++) {
            if (aliasObj[keys[i]] && String(aliasObj[keys[i]]).trim() !== "") c++
        }
        return c
    }

    // ═══ STRICT FNS V1 VALIDATION ENGINE (MATCHES LEZ CONTRACT SPEC) ═══
    function validateNamespace(rawInput) {
        var canonical = rawInput.trim().toUpperCase()
        if (!canonical) return { canonical: "", state: "empty", error: "" }

        if (canonical.length > 63) {
            return { canonical: canonical, state: "invalid", error: "Maximum length is 63 characters." }
        }
        if (!/^[A-Z0-9.\-]+$/.test(canonical)) {
            return { canonical: canonical, state: "invalid", error: "Only letters (A-Z), numbers (0-9), dots (.), or a single hyphen (-) allowed." }
        }

        var firstCh = canonical.charAt(0)
        var lastCh = canonical.charAt(canonical.length - 1)
        if (firstCh === "." || lastCh === "." || firstCh === "-" || lastCh === "-") {
            return { canonical: canonical, state: "invalid", error: "Namespace cannot start or end with a dot or hyphen." }
        }
        if (canonical.indexOf("..") !== -1) {
            return { canonical: canonical, state: "invalid", error: "Consecutive dots (..) are not permitted." }
        }

        var hasDot = canonical.indexOf(".") !== -1
        var hyphenMatches = canonical.match(/-/g)
        var hyphenCount = hyphenMatches ? hyphenMatches.length : 0

        if (hyphenCount > 1) {
            return { canonical: canonical, state: "invalid", error: "Maximum one hyphen (-) allowed per namespace." }
        }
        if (hasDot && hyphenCount > 0) {
            return { canonical: canonical, state: "invalid", error: "Hyphens (-) and dots (.) cannot be combined in the same name." }
        }

        if (reservedNames[canonical]) {
            return { canonical: canonical, state: "reserved", error: "Reserved system namespace — protected from public minting." }
        }

        if (auctionsMap[canonical]) {
            return { canonical: canonical, state: "in_auction", error: "This namespace is currently live in the AUCTION House." }
        }

        if (fnsRegistry[canonical]) {
            return { canonical: canonical, state: "minted", error: "" }
        }

        var alnumLen = canonical.replace(/[.\-]/g, "").length
        if (alnumLen <= 2) {
            return { canonical: canonical, state: "auction", error: "1–2 character namespaces (including A.A / A-A) are Auction-Only." }
        }

        return { canonical: canonical, state: "available", error: "" }
    }

    function classifyTarget(rawTarget) {
        var t = rawTarget.trim()
        if (!t) return { valid: true, type: "NONE", normalized: "", error: "" }

        var low = t.toLowerCase()
        if (low.indexOf("javascript:") === 0 || low.indexOf("file:") === 0 || low.indexOf("data:") === 0) {
            return { valid: false, type: "INVALID", normalized: "", error: "Blocked URI scheme. Use a Logos Storage CID or https:// URL." }
        }
        if (low.indexOf("http://") === 0) {
            return { valid: false, type: "INVALID", normalized: "", error: "Insecure http:// rejected. Web2 routing requires https://." }
        }
        if (low.indexOf("https://") === 0) {
            if (t.length < 12 || t.indexOf(".", 8) === -1 || /\s/.test(t)) {
                return { valid: false, type: "INVALID", normalized: "", error: "Enter a valid https:// domain URL." }
            }
            return { valid: true, type: "WEB2", normalized: t, error: "" }
        }

        if (!/^[A-Za-z0-9]{16,128}$/.test(t)) {
            return { valid: false, type: "INVALID", normalized: "", error: "Target must be a valid Logos Storage CID (16–128 chars) or https:// URL." }
        }
        return { valid: true, type: "STORAGE", normalized: t, error: "" }
    }

    // Cross-App Resolver Helpers (Mirroring future LEZ IPC interface)
    function resolveNamespace(domain, appKey) {
        var key = domain.trim().toUpperCase()
        var rec = fnsRegistry[key]
        if (!rec) return ""
        if (appKey && rec.aliases && rec.aliases[appKey]) {
            return rec.aliases[appKey]
        }
        return rec.cid || rec.owner
    }

    function reverseResolveWallet(addr) {
        if (!addr) return ""
        return primaryNamesByWallet[addr] || ""
    }

    ListModel { id: portfolioModel }
    ListModel { id: unroutedStorageModel }
    ListModel { id: globalResultsModel }
    ListModel { id: auctionListModel }
    ListModel { id: editAliasesModel }

    // ═══ SEED GENESIS AUCTION HOUSE ═══
    function seedGenesisState() {
        fnsRegistry["AUCTION"] = {
            owner: "FNS_GENESIS_DEPLOYER",
            originalMinter: "FNS_GENESIS_DEPLOYER",
            transferCount: 0,
            cid: "AUCTION",
            targetType: "SYSTEM",
            durationMonths: 0,
            expiresAtMs: 0,
            inGrace: false,
            summary: "Official Logos FNS Auction House — 1–2 char names, expired drops, and owner releases.",
            category: "APP",
            aliases: ({})
        }
    }

    // ═══ LIVE BASECAMP LEZ_CORE WALLET BRIDGE ═══
    function extractAccount(item) {
        if (typeof item === "string") {
            var clean = cleanJsonString(item)
            return { hex: clean, display: clean, isPublic: true }
        }
        if (item && typeof item === "object") {
            var hex = cleanJsonString(item.account_id_hex || item.account_id || item.accountId || item.id || item.hex || item.address || "")
            var b58 = cleanJsonString(item.base58 || item.account_id_base58 || item.address_base58 || "")
            var isPub = true
            if (item.is_public !== undefined) isPub = !!item.is_public
            else if (item.isPublic !== undefined) isPub = !!item.isPublic
            else if (item.type !== undefined) isPub = String(item.type).toLowerCase() !== "private"
            else if (item.kind !== undefined) isPub = String(item.kind).toLowerCase() !== "private"
            return { hex: hex, display: b58 ? b58 : hex, isPublic: isPub }
        }
        return { hex: "", display: "", isPublic: true }
    }

    function refreshLezTelemetry() {
        if (!walletConnected) return
        if (fnsBridgeOnline) {
            fnsBridgeSync(false)
            return
        }
        if (!walletAccountHex) return
        try {
            var bal = cleanJsonString(logos.callModule("lez_core", "get_balance", [walletAccountHex, walletIsPublic]))
            if (bal !== "") walletBalance = bal
        } catch (be) {
            logTerminal("LEZ BALANCE ERR: " + String(be))
        }
        try {
            var synced = cleanJsonString(logos.callModule("lez_core", "get_last_synced_block", []))
            var height = cleanJsonString(logos.callModule("lez_core", "get_current_block_height", []))
            if (synced !== "" && height !== "") {
                lezSyncStatus = synced + " / " + height
            } else if (synced !== "") {
                lezSyncStatus = "#" + synced
            }
        } catch (se) {}
    }

    function connectLegacyLezCoreWallet() {
        try {
            var raw = logos.callModule("lez_core", "list_accounts", [])
            var parsed = raw
            if (typeof raw === "string") {
                try { parsed = JSON.parse(raw) } catch (pe) { parsed = raw }
            }
            if (parsed && typeof parsed === "object" && !parsed.length && parsed.value) {
                parsed = parsed.value
            }

            var count = (parsed && typeof parsed === "object" && typeof parsed.length === "number") ? parsed.length : 0
            if (count === 0) {
                logTerminal("LEZ WALLET LOCKED/EMPTY: Open LEZ Wallet in Basecamp, unlock it, then click CONNECT WALLET again.")
                return
            }

            var chosen = extractAccount(parsed[0])
            for (var i = 0; i < count; i++) {
                var cand = extractAccount(parsed[i])
                if (cand.hex && cand.isPublic) {
                    chosen = cand
                    break
                }
            }

            if (!chosen.hex && !chosen.display) {
                logTerminal("LEZ PARSE ERR: Could not read account ID.")
                return
            }

            walletAccountHex = chosen.hex
            walletIsPublic = chosen.isPublic
            walletAddress = chosen.display

            if (walletAccountHex && walletAddress === walletAccountHex && /^[0-9a-fA-F]{32,}$/.test(walletAccountHex)) {
                try {
                    var b58Res = cleanJsonString(logos.callModule("lez_core", "account_id_to_base58", [walletAccountHex]))
                    if (b58Res.length > 8) {
                        walletAddress = b58Res
                    }
                } catch (ce) {}
            }

            // Assign genesis AUCTION namespace to the first connected deployer wallet for testing
            if (fnsRegistry["AUCTION"] && fnsRegistry["AUCTION"].owner === "FNS_GENESIS_DEPLOYER") {
                fnsRegistry["AUCTION"].owner = walletAddress
                fnsRegistry["AUCTION"].originalMinter = walletAddress
            }

            walletConnected = true
            logTerminal("LEZ WALLET CONNECTED (" + count + (count === 1 ? " account" : " accounts") + "): " + walletAddress)
            refreshLezTelemetry()
            refreshAll()
        } catch (e) {
            logTerminal("LEZ CONNECT ERR: " + String(e))
        }
    }

    function syncFromWallezAccount(account, isInitial) {
        var rawId = (account && (account.account_id || account.canonical_address)) || wallezProvider.activeAddress || ""
        var cleanAddr = String(rawId).replace(/^(Public|Private)\//, "")
        if (!cleanAddr) return
        walletMode = "wallez"
        walletIsPublic = String(rawId).indexOf("Private/") !== 0
        walletAddress = cleanAddr
        walletAccountHex = ""
        walletBalance = (account && account.balance !== undefined && account.balance !== "") ? (String(account.balance) + " LEZ") : "--"
        lezSyncStatus = "WALLEZ / LEZ TESTNET"

        var wList = []
        var srcAccts = wallezProvider.accounts || []
        for (var i = 0; i < srcAccts.length; i++) {
            var a = srcAccts[i]
            var aAddr = String(a.account_id || a.canonical_address || "").replace(/^(Public|Private)\//, "")
            if (aAddr) {
                wList.push({
                    address: aAddr,
                    balance: a.balance !== undefined ? String(a.balance) : "0",
                    status: "wallez"
                })
            }
        }
        if (wList.length > 0) walletAccountsList = wList

        if (fnsRegistry["AUCTION"] && fnsRegistry["AUCTION"].owner === "FNS_GENESIS_DEPLOYER") {
            fnsRegistry["AUCTION"].owner = walletAddress
            fnsRegistry["AUCTION"].originalMinter = walletAddress
        }
        walletConnected = true
        logTerminal((isInitial ? "WALLEZ CONNECTED: " : "WALLEZ ACCOUNT: ") + walletAddress + " (" + walletBalance + ")")
        fnsBridgeSync(true)
    }

    function connectBuiltInFnsWallet() {
        walletMode = "local"
        fnsHttpJson("GET", "/health", null, function(ok, data) {
            if (ok && data.default_wallet) {
                fnsBridgeOnline = true
                fnsProgramId = data.program_id_hex || fnsProgramId
                walletAddress = data.default_wallet
                walletAccountHex = data.default_wallet_hex || ""
                walletIsPublic = true
                walletBalance = (data.default_balance !== undefined && data.default_balance !== "--") ? (String(data.default_balance) + " LEZ") : "--"
                lezSyncStatus = (data.network && data.network !== "") ? String(data.network) : "LEZ TESTNET"
                if (fnsRegistry["AUCTION"] && fnsRegistry["AUCTION"].owner === "FNS_GENESIS_DEPLOYER") {
                    fnsRegistry["AUCTION"].owner = walletAddress
                    fnsRegistry["AUCTION"].originalMinter = walletAddress
                }
                walletConnected = true
                logTerminal("LEZ TESTNET WALLET CONNECTED: " + walletAddress + " (" + walletBalance + ") | Program " + fnsProgramId.substring(0, 12) + "...")
                fnsBridgeSync(true)
            } else {
                connectLegacyLezCoreWallet()
            }
        })
    }

    function toggleWallet() {
        if (walletConnected) {
            if (walletMode === "wallez" && wallezProvider && wallezProvider.isConnected) {
                wallezProvider.disconnect()
            }
            wallezPollTimer.stop()
            wallezPendingPoll = null
            walletConnected = false
            walletMode = "local"
            walletAddress = ""
            walletAccountHex = ""
            walletBalance = "--"
            lezSyncStatus = "--"
            if (editMode === "manage") closeEditor()
            logTerminal("Wallet disconnected.")
            refreshAll()
            return
        }

        var hasWallezModule = false
        if (typeof logos !== "undefined" && typeof logos.callModule === "function") {
            try {
                var sdkRaw = logos.callModule("e_wallet_core", "getSdkInfo", [])
                if (typeof sdkRaw === "string" && sdkRaw.trim().indexOf("{") === 0) {
                    var sdkObj = JSON.parse(sdkRaw)
                    if (sdkObj && sdkObj.ok === true) hasWallezModule = true
                } else if (sdkRaw && typeof sdkRaw === "object" && sdkRaw.ok === true) {
                    hasWallezModule = true
                }
            } catch (e) {
                hasWallezModule = false
            }
        }

        if (hasWallezModule) {
            if (wallezLoader.item) {
                wallezLoader.item.openModal()
            } else {
                wallezOpenOnLoad = true
                wallezEnabled = true
            }
        } else {
            logTerminal("Wallez (e_wallet_core) not loaded — using built-in FNS testnet wallet...")
            connectBuiltInFnsWallet()
        }
    }

    // ═══ SIMILARITY & STORAGE HELPERS ═══
    function levenshtein(a, b) {
        var m = a.length
        var n = b.length
        if (m === 0) return n
        if (n === 0) return m
        var prev = []
        var curr = []
        for (var j = 0; j <= n; j++) prev[j] = j
        for (var i = 1; i <= m; i++) {
            curr[0] = i
            for (var k = 1; k <= n; k++) {
                var cost = (a.charAt(i - 1) === b.charAt(k - 1)) ? 0 : 1
                curr[k] = Math.min(prev[k] + 1, curr[k - 1] + 1, prev[k - 1] + cost)
            }
            for (var x = 0; x <= n; x++) prev[x] = curr[x]
        }
        return prev[n]
    }

    function findFilenameForCid(cid) {
        if (!cid) return ""
        for (var i = 0; i < rawStorageItems.length; i++) {
            if (rawStorageItems[i].cid === cid) {
                return rawStorageItems[i].filename || ""
            }
        }
        return ""
    }

    function isCidRouted(cid) {
        if (!cid) return false
        var keys = Object.keys(fnsRegistry)
        for (var i = 0; i < keys.length; i++) {
            if (fnsRegistry[keys[i]].cid === cid) return true
        }
        return false
    }

    function collectUnroutedOwnedNames() {
        var arr = []
        if (!walletConnected) return arr
        var keys = Object.keys(fnsRegistry)
        for (var i = 0; i < keys.length; i++) {
            var k = keys[i]
            var rec = fnsRegistry[k]
            if (rec.owner === walletAddress && rec.targetType !== "SYSTEM" && (!rec.cid || rec.cid.trim() === "")) {
                arr.push(k)
            }
        }
        arr.sort()
        return arr
    }

    // ═══ EMBEDDED IN-BASECAMP BROWSER ENGINE (QTWEBENGINE) ═══
    function ensureWebEngine() {
        if (webViewObj !== null) return true
        if (webEngineFailed) return false
        try {
            var qmlSrc = "import QtQuick 2.15\n" +
                         "import QtWebEngine\n" +
                         "WebEngineView {\n" +
                         "    anchors.fill: parent\n" +
                         "    settings.localContentCanAccessFileUrls: true\n" +
                         "    settings.localContentCanAccessRemoteUrls: true\n" +
                         "    settings.javascriptEnabled: true\n" +
                         "    settings.pluginsEnabled: true\n" +
                         "    settings.pdfViewerEnabled: true\n" +
                         "}\n"
            webViewObj = Qt.createQmlObject(qmlSrc, webContainer, "FnsBrowserEngine")
            if (webViewObj) {
                webViewObj.loadProgressChanged.connect(function() {
                    webLoadProgress = webViewObj.loadProgress
                })
                webViewObj.loadingChanged.connect(function() {
                    webLoading = webViewObj.loading
                })
                logTerminal("BROWSER: Embedded QtWebEngine initialized inside Basecamp.")
                return true
            }
        } catch (e) {
            webEngineFailed = true
            webEngineErr = String(e)
            logTerminal("BROWSER WARN (QtWebEngine): " + webEngineErr)
        }
        return false
    }

    function navigateBrowserTo(urlStr) {
        if (!ensureWebEngine()) return false
        if (String(webViewObj.url) === urlStr) {
            webViewObj.reload()
        } else {
            webViewObj.url = urlStr
        }
        return true
    }

    function openNamespaceEntry(domain) {
        var key = domain.trim().toUpperCase()
        if (key === "AUCTION") {
            activeTab = "auction"
            refreshAuctionList()
            logTerminal("ENTERED: AUCTION [AUCTION HOUSE]")
            return
        }

        var rec = fnsRegistry[key]
        if (!rec) return

        viewDomain = key
        viewOwner = rec.owner
        viewCid = rec.cid || ""
        viewTargetType = rec.targetType || (viewCid === "" ? "NONE" : (viewCid.toLowerCase().indexOf("https://") === 0 ? "WEB2" : "STORAGE"))
        viewFilename = (viewTargetType === "STORAGE") ? findFilenameForCid(viewCid) : ""
        viewTransferCount = rec.transferCount || 0
        viewTransferred = (rec.originalMinter && rec.originalMinter !== rec.owner) || viewTransferCount > 0
        viewIsYours = walletConnected && rec.owner === walletAddress
        viewLocalPath = ""

        activeTab = "viewer"
        logTerminal("ENTERED: " + key + " [" + viewTargetType + "]")

        if (rec.inGrace) {
            viewDownloadState = "unrouted"
            viewStatusMsg = "This namespace is in its 14-day renewal grace period. Only the owner can renew it before it auto-transfers to AUCTION."
            if (webViewObj) webViewObj.url = "about:blank"
            return
        }

        if (viewCid === "" || viewTargetType === "NONE") {
            viewDownloadState = "unrouted"
            viewStatusMsg = "This namespace is registered on FNS but has no routed target yet."
            if (webViewObj) webViewObj.url = "about:blank"
            return
        }

        if (viewTargetType === "WEB2") {
            viewDownloadState = "ready"
            viewStatusMsg = "Live Web2 target: " + viewCid
            if (!navigateBrowserTo(viewCid)) {
                viewStatusMsg = "Embedded engine unavailable (" + webEngineErr + ") — click EXTERNAL."
            }
            return
        }

        fetchRoutedContent()
    }

    function fetchRoutedContent() {
        if (!viewCid) return
        if (viewTargetType === "WEB2") {
            navigateBrowserTo(viewCid)
            return
        }

        var fallbackName = viewDomain.replace(/[^A-Za-z0-9._-]/g, "_") + ".html"
        var safeName = (viewFilename !== "" ? viewFilename : fallbackName).replace(/[^A-Za-z0-9._-]/g, "_")
        var destPath = "/tmp/logos_fns_" + safeName

        viewLocalPath = destPath
        viewDownloadState = "downloading"
        viewStatusMsg = "Fetching routed CID from Logos Storage..."
        if (webViewObj) webViewObj.url = "about:blank"

        var ok = false
        var lastErr = ""

        try {
            var raw6 = logos.callModule("storage_module", "downloadToUrl", [viewCid, destPath, false, 65536, false, false])
            var p6 = (typeof raw6 === "string") ? JSON.parse(raw6) : raw6
            if (p6 && p6.success) {
                ok = true
                logTerminal("STORAGE FETCH: Dispatched download -> " + destPath)
            } else {
                lastErr = (p6 && p6.error) ? String(p6.error) : String(raw6)
            }
        } catch (e6) {
            lastErr = String(e6)
        }

        if (!ok) {
            try {
                var raw4 = logos.callModule("storage_module", "downloadToUrl", [viewCid, destPath, false, 65536])
                var p4 = (typeof raw4 === "string") ? JSON.parse(raw4) : raw4
                if (p4 && p4.success) {
                    ok = true
                } else {
                    lastErr = (p4 && p4.error) ? String(p4.error) : String(raw4)
                }
            } catch (e4) {
                lastErr = String(e4)
            }
        }

        if (ok) {
            viewStatusMsg = "Loading " + (viewFilename || viewDomain) + " inside Basecamp Browser..."
            browserLoadTimer.restart()
        } else {
            viewDownloadState = "error"
            viewStatusMsg = "Storage download failed: " + lastErr
            logTerminal("STORAGE FETCH ERR: " + lastErr)
        }
    }

    function loadDownloadedIntoBrowser() {
        if (!viewLocalPath) return
        viewDownloadState = "ready"
        var fileUrl = "file://" + viewLocalPath
        if (navigateBrowserTo(fileUrl)) {
            viewStatusMsg = "Rendered live inside Basecamp from Logos Storage (" + (viewFilename || viewLocalPath) + ")"
        } else {
            viewStatusMsg = "Downloaded to " + viewLocalPath + " (Embedded engine error: " + webEngineErr + ")"
        }
    }

    function launchExternalFallback() {
        if (viewTargetType === "WEB2" && viewCid !== "") {
            Qt.openUrlExternally(viewCid)
            logTerminal("OPEN EXTERNALLY: " + viewCid)
        } else if (viewLocalPath !== "") {
            Qt.openUrlExternally("file://" + viewLocalPath)
            logTerminal("OPEN EXTERNALLY: file://" + viewLocalPath)
        }
    }

    // ═══ GLOBAL SEARCH ENGINE (UPPERCASE NAMES, ZERO RAW CIDS) ═══
    property string fnsPendingLookupName: ""
    property bool fnsPendingLookupGlobal: false

    Timer {
        id: fnsLiveLookupTimer
        interval: 350
        repeat: false
        onTriggered: {
            var target = fnsPendingLookupName
            var rerunGlobal = fnsPendingLookupGlobal
            if (!target || !fnsBridgeOnline || fnsRegistry[target]) return
            fnsHttpJson("GET", "/name/" + encodeURIComponent(target), null, function(ok, data) {
                if (!ok || !data || !data.success) return
                var hasRec = data.record && Object.keys(data.record).length > 0
                var hasAuc = data.auction && Object.keys(data.auction).length > 0
                if (!hasRec && !hasAuc) return
                logTerminal("ON-CHAIN FOUND: '" + target + "' synced from LEZ testnet.")
                var qs = (walletConnected && walletAddress) ? ("?wallet=" + encodeURIComponent(walletAddress)) : ""
                fnsHttpJson("GET", "/state" + qs, null, function(sok, sdata) {
                    if (!sok || !sdata) return
                    applyBridgeState(sdata, false)
                    if (rerunGlobal) executeGlobalSearch(false, true)
                })
            })
        }
    }

    function scheduleOnChainLookup(name, rerunGlobal, immediate) {
        if (!name || !fnsBridgeOnline || fnsRegistry[name]) return
        fnsPendingLookupName = name
        fnsPendingLookupGlobal = rerunGlobal
        fnsLiveLookupTimer.interval = immediate ? 10 : 350
        fnsLiveLookupTimer.restart()
    }

    function executeGlobalSearch(switchToPage, skipRemote) {
        var q = globalSearchField.text.trim().toUpperCase()
        lastGlobalQuery = q
        if (switchToPage) activeTab = "search"

        globalResultsModel.clear()
        var v = validateNamespace(q)
        globalExactStatus = v.state
        globalExactAvailable = (v.state === "available")

        var keys = Object.keys(fnsRegistry)
        var scored = []

        for (var i = 0; i < keys.length; i++) {
            var name = keys[i]
            var rec = fnsRegistry[name]
            var fname = (rec.targetType === "STORAGE") ? findFilenameForCid(rec.cid) : ""
            var sumTxt = rec.summary ? String(rec.summary) : ""
            var score = 0
            var matchType = ""

            if (q === "") {
                score = (name === "AUCTION") ? 90 : 50
                matchType = (name === "AUCTION") ? "SYSTEM APP" : "INDEXED"
            } else if (name === q) {
                score = 100
                matchType = "EXACT MATCH"
            } else if (name.indexOf(q) === 0) {
                score = 85
                matchType = "PREFIX MATCH"
            } else if (name.indexOf(q) !== -1 || q.indexOf(name) !== -1) {
                score = 70
                matchType = "SIMILAR NAME"
            } else if (fname.toUpperCase().indexOf(q) !== -1 || sumTxt.toUpperCase().indexOf(q) !== -1) {
                score = 60
                matchType = "CONTENT MATCH"
            } else if (q.length >= 3) {
                var dist = levenshtein(q, name)
                if (dist <= 2) {
                    score = 50 - dist
                    matchType = "SIMILAR"
                }
            }

            if (score > 0) {
                var isTransferred = (rec.originalMinter && rec.originalMinter !== rec.owner) || (rec.transferCount || 0) > 0
                scored.push({
                    score: score,
                    domain: name,
                    owner: rec.owner,
                    cid: rec.cid || "",
                    targetType: rec.targetType || "NONE",
                    filename: fname,
                    summary: sumTxt,
                    category: rec.category || "SITE",
                    transferred: isTransferred,
                    transferCount: rec.transferCount || 0,
                    isYours: walletConnected && rec.owner === walletAddress,
                    isPrimary: primaryNamesByWallet[rec.owner] === name,
                    matchType: matchType
                })
            }
        }

        scored.sort(function(a, b) {
            if (b.score !== a.score) return b.score - a.score
            return a.domain.localeCompare(b.domain)
        })

        for (var j = 0; j < scored.length; j++) {
            globalResultsModel.append(scored[j])
        }

        if (q !== "") {
            logTerminal("GLOBAL SEARCH: '" + q + "' returned " + scored.length + (scored.length === 1 ? " match." : " matches."))
            if (!skipRemote && q.indexOf(" ") === -1 && fnsBridgeOnline && !fnsRegistry[q]) {
                logTerminal("ON-CHAIN LOOKUP: Querying LEZ testnet for '" + q + "'...")
                scheduleOnChainLookup(q, true, true)
            }
        }
    }

    // ═══ [ 01 ] LIVE QUERY + MINT ═══
    function evaluateQuery() {
        var v = validateNamespace(mintNameField.text)
        queryName = v.canonical
        queryState = v.state
        queryError = v.error

        if (v.state === "minted") {
            var rec = fnsRegistry[v.canonical]
            queryOwner = rec.owner
            queryCid = rec.cid || ""
            queryTargetType = rec.targetType || "NONE"
            queryDurationMonths = rec.durationMonths || 12
            queryTransferCount = rec.transferCount || 0
            queryTransferred = (rec.originalMinter && rec.originalMinter !== rec.owner) || queryTransferCount > 0
        } else {
            queryOwner = ""
            queryCid = ""
            queryTargetType = "NONE"
            queryTransferred = false
            queryTransferCount = 0
            if (v.state === "available" && v.canonical !== "" && fnsBridgeOnline) {
                scheduleOnChainLookup(v.canonical, false, false)
            }
        }
    }

    function executeMint() {
        if (!walletConnected) {
            logTerminal("ERROR: Connect Basecamp Wallet first.")
            return
        }
        evaluateQuery()
        if (queryState !== "available") {
            logTerminal("ERROR: '" + queryName + "' cannot be minted (" + queryState.toUpperCase() + ").")
            return
        }

        var tCheck = classifyTarget(mintCidField.text)
        if (!tCheck.valid) {
            logTerminal("ERROR: " + tCheck.error)
            return
        }

        if (fnsBridgeOnline) {
            if (fnsTxBusy) { logTerminal("TX BUSY: Wait for current on-chain transaction to confirm."); return }
            var mintTargetName = queryName
            var mintMonths = selectedMintMonths
            fnsTxBusy = true
            logTerminal("TX PENDING: Minting '" + mintTargetName + "' (" + mintMonths + " MO) on LEZ contract...")
            fnsHttpJson("POST", "/mint", {
                wallet: walletAddress,
                name: mintTargetName,
                route_target: tCheck.normalized,
                description: "",
                aliases_csv: "",
                term_months: mintMonths
            }, function(ok, res) {
                fnsTxBusy = false
                if (!ok) {
                    logTerminal("ON-CHAIN MINT ERR: " + (res.error || JSON.stringify(res)))
                    return
                }
                logTerminal("ON-CHAIN MINTED: '" + mintTargetName + "' (" + mintMonths + " MO) | tx: " + String(res.tx_hash || "").substring(0, 18) + "...")
                mintCidField.text = ""
                fnsBridgeSync(true)
            })
            return
        }

        var expMs = addMonthsMs(Date.now(), selectedMintMonths)
        fnsRegistry[queryName] = {
            owner: walletAddress,
            originalMinter: walletAddress,
            transferCount: 0,
            cid: tCheck.normalized,
            targetType: tCheck.type,
            durationMonths: selectedMintMonths,
            expiresAtMs: expMs,
            inGrace: false,
            summary: "",
            category: "SITE",
            aliases: ({})
        }

        logTerminal("MINTED: '" + queryName + "' (" + selectedMintMonths + " MO · " + mintFeeForMonths(selectedMintMonths) + " · EXP " + formatDateMs(expMs) + ")")
        mintCidField.text = ""
        refreshAll()
        evaluateQuery()
    }

    // ═══ [ 02 ] MANAGE, LIFECYCLE, ALIASES & ASSIGN ═══
    function closeEditor() {
        editMode = "idle"
        editingOriginalName = ""
        editingExpiresLabel = ""
        editingInGrace = false
        editingIsPrimary = false
        assignPendingCid = ""
        assignPendingFilename = ""
        editCidField.text = ""
        editSummaryField.text = ""
        editTransferField.text = ""
        editReleaseBidField.text = "20"
        aliasWalletField.text = ""
        aliasChatField.text = ""
        aliasMailField.text = ""
        customAliasKeyField.text = ""
        customAliasValField.text = ""
        editAliasesModel.clear()
    }

    function syncEditAliasesModel(rec) {
        editAliasesModel.clear()
        if (!rec || !rec.aliases) return
        var keys = Object.keys(rec.aliases)
        keys.sort()
        for (var i = 0; i < keys.length; i++) {
            var k = keys[i]
            var val = rec.aliases[k]
            if (val && String(val).trim() !== "") {
                editAliasesModel.append({ aliasKey: k, aliasVal: String(val) })
            }
        }
    }

    function openManage(domain) {
        var key = domain.trim().toUpperCase()
        var rec = fnsRegistry[key]
        if (!rec) return
        if (rec.targetType === "SYSTEM") {
            activeTab = "auction"
            logTerminal("'" + key + "' is a Genesis System App — opened AUCTION.")
            return
        }
        activeTab = "terminal"
        editMode = "manage"
        editingOriginalName = key
        editingExpiresLabel = formatDateMs(rec.expiresAtMs)
        editingInGrace = !!rec.inGrace
        editingIsPrimary = (walletConnected && primaryNamesByWallet[walletAddress] === key)
        editingCategory = rec.category || "SITE"
        editCidField.text = rec.cid || ""
        editSummaryField.text = rec.summary || ""
        editTransferField.text = ""
        editReleaseBidField.text = "20"

        var al = rec.aliases || ({})
        aliasWalletField.text = al["wallet"] || ""
        aliasChatField.text = al["chat"] || ""
        aliasMailField.text = al["mail"] || ""
        customAliasKeyField.text = ""
        customAliasValField.text = ""
        syncEditAliasesModel(rec)
        logTerminal("Loaded '" + key + "' into [ 02 ] LIFECYCLE & ROUTING.")
    }

    function openAssignFromStorage(cid, filename) {
        activeTab = "terminal"
        editMode = "assign"
        assignPendingCid = cid
        assignPendingFilename = filename
        unroutedNamesList = collectUnroutedOwnedNames()
        if (assignNameCombo && unroutedNamesList.length > 0) {
            assignNameCombo.currentIndex = 0
        }
        if (!walletConnected) {
            logTerminal("ROUTE: Connect wallet first to route '" + filename + "'.")
        } else if (unroutedNamesList.length === 0) {
            logTerminal("ROUTE: No unrouted names available. Mint a name first to route '" + filename + "'.")
        } else {
            logTerminal("Loaded '" + filename + "' into [ 02 ]. Select an unrouted name to bind CID.")
        }
    }

    function confirmAssignRoute() {
        if (!walletConnected || editMode !== "assign" || unroutedNamesList.length === 0) return
        var selectedName = assignNameCombo.currentText
        if (!selectedName || !fnsRegistry[selectedName]) return

        if (fnsBridgeOnline) {
            if (fnsTxBusy) { logTerminal("TX BUSY: Wait for current transaction."); return }
            var existingRec = fnsRegistry[selectedName]
            var pendingCidCopy = assignPendingCid
            var pendingFnameCopy = assignPendingFilename
            fnsTxBusy = true
            logTerminal("TX PENDING: Binding Storage CID to '" + selectedName + "' on-chain...")
            fnsHttpJson("POST", "/update-route", {
                wallet: walletAddress,
                name: selectedName,
                route_target: pendingCidCopy,
                description: existingRec.summary || "",
                aliases_csv: aliasesObjToCsv(existingRec.aliases)
            }, function(ok, res) {
                fnsTxBusy = false
                if (!ok) { logTerminal("ON-CHAIN ROUTE ERR: " + (res.error || JSON.stringify(res))); return }
                logTerminal("ON-CHAIN ROUTED: '" + selectedName + "' -> " + pendingFnameCopy + " | tx: " + String(res.tx_hash || "").substring(0, 18) + "...")
                closeEditor()
                fnsBridgeSync(true)
            })
            return
        }

        fnsRegistry[selectedName].cid = assignPendingCid
        fnsRegistry[selectedName].targetType = "STORAGE"
        logTerminal("ROUTED: '" + selectedName + "' -> " + assignPendingFilename + " [LOGOS STORAGE]")
        closeEditor()
        refreshAll()
        evaluateQuery()
    }

    function sendPendingCidToMint() {
        var pending = assignPendingCid
        var fname = assignPendingFilename
        closeEditor()
        mintCidField.text = pending
        mintNameField.forceActiveFocus()
        logTerminal("Moved '" + fname + "' CID to [ 01 ] MINT. Type a new name to mint & route.")
    }

    function saveManageChanges() {
        if (!walletConnected || editMode !== "manage" || !editingOriginalName) return
        var key = editingOriginalName
        var rec = fnsRegistry[key]
        if (!rec) return

        var tCheck = classifyTarget(editCidField.text)
        if (!tCheck.valid) {
            logTerminal("ERROR: " + tCheck.error)
            return
        }

        var sumTxt = editSummaryField.text.trim()
        if (sumTxt.length > 120) sumTxt = sumTxt.substring(0, 120)

        localCategoriesByName[key] = editingCategory
        if (fnsBridgeOnline) {
            if (fnsTxBusy) { logTerminal("TX BUSY: Wait for current transaction."); return }
            fnsTxBusy = true
            logTerminal("TX PENDING: Saving route & description for '" + key + "' on-chain...")
            fnsHttpJson("POST", "/update-route", {
                wallet: walletAddress,
                name: key,
                route_target: tCheck.normalized,
                description: sumTxt,
                aliases_csv: aliasesObjToCsv(rec.aliases)
            }, function(ok, res) {
                fnsTxBusy = false
                if (!ok) { logTerminal("ON-CHAIN UPDATE ERR: " + (res.error || JSON.stringify(res))); return }
                logTerminal("ON-CHAIN UPDATED: '" + key + "' | tx: " + String(res.tx_hash || "").substring(0, 18) + "...")
                fnsBridgeSync(true)
            })
            return
        }

        rec.cid = tCheck.normalized
        rec.targetType = tCheck.type
        rec.summary = sumTxt
        rec.category = editingCategory
        logTerminal("UPDATED: Routing & metadata saved for '" + key + "' [" + (tCheck.type === "NONE" ? "UNROUTED" : tCheck.type) + " · " + editingCategory + "]")
        refreshAll()
        evaluateQuery()
    }

    function togglePrimaryIdentity() {
        if (!walletConnected || editMode !== "manage" || !editingOriginalName) return
        var key = editingOriginalName
        var clearing = (primaryNamesByWallet[walletAddress] === key)
        if (fnsBridgeOnline) {
            if (fnsTxBusy) { logTerminal("TX BUSY: Wait for current transaction."); return }
            fnsTxBusy = true
            logTerminal("TX PENDING: " + (clearing ? "Clearing Primary ID..." : ("Setting Primary ID -> " + key + "...")))
            fnsHttpJson("POST", "/primary-id", {
                wallet: walletAddress,
                name: clearing ? "" : key
            }, function(ok, res) {
                fnsTxBusy = false
                if (!ok) { logTerminal("ON-CHAIN PRIMARY ID ERR: " + (res.error || JSON.stringify(res))); return }
                logTerminal("ON-CHAIN PRIMARY ID " + (clearing ? "CLEARED" : ("SET -> " + key)) + " | tx: " + String(res.tx_hash || "").substring(0, 18) + "...")
                fnsBridgeSync(true)
            })
            return
        }
        if (clearing) {
            delete primaryNamesByWallet[walletAddress]
            editingIsPrimary = false
            logTerminal("PRIMARY ID CLEARED: Wallet will display raw LEZ address across Basecamp apps.")
        } else {
            primaryNamesByWallet[walletAddress] = key
            editingIsPrimary = true
            logTerminal("PRIMARY ID SET: Reverse resolution now maps your wallet -> " + key)
        }
        refreshAll()
    }

    function saveBasecampAliases() {
        if (!walletConnected || editMode !== "manage" || !editingOriginalName) return
        var key = editingOriginalName
        var rec = fnsRegistry[key]
        if (!rec) return
        if (!rec.aliases) rec.aliases = ({})

        var wVal = aliasWalletField.text.trim()
        var cVal = aliasChatField.text.trim()
        var mVal = aliasMailField.text.trim()

        if (wVal !== "") rec.aliases["wallet"] = wVal; else delete rec.aliases["wallet"]
        if (cVal !== "") rec.aliases["chat"] = cVal; else delete rec.aliases["chat"]
        if (mVal !== "") rec.aliases["mail"] = mVal; else delete rec.aliases["mail"]

        var customK = customAliasKeyField.text.trim().toLowerCase().replace(/[^a-z0-9._-]/g, "")
        var customV = customAliasValField.text.trim()
        if (customK !== "" && customV !== "") {
            rec.aliases[customK] = customV
            customAliasKeyField.text = ""
            customAliasValField.text = ""
        }

        syncEditAliasesModel(rec)
        if (fnsBridgeOnline) {
            if (fnsTxBusy) { logTerminal("TX BUSY: Wait for current transaction."); return }
            fnsTxBusy = true
            logTerminal("TX PENDING: Saving Basecamp aliases for '" + key + "' on-chain...")
            fnsHttpJson("POST", "/update-route", {
                wallet: walletAddress,
                name: key,
                route_target: rec.cid || "",
                description: rec.summary || "",
                aliases_csv: aliasesObjToCsv(rec.aliases)
            }, function(ok, res) {
                fnsTxBusy = false
                if (!ok) { logTerminal("ON-CHAIN ALIAS ERR: " + (res.error || JSON.stringify(res))); return }
                logTerminal("ON-CHAIN ALIASES SAVED for " + key + " | tx: " + String(res.tx_hash || "").substring(0, 18) + "...")
                fnsBridgeSync(true)
            })
            return
        }
        logTerminal("ALIASES SAVED for " + key + " (" + countAliases(rec.aliases) + " Basecamp app records active).")
        refreshAll()
    }

    function removeAliasKey(aKey) {
        if (!walletConnected || editMode !== "manage" || !editingOriginalName) return
        var key = editingOriginalName
        var rec = fnsRegistry[key]
        if (!rec || !rec.aliases) return
        delete rec.aliases[aKey]
        if (aKey === "wallet") aliasWalletField.text = ""
        if (aKey === "chat") aliasChatField.text = ""
        if (aKey === "mail") aliasMailField.text = ""
        syncEditAliasesModel(rec)
        if (fnsBridgeOnline) {
            if (fnsTxBusy) { logTerminal("TX BUSY: Wait for current transaction."); return }
            fnsTxBusy = true
            logTerminal("TX PENDING: Removing alias '" + aKey + "' on-chain...")
            fnsHttpJson("POST", "/update-route", {
                wallet: walletAddress,
                name: key,
                route_target: rec.cid || "",
                description: rec.summary || "",
                aliases_csv: aliasesObjToCsv(rec.aliases)
            }, function(ok, res) {
                fnsTxBusy = false
                if (!ok) { logTerminal("ON-CHAIN ALIAS ERR: " + (res.error || JSON.stringify(res))); return }
                logTerminal("ON-CHAIN ALIAS REMOVED: '" + aKey + "' | tx: " + String(res.tx_hash || "").substring(0, 18) + "...")
                fnsBridgeSync(true)
            })
            return
        }
        logTerminal("ALIAS REMOVED: '" + aKey + "' cleared from " + key)
        refreshAll()
    }

    function renewManagedNamespace(months) {
        if (!walletConnected || editMode !== "manage" || !editingOriginalName) return
        var key = editingOriginalName
        var rec = fnsRegistry[key]
        if (!rec) return

        if (fnsBridgeOnline) {
            if (fnsTxBusy) { logTerminal("TX BUSY: Wait for current transaction."); return }
            fnsTxBusy = true
            logTerminal("TX PENDING: Renewing '" + key + "' +" + months + " MO on-chain...")
            fnsHttpJson("POST", "/renew", {
                wallet: walletAddress,
                name: key,
                term_months: months
            }, function(ok, res) {
                fnsTxBusy = false
                if (!ok) { logTerminal("ON-CHAIN RENEW ERR: " + (res.error || JSON.stringify(res))); return }
                logTerminal("ON-CHAIN RENEWED: '" + key + "' +" + months + " MO | tx: " + String(res.tx_hash || "").substring(0, 18) + "...")
                fnsBridgeSync(true)
            })
            return
        }

        rec.expiresAtMs = addMonthsMs(rec.expiresAtMs, months)
        rec.durationMonths = (rec.durationMonths || 0) + months
        rec.inGrace = false
        editingExpiresLabel = formatDateMs(rec.expiresAtMs)
        editingInGrace = false
        logTerminal("RENEWED: " + key + " extended +" + months + " MO (" + mintFeeForMonths(months) + ") — New Expiry: " + editingExpiresLabel)
        refreshAll()
        evaluateQuery()
    }

    function transferManagedNamespace() {
        if (!walletConnected || editMode !== "manage" || !editingOriginalName) return
        var targetAddr = editTransferField.text.trim()
        if (targetAddr.length < 8) {
            logTerminal("TRANSFER ERR: Enter a valid recipient LEZ wallet address (min 8 chars).")
            return
        }
        if (targetAddr === walletAddress) {
            logTerminal("TRANSFER ERR: Recipient address is already your connected wallet.")
            return
        }

        var key = editingOriginalName
        var rec = fnsRegistry[key]
        if (!rec) return

        if (fnsBridgeOnline) {
            if (fnsTxBusy) { logTerminal("TX BUSY: Wait for current transaction."); return }
            fnsTxBusy = true
            logTerminal("TX PENDING: Transferring '" + key + "' -> " + targetAddr + " on-chain...")
            fnsHttpJson("POST", "/transfer", {
                wallet: walletAddress,
                name: key,
                new_owner: targetAddr
            }, function(ok, res) {
                fnsTxBusy = false
                if (!ok) { logTerminal("ON-CHAIN TRANSFER ERR: " + (res.error || JSON.stringify(res))); return }
                logTerminal("ON-CHAIN TRANSFERRED: '" + key + "' -> " + targetAddr + " | tx: " + String(res.tx_hash || "").substring(0, 18) + "...")
                closeEditor()
                fnsBridgeSync(true)
            })
            return
        }

        if (primaryNamesByWallet[walletAddress] === key) {
            delete primaryNamesByWallet[walletAddress]
        }

        rec.owner = targetAddr
        rec.transferCount = (rec.transferCount || 0) + 1
        logTerminal("TRANSFERRED: " + key + " -> " + targetAddr + " (Transfer #" + rec.transferCount + " · Badge flipped to TRANSFERRED).")
        closeEditor()
        refreshAll()
        evaluateQuery()
    }

    function releaseManagedToAuction() {
        if (!walletConnected || editMode !== "manage" || !editingOriginalName) return
        var used = monthlyReleasesByWallet[walletAddress] || 0
        if (used >= 3) {
            logTerminal("RELEASE BLOCKED: Monthly voluntary auction limit reached (3 / 3 used this month).")
            return
        }

        var startBid = parseInt(editReleaseBidField.text.trim(), 10)
        if (isNaN(startBid) || startBid < 20) {
            logTerminal("RELEASE ERR: Voluntary auction starting bid must be at least 20 LEZ (protects 15 LEZ treasury floor).")
            return
        }

        var key = editingOriginalName
        var rec = fnsRegistry[key]
        if (!rec) return

        if (fnsBridgeOnline) {
            if (fnsTxBusy) { logTerminal("TX BUSY: Wait for current transaction."); return }
            fnsTxBusy = true
            logTerminal("TX PENDING: Releasing '" + key + "' to on-chain auction (Reserve: " + startBid + " LEZ)...")
            fnsHttpJson("POST", "/release-auction", {
                wallet: walletAddress,
                name: key,
                reserve_price: startBid
            }, function(ok, res) {
                fnsTxBusy = false
                if (!ok) { logTerminal("ON-CHAIN RELEASE ERR: " + (res.error || JSON.stringify(res))); return }
                logTerminal("ON-CHAIN RELEASED TO AUCTION: '" + key + "' (Reserve: " + startBid + " LEZ) | tx: " + String(res.tx_hash || "").substring(0, 18) + "...")
                closeEditor()
                activeTab = "auction"
                fnsBridgeSync(true)
            })
            return
        }

        if (primaryNamesByWallet[walletAddress] === key) {
            delete primaryNamesByWallet[walletAddress]
        }

        auctionsMap[key] = {
            domain: key,
            kind: "VOLUNTARY",
            startBid: startBid,
            currentBid: startBid,
            bidCount: 0,
            highestBidder: "",
            seller: walletAddress,
            originalMinter: rec.originalMinter || walletAddress,
            transferCount: rec.transferCount || 0,
            timeLeft: "15m 00s (TESTNET)"
        }

        delete fnsRegistry[key]
        monthlyReleasesByWallet[walletAddress] = used + 1

        logTerminal("RELEASED TO AUCTION: " + key + " listed at " + startBid + " LEZ (" + (used + 1) + "/3 monthly cap). Seller receives bid minus max(10%, 15 LEZ).")
        closeEditor()
        refreshAll()
        evaluateQuery()
        activeTab = "auction"
    }

    function simulateGracePeriod() {
        if (!walletConnected || editMode !== "manage" || !editingOriginalName) return
        var key = editingOriginalName
        var rec = fnsRegistry[key]
        if (!rec) return

        rec.inGrace = true
        rec.expiresAtMs = Date.now() - (24 * 60 * 60 * 1000)
        editingInGrace = true
        editingExpiresLabel = formatDateMs(rec.expiresAtMs)
        logTerminal("TESTNET SIM: " + key + " entered 14-DAY GRACE PERIOD (paused for public; only owner can renew).")
        refreshAll()
    }

    function simulateExpireToAuction() {
        if (!walletConnected || editMode !== "manage" || !editingOriginalName) return
        var key = editingOriginalName
        var rec = fnsRegistry[key]
        if (!rec) return

        if (primaryNamesByWallet[walletAddress] === key) {
            delete primaryNamesByWallet[walletAddress]
        }

        auctionsMap[key] = {
            domain: key,
            kind: "EXPIRED",
            startBid: 10,
            currentBid: 10,
            bidCount: 0,
            highestBidder: "",
            seller: "FNS_AUCTION_CONTRACT",
            originalMinter: rec.originalMinter || rec.owner,
            transferCount: rec.transferCount || 0,
            timeLeft: "15m 00s (TESTNET)"
        }

        delete fnsRegistry[key]
        logTerminal("EXPIRED -> CONTRACT AUCTION: " + key + " transferred permanently to FNS_AUCTION_CONTRACT (Start: 10 LEZ · Cannot be freshly re-minted).")
        closeEditor()
        refreshAll()
        evaluateQuery()
        activeTab = "auction"
    }

    // ═══ AUCTION HOUSE ENGINE (AUCTION) ═══
    function allOneCharCatalog() {
        var chars = "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789"
        var out = []
        for (var i = 0; i < chars.length; i++) {
            var ch = chars.charAt(i)
            if (!reservedNames[ch]) out.push(ch)
        }
        return out
    }

    function featuredTwoCharCatalog() {
        return ["AA", "A.A", "A-A", "AI", "OS", "UI", "X9", "00", "99"]
    }

    function appendAuctionCard(auc) {
        var minNext = calcMinNextBid(auc.currentBid, auc.bidCount, auc.startBid)
        var tCut = (auc.kind === "VOLUNTARY") ? calcTreasuryCut(auc.currentBid) : auc.currentBid
        var sNet = (auc.kind === "VOLUNTARY") ? Math.max(0, auc.currentBid - tCut) : 0

        auctionListModel.append({
            domain: auc.domain,
            kind: auc.kind,
            startBid: auc.startBid,
            currentBid: auc.currentBid,
            minNextBid: minNext,
            highestBidder: auc.highestBidder || "",
            isLeading: walletConnected && auc.highestBidder === walletAddress,
            seller: auc.seller || "FNS_AUCTION_CONTRACT",
            sellerNet: sNet,
            treasuryCut: tCut,
            bidCount: auc.bidCount || 0,
            timeLeft: auc.timeLeft || "OPEN FOR 1ST BID"
        })
    }

    function placeAuctionBid(domain, rawBidText) {
        if (!walletConnected) {
            logTerminal("BID ERR: Connect Basecamp Wallet first.")
            return
        }
        var key = domain.trim().toUpperCase()
        var bidAmt = parseInt(String(rawBidText).trim(), 10)
        var auc = auctionsMap[key]

        if (fnsBridgeOnline) {
            if (isNaN(bidAmt) || bidAmt <= 0) {
                logTerminal("BID ERR: Enter a valid numeric LEZ bid amount.")
                return
            }
            if (fnsTxBusy) { logTerminal("TX BUSY: Wait for current transaction."); return }
            fnsTxBusy = true
            logTerminal("TX PENDING: Placing " + bidAmt + " LEZ on-chain bid for '" + key + "'...")
            fnsHttpJson("POST", "/bid", {
                wallet: walletAddress,
                name: key,
                bid_amount: bidAmt
            }, function(ok, res) {
                fnsTxBusy = false
                if (!ok) { logTerminal("ON-CHAIN BID ERR: " + (res.error || JSON.stringify(res))); return }
                logTerminal("ON-CHAIN BID ACCEPTED: " + bidAmt + " LEZ on '" + key + "' | tx: " + String(res.tx_hash || "").substring(0, 18) + "...")
                fnsBridgeSync(true)
            })
            return
        }

        if (!auc) {
            var v = validateNamespace(key)
            if (v.state !== "auction") {
                logTerminal("BID REJECTED: '" + key + "' is not eligible for opening auction (" + v.state.toUpperCase() + ").")
                return
            }
            var alnumLen = key.replace(/[.\-]/g, "").length
            var startBid = (alnumLen === 1) ? 50 : 25
            var kindTag = (alnumLen === 1) ? "1-CHAR" : "2-CHAR"

            if (isNaN(bidAmt) || bidAmt < startBid) {
                logTerminal("BID REJECTED: Minimum opening bid for " + key + " is " + startBid + " LEZ.")
                return
            }

            auctionsMap[key] = {
                domain: key,
                kind: kindTag,
                startBid: startBid,
                currentBid: bidAmt,
                bidCount: 1,
                highestBidder: walletAddress,
                seller: "FNS_AUCTION_CONTRACT",
                originalMinter: "",
                transferCount: 0,
                timeLeft: "15m 00s (TESTNET)"
            }
            logTerminal("AUCTION LIVE & BID ACCEPTED: " + bidAmt + " LEZ on " + key + " [" + kindTag + "] (Bid #1).")
            refreshAll()
            evaluateQuery()
            return
        }

        var minReq = calcMinNextBid(auc.currentBid, auc.bidCount, auc.startBid)
        if (isNaN(bidAmt) || bidAmt < minReq) {
            logTerminal("BID REJECTED: Minimum bid for " + key + " is " + minReq + " LEZ (+10% / +2 LEZ rule).")
            return
        }

        var prevBidder = auc.highestBidder
        var prevBid = auc.currentBid

        auc.currentBid = bidAmt
        auc.highestBidder = walletAddress
        auc.bidCount = (auc.bidCount || 0) + 1
        auc.timeLeft = "15m 00s (+5m ANTI-SNIPE)"

        if (prevBidder !== "" && prevBidder !== walletAddress) {
            logTerminal("AUTO-REFUND: Returned " + prevBid + " LEZ to previous bidder " + prevBidder.substring(0, 12) + "...")
        }
        logTerminal("BID ACCEPTED: " + bidAmt + " LEZ on " + key + " (Bid #" + auc.bidCount + ").")
        refreshAll()
    }

    function settleAuctionWin(domain) {
        if (!walletConnected) {
            logTerminal("SETTLE ERR: Connect Basecamp Wallet first.")
            return
        }
        var auc = auctionsMap[domain]
        if (!auc) return

        if (fnsBridgeOnline) {
            if (fnsTxBusy) { logTerminal("TX BUSY: Wait for current transaction."); return }
            fnsTxBusy = true
            logTerminal("TX PENDING: Settling on-chain auction for '" + domain + "'...")
            fnsHttpJson("POST", "/settle", {
                wallet: walletAddress,
                name: domain
            }, function(ok, res) {
                fnsTxBusy = false
                if (!ok) { logTerminal("ON-CHAIN SETTLE ERR: " + (res.error || JSON.stringify(res))); return }
                logTerminal("ON-CHAIN AUCTION SETTLED: '" + domain + "' | tx: " + String(res.tx_hash || "").substring(0, 18) + "...")
                fnsBridgeSync(true)
            })
            return
        }
        if (auc.bidCount <= 0 || !auc.highestBidder) {
            logTerminal("SETTLE ERR: Place a bid on " + domain + " before settling.")
            return
        }

        var winner = auc.highestBidder
        var winBid = auc.currentBid
        var treasuryCut = (auc.kind === "VOLUNTARY") ? calcTreasuryCut(winBid) : winBid
        var sellerNet = (auc.kind === "VOLUNTARY") ? Math.max(0, winBid - treasuryCut) : 0
        var expMs = addMonthsMs(Date.now(), 12)

        var origMinter = (auc.originalMinter && auc.originalMinter !== "") ? auc.originalMinter : winner
        var tCount = (auc.originalMinter && auc.originalMinter !== "" && auc.originalMinter !== winner)
                     ? ((auc.transferCount || 0) + 1)
                     : (auc.transferCount || 0)

        fnsRegistry[domain] = {
            owner: winner,
            originalMinter: origMinter,
            transferCount: tCount,
            cid: "",
            targetType: "NONE",
            durationMonths: 12,
            expiresAtMs: expMs,
            inGrace: false,
            summary: "",
            category: "SITE",
            aliases: ({})
        }

        delete auctionsMap[domain]

        if (auc.kind === "VOLUNTARY") {
            logTerminal("AUCTION SETTLED: " + domain + " won for " + winBid + " LEZ (12 MO included). Seller Payout: " + sellerNet + " LEZ | Treasury Fee: " + treasuryCut + " LEZ.")
        } else {
            logTerminal("AUCTION SETTLED: " + domain + " claimed for " + winBid + " LEZ (12 MO registration included, EXP " + formatDateMs(expMs) + ").")
        }

        refreshAll()
        evaluateQuery()
    }

    function refreshAuctionList() {
        auctionListModel.clear()
        auctionSearchNotice = ""
        var q = auctionSearchQuery.trim().toUpperCase()
        var liveKeys = Object.keys(auctionsMap)
        liveKeys.sort()
        activeAuctionCount = liveKeys.length

        var seen = ({})

        function allowTab(kind, isLive) {
            if (q !== "") return true
            if (auctionFilter === "ALL") return true
            if (auctionFilter === "LIVE") return isLive
            if (auctionFilter === "ONECHAR") return kind === "1-CHAR"
            if (auctionFilter === "TWOCHAR") return kind === "2-CHAR"
            if (auctionFilter === "EXPIRED") return kind === "EXPIRED"
            if (auctionFilter === "VOLUNTARY") return kind === "VOLUNTARY"
            return true
        }

        // 1. Live active auctions (active bids, expired drops, voluntary releases)
        for (var i = 0; i < liveKeys.length; i++) {
            var k = liveKeys[i]
            var auc = auctionsMap[k]
            if (q !== "" && k.indexOf(q) === -1) continue
            if (!allowTab(auc.kind, true)) continue
            appendAuctionCard(auc)
            seen[k] = true
        }

        // 2. Exact dynamic lookup when searching any unclaimed 1-char or 2-char name (e.g. X, Z, ZZ, B.B, C-1)
        if (q !== "" && !seen[q]) {
            var v = validateNamespace(q)
            if (v.state === "auction") {
                var aLen = v.canonical.replace(/[.\-]/g, "").length
                var sBid = (aLen === 1) ? 50 : 25
                appendAuctionCard({
                    domain: v.canonical,
                    kind: (aLen === 1) ? "1-CHAR" : "2-CHAR",
                    startBid: sBid,
                    currentBid: sBid,
                    bidCount: 0,
                    highestBidder: "",
                    seller: "FNS_AUCTION_CONTRACT",
                    timeLeft: "OPEN FOR 1ST BID"
                })
                seen[v.canonical] = true
            } else if (v.state === "reserved") {
                auctionSearchNotice = "'" + v.canonical + "' is a RESERVED system namespace (not available for auction)."
            } else if (v.state === "minted") {
                auctionSearchNotice = "'" + v.canonical + "' is already owned (not currently in auction)."
            } else if (v.state === "available") {
                auctionSearchNotice = "'" + v.canonical + "' is a 3+ char name — mint it directly in [ TERMINAL ]."
            } else if (v.state === "invalid") {
                auctionSearchNotice = "INVALID NAME: " + v.error
            }
        }

        // 3. Full unclaimed 1-char catalog (all 34 unreserved A-Z, 0-9)
        if (allowTab("1-CHAR", false)) {
            var ones = allOneCharCatalog()
            for (var c = 0; c < ones.length; c++) {
                var ch = ones[c]
                if (seen[ch] || fnsRegistry[ch]) continue
                if (q !== "" && ch.indexOf(q) === -1) continue
                appendAuctionCard({
                    domain: ch,
                    kind: "1-CHAR",
                    startBid: 50,
                    currentBid: 50,
                    bidCount: 0,
                    highestBidder: "",
                    seller: "FNS_AUCTION_CONTRACT",
                    timeLeft: "OPEN FOR 1ST BID"
                })
                seen[ch] = true
            }
        }

        // 4. Featured unclaimed 2-char catalog (shown in 2-CHAR tab or matching search)
        if (auctionFilter === "TWOCHAR" || q !== "") {
            var twos = featuredTwoCharCatalog()
            for (var t = 0; t < twos.length; t++) {
                var tw = twos[t]
                if (seen[tw] || fnsRegistry[tw] || reservedNames[tw]) continue
                if (q !== "" && tw.indexOf(q) === -1) continue
                appendAuctionCard({
                    domain: tw,
                    kind: "2-CHAR",
                    startBid: 25,
                    currentBid: 25,
                    bidCount: 0,
                    highestBidder: "",
                    seller: "FNS_AUCTION_CONTRACT",
                    timeLeft: "OPEN FOR 1ST BID"
                })
                seen[tw] = true
            }
        }
    }

    // ═══ REFRESH MODELS & TELEMETRY ═══
    function refreshAll() {
        currentPrimaryName = walletConnected ? (primaryNamesByWallet[walletAddress] || "") : ""
        currentWalletMonthlyReleases = walletConnected ? (monthlyReleasesByWallet[walletAddress] || 0) : 0

        portfolioModel.clear()
        var keys = Object.keys(fnsRegistry)
        globalRegistryCount = keys.length

        var own = 0
        var rtd = 0
        for (var i = 0; i < keys.length; i++) {
            var k = keys[i]
            var rec = fnsRegistry[k]
            if (walletConnected && rec.owner === walletAddress) {
                own++
                var hasTarget = rec.cid && rec.cid.trim() !== ""
                if (hasTarget) rtd++

                portfolioModel.append({
                    domain: k,
                    cid: rec.cid || "",
                    targetType: rec.targetType || "NONE",
                    durationMonths: rec.durationMonths || 12,
                    expiresLabel: formatDateMs(rec.expiresAtMs),
                    inGrace: !!rec.inGrace,
                    isPrimary: currentPrimaryName === k,
                    aliasCount: countAliases(rec.aliases),
                    filename: (rec.targetType === "STORAGE") ? findFilenameForCid(rec.cid) : "",
                    transferred: (rec.originalMinter && rec.originalMinter !== rec.owner) || (rec.transferCount || 0) > 0,
                    category: rec.category || "SITE"
                })
            }
        }
        ownedCount = own
        routedCount = rtd

        unroutedStorageModel.clear()
        var unroutedTotal = 0
        for (var j = 0; j < rawStorageItems.length; j++) {
            var f = rawStorageItems[j]
            if (!isCidRouted(f.cid)) {
                unroutedTotal++
                unroutedStorageModel.append({
                    filename: f.filename,
                    cid: f.cid,
                    meta: f.meta
                })
            }
        }
        unroutedStorageCount = unroutedTotal

        if (editMode === "assign") {
            unroutedNamesList = collectUnroutedOwnedNames()
        }

        refreshAuctionList()

        if (activeTab === "search") {
            executeGlobalSearch(false)
        }
    }

    // ═══ LIVE LOGOS STORAGE BRIDGE ═══
    function syncStorage() {
        try {
            var raw = logos.callModule("storage_module", "manifests", [])
            var parsed = (typeof raw === "string") ? JSON.parse(raw) : raw
            if (!parsed || !parsed.success || !parsed.value) {
                logTerminal("STORAGE: Sync returned no manifests.")
                return
            }

            var list = []
            var items = parsed.value
            for (var i = 0; i < items.length; i++) {
                var f = items[i]
                list.push({
                    filename: f.filename ? f.filename : "Untitled",
                    cid: f.cid ? f.cid : "",
                    meta: (f.mimetype ? f.mimetype : "file") + " | " + formatBytes(f.datasetSize)
                })
            }
            rawStorageItems = list
            refreshAll()
            refreshLezTelemetry()
            logTerminal("STORAGE: Synced " + items.length + (items.length === 1 ? " live CID." : " live CIDs."))
        } catch (e) {
            logTerminal("STORAGE ERR: " + String(e))
        }
    }

    Component.onCompleted: {
        seedGenesisState()
        syncStorage()
        refreshAll()
        executeGlobalSearch(false)
        fnsBridgeSync(true)
    }

    // ═══ MAIN SHELL ═══
    ColumnLayout {
        anchors.fill: parent
        spacing: 0

        // 1. TOP HEADER BAR
        Rectangle {
            Layout.fillWidth: true
            height: 73
            color: panelBg
            border.color: borderColor
            border.width: 1

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 24
                anchors.rightMargin: 24
                spacing: 10

                ColumnLayout {
                    spacing: 1
                    Text {
                        text: "LOGOS FNS"
                        color: accentMain
                        font.family: "monospace"
                        font.pixelSize: 21
                        font.bold: true
                        font.letterSpacing: 3
                    }
                    Text {
                        text: "BY BOM PROTOCOL"
                        color: accentMuted
                        font.family: "monospace"
                        font.pixelSize: 11
                        font.bold: true
                        font.letterSpacing: 2
                    }
                }

                // Page Switcher Tabs
                RowLayout {
                    Layout.leftMargin: 12
                    spacing: 6

                    Button {
                        text: "[ TERMINAL ]"
                        onClicked: activeTab = "terminal"
                        contentItem: Text {
                            text: parent.text
                            color: activeTab === "terminal" ? bgDark : accentMain
                            font.family: "monospace"
                            font.pixelSize: 12
                            font.bold: true
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                        }
                        background: Rectangle {
                            implicitWidth: 125
                            implicitHeight: 38
                            color: activeTab === "terminal" ? accentMain : (parent.hovered ? dividerColor : "transparent")
                            border.color: activeTab === "terminal" ? accentMain : borderColor
                            border.width: 1
                        }
                    }

                    Button {
                        text: "[ GLOBAL SEARCH ]"
                        onClicked: executeGlobalSearch(true)
                        contentItem: Text {
                            text: parent.text
                            color: (activeTab === "search" || activeTab === "viewer") ? bgDark : accentMain
                            font.family: "monospace"
                            font.pixelSize: 12
                            font.bold: true
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                        }
                        background: Rectangle {
                            implicitWidth: 163
                            implicitHeight: 38
                            color: (activeTab === "search" || activeTab === "viewer") ? accentMain : (parent.hovered ? dividerColor : "transparent")
                            border.color: (activeTab === "search" || activeTab === "viewer") ? accentMain : borderColor
                            border.width: 1
                        }
                    }

                    Button {
                        text: activeAuctionCount > 0 ? ("[ AUCTION (" + activeAuctionCount + ") ]") : "[ AUCTION ]"
                        onClicked: {
                            activeTab = "auction"
                            refreshAuctionList()
                        }
                        contentItem: Text {
                            text: parent.text
                            color: activeTab === "auction" ? bgDark : accentMain
                            font.family: "monospace"
                            font.pixelSize: 12
                            font.bold: true
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                        }
                        background: Rectangle {
                            implicitWidth: 151
                            implicitHeight: 38
                            color: activeTab === "auction" ? accentMain : (parent.hovered ? dividerColor : "transparent")
                            border.color: activeTab === "auction" ? accentMain : borderColor
                            border.width: 1
                        }
                    }
                }

                Item { Layout.fillWidth: true }

                Button {
                    text: isLight ? "[ DARK MODE ]" : "[ LIGHT MODE ]"
                    onClicked: {
                        isLight = !isLight
                        logTerminal("Theme switched to " + (isLight ? "LIGHT" : "DARK") + " mode.")
                    }
                    contentItem: Text {
                        text: parent.text
                        color: accentMain
                        font.family: "monospace"
                        font.pixelSize: 12
                        font.bold: true
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                    }
                    background: Rectangle {
                        implicitWidth: 134
                        implicitHeight: 38
                        color: parent.hovered ? dividerColor : "transparent"
                        border.color: borderColor
                        border.width: 1
                    }
                }

                Button {
                    text: "SYNC STORAGE"
                    onClicked: syncStorage()
                    contentItem: Text {
                        text: parent.text
                        color: accentMain
                        font.family: "monospace"
                        font.pixelSize: 12
                        font.bold: true
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                    }
                    background: Rectangle {
                        implicitWidth: 132
                        implicitHeight: 38
                        color: parent.hovered ? dividerColor : "transparent"
                        border.color: borderColor
                        border.width: 1
                    }
                }

                // Multi-Wallet Dropdown Selector (shows Primary ID or active account)
                Button {
                    id: walletSelectorBtn
                    visible: walletConnected
                    text: (currentPrimaryName !== "" ? currentPrimaryName : (walletAddress.substring(0, 12) + "...")) + " v"
                    onClicked: {
                        if (walletSelectorPopup.opened) walletSelectorPopup.close()
                        else walletSelectorPopup.open()
                    }
                    contentItem: Text {
                        text: parent.text
                        color: okText
                        font.family: "monospace"
                        font.pixelSize: 12
                        font.bold: true
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                    }
                    background: Rectangle {
                        implicitWidth: 164
                        implicitHeight: 38
                        color: parent.hovered ? dividerColor : "transparent"
                        border.color: okText
                        border.width: 1
                    }

                    Popup {
                        id: walletSelectorPopup
                        y: walletSelectorBtn.height + 4
                        x: Math.min(0, walletSelectorBtn.width - width)
                        width: 350
                        padding: 8
                        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutsideParent
                        background: Rectangle {
                            color: bgDark
                            border.color: okText
                            border.width: 1
                        }
                        contentItem: Column {
                            spacing: 4
                            Text {
                                text: "SELECT SIGNING WALLET (" + walletAccountsList.length + ")"
                                color: accentMain
                                font.family: "monospace"
                                font.pixelSize: 11
                                font.bold: true
                            }
                            Repeater {
                                model: walletAccountsList
                                delegate: Rectangle {
                                    width: 334
                                    height: 34
                                    property bool isActiveAcc: modelData.address === walletAddress
                                    color: (isActiveAcc || accMouse.containsMouse) ? dividerColor : "transparent"
                                    border.color: isActiveAcc ? okText : dividerColor
                                    border.width: 1
                                    Row {
                                        anchors.fill: parent
                                        anchors.leftMargin: 8
                                        anchors.rightMargin: 8
                                        spacing: 8
                                        Text {
                                            anchors.verticalCenter: parent.verticalCenter
                                            width: 192
                                            elide: Text.ElideMiddle
                                            text: (isActiveAcc ? "* " : "  ") + modelData.address
                                            color: isActiveAcc ? okText : accentMain
                                            font.family: "monospace"
                                            font.pixelSize: 11
                                            font.bold: isActiveAcc
                                        }
                                        Text {
                                            anchors.verticalCenter: parent.verticalCenter
                                            width: 112
                                            horizontalAlignment: Text.AlignRight
                                            text: String(modelData.balance) + " LEZ"
                                            color: Number(modelData.balance) > 0 ? okText : accentMain
                                            font.family: "monospace"
                                            font.pixelSize: 11
                                            font.bold: Number(modelData.balance) > 0
                                        }
                                    }
                                    MouseArea {
                                        id: accMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            walletSelectorPopup.close()
                                            selectWalletAccount(modelData.address, modelData.balance)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                Button {
                    visible: walletConnected
                    text: "WALLET / SEND"
                    onClicked: {
                        walletSendStatus = ""
                        walletSendError = false
                        fnsWalletPopup.open()
                    }
                    contentItem: Text {
                        text: parent.text
                        color: okText
                        font.family: "monospace"
                        font.pixelSize: 12
                        font.bold: true
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                    }
                    background: Rectangle {
                        implicitWidth: 132
                        implicitHeight: 38
                        color: parent.hovered ? dividerColor : "transparent"
                        border.color: okText
                        border.width: 1
                    }
                }

                Button {
                    text: walletConnected ? "DISCONNECT" : "CONNECT WALLET"
                    onClicked: toggleWallet()
                    contentItem: Text {
                        text: parent.text
                        color: walletConnected ? accentMain : bgDark
                        font.family: "monospace"
                        font.pixelSize: 12
                        font.bold: true
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                    }
                    background: Rectangle {
                        implicitWidth: 154
                        implicitHeight: 38
                        color: walletConnected ? (parent.hovered ? dividerColor : "transparent") : accentMain
                        border.color: walletConnected ? borderColor : accentMain
                        border.width: 1
                    }
                }
            }
        }

        // 2. INDEPENDENT GLOBAL SEARCH BAR
        Rectangle {
            Layout.fillWidth: true
            height: 64
            color: bgDark
            border.color: dividerColor
            border.width: 1

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 24
                anchors.rightMargin: 24
                spacing: 10

                Text {
                    text: "GLOBAL SEARCH >"
                    color: accentMuted
                    font.family: "monospace"
                    font.pixelSize: 13
                    font.bold: true
                    font.letterSpacing: 1
                }

                TextField {
                    id: globalSearchField
                    Layout.fillWidth: true
                    implicitHeight: 42
                    placeholderText: "SEARCH ANY GLOBAL FNS NAME (E.G. BANK, AUCTION, S.CHOOL, MY-APP)..."
                    placeholderTextColor: placeholderCol
                    color: accentMain
                    font.family: "monospace"
                    font.pixelSize: 14
                    leftPadding: 12
                    rightPadding: 12
                    background: Rectangle {
                        color: panelBg
                        border.color: globalSearchField.activeFocus ? accentMain : borderColor
                        border.width: 1
                    }
                    onAccepted: executeGlobalSearch(true)
                }

                Button {
                    text: "SEARCH"
                    onClicked: executeGlobalSearch(true)
                    contentItem: Text {
                        text: parent.text
                        color: bgDark
                        font.family: "monospace"
                        font.pixelSize: 12
                        font.bold: true
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                    }
                    background: Rectangle {
                        implicitWidth: 115
                        implicitHeight: 42
                        color: accentMain
                    }
                }

                Button {
                    visible: globalSearchField.text.length > 0
                    text: "CLEAR"
                    onClicked: {
                        globalSearchField.text = ""
                        if (activeTab === "search") executeGlobalSearch(false)
                    }
                    contentItem: Text {
                        text: parent.text
                        color: accentMain
                        font.family: "monospace"
                        font.pixelSize: 12
                        font.bold: true
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                    }
                    background: Rectangle {
                        implicitWidth: 86
                        implicitHeight: 42
                        color: "transparent"
                        border.color: borderColor
                        border.width: 1
                    }
                }
            }
        }

        // ═══════════════════════════════════════════════════════════════════
        // PAGE A: DEDICATED GLOBAL SEARCH RESULTS (UPPERCASE, NO RAW CIDS)
        // ═══════════════════════════════════════════════════════════════════
        Flickable {
            id: searchFlick
            visible: activeTab === "search"
            Layout.fillWidth: true
            Layout.fillHeight: true
            contentWidth: width
            contentHeight: searchPageCol.implicitHeight + 48
            clip: true

            ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

            ColumnLayout {
                id: searchPageCol
                width: Math.min(parent.width - 48, 1080)
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.top: parent.top
                anchors.topMargin: 24
                spacing: 16

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 12

                    Text {
                        text: lastGlobalQuery === ""
                              ? ("GLOBAL FNS INDEX — " + globalResultsModel.count + (globalResultsModel.count === 1 ? " NAME" : " NAMES"))
                              : ("GLOBAL RESULTS FOR '" + lastGlobalQuery + "' (" + globalResultsModel.count + " FOUND)")
                        color: accentMuted
                        font.family: "monospace"
                        font.pixelSize: 14
                        font.bold: true
                        font.letterSpacing: 1
                    }

                    Item { Layout.fillWidth: true }

                    Button {
                        text: "<- BACK TO TERMINAL"
                        onClicked: activeTab = "terminal"
                        contentItem: Text {
                            text: parent.text
                            color: accentMain
                            font.family: "monospace"
                            font.pixelSize: 12
                            font.bold: true
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                        }
                        background: Rectangle {
                            implicitWidth: 180
                            implicitHeight: 36
                            color: "transparent"
                            border.color: borderColor
                            border.width: 1
                        }
                    }
                }

                // Unclaimed Exact Query Banner
                Rectangle {
                    Layout.fillWidth: true
                    visible: globalExactAvailable
                    implicitHeight: claimBannerRow.implicitHeight + 24
                    color: okBg
                    border.color: okBorder
                    border.width: 1

                    RowLayout {
                        id: claimBannerRow
                        anchors.fill: parent
                        anchors.margins: 12
                        spacing: 12

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2
                            Text {
                                text: "'" + lastGlobalQuery + "' IS AVAILABLE ON FNS"
                                color: okText
                                font.family: "monospace"
                                font.pixelSize: 14
                                font.bold: true
                            }
                            Text {
                                text: "No exact match exists yet. You can mint and route this namespace right now."
                                color: okText
                                font.family: "monospace"
                                font.pixelSize: 13
                            }
                        }

                        Button {
                            text: "MINT THIS NAME ->"
                            onClicked: {
                                mintNameField.text = lastGlobalQuery
                                evaluateQuery()
                                activeTab = "terminal"
                                mintNameField.forceActiveFocus()
                            }
                            contentItem: Text {
                                text: parent.text
                                color: bgDark
                                font.family: "monospace"
                                font.pixelSize: 12
                                font.bold: true
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                            }
                            background: Rectangle {
                                implicitWidth: 175
                                implicitHeight: 38
                                color: accentMain
                            }
                        }
                    }
                }

                // Reserved / Auction / Live-In-Auction Banner on Exact Search
                Rectangle {
                    Layout.fillWidth: true
                    visible: lastGlobalQuery !== "" && (globalExactStatus === "reserved" || globalExactStatus === "auction" || globalExactStatus === "in_auction")
                    implicitHeight: tierBannerRow.implicitHeight + 22
                    color: warnBg
                    border.color: warnBorder
                    border.width: 1

                    RowLayout {
                        id: tierBannerRow
                        anchors.fill: parent
                        anchors.margins: 11
                        spacing: 12

                        Text {
                            Layout.fillWidth: true
                            text: globalExactStatus === "reserved"
                                  ? ("'" + lastGlobalQuery + "' IS A RESERVED SYSTEM NAMESPACE.")
                                  : (globalExactStatus === "in_auction"
                                     ? ("'" + lastGlobalQuery + "' IS CURRENTLY LIVE IN AUCTION.")
                                     : ("'" + lastGlobalQuery + "' IS A 1–2 CHARACTER AUCTION-ONLY NAMESPACE."))
                            color: warnText
                            font.family: "monospace"
                            font.pixelSize: 14
                            font.bold: true
                            wrapMode: Text.Wrap
                        }

                        Button {
                            visible: globalExactStatus === "auction" || globalExactStatus === "in_auction"
                            text: "VIEW IN AUCTION ->"
                            onClicked: {
                                auctionSearchField.text = lastGlobalQuery
                                auctionSearchQuery = lastGlobalQuery
                                activeTab = "auction"
                                refreshAuctionList()
                            }
                            contentItem: Text {
                                text: parent.text
                                color: bgDark
                                font.family: "monospace"
                                font.pixelSize: 12
                                font.bold: true
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                            }
                            background: Rectangle {
                                implicitWidth: 173
                                implicitHeight: 36
                                color: accentMain
                            }
                        }
                    }
                }

                // Empty State
                Rectangle {
                    Layout.fillWidth: true
                    visible: globalResultsModel.count === 0
                    implicitHeight: 130
                    color: panelBg
                    border.color: borderColor
                    border.width: 1

                    ColumnLayout {
                        anchors.centerIn: parent
                        spacing: 6
                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: lastGlobalQuery === ""
                                  ? "NO NAMESPACES MINTED IN GLOBAL INDEX YET."
                                  : ("NO MATCHING GLOBAL NAMESPACES FOUND FOR '" + lastGlobalQuery + "'.")
                            color: accentMain
                            font.family: "monospace"
                            font.pixelSize: 14
                            font.bold: true
                        }
                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: "Mint a namespace and route a Storage file or https:// URL in [ TERMINAL ] — click it here to browse inside Basecamp."
                            color: accentMuted
                            font.family: "monospace"
                            font.pixelSize: 13
                        }
                    }
                }

                // Clickable Google-Style Result Cards (UPPERCASE NAMES, NO RAW CIDS)
                Repeater {
                    model: globalResultsModel
                    delegate: Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: cardCol.implicitHeight + 32
                        color: cardMouse.containsMouse ? inputBg : panelBg
                        border.color: (cardMouse.containsMouse || model.matchType === "EXACT MATCH") ? accentMain : borderColor
                        border.width: 1

                        MouseArea {
                            id: cardMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: openNamespaceEntry(model.domain)
                        }

                        ColumnLayout {
                            id: cardCol
                            anchors.fill: parent
                            anchors.margins: 16
                            spacing: 8

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 8

                                Text {
                                    text: "" + model.domain
                                    color: accentMain
                                    font.family: "monospace"
                                    font.pixelSize: 20
                                    font.bold: true
                                    font.underline: cardMouse.containsMouse
                                }

                                // [ LOGOS STORAGE ] / [ WEB2 ] / [ AUCTION HOUSE ] Source Badge
                                Rectangle {
                                    visible: model.targetType !== "NONE"
                                    color: model.targetType === "SYSTEM" ? purpleBg : (model.targetType === "WEB2" ? web2Bg : okBg)
                                    border.color: model.targetType === "SYSTEM" ? purpleBorder : (model.targetType === "WEB2" ? web2Border : okBorder)
                                    border.width: 1
                                    implicitWidth: srcBadgeLbl.implicitWidth + 12
                                    implicitHeight: 24
                                    Text {
                                        id: srcBadgeLbl
                                        anchors.centerIn: parent
                                        text: model.targetType === "SYSTEM" ? "AUCTION HOUSE" : (model.targetType === "WEB2" ? "WEB2" : "LOGOS STORAGE")
                                        color: model.targetType === "SYSTEM" ? purpleText : (model.targetType === "WEB2" ? web2Text : okText)
                                        font.family: "monospace"
                                        font.pixelSize: 11
                                        font.bold: true
                                    }
                                }

                                Rectangle {
                                    color: "transparent"
                                    border.color: borderColor
                                    border.width: 1
                                    implicitWidth: catLbl.implicitWidth + 10
                                    implicitHeight: 24
                                    Text {
                                        id: catLbl
                                        anchors.centerIn: parent
                                        text: model.category
                                        color: accentMuted
                                        font.family: "monospace"
                                        font.pixelSize: 11
                                        font.bold: true
                                    }
                                }

                                Rectangle {
                                    color: model.transferred ? warnBg : "transparent"
                                    border.color: model.transferred ? warnBorder : borderColor
                                    border.width: 1
                                    implicitWidth: gOwnBadge.implicitWidth + 12
                                    implicitHeight: 24
                                    Text {
                                        id: gOwnBadge
                                        anchors.centerIn: parent
                                        text: model.transferred ? ("TRANSFERRED (" + model.transferCount + ")") : "1ST OWNER"
                                        color: model.transferred ? warnText : accentMuted
                                        font.family: "monospace"
                                        font.pixelSize: 11
                                        font.bold: true
                                    }
                                }

                                Rectangle {
                                    visible: model.isPrimary
                                    color: okBg
                                    border.color: okBorder
                                    border.width: 1
                                    implicitWidth: primLbl.implicitWidth + 10
                                    implicitHeight: 24
                                    Text {
                                        id: primLbl
                                        anchors.centerIn: parent
                                        text: "PRIMARY ID"
                                        color: okText
                                        font.family: "monospace"
                                        font.pixelSize: 11
                                        font.bold: true
                                    }
                                }

                                Rectangle {
                                    visible: model.isYours
                                    color: accentMain
                                    implicitWidth: yoursLbl.implicitWidth + 10
                                    implicitHeight: 24
                                    Text {
                                        id: yoursLbl
                                        anchors.centerIn: parent
                                        text: "YOURS"
                                        color: bgDark
                                        font.family: "monospace"
                                        font.pixelSize: 11
                                        font.bold: true
                                    }
                                }

                                Item { Layout.fillWidth: true }

                                Button {
                                    visible: model.isYours && model.targetType !== "SYSTEM"
                                    text: "MANAGE"
                                    onClicked: openManage(model.domain)
                                    contentItem: Text {
                                        text: parent.text
                                        color: accentMain
                                        font.family: "monospace"
                                        font.pixelSize: 12
                                        font.bold: true
                                        horizontalAlignment: Text.AlignHCenter
                                        verticalAlignment: Text.AlignVCenter
                                    }
                                    background: Rectangle {
                                        implicitWidth: 94
                                        implicitHeight: 34
                                        color: "transparent"
                                        border.color: borderColor
                                        border.width: 1
                                    }
                                }

                                Button {
                                    text: "OPEN ->"
                                    onClicked: openNamespaceEntry(model.domain)
                                    contentItem: Text {
                                        text: parent.text
                                        color: bgDark
                                        font.family: "monospace"
                                        font.pixelSize: 12
                                        font.bold: true
                                        horizontalAlignment: Text.AlignHCenter
                                        verticalAlignment: Text.AlignVCenter
                                    }
                                    background: Rectangle {
                                        implicitWidth: 101
                                        implicitHeight: 34
                                        color: accentMain
                                    }
                                }
                            }

                            Text {
                                text: model.targetType === "NONE"
                                      ? "STATUS: UNROUTED NAMESPACE"
                                      : ("CONTENT: " + detectFileType(model.filename, model.targetType))
                                color: model.targetType === "NONE" ? warnBorder : accentMain
                                font.family: "monospace"
                                font.pixelSize: 14
                                font.bold: true
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }

                            Text {
                                visible: model.summary !== ""
                                text: model.summary
                                color: accentMain
                                font.family: "monospace"
                                font.pixelSize: 13
                                wrapMode: Text.Wrap
                                Layout.fillWidth: true
                            }

                            Text {
                                text: "OWNER: " + model.owner + "   |   " + model.matchType
                                color: accentMuted
                                font.family: "monospace"
                                font.pixelSize: 13
                                elide: Text.ElideMiddle
                                Layout.fillWidth: true
                            }
                        }
                    }
                }
            }
        }

        // ═══════════════════════════════════════════════════════════════════
        // PAGE B: FULL-HEIGHT EMBEDDED IN-BASECAMP BROWSER ( VIEWPORT)
        // ═══════════════════════════════════════════════════════════════════
        ColumnLayout {
            visible: activeTab === "viewer"
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 0

            Rectangle {
                Layout.fillWidth: true
                height: 61
                color: panelBg
                border.color: borderColor
                border.width: 1

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 16
                    anchors.rightMargin: 16
                    spacing: 8

                    Button {
                        text: "<- RESULTS"
                        onClicked: activeTab = "search"
                        contentItem: Text {
                            text: parent.text
                            color: accentMain
                            font.family: "monospace"
                            font.pixelSize: 12
                            font.bold: true
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                        }
                        background: Rectangle {
                            implicitWidth: 110
                            implicitHeight: 38
                            color: "transparent"
                            border.color: borderColor
                            border.width: 1
                        }
                    }

                    Button {
                        text: "<"
                        enabled: webViewObj !== null && webViewObj.canGoBack
                        opacity: enabled ? 1.0 : 0.35
                        onClicked: if (webViewObj) webViewObj.goBack()
                        contentItem: Text {
                            text: parent.text
                            color: accentMain
                            font.family: "monospace"
                            font.pixelSize: 14
                            font.bold: true
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                        }
                        background: Rectangle {
                            implicitWidth: 38
                            implicitHeight: 38
                            color: "transparent"
                            border.color: borderColor
                            border.width: 1
                        }
                    }

                    Button {
                        text: ">"
                        enabled: webViewObj !== null && webViewObj.canGoForward
                        opacity: enabled ? 1.0 : 0.35
                        onClicked: if (webViewObj) webViewObj.goForward()
                        contentItem: Text {
                            text: parent.text
                            color: accentMain
                            font.family: "monospace"
                            font.pixelSize: 14
                            font.bold: true
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                        }
                        background: Rectangle {
                            implicitWidth: 38
                            implicitHeight: 38
                            color: "transparent"
                            border.color: borderColor
                            border.width: 1
                        }
                    }

                    Button {
                        text: "RELOAD"
                        enabled: viewCid !== ""
                        onClicked: {
                            if (viewTargetType === "STORAGE") fetchRoutedContent()
                            else if (webViewObj) webViewObj.reload()
                        }
                        contentItem: Text {
                            text: parent.text
                            color: accentMain
                            font.family: "monospace"
                            font.pixelSize: 12
                            font.bold: true
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                        }
                        background: Rectangle {
                            implicitWidth: 82
                            implicitHeight: 38
                            color: "transparent"
                            border.color: borderColor
                            border.width: 1
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        height: 38
                        color: inputBg
                        border.color: borderColor
                        border.width: 1

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 10
                            spacing: 8

                            Rectangle {
                                visible: viewTargetType !== "NONE"
                                color: viewTargetType === "WEB2" ? web2Bg : okBg
                                border.color: viewTargetType === "WEB2" ? web2Border : okBorder
                                border.width: 1
                                implicitWidth: vSrcTag.implicitWidth + 10
                                implicitHeight: 24
                                Text {
                                    id: vSrcTag
                                    anchors.centerIn: parent
                                    text: viewTargetType === "WEB2" ? "WEB2" : "LOGOS STORAGE"
                                    color: viewTargetType === "WEB2" ? web2Text : okText
                                    font.family: "monospace"
                                    font.pixelSize: 11
                                    font.bold: true
                                }
                            }

                            Text {
                                text: "" + viewDomain
                                color: accentMain
                                font.family: "monospace"
                                font.pixelSize: 14
                                font.bold: true
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }

                            Text {
                                text: viewTransferred ? ("TRANSFERRED (" + viewTransferCount + ")") : "1ST OWNER"
                                color: viewTransferred ? warnText : okText
                                font.family: "monospace"
                                font.pixelSize: 11
                                font.bold: true
                            }
                        }
                    }

                    Button {
                        visible: viewDomain !== ""
                        text: "COPY NAME"
                        onClicked: copyText(viewDomain, "NAMESPACE")
                        contentItem: Text {
                            text: parent.text
                            color: accentMain
                            font.family: "monospace"
                            font.pixelSize: 12
                            font.bold: true
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                        }
                        background: Rectangle {
                            implicitWidth: 94
                            implicitHeight: 38
                            color: "transparent"
                            border.color: borderColor
                            border.width: 1
                        }
                    }

                    Button {
                        visible: viewIsYours
                        text: "MANAGE"
                        onClicked: openManage(viewDomain)
                        contentItem: Text {
                            text: parent.text
                            color: accentMain
                            font.family: "monospace"
                            font.pixelSize: 12
                            font.bold: true
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                        }
                        background: Rectangle {
                            implicitWidth: 86
                            implicitHeight: 38
                            color: "transparent"
                            border.color: borderColor
                            border.width: 1
                        }
                    }

                    Button {
                        visible: viewIsYours && viewCid !== ""
                        text: "EXTERNAL"
                        onClicked: launchExternalFallback()
                        contentItem: Text {
                            text: parent.text
                            color: bgDark
                            font.family: "monospace"
                            font.pixelSize: 12
                            font.bold: true
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                        }
                        background: Rectangle {
                            implicitWidth: 98
                            implicitHeight: 38
                            color: accentMain
                        }
                    }
                }
            }

            Rectangle {
                Layout.fillWidth: true
                height: 3
                color: dividerColor
                Rectangle {
                    height: parent.height
                    width: (webLoading || viewDownloadState === "downloading")
                           ? (parent.width * Math.max(0.18, webLoadProgress / 100.0))
                           : 0
                    color: okBorder
                }
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.fillHeight: true
                color: bgDark

                Item {
                    id: webContainer
                    anchors.fill: parent
                    visible: viewDownloadState === "ready" && !webEngineFailed && viewTargetType !== "NONE"
                }

                Rectangle {
                    anchors.centerIn: parent
                    width: Math.min(parent.width - 64, 620)
                    implicitHeight: overlayCol.implicitHeight + 40
                    visible: viewDownloadState !== "ready" || webEngineFailed || viewTargetType === "NONE"
                    color: panelBg
                    border.color: viewDownloadState === "error" ? errText : borderColor
                    border.width: 1

                    ColumnLayout {
                        id: overlayCol
                        anchors.fill: parent
                        anchors.margins: 20
                        spacing: 12

                        Text {
                            text: viewDownloadState === "unrouted"
                                  ? ("" + viewDomain + " — PAUSED OR UNROUTED")
                                  : (viewDownloadState === "downloading"
                                     ? "RESOLVING FROM LOGOS STORAGE..."
                                     : ("" + viewDomain + " — FALLBACK VIEW"))
                            color: accentMain
                            font.family: "monospace"
                            font.pixelSize: 16
                            font.bold: true
                        }

                        Text {
                            text: viewStatusMsg
                            color: viewDownloadState === "error" ? errText : accentMuted
                            font.family: "monospace"
                            font.pixelSize: 14
                            wrapMode: Text.Wrap
                            Layout.fillWidth: true
                        }

                        Text {
                            text: "OWNER: " + viewOwner
                            color: accentMuted
                            font.family: "monospace"
                            font.pixelSize: 13
                            elide: Text.ElideMiddle
                            Layout.fillWidth: true
                        }

                        RowLayout {
                            spacing: 10
                            Button {
                                visible: viewIsYours && viewDownloadState === "unrouted"
                                text: "MANAGE IN [ 02 ] ->"
                                onClicked: openManage(viewDomain)
                                contentItem: Text {
                                    text: parent.text
                                    color: bgDark
                                    font.family: "monospace"
                                    font.pixelSize: 13
                                    font.bold: true
                                    horizontalAlignment: Text.AlignHCenter
                                    verticalAlignment: Text.AlignVCenter
                                }
                                background: Rectangle {
                                    implicitWidth: 202
                                    implicitHeight: 42
                                    color: accentMain
                                }
                            }
                            Button {
                                visible: viewCid !== "" && (webEngineFailed || viewDownloadState === "error")
                                text: "OPEN IN EXTERNAL BROWSER"
                                onClicked: launchExternalFallback()
                                contentItem: Text {
                                    text: parent.text
                                    color: bgDark
                                    font.family: "monospace"
                                    font.pixelSize: 13
                                    font.bold: true
                                    horizontalAlignment: Text.AlignHCenter
                                    verticalAlignment: Text.AlignVCenter
                                }
                                background: Rectangle {
                                    implicitWidth: 240
                                    implicitHeight: 42
                                    color: accentMain
                                }
                            }
                        }
                    }
                }
            }
        }

        // ═══════════════════════════════════════════════════════════════════
        // PAGE C: AUCTION HOUSE TERMINAL
        // ═══════════════════════════════════════════════════════════════════
        Flickable {
            id: auctionFlick
            visible: activeTab === "auction"
            Layout.fillWidth: true
            Layout.fillHeight: true
            contentWidth: width
            contentHeight: auctionCol.implicitHeight + 48
            clip: true

            ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

            ColumnLayout {
                id: auctionCol
                width: Math.min(parent.width - 48, 1120)
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.top: parent.top
                anchors.topMargin: 24
                spacing: 16

                // Auction Header & Rules Strip
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: aucHeadCol.implicitHeight + 32
                    color: panelBg
                    border.color: borderColor
                    border.width: 1

                    ColumnLayout {
                        id: aucHeadCol
                        anchors.fill: parent
                        anchors.margins: 16
                        spacing: 10

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 12

                            Text {
                                text: "AUCTION — OFFICIAL LOGOS FNS AUCTION HOUSE"
                                color: accentMain
                                font.family: "monospace"
                                font.pixelSize: 18
                                font.bold: true
                                font.letterSpacing: 1.5
                            }

                            Item { Layout.fillWidth: true }

                            Rectangle {
                                color: purpleBg
                                border.color: purpleBorder
                                border.width: 1
                                implicitWidth: capLbl.implicitWidth + 14
                                implicitHeight: 30
                                Text {
                                    id: capLbl
                                    anchors.centerIn: parent
                                    text: "YOUR MONTHLY RELEASES: " + currentWalletMonthlyReleases + " / 3"
                                    color: purpleText
                                    font.family: "monospace"
                                    font.pixelSize: 12
                                    font.bold: true
                                }
                            }
                        }

                        Text {
                            text: "RULES: 1-Char Start 50 LEZ | 2-Char (AA, A.A, A-A) Start 25 LEZ | Expired Drops Start 10 LEZ | Voluntary Releases Min 20 LEZ (Seller receives Bid minus max(10%, 15 LEZ) Treasury Fee). Every win includes 12 months registration."
                            color: accentMuted
                            font.family: "monospace"
                            font.pixelSize: 13
                            wrapMode: Text.Wrap
                            Layout.fillWidth: true
                        }

                        // Live Auction Search & Lookup Bar (Does NOT Auto-Bid)
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 10

                            TextField {
                                id: auctionSearchField
                                Layout.fillWidth: true
                                implicitHeight: 42
                                placeholderText: "SEARCH ANY 1–2 CHAR OR LIVE AUCTION NAME (E.G. X, Z, 7, ZZ, A.A, C-1)..."
                                placeholderTextColor: placeholderCol
                                color: accentMain
                                font.family: "monospace"
                                font.pixelSize: 14
                                leftPadding: 10
                                rightPadding: 10
                                background: Rectangle {
                                    color: inputBg
                                    border.color: auctionSearchField.activeFocus ? accentMain : borderColor
                                    border.width: 1
                                }
                                onTextChanged: {
                                    auctionSearchQuery = text
                                    refreshAuctionList()
                                }
                            }

                            Button {
                                visible: auctionSearchField.text.length > 0
                                text: "CLEAR"
                                onClicked: {
                                    auctionSearchField.text = ""
                                    auctionSearchQuery = ""
                                    refreshAuctionList()
                                }
                                contentItem: Text {
                                    text: parent.text
                                    color: accentMain
                                    font.family: "monospace"
                                    font.pixelSize: 12
                                    font.bold: true
                                    horizontalAlignment: Text.AlignHCenter
                                    verticalAlignment: Text.AlignVCenter
                                }
                                background: Rectangle {
                                    implicitWidth: 91
                                    implicitHeight: 42
                                    color: "transparent"
                                    border.color: borderColor
                                    border.width: 1
                                }
                            }
                        }

                        Text {
                            visible: auctionSearchNotice !== ""
                            text: auctionSearchNotice
                            color: warnText
                            font.family: "monospace"
                            font.pixelSize: 13
                            font.bold: true
                            wrapMode: Text.Wrap
                            Layout.fillWidth: true
                        }
                    }
                }

                // Filter Tabs
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    Repeater {
                        model: [
                            { key: "ALL", label: "ALL CATALOG" },
                            { key: "LIVE", label: "LIVE BIDS (" + activeAuctionCount + ")" },
                            { key: "ONECHAR", label: "1-CHAR (A–Z, 0–9)" },
                            { key: "TWOCHAR", label: "2-CHAR (AA / A.A)" },
                            { key: "EXPIRED", label: "EXPIRED DROPS" },
                            { key: "VOLUNTARY", label: "OWNER RELEASES" }
                        ]
                        delegate: Button {
                            text: modelData.label
                            onClicked: {
                                auctionFilter = modelData.key
                                refreshAuctionList()
                            }
                            contentItem: Text {
                                text: parent.text
                                color: auctionFilter === modelData.key ? bgDark : accentMain
                                font.family: "monospace"
                                font.pixelSize: 12
                                font.bold: true
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                            }
                            background: Rectangle {
                                implicitWidth: 134
                                implicitHeight: 36
                                color: auctionFilter === modelData.key ? accentMain : "transparent"
                                border.color: auctionFilter === modelData.key ? accentMain : borderColor
                                border.width: 1
                            }
                        }
                    }

                    Item { Layout.fillWidth: true }
                }

                // Empty Filter State
                Rectangle {
                    Layout.fillWidth: true
                    visible: auctionListModel.count === 0
                    implicitHeight: 113
                    color: panelBg
                    border.color: borderColor
                    border.width: 1
                    Text {
                        anchors.centerIn: parent
                        text: "NO LIVE AUCTIONS IN THIS CATEGORY YET."
                        color: accentMuted
                        font.family: "monospace"
                        font.pixelSize: 14
                        font.bold: true
                    }
                }

                // Live Auction Cards
                Repeater {
                    model: auctionListModel
                    delegate: Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: aucCardCol.implicitHeight + 32
                        color: panelBg
                        border.color: model.isLeading ? okBorder : borderColor
                        border.width: 1

                        ColumnLayout {
                            id: aucCardCol
                            anchors.fill: parent
                            anchors.margins: 16
                            spacing: 10

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 10

                                Text {
                                    text: "" + model.domain
                                    color: accentMain
                                    font.family: "monospace"
                                    font.pixelSize: 21
                                    font.bold: true
                                }

                                Rectangle {
                                    color: model.kind === "VOLUNTARY" ? purpleBg : (model.kind === "EXPIRED" ? warnBg : web2Bg)
                                    border.color: model.kind === "VOLUNTARY" ? purpleBorder : (model.kind === "EXPIRED" ? warnBorder : web2Border)
                                    border.width: 1
                                    implicitWidth: kTag.implicitWidth + 12
                                    implicitHeight: 24
                                    Text {
                                        id: kTag
                                        anchors.centerIn: parent
                                        text: model.kind === "VOLUNTARY" ? "OWNER LISTING" : (model.kind === "EXPIRED" ? "EXPIRED DROP" : (model.kind + " PREMIUM"))
                                        color: model.kind === "VOLUNTARY" ? purpleText : (model.kind === "EXPIRED" ? warnText : web2Text)
                                        font.family: "monospace"
                                        font.pixelSize: 11
                                        font.bold: true
                                    }
                                }

                                Rectangle {
                                    visible: model.isLeading
                                    color: okBg
                                    border.color: okBorder
                                    border.width: 1
                                    implicitWidth: leadLbl.implicitWidth + 12
                                    implicitHeight: 24
                                    Text {
                                        id: leadLbl
                                        anchors.centerIn: parent
                                        text: "YOU ARE LEADING"
                                        color: okText
                                        font.family: "monospace"
                                        font.pixelSize: 11
                                        font.bold: true
                                    }
                                }

                                Item { Layout.fillWidth: true }

                                Text {
                                    text: "TIME LEFT: " + model.timeLeft
                                    color: accentMuted
                                    font.family: "monospace"
                                    font.pixelSize: 13
                                    font.bold: true
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 16

                                Text {
                                    text: (model.bidCount > 0 ? "HIGHEST BID: " : "STARTING BID: ") + model.currentBid + " LEZ"
                                    color: accentMain
                                    font.family: "monospace"
                                    font.pixelSize: 15
                                    font.bold: true
                                }

                                Text {
                                    text: "MIN NEXT BID: " + model.minNextBid + " LEZ"
                                    color: okText
                                    font.family: "monospace"
                                    font.pixelSize: 14
                                    font.bold: true
                                }

                                Text {
                                    text: "BIDS: " + model.bidCount
                                    color: accentMuted
                                    font.family: "monospace"
                                    font.pixelSize: 13
                                }

                                Item { Layout.fillWidth: true }

                                Text {
                                    text: model.highestBidder === ""
                                          ? "BIDDER: NONE YET"
                                          : ("LEADER: " + (model.isLeading ? "YOUR WALLET" : (model.highestBidder.substring(0, 12) + "...")))
                                    color: accentMuted
                                    font.family: "monospace"
                                    font.pixelSize: 13
                                }
                            }

                            Text {
                                visible: model.kind === "VOLUNTARY"
                                text: "PAYOUT BREAKDOWN AT CURRENT BID: Seller receives " + model.sellerNet + " LEZ  |  Treasury Commission (incl. 12 MO win term): " + model.treasuryCut + " LEZ  |  Seller: " + model.seller.substring(0, 14) + "..."
                                color: purpleText
                                font.family: "monospace"
                                font.pixelSize: 12
                                wrapMode: Text.Wrap
                                Layout.fillWidth: true
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 10

                                TextField {
                                    id: bidAmountInput
                                    Layout.preferredWidth: 185
                                    implicitHeight: 40
                                    text: String(model.minNextBid)
                                    color: accentMain
                                    font.family: "monospace"
                                    font.pixelSize: 14
                                    font.bold: true
                                    leftPadding: 10
                                    rightPadding: 10
                                    background: Rectangle {
                                        color: inputBg
                                        border.color: bidAmountInput.activeFocus ? accentMain : borderColor
                                        border.width: 1
                                    }
                                    onAccepted: placeAuctionBid(model.domain, bidAmountInput.text)
                                }

                                Button {
                                    text: "PLACE BID (LEZ)"
                                    enabled: walletConnected
                                    opacity: enabled ? 1.0 : 0.45
                                    onClicked: placeAuctionBid(model.domain, bidAmountInput.text)
                                    contentItem: Text {
                                        text: parent.text
                                        color: bgDark
                                        font.family: "monospace"
                                        font.pixelSize: 12
                                        font.bold: true
                                        horizontalAlignment: Text.AlignHCenter
                                        verticalAlignment: Text.AlignVCenter
                                    }
                                    background: Rectangle {
                                        implicitWidth: 168
                                        implicitHeight: 40
                                        color: accentMain
                                    }
                                }

                                Item { Layout.fillWidth: true }

                                Button {
                                    visible: model.bidCount > 0 && model.isLeading
                                    text: "TESTNET: SETTLE & CLAIM (12 MO) ->"
                                    onClicked: settleAuctionWin(model.domain)
                                    contentItem: Text {
                                        text: parent.text
                                        color: okText
                                        font.family: "monospace"
                                        font.pixelSize: 12
                                        font.bold: true
                                        horizontalAlignment: Text.AlignHCenter
                                        verticalAlignment: Text.AlignVCenter
                                    }
                                    background: Rectangle {
                                        implicitWidth: 286
                                        implicitHeight: 40
                                        color: okBg
                                        border.color: okBorder
                                        border.width: 1
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        // ═══════════════════════════════════════════════════════════════════
        // PAGE D: FNS TERMINAL WORKSPACE ([ 01 ]–[ 04 ] + TELEMETRY + LOG)
        // ═══════════════════════════════════════════════════════════════════
        RowLayout {
            visible: activeTab === "terminal"
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.margins: 26
            spacing: 20

            // LEFT COLUMN (Scrollable)
            Flickable {
                id: leftFlick
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.minimumWidth: 460
                Layout.preferredWidth: 740
                contentWidth: width
                contentHeight: leftCol.implicitHeight + 28
                clip: true

                ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                ColumnLayout {
                    id: leftCol
                    width: leftFlick.width - 12
                    spacing: 18

                    // ═══ [ 01 ] QUERY & MINT NAMESPACE ═══
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: mintCol.implicitHeight + 44
                        color: panelBg
                        border.color: borderColor
                        border.width: 1

                        ColumnLayout {
                            id: mintCol
                            anchors.fill: parent
                            anchors.margins: 22
                            spacing: 12

                            RowLayout {
                                Layout.fillWidth: true
                                Text {
                                    text: "[ 01 ] QUERY & MINT NAMESPACE"
                                    color: accentMain
                                    font.family: "monospace"
                                    font.pixelSize: 14
                                    font.bold: true
                                    font.letterSpacing: 1.5
                                }
                                Item { Layout.fillWidth: true }
                                Rectangle {
                                    visible: queryState === "available"
                                    color: okBg
                                    border.color: okBorder
                                    border.width: 1
                                    implicitWidth: availLbl.implicitWidth + 14
                                    implicitHeight: 26
                                    Text {
                                        id: availLbl
                                        anchors.centerIn: parent
                                        text: "AVAILABLE FOR MINT"
                                        color: okText
                                        font.family: "monospace"
                                        font.pixelSize: 12
                                        font.bold: true
                                    }
                                }
                                Rectangle {
                                    visible: queryState === "minted" || queryState === "reserved" || queryState === "auction" || queryState === "in_auction"
                                    color: warnBg
                                    border.color: warnBorder
                                    border.width: 1
                                    implicitWidth: takenLbl.implicitWidth + 14
                                    implicitHeight: 26
                                    Text {
                                        id: takenLbl
                                        anchors.centerIn: parent
                                        text: queryState === "reserved"
                                              ? "RESERVED SYSTEM NAME"
                                              : (queryState === "in_auction"
                                                 ? "LIVE IN AUCTION"
                                                 : (queryState === "auction" ? "AUCTION ONLY (1–2 CHAR)" : "ALREADY MINTED"))
                                        color: warnText
                                        font.family: "monospace"
                                        font.pixelSize: 12
                                        font.bold: true
                                    }
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 12

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 6
                                    Text {
                                        text: "NAMESPACE (DOTS BETWEEN CHARS OR 1 HYPHEN, NO MIX)"
                                        color: accentMuted
                                        font.family: "monospace"
                                        font.pixelSize: 12
                                        font.bold: true
                                    }
                                    TextField {
                                        id: mintNameField
                                        Layout.fillWidth: true
                                        implicitHeight: 44
                                        placeholderText: "E.G. BANK, S.CHOOL, OR MY-APP"
                                        placeholderTextColor: placeholderCol
                                        color: accentMain
                                        font.family: "monospace"
                                        font.pixelSize: 14
                                        leftPadding: 10
                                        rightPadding: 10
                                        background: Rectangle {
                                            color: inputBg
                                            border.color: mintNameField.activeFocus ? accentMain : borderColor
                                            border.width: 1
                                        }
                                        onTextChanged: evaluateQuery()
                                        onAccepted: executeMint()
                                    }
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    visible: queryState !== "minted" && queryState !== "in_auction"
                                    spacing: 6
                                    RowLayout {
                                        spacing: 6
                                        Text {
                                            text: "STORAGE CID OR HTTPS:// URL"
                                            color: accentMuted
                                            font.family: "monospace"
                                            font.pixelSize: 12
                                            font.bold: true
                                        }
                                        Text {
                                            text: "(OPTIONAL)"
                                            color: warnBorder
                                            font.family: "monospace"
                                            font.pixelSize: 12
                                            font.bold: true
                                        }
                                    }
                                    TextField {
                                        id: mintCidField
                                        Layout.fillWidth: true
                                        implicitHeight: 44
                                        placeholderText: "PASTE CID, HTTPS://..., OR LEAVE BLANK..."
                                        placeholderTextColor: placeholderCol
                                        color: accentMain
                                        font.family: "monospace"
                                        font.pixelSize: 14
                                        leftPadding: 10
                                        rightPadding: 10
                                        background: Rectangle {
                                            color: inputBg
                                            border.color: mintCidField.activeFocus ? accentMain : borderColor
                                            border.width: 1
                                        }
                                        onAccepted: executeMint()
                                    }
                                }
                            }

                            // Duration & Fee Selector (3 / 6 / 12 Months)
                            RowLayout {
                                Layout.fillWidth: true
                                visible: queryState !== "minted" && queryState !== "reserved" && queryState !== "auction" && queryState !== "in_auction"
                                spacing: 8

                                Text {
                                    text: "TERM:"
                                    color: accentMuted
                                    font.family: "monospace"
                                    font.pixelSize: 12
                                    font.bold: true
                                }

                                Repeater {
                                    model: [
                                        { months: 3, label: "3 MO · " + mintFeeForMonths(3) },
                                        { months: 6, label: "6 MO · " + mintFeeForMonths(6) },
                                        { months: 12, label: "12 MO · " + mintFeeForMonths(12) }
                                    ]
                                    delegate: Button {
                                        text: modelData.label
                                        onClicked: selectedMintMonths = modelData.months
                                        contentItem: Text {
                                            text: parent.text
                                            color: selectedMintMonths === modelData.months ? bgDark : accentMain
                                            font.family: "monospace"
                                            font.pixelSize: 12
                                            font.bold: true
                                            horizontalAlignment: Text.AlignHCenter
                                            verticalAlignment: Text.AlignVCenter
                                        }
                                        background: Rectangle {
                                            implicitWidth: 142
                                            implicitHeight: 34
                                            color: selectedMintMonths === modelData.months ? accentMain : "transparent"
                                            border.color: selectedMintMonths === modelData.months ? accentMain : borderColor
                                            border.width: 1
                                        }
                                    }
                                }

                                Item { Layout.fillWidth: true }
                            }

                            // Notice + Quick Jump for Reserved / Auction / Invalid
                            RowLayout {
                                Layout.fillWidth: true
                                visible: queryState === "invalid" || queryState === "reserved" || queryState === "auction" || queryState === "in_auction"
                                spacing: 10

                                Text {
                                    Layout.fillWidth: true
                                    text: (queryState === "invalid" ? "ERROR: " : "NOTICE: ") + queryError
                                    color: queryState === "invalid" ? errText : warnText
                                    font.family: "monospace"
                                    font.pixelSize: 13
                                    font.bold: true
                                    wrapMode: Text.Wrap
                                }

                                Button {
                                    visible: queryState === "auction" || queryState === "in_auction"
                                    text: "VIEW IN AUCTION ->"
                                    onClicked: {
                                        auctionSearchField.text = queryName
                                        auctionSearchQuery = queryName
                                        activeTab = "auction"
                                        refreshAuctionList()
                                    }
                                    contentItem: Text {
                                        text: parent.text
                                        color: bgDark
                                        font.family: "monospace"
                                        font.pixelSize: 12
                                        font.bold: true
                                        horizontalAlignment: Text.AlignHCenter
                                        verticalAlignment: Text.AlignVCenter
                                    }
                                    background: Rectangle {
                                        implicitWidth: 175
                                        implicitHeight: 36
                                        color: accentMain
                                    }
                                }
                            }

                            // Live Query Result Card (when already minted)
                            Rectangle {
                                Layout.fillWidth: true
                                visible: queryState === "minted"
                                implicitHeight: qResCol.implicitHeight + 28
                                color: inputBg
                                border.color: borderColor
                                border.width: 1

                                ColumnLayout {
                                    id: qResCol
                                    anchors.fill: parent
                                    anchors.margins: 14
                                    spacing: 8

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 10

                                        Text {
                                            text: "" + queryName
                                            color: accentMain
                                            font.family: "monospace"
                                            font.pixelSize: 16
                                            font.bold: true
                                        }

                                        Rectangle {
                                            visible: queryTargetType !== "NONE"
                                            color: queryTargetType === "SYSTEM" ? purpleBg : (queryTargetType === "WEB2" ? web2Bg : okBg)
                                            border.color: queryTargetType === "SYSTEM" ? purpleBorder : (queryTargetType === "WEB2" ? web2Border : okBorder)
                                            border.width: 1
                                            implicitWidth: qSrcTag.implicitWidth + 10
                                            implicitHeight: 24
                                            Text {
                                                id: qSrcTag
                                                anchors.centerIn: parent
                                                text: queryTargetType === "SYSTEM" ? "AUCTION HOUSE" : (queryTargetType === "WEB2" ? "WEB2" : "LOGOS STORAGE")
                                                color: queryTargetType === "SYSTEM" ? purpleText : (queryTargetType === "WEB2" ? web2Text : okText)
                                                font.family: "monospace"
                                                font.pixelSize: 11
                                                font.bold: true
                                            }
                                        }

                                        Rectangle {
                                            color: queryTransferred ? warnBg : okBg
                                            border.color: queryTransferred ? warnBorder : okBorder
                                            border.width: 1
                                            implicitWidth: ownerBadge.implicitWidth + 12
                                            implicitHeight: 24
                                            Text {
                                                id: ownerBadge
                                                anchors.centerIn: parent
                                                text: queryTransferred ? ("TRANSFERRED (" + queryTransferCount + ")") : "1ST OWNER"
                                                color: queryTransferred ? warnText : okText
                                                font.family: "monospace"
                                                font.pixelSize: 11
                                                font.bold: true
                                            }
                                        }

                                        Item { Layout.fillWidth: true }

                                        Button {
                                            text: "OPEN ->"
                                            onClicked: openNamespaceEntry(queryName)
                                            contentItem: Text {
                                                text: parent.text
                                                color: bgDark
                                                font.family: "monospace"
                                                font.pixelSize: 12
                                                font.bold: true
                                                horizontalAlignment: Text.AlignHCenter
                                                verticalAlignment: Text.AlignVCenter
                                            }
                                            background: Rectangle {
                                                implicitWidth: 98
                                                implicitHeight: 32
                                                color: accentMain
                                            }
                                        }

                                        Button {
                                            visible: walletConnected && queryOwner === walletAddress && queryTargetType !== "SYSTEM"
                                            text: "MANAGE IN [ 02 ]"
                                            onClicked: openManage(queryName)
                                            contentItem: Text {
                                                text: parent.text
                                                color: accentMain
                                                font.family: "monospace"
                                                font.pixelSize: 12
                                                font.bold: true
                                                horizontalAlignment: Text.AlignHCenter
                                                verticalAlignment: Text.AlignVCenter
                                            }
                                            background: Rectangle {
                                                implicitWidth: 144
                                                implicitHeight: 32
                                                color: "transparent"
                                                border.color: borderColor
                                                border.width: 1
                                            }
                                        }
                                    }

                                    Text {
                                        text: "OWNER: " + queryOwner + (queryDurationMonths > 0 ? ("   |   TERM: " + queryDurationMonths + " MO") : "   |   GENESIS APP")
                                        color: accentMuted
                                        font.family: "monospace"
                                        font.pixelSize: 13
                                        elide: Text.ElideMiddle
                                        Layout.fillWidth: true
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8
                                        Text {
                                            text: "ROUTED TARGET: " + (queryCid === "" ? "NULL (UNROUTED)" : queryCid)
                                            color: queryCid === "" ? warnBorder : accentMain
                                            font.family: "monospace"
                                            font.pixelSize: 13
                                            elide: Text.ElideMiddle
                                            Layout.fillWidth: true
                                        }
                                        Button {
                                            visible: queryCid !== ""
                                            text: "COPY"
                                            onClicked: copyText(queryCid, "TARGET")
                                            contentItem: Text {
                                                text: parent.text
                                                color: accentMain
                                                font.family: "monospace"
                                                font.pixelSize: 12
                                                font.bold: true
                                                horizontalAlignment: Text.AlignHCenter
                                                verticalAlignment: Text.AlignVCenter
                                            }
                                            background: Rectangle {
                                                implicitWidth: 77
                                                implicitHeight: 30
                                                color: "transparent"
                                                border.color: borderColor
                                                border.width: 1
                                            }
                                        }
                                    }
                                }
                            }

                            Button {
                                Layout.fillWidth: true
                                visible: queryState !== "minted" && queryState !== "in_auction" && queryState !== "auction"
                                enabled: walletConnected && queryState === "available"
                                opacity: enabled ? 1.0 : 0.45
                                text: !walletConnected
                                      ? "CONNECT WALLET TO MINT"
                                      : ("MINT NAMESPACE (" + selectedMintMonths + " MO · " + mintFeeForMonths(selectedMintMonths) + ")")
                                onClicked: executeMint()
                                contentItem: Text {
                                    text: parent.text
                                    color: bgDark
                                    font.family: "monospace"
                                    font.pixelSize: 13
                                    font.bold: true
                                    font.letterSpacing: 1
                                    horizontalAlignment: Text.AlignHCenter
                                    verticalAlignment: Text.AlignVCenter
                                }
                                background: Rectangle {
                                    implicitHeight: 44
                                    color: accentMain
                                }
                            }
                        }
                    }

                    // ═══ [ 02 ] EDIT ROUTING, ALIASES & LIFECYCLE ═══
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: editCol.implicitHeight + 44
                        color: panelBg
                        border.color: editMode !== "idle" ? accentMain : borderColor
                        border.width: 1

                        ColumnLayout {
                            id: editCol
                            anchors.fill: parent
                            anchors.margins: 22
                            spacing: 14

                            RowLayout {
                                Layout.fillWidth: true
                                Text {
                                    text: editMode === "manage"
                                          ? ("[ 02 ] LIFECYCLE, ALIASES & ROUTING :: " + editingOriginalName)
                                          : (editMode === "assign"
                                             ? ("[ 02 ] ROUTE STORAGE FILE :: " + assignPendingFilename.toUpperCase())
                                             : "[ 02 ] LIFECYCLE, ALIASES & ROUTING")
                                    color: accentMain
                                    font.family: "monospace"
                                    font.pixelSize: 14
                                    font.bold: true
                                    font.letterSpacing: 1.5
                                }
                                Item { Layout.fillWidth: true }
                                Button {
                                    visible: editMode !== "idle"
                                    text: "CLOSE"
                                    onClicked: closeEditor()
                                    contentItem: Text {
                                        text: parent.text
                                        color: accentMuted
                                        font.family: "monospace"
                                        font.pixelSize: 12
                                        font.bold: true
                                        horizontalAlignment: Text.AlignHCenter
                                        verticalAlignment: Text.AlignVCenter
                                    }
                                    background: Rectangle {
                                        implicitWidth: 79
                                        implicitHeight: 30
                                        color: "transparent"
                                        border.color: borderColor
                                        border.width: 1
                                    }
                                }
                            }

                            Text {
                                visible: editMode === "idle"
                                text: "Standby — click MANAGE in [ 03 ] PORTFOLIO to edit routing, set Basecamp Primary ID & App Aliases, renew, transfer, or release to auction — or click ROUTE in [ 04 ] STORAGE."
                                color: accentMuted
                                font.family: "monospace"
                                font.pixelSize: 13
                                wrapMode: Text.Wrap
                                Layout.fillWidth: true
                            }

                            // ASSIGN MODE (FROM [ 04 ])
                            ColumnLayout {
                                visible: editMode === "assign"
                                Layout.fillWidth: true
                                spacing: 12

                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: pendCol.implicitHeight + 18
                                    color: inputBg
                                    border.color: borderColor
                                    border.width: 1
                                    ColumnLayout {
                                        id: pendCol
                                        anchors.fill: parent
                                        anchors.margins: 9
                                        spacing: 3
                                        Text {
                                            text: "SELECTED STORAGE FILE: " + assignPendingFilename
                                            color: accentMain
                                            font.family: "monospace"
                                            font.pixelSize: 13
                                            font.bold: true
                                        }
                                        Text {
                                            text: "CID: " + assignPendingCid
                                            color: accentMuted
                                            font.family: "monospace"
                                            font.pixelSize: 12
                                            elide: Text.ElideMiddle
                                            Layout.fillWidth: true
                                        }
                                    }
                                }

                                Rectangle {
                                    Layout.fillWidth: true
                                    visible: !walletConnected
                                    implicitHeight: noWalletRow.implicitHeight + 20
                                    color: warnBg
                                    border.color: warnBorder
                                    border.width: 1
                                    RowLayout {
                                        id: noWalletRow
                                        anchors.fill: parent
                                        anchors.margins: 10
                                        spacing: 12
                                        Text {
                                            Layout.fillWidth: true
                                            text: "Connect your Basecamp Wallet first to view your unrouted names and route '" + assignPendingFilename + "'."
                                            color: warnText
                                            font.family: "monospace"
                                            font.pixelSize: 13
                                            font.bold: true
                                            wrapMode: Text.Wrap
                                        }
                                        Button {
                                            text: "CONNECT WALLET"
                                            onClicked: toggleWallet()
                                            contentItem: Text {
                                                text: parent.text
                                                color: bgDark
                                                font.family: "monospace"
                                                font.pixelSize: 12
                                                font.bold: true
                                                horizontalAlignment: Text.AlignHCenter
                                                verticalAlignment: Text.AlignVCenter
                                            }
                                            background: Rectangle {
                                                implicitWidth: 149
                                                implicitHeight: 36
                                                color: accentMain
                                            }
                                        }
                                    }
                                }

                                Rectangle {
                                    Layout.fillWidth: true
                                    visible: walletConnected && unroutedNamesList.length === 0
                                    implicitHeight: noUnroutedRow.implicitHeight + 22
                                    color: warnBg
                                    border.color: warnBorder
                                    border.width: 1
                                    RowLayout {
                                        id: noUnroutedRow
                                        anchors.fill: parent
                                        anchors.margins: 11
                                        spacing: 12
                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 3
                                            Text {
                                                text: "NO UNROUTED NAMES AVAILABLE"
                                                color: warnText
                                                font.family: "monospace"
                                                font.pixelSize: 13
                                                font.bold: true
                                            }
                                            Text {
                                                text: "Mint a new namespace first before routing '" + assignPendingFilename + "'."
                                                color: warnText
                                                font.family: "monospace"
                                                font.pixelSize: 13
                                                wrapMode: Text.Wrap
                                                Layout.fillWidth: true
                                            }
                                        }
                                        Button {
                                            text: "MINT WITH THIS CID ->"
                                            onClicked: sendPendingCidToMint()
                                            contentItem: Text {
                                                text: parent.text
                                                color: bgDark
                                                font.family: "monospace"
                                                font.pixelSize: 12
                                                font.bold: true
                                                horizontalAlignment: Text.AlignHCenter
                                                verticalAlignment: Text.AlignVCenter
                                            }
                                            background: Rectangle {
                                                implicitWidth: 194
                                                implicitHeight: 38
                                                color: accentMain
                                            }
                                        }
                                    }
                                }

                                ColumnLayout {
                                    visible: walletConnected && unroutedNamesList.length > 0
                                    Layout.fillWidth: true
                                    spacing: 8

                                    Text {
                                        text: "SELECT UNROUTED NAMESPACE OWNED BY YOUR WALLET (" + unroutedNamesList.length + ")"
                                        color: accentMuted
                                        font.family: "monospace"
                                        font.pixelSize: 12
                                        font.bold: true
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 10

                                        ComboBox {
                                            id: assignNameCombo
                                            Layout.fillWidth: true
                                            implicitHeight: 44
                                            model: unroutedNamesList

                                            contentItem: Text {
                                                leftPadding: 12
                                                rightPadding: 28
                                                text: assignNameCombo.displayText
                                                font.family: "monospace"
                                                font.pixelSize: 14
                                                font.bold: true
                                                color: accentMain
                                                verticalAlignment: Text.AlignVCenter
                                                elide: Text.ElideRight
                                            }

                                            background: Rectangle {
                                                color: inputBg
                                                border.color: assignNameCombo.activeFocus ? accentMain : borderColor
                                                border.width: 1
                                            }

                                            delegate: ItemDelegate {
                                                width: assignNameCombo.width
                                                height: 42
                                                contentItem: Text {
                                                    text: modelData
                                                    color: highlighted ? bgDark : accentMain
                                                    font.family: "monospace"
                                                    font.pixelSize: 14
                                                    font.bold: highlighted
                                                    verticalAlignment: Text.AlignVCenter
                                                }
                                                background: Rectangle {
                                                    color: highlighted ? accentMain : panelBg
                                                }
                                                highlighted: assignNameCombo.highlightedIndex === index
                                            }

                                            popup: Popup {
                                                y: assignNameCombo.height - 1
                                                width: assignNameCombo.width
                                                implicitHeight: Math.min(200, contentItem.implicitHeight + 2)
                                                padding: 1

                                                contentItem: ListView {
                                                    clip: true
                                                    implicitHeight: contentHeight
                                                    model: assignNameCombo.popup.visible ? assignNameCombo.delegateModel : null
                                                    currentIndex: assignNameCombo.highlightedIndex
                                                }

                                                background: Rectangle {
                                                    color: panelBg
                                                    border.color: accentMain
                                                    border.width: 1
                                                }
                                            }
                                        }

                                        Button {
                                            text: "ASSIGN & ROUTE CID"
                                            onClicked: confirmAssignRoute()
                                            contentItem: Text {
                                                text: parent.text
                                                color: bgDark
                                                font.family: "monospace"
                                                font.pixelSize: 13
                                                font.bold: true
                                                horizontalAlignment: Text.AlignHCenter
                                                verticalAlignment: Text.AlignVCenter
                                            }
                                            background: Rectangle {
                                                implicitWidth: 202
                                                implicitHeight: 44
                                                color: accentMain
                                            }
                                        }
                                    }
                                }
                            }

                            // MANAGE MODE (FROM [ 03 ] — FULL LIFECYCLE + ALIASES + ROUTING)
                            ColumnLayout {
                                visible: editMode === "manage"
                                Layout.fillWidth: true
                                spacing: 14

                                // Status & Primary Identity Strip
                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: statRow.implicitHeight + 20
                                    color: editingInGrace ? warnBg : inputBg
                                    border.color: editingInGrace ? warnBorder : borderColor
                                    border.width: 1

                                    RowLayout {
                                        id: statRow
                                        anchors.fill: parent
                                        anchors.margins: 10
                                        spacing: 10

                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 2
                                            Text {
                                                text: "" + editingOriginalName + (editingInGrace ? "  [ 14-DAY GRACE PERIOD ]" : "  [ ACTIVE ]")
                                                color: editingInGrace ? warnText : accentMain
                                                font.family: "monospace"
                                                font.pixelSize: 15
                                                font.bold: true
                                            }
                                            Text {
                                                text: editingInGrace
                                                      ? "Expired on " + editingExpiresLabel + " — renew within 14 days or ownership auto-transfers to AUCTION."
                                                      : ("Expires: " + editingExpiresLabel + "  |  14-day owner-only renewal grace period applies after expiry.")
                                                color: editingInGrace ? warnText : accentMuted
                                                font.family: "monospace"
                                                font.pixelSize: 12
                                                wrapMode: Text.Wrap
                                                Layout.fillWidth: true
                                            }
                                        }

                                        Button {
                                            text: editingIsPrimary ? "PRIMARY ID ★ (CLEAR)" : "SET AS PRIMARY ID"
                                            onClicked: togglePrimaryIdentity()
                                            contentItem: Text {
                                                text: parent.text
                                                color: editingIsPrimary ? okText : accentMain
                                                font.family: "monospace"
                                                font.pixelSize: 12
                                                font.bold: true
                                                horizontalAlignment: Text.AlignHCenter
                                                verticalAlignment: Text.AlignVCenter
                                            }
                                            background: Rectangle {
                                                implicitWidth: 190
                                                implicitHeight: 36
                                                color: editingIsPrimary ? okBg : "transparent"
                                                border.color: editingIsPrimary ? okBorder : borderColor
                                                border.width: 1
                                            }
                                        }
                                    }
                                }

                                // 1. ROUTING & DISCOVERY METADATA
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 8

                                    Text {
                                        text: "A. ROUTING TARGET & GLOBAL SEARCH METADATA"
                                        color: accentMuted
                                        font.family: "monospace"
                                        font.pixelSize: 12
                                        font.bold: true
                                    }

                                    TextField {
                                        id: editCidField
                                        Layout.fillWidth: true
                                        implicitHeight: 42
                                        placeholderText: "PASTE STORAGE CID OR HTTPS:// WEB2 URL..."
                                        placeholderTextColor: placeholderCol
                                        color: accentMain
                                        font.family: "monospace"
                                        font.pixelSize: 14
                                        leftPadding: 10
                                        rightPadding: 10
                                        background: Rectangle {
                                            color: inputBg
                                            border.color: editCidField.activeFocus ? accentMain : borderColor
                                            border.width: 1
                                        }
                                        onAccepted: saveManageChanges()
                                    }

                                    TextField {
                                        id: editSummaryField
                                        Layout.fillWidth: true
                                        implicitHeight: 40
                                        maximumLength: 120
                                        placeholderText: "OPTIONAL GLOBAL SEARCH DESCRIPTION (MAX 120 CHARS)..."
                                        placeholderTextColor: placeholderCol
                                        color: accentMain
                                        font.family: "monospace"
                                        font.pixelSize: 13
                                        leftPadding: 10
                                        rightPadding: 10
                                        background: Rectangle {
                                            color: inputBg
                                            border.color: editSummaryField.activeFocus ? accentMain : borderColor
                                            border.width: 1
                                        }
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 6

                                        Text {
                                            text: "CATEGORY:"
                                            color: accentMuted
                                            font.family: "monospace"
                                            font.pixelSize: 12
                                            font.bold: true
                                        }

                                        Repeater {
                                            model: ["SITE", "APP", "MEDIA", "DOCS", "PROFILE"]
                                            delegate: Button {
                                                text: modelData
                                                onClicked: editingCategory = modelData
                                                contentItem: Text {
                                                    text: parent.text
                                                    color: editingCategory === modelData ? bgDark : accentMain
                                                    font.family: "monospace"
                                                    font.pixelSize: 11
                                                    font.bold: true
                                                    horizontalAlignment: Text.AlignHCenter
                                                    verticalAlignment: Text.AlignVCenter
                                                }
                                                background: Rectangle {
                                                    implicitWidth: 82
                                                    implicitHeight: 32
                                                    color: editingCategory === modelData ? accentMain : "transparent"
                                                    border.color: editingCategory === modelData ? accentMain : borderColor
                                                    border.width: 1
                                                }
                                            }
                                        }

                                        Item { Layout.fillWidth: true }

                                        Button {
                                            text: "SAVE ROUTING & META"
                                            onClicked: saveManageChanges()
                                            contentItem: Text {
                                                text: parent.text
                                                color: bgDark
                                                font.family: "monospace"
                                                font.pixelSize: 12
                                                font.bold: true
                                                horizontalAlignment: Text.AlignHCenter
                                                verticalAlignment: Text.AlignVCenter
                                            }
                                            background: Rectangle {
                                                implicitWidth: 194
                                                implicitHeight: 38
                                                color: accentMain
                                            }
                                        }
                                    }
                                }

                                Rectangle { Layout.fillWidth: true; height: 1; color: dividerColor }

                                // 2. BASECAMP APP ALIASES (SUB-RECORDS FOR WALLET / CHAT / MAIL / CUSTOM)
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 8

                                    Text {
                                        text: "B. BASECAMP APP ALIASES (INHERITS PARENT EXPIRY & TRANSFER)"
                                        color: accentMuted
                                        font.family: "monospace"
                                        font.pixelSize: 12
                                        font.bold: true
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8

                                        TextField {
                                            id: aliasWalletField
                                            Layout.fillWidth: true
                                            implicitHeight: 40
                                            placeholderText: "wallet: LEZ PAYMENT ADDRESS"
                                            placeholderTextColor: placeholderCol
                                            color: accentMain
                                            font.family: "monospace"
                                            font.pixelSize: 13
                                            leftPadding: 8
                                            rightPadding: 8
                                            background: Rectangle { color: inputBg; border.color: borderColor; border.width: 1 }
                                        }

                                        TextField {
                                            id: aliasChatField
                                            Layout.fillWidth: true
                                            implicitHeight: 40
                                            placeholderText: "chat: WAKU / CHAT HANDLE"
                                            placeholderTextColor: placeholderCol
                                            color: accentMain
                                            font.family: "monospace"
                                            font.pixelSize: 13
                                            leftPadding: 8
                                            rightPadding: 8
                                            background: Rectangle { color: inputBg; border.color: borderColor; border.width: 1 }
                                        }

                                        TextField {
                                            id: aliasMailField
                                            Layout.fillWidth: true
                                            implicitHeight: 40
                                            placeholderText: "mail: D-MAIL ENDPOINT"
                                            placeholderTextColor: placeholderCol
                                            color: accentMain
                                            font.family: "monospace"
                                            font.pixelSize: 13
                                            leftPadding: 8
                                            rightPadding: 8
                                            background: Rectangle { color: inputBg; border.color: borderColor; border.width: 1 }
                                        }
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8

                                        TextField {
                                            id: customAliasKeyField
                                            Layout.preferredWidth: 195
                                            implicitHeight: 40
                                            placeholderText: "CUSTOM KEY (E.G. PAY)"
                                            placeholderTextColor: placeholderCol
                                            color: accentMain
                                            font.family: "monospace"
                                            font.pixelSize: 13
                                            leftPadding: 8
                                            rightPadding: 8
                                            background: Rectangle { color: inputBg; border.color: borderColor; border.width: 1 }
                                        }

                                        TextField {
                                            id: customAliasValField
                                            Layout.fillWidth: true
                                            implicitHeight: 40
                                            placeholderText: "VALUE (ADDRESS, PUBKEY, OR APP ENDPOINT)..."
                                            placeholderTextColor: placeholderCol
                                            color: accentMain
                                            font.family: "monospace"
                                            font.pixelSize: 13
                                            leftPadding: 8
                                            rightPadding: 8
                                            background: Rectangle { color: inputBg; border.color: borderColor; border.width: 1 }
                                        }

                                        Button {
                                            text: "SAVE ALIASES"
                                            onClicked: saveBasecampAliases()
                                            contentItem: Text {
                                                text: parent.text
                                                color: accentMain
                                                font.family: "monospace"
                                                font.pixelSize: 12
                                                font.bold: true
                                                horizontalAlignment: Text.AlignHCenter
                                                verticalAlignment: Text.AlignVCenter
                                            }
                                            background: Rectangle {
                                                implicitWidth: 142
                                                implicitHeight: 40
                                                color: "transparent"
                                                border.color: accentMain
                                                border.width: 1
                                            }
                                        }
                                    }

                                    // Active Aliases List
                                    Repeater {
                                        model: editAliasesModel
                                        delegate: Rectangle {
                                            Layout.fillWidth: true
                                            height: 35
                                            color: inputBg
                                            border.color: dividerColor
                                            border.width: 1

                                            RowLayout {
                                                anchors.fill: parent
                                                anchors.leftMargin: 10
                                                anchors.rightMargin: 8
                                                spacing: 8

                                                Text {
                                                    text: model.aliasKey.toUpperCase() + "." + editingOriginalName + "  ->"
                                                    color: okText
                                                    font.family: "monospace"
                                                    font.pixelSize: 12
                                                    font.bold: true
                                                }
                                                Text {
                                                    text: model.aliasVal
                                                    color: accentMain
                                                    font.family: "monospace"
                                                    font.pixelSize: 12
                                                    elide: Text.ElideMiddle
                                                    Layout.fillWidth: true
                                                }
                                                Button {
                                                    text: "REMOVE"
                                                    onClicked: removeAliasKey(model.aliasKey)
                                                    contentItem: Text {
                                                        text: parent.text
                                                        color: errText
                                                        font.family: "monospace"
                                                        font.pixelSize: 11
                                                        font.bold: true
                                                        horizontalAlignment: Text.AlignHCenter
                                                        verticalAlignment: Text.AlignVCenter
                                                    }
                                                    background: Rectangle {
                                                        implicitWidth: 70
                                                        implicitHeight: 26
                                                        color: "transparent"
                                                        border.color: borderColor
                                                        border.width: 1
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                Rectangle { Layout.fillWidth: true; height: 1; color: dividerColor }

                                // 3. LIFECYCLE CONTROLS (RENEW / TRANSFER / COMPULSORY AUCTION RELEASE)
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 10

                                    Text {
                                        text: "C. LIFECYCLE CONTROLS (RENEW · TRANSFER · RELEASE TO AUCTION)"
                                        color: accentMuted
                                        font.family: "monospace"
                                        font.pixelSize: 12
                                        font.bold: true
                                    }

                                    // Renew Bar
                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8

                                        Text {
                                            text: "RENEW TERM:"
                                            color: accentMain
                                            font.family: "monospace"
                                            font.pixelSize: 12
                                            font.bold: true
                                        }

                                        Repeater {
                                            model: [
                                                { months: 3, label: "+3 MO · " + mintFeeForMonths(3) },
                                                { months: 6, label: "+6 MO · " + mintFeeForMonths(6) },
                                                { months: 12, label: "+12 MO · " + mintFeeForMonths(12) }
                                            ]
                                            delegate: Button {
                                                text: modelData.label
                                                onClicked: renewManagedNamespace(modelData.months)
                                                contentItem: Text {
                                                    text: parent.text
                                                    color: okText
                                                    font.family: "monospace"
                                                    font.pixelSize: 12
                                                    font.bold: true
                                                    horizontalAlignment: Text.AlignHCenter
                                                    verticalAlignment: Text.AlignVCenter
                                                }
                                                background: Rectangle {
                                                    implicitWidth: 146
                                                    implicitHeight: 36
                                                    color: okBg
                                                    border.color: okBorder
                                                    border.width: 1
                                                }
                                            }
                                        }

                                        Item { Layout.fillWidth: true }
                                    }

                                    // Transfer Ownership Row
                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8

                                        TextField {
                                            id: editTransferField
                                            Layout.fillWidth: true
                                            implicitHeight: 40
                                            placeholderText: "TRANSFER OWNERSHIP TO RECIPIENT LEZ ADDRESS..."
                                            placeholderTextColor: placeholderCol
                                            color: accentMain
                                            font.family: "monospace"
                                            font.pixelSize: 13
                                            leftPadding: 10
                                            rightPadding: 10
                                            background: Rectangle { color: inputBg; border.color: borderColor; border.width: 1 }
                                        }

                                        Button {
                                            text: "TRANSFER NAME"
                                            onClicked: transferManagedNamespace()
                                            contentItem: Text {
                                                text: parent.text
                                                color: accentMain
                                                font.family: "monospace"
                                                font.pixelSize: 12
                                                font.bold: true
                                                horizontalAlignment: Text.AlignHCenter
                                                verticalAlignment: Text.AlignVCenter
                                            }
                                            background: Rectangle {
                                                implicitWidth: 154
                                                implicitHeight: 40
                                                color: "transparent"
                                                border.color: accentMain
                                                border.width: 1
                                            }
                                        }
                                    }

                                    // Compulsory Release to Auction Row
                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8

                                        Text {
                                            text: "START BID (MIN 20 LEZ):"
                                            color: accentMuted
                                            font.family: "monospace"
                                            font.pixelSize: 12
                                            font.bold: true
                                        }

                                        TextField {
                                            id: editReleaseBidField
                                            Layout.preferredWidth: 105
                                            implicitHeight: 40
                                            text: "20"
                                            color: accentMain
                                            font.family: "monospace"
                                            font.pixelSize: 14
                                            font.bold: true
                                            leftPadding: 10
                                            rightPadding: 10
                                            background: Rectangle { color: inputBg; border.color: borderColor; border.width: 1 }
                                        }

                                        Button {
                                            Layout.fillWidth: true
                                            text: "RELEASE TO AUCTION (" + currentWalletMonthlyReleases + "/3 THIS MO · 10% / 15 LEZ FEE)"
                                            onClicked: releaseManagedToAuction()
                                            contentItem: Text {
                                                text: parent.text
                                                color: warnText
                                                font.family: "monospace"
                                                font.pixelSize: 12
                                                font.bold: true
                                                horizontalAlignment: Text.AlignHCenter
                                                verticalAlignment: Text.AlignVCenter
                                            }
                                            background: Rectangle {
                                                implicitHeight: 40
                                                color: warnBg
                                                border.color: warnBorder
                                                border.width: 1
                                            }
                                        }
                                    }

                                    // Testnet Lifecycle Simulators
                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8

                                        Text {
                                            text: "TESTNET SIMULATOR:"
                                            color: accentMuted
                                            font.family: "monospace"
                                            font.pixelSize: 11
                                            font.bold: true
                                        }

                                        Button {
                                            text: "TEST: 14D GRACE"
                                            onClicked: simulateGracePeriod()
                                            contentItem: Text {
                                                text: parent.text
                                                color: accentMuted
                                                font.family: "monospace"
                                                font.pixelSize: 11
                                                font.bold: true
                                                horizontalAlignment: Text.AlignHCenter
                                                verticalAlignment: Text.AlignVCenter
                                            }
                                            background: Rectangle {
                                                implicitWidth: 142
                                                implicitHeight: 30
                                                color: "transparent"
                                                border.color: borderColor
                                                border.width: 1
                                            }
                                        }

                                        Button {
                                            text: "TEST: EXPIRE -> AUCTION"
                                            onClicked: simulateExpireToAuction()
                                            contentItem: Text {
                                                text: parent.text
                                                color: errText
                                                font.family: "monospace"
                                                font.pixelSize: 11
                                                font.bold: true
                                                horizontalAlignment: Text.AlignHCenter
                                                verticalAlignment: Text.AlignVCenter
                                            }
                                            background: Rectangle {
                                                implicitWidth: 190
                                                implicitHeight: 30
                                                color: "transparent"
                                                border.color: borderColor
                                                border.width: 1
                                            }
                                        }

                                        Item { Layout.fillWidth: true }
                                    }
                                }
                            }
                        }
                    }

                    // ═══ [ 03 ] MY SOVEREIGN PORTFOLIO ═══
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: portCol.implicitHeight + 44
                        color: panelBg
                        border.color: borderColor
                        border.width: 1

                        ColumnLayout {
                            id: portCol
                            anchors.fill: parent
                            anchors.margins: 22
                            spacing: 10

                            Text {
                                text: "[ 03 ] MY SOVEREIGN PORTFOLIO (" + portfolioModel.count + ")"
                                color: accentMain
                                font.family: "monospace"
                                font.pixelSize: 14
                                font.bold: true
                                font.letterSpacing: 1.5
                            }

                            Text {
                                visible: !walletConnected
                                text: "Connect Basecamp Wallet to view your minted namespaces and routed targets."
                                color: accentMuted
                                font.family: "monospace"
                                font.pixelSize: 13
                            }

                            Text {
                                visible: walletConnected && portfolioModel.count === 0
                                text: "No namespaces minted yet. Mint one in [ 01 ] above."
                                color: accentMuted
                                font.family: "monospace"
                                font.pixelSize: 13
                            }

                            Repeater {
                                model: portfolioModel
                                delegate: Rectangle {
                                    Layout.fillWidth: true
                                    height: 68
                                    color: inputBg
                                    border.color: model.inGrace ? warnBorder : ((editMode === "manage" && editingOriginalName === model.domain) ? accentMain : borderColor)
                                    border.width: 1

                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: 12
                                        anchors.rightMargin: 10
                                        spacing: 10

                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 3

                                            RowLayout {
                                                spacing: 6
                                                Text {
                                                    text: model.domain
                                                    color: accentMain
                                                    font.family: "monospace"
                                                    font.pixelSize: 14
                                                    font.bold: true
                                                }
                                                Rectangle {
                                                    visible: model.isPrimary
                                                    color: okBg
                                                    border.color: okBorder
                                                    border.width: 1
                                                    implicitWidth: pPrimTag.implicitWidth + 8
                                                    implicitHeight: 22
                                                    Text {
                                                        id: pPrimTag
                                                        anchors.centerIn: parent
                                                        text: "PRIMARY ★"
                                                        color: okText
                                                        font.family: "monospace"
                                                        font.pixelSize: 10
                                                        font.bold: true
                                                    }
                                                }
                                                Rectangle {
                                                    visible: model.targetType !== "NONE"
                                                    color: model.targetType === "SYSTEM" ? purpleBg : (model.targetType === "WEB2" ? web2Bg : okBg)
                                                    border.color: model.targetType === "SYSTEM" ? purpleBorder : (model.targetType === "WEB2" ? web2Border : okBorder)
                                                    border.width: 1
                                                    implicitWidth: pTypeTag.implicitWidth + 10
                                                    implicitHeight: 22
                                                    Text {
                                                        id: pTypeTag
                                                        anchors.centerIn: parent
                                                        text: model.targetType === "SYSTEM" ? "SYSTEM" : (model.targetType === "WEB2" ? "WEB2" : "STORAGE")
                                                        color: model.targetType === "SYSTEM" ? purpleText : (model.targetType === "WEB2" ? web2Text : okText)
                                                        font.family: "monospace"
                                                        font.pixelSize: 11
                                                        font.bold: true
                                                    }
                                                }
                                                Rectangle {
                                                    visible: model.inGrace
                                                    color: warnBg
                                                    border.color: warnBorder
                                                    border.width: 1
                                                    implicitWidth: pGrTag.implicitWidth + 8
                                                    implicitHeight: 22
                                                    Text {
                                                        id: pGrTag
                                                        anchors.centerIn: parent
                                                        text: "14D GRACE"
                                                        color: warnText
                                                        font.family: "monospace"
                                                        font.pixelSize: 10
                                                        font.bold: true
                                                    }
                                                }
                                                Rectangle {
                                                    visible: model.aliasCount > 0
                                                    color: "transparent"
                                                    border.color: borderColor
                                                    border.width: 1
                                                    implicitWidth: pAlTag.implicitWidth + 8
                                                    implicitHeight: 22
                                                    Text {
                                                        id: pAlTag
                                                        anchors.centerIn: parent
                                                        text: model.aliasCount + (model.aliasCount === 1 ? " ALIAS" : " ALIASES")
                                                        color: accentMuted
                                                        font.family: "monospace"
                                                        font.pixelSize: 10
                                                        font.bold: true
                                                    }
                                                }
                                                Text {
                                                    text: "EXP " + model.expiresLabel
                                                    color: accentMuted
                                                    font.family: "monospace"
                                                    font.pixelSize: 11
                                                }
                                            }

                                            Text {
                                                text: model.cid === "" ? "[ UNROUTED ]" : model.cid
                                                color: model.cid === "" ? warnBorder : accentMuted
                                                font.family: "monospace"
                                                font.pixelSize: 12
                                                elide: Text.ElideMiddle
                                                Layout.fillWidth: true
                                            }
                                        }

                                        Button {
                                            text: "OPEN"
                                            onClicked: openNamespaceEntry(model.domain)
                                            contentItem: Text {
                                                text: parent.text
                                                color: bgDark
                                                font.family: "monospace"
                                                font.pixelSize: 12
                                                font.bold: true
                                                horizontalAlignment: Text.AlignHCenter
                                                verticalAlignment: Text.AlignVCenter
                                            }
                                            background: Rectangle {
                                                implicitWidth: 77
                                                implicitHeight: 34
                                                color: accentMain
                                            }
                                        }

                                        Button {
                                            visible: model.targetType !== "SYSTEM"
                                            text: "MANAGE"
                                            onClicked: openManage(model.domain)
                                            contentItem: Text {
                                                text: parent.text
                                                color: accentMain
                                                font.family: "monospace"
                                                font.pixelSize: 12
                                                font.bold: true
                                                horizontalAlignment: Text.AlignHCenter
                                                verticalAlignment: Text.AlignVCenter
                                            }
                                            background: Rectangle {
                                                implicitWidth: 94
                                                implicitHeight: 34
                                                color: parent.hovered ? dividerColor : "transparent"
                                                border.color: borderColor
                                                border.width: 1
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // ═══ [ 04 ] LIVE STORAGE CIDS ═══
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: storCol.implicitHeight + 44
                        color: panelBg
                        border.color: borderColor
                        border.width: 1

                        ColumnLayout {
                            id: storCol
                            anchors.fill: parent
                            anchors.margins: 22
                            spacing: 10

                            Text {
                                text: "[ 04 ] LIVE STORAGE CIDS (" + unroutedStorageModel.count + " UNROUTED)"
                                color: accentMain
                                font.family: "monospace"
                                font.pixelSize: 14
                                font.bold: true
                                font.letterSpacing: 1.5
                            }

                            Text {
                                visible: unroutedStorageModel.count === 0
                                text: rawStorageItems.length === 0 ? "No files synced from Storage yet." : "All synced Storage files are already routed in [ 03 ] PORTFOLIO."
                                color: accentMuted
                                font.family: "monospace"
                                font.pixelSize: 13
                            }

                            Repeater {
                                model: unroutedStorageModel
                                delegate: Rectangle {
                                    Layout.fillWidth: true
                                    height: 64
                                    color: inputBg
                                    border.color: (editMode === "assign" && assignPendingCid === model.cid) ? accentMain : borderColor
                                    border.width: 1

                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: 12
                                        anchors.rightMargin: 10
                                        spacing: 10

                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 2
                                            Text {
                                                text: model.filename + "   [" + model.meta + "]"
                                                color: accentMain
                                                font.family: "monospace"
                                                font.pixelSize: 13
                                                font.bold: true
                                                elide: Text.ElideRight
                                                Layout.fillWidth: true
                                            }
                                            Text {
                                                text: model.cid
                                                color: accentMuted
                                                font.family: "monospace"
                                                font.pixelSize: 12
                                                elide: Text.ElideMiddle
                                                Layout.fillWidth: true
                                            }
                                        }

                                        Button {
                                            text: "ROUTE"
                                            onClicked: openAssignFromStorage(model.cid, model.filename)
                                            contentItem: Text {
                                                text: parent.text
                                                color: bgDark
                                                font.family: "monospace"
                                                font.pixelSize: 12
                                                font.bold: true
                                                horizontalAlignment: Text.AlignHCenter
                                                verticalAlignment: Text.AlignVCenter
                                            }
                                            background: Rectangle {
                                                implicitWidth: 94
                                                implicitHeight: 34
                                                color: accentMain
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // RIGHT COLUMN: TELEMETRY & TERMINAL LOG
            ColumnLayout {
                Layout.fillWidth: false
                Layout.preferredWidth: 385
                Layout.minimumWidth: 355
                Layout.maximumWidth: 420
                Layout.fillHeight: true
                spacing: 18

                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: sysCol.implicitHeight + 44
                    color: panelBg
                    border.color: borderColor
                    border.width: 1

                    ColumnLayout {
                        id: sysCol
                        anchors.fill: parent
                        anchors.margins: 22
                        spacing: 10

                        Text {
                            text: "[ SYS ] TELEMETRY"
                            color: accentMain
                            font.family: "monospace"
                            font.pixelSize: 15
                            font.bold: true
                            font.letterSpacing: 1.5
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            Text { text: "WALLET"; color: accentMuted; font.family: "monospace"; font.pixelSize: 14 }
                            Item { Layout.fillWidth: true }
                            Text { text: walletConnected ? "CONNECTED" : "OFFLINE"; color: walletConnected ? okText : accentMuted; font.family: "monospace"; font.pixelSize: 14; font.bold: true }
                        }

                        Rectangle { Layout.fillWidth: true; height: 1; color: dividerColor }

                        RowLayout {
                            Layout.fillWidth: true
                            Text { text: "PRIMARY ID"; color: accentMuted; font.family: "monospace"; font.pixelSize: 14 }
                            Item { Layout.fillWidth: true }
                            Text { text: currentPrimaryName !== "" ? ("" + currentPrimaryName) : "UNSET"; color: currentPrimaryName !== "" ? okText : accentMuted; font.family: "monospace"; font.pixelSize: 14; font.bold: true }
                        }

                        Rectangle { Layout.fillWidth: true; height: 1; color: dividerColor }

                        RowLayout {
                            Layout.fillWidth: true
                            Text { text: "BALANCE"; color: accentMuted; font.family: "monospace"; font.pixelSize: 14 }
                            Item { Layout.fillWidth: true }
                            Text { text: walletConnected ? walletBalance : "--"; color: accentMain; font.family: "monospace"; font.pixelSize: 14; font.bold: true }
                        }

                        Rectangle { Layout.fillWidth: true; height: 1; color: dividerColor }

                        RowLayout {
                            Layout.fillWidth: true
                            Text { text: "LEZ BLOCK"; color: accentMuted; font.family: "monospace"; font.pixelSize: 14 }
                            Item { Layout.fillWidth: true }
                            Text { text: walletConnected ? lezSyncStatus : "--"; color: accentMain; font.family: "monospace"; font.pixelSize: 14; font.bold: true }
                        }

                        Rectangle { Layout.fillWidth: true; height: 1; color: dividerColor }

                        RowLayout {
                            Layout.fillWidth: true
                            Text { text: "OWNED / ROUTED"; color: accentMuted; font.family: "monospace"; font.pixelSize: 14 }
                            Item { Layout.fillWidth: true }
                            Text { text: ownedCount + " / " + routedCount; color: accentMain; font.family: "monospace"; font.pixelSize: 14; font.bold: true }
                        }

                        Rectangle { Layout.fillWidth: true; height: 1; color: dividerColor }

                        RowLayout {
                            Layout.fillWidth: true
                            Text { text: "LIVE AUCTIONS"; color: accentMuted; font.family: "monospace"; font.pixelSize: 14 }
                            Item { Layout.fillWidth: true }
                            Text { text: String(activeAuctionCount); color: purpleText; font.family: "monospace"; font.pixelSize: 14; font.bold: true }
                        }

                        Rectangle { Layout.fillWidth: true; height: 1; color: dividerColor }

                        RowLayout {
                            Layout.fillWidth: true
                            Text { text: "RELEASE CAP"; color: accentMuted; font.family: "monospace"; font.pixelSize: 14 }
                            Item { Layout.fillWidth: true }
                            Text { text: currentWalletMonthlyReleases + " / 3 MO"; color: currentWalletMonthlyReleases >= 3 ? errText : accentMain; font.family: "monospace"; font.pixelSize: 14; font.bold: true }
                        }

                        Rectangle { Layout.fillWidth: true; height: 1; color: dividerColor }

                        RowLayout {
                            Layout.fillWidth: true
                            Text { text: "TARGET LAYER"; color: accentMuted; font.family: "monospace"; font.pixelSize: 14 }
                            Item { Layout.fillWidth: true }
                            Text { text: (fnsChainConfig && fnsChainConfig.network) ? String(fnsChainConfig.network).toUpperCase() : ((fnsBridgeUrl.indexOf("127.0.0.1") !== -1 || fnsBridgeUrl.indexOf("localhost") !== -1) ? "LEZ LOCALNET" : "LEZ TESTNET"); color: warnBorder; font.family: "monospace"; font.pixelSize: 14; font.bold: true }
                        }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    color: panelBg
                    border.color: borderColor
                    border.width: 1

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 22
                        spacing: 12

                        Text {
                            text: "[ LOG ] OUTPUT STREAM"
                            color: accentMain
                            font.family: "monospace"
                            font.pixelSize: 14
                            font.bold: true
                            font.letterSpacing: 1.5
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            color: termBg
                            border.color: borderColor
                            border.width: 1

                            Flickable {
                                id: logFlick
                                anchors.fill: parent
                                anchors.margins: 10
                                contentWidth: width
                                contentHeight: logTxt.implicitHeight
                                clip: true

                                Text {
                                    id: logTxt
                                    width: logFlick.width
                                    text: logBuffer
                                    color: termText
                                    font.family: "monospace"
                                    font.pixelSize: 13
                                    lineHeight: 1.4
                                    wrapMode: Text.Wrap
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // ═══ FNS BUILT-IN WALLET: TOP-UP & WITHDRAW / SEND LEZ ═══
    Popup {
        id: fnsWalletPopup
        modal: true
        focus: true
        width: 540
        padding: 20
        x: Math.round((parent.width - width) / 2)
        y: Math.round((parent.height - height) / 2)
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

        background: Rectangle {
            color: bgDark
            border.color: borderColor
            border.width: 1
        }

        contentItem: Column {
            spacing: 14
            width: parent.width

            Row {
                width: parent.width
                spacing: 8
                Text {
                    text: "FNS WALLET — RECEIVE & WITHDRAW LEZ"
                    color: accentMain
                    font.family: "monospace"
                    font.pixelSize: 14
                    font.bold: true
                    width: parent.width - 76
                    verticalAlignment: Text.AlignVCenter
                }
                Button {
                    text: "CLOSE"
                    onClicked: fnsWalletPopup.close()
                    contentItem: Text {
                        text: parent.text
                        color: accentMain
                        font.family: "monospace"
                        font.pixelSize: 11
                        font.bold: true
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                    }
                    background: Rectangle {
                        implicitWidth: 68
                        implicitHeight: 28
                        color: parent.hovered ? dividerColor : "transparent"
                        border.color: borderColor
                        border.width: 1
                    }
                }
            }

            Rectangle {
                width: parent.width
                height: 1
                color: dividerColor
            }

            Text {
                width: parent.width
                wrapMode: Text.Wrap
                text: "Built-in FNS Wallet (LEZ v0.2). Copy this address to fund it from your main Basecamp LEZ Wallet, or withdraw auction earnings to any LEZ address below."
                color: termText
                opacity: 0.8
                font.family: "monospace"
                font.pixelSize: 12
                lineHeight: 1.35
            }

            // Receive / Address Card
            Rectangle {
                width: parent.width
                height: addrCol.implicitHeight + 20
                color: dividerColor
                border.color: borderColor
                border.width: 1

                Column {
                    id: addrCol
                    anchors.fill: parent
                    anchors.margins: 10
                    spacing: 6

                    Row {
                        width: parent.width
                        Text {
                            text: "YOUR FNS ADDRESS"
                            color: termText
                            opacity: 0.7
                            font.family: "monospace"
                            font.pixelSize: 11
                            width: parent.width / 2
                        }
                        Text {
                            text: "BALANCE: " + walletBalance
                            color: okText
                            font.family: "monospace"
                            font.pixelSize: 11
                            font.bold: true
                            horizontalAlignment: Text.AlignRight
                            width: parent.width / 2
                        }
                    }

                    Row {
                        width: parent.width
                        spacing: 8
                        Text {
                            text: walletAddress !== "" ? walletAddress : "(not connected)"
                            color: termText
                            font.family: "monospace"
                            font.pixelSize: 11
                            elide: Text.ElideMiddle
                            width: parent.width - 118
                            verticalAlignment: Text.AlignVCenter
                            height: 32
                        }
                        Button {
                            text: "COPY ADDR"
                            enabled: walletAddress !== ""
                            onClicked: {
                                copyText(walletAddress, "FNS Wallet Address")
                                walletSendError = false
                                walletSendStatus = "Copied address. Send LEZ here from your main LEZ Wallet."
                            }
                            contentItem: Text {
                                text: parent.text
                                color: parent.hovered ? bgDark : accentMain
                                font.family: "monospace"
                                font.pixelSize: 11
                                font.bold: true
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                            }
                            background: Rectangle {
                                implicitWidth: 110
                                implicitHeight: 32
                                color: parent.hovered ? accentMain : bgDark
                                border.color: accentMain
                                border.width: 1
                            }
                        }
                    }
                }
            }

            // Send / Withdraw Form
            Text {
                text: "WITHDRAW / SEND LEZ"
                color: accentMain
                font.family: "monospace"
                font.pixelSize: 12
                font.bold: true
            }

            TextField {
                id: sendRecipientInput
                width: parent.width
                height: 36
                placeholderText: "Recipient LEZ address (Public/... or 64-char hex)"
                color: termText
                placeholderTextColor: "#7A8699"
                font.family: "monospace"
                font.pixelSize: 12
                background: Rectangle {
                    color: bgDark
                    border.color: parent.activeFocus ? accentMain : borderColor
                    border.width: 1
                }
            }

            Row {
                width: parent.width
                spacing: 10

                TextField {
                    id: sendAmountInput
                    width: parent.width - 160
                    height: 36
                    placeholderText: "Amount (integer LEZ, e.g. 10)"
                    color: termText
                    placeholderTextColor: "#7A8699"
                    font.family: "monospace"
                    font.pixelSize: 12
                    background: Rectangle {
                        color: bgDark
                        border.color: parent.activeFocus ? accentMain : borderColor
                        border.width: 1
                    }
                }

                Button {
                    width: 150
                    height: 36
                    enabled: !walletSendBusy && walletConnected
                    text: walletSendBusy ? "SENDING..." : "SEND LEZ"
                    onClicked: {
                        var toAddr = sendRecipientInput.text.trim()
                        var amt = parseInt(sendAmountInput.text.trim(), 10)
                        if (!toAddr) {
                            walletSendError = true
                            walletSendStatus = "Enter a recipient LEZ address."
                            return
                        }
                        if (isNaN(amt) || amt <= 0) {
                            walletSendError = true
                            walletSendStatus = "Enter a valid positive amount."
                            return
                        }
                        walletSendBusy = true
                        walletSendError = false
                        walletSendStatus = "Submitting LEZ transfer..."
                        fnsHttpJson("POST", "/wallet/send", {
                            wallet: walletAddress,
                            to: toAddr,
                            amount: amt
                        }, function(ok, data) {
                            walletSendBusy = false
                            if (ok && data && data.success) {
                                walletSendError = false
                                var tx = data.tx_hash ? String(data.tx_hash).substring(0, 16) + "..." : "confirmed"
                                walletSendStatus = "Sent " + amt + " LEZ (tx: " + tx + ")"
                                logTerminal("LEZ WITHDRAW OK: " + amt + " LEZ -> " + toAddr + " (" + tx + ")")
                                sendAmountInput.text = ""
                                fnsBridgeSync(true)
                            } else {
                                walletSendError = true
                                var err = (data && data.error) ? String(data.error) : "Transfer failed"
                                walletSendStatus = "ERR: " + err
                                logTerminal("LEZ WITHDRAW ERR: " + err)
                            }
                        })
                    }
                    contentItem: Text {
                        text: parent.text
                        color: bgDark
                        font.family: "monospace"
                        font.pixelSize: 12
                        font.bold: true
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                    }
                    background: Rectangle {
                        color: parent.enabled ? accentMain : "#3B4454"
                    }
                }
            }

            Text {
                visible: walletSendStatus !== ""
                width: parent.width
                wrapMode: Text.Wrap
                text: walletSendStatus
                color: walletSendError ? "#D93838" : okText
                font.family: "monospace"
                font.pixelSize: 12
            }
        }
    }

    Timer {
        id: wallezPollTimer
        interval: 1000
        repeat: true
        onTriggered: {
            var p = wallezPendingPoll
            if (!p || !p.requestId) {
                wallezPollTimer.stop()
                return
            }
            p.attempts = (p.attempts || 0) + 1
            if (p.attempts > 180) {
                wallezPollTimer.stop()
                wallezPendingPoll = null
                if (wallezProvider) wallezProvider.cleanupApprovalEnvelope(p.requestId)
                if (p.onDone) p.onDone(false, { success: false, error: "Wallez approval timed out" })
                return
            }
            try {
                var raw = logos.callModule("e_wallet_core", "getRequestStatus", [p.requestId])
                var st = (typeof raw === "string") ? JSON.parse(raw || "{}") : (raw || ({}))
                if (!st || !st.status || st.status === "pending_approval" || st.status === "approved") {
                    return
                }
                wallezPollTimer.stop()
                wallezPendingPoll = null
                if (wallezProvider) wallezProvider.cleanupApprovalEnvelope(p.requestId)

                if (st.status === "submitted") {
                    if (p.meta && p.meta.endpoint === "/bid" && p.meta.step === "start_premium_auction") {
                        logTerminal("WALLEZ STEP 1/2 CONFIRMED — proposing bid tx...")
                        submitWallezContractPost("/bid", p.meta.payload, p.onDone)
                        return
                    }
                    if (p.meta && p.meta.payload && p.meta.payload.name) {
                        fnsRawHttpJson("POST", "/index/remember", { name: p.meta.payload.name }, null)
                    }
                    if (p.onDone) p.onDone(true, { success: true, tx_hash: st.tx_hash || "submitted" })
                } else if (st.status === "rejected" || st.status === "cancelled" || st.status === "expired") {
                    if (p.onDone) p.onDone(false, { success: false, error: "Transaction rejected in Wallez" })
                } else {
                    if (p.onDone) p.onDone(false, { success: false, error: st.error || ("Wallez tx status: " + st.status) })
                }
            } catch (e) {
                // Keep polling across transient IPC hiccups
            }
        }
    }

    Loader {
        id: wallezLoader
        anchors.fill: parent
        z: 9999
        active: wallezEnabled
        sourceComponent: wallezKitComponent
        onLoaded: {
            if (wallezOpenOnLoad && item) {
                wallezOpenOnLoad = false
                Qt.callLater(function() {
                    if (wallezLoader.item) wallezLoader.item.openModal()
                })
            }
        }
    }

    Component {
        id: wallezKitComponent
        Item {
            anchors.fill: parent
            property alias provider: innerWallezProvider
            function openModal() {
                innerWallezConnectModal.open()
            }

            WallezKit.Provider {
                id: innerWallezProvider
                dappName: "Logos FNS"
                requestedGrants: ["IdentityRead", "IdentityPropose"]
                onConnected: function(account) {
                    syncFromWallezAccount(account, true)
                }
                onAccountChanged: function(account) {
                    syncFromWallezAccount(account, false)
                }
                onDisconnected: {
                    if (walletMode === "wallez" && walletConnected) {
                        wallezPollTimer.stop()
                        wallezPendingPoll = null
                        walletConnected = false
                        walletMode = "local"
                        walletAddress = ""
                        walletAccountHex = ""
                        walletBalance = "--"
                        lezSyncStatus = "--"
                        walletAccountsList = []
                        if (editMode === "manage") closeEditor()
                        logTerminal("Wallez disconnected.")
                        refreshAll()
                    }
                }
                onErrorOccurred: function(method, message) {
                    if (message) logTerminal("WALLEZ (" + method + "): " + message)
                }
            }

            WallezKit.ConnectModal {
                id: innerWallezConnectModal
                provider: innerWallezProvider
            }
        }
    }
}
