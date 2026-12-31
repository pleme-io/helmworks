use helm_forge::values_schema::strict_schema_value;
use schemars::JsonSchema;
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use std::collections::BTreeMap;

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
pub struct PlemeNatsValues {
    pub enabled: bool,
    pub runtime: Runtime,
    #[serde(default)]
    #[schemars(
        regex(pattern = "^$|^(nix:)?/nix/store/[a-z0-9]{32}-[A-Za-z0-9+._?=-]+$"),
        description = "Nix store path of the nats-server closure, read when the runtime is native."
    )]
    pub closure: String,
    pub native: Native,
    pub image: Image,
    pub exporter: Exporter,
    #[serde(default)]
    pub image_pull_secrets: Vec<Value>,
    #[serde(default)]
    pub name_override: String,
    #[serde(default)]
    pub fullname_override: String,
    #[schemars(
        range(min = 1),
        description = "1 runs a standalone broker. More than 1 needs cluster.enabled and an odd count >= 3."
    )]
    pub replica_count: u8,
    pub cluster: Cluster,
    pub service_account: ServiceAccount,
    pub server: Server,
    pub persistence: Persistence,
    pub resources: Resources,
    #[serde(default)]
    pub extra_env: Vec<Value>,
    pub termination_grace_period_seconds: u32,
    #[serde(default)]
    pub pod_security_context: BTreeMap<String, Value>,
    #[serde(default)]
    pub security_context: BTreeMap<String, Value>,
    pub service: Service,
    pub service_monitor: ServiceMonitor,
    pub vm_scrape: VmScrape,
    pub network_policy: NetworkPolicy,
    pub pdb: Pdb,
    pub prometheus_rules: PrometheusRules,
    #[serde(default)]
    pub compliance: BTreeMap<String, Value>,
    #[serde(default)]
    pub monitoring: BTreeMap<String, Value>,
    #[serde(default)]
    pub node_selector: BTreeMap<String, String>,
    #[serde(default)]
    pub tolerations: Vec<Value>,
    #[serde(default)]
    pub affinity: BTreeMap<String, Value>,
    #[serde(default)]
    pub additional_labels: BTreeMap<String, String>,
    #[serde(default)]
    pub annotations: BTreeMap<String, String>,
    #[serde(default)]
    pub attestation: BTreeMap<String, Value>,
    #[serde(default, rename = "pleme-lib")]
    pub pleme_lib: BTreeMap<String, Value>,
    #[serde(default)]
    pub global: BTreeMap<String, Value>,
}

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "lowercase")]
pub enum Runtime {
    Oci,
    Native,
}

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
pub struct Native {
    #[schemars(
        description = "file: nats-server -c reads the chart's nats.conf from the ConfigMap where engenho materializes it (every server value applies). written: an init container writes nats.conf under stateDir, so every server value applies on a node whose ConfigMap path is not known at render time. flags: the server runs on flags alone and the file store, memory store, payload, pending and connection limits are not applied."
    )]
    pub config: NativeConfig,
    #[schemars(
        description = "The node's engenho volume area, <engenho dataDir>/volumes. engenho writes a ConfigMap volume to <volumeRoot>/<namespace>_<pod>/<volume>, and a native process reads it at that path."
    )]
    pub volume_root: String,
    #[serde(default)]
    #[schemars(description = "Host directory of the written mode: nats.conf is written to <stateDir>/files.")]
    pub state_dir: String,
    #[serde(default)]
    #[schemars(description = "Nix store path with bash and coreutils, for the init container of the written mode.")]
    pub tools: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "lowercase")]
pub enum NativeConfig {
    File,
    Flags,
    Written,
}

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
pub struct Image {
    #[schemars(length(min = 1))]
    pub repository: String,
    #[schemars(length(min = 1))]
    pub tag: String,
    pub pull_policy: PullPolicy,
    #[serde(default)]
    pub digest: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
pub enum PullPolicy {
    Always,
    IfNotPresent,
    Never,
}

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
pub struct Exporter {
    pub enabled: bool,
    pub image: ExporterImage,
    pub resources: Resources,
}

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
pub struct ExporterImage {
    pub repository: String,
    pub tag: String,
    pub pull_policy: PullPolicy,
}

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
pub struct Cluster {
    #[schemars(
        description = "JetStream cluster mode: a cluster block with routes to every ordinal through the <fullname>-cluster headless Service, Parallel pod management, required pod anti-affinity, lame-duck preStop, /healthz readiness and a maxUnavailable PodDisruptionBudget."
    )]
    pub enabled: bool,
    #[serde(default)]
    pub name: String,
    #[schemars(range(min = 1, max = 65535))]
    pub port: u16,
    #[schemars(range(min = 0))]
    pub connect_retries: u32,
    pub anti_affinity: AntiAffinity,
    pub topology_spread: TopologySpread,
    pub lame_duck: LameDuck,
    pub pdb: ClusterPdb,
}

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
pub struct AntiAffinity {
    #[schemars(length(min = 1))]
    pub topology_key: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
pub struct TopologySpread {
    pub enabled: bool,
    #[schemars(length(min = 1))]
    pub topology_key: String,
    #[schemars(range(min = 1))]
    pub max_skew: u32,
    pub when_unsatisfiable: WhenUnsatisfiable,
}

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
pub enum WhenUnsatisfiable {
    DoNotSchedule,
    ScheduleAnyway,
}

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
pub struct LameDuck {
    #[schemars(regex(pattern = "^[0-9]+(ms|s|m|h)$"))]
    pub duration: String,
    #[schemars(regex(pattern = "^[0-9]+(ms|s|m|h)$"))]
    pub grace_period: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
pub struct ClusterPdb {
    pub enabled: bool,
    #[schemars(range(min = 1))]
    pub max_unavailable: u32,
}

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
pub struct Account {
    #[serde(default)]
    pub jetstream: Option<AccountJetStream>,
    #[serde(default)]
    pub users: Vec<AccountUser>,
}

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
pub struct AccountJetStream {
    #[serde(default)]
    #[schemars(regex(pattern = "^-1$|^[0-9]+(B|KB|MB|GB|TB|K|M|G|T)?$"))]
    pub max_memory: Option<String>,
    #[serde(default)]
    #[schemars(regex(pattern = "^-1$|^[0-9]+(B|KB|MB|GB|TB|K|M|G|T)?$"))]
    pub max_file: Option<String>,
    #[serde(default)]
    #[schemars(range(min = -1))]
    pub max_streams: Option<i64>,
    #[serde(default)]
    #[schemars(range(min = -1))]
    pub max_consumers: Option<i64>,
    #[serde(default)]
    #[schemars(range(min = -1))]
    pub max_ack_pending: Option<i64>,
    #[serde(default)]
    pub max_bytes_required: Option<bool>,
}

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
pub struct AccountUser {
    #[serde(default)]
    #[schemars(
        regex(pattern = "^U[A-Z2-7]{55}$"),
        description = "A public user nkey. A seed never belongs in values."
    )]
    pub nkey: Option<String>,
    #[serde(default)]
    pub user: Option<String>,
    #[serde(default)]
    pub password_secret: Option<SecretKey>,
    #[serde(default)]
    #[schemars(
        length(min = 1),
        description = "A key of server.permissions.roles. Read only when server.permissions.enabled; then every user outside the system account names one."
    )]
    pub role: Option<String>,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
pub struct Permissions {
    #[schemars(
        description = "Renders each account user's role as NATS publish and subscribe allow lists. Off renders nats.conf unchanged."
    )]
    pub enabled: bool,
    #[serde(default)]
    pub roles: BTreeMap<String, Role>,
}

#[derive(Debug, Clone, Copy, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
pub enum RoleKind {
    Producer,
    Sink,
    Observer,
    Admin,
}

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
pub struct Role {
    #[schemars(
        description = "producer: publish to subjects, read stream info. sink: pull and ack the named durables, read their info. observer: read stream info. admin: every subject, the only kind that may update, purge or delete a stream."
    )]
    pub kind: RoleKind,
    #[serde(default)]
    #[schemars(regex(pattern = "^[^.*>/\\\\\\s]+$"))]
    pub stream: Option<String>,
    #[serde(default)]
    pub subjects: Vec<String>,
    #[serde(default)]
    pub durables: Vec<String>,
    #[serde(default)]
    #[schemars(regex(pattern = "^[A-Za-z0-9_-]+(\\.[A-Za-z0-9_-]+)*$"))]
    pub inbox_prefix: Option<String>,
    #[serde(default)]
    pub create_durables: bool,
    #[serde(default)]
    #[schemars(
        description = "sink: also read single messages of its stream by sequence (STREAM.MSG.GET, DIRECT.GET)."
    )]
    pub read_messages: bool,
    #[serde(default)]
    #[schemars(
        description = "sink: KV buckets it reads and writes (its own cut or checkpoint store). Created by an admin, never by the sink."
    )]
    #[schemars(inner(regex(pattern = "^[A-Za-z0-9_-]+$")))]
    pub kv_buckets: Vec<String>,
    #[serde(default)]
    #[schemars(description = "sink: literal subjects it may publish dead letters to.")]
    #[schemars(inner(regex(pattern = "^[A-Za-z0-9_-]+(\\.[A-Za-z0-9_-]+)*$")))]
    pub dlq_subjects: Vec<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
pub struct SecretKey {
    #[schemars(length(min = 1))]
    pub name: String,
    #[schemars(length(min = 1))]
    pub key: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
pub struct ServiceAccount {
    pub create: bool,
    #[serde(default)]
    pub annotations: BTreeMap<String, String>,
    #[serde(default)]
    pub name: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
pub struct Server {
    #[schemars(length(min = 1))]
    pub host: String,
    #[schemars(range(min = 1, max = 65535))]
    pub port: u16,
    #[schemars(range(min = 1, max = 65535))]
    pub monitoring_port: u16,
    pub cluster_enabled: bool,
    #[schemars(regex(pattern = "^[0-9]+(ms|s|m|h)$"))]
    pub ping_interval: String,
    #[schemars(regex(pattern = "^[0-9]+(ms|s|m|h)$"))]
    pub write_deadline: String,
    #[schemars(range(min = 1))]
    pub max_connections: u32,
    #[schemars(regex(pattern = "^[0-9]+(B|KB|MB|GB|TB|K|M|G|T)?$"))]
    pub max_payload: String,
    #[schemars(regex(pattern = "^[0-9]+(B|KB|MB|GB|TB|K|M|G|T)?$"))]
    pub max_pending: String,
    pub auth: Auth,
    #[serde(default)]
    #[schemars(
        description = "Accounts rendered into nats.conf, each with optional JetStream limits and users that are public nkeys or a user whose password comes from a Secret."
    )]
    pub accounts: BTreeMap<String, Account>,
    #[serde(default)]
    pub system_account: String,
    #[serde(default)]
    pub permissions: Permissions,
    pub jetstream: JetStream,
    #[serde(default)]
    pub extra_config: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
pub struct Auth {
    pub enabled: bool,
    #[schemars(
        description = "secret: user and password from secretName, an authorization block on $NATS_USER and $NATS_PASSWORD. file: nats.conf includes the authorization fragment at the absolute host path file (runtime native, native.config file). include: nats.conf includes the fragment under includeKey of the Secret secretName, mounted read-only (runtime oci): accounts, nkey users, operator and resolver."
    )]
    pub source: AuthSource,
    pub secret_name: String,
    #[schemars(length(min = 1))]
    pub user_key: String,
    #[schemars(length(min = 1))]
    pub password_key: String,
    pub file: String,
    #[serde(default = "default_include_key")]
    #[schemars(length(min = 1))]
    pub include_key: String,
}

fn default_include_key() -> String {
    "auth.conf".to_string()
}

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "lowercase")]
pub enum AuthSource {
    Secret,
    File,
    Include,
}

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
pub struct JetStream {
    pub enabled: bool,
    #[schemars(length(min = 1))]
    pub store_dir: String,
    #[schemars(regex(pattern = "^[0-9]+(B|KB|MB|GB|TB|K|M|G|T)?$"))]
    pub max_memory_store: String,
    #[schemars(regex(pattern = "^[0-9]+(B|KB|MB|GB|TB|K|M|G|T)?$"))]
    pub max_file_store: String,
    #[serde(default)]
    #[schemars(
        regex(pattern = "^$|^always$|^[0-9]+(ms|s|m|h)$"),
        description = "JetStream file-store fsync interval. always fsyncs every write. Empty leaves the server default."
    )]
    pub sync_interval: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
pub struct Persistence {
    pub enabled: bool,
    #[serde(default)]
    pub storage_class: String,
    #[schemars(regex(pattern = "^[0-9]+(\\.[0-9]+)?(k|M|G|T|Ki|Mi|Gi|Ti)$"))]
    pub size: String,
    pub access_mode: AccessMode,
    #[schemars(length(min = 1))]
    pub mount_path: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
pub enum AccessMode {
    ReadWriteOnce,
    ReadWriteOncePod,
}

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
pub struct Resources {
    #[serde(default)]
    pub requests: BTreeMap<String, Value>,
    #[serde(default)]
    pub limits: BTreeMap<String, Value>,
}

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
pub struct Service {
    pub r#type: ServiceType,
    #[serde(rename = "clusterIP")]
    pub cluster_ip: String,
    pub ports: ServicePorts,
}

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
pub enum ServiceType {
    ClusterIP,
}

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
pub struct ServicePorts {
    #[schemars(range(min = 1, max = 65535))]
    pub client: u16,
    #[schemars(range(min = 1, max = 65535))]
    pub monitoring: u16,
    #[schemars(range(min = 1, max = 65535))]
    pub metrics: u16,
}

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
pub struct ServiceMonitor {
    pub enabled: bool,
    pub interval: String,
    pub scrape_timeout: String,
    pub port: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
pub struct VmScrape {
    pub enabled: bool,
    pub port: String,
    pub path: String,
    pub interval: String,
    pub scrape_timeout: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
pub struct NetworkPolicy {
    pub enabled: bool,
    pub allow_dns: bool,
    pub allow_prometheus: bool,
    #[serde(default)]
    pub prometheus_namespaces: Vec<String>,
    #[serde(default)]
    pub allowed_client_namespaces: Vec<String>,
    #[serde(default)]
    #[schemars(
        description = "NetworkPolicy peers (namespaceSelector and or podSelector) allowed to the client port, beside allowedClientNamespaces."
    )]
    pub client_selectors: Vec<Value>,
}

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
pub struct Pdb {
    pub enabled: bool,
    pub min_available: u32,
}

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
pub struct PrometheusRules {
    pub enabled: bool,
    pub cluster: ClusterRules,
    #[serde(default)]
    pub stream_drift: StreamDriftRules,
    #[serde(default)]
    pub groups: Vec<Value>,
}

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
pub struct ClusterRules {
    #[schemars(
        description = "Adds the pleme-nats-cluster group: JetStream meta leader missing, stream replicas lagging, JetStream storage near its limit."
    )]
    pub enabled: bool,
    #[schemars(regex(pattern = "^[0-9]+(s|m|h)$"))]
    pub meta_leader_missing_for: String,
    #[schemars(regex(pattern = "^[0-9]+(s|m|h)$"))]
    pub replica_lag_for: String,
    #[schemars(range(min = 1))]
    pub replica_lag_messages: u64,
    #[schemars(range(min = 0.0, max = 1.0))]
    pub storage_ratio: f64,
    #[schemars(regex(pattern = "^[0-9]+(s|m|h)$"))]
    pub storage_for: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
pub struct StreamDriftRules {
    #[schemars(
        description = "Adds the pleme-nats-stream-drift group: a stream whose live retention, discard, max_age, replicas, deny_delete or deny_purge differs from its declaration, and a drift check that stopped reporting."
    )]
    pub enabled: bool,
    #[schemars(regex(pattern = "^[0-9]+(s|m|h)$"))]
    pub drift_for: String,
    #[schemars(regex(pattern = "^[0-9]+(s|m|h)$"))]
    pub stale_for: String,
    #[schemars(range(min = 1))]
    pub stale_after_seconds: u64,
}

impl Default for StreamDriftRules {
    fn default() -> Self {
        Self {
            enabled: false,
            drift_for: "0s".into(),
            stale_for: "5m".into(),
            stale_after_seconds: 7200,
        }
    }
}

fn when(conditions: Value, then: Value) -> Value {
    json!({ "if": conditions, "then": then })
}

fn native_file() -> Value {
    json!({
        "properties": {
            "runtime": { "const": "native" },
            "native": { "properties": { "config": { "const": "file" } }, "required": ["config"] }
        },
        "required": ["runtime", "native"]
    })
}

fn auth_with(source: &str) -> Value {
    json!({
        "properties": { "server": {
            "properties": { "auth": {
                "properties": { "enabled": { "const": true }, "source": { "const": source } },
                "required": ["enabled", "source"]
            } },
            "required": ["auth"]
        } },
        "required": ["server"]
    })
}

fn splice_rules(schema: &mut Value) {
    let Some(root) = schema.as_object_mut() else {
        return;
    };
    let rules = root.entry("allOf").or_insert_with(|| json!([]));
    let Some(rules) = rules.as_array_mut() else {
        return;
    };
    rules.push(when(
        native_file(),
        json!({ "properties": { "native": { "properties": { "volumeRoot": { "pattern": "^/" } } } } }),
    ));
    rules.push(when(
        auth_with("secret"),
        json!({ "properties": { "server": { "properties": { "auth": {
            "properties": { "secretName": { "minLength": 1 } }
        } } } } }),
    ));
    rules.push(when(
        auth_with("file"),
        json!({
            "allOf": [native_file()],
            "properties": { "server": { "properties": { "auth": {
                "properties": { "file": { "pattern": "^/" } }
            } } } }
        }),
    ));
    rules.push(when(
        json!({ "properties": { "replicaCount": { "minimum": 2 } }, "required": ["replicaCount"] }),
        json!({
            "properties": { "cluster": { "properties": { "enabled": { "const": true } }, "required": ["enabled"] } },
            "required": ["cluster"]
        }),
    ));
    rules.push(when(
        clustered(),
        json!({
            "properties": {
                "replicaCount": { "minimum": 3, "not": { "multipleOf": 2 } },
                "runtime": { "const": "oci" }
            },
            "required": ["replicaCount"]
        }),
    ));
    rules.push(when(
        auth_with("include"),
        json!({
            "properties": {
                "runtime": { "const": "oci" },
                "server": { "properties": { "auth": { "properties": { "secretName": { "minLength": 1 } } } } }
            }
        }),
    ));
}

fn clustered() -> Value {
    json!({
        "properties": { "cluster": { "properties": { "enabled": { "const": true } }, "required": ["enabled"] } },
        "required": ["cluster"]
    })
}

#[must_use]
pub fn schema() -> Value {
    let mut value = strict_schema_value::<PlemeNatsValues>();
    splice_rules(&mut value);
    value
}

#[cfg(test)]
mod tests {
    use super::*;

    const SIZE: &str = "^[0-9]+(B|KB|MB|GB|TB|K|M|G|T)?$";
    const DURATION: &str = "^[0-9]+(ms|s|m|h)$";

    #[test]
    fn owned_objects_are_closed() {
        let v = schema();
        assert_eq!(v["additionalProperties"], Value::Bool(false));
        for name in ["Server", "Auth", "JetStream", "Native"] {
            assert_eq!(v["definitions"][name]["additionalProperties"], Value::Bool(false), "{name}");
        }
    }

    #[test]
    fn the_runtime_native_config_and_auth_source_are_closed_enums() {
        let v = schema();
        assert_eq!(v["definitions"]["Runtime"]["enum"], json!(["oci", "native"]));
        assert_eq!(v["definitions"]["NativeConfig"]["enum"], json!(["file", "flags", "written"]));
        assert_eq!(v["definitions"]["AuthSource"]["enum"], json!(["secret", "file", "include"]));
    }

    #[test]
    fn the_jetstream_limits_are_typed_sizes() {
        let v = schema();
        let js = &v["definitions"]["JetStream"]["properties"];
        assert_eq!(js["maxFileStore"]["pattern"], SIZE);
        assert_eq!(js["maxMemoryStore"]["pattern"], SIZE);
        assert_eq!(v["definitions"]["Server"]["properties"]["maxPayload"]["pattern"], SIZE);
        assert_eq!(v["definitions"]["Server"]["properties"]["pingInterval"]["pattern"], DURATION);
    }

    #[test]
    fn native_file_config_demands_an_absolute_volume_root() {
        let v = schema();
        let rule = &v["allOf"][0];
        assert_eq!(rule["if"]["properties"]["native"]["properties"]["config"]["const"], "file");
        assert_eq!(rule["then"]["properties"]["native"]["properties"]["volumeRoot"]["pattern"], "^/");
    }

    #[test]
    fn auth_from_a_file_demands_native_file_config_and_an_absolute_path() {
        let v = schema();
        let rule = &v["allOf"][2];
        assert_eq!(rule["if"]["properties"]["server"]["properties"]["auth"]["properties"]["source"]["const"], "file");
        assert_eq!(rule["then"]["allOf"][0]["properties"]["runtime"]["const"], "native");
        assert_eq!(rule["then"]["properties"]["server"]["properties"]["auth"]["properties"]["file"]["pattern"], "^/");
    }

    #[test]
    fn more_than_one_replica_demands_cluster_mode() {
        let v = schema();
        let rule = &v["allOf"][3];
        assert_eq!(rule["if"]["properties"]["replicaCount"]["minimum"], 2);
        assert_eq!(rule["then"]["properties"]["cluster"]["properties"]["enabled"]["const"], true);
    }

    #[test]
    fn cluster_mode_demands_an_odd_count_of_at_least_three_on_oci() {
        let v = schema();
        let rule = &v["allOf"][4];
        assert_eq!(rule["if"]["properties"]["cluster"]["properties"]["enabled"]["const"], true);
        let replicas = &rule["then"]["properties"]["replicaCount"];
        assert_eq!(replicas["minimum"], 3);
        assert_eq!(replicas["not"]["multipleOf"], 2);
        assert_eq!(rule["then"]["properties"]["runtime"]["const"], "oci");
    }

    #[test]
    fn the_replica_count_has_no_ceiling_of_one() {
        let v = schema();
        assert_eq!(v["properties"]["replicaCount"]["minimum"].as_f64(), Some(1.0));
        assert!(v["properties"]["replicaCount"]["maximum"].as_f64().unwrap_or(f64::MAX) >= 3.0);
    }

    #[test]
    fn cluster_and_accounts_are_closed_and_typed() {
        let v = schema();
        for name in ["Cluster", "LameDuck", "TopologySpread", "Account", "AccountJetStream", "AccountUser", "ClusterRules"] {
            assert_eq!(v["definitions"][name]["additionalProperties"], Value::Bool(false), "{name}");
        }
        assert_eq!(v["definitions"]["AuthSource"]["enum"], json!(["secret", "file", "include"]));
        assert_eq!(v["definitions"]["JetStream"]["properties"]["syncInterval"]["pattern"], "^$|^always$|^[0-9]+(ms|s|m|h)$");
    }

    #[test]
    fn an_account_user_nkey_is_a_public_key_never_a_seed() {
        let v = schema();
        let nkey = &v["definitions"]["AccountUser"]["properties"]["nkey"];
        let pattern = nkey["pattern"].as_str().or_else(|| nkey["anyOf"][0]["pattern"].as_str()).unwrap_or_default();
        assert_eq!(pattern, "^U[A-Z2-7]{55}$");
    }
}
