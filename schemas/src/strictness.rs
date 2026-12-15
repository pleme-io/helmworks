use serde_json::Value;
use std::collections::BTreeSet;

const TYPING_KEYS: &[&str] = &["type", "$ref", "enum", "const", "anyOf", "oneOf", "allOf"];
const COMBINATORS: &[&str] = &["anyOf", "oneOf", "allOf"];

#[derive(Debug, Default, PartialEq, Eq)]
pub struct Openings {
    pub open_objects: BTreeSet<String>,
    pub untyped: BTreeSet<String>,
}

pub struct Baseline {
    pub chart: &'static str,
    pub open_objects: &'static [&'static str],
    pub untyped: &'static [&'static str],
}

pub const BASELINES: &[Baseline] = &[Baseline {
    chart: "factory",
    open_objects: &[
        "properties.engenho-unit",
        "properties.global",
        "properties.pleme-lib",
        "definitions.EventedKubernetes.properties.credsSecret",
        "definitions.EventedKubernetes.properties.driftCheck",
        "definitions.EventedKubernetes.properties.init",
        "definitions.EventedKubernetes.properties.nkeySecret",
        "definitions.EventedKubernetes.properties.tls",
        "definitions.Oci.properties.livenessProbe",
        "definitions.Oci.properties.readinessProbe",
        "definitions.RoleSettings.properties.params",
        "definitions.RuntimePlacement.properties.affinity",
    ],
    untyped: &[
        "definitions.RuleGroup.properties.rules.items",
        "definitions.RuntimePlacement.properties.tolerations.items",
    ],
}];

fn join(path: &str, segment: &str) -> String {
    if path.is_empty() {
        segment.to_string()
    } else {
        format!("{path}.{segment}")
    }
}

fn is_object_node(node: &serde_json::Map<String, Value>) -> bool {
    let declares_object = match node.get("type") {
        Some(Value::String(t)) => t == "object",
        Some(Value::Array(ts)) => ts.iter().any(|t| t == "object"),
        _ => false,
    };
    declares_object || node.contains_key("properties")
}

fn is_typed(node: &Value) -> bool {
    node.as_object()
        .is_some_and(|m| TYPING_KEYS.iter().any(|k| m.contains_key(*k)))
}

fn visit_child(child: &Value, path: String, found: &mut Openings) {
    if !is_typed(child) {
        found.untyped.insert(path.clone());
    }
    walk(child, &path, found);
}

fn walk(node: &Value, path: &str, found: &mut Openings) {
    let Some(map) = node.as_object() else {
        return;
    };
    let additional = map.get("additionalProperties");
    if is_object_node(map) && matches!(additional, None | Some(Value::Bool(true))) {
        found.open_objects.insert(path.to_string());
    }
    if let Some(defs) = map.get("definitions").and_then(Value::as_object) {
        for (name, def) in defs {
            walk(def, &join(path, &format!("definitions.{name}")), found);
        }
    }
    if let Some(props) = map.get("properties").and_then(Value::as_object) {
        for (name, prop) in props {
            visit_child(prop, join(path, &format!("properties.{name}")), found);
        }
    }
    match map.get("items") {
        Some(Value::Array(items)) => {
            for (i, item) in items.iter().enumerate() {
                visit_child(item, join(path, &format!("items.{i}")), found);
            }
        }
        Some(item) => visit_child(item, join(path, "items"), found),
        None => {}
    }
    if let Some(schema @ Value::Object(_)) = additional {
        visit_child(schema, join(path, "additionalProperties"), found);
    }
    for combinator in COMBINATORS {
        if let Some(branches) = map.get(*combinator).and_then(Value::as_array) {
            for (i, branch) in branches.iter().enumerate() {
                walk(branch, &join(path, &format!("{combinator}.{i}")), found);
            }
        }
    }
}

#[must_use]
pub fn openings(schema: &Value) -> Openings {
    let mut found = Openings::default();
    walk(schema, "", &mut found);
    found
}

fn drift(kind: &str, found: &BTreeSet<String>, baseline: &[&str]) -> Vec<String> {
    let allowed: BTreeSet<&str> = baseline.iter().copied().collect();
    let mut out: Vec<String> = found
        .iter()
        .filter(|p| !allowed.contains(p.as_str()))
        .map(|p| format!("new {kind}: {p}"))
        .collect();
    out.extend(
        allowed
            .iter()
            .filter(|p| !found.contains(**p))
            .map(|p| format!("closed {kind}, drop it from the baseline: {p}")),
    );
    out
}

#[must_use]
pub fn ratchet(schema: &Value, baseline: &Baseline) -> Vec<String> {
    let found = openings(schema);
    let mut out = drift("open object", &found.open_objects, baseline.open_objects);
    out.extend(drift("untyped schema", &found.untyped, baseline.untyped));
    out
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::CHARTS;
    use serde_json::json;

    fn set(paths: &[&str]) -> BTreeSet<String> {
        paths.iter().map(|p| (*p).to_string()).collect()
    }

    #[test]
    fn every_baselined_chart_schema_only_closes() {
        for baseline in BASELINES {
            let entry = CHARTS
                .iter()
                .find(|c| c.chart == baseline.chart)
                .unwrap_or_else(|| panic!("no chart schema named {}", baseline.chart));
            let violations = ratchet(&(entry.generate)(), baseline);
            assert!(violations.is_empty(), "{}:\n{}", baseline.chart, violations.join("\n"));
        }
    }

    #[test]
    fn the_factory_baseline_holds_twelve_open_objects_and_two_untyped_items() {
        let factory = BASELINES.iter().find(|b| b.chart == "factory").unwrap();
        assert_eq!(factory.open_objects.len(), 12);
        assert_eq!(factory.untyped.len(), 2);
    }

    #[test]
    fn an_open_or_unstated_object_is_found_and_a_closed_or_typed_map_is_not() {
        let schema = json!({
            "type": "object",
            "additionalProperties": false,
            "properties": {
                "open": {"type": "object", "additionalProperties": true},
                "unstated": {"type": ["object", "null"]},
                "bare": {"properties": {"x": {"type": "string"}}, "additionalProperties": false},
                "map": {"type": "object", "additionalProperties": {"type": "string"}},
                "closed": {"type": "object", "additionalProperties": false},
                "text": {"type": "string"},
                "nullable_text": {"type": ["string", "null"]}
            }
        });
        assert_eq!(
            openings(&schema).open_objects,
            set(&["properties.open", "properties.unstated"])
        );
    }

    #[test]
    fn an_untyped_property_item_or_value_schema_is_found_at_any_depth() {
        let schema = json!({
            "type": "object",
            "additionalProperties": false,
            "definitions": {
                "D": {
                    "type": "object",
                    "additionalProperties": {"description": "anything"},
                    "properties": {"loose": true, "e": {"enum": ["a"]}, "c": {"const": 1}}
                }
            },
            "properties": {
                "list": {"type": "array", "items": {}},
                "tuple": {"type": "array", "items": [{"type": "string"}, {"title": "t"}]},
                "r": {"$ref": "#/definitions/D"},
                "either": {"anyOf": [{"type": "object", "properties": {"z": {}}, "additionalProperties": false}]},
                "one": {"oneOf": [{"type": "null"}]},
                "all": {"allOf": [{"$ref": "#/definitions/D"}]}
            }
        });
        let found = openings(&schema);
        assert_eq!(
            found.untyped,
            set(&[
                "definitions.D.additionalProperties",
                "definitions.D.properties.loose",
                "properties.either.anyOf.0.properties.z",
                "properties.list.items",
                "properties.tuple.items.1",
            ])
        );
        assert!(found.open_objects.is_empty());
    }

    #[test]
    fn the_ratchet_names_a_new_opening_and_a_stale_baseline_row() {
        let schema = json!({
            "type": "object",
            "additionalProperties": false,
            "properties": {"m": {"type": "object"}, "u": {}, "n": {"type": "object", "additionalProperties": true}}
        });
        let baseline = Baseline {
            chart: "x",
            open_objects: &["properties.m", "properties.gone"],
            untyped: &[],
        };
        assert_eq!(
            ratchet(&schema, &baseline),
            vec![
                "new open object: properties.n".to_string(),
                "closed open object, drop it from the baseline: properties.gone".to_string(),
                "new untyped schema: properties.u".to_string(),
            ]
        );
    }

    #[test]
    fn a_schema_matching_its_baseline_has_no_violations() {
        let schema = json!({"type": "object", "additionalProperties": false, "properties": {"m": {"type": "object"}}});
        let baseline = Baseline {
            chart: "x",
            open_objects: &["properties.m"],
            untyped: &[],
        };
        assert!(ratchet(&schema, &baseline).is_empty());
    }
}
