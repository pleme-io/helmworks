use schemars::JsonSchema;
use serde::{Deserialize, Serialize};
use serde_json::Value;
use std::collections::BTreeMap;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "kebab-case")]
#[schemars(rename = "PlacementRuntime")]
#[schemars(description = "Where a release runs. engenho-native: a host process from a Nix closure on an engenho node (image nix:<closure>, no container runtime). kubernetes-oci: a pod from an OCI image that substrate builds from the same Nix, on any Kubernetes cluster.")]
pub enum Runtime {
    EngenhoNative,
    KubernetesOci,
}

#[derive(Debug, Clone, Copy, Default, PartialEq, Eq, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "kebab-case")]
#[schemars(description = "The cloud the release's nodes or cluster live on: none for owned hardware (an engenho node, a home cluster), aws (EKS), gcp (GKE), azure (AKS).")]
pub enum Cloud {
    #[default]
    None,
    Aws,
    Gcp,
    Azure,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
#[schemars(rename = "RuntimePlacement")]
#[schemars(description = "Where the release runs and how its pods are isolated. runtime is chosen per release and never inferred: a protocol refuses to render without it. The isolation keys (enabled, nodeSelector, tolerations, affinity, provisioner) are pleme-lib.placement's.")]
pub struct Placement {
    pub runtime: Option<Runtime>,
    pub cloud: Option<Cloud>,
    pub enabled: Option<bool>,
    pub node_selector: Option<BTreeMap<String, String>>,
    pub tolerations: Option<Vec<Value>>,
    pub affinity: Option<BTreeMap<String, Value>>,
    pub provisioner: Option<String>,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
#[schemars(description = "Protocol observable v1: the workload is scraped, its stdout reaches the logs store, its rules are evaluated and its dashboards are provisioned, on every placement.")]
pub struct Observable {
    pub enabled: Option<bool>,
    #[schemars(regex(pattern = "^$|^[a-z0-9]([a-z0-9-]{0,50}[a-z0-9])?$"), description = "The service name every signal carries (scrape job, OTEL_SERVICE_NAME). Empty: the release fullname.")]
    pub service: Option<String>,
    pub metrics: Option<ObservableMetrics>,
    pub logs: Option<Toggle>,
    pub traces: Option<Toggle>,
    #[schemars(description = "Rule groups in the vmalert and PrometheusRule shape: {name, rules: [...]}.")]
    pub rules: Option<Vec<RuleGroup>>,
    pub dashboards: Option<Vec<Dashboard>>,
    pub bind: Option<ObservableBind>,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
pub struct ObservableMetrics {
    pub enabled: Option<bool>,
    #[schemars(range(min = 1, max = 65535), description = "The port the process serves metrics on.")]
    pub port: Option<u32>,
    #[schemars(regex(pattern = "^/"))]
    pub path: Option<String>,
    #[schemars(regex(pattern = "^[0-9]+(ms|s|m|h)$"))]
    pub interval: Option<String>,
    #[schemars(regex(pattern = "^[0-9]+(ms|s|m|h)$"))]
    pub scrape_timeout: Option<String>,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, JsonSchema)]
pub struct Toggle {
    pub enabled: Option<bool>,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, JsonSchema)]
pub struct RuleGroup {
    #[schemars(length(min = 1))]
    pub name: String,
    #[schemars(length(min = 1))]
    pub rules: Vec<Value>,
    pub interval: Option<String>,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, JsonSchema)]
pub struct Dashboard {
    #[schemars(regex(pattern = "^[a-z0-9]([a-z0-9-]{0,40}[a-z0-9])?$"))]
    pub name: String,
    pub json: Option<String>,
    pub file: Option<String>,
    pub folder: Option<String>,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
#[schemars(description = "Per-placement bindings; only the one for placement.runtime is read.")]
pub struct ObservableBind {
    pub engenho_native: Option<ObservableEngenho>,
    pub kubernetes_oci: Option<ObservableKubernetes>,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
pub struct ObservableEngenho {
    #[schemars(description = "The address the node's metrics store scrapes the process at (host:port is this host and metrics.port). Required when metrics are on.")]
    pub host: Option<String>,
    #[schemars(regex(pattern = "^$|^https?://[^ ]+$"))]
    pub otlp: Option<String>,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
pub struct ObservableKubernetes {
    pub flavor: Option<Flavor>,
    #[schemars(description = "The Service port name that serves metrics.port. Required when metrics are on.")]
    pub port_name: Option<String>,
    #[schemars(regex(pattern = "^$|^https?://[^ ]+$"))]
    pub otlp: Option<String>,
}

#[derive(Debug, Clone, Copy, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "kebab-case")]
pub enum Flavor {
    Vm,
    Prometheus,
}


#[derive(Debug, Clone, Default, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
#[schemars(description = "Protocol evented v1: the workload's JetStream streams and durable consumers exist with this spec before it runs, and NATS_URL names the broker, on every placement.")]
pub struct Evented {
    pub enabled: Option<bool>,
    #[schemars(regex(pattern = "^$|^[a-z0-9]([a-z0-9-]{0,50}[a-z0-9])?$"))]
    pub service: Option<String>,
    pub streams: Option<BTreeMap<String, Stream>>,
    pub consumers: Option<BTreeMap<String, BTreeMap<String, Consumer>>>,
    #[schemars(description = "Subjects the workload publishes on.")]
    pub publishes: Option<Vec<String>>,
    #[schemars(description = "Subjects the workload reads.")]
    pub subscribes: Option<Vec<String>>,
    #[schemars(description = "Key-value buckets, by name: the program's state (one bucket per program, the stream keeps the history).")]
    pub kv: Option<BTreeMap<String, KvBucket>>,
    #[schemars(description = "Object store buckets, by name: payloads too large for an envelope, passed by reference.")]
    pub objects: Option<BTreeMap<String, ObjectBucket>>,
    pub dead_letter: Option<DeadLetter>,
    #[schemars(description = "Request subjects the workload answers, in a queue group.")]
    pub serves: Option<Vec<Serve>>,
    #[schemars(description = "Request subjects the workload calls and how long each call waits.")]
    pub calls: Option<Vec<Call>>,
    #[schemars(range(min = 1, max = 64), description = "Values kept per key in a bucket that names no history.")]
    pub kv_history: Option<u32>,
    #[schemars(regex(pattern = "^[0-9]+(ms|s|m)$"), description = "How long a call that names no timeout waits for its reply.")]
    pub call_timeout: Option<String>,
    pub bind: Option<EventedBind>,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
pub struct Stream {
    #[schemars(length(min = 1))]
    pub subjects: Vec<String>,
    pub retention: Option<Retention>,
    pub storage: Option<Storage>,
    #[schemars(range(min = 1, max = 5))]
    pub replicas: Option<u32>,
    pub max_msgs: Option<i64>,
    pub max_msgs_per_subject: Option<i64>,
    pub max_bytes: Option<String>,
    pub max_msg_size: Option<String>,
    pub max_age: Option<String>,
    pub duplicate_window: Option<String>,
    pub discard: Option<Discard>,
    pub deny_delete: Option<bool>,
    pub deny_purge: Option<bool>,
    pub allow_direct: Option<bool>,
    pub discard_new_per_subject: Option<bool>,
    pub compression: Option<String>,
    pub allow_rollup_hdrs: Option<bool>,
}

#[derive(Debug, Clone, Copy, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "lowercase")]
pub enum Retention {
    Limits,
    Interest,
    Workqueue,
}

#[derive(Debug, Clone, Copy, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "lowercase")]
pub enum Storage {
    File,
    Memory,
}

#[derive(Debug, Clone, Copy, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "lowercase")]
pub enum Discard {
    Old,
    New,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
pub struct Consumer {
    pub ack_policy: Option<String>,
    pub ack_wait: Option<String>,
    pub max_ack_pending: Option<i64>,
    pub max_deliver: Option<i64>,
    pub filter_subject: Option<String>,
    pub filter_subjects: Option<Vec<String>>,
    pub replay_policy: Option<String>,
    pub deliver_policy: Option<String>,
    pub max_batch: Option<i64>,
    pub max_waiting: Option<i64>,
    pub max_expires: Option<String>,
    pub inactive_threshold: Option<String>,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
#[schemars(description = "Per-placement bindings; only the one for placement.runtime is read.")]
pub struct EventedBind {
    pub engenho_native: Option<EventedEngenho>,
    pub kubernetes_oci: Option<EventedKubernetes>,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
pub struct EventedEngenho {
    #[schemars(regex(pattern = "^$|^(nats|tls)://[^ ]+$"), description = "The node's NATS. Required.")]
    pub server_url: Option<String>,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
pub struct EventedKubernetes {
    #[schemars(regex(pattern = "^$|^(nats|tls)://[^ ]+$"), description = "The cluster's NATS (a pleme-nats release). Required.")]
    pub server_url: Option<String>,
    pub cluster_size: Option<u32>,
    pub creds_secret: Option<BTreeMap<String, Value>>,
    pub nkey_secret: Option<BTreeMap<String, Value>>,
    pub tls: Option<BTreeMap<String, Value>>,
    pub drift_check: Option<BTreeMap<String, Value>>,
    #[schemars(description = "pleme-lib.jetstream's jetstreamInit: the init Job's image, wait and hook phase.")]
    pub init: Option<BTreeMap<String, Value>>,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
#[schemars(description = "Protocol alerting v1: silence is an alert. A witness fires when a timestamp metric stops advancing; a counter gap fires when what came in did not come out. The rules join observable's rule set, so observable must be on.")]
pub struct Alerting {
    pub enabled: Option<bool>,
    #[schemars(regex(pattern = "^$|^[a-z0-9]([a-z0-9-]{0,50}[a-z0-9])?$"))]
    pub service: Option<String>,
    #[schemars(range(min = 1), description = "The workload's tick: how often it advances its witness metrics.")]
    pub tick_seconds: Option<u32>,
    #[schemars(range(min = 1), description = "Ticks of silence before a witness fires, when it names no maxAgeSeconds.")]
    pub silent_ticks: Option<u32>,
    #[schemars(description = "The severity label every rule carries unless it names its own.")]
    pub severity: Option<String>,
    #[schemars(regex(pattern = "^[0-9]+(s|m|h|d)$"), description = "How long a counter gap holds before it fires, when it names no for.")]
    pub gap_for: Option<String>,
    #[schemars(regex(pattern = "^[0-9]+(s|m|h|d)$"), description = "The increase window of a counter gap that names none.")]
    pub gap_window: Option<String>,
    pub witnesses: Option<Vec<Witness>>,
    pub counter_gaps: Option<Vec<CounterGap>>,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
pub struct Witness {
    #[schemars(regex(pattern = "^[a-zA-Z_:][a-zA-Z0-9_:]*$"), description = "A gauge holding a unix timestamp in seconds the workload advances on each tick.")]
    pub metric: String,
    #[schemars(range(min = 1), description = "Seconds since the last advance before the witness fires. Unset: tickSeconds times silentTicks.")]
    pub max_age_seconds: Option<u32>,
    #[schemars(regex(pattern = "^[A-Z][A-Za-z0-9]*$"), description = "The alert name. Unset: the metric in CamelCase plus Silent.")]
    pub name: Option<String>,
    pub severity: Option<String>,
    pub summary: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
#[serde(untagged)]
pub enum Counters {
    One(String),
    Many(Vec<String>),
}

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
pub struct CounterGap {
    #[serde(rename = "in")]
    #[schemars(description = "The counter (or counters, summed) of what came in.")]
    pub input: Counters,
    #[schemars(description = "The counter (or counters, each subtracted) of what came out.")]
    pub out: Counters,
    #[serde(rename = "for")]
    #[schemars(regex(pattern = "^[0-9]+(s|m|h|d)$"), description = "How long the gap holds before the alert fires.")]
    pub hold: Option<String>,
    #[schemars(regex(pattern = "^[0-9]+(s|m|h|d)$"), description = "The increase window both sides are counted over.")]
    pub window: Option<String>,
    #[schemars(regex(pattern = "^[A-Z][A-Za-z0-9]*$"), description = "The alert name. Unset: the first in counter in CamelCase plus Gap.")]
    pub name: Option<String>,
    pub severity: Option<String>,
    pub summary: Option<String>,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
#[schemars(description = "Protocol secret-consuming v1: every secretRefs entry is a read-only file at its path, on every placement, and never a literal in values. engenho-native: the node places the file from the store reference; kubernetes-oci: an ExternalSecret materializes it.")]
pub struct SecretConsuming {
    pub enabled: Option<bool>,
    #[schemars(regex(pattern = "^$|^[a-z0-9]([a-z0-9-]{0,50}[a-z0-9])?$"))]
    pub service: Option<String>,
    pub bind: Option<SecretConsumingBind>,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
#[schemars(description = "Per-placement bindings; only the one for placement.runtime is read.")]
pub struct SecretConsumingBind {
    pub engenho_native: Option<SecretNodeBind>,
    pub kubernetes_oci: Option<SecretOciBind>,
}

#[derive(Debug, Clone, Copy, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "kebab-case")]
pub enum NodeSecretBinding {
    NodeFile,
}

#[derive(Debug, Clone, Copy, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "kebab-case")]
pub enum OciSecretBinding {
    ExternalSecret,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
pub struct SecretNodeBind {
    #[schemars(description = "node-file: the node writes each reference's value to path/file, read-only, before the process starts.")]
    pub binding: Option<NodeSecretBinding>,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
pub struct SecretOciBind {
    #[schemars(description = "external-secret: one ExternalSecret per reference, mounted read-only at its path.")]
    pub binding: Option<OciSecretBinding>,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
#[schemars(description = "A JetStream key-value bucket: the stream KV_<name> on subjects $KV.<name>.>, created by the same executor as the streams.")]
pub struct KvBucket {
    #[schemars(range(min = 1, max = 64), description = "Values kept per key. Unset: evented.kvHistory.")]
    pub history: Option<u32>,
    #[schemars(regex(pattern = "^$|^[0-9]+(ms|s|m|h)$"), description = "How long a value lives. Unset or 0s: forever.")]
    pub ttl: Option<String>,
    pub max_bytes: Option<String>,
    pub storage: Option<Storage>,
    #[schemars(range(min = 1, max = 5))]
    pub replicas: Option<u32>,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
#[schemars(description = "A JetStream object store bucket: the stream OBJ_<name> on subjects $O.<name>.C.> and $O.<name>.M.>, for payloads too large for an envelope.")]
pub struct ObjectBucket {
    #[schemars(regex(pattern = "^$|^[0-9]+(ms|s|m|h)$"))]
    pub ttl: Option<String>,
    pub max_bytes: Option<String>,
    pub storage: Option<Storage>,
    #[schemars(range(min = 1, max = 5))]
    pub replicas: Option<u32>,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
#[schemars(description = "A message a durable cannot finish becomes a dead row: the republisher reads each durable's max-deliveries advisory and publishes on subject.max_deliver.")]
pub struct DeadLetter {
    pub enabled: Option<bool>,
    #[schemars(description = "The dead-row subject prefix. Unset: <service>.dead.")]
    pub subject: Option<String>,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
pub struct Serve {
    #[schemars(length(min = 1), description = "The request subject the workload answers.")]
    pub subject: String,
    #[schemars(regex(pattern = "^$|^[A-Za-z0-9_-]+$"), description = "The queue group that shares the requests. Unset: the service.")]
    pub queue_group: Option<String>,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
pub struct Call {
    #[schemars(length(min = 1), description = "The request subject the workload calls.")]
    pub subject: String,
    #[schemars(regex(pattern = "^[0-9]+(ms|s|m)$"), description = "How long a call waits for its reply. Unset: evented.callTimeout.")]
    pub timeout: Option<String>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "lowercase")]
#[schemars(description = "A model grade, lowest first.")]
pub enum Grade {
    Ergo,
    Frontier,
}

impl Grade {
    pub const LADDER: [Grade; 2] = [Grade::Ergo, Grade::Frontier];
}

#[derive(Debug, Clone, Copy, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "lowercase")]
#[schemars(description = "A stage kind across every flow (FACTORY-ONTOLOGY §9 layer).")]
pub enum Layer {
    Sense,
    Decide,
    Make,
    Check,
    Ask,
    Deliver,
    Tell,
}

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
#[schemars(description = "One route. A call matches when every field the route names equals the call's; the route naming the most fields wins. Only a route that names neither role nor layer reaches the socket's routes file, which keys by task class alone.")]
pub struct Route {
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub role: Option<String>,
    #[schemars(length(min = 1), description = "The task class, or * for every class.")]
    pub class: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub layer: Option<Layer>,
    #[schemars(length(min = 1), description = "Model grades in the order a call climbs them.")]
    pub grades: Vec<Grade>,
    #[serde(default)]
    #[schemars(description = "A registry key: the route's model regardless of grade. Empty: the first grade with an enabled model.")]
    pub pin: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    #[schemars(
        range(min = 1, max = 3600),
        description = "How long one call on this route may take. Unset: the caller's own deadline, under the socket adapter's own bound."
    )]
    pub timeout_seconds: Option<u32>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    #[schemars(
        range(min = 1),
        description = "The most output tokens one call on this route may take. Unset: the caller's own budget."
    )]
    pub max_output_tokens: Option<u32>,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
#[schemars(description = "model-using v1: the workload calls models only through the model socket, by route. Every class climbs the grades its route names; a class no route names takes route *, the cheapest grade by default.")]
pub struct ModelUsing {
    pub enabled: Option<bool>,
    #[schemars(regex(pattern = "^[a-z0-9]([a-z0-9-]{0,50}[a-z0-9])?$"), description = "The service the contract names. Unset: the release fullname.")]
    pub service: Option<String>,
    #[schemars(description = "The grade ladder, lowest first.")]
    pub grades: Option<Vec<Grade>>,
    pub routes: Option<Vec<Route>>,
    pub budget: Option<ModelBudget>,
    #[schemars(description = "The NATS subject prefix of the model socket the workload calls.")]
    pub subject_prefix: Option<String>,
}

#[derive(Debug, Clone, Copy, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "lowercase")]
pub enum BudgetSource {
    Declaration,
    Values,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
#[schemars(description = "The spend bound. From the declaration by default: the program's declaration carries it and the socket enforces it. From values: microsPerDay here.")]
pub struct ModelBudget {
    pub source: Option<BudgetSource>,
    #[schemars(range(min = 1))]
    pub micros_per_day: Option<u64>,
}
