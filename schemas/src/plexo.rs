use crate::oci::{closure, patterned, repository, tag};
use helm_forge::values_schema::strict_schema_value;
use schemars::gen::SchemaGenerator;
use schemars::schema::Schema;
use schemars::JsonSchema;
use serde::{Deserialize, Serialize};
use serde_json::Value;
use std::collections::BTreeMap;

type Open = BTreeMap<String, Value>;
type Text = BTreeMap<String, String>;

pub const SIZE: &str = "^[0-9]+([KMGT]i?)?B?$";
pub const AGE: &str = "^[1-9][0-9]*(h|d|w|y)$";
pub const DURATION: &str = "^([0-9]+(ms|s|m|h|d|w))+$";
pub const SERVICE: &str = "^$|^[a-z0-9]([a-z0-9-]*[a-z0-9])?$";
pub const DIRECTORY: &str = "^$|^/";
pub const URL: &str = "^$|^[a-z]+://";

fn size(_: &mut SchemaGenerator) -> Schema {
    patterned(SIZE)
}

fn age(_: &mut SchemaGenerator) -> Schema {
    patterned(AGE)
}

fn duration(_: &mut SchemaGenerator) -> Schema {
    patterned(DURATION)
}

fn service(_: &mut SchemaGenerator) -> Schema {
    patterned(SERVICE)
}

fn directory(_: &mut SchemaGenerator) -> Schema {
    patterned(DIRECTORY)
}

fn url(_: &mut SchemaGenerator) -> Schema {
    patterned(URL)
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "lowercase")]
pub enum Runtime {
    #[default]
    Oci,
    Native,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase", default)]
pub struct Global {
    #[schemars(description = "The plan every plexo chart reads: where each part is and how it runs.")]
    pub plexo: Plan,
    #[serde(flatten)]
    pub other: Open,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase", default)]
pub struct Plan {
    #[schemars(description = "oci runs container images. native runs nix closures as host processes on an engenho node.")]
    pub runtime: Runtime,
    #[schemars(description = "Address the parts listen on. Empty is 127.0.0.1 in native and 0.0.0.0 in oci.")]
    pub host: String,
    #[schemars(
        schema_with = "directory",
        description = "Native only: host directory that holds one directory per part."
    )]
    pub state_root: String,
    #[schemars(
        schema_with = "closure",
        description = "Native only: store path with bash, coreutils, grep, jq and nats, for the init containers."
    )]
    pub tools: String,
    #[schemars(description = "Release name of the stack, for a chart that ties in from another release.")]
    pub release: String,
    #[schemars(description = "Namespace of the stack, for a chart that ties in from another namespace.")]
    pub namespace: String,
    pub bus: BusPart,
    pub carrier: Part,
    pub logs: Part,
    pub metrics: Part,
    pub history: Part,
    pub rules: Part,
    pub objects: ObjectsPart,
    pub vectors: VectorsPart,
    pub embedder: Part,
    pub taps: Switch,
    pub roles: Switch,
    #[schemars(description = "Services whose <service>-plexo ConfigMap the stack loads.")]
    pub ties: BTreeMap<String, TieEntry>,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase", default)]
pub struct Switch {
    pub enabled: Option<bool>,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase", default)]
pub struct Part {
    pub enabled: Option<bool>,
    #[schemars(range(min = 1))]
    pub port: Option<u16>,
    #[schemars(schema_with = "url", description = "Address of a part that runs elsewhere.")]
    pub url: String,
    pub auth: Auth,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase", default)]
pub struct BusPart {
    pub enabled: Option<bool>,
    #[schemars(range(min = 1))]
    pub port: Option<u16>,
    #[schemars(range(min = 1))]
    pub monitor_port: Option<u16>,
    #[schemars(schema_with = "url", description = "Address of a bus that runs elsewhere.")]
    pub url: String,
    #[schemars(schema_with = "url", description = "Monitor address of a bus that runs elsewhere.")]
    pub monitor_url: String,
    pub auth: Auth,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase", default)]
pub struct ObjectsPart {
    pub enabled: Option<bool>,
    #[schemars(range(min = 1), description = "S3 API.")]
    pub port: Option<u16>,
    #[schemars(range(min = 1), description = "Web console, when objectStore.console is on.")]
    pub console_port: Option<u16>,
    #[schemars(schema_with = "url", description = "Address callers dial, for a store that runs elsewhere or that wakes on http.")]
    pub url: String,
    #[schemars(description = "Secret with the access key (userKey) and the secret key (passwordKey).")]
    pub auth: Auth,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase", default)]
pub struct VectorsPart {
    pub enabled: Option<bool>,
    #[schemars(range(min = 1), description = "HTTP API.")]
    pub port: Option<u16>,
    #[schemars(range(min = 1), description = "gRPC API.")]
    pub grpc_port: Option<u16>,
    #[schemars(schema_with = "url", description = "Address callers dial, for a server that runs elsewhere or that wakes on http.")]
    pub url: String,
    #[schemars(schema_with = "url", description = "gRPC address of a server that runs elsewhere.")]
    pub grpc_url: String,
    #[schemars(description = "Secret with the API key (passwordKey).")]
    pub auth: Auth,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase", default)]
pub struct ScaleToZero {
    pub enabled: bool,
    pub bounds: Bounds,
    #[schemars(description = "Exactly one arm. The template refuses none and two.")]
    pub wake: Wake,
    pub rest: Rest,
    #[schemars(description = "Annotations of the scaler, as autoscaling.keda.sh/paused-replicas.")]
    pub annotations: Text,
    pub labels: Text,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase", default)]
pub struct Bounds {
    pub min: Option<u8>,
    pub max: Option<u8>,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase", default)]
pub struct Wake {
    pub kind: Option<Arm>,
    #[schemars(description = "Wake while messages wait for a JetStream consumer.")]
    pub queue: Option<QueueArm>,
    #[schemars(description = "Wake on a request through the interceptor of the KEDA HTTP add-on.")]
    pub http: Option<HttpArm>,
}

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "lowercase")]
pub enum Arm {
    Queue,
    Http,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase", default)]
pub struct QueueArm {
    pub broker: Option<String>,
    #[schemars(schema_with = "url", description = "Empty takes the bus of the plan.")]
    pub url: String,
    #[schemars(description = "host:port of the NATS monitor. Empty takes the bus of the plan.")]
    pub monitoring_endpoint: String,
    pub account: Option<String>,
    pub stream: String,
    pub consumer: String,
    pub lag_threshold: Option<String>,
    pub activation_lag_threshold: Option<String>,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase", default)]
pub struct HttpArm {
    #[schemars(description = "Host headers the interceptor routes here.")]
    pub hosts: Vec<String>,
    pub path_prefixes: Vec<String>,
    pub service: Option<String>,
    #[schemars(range(min = 1))]
    pub port: Option<u16>,
    pub port_name: Option<String>,
    #[schemars(description = "requestRate or concurrency, as in HTTPScaledObject.")]
    pub scaling_metric: Open,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase", default)]
pub struct Rest {
    #[schemars(description = "Seconds without demand before it rests.")]
    pub cooldown_seconds: Option<u32>,
    pub polling_interval_seconds: Option<u32>,
    #[schemars(description = "Rules that check it came back to rest: enabled, slackSeconds, neverObservedAtMinWindow, severity.")]
    pub assert: Open,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase", default)]
pub struct Auth {
    #[schemars(description = "Secret with the user and the password. Empty is no login.")]
    pub secret_name: String,
    pub user_key: Option<String>,
    pub password_key: Option<String>,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase", default)]
pub struct TieEntry {
    pub enabled: Option<bool>,
    #[schemars(description = "true starts the stack when the contract does not exist yet.")]
    pub optional: Option<bool>,
    #[schemars(description = "Change it to restart the parts that read this contract.")]
    pub revision: Option<String>,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase", default)]
pub struct Image {
    #[schemars(schema_with = "repository")]
    pub repository: String,
    #[schemars(schema_with = "tag")]
    pub tag: String,
    pub pull_policy: PullPolicy,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, JsonSchema)]
pub enum PullPolicy {
    Always,
    #[default]
    IfNotPresent,
    Never,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase", default)]
pub struct State {
    #[schemars(description = "oci: size of the volume claim. Empty keeps the state in the pod.")]
    pub size: String,
    pub storage_class_name: String,
    pub existing_claim: String,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase", default)]
pub struct Bus {
    #[schemars(schema_with = "url", description = "Empty takes the address from global.plexo.bus.")]
    pub url: String,
    #[schemars(description = "Prefix of the subjects this program owns.")]
    pub subject_root: String,
    pub auth: Auth,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase", default)]
pub struct Contract {
    pub enabled: bool,
    #[schemars(schema_with = "service", description = "Name of the tie. Empty takes the full name of the release.")]
    pub service: String,
    pub bus: Bus,
    #[schemars(description = "JetStream streams by name, as in pleme-lib.jetstream.")]
    pub streams: BTreeMap<String, Open>,
    #[schemars(description = "Durable consumers by stream and name, as in pleme-lib.jetstream.")]
    pub consumers: BTreeMap<String, BTreeMap<String, Open>>,
    #[schemars(description = "Subjects the carrier takes to the logs, the history and the metrics.")]
    pub carry: BTreeMap<String, Carry>,
    #[schemars(description = "ClickHouse tables of your own, in the database plexo.")]
    pub tables: BTreeMap<String, Table>,
    pub rules: BTreeMap<String, RuleGroup>,
    pub scrape: BTreeMap<String, Scrape>,
    pub program: Program,
    #[schemars(description = "One container per role. The key is its name.")]
    pub roles: BTreeMap<String, Role>,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase", default)]
pub struct Carry {
    pub enabled: Option<bool>,
    #[schemars(description = "JetStream stream that holds the subject. Empty subscribes without a stream.")]
    pub stream: String,
    #[schemars(description = "Empty takes every subject under bus.subjectRoot.")]
    pub subject: String,
    #[schemars(description = "Event field with the time (RFC 3339, or unix seconds or milliseconds). Empty takes the arrival time.")]
    pub time_field: String,
    #[schemars(description = "Event field with the text of the log line. Empty takes the whole event.")]
    pub message_field: String,
    pub buffer: Buffer,
    pub logs: CarryLogs,
    pub history: CarryHistory,
    #[schemars(description = "Metrics by name.")]
    pub metrics: BTreeMap<String, Metric>,
    pub conserve: Conserve,
    #[schemars(description = "Settings of the durable consumer, as in pleme-lib.jetstream.")]
    pub consumer: Open,
}

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "lowercase")]
pub enum BufferType {
    Disk,
    Memory,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase", default)]
pub struct Buffer {
    pub r#type: Option<BufferType>,
    #[schemars(schema_with = "size", description = "Disk buffer per sink. The least is 256M.")]
    pub max_bytes: Option<String>,
    pub max_events: Option<u32>,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase", default)]
pub struct CarryLogs {
    pub enabled: Option<bool>,
    #[schemars(description = "Event fields that name a log stream, beside the service and the carry.")]
    pub stream_fields: Vec<String>,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase", default)]
pub struct CarryHistory {
    pub enabled: Option<bool>,
    #[schemars(description = "Table name. Empty is <service>_<carry>.")]
    pub table: String,
    #[schemars(description = "Columns beside time, subject and event.")]
    pub columns: BTreeMap<String, EventColumn>,
    pub order_by: Vec<String>,
    #[schemars(schema_with = "age")]
    pub ttl: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
pub struct EventColumn {
    #[schemars(length(min = 1), description = "ClickHouse type.")]
    pub r#type: String,
    #[serde(default)]
    #[schemars(description = "Event field, with dots for nesting. Empty is the column name.")]
    pub field: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "lowercase")]
pub enum MetricType {
    Counter,
    Gauge,
    Histogram,
    Summary,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase", default)]
pub struct Metric {
    pub enabled: Option<bool>,
    #[schemars(description = "counter when it is not set.")]
    pub r#type: Option<MetricType>,
    #[schemars(description = "Event field with the number. A counter without a field counts events.")]
    pub field: String,
    #[schemars(description = "Label to event field. An identity is refused.")]
    pub labels: Text,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase", default)]
pub struct Conserve {
    pub enabled: Option<bool>,
    #[schemars(schema_with = "duration")]
    pub window: Option<String>,
    #[schemars(schema_with = "duration", description = "Time an event may take from the stream to the stores.")]
    pub lag: Option<String>,
    #[schemars(schema_with = "duration")]
    pub r#for: Option<String>,
    pub tolerance: Option<u32>,
    pub severity: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
pub struct Table {
    #[serde(default)]
    pub enabled: Option<bool>,
    pub columns: BTreeMap<String, Column>,
    pub order_by: Vec<String>,
    #[serde(default)]
    pub time_column: Option<String>,
    #[serde(default)]
    #[schemars(schema_with = "age")]
    pub ttl: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
pub struct Column {
    #[schemars(length(min = 1), description = "ClickHouse type.")]
    pub r#type: String,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase", default)]
pub struct RuleGroup {
    pub enabled: Option<bool>,
    #[schemars(schema_with = "duration")]
    pub interval: Option<String>,
    pub rules: BTreeMap<String, Rule>,
}

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
pub struct Rule {
    #[serde(default)]
    pub enabled: Option<bool>,
    #[schemars(length(min = 1), description = "MetricsQL. An alert is one series per answer.")]
    pub expr: String,
    #[serde(default)]
    #[schemars(description = "true records the answer as a metric with the name of the rule.")]
    pub record: Option<bool>,
    #[serde(default)]
    #[schemars(schema_with = "duration")]
    pub r#for: Option<String>,
    #[serde(default)]
    #[schemars(schema_with = "duration")]
    pub keep_firing_for: Option<String>,
    #[serde(default)]
    pub severity: Option<String>,
    #[serde(default)]
    pub summary: Option<String>,
    #[serde(default)]
    pub labels: Text,
    #[serde(default)]
    pub annotations: Text,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase", default)]
pub struct Scrape {
    pub enabled: Option<bool>,
    #[schemars(range(min = 1), description = "Metrics port of the program itself.")]
    pub port: Option<u16>,
    #[schemars(description = "Other targets, as host:port.")]
    pub targets: Vec<String>,
    pub path: Option<String>,
    #[schemars(schema_with = "duration")]
    pub interval: Option<String>,
    pub series_limit: Option<u32>,
}

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
pub enum Kind {
    StatefulSet,
    Deployment,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase", default)]
pub struct Program {
    pub kind: Option<Kind>,
    #[schemars(description = "Empty takes global.plexo.runtime.")]
    pub runtime: Option<Runtime>,
    #[schemars(schema_with = "directory")]
    pub state_root: Option<String>,
    #[schemars(schema_with = "closure", description = "Native: store path of the program.")]
    pub closure: String,
    #[schemars(schema_with = "closure")]
    pub tools: Option<String>,
    pub image: Image,
    pub replicas: Option<u8>,
    #[schemars(description = "A first word without / is a program of the closure.")]
    pub command: Vec<String>,
    #[schemars(description = "Values as text, or a valueFrom map.")]
    pub env: Open,
    pub env_from: Vec<Open>,
    pub state: State,
    pub resources: Open,
    pub volumes: Vec<Open>,
    pub volume_mounts: Vec<Open>,
    pub service_account_name: Option<String>,
    pub image_pull_secrets: Vec<Open>,
    pub annotations: Text,
    pub pod_annotations: Text,
    pub node_selector: Text,
    pub tolerations: Vec<Open>,
    pub pod_security_context: Open,
    pub security_context: Open,
    pub termination_grace_period_seconds: Option<u32>,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase", default)]
pub struct Role {
    pub enabled: Option<bool>,
    pub command: Vec<String>,
    pub args: Vec<String>,
    pub env: Open,
    pub env_from: Vec<Open>,
    pub ports: BTreeMap<String, u16>,
    pub probes: Probes,
    pub resources: Open,
    pub volume_mounts: Vec<Open>,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase", default)]
pub struct Probes {
    pub readiness: Open,
    pub liveness: Open,
}

macro_rules! component {
    ($name:ident { $($(#[$meta:meta])* $field:ident : $type:ty),* $(,)? }) => {
        #[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
        #[serde(rename_all = "camelCase")]
        pub struct $name {
            pub image: Image,
            #[schemars(schema_with = "closure", description = "Store path of the program, read when the runtime is native.")]
            pub closure: String,
            $($(#[$meta])* pub $field: $type,)*
            pub state: State,
            pub resources: Open,
            pub extra_args: Vec<String>,
            pub env: Open,
            pub annotations: Text,
            pub pod_annotations: Text,
            pub node_selector: Text,
            pub tolerations: Vec<Open>,
            pub image_pull_secrets: Vec<Open>,
            pub pod_security_context: Open,
            pub security_context: Open,
            #[serde(default)]
            pub name_override: String,
            #[serde(default)]
            pub fullname_override: String,
            #[serde(default, rename = "pleme-lib")]
            pub pleme_lib: Open,
            #[serde(default)]
            pub global: Global,
        }
    };
}

component!(CarrierValues {
    declare: Declare,
    probes: CarrierProbes,
    #[schemars(description = "Export the counters of the carrier itself.")]
    internal_metrics: bool,
    #[schemars(range(min = 60), description = "Seconds a metric stays exported after its last event.")]
    metrics_idle: u32,
});

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
pub struct Declare {
    #[schemars(description = "oci: image with sh, nats and jq that declares the streams.")]
    pub image: DeclareImage,
    #[schemars(range(min = 1))]
    pub wait_seconds: u32,
}

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
pub struct DeclareImage {
    #[schemars(schema_with = "repository")]
    pub repository: String,
    #[schemars(schema_with = "tag")]
    pub tag: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
pub struct CarrierProbes {
    #[schemars(description = "Read the streams and the file store of the bus.")]
    pub bus: bool,
    #[schemars(description = "Count the rows in the log store and the history store.")]
    pub rows: bool,
    #[schemars(range(min = 1), description = "Seconds between two readings.")]
    pub interval: u32,
}

component!(MetricsValues {
    #[schemars(schema_with = "age")]
    retention: String,
    #[schemars(schema_with = "duration", description = "A query about now answers with samples up to this much older.")]
    latency_offset: String,
    #[schemars(schema_with = "size", description = "Size the self-watch rule compares with. VictoriaMetrics itself stops at minFreeDisk.")]
    max_disk: String,
    #[schemars(schema_with = "size")]
    min_free_disk: String,
    #[schemars(schema_with = "size")]
    max_memory: String,
    series: Series,
    scrape: MetricsScrape,
});

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
pub struct Series {
    #[schemars(description = "New and active series accepted in one hour. 0 is no ceiling.")]
    pub hourly: u32,
    #[schemars(description = "The same for one day.")]
    pub daily: u32,
}

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
pub struct MetricsScrape {
    #[schemars(description = "Scrape the other parts of the stack.")]
    pub parts: bool,
    #[schemars(description = "Metric names of the parts that are not kept, as a whole-name regex. Empty keeps all of them.")]
    pub drop: String,
    #[schemars(schema_with = "duration")]
    pub interval: String,
    #[schemars(description = "Series accepted from one target.")]
    pub series_limit: u32,
    pub jobs: BTreeMap<String, Scrape>,
}

component!(LogsValues {
    #[schemars(schema_with = "age")]
    retention: String,
    #[schemars(schema_with = "size", description = "The oldest days are dropped above it.")]
    max_disk: String,
    #[schemars(schema_with = "size")]
    min_free_disk: String,
    #[schemars(schema_with = "size")]
    max_memory: String,
});

component!(HistoryValues {
    #[schemars(schema_with = "size", description = "Size the self-watch rule compares with. ClickHouse itself stops at minFreeDisk.")]
    max_disk: String,
    #[schemars(schema_with = "size")]
    min_free_disk: String,
    #[schemars(schema_with = "size")]
    max_memory: String,
    #[schemars(schema_with = "size")]
    mark_cache: String,
    #[schemars(range(min = 1))]
    max_threads: u16,
    #[schemars(description = "Networks the default user may come from. Empty is loopback in native and any in oci.")]
    networks: Vec<String>,
    tables: BTreeMap<String, Table>,
    #[schemars(description = "Extra ClickHouse server settings.")]
    settings: Open,
});

component!(RulesValues {
    #[schemars(schema_with = "duration")]
    interval: String,
    #[schemars(schema_with = "duration", description = "How far behind now a rule is evaluated.")]
    eval_delay: String,
    #[schemars(schema_with = "size")]
    max_memory: String,
    groups: BTreeMap<String, RuleGroup>,
    #[schemars(description = "Load the conservation rules of the ties.")]
    conservation: bool,
    notifier: Notifier,
    #[schemars(description = "Check each rule file at start and leave out a refused one.")]
    guard: bool,
});

component!(ObjectsValues {
    #[schemars(description = "oci: command of the container. Empty runs the image's own.")]
    command: Vec<String>,
    #[schemars(schema_with = "directory", description = "Directory of the objects. Empty takes the state directory.")]
    data_path: String,
    #[schemars(length(min = 1))]
    region: String,
    console: Switch,
    metrics: ObjectsMetrics,
    log_level: ObjectsLog,
    scale_to_zero: ScaleToZero,
    #[schemars(description = "As in pleme-lib.networkpolicy.v1.")]
    network_policy: Open,
});

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
pub struct ObjectsMetrics {
    pub push: bool,
    #[schemars(schema_with = "url", description = "Empty takes the metrics part.")]
    pub endpoint: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "lowercase")]
pub enum ObjectsLog {
    Error,
    Warn,
    Info,
    Debug,
    Trace,
}

component!(VectorsValues {
    #[schemars(description = "oci: command of the container. Empty runs the image's own.")]
    command: Vec<String>,
    #[schemars(schema_with = "directory", description = "Directory of the collections. Empty takes storage/ in the state directory.")]
    storage_path: String,
    #[schemars(schema_with = "directory", description = "Directory of the snapshots. Empty takes snapshots/ in the state directory.")]
    snapshots_path: String,
    on_disk: OnDisk,
    quantization: Quantization,
    #[schemars(description = "Send usage statistics to the developers of Qdrant.")]
    telemetry: bool,
    cors: bool,
    dashboard: bool,
    log_level: VectorsLog,
    scale_to_zero: ScaleToZero,
    #[schemars(description = "As in pleme-lib.networkpolicy.v1.")]
    network_policy: Open,
});

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
pub struct OnDisk {
    pub vectors: bool,
    pub payload: bool,
    pub index: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
pub struct Quantization {
    pub r#type: QuantizationType,
    #[schemars(description = "Read when the type is product.")]
    pub compression: Compression,
    #[schemars(description = "Read by Qdrant 1.19 and later. Empty follows onDisk.vectors.")]
    pub memory: Memory,
}

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "lowercase")]
pub enum QuantizationType {
    None,
    Scalar,
    Binary,
    Product,
}

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "lowercase")]
pub enum Compression {
    X4,
    X8,
    X16,
    X32,
    X64,
}

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "lowercase")]
pub enum Memory {
    #[serde(rename = "")]
    Inherit,
    Cold,
    Cached,
    Pinned,
}

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "UPPERCASE")]
pub enum VectorsLog {
    Trace,
    Debug,
    Info,
    Warn,
    Error,
}

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
pub struct EmbedderValues {
    pub image: EmbedderImage,
    #[serde(default)]
    #[schemars(schema_with = "closure", description = "Store path of llama.cpp, read when image.repository is empty.")]
    pub closure: String,
    #[serde(default)]
    #[schemars(description = "Part of a plexo this release serves. Empty is a release of its own.")]
    pub part: EmbedderPart,
    #[schemars(length(min = 1))]
    pub command: Vec<String>,
    pub model: Model,
    #[serde(default)]
    pub draft: Draft,
    pub server: LlamaServer,
    #[serde(default)]
    pub extra_args: Vec<String>,
    #[serde(default)]
    pub home: String,
    #[serde(default)]
    #[schemars(range(max = 1))]
    pub replica_count: u8,
    #[serde(default)]
    pub auth: ApiKey,
    #[serde(default)]
    pub scale_to_zero: ScaleToZero,
    #[serde(default)]
    pub global: Global,
    #[serde(flatten)]
    pub other: Open,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "lowercase")]
pub enum EmbedderPart {
    #[default]
    #[serde(rename = "")]
    None,
    Embedder,
}

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
pub struct EmbedderImage {
    #[schemars(description = "Empty needs closure.")]
    pub repository: String,
    #[serde(flatten)]
    pub other: Open,
}

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
pub struct Model {
    #[schemars(length(min = 1), regex(pattern = "\\.gguf$"))]
    pub path: String,
    #[schemars(length(min = 1))]
    pub alias: String,
    #[serde(flatten)]
    pub other: Open,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase", default)]
pub struct Draft {
    #[schemars(regex(pattern = "^$|\\.gguf$"))]
    pub path: String,
    #[serde(flatten)]
    pub other: Open,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase", default)]
pub struct ApiKey {
    #[schemars(description = "Secret with the API key. Empty is no key.")]
    pub secret_name: String,
    pub password_key: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "lowercase")]
pub enum FlashAttention {
    On,
    Off,
    Auto,
}

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "snake_case")]
pub enum CacheType {
    F16,
    Bf16,
    #[serde(rename = "q8_0")]
    Q80,
    #[serde(rename = "q4_0")]
    Q40,
    #[serde(rename = "q4_1")]
    Q41,
    #[serde(rename = "q5_0")]
    Q50,
    #[serde(rename = "q5_1")]
    Q51,
    #[serde(rename = "iq4_nl")]
    Iq4Nl,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "lowercase")]
pub enum Pooling {
    #[default]
    #[serde(rename = "")]
    Model,
    None,
    Mean,
    Cls,
    Last,
    Rank,
}

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
pub struct LlamaServer {
    #[schemars(length(min = 1))]
    pub host: String,
    #[schemars(range(min = 1))]
    pub port: u16,
    #[schemars(range(min = 512))]
    pub context_size: u32,
    #[serde(default)]
    pub gpu_layers: Option<u32>,
    #[serde(default)]
    pub flash_attn: Option<FlashAttention>,
    #[serde(default)]
    pub cache_type_k: Option<CacheType>,
    #[serde(default)]
    pub cache_type_v: Option<CacheType>,
    #[serde(default)]
    #[schemars(range(min = 1))]
    pub parallel: Option<u32>,
    #[serde(default)]
    pub cache_reuse: Option<u32>,
    #[serde(default)]
    pub jinja: Option<bool>,
    #[serde(default)]
    pub metrics: Option<bool>,
    #[serde(default)]
    #[schemars(description = "Serve embeddings only.")]
    pub embedding: Option<bool>,
    #[serde(default)]
    #[schemars(description = "Empty takes the model's own.")]
    pub pooling: Pooling,
    #[serde(default)]
    pub reranking: Option<bool>,
    #[serde(default)]
    pub batch_size: Option<u32>,
    #[serde(default)]
    #[schemars(description = "One text to embed must fit in it. 0 is the server's default.")]
    pub ubatch_size: Option<u32>,
    #[serde(default)]
    #[schemars(description = "Seconds without a call before the model is freed. 0 keeps it.")]
    pub sleep_idle_seconds: Option<u32>,
    #[serde(flatten)]
    pub other: Open,
}

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
pub struct Notifier {
    #[schemars(description = "Alertmanager addresses. Empty evaluates the rules and sends nothing.")]
    pub urls: Vec<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
pub struct TapValues {
    pub items: Vec<Tap>,
    pub stream: TapStream,
    pub carry: TapCarry,
    pub annotations: Text,
    pub pod_annotations: Text,
    pub node_selector: Text,
    pub tolerations: Vec<Open>,
    pub image_pull_secrets: Vec<Open>,
    pub pod_security_context: Open,
    pub security_context: Open,
    #[serde(default)]
    pub name_override: String,
    #[serde(default)]
    pub fullname_override: String,
    #[serde(default, rename = "pleme-lib")]
    pub pleme_lib: Open,
    #[serde(default)]
    pub global: Global,
}

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
pub struct Tap {
    #[schemars(length(min = 1), regex(pattern = "^[a-z0-9]([a-z0-9-]*[a-z0-9])?$"))]
    pub name: String,
    #[serde(default)]
    pub enabled: Option<bool>,
    #[serde(default)]
    pub image: Image,
    #[serde(default)]
    #[schemars(schema_with = "closure")]
    pub closure: String,
    #[schemars(length(min = 1))]
    pub command: Vec<String>,
    #[serde(default)]
    #[schemars(description = "Arguments. Empty is the path of the config file.")]
    pub config_args: Vec<String>,
    #[serde(default)]
    #[schemars(description = "Config of the tap. nats.url and metrics.listen are filled in when they are not set.")]
    pub config: Open,
    #[serde(default)]
    #[schemars(range(min = 1))]
    pub metrics_port: Option<u16>,
    #[serde(default)]
    pub env: Open,
    #[serde(default)]
    pub resources: Open,
    #[serde(default)]
    pub volumes: Vec<Open>,
    #[serde(default)]
    pub volume_mounts: Vec<Open>,
}

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
pub struct TapStream {
    pub enabled: bool,
    #[schemars(length(min = 1))]
    pub name: String,
    #[serde(flatten)]
    pub settings: Open,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase", default)]
pub struct TapCarry {
    pub enabled: bool,
    #[serde(flatten)]
    pub carry: Open,
}

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
pub struct RolesValues {
    pub plexo: Contract,
    #[schemars(description = "Extra Kubernetes objects, by name.")]
    pub objects: BTreeMap<String, Open>,
    #[serde(default)]
    pub name_override: String,
    #[serde(default)]
    pub fullname_override: String,
    #[serde(default, rename = "pleme-lib")]
    pub pleme_lib: Open,
    #[serde(default)]
    pub global: Global,
}

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
pub struct Watch {
    pub enabled: bool,
    #[schemars(schema_with = "duration")]
    pub interval: String,
    pub component_down: WatchRule,
    pub bus_down: WatchAfter,
    pub tie_missing: WatchRule,
    pub carrier_behind: WatchPending,
    pub carrier_errors: WatchRule,
    pub disk_near_limit: WatchPercent,
    pub series_near_ceiling: WatchPercent,
    pub heartbeat: WatchHeartbeat,
}

macro_rules! watch_rule {
    ($name:ident { $($(#[$meta:meta])* $field:ident : $type:ty),* $(,)? }) => {
        #[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
        #[serde(rename_all = "camelCase")]
        pub struct $name {
            pub enabled: bool,
            #[schemars(schema_with = "duration")]
            pub r#for: String,
            pub severity: String,
            $($(#[$meta])* pub $field: $type,)*
        }
    };
}

watch_rule!(WatchRule {});
watch_rule!(WatchAfter {
    #[schemars(range(min = 1), description = "Seconds without an answer.")]
    after: u32,
});
watch_rule!(WatchPending {
    #[schemars(range(min = 1), description = "Events that may wait.")]
    pending: u32,
});
watch_rule!(WatchPercent {
    #[schemars(range(min = 1, max = 100))]
    percent: u8,
});

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
pub struct WatchHeartbeat {
    pub enabled: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
pub struct PlexoValues {
    pub global: Global,
    #[schemars(description = "The tie of the stack itself: carry subjects without a chart of your own.")]
    pub plexo: Contract,
    pub watch: Watch,
    #[schemars(description = "Values of pleme-nats.")]
    pub bus: Open,
    #[schemars(description = "Values of pleme-carrier.")]
    pub carrier: Open,
    #[schemars(description = "Values of pleme-victoria-logs.")]
    pub logs: Open,
    #[schemars(description = "Values of pleme-victoria-metrics.")]
    pub metrics: Open,
    #[schemars(description = "Values of pleme-clickhouse.")]
    pub history: Open,
    #[schemars(description = "Values of pleme-vmalert.")]
    pub rules: Open,
    #[schemars(description = "Values of pleme-rustfs, the part objects.")]
    pub object_store: Open,
    #[schemars(description = "Values of pleme-qdrant.")]
    pub vectors: Open,
    #[schemars(description = "Values of pleme-llama-server.")]
    pub embedder: Open,
    #[schemars(description = "Values of pleme-escuta-tap.")]
    pub taps: Open,
    #[schemars(description = "Values of pleme-roles.")]
    pub roles: Open,
    #[schemars(description = "Extra Kubernetes objects, by name.")]
    pub objects: BTreeMap<String, Open>,
    #[serde(default)]
    pub name_override: String,
    #[serde(default)]
    pub fullname_override: String,
    #[serde(default, rename = "pleme-lib")]
    pub pleme_lib: Open,
}

#[must_use]
pub fn carrier() -> Value {
    strict_schema_value::<CarrierValues>()
}

#[must_use]
pub fn metrics() -> Value {
    strict_schema_value::<MetricsValues>()
}

#[must_use]
pub fn logs() -> Value {
    strict_schema_value::<LogsValues>()
}

#[must_use]
pub fn history() -> Value {
    strict_schema_value::<HistoryValues>()
}

#[must_use]
pub fn rules() -> Value {
    strict_schema_value::<RulesValues>()
}

#[must_use]
pub fn objects() -> Value {
    strict_schema_value::<ObjectsValues>()
}

#[must_use]
pub fn vectors() -> Value {
    strict_schema_value::<VectorsValues>()
}

#[must_use]
pub fn embedder() -> Value {
    strict_schema_value::<EmbedderValues>()
}

#[must_use]
pub fn taps() -> Value {
    strict_schema_value::<TapValues>()
}

#[must_use]
pub fn roles() -> Value {
    strict_schema_value::<RolesValues>()
}

#[must_use]
pub fn umbrella() -> Value {
    strict_schema_value::<PlexoValues>()
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::CHARTS;
    use std::path::Path;

    fn matches(pattern: &str, value: &str) -> bool {
        regex::Regex::new(pattern).unwrap().is_match(value)
    }

    #[test]
    fn a_size_an_age_and_a_duration_have_units() {
        for ok in ["0", "256M", "10G", "64MB", "1Ti"] {
            assert!(matches(SIZE, ok), "{ok} should be a size");
        }
        for bad in ["", "10 G", "1.5G", "big"] {
            assert!(!matches(SIZE, bad), "{bad} should be refused");
        }
        for ok in ["12h", "30d", "4w", "2y"] {
            assert!(matches(AGE, ok), "{ok} should be an age");
        }
        for bad in ["0d", "30", "1m", "1d12h"] {
            assert!(!matches(AGE, bad), "{bad} should be refused");
        }
        for ok in ["0s", "30s", "1h30m"] {
            assert!(matches(DURATION, ok), "{ok} should be a duration");
        }
        for bad in ["", "30", "soon"] {
            assert!(!matches(DURATION, bad), "{bad} should be refused");
        }
    }

    #[test]
    fn every_chart_of_the_stack_has_a_schema_that_is_closed_at_the_top() {
        for chart in [
            "plexo",
            "pleme-carrier",
            "pleme-victoria-metrics",
            "pleme-victoria-logs",
            "pleme-clickhouse",
            "pleme-vmalert",
            "pleme-rustfs",
            "pleme-qdrant",
            "pleme-escuta-tap",
            "pleme-roles",
        ] {
            let entry = CHARTS
                .iter()
                .find(|c| c.chart == chart)
                .unwrap_or_else(|| panic!("{chart} has no schema"));
            let schema = (entry.generate)();
            assert_eq!(schema["additionalProperties"], Value::Bool(false), "{chart} is open");
            for key in ["global", "pleme-lib"] {
                assert!(schema["properties"].get(key).is_some(), "{chart} refuses {key}");
            }
        }
    }

    #[test]
    fn a_misspelled_key_of_a_tie_is_refused() {
        let schema = roles();
        for definition in ["Contract", "Carry", "CarryHistory", "Metric", "Rule", "Role", "Program", "Plan"] {
            assert_eq!(
                schema["definitions"][definition]["additionalProperties"],
                Value::Bool(false),
                "{definition} is open"
            );
        }
    }

    fn shipped<T: serde::de::DeserializeOwned>(chart: &str) -> T {
        let path = Path::new(env!("CARGO_MANIFEST_DIR"))
            .join("../charts")
            .join(chart)
            .join("values.yaml");
        let text = std::fs::read_to_string(&path).unwrap_or_else(|e| panic!("{}: {e}", path.display()));
        serde_yaml::from_str::<T>(&text).unwrap_or_else(|e| panic!("{chart}: {e}"))
    }

    #[test]
    fn no_two_parts_of_the_plan_share_a_default_port() {
        let values: Value = shipped("plexo");
        let parts = values["global"]["plexo"].as_object().expect("a plan");
        let mut ports: Vec<i64> = parts
            .values()
            .filter_map(Value::as_object)
            .flat_map(|part| part.iter().filter(|(key, _)| key.to_lowercase().ends_with("port")).filter_map(|(_, port)| port.as_i64()))
            .collect();
        let count = ports.len();
        assert_eq!(count, 12, "{ports:?}");
        ports.sort_unstable();
        ports.dedup();
        assert_eq!(ports.len(), count, "{ports:?}");
    }

    #[test]
    fn a_login_of_a_new_part_takes_a_secret_and_no_value() {
        for schema in [umbrella(), objects(), vectors()] {
            for definition in ["Auth", "ObjectsPart", "VectorsPart", "ScaleToZero", "Wake"] {
                if let Some(found) = schema["definitions"].get(definition) {
                    assert_eq!(found["additionalProperties"], Value::Bool(false), "{definition} is open");
                }
            }
            let auth = schema["definitions"]["Auth"]["properties"].as_object().expect("Auth has properties");
            let keys: Vec<&str> = auth.keys().map(String::as_str).collect();
            assert_eq!(keys, ["passwordKey", "secretName", "userKey"]);
        }
        let key = embedder()["definitions"]["ApiKey"].clone();
        assert_eq!(key["additionalProperties"], Value::Bool(false));
        assert!(key["properties"].get("value").is_none());
    }

    #[test]
    fn a_llama_server_release_may_still_carry_a_key_the_schema_does_not_name() {
        let schema = embedder();
        assert_ne!(schema["additionalProperties"], Value::Bool(false));
        assert_ne!(schema["definitions"]["LlamaServer"]["additionalProperties"], Value::Bool(false));
        assert_eq!(schema["definitions"]["Model"]["properties"]["path"]["pattern"], "\\.gguf$");
    }

    #[test]
    fn the_shipped_values_parse_as_the_types_they_are_checked_against() {
        fn read<T: serde::de::DeserializeOwned>(chart: &str) {
            shipped::<T>(chart);
        }
        read::<PlexoValues>("plexo");
        read::<CarrierValues>("pleme-carrier");
        read::<MetricsValues>("pleme-victoria-metrics");
        read::<LogsValues>("pleme-victoria-logs");
        read::<HistoryValues>("pleme-clickhouse");
        read::<RulesValues>("pleme-vmalert");
        read::<ObjectsValues>("pleme-rustfs");
        read::<VectorsValues>("pleme-qdrant");
        read::<EmbedderValues>("pleme-llama-server");
        read::<TapValues>("pleme-escuta-tap");
        read::<RolesValues>("pleme-roles");
    }
}
