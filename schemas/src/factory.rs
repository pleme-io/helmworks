use helm_forge::values_schema::{definition_mut, remove_properties, strict_schema_value};
use schemars::JsonSchema;
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use std::collections::BTreeMap;

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
pub struct FactoryValues {
    pub factory: Identity,
    pub engenho: Engenho,
    #[serde(default)]
    pub placement: Placement,
    #[serde(default)]
    #[schemars(description = "The node a scheduled program's pod is pinned to (spec.nodeName).")]
    pub node: String,
    #[serde(default)]
    #[schemars(description = "The namespace every program is declared in. Empty: the release namespace.")]
    pub namespace: String,
    pub programs: Programs,
    pub skills: Skills,
    pub models: Models,
    #[serde(default, rename = "engenho-unit")]
    pub engenho_unit: BTreeMap<String, Value>,
    #[serde(default)]
    pub global: BTreeMap<String, Value>,
}

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
#[schemars(description = "Which factory this release is. One release is one factory; every enabled program must belong to it (the chart's catalog), so a program of another factory is refused at render.")]
pub struct Identity {
    #[serde(default)]
    #[schemars(
        regex(pattern = "^$|^[a-z][a-z0-9-]{0,62}$"),
        description = "The factory's name as its declaration spells it (integrations, ticket-research, integration-maintenance, akeyless-estate), or plane for the substrate the factories share. Required once any program is enabled."
    )]
    pub name: String,
    #[serde(default)]
    #[schemars(description = "Where the factory's declaration lives: a repository path or a store path. Carried as data; nothing renders from it.")]
    pub declaration: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
pub struct Engenho {
    #[serde(default)]
    #[schemars(
        regex(pattern = "^$|^/nix/store/[^/]+$"),
        description = "The engenho closure; the image is nix:<package> and the command its bin/engenho. Required once any program is enabled."
    )]
    pub package: String,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, JsonSchema)]
#[schemars(description = "Where the release's programs run. One set of values renders on either runtime; only the workload shape changes.")]
pub struct Placement {
    #[serde(default)]
    pub runtime: Runtime,
}

#[derive(Debug, Clone, Copy, Default, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "kebab-case")]
#[schemars(description = "engenho-native: each program is its Nix closure run by engenho unit-run (a DaemonSet, or a CronJob pinned to node). kubernetes-oci: each program is a Deployment or CronJob from the OCI image substrate builds of the same Nix, configured by ConfigMap and Secret references.")]
pub enum Runtime {
    #[default]
    EngenhoNative,
    KubernetesOci,
}

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
#[schemars(description = "The program's kubernetes-oci shape: the image substrate builds from the program's Nix, how it starts, and where its configuration comes from. Read only under placement.runtime kubernetes-oci.")]
pub struct Oci {
    pub image: Image,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    #[schemars(description = "The container's command. Empty: the image's entrypoint.")]
    pub command: Vec<String>,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub args: Vec<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub config: Option<ConfigRefs>,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub ports: Vec<Port>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    #[schemars(description = "A Kubernetes liveness probe, as the container spec spells it.")]
    pub liveness_probe: Option<BTreeMap<String, Value>>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    #[schemars(description = "A Kubernetes readiness probe, as the container spec spells it.")]
    pub readiness_probe: Option<BTreeMap<String, Value>>,
}

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
pub struct Image {
    #[schemars(regex(pattern = "^[a-z0-9][a-z0-9./_-]*[a-z0-9]$"), description = "The image repository the substrate build is pushed to.")]
    pub repository: String,
    #[serde(default)]
    #[schemars(regex(pattern = "^$|^[A-Za-z0-9_][A-Za-z0-9_.-]{0,127}$"))]
    pub tag: String,
    #[serde(default)]
    #[schemars(regex(pattern = "^$|^sha256:[a-f0-9]{64}$"), description = "The pushed image's digest; set, it pins the image.")]
    pub digest: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
#[schemars(description = "Where the program's settings come from in place of its unit file: every key becomes an environment variable (envFrom), so the program reads the names its unit sets today.")]
pub struct ConfigRefs {
    #[serde(default)]
    #[schemars(regex(pattern = "^$|^[a-z0-9]([-a-z0-9.]*[a-z0-9])?$"))]
    pub config_map: String,
    #[serde(default)]
    #[schemars(regex(pattern = "^$|^[a-z0-9]([-a-z0-9.]*[a-z0-9])?$"))]
    pub secret: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
pub struct Port {
    #[schemars(regex(pattern = "^[a-z0-9]([-a-z0-9]{0,13}[a-z0-9])?$"))]
    pub name: String,
    #[schemars(range(min = 1, max = 65535))]
    pub container_port: u32,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, JsonSchema)]
pub struct NoStages {}

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
pub struct Program<S> {
    #[schemars(description = "Run the program. Off renders nothing for it.")]
    pub enabled: bool,
    #[serde(default)]
    #[schemars(
        regex(pattern = "^$|^/nix/store/[^/]+/.+\\.service$"),
        description = "The rendered systemd unit `engenho unit-run` runs. Required when enabled."
    )]
    pub unit: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    #[schemars(
        regex(pattern = "^[a-z_][a-z0-9_-]{0,31}$"),
        description = "Run as this account instead of the unit's own User=; required for a DynamicUser unit."
    )]
    pub user: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    #[schemars(regex(pattern = "^[a-z_][a-z0-9_-]{0,31}$"), description = "Run as this group; default user.")]
    pub group: Option<String>,
    #[serde(default)]
    #[schemars(
        regex(pattern = "^$|^[a-zA-Z0-9_.-]+\\.slice$"),
        description = "The systemd slice engenho places the pod in (annotation engenho.pleme.io/slice)."
    )]
    pub slice: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub resources: Option<Resources>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    #[schemars(
        length(min = 9),
        description = "A cron schedule: the program is a oneshot CronJob pinned to node."
    )]
    pub schedule: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub oci: Option<Oci>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    #[schemars(description = "The flow's stage switches, as the node renders them into the program's settings document. Data: the workload is the same object either way.")]
    pub stages: Option<S>,
}

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
pub struct Resources {
    pub limits: Limits,
}

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
pub struct Limits {
    #[serde(default, skip_serializing_if = "Option::is_none")]
    #[schemars(regex(pattern = "^[0-9]+(Ki|Mi|Gi|Ti)?$"))]
    pub memory: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    #[schemars(regex(pattern = "^[0-9]+m?$"))]
    pub cpu: Option<String>,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, JsonSchema)]
pub struct ResearchStages {
    #[serde(default)]
    pub gather: bool,
    #[serde(default)]
    pub context: bool,
    #[serde(default)]
    pub generate: bool,
    #[serde(default)]
    pub publish: bool,
    #[serde(default)]
    pub link: bool,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, JsonSchema)]
pub struct MaintainStages {
    #[serde(default)]
    pub filter: bool,
    #[serde(default)]
    pub record: bool,
    #[serde(default)]
    pub classify: bool,
    #[serde(default)]
    pub score: bool,
    #[serde(default)]
    pub ask: bool,
    #[serde(default)]
    pub act: bool,
}

type Plain = Program<NoStages>;

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
#[schemars(description = "Every program the factory modules define, each off by default. The set is closed: a name not listed is refused.")]
pub struct Programs {
    #[serde(rename = "factory-orchestrate")]
    pub orchestrate: Plain,
    #[serde(rename = "factory-judge")]
    pub judge: Plain,
    #[serde(rename = "factory-announce")]
    pub announce: Plain,
    #[serde(rename = "factory-observe")]
    pub observe: Plain,
    #[serde(rename = "factory-tikkun")]
    pub tikkun: Plain,
    #[serde(rename = "factory-tikkun-round")]
    pub tikkun_round: Plain,
    #[serde(rename = "factory-report")]
    pub report: Plain,
    #[serde(rename = "factory-regen")]
    pub regen: Plain,
    #[serde(rename = "factory-estate")]
    pub estate: Plain,
    #[serde(rename = "factory-intake-gate")]
    pub intake_gate: Plain,
    #[serde(rename = "factory-intake-source")]
    pub intake_source: Plain,
    #[serde(rename = "factory-socket")]
    pub socket: Plain,
    #[serde(rename = "factory-socket-session")]
    pub socket_session: Plain,
    #[serde(rename = "factory-smoke-push")]
    pub smoke_push: Plain,
    #[serde(rename = "factory-research")]
    pub research: Program<ResearchStages>,
    #[serde(rename = "factory-maintain")]
    pub maintain: Program<MaintainStages>,
}

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
#[schemars(description = "The skill set tagged for the factory's headless workers. Not a workload: the node mounts it read-only; carried so a release names the set its workers read.")]
pub struct Skills {
    pub enabled: bool,
    #[serde(default = "default_set")]
    #[schemars(regex(pattern = "^[a-z][a-z0-9-]*$"))]
    pub set: String,
    #[serde(default)]
    #[schemars(regex(pattern = "^$|^/nix/store/[^/]+$"))]
    pub package: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
#[schemars(description = "The models the factory may call and how a call picks one. A route names model grades in order and may pin one model; the socket projection is the routes file sodan-serve reads.")]
pub struct Models {
    pub providers: Providers,
    #[schemars(description = "Every model the factory may route to, keyed by a short name a route's pin refers to.")]
    pub registry: BTreeMap<String, Model>,
    #[schemars(length(min = 1))]
    pub routes: Vec<Route>,
    #[serde(default)]
    #[schemars(description = "Per agent role (a role of the declaration's action space): its system prompt, parameters, budget, egress and data class.")]
    pub roles: BTreeMap<String, RoleSettings>,
    pub routes_config_map: RoutesConfigMap,
}

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
#[schemars(description = "The closed set of providers. Adding a provider is one row here and one variant of Provider.")]
pub struct Providers {
    pub bedrock: ProviderRow,
}

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
pub struct ProviderRow {
    #[schemars(description = "Routes may resolve to this provider's models. Off: a route that would is refused at render.")]
    pub enabled: bool,
}

#[derive(Debug, Clone, Copy, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "lowercase")]
pub enum Provider {
    Bedrock,
}

#[derive(Debug, Clone, Copy, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "lowercase")]
#[schemars(description = "A model grade, lowest first.")]
pub enum Grade {
    Ergo,
    Frontier,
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

#[derive(Debug, Clone, Copy, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "lowercase")]
pub enum Egress {
    None,
    Local,
    Remote,
}

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
pub struct Model {
    #[schemars(length(min = 1), description = "The provider's model id.")]
    pub id: String,
    pub provider: Provider,
    pub grade: Grade,
    #[schemars(length(min = 1), description = "The price row the socket prices calls by.")]
    pub price: String,
    pub enabled: bool,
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

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
pub struct RoleSettings {
    #[serde(default)]
    #[schemars(description = "A reference to the role's system prompt (a path or a skill name).")]
    pub system_prompt: String,
    #[serde(default)]
    pub params: BTreeMap<String, Value>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub budget: Option<Budget>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub egress: Option<Egress>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    #[schemars(length(min = 1))]
    pub data_class: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
pub struct Budget {
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub max_micros: Option<u32>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub max_output_tokens: Option<u32>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub deadline_ms: Option<u32>,
}

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "camelCase")]
pub struct RoutesConfigMap {
    #[schemars(description = "Render the socket projection as ConfigMap <factory>-model-routes, key routes.json. Off by default: the node writes the same file today.")]
    pub enabled: bool,
}

fn default_set() -> String {
    "factory".into()
}

#[must_use]
pub fn schema() -> Value {
    let mut value = strict_schema_value::<FactoryValues>();
    if let Some(plain) = definition_mut(&mut value, "Program_for_NoStages") {
        remove_properties(plain, &["stages"]);
    }
    if let Some(defs) = value.get_mut("definitions").and_then(Value::as_object_mut) {
        defs.remove("NoStages");
    }
    value
}

#[must_use]
pub fn program_names() -> Vec<String> {
    let v = schema();
    v["definitions"]["Programs"]["properties"]
        .as_object()
        .map(|m| m.keys().cloned().collect())
        .unwrap_or_default()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn every_owned_object_is_closed() {
        let v = schema();
        assert_eq!(v["additionalProperties"], Value::Bool(false));
        for name in ["Placement", "Oci", "Image", "ConfigRefs", "Port", "Identity", "Programs", "Program_for_NoStages", "Program_for_ResearchStages", "Skills", "Models", "Route", "Model", "Providers", "RoleSettings"] {
            assert_eq!(v["definitions"][name]["additionalProperties"], Value::Bool(false), "{name}");
        }
    }

    #[test]
    fn the_program_set_is_closed_and_complete() {
        let names = program_names();
        for p in [
            "factory-orchestrate", "factory-judge", "factory-announce", "factory-observe", "factory-tikkun",
            "factory-tikkun-round", "factory-report", "factory-regen", "factory-estate", "factory-intake-gate",
            "factory-intake-source", "factory-socket", "factory-socket-session", "factory-smoke-push",
            "factory-research", "factory-maintain",
        ] {
            assert!(names.iter().any(|n| n == p), "{p}");
        }
        assert_eq!(names.len(), 16);
    }

    #[test]
    fn only_staged_programs_carry_stages() {
        let v = schema();
        assert!(v["definitions"]["Program_for_NoStages"]["properties"]["stages"].is_null());
        assert!(!v["definitions"]["Program_for_ResearchStages"]["properties"]["stages"].is_null());
        assert!(v["definitions"]["NoStages"].is_null());
    }

    #[test]
    fn provider_grade_layer_and_egress_are_closed_enums() {
        let v = schema();
        assert_eq!(v["definitions"]["Provider"]["enum"], json!(["bedrock"]));
        assert_eq!(v["definitions"]["Grade"]["enum"], json!(["ergo", "frontier"]));
        assert_eq!(
            v["definitions"]["Layer"]["enum"],
            json!(["sense", "decide", "make", "check", "ask", "deliver", "tell"])
        );
        assert_eq!(v["definitions"]["Egress"]["enum"], json!(["none", "local", "remote"]));
    }

    #[test]
    fn a_route_names_grades_not_a_ladder() {
        let v = schema();
        let route = &v["definitions"]["Route"]["properties"];
        assert_eq!(route["grades"]["minItems"], 1);
        assert!(route["ladder"].is_null());
    }

    #[test]
    fn the_runtime_set_is_closed_and_defaults_to_engenho_native() {
        let v = schema();
        assert_eq!(v["definitions"]["Runtime"]["enum"], json!(["engenho-native", "kubernetes-oci"]));
        assert_eq!(v["properties"]["placement"]["default"]["runtime"], "engenho-native");
    }

    #[test]
    fn a_route_may_bound_its_calls() {
        let v = schema();
        let route = &v["definitions"]["Route"]["properties"];
        assert_eq!(route["timeoutSeconds"]["minimum"].as_f64(), Some(1.0));
        assert_eq!(route["timeoutSeconds"]["maximum"].as_f64(), Some(3600.0));
        assert_eq!(route["maxOutputTokens"]["minimum"].as_f64(), Some(1.0));
        let required = v["definitions"]["Route"]["required"].as_array().unwrap();
        assert!(!required.iter().any(|r| r == "timeoutSeconds" || r == "maxOutputTokens"));
    }

    #[test]
    fn the_provider_set_is_closed() {
        let v = schema();
        assert_eq!(v["definitions"]["Providers"]["additionalProperties"], Value::Bool(false));
        assert_eq!(v["definitions"]["Providers"]["required"], json!(["bedrock"]));
    }
}
