pub mod defaults;
pub mod empresa_site;
pub mod factory;
pub mod oci;
pub mod pleme_cache;
pub mod pleme_lib;
pub mod pleme_nats;
pub mod plexo;
pub mod protocols;
pub mod strictness;

use serde_json::Value;

pub struct ChartSchema {
    pub chart: &'static str,
    pub generate: fn() -> Value,
}

pub const CHARTS: &[ChartSchema] = &[ChartSchema {
    chart: "empresa-site",
    generate: empresa_site::schema,
},
ChartSchema {
    chart: "factory",
    generate: factory::schema,
},
ChartSchema {
    chart: "pleme-cache",
    generate: pleme_cache::schema,
},
ChartSchema {
    chart: "pleme-carrier",
    generate: plexo::carrier,
},
ChartSchema {
    chart: "pleme-clickhouse",
    generate: plexo::history,
},
ChartSchema {
    chart: "pleme-escuta-tap",
    generate: plexo::taps,
},
ChartSchema {
    chart: "pleme-lib",
    generate: pleme_lib::schema,
},
ChartSchema {
    chart: "pleme-llama-server",
    generate: plexo::embedder,
},
ChartSchema {
    chart: "pleme-nats",
    generate: pleme_nats::schema,
},
ChartSchema {
    chart: "pleme-qdrant",
    generate: plexo::vectors,
},
ChartSchema {
    chart: "pleme-roles",
    generate: plexo::roles,
},
ChartSchema {
    chart: "pleme-rustfs",
    generate: plexo::objects,
},
ChartSchema {
    chart: "pleme-victoria-logs",
    generate: plexo::logs,
},
ChartSchema {
    chart: "pleme-victoria-metrics",
    generate: plexo::metrics,
},
ChartSchema {
    chart: "pleme-vmalert",
    generate: plexo::rules,
},
ChartSchema {
    chart: "plexo",
    generate: plexo::umbrella,
}];
