use crate::protocols::Grade;
use serde_json::{json, Map, Value};

pub struct HouseDefault {
    pub path: &'static str,
    pub definition: &'static str,
    pub value: fn() -> Value,
}

const ROOT: &str = "";

pub const HOUSE: &[HouseDefault] = &[
    HouseDefault { path: "concurrencyPolicy", definition: ROOT, value: || json!("Forbid") },
    HouseDefault { path: "backoffLimit", definition: ROOT, value: || json!(2) },
    HouseDefault { path: "successfulJobsHistoryLimit", definition: ROOT, value: || json!(1) },
    HouseDefault { path: "failedJobsHistoryLimit", definition: ROOT, value: || json!(3) },
    HouseDefault { path: "restartPolicy", definition: ROOT, value: || json!("OnFailure") },
    HouseDefault { path: "alerting.tickSeconds", definition: "Alerting", value: || json!(30) },
    HouseDefault { path: "alerting.silentTicks", definition: "Alerting", value: || json!(3) },
    HouseDefault { path: "alerting.severity", definition: "Alerting", value: || json!("normal") },
    HouseDefault { path: "alerting.gapFor", definition: "Alerting", value: || json!("10m") },
    HouseDefault { path: "alerting.gapWindow", definition: "Alerting", value: || json!("1h") },
    HouseDefault { path: "secretConsuming.bind.engenhoNative.binding", definition: "SecretNodeBind", value: || json!("node-file") },
    HouseDefault { path: "secretConsuming.bind.kubernetesOci.binding", definition: "SecretOciBind", value: || json!("external-secret") },
    HouseDefault { path: "evented.kvHistory", definition: "Evented", value: || json!(1) },
    HouseDefault { path: "evented.callTimeout", definition: "Evented", value: || json!("30s") },
    HouseDefault { path: "evented.deadLetter.enabled", definition: "DeadLetter", value: || json!(true) },
    HouseDefault { path: "models.grades", definition: "ModelUsing", value: || json!(Grade::LADDER) },
    HouseDefault { path: "models.routes", definition: "ModelUsing", value: || json!([{ "class": "*", "grades": [Grade::LADDER[0]] }]) },
    HouseDefault { path: "models.budget.source", definition: "ModelBudget", value: || json!("declaration") },
    HouseDefault { path: "models.subjectPrefix", definition: "ModelUsing", value: || json!("socket.call") },
];

fn leaf(path: &str) -> &str {
    path.rsplit('.').next().unwrap_or(path)
}

#[must_use]
pub fn table() -> Value {
    let mut out = Map::new();
    for d in HOUSE {
        out.insert(d.path.to_string(), (d.value)());
    }
    Value::Object(out)
}

pub fn apply(schema: &mut Value) {
    for d in HOUSE {
        let target = if d.definition.is_empty() {
            schema.get_mut("properties")
        } else {
            schema
                .get_mut("definitions")
                .and_then(|defs| defs.get_mut(d.definition))
                .and_then(|def| def.get_mut("properties"))
        };
        let prop = target
            .and_then(|props| props.get_mut(leaf(d.path)))
            .and_then(Value::as_object_mut)
            .unwrap_or_else(|| panic!("default {} names no schema property", d.path));
        prop.insert("default".into(), (d.value)());
    }
}

#[must_use]
pub fn template() -> String {
    format!(
        "{{{{- define \"pleme-lib.defaults.v1\" -}}}}\n{}\n{{{{- end -}}}}\n",
        serde_json::to_string(&table()).expect("the defaults table serializes")
    )
}

#[cfg(test)]
mod tests {
    use super::*;

    fn lookup<'a>(v: &'a serde_yaml::Value, path: &str) -> Option<&'a serde_yaml::Value> {
        path.split('.').try_fold(v, |acc, k| acc.get(k))
    }

    #[test]
    fn every_default_lands_in_the_schema() {
        let v = crate::pleme_lib::schema();
        for d in HOUSE {
            let prop = if d.definition.is_empty() {
                &v["properties"][leaf(d.path)]
            } else {
                &v["definitions"][d.definition]["properties"][leaf(d.path)]
            };
            assert_eq!(prop["default"], (d.value)(), "{}", d.path);
        }
    }

    #[test]
    fn pleme_lib_values_yaml_carries_every_default() {
        let text = std::fs::read_to_string(concat!(env!("CARGO_MANIFEST_DIR"), "/../charts/pleme-lib/values.yaml"))
            .expect("pleme-lib values.yaml");
        let values: serde_yaml::Value = serde_yaml::from_str(&text).expect("values.yaml parses");
        for d in HOUSE {
            let got = lookup(&values, d.path).unwrap_or_else(|| panic!("values.yaml lacks {}", d.path));
            let got = serde_json::to_value(got).expect("a yaml value converts");
            assert_eq!(got, (d.value)(), "{}", d.path);
        }
    }

    #[test]
    fn the_template_is_one_define_of_the_table() {
        let t = template();
        assert!(t.starts_with("{{- define \"pleme-lib.defaults.v1\" -}}\n{"));
        assert!(t.ends_with("}\n{{- end -}}\n"));
        let body = t.lines().nth(1).unwrap();
        assert_eq!(serde_json::from_str::<Value>(body).unwrap(), table());
    }
}
