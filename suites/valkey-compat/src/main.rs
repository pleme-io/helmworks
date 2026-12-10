use redis::{Commands, Connection, RedisResult, Script, Value};
use std::process::ExitCode;
use std::thread::sleep;
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

const RELEASE: &str = r#"if redis.call("get", KEYS[1]) == ARGV[1] then return redis.call("del", KEYS[1]) else return 0 end"#;

struct Target {
    url: String,
    anonymous_url: String,
    version: String,
    policy: String,
    prefix: String,
}

type Check = fn(&Target) -> Result<String, String>;

fn env(name: &str) -> Result<String, String> {
    std::env::var(name).map_err(|_| format!("{name} is not set"))
}

fn target() -> Result<Target, String> {
    let host = env("VALKEY_HOST")?;
    let port = env("VALKEY_PORT").unwrap_or_else(|_| "6379".into());
    let nanos = SystemTime::now().duration_since(UNIX_EPOCH).map_err(|e| e.to_string())?.as_nanos();
    Ok(Target {
        url: format!("redis://:{}@{host}:{port}/", env("VALKEY_PASSWORD")?),
        anonymous_url: format!("redis://{host}:{port}/"),
        version: env("VALKEY_EXPECT_VERSION")?,
        policy: env("VALKEY_EXPECT_POLICY").unwrap_or_else(|_| "allkeys-lru".into()),
        prefix: format!("compat:{nanos}:"),
    })
}

fn connect(url: &str) -> Result<Connection, String> {
    let client = redis::Client::open(url).map_err(|e| e.to_string())?;
    client.get_connection_with_timeout(Duration::from_secs(5)).map_err(|e| e.to_string())
}

fn e<T>(r: RedisResult<T>) -> Result<T, String> {
    r.map_err(|e| e.to_string())
}

fn expect<T: PartialEq + std::fmt::Debug>(what: &str, got: T, want: T) -> Result<(), String> {
    if got == want {
        Ok(())
    } else {
        Err(format!("{what}: got {got:?}, want {want:?}"))
    }
}

fn config(con: &mut Connection, key: &str) -> Result<String, String> {
    let pair: Vec<String> = e(redis::cmd("CONFIG").arg("GET").arg(key).query(con))?;
    pair.get(1).cloned().ok_or_else(|| format!("CONFIG GET {key} returned {pair:?}"))
}

fn info_field(con: &mut Connection, section: &str, field: &str) -> Result<String, String> {
    let info: String = e(redis::cmd("INFO").arg(section).query(con))?;
    info.lines()
        .find_map(|l| l.strip_prefix(&format!("{field}:")).map(|v| v.trim().to_string()))
        .ok_or_else(|| format!("INFO {section} has no {field}"))
}

fn ping(t: &Target) -> Result<String, String> {
    let mut con = connect(&t.url)?;
    let pong: String = e(redis::cmd("PING").query(&mut con))?;
    expect("PING", pong.as_str(), "PONG")?;
    Ok("PONG".into())
}

fn auth_required(t: &Target) -> Result<String, String> {
    let mut con = connect(&t.anonymous_url)?;
    match redis::cmd("PING").query::<String>(&mut con) {
        Ok(v) => Err(format!("unauthenticated PING answered {v}")),
        Err(err) if err.to_string().contains("NOAUTH") => Ok(err.to_string()),
        Err(err) => Err(format!("unauthenticated PING failed without NOAUTH: {err}")),
    }
}

fn version(t: &Target) -> Result<String, String> {
    let mut con = connect(&t.url)?;
    let v = info_field(&mut con, "server", "valkey_version")?;
    expect("valkey_version", v.as_str(), t.version.as_str())?;
    Ok(v)
}

fn cache_only(t: &Target) -> Result<String, String> {
    let mut con = connect(&t.url)?;
    let aof = config(&mut con, "appendonly")?;
    let save = config(&mut con, "save")?;
    expect("appendonly", aof.as_str(), "no")?;
    expect("save", save.as_str(), "")?;
    Ok(format!("appendonly={aof} save={save:?}"))
}

fn set_get_ttl(t: &Target) -> Result<String, String> {
    let mut con = connect(&t.url)?;
    let k = format!("{}ttl", t.prefix);
    let ok: String = e(redis::cmd("SET").arg(&k).arg("v").arg("PX").arg(600).query(&mut con))?;
    expect("SET PX", ok.as_str(), "OK")?;
    let got: Option<String> = e(con.get(&k))?;
    expect("GET before expiry", got.as_deref(), Some("v"))?;
    let pttl: i64 = e(con.pttl(&k))?;
    if !(1..=600).contains(&pttl) {
        return Err(format!("PTTL {pttl} outside 1..=600"));
    }
    sleep(Duration::from_millis(900));
    let gone: Option<String> = e(con.get(&k))?;
    expect("GET after expiry", gone, None)?;
    Ok(format!("pttl={pttl} then expired"))
}

fn lock(t: &Target) -> Result<String, String> {
    let mut con = connect(&t.url)?;
    let k = format!("{}lock", t.prefix);
    let acquire = |con: &mut Connection, token: &str| -> Result<Option<String>, String> {
        e(redis::cmd("SET").arg(&k).arg(token).arg("NX").arg("PX").arg(5000).query(con))
    };
    expect("acquire A", acquire(&mut con, "token-a")?.as_deref(), Some("OK"))?;
    expect("acquire B while held", acquire(&mut con, "token-b")?, None)?;
    let release = Script::new(RELEASE);
    let wrong: i64 = e(release.key(&k).arg("token-b").invoke(&mut con))?;
    expect("release with foreign token", wrong, 0)?;
    let holder: Option<String> = e(con.get(&k))?;
    expect("holder after foreign release", holder.as_deref(), Some("token-a"))?;
    let right: i64 = e(release.key(&k).arg("token-a").invoke(&mut con))?;
    expect("release with own token", right, 1)?;
    expect("re-acquire B after release", acquire(&mut con, "token-b")?.as_deref(), Some("OK"))?;
    let pttl: i64 = e(con.pttl(&k))?;
    if !(1..=5000).contains(&pttl) {
        return Err(format!("lock PTTL {pttl} outside 1..=5000"));
    }
    Ok(format!("acquire/refuse/foreign-release=0/release=1/reacquire pttl={pttl}"))
}

fn pubsub(t: &Target) -> Result<String, String> {
    let channel = format!("{}chan", t.prefix);
    let mut sub_con = connect(&t.url)?;
    let mut sub = sub_con.as_pubsub();
    e(sub.subscribe(&channel))?;
    e(sub.set_read_timeout(Some(Duration::from_secs(5))))?;
    let mut publisher = connect(&t.url)?;
    let started = Instant::now();
    let mut receivers: i64 = 0;
    while receivers == 0 && started.elapsed() < Duration::from_secs(5) {
        receivers = e(publisher.publish(&channel, "hello"))?;
        if receivers == 0 {
            sleep(Duration::from_millis(50));
        }
    }
    expect("PUBLISH receivers", receivers, 1)?;
    let msg = e(sub.get_message())?;
    let payload: String = e(msg.get_payload())?;
    expect("message channel", msg.get_channel_name(), channel.as_str())?;
    expect("message payload", payload.as_str(), "hello")?;
    Ok(format!("receivers={receivers} payload={payload}"))
}

fn eval(t: &Target) -> Result<String, String> {
    let mut con = connect(&t.url)?;
    let k = format!("{}eval", t.prefix);
    let src = "return redis.call('INCRBY', KEYS[1], ARGV[1])";
    let a: i64 = e(redis::cmd("EVAL").arg(src).arg(1).arg(&k).arg(5).query(&mut con))?;
    let b: i64 = e(redis::cmd("EVAL").arg(src).arg(1).arg(&k).arg(5).query(&mut con))?;
    expect("EVAL INCRBY", (a, b), (5, 10))?;
    let ro: Value = e(redis::cmd("EVAL_RO").arg("return redis.call('GET', KEYS[1])").arg(1).arg(&k).query(&mut con))?;
    expect("EVAL_RO GET", ro, Value::BulkString(b"10".to_vec()))?;
    Ok("EVAL 5,10 EVAL_RO 10".into())
}

fn structures(t: &Target) -> Result<String, String> {
    let mut con = connect(&t.url)?;
    let h = format!("{}h", t.prefix);
    let z = format!("{}z", t.prefix);
    let c = format!("{}c", t.prefix);
    let added: i64 = e(redis::cmd("HSET").arg(&h).arg("f1").arg("v1").arg("f2").arg("v2").query(&mut con))?;
    expect("HSET", added, 2)?;
    let all: std::collections::BTreeMap<String, String> = e(con.hgetall(&h))?;
    expect("HGETALL", all.len(), 2)?;
    expect("HGET f2", all.get("f2").map(String::as_str), Some("v2"))?;
    let zadded: i64 = e(redis::cmd("ZADD").arg(&z).arg(2).arg("b").arg(1).arg("a").query(&mut con))?;
    expect("ZADD", zadded, 2)?;
    let ranked: Vec<(String, f64)> = e(con.zrange_withscores(&z, 0, -1))?;
    expect("ZRANGE WITHSCORES", ranked, vec![("a".into(), 1.0), ("b".into(), 2.0)])?;
    let one: i64 = e(con.incr(&c, 1))?;
    let two: i64 = e(redis::cmd("INCR").arg(&c).query(&mut con))?;
    expect("INCR", (one, two), (1, 2))?;
    let set: bool = e(con.expire(&c, 10))?;
    expect("EXPIRE", set, true)?;
    let ttl: i64 = e(con.ttl(&c))?;
    if !(1..=10).contains(&ttl) {
        return Err(format!("TTL {ttl} outside 1..=10"));
    }
    Ok(format!("hash=2 zset=2 incr=2 ttl={ttl}"))
}

fn eviction(t: &Target) -> Result<String, String> {
    let mut con = connect(&t.url)?;
    let policy = config(&mut con, "maxmemory-policy")?;
    expect("maxmemory-policy", policy.as_str(), t.policy.as_str())?;
    let maxmemory: u64 = config(&mut con, "maxmemory")?.parse().map_err(|err| format!("maxmemory: {err}"))?;
    if maxmemory == 0 {
        return Err("maxmemory is 0, nothing bounds the cache".into());
    }
    let before: u64 = info_field(&mut con, "stats", "evicted_keys")?.parse().map_err(|err| format!("evicted_keys: {err}"))?;
    let value = vec![b'x'; 64 * 1024];
    let budget = (maxmemory * 3) / value.len() as u64 + 16;
    let mut written = 0u64;
    let mut evicted = before;
    while written < budget && evicted == before {
        let mut pipe = redis::pipe();
        for i in 0..32 {
            pipe.cmd("SET").arg(format!("{}fill:{}", t.prefix, written + i)).arg(&value).ignore();
        }
        e(pipe.query::<()>(&mut con))?;
        written += 32;
        evicted = info_field(&mut con, "stats", "evicted_keys")?.parse().map_err(|err| format!("evicted_keys: {err}"))?;
    }
    if evicted == before {
        return Err(format!("wrote {written} x 64KiB into maxmemory {maxmemory} and nothing was evicted"));
    }
    let used: u64 = info_field(&mut con, "memory", "used_memory")?.parse().map_err(|err| format!("used_memory: {err}"))?;
    let ok: String = e(redis::cmd("SET").arg(format!("{}after", t.prefix)).arg("still-writable").query(&mut con))?;
    expect("SET after eviction", ok.as_str(), "OK")?;
    Ok(format!("policy={policy} maxmemory={maxmemory} written={written} evicted={} used_memory={used}", evicted - before))
}

fn main() -> ExitCode {
    let t = match target() {
        Ok(t) => t,
        Err(err) => {
            eprintln!("valkey-compat: {err}");
            return ExitCode::from(2);
        }
    };
    let checks: [(&str, Check); 10] = [
        ("ping", ping),
        ("auth-required", auth_required),
        ("version", version),
        ("cache-only", cache_only),
        ("set-get-ttl", set_get_ttl),
        ("lock-nx-px-lua-release", lock),
        ("publish-subscribe", pubsub),
        ("eval", eval),
        ("hset-zadd-incr-expire", structures),
        ("eviction-under-maxmemory", eviction),
    ];
    let mut failed = 0;
    for (name, check) in checks {
        match check(&t) {
            Ok(detail) => println!("ok   {name}: {detail}"),
            Err(err) => {
                failed += 1;
                println!("FAIL {name}: {err}");
            }
        }
    }
    println!("{} passed, {failed} failed", checks.len() - failed);
    if failed == 0 {
        ExitCode::SUCCESS
    } else {
        ExitCode::FAILURE
    }
}
