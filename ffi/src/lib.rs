use std::collections::BTreeSet;
use std::ffi::{CStr, CString};
use std::os::raw::c_char;
use std::path::{Path, PathBuf};
use std::str::FromStr;
use std::sync::OnceLock;
use std::time::{SystemTime, UNIX_EPOCH};

use borsh::{BorshDeserialize, BorshSerialize};
use lee_core::account::{AccountId, Actor};
use lee_core::native_token::NATIVE_TOKEN_PROGRAM_ID;
use lee_core::program::PdaSeed;
use serde_json::{json, Map, Value};
use sha2::{Digest, Sha256};
use wallet::config::{SequencerConnectionData, WalletConfigOverrides};
use wallet::program_facades::native_token_transfer::NativeTokenTransfer;
use wallet::program_facades::CreditDelivery;
use wallet::{AccountIdentity, AccountMention, WalletCore};

const DEFAULT_SEQUENCER_URL: &str = "https://testnet.lez.logos.co";
const DEFAULT_PROGRAM_ID_B58: &str = "E4A3k9s8xpCngcUt8MJfsS93Ngrs7BbxhCHzEa4jtGjX";
const ZERO_ACCOUNT: AccountId = AccountId::new([0u8; 32]);

// ============================================================
// Borsh-compatible Logos FNS v0.4.1 State & Message Definitions
// ============================================================

#[derive(Debug, Clone, PartialEq, Eq, BorshSerialize, BorshDeserialize)]
pub struct FnsConfig {
    pub admin: AccountId,
    pub treasury: AccountId,
    pub fee_3m: u64,
    pub fee_6m: u64,
    pub fee_12m: u64,
    pub grace_period_ms: u64,
    pub auction_duration_ms: u64,
    pub anti_snipe_ms: u64,
    pub min_bid_increment: u64,
    pub protocol_auction_reserve: u64,
    pub monthly_release_cap: u8,
    pub paused: bool,
    pub reserved_names_csv: String,
}

#[derive(Debug, Clone, PartialEq, Eq, BorshSerialize, BorshDeserialize)]
pub struct NameRecord {
    pub name: String,
    pub name_hash: [u8; 32],
    pub owner: AccountId,
    pub route_target: String,
    pub description: String,
    pub aliases_csv: String,
    pub minted_at: u64,
    pub expires_at: u64,
    pub in_auction: bool,
}

#[derive(Debug, Clone, PartialEq, Eq, BorshSerialize, BorshDeserialize)]
pub struct AuctionRecord {
    pub name: String,
    pub name_hash: [u8; 32],
    pub seller: AccountId,
    pub highest_bidder: AccountId,
    pub highest_bid: u64,
    pub reserve_price: u64,
    pub started_at: u64,
    pub ends_at: u64,
    pub is_protocol_auction: bool,
    pub active: bool,
}

#[derive(Debug, Clone, PartialEq, Eq, BorshSerialize, BorshDeserialize)]
pub struct UserProfile {
    pub owner: AccountId,
    pub primary_name: String,
    pub release_window_start: u64,
    pub releases_in_window: u8,
}

#[derive(Debug, Clone, PartialEq, Eq, BorshSerialize, BorshDeserialize)]
pub enum FnsState {
    Config(FnsConfig),
    Name(NameRecord),
    Auction(AuctionRecord),
    Profile(UserProfile),
}

#[derive(Debug, Clone, PartialEq, Eq, BorshSerialize, BorshDeserialize)]
pub enum Message {
    InitializeConfig {
        admin: AccountId,
        treasury: AccountId,
        fee_3m: u64,
        fee_6m: u64,
        fee_12m: u64,
        grace_period_ms: u64,
        auction_duration_ms: u64,
        anti_snipe_ms: u64,
        min_bid_increment: u64,
        protocol_auction_reserve: u64,
        monthly_release_cap: u8,
        reserved_names_csv: String,
    },
    UpdateConfig {
        new_admin: AccountId,
        treasury: AccountId,
        fee_3m: u64,
        fee_6m: u64,
        fee_12m: u64,
        grace_period_ms: u64,
        auction_duration_ms: u64,
        anti_snipe_ms: u64,
        min_bid_increment: u64,
        protocol_auction_reserve: u64,
        monthly_release_cap: u8,
        paused: bool,
        reserved_names_csv: String,
    },
    InitProfile,
    SetPrimaryId {
        name_hash: [u8; 32],
        now_ms: u64,
    },
    ClearPrimaryId,
    MintName {
        payer: AccountId,
        name: String,
        name_hash: [u8; 32],
        route_target: String,
        description: String,
        aliases_csv: String,
        term_months: u8,
        now_ms: u64,
    },
    RemintExpiredName {
        payer: AccountId,
        name_hash: [u8; 32],
        route_target: String,
        description: String,
        aliases_csv: String,
        term_months: u8,
        now_ms: u64,
    },
    UpdateRoute {
        name_hash: [u8; 32],
        route_target: String,
        description: String,
        aliases_csv: String,
        now_ms: u64,
    },
    RenewName {
        payer: AccountId,
        name_hash: [u8; 32],
        term_months: u8,
        now_ms: u64,
    },
    TransferName {
        name_hash: [u8; 32],
        new_owner: AccountId,
        now_ms: u64,
    },
    StartPremiumAuction {
        starter: AccountId,
        name: String,
        name_hash: [u8; 32],
        now_ms: u64,
    },
    ReleaseToAuction {
        owner: AccountId,
        name_hash: [u8; 32],
        reserve_price: u64,
        now_ms: u64,
    },
    PlaceBid {
        bidder: AccountId,
        name_hash: [u8; 32],
        bid_amount: u64,
        now_ms: u64,
    },
    SettleAuction {
        name_hash: [u8; 32],
        now_ms: u64,
    },
}

// ============================================================
// PDA & Hashing Helpers
// ============================================================

fn sha256_bytes(bytes: &[u8]) -> [u8; 32] {
    let mut h = Sha256::new();
    h.update(bytes);
    let out = h.finalize();
    let mut arr = [0u8; 32];
    arr.copy_from_slice(&out);
    arr
}

fn seed_from_str(s: &str) -> [u8; 32] {
    let mut out = [0u8; 32];
    let b = s.as_bytes();
    let len = b.len().min(32);
    out[..len].copy_from_slice(&b[..len]);
    out
}

fn combine_pda_seed(prefix: &str, key: &[u8; 32]) -> PdaSeed {
    let p = seed_from_str(prefix);
    let mut buf = [0u8; 64];
    buf[..32].copy_from_slice(&p);
    buf[32..64].copy_from_slice(key);
    PdaSeed::new(sha256_bytes(&buf))
}

fn config_seed() -> PdaSeed {
    PdaSeed::new(seed_from_str("config"))
}

fn config_pda(prog: &AccountId) -> AccountId {
    AccountId::for_public_pda(prog, &config_seed())
}

fn name_seed(nh: &[u8; 32]) -> PdaSeed {
    combine_pda_seed("name", nh)
}

fn name_pda(prog: &AccountId, nh: &[u8; 32]) -> AccountId {
    AccountId::for_public_pda(prog, &name_seed(nh))
}

fn auction_seed(nh: &[u8; 32]) -> PdaSeed {
    combine_pda_seed("auction", nh)
}

fn auction_pda(prog: &AccountId, nh: &[u8; 32]) -> AccountId {
    AccountId::for_public_pda(prog, &auction_seed(nh))
}

fn escrow_seed(nh: &[u8; 32]) -> PdaSeed {
    combine_pda_seed("escrow", nh)
}

fn escrow_pda(prog: &AccountId, nh: &[u8; 32]) -> AccountId {
    AccountId::for_public_pda(prog, &escrow_seed(nh))
}

fn now_ms() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_millis() as u64
}

fn get_runtime() -> &'static tokio::runtime::Runtime {
    static RT: OnceLock<tokio::runtime::Runtime> = OnceLock::new();
    RT.get_or_init(|| {
        tokio::runtime::Builder::new_multi_thread()
            .enable_all()
            .build()
            .expect("tokio runtime")
    })
}

fn account_to_bytes(id: &AccountId) -> [u8; 32] {
    let v = borsh::to_vec(id).unwrap_or_else(|_| vec![0u8; 32]);
    let mut out = [0u8; 32];
    if v.len() == 32 {
        out.copy_from_slice(&v);
    }
    out
}

fn account_to_hex(id: &AccountId) -> String {
    hex::encode(account_to_bytes(id))
}

fn account_to_b58(id: &AccountId) -> String {
    if *id == ZERO_ACCOUNT {
        String::new()
    } else {
        id.to_string()
    }
}

fn parse_account_id(raw: &str) -> Result<AccountId, String> {
    let s = raw.trim().strip_prefix("Public/").unwrap_or(raw.trim());
    let s = s.strip_prefix("0x").unwrap_or(s);
    if s.len() == 64 && s.chars().all(|c| c.is_ascii_hexdigit()) {
        let bytes = hex::decode(s).map_err(|e| format!("hex decode: {e}"))?;
        let arr: [u8; 32] = bytes.try_into().map_err(|_| "expected 32 bytes".to_string())?;
        return Ok(AccountId::new(arr));
    }
    AccountId::from_str(s).map_err(|e| format!("invalid AccountId '{raw}': {e}"))
}

fn url_decode(s: &str) -> String {
    let bytes = s.as_bytes();
    let mut out = Vec::with_capacity(bytes.len());
    let mut i = 0;
    while i < bytes.len() {
        if bytes[i] == b'%' && i + 2 < bytes.len() {
            if let (Ok(s_hex),) = (std::str::from_utf8(&bytes[i + 1..i + 3]),) {
                if let Ok(v) = u8::from_str_radix(s_hex, 16) {
                    out.push(v);
                    i += 3;
                    continue;
                }
            }
        }
        if bytes[i] == b'+' {
            out.push(b' ');
        } else {
            out.push(bytes[i]);
        }
        i += 1;
    }
    String::from_utf8_lossy(&out).into_owned()
}

fn parse_query_param(query: &str, key: &str) -> Option<String> {
    for part in query.split('&') {
        if let Some((k, v)) = part.split_once('=') {
            if k == key {
                return Some(url_decode(v));
            }
        }
    }
    None
}

fn json_u128(v: Option<&Value>, default: u128) -> u128 {
    match v {
        Some(Value::Number(n)) => n.as_u64().map(|x| x as u128).unwrap_or(default),
        Some(Value::String(s)) => s.trim().parse::<u128>().unwrap_or(default),
        _ => default,
    }
}

fn load_index(index_path: &str) -> Vec<String> {
    let p = Path::new(index_path);
    if !p.exists() {
        let seed = vec!["TESTFNS".to_string()];
        let _ = std::fs::write(p, json!({ "names": seed }).to_string());
        return seed;
    }
    let Ok(txt) = std::fs::read_to_string(p) else {
        return vec!["TESTFNS".to_string()];
    };
    let Ok(val) = serde_json::from_str::<Value>(&txt) else {
        return vec!["TESTFNS".to_string()];
    };
    let mut out: Vec<String> = Vec::new();
    if let Some(arr) = val.get("names").and_then(|v| v.as_array()) {
        for item in arr {
            if let Some(s) = item.as_str() {
                let up = s.trim().to_uppercase();
                if !up.is_empty() && !out.contains(&up) {
                    out.push(up);
                }
            }
        }
    } else if let Some(arr) = val.as_array() {
        for item in arr {
            if let Some(s) = item.as_str() {
                let up = s.trim().to_uppercase();
                if !up.is_empty() && !out.contains(&up) {
                    out.push(up);
                }
            }
        }
    }
    if out.is_empty() {
        out.push("TESTFNS".to_string());
    }
    out
}

fn remember_name(index_path: &str, name: &str) {
    let up = name.trim().to_uppercase();
    if up.is_empty() {
        return;
    }
    let mut names = load_index(index_path);
    if !names.contains(&up) {
        names.push(up);
        let _ = std::fs::write(index_path, json!({ "names": names }).to_string());
    }
}

// ============================================================
// JSON Serialization matching Basecamp Main.qml expectations
// ============================================================

fn insert_addr(m: &mut Map<String, Value>, key: &str, id: &AccountId) {
    let b58 = account_to_b58(id);
    let h = account_to_hex(id);
    m.insert(key.to_string(), Value::String(b58.clone()));
    m.insert(format!("{key}_b58"), Value::String(b58));
    m.insert(format!("{key}_hex"), Value::String(h));
}

fn config_to_json(c: &FnsConfig) -> Value {
    let mut m = Map::new();
    insert_addr(&mut m, "admin", &c.admin);
    insert_addr(&mut m, "treasury", &c.treasury);
    m.insert("fee_3m".into(), json!(c.fee_3m));
    m.insert("fee_6m".into(), json!(c.fee_6m));
    m.insert("fee_12m".into(), json!(c.fee_12m));
    m.insert("grace_period_ms".into(), json!(c.grace_period_ms));
    m.insert("auction_duration_ms".into(), json!(c.auction_duration_ms));
    m.insert("anti_snipe_ms".into(), json!(c.anti_snipe_ms));
    m.insert("min_bid_increment".into(), json!(c.min_bid_increment));
    m.insert("protocol_auction_reserve".into(), json!(c.protocol_auction_reserve));
    m.insert("monthly_release_cap".into(), json!(c.monthly_release_cap));
    m.insert("paused".into(), json!(c.paused));
    m.insert("reserved_names_csv".into(), json!(c.reserved_names_csv));
    Value::Object(m)
}

fn name_to_json(r: &NameRecord) -> Value {
    let mut m = Map::new();
    m.insert("name".into(), json!(r.name));
    m.insert("name_hash".into(), json!(hex::encode(r.name_hash)));
    insert_addr(&mut m, "owner", &r.owner);
    m.insert("route_target".into(), json!(r.route_target));
    m.insert("description".into(), json!(r.description));
    m.insert("aliases_csv".into(), json!(r.aliases_csv));
    m.insert("minted_at".into(), json!(r.minted_at));
    m.insert("expires_at".into(), json!(r.expires_at));
    m.insert("in_auction".into(), json!(r.in_auction));
    Value::Object(m)
}

fn auction_to_json(a: &AuctionRecord) -> Value {
    let mut m = Map::new();
    m.insert("name".into(), json!(a.name));
    m.insert("name_hash".into(), json!(hex::encode(a.name_hash)));
    insert_addr(&mut m, "seller", &a.seller);
    insert_addr(&mut m, "highest_bidder", &a.highest_bidder);
    m.insert("highest_bid".into(), json!(a.highest_bid));
    m.insert("reserve_price".into(), json!(a.reserve_price));
    m.insert("started_at".into(), json!(a.started_at));
    m.insert("ends_at".into(), json!(a.ends_at));
    m.insert("is_protocol_auction".into(), json!(a.is_protocol_auction));
    m.insert("active".into(), json!(a.active));
    Value::Object(m)
}

fn profile_to_json(p: &UserProfile) -> Value {
    let mut m = Map::new();
    insert_addr(&mut m, "owner", &p.owner);
    m.insert("primary_name".into(), json!(p.primary_name));
    m.insert("release_window_start".into(), json!(p.release_window_start));
    m.insert("releases_in_window".into(), json!(p.releases_in_window));
    Value::Object(m)
}

// ============================================================
// Wallet & On-Chain Context
// ============================================================

struct Ctx {
    wallet_path: String,
    sequencer_url: String,
    program_id: AccountId,
    program_id_str: String,
    index_path: String,
    password: String,
    prepare_only: bool,
}

impl Ctx {
    fn from_config(cfg_json: &str) -> Result<Self, String> {
        let cfg: Value = serde_json::from_str(cfg_json).unwrap_or_else(|_| json!({}));
        let wallet_path = cfg["wallet_path"]
            .as_str()
            .filter(|s| !s.trim().is_empty())
            .map(|s| s.to_string())
            .or_else(|| std::env::var("LEE_WALLET_HOME_DIR").ok())
            .unwrap_or_else(|| {
                let home = std::env::var("HOME").unwrap_or_else(|_| "/tmp".into());
                format!("{home}/.local/share/Logos/LogosFNS/wallet")
            });

        let raw_seq = cfg["sequencer_url"].as_str().unwrap_or("").trim();
        let sequencer_url = if raw_seq.is_empty() {
            DEFAULT_SEQUENCER_URL.to_string()
        } else {
            raw_seq.to_string()
        };

        let raw_prog = cfg["program_id_hex"].as_str().unwrap_or("").trim();
        let program_id = if raw_prog.is_empty() {
            parse_account_id(DEFAULT_PROGRAM_ID_B58)?
        } else {
            parse_account_id(raw_prog)?
        };
        let program_id_str = program_id.to_string();

        let index_path = cfg["index_path"]
            .as_str()
            .filter(|s| !s.trim().is_empty())
            .map(|s| s.to_string())
            .unwrap_or_else(|| format!("{wallet_path}/../index.json"));

        let password = std::env::var("LEE_WALLET_PASSWORD").unwrap_or_default();

        Ok(Self {
            wallet_path,
            sequencer_url,
            program_id,
            program_id_str,
            index_path,
            password,
            prepare_only: false,
        })
    }

    fn network_label(&self) -> &'static str {
        if self.sequencer_url.contains("127.0.0.1") || self.sequencer_url.contains("localhost") {
            "LEZ LOCALNET"
        } else {
            "LEZ TESTNET"
        }
    }

    fn wallet_paths(&self) -> (PathBuf, PathBuf) {
        let dir = PathBuf::from(&self.wallet_path);
        let _ = std::fs::create_dir_all(&dir);
        let cfg = dir.join("wallet_config.json");
        let storage_json = dir.join("storage.json");
        let storage_alt = dir.join("storage");
        let storage = if storage_json.exists() {
            storage_json
        } else if storage_alt.exists() {
            storage_alt
        } else {
            storage_json
        };
        (cfg, storage)
    }

    fn open_wallet(&self) -> Result<WalletCore<sequencer_service_rpc::SequencerClient>, String> {
        let (cfg_path, storage_path) = self.wallet_paths();
        let make_overrides = || -> Result<Option<WalletConfigOverrides>, String> {
            let parsed_url = self
                .sequencer_url
                .parse()
                .map_err(|e| format!("invalid sequencer_url '{}': {e}", self.sequencer_url))?;
            Ok(Some(WalletConfigOverrides {
                sequencer: Some(SequencerConnectionData {
                    sequencer_addr: parsed_url,
                    basic_auth: None,
                }),
                ..Default::default()
            }))
        };

        if storage_path.exists() {
            match WalletCore::new_update_chain(
                cfg_path.clone(),
                storage_path.clone(),
                make_overrides()?,
                &self.password,
            ) {
                Ok(w) => return Ok(w),
                Err(e) => {
                    let msg = format!("{e}");
                    if !msg.contains("Failed to load storage") {
                        return Err(format!("open wallet: {msg}"));
                    }
                    let bak = storage_path.with_extension("json.legacy.bak");
                    let _ = std::fs::rename(&storage_path, &bak);
                }
            }
        }
        let (mut w, _mnemonic) = WalletCore::new_init_storage(
            cfg_path,
            storage_path,
            make_overrides()?,
            &self.password,
        )
        .map_err(|e| format!("init wallet: {e}"))?;
        let _ = w.create_new_account_public(None);
        w.store_persistent_data()
            .map_err(|e| format!("save new wallet: {e}"))?;
        Ok(w)
    }

    fn fetch_state(&self, account_id: AccountId) -> Result<Option<FnsState>, String> {
        let w = self.open_wallet()?;
        let actor = Actor::new(account_id, self.program_id);
        let acc = get_runtime()
            .block_on(async { w.get_account_view(actor).await })
            .map_err(|e| format!("get_account_view: {e}"))?;
        let Some(acc) = acc else {
            return Ok(None);
        };
        let bytes = acc.data.actor_state(self.program_id).clone().into_inner();
        if bytes.is_empty() {
            return Ok(None);
        }
        let st = FnsState::try_from_slice(&bytes)
            .map_err(|e| format!("decode FnsState ({} bytes): {e}", bytes.len()))?;
        Ok(Some(st))
    }

    fn fetch_config(&self) -> Result<Option<FnsConfig>, String> {
        match self.fetch_state(config_pda(&self.program_id))? {
            Some(FnsState::Config(c)) => Ok(Some(c)),
            _ => Ok(None),
        }
    }

    fn fetch_name(&self, nh: &[u8; 32]) -> Result<Option<NameRecord>, String> {
        match self.fetch_state(name_pda(&self.program_id, nh))? {
            Some(FnsState::Name(n)) => Ok(Some(n)),
            _ => Ok(None),
        }
    }

    fn fetch_auction(&self, nh: &[u8; 32]) -> Result<Option<AuctionRecord>, String> {
        match self.fetch_state(auction_pda(&self.program_id, nh))? {
            Some(FnsState::Auction(a)) => Ok(Some(a)),
            _ => Ok(None),
        }
    }

    fn fetch_profile(&self, owner: AccountId) -> Result<Option<UserProfile>, String> {
        match self.fetch_state(owner)? {
            Some(FnsState::Profile(p)) => Ok(Some(p)),
            _ => Ok(None),
        }
    }

    fn list_accounts(&self) -> Value {
        let cache_key = format!("{}|{}", self.wallet_path, self.sequencer_url);
        if let Some(cached) = get_cached_accounts(&cache_key) {
            return cached;
        }

        let w = match self.open_wallet() {
            Ok(w) => w,
            Err(e) => return json!({ "success": false, "offline": true, "error": e, "accounts": [] }),
        };
        let pub_ids: Vec<(AccountId, String)> = w
            .storage()
            .key_chain()
            .public_account_ids()
            .map(|(aid, ci)| (aid, ci.map(|c| c.to_string()).unwrap_or_default()))
            .collect();

        let (accounts, offline) = get_runtime().block_on(async {
            let mut out: Vec<(u128, Value)> = Vec::new();
            let mut any_ok = false;
            for (aid, path_str) in &pub_ids {
                let addr = aid.to_string();
                let (bal_str, bal_u128, status) = match w.get_account_balance(*aid).await {
                    Ok(bal) => {
                        any_ok = true;
                        let bs = bal.to_string();
                        let bu = bs.parse::<u128>().unwrap_or(0);
                        (bs, bu, if bu > 0 { "active" } else { "uninitialized" })
                    }
                    Err(_) => ("0".to_string(), 0u128, "uninitialized"),
                };
                out.push((
                    bal_u128,
                    json!({
                        "account_id": format!("Public/{addr}"),
                        "address": addr,
                        "label": "",
                        "path": path_str,
                        "status": status,
                        "balance": bal_str,
                    }),
                ));
            }
            if !any_ok {
                if let Some((first_aid, _)) = pub_ids.first() {
                    if w.get_account_public(*first_aid).await.is_ok() {
                        any_ok = true;
                    }
                }
            }
            out.sort_by(|a, b| b.0.cmp(&a.0));
            let sorted: Vec<Value> = out.into_iter().map(|(_, v)| v).collect();
            (sorted, !any_ok)
        });

        let val = json!({ "success": true, "offline": offline, "accounts": accounts });
        if !offline {
            set_cached_accounts(cache_key, val.clone());
        }
        val
    }

    fn cached_balance_for(accts: &Value, addr: &str) -> Option<String> {
        let arr = accts["accounts"].as_array()?;
        for a in arr {
            let id = a["address"]
                .as_str()
                .or_else(|| a["account_id"].as_str().map(|s| s.strip_prefix("Public/").unwrap_or(s)));
            if id == Some(addr) {
                if let Some(b) = a["balance"].as_str() {
                    return Some(b.to_string());
                }
            }
        }
        None
    }

    fn default_wallet(&self, accts: &Value) -> String {
        if let Some(arr) = accts["accounts"].as_array() {
            let mut best_addr = String::new();
            let mut best_bal: u128 = 0;
            for a in arr {
                let addr = a["address"]
                    .as_str()
                    .or_else(|| a["account_id"].as_str().map(|s| s.strip_prefix("Public/").unwrap_or(s)));
                if let Some(addr) = addr {
                    let b = a["balance"].as_str().and_then(|x| x.parse::<u128>().ok()).unwrap_or(0);
                    if b > best_bal {
                        best_bal = b;
                        best_addr = addr.to_string();
                    }
                }
            }
            if !best_addr.is_empty() {
                return best_addr;
            }
            for a in arr {
                if a["status"].as_str() == Some("active") {
                    if let Some(id) = a["account_id"].as_str() {
                        return id.strip_prefix("Public/").unwrap_or(id).to_string();
                    }
                }
            }
            if let Some(first) = arr.first() {
                if let Some(id) = first["account_id"].as_str() {
                    return id.strip_prefix("Public/").unwrap_or(id).to_string();
                }
            }
        }
        String::new()
    }

    fn wallet_balance(&self, addr: &str) -> String {
        let Ok(aid) = parse_account_id(addr) else {
            return "0".to_string();
        };
        let Ok(w) = self.open_wallet() else {
            return "--".to_string();
        };
        match get_runtime().block_on(async { w.get_account_balance(aid).await }) {
            Ok(bal) => bal.to_string(),
            Err(_) => "0".to_string(),
        }
    }

    fn create_account(&self) -> Value {
        let mut w = match self.open_wallet() {
            Ok(w) => w,
            Err(e) => return json!({ "success": false, "error": e }),
        };
        let (aid, _) = w.create_new_account_public(None);
        if let Err(e) = w.store_persistent_data() {
            return json!({ "success": false, "error": format!("save wallet: {e}") });
        }
        json!({ "success": true, "account_id": format!("Public/{aid}") })
    }

    async fn pda_mention(
        &self,
        w: &WalletCore<sequencer_service_rpc::SequencerClient>,
        seed: PdaSeed,
        target_program: AccountId,
    ) -> AccountMention {
        let pda_id = AccountId::for_public_pda(&self.program_id, &seed);
        let exists = matches!(w.get_account_public(pda_id).await, Ok(Some(_)));
        let identity = if exists {
            AccountIdentity::PublicNoSign(pda_id)
        } else {
            AccountIdentity::PublicPda {
                program: self.program_id,
                seed,
            }
        };
        AccountMention {
            identity,
            program_account_id: target_program,
            authorizes: false,
            address_openings: BTreeSet::new(),
        }
    }

    fn mention_sign(aid: AccountId, prog: AccountId) -> AccountMention {
        AccountMention {
            identity: AccountIdentity::Public(aid),
            program_account_id: prog,
            authorizes: true,
            address_openings: BTreeSet::new(),
        }
    }

    fn mention_nosign(aid: AccountId, prog: AccountId) -> AccountMention {
        AccountMention {
            identity: AccountIdentity::PublicNoSign(aid),
            program_account_id: prog,
            authorizes: false,
            address_openings: BTreeSet::new(),
        }
    }

    fn serialize_mention(m: &AccountMention) -> Result<Value, String> {
        let prog_str = if m.program_account_id == NATIVE_TOKEN_PROGRAM_ID {
            "native".to_string()
        } else {
            m.program_account_id.to_string()
        };
        match &m.identity {
            AccountIdentity::Public(aid) => Ok(json!({
                "kind": "public",
                "account_id": aid.to_string(),
                "program_id": prog_str,
                "authorizes": m.authorizes,
            })),
            AccountIdentity::PublicNoSign(aid) => Ok(json!({
                "kind": "public_no_sign",
                "account_id": aid.to_string(),
                "program_id": prog_str,
                "authorizes": m.authorizes,
            })),
            AccountIdentity::PublicPda { program, seed } => Ok(json!({
                "kind": "public_pda",
                "program_id": prog_str,
                "pda_program": program.to_string(),
                "seed_hex": hex::encode(seed.as_bytes()),
                "authorizes": m.authorizes,
            })),
            _ => Err("unsupported AccountIdentity variant for Wallez signing".to_string()),
        }
    }

    fn send_fns_tx(
        &self,
        mentions: Vec<AccountMention>,
        payer: AccountId,
        msg: &Message,
    ) -> Value {
        let encoded = match borsh::to_vec(msg) {
            Ok(b) => b,
            Err(e) => return json!({ "success": false, "error": format!("borsh encode: {e}") }),
        };
        if self.prepare_only {
            let mut serialized = Vec::with_capacity(mentions.len());
            for m in &mentions {
                match Self::serialize_mention(m) {
                    Ok(v) => serialized.push(v),
                    Err(e) => return json!({ "success": false, "error": e }),
                }
            }
            return json!({
                "success": true,
                "prepared": true,
                "mentions": serialized,
                "root_index": 0,
                "payer_id": payer.to_string(),
                "calldata_hex": hex::encode(&encoded),
                "program_id": self.program_id.to_string(),
            });
        }
        let w = match self.open_wallet() {
            Ok(w) => w,
            Err(e) => return json!({ "success": false, "error": e }),
        };
        let res = get_runtime().block_on(async {
            let tx_hash = w
                .send_pub_tx_paid_by(mentions, 0, encoded, Some(payer))
                .await
                .map_err(|e| format!("{e:?}"))?;
            let _ = w.poll_transaction(tx_hash).await;
            Ok::<_, String>(tx_hash)
        });
        match res {
            Ok(tx_hash) => {
                clear_accounts_cache();
                json!({
                    "success": true,
                    "tx_hash": format!("{tx_hash:?}"),
                })
            }
            Err(e) => json!({ "success": false, "error": e }),
        }
    }

    fn fee_for_term(cfg: &FnsConfig, term_months: u8) -> u64 {
        match term_months {
            3 => cfg.fee_3m,
            6 => cfg.fee_6m,
            12 => cfg.fee_12m,
            _ => cfg.fee_12m,
        }
    }
}

// ============================================================
// HTTP-Style Dispatch Router
// ============================================================


static ACCOUNTS_CACHE: std::sync::OnceLock<
    std::sync::Mutex<Option<(String, std::time::Instant, Value)>>,
> = std::sync::OnceLock::new();

fn get_cached_accounts(key: &str) -> Option<Value> {
    let lock = ACCOUNTS_CACHE.get_or_init(|| std::sync::Mutex::new(None));
    let guard = lock.lock().ok()?;
    if let Some((k, ts, val)) = guard.as_ref() {
        if k == key && ts.elapsed() < std::time::Duration::from_secs(30) {
            return Some(val.clone());
        }
    }
    None
}

fn set_cached_accounts(key: String, val: Value) {
    let lock = ACCOUNTS_CACHE.get_or_init(|| std::sync::Mutex::new(None));
    if let Ok(mut guard) = lock.lock() {
        *guard = Some((key, std::time::Instant::now(), val));
    }
}

fn clear_accounts_cache() {
    if let Some(lock) = ACCOUNTS_CACHE.get() {
        if let Ok(mut guard) = lock.lock() {
            *guard = None;
        }
    }
}

fn dispatch_impl(
    method: &str,
    path_and_query: &str,
    body_json: &str,
    config_json: &str,
) -> Result<String, String> {
    let mut ctx = Ctx::from_config(config_json)?;
    let (path, query) = match path_and_query.split_once('?') {
        Some((p, q)) => (p, q),
        None => (path_and_query, ""),
    };
    let method_up = method.trim().to_uppercase();

    if method_up == "GET" {
        if path == "/health" {
            let accts = ctx.list_accounts();
            let wallet = ctx.default_wallet(&accts);
            let wallet_hex = parse_account_id(&wallet)
                .map(|a| account_to_hex(&a))
                .unwrap_or_default();
            let default_balance = if wallet.is_empty() || accts["offline"].as_bool() == Some(true) {
                json!("--")
            } else {
                json!(Ctx::cached_balance_for(&accts, &wallet)
                    .unwrap_or_else(|| ctx.wallet_balance(&wallet)))
            };
            return Ok(json!({
                "success": true,
                "ok": true,
                "offline": accts["offline"].as_bool().unwrap_or(false),
                "program_id_hex": ctx.program_id_str,
                "sequencer_url": ctx.sequencer_url,
                "network": ctx.network_label(),
                "default_wallet": wallet,
                "default_wallet_hex": wallet_hex,
                "default_balance": default_balance,
                "accounts": accts,
            })
            .to_string());
        }

        if path == "/state" || path.is_empty() {
            let accts = ctx.list_accounts();
            let wallet = parse_query_param(query, "wallet")
                .filter(|s| !s.is_empty())
                .unwrap_or_else(|| ctx.default_wallet(&accts));
            let wallet_id = parse_account_id(&wallet).ok();
            let wallet_hex = wallet_id.map(|a| account_to_hex(&a)).unwrap_or_default();

            let mut cfg_val = ctx
                .fetch_config()
                .ok()
                .flatten()
                .map(|c| config_to_json(&c))
                .unwrap_or_else(|| json!({}));
            if let Some(m) = cfg_val.as_object_mut() {
                m.insert("network".into(), Value::String(ctx.network_label().into()));
            }

            let prof_val = wallet_id
                .and_then(|aid| ctx.fetch_profile(aid).ok().flatten())
                .map(|p| profile_to_json(&p))
                .unwrap_or_else(|| json!({}));

            let mut records = Map::new();
            let mut auctions = Map::new();
            for nm in load_index(&ctx.index_path) {
                let nh = sha256_bytes(nm.as_bytes());
                if let Ok(Some(rec)) = ctx.fetch_name(&nh) {
                    records.insert(nm.clone(), name_to_json(&rec));
                }
                if let Ok(Some(auc)) = ctx.fetch_auction(&nh) {
                    auctions.insert(nm.clone(), auction_to_json(&auc));
                }
            }

            let bal = Ctx::cached_balance_for(&accts, &wallet)
                .unwrap_or_else(|| ctx.wallet_balance(&wallet));
            return Ok(json!({
                "success": true,
                "program_id_hex": ctx.program_id_str,
                "sequencer_url": ctx.sequencer_url,
                "network": ctx.network_label(),
                "wallet": wallet,
                "wallet_hex": wallet_hex,
                "balance": bal,
                "account_info": { "balance": bal },
                "accounts": accts,
                "config": cfg_val,
                "profile": prof_val,
                "records": records,
                "auctions": auctions,
            })
            .to_string());
        }

        if let Some(rest) = path.strip_prefix("/name/") {
            let nm = url_decode(rest).trim().to_uppercase();
            let nh = sha256_bytes(nm.as_bytes());
            let rec_val = ctx
                .fetch_name(&nh)
                .ok()
                .flatten()
                .map(|r| name_to_json(&r))
                .unwrap_or_else(|| json!({}));
            let auc_val = ctx
                .fetch_auction(&nh)
                .ok()
                .flatten()
                .map(|a| auction_to_json(&a))
                .unwrap_or_else(|| json!({}));
            let has_rec = rec_val.as_object().map(|m| !m.is_empty()).unwrap_or(false);
            let has_auc = auc_val.as_object().map(|m| !m.is_empty()).unwrap_or(false);
            if has_rec || has_auc {
                remember_name(&ctx.index_path, &nm);
            }
            return Ok(json!({
                "success": true,
                "name": nm,
                "name_hash": hex::encode(nh),
                "record": rec_val,
                "auction": auc_val,
            })
            .to_string());
        }

        if let Some(rest) = path.strip_prefix("/profile/") {
            let addr = url_decode(rest).trim().to_string();
            let aid = parse_account_id(&addr)?;
            let prof_val = ctx
                .fetch_profile(aid)?
                .map(|p| profile_to_json(&p))
                .unwrap_or_else(|| json!({}));
            return Ok(json!({
                "success": true,
                "profile": prof_val,
            })
            .to_string());
        }

        return Ok(json!({ "success": false, "error": format!("unknown GET route: {path}") }).to_string());
    }

    // POST routes
    if path == "/account/create" {
        return Ok(ctx.create_account().to_string());
    }
    if path == "/index/remember" {
        let b: Value = serde_json::from_str(body_json).unwrap_or_else(|_| json!({}));
        if let Some(nm) = b["name"].as_str() {
            let up = nm.trim().to_uppercase();
            if !up.is_empty() {
                remember_name(&ctx.index_path, &up);
            }
        }
        clear_accounts_cache();
        return Ok(json!({ "success": true }).to_string());
    }

    let body: Value = if body_json.trim().is_empty() {
        json!({})
    } else {
        serde_json::from_str(body_json).map_err(|e| format!("invalid body_json: {e}"))?
    };
    ctx.prepare_only = body["prepare_only"].as_bool() == Some(true);

    let wallet_str = body["wallet"]
        .as_str()
        .or_else(|| body["payer"].as_str())
        .or_else(|| body["owner"].as_str())
        .filter(|s| !s.is_empty())
        .map(|s| s.to_string())
        .unwrap_or_else(|| {
            let accts = ctx.list_accounts();
            ctx.default_wallet(&accts)
        });
    let caller = parse_account_id(&wallet_str)?;
    let prog = ctx.program_id;
    let cfg_id = config_pda(&prog);
    let now = now_ms();

    let res = match path {
        "/mint" => {
            let nm = body["name"].as_str().ok_or("missing name")?.trim().to_uppercase();
            let nh = sha256_bytes(nm.as_bytes());
            let term = json_u128(body.get("term_months"), 12) as u8;
            let cfg = ctx.fetch_config()?.ok_or("FNS config not initialized on-chain")?;
            let fee = Ctx::fee_for_term(&cfg, term);
            let existing = ctx.fetch_name(&nh)?;
            let w = ctx.open_wallet()?;
            let name_m = get_runtime().block_on(ctx.pda_mention(&w, name_seed(&nh), prog));

            let mut mentions = vec![
                Ctx::mention_nosign(cfg_id, prog),
                Ctx::mention_sign(caller, prog),
                name_m,
            ];
            if fee > 0 {
                mentions.push(Ctx::mention_sign(caller, NATIVE_TOKEN_PROGRAM_ID));
                mentions.push(Ctx::mention_nosign(cfg.treasury, NATIVE_TOKEN_PROGRAM_ID));
            }
            let msg = if existing.is_some() {
                Message::RemintExpiredName {
                    payer: caller,
                    name_hash: nh,
                    route_target: body["route_target"].as_str().unwrap_or("").to_string(),
                    description: body["description"].as_str().unwrap_or("").to_string(),
                    aliases_csv: body["aliases_csv"].as_str().unwrap_or("").to_string(),
                    term_months: term,
                    now_ms: now,
                }
            } else {
                Message::MintName {
                    payer: caller,
                    name: nm.clone(),
                    name_hash: nh,
                    route_target: body["route_target"].as_str().unwrap_or("").to_string(),
                    description: body["description"].as_str().unwrap_or("").to_string(),
                    aliases_csv: body["aliases_csv"].as_str().unwrap_or("").to_string(),
                    term_months: term,
                    now_ms: now,
                }
            };
            let r = ctx.send_fns_tx(mentions, caller, &msg);
            if r["success"].as_bool() == Some(true) && r["prepared"].as_bool() != Some(true) {
                remember_name(&ctx.index_path, &nm);
            }
            r
        }
        "/update-route" => {
            let nm = body["name"].as_str().ok_or("missing name")?.trim().to_uppercase();
            let nh = sha256_bytes(nm.as_bytes());
            let mentions = vec![
                Ctx::mention_nosign(cfg_id, prog),
                Ctx::mention_sign(caller, prog),
                Ctx::mention_nosign(name_pda(&prog, &nh), prog),
            ];
            let msg = Message::UpdateRoute {
                name_hash: nh,
                route_target: body["route_target"].as_str().unwrap_or("").to_string(),
                description: body["description"].as_str().unwrap_or("").to_string(),
                aliases_csv: body["aliases_csv"].as_str().unwrap_or("").to_string(),
                now_ms: now,
            };
            let r = ctx.send_fns_tx(mentions, caller, &msg);
            if r["success"].as_bool() == Some(true) && r["prepared"].as_bool() != Some(true) {
                remember_name(&ctx.index_path, &nm);
            }
            r
        }
        "/renew" => {
            let nm = body["name"].as_str().ok_or("missing name")?.trim().to_uppercase();
            let nh = sha256_bytes(nm.as_bytes());
            let term = json_u128(body.get("term_months"), 12) as u8;
            let cfg = ctx.fetch_config()?.ok_or("FNS config not initialized on-chain")?;
            let fee = Ctx::fee_for_term(&cfg, term);
            let mut mentions = vec![
                Ctx::mention_nosign(cfg_id, prog),
                Ctx::mention_sign(caller, prog),
                Ctx::mention_nosign(name_pda(&prog, &nh), prog),
            ];
            if fee > 0 {
                mentions.push(Ctx::mention_sign(caller, NATIVE_TOKEN_PROGRAM_ID));
                mentions.push(Ctx::mention_nosign(cfg.treasury, NATIVE_TOKEN_PROGRAM_ID));
            }
            let msg = Message::RenewName {
                payer: caller,
                name_hash: nh,
                term_months: term,
                now_ms: now,
            };
            ctx.send_fns_tx(mentions, caller, &msg)
        }
        "/transfer" => {
            let nm = body["name"].as_str().ok_or("missing name")?.trim().to_uppercase();
            let nh = sha256_bytes(nm.as_bytes());
            let new_owner = parse_account_id(body["new_owner"].as_str().ok_or("missing new_owner")?)?;
            let mentions = vec![
                Ctx::mention_nosign(cfg_id, prog),
                Ctx::mention_sign(caller, prog),
                Ctx::mention_nosign(name_pda(&prog, &nh), prog),
            ];
            let msg = Message::TransferName {
                name_hash: nh,
                new_owner,
                now_ms: now,
            };
            ctx.send_fns_tx(mentions, caller, &msg)
        }
        "/primary-id" => {
            let nm = body["name"].as_str().unwrap_or("").trim().to_uppercase();
            if !nm.is_empty() {
                let nh = sha256_bytes(nm.as_bytes());
                let mentions = vec![
                    Ctx::mention_nosign(name_pda(&prog, &nh), prog),
                    Ctx::mention_sign(caller, prog),
                ];
                let msg = Message::SetPrimaryId {
                    name_hash: nh,
                    now_ms: now,
                };
                ctx.send_fns_tx(mentions, caller, &msg)
            } else {
                let mentions = vec![Ctx::mention_sign(caller, prog)];
                ctx.send_fns_tx(mentions, caller, &Message::ClearPrimaryId)
            }
        }
        "/start-premium-auction" => {
            let nm = body["name"].as_str().ok_or("missing name")?.trim().to_uppercase();
            let nh = sha256_bytes(nm.as_bytes());
            let w = ctx.open_wallet()?;
            let name_m = get_runtime().block_on(ctx.pda_mention(&w, name_seed(&nh), prog));
            let auc_m = get_runtime().block_on(ctx.pda_mention(&w, auction_seed(&nh), prog));
            let mentions = vec![
                Ctx::mention_nosign(cfg_id, prog),
                Ctx::mention_sign(caller, prog),
                name_m,
                auc_m,
            ];
            let msg = Message::StartPremiumAuction {
                starter: caller,
                name: nm.clone(),
                name_hash: nh,
                now_ms: now,
            };
            let r = ctx.send_fns_tx(mentions, caller, &msg);
            if r["success"].as_bool() == Some(true) && r["prepared"].as_bool() != Some(true) {
                remember_name(&ctx.index_path, &nm);
            }
            r
        }
        "/release-auction" => {
            let nm = body["name"].as_str().ok_or("missing name")?.trim().to_uppercase();
            let nh = sha256_bytes(nm.as_bytes());
            let reserve_price = json_u128(body.get("reserve_price"), 0) as u64;
            let w = ctx.open_wallet()?;
            let auc_m = get_runtime().block_on(ctx.pda_mention(&w, auction_seed(&nh), prog));
            let mentions = vec![
                Ctx::mention_nosign(cfg_id, prog),
                Ctx::mention_sign(caller, prog),
                Ctx::mention_nosign(name_pda(&prog, &nh), prog),
                auc_m,
            ];
            let msg = Message::ReleaseToAuction {
                owner: caller,
                name_hash: nh,
                reserve_price,
                now_ms: now,
            };
            let r = ctx.send_fns_tx(mentions, caller, &msg);
            if r["success"].as_bool() == Some(true) && r["prepared"].as_bool() != Some(true) {
                remember_name(&ctx.index_path, &nm);
            }
            r
        }
        "/bid" => {
            let nm = body["name"].as_str().ok_or("missing name")?.trim().to_uppercase();
            let nh = sha256_bytes(nm.as_bytes());
            let bid_amount = json_u128(body.get("bid_amount"), 0) as u64;
            let mut auc = ctx.fetch_auction(&nh)?;
            if auc.as_ref().map(|a| !a.active).unwrap_or(true) && nm.len() <= 2 {
                let w = ctx.open_wallet()?;
                let name_m = get_runtime().block_on(ctx.pda_mention(&w, name_seed(&nh), prog));
                let auc_m = get_runtime().block_on(ctx.pda_mention(&w, auction_seed(&nh), prog));
                let start_res = ctx.send_fns_tx(
                    vec![
                        Ctx::mention_nosign(cfg_id, prog),
                        Ctx::mention_sign(caller, prog),
                        name_m,
                        auc_m,
                    ],
                    caller,
                    &Message::StartPremiumAuction {
                        starter: caller,
                        name: nm.clone(),
                        name_hash: nh,
                        now_ms: now,
                    },
                );
                if start_res["prepared"].as_bool() == Some(true) {
                    let mut out = start_res;
                    if let Some(obj) = out.as_object_mut() {
                        obj.insert("step".into(), json!("start_premium_auction"));
                        obj.insert("follow_up_action".into(), json!("bid"));
                    }
                    return Ok(out.to_string());
                }
                if start_res["success"].as_bool() != Some(true) {
                    return Ok(start_res.to_string());
                }
                auc = ctx.fetch_auction(&nh)?;
            }
            let w = ctx.open_wallet()?;
            let esc_m = get_runtime()
                .block_on(ctx.pda_mention(&w, escrow_seed(&nh), NATIVE_TOKEN_PROGRAM_ID));
            let mut mentions = vec![
                Ctx::mention_nosign(cfg_id, prog),
                Ctx::mention_sign(caller, prog),
                Ctx::mention_sign(caller, NATIVE_TOKEN_PROGRAM_ID),
                Ctx::mention_nosign(auction_pda(&prog, &nh), prog),
                esc_m,
            ];
            if let Some(ref a) = auc {
                if a.highest_bidder != ZERO_ACCOUNT && a.highest_bidder != caller {
                    mentions.push(Ctx::mention_nosign(a.highest_bidder, NATIVE_TOKEN_PROGRAM_ID));
                }
            }
            let msg = Message::PlaceBid {
                bidder: caller,
                name_hash: nh,
                bid_amount,
                now_ms: now_ms(),
            };
            let r = ctx.send_fns_tx(mentions, caller, &msg);
            if r["success"].as_bool() == Some(true) && r["prepared"].as_bool() != Some(true) {
                remember_name(&ctx.index_path, &nm);
            }
            r
        }
        "/settle" => {
            let nm = body["name"].as_str().ok_or("missing name")?.trim().to_uppercase();
            let nh = sha256_bytes(nm.as_bytes());
            let cfg = ctx.fetch_config()?.ok_or("FNS config not initialized on-chain")?;
            let auc = ctx.fetch_auction(&nh)?.ok_or("auction record not found")?;
            let w = ctx.open_wallet()?;
            let name_m = get_runtime().block_on(ctx.pda_mention(&w, name_seed(&nh), prog));
            let mut mentions = vec![
                Ctx::mention_nosign(cfg_id, prog),
                Ctx::mention_nosign(auction_pda(&prog, &nh), prog),
                name_m,
            ];
            if auc.highest_bid > 0 {
                let esc_m = get_runtime()
                    .block_on(ctx.pda_mention(&w, escrow_seed(&nh), NATIVE_TOKEN_PROGRAM_ID));
                mentions.push(esc_m);
                let payout = if auc.is_protocol_auction {
                    cfg.treasury
                } else {
                    auc.seller
                };
                mentions.push(Ctx::mention_nosign(payout, NATIVE_TOKEN_PROGRAM_ID));
            }
            let msg = Message::SettleAuction {
                name_hash: nh,
                now_ms: now,
            };
            ctx.send_fns_tx(mentions, caller, &msg)
        }
        "/wallet/send" => {
            let to_str = body["to"].as_str().unwrap_or("").trim();
            let amount = json_u128(body.get("amount"), 0);
            if to_str.is_empty() || amount == 0 {
                json!({ "success": false, "error": "valid 'to' address and positive 'amount' required" })
            } else {
                let to_id = parse_account_id(to_str)?;
                let w = ctx.open_wallet()?;
                let transfer_res = get_runtime().block_on(async {
                    NativeTokenTransfer(&w)
                        .transfer(
                            AccountIdentity::Public(caller),
                            AccountIdentity::PublicNoSign(to_id),
                            amount,
                            CreditDelivery::Automatic,
                        )
                        .await
                });
                match transfer_res {
                    Ok((tx_hash, _)) => json!({
                        "success": true,
                        "tx_hash": format!("{tx_hash:?}"),
                        "from": wallet_str,
                        "to": to_str,
                        "amount": amount.to_string(),
                    }),
                    Err(e) => json!({ "success": false, "error": format!("transfer failed: {e:?}") }),
                }
            }
        }
        _ => json!({ "success": false, "error": format!("unknown POST route: {path}") }),
    };

    Ok(res.to_string())
}

// ============================================================
// C-ABI Exports (matches logos_fns_ffi.h)
// ============================================================

#[no_mangle]
pub extern "C" fn logos_fns_dispatch(
    method: *const c_char,
    path_and_query: *const c_char,
    body_json: *const c_char,
    config_json: *const c_char,
) -> *mut c_char {
    let to_str = |p: *const c_char| -> String {
        if p.is_null() {
            String::new()
        } else {
            unsafe { CStr::from_ptr(p) }.to_string_lossy().into_owned()
        }
    };
    let m = to_str(method);
    let p = to_str(path_and_query);
    let b = to_str(body_json);
    let c = to_str(config_json);

    let out = match dispatch_impl(&m, &p, &b, &c) {
        Ok(s) => s,
        Err(e) => json!({ "success": false, "error": e }).to_string(),
    };
    CString::new(out)
        .unwrap_or_else(|_| CString::new("{\"success\":false,\"error\":\"null byte in response\"}").unwrap())
        .into_raw()
}

#[no_mangle]
pub extern "C" fn logos_fns_contract_free_string(ptr: *mut c_char) {
    if !ptr.is_null() {
        unsafe {
            let _ = CString::from_raw(ptr);
        }
    }
}
